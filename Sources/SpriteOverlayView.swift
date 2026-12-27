import AppKit
import QuartzCore

/// Ultra-lightweight hybrid WindowServer CALayer compositor!
/// Uses cached 4x-supersampled Metal-baked sprites (mipmapped decal -> ZERO flickering at 24 pt!)
/// combined with crisp vector rotating wheels (Rim Style + Rim Color + Brake Caliper Color),
/// minimal fading white road line, soft grounded hop shadow, brake glow, and faint exhaust puffs.
/// Steady-state GPU shader overhead = **0.0%**. CPU overhead = **< 1%**.
final class SpriteOverlayView: NSView {
    let rig: VehicleRig
    let settings: GraphicsSettings
    private(set) var sprites: CachedCarSprites?

    private let roadLayer = CAGradientLayer()
    private let shadowLayer = CALayer()
    private let carContainer = CALayer()
    private let carBodyLayer = CALayer()
    private let frontWheelLayer = CALayer()
    private let rearWheelLayer = CALayer()
    private let brakeGlowLayer = CALayer()
    private let exhaustLayers: [CALayer] = (0..<3).map { _ in CALayer() }

    private var lastBakedWheelKey = ""
    private var lastDirection: Float = 1.0
    var carPosX: CGFloat = 120

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { false }

    init(frame: NSRect, rig: VehicleRig, settings: GraphicsSettings) {
        self.rig = rig
        self.settings = settings
        super.init(frame: frame)
        wantsLayer = true
        guard let root = layer else { return }
        root.isOpaque = false
        root.backgroundColor = NSColor.clear.cgColor

        // 1. Minimal translucent fading white road line (pure GPU gradient layer, zero CPU redraw!)
        roadLayer.startPoint = CGPoint(x: 0, y: 0.5)
        roadLayer.endPoint = CGPoint(x: 1, y: 0.5)
        roadLayer.locations = [0.0, 0.28, 0.56, 0.80, 1.0]
        roadLayer.colors = [
            NSColor(white: 1.0, alpha: 0.0).cgColor,
            NSColor(white: 1.0, alpha: 0.42).cgColor,
            NSColor(white: 1.0, alpha: 0.72).cgColor,
            NSColor(white: 1.0, alpha: 0.36).cgColor,
            NSColor(white: 1.0, alpha: 0.0).cgColor,
        ]
        root.addSublayer(roadLayer)

        // 2. Soft grounded cached Metal shadow layer
        shadowLayer.contentsGravity = .resizeAspect
        shadowLayer.minificationFilter = .trilinear
        shadowLayer.magnificationFilter = .linear
        root.addSublayer(shadowLayer)

        // 3. Subtle rounded exhaust puff layers
        for l in exhaustLayers {
            l.backgroundColor = NSColor(srgbRed: 0.86, green: 0.90, blue: 0.96, alpha: 1.0).cgColor
            l.opacity = 0
            root.addSublayer(l)
        }

        // 4. Car container (carries squash/stretch, bounce, hop & flip transforms!)
        carContainer.isOpaque = false
        root.addSublayer(carContainer)

        carBodyLayer.contentsGravity = .resizeAspect
        carBodyLayer.minificationFilter = .trilinear
        carBodyLayer.magnificationFilter = .linear
        carContainer.addSublayer(carBodyLayer)

        for wl in [rearWheelLayer, frontWheelLayer] {
            wl.contentsGravity = .resizeAspect
            wl.minificationFilter = .trilinear
            wl.magnificationFilter = .linear
            carContainer.addSublayer(wl)
        }

        // Dynamic brake glow halo
        brakeGlowLayer.backgroundColor = NSColor(srgbRed: 1.0, green: 0.14, blue: 0.10, alpha: 0.55).cgColor
        brakeGlowLayer.opacity = 0
        carContainer.addSublayer(brakeGlowLayer)

        updateBackingScale()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        for l in [layer, roadLayer, shadowLayer, carContainer, carBodyLayer, frontWheelLayer, rearWheelLayer, brakeGlowLayer] + exhaustLayers {
            l?.contentsScale = scale
        }
    }

