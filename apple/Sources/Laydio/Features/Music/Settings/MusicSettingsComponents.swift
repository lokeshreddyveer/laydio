import SwiftUI

// The Music settings are built from the pieces below, which follow the measurements in MusicSettingsLayout: a group with its heading above its rows,
// rows with a label column and a control column, and a few one-line row kinds. A row is a short label on the left and its control on the right;
// longer words go in a popover or a group footer. The (i) sits after the label so every control lines up on the trailing edge.

extension MusicTokens {
    /// The one width of every menu, slider and button column on the other Music pages (the settings rows use `settingsRowControlWidth`).
    static let settingsControlWidth: CGFloat = 168
    static let settingsValueWidth: CGFloat = 52
    static let settingsFieldWidth: CGFloat = 220
    static let settingsStatusWidth: CGFloat = 92
    static let settingsPopoverWidth: CGFloat = 300
    /// The gap between groups, for blocks that hold several groups.
    static let settingsGroupSpacing: CGFloat = MusicSpace.xxl
}

/// Puts a hairline between the rows of a group (not above the first or below the last), whatever mix of views the group holds.
struct SettingsRowDividers<Content: View>: View {
    var inset: CGFloat = 0
    @ViewBuilder var content: Content
    var body: some View { _VariadicView.Tree(DividedLayout(inset: inset)) { content } }

