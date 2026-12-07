import SwiftUI

/// Editorial primary action: white plate, black text, squared corners.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: LayoutTokens.radiusSmall, style: .continuous)
        configuration.label
            .font(Typography.bodyMedium)
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, Spacing.xl).padding(.vertical, 9)
            .background(ColorTokens.textPrimary.opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.3), in: shape)
            .foregroundStyle(ColorTokens.background)
            .animation(AnimationTokens.press, value: configuration.isPressed)
    }
}

/// Editorial secondary action: a hairline frame, white text.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: LayoutTokens.radiusSmall, style: .continuous)
        configuration.label
            .font(Typography.bodyMedium)
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, Spacing.lg).padding(.vertical, 8)
            .background(Color.white.opacity(configuration.isPressed ? 0.08 : 0), in: shape)
            .overlay(shape.strokeBorder(ColorTokens.borderStrong))
            .foregroundStyle(ColorTokens.textPrimary)
            .animation(AnimationTokens.press, value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let symbol { Image(systemName: symbol) }; Text(title.loc) }
        }.buttonStyle(PrimaryButtonStyle())
    }
}

struct SecondaryButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let symbol { Image(systemName: symbol) }; Text(title.loc) }
        }.buttonStyle(SecondaryButtonStyle())
    }
}

struct IconButton: View {
    let symbol: String
    var help: String = ""
    var active = false
    var size: CGFloat = 32
    let action: () -> Void
    @Environment(\.laydioAccent) private var accent
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(active ? accent : ColorTokens.textPrimary)
                .symbolEffect(.bounce, value: active)          // a toggle (favourite, watch later) pops when it changes
                .frame(width: size, height: size)
                .background(hovering ? Color.white.opacity(0.12) : Color.white.opacity(0.06), in: LaydioIconShape())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help.isEmpty ? symbol : help)
    }
}
