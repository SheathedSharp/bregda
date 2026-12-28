import AppKit
import BregdaCore
import SwiftUI

public struct PickerRootView: View {
    @Bindable var controller: PickerController
    var showFallbackBorder: Bool
    var useStaticPreviewHeader: Bool
    var onMeasuredHeightChange: (CGFloat) -> Void

    @Namespace private var browserSelectionRail
    @Namespace private var profileSelectionRail

    /// Concentric inner geometry: outer panel cornerRadius (26) - list inset (10) = row cornerRadius (16).
    private static let listInset: CGFloat = 10
    private static let rowCornerRadius: CGFloat = 16

    public init(
        controller: PickerController,
        showFallbackBorder: Bool = false,
        useStaticPreviewHeader: Bool = false,
        onMeasuredHeightChange: @escaping (CGFloat) -> Void
    ) {
        self.controller = controller
        self.showFallbackBorder = showFallbackBorder
        self.useStaticPreviewHeader = useStaticPreviewHeader
        self.onMeasuredHeightChange = onMeasuredHeightChange
    }

    private var motion: EffectiveMotionProfile {
        controller.effectiveMotionProfile
    }

    private var formatted: FormattedURL? {
        controller.state.formattedURL
    }

    private var displayedPath: String {
        guard let formatted else { return "" }
        return controller.state.useCleanedURL ? formatted.cleanDisplayPath : formatted.displayPath
    }

    public var body: some View {
        Group {
            if let portal = controller.launchPortal {
                departurePortalCapsule(portal: portal)
            } else {
                pickerContentBody
            }
        }
        .onAppear {
            if useStaticPreviewHeader {
                controller.arrivalSettled = true
            } else {
                controller.runArrivalAnimation()
            }
        }
        .onChange(of: controller.presentationSequence) { _, _ in
            if useStaticPreviewHeader {
                controller.arrivalSettled = true
            } else {
                controller.runArrivalAnimation()
            }
        }
    }

    // MARK: - Sculpted Monochrome Launch Departure Capsule

