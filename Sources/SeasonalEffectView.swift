import AppKit
import QuartzCore

/// Ultra-lightweight interactive seasonal overlay powered purely by pooled CALayers.
/// - Zero drawRect, zero Metal shaders, zero CALayer.mask, zero per-frame allocations!
/// - Tiny cached CGImage sprites shared across all particles (1–2 MB RAM total)
/// - Automatically halves particle counts in macOS Low Power Mode
/// - 100% click-through interactivity via NSEvent.mouseLocation (no extra permissions):
///     * Cursor brush/repel + fast-swipe wind gusts
///     * Porsche slipstream wake (lifts/swirls nearby snow, leaves, petals, kicks rain splashes)
///     * Headlight beam illumination (particles brighten inside the car's forward beam)
final class SeasonalEffectView: NSView {
    private struct Particle {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var size: CGFloat = 8
        var depth: CGFloat = 0.5      // 0 = far, 1 = near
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
        var age: CGFloat = 0
        var life: CGFloat = 0.4
        var size: CGFloat = 6
        var active: Bool = false
    }

    private let maxParticles = 64
    private let maxSplashes = 10
    private let beamRayCount = 3

    private var particleLayers: [CALayer] = []
    private var splashLayers: [CALayer] = []
    private var rayLayers: [CALayer] = []

    private var particles: [Particle] = []
    private var splashes: [Splash] = []

    private var currentEffect: SeasonalEffect = .off
    private var cachedSprites: [SeasonalEffect: [CGImage]] = [:]
    private var rngState: UInt64 = 0x5E450179A11

    // Interactive state (cursor velocity + decaying swipe gust)
    private var hasLastMouse = false
    private var lastMouseScreen: CGPoint = .zero
    private var mouseLocal: CGPoint = CGPoint(x: -9999, y: -9999)
    private var mouseVel: CGPoint = .zero
    private var gustVel: CGFloat = 0
    private var simTime: CGFloat = 0
    private var splashCooldown: CGFloat = 0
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

        // 2. Main pooled particle layers (reused across every effect!)
        for _ in 0..<maxParticles {
            let l = CALayer()
            l.isHidden = true
            l.minificationFilter = .linear
            l.magnificationFilter = .linear
            root.addSublayer(l)
            particleLayers.append(l)
        }

        // 3. Pooled splash / settling snow specks right along the road line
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
        let sizeChanged = abs(size.width - lastViewSize.width) > 20 || abs(size.height - lastViewSize.height) > 20
        lastViewSize = size
        guard effect != currentEffect || sizeChanged else { return }
        currentEffect = effect

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for l in rayLayers { l.isHidden = true }
        for l in splashLayers { l.isHidden = true }
        for i in 0..<maxSplashes { splashes[i].active = false }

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
            let rayImg = makeSunRayCGImage()
            for (i, rl) in rayLayers.enumerated() {
                rl.contents = rayImg
                rl.isHidden = false
                let frac = CGFloat(0.24 + CGFloat(i) * 0.28)
                rl.bounds = CGRect(x: 0, y: 0, width: max(120, size.width * (0.17 + CGFloat(i % 2) * 0.08)), height: size.height * 1.45)
                rl.position = CGPoint(x: size.width * frac, y: size.height + 24)
            }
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

    private func spawnParticle(_ p: inout Particle, effect: SeasonalEffect, size: CGSize, scatterY: Bool) {
        let w = max(60, size.width)
        let h = max(60, size.height)
        p.x = nextRand() * w
        p.y = scatterY ? (nextRand() * h) : (h + 10 + nextRand() * 26)
        p.angle = nextRand() * CGFloat.pi * 2.0
        p.active = true

        switch effect {
        case .snow:
            p.size = 4.0 + p.depth * 8.0
            p.vx = (nextRand() - 0.5) * 14.0
            p.vy = -(22.0 + p.depth * 36.0)
            p.spin = (nextRand() - 0.5) * 0.8
            p.baseOpacity = Float(0.32 + p.depth * 0.52)
        case .rain:
            p.size = 16.0 + p.depth * 18.0
            p.vx = -20.0
            p.vy = -(360.0 + p.depth * 240.0)
            p.spin = 0
            p.baseOpacity = Float(0.22 + p.depth * 0.36)
        case .fog:
            p.size = max(180, w * (0.34 + p.depth * 0.22))
            p.y = 8 + nextRand() * min(h * 0.26, 120)
            p.vx = (nextRand() > 0.5 ? 1 : -1) * (8.0 + p.depth * 10.0)
            p.vy = 0
            p.spin = 0
            p.angle = 0
            p.baseOpacity = Float(0.08 + p.depth * 0.07)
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
            p.vx = (nextRand() - 0.5) * 20.0
            p.vy = -(32.0 + p.depth * 34.0)
            p.spin = (nextRand() - 0.5) * 2.8
            p.baseOpacity = Float(0.55 + p.depth * 0.35)
        case .blossoms:
            p.size = 8.0 + p.depth * 7.5
            p.vx = (nextRand() - 0.5) * 18.0
            p.vy = -(24.0 + p.depth * 28.0)
            p.spin = (nextRand() - 0.5) * 2.4
            p.baseOpacity = Float(0.45 + p.depth * 0.42)
        case .off, .auto:
            p.active = false
        }
    }