    private struct DividedLayout: _VariadicView_UnaryViewRoot {
        let inset: CGFloat
        @ViewBuilder func body(children: _VariadicView.Children) -> some View {
            let last = children.last?.id
            VStack(alignment: .leading, spacing: 0) {
                ForEach(children) { child in
                    child
                    if child.id != last {
                        Rectangle().fill(ColorTokens.line.opacity(0.55)).frame(height: 0.5).padding(.leading, inset).accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

/// The surface every settings group sits on: a faint lift from top to bottom, a bright hairline along the top edge and a soft edge, so a group reads as one object resting on the page.
struct SettingsCardSurface: ViewModifier {
    @Environment(\.laydioAccent) private var accent
    func body(content: Content) -> some View {
        #if os(iOS)
        // iPhone and iPad: one quiet near-black surface, no glow, no shadow and no border, so a page of groups reads as tonal steps on the black page.
        content.background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
        #else
        // The grouped card of System Settings: one flat, slightly lifted surface with a hairline edge. No glow, no shadow.
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        content
            .background(shape.fill(ColorTokens.glassy ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(ColorTokens.card)))
            .overlay(shape.strokeBorder(ColorTokens.line, lineWidth: 0.5))
        #endif
    }
}

extension View { func settingsCardSurface() -> some View { modifier(SettingsCardSurface()) } }

/// A small heading: a short accent bar, then the name in capitals with a little tracking.
struct SettingsHeading: View {
    let title: String
    @Environment(\.laydioAccent) private var accent
    var body: some View {
        #if os(iOS)
        // The grouped-list heading of iOS: small, secondary, no accent bar.
        Text(title.loc).font(.footnote.weight(.semibold)).textCase(.uppercase).foregroundStyle(ColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).padding(.leading, 4)
        #else
        Text(title.loc).font(.system(size: 13, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).padding(.leading, 2)
        #endif
    }
}

/// A named group: the heading above its rows, an optional count line ("5 of 11 on") under it and an optional footer under the rows.
struct MusicSettingsGroup<Content: View>: View {
    let title: String
    var count: String?
    var footer: String?
    @ViewBuilder var content: Content
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: MusicSettingsLayout.headingGap) {
            HStack(alignment: .firstTextBaseline) {
                SettingsHeading(title: title)
                Spacer(minLength: MusicSpace.sm)
                if let count { Text(verbatim: count).musicScaledText(.caption).foregroundStyle(ColorTokens.textSecondary).padding(.horizontal, 8).padding(.vertical, 2).background(ColorTokens.elevated.opacity(0.7), in: LaydioCapsule()) }
            }
            // The rows sit together on one card with a hairline between them.
            SettingsRowDividers { content }
                .padding(.horizontal, MusicSpace.md).padding(.vertical, MusicSpace.xxs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsCardSurface()
                #if os(iOS)
                // One tint for every switch and slider on the card, and list-row buttons instead of boxed desktop buttons.
                .tint(accent)
                .environment(\.musicSettingsRowButtons, true)
                #endif
            if let footer {
                Text(footer.loc).musicScaledText(.caption).foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: MusicTokens.noteMaxWidth, alignment: .leading).padding(.horizontal, MusicSpace.xxs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The switch of every settings row: a rounded track that fills with the accent, and a knob that springs across.
struct SettingsSwitchStyle: ToggleStyle {
    @Environment(\.laydioAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        #if os(iOS)
        // The system switch on iPhone and iPad: its size, its VoiceOver and Full Keyboard Access behaviour, tinted with the accent, and a light tick.
        Toggle(isOn: configuration.$isOn) { configuration.label }
            .toggleStyle(.switch).labelsHidden().tint(accent)
            .sensoryFeedback(.selection, trigger: configuration.isOn)
        #else
        // Drawn here so it never greys out with the window and always matches the theme: the accent when on, the theme's raised ink when off.
        let on = configuration.isOn
        Button { configuration.isOn.toggle() } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? accent : ColorTokens.elevated)
                    .overlay(Capsule().strokeBorder(on ? Color.clear : ColorTokens.lineStrong, lineWidth: 1))
                Circle().fill(Color.white).frame(width: 16, height: 16).shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5).padding(2)
            }
            .frame(width: 36, height: 20)
            .animation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0.15), value: on)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusEffectDisabled()
        .opacity(enabled ? 1 : 0.45)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.labelsHidden() }
        #endif
    }
}

enum MusicSettingsCount {
    /// "5 of 11 on".
    static func text(_ on: Int, of total: Int) -> String { Localized.string("%d of %d on", on, total) }
}

/// A row: the label on the left with at most one short line under it, the control on the right. `info` adds a small (i) after the label that opens the
/// longer explanation. When the label column would be narrower than `MusicSettingsLayout.labelIdealWidth` (a narrow overlay or a large text step) the
/// control moves under the label, still on the trailing edge.
struct MusicSettingsRow<Control: View>: View {
    let title: String
    var atlas: String?
    var detail: String?
    var info: String?
    @ViewBuilder var control: Control

    private var label: some View {
        VStack(alignment: .leading, spacing: MusicSpace.xxs) {
            HStack(spacing: MusicSpace.xxs) {
                Text(title.loc).musicScaledText(.body).foregroundStyle(ColorTokens.textPrimary).fixedSize(horizontal: false, vertical: true).help(Text(title.loc))
                if let info { MusicInfoButton(title: title, text: info) }
            }
            if let detail {
                Text(detail.loc).musicScaledText(.caption).foregroundStyle(ColorTokens.textSecondary)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true).help(Text(detail.loc))
            }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: MusicSettingsLayout.labelGap) {
                label.frame(minWidth: 0, idealWidth: MusicSettingsLayout.labelIdealWidth, maxWidth: .infinity, alignment: .leading)
                control.labelsHidden().layoutPriority(1)
            }
            VStack(alignment: .leading, spacing: MusicSpace.xs) {
                label.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 0) { Spacer(minLength: 0); control.labelsHidden() }
            }
        }
        .padding(.vertical, MusicSpace.xxs)
        .frame(minHeight: MusicSettingsLayout.rowHeight)
        .atlasOptional(atlas)
    }
}

struct MusicToggleRow: View {
    let title: String
    var atlas: String?
    var detail: String?
    var info: String?
    @Binding var isOn: Bool

    var body: some View {
        MusicSettingsRow(title: title, atlas: atlas, detail: detail, info: info) {
            Toggle(title.loc, isOn: $isOn).toggleStyle(SettingsSwitchStyle()).padding(.leading, MusicSettingsLayout.toggleGap)
        }
    }
}

struct MusicPickerRow<Value: Hashable>: View {
    let title: String
    var atlas: String?
    var detail: String?
    var info: String?
    @Binding var selection: Value
    let options: [(value: Value, label: String)]

    private var current: String { options.first { $0.value == selection }?.label ?? "" }

    var body: some View {
        MusicSettingsRow(title: title, atlas: atlas, detail: detail, info: info) {
            #if os(macOS)
            // A themed pop-up (the system one is a grey control that ignores the theme).
            Menu {
                Picker(title.loc, selection: $selection) { ForEach(options, id: \.value) { Text($0.label.loc).tag($0.value) } }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(current.loc).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(ColorTokens.textSecondary)
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(ColorTokens.elevated))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(ColorTokens.lineStrong, lineWidth: 0.5))
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(width: MusicSettingsLayout.controlWidth, alignment: .trailing).accessibilityLabel(title.loc).accessibilityValue(current.loc)
            #else
            Picker(title.loc, selection: $selection) { ForEach(options, id: \.value) { Text($0.label.loc).tag($0.value) } }
                .pickerStyle(.menu).frame(width: MusicSettingsLayout.controlWidth, alignment: .trailing).help(Text(current.loc))
            #endif
        }
    }
}

