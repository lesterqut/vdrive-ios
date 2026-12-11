import SwiftUI

enum VDriveTheme {
    static let bg = Color(red: 0.02, green: 0.02, blue: 0.03)
    static let bgMid = Color(red: 0.05, green: 0.05, blue: 0.07)
    static let card = Color.white.opacity(0.06)
    static let cardElevated = Color.white.opacity(0.10)
    static let border = Color.white.opacity(0.14)
    static let accent = Color(red: 0.22, green: 0.74, blue: 0.97)
    static let accentWarm = Color(red: 0.98, green: 0.56, blue: 0.24)
    static let success = Color(red: 0.22, green: 0.85, blue: 0.52)
    static let danger = Color(red: 0.96, green: 0.30, blue: 0.36)
    static let textPrimary = Color(white: 0.96)
    static let textDim = Color(white: 0.56)
}

struct GlassCard<Content: View>: View {
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(padding: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.08), Color.white.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            )
    }
}

struct DarkInputModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .foregroundColor(VDriveTheme.textPrimary)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
    }
}

extension View {
    func darkInput() -> some View {
        modifier(DarkInputModifier())
    }
}

enum Formatters {
    static func bytes(_ value: Int64) -> String {
        if value < 1024 { return "\(value) B" }
        let kb = Double(value) / 1024.0
        if kb < 1024 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024.0
        if mb < 1024 { return String(format: "%.1f MB", mb) }
        let gb = mb / 1024.0
        return String(format: "%.2f GB", gb)
    }

    static func speed(_ bytesPerSec: Double) -> String {
        if bytesPerSec <= 0 { return "0 KB/s" }
        let mb = bytesPerSec / (1024.0 * 1024.0)
        if mb >= 1.0 {
            return String(format: "%.1f MB/s", mb)
        }
        return String(format: "%.0f KB/s", bytesPerSec / 1024.0)
    }

    static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%02d:%02d", m, sec)
    }
}
