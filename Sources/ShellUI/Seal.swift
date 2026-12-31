import SwiftUI

// One silhouette for the window and the application icon.
private struct Shield: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(0.43, 0.026))
        path.addQuadCurve(to: point(0.57, 0.026), control: point(0.5, -0.002))
        path.addLine(to: point(0.887, 0.15))
        path.addQuadCurve(to: point(0.965, 0.26), control: point(0.965, 0.17))
        path.addCurve(to: point(0.556, 0.972), control1: point(0.98, 0.61), control2: point(0.89, 0.801))
        path.addQuadCurve(to: point(0.444, 0.972), control: point(0.5, 1.002))
        path.addCurve(to: point(0.035, 0.26), control1: point(0.11, 0.801), control2: point(0.02, 0.61))
        path.addQuadCurve(to: point(0.113, 0.15), control: point(0.035, 0.17))
        path.closeSubpath()
        return path
    }
}

struct Seal: View {
    let color: Color
    let symbol: String
    let length: CGFloat

    var body: some View {
        ZStack {
            Shield()
                .fill(LinearGradient(colors: [color.mixWhite, color, color.mixBlack], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Shield().stroke(.white.opacity(0.34), lineWidth: length * 0.015))
                .shadow(color: color.opacity(0.21), radius: length * 0.16, y: length * 0.09)
            Shield().stroke(.white.opacity(0.32), lineWidth: length * 0.011)
                .scaleEffect(0.87)
            Image(systemName: symbol)
                .font(.system(size: length * 0.398, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .offset(y: -length * 0.02)
        }
        .frame(width: length * 0.92, height: length)
        .accessibilityHidden(true)
    }
}

extension Color {
    static let jade = Color(red: 0.025, green: 0.584, blue: 0.46)
    static let coral = Color(red: 0.848, green: 0.257, blue: 0.18)
    static let iris = Color(red: 0.25, green: 0.38, blue: 0.865)
    var mixWhite: Color { shaded(with: .white, fraction: 0.30) }
    var mixBlack: Color { shaded(with: .black, fraction: 0.18) }
    func shaded(with tone: NSColor, fraction: CGFloat) -> Color {
        Color(nsColor: NSColor(self).usingColorSpace(.sRGB)?.blended(withFraction: fraction, of: tone) ?? NSColor(self))
    }
}

public struct ShellIcon: View {
    public init() {}
    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 190, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.23, blue: 0.29), Color(red: 0.035, green: 0.09, blue: 0.123)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 190, style: .continuous).strokeBorder(.white.opacity(0.17), lineWidth: 6))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.24), radius: 18, y: 16)
            ForEach([646, 734], id: \.self) { size in
                Circle().stroke(Color.mint.opacity(0.19), lineWidth: 4)
                    .frame(width: CGFloat(size), height: CGFloat(size))
            }
            Seal(color: .jade, symbol: "checkmark", length: 549)
        }
        .frame(width: 1024, height: 1024)
    }
}
