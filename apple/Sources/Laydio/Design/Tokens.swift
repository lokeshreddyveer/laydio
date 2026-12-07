import SwiftUI

/// Laydio's type, Obsidian Editorial: SF Pro for the interface, set tight and restrained; New York (Apple's serif) only for the featured display line
/// over artwork. On the Mac the sizes are fixed and compact for a dense desktop; on iPhone and iPad every role is a Dynamic Type text style, so it
/// follows the person's text size.
enum Typography {
    #if os(macOS)
    // Forge: heavy, condensed headlines; firm semibold for the working text.
    static let display = Font.system(size: 46, weight: .heavy).width(.condensed)
    static let pageTitle = Font.system(size: 30, weight: .heavy).width(.condensed)
    static let title = Font.system(size: 19, weight: .bold)
    static let heading = Font.system(size: 15, weight: .bold)
    static let nav = Font.system(size: 13, weight: .medium)
    static let body = Font.system(size: 13)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let row = Font.system(size: 12)
    static let rowMedium = Font.system(size: 12, weight: .medium)
    static let caption = Font.system(size: 11)
    static let captionMedium = Font.system(size: 11, weight: .medium)
    static let micro = Font.system(size: 10, weight: .semibold)
    static let eyebrow = Font.system(size: 10, weight: .heavy)
    static let mono = Font.system(size: 11, design: .monospaced)
    static let timestamp = Font.system(size: 11, weight: .medium).monospacedDigit()
    #else
    // iPhone and iPad: the person's typeface (Settings > Appearance) sets the headlines; every size is a Dynamic Type text style.
    static var display: Font { TypefaceStore.face.headline(.largeTitle, weight: .heavy) }
    static var pageTitle: Font { TypefaceStore.face.headline(.largeTitle, weight: .heavy) }
    static var title: Font { TypefaceStore.face.headline(.title3, weight: .bold) }
    static var heading: Font { TypefaceStore.face.headline(.headline, weight: .bold) }
    static var nav: Font { .system(.subheadline, design: TypefaceStore.face.bodyDesign, weight: .medium) }
    static var body: Font { .system(.body, design: TypefaceStore.face.bodyDesign) }
    static var bodyMedium: Font { .system(.body, design: TypefaceStore.face.bodyDesign, weight: .medium) }
    static var row: Font { .system(.subheadline, design: TypefaceStore.face.bodyDesign) }
    static var rowMedium: Font { .system(.subheadline, design: TypefaceStore.face.bodyDesign, weight: .medium) }
    static var caption: Font { .system(.footnote, design: TypefaceStore.face.bodyDesign) }
    static var captionMedium: Font { .system(.footnote, design: TypefaceStore.face.bodyDesign, weight: .medium) }
    static let micro = Font.system(.caption2, weight: .semibold)
    static let eyebrow = Font.system(.caption2, weight: .heavy)
    static let mono = Font.system(.footnote, design: .monospaced)
    static let timestamp = Font.system(.caption, weight: .medium).monospacedDigit()
    #endif
    /// The wordmark: lowercase, heavy and condensed.
    static let wordmark = Font.system(size: 22, weight: .black).width(.condensed)
}

enum LayoutTokens {
    static let headerHeight: CGFloat = 52
    static let sidebarWidth: CGFloat = 212
    static let sidebarCollapsedWidth: CGFloat = 64
    static let playerBarHeight: CGFloat = 72
    static let gutter: CGFloat = 12
    static let radiusSmall: CGFloat = 5
    static let radius: CGFloat = 8
    static let radiusPanel: CGFloat = 10
    static let radiusLarge: CGFloat = 14
}

/// Cinematic motion: quick on interaction, long and soft on scene changes, never bouncy on chrome.
enum AnimationTokens {
    // Micro-interactions 100-180 ms, components 200-300 ms, artwork and player 300-450 ms. Springs never overshoot visibly.
    static let quick = Animation.easeOut(duration: 0.14)
    static let standard = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.25)
    static let layout = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32)
    static let hover = Animation.smooth(duration: 0.16)
    static let press = Animation.snappy(duration: 0.12)
    static let page = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)
    static let spring = Animation.spring(response: 0.36, dampingFraction: 0.9)
    /// Artwork and player transitions: long, decelerating.
    static let scene = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.42)
}

enum Spacing {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, sm: CGFloat = 8, md: CGFloat = 12, lg: CGFloat = 16
    static let xl: CGFloat = 20, xxl: CGFloat = 24, section: CGFloat = 28, page: CGFloat = 28
    static let huge: CGFloat = 40, giant: CGFloat = 56
}

/// The keys of Laydio's own app-level preferences.
enum DefaultsKey {
    static let reduceMotion = "laydio.reduceMotion"
}

extension Font {
    /// A size from the Mac's compact scale, for a view shared with iPhone and iPad. On the Mac exactly `.system(size:)`; on iPhone and iPad the Dynamic Type
    /// text style whose default size is nearest, so it looks the same at the default text size and follows the person's text size from there.
    static func laydio(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        #if os(macOS)
        return .system(size: size, weight: weight, design: design)
        #else
        return .system(textStyle(nearest: size), design: design, weight: weight)
        #endif
    }

    /// The text style whose default (Large) size is nearest: caption2 11, caption 12, footnote 13, subheadline 15, callout 16, body 17, title3 20, title2 22.
    static func textStyle(nearest size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14: .footnote
        case ..<15.5: .subheadline
        case ..<16.5: .callout
        case ..<18.5: .body
        case ..<21: .title3
        default: .title2
        }
    }
}
