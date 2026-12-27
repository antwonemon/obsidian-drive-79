import AppKit
import Metal
import QuartzCore

/// Final ultra-lightweight native macOS overlay controller (Obsidian Drive '79 v1.0.0).
/// - Zero continuous Metal GPU usage while cruising (pure WindowServer CALayer transforms!)
/// - Adaptive frame pacing: smooth 60 FPS active, 30 FPS in macOS Low Power Mode, 0 FPS suspended
/// - Automatic suspension on display sleep, system sleep, screen lock, pause, or hidden
/// - Zero polling timers when suspended, zero memory leaks, Dock & auto-hide Dock aware
final class OverlayController: NSObject, NSApplicationDelegate {
    let settings = GraphicsSettings.load()
    let rig = VehicleRig()

    private var baker: PorscheSpriteBaker!
    private var panel: NSPanel!
    private var overlayView: SpriteOverlayView!
    private var statusItem: NSStatusItem!
    private var statusLineItem: NSMenuItem!
    private var settingsWC: SettingsWindowController?

    private var animTimer: Timer?
    private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var lastDockCheck: TimeInterval = 0
    private var cachedVisibleFrame: CGRect = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private var smoothedBaseY: CGFloat = 0
    private var hasSmoothedY: Bool = false

    private var isDisplaySleeping = false
    private var isScreenLocked = false
    private var activeFPS: Int = 60

    // Debounce sprite re-bake while dragging appearance sliders so GPU stays cool!
    private var rebakeWorkItem: DispatchWorkItem?
    private var lastSignature = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let resURL = Bundle.main.resourceURL else {
            NSLog("Obsidian Drive '79: Metal device unavailable.")
            NSApp.terminate(nil)
            return
        }
        guard let b = PorscheSpriteBaker(
            device: device,
            modelURL: resURL.appendingPathComponent("porsche911sc.od3d"),
            shaderURL: resURL.appendingPathComponent("Shaders.metal")
        ) else {
            NSLog("Obsidian Drive '79: Sprite baker initialization failed.")
            NSApp.terminate(nil)
            return
        }
        self.baker = b

        refreshVisibleFrameCache()
        let stripFrame = computeStripFrame()
        panel = NSPanel(
            contentRect: stripFrame,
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

        overlayView = SpriteOverlayView(frame: NSRect(origin: .zero, size: stripFrame.size), rig: rig, settings: settings)
        overlayView.autoresizingMask = [.width, .height]
        panel.contentView = overlayView

        // Initial one-shot 4x supersampled Metal sprite bake (~3 ms)
        rebakeNow()
        setupStatusBarMenu()

        settings.onChange = { [weak self] in self?.scheduleRebake() }
        settings.onLayoutChange = { [weak self] in self?.applyLayoutChange() }

        registerSystemObservers()
        panel.orderFrontRegardless()
        updateScheduler()
    }

    private func computeStripFrame() -> NSRect {
        let h = CGFloat(max(58, settings.vehicleSize * 1.95))
        let y = (hasSmoothedY ? smoothedBaseY : (cachedVisibleFrame.minY + CGFloat(settings.verticalOffset))) - 10.0
        return NSRect(x: cachedVisibleFrame.minX, y: y, width: cachedVisibleFrame.width, height: h)
    }

