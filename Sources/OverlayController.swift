import AppKit
import ApplicationServices
import MetalKit
import QuartzCore

/// Native macOS click-through overlay controller.
/// Hosts BOTH:
///  - Illustrated Cartoon renderer (default): infinite-resolution Retina vector artwork + animated fading white road line + 120 Hz CADisplayLink
///  - 3D Metal PBR renderer (preserved option): full real-time Metal 3D pipeline
/// Handles auto-hidden & visible macOS Dock seamlessly via cached `visibleFrame` updates + smooth vertical easing.
final class OverlayController: NSObject, NSApplicationDelegate {
    let settings = GraphicsSettings.load()
    let rig = VehicleRig()
    let openCode = OpenCodeMonitor()

    var panel: NSPanel!
    var containerView: NSView!
    var cartoonView: CartoonPorscheView!
    var mtkView: MTKView!
    var renderer: PorscheRenderer!
    var statusItem: NSStatusItem!
    var statusLineItem: NSMenuItem!
    var settingsWindowController: SettingsWindowController?

    private var displayLink: CADisplayLink?
    private var fallbackTimer: Timer?
    private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var lastDockCheck: TimeInterval = 0
    private var tickCount: Int = 0
    private var targetRect: CGRect?
    private var cachedVisibleFrame: CGRect = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private var smoothedBaseY: CGFloat = 0
    private var hasSmoothedY: Bool = false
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

        containerView = NSView(frame: NSRect(x: 0, y: 0, width: panelW, height: panelH))
        containerView.wantsLayer = true
        containerView.layer?.isOpaque = false
        containerView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = containerView

        // 1. Default: Razor-sharp infinite-resolution vector Cartoon Porsche view
        cartoonView = CartoonPorscheView(frame: containerView.bounds, rig: rig, settings: settings)
        cartoonView.autoresizingMask = [.width, .height]
        containerView.addSubview(cartoonView)

        // 2. Preserved: Real-time Metal PBR 3D view
        mtkView = MTKView(frame: containerView.bounds, device: device)
        mtkView.autoresizingMask = [.width, .height]
        mtkView.delegate = renderer
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.framebufferOnly = false
        mtkView.enableSetNeedsDisplay = false
        mtkView.layer?.isOpaque = false
        if let ml = mtkView.layer as? CAMetalLayer {
            ml.isOpaque = false
            ml.pixelFormat = .bgra8Unorm
            ml.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        }
        containerView.addSubview(mtkView)

        refreshVisibleFrameCache()
        syncActiveRendererView()
        setupStatusBarMenu()

        settings.onChange = { [weak self] in
            DispatchQueue.main.async { self?.applySettingsChange() }
        }

