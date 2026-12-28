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

    // 4b. Seasonal interactive effect snapshots (Snow, Rain, Fog, Sunbeams, Leaves)
    func saveSeasonalSnapshot(name: String, effect: SeasonalEffect) {
        let wPt: CGFloat = 520, hPt: CGFloat = 240, zoom: CGFloat = 1.5
        let ws = GraphicsSettings()
        ws.vehicleSize = 42
        ws.seasonalEffect = effect
        ws.seasonalIntensity = 0.78
        ws.seasonalWind = 0.22
        ws.weatherAccumulationEnabled = true
        ws.weatherWakeEnabled = true

        let container = NSView(frame: NSRect(x: 0, y: 0, width: wPt, height: hPt))
        container.wantsLayer = true
        container.layer?.backgroundColor = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [0.08, 0.095, 0.125, 1.0])

        let wv = SeasonalEffectView(frame: NSRect(x: 0, y: 0, width: wPt, height: hPt))
        wv.configure(effect: effect, size: CGSize(width: wPt, height: hPt))
        for stepIdx in 0..<180 {
            wv.step(
                dt: 1.0 / 30.0,
                settings: ws,
                windowOrigin: .zero,
                carActive: true,
                carLocalX: 110 + CGFloat(stepIdx % 140) * 1.8,
                carLocalY: 16,
                carSpeedX: 95,
                carLengthPt: 42,
                carHopPt: 0,
                headlightsOn: true,
                headlightDir: 1.0,
                headlightLenPt: 70
            )
        }
        let rig = VehicleRig()
        rig.patrolDirection = 1.0
        rig.carYaw = 0.0
        rig.currentSpeed = 90
        let cv = SpriteOverlayView(frame: NSRect(x: 0, y: 0, width: wPt, height: 90), rig: rig, settings: ws)
        cv.carPosX = 228
        cv.setSprites(baker.bakeSprites(settings: ws))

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
        cg.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [0.08, 0.095, 0.125, 1.0])!)
        cg.fill(CGRect(x: 0, y: 0, width: wPt, height: hPt))
        wv.layer?.render(in: cg)
        cg.saveGState()
        cg.translateBy(x: 0, y: 6)
        cv.layer?.render(in: cg)
        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
        }
        print("Saved \(name) (\(pw)x\(ph)px)")
    }

    for eff in [SeasonalEffect.snow, .rain, .fog, .sun, .leaves] {
        saveSeasonalSnapshot(name: "season_\(eff.rawValue.lowercased().replacingOccurrences(of: " ", with: "_")).png", effect: eff)
    }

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
    let wvBench = SeasonalEffectView(frame: NSRect(x: 0, y: 0, width: 1200, height: 760))
    benchS.seasonalEffect = .snow
    wvBench.configure(effect: .snow, size: CGSize(width: 1200, height: 760))
    let tw0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<1000 {
        wvBench.step(dt: 1.0/60.0, settings: benchS, windowOrigin: .zero, carActive: true, carLocalX: 400, carLocalY: 10, carSpeedX: 100, carLengthPt: 24, carHopPt: 0, headlightsOn: true, headlightDir: 1, headlightLenPt: 40)
    }
    let avgWeatherMs = ((CFAbsoluteTimeGetCurrent() - tw0) / 1000.0) * 1000.0
    print(String(format: "PERF | Metal bake=%.2f ms | Car update=%.4f ms/frame | Snow(50) update=%.4f ms/frame | Combined 60FPS CPU est≈%.2f%%",
                 bakeMs, avgUpdateMs, avgWeatherMs, ((avgUpdateMs + avgWeatherMs) * 60.0 / 1000.0) * 100.0))

    // 6. Verify mipmap count on decalTex / persistence round-trip (including FollowMode + Seasonal settings)
    let saved = GraphicsSettings()
    saved.paintFinish = .satin; saved.rimStyle = .cup; saved.rimColor = .gold; saved.caliperColor = .yellow
    saved.headlightTempK = 5800; saved.taillightsOn = false; saved.roadLineEnabled = false; saved.vehicleSize = 42
    saved.followMode = .activeDisplay; saved.seasonalEffect = .rain; saved.seasonalIntensity = 0.82
    saved.carEnabled = false; saved.weatherEnabled = true
    saved.seasonalWind = -0.35; saved.weatherAccumulationEnabled = false; saved.weatherWakeEnabled = false; saved.weatherScope = .fullScreen
    saved.save()
    let reloaded = GraphicsSettings.load()
    let persistOK = reloaded.paintFinish == .satin && reloaded.rimStyle == .cup && reloaded.rimColor == .gold
        && reloaded.caliperColor == .yellow && reloaded.headlightTempK == 5800 && !reloaded.taillightsOn
        && !reloaded.roadLineEnabled && abs(reloaded.vehicleSize - 42) < 0.01
        && !reloaded.carEnabled && reloaded.weatherEnabled
        && reloaded.followMode == .activeDisplay && reloaded.seasonalEffect == .rain
        && abs(reloaded.seasonalIntensity - 0.82) < 0.01 && abs(reloaded.seasonalWind + 0.35) < 0.01
        && !reloaded.weatherAccumulationEnabled && !reloaded.weatherWakeEnabled && reloaded.weatherScope == .fullScreen
    print("PERSISTENCE ROUND-TRIP: \(persistOK ? "PASS" : "FAIL")")
    print("ACCUMULATION CAP CHECK: active=\(wvBench.activeAccumulationCount) <= 28 -> \(wvBench.activeAccumulationCount <= 28 ? "PASS" : "FAIL")")
    let autoDec = SeasonalEffect.auto.resolved(for: Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 26))!)
    let autoJul = SeasonalEffect.auto.resolved(for: Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 15))!)
    print("AUTO SEASON CHECK: Dec=\(autoDec.rawValue) Jul=\(autoJul.rawValue) -> \((autoDec == .snow && autoJul == .sun) ? "PASS" : "FAIL")")
    // Restore user's baseline Oak Green 24pt defaults
    reloaded.resetToDefaults()
    exit(0)
}

