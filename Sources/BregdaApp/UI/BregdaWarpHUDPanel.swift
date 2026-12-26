import AppKit
import BregdaCore
import SwiftUI

public struct WarpHUDPayload {
    public let url: URL
    public let browser: BrowserApp
    public let browserIcon: NSImage
    public let profile: BrowserProfile?
    public let profileDirectoryFallback: String?
    public let targetLabel: String
    public let contextLabel: String
    public let isPreview: Bool

    public init(
        url: URL,
        browser: BrowserApp,
        browserIcon: NSImage,
        profile: BrowserProfile? = nil,
        profileDirectoryFallback: String? = nil,
        targetLabel: String,
        contextLabel: String,
        isPreview: Bool = false
    ) {
        self.url = url
        self.browser = browser
        self.browserIcon = browserIcon
        self.profile = profile
        self.profileDirectoryFallback = profileDirectoryFallback
        self.targetLabel = targetLabel
        self.contextLabel = contextLabel
        self.isPreview = isPreview
    }
}

@MainActor
@Observable
final class WarpHUDState {
    var payload: WarpHUDPayload?
    var isExpanded: Bool = false
    var contentOpacity: Double = 0.0
    var contentBlur: CGFloat = 4.0
    var markShift: CGFloat = 0.0
    var rimAngle: Double = -40
    var rimOpacity: Double = 0.0
    var isHovering: Bool = false
    var isExiting: Bool = false
}

/// Sculpted, Dynamic-Island-inspired monochrome Liquid Glass capsule for auto-routed links.
/// Unfurls fluidly from a compact Bregda mark seed (`62 × 48`) into a crisp pill (`364 × 48`),
/// pauses on hover, offers a one-click `Switch` escape hatch, and tucks smoothly back into the top edge.
@MainActor
public final class BregdaWarpHUDPanel: NSPanel {
    public static let collapsedWidth: CGFloat = 62
    public static let expandedWidth: CGFloat = 368
    public static let hudHeight: CGFloat = 48
    public static let cornerRadius: CGFloat = 24

    private let hudState = WarpHUDState()
    private var hostingView: NSHostingView<BregdaWarpHUDView>?
    private var dismissTask: Task<Void, Never>?
    private var sequenceTask: Task<Void, Never>?
    private var onSwitchHandler: (() -> Void)?
    private var currentProfile: EffectiveMotionProfile = .expressive

