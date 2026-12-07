import SwiftUI

/// The face of Laydio's titles on iPhone and iPad, all Apple system designs (nothing is bundled): the default condensed heavy headline, an editorial serif (New York),
/// SF Rounded, or SF Expanded. Body text keeps SF Pro (Rounded takes it too) so reading stays calm; every size is still a Dynamic Type text style.
enum LaydioTypeface: String, CaseIterable, Identifiable, Sendable {
    case laydio, editorial, rounded, expanded
    var id: String { rawValue }
    static let defaultsKey = "laydio.typeface"
    var title: String {
        switch self { case .laydio: "Laydio"; case .editorial: "Editorial"; case .rounded: "Rounded"; case .expanded: "Expanded" }
    }
    var summary: String {
        switch self {
        case .laydio: "Heavy condensed headlines"
        case .editorial: "Serif headlines, like a magazine"
        case .rounded: "Soft rounded letters"
        case .expanded: "Wide, confident headlines"
        }
    }
    init(stored: String?) { self = stored.flatMap(LaydioTypeface.init(rawValue:)) ?? .laydio }

    /// The headline font for a text style.
    func headline(_ style: Font.TextStyle, weight: Font.Weight) -> Font {
        switch self {
        case .laydio: .system(style, weight: weight).width(.condensed)
        case .editorial: .system(style, design: .serif, weight: weight == .heavy ? .bold : weight)
        case .rounded: .system(style, design: .rounded, weight: weight)
        case .expanded: .system(style, weight: weight).width(.expanded)
        }
    }
    /// Working text: SF Pro, or SF Rounded for the rounded face.
    var bodyDesign: Font.Design { self == .rounded ? .rounded : .default }
}

enum TypefaceStore {
    private static let current = Locked(LaydioTypeface.laydio)
    static var face: LaydioTypeface { current.value }
    static func apply(_ f: LaydioTypeface) { current.value = f }
}
