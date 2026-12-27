import AppKit
import CoreGraphics
import CoreText
import Foundation

/// Ultra-crisp, hardware-composited native vector cartoon 1979 Porsche 911 SC Coupé renderer.
/// Designed at infinite vector precision (zero pixelation at any size from 24 pt to 140 pt on Retina 2×/3×):
///  - Slightly exaggerated charming miniature proportions (curvy fastback, tall frog-eye fender, chunky Fuchs wheels)
///  - Thick, smooth, round-capped uniform charcoal-obsidian ink outlines
///  - Deep saturated 3-band cel-shaded paint with simplified glossy highlight ribbons
///  - Dark smoked tinted windows with crisp angled comic reflection slashes
///  - Razor-sharp vector `PORSCHE` side lettering + dual pin-stripes (un-mirrored in both directions!)
///  - Darker, softer grounded shadow that attenuates naturally during midair hops
///  - Minimal animated translucent white road line with rounded caps & directional alpha fade
///  - Faint cartoon exhaust vapor puffs synchronized with tailpipe & acceleration
final class CartoonPorscheView: NSView {
    let rig: VehicleRig
    let settings: GraphicsSettings

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { false }

    init(frame: NSRect, rig: VehicleRig, settings: GraphicsSettings) {
        self.rig = rig
        self.settings = settings
        super.init(frame: frame)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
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
    }

