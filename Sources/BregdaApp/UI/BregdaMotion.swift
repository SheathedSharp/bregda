import AppKit
import BregdaCore
import SwiftUI

// MARK: - Effective Motion Profile

public struct EffectiveMotionProfile: Equatable, Sendable {
    public let style: MotionStyle
    public let isEnabled: Bool

    // Arrival
    public let arrivalDropY: CGFloat
    public let arrivalDuration: Double
    public let rowStagger: Double
    public let rowArrivalOffsetX: CGFloat
    public let specularSweepDuration: Double

    // Mode switch (Chamber Split)
    public let chamberShiftX: CGFloat

    // Launch (Shifted Warp)
    public let launchTargetSurgeX: CGFloat
    public let launchOtherRetreatX: CGFloat
    public let launchOtherBlur: CGFloat
    public let launchIconScale: CGFloat
    public let launchPanelGlideX: CGFloat
    public let launchPanelLiftY: CGFloat
    public let launchSurgeHold: Double
    public let launchPanelExitDuration: Double

    // Auto-route Warp HUD
    public let hudSlideInX: CGFloat
    public let hudSlideOutX: CGFloat
    public let hudEnterDuration: Double
    public let hudHoldDuration: Double
    public let hudExitDuration: Double

    public var launchTotalDuration: Double {
        launchSurgeHold + launchPanelExitDuration
    }

    @MainActor
    public static func resolve(_ preferred: MotionStyle) -> EffectiveMotionProfile {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return .off
        }
        switch preferred {
        case .expressive:
            return .expressive
        case .subtle:
            return .subtle
        case .off:
            return .off
        }
    }

    public static let expressive = EffectiveMotionProfile(
        style: .expressive,
        isEnabled: true,
        arrivalDropY: 24,
        arrivalDuration: 0.30,
        rowStagger: 0.042,
        rowArrivalOffsetX: -30,
        specularSweepDuration: 0.62,
        chamberShiftX: 56,
        launchTargetSurgeX: 98,
        launchOtherRetreatX: -28,
        launchOtherBlur: 3.5,
        launchIconScale: 1.18,
        launchPanelGlideX: 60,
        launchPanelLiftY: 7,
        launchSurgeHold: 0.17,
        launchPanelExitDuration: 0.31,
        hudSlideInX: -56,
        hudSlideOutX: 72,
        hudEnterDuration: 0.32,
        hudHoldDuration: 1.30,
        hudExitDuration: 0.34
    )

    public static let subtle = EffectiveMotionProfile(
        style: .subtle,
        isEnabled: true,
        arrivalDropY: 10,
        arrivalDuration: 0.16,
        rowStagger: 0.018,
        rowArrivalOffsetX: -12,
        specularSweepDuration: 0.36,
        chamberShiftX: 22,
        launchTargetSurgeX: 34,
        launchOtherRetreatX: -10,
        launchOtherBlur: 1.2,
        launchIconScale: 1.06,
        launchPanelGlideX: 20,
        launchPanelLiftY: 2,
        launchSurgeHold: 0.08,
        launchPanelExitDuration: 0.14,
        hudSlideInX: -24,
        hudSlideOutX: 28,
        hudEnterDuration: 0.18,
        hudHoldDuration: 0.80,
        hudExitDuration: 0.18
    )

    public static let off = EffectiveMotionProfile(
        style: .off,
        isEnabled: false,
        arrivalDropY: 0,
        arrivalDuration: 0,
        rowStagger: 0,
        rowArrivalOffsetX: 0,
        specularSweepDuration: 0,
        chamberShiftX: 0,
        launchTargetSurgeX: 0,
        launchOtherRetreatX: 0,
        launchOtherBlur: 0,
        launchIconScale: 1.0,
        launchPanelGlideX: 0,
        launchPanelLiftY: 0,
        launchSurgeHold: 0,
        launchPanelExitDuration: 0,
        hudSlideInX: 0,
        hudSlideOutX: 0,
        hudEnterDuration: 0.08,
        hudHoldDuration: 0.70,
        hudExitDuration: 0.08
    )
}

// MARK: - Browser & Profile Signature Tint Palette

@MainActor
public enum BrowserTintPalette {
    private static var cache: [String: Color] = [:]