struct MusicSliderRow: View {
    let title: String
    var atlas: String?
    var detail: String?
    var info: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let valueText: String

    var body: some View {
        #if os(iOS)
        // A phone has no control column: the name and value on one line, the slider the full width of the card under them.
        VStack(alignment: .leading, spacing: MusicSpace.xs) {
            HStack(alignment: .firstTextBaseline, spacing: MusicSpace.xxs) {
                Text(title.loc).musicScaledText(.body).foregroundStyle(ColorTokens.textPrimary)
                if let info { MusicInfoButton(title: title, text: info) }
                Spacer(minLength: MusicSpace.sm)
                Text(verbatim: valueText).musicScaledText(.caption).monospacedDigit().foregroundStyle(ColorTokens.textSecondary).lineLimit(1).fixedSize()
            }
            if let detail { Text(detail.loc).musicScaledText(.caption).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true) }
            Slider(value: $value, in: range, step: step) { Text(title.loc) }
                .accessibilityValue(Text(verbatim: valueText))
        }
        .padding(.vertical, MusicSpace.xs)
        .atlasOptional(atlas)
        #else
        MusicSettingsRow(title: title, atlas: atlas, detail: detail, info: info) {
            HStack(spacing: MusicSpace.xs) {
                Slider(value: $value, in: range, step: step).frame(width: MusicSettingsLayout.controlWidth - MusicSettingsLayout.valueWidth - MusicSpace.xs)
                Text(verbatim: valueText).musicScaledText(.caption).monospacedDigit().foregroundStyle(ColorTokens.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(width: MusicSettingsLayout.valueWidth, alignment: .trailing).help(Text(verbatim: valueText))
            }
            .frame(width: MusicSettingsLayout.controlWidth, alignment: .trailing)
        }
        #endif
    }
}

/// A row whose control is one button: the Music secondary button everywhere.
struct MusicButtonRow: View {
    let title: String
    var atlas: String?
    var detail: String?
    var info: String?
    let button: String
    var role: ButtonRole?
    var disabled = false
    let action: () -> Void

    var body: some View {
        MusicSettingsRow(title: title, atlas: atlas, detail: detail, info: info) {
            Button(button.loc, role: role, action: action).musicButton(role == .destructive ? .destructive : .secondary).disabled(disabled)
        }
    }
}

/// A row with a text field (or a secret field) in the control column.
struct MusicFieldRow: View {
    let title: String
    var atlas: String?
    var detail: String?
    var info: String?
    var prompt: String = ""
    var secret = false
    @Binding var text: String

    var body: some View {
        MusicSettingsRow(title: title, atlas: atlas, detail: detail, info: info) {
            Group {
                if secret { SecureField(title.loc, text: $text, prompt: Text(prompt.loc)) } else { TextField(title.loc, text: $text, prompt: Text(prompt.loc)) }
            }
            #if os(iOS)
            // The Settings-app field: no box, the value on the trailing edge.
            .textFieldStyle(.plain).multilineTextAlignment(.trailing).foregroundStyle(ColorTokens.textSecondary)
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .frame(maxWidth: MusicSettingsLayout.controlWidth, minHeight: MusicHitTarget.minimum)
            #else
            .textFieldStyle(.roundedBorder).frame(width: MusicSettingsLayout.controlWidth).help(text.isEmpty ? Text(title.loc) : Text(verbatim: text))
            #endif
        }
    }
}

/// A read-only line: the label on the left, the value on the trailing edge (two lines at most, cut in the middle, the full value in the tooltip).
struct MusicValueRow: View {
    let title: String
    let value: String
    var tone: SettingsValueRow.Tone = .normal
    var divider = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: MusicSettingsLayout.labelGap) {
            Text(title.loc).musicScaledText(.body).foregroundStyle(ColorTokens.textPrimary).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).musicScaledText(.body).monospacedDigit().foregroundStyle(MusicNoteTone.color(tone)).multilineTextAlignment(.trailing)
                .lineLimit(2).truncationMode(.middle).textSelection(.enabled).help(Text(verbatim: value))
        }
        .padding(.vertical, MusicSpace.xxs)
        .frame(minHeight: MusicSettingsLayout.compactRowHeight)
    }
}

