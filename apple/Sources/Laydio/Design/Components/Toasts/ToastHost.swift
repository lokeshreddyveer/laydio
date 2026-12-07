import SwiftUI

/// Where messages appear. On iPhone a glass card drops from the top and sits under the status bar (never over the tab bar or the mini player); a swipe up sends it away.
/// On iPad and Mac the cards stack in the top-right corner. A message with a button stays long enough to reach it, and stays while the pointer or VoiceOver is on it.
struct ToastHost: View {
    let center: ToastCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        VStack(alignment: compact ? .center : .trailing, spacing: Spacing.sm) {
            ForEach(center.items) { t in
                ToastCard(toast: t, center: center, compact: compact)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .top : .topTrailing)
        .padding(.horizontal, compact ? 12 : Spacing.lg).padding(.top, compact ? 4 : Spacing.lg)
        .animation(reduceMotion ? nil : AnimationTokens.spring, value: center.items)
        .allowsHitTesting(!center.items.isEmpty)
        #if os(iOS)
        .sensoryFeedback(trigger: center.items.last?.id) { _, _ in
            switch center.items.last?.kind { case .error: .error; case .warning: .warning; case .success: .success; default: .impact(weight: .light) }
        }
        #endif
    }
}

private struct ToastCard: View {
    let toast: Toast
    let center: ToastCenter
    let compact: Bool
    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color {
        switch toast.kind { case .info: ColorTokens.accentDefault; case .success: ColorTokens.success; case .warning: ColorTokens.warning; case .error: ColorTokens.danger }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: toast.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 32, height: 32).background(tint.opacity(0.16), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.text).font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(2)
                if let d = toast.detail { Text(d).font(.system(.footnote)).foregroundStyle(ColorTokens.textSecondary).lineLimit(2) }
            }
            Spacer(minLength: 0)
            if let title = toast.actionTitle {
                Button(title) { center.run(toast.id) }
                    .buttonStyle(.plain).font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.accentDefault)
                    .padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle())
            }
            #if os(macOS)
            Button { center.dismiss(toast.id) } label: { Image(systemName: "xmark").font(.caption) }
                .buttonStyle(.plain).foregroundStyle(ColorTokens.textSecondary).accessibilityLabel("Dismiss message")
            #endif
        }
        .padding(.leading, 12).padding(.trailing, toast.actionTitle == nil ? 14 : 4).padding(.vertical, 10)
        .frame(maxWidth: compact ? .infinity : 400, alignment: .leading)
        .modifier(ToastSurface())
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .offset(y: min(0, drag))
        .gesture(DragGesture(minimumDistance: 8).onChanged { drag = $0.translation.height }.onEnded { v in
            if v.translation.height < -24 || v.predictedEndTranslation.height < -60 { center.dismiss(toast.id) } else { withAnimation(reduceMotion ? nil : AnimationTokens.spring) { drag = 0 } }
        })
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Dismiss message")) { center.dismiss(toast.id) }
        .accessibilityAddTraits(toast.actionTitle == nil ? [] : .isButton)
    }
}

private struct ToastSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape).overlay(shape.strokeBorder(ColorTokens.borderStrong.opacity(0.6)))
        }
    }
}