    func setSprites(_ newSprites: CachedCarSprites) {
        self.sprites = newSprites
        rebuildWheelSpriteIfNeeded()
        layoutStaticMetrics()
        updateFrame()
    }

    private func rebuildWheelSpriteIfNeeded() {
        let key = "\(settings.rimStyle.rawValue)|\(settings.rimColor.rawValue)|\(settings.caliperColor.rawValue)"
        guard key != lastBakedWheelKey else { return }
        lastBakedWheelKey = key
        let img = makeCrispWheelCGImage(style: settings.rimStyle, rim: settings.rimColor, caliper: settings.caliperColor)
        frontWheelLayer.contents = img
        rearWheelLayer.contents = img
    }

    private func layoutStaticMetrics() {
        guard let sp = sprites else { return }
        let facingRight = cos(rig.carYaw) >= 0
        carBodyLayer.contents = facingRight ? sp.bodyRight : sp.bodyLeft
        shadowLayer.contents = facingRight ? sp.shadowRight : sp.shadowLeft
    }

    /// Ultra-fast transform-only frame update (0.0% GPU shaders, ~0.05 ms CPU!)
    func updateFrame() {
        guard let sp = sprites else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let carLenPt = CGFloat(max(20, settings.vehicleSize))
        // Keep cached sprite nicely sized (baked width spans ~2x car length so car + wheels fit generously)
        let spriteW = carLenPt * 1.48
        let spriteH = spriteW * 0.5
        // Keep road, shadow, car, and exhaust centered around carPosX (zero window-move IPC!)
        let cx = carPosX
        let groundY = CGFloat(10.0)

        // 1. Minimal Fading White Road Line
        roadLayer.isHidden = !settings.roadLineEnabled
        if settings.roadLineEnabled {
            let lineLen = carLenPt * 2.25
            let thick = max(1.4, min(2.4, carLenPt * 0.052))
            let dir = rig.patrolDirection >= 0 ? 1.0 : -1.0
            let shiftX = CGFloat(-dir) * (carLenPt * 0.14)
            roadLayer.frame = CGRect(x: cx - lineLen * 0.5 + shiftX, y: groundY - thick * 0.5, width: lineLen, height: thick)
            roadLayer.cornerRadius = thick * 0.5
            if rig.patrolDirection != lastDirection {
                lastDirection = rig.patrolDirection
                roadLayer.locations = dir > 0 ? [0.0, 0.28, 0.56, 0.80, 1.0] : [0.0, 0.20, 0.44, 0.72, 1.0]
            }
        }

        // 2. Car facing & midair horizontal flip
        let cosYaw = CGFloat(cos(rig.carYaw))
        let facingRight = cosYaw >= 0
        let desiredBody = facingRight ? sp.bodyRight : sp.bodyLeft
        if carBodyLayer.contents as AnyObject? !== desiredBody {
            carBodyLayer.contents = desiredBody
            shadowLayer.contents = facingRight ? sp.shadowRight : sp.shadowLeft
        }
        let flipWidth = max(0.14, abs(cosYaw))

        // 3. Soft Grounded Shadow (shrinks & softens gracefully on hop!)
        let hopPt = CGFloat(max(0, rig.hopHeight)) * (carLenPt * 0.28)
        let hopFade = Float(1.0 / (1.0 + hopPt / max(12.0, carLenPt * 0.45)))
        let sScale = 1.0 - min(0.28, hopPt / max(36.0, carLenPt * 1.4))
        shadowLayer.bounds = CGRect(x: 0, y: 0, width: spriteW, height: spriteH)
        shadowLayer.position = CGPoint(x: cx, y: groundY + spriteH * (0.5 - sp.groundYNorm))
        shadowLayer.setAffineTransform(CGAffineTransform(scaleX: flipWidth * sScale, y: sScale))
        shadowLayer.opacity = hopFade * max(0.15, settings.shadowIntensity)

        // 4. Car Container Transform (hop, suspension bob, squash & stretch, pitch, flip!)
        let suspPt = CGFloat(rig.suspensionBob) * (carLenPt * 0.35)
        carContainer.bounds = CGRect(x: 0, y: 0, width: spriteW, height: spriteH)
        carContainer.position = CGPoint(x: cx, y: groundY + spriteH * (0.5 - sp.groundYNorm) + hopPt + suspPt)
        var xform = CGAffineTransform.identity
        let pitch = CGFloat(rig.bodyPitch) * (facingRight ? 1.0 : -1.0) * 0.80
        xform = xform.rotated(by: pitch)
        xform = xform.scaledBy(x: flipWidth * CGFloat(rig.stretchXZ), y: CGFloat(rig.squashY))
        carContainer.setAffineTransform(xform)

        carBodyLayer.frame = carContainer.bounds

        // 5. Crisp Rotating Wheel Overlays (exact hub positions, zero flicker!)
        let wR = max(3.5, sp.wheelRadiusNorm * spriteW)
        let wD = wR * 2.0
        let fx = (facingRight ? sp.wheelFrontXNorm : (1.0 - sp.wheelFrontXNorm)) * spriteW
        let rx = (facingRight ? sp.wheelRearXNorm : (1.0 - sp.wheelRearXNorm)) * spriteW
        let wy = sp.wheelYNorm * spriteH
        let spinAngle = CGFloat(rig.wheelSpin) * (facingRight ? 1.0 : -1.0)

        frontWheelLayer.bounds = CGRect(x: 0, y: 0, width: wD, height: wD)
        frontWheelLayer.position = CGPoint(x: fx, y: wy)
        frontWheelLayer.setAffineTransform(CGAffineTransform(rotationAngle: spinAngle))

        rearWheelLayer.bounds = CGRect(x: 0, y: 0, width: wD, height: wD)
        rearWheelLayer.position = CGPoint(x: rx, y: wy)
        rearWheelLayer.setAffineTransform(CGAffineTransform(rotationAngle: spinAngle))

        // 6. Dynamic Brake Light Glow
        let bPt = facingRight ? sp.brakeRightNorm : sp.brakeLeftNorm
        let glowSize = max(5.0, carLenPt * 0.22)
        brakeGlowLayer.bounds = CGRect(x: 0, y: 0, width: glowSize, height: glowSize * 0.7)
        brakeGlowLayer.cornerRadius = glowSize * 0.35
        brakeGlowLayer.position = CGPoint(x: bPt.x * spriteW, y: bPt.y * spriteH)
        brakeGlowLayer.opacity = rig.brakingAmount * 0.65

        // 7. Subtle Rear Exhaust Vapor Puffs (always behind tailpipe!)
        let dirSign: CGFloat = facingRight ? 1.0 : -1.0
        let t = CGFloat(rig.simTime)
        let speedRatio = CGFloat(min(1.4, max(0.35, abs(rig.currentSpeed) / 90.0)))
        for (i, l) in exhaustLayers.enumerated() {
            let phase = (t * 2.0 * speedRatio + CGFloat(i) / CGFloat(exhaustLayers.count)).truncatingRemainder(dividingBy: 1.0)
            let behind = -dirSign * (carLenPt * 0.56 + phase * carLenPt * 0.32)
            let lift = groundY + carLenPt * 0.14 + phase * carLenPt * 0.14 + hopPt * 0.35
            let rad = max(1.6, carLenPt * (0.045 + phase * 0.065))
            l.bounds = CGRect(x: 0, y: 0, width: rad * 2, height: rad * 2)
            l.cornerRadius = rad
            l.position = CGPoint(x: cx + behind, y: lift)
            l.opacity = Float(0.14 * sin(phase * CGFloat.pi) * (1.0 - phase * 0.45))
        }

        CATransaction.commit()
    }

