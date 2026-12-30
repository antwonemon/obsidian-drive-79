import AppKit
import CoreGraphics
import Metal
import QuartzCore

/// Final ultra-lightweight native macOS overlay controller (911 Desktop Buddy v1.2.0).
/// - Zero continuous Metal GPU usage while cruising (pure WindowServer CALayer transforms!)
/// - Follows the focused app window across Spaces, full-screen apps, tabs, and multiple displays
/// - Lightweight interactive seasonal overlay following the car direction with optional local cursor brushing
/// - Independent Enable/Disable toggles for Car, Weather, Ground Buildup, and Car Interaction
// An accessory overlay must never become the keyboard or mouse focus.
private final class PassiveOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class OverlayController: NSObject, NSApplicationDelegate {
    // Keep transparent panels away from physical screen edges. The car can
    // use a smaller bottom clearance when explicitly lowered.
    static let screenEdgeGutter: CGFloat = 8
    static func safeOverlayFrame(visible: CGRect, screen: CGRect) -> CGRect {
        let safe = screen.insetBy(dx: screenEdgeGutter, dy: screenEdgeGutter)
        let clipped = visible.intersection(safe)
        return clipped.isNull || clipped.width < 120 || clipped.height < 80 ? safe : clipped
    }
    // Keep a small nonzero bottom reveal strip, and never cover an already visible Dock.
    static func bottomPanelFloor(screen: CGRect, visible: CGRect) -> CGFloat {
        max(screen.minY + 2, visible.minY)
    }
    static func safeDriveFrame(_ frame: CGRect, screen: CGRect, visible: CGRect? = nil, verticalOffset: CGFloat) -> CGRect {
        let floor = bottomPanelFloor(screen: screen, visible: visible ?? screen) + 3 - verticalOffset
        let y = max(frame.minY, floor)
        return CGRect(x: frame.minX, y: y, width: frame.width, height: max(80, frame.maxY - y))
    }
    let settings = GraphicsSettings.load()
    let rig = VehicleRig()

    private var baker: PorscheSpriteBaker!
    private var panel: NSPanel!
    private var overlayView: SpriteOverlayView!
    private var weatherPanel: NSPanel!
    private var weatherView: SeasonalEffectView!

    private var statusItem: NSStatusItem!
    private var statusLineItem: NSMenuItem!
    private var carToggleItem: NSMenuItem!
    private var weatherToggleItem: NSMenuItem!
    private var followMenuItems: [FollowMode: NSMenuItem] = [:]
    private var seasonMenuItems: [SeasonalEffect: NSMenuItem] = [:]
    private var settingsWC: SettingsWindowController?

    private var animTimer: Timer?
    private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var lastFocusCheck: TimeInterval = 0
    private var lastVisibilityCheck: TimeInterval = 0
    private var spaceRecoveryWork: DispatchWorkItem?

    // Cached geometry for focused target (either focused window clamped to visibleFrame, or full visibleFrame)
    private var cachedVisibleFrame: CGRect = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private var carPanelFloor: CGFloat = 2
    private var targetDriveFrame: CGRect = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private var targetWeatherFrame: CGRect = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private var lastPanelFrame: CGRect = .zero
    private var lastWeatherFrame: CGRect = .zero
    private var smoothedBaseY: CGFloat = 0
    private var hasSmoothedY: Bool = false
    private var lastTargetWindowID: CGWindowID = 0
    private var lastTargetScreenFrame: CGRect = .null
    private var ownPID: pid_t = ProcessInfo.processInfo.processIdentifier

    private var isDisplaySleeping = false
    private var isScreenLocked = false
    private var activeFPS: Int = 60

    // Debounce sprite re-bake while dragging appearance sliders so GPU stays cool!
    private var rebakeWorkItem: DispatchWorkItem?
    private var lastSignature = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let resURL = Bundle.main.resourceURL else {
            NSLog("911 Desktop Buddy: Metal device unavailable.")
            NSApp.terminate(nil)
            return
        }
        guard let b = PorscheSpriteBaker(
            device: device,
            modelURL: resURL.appendingPathComponent("porsche911sc.od3d"),
            shaderURL: resURL.appendingPathComponent("Shaders.metal")
        ) else {
            NSLog("911 Desktop Buddy: Sprite baker initialization failed.")
            NSApp.terminate(nil)
            return
        }
        self.baker = b

