import AppKit
import BregdaCore
import SwiftUI

public struct WarpHUDPayload {
    public let url: URL
    public let browser: BrowserApp
    public let browserIcon: NSImage
    public let profile: BrowserProfile?
    public let profileDirectoryFallback: String?
    public let subtitle: String
    public let accentColor: Color
    public let isPreview: Bool

    public init(
        url: URL,
        browser: BrowserApp,
        browserIcon: NSImage,
        profile: BrowserProfile? = nil,
        profileDirectoryFallback: String? = nil,
        subtitle: String,
        accentColor: Color,
        isPreview: Bool = false
    ) {
        self.url = url
        self.browser = browser
        self.browserIcon = browserIcon
        self.profile = profile
        self.profileDirectoryFallback = profileDirectoryFallback
        self.subtitle = subtitle
        self.accentColor = accentColor
        self.isPreview = isPreview
    }
}

@MainActor
@Observable
final class WarpHUDState {
    var payload: WarpHUDPayload?
    var appearanceToken: Int = 0
    var markShift: CGFloat = 0.0
    var trackGlow: Double = 0.0
    var beamProgress: CGFloat = 0.0
    var sheenPhase: CGFloat = -0.8
    var iconBloom: CGFloat = 0.84
    var isHovering: Bool = false
    var isExiting: Bool = false
}

/// Floating, non-activating Liquid Glass "Shifted Slip" Warp Pill displayed when Bregda
/// auto-routes a link. Hovering pauses dismissal; clicking "Switch" opens the full picker.
@MainActor
public final class BregdaWarpHUDPanel: NSPanel {
    public static let hudWidth: CGFloat = 474
    public static let hudHeight: CGFloat = 76
    public static let cornerRadius: CGFloat = 24

    private let hudState = WarpHUDState()
    private var hostingView: NSHostingView<BregdaWarpHUDView>?
    private var dismissTask: Task<Void, Never>?
    private var motionTask: Task<Void, Never>?
    private var onSwitchHandler: (() -> Void)?
    private var currentProfile: EffectiveMotionProfile = .expressive

    public init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.hudWidth, height: Self.hudHeight),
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
        motionTask?.cancel()

        self.currentProfile = motion
        self.onSwitchHandler = onSwitch
        self.ignoresMouseEvents = false

        hudState.payload = payload
        hudState.isHovering = false
        hudState.isExiting = false
        hudState.appearanceToken &+= 1

        let targetFrame = computeTargetFrame()

        if staticForCapture || !motion.isEnabled {
            hudState.markShift = 1.05
            hudState.trackGlow = 0.85
            hudState.beamProgress = 0.76
            hudState.sheenPhase = 0.52
            hudState.iconBloom = 1.0
            setFrame(targetFrame, display: true)
            alphaValue = 1.0
            orderFrontRegardless()
            if !staticForCapture {
                scheduleAutoDismiss(after: motion.hudHoldDuration)
            }
            return
        }

        hudState.markShift = 0.0
        hudState.trackGlow = 0.12
        hudState.beamProgress = 0.0
        hudState.sheenPhase = -0.75
        hudState.iconBloom = 0.78

        var startFrame = targetFrame
        startFrame.origin.x += motion.hudSlideInX
        setFrame(startFrame, display: true)
        alphaValue = 0.0
        orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = motion.hudEnterDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            animator().setFrame(targetFrame, display: true)
            animator().alphaValue = 1.0
        }

        motionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled else { return }

            withAnimation(.spring(response: 0.56, dampingFraction: 0.74)) {
                self.hudState.markShift = 1.12
                self.hudState.trackGlow = 1.0
                self.hudState.iconBloom = 1.06
            }
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.78)) {
                self.hudState.beamProgress = 1.0
                self.hudState.sheenPhase = 1.45
            }

            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.32)) {
                self.hudState.iconBloom = 1.0
                self.hudState.markShift = 1.0
                self.hudState.trackGlow = 0.65
            }
        }

        scheduleAutoDismiss(after: motion.hudEnterDuration + motion.hudHoldDuration)
    }

    public func dismissImmediately() {
        dismissTask?.cancel()
        motionTask?.cancel()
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
            scheduleAutoDismiss(after: 0.55)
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
        guard motion.isEnabled, motion.hudExitDuration > 0 else {
            orderOut(nil)
            hudState.isExiting = false
            return
        }

        withAnimation(.easeIn(duration: motion.hudExitDuration * 0.85)) {
            hudState.markShift = 1.45
            hudState.trackGlow = 0.0
        }

        var exitFrame = frame
        exitFrame.origin.x += motion.hudSlideOutX

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = motion.hudExitDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
            animator().setFrame(exitFrame, display: true)
            animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.hudState.isExiting else { return }
                self.orderOut(nil)
                self.hudState.isExiting = false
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
        host.frame = NSRect(x: 0, y: 0, width: Self.hudWidth, height: Self.hudHeight)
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

    private func computeTargetFrame() -> NSRect {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let visible = screen?.visibleFrame else {
            return NSRect(x: 200, y: 600, width: Self.hudWidth, height: Self.hudHeight)
        }

        let x = round(visible.midX - Self.hudWidth / 2)
        let topY = visible.maxY - min(112, visible.height * 0.11)
        let y = round(max(visible.minY + 32, topY - Self.hudHeight))
        return NSRect(x: x, y: y, width: Self.hudWidth, height: Self.hudHeight)
    }
}