    public init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.expandedWidth, height: Self.hudHeight),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        configureWindow()
        installRootView()
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func present(
        payload: WarpHUDPayload,
        motion: EffectiveMotionProfile,
        staticForCapture: Bool = false,
        onSwitch: @escaping () -> Void
    ) {
        dismissTask?.cancel()
        sequenceTask?.cancel()

        self.currentProfile = motion
        self.onSwitchHandler = onSwitch
        self.ignoresMouseEvents = false

        hudState.payload = payload
        hudState.isHovering = false
        hudState.isExiting = false

        let expandedFrame = computeFrame(width: Self.expandedWidth, extraLiftY: 0)

        if staticForCapture || !motion.isEnabled {
            hudState.isExpanded = true
            hudState.contentOpacity = 1.0
            hudState.contentBlur = 0.0
            hudState.markShift = 1.0
            hudState.rimAngle = 140
            hudState.rimOpacity = 0.72
            setFrame(expandedFrame, display: true)
            alphaValue = 1.0
            orderFrontRegardless()
            if !staticForCapture {
                scheduleAutoDismiss(after: motion.hudHoldDuration)
            }
            return
        }

        // Phase 1: Seed pill right below the menu bar (compact 62x48 monochrome Bregda mark)
        hudState.isExpanded = false
        hudState.contentOpacity = 0.0
        hudState.contentBlur = 5.0
        hudState.markShift = 0.0
        hudState.rimAngle = -60
        hudState.rimOpacity = 0.0

        let seedStartFrame = computeFrame(width: Self.collapsedWidth, extraLiftY: motion.hudDropY)
        let seedRestFrame = computeFrame(width: Self.collapsedWidth, extraLiftY: 0)

        setFrame(seedStartFrame, display: true)
        alphaValue = 0.0
        orderFrontRegardless()

        // Smooth drop-in of seed pill
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            animator().setFrame(seedRestFrame, display: true)
            animator().alphaValue = 1.0
        }

        // Phase 2: Dynamic Island horizontal unfurl into full 368x48 capsule
        sequenceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(95))
            guard !Task.isCancelled, let self else { return }

            self.hudState.isExpanded = true
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = motion.hudUnfurlDuration
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
                self.animator().setFrame(expandedFrame, display: true)
            }, completionHandler: nil)

            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: motion.hudUnfurlDuration)) {
                self.hudState.contentOpacity = 1.0
                self.hudState.contentBlur = 0.0
                self.hudState.markShift = 1.0
            }

            self.hudState.rimOpacity = 0.85
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.72)) {
                self.hudState.rimAngle = 260
            }
            try? await Task.sleep(for: .milliseconds(560))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                self.hudState.rimOpacity = 0.0
            }
        }

        scheduleAutoDismiss(after: 0.14 + motion.hudUnfurlDuration + motion.hudHoldDuration)
    }

    public func dismissImmediately() {
        dismissTask?.cancel()
        sequenceTask?.cancel()
        hudState.isExiting = false
        orderOut(nil)
    }

    private func scheduleAutoDismiss(after delay: Double) {
        dismissTask?.cancel()
        let ms = max(120, Int((delay * 1000).rounded()))
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(ms))
            guard !Task.isCancelled, let self else { return }
            guard !self.hudState.isHovering else { return }
            self.dismissAnimated()
        }
    }

    private func handleHoverChanged(_ hovering: Bool) {
        hudState.isHovering = hovering
        if hovering {
            dismissTask?.cancel()
        } else if !hudState.isExiting {
            scheduleAutoDismiss(after: 0.65)
        }
    }

    private func handleSwitchTapped() {
        let callback = onSwitchHandler
        dismissImmediately()
        callback?()
    }

    private func dismissAnimated() {
        guard isVisible, !hudState.isExiting else { return }
        hudState.isExiting = true
        ignoresMouseEvents = true

        let motion = currentProfile
        guard motion.isEnabled, motion.hudTuckDuration > 0 else {
            orderOut(nil)
            hudState.isExiting = false
            return
        }

        // Fold back smoothly into the compact Bregda seed pill and tuck up toward the menu bar
        withAnimation(.easeIn(duration: motion.hudTuckDuration * 0.55)) {
            hudState.contentOpacity = 0.0
            hudState.contentBlur = 4.0
            hudState.markShift = 0.0
            hudState.rimOpacity = 0.0
        }

        let foldFrame = computeFrame(width: Self.collapsedWidth, extraLiftY: motion.hudDropY)

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = motion.hudTuckDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
            animator().setFrame(foldFrame, display: true)
            animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.hudState.isExiting else { return }
                self.orderOut(nil)
                self.hudState.isExiting = false
                self.hudState.isExpanded = false
                self.ignoresMouseEvents = false
            }
        })
    }

    private func configureWindow() {
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        isMovableByWindowBackground = false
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

        let view = BregdaWarpHUDView(
            state: hudState,
            showFallbackBorder: !usesNativeLiquidGlass,
            onHoverChange: { [weak self] hovering in
                self?.handleHoverChanged(hovering)
            },
            onSwitch: { [weak self] in
                self?.handleSwitchTapped()
            }
        )

        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        host.frame = NSRect(x: 0, y: 0, width: Self.expandedWidth, height: Self.hudHeight)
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

    private func computeFrame(width: CGFloat, extraLiftY: CGFloat) -> NSRect {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let visible = screen?.visibleFrame else {
            return NSRect(x: 300, y: 760 + extraLiftY, width: width, height: Self.hudHeight)
        }

        let x = round(visible.midX - width / 2)
        // Perched cleanly right below the menu bar like Dynamic Island
        let topY = visible.maxY - 14 + extraLiftY
        let y = round(topY - Self.hudHeight)
        return NSRect(x: x, y: y, width: width, height: Self.hudHeight)
    }
}

// MARK: - Sculpted Dynamic Island Capsule Content

struct BregdaWarpHUDView: View {
    @Bindable var state: WarpHUDState
    let showFallbackBorder: Bool
    let onHoverChange: (Bool) -> Void
    let onSwitch: () -> Void

    var body: some View {
        ZStack {
            if state.isExpanded, let payload = state.payload {
                expandedContent(payload: payload)
                    .opacity(state.contentOpacity)
                    .blur(radius: state.contentBlur)
            } else {
                // Compact monochrome Bregda seed mark during emergence & tuck
                BregdaMarkView(shiftProgress: state.markShift)
                    .frame(width: 19, height: 19)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if showFallbackBorder {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.28),
                                Color.white.opacity(0.08),
                                Color.black.opacity(0.12),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            OpticalGlassRimSweep(
                angleDegrees: state.rimAngle,
                opacity: state.rimOpacity,
                cornerRadius: BregdaWarpHUDPanel.cornerRadius
            )
        }
        .clipShape(Capsule())
        .contentShape(Capsule())
        .onHover(perform: onHoverChange)
        .onTapGesture(perform: onSwitch)
    }

    private func expandedContent(payload: WarpHUDPayload) -> some View {
        let formatted = URLDisplayFormatter.format(payload.url)
        let hostText = formatted.displayHost.isEmpty ? payload.url.absoluteString : formatted.displayHost

        return HStack(spacing: 11) {
            Image(nsImage: payload.browserIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .shadow(color: Color.black.opacity(0.18), radius: 2.5, y: 1)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(payload.targetLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(hostText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !payload.contextLabel.isEmpty {
                        Text("·")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Text(payload.contextLabel)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onSwitch) {
                Text("Switch")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(state.isHovering ? .primary : .secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(state.isHovering ? 0.16 : 0.085))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(state.isHovering ? 0.22 : 0.10), lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            .help("Open Bregda Picker to choose another browser or profile")
        }
        .padding(.leading, 11)
        .padding(.trailing, 8)
    }
}
