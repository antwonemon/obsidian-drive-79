import AppKit
import QuartzCore

/// Ultra-lightweight interactive seasonal overlay powered purely by pooled CALayers.
/// - Optional ground-only pointer interaction; no event monitors or click interception.
/// - ZERO drawRect, ZERO Metal shaders, ZERO CALayer.mask, ZERO per-frame allocations!
/// - Capped ground accumulation (`maxAccum = 28` pooled layers):
///     * Rain  -> water puddles along the road edge (capped, slowly evaporate, splash when car drives through!)
///     * Snow  -> soft snow drifts along the road edge (capped height, plowed/scattered by car!)
///     * Leaves -> warm autumn leaf piles (capped, lifted/scattered as car passes!)
///     * Blossoms -> soft pink petal drifts (capped, fluttered by car wake!)
/// - Headlight illumination: particles & fog brighten softly inside the forward beam
/// - Automatically halves particle counts in macOS Low Power Mode
final class SeasonalEffectView: NSView {
    private struct Particle {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var size: CGFloat = 8
        var depth: CGFloat = 0.5
        var phase: CGFloat = 0
        var spin: CGFloat = 0
        var angle: CGFloat = 0
        var baseOpacity: Float = 0.5
        var variant: Int = 0
        var active: Bool = false
    }

    private struct Splash {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var age: CGFloat = 0
        var life: CGFloat = 0.35
        var size: CGFloat = 6
        var isMist: Bool = false
        var active: Bool = false
    }

    private struct GroundAccum {
        var x: CGFloat = 0
        var width: CGFloat = 12
        var height: CGFloat = 2
        var amount: CGFloat = 0.0     // 0.0 .. 1.0 (hard capped at 1.0!)
        var variant: Int = 0
        var active: Bool = false
        var plowCooldown: CGFloat = 0
    }

    private let maxParticles = 64
    private let maxSplashes = 14
    private let maxAccum = 28         // STRICT cap on puddles / snow drifts / leaf piles!
    private let beamRayCount = 3

    private var particleLayers: [CALayer] = []
    private var splashLayers: [CALayer] = []
    private var accumLayers: [CALayer] = []
    private var rayLayers: [CALayer] = []

    private var particles: [Particle] = []
    private var splashes: [Splash] = []
    private var accums: [GroundAccum] = []

    private var currentEffect: SeasonalEffect = .off
    private var cachedSprites: [SeasonalEffect: [CGImage]] = [:]
    private lazy var sunRaySprite = makeSunRayCGImage()
    private var rngState: UInt64 = 0x5E450179A11

    // Car-following smoothed wind momentum; pointer affects only ground buildup.
    private var smoothedCarFlow: CGFloat = 0
    private var simTime: CGFloat = 0
    private var splashCooldown: CGFloat = 0
    private var cursorSplashCooldown: CGFloat = 0
    private var previousCursor: CGPoint?
    private var previousWindowOrigin: CGPoint?
    private var lastViewSize: CGSize = .zero

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let root = layer else { return }
        root.isOpaque = false
        root.backgroundColor = NSColor.clear.cgColor

        particles = Array(repeating: Particle(), count: maxParticles)
        splashes = Array(repeating: Splash(), count: maxSplashes)
        accums = Array(repeating: GroundAccum(), count: maxAccum)

        // 1. Volumetric sunbeam shafts (used only for .sun)
        for _ in 0..<beamRayCount {
            let l = CALayer()
            l.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            l.isHidden = true
            l.minificationFilter = .linear
            l.magnificationFilter = .linear
            root.addSublayer(l)
            rayLayers.append(l)
        }

        // 2. Capped pooled ground buildup layers (puddles / snow drifts / leaf & petal piles)
        for _ in 0..<maxAccum {
            let l = CALayer()
            l.isHidden = true
            l.anchorPoint = CGPoint(x: 0.5, y: 0.0) // Rests cleanly right along the road line!
            l.minificationFilter = .linear
            l.magnificationFilter = .linear
            root.addSublayer(l)
            accumLayers.append(l)
        }

        // 3. Main pooled particle layers (reused across every effect!)
        for _ in 0..<maxParticles {
            let l = CALayer()
            l.isHidden = true
            l.minificationFilter = .linear
            l.magnificationFilter = .linear
            root.addSublayer(l)
            particleLayers.append(l)
        }

        // 4. Pooled tire splashes / snow plow puffs / rain ripples
        for _ in 0..<maxSplashes {
            let l = CALayer()
            l.isHidden = true
            l.backgroundColor = NSColor.white.cgColor
            root.addSublayer(l)
            splashLayers.append(l)
        }