// MARK: - SwiftUI Content

struct BregdaWarpHUDView: View {
    @Bindable var state: WarpHUDState
    let showFallbackBorder: Bool
    let onHoverChange: (Bool) -> Void
    let onSwitch: () -> Void

    var body: some View {
        Group {
            if let payload = state.payload {
                let formatted = URLDisplayFormatter.format(payload.url)
                let hostText = formatted.displayHost.isEmpty ? payload.url.absoluteString : formatted.displayHost
                let accent = payload.accentColor

                HStack(spacing: 14) {
                    // Left: Animated Bregda Shifted-B Mark + Source / Domain info
                    HStack(spacing: 11) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(accent.opacity(0.14 + 0.10 * state.trackGlow))
                                .frame(width: 36, height: 36)
                            BregdaMarkView(
                                shiftProgress: state.markShift,
                                accentColor: accent,
                                trackGlow: state.trackGlow
                            )
                            .frame(width: 22, height: 22)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(hostText)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text(payload.subtitle)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(minWidth: 118, maxWidth: 175, alignment: .leading)
                    }

                    // Center: Flowing Bregda Slip-Track Beam
                    WarpTrackBeam(accent: accent, progress: state.beamProgress)
                        .frame(width: 72, height: 18)

                    // Right: Target Browser (+ optional Profile badge) & Switch intercept button
                    HStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            Circle()
                                .fill(accent.opacity(0.24 * state.trackGlow))
                                .frame(width: 42, height: 42)
                                .blur(radius: 7)
                                .scaleEffect(state.iconBloom)

                            Image(nsImage: payload.browserIcon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 34, height: 34)
                                .scaleEffect(state.iconBloom)
                                .shadow(color: accent.opacity(0.32), radius: 6, y: 2)

                            if let badgeLabel = profileBadgeInitial(for: payload) {
                                Text(badgeLabel)
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(width: 15, height: 15)
                                    .background(Circle().fill(accent))
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1))
                                    .offset(x: 3, y: 2)
                            }
                        }

                        Button(action: onSwitch) {
                            HStack(spacing: 4) {
                                Text("Switch")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Image(systemName: "arrow.triangle.branch")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(state.isHovering ? accent.opacity(0.24) : Color.primary.opacity(0.08))
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        state.isHovering ? accent.opacity(0.55) : Color.primary.opacity(0.14),
                                        lineWidth: 0.75
                                    )
                            )
                            .foregroundStyle(state.isHovering ? Color.primary : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Open Bregda Picker to choose another browser or profile")
                    }
                }
                .padding(.horizontal, 16)
                .frame(width: BregdaWarpHUDPanel.hudWidth, height: BregdaWarpHUDPanel.hudHeight)
                .background(
                    LinearGradient(
                        colors: [
                            accent.opacity(0.04),
                            accent.opacity(0.11 * state.trackGlow),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .overlay(
                    LiquidGlassSheenOverlay(
                        phase: state.sheenPhase,
                        tint: accent,
                        intensity: 0.28,
                        cornerRadius: BregdaWarpHUDPanel.cornerRadius
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BregdaWarpHUDPanel.cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(showFallbackBorder ? 0.30 : 0.16),
                                    accent.opacity(0.45 * state.trackGlow),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: showFallbackBorder ? 0.9 : 0.75
                        )
                        .allowsHitTesting(false)
                )
                .contentShape(RoundedRectangle(cornerRadius: BregdaWarpHUDPanel.cornerRadius, style: .continuous))
                .onHover(perform: onHoverChange)
                .onTapGesture(perform: onSwitch)
            }
        }
    }

    private func profileBadgeInitial(for payload: WarpHUDPayload) -> String? {
        if let name = payload.profile?.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
           let first = name.first
        {
            return String(first).uppercased()
        }
        if let dir = payload.profileDirectoryFallback?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dir.isEmpty
        {
            return String(dir.prefix(1)).uppercased()
        }
        return nil
    }
}

private struct WarpTrackBeam: View {
    let accent: Color
    let progress: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let clamped = max(0, min(1, progress))

            ZStack(alignment: .leading) {
                // Recessed capsule groove echoing Bregda's sliding track
                Capsule()
                    .fill(Color.primary.opacity(0.09))
                    .frame(height: 6)

                // Luminous progress filament
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                accent.opacity(0.24),
                                accent.opacity(0.92),
                                accent.opacity(0.98),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(12, w * clamped), height: 6)
                    .shadow(color: accent.opacity(0.65), radius: 6, x: 2, y: 0)

                // Gliding dual chevron pulse
                HStack(spacing: -2) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .opacity(0.55)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .heavy))
                }
                .foregroundStyle(Color.white)
                .shadow(color: accent.opacity(0.95), radius: 3)
                .shadow(color: Color.black.opacity(0.28), radius: 1.5)
                .offset(x: max(0, min(w - 14, w * clamped - 12)))
                .opacity(clamped > 0.05 ? 1 : 0)
            }
            .frame(height: h)
        }
    }
}
