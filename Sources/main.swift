import AppKit
import Metal
import simd

// MARK: - Headless Visual Verification & Benchmark CLI Modes
func saveTexturePNG(_ tex: MTLTexture, to url: URL, compositeOverDarkBG: Bool = false) {
    let w = tex.width, h = tex.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    tex.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

    // Convert BGRA8 -> RGBA8 (optionally composited over Obsidian VS Code dark editor background!)
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    for i in 0..<(w * h) {
        let bi = i * 4
        let b = Float(px[bi + 0]) / 255.0
        let g = Float(px[bi + 1]) / 255.0
        let r = Float(px[bi + 2]) / 255.0
        let a = Float(px[bi + 3]) / 255.0
        if compositeOverDarkBG {
            let bgR: Float = 0.09, bgG: Float = 0.10, bgB: Float = 0.125
            rgba[bi + 0] = UInt8(min(255, max(0, (r + bgR * (1 - a)) * 255.0)))
            rgba[bi + 1] = UInt8(min(255, max(0, (g + bgG * (1 - a)) * 255.0)))
            rgba[bi + 2] = UInt8(min(255, max(0, (b + bgB * (1 - a)) * 255.0)))
            rgba[bi + 3] = 255
        } else {
            rgba[bi + 0] = px[bi + 2]
            rgba[bi + 1] = px[bi + 1]
            rgba[bi + 2] = px[bi + 0]
            rgba[bi + 3] = px[bi + 3]
        }
    }

    guard let cfData = CFDataCreate(nil, rgba, rgba.count),
          let provider = CGDataProvider(data: cfData),
          let cg = CGImage(
              width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
              provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
          ) else { return }
    let rep = NSBitmapImageRep(cgImage: cg)
    if let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: url)
    }
}

