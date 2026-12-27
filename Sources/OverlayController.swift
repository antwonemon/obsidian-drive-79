import AppKit
import ApplicationServices
import MetalKit
import QuartzCore

/// Native macOS click-through overlay controller tracking the active VS Code window.
/// Preserves bundle ID, supports multiple displays, Spaces, fullscreen, notch avoidance,
/// zero focus stealing, and complete rendering suspension when hidden.
final class OverlayController: NSObject, NSApplicationDelegate {
    let settings = GraphicsSettings.load()
    let rig = VehicleRig()
    let openCode = OpenCodeMonitor()

    var panel: NSPanel!
    var mtkView: MTKView!
    var renderer: PorscheRenderer!
    var statusItem: NSStatusItem!
    var statusLineItem: NSMenuItem!
    var settingsWindowController: SettingsWindowController?

    private var tickTimer: Timer?
    private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var tickCount: Int = 0
    private var targetRect: CGRect?
    private var isOverlayVisible: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            NSLog("Obsidian Drive '79: No Metal GPU available.")
            NSApp.terminate(nil)
            return
        }

        let resURL = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        let modelURL = resURL.appendingPathComponent("porsche911sc.od3d")
        let shaderURL = resURL.appendingPathComponent("Shaders.metal")

        guard let r = PorscheRenderer(device: device, modelURL: modelURL, shaderURL: shaderURL, settings: settings, rig: rig) else {
            NSLog("Obsidian Drive '79: Failed to initialize PorscheRenderer.")
            NSApp.terminate(nil)
            return
        }
        self.renderer = r

        let panelW = computePanelWidth()
        let panelH = computePanelHeight()
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelW, height: panelH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        mtkView = MTKView(frame: NSRect(x: 0, y: 0, width: panelW, height: panelH), device: device)
        mtkView.delegate = renderer
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.framebufferOnly = false
        mtkView.isPaused = false
        mtkView.enableSetNeedsDisplay = false
        mtkView.preferredFramesPerSecond = currentDesiredFPS()
        mtkView.layer?.isOpaque = false
        if let ml = mtkView.layer as? CAMetalLayer {
            ml.isOpaque = false
            ml.pixelFormat = .bgra8Unorm
            ml.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        }
        panel.contentView = mtkView

        setupStatusBarMenu()

        settings.onChange = { [weak self] in
            DispatchQueue.main.async { self?.applySettingsChange() }
        }

        // Start animation cadence synced to ProMotion / native display max refresh rate!
        let maxFPS = activeDisplayMaxFPS()
        startTimer(fps: maxFPS)
        // Observe app activation, power state, and monitor reconfiguration (hotplug / scaling / ProMotion!)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontmostChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(powerStateChanged),
            name: NSNotification.Name.NSProcessInfoPowerStateDidChange, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenConfigChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    private func computePanelWidth() -> CGFloat {
        // Generous horizontal room for midair 180° spin & subtle exhaust vapor
        return CGFloat(max(150, settings.vehicleSize * 2.15))
    }

    private func computePanelHeight() -> CGFloat {
        // Extra vertical headroom so the playful cartoon hop fits smoothly with zero clipping!
        return CGFloat(max(165, settings.vehicleSize * 2.25))
    }

    private func activeDisplay() -> NSScreen? {
        if let r = targetRect, let s = NSScreen.screens.first(where: { $0.frame.intersects(r) }) {
            return s
        }
        return NSScreen.screens.first(where: { $0.frame.contains(rig.worldCenter) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func activeDisplayMaxFPS() -> Int {
        return max(30, activeDisplay()?.maximumFramesPerSecond ?? 60)
    }

    private func currentDesiredFPS() -> Int {
        return settings.effectiveFPS(
            isParked: rig.isParked,
            systemLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            displayMaxFPS: activeDisplayMaxFPS()
        )
    }

    @objc private func screenConfigChanged() {
        applySettingsChange()
        startTimer(fps: activeDisplayMaxFPS())
    }

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "911"
        let menu = NSMenu()
        statusLineItem = NSMenuItem(title: "Waiting for VS Code", action: nil, keyEquivalent: "")
        menu.addItem(statusLineItem)
        menu.addItem(.separator())

        let settingsMI = NSMenuItem(title: "Graphics Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsMI.target = self
        menu.addItem(settingsMI)

        let pauseMI = NSMenuItem(title: "Pause / Resume", action: #selector(togglePause), keyEquivalent: " ")
        pauseMI.target = self
        menu.addItem(pauseMI)

        let slowerMI = NSMenuItem(title: "Slower", action: #selector(slower), keyEquivalent: "-")
        slowerMI.target = self
        menu.addItem(slowerMI)

        let fasterMI = NSMenuItem(title: "Faster", action: #selector(faster), keyEquivalent: "=")
        fasterMI.target = self
        menu.addItem(fasterMI)

        let presetsMenu = NSMenu()
        for p in [GraphicsPreset.low, .medium, .high, .ultra] {
            let item = NSMenuItem(title: p.rawValue, action: #selector(selectPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = p.rawValue
            presetsMenu.addItem(item)
        }
        let presetRoot = NSMenuItem(title: "Quality Preset", action: nil, keyEquivalent: "")
        presetRoot.submenu = presetsMenu
        menu.addItem(presetRoot)

        menu.addItem(.separator())
        let quitMI = NSMenuItem(title: "Quit Obsidian Drive '79", action: #selector(quit), keyEquivalent: "q")
        quitMI.target = self
        menu.addItem(quitMI)

        statusItem.menu = menu
    }

    private func applySettingsChange() {
        let w = computePanelWidth()
        let h = computePanelHeight()
        panel.setContentSize(NSSize(width: w, height: h))
        mtkView.setFrameSize(NSSize(width: w, height: h))
        mtkView.preferredFramesPerSecond = currentDesiredFPS()
    }

    @objc private func frontmostChanged() {
        tickCount = 0
        updateTick()
    }

    @objc private func powerStateChanged() {
        applySettingsChange()
    }

    @objc func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(settings: settings)
        }
        settingsWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func togglePause() {
        settings.paused.toggle()
        settings.save()
        applySettingsChange()
    }

    @objc func slower() {
        settings.vehicleSpeed = max(20, settings.vehicleSpeed - 20)
        settings.save()
    }

    @objc func faster() {
        settings.vehicleSpeed = min(240, settings.vehicleSpeed + 20)
        settings.save()
    }

    @objc func selectPreset(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let p = GraphicsPreset(rawValue: raw) else { return }
        settings.apply(preset: p)
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    private func startTimer(fps: Int) {
        tickTimer?.invalidate()
        let interval = 1.0 / Double(max(10, fps))
        tickTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.updateTick()
        }
        if let t = tickTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    /// Locate active (or visible if `hideWhenInactive == false`) VS Code window in Cocoa bottom-left screen coordinates.
    private func findVSCodeWindow() -> CGRect? {
        let targetBundleIDs: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
        let front = NSWorkspace.shared.frontmostApplication
        let frontIsVSCode = targetBundleIDs.contains(front?.bundleIdentifier ?? "")

        if settings.hideWhenInactive && !frontIsVSCode {
            return nil
        }

        let targetPIDs: Set<Int>
        if frontIsVSCode, let pid = front?.processIdentifier {
            targetPIDs = [Int(pid)]
        } else {
            targetPIDs = Set(NSWorkspace.shared.runningApplications
                .filter { targetBundleIDs.contains($0.bundleIdentifier ?? "") }
                .map { Int($0.processIdentifier) })
        }
        guard !targetPIDs.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        // Convert CG top-left origin coordinates to Cocoa bottom-left global origin using main screen maxY
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        for w in windows {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int, targetPIDs.contains(pid),
                  let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary),
                  r.width > 240, r.height > 180 else {
                continue
            }
            return CGRect(x: r.minX, y: primaryMaxY - r.maxY, width: r.width, height: r.height)
        }
        return nil
    }

    private func updateTick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(max(now - lastTickTime, 0.0005), 0.05))
        lastTickTime = now
        tickCount += 1

        // Query Core Graphics window bounds occasionally (used for Window Perimeter mode or hideWhenInactive)
        if settings.driveStyle == .windowPerimeter || settings.hideWhenInactive {
            if tickCount % 6 == 1 || targetRect == nil {
                targetRect = findVSCodeWindow()
            }
        } else {
            targetRect = nil
        }

        // Determine visibility
        let visibleFrame = activeDisplay()?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1512, height: 944)
        let shouldHide: Bool
        if settings.driveStyle == .windowPerimeter {
            shouldHide = (targetRect == nil)
        } else if settings.hideWhenInactive {
            let targetBundleIDs: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
            shouldHide = !targetBundleIDs.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
        } else {
            shouldHide = false
        }

        if shouldHide {
            if isOverlayVisible {
                panel.orderOut(nil)
                mtkView.isPaused = true // Complete GPU suspension when hidden!
                isOverlayVisible = false
            }
            statusLineItem.title = settings.driveStyle == .windowPerimeter ? "Waiting for VS Code" : "Hidden (Inactive)"
            return
        }

        // Determine driving state (paused, OpenCode activity, or continuous decorative driving)
        let shouldDrive: Bool
        if settings.paused {
            shouldDrive = false
            statusLineItem.title = "Parked (Paused)"
        } else if settings.activityMode == .openCode {
            let busy = openCode.poll(now: now)
            shouldDrive = busy
            statusLineItem.title = busy ? "Driving (OpenCode Active)" : "Parked (OpenCode Idle)"
        } else {
            shouldDrive = true
            let modeTag = settings.driveStyle == .screenPatrol ? "Patrol" : "Perimeter"
            statusLineItem.title = "\(modeTag) • \(mtkView.preferredFramesPerSecond) FPS (\(activeDisplayMaxFPS())Hz)"
        }

        // Advance kinematic 3D rig (frame-rate independent!)
        if settings.driveStyle == .screenPatrol {
            rig.updatePatrol(dt: dt, screenVisibleFrame: visibleFrame, shouldDrive: shouldDrive, settings: settings, exhaustLocalAnchor: renderer.model.exhaustAnchor)
        } else if let winRect = targetRect {
            rig.update(dt: dt, targetRect: winRect, shouldDrive: shouldDrive, settings: settings, exhaustLocalAnchor: renderer.model.exhaustAnchor)
        }

        // Clamp panel safely inside the active display's visibleFrame (respects menu bar, Dock, notch & Vorssaint!)
        var p = rig.worldCenter
        let panelW = panel.frame.width
        let panelH = panel.frame.height
        let padX: CGFloat = panelW * 0.24
        let padBottom: CGFloat = panelH * 0.22
        let padTop: CGFloat = panelH * 0.42
        p.x = min(max(p.x, visibleFrame.minX + padX), visibleFrame.maxX - padX)
        p.y = min(max(p.y, visibleFrame.minY + padBottom), visibleFrame.maxY - padTop)
        panel.setFrameOrigin(NSPoint(x: p.x - panelW * 0.5, y: p.y - panelH * 0.28))

        // Adaptive ProMotion FPS (targets 120 on ProMotion, drops when parked or in Low Power Mode)
        let desiredFPS = currentDesiredFPS()
        if mtkView.preferredFramesPerSecond != desiredFPS {
            mtkView.preferredFramesPerSecond = desiredFPS
        }

        if !isOverlayVisible {
            mtkView.isPaused = false
            panel.orderFrontRegardless()
            isOverlayVisible = true
        }
    }
}