    private func departurePortalCapsule(portal: LaunchPortalState) -> some View {
        HStack(spacing: 14) {
            Image(nsImage: controller.icon(for: portal.browser))
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .shadow(color: Color.black.opacity(0.20), radius: 3, y: 1.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(portal.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !portal.displayHost.isEmpty {
                    Text(portal.displayHost)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            BregdaMarkView(shiftProgress: controller.portalMarkShift)
                .frame(width: 20, height: 20)
                .padding(.trailing, 4)
        }
        .padding(.horizontal, 18)
        .frame(width: SpotlightGlassPanel.portalWidth, height: SpotlightGlassPanel.portalHeight)
        .scaleEffect(controller.portalContentScale)
        .blur(radius: controller.portalContentBlur)
        .opacity(controller.portalContentOpacity)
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
                angleDegrees: controller.portalRimAngle,
                opacity: controller.portalRimOpacity,
                cornerRadius: SpotlightGlassPanel.portalCornerRadius
            )
        }
        .clipShape(Capsule())
    }

    // MARK: - Main Picker Body (Native macOS Tahoe Spotlight Glass)

    private var pickerContentBody: some View {
        let settled = useStaticPreviewHeader || !motion.isEnabled || controller.arrivalSettled

        return VStack(spacing: 0) {
            spotlightURLHeader

            insetHairlineDivider

            Group {
                switch controller.state.mode {
                case .browsers:
                    browsersList
                        .transition(spatialTransition(isProfiles: false))

                case let .profiles(browserID, loadState, filterQuery):
                    profilesSection(
                        browserID: browserID,
                        loadState: loadState,
                        filterQuery: filterQuery
                    )
                    .transition(spatialTransition(isProfiles: true))
                }
            }
            .animation(
                motion.isEnabled ? .spring(response: 0.34, dampingFraction: 0.86) : nil,
                value: modeIdentity
            )

            insetHairlineDivider

            sereneFooterBar
        }
        .frame(width: SpotlightGlassPanel.defaultWidth)
        .fixedSize(horizontal: false, vertical: true)
        .scaleEffect(settled ? 1.0 : motion.arrivalScale)
        .blur(radius: settled ? 0.0 : motion.arrivalBlur)
        .overlay {
            if showFallbackBorder {
                RoundedRectangle(cornerRadius: SpotlightGlassPanel.cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.24),
                                Color.white.opacity(0.07),
                                Color.black.opacity(0.10),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            onMeasuredHeightChange(newHeight)
        }
    }

    private func spatialTransition(isProfiles: Bool) -> AnyTransition {
        guard motion.isEnabled else { return .identity }
        let shift = motion.chamberShiftX
        let offsetX = isProfiles ? shift : -shift
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: offsetX)).combined(with: .scale(scale: 0.98)),
            removal: .opacity.combined(with: .offset(x: offsetX * 0.72)).combined(with: .scale(scale: 0.98))
        )
    }

    private var modeIdentity: String {
        switch controller.state.mode {
        case .browsers:
            return "browsers"
        case let .profiles(browserID, _, _):
            return "profiles:\(browserID)"
        }
    }

    // MARK: - Airy Native Spotlight URL Bar

    private var spotlightURLHeader: some View {
        HStack(spacing: 11) {
            // Bare native SF Symbol — no circular blob behind it
            Image(systemName: urlHeaderIconName)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(urlHeaderIconSecure ? Color.secondary : Color.tertiaryLabelStyle)
                .frame(width: 18, alignment: .center)

            Group {
                if useStaticPreviewHeader {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        let hostText = formatted?.displayHost.isEmpty == false
                            ? formatted!.displayHost
                            : (controller.state.url?.absoluteString ?? "")
                        Text(hostText)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .layoutPriority(2)

                        if !displayedPath.isEmpty {
                            Text(displayedPath)
                                .font(.system(size: 13.5, weight: .regular))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .layoutPriority(1)
                        }
                    }
                } else {
                    EditableURLField(
                        text: controller.state.rawURLText,
                        displayURL: controller.state.effectiveURL,
                        isEditing: controller.state.isEditingURL,
                        focusRequestID: controller.urlFocusRequestID,
                        selectAllOnFocus: controller.urlSelectAllOnFocus,
                        resignFocusRequestID: controller.urlResignFocusRequestID,
                        onTextChange: { controller.send(.updateURLDraft($0)) },
                        onBeginEditing: {
                            if !controller.state.isEditingURL {
                                controller.send(.beginEditingURL)
                            }
                        },
                        onEndEditing: {
                            if controller.state.isEditingURL {
                                controller.send(.commitURLEdit)
                            }
                        }
                    )
                    .frame(height: 20)
                    .padding(.horizontal, controller.state.isEditingURL ? 7 : 0)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(controller.state.isEditingURL ? Color.primary.opacity(0.075) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(urlFieldBorderColor, lineWidth: 0.9)
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Quiet, weightless right-side controls (no heavy square boxes)
            HStack(spacing: 4) {
                if (formatted?.trackingParameterCount ?? 0) > 0 {
                    Button {
                        controller.send(.toggleCleanURL)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: controller.state.useCleanedURL ? "sparkles" : "line.3.horizontal.decrease")
                                .font(.system(size: 10, weight: .medium))
                            Text("-\(formatted!.trackingParameterCount)")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule()
                                .fill(controller.state.useCleanedURL ? Color.green.opacity(0.16) : Color.primary.opacity(0.06))
                        )
                        .foregroundStyle(controller.state.useCleanedURL ? Color.green : Color.secondary)
                    }
                    .buttonStyle(QuietPressButtonStyle())
                    .help("Strip tracking parameters (⌘T)")
                }

                if !controller.state.isEditingURL {
                    Button {
                        controller.focusURLEditor(selectAll: true)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(QuietPressButtonStyle())
                    .help("Edit URL (⌘L)")
                }

                Button {
                    controller.send(.copyURL)
                } label: {
                    Image(systemName: controller.copiedFlash ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12.5, weight: controller.copiedFlash ? .semibold : .regular))
                        .foregroundStyle(controller.copiedFlash ? Color.green : Color.secondary)
                        .frame(width: 26, height: 26)
                        .scaleEffect(controller.copiedFlash ? 1.08 : 1.0)
                        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: controller.copiedFlash)
                }
                .buttonStyle(QuietPressButtonStyle())
                .help("Copy URL (⌘C)")
                .disabled(controller.state.effectiveURL == nil)
                .opacity(controller.state.effectiveURL == nil ? 0.35 : 1)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 54)
    }

    private var urlFieldBorderColor: Color {
        if controller.state.isURLDraftInvalid {
            return Color.orange.opacity(0.75)
        }
        if controller.state.isEditingURL {
            return Color.primary.opacity(0.20)
        }
        return Color.clear
    }

    private var urlHeaderIconSecure: Bool {
        formatted?.isSecure == true
    }

    private var urlHeaderIconName: String {
        guard let url = controller.state.url else {
            return "magnifyingglass"
        }
        if url.isFileURL {
            return "doc"
        }
        return formatted?.isSecure == true ? "lock" : "globe"
    }

    // MARK: - Browsers List

    private var browsersList: some View {
        let browsers = controller.state.browsers
        let count = browsers.count
        return Group {
            if count == 0 {
                emptyBrowsersState
                    .padding(.horizontal, Self.listInset)
                    .padding(.vertical, Self.listInset)
            } else if count > 7 && !useStaticPreviewHeader {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        browserRowsStack(browsers: browsers)
                    }
                    .frame(height: 400)
                    .onChange(of: controller.state.selectedBrowserIndex, initial: true) { _, newIndex in
                        guard newIndex >= 0, newIndex < count else { return }
                        let anchor: UnitPoint? = newIndex == 0 ? .top : (newIndex == count - 1 ? .bottom : nil)
                        proxy.scrollTo(browsers[newIndex].id, anchor: anchor)
                    }
                }
            } else {
                browserRowsStack(browsers: browsers)
            }
        }
    }

    private func browserRowsStack(browsers: [BrowserApp]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(browsers.enumerated()), id: \.element.id) { index, browser in
                BrowserRowView(
                    browser: browser,
                    icon: controller.icon(for: browser),
                    slotNumber: index < 9 ? index + 1 : nil,
                    isSelected: controller.state.selectedBrowserIndex == index,
                    cornerRadius: Self.rowCornerRadius,
                    motionEnabled: motion.isEnabled,
                    selectionRailNamespace: browserSelectionRail,
                    profileSummary: controller.profileSummary(for: browser),
                    onSelect: {
                        controller.send(.clickBrowser(index))
                    },
                    onOpenProfiles: {
                        controller.send(.openBrowserProfiles(slot: index + 1))
                    },
                    onHover: { hovering in
                        if hovering {
                            controller.handleHoverBrowser(index)
                        }
                    }
                )
                .id(browser.id)
            }
        }
        .padding(.horizontal, Self.listInset)
        .padding(.vertical, 8)
    }

    private var emptyBrowsersState: some View {
        VStack(spacing: 8) {
            Image(systemName: "safari")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.secondary)
            Text("No browsers visible")
                .font(.system(size: 13.5, weight: .medium))
            Text("Open Preferences (⌘,) to enable browsers.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }

    // MARK: - Profiles Mode

    @ViewBuilder
    private func profilesSection(
        browserID: String,
        loadState: ProfileLoadState,
        filterQuery: String
    ) -> some View {
        let browser = controller.state.browsers.first(where: { $0.bundleIdentifier == browserID })

        VStack(spacing: 0) {
            profilesBreadcrumb(browser: browser, filterQuery: filterQuery)

            Group {
                switch loadState {
                case .loading:
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading profiles…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)

                case .loaded:
                    let filtered = controller.state.filteredProfiles
                    if filtered.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "person.crop.circle.badge.questionmark")
                                .font(.system(size: 20, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(filterQuery.isEmpty ? "No profiles found" : "No profile matches “\(filterQuery)”")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            if !filterQuery.isEmpty {
                                Text("Press Esc to clear filter")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                    } else if filtered.count > 6 && !useStaticPreviewHeader {
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: true) {
                                profileRowsStack(filtered: filtered)
                            }
                            .frame(height: 320)
                            .onChange(of: controller.state.selectedProfileIndex, initial: true) { _, newIndex in
                                scrollToSelectedProfile(newIndex, filtered: filtered, proxy: proxy)
                            }
                            .onChange(of: filterQuery) { _, _ in
                                scrollToSelectedProfile(controller.state.selectedProfileIndex, filtered: filtered, proxy: proxy)
                            }
                            .onChange(of: browserID) { _, _ in
                                scrollToSelectedProfile(controller.state.selectedProfileIndex, filtered: filtered, proxy: proxy)
                            }
                        }
                    } else {
                        profileRowsStack(filtered: filtered)
                    }

                case let .permissionRequired(expectedURL):
                    permissionRequiredCard(browser: browser, expectedURL: expectedURL)

                case let .notFound(expectedURL):
                    diagnosticCard(
                        icon: "folder.badge.questionmark",
                        title: "Profile data not found",
                        message: "Expected Local State at \(expectedURL.path). Launch \(browser?.name ?? "the browser") once or pick a folder.",
                        actionLabel: "Choose Folder…",
                        action: {
                            if let browser {
                                controller.requestPermission(for: browser, expectedDirectoryURL: expectedURL)
                            }
                        }
                    )

                case let .failed(message):
                    diagnosticCard(
                        icon: "exclamationmark.triangle",
                        title: "Could not read profiles",
                        message: message,
                        actionLabel: "Open Default Instead",
                        action: {
                            if let browser {
                                controller.send(.escape)
                                if let idx = controller.state.browsers.firstIndex(where: { $0.id == browser.id }) {
                                    controller.send(.clickBrowser(idx))
                                }
                            }
                        }
                    )

                case .notSupported:
                    EmptyView()
                }
            }
        }
    }

    private func profileRowsStack(filtered: [BrowserProfile]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, profile in
                ProfileRowView(
                    profile: profile,
                    slotNumber: index < 9 ? index + 1 : nil,
                    isSelected: controller.state.selectedProfileIndex == index,
                    cornerRadius: Self.rowCornerRadius,
                    motionEnabled: motion.isEnabled,
                    selectionRailNamespace: profileSelectionRail,
                    onSelect: {
                        controller.send(.clickProfile(index))
                    },
                    onHover: { hovering in
                        if hovering {
                            controller.handleHoverProfile(index)
                        }
                    }
                )
                .id(profile.id)
            }
        }
        .padding(.horizontal, Self.listInset)
        .padding(.bottom, 8)
        .padding(.top, 2)
    }

    private func scrollToSelectedProfile(
        _ index: Int,
        filtered: [BrowserProfile],
        proxy: ScrollViewProxy
    ) {
        guard index >= 0, index < filtered.count else { return }
        let anchor: UnitPoint? = index == 0 ? .top : (index == filtered.count - 1 ? .bottom : nil)
        proxy.scrollTo(filtered[index].id, anchor: anchor)
    }

    private func profilesBreadcrumb(browser: BrowserApp?, filterQuery: String) -> some View {
        HStack(spacing: 7) {
            Button {
                controller.send(.back)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if let browser {
                        Image(nsImage: controller.icon(for: browser))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 17, height: 17)
                        Text(browser.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                }
                .padding(.vertical, 4)
                .padding(.trailing, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietPressButtonStyle())
            .help("Back to browsers (Esc)")

            Text("Profiles")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.tertiary)

            Spacer(minLength: 8)

            if !filterQuery.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(filterQuery)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Color.primary.opacity(0.09)))
            } else {
                Text("Type to filter")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func permissionRequiredCard(browser: BrowserApp?, expectedURL: URL) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(width: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Bregda to read \(browser?.name ?? "Chrome") profiles")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("macOS protects Chrome’s Local State file. Confirm the pre-selected folder once.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 12) {
                Text("~/Library/Application Support/\(browser?.chromiumDataSubpath ?? "Google/Chrome")")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                Button {
                    if let browser {
                        controller.requestPermission(for: browser, expectedDirectoryURL: expectedURL)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("Grant Access")
                            .font(.system(size: 12, weight: .semibold))
                        Text("↵")
                            .font(.system(size: 11, weight: .medium))
                            .opacity(0.8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
                }
                .buttonStyle(QuietPressButtonStyle())
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .padding(.horizontal, Self.listInset)
        .padding(.bottom, 10)
        .padding(.top, 4)
    }

    private func diagnosticCard(
        icon: String,
        title: String,
        message: String,
        actionLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(actionLabel, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .padding(.horizontal, Self.listInset)
        .padding(.bottom, 10)
    }

    // MARK: - Serene Native Footer Strip

    private var sereneFooterBar: some View {
        HStack(spacing: 8) {
            // Left: live feedback, quiet source whisper, or minimalist Bregda brand mark
            if let message = controller.state.feedbackMessage {
                Text(message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .transition(.opacity)
            } else if let sourceBadge = controller.sourceContext.displayBadge, !controller.state.isEditingURL {
                HStack(spacing: 5) {
                    Image(systemName: sourceOriginIcon)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(sourceBadge)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            } else {
                BregdaMarkView(shiftProgress: 1.0)
                    .frame(width: 13, height: 13)
                    .opacity(0.55)
            }

            Spacer(minLength: 8)

            // Right: restrained, calm contextual action pair (never a 5-item wall)
            footerContextActions

            Button {
                controller.openPreferences()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(QuietPressButtonStyle())
            .help("Preferences (⌘,)")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 36)
    }

    @ViewBuilder
    private var footerContextActions: some View {
        if controller.state.isEditingURL {
            HStack(spacing: 12) {
                quietHint("Done", "↵")
                quietHint("Cancel", "Esc")
            }
        } else {
            switch controller.state.mode {
            case .browsers:
                HStack(spacing: 12) {
                    if let active = controller.state.activeBrowser {
                        quietHint("Open \(active.name)", "↵")
                    } else {
                        quietHint("Open", "↵")
                    }
                    quietHint("Edit", "⌘L")
                }

            case let .profiles(_, loadState, _):
                HStack(spacing: 12) {
                    if case .permissionRequired = loadState {
                        quietHint("Grant Access", "↵")
                    } else if case .loaded = loadState {
                        quietHint("Set Default", "⌘D")
                    }
                    quietHint("Back", "Esc")
                }
            }
        }
    }

    private func quietHint(_ label: String, _ key: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Text(key)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private var sourceOriginIcon: String {
        switch controller.sourceContext.origin {
        case .activeBrowserTab:
            return "macwindow"
        case .clipboard:
            return "doc.on.clipboard"
        case .bregdaScheme:
            return "arrow.triangle.branch"
        case .externalClick:
            return "arrow.up.forward.app"
        case .manual:
            return "link"
        }
    }

    private var insetHairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.075))
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }
}

private extension Color {
    static var tertiaryLabelStyle: Color {
        Color.primary.opacity(0.45)
    }
}

private struct QuietPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Native Spotlight Browser Row

private struct BrowserRowView: View {
    let browser: BrowserApp
    let icon: NSImage
    let slotNumber: Int?
    let isSelected: Bool
    let cornerRadius: CGFloat
    let motionEnabled: Bool
    let selectionRailNamespace: Namespace.ID
    let profileSummary: String?
    let onSelect: () -> Void
    let onOpenProfiles: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        ZStack {
            // Pure borderless velvety Liquid Glass selection pill (zero wireframe outline!)
            if isSelected {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.095))
                    .matchedGeometryEffect(id: "browserSelectionPill", in: selectionRailNamespace)
            }

            HStack(spacing: 12) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .shadow(color: Color.black.opacity(0.16), radius: 2.5, y: 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(browser.name)
                        .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let summary = profileSummary {
                        Text(summary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                // De-boxed native macOS menu-style trailing controls
                HStack(spacing: 10) {
                    if browser.supportsProfiles, let slot = slotNumber {
                        Button(action: onOpenProfiles) {
                            HStack(spacing: 4) {
                                Text("Profiles")
                                    .font(.system(size: 11.5, weight: .medium))
                                if isSelected {
                                    Text("⌘⇧\(slot)")
                                        .font(.system(size: 11, weight: .regular, design: .rounded))
                                        .foregroundStyle(.tertiary)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .opacity(0.65)
                            }
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule()
                                    .fill(Color.primary.opacity(isSelected ? 0.08 : 0.0))
                            )
                        }
                        .buttonStyle(QuietPressButtonStyle())
                        .help("Choose \(browser.name) profile (⌘⇧\(slot))")
                    }

                    if let slot = slotNumber {
                        Text("⌘\(slot)")
                            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? .secondary : .tertiary)
                            .frame(minWidth: 24, alignment: .trailing)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 54)
        .animation(motionEnabled ? .spring(response: 0.25, dampingFraction: 0.86) : nil, value: isSelected)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover(perform: onHover)
    }
}

// MARK: - Native Spotlight Profile Row

private struct ProfileRowView: View {
    let profile: BrowserProfile
    let slotNumber: Int?
    let isSelected: Bool
    let cornerRadius: CGFloat
    let motionEnabled: Bool
    let selectionRailNamespace: Namespace.ID
    let onSelect: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        ZStack {
            if isSelected {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.095))
                    .matchedGeometryEffect(id: "profileSelectionPill", in: selectionRailNamespace)
            }

            HStack(spacing: 12) {
                ProfileAvatarView(profile: profile)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profile.displayName)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if profile.isDefault {
                            Text("Default")
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.primary.opacity(0.085)))
                                .foregroundStyle(.secondary)
                        } else if profile.isLastUsed {
                            Text("Recent")
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    HStack(spacing: 6) {
                        if let email = profile.accountEmail, !email.isEmpty {
                            Text(email)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if profile.directoryName != profile.displayName {
                            Text(profile.directoryName)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    if isSelected {
                        Text("↵")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    if let slot = slotNumber {
                        Text("\(slot)")
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? .secondary : .tertiary)
                            .frame(minWidth: 14, alignment: .trailing)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 50)
        .animation(motionEnabled ? .spring(response: 0.25, dampingFraction: 0.86) : nil, value: isSelected)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover(perform: onHover)
    }
}

// MARK: - Profile Avatar

private struct ProfileAvatarView: View {
    let profile: BrowserProfile

    private var tintColor: Color {
        if let hex = profile.accentColorHex, let color = Color(bregdaHex: hex) {
            return color
        }
        let palette: [Color] = [.blue, .indigo, .teal, .orange, .pink, .mint]
        let hash = abs(profile.directoryName.hashValue)
        return palette[hash % palette.count]
    }

    private var avatarImage: NSImage? {
        guard let url = profile.avatarImageURL,
              FileManager.default.isReadableFile(atPath: url.path)
        else { return nil }
        return NSImage(contentsOf: url)
    }

    private var monogram: String {
        let trimmed = profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(1)).uppercased()
    }

    var body: some View {
        ZStack {
            if let img = avatarImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 30, height: 30)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(tintColor.gradient.opacity(0.88))
                    .frame(width: 30, height: 30)
                Text(monogram.isEmpty ? "P" : monogram)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .overlay(
            Circle()
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5)
        )
    }
}
