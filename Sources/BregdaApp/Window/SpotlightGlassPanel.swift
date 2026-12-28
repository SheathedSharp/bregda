import AppKit
import BregdaCore
import Foundation
import SwiftUI

@MainActor
public final class SpotlightGlassPanel: NSPanel {
    public static let defaultWidth: CGFloat = 468
    public static let cornerRadius: CGFloat = 26
    public static let portalWidth: CGFloat = 344
    public static let portalHeight: CGFloat = 66
    public static let portalCornerRadius: CGFloat = 33

    private let controller: PickerController
    private var hostingView: NSHostingView<PickerRootView>?
    private var glassBackingView: NSView?
    private var usesNativeLiquidGlass: Bool = false
    private var keyMonitor: Any?
    private var lastReportedHeight: CGFloat = 200
    private var isDismissing: Bool = false
    private var isMorphingDismiss: Bool = false
    private var morphDismissTask: Task<Void, Never>?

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
        morphDismissTask?.cancel()
        morphDismissTask = nil
        isDismissing = false
        isMorphingDismiss = false
        ignoresMouseEvents = false
        level = .floating
        applySurfaceCornerRadius(Self.cornerRadius)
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

        // Animate window frame & alpha cleanly without mutating NSGlassEffectView's layer anchorPoint or transform.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = max(0.11, motion.arrivalDuration)
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            animator().setFrame(targetFrame, display: true)
            animator().alphaValue = 1.0
        }
    }

    /// Smoothly morphs the Spotlight glass window into a centered Departure Capsule (`344 × 66`),
    /// holds for a poised optical beat above the activating browser, then lifts and dissolves away.
    public func dismissWithPortalMorph(motion: EffectiveMotionProfile) {
        morphDismissTask?.cancel()
        guard motion.isEnabled, isVisible else {
            dismiss(hideApp: false)
            return
        }

        isMorphingDismiss = true
        isDismissing = true
        ignoresMouseEvents = true
        removeKeyMonitor()
        level = .statusBar

        let currentFrame = frame
        let portalFrame = NSRect(
            x: round(currentFrame.midX - Self.portalWidth / 2),
            y: round(currentFrame.maxY - Self.portalHeight - 16),
            width: Self.portalWidth,
            height: Self.portalHeight
        )

        applySurfaceCornerRadius(Self.portalCornerRadius)

        // Beat 1: Sculptural collapse into centered Departure Capsule
        NSAnimationContext.runAnimationGroup { context in
            context.duration = max(0.12, motion.morphCollapseDuration)
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            animator().setFrame(portalFrame, display: true)
        }

        let waitBeforeAscentMs = max(80, Int(((motion.morphCollapseDuration + motion.morphPoiseHold) * 1000).rounded()))
        let ascentDuration = max(0.12, motion.morphAscentDuration)
        let ascentY = motion.morphAscentY

        morphDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(waitBeforeAscentMs))
            guard !Task.isCancelled, let self, self.isMorphingDismiss else { return }

            // Beat 3: Graceful optical ascent & dissolve
            var exitFrame = portalFrame
            exitFrame.origin.y += ascentY

            NSAnimationContext.runAnimationGroup({ context in
                context.duration = ascentDuration
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
                self.animator().setFrame(exitFrame, display: true)
                self.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.isMorphingDismiss else { return }
                    self.finishMorphDismissCleanup()
                }
            })
        }
    }

    private func finishMorphDismissCleanup() {
        morphDismissTask?.cancel()
        morphDismissTask = nil
        orderOut(nil)
        alphaValue = 1.0
        level = .floating
        ignoresMouseEvents = false
        isMorphingDismiss = false
        isDismissing = false
        applySurfaceCornerRadius(Self.cornerRadius)
        controller.cancelLaunchPortal()
    }

    public func dismiss(hideApp: Bool) {
        morphDismissTask?.cancel()
        morphDismissTask = nil
        guard !isDismissing || isMorphingDismiss else { return }
        isDismissing = true
        isMorphingDismiss = false
        ignoresMouseEvents = false
        level = .floating
        removeKeyMonitor()
        orderOut(nil)
        alphaValue = 1.0
        applySurfaceCornerRadius(Self.cornerRadius)
        controller.cancelLaunchPortal()
        if hideApp {
            NSApp.hide(nil)
        }
        isDismissing = false
    }

    public func updateHeight(_ newHeight: CGFloat, animated: Bool) {
        guard !isMorphingDismiss else { return }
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
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.0)
                animator().setFrame(targetFrame, display: true)
            }
        } else {
            setFrame(targetFrame, display: true)
        }
    }

    public override func resignKey() {
        super.resignKey()
        if !controller.isPermissionPanelOpen && isVisible && !isDismissing && !isMorphingDismiss {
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

    private func applySurfaceCornerRadius(_ radius: CGFloat) {
        guard let backing = glassBackingView else { return }
        if usesNativeLiquidGlass {
            backing.setValue(NSNumber(value: Double(radius)), forKey: "cornerRadius")
        } else {
            backing.layer?.cornerRadius = radius
        }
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
        usesNativeLiquidGlass = glassClass != nil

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
            let glass = glassClass.init(frame: host.bounds)
            glass.autoresizingMask = [.width, .height]
            glass.setValue(NSNumber(value: Double(Self.cornerRadius)), forKey: "cornerRadius")
            glass.setValue(NSNumber(value: 0), forKey: "style")
            if glass.responds(to: NSSelectorFromString("setEffectIsInteractive:")) {
                glass.setValue(NSNumber(value: true), forKey: "effectIsInteractive")
            }
            glass.setValue(host, forKey: "contentView")
            glassBackingView = glass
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
            glassBackingView = visual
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
        let topY = visible.maxY - visible.height * 0.24
        let y = max(visible.minY + 24, topY - height)
        return NSRect(x: round(x), y: round(y), width: Self.defaultWidth, height: height)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible, self.isKeyWindow, !self.isMorphingDismiss else {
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
        guard !controller.isPermissionPanelOpen, !isMorphingDismiss else { return false }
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