    private func emitSplash(x: CGFloat, y: CGFloat, isSnow: Bool) {
        guard let idx = splashes.firstIndex(where: { !$0.active }) else { return }
        splashes[idx] = Splash(
            x: x,
            y: y,
            age: 0,
            life: isSnow ? (1.4 + nextRand() * 1.4) : (0.20 + nextRand() * 0.14),
            size: isSnow ? (3.0 + nextRand() * 3.5) : (5.0 + nextRand() * 5.0),
            active: true
        )
    }

    /// Lightweight per-frame particle update (called from OverlayController's single timer tick).
    func step(
        dt rawDT: Float,
        settings: GraphicsSettings,
        windowOrigin: CGPoint,
        carLocalX: CGFloat,
        carLocalY: CGFloat,
        carSpeedX: CGFloat,
        carLengthPt: CGFloat,
        carHopPt: CGFloat,
        headlightsOn: Bool,
        headlightDir: CGFloat,
        headlightLenPt: CGFloat,
        mouseScreen: CGPoint? = nil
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

        // 1. Read cursor location cleanly without any event tap or permissions
        if settings.seasonalInteractive {
            let ms = mouseScreen ?? NSEvent.mouseLocation
            if hasLastMouse {
                let rawVX = (ms.x - lastMouseScreen.x) / dt
                let rawVY = (ms.y - lastMouseScreen.y) / dt
                let clampedVX = max(-900, min(900, rawVX))
                let clampedVY = max(-900, min(900, rawVY))
                mouseVel.x += (clampedVX - mouseVel.x) * min(1.0, dt * 12.0)
                mouseVel.y += (clampedVY - mouseVel.y) * min(1.0, dt * 12.0)
                // Fast horizontal mouse swipe triggers a playful gust!
                if abs(rawVX) > 420 {
                    gustVel = max(-240, min(240, gustVel + rawVX * 0.10 * dt * 6.0))
                }
            }
            hasLastMouse = true
            lastMouseScreen = ms
            mouseLocal = CGPoint(x: ms.x - windowOrigin.x, y: ms.y - windowOrigin.y)
        } else {
            mouseLocal = CGPoint(x: -9999, y: -9999)
            mouseVel = .zero
        }
        gustVel *= max(0.0, 1.0 - dt * 1.6)

        let activeCount = targetCount(for: effect, intensity: settings.seasonalIntensity, lowPower: settings.lowPowerMode)
        let windBase = CGFloat(settings.seasonalWind) * 95.0 + gustVel
        let intensityF = Float(max(0.25, min(1.2, settings.seasonalIntensity + 0.25)))
        let roadY = max(2.0, carLocalY)

        let beamStartX = carLocalX + headlightDir * (carLengthPt * 0.44)
        let beamEndX = beamStartX + headlightDir * max(40.0, headlightLenPt)
        let beamMinX = min(beamStartX, beamEndX)
        let beamMaxX = max(beamStartX, beamEndX)
        let beamCenterY = carLocalY + carLengthPt * 0.18 + carHopPt
        let interact = settings.seasonalInteractive

        splashCooldown -= dt

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // Animate sunbeam shafts gently (only 3 layers)
        if effect == .sun {
            let dirBias = CGFloat(settings.lightingDirection) / 180.0 * 0.35
            let cursorTilt: CGFloat = (interact && mouseLocal.x >= 0 && mouseLocal.x <= size.width)
                ? ((mouseLocal.x / max(1, size.width)) - 0.5) * 0.08
                : 0
            for (i, rl) in rayLayers.enumerated() {
                rl.isHidden = false
                let sway = sin(simTime * (0.28 + CGFloat(i) * 0.09) + CGFloat(i) * 1.9) * 0.035
                let angle = -0.34 + dirBias + sway + cursorTilt + CGFloat(i - 1) * 0.04
                rl.setAffineTransform(CGAffineTransform(rotationAngle: angle))
                let pulse = 0.78 + 0.22 * sin(simTime * (0.55 + CGFloat(i) * 0.17) + CGFloat(i))
                rl.opacity = Float(0.11 + 0.09 * Double(settings.seasonalIntensity)) * Float(pulse)
            }
        }

        // Update pooled particles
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

            // Natural motion by effect
            switch effect {
            case .snow:
                let flutter = sin(simTime * (1.2 + p.depth * 1.1) + p.phase) * (16.0 + p.depth * 18.0)
                p.x += (windBase * (0.45 + p.depth * 0.55) + flutter + p.vx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * 2.2)
                p.angle += p.spin * dt
            case .rain:
                let rainWind = windBase * 1.35 - 18.0
                p.vx = rainWind
                p.x += p.vx * dt
                p.y += p.vy * dt
                p.angle = atan2(p.vx, -p.vy) * 0.85
            case .fog:
                p.x += (p.vx + windBase * 0.25) * dt
                p.y += sin(simTime * 0.35 + p.phase) * 4.5 * dt
                // Keep hugging lower area
                let maxFogY = min(size.height * 0.38, 165)
                if p.y < 0 { p.y = 0 } else if p.y > maxFogY { p.y -= (p.y - maxFogY) * dt * 2.0 }
            case .sun:
                let drift = sin(simTime * 0.65 + p.phase) * 10.0
                p.x += (drift + windBase * 0.14 + p.vx) * dt
                p.y += (p.vy + cos(simTime * 0.5 + p.phase) * 4.0) * dt
                p.vx *= max(0, 1.0 - dt * 1.5)
            case .leaves:
                let sway = sin(simTime * (1.6 + p.depth * 0.9) + p.phase) * 42.0
                p.x += (windBase * 0.72 + sway + p.vx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * 1.9)
                p.angle += p.spin * dt
            case .blossoms:
                let sway = sin(simTime * (1.9 + p.depth * 1.1) + p.phase) * 34.0
                p.x += (windBase * 0.62 + sway + p.vx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * 2.1)
                p.angle += p.spin * dt
            case .off, .auto:
                break
            }

            // Interactive forces (mouse brush + Porsche wake)
            if interact {
                // Cursor repulsion/swirl
                let dx = p.x - mouseLocal.x
                let dy = p.y - mouseLocal.y
                let distSq = dx * dx + dy * dy
                let radius: CGFloat = (effect == .fog) ? 140.0 : 80.0
                if distSq < radius * radius && distSq > 1.0 {
                    let dist = sqrt(distSq)
                    let f = (1.0 - dist / radius)
                    if effect == .fog {
                        p.x += (dx / dist) * f * 58.0 * dt
                    } else if effect == .rain {
                        p.x += (dx / dist) * f * 120.0 * dt
                    } else {
                        p.vx += ((dx / dist) * 145.0 + mouseVel.x * 0.16) * f * dt * 4.2
                        p.y += ((dy / dist) * 48.0 + mouseVel.y * 0.06) * f * dt * 2.4
                    }
                }

                // Porsche slipstream wake (kicks up nearby snow/leaves/blossoms!)
                if effect == .snow || effect == .leaves || effect == .blossoms {
                    let cdx = p.x - carLocalX
                    let cdy = p.y - (carLocalY + carLengthPt * 0.20 + carHopPt)
                    let wakeR = max(40.0, carLengthPt * 1.35)
                    if abs(cdx) < wakeR && abs(cdy) < wakeR * 0.85 {
                        let wf = 1.0 - (abs(cdx) / wakeR)
                        let liftDir: CGFloat = (abs(carSpeedX) > 15 ? -1.0 : 0.0) * (carSpeedX >= 0 ? 1.0 : -1.0)
                        p.vx += liftDir * min(160, abs(carSpeedX)) * wf * dt * 2.4
                        p.y += (26.0 + carHopPt * 1.5) * wf * dt
                    }
                }
            }

            // Headlight illumination boost!
            var hlBoost: Float = 0.0
            if interact && headlightsOn && effect != .sun {
                if p.x >= beamMinX && p.x <= beamMaxX {
                    let dyBeam = abs(p.y - beamCenterY)
                    let progress = abs(p.x - beamStartX) / max(1.0, beamMaxX - beamStartX)
                    let halfH = 8.0 + progress * max(20.0, carLengthPt * 0.85)
                    if dyBeam < halfH {
                        hlBoost = Float((1.0 - dyBeam / halfH) * (1.0 - progress * 0.72)) * 0.48
                    }
                }
            }

            // Wrap & recycle cleanly at edges
            let marginX: CGFloat = (effect == .fog) ? p.size * 0.65 : 24.0
            if p.x < -marginX { p.x = size.width + marginX }
            else if p.x > size.width + marginX { p.x = -marginX }

            if effect == .sun {
                if p.y > size.height + 16 { p.y = -12; p.x = nextRand() * size.width }
                else if p.y < -16 { p.y = size.height + 12 }
            } else if effect != .fog && p.y <= roadY - 2 {
                if (effect == .rain || effect == .snow) && splashCooldown <= 0 {
                    emitSplash(x: p.x, y: roadY, isSnow: effect == .snow)
                    splashCooldown = effect == .rain ? 0.055 : 0.16
                }
                spawnParticle(&p, effect: effect, size: size, scatterY: false)
            }

            // Rain splashes near Porsche roof when hitting car zone
            if effect == .rain && interact && splashCooldown <= 0 {
                if abs(p.x - carLocalX) < carLengthPt * 0.48 && abs(p.y - (carLocalY + carLengthPt * 0.28 + carHopPt)) < 12 {
                    emitSplash(x: p.x, y: carLocalY + carLengthPt * 0.28 + carHopPt, isSnow: false)
                    splashCooldown = 0.09
                }
            }

            particles[i] = p

            // Commit lightweight CALayer transform + opacity
            layer.isHidden = false
            if effect == .leaves {
                let flip = max(0.35, abs(cos(simTime * 2.2 + p.phase)))
                layer.bounds = CGRect(x: 0, y: 0, width: p.size, height: p.size * 0.68 * flip)
            } else if effect == .blossoms {
                let flip = max(0.4, abs(cos(simTime * 2.6 + p.phase)))
                layer.bounds = CGRect(x: 0, y: 0, width: p.size, height: p.size * 0.72 * flip)
            }
            layer.position = CGPoint(x: p.x, y: p.y)
            layer.setAffineTransform(p.angle == 0 ? .identity : CGAffineTransform(rotationAngle: p.angle))

            let baseOp = p.baseOpacity * (effect == .fog ? (0.65 + 0.55 * settings.seasonalIntensity) : intensityF)
            let fogFade: Float = (effect == .fog && interact && abs(p.x - mouseLocal.x) < 130 && abs(p.y - mouseLocal.y) < 90) ? 0.55 : 1.0
            layer.opacity = min(0.95, baseOp * fogFade + hlBoost)
        }

