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
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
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

    // MARK: - Main Picker Body (Pure Monochrome Spotlight Glass)

    private var pickerContentBody: some View {
        let settled = useStaticPreviewHeader || !motion.isEnabled || controller.arrivalSettled

        return VStack(spacing: 0) {
            urlHeaderBar

            if let sourceBadge = visibleSourceBadge {
                sourceContextStrip(badge: sourceBadge)
            }

            hairlineDivider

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
                motion.isEnabled ? .spring(response: 0.34, dampingFraction: 0.85) : nil,
                value: modeIdentity
            )

            hairlineDivider

            footerBar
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
                                Color.white.opacity(0.26),
                                Color.white.opacity(0.07),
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
            insertion: .opacity.combined(with: .offset(x: offsetX)).combined(with: .scale(scale: 0.975)),
            removal: .opacity.combined(with: .offset(x: offsetX * 0.75)).combined(with: .scale(scale: 0.975))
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

    private var visibleSourceBadge: String? {
        guard !controller.state.isEditingURL,
              case .browsers = controller.state.mode
        else { return nil }
        return controller.sourceContext.displayBadge
    }

    // MARK: - Subtle Monochrome Source Context Strip

    private func sourceContextStrip(badge: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: sourceOriginIcon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            Text(badge)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            if controller.sourceContext.origin == .activeBrowserTab,
               let target = controller.state.activeBrowser
            {
                Text("·")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text("↵ Open in \(target.name)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var sourceOriginIcon: String {
        switch controller.sourceContext.origin {
        case .activeBrowserTab:
            return "macwindow.on.rectangle"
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

    // MARK: - URL Header

    private var urlHeaderBar: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(urlHeaderIconSecure ? Color.green.opacity(0.16) : Color.primary.opacity(0.08))
                    .frame(width: 24, height: 24)
                Image(systemName: urlHeaderIconName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(urlHeaderIconSecure ? Color.green : Color.secondary)
            }

            Group {
                if useStaticPreviewHeader {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        let hostText = formatted?.displayHost.isEmpty == false
                            ? formatted!.displayHost
                            : (controller.state.url?.absoluteString ?? "")
                        Text(hostText)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .layoutPriority(2)

                        if !displayedPath.isEmpty {
                            Text(displayedPath)
                                .font(.system(size: 12, weight: .regular, design: .monospaced))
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
                    .frame(height: 18)
                    .padding(.horizontal, 6)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(controller.state.isEditingURL ? Color.primary.opacity(0.08) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(urlFieldBorderColor, lineWidth: 1)
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if (formatted?.trackingParameterCount ?? 0) > 0 {
                Button {
                    controller.send(.toggleCleanURL)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: controller.state.useCleanedURL ? "sparkles" : "line.3.horizontal.decrease")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("-\(formatted!.trackingParameterCount)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(controller.state.useCleanedURL ? Color.green.opacity(0.20) : Color.primary.opacity(0.07))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                controller.state.useCleanedURL ? Color.green.opacity(0.45) : Color.primary.opacity(0.10),
                                lineWidth: 0.5
                            )
                    )
                    .foregroundStyle(controller.state.useCleanedURL ? Color.green : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Toggle tracking parameter removal (⌘T)")
            }

            if !controller.state.isEditingURL {
                Button {
                    controller.focusURLEditor(selectAll: true)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Edit URL (⌘L)")
            }

            Button {
                controller.send(.copyURL)
            } label: {
                Image(systemName: controller.copiedFlash ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(controller.copiedFlash ? Color.green : Color.secondary)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(controller.copiedFlash ? Color.green.opacity(0.16) : Color.primary.opacity(0.06))
                    )
                    .scaleEffect(controller.copiedFlash ? 1.08 : 1.0)
                    .animation(.spring(response: 0.24, dampingFraction: 0.68), value: controller.copiedFlash)
            }
            .buttonStyle(.plain)
            .help("Copy URL (⌘C)")
            .disabled(controller.state.effectiveURL == nil)
            .opacity(controller.state.effectiveURL == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, visibleSourceBadge == nil ? 12 : 7)
    }

    private var urlFieldBorderColor: Color {
        if controller.state.isURLDraftInvalid {
            return Color.orange.opacity(0.75)
        }
        if controller.state.isEditingURL {
            return Color.accentColor.opacity(0.65)
        }
        return Color.clear
    }

    private var urlHeaderIconSecure: Bool {
        formatted?.isSecure == true
    }

    private var urlHeaderIconName: String {
        guard let url = controller.state.url else {
            return "link"
        }
        if url.isFileURL {
            return "doc.text"
        }
        return formatted?.isSecure == true ? "lock.fill" : "globe"
    }

    // MARK: - Browsers List

    private var browsersList: some View {
        let browsers = controller.state.browsers
        let count = browsers.count
        return Group {
            if count == 0 {
                emptyBrowsersState
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
            } else if count > 7 && !useStaticPreviewHeader {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        browserRowsStack(browsers: browsers)
                    }
                    .frame(height: 370)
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
        VStack(spacing: 3) {
            ForEach(Array(browsers.enumerated()), id: \.element.id) { index, browser in
                BrowserRowView(
                    browser: browser,
                    icon: controller.icon(for: browser),
                    slotNumber: index < 9 ? index + 1 : nil,
                    isSelected: controller.state.selectedBrowserIndex == index,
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
        .padding(.horizontal, 8)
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
        .padding(.vertical, 24)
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
                        .padding(.vertical, 24)
                    } else if filtered.count > 6 && !useStaticPreviewHeader {
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: true) {
                                profileRowsStack(filtered: filtered)
                            }
                            .frame(height: 312)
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
        VStack(spacing: 3) {
            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, profile in
                ProfileRowView(
                    profile: profile,
                    slotNumber: index < 9 ? index + 1 : nil,
                    isSelected: controller.state.selectedProfileIndex == index,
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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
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
        HStack(spacing: 8) {
            Button {
                controller.send(.back)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .semibold))
                    if let browser {
                        Image(nsImage: controller.icon(for: browser))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 16, height: 16)
                        Text(browser.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
            }
            .buttonStyle(.plain)
            .help("Back to browsers (Esc)")

            Text("Profiles")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            if !filterQuery.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(filterQuery)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.18))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 0.5)
                )
            } else {
                Text("Type to filter…")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 5)
    }

    private func permissionRequiredCard(browser: BrowserApp?, expectedURL: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: "folder.badge.gearshape")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Bregda to read \(browser?.name ?? "Chrome") profiles")
                        .font(.system(size: 13, weight: .semibold))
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
                    .foregroundStyle(.secondary)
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
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .opacity(0.85)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor)
                    )
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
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
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            if let message = controller.state.feedbackMessage {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5, height: 5)
                    Text(message)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .transition(.opacity)
            } else {
                footerHints
            }

            Spacer(minLength: 4)

            Button {
                controller.openPreferences()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help("Preferences (⌘,)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var footerHints: some View {
        if controller.state.isEditingURL {
            let maxSlot = max(1, min(9, controller.state.browsers.count))
            let chromeSlot = controller.state.browsers.firstIndex(where: \.supportsProfiles).map { $0 + 1 }
            HStack(spacing: 12) {
                hintPair("↵", "Done")
                hintPair(maxSlot == 1 ? "⌘1" : "⌘1–⌘\(maxSlot)", "Open")
                if let slot = chromeSlot {
                    hintPair("⌘⇧\(slot)", "Profiles")
                }
                hintPair("Esc", "Cancel")
            }
        } else {
            switch controller.state.mode {
            case .browsers:
                let maxSlot = max(1, min(9, controller.state.browsers.count))
                let chromeSlot = controller.state.browsers.firstIndex(where: \.supportsProfiles).map { $0 + 1 }
                HStack(spacing: 12) {
                    hintPair(maxSlot == 1 ? "⌘1" : "⌘1–⌘\(maxSlot)", "Open")
                    if let slot = chromeSlot {
                        hintPair("⌘⇧\(slot)", "Profiles")
                    }
                    hintPair("⌘L", "Edit")
                    hintPair("⌘C", "Copy")
                    hintPair("Esc", "Close")
                }

            case .profiles:
                HStack(spacing: 12) {
                    hintPair("↑↓", "Select")
                    hintPair("↵", "Open")
                    hintPair("⌘D", "Default")
                    hintPair("Esc", "Back")
                }
            }
        }
    }

    private func hintPair(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.085))
            .frame(height: 0.75)
    }
}

// MARK: - Browser Row

private struct BrowserRowView: View {
    let browser: BrowserApp
    let icon: NSImage
    let slotNumber: Int?
    let isSelected: Bool
    let motionEnabled: Bool
    let selectionRailNamespace: Namespace.ID
    let profileSummary: String?
    let onSelect: () -> Void
    let onOpenProfiles: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        ZStack {
            if isSelected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.105))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.20),
                                        Color.white.opacity(0.06),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.6
                            )
                    )
                    .matchedGeometryEffect(id: "browserSelectionPill", in: selectionRailNamespace)
            }

            HStack(spacing: 11) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 30, height: 30)
                    .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(browser.name)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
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

                HStack(spacing: 6) {
                    if browser.supportsProfiles, let slot = slotNumber {
                        Button(action: onOpenProfiles) {
                            HStack(spacing: 4) {
                                Text("⌘⇧\(slot)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                Text("Profiles")
                                    .font(.system(size: 10.5, weight: .medium))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .opacity(0.7)
                            }
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.09),
                                        lineWidth: 0.5
                                    )
                            )
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Choose \(browser.name) profile (⌘⇧\(slot))")
                    }

                    if let slot = slotNumber {
                        KeycapBadge(text: "⌘\(slot)", emphasized: isSelected)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .frame(height: 50)
        .animation(motionEnabled ? .spring(response: 0.26, dampingFraction: 0.84) : nil, value: isSelected)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover(perform: onHover)
    }
}