    private static let curatedHexByBundleID: [String: String] = [
        "com.apple.Safari": "#2E9BFF",
        "com.apple.SafariTechnologyPreview": "#7C5CFF",
        "com.google.Chrome": "#3B82F6",
        "com.google.Chrome.canary": "#F59E0B",
        "com.google.Chrome.beta": "#10B981",
        "company.thebrowser.Browser": "#6366F1",
        "com.brave.Browser": "#FB542B",
        "com.microsoft.edgemac": "#0EA5E9",
        "com.vivaldi.Vivaldi": "#EF4444",
        "org.mozilla.firefox": "#F97316",
        "app.zen-browser.zen": "#EC4899",
        "com.kagi.kagimacOS": "#8B5CF6",
        "com.operasoftware.Opera": "#FF1B2D",
        "org.chromium.Chromium": "#38BDF8",
        "company.thebrowser.dia": "#A855F7",
    ]

    public static func accentColor(
        for browser: BrowserApp,
        icon: NSImage? = nil,
        profile: BrowserProfile? = nil
    ) -> Color {
        if let profileHex = profile?.accentColorHex, let parsed = Color(bregdaHex: profileHex) {
            return parsed
        }
        if let cached = cache[browser.bundleIdentifier] {
            return cached
        }
        if let curatedHex = curatedHexByBundleID[browser.bundleIdentifier],
           let curated = Color(bregdaHex: curatedHex)
        {
            cache[browser.bundleIdentifier] = curated
            return curated
        }
        if let icon, let extracted = extractDominantAccent(from: icon) {
            cache[browser.bundleIdentifier] = extracted
            return extracted
        }
        let fallback = Color.accentColor
        cache[browser.bundleIdentifier] = fallback
        return fallback
    }

    private static func extractDominantAccent(from image: NSImage) -> Color? {
        let size = 16
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: size * 4,
            bitsPerPixel: 32
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .medium
            image.draw(
                in: NSRect(x: 0, y: 0, width: size, height: size),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.bitmapData else { return nil }
        var bestScore: Double = 0
        var bestR: Double = 0
        var bestG: Double = 0
        var bestB: Double = 0

        for y in 0..<size {
            for x in 0..<size {
                let offset = (y * size + x) * 4
                let a = Double(data[offset + 3]) / 255.0
                guard a > 0.55 else { continue }
                let r = Double(data[offset]) / 255.0
                let g = Double(data[offset + 1]) / 255.0
                let b = Double(data[offset + 2]) / 255.0
                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let delta = maxC - minC
                guard maxC > 0.22, delta > 0.16 else { continue }
                let sat = delta / maxC
                let score = sat * (0.4 + 0.6 * maxC) * a
                if score > bestScore {
                    bestScore = score
                    bestR = r
                    bestG = g
                    bestB = b
                }
            }
        }

        guard bestScore > 0.2 else { return nil }
        return Color(red: bestR, green: bestG, blue: bestB)
    }
}

// MARK: - Animated Bregda Shifted-B Brand Mark

public struct HalfCapsuleShape: Shape {
    public var leftRadiusRatio: CGFloat

    public init(leftRadiusRatio: CGFloat = 0.18) {
        self.leftRadiusRatio = leftRadiusRatio
    }

    public func path(in rect: CGRect) -> Path {
        let rRight = rect.height / 2.0
        let leftR = min(rect.height * leftRadiusRatio, rRight)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + leftR, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - rRight, y: rect.minY))
        p.addArc(
            center: CGPoint(x: rect.maxX - rRight, y: rect.midY),
            radius: rRight,
            startAngle: .degrees(-90),
            endAngle: .degrees(90),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX + leftR, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.minX + leftR, y: rect.maxY - leftR),
            radius: leftR,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + leftR))
        p.addArc(
            center: CGPoint(x: rect.minX + leftR, y: rect.minY + leftR),
            radius: leftR,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}

/// Living vector version of Bregda's shifted-B mark.
/// `shiftProgress`: 0 = stacked at spine, 1 = canonical shifted state, >1 = energized warp surge.
public struct BregdaMarkView: View, Animatable {
    public var shiftProgress: CGFloat
    public var accentColor: Color
    public var trackGlow: Double

    public nonisolated var animatableData: AnimatablePair<CGFloat, Double> {
        get { AnimatablePair(shiftProgress, trackGlow) }
        set {
            shiftProgress = newValue.first
            trackGlow = newValue.second
        }
    }