/// A row of actions at the bottom of a group: Music buttons in one line when they fit, one above the other when they do not.
struct MusicSettingsActions<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if os(iOS)
        // iPhone and iPad: one action per list row, with a hairline between them.
        SettingsRowDividers { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(.music())
        #else
        ViewThatFits(in: .horizontal) {
            HStack(spacing: MusicSpace.xs) { content; Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: MusicSpace.xs) { content }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.music())
        .focusEffectDisabled()
        #endif
    }
}

/// Settings most people never change, folded under one line. The header is a button with a chevron and a spoken state, so it works from the keyboard.
struct MusicSettingsDisclosure<Content: View>: View {
    let title: String
    var footer: String?
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: MusicSettingsLayout.rowSpacing) {
            Button {
                if BrandMotion.reduced(systemReduceMotion) { open.toggle() } else { withAnimation(MusicTokens.standard) { open.toggle() } }
            } label: {
                HStack(spacing: MusicSpace.xs) {
                    Image(systemName: "chevron.right").font(MusicTokens.iconSmall).foregroundStyle(ColorTokens.textSecondary)
                        .rotationEffect(.degrees(open ? 90 : 0)).frame(width: MusicSpace.md).accessibilityHidden(true)
                    Text(title.loc).musicScaledText(.card).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: MusicSettingsLayout.compactRowHeight, alignment: .leading)
            }
            .buttonStyle(MusicDisclosureStyle())
            .accessibilityLabel(Text(title.loc)).accessibilityValue((open ? Text("Expanded") : Text("Collapsed")))
            .atlas("control.music.settingsDisclosure")
            if open {
                VStack(alignment: .leading, spacing: MusicSettingsLayout.rowSpacing) { content }
                    .padding(.leading, MusicSpace.md)
                if let footer {
                    Text(footer.loc).musicScaledText(.caption).foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: MusicTokens.noteMaxWidth, alignment: .leading)
                }
            }
        }
    }
}

/// A plain secondary line inside a group, for an empty list or a short result.
struct MusicNote: View {
    let text: String
    var tone: SettingsValueRow.Tone = .normal
    var body: some View {
        Text(text.loc).musicScaledText(.caption).foregroundStyle(MusicNoteTone.color(tone)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: MusicTokens.noteMaxWidth, alignment: .leading)
            #if os(iOS)
            .padding(.vertical, MusicSpace.xs)
            #endif
    }
}

// MARK: popovers

/// What a details popover shows: an optional title and the longer words, in the small secondary type.
struct MusicDetailsPopover<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: MusicSpace.sm) {
            if let title { Text(title.loc).font(Typography.bodyMedium) }
            content.font(Typography.caption).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(MusicSpace.md).frame(width: MusicTokens.settingsPopoverWidth, alignment: .leading)
        #if os(iOS)
        // Without this an iPhone turns the popover into a full sheet with this small box floating in it.
        .presentationCompactAdaptation(.popover)
        #endif
    }
}

/// The small (i) after a row's label. It opens the longer explanation; nothing is shown under the row.
struct MusicInfoButton: View {
    var title: String?
    let text: String
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle").foregroundStyle(ColorTokens.textTertiary)
                .frame(width: MusicHitTarget.minimum, height: MusicHitTarget.minimum).contentShape(Rectangle())
                #if os(iOS)
                .padding(-11)   // the 44 pt touch area stays, but it no longer makes every row with an (i) taller than the rest
                #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("More information")).accessibilityHint(Text(text.loc))
        .help(Text("More information"))
        .popover(isPresented: $shown, arrowEdge: .bottom) { MusicDetailsPopover(title: title) { Text(text.loc) } }.atlas("control.music.settingsMoreInformation")
    }
}

// MARK: source rows

/// The one-word state of a source in a table.
enum MusicSourceStatus: Equatable, Sendable {
    case on, off, needsSignIn, unreachable, attention
    /// A short fact in the status column that is not a state, such as "12 tracks".
    case note(String)

    var title: String {
        switch self {
        case .on: "On"; case .off: "Off"; case .needsSignIn: "Needs sign-in"; case .unreachable: "Unreachable"; case .attention: "Check settings"
        case .note(let text): text
        }
    }
    var tone: SettingsValueRow.Tone {
        switch self { case .on, .off, .note: .normal; case .needsSignIn, .unreachable: .warning; case .attention: .bad }
    }
}

/// How a row takes part in an order table: it carries its own id, accepts another row dropped on it, and can step one place for keyboard use.
struct MusicReorder {
    let id: String
    let drop: (_ dragged: String) -> Void
    let step: (_ delta: Int) -> Void
}

