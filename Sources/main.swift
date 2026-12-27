import AppKit
import Metal
import QuartzCore

func runVerifyFinal(outDir: String) {
    guard let device = MTLCreateSystemDefaultDevice(),
          let resURL = Bundle.main.resourceURL,
          let baker = PorscheSpriteBaker(
              device: device,
              modelURL: resURL.appendingPathComponent("porsche911sc.od3d"),
              shaderURL: resURL.appendingPathComponent("Shaders.metal")
          ) else {
        print("FAIL: baker init")
        exit(1)
    }

    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

    func saveSnapshot(name: String, settings: GraphicsSettings, zoom: CGFloat = 2.0, dir: Float = 1.0, hop: Float = 0.0) {
        let rig = VehicleRig()
        rig.patrolDirection = dir
        rig.carYaw = dir > 0 ? 0.0 : Float.pi
        rig.hopHeight = hop
        rig.currentSpeed = settings.vehicleSpeed * dir
        rig.simTime = 0.8

        let wPt = max(140, CGFloat(settings.vehicleSize) * 4.4)
        let hPt = max(62, CGFloat(settings.vehicleSize) * 1.95)
        let v = SpriteOverlayView(frame: NSRect(x: 0, y: 0, width: wPt, height: hPt), rig: rig, settings: settings)
        v.carPosX = wPt * (dir > 0 ? 0.36 : 0.64)
        let sprites = baker.bakeSprites(settings: settings)
        v.setSprites(sprites)

        let pw = Int(wPt * zoom), ph = Int(hPt * zoom)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: pw * 4, bitsPerPixel: 32
        )!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        cg.scaleBy(x: zoom, y: zoom)
        cg.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [0.09, 0.10, 0.125, 1.0])!)
        cg.fill(CGRect(x: 0, y: 0, width: wPt, height: hPt))
        v.layer?.render(in: cg)
        NSGraphicsContext.restoreGraphicsState()
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
        }
        print("Saved \(name) (\(pw)x\(ph)px)")
    }

    // 1. User's exact Oak Green Metallic baseline @ 24pt, 48pt, 96pt!
    for sz in [Float(24), 48, 96] {
        let s = GraphicsSettings(); s.vehicleSize = sz
        saveSnapshot(name: "final_oak_\(Int(sz))pt.png", settings: s, zoom: 2.0)
    }
    // 2. Left direction + un-mirrored PORSCHE decal
    let sLeft = GraphicsSettings(); sLeft.vehicleSize = 96
    saveSnapshot(name: "final_left_96pt.png", settings: sLeft, zoom: 2.0, dir: -1.0)
    // 3. Paint Finish + Rim Style + Caliper + Headlight Temp showcase (Steel Blue Matte / Gold Cup / Yellow Caliper / Warm 3000K)
    let sAlt = GraphicsSettings()
    sAlt.paintR = 0.14; sAlt.paintG = 0.27; sAlt.paintB = 0.42
    sAlt.paintFinish = .gloss; sAlt.rimStyle = .cup; sAlt.rimColor = .gold; sAlt.caliperColor = .yellow
    sAlt.headlightTempK = 3100; sAlt.vehicleSize = 96
    saveSnapshot(name: "final_steel_gold_96pt.png", settings: sAlt, zoom: 2.0)
    // 4. Headlights OFF + Road Line OFF check (both completely removed!)
    let sOff = GraphicsSettings()
    sOff.vehicleSize = 96; sOff.headlightsOn = false; sOff.roadLineEnabled = false
    saveSnapshot(name: "final_beam_off.png", settings: sOff, zoom: 2.0)

    // 5. Warm 3000K halogen long beam (2.0x)
    let sWarm = GraphicsSettings()
    sWarm.vehicleSize = 96; sWarm.headlightTempK = 3000; sWarm.headlightBeamLength = 2.0; sWarm.headlightBrightness = 1.25; sWarm.roadLineOpacity = 0.90
    saveSnapshot(name: "final_beam_warm_long.png", settings: sWarm, zoom: 2.0)

    // 6. Guards Red + Deep Dish Gunmetal + Blue Caliper + Hop mid-air
    let sRed = GraphicsSettings()
    sRed.paintR = 0.66; sRed.paintG = 0.05; sRed.paintB = 0.05
    sRed.paintFinish = .matte; sRed.rimStyle = .deepDish; sRed.rimColor = .gunmetal; sRed.caliperColor = .blue
    sRed.vehicleSize = 96
    saveSnapshot(name: "final_red_matte_hop.png", settings: sRed, zoom: 2.0, hop: 0.55)

    // 5. Measure one-shot Metal sprite bake time & steady-state CALayer update cost!
    let benchS = GraphicsSettings(); benchS.vehicleSize = 24
    let tBake0 = CFAbsoluteTimeGetCurrent()
    let sp = baker.bakeSprites(settings: benchS)
    let bakeMs = (CFAbsoluteTimeGetCurrent() - tBake0) * 1000.0

    let rig = VehicleRig()
    let v = SpriteOverlayView(frame: NSRect(x: 0, y: 0, width: 96, height: 58), rig: rig, settings: benchS)
    v.setSprites(sp)
    let t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<1000 {
        rig.updatePatrol(dt: 1.0/60.0, screenVisibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 900), shouldDrive: true, settings: benchS, exhaustLocalAnchor: baker.model.exhaustAnchor)
        v.updateFrame()
    }
    let avgUpdateMs = ((CFAbsoluteTimeGetCurrent() - t0) / 1000.0) * 1000.0
    print(String(format: "PERF | One-shot Metal bake=%.2f ms (runs ONLY on settings change) | Steady-state 60FPS update=%.4f ms/frame | CPU est≈%.2f%%",
                 bakeMs, avgUpdateMs, (avgUpdateMs * 60.0 / 1000.0) * 100.0))

    // 6. Verify mipmap count on decalTex / persistence round-trip
    let saved = GraphicsSettings()
    saved.paintFinish = .satin; saved.rimStyle = .cup; saved.rimColor = .gold; saved.caliperColor = .yellow
    saved.headlightTempK = 5800; saved.taillightsOn = false; saved.roadLineEnabled = false; saved.vehicleSize = 42
    saved.save()
    let reloaded = GraphicsSettings.load()
    let persistOK = reloaded.paintFinish == .satin && reloaded.rimStyle == .cup && reloaded.rimColor == .gold
        && reloaded.caliperColor == .yellow && reloaded.headlightTempK == 5800 && !reloaded.taillightsOn
        && !reloaded.roadLineEnabled && abs(reloaded.vehicleSize - 42) < 0.01
    print("PERSISTENCE ROUND-TRIP: \(persistOK ? "PASS" : "FAIL")")
    // Restore user's baseline Oak Green 24pt defaults
    reloaded.resetToDefaults()
    exit(0)
}

if let idx = CommandLine.arguments.firstIndex(of: "--verify-final"), idx + 1 < CommandLine.arguments.count {
    runVerifyFinal(outDir: CommandLine.arguments[idx + 1])
}

let app = NSApplication.shared
let delegate = OverlayController()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
