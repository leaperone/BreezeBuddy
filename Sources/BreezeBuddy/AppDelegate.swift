import AppKit
import SwiftUI

final class FanPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class ControlsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let baseFanSize = NSSize(width: 248, height: 306)
    private let state = FanState()
    private let noiseEngine = NoiseEngine()

    private var fanPanel: FanPanel!
    private var controlsPanel: ControlsPanel!
    private var statusItem: NSStatusItem!
    private var dragStartOrigin: NSPoint?
    private var keyMonitor: Any?
    private var notificationTokens: [NSObjectProtocol] = []

    private var fanSize: NSSize {
        NSSize(
            width: baseFanSize.width * CGFloat(state.petScale),
            height: baseFanSize.height * CGFloat(state.petScale)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureFanPanel()
        configureControlsPanel()
        configureStatusItem()
        configureNotifications()

        state.onAudioChange = { [weak self] settings in
            self?.noiseEngine.update(settings)
        }
        state.onTimerFinished = { [weak self] in
            self?.noiseEngine.playTimerChime()
        }
        state.onGearChanged = { [weak self] in
            self?.noiseEngine.playGearClick()
        }
        state.notifyAudio()

        restoreOrParkFan(animated: false)
        fanPanel.orderFrontRegardless()
        captureFixturesIfRequested()
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.saveWindowOrigin(fanPanel.frame.origin)
        noiseEngine.stopImmediately()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        notificationTokens.forEach(NotificationCenter.default.removeObserver)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func configureFanPanel() {
        let panel = FanPanel(
            contentRect: NSRect(origin: .zero, size: fanSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .canJoinAllApplications
        ]

        let rootView = FanPetView(
            state: state,
            onToggleControls: { [weak self] in self?.toggleControls() },
            onDrag: { [weak self] translation in self?.moveFan(translation: translation) },
            onDragEnded: { [weak self] translation in self?.finishMovingFan(translation: translation) },
            onMagnify: { [weak self] magnification in self?.adjustFanScale(by: magnification) },
            onQuit: { NSApp.terminate(nil) }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: fanSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        fanPanel = panel
    }

    private func configureControlsPanel() {
        let panel = ControlsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 404, height: 680),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .transient,
            .ignoresCycle,
            .canJoinAllApplications
        ]

        let rootView = ControlPanelView(
            state: state,
            onClose: { [weak self] in self?.hideControls() },
            onResetPosition: { [weak self] in self?.resetPosition() },
            onQuit: { NSApp.terminate(nil) }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let size = NSSize(
            width: max(404, fitting.width),
            height: max(430, fitting.height)
        )
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.setContentSize(size)
        panel.contentView = hosting

        controlsPanel = panel
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "fanblades.fill",
                accessibilityDescription: "小风扇"
            )
            button.toolTip = "小风扇"
        }

        let menu = NSMenu(title: "小风扇")
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let showItem = NSMenuItem(
            title: fanPanel.isVisible ? "隐藏小风扇" : "显示小风扇",
            action: #selector(toggleFanVisibility),
            keyEquivalent: ""
        )
        showItem.target = self
        menu.addItem(showItem)

        let controlsItem = NSMenuItem(
            title: "打开控制面板",
            action: #selector(showControlsFromMenu),
            keyEquivalent: ""
        )
        controlsItem.target = self
        menu.addItem(controlsItem)

        menu.addItem(.separator())

        let powerItem = NSMenuItem(
            title: state.isOn ? "关闭风扇" : "开启风扇",
            action: #selector(togglePower),
            keyEquivalent: ""
        )
        powerItem.target = self
        menu.addItem(powerItem)

        let speedMenu = NSMenu(title: "风速")
        for level in 1 ... 3 {
            let item = NSMenuItem(
                title: "\(level) 档",
                action: #selector(selectLevel(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = level
            item.state = state.level == level ? .on : .off
            speedMenu.addItem(item)
        }
        let speedItem = NSMenuItem(title: "风速", action: nil, keyEquivalent: "")
        speedItem.submenu = speedMenu
        menu.addItem(speedItem)

        let oscillationItem = NSMenuItem(
            title: "左右摇头",
            action: #selector(toggleOscillation),
            keyEquivalent: ""
        )
        oscillationItem.target = self
        oscillationItem.state = state.oscillates ? .on : .off
        menu.addItem(oscillationItem)

        let soundItem = NSMenuItem(
            title: "白噪音",
            action: #selector(toggleSound),
            keyEquivalent: ""
        )
        soundItem.target = self
        soundItem.state = state.soundEnabled ? .on : .off
        menu.addItem(soundItem)

        let sizeMenu = NSMenu(title: "大小")
        for option in [
            (title: "小", percent: 80),
            (title: "标准", percent: 100),
            (title: "大", percent: 125),
            (title: "特大", percent: 150)
        ] {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(selectFanScale(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = option.percent
            item.state = abs(state.petScale - Double(option.percent) / 100) < 0.03 ? .on : .off
            sizeMenu.addItem(item)
        }
        let sizeItem = NSMenuItem(title: "大小", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        menu.addItem(.separator())

        let resetItem = NSMenuItem(
            title: "停靠到右下角",
            action: #selector(resetPositionAction),
            keyEquivalent: ""
        )
        resetItem.target = self
        menu.addItem(resetItem)

        let quitItem = NSMenuItem(
            title: "退出小风扇",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleFanVisibility() {
        if fanPanel.isVisible {
            hideControls()
            fanPanel.orderOut(nil)
        } else {
            clampFanToVisibleScreens()
            fanPanel.orderFrontRegardless()
        }
    }

    @objc private func showControlsFromMenu() {
        if !fanPanel.isVisible {
            clampFanToVisibleScreens()
            fanPanel.orderFrontRegardless()
        }
        showControls()
    }

    @objc private func togglePower() {
        state.togglePower()
    }

    @objc private func selectLevel(_ sender: NSMenuItem) {
        state.setLevel(sender.tag)
    }

    @objc private func toggleOscillation() {
        state.oscillates.toggle()
    }

    @objc private func toggleSound() {
        state.soundEnabled.toggle()
    }

    @objc private func selectFanScale(_ sender: NSMenuItem) {
        setFanScale(Double(sender.tag) / 100)
    }

    @objc private func resetPositionAction() {
        resetPosition()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func configureNotifications() {
        let center = NotificationCenter.default
        notificationTokens.append(
            center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.clampFanToVisibleScreens()
                self?.hideControls()
            }
        )

        notificationTokens.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, self.fanPanel.isVisible else { return }
                self.hideControls()
                self.fanPanel.orderFrontRegardless()
            }
        )

        notificationTokens.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.noiseEngine.stopImmediately()
            }
        )

        notificationTokens.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.state.notifyAudio()
                self.clampFanToVisibleScreens()
                self.fanPanel.orderFrontRegardless()
            }
        )
    }

    private func toggleControls() {
        controlsPanel.isVisible ? hideControls() : showControls()
    }

    private func showControls() {
        positionControlsPanel()
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        controlsPanel.makeKeyAndOrderFront(nil)
    }

    private func hideControls() {
        controlsPanel?.orderOut(nil)
        removeKeyMonitor()
    }

    private func positionControlsPanel() {
        guard let screen = bestScreen(for: fanPanel.frame) else { return }
        let visible = screen.visibleFrame
        let fan = fanPanel.frame
        let size = controlsPanel.frame.size
        let gap: CGFloat = -4

        var origin = NSPoint(
            x: fan.minX - size.width - gap,
            y: fan.midY - size.height / 2
        )

        if origin.x < visible.minX {
            origin.x = fan.maxX + gap
        }
        if origin.x + size.width > visible.maxX {
            origin.x = min(max(visible.minX, fan.midX - size.width / 2), visible.maxX - size.width)
            origin.y = fan.maxY - 16
        }

        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        controlsPanel.setFrameOrigin(origin)
    }

    private func moveFan(translation: CGSize) {
        if dragStartOrigin == nil {
            dragStartOrigin = fanPanel.frame.origin
            hideControls()
        }
        guard let start = dragStartOrigin else { return }
        fanPanel.setFrameOrigin(
            NSPoint(x: start.x + translation.width, y: start.y + translation.height)
        )
    }

    private func finishMovingFan(translation: CGSize) {
        if dragStartOrigin == nil {
            dragStartOrigin = fanPanel.frame.origin
        }
        moveFan(translation: translation)
        dragStartOrigin = nil
        snapAndClampFan()
    }

    private func adjustFanScale(by magnification: CGFloat) {
        let multiplier = max(0.70, 1 + Double(magnification))
        setFanScale(state.petScale * multiplier)
    }

    private func setFanScale(_ scale: Double) {
        let oldCenter = NSPoint(x: fanPanel.frame.midX, y: fanPanel.frame.midY)
        state.setPetScale(scale)
        let size = fanSize
        let frame = NSRect(
            x: oldCenter.x - size.width / 2,
            y: oldCenter.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        fanPanel.setFrame(frame, display: true)
        clampFanToVisibleScreens()
        if controlsPanel.isVisible {
            positionControlsPanel()
        }
        state.saveWindowOrigin(fanPanel.frame.origin)
    }

    private func snapAndClampFan() {
        guard let screen = bestScreen(for: fanPanel.frame) ?? screenUnderMouse() else { return }
        let visible = screen.visibleFrame
        var origin = fanPanel.frame.origin
        let threshold: CGFloat = 34
        var didSnap = false

        let left = visible.minX + 14
        let right = visible.maxX - fanPanel.frame.width - 14
        let bottom = visible.minY + 12
        let top = visible.maxY - fanPanel.frame.height - 12

        if abs(origin.x - left) < threshold {
            origin.x = left
            didSnap = true
        } else if abs(origin.x - right) < threshold {
            origin.x = right
            didSnap = true
        }
        if abs(origin.y - bottom) < threshold {
            origin.y = bottom
            didSnap = true
        } else if abs(origin.y - top) < threshold {
            origin.y = top
            didSnap = true
        }

        origin.x = min(max(origin.x, visible.minX), visible.maxX - fanPanel.frame.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - fanPanel.frame.height)

        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reducedMotion ? 0.12 : 0.36
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fanPanel.animator().setFrameOrigin(origin)
        }

        if didSnap {
            NSHapticFeedbackManager.defaultPerformer.perform(
                .alignment,
                performanceTime: .now
            )
        }
        state.saveWindowOrigin(origin)
    }

    private func restoreOrParkFan(animated: Bool) {
        if let saved = state.savedWindowOrigin {
            fanPanel.setFrameOrigin(saved)
            if frameIntersectsAnyVisibleScreen(fanPanel.frame) {
                clampFanToVisibleScreens()
                return
            }
        }
        parkFan(on: screenUnderMouse() ?? NSScreen.main ?? NSScreen.screens.first, animated: animated)
    }

    private func resetPosition() {
        state.clearSavedWindowOrigin()
        parkFan(on: screenUnderMouse() ?? bestScreen(for: fanPanel.frame), animated: true)
        hideControls()
    }

    private func parkFan(on screen: NSScreen?, animated: Bool) {
        guard let screen else { return }
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.maxX - fanPanel.frame.width - 20,
            y: visible.minY + 14
        )
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.12 : 0.38
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                fanPanel.animator().setFrameOrigin(origin)
            }
        } else {
            fanPanel.setFrameOrigin(origin)
        }
        state.saveWindowOrigin(origin)
    }

    private func clampFanToVisibleScreens() {
        if frameIntersectsAnyVisibleScreen(fanPanel.frame) {
            guard let screen = bestScreen(for: fanPanel.frame) else { return }
            let visible = screen.visibleFrame
            var origin = fanPanel.frame.origin
            origin.x = min(max(origin.x, visible.minX), visible.maxX - fanPanel.frame.width)
            origin.y = min(max(origin.y, visible.minY), visible.maxY - fanPanel.frame.height)
            fanPanel.setFrameOrigin(origin)
            state.saveWindowOrigin(origin)
        } else {
            parkFan(on: NSScreen.main ?? NSScreen.screens.first, animated: false)
        }
    }

    private func bestScreen(for frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { lhs, rhs in
            frame.intersection(lhs.frame).area < frame.intersection(rhs.frame).area
        }
    }

    private func screenUnderMouse() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func frameIntersectsAnyVisibleScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { frame.intersection($0.visibleFrame).area > 4_000 }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.controlsPanel.isVisible else { return event }
            switch event.keyCode {
            case 53:
                self.hideControls()
                return nil
            case 49:
                self.state.togglePower()
                return nil
            default:
                let key = event.charactersIgnoringModifiers?.lowercased()
                if let key, let level = Int(key), (1 ... 3).contains(level) {
                    self.state.setLevel(level)
                    return nil
                }
                if key == "o" {
                    self.state.oscillates.toggle()
                    return nil
                }
                if key == "n" {
                    self.state.soundEnabled.toggle()
                    return nil
                }
                if key == "+" || key == "=" {
                    self.setFanScale(self.state.petScale + 0.10)
                    return nil
                }
                if key == "-" {
                    self.setFanScale(self.state.petScale - 0.10)
                    return nil
                }
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        guard let keyMonitor else { return }
        NSEvent.removeMonitor(keyMonitor)
        self.keyMonitor = nil
    }

    private func captureFixturesIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["BREEZE_BUDDY_SNAPSHOT_DIR"],
              !directory.isEmpty else { return }

        showControls()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let target = URL(fileURLWithPath: directory, isDirectory: true)
            try? FileManager.default.createDirectory(
                at: target,
                withIntermediateDirectories: true
            )
            self.writeSnapshot(
                of: self.fanPanel.contentView,
                to: target.appendingPathComponent("fan-window.png")
            )
            self.writeSnapshot(
                of: self.controlsPanel.contentView,
                to: target.appendingPathComponent("controls-window.png")
            )
            NSApp.terminate(nil)
        }
    }

    private func writeSnapshot(of view: NSView?, to url: URL) {
        guard let view,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

private extension NSRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