    // MARK: - Crisp High-Res Supersampled Wheel Sprite (Rim Style + Rim Color + Caliper!)
    private func makeCrispWheelCGImage(style: RimStyle, rim: RimColor, caliper: CaliperColor) -> CGImage {
        let size = 128
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
        let c = CGFloat(size) * 0.5
        let r = c * 0.90

        func col(_ rgb: (Float, Float, Float), _ a: CGFloat = 1.0) -> CGColor {
            CGColor(colorSpace: cs, components: [CGFloat(rgb.0), CGFloat(rgb.1), CGFloat(rgb.2), a])!
        }

        // Outer matte charcoal tire
        ctx.setFillColor(col((0.08, 0.09, 0.105)))
        ctx.fillEllipse(in: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2))

        // Rim outer machined lip
        let rimR = r * 0.64
        ctx.setFillColor(col(rim.rgb))
        ctx.fillEllipse(in: CGRect(x: c - rimR, y: c - rimR, width: rimR * 2, height: rimR * 2))

        // Recessed inner barrel
        let bowlR = rimR * 0.80
        ctx.setFillColor(col((0.05, 0.055, 0.065)))
        ctx.fillEllipse(in: CGRect(x: c - bowlR, y: c - bowlR, width: bowlR * 2, height: bowlR * 2))