    private func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
    }

    private func mixColor(_ a: (CGFloat, CGFloat, CGFloat), _ b: (CGFloat, CGFloat, CGFloat), _ t: CGFloat, alpha: CGFloat = 1.0) -> CGColor {
        let c = max(0, min(1, t))
        return srgb(a.0 + (b.0 - a.0) * c, a.1 + (b.1 - a.1) * c, a.2 + (b.2 - a.2) * c, alpha)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.interpolationQuality = .high
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        // Canonical vector car design coordinate space:
        // Nose faces RIGHT (+X), length = 100 units (x: -50 .. +50), ground line at y = 0, height ≈ 35 units.
        let carLenPt = CGFloat(max(24, settings.vehicleSize))
        let unit = carLenPt / 100.0
        let centerX = bounds.midX
        // Anchor ground line nicely near bottom of view, leaving generous sky room for the playful hop!
        let groundY = CGFloat(14.0) + max(0, carLenPt * 0.14)

        // Determine facing sign & smooth midair horizontal flip scale (-1..+1 -> pure 2D cartoon flip!)
        let cosYaw = CGFloat(cos(rig.carYaw))
        let flipSign: CGFloat = cosYaw >= 0 ? 1.0 : -1.0
        // Keep a tiny minimum width at exactly 90° so the car never vanishes into a zero-width flicker!
        let flipWidthRaw = abs(cosYaw)
        let flipScaleX = flipSign * max(0.14, flipWidthRaw)

        // 1. Animated Minimal White Road Line (grounded right on groundY, reverses dynamically with direction!)
        if settings.roadLineEnabled {
            drawRoadLine(ctx: ctx, centerX: centerX, groundY: groundY, carLenPt: carLenPt, facingDir: CGFloat(rig.patrolDirection))
        }

        // 2. Darker, Softer Grounded Shadow (shrinks & softens naturally as car hops upward!)
        let hopUnit = CGFloat(max(0, rig.hopHeight)) * 18.0 // maps 1.25m hop -> ~22.5 canonical units!
        drawGroundShadow(ctx: ctx, centerX: centerX, groundY: groundY, unit: unit, hopUnit: hopUnit, flipWidth: max(0.32, flipWidthRaw))

        // 3. Soft Cartoon Exhaust Vapor Puffs (drift cleanly behind tailpipe!)
        if settings.exhaustSmokeEnabled && settings.smokeOpacity > 0.005 {
            drawExhaustPuffs(ctx: ctx, centerX: centerX, groundY: groundY, unit: unit, flipSign: flipSign, hopUnit: hopUnit)
        }

        // 4. Vector Cartoon 1979 Porsche 911 SC Body (with squash/stretch, bounce, pitch & midair flip!)
        let basePaint = (CGFloat(settings.paintR), CGFloat(settings.paintG), CGFloat(settings.paintB))
        let paintMid = mixColor(basePaint, basePaint, 0)
        let paintDark = mixColor(basePaint, (0.02, 0.04, 0.07), 0.44)
        let paintDeep = mixColor(basePaint, (0.01, 0.02, 0.04), 0.62)
        let paintLight = mixColor(basePaint, (0.88, 0.94, 1.0), 0.34)
        let paintSpec = mixColor(basePaint, (1.0, 1.0, 1.0), 0.72, alpha: 0.58)
        let ink = srgb(0.055, 0.068, 0.090, 1.0) // Rich deep charcoal-navy ink outline

        // Compensate outline stroke width slightly so lines stay bold & crisp without crowding tiny 38pt details
        let outlineW: CGFloat = max(1.85, min(2.85, 2.35 * pow(38.0 / carLenPt, 0.20)))

        let squashY = CGFloat(rig.squashY)
        let stretchX = CGFloat(rig.stretchXZ)
        let suspLift = CGFloat(rig.suspensionBob) * 20.0
        let pitch = CGFloat(rig.bodyPitch) * flipSign * 0.85

        ctx.saveGState()
        ctx.translateBy(x: centerX, y: groundY + (hopUnit + max(-3.0, suspLift)) * unit)
        ctx.rotate(by: pitch)
        ctx.scaleBy(x: unit * flipScaleX * stretchX, y: unit * squashY)

        drawCartoonPorsche(
            ctx: ctx,
            paintBase: paintMid,
            paintDark: paintDark,
            paintDeep: paintDeep,
            paintLight: paintLight,
            paintSpec: paintSpec,
            paintRGB: basePaint,
            ink: ink,
            outlineW: outlineW / max(0.38, sqrt(max(0.14, flipWidthRaw))),
            wheelSpin: CGFloat(rig.wheelSpin) * (flipSign >= 0 ? 1.0 : -1.0),
            flipSign: flipSign,
            headlightsOn: settings.headlightsOn,
            braking: CGFloat(rig.brakingAmount),
            windowTint: CGFloat(settings.windowTint),
            showDecal: settings.sideDecalEnabled
        )
        ctx.restoreGState()
    }

    // MARK: - Animated Minimal White Road Line
    private func drawRoadLine(ctx: CGContext, centerX: CGFloat, groundY: CGFloat, carLenPt: CGFloat, facingDir: CGFloat) {
        let dir: CGFloat = facingDir >= 0 ? 1.0 : -1.0
        let speedFrac = CGFloat(min(1.0, max(0.25, abs(rig.currentSpeed) / max(40.0, settings.vehicleSpeed))))
        let aheadLen = carLenPt * (0.48 + 0.16 * speedFrac)
        let behindLen = carLenPt * (0.76 + 0.28 * speedFrac)

        let startX = centerX - dir * behindLen
        let endX = centerX + dir * aheadLen
        let lineY = groundY - max(0.8, carLenPt * 0.022)
        let thickness = max(1.5, min(2.8, carLenPt * 0.044))

        // Subtle animated dash shimmer along the core beneath the car for extra sense of speed
        let minX = min(startX, endX)
        let maxX = max(startX, endX)
        let span = max(1, maxX - minX)

        // Smooth multi-stop horizontal alpha fade: 0 (tail) -> translucent white (under car) -> 0 (nose ahead)
        let locs: [CGFloat] = dir > 0 ? [0.0, 0.28, 0.56, 0.80, 1.0] : [0.0, 0.20, 0.44, 0.72, 1.0]
        let alphas: [CGFloat] = dir > 0 ? [0.0, 0.42, 0.72, 0.38, 0.0] : [0.0, 0.38, 0.72, 0.42, 0.0]
        let colors = alphas.map { srgb(0.96, 0.98, 1.0, $0) } as CFArray

        ctx.saveGState()
        let lineRect = CGRect(x: minX, y: lineY - thickness * 0.5, width: span, height: thickness)
        let pill = CGPath(roundedRect: lineRect, cornerWidth: thickness * 0.5, cornerHeight: thickness * 0.5, transform: nil)
        ctx.addPath(pill)
        ctx.clip()
        if let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: locs) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: minX, y: lineY), end: CGPoint(x: maxX, y: lineY), options: [])
        }
        ctx.restoreGState()
    }

    // MARK: - Darker, Softer Stylized Cartoon Ground Shadow
    private func drawGroundShadow(ctx: CGContext, centerX: CGFloat, groundY: CGFloat, unit: CGFloat, hopUnit: CGFloat, flipWidth: CGFloat) {
        let hopFade = 1.0 / (1.0 + hopUnit * 0.065)
        let shrink = 1.0 - min(0.32, hopUnit * 0.015)
        let sAlpha = CGFloat(settings.shadowIntensity) * 0.62 * hopFade
        guard sAlpha > 0.02 else { return }

        ctx.saveGState()
        let layers: [(CGFloat, CGFloat, CGFloat)] = [
            (108.0 * flipWidth * shrink, 8.6 * shrink, sAlpha * 0.34),
            ( 94.0 * flipWidth * shrink, 5.8 * shrink, sAlpha * 0.52),
            ( 78.0 * flipWidth * shrink, 3.8 * shrink, sAlpha * 0.72),
        ]
        for (w, h, a) in layers {
            let rect = CGRect(x: centerX - w * 0.5 * unit, y: groundY - h * 0.52 * unit, width: w * unit, height: h * unit)
            ctx.setFillColor(srgb(0.0, 0.0, 0.0, min(0.88, a)))
            ctx.fillEllipse(in: rect)
        }
        ctx.restoreGState()
    }

    // MARK: - Soft Cartoon Exhaust Puffs
    private func drawExhaustPuffs(ctx: CGContext, centerX: CGFloat, groundY: CGFloat, unit: CGFloat, flipSign: CGFloat, hopUnit: CGFloat) {
        let count = settings.lowPowerMode ? 2 : 4
        let t = CGFloat(rig.simTime)
        let speedRatio = CGFloat(min(1.4, max(0.35, abs(rig.currentSpeed) / 90.0)))
        let trail = CGFloat(settings.smokeTrailLength)
        let baseOp = CGFloat(settings.smokeOpacity) * 0.95

        ctx.saveGState()
        for i in 0..<count {
            let phase = (t * 2.1 * speedRatio + CGFloat(i) / CGFloat(count)).truncatingRemainder(dividingBy: 1.0)
            // Always emit behind the rear tailpipe (-X in car coords)!
            let distBehind = -(53.5 + phase * 26.0 * trail) * flipSign
            let lift = (6.8 + phase * 6.5 + sin(t * 6.0 + CGFloat(i) * 2.1) * 1.4 + hopUnit * 0.4)
            let r = (2.2 + phase * 3.8) * unit
            let a = baseOp * sin(phase * CGFloat.pi) * (1.0 - phase * 0.55)
            guard a > 0.008 else { continue }
            let px = centerX + distBehind * unit
            let py = groundY + lift * unit
            ctx.setFillColor(srgb(0.86, 0.90, 0.96, a))
            ctx.fillEllipse(in: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2))
        }
        ctx.restoreGState()
    }

    // MARK: - Master Illustrated Cartoon 1979 Porsche 911 SC (Nose Facing +X)
    private func drawCartoonPorsche(
        ctx: CGContext,
        paintBase: CGColor,
        paintDark: CGColor,
        paintDeep: CGColor,
        paintLight: CGColor,
        paintSpec: CGColor,
        paintRGB: (CGFloat, CGFloat, CGFloat),
        ink: CGColor,
        outlineW: CGFloat,
        wheelSpin: CGFloat,
        flipSign: CGFloat,
        headlightsOn: Bool,
        braking: CGFloat,
        windowTint: CGFloat,
        showDecal: Bool
    ) {
        // --- Subtle Under-body Exhaust Tip (single classic rear-left circular pipe) ---
        let pipePath = CGPath(roundedRect: CGRect(x: -51.2, y: 5.5, width: 7.5, height: 3.6), cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
        ctx.addPath(pipePath)
        ctx.setFillColor(srgb(0.60, 0.64, 0.70))
        ctx.fillPath()
        ctx.addPath(pipePath)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.75)
        ctx.strokePath()

        // --- Classic Playful Rounded 1979 Porsche 911 SC Body Silhouette ---
        let body = CGMutablePath()
        // Rear bumper bottom corner -> rear impact valance -> sloping fastback -> arched roof ->
        // raked windshield -> low hood -> raised iconic frog-eye front fender -> front impact bumper!
        body.move(to: CGPoint(x: -46.5, y: 8.6))
        body.addQuadCurve(to: CGPoint(x: -48.6, y: 15.2), control: CGPoint(x: -49.5, y: 10.6))
        body.addQuadCurve(to: CGPoint(x: -44.2, y: 20.8), control: CGPoint(x: -48.2, y: 19.6))
        // Clean SC sloping rear decklid (NO Turbo whale-tail spoiler!)
        body.addCurve(to: CGPoint(x: -23.5, y: 26.8), control1: CGPoint(x: -36.5, y: 22.8), control2: CGPoint(x: -30.0, y: 25.4))
        // Iconic sweeping fastback C-pillar & slightly chunkier playful arched roofline
        body.addCurve(to: CGPoint(x: -4.5, y: 36.8), control1: CGPoint(x: -16.8, y: 33.4), control2: CGPoint(x: -11.5, y: 37.0))
        body.addCurve(to: CGPoint(x: 11.5, y: 35.4), control1: CGPoint(x: 2.5, y: 36.8), control2: CGPoint(x: 8.0, y: 36.6))
        // Windshield rake down to cowl
        body.addQuadCurve(to: CGPoint(x: 21.8, y: 23.2), control: CGPoint(x: 16.5, y: 30.8))
        // Classic low hood dipping slightly between raised front fenders
        body.addCurve(to: CGPoint(x: 42.2, y: 22.2), control1: CGPoint(x: 28.5, y: 24.4), control2: CGPoint(x: 36.8, y: 24.2))
        // Charming rounded upright frog-eye front headlight barrel nose!
        body.addCurve(to: CGPoint(x: 48.2, y: 15.0), control1: CGPoint(x: 47.4, y: 21.6), control2: CGPoint(x: 48.6, y: 18.0))
        body.addQuadCurve(to: CGPoint(x: 46.2, y: 8.6), control: CGPoint(x: 49.0, y: 10.6))
        // Lower rocker sill straight line between arches
        body.addLine(to: CGPoint(x: -46.5, y: 8.6))
        body.closeSubpath()

        // Fill Body + Stepped Cartoon Cel Shading (deep lower tone + rich midtone + crisp glossy highlight ribbon!)
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()

        // Base midtone fill
        ctx.setFillColor(paintBase)
        ctx.fill(CGRect(x: -55, y: 0, width: 110, height: 42))

        // Lower cel-shadow band (deeper rich color along bottom doors & bumper underside)
        let shadowBand = CGMutablePath()
        shadowBand.move(to: CGPoint(x: -52, y: 6))
        shadowBand.addLine(to: CGPoint(x: 52, y: 6))
        shadowBand.addLine(to: CGPoint(x: 52, y: 14.2))
        shadowBand.addCurve(to: CGPoint(x: -52, y: 14.6), control1: CGPoint(x: 20, y: 12.6), control2: CGPoint(x: -18, y: 13.0))
        shadowBand.closeSubpath()
        ctx.addPath(shadowBand)
        ctx.setFillColor(paintDark)
        ctx.fillPath()

        // Extra deep crease shadow right above black rocker panel & under rear bumper
        ctx.setFillColor(paintDeep)
        ctx.fill(CGRect(x: -52, y: 7.5, width: 104, height: 3.2))

        // Simplified bright cartoon upper highlight band across beltline, fender & roof!
        let topBand = CGMutablePath()
        topBand.move(to: CGPoint(x: -46, y: 20.5))
        topBand.addCurve(to: CGPoint(x: -4, y: 37.2), control1: CGPoint(x: -30, y: 25.0), control2: CGPoint(x: -15, y: 37.2))
        topBand.addLine(to: CGPoint(x: 13, y: 36.4))
        topBand.addLine(to: CGPoint(x: 23, y: 24.4))
        topBand.addCurve(to: CGPoint(x: 47, y: 21.8), control1: CGPoint(x: 31, y: 25.2), control2: CGPoint(x: 40, y: 24.4))
        topBand.addLine(to: CGPoint(x: 47, y: 18.8))
        topBand.addCurve(to: CGPoint(x: 22, y: 21.2), control1: CGPoint(x: 39, y: 21.4), control2: CGPoint(x: 30, y: 21.8))
        topBand.addLine(to: CGPoint(x: -46, y: 18.5))
        topBand.closeSubpath()
        ctx.addPath(topBand)
        ctx.setFillColor(paintLight)
        ctx.fillPath()

        // Glossy curved specular highlight pill on roof crown & front fender arch
        let roofGloss = CGPath(roundedRect: CGRect(x: -6.5, y: 33.4, width: 15.5, height: 2.3), cornerWidth: 1.15, cornerHeight: 1.15, transform: nil)
        ctx.addPath(roofGloss)
        ctx.setFillColor(paintSpec)
        ctx.fillPath()

        let hoodGloss = CGMutablePath()
        hoodGloss.move(to: CGPoint(x: 24.5, y: 21.6))
        hoodGloss.addQuadCurve(to: CGPoint(x: 41.2, y: 20.6), control: CGPoint(x: 33.0, y: 22.8))
        ctx.addPath(hoodGloss)
        ctx.setStrokeColor(paintSpec)
        ctx.setLineWidth(1.6)
        ctx.strokePath()

        // Classic subtle black rubber rocker panel trim along sill
        ctx.setFillColor(srgb(0.08, 0.095, 0.115))
        ctx.fill(CGRect(x: -17.0, y: 8.6, width: 36.0, height: 2.1))

        // Vintage factory "PORSCHE" lower-side decal + crisp horizontal pin-stripes!
        if showDecal {
            let paintLuma = 0.299 * paintRGB.0 + 0.587 * paintRGB.1 + 0.114 * paintRGB.2
            let decalCG = paintLuma < 0.48 ? srgb(0.92, 0.95, 0.99, 0.95) : srgb(0.07, 0.085, 0.105, 0.94)
            drawVectorPorscheDecal(ctx: ctx, color: decalCG, flipSign: flipSign)
        }

        ctx.restoreGState() // End body clip

        // --- Dark Smoked Tinted Windows with Crisp Diagonal Illustrated Reflections ---
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: -22.5, y: 23.6))
        glass.addCurve(to: CGPoint(x: -4.8, y: 33.6), control1: CGPoint(x: -15.5, y: 29.2), control2: CGPoint(x: -10.8, y: 33.6))
        glass.addCurve(to: CGPoint(x: 10.2, y: 32.8), control1: CGPoint(x: 1.5, y: 33.6), control2: CGPoint(x: 6.5, y: 33.4))
        glass.addQuadCurve(to: CGPoint(x: 17.6, y: 23.6), control: CGPoint(x: 14.5, y: 29.2))
        glass.closeSubpath()

        let glassAlpha = 0.72 + 0.26 * max(0.0, min(1.0, windowTint))
        ctx.saveGState()
        ctx.addPath(glass)
        ctx.clip()

        let gGrad = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [srgb(0.04, 0.06, 0.09, glassAlpha), srgb(0.11, 0.16, 0.23, glassAlpha)] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(gGrad, start: CGPoint(x: 0, y: 23), end: CGPoint(x: 0, y: 34.5), options: [])

        // Two crisp angled cartoon comic glass reflections!
        ctx.setFillColor(srgb(0.84, 0.92, 1.0, 0.24))
        let ref1 = CGMutablePath()
        ref1.move(to: CGPoint(x: 1.5, y: 22.0))
        ref1.addLine(to: CGPoint(x: 6.8, y: 22.0))
        ref1.addLine(to: CGPoint(x: 13.8, y: 35.0))
        ref1.addLine(to: CGPoint(x: 8.8, y: 35.0))
        ref1.closeSubpath()
        ctx.addPath(ref1); ctx.fillPath()

        ctx.setFillColor(srgb(0.84, 0.92, 1.0, 0.16))
        let ref2 = CGMutablePath()
        ref2.move(to: CGPoint(x: -10.5, y: 22.0))
        ref2.addLine(to: CGPoint(x: -8.0, y: 22.0))
        ref2.addLine(to: CGPoint(x: -1.6, y: 35.0))
        ref2.addLine(to: CGPoint(x: -4.1, y: 35.0))
        ref2.closeSubpath()
        ctx.addPath(ref2); ctx.fillPath()

        // Black anodized B-pillar divider separating door glass & teardrop quarter window
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.85)
        ctx.move(to: CGPoint(x: -3.2, y: 23.0))
        ctx.addLine(to: CGPoint(x: -1.8, y: 34.0))
        ctx.strokePath()
        ctx.restoreGState()

        // Window bold rounded ink frame
        ctx.addPath(glass)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.85)
        ctx.strokePath()

        // Subtle curved door panel seam + tiny black anodized door handle
        ctx.setStrokeColor(srgb(0.04, 0.05, 0.07, 0.65))
        ctx.setLineWidth(outlineW * 0.42)
        ctx.move(to: CGPoint(x: 15.8, y: 22.6))
        ctx.addLine(to: CGPoint(x: 15.4, y: 11.4))
        ctx.move(to: CGPoint(x: -9.8, y: 22.6))
        ctx.addQuadCurve(to: CGPoint(x: -13.6, y: 11.6), control: CGPoint(x: -10.8, y: 16.5))
        ctx.strokePath()

        // Black door handle
        let handle = CGPath(roundedRect: CGRect(x: -7.5, y: 19.6, width: 5.4, height: 1.8), cornerWidth: 0.9, cornerHeight: 0.9, transform: nil)
        ctx.addPath(handle)
        ctx.setFillColor(ink)
        ctx.fillPath()

        // Body-colored cute rounded exterior "flag" mirror
        let mirror = CGPath(roundedRect: CGRect(x: 13.0, y: 22.0, width: 5.6, height: 3.6), cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)
        ctx.addPath(mirror)
        ctx.setFillColor(paintLight)
        ctx.fillPath()
        ctx.addPath(mirror)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.68)
        ctx.strokePath()

        // --- Bold Master Exterior Ink Outline around the Porsche Body ---
        ctx.addPath(body)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW)
        ctx.strokePath()

        // --- Classic Period 1979 Impact Bumper Black Rubber Strips & Bellows ---
        for bx in [CGFloat(-49.2), CGFloat(41.2)] {
            let strip = CGPath(roundedRect: CGRect(x: bx, y: 12.2, width: 8.2, height: 3.6), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.addPath(strip)
            ctx.setFillColor(srgb(0.08, 0.09, 0.11))
            ctx.fillPath()
            ctx.addPath(strip)
            ctx.setStrokeColor(ink)
            ctx.setLineWidth(outlineW * 0.55)
            ctx.strokePath()
        }

        // --- Rear Decklid Engine Ventilation Grille Hint ---
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.50)
        for i in 0..<3 {
            let gx = -37.0 + CGFloat(i) * 3.0
            let gy = 22.4 + CGFloat(i) * 0.9
            ctx.move(to: CGPoint(x: gx, y: gy))
            ctx.addLine(to: CGPoint(x: gx - 2.0, y: gy + 1.0))
        }
        ctx.strokePath()

        // --- Iconic Circular H4 Headlight + Front Amber Turn Signal ---
        let hlRect = CGRect(x: 41.2, y: 16.4, width: 6.4, height: 6.4)
        ctx.setFillColor(headlightsOn ? srgb(1.0, 0.96, 0.80) : srgb(0.76, 0.82, 0.88))
        ctx.fillEllipse(in: hlRect)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.65)
        ctx.strokeEllipse(in: hlRect)
        if headlightsOn {
            ctx.setFillColor(srgb(1.0, 1.0, 1.0, 0.95))
            ctx.fillEllipse(in: CGRect(x: 43.2, y: 18.9, width: 2.5, height: 2.0))
        }
        // Subtle front amber indicator
        let ambRect = CGRect(x: 43.4, y: 10.6, width: 4.4, height: 2.2)
        let ambPath = CGPath(roundedRect: ambRect, cornerWidth: 0.9, cornerHeight: 0.9, transform: nil)
        ctx.addPath(ambPath); ctx.setFillColor(srgb(0.96, 0.52, 0.08)); ctx.fillPath()
        ctx.addPath(ambPath); ctx.setStrokeColor(ink); ctx.setLineWidth(outlineW * 0.45); ctx.strokePath()

        // --- Rear Crimson Taillight (brightens dynamically when braking!) ---
        let tlRect = CGRect(x: -48.2, y: 16.6, width: 6.4, height: 3.1)
        let tlPath = CGPath(roundedRect: tlRect, cornerWidth: 1.0, cornerHeight: 1.0, transform: nil)
        let redBright = 0.72 + 0.28 * braking
        ctx.addPath(tlPath); ctx.setFillColor(srgb(redBright, 0.09 + 0.14 * braking, 0.09)); ctx.fillPath()
        ctx.addPath(tlPath); ctx.setStrokeColor(ink); ctx.setLineWidth(outlineW * 0.55); ctx.strokePath()
        if braking > 0.2 {
            // Subtle crisp brake glow halo
            ctx.setFillColor(srgb(1.0, 0.18, 0.14, 0.36 * braking))
            ctx.fillEllipse(in: CGRect(x: -51.0, y: 14.5, width: 9.0, height: 7.5))
        }

        // --- Chunky Slightly Exaggerated Cartoon Forged Fuchs 5-Petal Wheels! ---
        for wx in [CGFloat(-29.2), CGFloat(29.2)] {
            drawCartoonFuchsWheel(ctx: ctx, cx: wx, cy: 10.2, radius: 10.4, spin: wheelSpin, ink: ink, outlineW: outlineW)
        }
    }

    // MARK: - Crisp Vector "PORSCHE" Side Decal (Un-Mirrored in BOTH Directions!)
    private func drawVectorPorscheDecal(ctx: CGContext, color: CGColor, flipSign: CGFloat) {
        let startX: CGFloat = -12.6
        let endX: CGFloat = 14.2
        let botY: CGFloat = 11.4
        let topY: CGFloat = 17.0
        let midX: CGFloat = 0.5 * (startX + endX)

        ctx.saveGState()
        // Crisp thin vintage upper & lower horizontal pin-stripes
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: startX, y: topY - 0.58, width: endX - startX, height: 0.58))
        ctx.fill(CGRect(x: startX, y: botY, width: endX - startX, height: 0.58))

        // Un-mirror horizontally when driving left so "PORSCHE" ALWAYS reads left-to-right!
        if flipSign < 0 {
            ctx.translateBy(x: midX, y: 0)
            ctx.scaleBy(x: -1.0, y: 1.0)
            ctx.translateBy(x: -midX, y: 0)
        }

        // Crisp vector CoreText outlines with generous breathing room between pinstripes!
        let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, 3.65, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .kern: 1.15
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "PORSCHE", attributes: attrs))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let scaleX: CGFloat = 1.12
        let tx = midX - (bounds.width * scaleX) * 0.5 - bounds.origin.x * scaleX
        let ty = (botY + topY - bounds.height) * 0.5 - bounds.origin.y
        ctx.translateBy(x: tx, y: ty)
        ctx.scaleBy(x: scaleX, y: 1.0)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - Playful Chunky Forged 5-Petal Fuchs Alloy Wheel
    private func drawCartoonFuchsWheel(ctx: CGContext, cx: CGFloat, cy: CGFloat, radius r: CGFloat, spin: CGFloat, ink: CGColor, outlineW: CGFloat) {
        // Dark recessed wheel well arch halo behind tire
        ctx.setFillColor(ink)
        ctx.fillEllipse(in: CGRect(x: cx - (r + 1.5), y: cy - (r + 1.1), width: (r + 1.5) * 2, height: (r + 1.1) * 2))

        // Chunky matte charcoal tire
        let tireRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
        ctx.setFillColor(srgb(0.14, 0.16, 0.19))
        ctx.fillEllipse(in: tireRect)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(outlineW * 0.85)
        ctx.strokeEllipse(in: tireRect)

        // Polished silver Fuchs lip dish ring
        let rimR = r * 0.68
        ctx.setFillColor(srgb(0.84, 0.87, 0.91))
        ctx.fillEllipse(in: CGRect(x: cx - rimR, y: cy - rimR, width: rimR * 2, height: rimR * 2))

        // Satin black inner Fuchs bowl
        let bowlR = r * 0.54
        ctx.setFillColor(ink)
        ctx.fillEllipse(in: CGRect(x: cx - bowlR, y: cy - bowlR, width: bowlR * 2, height: bowlR * 2))

        // 5 Rotating Iconic Forged Silver Clover/Petal Spokes!
        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: spin)
        ctx.setFillColor(srgb(0.88, 0.91, 0.95))
        for i in 0..<5 {
            ctx.saveGState()
            ctx.rotate(by: CGFloat(i) * (2.0 * CGFloat.pi / 5.0))
            let petal = CGPath(roundedRect: CGRect(x: -1.35, y: 1.4, width: 2.7, height: 3.9), cornerWidth: 1.15, cornerHeight: 1.15, transform: nil)
            ctx.addPath(petal)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.restoreGState()

        // Black center cap + subtle Porsche gold crest dot
        ctx.setFillColor(ink)
        ctx.fillEllipse(in: CGRect(x: cx - 1.9, y: cy - 1.9, width: 3.8, height: 3.8))
        ctx.setFillColor(srgb(0.86, 0.68, 0.28))
        ctx.fillEllipse(in: CGRect(x: cx - 0.85, y: cy - 0.85, width: 1.7, height: 1.7))
    }
}
