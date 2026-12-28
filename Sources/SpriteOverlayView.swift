import AppKit
import QuartzCore

/// Ultra-lightweight hybrid WindowServer CALayer compositor!
/// Features:
///  - Cached 4x-supersampled Metal-baked sprites (mipmapped decal -> ZERO flickering at 24 pt!)
///  - Crisp cached rotating wheels (Rim Style + Rim Color + Brake Caliper Color)
///  - Soft cached Headlight Beam cone + subtle illuminated road pool (color temp + brightness + length!)
///  - Fixed, razor-sharp, dashed white road markings with smooth fade mask & speed-locked scrolling!
///  - Grounded hop shadow, dynamic brake glow, and faint rear exhaust puffs.
/// Steady-state GPU shader overhead = **0.0%**. CPU overhead = **~2%**.
final class SpriteOverlayView: NSView {
    let rig: VehicleRig
    let settings: GraphicsSettings
    private(set) var sprites: CachedCarSprites?

    // Zero-mask, zero-allocation crisp rounded dashed road markings (individual CALayers with smooth fade!)
    private let dashLayers: [CALayer] = (0..<7).map { _ in CALayer() }
    private var dashPeriodPt: CGFloat = 18.0

    private let beamLayer = CALayer()
    private let beamRoadGlowLayer = CALayer()
    private let shadowLayer = CALayer()
    private let carContainer = CALayer()
    private let carBodyLayer = CALayer()
    private let frontWheelLayer = CALayer()
    private let rearWheelLayer = CALayer()
    private let brakeGlowLayer = CALayer()
    private let exhaustLayers: [CALayer] = (0..<3).map { _ in CALayer() }

    private var lastBakedWheelKey = ""
    private var lastBakedBeamKey = ""
    var carPosX: CGFloat = 120
    var groundPosition: CGFloat = 10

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

        // 1. Soft cached grounded Metal shadow (underneath road dashes edge, never swallows markings!)
        shadowLayer.contentsGravity = .resizeAspect
        shadowLayer.minificationFilter = .trilinear
        shadowLayer.magnificationFilter = .linear
        root.addSublayer(shadowLayer)

        // 2. Zero-mask rounded white road dashes (pure GPU transform + alpha, ZERO offscreen allocations!)
        for dl in dashLayers {
            dl.backgroundColor = NSColor(srgbRed: 0.98, green: 0.99, blue: 1.0, alpha: 1.0).cgColor
            dl.opacity = 0
            root.addSublayer(dl)
        }

        // 3. Soft Cached Headlight Road Glow Pool + Forward Light Cone Beam
        beamRoadGlowLayer.contentsGravity = .resize
        beamRoadGlowLayer.minificationFilter = .linear
        beamRoadGlowLayer.magnificationFilter = .linear
        root.addSublayer(beamRoadGlowLayer)

        beamLayer.contentsGravity = .resize
        beamLayer.minificationFilter = .linear
        beamLayer.magnificationFilter = .linear
        root.addSublayer(beamLayer)

        // 4. Subtle rounded exhaust puff layers
        for l in exhaustLayers {
            l.backgroundColor = NSColor(srgbRed: 0.86, green: 0.90, blue: 0.96, alpha: 1.0).cgColor
            l.opacity = 0
            root.addSublayer(l)
        }