        refreshFocusTarget(force: true)

        // 1. Car strip overlay panel (canJoinAllSpaces ensures visibility across ALL Spaces/full-screen tabs!)
        let stripFrame = computeStripFrame()
        panel = makeOverlayPanel(frame: stripFrame, level: .floating)
        overlayView = SpriteOverlayView(frame: NSRect(origin: .zero, size: stripFrame.size), rig: rig, settings: settings)
        overlayView.groundPosition = max(3, targetDriveFrame.minY + CGFloat(settings.verticalOffset) - stripFrame.minY)
        overlayView.autoresizingMask = [.width, .height]
        panel.contentView = overlayView
        lastPanelFrame = stripFrame

        // 2. Separate lightweight weather panel (ordered BELOW car strip; completely ordered out when Off!)
        weatherPanel = makeOverlayPanel(frame: targetWeatherFrame, level: .floating)
        weatherView = SeasonalEffectView(frame: NSRect(origin: .zero, size: targetWeatherFrame.size))
        weatherView.autoresizingMask = [.width, .height]
        weatherPanel.contentView = weatherView
        lastWeatherFrame = targetWeatherFrame

        rebakeNow()
        setupStatusBarMenu()

        settings.onChange = { [weak self] in self?.scheduleRebake() }
        settings.onLayoutChange = { [weak self] in self?.applyLayoutChange() }