        // Update pooled road splash / settling snow specks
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
            splashes[i] = sp
            let t = sp.age / sp.life
            sl.isHidden = false
            if effect == .snow {
                sl.backgroundColor = NSColor(srgbRed: 0.94, green: 0.97, blue: 1.0, alpha: 1.0).cgColor
                let r = sp.size * (0.85 + 0.25 * (1.0 - t))
                sl.bounds = CGRect(x: 0, y: 0, width: r * 1.4, height: r * 0.75)
                sl.cornerRadius = r * 0.375
                sl.position = CGPoint(x: sp.x, y: sp.y)
                sl.opacity = Float(sin(t * .pi) * 0.55 * CGFloat(settings.seasonalIntensity))
            } else {
                sl.backgroundColor = NSColor(srgbRed: 0.84, green: 0.91, blue: 1.0, alpha: 1.0).cgColor
                let w = sp.size * (0.5 + t * 1.6)
                let h = max(1.2, 2.4 * (1.0 - t * 0.6))
                sl.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                sl.cornerRadius = h * 0.5
                sl.position = CGPoint(x: sp.x, y: sp.y + sin(t * .pi) * 2.5)
                sl.opacity = Float((1.0 - t) * 0.50 * CGFloat(settings.seasonalIntensity))
            }
        }

        CATransaction.commit()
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
                makeLeafSprite(rgb: (0.86, 0.42, 0.14)), // Burnt orange
                makeLeafSprite(rgb: (0.76, 0.22, 0.16)), // Maple crimson
                makeLeafSprite(rgb: (0.90, 0.64, 0.18)), // Golden ochre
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
        let sz = 32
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
                let a = min(1.0, radial + core)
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
        let w = 6, h = 36
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let v = (CGFloat(py) + 0.5) / CGFloat(h) // 0 bottom (head), 1 top (tail)
            let vFade = pow(1.0 - v, 0.9) * min(1.0, v / 0.14)
            for px in 0..<w {
                let u = ((CGFloat(px) + 0.5) / CGFloat(w)) * 2.0 - 1.0
                let hMask = max(0.0, 1.0 - u * u)
                let a = min(1.0, vFade * hMask * 0.95)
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
        let w = 128, h = 64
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
                let a = pow(1.0 - d * d, 2.2) * 0.85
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
            let v = (CGFloat(py) + 0.5) / CGFloat(h) // 0 bottom, 1 top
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