// MARK: - Profile Row

private struct ProfileRowView: View {
    let profile: BrowserProfile
    let slotNumber: Int?
    let isSelected: Bool
    let motionEnabled: Bool
    let selectionRailNamespace: Namespace.ID
    let onSelect: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        ZStack {
            if isSelected {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.20),
                                        Color.white.opacity(0.06),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.6
                            )
                    )
                    .matchedGeometryEffect(id: "profileSelectionPill", in: selectionRailNamespace)
            }

            HStack(spacing: 11) {
                ProfileAvatarView(profile: profile)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text(profile.displayName)
                            .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if profile.isDefault {
                            Text("Default")
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                                .foregroundStyle(Color.accentColor)
                        } else if profile.isLastUsed {
                            Text("Recent")
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                                .foregroundStyle(.secondary)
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
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    if isSelected {
                        KeycapBadge(text: "↵", emphasized: true)
                    }
                    if let slot = slotNumber {
                        KeycapBadge(text: "\(slot)", emphasized: false)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .frame(height: 47)
        .animation(motionEnabled ? .spring(response: 0.26, dampingFraction: 0.84) : nil, value: isSelected)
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
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(tintColor.gradient.opacity(0.88))
                    .frame(width: 28, height: 28)
                Text(monogram.isEmpty ? "P" : monogram)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .overlay(
            Circle()
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
        )
    }
}

// MARK: - Tactile Keycap

private struct KeycapBadge: View {
    let text: String
    let emphasized: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(emphasized ? Color.primary : Color.secondary)
            .frame(minWidth: 22, minHeight: 22)
            .padding(.horizontal, text.count > 1 ? 4 : 0)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(emphasized ? Color.primary.opacity(0.14) : Color.primary.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        emphasized ? Color.primary.opacity(0.25) : Color.primary.opacity(0.11),
                        lineWidth: 0.6
                    )
            )
    }
}