        updateBackingScale()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        layer?.contentsScale = scale
        for l in rayLayers { l.contentsScale = scale }
        for l in accumLayers { l.contentsScale = scale }
        for l in particleLayers { l.contentsScale = scale }
        for l in splashLayers { l.contentsScale = scale }
    }

    private func nextRand() -> CGFloat {
        rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((rngState >> 33) & 0xFFFF) / 65535.0
    }

    private func targetCount(for effect: SeasonalEffect, intensity: Float, lowPower: Bool) -> Int {
        let clamped = max(0.15, min(1.0, intensity))
        let base: Int
        switch effect {
        case .off, .auto: base = 0
        case .snow:       base = Int((18.0 + 46.0 * clamped).rounded())
        case .rain:       base = Int((20.0 + 38.0 * clamped).rounded())
        case .fog:        base = 6
        case .sun:        base = Int((10.0 + 14.0 * clamped).rounded())
        case .leaves:     base = Int((10.0 + 18.0 * clamped).rounded())
        case .blossoms:   base = Int((12.0 + 22.0 * clamped).rounded())
        }
        if lowPower && base > 6 {
            return max(6, base / 2)
        }
        return min(maxParticles, base)
    }

    func configure(effect rawEffect: SeasonalEffect, size: CGSize) {
        let effect = rawEffect.resolved()
        let previousSize = lastViewSize
        let sizeChanged = abs(size.width - previousSize.width) > 20 || abs(size.height - previousSize.height) > 20
        guard effect != currentEffect || sizeChanged else { return }
        lastViewSize = size
        // Retain the pooled weather state across window resizes. Otherwise a
        // Space transition makes precipitation and ground buildup vanish.
        if effect == currentEffect && effect != .off &&
            previousSize.width >= 10 && previousSize.height >= 10 && size.width >= 10 && size.height >= 10 {
            let sx = size.width / previousSize.width
            let sy = size.height / previousSize.height
            for i in particles.indices {
                particles[i].x *= sx
                particles[i].y *= sy
                if effect == .fog { particles[i].size = max(180, size.width * (0.34 + particles[i].depth * 0.22)) }
            }
            for i in accums.indices where accums[i].active { accums[i].x *= sx }
            for i in splashes.indices where splashes[i].active { splashes[i].x *= sx; splashes[i].y *= sy }
            if effect == .sun {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layoutSunRays(size: size)
                CATransaction.commit()
            }
            return
        }
        currentEffect = effect
        previousCursor = nil
        cursorSplashCooldown = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for l in rayLayers { l.isHidden = true }
        for l in splashLayers { l.isHidden = true }
        for i in 0..<maxSplashes { splashes[i].active = false }
        let accumImgs = accumSpritesFor(effect)
        for (i, l) in accumLayers.enumerated() {
            l.isHidden = true
            l.backgroundColor = nil
            l.cornerRadius = 0
            l.contents = accumImgs.isEmpty ? nil : accumImgs[i % accumImgs.count]
        }
        for i in 0..<maxAccum { accums[i] = GroundAccum() }

        if effect == .off || size.width < 10 || size.height < 10 {
            for (i, l) in particleLayers.enumerated() {
                l.isHidden = true
                particles[i].active = false
            }
            CATransaction.commit()
            return
        }

        let sprites = spritesFor(effect)
        if effect == .sun {
            layoutSunRays(size: size)
        }

        for i in 0..<maxParticles {
            var p = Particle()
            p.variant = i % max(1, sprites.count)
            p.depth = 0.25 + nextRand() * 0.75
            p.phase = nextRand() * CGFloat.pi * 2.0
            spawnParticle(&p, effect: effect, size: size, scatterY: true)
            particles[i] = p
            let l = particleLayers[i]
            if !sprites.isEmpty {
                l.contents = sprites[p.variant]
            }
            switch effect {
            case .rain: l.bounds = CGRect(x: 0, y: 0, width: 2.2, height: p.size)
            case .fog:  l.bounds = CGRect(x: 0, y: 0, width: p.size, height: p.size * 0.44)
            default:    l.bounds = CGRect(x: 0, y: 0, width: p.size, height: p.size)
            }
            l.isHidden = true
        }

        CATransaction.commit()
    }

    private func layoutSunRays(size: CGSize) {
        for (i, rl) in rayLayers.enumerated() {
            rl.contents = sunRaySprite
            rl.isHidden = false
            let frac = 0.24 + CGFloat(i) * 0.28
            rl.bounds = CGRect(x: 0, y: 0, width: max(120, size.width * (0.17 + CGFloat(i % 2) * 0.08)), height: size.height * 1.45)
            rl.position = CGPoint(x: size.width * frac, y: size.height + 24)
        }
    }

    var visibleParticleCount: Int { particleLayers.reduce(0) { $0 + ($1.isHidden ? 0 : 1) } }

    /// Expose active buildup count for automated verification.
    var activeAccumulationCount: Int {
        accums.reduce(0) { $0 + ($1.active ? 1 : 0) }
    }

    private func spawnParticle(_ p: inout Particle, effect: SeasonalEffect, size: CGSize, scatterY: Bool) {
        let w = max(60, size.width)
        let h = max(60, size.height)
        p.x = nextRand() * w
        p.y = scatterY ? (nextRand() * h) : (h + 10 + nextRand() * 26)
        p.active = true

        switch effect {
        case .snow:
            p.size = 3.0 + p.depth * 9.0
            p.vx = (nextRand() - 0.5) * 14.0
            p.vy = -(24.0 + p.depth * 36.0)
            p.spin = (nextRand() - 0.5) * 0.8
            p.angle = nextRand() * CGFloat.pi * 2.0
            p.baseOpacity = Float(0.34 + p.depth * 0.50)
        case .rain:
            p.size = 12.0 + p.depth * 29.0
            p.vx = -16.0
            p.vy = -(360.0 + p.depth * 240.0)
            p.spin = 0
            p.angle = 0
            p.baseOpacity = Float(0.19 + p.depth * 0.48)
        case .fog:
            p.size = max(180, w * (0.34 + p.depth * 0.22))
            p.y = 6 + nextRand() * min(h * 0.26, 120)
            p.vx = (nextRand() > 0.5 ? 1 : -1) * (8.0 + p.depth * 10.0)
            p.vy = 0
            p.spin = 0
            p.angle = 0
            p.baseOpacity = Float(0.08 + p.depth * 0.12)
        case .sun:
            p.size = 5.0 + p.depth * 9.0
            p.y = nextRand() * h
            p.vx = (nextRand() - 0.5) * 8.0
            p.vy = 3.0 + p.depth * 8.0
            p.spin = 0
            p.angle = 0
            p.baseOpacity = Float(0.16 + p.depth * 0.28)
        case .leaves:
            p.size = 11.0 + p.depth * 9.0
            p.vx = (nextRand() - 0.5) * 18.0
            p.vy = -(32.0 + p.depth * 34.0)
            p.spin = (nextRand() - 0.5) * 2.8
            p.angle = nextRand() * CGFloat.pi * 2.0
            p.baseOpacity = Float(0.56 + p.depth * 0.34)
        case .blossoms:
            p.size = 8.0 + p.depth * 7.5
            p.vx = (nextRand() - 0.5) * 16.0
            p.vy = -(24.0 + p.depth * 28.0)
            p.spin = (nextRand() - 0.5) * 2.4
            p.angle = nextRand() * CGFloat.pi * 2.0
            p.baseOpacity = Float(0.46 + p.depth * 0.40)
        case .off, .auto:
            p.active = false
        }
    }

    private func emitSplash(x: CGFloat, y: CGFloat, vx: CGFloat = 0, vy: CGFloat = 0, isSnow: Bool, isMist: Bool = false) {
        guard let idx = splashes.firstIndex(where: { !$0.active }) else { return }
        splashes[idx] = Splash(
            x: x,
            y: y,
            vx: vx,
            vy: vy,
            age: 0,
            life: isMist ? (0.34 + nextRand() * 0.16) : (isSnow ? (0.38 + nextRand() * 0.24) : (0.20 + nextRand() * 0.14)),
            size: isMist ? (4.0 + nextRand() * 4.5) : (isSnow ? (3.0 + nextRand() * 3.0) : (5.0 + nextRand() * 5.0)),
            isMist: isMist,
            active: true
        )
    }

    /// Add snow drift / rain puddle / leaf pile / petal drift at `x` with STRICT hard cap (`maxAccum = 28`)!
    private func depositAccumulation(x: CGFloat, effect: SeasonalEffect, variant: Int, intensity: Float) {
        guard effect == .snow || effect == .rain || effect == .leaves || effect == .blossoms else { return }
        let mergeRadius: CGFloat = (effect == .rain) ? 42.0 : 28.0

        // 1. If there is already a nearby puddle/mound/pile, grow it smoothly up to the cap!
        if let idx = accums.firstIndex(where: { $0.active && abs($0.x - x) < mergeRadius }) {
            let growth: CGFloat = (effect == .rain) ? 0.14 : 0.18
            accums[idx].amount = min(1.0, accums[idx].amount + growth * CGFloat(0.6 + intensity * 0.6))
            return
        }

        // 2. Otherwise use a free slot (strictly capped at maxAccum!)
        if let free = accums.firstIndex(where: { !$0.active }) {
            accums[free] = GroundAccum(
                x: x,
                width: (effect == .rain) ? (22 + nextRand() * 14) : (14 + nextRand() * 10),
                height: 2.0,
                amount: 0.28 + CGFloat(intensity) * 0.18,
                variant: variant,
                active: true,
                plowCooldown: 0
            )
            return
        }

        // 3. Hard cap reached -> gently reinforce the smallest existing mound instead of adding more layers!
        if let smallest = accums.enumerated().min(by: { $0.element.amount < $1.element.amount })?.offset {
            accums[smallest].amount = min(1.0, accums[smallest].amount + 0.08)
        }
    }

    // Brush existing deposits along the ground rather than creating unlimited particles.
    // Merging transfers only the amount that fits; the total is conserved apart from evaporation.
    private func brushGround(cursor: CGPoint?, roadY: CGFloat, effect: SeasonalEffect, dt: CGFloat, width: CGFloat) {
        cursorSplashCooldown = max(0, cursorSplashCooldown - dt)
        defer { previousCursor = cursor }
        guard let point = cursor, let previous = previousCursor,
              abs(point.y - roadY) < 17, abs(previous.y - roadY) < 25 else { return }
        let dx = point.x - previous.x
        guard abs(dx) > 0.25, abs(dx) < 160 else { return }
        let dir: CGFloat = dx > 0 ? 1 : -1
        // A swept interval prevents a quick pointer motion skipping a small pile.
        let lo = min(point.x, previous.x), hi = max(point.x, previous.x)
        guard let i = accums.indices.first(where: {
            accums[$0].active && accums[$0].x >= lo - accums[$0].width * 0.65 &&
                accums[$0].x <= hi + accums[$0].width * 0.65
        }) else { return }
        let x = accums[i].x
        if effect == .rain {
            // Surface ripple/splash without pushing a puddle like solid snow.
            if cursorSplashCooldown <= 0 {
                emitSplash(x: x, y: roadY + 2, vx: dir * 28, vy: 28, isSnow: false, isMist: true)
                cursorSplashCooldown = 0.10
            }
            return
        }
        guard effect == .snow || effect == .leaves || effect == .blossoms else { return }
        accums[i].x = min(max(2, x + dir * min(18, abs(dx) * 0.8)), max(2, width - 2))
        if let j = accums.indices.first(where: {
            $0 != i && accums[$0].active && abs(accums[$0].x - accums[i].x) < 15 && accums[$0].amount < 0.99
        }) {
            let moved = min(accums[i].amount, 1 - accums[j].amount)
            accums[j].amount += moved
            accums[i].amount -= moved
            if accums[i].amount <= 0.001 { accums[i].active = false }
        }
        if cursorSplashCooldown <= 0 {
            emitSplash(x: x, y: roadY + 3, vx: dir * 24, vy: 23, isSnow: effect == .snow, isMist: true)
            cursorSplashCooldown = 0.13
        }
    }

    // Read-only state for deterministic regression checks.
    var buildupSnapshot: [(x: CGFloat, amount: CGFloat)] {
        accums.filter { $0.active }.map { ($0.x, $0.amount) }
    }

    /// Lightweight per-frame particle & buildup update driven by car motion and optional ground brushing.
    func step(
        dt rawDT: Float,
        settings: GraphicsSettings,
        windowOrigin: CGPoint,
        carActive: Bool,
        carLocalX: CGFloat,
        carLocalY: CGFloat,
        carSpeedX: CGFloat,
        carLengthPt: CGFloat,
        carHopPt: CGFloat,
        headlightsOn: Bool,
        headlightDir: CGFloat,
        headlightLenPt: CGFloat,
        cursorLocal: CGPoint? = nil
    ) {
        let effect = settings.effectiveSeasonalEffect
        let size = bounds.size
        guard effect != .off, size.width >= 10, size.height >= 10 else {
            if currentEffect != .off { configure(effect: .off, size: size) }
            return
        }
        if effect != currentEffect || abs(size.width - lastViewSize.width) > 20 || abs(size.height - lastViewSize.height) > 20 {
            configure(effect: effect, size: size)
        }

        let dt = CGFloat(min(max(rawDT, 0.001), 0.05))
        simTime += dt

        let interact = settings.weatherWakeEnabled && carActive
        let accumulate = settings.weatherAccumulationEnabled

        // Airborne weather follows the Porsche; cursor brushing only affects the road.
        let targetCarFlow: CGFloat = interact ? max(-110, min(110, carSpeedX * 0.55)) : 0
        smoothedCarFlow += (targetCarFlow - smoothedCarFlow) * min(1.0, dt * 3.0)

        let activeCount = targetCount(for: effect, intensity: settings.seasonalIntensity, lowPower: settings.lowPowerMode)
        let windBase = CGFloat(settings.seasonalWind) * 75.0 + smoothedCarFlow * 0.72
        let intensityF = Float(max(0.25, min(1.2, settings.seasonalIntensity + 0.25)))
        let roadY = max(2.0, carLocalY - 1.0)

        let beamStartX = carLocalX + headlightDir * (carLengthPt * 0.44)
        let beamEndX = beamStartX + headlightDir * max(40.0, headlightLenPt)
        let beamMinX = min(beamStartX, beamEndX)
        let beamMaxX = max(beamStartX, beamEndX)
        let beamCenterY = carLocalY + carLengthPt * 0.18 + carHopPt

        splashCooldown -= dt

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 1. Animate sunbeam shafts gently synced to the car's horizontal position & direction
        if effect == .sun {
            let dirBias = CGFloat(settings.lightingDirection) / 180.0 * 0.28
            let carTilt: CGFloat = interact
                ? (((carLocalX / max(1, size.width)) - 0.5) * 0.12 + headlightDir * 0.05)
                : 0
            for (i, rl) in rayLayers.enumerated() {
                rl.isHidden = false
                let sway = sin(simTime * (0.28 + CGFloat(i) * 0.09) + CGFloat(i) * 1.9) * 0.03
                let angle = -0.32 + dirBias + sway + carTilt + CGFloat(i - 1) * 0.04
                rl.setAffineTransform(CGAffineTransform(rotationAngle: angle))
                let pulse = 0.78 + 0.22 * sin(simTime * (0.55 + CGFloat(i) * 0.17) + CGFloat(i))
                rl.opacity = Float(0.11 + 0.09 * Double(settings.seasonalIntensity)) * Float(pulse)
            }
        }

        // 2. Update pooled falling/drifting particles
        for i in 0..<maxParticles {
            let layer = particleLayers[i]
            if i >= activeCount {
                if !layer.isHidden { layer.isHidden = true }
                continue
            }
            var p = particles[i]
            if !p.active {
                spawnParticle(&p, effect: effect, size: size, scatterY: true)
            }

            switch effect {
            case .snow:
                let flutter = sin(simTime * (1.2 + p.depth * 1.1) + p.phase) * (14.0 + p.depth * 16.0)
                p.x += (windBase * (0.45 + p.depth * 0.55) + flutter + p.vx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * 2.2)
                p.angle += p.spin * dt
            case .rain:
                let rainWind = windBase * 1.15 - 12.0
                p.vx = rainWind
                p.x += p.vx * dt
                p.y += p.vy * dt
                p.angle = atan2(p.vx, -p.vy) * 0.85
            case .fog:
                p.x += (p.vx + windBase * 0.28) * dt
                p.y += sin(simTime * 0.35 + p.phase) * 4.0 * dt
                let maxFogY = min(size.height * 0.34, 150)
                if p.y < 0 { p.y = 0 } else if p.y > maxFogY { p.y -= (p.y - maxFogY) * dt * 2.0 }
            case .sun:
                let drift = sin(simTime * 0.65 + p.phase) * 10.0
                p.x += (drift + windBase * 0.20 + p.vx) * dt
                p.y += (p.vy + cos(simTime * 0.5 + p.phase) * 4.0) * dt
                p.vx *= max(0, 1.0 - dt * 1.5)
            case .leaves:
                let sway = sin(simTime * (1.6 + p.depth * 0.9) + p.phase) * 38.0
                p.x += (windBase * 0.72 + sway + p.vx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * 1.9)
                p.angle += p.spin * dt
            case .blossoms:
                let sway = sin(simTime * (1.9 + p.depth * 1.1) + p.phase) * 32.0
                p.x += (windBase * 0.62 + sway + p.vx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * 2.1)
                p.angle += p.spin * dt
            case .off, .auto:
                break
            }

            // Car-only interactive slipstream wake & fog parting!
            if interact {
                let cdx = p.x - carLocalX
                let cdy = p.y - (carLocalY + carLengthPt * 0.20 + carHopPt)
                if effect == .fog {
                    let fogR = max(60.0, carLengthPt * 2.2)
                    if abs(cdx) < fogR && abs(cdy) < fogR * 0.9 {
                        let f = 1.0 - abs(cdx) / fogR
                        p.x += (cdx >= 0 ? 1 : -1) * f * 26.0 * dt
                    }
                } else if effect == .snow || effect == .leaves || effect == .blossoms {
                    let wakeR = max(44.0, carLengthPt * 1.55)
                    if abs(cdx) < wakeR && abs(cdy) < wakeR * 0.95 {
                        let wf = 1.0 - (abs(cdx) / wakeR)
                        let dir: CGFloat = carSpeedX >= 0 ? 1.0 : -1.0
                        // Swirl particles behind & slightly upward as the Porsche drives through!
                        p.vx += (-dir * min(180, max(35, abs(carSpeedX)))) * wf * dt * 2.6
                        p.y += (34.0 + carHopPt * 1.6) * wf * dt
                    }
                }
            }

            // Headlight beam illumination!
            var hlBoost: Float = 0.0
            if interact && headlightsOn && effect != .sun {
                if p.x >= beamMinX && p.x <= beamMaxX {
                    let dyBeam = abs(p.y - beamCenterY)
                    let progress = abs(p.x - beamStartX) / max(1.0, beamMaxX - beamStartX)
                    let halfH = 8.0 + progress * max(20.0, carLengthPt * 0.85)
                    if dyBeam < halfH {
                        hlBoost = Float((1.0 - dyBeam / halfH) * (1.0 - progress * 0.72)) * 0.50
                    }
                }
            }

            // Edge wrap & landing (deposits into capped buildup!)
            let marginX: CGFloat = (effect == .fog) ? p.size * 0.65 : 24.0
            if p.x < -marginX { p.x = size.width + marginX }
            else if p.x > size.width + marginX { p.x = -marginX }

            if effect == .sun {
                if p.y > size.height + 16 { p.y = -12; p.x = nextRand() * size.width }
                else if p.y < -16 { p.y = size.height + 12 }
            } else if effect != .fog && p.y <= roadY {
                if accumulate {
                    depositAccumulation(x: p.x, effect: effect, variant: p.variant, intensity: settings.seasonalIntensity)
                }
                if (effect == .rain || effect == .snow) && splashCooldown <= 0 {
                    emitSplash(x: p.x, y: roadY + 1, isSnow: effect == .snow)
                    splashCooldown = effect == .rain ? 0.06 : 0.18
                }
                spawnParticle(&p, effect: effect, size: size, scatterY: false)
            }

            // Rain hitting car roof creates a subtle splash
            if effect == .rain && interact && splashCooldown <= 0 {
                if abs(p.x - carLocalX) < carLengthPt * 0.48 && abs(p.y - (carLocalY + carLengthPt * 0.28 + carHopPt)) < 12 {
                    emitSplash(x: p.x, y: carLocalY + carLengthPt * 0.28 + carHopPt, vx: -smoothedCarFlow * 0.3, vy: 28, isSnow: false)
                    splashCooldown = 0.09
                }
            }

            particles[i] = p

            layer.isHidden = false
            if effect == .leaves {
                let flip = max(0.35, abs(cos(simTime * 2.2 + p.phase)))
                layer.bounds = CGRect(x: 0, y: 0, width: p.size, height: p.size * 0.68 * flip)
            } else if effect == .blossoms {
                let flip = max(0.4, abs(cos(simTime * 2.6 + p.phase)))
                layer.bounds = CGRect(x: 0, y: 0, width: p.size, height: p.size * 0.72 * flip)
            } else if effect == .rain {
                let streak = CGRect(x: 0, y: 0, width: 0.75 + p.depth * 1.65, height: p.size)
                if layer.bounds != streak { layer.bounds = streak }
            } else if effect == .fog {
                let breath = 0.96 + 0.04 * sin(simTime * 0.38 + p.phase)
                layer.bounds = CGRect(x: 0, y: 0, width: p.size * breath, height: p.size * 0.40)
            } else {
                let sprite = CGRect(x: 0, y: 0, width: p.size, height: p.size)
                if layer.bounds != sprite { layer.bounds = sprite }
            }
            layer.position = CGPoint(x: p.x, y: p.y)
            layer.setAffineTransform(p.angle == 0 ? .identity : CGAffineTransform(rotationAngle: p.angle))

            let baseOp = p.baseOpacity * (effect == .fog ? (0.65 + 0.55 * settings.seasonalIntensity) : intensityF)
            let shimmer: Float = (effect == .snow || effect == .sun)
                ? Float(0.86 + 0.14 * sin(simTime * 1.3 + p.phase)) : 1
            layer.opacity = min(0.95, baseOp * shimmer + hlBoost)
        }

        if previousWindowOrigin != windowOrigin { previousCursor = nil }
        previousWindowOrigin = windowOrigin
        if accumulate && settings.cursorBuildupEnabled {
            brushGround(cursor: cursorLocal, roadY: roadY, effect: effect, dt: dt, width: size.width)
        } else {
            previousCursor = nil
        }

        // 3. Update capped ground buildup (puddles / snow drifts / leaf piles / petal drifts)
        let evapRate: CGFloat = (effect == .rain) ? 0.022 : 0.008 // Puddles slowly dry, snow/leaves linger nicely
        for i in 0..<maxAccum {
            let al = accumLayers[i]
            var acc = accums[i]
            if !accumulate || !acc.active {
                if !al.isHidden { al.isHidden = true }
                if !accumulate { accums[i].active = false }
                continue
            }

            acc.plowCooldown -= dt
            acc.amount -= evapRate * dt
            if acc.amount <= 0.04 {
                acc.active = false
                accums[i] = acc
                al.isHidden = true
                continue
            }

            // Car drives through buildup -> plow snow puff / puddle tire splash / scatter leaves!
            if interact && carHopPt < 3.0 && abs(carSpeedX) > 12.0 && acc.plowCooldown <= 0 {
                let hitDist = max(14.0, carLengthPt * 0.45 + acc.width * 0.35)
                if abs(acc.x - carLocalX) < hitDist {
                    let dir: CGFloat = carSpeedX >= 0 ? 1.0 : -1.0
                    acc.plowCooldown = 0.28
                    if effect == .rain {
                        // Tire spray off wet puddle!
                        emitSplash(x: acc.x - dir * 6, y: roadY + 2, vx: -dir * 42, vy: 34, isSnow: false, isMist: true)
                        acc.amount = max(0.08, acc.amount - 0.14)
                    } else if effect == .snow {
                        // Plow snow mound slightly & puff snow up behind tires!
                        emitSplash(x: acc.x - dir * 8, y: roadY + 2, vx: -dir * 38, vy: 30, isSnow: true, isMist: true)
                        acc.amount = max(0.08, acc.amount - 0.22)
                    } else {
                        // Scatter leaf / petal pile gently!
                        emitSplash(x: acc.x - dir * 6, y: roadY + 2, vx: -dir * 44, vy: 38, isSnow: false, isMist: true)
                        acc.amount = max(0.06, acc.amount - 0.26)
                    }
                }
            }

            accums[i] = acc
            al.isHidden = false
            let a = min(1.0, acc.amount)

            switch effect {
            case .snow:
                let w = acc.width * (1.0 + a * 1.15)
                let h = 4.0 + a * 7.5 // Soft organic snow drift capped gently ~11.5 pt
                al.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                al.position = CGPoint(x: acc.x, y: roadY - 2.0)
                al.opacity = Float(0.45 + a * 0.45)
            case .rain:
                let w = acc.width * (1.05 + a * 1.25)
                let h = 3.2 + a * 3.8 // Feathered glossy water puddle
                al.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                al.position = CGPoint(x: acc.x, y: roadY - 2.6)
                al.opacity = Float(0.32 + a * 0.44)
            case .leaves:
                let w = acc.width * (1.05 + a * 1.05)
                let h = 5.0 + a * 7.0
                al.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                al.position = CGPoint(x: acc.x, y: roadY - 2.0)
                al.opacity = Float(0.62 + a * 0.34)
            case .blossoms:
                let w = acc.width * (1.0 + a * 1.0)
                let h = 4.2 + a * 6.0
                al.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                al.position = CGPoint(x: acc.x, y: roadY - 2.0)
                al.opacity = Float(0.54 + a * 0.38)
            default:
                al.isHidden = true
            }
        }

        // 4. Update pooled splash ripples & tire spray puffs
        for i in 0..<maxSplashes {
            let sl = splashLayers[i]
            var sp = splashes[i]
            if !sp.active {
                if !sl.isHidden { sl.isHidden = true }
                continue
            }
            sp.age += dt
            if sp.age >= sp.life {
                sp.active = false
                splashes[i] = sp
                sl.isHidden = true
                continue
            }
            sp.x += sp.vx * dt
            sp.y += sp.vy * dt
            if sp.isMist { sp.vy -= 110 * dt }
            splashes[i] = sp
            let t = sp.age / sp.life
            sl.isHidden = false
            if sp.isMist {
                if effect == .snow {
                    sl.backgroundColor = NSColor(srgbRed: 0.94, green: 0.97, blue: 1.0, alpha: 1.0).cgColor
                } else if effect == .rain {
                    sl.backgroundColor = NSColor(srgbRed: 0.76, green: 0.88, blue: 1.0, alpha: 1.0).cgColor
                } else if effect == .leaves {
                    sl.backgroundColor = NSColor(srgbRed: 0.86, green: 0.48, blue: 0.18, alpha: 1.0).cgColor
                } else {
                    sl.backgroundColor = NSColor(srgbRed: 0.98, green: 0.76, blue: 0.84, alpha: 1.0).cgColor
                }
                let r = sp.size * (0.7 + t * 0.9)
                sl.bounds = CGRect(x: 0, y: 0, width: r, height: r)
                sl.cornerRadius = r * 0.5
                sl.position = CGPoint(x: sp.x, y: sp.y)
                sl.opacity = Float((1.0 - t) * 0.58)
            } else {
                sl.backgroundColor = NSColor(srgbRed: 0.84, green: 0.91, blue: 1.0, alpha: 1.0).cgColor
                let w = sp.size * (0.5 + t * 1.6)
                let h = max(1.2, 2.2 * (1.0 - t * 0.6))
                sl.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                sl.cornerRadius = h * 0.5
                sl.position = CGPoint(x: sp.x, y: sp.y + sin(t * .pi) * 2.5)
                sl.opacity = Float((1.0 - t) * 0.48 * CGFloat(settings.seasonalIntensity))
            }
        }

        CATransaction.commit()
    }

    private var cachedAccumSprites: [SeasonalEffect: [CGImage]] = [:]

    private func accumSpritesFor(_ effect: SeasonalEffect) -> [CGImage] {
        if let hit = cachedAccumSprites[effect] { return hit }
        let out: [CGImage]
        switch effect {
        case .snow:
            out = [makeSnowDriftSprite()]
        case .rain:
            out = [makePuddleSprite()]
        case .leaves:
            out = [makeLeafPileSprite(seed: 0), makeLeafPileSprite(seed: 1)]
        case .blossoms:
            out = [makePetalPileSprite()]
        default:
            out = []
        }
        cachedAccumSprites[effect] = out
        return out
    }

    private func makeSnowDriftSprite() -> CGImage {
        let w = 128, h = 40
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let y = 1.0 - (CGFloat(py) + 0.5) / CGFloat(h) // 0 bottom, 1 top (CG bitmap buffer is top-down)
            for px in 0..<w {
                let x = (CGFloat(px) + 0.5) / CGFloat(w) * 2.0 - 1.0
                let env = max(0.0, 1.0 - x * x)
                let bump = 0.80 + 0.16 * cos(x * 3.8) + 0.08 * sin(x * 7.2)
                let maxH = pow(env, 0.72) * bump
                if y > maxH { continue }
                let edgeSoft = min(1.0, (maxH - y) / 0.24)
                let baseFade = min(1.0, y / 0.16)
                let a = min(1.0, edgeSoft * baseFade * 0.94)
                let shade = 0.86 + 0.14 * (y / max(0.01, maxH))
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, 0.93 * shade * a * 255))
                buf[idx + 1] = UInt8(min(255, 0.96 * shade * a * 255))
                buf[idx + 2] = UInt8(min(255, 1.00 * shade * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makePuddleSprite() -> CGImage {
        let w = 160, h = 28
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let ny = ((CGFloat(py) + 0.5) / CGFloat(h)) * 2.0 - 1.0
            for px in 0..<w {
                let nx = ((CGFloat(px) + 0.5) / CGFloat(w)) * 2.0 - 1.0
                // Uneven water outline with a soft sky reflection and thin,
                // layered specular streaks rather than a perfectly flat oval.
                let edge = 1.0 + 0.07 * sin(nx * 11 + ny * 3) + 0.035 * cos(nx * 21)
                let d = sqrt(nx * nx + ny * ny) / edge
                if d >= 1.0 { continue }
                let a = pow(1.0 - d * d, 1.25) * 0.88
                let reflectedLine = exp(-pow((ny - 0.19 - 0.07 * sin(nx * 8)) * 9, 2))
                let sheen = max(0, 1 - abs(nx)) * (0.31 * reflectedLine + 0.07)
                let r = min(1.0, 0.28 + sheen * 0.65)
                let g = min(1.0, 0.44 + sheen * 0.72)
                let b = min(1.0, 0.68 + sheen * 0.60)
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, r * a * 255))
                buf[idx + 1] = UInt8(min(255, g * a * 255))
                buf[idx + 2] = UInt8(min(255, b * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makeLeafPileSprite(seed: Int) -> CGImage {
        let w = 64, h = 24
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        let palette: [(CGFloat, CGFloat, CGFloat)] = seed == 0
            ? [(0.74, 0.22, 0.14), (0.86, 0.42, 0.14), (0.90, 0.62, 0.18), (0.82, 0.32, 0.12), (0.92, 0.68, 0.22)]
            : [(0.88, 0.56, 0.16), (0.76, 0.26, 0.14), (0.84, 0.38, 0.14), (0.70, 0.19, 0.15), (0.90, 0.66, 0.20)]
        let specs: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (18, 5, 18, 9, -0.18), (44, 5, 17, 9, 0.22), (31, 7, 20, 10, 0.06),
            (25, 10, 16, 8, -0.28), (38, 9, 15, 8, 0.32)
        ]
        for (i, sp) in specs.enumerated() {
            let c = palette[i % palette.count]
            ctx.saveGState()
            ctx.translateBy(x: sp.0, y: sp.1)
            ctx.rotate(by: sp.4)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -sp.2 * 0.5, y: 0))
            p.addQuadCurve(to: CGPoint(x: sp.2 * 0.5, y: 0), control: CGPoint(x: 0, y: sp.3))
            p.addQuadCurve(to: CGPoint(x: -sp.2 * 0.5, y: 0), control: CGPoint(x: 0, y: -sp.3 * 0.65))
            p.closeSubpath()
            ctx.addPath(p)
            ctx.setFillColor(CGColor(colorSpace: cs, components: [c.0, c.1, c.2, 0.94])!)
            ctx.fillPath()
            ctx.restoreGState()
        }
        return ctx.makeImage()!
    }

    private func makePetalPileSprite() -> CGImage {
        let w = 60, h = 20
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        let specs: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (18, 5, 16, 9, 0.99, 0.78), (42, 5, 15, 8, 0.96, 0.66),
            (30, 7, 18, 9, 0.99, 0.82), (26, 10, 13, 7, 0.97, 0.72), (35, 9, 13, 7, 0.99, 0.80)
        ]
        for sp in specs {
            ctx.setFillColor(CGColor(colorSpace: cs, components: [sp.4, sp.5, 0.85, 0.90])!)
            ctx.fillEllipse(in: CGRect(x: sp.0 - sp.2 * 0.5, y: sp.1 - sp.3 * 0.5, width: sp.2, height: sp.3))
        }
        return ctx.makeImage()!
    }

    // MARK: - Cached Lightweight Sprite Generators (generated once per effect)
    private func spritesFor(_ effect: SeasonalEffect) -> [CGImage] {
        if let hit = cachedSprites[effect] { return hit }
        let out: [CGImage]
        switch effect {
        case .snow:
            out = [makeSnowSprite(softness: 0.82), makeSnowSprite(softness: 0.55)]
        case .rain:
            out = [makeRainSprite()]
        case .fog:
            out = [makeFogSprite()]
        case .sun:
            out = [makeDustMoteSprite()]
        case .leaves:
            out = [
                makeLeafSprite(rgb: (0.86, 0.42, 0.14)),
                makeLeafSprite(rgb: (0.76, 0.22, 0.16)),
                makeLeafSprite(rgb: (0.90, 0.64, 0.18)),
            ]
        case .blossoms:
            out = [
                makePetalSprite(rgb: (0.99, 0.80, 0.86)),
                makePetalSprite(rgb: (0.97, 0.68, 0.78)),
            ]
        case .off, .auto:
            out = []
        }
        cachedSprites[effect] = out
        return out
    }

    private func makeSnowSprite(softness: CGFloat) -> CGImage {
        let sz = 48
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: sz, height: sz, bitsPerComponent: 8, bytesPerRow: sz * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: sz * sz * 4)
        let c = CGFloat(sz) * 0.5
        for py in 0..<sz {
            for px in 0..<sz {
                let dx = (CGFloat(px) + 0.5 - c) / c
                let dy = (CGFloat(py) + 0.5 - c) / c
                let d = sqrt(dx * dx + dy * dy)
                if d >= 1.0 { continue }
                let radial = pow(1.0 - d, 1.35 + softness)
                let core = d < 0.26 ? (1.0 - d / 0.26) * 0.35 : 0.0
                // Subtle six-arm crystalline detail in the sharper foreground
                // texture; the softer variant remains atmospheric at small sizes.
                let arm = pow(abs(cos(atan2(dy, dx) * 3.0)), 14)
                let crystal = arm * pow(1 - d, 1.1) * (1 - softness) * 0.85
                let a = min(1.0, radial + core + crystal)
                let idx = (py * sz + px) * 4
                buf[idx + 0] = UInt8(min(255, 0.94 * a * 255))
                buf[idx + 1] = UInt8(min(255, 0.97 * a * 255))
                buf[idx + 2] = UInt8(min(255, 1.00 * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makeRainSprite() -> CGImage {
        let w = 12, h = 72
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let v = (CGFloat(py) + 0.5) / CGFloat(h)
            let vFade = pow(1.0 - v, 1.10) * min(1.0, v / 0.09)
            for px in 0..<w {
                let u = ((CGFloat(px) + 0.5) / CGFloat(w)) * 2.0 - 1.0
                let core = pow(max(0.0, 1.0 - u * u), 2.8)
                let halo = max(0.0, 1.0 - abs(u)) * 0.23
                let a = min(1.0, vFade * (core + halo) * 0.95)
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, 0.78 * a * 255))
                buf[idx + 1] = UInt8(min(255, 0.88 * a * 255))
                buf[idx + 2] = UInt8(min(255, 1.00 * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makeFogSprite() -> CGImage {
        let w = 192, h = 96
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let ny = ((CGFloat(py) + 0.5) / CGFloat(h)) * 2.0 - 1.0
            for px in 0..<w {
                let nx = ((CGFloat(px) + 0.5) / CGFloat(w)) * 2.0 - 1.0
                let d = sqrt(nx * nx + ny * ny)
                if d >= 1.0 { continue }
                // Overlapping soft wisps are cached once, not recomputed per frame.
                let wisp = 0.72 + 0.13 * sin(nx * 12 + ny * 7)
                    + 0.10 * cos(nx * 19 - ny * 9) + 0.05 * sin(nx * 27 + ny * 15)
                let a = pow(1.0 - d * d, 1.95) * wisp * 0.90
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, 0.84 * a * 255))
                buf[idx + 1] = UInt8(min(255, 0.89 * a * 255))
                buf[idx + 2] = UInt8(min(255, 0.94 * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makeSunRayCGImage() -> CGImage {
        let w = 128, h = 128
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let v = (CGFloat(py) + 0.5) / CGFloat(h)
            let vFade = pow(v, 1.35)
            for px in 0..<w {
                let nx = ((CGFloat(px) + 0.5) / CGFloat(w)) * 2.0 - 1.0
                let hMask = max(0.0, pow(1.0 - nx * nx, 2.2))
                let a = min(1.0, vFade * hMask)
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, 1.00 * a * 255))
                buf[idx + 1] = UInt8(min(255, 0.88 * a * 255))
                buf[idx + 2] = UInt8(min(255, 0.58 * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makeDustMoteSprite() -> CGImage {
        let sz = 24
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: sz, height: sz, bitsPerComponent: 8, bytesPerRow: sz * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: sz * sz * 4)
        let c = CGFloat(sz) * 0.5
        for py in 0..<sz {
            for px in 0..<sz {
                let dx = (CGFloat(px) + 0.5 - c) / c
                let dy = (CGFloat(py) + 0.5 - c) / c
                let d = sqrt(dx * dx + dy * dy)
                if d >= 1.0 { continue }
                let a = pow(1.0 - d, 2.0)
                let idx = (py * sz + px) * 4
                buf[idx + 0] = UInt8(min(255, 1.00 * a * 255))
                buf[idx + 1] = UInt8(min(255, 0.90 * a * 255))
                buf[idx + 2] = UInt8(min(255, 0.62 * a * 255))
                buf[idx + 3] = UInt8(min(255, a * 255))
            }
        }
        buf.withUnsafeBytes { if let dst = ctx.data { memcpy(dst, $0.baseAddress!, buf.count) } }
        return ctx.makeImage()!
    }

    private func makeLeafSprite(rgb: (CGFloat, CGFloat, CGFloat)) -> CGImage {
        let w = 28, h = 20
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 2, y: 10))
        path.addQuadCurve(to: CGPoint(x: 26, y: 10), control: CGPoint(x: 13, y: 19))
        path.addQuadCurve(to: CGPoint(x: 2, y: 10), control: CGPoint(x: 13, y: 1))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(colorSpace: cs, components: [rgb.0, rgb.1, rgb.2, 0.96])!)
        ctx.fillPath()
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [rgb.0 * 0.62, rgb.1 * 0.56, rgb.2 * 0.50, 0.65])!)
        ctx.setLineWidth(1.2)
        ctx.move(to: CGPoint(x: 2, y: 10))
        ctx.addLine(to: CGPoint(x: 22, y: 10))
        ctx.strokePath()
        return ctx.makeImage()!
    }

    private func makePetalSprite(rgb: (CGFloat, CGFloat, CGFloat)) -> CGImage {
        let sz = 24
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: sz, height: sz, bitsPerComponent: 8, bytesPerRow: sz * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: sz, height: sz))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 4, y: 12))
        path.addCurve(to: CGPoint(x: 21, y: 14), control1: CGPoint(x: 9, y: 22), control2: CGPoint(x: 19, y: 22))
        path.addQuadCurve(to: CGPoint(x: 17, y: 11), control: CGPoint(x: 19, y: 12))
        path.addCurve(to: CGPoint(x: 4, y: 12), control1: CGPoint(x: 18, y: 4), control2: CGPoint(x: 8, y: 3))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(colorSpace: cs, components: [rgb.0, rgb.1, rgb.2, 0.94])!)
        ctx.fillPath()
        return ctx.makeImage()!
    }
}