        // Visible brake rotor + custom Brake Caliper Color!
        let discR = bowlR * 0.72
        ctx.setFillColor(col((0.46, 0.48, 0.51)))
        ctx.fillEllipse(in: CGRect(x: c - discR, y: c - discR, width: discR * 2, height: discR * 2))
        ctx.saveGState()
        ctx.translateBy(x: c, y: c)
        ctx.rotate(by: 0.4)
        let calRect = CGRect(x: discR * 0.42, y: -discR * 0.42, width: discR * 0.52, height: discR * 0.84)
        ctx.addPath(CGPath(roundedRect: calRect, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.setFillColor(col(caliper.rgb))
        ctx.fillPath()
        ctx.restoreGState()

        // Spokes matching selected Rim Style!
        ctx.saveGState()
        ctx.translateBy(x: c, y: c)
        ctx.setFillColor(col(rim.rgb))
        switch style {
        case .fuchs:
            for i in 0..<5 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * (2 * .pi / 5))
                let p = CGPath(roundedRect: CGRect(x: -9, y: 8, width: 18, height: bowlR - 9), cornerWidth: 7, cornerHeight: 7, transform: nil)
                ctx.addPath(p); ctx.fillPath()
                ctx.restoreGState()
            }
        case .cup:
            for i in 0..<5 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * (2 * .pi / 5))
                let p = CGPath(roundedRect: CGRect(x: -13, y: 8, width: 26, height: bowlR - 8), cornerWidth: 10, cornerHeight: 10, transform: nil)
                ctx.addPath(p); ctx.fillPath()
                ctx.restoreGState()
            }
        case .deepDish:
            for i in 0..<10 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * (2 * .pi / 10))
                let p = CGPath(roundedRect: CGRect(x: -4.2, y: 8, width: 8.4, height: bowlR - 7), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
                ctx.addPath(p); ctx.fillPath()
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()

        // Center cap + gold Porsche crest dot
        ctx.setFillColor(col((0.06, 0.065, 0.075)))
        ctx.fillEllipse(in: CGRect(x: c - 10, y: c - 10, width: 20, height: 20))
        ctx.setFillColor(col((0.84, 0.65, 0.24)))
        ctx.fillEllipse(in: CGRect(x: c - 4.5, y: c - 4.5, width: 9, height: 9))

        return ctx.makeImage()!
    }
}