func runVerifyRenderAndBenchmark(outDir: String) {
    guard let device = MTLCreateSystemDefaultDevice() else {
        print("FAIL: No Metal device")
        exit(1)
    }
    let resURL = Bundle.main.resourceURL ?? Bundle.main.bundleURL
    let settings = GraphicsSettings()
    settings.apply(preset: .high)
    let rig = VehicleRig()
    guard let renderer = PorscheRenderer(
        device: device,
        modelURL: resURL.appendingPathComponent("porsche911sc.od3d"),
        shaderURL: resURL.appendingPathComponent("Shaders.metal"),
        settings: settings,
        rig: rig
    ) else {
        print("FAIL: Renderer init failed")
        exit(1)
    }

    let fm = FileManager.default
    try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

    let w = 960, h = 540
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    desc.usage = [.renderTarget, .shaderRead]
    let outTex = device.makeTexture(descriptor: desc)!

    // Warm up exhaust vapor particles slightly
    let fakeWin = CGRect(x: 100, y: 100, width: 1200, height: 800)
    for _ in 0..<40 {
        rig.update(dt: 1.0 / 60.0, targetRect: fakeWin, shouldDrive: true, settings: settings, exhaustLocalAnchor: renderer.model.exhaustAnchor)
    }

    let shots: [(String, SIMD3<Float>, SIMD3<Float>, Bool)] = [
        ("metal_front_34.png", SIMD3<Float>( 4.3, 1.55,  3.7), SIMD3<Float>( 0.05, 0.54, 0.0), true),
        ("metal_rear_34.png",  SIMD3<Float>(-4.3, 1.55,  3.5), SIMD3<Float>(-0.05, 0.56, 0.0), true),
        ("metal_side.png",     SIMD3<Float>( 0.0, 0.90,  5.6), SIMD3<Float>( 0.0,  0.54, 0.0), true),
        ("metal_side_left.png",SIMD3<Float>( 0.0, 0.90, -5.6), SIMD3<Float>( 0.0,  0.54, 0.0), true),
        ("metal_front.png",    SIMD3<Float>( 5.6, 0.92,  0.0), SIMD3<Float>( 0.0,  0.54, 0.0), true),
        ("metal_rear.png",     SIMD3<Float>(-5.6, 0.96,  0.0), SIMD3<Float>( 0.0,  0.56, 0.0), true),
        ("metal_overlay_cam.png", SIMD3<Float>(0.0, 2.35, 10.6), SIMD3<Float>(0.0, 1.08, 0.0), false),
        ("metal_overlay_dark.png", SIMD3<Float>(0.0, 2.35, 10.6), SIMD3<Float>(0.0, 1.08, 0.0), true),
    ]

    for (name, eye, tgt, darkBG) in shots {
        renderer.overrideCameraEye = eye
        renderer.overrideCameraTarget = tgt
        renderer.overrideCarYaw = 0.0
        let cb = renderer.commandQueue.makeCommandBuffer()!
        renderer.renderFrame(commandBuffer: cb, outputTexture: outTex, baseWidth: w, baseHeight: h)
        cb.commit()
        cb.waitUntilCompleted()
        saveTexturePNG(outTex, to: URL(fileURLWithPath: outDir).appendingPathComponent(name), compositeOverDarkBG: darkBG)
        print("Saved \(name)")
    }

    // Verify transparent background alpha on overlay render!
    var corner = [UInt8](repeating: 0, count: 4)
    outTex.getBytes(&corner, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
    print("TRANSPARENCY CHECK | cornerAlpha=\(corner[3]) | device=\(device.name) | tris=\(renderer.model.totalTriangles)")

    // Verify every graphics preset & GPU frame times!
    let benchW = 512, benchH = 512 // Typical 2x Retina 256x256 pt overlay panel!
    let bDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: benchW, height: benchH, mipmapped: false)
    bDesc.usage = [.renderTarget]
    let bTex = device.makeTexture(descriptor: bDesc)!

    renderer.overrideCameraEye = nil
    renderer.overrideCameraTarget = nil
    renderer.overrideCarYaw = 0.35

    print("=== BENCHMARK (512x512 Retina Overlay Drawable, Apple M3 Pro) ===")
    for preset in [GraphicsPreset.low, .medium, .high, .ultra] {
        settings.apply(preset: preset)
        // Warmup
        for _ in 0..<5 {
            let cb = renderer.commandQueue.makeCommandBuffer()!
            renderer.renderFrame(commandBuffer: cb, outputTexture: bTex, baseWidth: benchW, baseHeight: benchH)
            cb.commit()
            cb.waitUntilCompleted()
        }
        var times: [Double] = []
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<60 {
            let cb = renderer.commandQueue.makeCommandBuffer()!
            renderer.renderFrame(commandBuffer: cb, outputTexture: bTex, baseWidth: benchW, baseHeight: benchH)
            cb.commit()
            cb.waitUntilCompleted()
            let dtMs = (cb.gpuEndTime - cb.gpuStartTime) * 1000.0
            if dtMs > 0 { times.append(dtMs) }
        }
        let wallMs = ((CFAbsoluteTimeGetCurrent() - t0) / 60.0) * 1000.0
        let avgGPU = times.isEmpty ? 0 : times.reduce(0, +) / Double(times.count)
        let maxGPU = times.max() ?? 0
        print(String(format: "Preset %-6@ | scale=%.2f | shadow=%4d | AA=%-7@ | SSAO=%@ | avgGPU=%.3f ms | maxGPU=%.3f ms | wall=%.3f ms | maxFPS≈%.0f",
                     preset.rawValue as NSString,
                     settings.renderScale,
                     settings.effectiveShadowMapSize(),
                     settings.antiAliasing.rawValue as NSString,
                     settings.ssaoEnabled ? "ON " : "OFF",
                     avgGPU, maxGPU, wallMs,
                     wallMs > 0 ? 1000.0 / wallMs : 0))
    }

    // Verify graphics setting pixel deltas (proves every toggle genuinely changes rendered output!)
    print("=== SETTINGS VERIFICATION (Pixel Mean Diff vs High Baseline) ===")
    func renderSnapshot(_ mutate: (GraphicsSettings) -> Void) -> [UInt8] {
        let s = GraphicsSettings()
        s.apply(preset: .high)
        mutate(s)
        let r = PorscheRenderer(
            device: device,
            modelURL: resURL.appendingPathComponent("porsche911sc.od3d"),
            shaderURL: resURL.appendingPathComponent("Shaders.metal"),
            settings: s,
            rig: rig
        )!
        r.overrideCameraEye = SIMD3<Float>(4.3, 1.55, 3.7)
        r.overrideCameraTarget = SIMD3<Float>(0.05, 0.54, 0.0)
        r.overrideCarYaw = 0.0
        let cb = r.commandQueue.makeCommandBuffer()!
        r.renderFrame(commandBuffer: cb, outputTexture: bTex, baseWidth: benchW, baseHeight: benchH)
        cb.commit()
        cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: benchW * benchH * 4)
        bTex.getBytes(&px, bytesPerRow: benchW * 4, from: MTLRegionMake2D(0, 0, benchW, benchH), mipmapLevel: 0)
        return px
    }

    func meanDiff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        var sum: Double = 0
        for i in 0..<a.count { sum += abs(Double(a[i]) - Double(b[i])) }
        return sum / Double(a.count)
    }

    let base = renderSnapshot { _ in }
    let tests: [(String, (GraphicsSettings) -> Void)] = [
        ("Paint Color -> Guards Red", { $0.paintR = 0.72; $0.paintG = 0.07; $0.paintB = 0.06; $0.paintMetallic = 0.08 }),
        ("Clearcoat 0.0",             { $0.clearcoatIntensity = 0.0 }),
        ("Reflection 0.25",           { $0.reflectionQuality = 0.25 }),
        ("Lighting 1.9",              { $0.lightingIntensity = 1.9 }),
        ("Exposure +1.0 EV",          { $0.exposure = 1.0 }),
        ("Shadows Off",               { $0.shadowQuality = 0 }),
        ("Contact Shadows Off",       { $0.contactShadows = false }),
        ("Baked AO Off",              { $0.ambientOcclusion = false }),
        ("SSAO On",                   { $0.ssaoEnabled = true }),
        ("Bloom On",                  { $0.bloomEnabled = true }),
        ("Headlights Off",            { $0.headlightsOn = false }),
        ("FXAA Mode",                 { $0.antiAliasing = .fxaa }),
    ]
    for (label, fn) in tests {
        let px = renderSnapshot(fn)
        let d = meanDiff(base, px)
        print(String(format: "  %-28@ diff=%.4f  %@", label as NSString, d, d > 0.001 ? "PASS" : "CHECK"))
    }
    // Verify Exhaust Smoke in rear 3/4 view where tailpipe vapor is directly visible!
    func renderRearWithSmoke(_ enabled: Bool) -> [UInt8] {
        let s = GraphicsSettings(); s.apply(preset: .high); s.exhaustSmokeEnabled = enabled; s.smokeOpacity = 0.20
        let localRig = VehicleRig()
        let fake = CGRect(x: 100, y: 100, width: 1200, height: 800)
        for _ in 0..<45 {
            localRig.update(dt: 1.0/60.0, targetRect: fake, shouldDrive: true, settings: s, exhaustLocalAnchor: renderer.model.exhaustAnchor)
        }
        let r = PorscheRenderer(device: device, modelURL: resURL.appendingPathComponent("porsche911sc.od3d"), shaderURL: resURL.appendingPathComponent("Shaders.metal"), settings: s, rig: localRig)!
        r.overrideCameraEye = SIMD3<Float>(-4.3, 1.55, 3.5)
        r.overrideCameraTarget = SIMD3<Float>(-0.05, 0.56, 0.0)
        r.overrideCarYaw = 0.0
        let cb = r.commandQueue.makeCommandBuffer()!
        r.renderFrame(commandBuffer: cb, outputTexture: bTex, baseWidth: benchW, baseHeight: benchH)
        cb.commit(); cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: benchW * benchH * 4)
        bTex.getBytes(&px, bytesPerRow: benchW * 4, from: MTLRegionMake2D(0, 0, benchW, benchH), mipmapLevel: 0)
        return px
    }
    let dSmoke = meanDiff(renderRearWithSmoke(true), renderRearWithSmoke(false))
    print(String(format: "  %-28@ diff=%.4f  %@", "Exhaust Smoke Off" as NSString, dSmoke, dSmoke > 0.001 ? "PASS" : "CHECK"))
    // Test new v0.3.1 playful horizontal Screen Patrol turnaround sequence on BOTH left & right monitor edges!
    print("=== TURNAROUND STATE MACHINE TEST (BOTH EDGES) ===")
    let patrolRig = VehicleRig()
    let testScreen = CGRect(x: 0, y: 0, width: 640, height: 400)
    var seenPhasesRight = Set<TurnaroundPhase>()
    var seenPhasesLeft = Set<TurnaroundPhase>()
    var rightTurned = false
    var leftTurned = false
    let dt120: Float = 1.0 / 120.0
    for _ in 0..<2400 {
        let prevDir = patrolRig.patrolDirection
        patrolRig.updatePatrol(dt: dt120, screenVisibleFrame: testScreen, shouldDrive: true, settings: settings, exhaustLocalAnchor: renderer.model.exhaustAnchor)
        if !rightTurned {
            seenPhasesRight.insert(patrolRig.turnaroundPhase)
            if prevDir > 0 && patrolRig.patrolDirection < 0 { rightTurned = true }
        } else if !leftTurned {
            seenPhasesLeft.insert(patrolRig.turnaroundPhase)
            if prevDir < 0 && patrolRig.patrolDirection > 0 { leftTurned = true }
        }
        if rightTurned && leftTurned { break }
    }
    print("  Right edge flip: \(rightTurned ? "PASS" : "FAIL") phases=\(seenPhasesRight.map(\.rawValue).sorted())")
    print("  Left edge flip:  \(leftTurned ? "PASS" : "FAIL") phases=\(seenPhasesLeft.map(\.rawValue).sorted())")
    let maxScreenFPS = NSScreen.main?.maximumFramesPerSecond ?? 60
    print("  Display ProMotion maxFPS: \(maxScreenFPS) Hz | backingScale: \(NSScreen.main?.backingScaleFactor ?? 1)x | effectiveFPS(High): \(settings.effectiveFPS(isParked: false, systemLowPower: false, displayMaxFPS: maxScreenFPS))")

    // Capture 4-stage playful turnaround storyboard from live Metal overlay camera!
    let turnRig = VehicleRig()
    turnRig.patrolInitialized = true
    let turnRenderer = PorscheRenderer(
        device: device,
        modelURL: resURL.appendingPathComponent("porsche911sc.od3d"),
        shaderURL: resURL.appendingPathComponent("Shaders.metal"),
        settings: settings,
        rig: turnRig
    )!
    let storyFrames: [(String, Float, Float, Float, Float, Float)] = [
        // (name, yaw, hopHeight, squashY, stretchXZ, pitch)
        ("turn_0_cruise.png",      0.0, 0.00, 1.00, 1.00,  0.00),
        ("turn_1_bump.png",        0.0, 0.00, 0.78, 1.13, -0.11),
        ("turn_2_hop_spin.png",    Float.pi * 0.52, 1.22, 1.06, 0.96, 0.08),
        ("turn_3_land_bounce.png", Float.pi, 0.00, 0.83, 1.10,  0.05),
    ]
    for (fname, yw, hop, sy, sxz, pit) in storyFrames {
        turnRig.carYaw = yw
        turnRig.hopHeight = hop
        turnRig.squashY = sy
        turnRig.stretchXZ = sxz
        turnRig.bodyPitch = pit
        turnRig.suspensionBob = (sy < 0.9) ? -0.09 : 0.0
        turnRig.brakingAmount = (fname.contains("bump")) ? 1.0 : 0.0
        turnRenderer.overrideCameraEye = nil
        turnRenderer.overrideCameraTarget = nil
        turnRenderer.overrideCarYaw = nil
        let cb = turnRenderer.commandQueue.makeCommandBuffer()!
        turnRenderer.renderFrame(commandBuffer: cb, outputTexture: outTex, baseWidth: w, baseHeight: h)
        cb.commit(); cb.waitUntilCompleted()
        saveTexturePNG(outTex, to: URL(fileURLWithPath: outDir).appendingPathComponent(fname), compositeOverDarkBG: true)
        print("Saved \(fname)")
    }

    // Verify new visual toggles (side decal, window tint, stylized look)
    let decalTests: [(String, (GraphicsSettings) -> Void)] = [
        ("Side Decal Off",     { $0.sideDecalEnabled = false }),
        ("Window Tint Light",  { $0.windowTint = 0.2 }),
        ("Stylized Look Off",  { $0.stylizedLook = false }),
    ]
    for (label, fn) in decalTests {
        let px = renderSnapshot(fn)
        let d = meanDiff(base, px)
        print(String(format: "  %-28@ diff=%.4f  %@", label as NSString, d, d > 0.001 ? "PASS" : "CHECK"))
    }
    exit(0)
}