        registerSystemObservers()
        syncPanelVisibilities()
        updateScheduler()
    }

    private func makeOverlayPanel(frame: NSRect, level: NSWindow.Level) -> NSPanel {
        let p = PassiveOverlayPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = level
        // CRITICAL: .canJoinAllSpaces (NOT .moveToActiveSpace!) keeps the overlay present on every Space & full-screen app!
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.isReleasedWhenClosed = false
        return p
    }

    private func orderPanels() {
        guard !isDisplaySleeping && !isScreenLocked else { return }
        let showWeather = settings.effectiveSeasonalEffect != .off
        let showCar = settings.carEnabled

        if showWeather && showCar {
            weatherPanel.orderFrontRegardless()
            // Reassert both windows independently; a relative order can fail
            // if the weather panel is still moving to the new Space.
            panel.orderFrontRegardless()
        } else if showWeather {
            panel.orderOut(nil)
            weatherPanel.orderFrontRegardless()
        } else if showCar {
            weatherPanel.orderOut(nil)
            panel.orderFrontRegardless()
        } else {
            weatherPanel.orderOut(nil)
            panel.orderOut(nil)
        }
    }

    private func computeStripFrame() -> NSRect {
        let h = CGFloat(max(58, settings.vehicleSize * 1.95))
        let base = hasSmoothedY ? smoothedBaseY : (targetDriveFrame.minY + CGFloat(settings.verticalOffset))
        let y = max(carPanelFloor, base - 10.0)
        overlayView?.groundPosition = max(3, base - y)
        return NSRect(x: targetDriveFrame.minX, y: y, width: max(120, targetDriveFrame.width), height: h)
    }

    private func primaryScreenHeight() -> CGFloat {
        return NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height
            ?? 900.0
    }

    private func screenContaining(_ rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let hit = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return hit
        }
        return NSScreen.screens.max(by: { a, b in
            let ia = a.frame.intersection(rect)
            let ib = b.frame.intersection(rect)
            let aa = ia.isNull ? 0 : ia.width * ia.height
            let ab = ib.isNull ? 0 : ib.width * ib.height
            return aa < ab
        })
    }

    private func activeDisplayFallback() -> NSScreen? {
        // Follows NSScreen.main / focused window's display (never cursor location!)
        return NSScreen.main
            ?? NSScreen.screens.first(where: { $0.frame.contains(rig.worldCenter) })
            ?? NSScreen.screens.first
    }

    /// Lightweight frontmost-window lookup using CGWindowListCopyWindowInfo (NO Accessibility / Screen Recording permission needed!).
    private func queryFocusedWindow() -> (id: CGWindowID, rect: CGRect)? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = frontApp.processIdentifier
        if pid == ownPID { return nil } // Ignore our own Settings window
        let isFinder = frontApp.bundleIdentifier == "com.apple.finder"

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        let primaryH = primaryScreenHeight()
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else { continue }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            if layer != 0 { continue }
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1.0
            if alpha < 0.1 { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let qRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }

            if qRect.width < 160 || qRect.height < 100 { continue }
            if isFinder && qRect.width >= (NSScreen.main?.frame.width ?? 1200) - 2 && qRect.height >= (NSScreen.main?.frame.height ?? 800) - 2 {
                continue
            }

            let appKitRect = CGRect(
                x: qRect.origin.x,
                y: primaryH - qRect.maxY,
                width: qRect.width,
                height: qRect.height
            )
            let wid = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            return (wid, appKitRect)
        }
        return nil
    }

    private func refreshFocusTarget(force: Bool = false) {
        let prevDrive = targetDriveFrame
        let prevWeather = targetWeatherFrame
        // Use the actual frontmost window to identify the active display even
        // in Active Display mode. NSScreen.main can refer to a stale Space.
        let focused = queryFocusedWindow()
        let chosenScreen = focused.flatMap { screenContaining($0.rect) } ?? activeDisplayFallback()
        let visible = chosenScreen?.visibleFrame ?? cachedVisibleFrame
        let fullFrame = chosenScreen?.frame ?? visible
        let safe = Self.safeOverlayFrame(visible: visible, screen: fullFrame)
        var newDrive = safe
        var newWeather = safe
        var newWID: CGWindowID = 0

        if settings.followMode == .activeWindow, let focused = focused {
            newWID = focused.id
            let clamped = focused.rect.intersection(safe)
            if !clamped.isNull && clamped.width >= 160 && clamped.height >= 80 {
                newDrive = clamped
                newWeather = settings.weatherScope == .fullScreen ? safe : clamped
            }
        }
        carPanelFloor = Self.bottomPanelFloor(screen: fullFrame, visible: visible)
        newDrive = Self.safeDriveFrame(newDrive, screen: fullFrame, visible: visible,
                                       verticalOffset: CGFloat(settings.verticalOffset))
        // Bring ground weather down with the car while keeping the reveal strip clear.
        if settings.carEnabled {
            let bottom = max(carPanelFloor, min(newWeather.minY, newDrive.minY + CGFloat(settings.verticalOffset) - 5))
            newWeather = CGRect(x: newWeather.minX, y: bottom, width: newWeather.width, height: newWeather.maxY - bottom)
        }
        if chosenScreen != nil { cachedVisibleFrame = visible }

        let switchedWindow = newWID != lastTargetWindowID
        let switchedDisplay = fullFrame != lastTargetScreenFrame
        lastTargetScreenFrame = fullFrame
        let horizontalChange = abs(newDrive.minX - prevDrive.minX) > 0.5 || abs(newDrive.width - prevDrive.width) > 0.5
        let verticalChange = abs(newDrive.minY - prevDrive.minY) > 0.5
        let weatherChange = newWeather != prevWeather
        lastTargetWindowID = newWID
        targetDriveFrame = newDrive
        targetWeatherFrame = newWeather
        guard force || switchedWindow || switchedDisplay || horizontalChange || verticalChange || weatherChange else { return }

        if panel != nil {
            if force || switchedWindow || switchedDisplay || horizontalChange || !hasSmoothedY {
                // Snap across Spaces/displays instead of animating through off-screen
                // coordinates. Rebase any in-progress edge turnaround as well.
                smoothedBaseY = newDrive.minY + CGFloat(settings.verticalOffset)
                hasSmoothedY = true
                rig.rebasePatrol(to: newDrive, settings: settings, resetTurn: horizontalChange)
            }
            let desired = computeStripFrame()
            if desired != lastPanelFrame {
                panel.setFrame(desired, display: false)
                lastPanelFrame = desired
            }
            overlayView?.carPosX = rig.worldCenter.x - targetDriveFrame.minX
            overlayView?.updateFrame()
        }

        syncWeatherPanelFrame()
    }

    private func syncWeatherPanelFrame() {
        guard weatherPanel != nil else { return }
        if settings.effectiveSeasonalEffect == .off {
            if weatherPanel.isVisible { weatherPanel.orderOut(nil) }
            return
        }
        let wf = targetWeatherFrame
        if abs(wf.minX - lastWeatherFrame.minX) > 1 || abs(wf.minY - lastWeatherFrame.minY) > 1 || abs(wf.width - lastWeatherFrame.width) > 1 || abs(wf.height - lastWeatherFrame.height) > 1 {
            weatherPanel.setFrame(wf, display: false)
            lastWeatherFrame = wf
        }
        weatherView.configure(effect: settings.effectiveSeasonalEffect, size: wf.size)
    }

    private func syncPanelVisibilities() {
        guard weatherPanel != nil, panel != nil else { return }
        if settings.effectiveSeasonalEffect == .off || isDisplaySleeping || isScreenLocked {
            weatherPanel.orderOut(nil)
            weatherView.configure(effect: .off, size: .zero)
        } else {
            syncWeatherPanelFrame()
        }
        if !settings.carEnabled || isDisplaySleeping || isScreenLocked {
            panel.orderOut(nil)
        }
        orderPanels()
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
        refreshFocusTarget(force: true)
        smoothedBaseY = targetDriveFrame.minY + CGFloat(settings.verticalOffset)
        hasSmoothedY = true
        let desired = computeStripFrame()
        panel.setFrame(desired, display: false)
        lastPanelFrame = desired
        if settings.carEnabled {
            overlayView.carPosX = rig.worldCenter.x - targetDriveFrame.minX
            overlayView.updateFrame()
        }
        syncPanelVisibilities()
        syncMenuCheckmarks()
        updateScheduler()
        updateStatusLabel()
    }

    private func registerSystemObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(handleSuspendEvent), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleSuspendEvent), name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleResumeEvent), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleResumeEvent), name: NSWorkspace.didWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleFocusOrSpaceChange), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleFocusOrSpaceChange), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleFocusOrSpaceChange), name: NSWorkspace.didDeactivateApplicationNotification, object: nil)

        let dn = DistributedNotificationCenter.default()
        dn.addObserver(self, selector: #selector(handleLock), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dn.addObserver(self, selector: #selector(handleUnlock), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handlePowerStateChange), name: NSNotification.Name.NSProcessInfoPowerStateDidChange, object: nil)
        nc.addObserver(self, selector: #selector(handleScreenChange), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func handleFocusOrSpaceChange() {
        guard !isDisplaySleeping && !isScreenLocked else { return }
        refreshFocusTarget(force: false)
        orderPanels()
        // Space transitions can finish after the notification. Coalesce
        // bursts and retry once after the animation, including when parked.
        spaceRecoveryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isDisplaySleeping && !self.isScreenLocked else { return }
            self.refreshFocusTarget(force: true)
            self.orderPanels()
        }
        spaceRecoveryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    @objc private func handleSuspendEvent() {
        isDisplaySleeping = true
        syncPanelVisibilities()
        updateScheduler()
    }

    @objc private func handleResumeEvent() {
        isDisplaySleeping = false
        lastTickTime = ProcessInfo.processInfo.systemUptime
        refreshFocusTarget(force: true)
        syncPanelVisibilities()
        updateScheduler()
    }

    @objc private func handleLock() {
        isScreenLocked = true
        syncPanelVisibilities()
        updateScheduler()
    }

    @objc private func handleUnlock() {
        isScreenLocked = false
        lastTickTime = ProcessInfo.processInfo.systemUptime
        refreshFocusTarget(force: true)
        syncPanelVisibilities()
        updateScheduler()
    }

    @objc private func handlePowerStateChange() {
        updateScheduler()
        updateStatusLabel()
    }

    @objc private func handleScreenChange() {
        refreshFocusTarget(force: true)
        overlayView.updateBackingScale()
        weatherView.updateBackingScale()
        applyLayoutChange()
    }

    private func desiredFPS() -> Int {
        if isDisplaySleeping || isScreenLocked { return 0 }
        let hasWeather = settings.effectiveSeasonalEffect != .off
        let hasActiveCar = settings.carEnabled && !settings.paused
        if !hasActiveCar && !hasWeather {
            return 0 // Complete 0% CPU suspension!
        }
        if !hasActiveCar && hasWeather {
            return 30 // Gentle 30 FPS for ambient weather alone
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            return 30
        }
        let screenMax = NSScreen.screens.first(where: { $0.frame.contains(rig.worldCenter) })?.maximumFramesPerSecond ?? 60
        return min(60, max(30, screenMax))
    }

    private func updateScheduler() {
        let target = desiredFPS()
        if target == 0 {
            animTimer?.invalidate()
            animTimer = nil
            activeFPS = 0
            if settings.carEnabled && settings.paused && !isDisplaySleeping && !isScreenLocked {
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
        t.tolerance = interval * 0.12
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
        updateStatusLabel()
    }

    private func updateStatusLabel() {
        guard statusLineItem != nil else { return }
        let eff = settings.effectiveSeasonalEffect
        let weatherSuffix = eff == .off ? "" : " • \(eff.rawValue)"
        if isDisplaySleeping || isScreenLocked {
            statusLineItem.title = "Suspended (Power Saving)"
        } else if !settings.carEnabled && eff == .off {
            statusLineItem.title = "Hidden (0% CPU)"
        } else if !settings.carEnabled {
            statusLineItem.title = "Weather Only • \(activeFPS) FPS\(weatherSuffix)"
        } else if settings.paused && eff == .off {
            statusLineItem.title = "Parked (0% CPU)"
        } else if settings.paused {
            statusLineItem.title = "Parked • \(activeFPS) FPS\(weatherSuffix)"
        } else if ProcessInfo.processInfo.isLowPowerModeEnabled {
            statusLineItem.title = "Driving • 30 FPS (Low Power)\(weatherSuffix)"
        } else {
            statusLineItem.title = "Driving • \(activeFPS) FPS\(weatherSuffix)"
        }
    }

    @objc private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(max(now - lastTickTime, 0.001), 0.05))
        lastTickTime = now

        if now - lastFocusCheck > 0.25 {
            lastFocusCheck = now
            refreshFocusTarget(force: false)
        }
        if now - lastVisibilityCheck > 1.0 {
            lastVisibilityCheck = now
            let carMissing = settings.carEnabled && (!panel.isVisible || !panel.isOnActiveSpace)
            let weatherMissing = settings.effectiveSeasonalEffect != .off &&
                (!weatherPanel.isVisible || !weatherPanel.isOnActiveSpace)
            if carMissing || weatherMissing { orderPanels() }
        }

        if settings.carEnabled {
            rig.updatePatrol(
                dt: dt,
                screenVisibleFrame: targetDriveFrame,
                shouldDrive: !settings.paused,
                settings: settings,
                exhaustLocalAnchor: baker.model.exhaustAnchor
            )

            let targetY = rig.worldCenter.y
            if !hasSmoothedY {
                smoothedBaseY = targetY
                hasSmoothedY = true
                let desired = computeStripFrame()
                panel.setFrame(desired, display: false)
                lastPanelFrame = desired
            } else if abs(targetY - smoothedBaseY) > 0.5 {
                smoothedBaseY += (targetY - smoothedBaseY) * min(1.0, CGFloat(dt) * 14.0)
                let desired = computeStripFrame()
                panel.setFrameOrigin(desired.origin)
                lastPanelFrame.origin = desired.origin
            }

            overlayView.carPosX = rig.worldCenter.x - targetDriveFrame.minX
            overlayView.updateFrame()
        }

        if settings.effectiveSeasonalEffect != .off {
            let carLenPt = CGFloat(max(20, settings.vehicleSize))
            let carLocalX = rig.worldCenter.x - targetWeatherFrame.minX
            let carLocalY = settings.carEnabled ? (smoothedBaseY - targetWeatherFrame.minY) : 2
            let hopPt = CGFloat(max(0, rig.hopHeight)) * (carLenPt * 0.28)
            let facingDir: CGFloat = cos(rig.carYaw) >= 0 ? 1.0 : -1.0
            let beamLenPt = carLenPt * CGFloat(max(0.4, min(2.5, settings.headlightBeamLength))) * 1.15
            let brushesGround = [.snow, .rain, .leaves, .blossoms].contains(settings.effectiveSeasonalEffect)
            let cursor = brushesGround && settings.cursorBuildupEnabled && settings.weatherAccumulationEnabled ? NSEvent.mouseLocation : nil
            let cursorLocal = cursor.flatMap { targetWeatherFrame.contains($0) ? CGPoint(x: $0.x - targetWeatherFrame.minX, y: $0.y - targetWeatherFrame.minY) : nil }
            weatherView.step(
                dt: dt,
                settings: settings,
                windowOrigin: targetWeatherFrame.origin,
                carActive: settings.carEnabled,
                carLocalX: carLocalX,
                carLocalY: carLocalY,
                carSpeedX: CGFloat(rig.currentSpeed),
                carLengthPt: carLenPt,
                carHopPt: hopPt,
                headlightsOn: settings.headlightsOn,
                headlightDir: facingDir,
                headlightLenPt: beamLenPt,
                cursorLocal: cursorLocal
            )
        }
    }

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let url = Bundle.main.url(forResource: "MenuBarCar", withExtension: "png"),
           let icon = NSImage(contentsOf: url) {
            icon.size = NSSize(width: 24, height: 13)
            icon.isTemplate = true
            statusItem.button?.image = icon
            statusItem.button?.imagePosition = .imageOnly
            statusItem.button?.setAccessibilityLabel("911 Desktop Buddy")
            statusItem.button?.toolTip = "911 Desktop Buddy"
        } else {
            statusItem.button?.title = "911"
        }
        let menu = NSMenu()
        statusLineItem = NSMenuItem(title: "Driving", action: nil, keyEquivalent: "")
        menu.addItem(statusLineItem)
        menu.addItem(.separator())

        let settingsMI = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsMI.target = self
        menu.addItem(settingsMI)

        carToggleItem = NSMenuItem(title: "Show Porsche", action: #selector(toggleCar), keyEquivalent: "c")
        carToggleItem.target = self
        menu.addItem(carToggleItem)

        weatherToggleItem = NSMenuItem(title: "Show Weather", action: #selector(toggleWeather), keyEquivalent: "w")
        weatherToggleItem.target = self
        menu.addItem(weatherToggleItem)

        let followRoot = NSMenuItem(title: "Follow", action: nil, keyEquivalent: "")
        let followSub = NSMenu()
        for mode in FollowMode.allCases {
            let mi = NSMenuItem(title: mode.rawValue, action: #selector(selectFollowMode(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode.rawValue
            followSub.addItem(mi)
            followMenuItems[mode] = mi
        }
        followRoot.submenu = followSub
        menu.addItem(followRoot)

        let seasonRoot = NSMenuItem(title: "Season", action: nil, keyEquivalent: "")
        let seasonSub = NSMenu()
        for eff in SeasonalEffect.allCases {
            let mi = NSMenuItem(title: eff.rawValue, action: #selector(selectSeason(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = eff.rawValue
            seasonSub.addItem(mi)
            seasonMenuItems[eff] = mi
        }
        seasonRoot.submenu = seasonSub
        menu.addItem(seasonRoot)

        menu.addItem(.separator())
        let pauseMI = NSMenuItem(title: "Pause / Resume", action: #selector(togglePause), keyEquivalent: " ")
        pauseMI.target = self
        menu.addItem(pauseMI)

        let roadMI = NSMenuItem(title: "Show / Hide Road Line", action: #selector(toggleRoad), keyEquivalent: "r")
        roadMI.target = self
        menu.addItem(roadMI)

        menu.addItem(.separator())
        let quitMI = NSMenuItem(title: "Quit 911 Desktop Buddy", action: #selector(quit), keyEquivalent: "q")
        quitMI.target = self
        menu.addItem(quitMI)

        statusItem.menu = menu
        syncMenuCheckmarks()
        updateStatusLabel()
    }

    private func syncMenuCheckmarks() {
        carToggleItem?.state = settings.carEnabled ? .on : .off
        weatherToggleItem?.state = settings.weatherEnabled ? .on : .off
        for (m, item) in followMenuItems {
            item.state = (settings.followMode == m) ? .on : .off
        }
        for (eff, item) in seasonMenuItems {
            item.state = (settings.seasonalEffect == eff) ? .on : .off
        }
    }

    @objc private func toggleCar() {
        settings.carEnabled.toggle()
        settings.save()
        applyLayoutChange()
    }

    @objc private func toggleWeather() {
        settings.weatherEnabled.toggle()
        settings.save()
        applyLayoutChange()
    }

    @objc private func selectFollowMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = FollowMode(rawValue: raw) else { return }
        settings.followMode = mode
        settings.save()
        applyLayoutChange()
    }

    @objc private func selectSeason(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let eff = SeasonalEffect(rawValue: raw) else { return }
        settings.seasonalEffect = eff
        if eff != .off && !settings.weatherEnabled {
            settings.weatherEnabled = true
        }
        settings.save()
        applyLayoutChange()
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
