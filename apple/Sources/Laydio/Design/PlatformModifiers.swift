import SwiftUI

/// The few Mac-only control styles, written once for every platform.
extension View {
    /// A menu drawn as its label only (no button chrome). On iPhone and iPad the label is the button.
    @ViewBuilder func laydioBorderlessMenu() -> some View {
        #if os(macOS)
        menuStyle(.borderlessButton)
        #else
        menuStyle(.button).buttonStyle(.plain)
        #endif
    }

    /// Escape on a Mac keyboard; the hardware keyboard's Escape on iPad.
    @ViewBuilder func laydioExitCommand(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onExitCommand(perform: action)
        #else
        onKeyPress(.escape) { action(); return .handled }
        #endif
    }

    /// A text button that reads as a link.
    @ViewBuilder func laydioLinkButton() -> some View {
        #if os(macOS)
        buttonStyle(.link)
        #else
        buttonStyle(.plain).foregroundStyle(.tint)
        #endif
    }
}

extension View {
    /// A check box on the Mac; the standard switch elsewhere.
    @ViewBuilder func laydioCheckbox() -> some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        toggleStyle(.switch)
        #endif
    }
}

extension View {
    /// A sheet's or dialog's size: exactly as given on the Mac, where sheets size themselves from their content; on iPhone and iPad the system
    /// sizes the sheet, so the content simply fills it (a fixed Mac width would overflow a phone).
    @ViewBuilder func sheetFrame(width: CGFloat? = nil, height: CGFloat? = nil, minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
                                 minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View {
        #if os(macOS)
        if width != nil || height != nil {
            frame(width: width, height: height, alignment: alignment)
        } else {
            frame(minWidth: minWidth, idealWidth: idealWidth, maxWidth: maxWidth, minHeight: minHeight, idealHeight: idealHeight, maxHeight: maxHeight, alignment: alignment)
        }
        #else
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment == .center ? .top : alignment)
        #endif
    }
}

extension View {
    /// A popover's or dialog's panel: exactly this size on the Mac; on iPhone and iPad (where a popover from a compact width arrives as a sheet) the content fills the
    /// sheet's width from the top, with a half and a full height and the grabber, never a desktop-sized box floating in an empty sheet.
    @ViewBuilder func musicPanelFrame(width: CGFloat, height: CGFloat? = nil) -> some View {
        #if os(macOS)
        frame(width: width, height: height)
        #else
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        #endif
    }

    /// A small popover (a few lines or a few controls): this width everywhere, and a real popover on iPhone too, not a sheet.
    @ViewBuilder func musicSmallPopover(width: CGFloat) -> some View {
        #if os(macOS)
        frame(width: width)
        #else
        frame(width: width).presentationCompactAdaptation(.popover)
        #endif
    }
}

extension View {
    /// iPhone and iPad: a row of chips or pills scrolls sideways in one line (to the page edge, unclipped) instead of wrapping into rows of boxes. The Mac is unchanged.
    @ViewBuilder func laydioPhoneScrollRow() -> some View {
        #if os(iOS)
        ScrollView(.horizontal, showsIndicators: false) { self.padding(.vertical, 2) }.scrollClipDisabled()
        #else
        self
        #endif
    }
}

extension View {
    /// Extra words about a control or a label. The Mac shows them as a tooltip on hover. iPhone and iPad have no hover: a tap on the (non-button) view
    /// shows them in a small popover, and VoiceOver reads them as the hint, so nothing is only reachable with a pointer.
    @ViewBuilder func musicTip(_ text: String) -> some View {
        #if os(macOS)
        help(text)
        #else
        if text.isEmpty { self } else { modifier(MusicTouchTip(text: text)) }
        #endif
    }
}

#if os(iOS)
private struct MusicTouchTip: ViewModifier {
    let text: String
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { shown = true }
            .accessibilityHint(Text(verbatim: text))
            .accessibilityAddTraits(.isButton)
            .popover(isPresented: $shown) {
                Text(verbatim: text).font(.footnote).foregroundStyle(ColorTokens.textPrimary).fixedSize(horizontal: false, vertical: true)
                    .padding(12).musicSmallPopover(width: 260)
            }
    }
}
#endif

extension View {
    /// A field's or control's width: exactly this on the Mac; on iPhone and iPad it takes the row's width (a fixed desktop width is cramped or overflows a phone).
    @ViewBuilder func musicFieldWidth(_ width: CGFloat) -> some View {
        #if os(macOS)
        frame(width: width)
        #else
        frame(maxWidth: .infinity)
        #endif
    }
}