/// One line of a compact table: name, one-word status, switch. What is sent, who runs it and the rest sit in the Details popover.
/// Only an order table shows the grip, and only it can be dragged.
struct MusicSourceRow<Detail: View>: View {
    let name: String
    var version: String?
    /// Small neutral labels under the name: the kind (Built-in, Plugin) and what the source does.
    var tags: [String] = []
    let status: MusicSourceStatus
    var isOn: Binding<Bool>?
    var reorder: MusicReorder?
    var first = false
    var hasDetail = true
    @ViewBuilder var detail: Detail
    @State private var shown = false
    #if os(iOS)
    @Environment(\.laydioAccent) private var accent
    #endif

    var body: some View {
        #if os(iOS)
        touchBody
        #else
        deskBody
        #endif
    }

    #if os(iOS)
    /// A state worth a word on the row. On and Off are already said by the switch.
    private var spokenStatus: MusicSourceStatus? {
        switch status { case .on, .off: isOn == nil ? status : nil; default: status }
    }

    /// iPhone and iPad: the grouped-list row of iOS Settings. Name on top, one quiet line under it (what the source is, and a state the switch
    /// cannot say), an (i) that opens the details as a sheet, and the switch. No version, no chips, no word buttons.
    private var touchBody: some View {
        VStack(spacing: 0) {
            if !first { Rectangle().fill(ColorTokens.line.opacity(0.55)).frame(height: 0.5).accessibilityHidden(true) }
            HStack(spacing: 12) {
                if reorder != nil {
                    Image(systemName: "line.3.horizontal").foregroundStyle(ColorTokens.textTertiary).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).musicScaledText(.body).foregroundStyle(ColorTokens.textPrimary).lineLimit(1)
                    let kinds = tags.map { Localized.string($0) }.joined(separator: " · ")
                    if spokenStatus != nil || !kinds.isEmpty {
                        HStack(spacing: 6) {
                            if let s = spokenStatus {
                                Text(s.title.loc).foregroundStyle(MusicNoteTone.color(s.tone)).fixedSize()
                                if !kinds.isEmpty { Text(verbatim: "·").foregroundStyle(ColorTokens.textTertiary).accessibilityHidden(true) }
                            }
                            if !kinds.isEmpty { Text(verbatim: kinds).foregroundStyle(ColorTokens.textSecondary) }
                        }
                        .musicScaledText(.caption).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .onTapGesture { if hasDetail { shown = true } }
                if hasDetail {
                    Button { shown = true } label: {
                        Image(systemName: "info.circle").font(.title3).foregroundStyle(accent)
                            .frame(width: MusicHitTarget.minimum, height: MusicHitTarget.minimum).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: Localized.string("Details for %@", name)))
                }
                if let isOn { Toggle(name, isOn: isOn).toggleStyle(.switch).labelsHidden().tint(accent) }
            }
            .padding(.vertical, 6).frame(minHeight: 52)
            .accessibilityElement(children: .contain)
            .modifier(MusicReorderModifier(name: name, reorder: reorder))
        }
        .sheet(isPresented: $shown) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let version { Text(verbatim: Localized.string("Version %@", version)).font(.footnote).foregroundStyle(ColorTokens.textTertiary) }
                        detail.font(.subheadline).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }
                .navigationTitle(Text(verbatim: name)).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { shown = false } } }
            }
            .tint(accent)
            .presentationDetents([.medium, .large])
        }
    }
    #endif

    private var deskBody: some View {
        VStack(spacing: 0) {
            if !first { Divider().overlay(ColorTokens.line) }
            HStack(spacing: Spacing.sm) {
                if reorder != nil {
                    Image(systemName: "line.3.horizontal").foregroundStyle(ColorTokens.textTertiary).frame(width: Spacing.lg).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    HStack(spacing: Spacing.xs) {
                        Text(verbatim: name).lineLimit(1).help(Text(verbatim: name))
                        if let version { Text(verbatim: version).font(Typography.caption).foregroundStyle(ColorTokens.textTertiary) }
                    }
                    if !tags.isEmpty {
                        HStack(spacing: Spacing.xs) {
                            ForEach(tags, id: \.self) { tag in
                                Text(tag.loc).font(Typography.micro).foregroundStyle(ColorTokens.textSecondary)
                                    .padding(.horizontal, Spacing.sm - Spacing.xxs).padding(.vertical, Spacing.xxs)
                                    .background(ColorTokens.elevated, in: LaydioCapsule())
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .onTapGesture { if hasDetail { shown = true } }.atlas("control.music.settingsMusicsourcerowbodyOnTapGesture")
                Text(status.title.loc).font(Typography.caption).foregroundStyle(MusicNoteTone.color(status.tone)).lineLimit(1).minimumScaleFactor(0.8).help(Text(status.title.loc))
                    .frame(width: MusicTokens.settingsStatusWidth, alignment: .trailing)
                if hasDetail {
                    Button("Details") { shown = true }.musicButton(.tertiary, size: .compact)
                        .accessibilityLabel(Text(verbatim: Localized.string("Details for %@", name)))
                        .popover(isPresented: $shown, arrowEdge: .bottom) { MusicDetailsPopover(title: name) { detail } }.atlas("control.music.settingsDetails")
                }
                if let isOn { Toggle(name, isOn: isOn).toggleStyle(.switch).labelsHidden().atlas("control.music.settingsMusicsourcerowbodyToggle") }
            }
            .padding(.vertical, MusicSpace.xxs).frame(minHeight: MusicSettingsLayout.rowHeight)
            .accessibilityElement(children: .contain)
            .modifier(MusicReorderModifier(name: name, reorder: reorder))
        }
    }
}

private enum MusicNoteTone {
    static func color(_ t: SettingsValueRow.Tone) -> Color {
        switch t { case .normal: ColorTokens.textSecondary; case .good: ColorTokens.success; case .warning: ColorTokens.warning; case .bad: ColorTokens.danger }
    }
}

private struct MusicReorderModifier: ViewModifier {
    let name: String
    let reorder: MusicReorder?

    func body(content: Content) -> some View {
        if let r = reorder {
            content
                .draggable(r.id) { Text(verbatim: name).padding(Spacing.sm) }
                .dropDestination(for: String.self) { items, _ in
                    guard let dragged = items.first, dragged != r.id else { return false }
                    r.drop(dragged)
                    return true
                }
                .contextMenu {
                    Button("Move up") { r.step(-1) }.atlas("control.music.settingsMoveUp")
                    Button("Move down") { r.step(1) }.atlas("control.music.settingsMoveDown")
                }
                .accessibilityAction(named: Text("Move up")) { r.step(-1) }
                .accessibilityAction(named: Text("Move down")) { r.step(1) }.atlas("control.music.settingsMoveUp")
        } else {
            content
        }
    }
}

/// The ordering rules shared by every order table.
enum MusicOrderLogic {
    /// Moves `id` one step (`delta` -1 up, +1 down) and returns the new order; unchanged at the ends or for an unknown id.
    static func moved(_ ids: [String], id: String, by delta: Int) -> [String] {
        guard let i = ids.firstIndex(of: id) else { return ids }
        let j = i + delta
        guard ids.indices.contains(j) else { return ids }
        var out = ids; out.swapAt(i, j); return out
    }

    /// Puts `dragged` where `target` is; unchanged when either is unknown.
    static func dropped(_ ids: [String], dragged: String, onto target: String) -> [String] {
        guard let from = ids.firstIndex(of: dragged), let to = ids.firstIndex(of: target), from != to else { return ids }
        var out = ids
        let item = out.remove(at: from)
        out.insert(item, at: to)
        return out
    }
}

/// A rounded tile holding an icon: filled with the accent when it marks the page that is open, a quiet well otherwise.
struct SettingsIconTile: View {
    let symbol: String
    var size: CGFloat = 28
    var active = true
    /// A colour of its own (the sidebar of System Settings gives each pane one); without it the tile follows the accent.
    var tint: Color?
    @Environment(\.laydioAccent) private var accent
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        if let tint {
            // System Settings' tile: a flat colour with a light top edge and a white glyph.
            Image(systemName: symbol).font(.system(size: size * 0.54, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(shape.fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.78)], startPoint: .top, endPoint: .bottom)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                .accessibilityHidden(true)
        } else {
            Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(active ? ColorTokens.onAccent(accent) : ColorTokens.textSecondary)
                .frame(width: size, height: size)
                .background(shape.fill(active ? AnyShapeStyle(LinearGradient(colors: [accent, accent.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(ColorTokens.elevated.opacity(0.8))))
                .desktopOutline { shape.strokeBorder(Color.white.opacity(active ? 0.28 : 0.06), lineWidth: 0.5) }
                .shadow(color: active ? accent.opacity(0.35) : .clear, radius: size * 0.18, y: 1)
                .accessibilityHidden(true)
        }
    }
}
