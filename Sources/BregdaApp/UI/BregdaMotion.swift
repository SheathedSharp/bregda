import AppKit
import BregdaCore
import SwiftUI

// MARK: - Effective Motion Profile

public struct EffectiveMotionProfile: Equatable, Sendable {
    public let style: MotionStyle
    public let isEnabled: Bool

    // Picker arrival
    public let arrivalDropY: CGFloat
    public let arrivalDuration: Double
    public let arrivalBlur: CGFloat
    public let arrivalScale: CGFloat

    // Profiles spatial transition
    public let chamberShiftX: CGFloat

    // Launch Portal Morph (Spotlight -> Sculpted Departure Capsule -> Optical Ascent)
    public let morphCollapseDuration: Double
    public let morphPoiseHold: Double
    public let morphAscentDuration: Double
    public let morphAscentY: CGFloat

    // Auto-route Dynamic Island Pill (Seed -> Unfurl -> Poise -> Fold & Tuck)
    public let hudUnfurlDuration: Double
    public let hudHoldDuration: Double
    public let hudTuckDuration: Double
    public let hudDropY: CGFloat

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
        arrivalDropY: 16,
        arrivalDuration: 0.28,
        arrivalBlur: 5,
        arrivalScale: 0.965,
        chamberShiftX: 38,
        morphCollapseDuration: 0.28,
        morphPoiseHold: 0.28,
        morphAscentDuration: 0.28,
        morphAscentY: 20,
        hudUnfurlDuration: 0.34,
        hudHoldDuration: 1.45,
        hudTuckDuration: 0.30,
        hudDropY: 12
    )

    public static let subtle = EffectiveMotionProfile(
        style: .subtle,
        isEnabled: true,
        arrivalDropY: 8,
        arrivalDuration: 0.16,
        arrivalBlur: 2,
        arrivalScale: 0.985,
        chamberShiftX: 18,
        morphCollapseDuration: 0.16,
        morphPoiseHold: 0.12,
        morphAscentDuration: 0.16,
        morphAscentY: 10,
        hudUnfurlDuration: 0.20,
        hudHoldDuration: 0.90,
        hudTuckDuration: 0.18,
        hudDropY: 6
    )

    public static let off = EffectiveMotionProfile(
        style: .off,
        isEnabled: false,
        arrivalDropY: 0,
        arrivalDuration: 0,
        arrivalBlur: 0,
        arrivalScale: 1.0,
        chamberShiftX: 0,
        morphCollapseDuration: 0,
        morphPoiseHold: 0,
        morphAscentDuration: 0,
        morphAscentY: 0,
        hudUnfurlDuration: 0.08,
        hudHoldDuration: 0.80,
        hudTuckDuration: 0.08,
        hudDropY: 0
    )
}

// MARK: - Monochrome Architectural Bregda Mark (True to AppIcon)

public struct HalfCapsuleShape: Shape {
    public var leftRadiusRatio: CGFloat

    public init(leftRadiusRatio: CGFloat = 0.16) {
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

/// Pure monochrome Swiss-grid shifted-B vector mark matching Bregda's AppIcon 1:1.
/// `shiftProgress`: 0 = stacked chambers at spine, 1 = canonical architectural shift.
public struct BregdaMarkView: View, Animatable {
    public var shiftProgress: CGFloat

    public nonisolated var animatableData: CGFloat {
        get { shiftProgress }
        set { shiftProgress = newValue }
    }

    public init(shiftProgress: CGFloat = 1.0) {
        self.shiftProgress = shiftProgress
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let chamberH = h * 0.42
            let gap = h * 0.12
            let chamberW = w * 0.68
            let maxShift = w * 0.22
            let currentShift = maxShift * max(0, min(1.35, shiftProgress))
            let baseX = (w - (chamberW + maxShift)) * 0.44
            let topY = (h - (chamberH * 2 + gap)) * 0.5
            let botY = topY + chamberH + gap

            ZStack(alignment: .topLeading) {
                // Recessed monochrome track behind lower chamber
                HalfCapsuleShape()
                    .fill(Color.primary.opacity(0.24))
                    .frame(width: chamberW * 0.74, height: chamberH)
                    .offset(x: baseX, y: botY)

                // Upper anchored chamber
                HalfCapsuleShape()
                    .fill(Color.primary.opacity(0.95))
                    .frame(width: chamberW, height: chamberH)
                    .offset(x: baseX, y: topY)

                // Lower shifted chamber
                HalfCapsuleShape()
                    .fill(Color.primary)
                    .frame(width: chamberW, height: chamberH)
                    .offset(x: baseX + currentShift, y: botY)
                    .shadow(color: Color.black.opacity(0.22), radius: 2, x: -1.5, y: 0)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Crisp 1pt Optical Glass Rim Trace

/// Traces a razor-sharp, colorless specular highlight around a pill/capsule perimeter —
/// subtle optical glass refraction with zero neon blur or background color wash.
public struct OpticalGlassRimSweep: View {
    let angleDegrees: Double
    let opacity: Double
    let cornerRadius: CGFloat

    public init(angleDegrees: Double, opacity: Double, cornerRadius: CGFloat) {
        self.angleDegrees = angleDegrees
        self.opacity = opacity
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                AngularGradient(
                    gradient: Gradient(stops: [
                        .init(color: Color.white.opacity(0.0), location: 0.00),
                        .init(color: Color.white.opacity(0.0), location: 0.62),
                        .init(color: Color.white.opacity(0.32 * opacity), location: 0.78),
                        .init(color: Color.white.opacity(0.88 * opacity), location: 0.90),
                        .init(color: Color.white.opacity(0.20 * opacity), location: 0.98),
                        .init(color: Color.white.opacity(0.0), location: 1.00),
                    ]),
                    center: .center,
                    angle: .degrees(angleDegrees)
                ),
                lineWidth: 1.1
            )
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