        startDisplaySync()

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
        if settings.renderStyle == .cartoon {
            // Room for animated white road line ahead & behind + exhaust puffs + midair spin
            return CGFloat(max(130, settings.vehicleSize * 3.15))
        }
        return CGFloat(max(115, settings.vehicleSize * 2.25))
    }

    private func computePanelHeight() -> CGFloat {
        if settings.renderStyle == .cartoon {
            // Compact bottom-hugged panel with clean headroom for playful hop arc!
            return CGFloat(max(78, settings.vehicleSize * 1.95))
        }
        return CGFloat(max(110, settings.vehicleSize * 2.25))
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

    private func refreshVisibleFrameCache() {
        if let screen = activeDisplay() {
            cachedVisibleFrame = screen.visibleFrame
        }
    }

    private func syncActiveRendererView() {
        let isCartoon = (settings.renderStyle == .cartoon)
        cartoonView.isHidden = !isCartoon
        mtkView.isHidden = isCartoon
        if isCartoon {
            mtkView.isPaused = true
            cartoonView.updateBackingScale()
            cartoonView.needsDisplay = true
        } else {
            mtkView.preferredFramesPerSecond = currentDesiredFPS()
            mtkView.isPaused = !isOverlayVisible
        }
    }

    private func startDisplaySync() {
        displayLink?.invalidate()
        displayLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil

        let desired = currentDesiredFPS()
        if #available(macOS 14.0, *) {
            let link = containerView.displayLink(target: self, selector: #selector(onDisplayLink(_:)))
            let minF = Float(max(30, min(60, desired)))
            let maxF = Float(activeDisplayMaxFPS())
            let pref = Float(desired)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: minF, maximum: maxF, preferred: pref)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            let interval = 1.0 / Double(max(15, desired))
            let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.updateTick()
            }
            RunLoop.main.add(t, forMode: .common)
            fallbackTimer = t
        }
    }

    @objc private func onDisplayLink(_ link: CADisplayLink) {
        updateTick()
    }

    @objc private func screenConfigChanged() {
        refreshVisibleFrameCache()
        cartoonView.updateBackingScale()
        applySettingsChange()
        startDisplaySync()
    }

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "911"
        let menu = NSMenu()
        statusLineItem = NSMenuItem(title: "Waiting for VS Code", action: nil, keyEquivalent: "")
        menu.addItem(statusLineItem)
        menu.addItem(.separator())

        let settingsMI = NSMenuItem(title: "Settings & Size…", action: #selector(openSettings), keyEquivalent: ",")
        settingsMI.target = self
        menu.addItem(settingsMI)

        let styleMI = NSMenuItem(title: "Toggle Cartoon / 3D Mode", action: #selector(toggleRenderStyle), keyEquivalent: "m")
        styleMI.target = self
        menu.addItem(styleMI)

        let roadMI = NSMenuItem(title: "Toggle Road Line", action: #selector(toggleRoadLine), keyEquivalent: "r")
        roadMI.target = self
        menu.addItem(roadMI)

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
        syncActiveRendererView()
        let desired = currentDesiredFPS()
        if let link = displayLink {
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: Float(max(15, min(60, desired))),
                maximum: Float(activeDisplayMaxFPS()),
                preferred: Float(desired)
            )
        }
        mtkView.preferredFramesPerSecond = desired
    }

    @objc private func frontmostChanged() {
        tickCount = 0
        refreshVisibleFrameCache()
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

    @objc func toggleRenderStyle() {
        settings.renderStyle = (settings.renderStyle == .cartoon) ? .metal3D : .cartoon
        settings.save()
        applySettingsChange()
    }

    @objc func toggleRoadLine() {
        settings.roadLineEnabled.toggle()
        settings.save()
        cartoonView.needsDisplay = true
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

        // Poll auto-hidden Dock geometry smoothly at ~1.5 Hz outside hot 120 Hz path
        if now - lastDockCheck > 0.65 {
            lastDockCheck = now
            refreshVisibleFrameCache()
        }

        if settings.driveStyle == .windowPerimeter || settings.hideWhenInactive {
            if tickCount % 12 == 1 || targetRect == nil {
                targetRect = findVSCodeWindow()
            }
        } else {
            targetRect = nil
        }

        let visibleFrame = cachedVisibleFrame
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
                mtkView.isPaused = true
                isOverlayVisible = false
            }
            statusLineItem.title = settings.driveStyle == .windowPerimeter ? "Waiting for VS Code" : "Hidden (Inactive)"
            return
        }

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
            let styleTag = settings.renderStyle == .cartoon ? "Cartoon" : "3D"
            statusLineItem.title = "\(styleTag) • \(currentDesiredFPS()) FPS (\(activeDisplayMaxFPS())Hz)"
        }

        if settings.driveStyle == .screenPatrol {
            rig.updatePatrol(dt: dt, screenVisibleFrame: visibleFrame, shouldDrive: shouldDrive, settings: settings, exhaustLocalAnchor: renderer.model.exhaustAnchor)
        } else if let winRect = targetRect {
            rig.update(dt: dt, targetRect: winRect, shouldDrive: shouldDrive, settings: settings, exhaustLocalAnchor: renderer.model.exhaustAnchor)
        }

        // Smooth vertical Dock glide (no sudden jump when auto-hide Dock expands/collapses!)
        let targetBaseY = rig.worldCenter.y
        if !hasSmoothedY {
            smoothedBaseY = targetBaseY
            hasSmoothedY = true
        } else {
            smoothedBaseY += (targetBaseY - smoothedBaseY) * min(1.0, CGFloat(dt) * 10.0)
        }

        let panelW = panel.frame.width
        let panelH = panel.frame.height
        let groundAnchorInPanel: CGFloat = settings.renderStyle == .cartoon
            ? (14.0 + max(0, CGFloat(settings.vehicleSize) * 0.14))
            : (panelH * 0.28)
        let originX = min(max(rig.worldCenter.x - panelW * 0.5, visibleFrame.minX - panelW * 0.15), visibleFrame.maxX - panelW * 0.85)
        let originY = smoothedBaseY - groundAnchorInPanel
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))

        if settings.renderStyle == .cartoon {
            cartoonView.needsDisplay = true
        } else {
            let desiredFPS = currentDesiredFPS()
            if mtkView.preferredFramesPerSecond != desiredFPS {
                mtkView.preferredFramesPerSecond = desiredFPS
            }
        }

        if !isOverlayVisible {
            if settings.renderStyle == .metal3D {
                mtkView.isPaused = false
            }
            panel.orderFrontRegardless()
            isOverlayVisible = true
        }
    }
}
