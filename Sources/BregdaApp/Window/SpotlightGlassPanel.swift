import AppKit
import BregdaCore
import Foundation
import SwiftUI

@MainActor
public final class SpotlightGlassPanel: NSPanel {
    public static let defaultWidth: CGFloat = 456
    public static let cornerRadius: CGFloat = 22

    private let controller: PickerController
    private var hostingView: NSHostingView<PickerRootView>?
    private var keyMonitor: Any?
    private var lastReportedHeight: CGFloat = 200
    private var isDismissing: Bool = false
    private var isWarpingDismiss: Bool = false
    private var warpDismissTask: Task<Void, Never>?

    public init(controller: PickerController) {
        self.controller = controller
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 200),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        configureWindow()
        installRootView()
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleKeyEvent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if !handleKeyEvent(event) {
            super.keyDown(with: event)
        }
    }

    public func presentAnimated() {
        warpDismissTask?.cancel()
        warpDismissTask = nil
        isDismissing = false
        isWarpingDismiss = false
        ignoresMouseEvents = false
        level = .floating
        installKeyMonitor()

        let motion = controller.effectiveMotionProfile
        let initialHeight = measureCurrentHeight()
        lastReportedHeight = initialHeight
        let targetFrame = computeActiveScreenFrame(height: initialHeight)

        if motion.isEnabled && motion.arrivalDropY > 0 {
            var startFrame = targetFrame
            startFrame.origin.y += motion.arrivalDropY
            setFrame(startFrame, display: true)
            alphaValue = 0
        } else {
            setFrame(targetFrame, display: true)
            alphaValue = motion.isEnabled ? 0 : 1
        }
        layoutIfNeeded()

        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()

        if controller.state.isEditingURL {
            DispatchQueue.main.async { [weak self] in
                self?.controller.focusURLEditor(selectAll: false)
            }
        } else {
            makeFirstResponder(nil)
        }

        guard motion.isEnabled else {
            alphaValue = 1.0
            return
        }

        // Animate window frame & alpha cleanly without ever mutating NSGlassEffectView's layer anchorPoint or transform.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = max(0.11, motion.arrivalDuration)
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            animator().setFrame(targetFrame, display: true)
            animator().alphaValue = 1.0
        }
    }

    /// Plays the floating Shifted Slip warp exit above the activating target browser.
    /// Does not steal clicks or focus from the newly activated browser (`ignoresMouseEvents = true`).
    public func dismissWithShiftedWarp(motion: EffectiveMotionProfile) {
        warpDismissTask?.cancel()
        guard motion.isEnabled, isVisible else {
            dismiss(hideApp: false)
            return
        }

        isWarpingDismiss = true
        isDismissing = true
        ignoresMouseEvents = true
        removeKeyMonitor()
        level = .statusBar

        let holdMs = max(30, Int((motion.launchSurgeHold * 1000).rounded()))
        let exitDuration = max(0.10, motion.launchPanelExitDuration)
        let glideX = motion.launchPanelGlideX
        let liftY = motion.launchPanelLiftY

        warpDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(holdMs))
            guard !Task.isCancelled, let self, self.isWarpingDismiss else { return }

            var exitFrame = self.frame
            exitFrame.origin.x += glideX
            exitFrame.origin.y += liftY

            NSAnimationContext.runAnimationGroup({ context in
                context.duration = exitDuration
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
                self.animator().setFrame(exitFrame, display: true)
                self.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.isWarpingDismiss else { return }
                    self.finishWarpDismissCleanup()
                }
            })
        }
    }

    private func finishWarpDismissCleanup() {
        warpDismissTask?.cancel()
        warpDismissTask = nil
        orderOut(nil)
        alphaValue = 1.0
        level = .floating
        ignoresMouseEvents = false
        isWarpingDismiss = false
        isDismissing = false
        controller.cancelLaunchWarp()
    }

    public func dismiss(hideApp: Bool) {
        warpDismissTask?.cancel()
        warpDismissTask = nil
        guard !isDismissing || isWarpingDismiss else { return }
        isDismissing = true
        isWarpingDismiss = false
        ignoresMouseEvents = false
        level = .floating
        removeKeyMonitor()
        orderOut(nil)
        alphaValue = 1.0
        controller.cancelLaunchWarp()
        if hideApp {
            NSApp.hide(nil)
        }
        isDismissing = false
    }

    public func updateHeight(_ newHeight: CGFloat, animated: Bool) {
        guard !isWarpingDismiss else { return }
        let clamped = clampHeight(newHeight)
        guard abs(clamped - lastReportedHeight) > 0.5 else { return }
        lastReportedHeight = clamped

        var targetFrame = frame
        let topEdge = targetFrame.maxY
        targetFrame.size.width = Self.defaultWidth
        targetFrame.size.height = clamped
        targetFrame.origin.y = topEdge - clamped

        if animated && isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.20
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.0)
                animator().setFrame(targetFrame, display: true)
            }
        } else {
            setFrame(targetFrame, display: true)
        }
    }

    public override func resignKey() {
        super.resignKey()
        if !controller.isPermissionPanelOpen && isVisible && !isDismissing && !isWarpingDismiss {
            dismiss(hideApp: false)
        }
    }

    public func layoutDiagnostics() -> String {
        let cvFrame = contentView?.frame ?? .zero
        let cvBounds = contentView?.bounds ?? .zero
        let anchor = contentView?.layer?.anchorPoint ?? .zero
        let pos = contentView?.layer?.position ?? .zero
        let hostFrame = hostingView?.frame ?? .zero
        let hostFit = hostingView?.fittingSize ?? .zero
        let modeDesc: String
        switch controller.state.mode {
        case .browsers:
            modeDesc = "browsers(\(controller.state.browsers.count))"
        case let .profiles(id, loadState, _):
            modeDesc = "profiles(\(id),\(loadState))"
        }
        return "mode=\(modeDesc) window=\(frame) contentView.frame=\(cvFrame) contentView.bounds=\(cvBounds) layer.anchor=\(anchor) layer.pos=\(pos) host.frame=\(hostFrame) host.fit=\(hostFit)"
    }

    private func clampHeight(_ height: CGFloat) -> CGFloat {
        max(140, min(ceil(height), 540))
    }

    private func measureCurrentHeight() -> CGFloat {
        guard let hostingView else { return lastReportedHeight }
        hostingView.layoutSubtreeIfNeeded()
        let fitted = hostingView.fittingSize.height
        if fitted.isFinite && fitted > 40 {
            return clampHeight(fitted)
        }
        return lastReportedHeight
    }

    private func configureWindow() {
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle,
        ]
    }

    private func installRootView() {
        let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type
        let usesNativeLiquidGlass = glassClass != nil

        let rootView = PickerRootView(
            controller: controller,
            showFallbackBorder: !usesNativeLiquidGlass,
            onMeasuredHeightChange: { [weak self] measured in
                self?.updateHeight(measured, animated: true)
            }
        )

        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        host.frame = NSRect(x: 0, y: 0, width: Self.defaultWidth, height: lastReportedHeight)
        self.hostingView = host

        if let glassClass {
            // Instantiate native macOS 26+ NSGlassEffectView dynamically so Bregda compiles cleanly
            // across macOS 15, macOS 26, and macOS 27 SDKs while using real Liquid Glass at runtime.
            let glass = glassClass.init(frame: host.bounds)
            glass.autoresizingMask = [.width, .height]
            glass.setValue(NSNumber(value: Double(Self.cornerRadius)), forKey: "cornerRadius")
            glass.setValue(NSNumber(value: 0), forKey: "style") // NSGlassEffectView.Style.regular
            if glass.responds(to: NSSelectorFromString("setEffectIsInteractive:")) {
                glass.setValue(NSNumber(value: true), forKey: "effectIsInteractive")
            }
            glass.setValue(host, forKey: "contentView")
            contentView = glass
        } else {
            let visual = NSVisualEffectView(frame: host.bounds)
            visual.material = .hudWindow
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.wantsLayer = true
            visual.layer?.cornerRadius = Self.cornerRadius
            visual.layer?.masksToBounds = true
            visual.autoresizingMask = [.width, .height]
            visual.addSubview(host)
            contentView = visual
        }
    }

    private func computeActiveScreenFrame(height: CGFloat) -> NSRect {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let visible = screen?.visibleFrame else {
            return NSRect(x: 200, y: 400, width: Self.defaultWidth, height: height)
        }

        let x = visible.midX - Self.defaultWidth / 2
        // Anchor top edge near Spotlight's ergonomic upper-third sweet spot (~24% from top)
        let topY = visible.maxY - visible.height * 0.24
        let y = max(visible.minY + 24, topY - height)
        return NSRect(x: round(x), y: round(y), width: Self.defaultWidth, height: height)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible, self.isKeyWindow, !self.isWarpingDismiss else {
                return event
            }
            if self.handleKeyEvent(event) {
                return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard !controller.isPermissionPanelOpen, !isWarpingDismiss else { return false }
        let firstResponder = firstResponder
        let isEditingURL = controller.state.isEditingURL || (firstResponder is NSTextView)
        guard let command = KeyEventTranslator.translate(
            keyCode: event.keyCode,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            characters: event.characters,
            modifierFlags: event.modifierFlags,
            mode: controller.state.mode,
            isEditingURL: isEditingURL
        ) else {
            return false
        }

        switch command {
        case let .picker(input):
            controller.send(input)
        case .openPreferences:
            dismiss(hideApp: false)
            controller.openPreferences()
        case .focusURLEditor:
            controller.focusURLEditor(selectAll: true)
        case .pasteURLFromClipboard:
            controller.pasteURLFromClipboard()
        }
        return true
    }
}