    private func activeDisplay() -> NSScreen? {
        return NSScreen.screens.first(where: { $0.frame.contains(rig.worldCenter) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func refreshVisibleFrameCache() {
        if let s = activeDisplay() {
            cachedVisibleFrame = s.visibleFrame
        }
    }

    private func scheduleRebake() {
        rebakeWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.rebakeNow()
        }
        rebakeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: work)
    }

    private func rebakeNow() {
        let sig = settings.visualSignature
        guard sig != lastSignature else { return }
        lastSignature = sig
        let sprites = baker.bakeSprites(settings: settings)
        overlayView.setSprites(sprites)
    }

    private func applyLayoutChange() {
        smoothedBaseY = cachedVisibleFrame.minY + CGFloat(settings.verticalOffset)
        hasSmoothedY = true
        panel.setFrame(computeStripFrame(), display: false)
        overlayView.carPosX = rig.worldCenter.x - cachedVisibleFrame.minX
        overlayView.updateFrame()
        updateScheduler()
        updateStatusLabel()
    }

    private func registerSystemObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(handleSuspendEvent), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleSuspendEvent), name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleResumeEvent), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleResumeEvent), name: NSWorkspace.didWakeNotification, object: nil)

        let dn = DistributedNotificationCenter.default()
        dn.addObserver(self, selector: #selector(handleLock), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dn.addObserver(self, selector: #selector(handleUnlock), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handlePowerStateChange), name: NSNotification.Name.NSProcessInfoPowerStateDidChange, object: nil)
        nc.addObserver(self, selector: #selector(handleScreenChange), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func handleSuspendEvent() {
        isDisplaySleeping = true
        updateScheduler()
    }

    @objc private func handleResumeEvent() {
        isDisplaySleeping = false
        lastTickTime = ProcessInfo.processInfo.systemUptime
        refreshVisibleFrameCache()
        updateScheduler()
    }

    @objc private func handleLock() {
        isScreenLocked = true
        updateScheduler()
    }

    @objc private func handleUnlock() {
        isScreenLocked = false
        lastTickTime = ProcessInfo.processInfo.systemUptime
        refreshVisibleFrameCache()
        updateScheduler()
    }

    @objc private func handlePowerStateChange() {
        updateScheduler()
        updateStatusLabel()
    }

    @objc private func handleScreenChange() {
        refreshVisibleFrameCache()
        overlayView.updateBackingScale()
        applyLayoutChange()
    }

    private func desiredFPS() -> Int {
        if isDisplaySleeping || isScreenLocked || settings.paused {
            return 0 // Complete CPU/GPU suspension!
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            return 30
        }
        let screenMax = activeDisplay()?.maximumFramesPerSecond ?? 60
        return min(60, max(30, screenMax))
    }

    private func updateScheduler() {
        let target = desiredFPS()
        if target == 0 {
            animTimer?.invalidate()
            animTimer = nil
            activeFPS = 0
            if settings.paused && !isDisplaySleeping && !isScreenLocked {
                overlayView.updateFrame()
            }
            updateStatusLabel()
            return
        }
        if animTimer != nil && activeFPS == target {
            updateStatusLabel()
            return
        }
        animTimer?.invalidate()
        activeFPS = target
        lastTickTime = ProcessInfo.processInfo.systemUptime
        let interval = 1.0 / Double(target)
        let t = Timer(timeInterval: interval, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = interval * 0.12 // Allows macOS timer coalescing for huge energy savings!
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
        updateStatusLabel()
    }

    private func updateStatusLabel() {
        guard statusLineItem != nil else { return }
        if isDisplaySleeping || isScreenLocked {
            statusLineItem.title = "Suspended (Power Saving)"
        } else if settings.paused {
            statusLineItem.title = "Parked (0% CPU)"
        } else if ProcessInfo.processInfo.isLowPowerModeEnabled {
            statusLineItem.title = "Driving • 30 FPS (Low Power)"
        } else {
            statusLineItem.title = "Driving • \(activeFPS) FPS"
        }
    }

    @objc private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(max(now - lastTickTime, 0.001), 0.05))
        lastTickTime = now

        // Gentle 1 Hz check for auto-hidden Dock expand/collapse
        if now - lastDockCheck > 1.0 {
            lastDockCheck = now
            refreshVisibleFrameCache()
        }

        rig.updatePatrol(
            dt: dt,
            screenVisibleFrame: cachedVisibleFrame,
            shouldDrive: !settings.paused,
            settings: settings,
            exhaustLocalAnchor: baker.model.exhaustAnchor
        )

        // Move window ONLY if the macOS Dock expanded/collapsed (rare!), ZERO window-move IPC while cruising!
        let targetY = rig.worldCenter.y
        if !hasSmoothedY {
            smoothedBaseY = targetY
            hasSmoothedY = true
            panel.setFrame(computeStripFrame(), display: false)
        } else if abs(targetY - smoothedBaseY) > 0.5 {
            smoothedBaseY += (targetY - smoothedBaseY) * min(1.0, CGFloat(dt) * 10.0)
            panel.setFrameOrigin(NSPoint(x: cachedVisibleFrame.minX, y: smoothedBaseY - 10.0))
        }

        overlayView.carPosX = rig.worldCenter.x - cachedVisibleFrame.minX
        overlayView.updateFrame()
    }

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "911"
        let menu = NSMenu()
        statusLineItem = NSMenuItem(title: "Driving", action: nil, keyEquivalent: "")
        menu.addItem(statusLineItem)
        menu.addItem(.separator())

        let settingsMI = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsMI.target = self
        menu.addItem(settingsMI)

        let pauseMI = NSMenuItem(title: "Pause / Resume", action: #selector(togglePause), keyEquivalent: " ")
        pauseMI.target = self
        menu.addItem(pauseMI)

        let roadMI = NSMenuItem(title: "Show / Hide Road Line", action: #selector(toggleRoad), keyEquivalent: "r")
        roadMI.target = self
        menu.addItem(roadMI)

        menu.addItem(.separator())
        let quitMI = NSMenuItem(title: "Quit Obsidian Drive '79", action: #selector(quit), keyEquivalent: "q")
        quitMI.target = self
        menu.addItem(quitMI)

        statusItem.menu = menu
        updateStatusLabel()
    }

    @objc func openSettings() {
        if settingsWC == nil {
            settingsWC = SettingsWindowController(settings: settings)
        }
        settingsWC?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func togglePause() {
        settings.paused.toggle()
        settings.save()
        updateScheduler()
    }

    @objc func toggleRoad() {
        settings.roadLineEnabled.toggle()
        settings.save()
        overlayView.updateFrame()
    }

    @objc func quit() {
        animTimer?.invalidate()
        NSApp.terminate(nil)
    }
}