    public init(
        shiftProgress: CGFloat = 1.0,
        accentColor: Color = .accentColor,
        trackGlow: Double = 0.0
    ) {
        self.shiftProgress = shiftProgress
        self.accentColor = accentColor
        self.trackGlow = trackGlow
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let chamberH = h * 0.42
            let gap = h * 0.14
            let chamberW = w * 0.66
            let maxShift = w * 0.24
            let currentShift = maxShift * shiftProgress
            let baseX = (w - (chamberW + maxShift)) * 0.42
            let topY = (h - (chamberH * 2 + gap)) * 0.5
            let botY = topY + chamberH + gap

            ZStack(alignment: .topLeading) {
                // Exposed sliding track behind the lower chamber
                HalfCapsuleShape()
                    .fill(
                        LinearGradient(
                            colors: [
                                accentColor.opacity(0.28 + 0.52 * trackGlow),
                                Color.primary.opacity(0.18 + 0.18 * trackGlow),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: chamberW * 0.78 + max(0, currentShift * 0.45), height: chamberH)
                    .offset(x: baseX, y: botY)
                    .shadow(color: accentColor.opacity(0.45 * trackGlow), radius: 5 * trackGlow)

                // Upper anchored chamber (Slot 1 spine)
                HalfCapsuleShape()
                    .fill(Color.primary.opacity(0.92))
                    .frame(width: chamberW, height: chamberH)
                    .offset(x: baseX, y: topY)

                // Lower shifted chamber (bregða: flash & shift form)
                HalfCapsuleShape()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.primary,
                                Color.primary.opacity(0.88),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        HalfCapsuleShape()
                            .stroke(accentColor.opacity(0.42 * trackGlow), lineWidth: 0.8)
                    )
                    .frame(width: chamberW, height: chamberH)
                    .offset(x: baseX + currentShift, y: botY)
                    .shadow(color: Color.black.opacity(0.24), radius: 2.5, x: -1.5, y: 0)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Diagonal Liquid Glass Specular Sheen

public struct LiquidGlassSheenOverlay: View {
    let phase: CGFloat
    let tint: Color
    let intensity: Double
    let cornerRadius: CGFloat

    public init(
        phase: CGFloat,
        tint: Color = .white,
        intensity: Double = 0.24,
        cornerRadius: CGFloat = 22
    ) {
        self.phase = phase
        self.tint = tint
        self.intensity = intensity
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let beamWidth = max(120, width * 0.46)

            Rectangle()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: tint.opacity(intensity * 0.45), location: 0.28),
                            .init(color: Color.white.opacity(intensity), location: 0.52),
                            .init(color: tint.opacity(intensity * 0.55), location: 0.72),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: beamWidth, height: max(height * 2.4, 420))
                .rotationEffect(.degrees(26))
                .offset(x: phase * (width + beamWidth * 1.4) - beamWidth * 0.7, y: -height * 0.5)
                .blendMode(.plusLighter)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .allowsHitTesting(false)
    }
}

// MARK: - Animated Shifted Slip Launch Track

public struct ShiftedSlipTrackView: View {
    let accent: Color
    let progress: CGFloat
    let cornerRadius: CGFloat

    public init(accent: Color, progress: CGFloat, cornerRadius: CGFloat = 12) {
        self.accent = accent
        self.progress = progress
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        GeometryReader { geo in
            let clamped = max(0, min(1, progress))
            let fullWidth = geo.size.width
            let beamHead = min(1.0, 0.24 + 0.86 * clamped)
            let beamTail = max(0.0, beamHead - 0.58)

            ZStack(alignment: .leading) {
                // Full-width recessed luminous slip channel (no hard mid-row box edge)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: accent.opacity(0.04 * clamped), location: 0.0),
                                .init(color: accent.opacity(0.18 * clamped), location: max(0.05, beamTail)),
                                .init(color: accent.opacity(0.36 * clamped), location: min(0.95, beamHead)),
                                .init(color: accent.opacity(0.12 * clamped), location: 1.0),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    stops: [
                                        .init(color: accent.opacity(0.14 * clamped), location: 0.0),
                                        .init(color: Color.white.opacity(0.46 * clamped), location: min(0.95, beamHead)),
                                        .init(color: accent.opacity(0.20 * clamped), location: 1.0),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                lineWidth: 1.0
                            )
                    )

                // Architectural top & bottom luminous guide rails (clear of text!)
                VStack {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.clear, accent.opacity(0.70 * clamped), Color.white.opacity(0.85 * clamped), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fullWidth * 0.62, height: 1.5)
                        .offset(x: fullWidth * (clamped * 0.42 - 0.04))

                    Spacer()

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.clear, accent.opacity(0.65 * clamped), Color.white.opacity(0.80 * clamped), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fullWidth * 0.58, height: 1.5)
                        .offset(x: fullWidth * (clamped * 0.46 - 0.06))
                }
                .padding(.vertical, 1)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .opacity(Double(clamped))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Color Hex Helper

public extension Color {
    init?(bregdaHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