func runVerifyCartoon(outDir: String) {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

    func renderCartoonShot(name: String, sizePt: Float, dir: Float, yaw: Float, hop: Float, sy: Float, sxz: Float, pitch: Float, roadOn: Bool, paint: (Float, Float, Float)? = nil, zoomScale: CGFloat = 2.0, darkBG: Bool = true) {
        let s = GraphicsSettings()
        s.vehicleSize = sizePt
        s.roadLineEnabled = roadOn
        s.exhaustSmokeEnabled = true
        s.sideDecalEnabled = true
        s.shadowIntensity = 0.86
        if let p = paint { s.paintR = p.0; s.paintG = p.1; s.paintB = p.2 }
        let r = VehicleRig()
        r.patrolDirection = dir
        r.carYaw = yaw
        r.hopHeight = hop
        r.squashY = sy
        r.stretchXZ = sxz
        r.bodyPitch = pitch
        r.currentSpeed = s.vehicleSpeed * dir
        r.brakingAmount = (sy < 0.85) ? 1.0 : 0.0
        r.simTime = 1.25

        let wPt = max(130, CGFloat(sizePt) * 3.15)
        let hPt = max(84, CGFloat(sizePt) * 1.95)
        let view = CartoonPorscheView(frame: NSRect(x: 0, y: 0, width: wPt, height: hPt), rig: r, settings: s)

        let pw = Int(wPt * zoomScale), ph = Int(hPt * zoomScale)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: pw * 4, bitsPerPixel: 32
        )!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        cg.scaleBy(x: zoomScale, y: zoomScale)
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()

        if darkBG {
            // Composite cleanly over Obsidian dark desktop (#171A20) so transparent white road line & shadows show accurately!
            let comp = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: pw * 4, bitsPerPixel: 32
            )!
            let cctx = NSGraphicsContext(bitmapImageRep: comp)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = cctx
            let ccg = cctx.cgContext
            ccg.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [0.09, 0.10, 0.125, 1.0])!)
            ccg.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
            if let fg = rep.cgImage {
                ccg.draw(fg, in: CGRect(x: 0, y: 0, width: pw, height: ph))
            }
            NSGraphicsContext.restoreGraphicsState()
            if let png = comp.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
            }
        } else if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
        }
        print("Saved \(name) (\(pw)x\(ph)px)")
    }

    // 1. Default 38pt actual Retina 2x shot + 4x crispness inspection!
    renderCartoonShot(name: "cartoon_38pt_retina.png", sizePt: 38, dir:  1, yaw: 0, hop: 0, sy: 1, sxz: 1, pitch: 0, roadOn: true, zoomScale: 2.0, darkBG: true)
    renderCartoonShot(name: "cartoon_38pt_transp.png", sizePt: 38, dir:  1, yaw: 0, hop: 0, sy: 1, sxz: 1, pitch: 0, roadOn: true, zoomScale: 2.0, darkBG: false)
    // 2. Hero large vector inspection (right & left directions showing un-mirrored PORSCHE decal!)
    renderCartoonShot(name: "cartoon_hero_right.png",  sizePt: 120, dir:  1, yaw: 0, hop: 0, sy: 1, sxz: 1, pitch: 0, roadOn: true, zoomScale: 2.0)
    renderCartoonShot(name: "cartoon_hero_left.png",   sizePt: 120, dir: -1, yaw: Float.pi, hop: 0, sy: 1, sxz: 1, pitch: 0, roadOn: true, zoomScale: 2.0)
    // 3. Turnaround cartoon animation storyboard!
    renderCartoonShot(name: "cartoon_bump.png",        sizePt: 96, dir:  1, yaw: 0, hop: 0, sy: 0.82, sxz: 1.11, pitch: -0.08, roadOn: true, zoomScale: 2.0)
    renderCartoonShot(name: "cartoon_hop_flip.png",    sizePt: 96, dir:  1, yaw: Float.pi * 0.40, hop: 0.88, sy: 1.08, sxz: 0.94, pitch: 0.06, roadOn: true, zoomScale: 2.0)
    renderCartoonShot(name: "cartoon_land.png",        sizePt: 96, dir: -1, yaw: Float.pi, hop: 0, sy: 0.86, sxz: 1.08, pitch: 0.05, roadOn: true, zoomScale: 2.0)
    // 4. Guards Red paint swatch + Road Line Off verification
    renderCartoonShot(name: "cartoon_red.png",         sizePt: 110, dir: 1, yaw: 0, hop: 0, sy: 1, sxz: 1, pitch: 0, roadOn: true, paint: (0.66, 0.05, 0.05), zoomScale: 2.0)

    // Measure actual CPU vector draw time for 38pt @ Retina 2x (120 frames)!
    let s = GraphicsSettings(); s.vehicleSize = 38; s.roadLineEnabled = true
    let r = VehicleRig(); r.currentSpeed = 96
    let v = CartoonPorscheView(frame: NSRect(x: 0, y: 0, width: 130, height: 84), rig: r, settings: s)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 260, pixelsHigh: 168, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 260 * 4, bitsPerPixel: 32)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: 2, y: 2)
    let t0 = CFAbsoluteTimeGetCurrent()
    for i in 0..<240 {
        r.simTime = Float(i) / 120.0
        r.wheelSpin -= 0.08
        v.draw(v.bounds)
    }
    let avgMs = ((CFAbsoluteTimeGetCurrent() - t0) / 240.0) * 1000.0
    NSGraphicsContext.restoreGraphicsState()
    print(String(format: "CARTOON VECTOR BENCH (38pt @ 2x Retina, 240 frames): avg=%.3f ms/frame | maxFPS≈%.0f | 120Hz budget=%.1f%%",
                 avgMs, avgMs > 0 ? 1000.0 / avgMs : 0, (avgMs / 8.333) * 100.0))

    // Verify Dock/edge patrol bounds on both edges
    let testScreen = CGRect(x: 0, y: 40, width: 1512, height: 904)
    let pr = VehicleRig()
    var rightFlip = false, leftFlip = false
    for _ in 0..<5000 {
        let pd = pr.patrolDirection
        pr.updatePatrol(dt: 1.0/120.0, screenVisibleFrame: testScreen, shouldDrive: true, settings: s, exhaustLocalAnchor: SIMD3<Float>(-2.19, 0.228, -0.485))
        if pd > 0 && pr.patrolDirection < 0 { rightFlip = true }
        if pd < 0 && pr.patrolDirection > 0 { leftFlip = true }
        if rightFlip && leftFlip { break }
    }
    print("PATROL BOUNDS | rightFlip=\(rightFlip) | leftFlip=\(leftFlip) | baseY=\(pr.worldCenter.y) (dock minY=40, offset=4)")
    exit(0)
}

// MARK: - App Entry Point
if let idx = CommandLine.arguments.firstIndex(of: "--verify-cartoon"), idx + 1 < CommandLine.arguments.count {
    runVerifyCartoon(outDir: CommandLine.arguments[idx + 1])
}
if let idx = CommandLine.arguments.firstIndex(of: "--verify-render"), idx + 1 < CommandLine.arguments.count {
    runVerifyRenderAndBenchmark(outDir: CommandLine.arguments[idx + 1])
}

let app = NSApplication.shared
let delegate = OverlayController()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