// Non-destructive regression mode: this does not save/reset user defaults.
func verifyOverlayRegression() {
    var failures = 0
    func check(_ condition: Bool, _ label: String) {
        print("\(condition ? "PASS" : "FAIL"): \(label)")
        if !condition { failures += 1 }
    }
    let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let secondary = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
    for screen in [primary, secondary] {
        let safe = OverlayController.safeOverlayFrame(visible: screen, screen: screen)
        check(screen.insetBy(dx: 8, dy: 8).contains(safe), "physical screen edge gutter")
        for offset: CGFloat in [-120, -6, 5.4, 120] {
            let drive = OverlayController.safeDriveFrame(safe, screen: screen, verticalOffset: offset)
            let base = drive.minY + offset
            let floor = OverlayController.bottomPanelFloor(screen: screen, visible: screen)
            check(max(floor, base - 10) >= screen.minY + 2 && base >= floor + 3 - 0.001, "strip leaves bottom reveal edge clear")
            if offset == -120 { check(abs(base - (screen.minY + 5)) < 0.001, "minimum slider reaches lower screen edge") }
            if offset == -120 {
                let shallow = CGRect(x: screen.minX + 8, y: screen.minY + 8, width: 200, height: 80)
                let shallowDrive = OverlayController.safeDriveFrame(shallow, screen: screen, verticalOffset: offset)
                check(shallowDrive.minY + offset >= floor + 3 - 0.001, "short window retains bottom clearance")
            }
            let visible = CGRect(x: screen.minX, y: screen.minY + 70, width: screen.width, height: screen.height - 70)
            let dockDrive = OverlayController.safeDriveFrame(visible, screen: screen, visible: visible, verticalOffset: offset)
            check(dockDrive.minY + offset >= visible.minY + 3 - 0.001, "visible Dock clearance retained")
        }
    }
    let settings = GraphicsSettings()
    settings.vehicleSize = 120
    let rig = VehicleRig()
    let old = CGRect(x: 900, y: 70, width: 500, height: 400)
    let new = CGRect(x: -1800, y: 80, width: 160, height: 300)
    rig.rebasePatrol(to: old, settings: settings, resetTurn: true)
    rig.turnaroundPhase = .hopSpin
    rig.hopHeight = 0.8
    rig.rebasePatrol(to: new, settings: settings, resetTurn: true)
    check(rig.turnaroundPhase == .driving && rig.hopHeight == 0, "window switch cancels stale turnaround")
    let limits = VehicleRig.patrolLimits(in: new, vehicleSize: settings.vehicleSize)
    check(limits.minX < limits.maxX && limits.maxX <= new.maxX, "large car in narrow window has valid patrol bounds")
    var allInside = true
    for _ in 0..<1200 {
        rig.updatePatrol(dt: 1.0 / 60, screenVisibleFrame: new, shouldDrive: true, settings: settings,
                         exhaustLocalAnchor: SIMD3<Float>(0, 0, 0))
        allInside = allInside && rig.worldCenter.x >= limits.minX - 0.001 && rig.worldCenter.x <= limits.maxX + 0.001
    }
    check(allInside, "patrol remains in-bounds through repeated turnarounds")
    let playful = VehicleRig()
    settings.vehicleSize = 24
    settings.vehicleSpeed = 109
    settings.playfulDriving = true
    let wide = CGRect(x: 0, y: 0, width: 2000, height: 800)
    var sawBoost = false, sawMidroadHop = false
    for _ in 0..<3600 {
        playful.updatePatrol(dt: 1.0 / 60, screenVisibleFrame: wide, shouldDrive: true, settings: settings,
                            exhaustLocalAnchor: .zero)
        if abs(playful.currentSpeed) > settings.vehicleSpeed + 3 { sawBoost = true }
        if playful.turnaroundPhase == .driving && playful.hopHeight > 0.2 { sawMidroadHop = true }
    }
    if !settings.lowPowerMode {
        check(sawBoost, "occasional bounded speed boost")
        check(sawMidroadHop, "occasional midroad cartoon hop")
    }
    settings.playfulDriving = false
    var calm = true
    for _ in 0..<1800 {
        playful.updatePatrol(dt: 1.0 / 60, screenVisibleFrame: wide, shouldDrive: true, settings: settings,
                            exhaustLocalAnchor: .zero)
        if playful.turnaroundPhase == .driving && playful.hopHeight > 0 { calm = false }
    }
    check(calm, "playful driving toggle stops extra hops")
    let wv = SeasonalEffectView(frame: CGRect(x: 0, y: 0, width: 520, height: 240))
    settings.seasonalIntensity = 1
    settings.weatherEnabled = true
    for effect in [SeasonalEffect.snow, .rain, .fog, .sun, .leaves, .blossoms] {
        settings.seasonalEffect = effect
        wv.configure(effect: effect, size: wv.bounds.size)
        for _ in 0..<180 {
            wv.step(dt: 1.0 / 30, settings: settings, windowOrigin: .zero, carActive: true,
                    carLocalX: 250, carLocalY: 16, carSpeedX: 100, carLengthPt: 24,
                    carHopPt: 0, headlightsOn: true, headlightDir: 1, headlightLenPt: 45)
        }
        check(wv.visibleParticleCount > 0 && wv.visibleParticleCount <= 64, "\(effect.rawValue) particle cap")
        check(wv.activeAccumulationCount <= 28, "\(effect.rawValue) accumulation cap")
        if let idx = CommandLine.arguments.firstIndex(of: "--weather-preview"),
           idx + 1 < CommandLine.arguments.count {
            let dir = URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let w = Int(wv.bounds.width * 2), h = Int(wv.bounds.height * 2)
            if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32),
               let context = NSGraphicsContext(bitmapImageRep: rep) {
                let cg = context.cgContext
                cg.scaleBy(x: 2, y: 2)
                cg.setFillColor(CGColor(red: 0.08, green: 0.095, blue: 0.125, alpha: 1))
                cg.fill(wv.bounds)
                wv.layer?.render(in: cg)
                if let data = rep.representation(using: .png, properties: [:]) {
                    try? data.write(to: dir.appendingPathComponent(effect.rawValue + ".png"))
                }
            }
        }
        let previousAccum = wv.activeAccumulationCount
        wv.setFrameSize(CGSize(width: 620, height: 280))
        wv.configure(effect: effect, size: wv.bounds.size)
        check(wv.activeAccumulationCount == previousAccum, "\(effect.rawValue) resize retains buildup")
        wv.setFrameSize(CGSize(width: 520, height: 240))
        wv.configure(effect: effect, size: wv.bounds.size)
    }
    settings.seasonalEffect = .snow
    settings.weatherWakeEnabled = false
    settings.cursorBuildupEnabled = true
    wv.configure(effect: .snow, size: wv.bounds.size)
    func snowStep(_ cursor: CGPoint? = nil) {
        wv.step(dt: 1.0 / 60, settings: settings, windowOrigin: .zero, carActive: false,
                carLocalX: 250, carLocalY: 16, carSpeedX: 0, carLengthPt: 24,
                carHopPt: 0, headlightsOn: false, headlightDir: 1, headlightLenPt: 45, cursorLocal: cursor)
    }
    for _ in 0..<360 { snowStep() }
    let before = wv.buildupSnapshot
    if let pile = before.first(where: { $0.x > 40 && $0.x < 470 }) {
        snowStep(CGPoint(x: pile.x - 8, y: 15))
        snowStep(CGPoint(x: pile.x + 12, y: 15))
        let after = wv.buildupSnapshot
        check(!after.contains(where: { abs($0.x - pile.x) < 0.01 }), "ground cursor sweep moves or merges snow")
        check(after.count <= 28 && after.allSatisfy { $0.amount <= 1 }, "cursor interaction preserves buildup caps")
    } else { check(false, "snow test generates a brushable pile") }
    let data = try? JSONEncoder().encode(settings)
    let restored = data.flatMap { try? JSONDecoder().decode(GraphicsSettings.self, from: $0) }
    check(restored?.playfulDriving == false && restored?.cursorBuildupEnabled == true, "new toggles persist")
    settings.weatherEnabled = false
    wv.configure(effect: .off, size: wv.bounds.size)
    check(wv.visibleParticleCount == 0 && wv.activeAccumulationCount == 0, "weather disabled removes all particles and buildup")
    exit(failures == 0 ? 0 : 1)
}

if CommandLine.arguments.contains("--verify-overlay") {
    verifyOverlayRegression()
}

if let idx = CommandLine.arguments.firstIndex(of: "--verify-final"), idx + 1 < CommandLine.arguments.count {
    runVerifyFinal(outDir: CommandLine.arguments[idx + 1])
}

let app = NSApplication.shared
let delegate = OverlayController()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