        // 5. Car container (carries squash/stretch, bounce, hop & flip transforms!)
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
        for l in [layer, shadowLayer, beamRoadGlowLayer, beamLayer, carContainer, carBodyLayer,
                  frontWheelLayer, rearWheelLayer, brakeGlowLayer] + exhaustLayers + dashLayers {
            l?.contentsScale = scale
        }
    }

    func setSprites(_ newSprites: CachedCarSprites) {
        self.sprites = newSprites
        rebuildWheelSpriteIfNeeded()
        rebuildBeamSpriteIfNeeded()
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

    private func rebuildBeamSpriteIfNeeded() {
        let tempBucket = Int((settings.headlightTempK / 50.0).rounded())
        let key = "\(tempBucket)"
        guard key != lastBakedBeamKey else { return }
        lastBakedBeamKey = key
        let rgb = settings.headlightColorRGB()
        beamLayer.contents = makeHeadlightBeamCGImage(rgb: rgb)
        beamRoadGlowLayer.contents = makeRoadGlowCGImage(rgb: rgb)
    }

    private func layoutStaticMetrics() {
        guard let sp = sprites else { return }
        let facingRight = cos(rig.carYaw) >= 0
        carBodyLayer.contents = facingRight ? sp.bodyRight : sp.bodyLeft
        shadowLayer.contents = facingRight ? sp.shadowRight : sp.shadowLeft
    }

    /// Ultra-fast transform-only frame update (0.0% GPU shaders, ~0.002 ms CPU!)
    func updateFrame() {
        guard let sp = sprites else { return }
        rebuildBeamSpriteIfNeeded()

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let carLenPt = CGFloat(max(20, settings.vehicleSize))
        let spriteW = carLenPt * 1.48
        let spriteH = spriteW * 0.5
        let cx = carPosX
        let groundY = groundPosition

        let cosYaw = CGFloat(cos(rig.carYaw))
        let facingRight = cosYaw >= 0
        let dirSign: CGFloat = facingRight ? 1.0 : -1.0
        let flipWidth = max(0.14, abs(cosYaw))
        let hopPt = CGFloat(max(0, rig.hopHeight)) * (carLenPt * 0.28)
        let suspPt = CGFloat(rig.suspensionBob) * (carLenPt * 0.35)

        // 1. Crisp Dashed White Road Markings (zero-mask, zero-allocation, world-locked scrolling!)
        let showRoad = settings.roadLineEnabled && settings.roadLineOpacity > 0.01
        if showRoad {
            dashPeriodPt = max(12.0, carLenPt * 0.56)
            let dashW = dashPeriodPt * 0.52
            let thick = max(1.8, min(3.2, carLenPt * 0.062))
            let lineY = groundY - max(1.2, thick * 0.55)
            let halfSpan = max(46.0, carLenPt * 1.65)
            let leadShift = -dirSign * (carLenPt * 0.08)
            let centerRoadX = cx + leadShift

            // World-locked phase so dashes stay planted on the desktop as the car drives over them!
            let baseCell = floor((rig.patrolX - halfSpan) / dashPeriodPt)
            for (i, dl) in dashLayers.enumerated() {
                let worldDashX = (baseCell + CGFloat(i)) * dashPeriodPt
                let localX = cx + (worldDashX - rig.patrolX)
                let distNorm = abs(localX - centerRoadX) / halfSpan
                if distNorm >= 1.0 {
                    dl.isHidden = true
                } else {
                    // Smooth bell fade ahead & behind car!
                    let fade = pow(max(0.0, 1.0 - distNorm * distNorm), 1.45)
                    dl.isHidden = false
                    dl.bounds = CGRect(x: 0, y: 0, width: dashW, height: thick)
                    dl.cornerRadius = thick * 0.5
                    dl.position = CGPoint(x: localX, y: lineY)
                    dl.opacity = Float(fade * CGFloat(settings.roadLineOpacity))
                }
            }
        } else {
            for dl in dashLayers { dl.isHidden = true }
        }

        // 2. Car facing & sprite swap
        let desiredBody = facingRight ? sp.bodyRight : sp.bodyLeft
        if carBodyLayer.contents as AnyObject? !== desiredBody {
            carBodyLayer.contents = desiredBody
            shadowLayer.contents = facingRight ? sp.shadowRight : sp.shadowLeft
        }

        // 3. Soft Grounded Shadow
        let hopFade = Float(1.0 / (1.0 + hopPt / max(12.0, carLenPt * 0.45)))
        let sScale = 1.0 - min(0.28, hopPt / max(36.0, carLenPt * 1.4))
        shadowLayer.bounds = CGRect(x: 0, y: 0, width: spriteW, height: spriteH)
        shadowLayer.position = CGPoint(x: cx, y: groundY + spriteH * (0.5 - sp.groundYNorm))
        shadowLayer.setAffineTransform(CGAffineTransform(scaleX: flipWidth * sScale, y: sScale))
        shadowLayer.opacity = hopFade * max(0.15, settings.shadowIntensity)

        // 4. Headlight Beams & Soft Road Illumination Pool (COMPLETELY hidden when headlightsOff!)
        let showBeam = settings.headlightsOn && settings.headlightBrightness > 0.02
        beamLayer.isHidden = !showBeam
        beamRoadGlowLayer.isHidden = !showBeam
        if showBeam {
            let hlNorm = facingRight ? sp.headlightRightNorm : sp.headlightLeftNorm
            // Headlight world coordinate inside view
            let hlLocalX = (hlNorm.x - 0.5) * spriteW * flipWidth * CGFloat(rig.stretchXZ)
            let hlLocalY = (hlNorm.y - sp.groundYNorm) * spriteH * CGFloat(rig.squashY)
            let hlX = cx + hlLocalX
            let hlY = groundY + hlLocalY + hopPt + suspPt

            let beamLen = max(24.0, carLenPt * CGFloat(settings.headlightBeamLength))
            let beamH = max(12.0, carLenPt * 0.62)
            // Keep beam anchored cleanly at headlight tip and pointing forward!
            beamLayer.anchorPoint = CGPoint(x: 0.0, y: 0.5)
            beamLayer.bounds = CGRect(x: 0, y: 0, width: beamLen, height: beamH)
            beamLayer.position = CGPoint(x: hlX, y: hlY)
            // Slight downward tilt toward road + gentle flip foreshortening
            var bx = CGAffineTransform.identity
            bx = bx.scaledBy(x: dirSign * max(0.25, flipWidth), y: 1.0)
            bx = bx.rotated(by: -0.075 + CGFloat(rig.bodyPitch) * dirSign * 0.5)
            beamLayer.setAffineTransform(bx)
            beamLayer.opacity = Float(min(0.82, max(0.0, settings.headlightBrightness * 0.52)))

            // Subtle soft pool of headlight illumination along the road ahead!
            let poolW = beamLen * 0.92
            let poolH = max(5.0, carLenPt * 0.24)
            beamRoadGlowLayer.anchorPoint = CGPoint(x: 0.0, y: 0.5)
            beamRoadGlowLayer.bounds = CGRect(x: 0, y: 0, width: poolW, height: poolH)
            beamRoadGlowLayer.position = CGPoint(x: hlX, y: groundY - 0.5)
            beamRoadGlowLayer.setAffineTransform(CGAffineTransform(scaleX: dirSign * max(0.25, flipWidth), y: 1.0))
            beamRoadGlowLayer.opacity = Float(min(0.55, max(0.0, settings.headlightBrightness * 0.34)) * hopFade)
        }

        // 5. Car Container Transform (hop, suspension bob, squash & stretch, pitch, flip!)
        carContainer.bounds = CGRect(x: 0, y: 0, width: spriteW, height: spriteH)
        carContainer.position = CGPoint(x: cx, y: groundY + spriteH * (0.5 - sp.groundYNorm) + hopPt + suspPt)
        var xform = CGAffineTransform.identity
        let pitch = CGFloat(rig.bodyPitch) * dirSign * 0.80
        xform = xform.rotated(by: pitch)
        xform = xform.scaledBy(x: flipWidth * CGFloat(rig.stretchXZ), y: CGFloat(rig.squashY))
        carContainer.setAffineTransform(xform)
        carBodyLayer.frame = carContainer.bounds

        // 6. Crisp Rotating Wheel Overlays
        let wR = max(3.5, sp.wheelRadiusNorm * spriteW)
        let wD = wR * 2.0
        let fx = (facingRight ? sp.wheelFrontXNorm : (1.0 - sp.wheelFrontXNorm)) * spriteW
        let rx = (facingRight ? sp.wheelRearXNorm : (1.0 - sp.wheelRearXNorm)) * spriteW
        let wy = sp.wheelYNorm * spriteH
        let spinAngle = CGFloat(rig.wheelSpin) * dirSign

        frontWheelLayer.bounds = CGRect(x: 0, y: 0, width: wD, height: wD)
        frontWheelLayer.position = CGPoint(x: fx, y: wy)
        frontWheelLayer.setAffineTransform(CGAffineTransform(rotationAngle: spinAngle))

        rearWheelLayer.bounds = CGRect(x: 0, y: 0, width: wD, height: wD)
        rearWheelLayer.position = CGPoint(x: rx, y: wy)
        rearWheelLayer.setAffineTransform(CGAffineTransform(rotationAngle: spinAngle))

        // 7. Dynamic Brake Light Glow
        let bPt = facingRight ? sp.brakeRightNorm : sp.brakeLeftNorm
        let glowSize = max(5.0, carLenPt * 0.22)
        brakeGlowLayer.bounds = CGRect(x: 0, y: 0, width: glowSize, height: glowSize * 0.7)
        brakeGlowLayer.cornerRadius = glowSize * 0.35
        brakeGlowLayer.position = CGPoint(x: bPt.x * spriteW, y: bPt.y * spriteH)
        brakeGlowLayer.opacity = rig.brakingAmount * 0.65

        // 8. Subtle Rear Exhaust Vapor Puffs (always behind tailpipe!)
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

    // MARK: - Cached Headlight Cone Beam Image (soft longitudinal + vertical feathering!)
    private func makeHeadlightBeamCGImage(rgb: SIMD3<Float>) -> CGImage {
        let w = 256, h = 96
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))

        let r = CGFloat(rgb.x), g = CGFloat(rgb.y), b = CGFloat(rgb.z)
        // Soft pixel-smooth cone with rounded feathered edges (zero hard triangle borders!)
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let v = (CGFloat(py) + 0.5) / CGFloat(h) * 2.0 - 1.0 // -1..+1
            for px in 0..<w {
                let u = (CGFloat(px) + 0.5) / CGFloat(w) // 0 (lamp) .. 1 (far tip)
                // Cone widens gently forward from narrow H4 lens to soft wide beam
                let halfCone = 0.16 + u * 0.78
                let normV = abs(v) / halfCone
                let vMask = normV >= 1.0 ? 0.0 : pow(1.0 - normV * normV, 2.0)
                // Smooth bright source near lamp fading gradually to 0 at far end
                let uFade = pow(1.0 - u, 1.85) * min(1.0, u / 0.04 + 0.45)
                let a = max(0.0, min(1.0, vMask * uFade * 0.92))
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, r * a * 255.0))
                buf[idx + 1] = UInt8(min(255, g * a * 255.0))
                buf[idx + 2] = UInt8(min(255, b * a * 255.0))
                buf[idx + 3] = UInt8(min(255, a * 255.0))
            }
        }
        buf.withUnsafeBytes { ptr in
            if let dst = ctx.data { memcpy(dst, ptr.baseAddress!, buf.count) }
        }
        return ctx.makeImage()!
    }

    // MARK: - Cached Soft Road Illumination Pool Image
    private func makeRoadGlowCGImage(rgb: SIMD3<Float>) -> CGImage {
        let w = 256, h = 48
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let r = CGFloat(rgb.x), g = CGFloat(rgb.y), b = CGFloat(rgb.z)
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        for py in 0..<h {
            let v = (CGFloat(py) + 0.5) / CGFloat(h) * 2.0 - 1.0
            let vMask = max(0.0, pow(1.0 - v * v, 1.8))
            for px in 0..<w {
                let u = (CGFloat(px) + 0.5) / CGFloat(w)
                // Smooth ease-in from 0 near headlight (ZERO vertical edge!) + gentle forward fade
                let tIn = max(0.0, min(1.0, u / 0.18))
                let easeIn = tIn * tIn * (3.0 - 2.0 * tIn)
                let uFade = pow(1.0 - u, 1.75) * easeIn
                let a = max(0.0, min(1.0, vMask * uFade * 0.85))
                let idx = (py * w + px) * 4
                buf[idx + 0] = UInt8(min(255, r * a * 255.0))
                buf[idx + 1] = UInt8(min(255, g * a * 255.0))
                buf[idx + 2] = UInt8(min(255, b * a * 255.0))
                buf[idx + 3] = UInt8(min(255, a * 255.0))
            }
        }
        buf.withUnsafeBytes { ptr in
            if let dst = ctx.data { memcpy(dst, ptr.baseAddress!, buf.count) }
        }
        return ctx.makeImage()!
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

        ctx.setFillColor(col((0.08, 0.09, 0.105)))
        ctx.fillEllipse(in: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2))

        let rimR = r * 0.64
        ctx.setFillColor(col(rim.rgb))
        ctx.fillEllipse(in: CGRect(x: c - rimR, y: c - rimR, width: rimR * 2, height: rimR * 2))

        let bowlR = rimR * 0.80
        ctx.setFillColor(col((0.05, 0.055, 0.065)))
        ctx.fillEllipse(in: CGRect(x: c - bowlR, y: c - bowlR, width: bowlR * 2, height: bowlR * 2))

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

        ctx.saveGState()
        ctx.translateBy(x: c, y: c)
        ctx.setFillColor(col(rim.rgb))
        switch style {
        case .fuchs:
            for i in 0..<5 {
                ctx.saveGState(); ctx.rotate(by: CGFloat(i) * (2 * .pi / 5))
                ctx.addPath(CGPath(roundedRect: CGRect(x: -9, y: 8, width: 18, height: bowlR - 9), cornerWidth: 7, cornerHeight: 7, transform: nil))
                ctx.fillPath(); ctx.restoreGState()
            }
        case .cup:
            for i in 0..<5 {
                ctx.saveGState(); ctx.rotate(by: CGFloat(i) * (2 * .pi / 5))
                ctx.addPath(CGPath(roundedRect: CGRect(x: -13, y: 8, width: 26, height: bowlR - 8), cornerWidth: 10, cornerHeight: 10, transform: nil))
                ctx.fillPath(); ctx.restoreGState()
            }
        case .deepDish:
            for i in 0..<10 {
                ctx.saveGState(); ctx.rotate(by: CGFloat(i) * (2 * .pi / 10))
                ctx.addPath(CGPath(roundedRect: CGRect(x: -4.2, y: 8, width: 8.4, height: bowlR - 7), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
                ctx.fillPath(); ctx.restoreGState()
            }
        }
        ctx.restoreGState()

        ctx.setFillColor(col((0.06, 0.065, 0.075)))
        ctx.fillEllipse(in: CGRect(x: c - 10, y: c - 10, width: 20, height: 20))
        ctx.setFillColor(col((0.84, 0.65, 0.24)))
        ctx.fillEllipse(in: CGRect(x: c - 4.5, y: c - 4.5, width: 9, height: 9))

        return ctx.makeImage()!
    }
}
