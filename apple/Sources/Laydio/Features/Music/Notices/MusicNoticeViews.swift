import SwiftUI

/// The bell on Listen Now: opens the Activity inbox, with a dot while something is unread.
struct MusicNoticeBell: View {
    let hub: MusicHub
    var body: some View {
        Button { MusicChromeState.shared.noticesOpen = true } label: {
            Image(systemName: hub.notices.unread > 0 ? "bell.badge.fill" : "bell")
                .symbolRenderingMode(.palette).foregroundStyle(hub.notices.unread > 0 ? ColorTokens.accentDefault : ColorTokens.textPrimary, ColorTokens.textPrimary)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hub.notices.unread > 0 ? Localized.string("Activity, %@ unread", String(hub.notices.unread)) : Localized.string("Activity"))
        .atlas("control.music.activityBell")
    }
}

/// Everything Laydio told the person lately, newest first, grouped by day. A message that went by too fast is here.
struct MusicActivitySheet: View {
    let hub: MusicHub
    @Environment(\.dismiss) private var dismiss

    private var groups: [(day: Date, items: [MusicNotice])] {
        let cal = Calendar.current
        let by = Dictionary(grouping: hub.notices.inbox) { cal.startOfDay(for: $0.at) }
        return by.keys.sorted(by: >).map { ($0, by[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if hub.notices.inbox.isEmpty {
                    ContentUnavailableView(Localized.string("Nothing yet"), systemImage: "bell", description: Text(Localized.string("Downloads, new releases and new episodes will show up here.")))
                } else {
                    List {
                        ForEach(groups, id: \.day) { g in
                            Section(MusicNoticeDay.title(g.day)) {
                                ForEach(g.items) { n in
                                    Button { hub.notices.open(n.id); if n.link != nil { dismiss() } } label: { MusicNoticeRow(notice: n) }
                                        .buttonStyle(.plain)
                                        .swipeActions { Button(Localized.string("Delete"), role: .destructive) { hub.notices.remove(n.id) } }
                                }
                            }
                        }
                    }
                    #if os(iOS)
                    .listStyle(.insetGrouped)
                    #endif
                }
            }
            .navigationTitle(Localized.string("Activity"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(Localized.string("Done")) { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(Localized.string("Mark all read")) { hub.notices.markAllRead() }.disabled(hub.notices.unread == 0)
                    Button(Localized.string("Clear"), role: .destructive) { hub.notices.clear() }.disabled(hub.notices.inbox.isEmpty)
                }
            }
        }
        .onDisappear { hub.notices.markAllRead() }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }
}

struct MusicNoticeRow: View {
    let notice: MusicNotice
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: notice.kind.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(ColorTokens.accentDefault)
                .frame(width: 32, height: 32).background(ColorTokens.accentDefault.opacity(0.14), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.system(.subheadline, weight: notice.read ? .regular : .semibold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(2)
                if !notice.body.isEmpty { Text(notice.body).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(3) }
                Text(notice.at, style: .time).font(.caption2).foregroundStyle(ColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            if !notice.read { Circle().fill(ColorTokens.accentDefault).frame(width: 8, height: 8).padding(.top, 6).accessibilityLabel(Localized.string("Unread")) }
        }
        .padding(.vertical, 4).contentShape(Rectangle())
    }
}

/// Settings: which kinds of notices, when, and the permission the system holds.
struct MusicNoticeSettingsGroup: View {
    let hub: MusicHub
    @State private var prefs = MusicNoticePrefs()
    @State private var status: NotificationStatus = .notDetermined

    var body: some View {
        MusicSettingsGroup(title: "Notifications", footer: "Laydio looks for news a few times a day while it is open and when your device allows it. It tells you at most a few things a day, fewer when you do not open them, and nothing during quiet hours. Everything also waits in Activity.") {
            MusicToggleRow(title: "Notifications", detail: permissionText, isOn: bind(\.master))
            if prefs.master {
                ForEach(MusicNoticeScenario.allCases, id: \.self) { s in
                    MusicToggleRow(title: s.title, detail: s.detail, isOn: Binding(get: { !prefs.off.contains(s) }, set: { hub.notices.setScenario(s, on: $0); prefs = hub.notices.prefs }))
                }
                MusicToggleRow(title: "Show when the app is closed", detail: "Send a system notification when Laydio is not open. Off keeps everything in Activity.", isOn: bind(\.systemBanners))
                MusicToggleRow(title: "Quiet hours", detail: "No notices between the times below, except a sleep timer ending.", isOn: bind(\.quietHours))
                if prefs.quietHours {
                    MusicSettingsRow(title: "From", atlas: nil, detail: nil, info: nil) { hourPicker(\.quietStart, label: "From") }
                    MusicSettingsRow(title: "Until", atlas: nil, detail: nil, info: nil) { hourPicker(\.quietEnd, label: "Until") }
                }
                if status == .notDetermined { MusicButtonRow(title: "Allow notifications", button: "Allow") { Task { status = await NotificationPermission.request() } } }
                if status == .authorized { MusicButtonRow(title: "Send a test", button: "Send") { hub.notices.sendTest() } }
            }
        }
        .task { prefs = hub.notices.prefs; status = await NotificationPermission.current() }
    }

    private var permissionText: String {
        switch status {
        case .authorized: Localized.string("Allowed. Notices wait in Activity and appear as banners.")
        case .denied: Localized.string("Turned off in System Settings. Notices still wait in Activity.")
        case .notDetermined: Localized.string("Not allowed yet. Notices wait in Activity until you allow them.")
        case .unavailable: Localized.string("Available in the installed app.")
        }
    }

    private func bind(_ k: WritableKeyPath<MusicNoticePrefs, Bool>) -> Binding<Bool> {
        Binding(get: { prefs[keyPath: k] }, set: { var p = prefs; p[keyPath: k] = $0; prefs = p; hub.notices.setPrefs(p) })
    }

    private func hourPicker(_ k: WritableKeyPath<MusicNoticePrefs, Int>, label: String) -> some View {
        Picker(Localized.string(label), selection: Binding(get: { prefs[keyPath: k] }, set: { var p = prefs; p[keyPath: k] = $0; prefs = p; hub.notices.setPrefs(p) })) {
            ForEach(0..<24, id: \.self) { h in Text(verbatim: String(format: "%02d:00", h)).tag(h) }
        }.labelsHidden().fixedSize()
    }
}

/// The heading of one day in the Activity inbox.
enum MusicNoticeDay {
    static func title(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return Localized.string("Today") }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: y) { return Localized.string("Yesterday") }
        return day.formatted(date: .abbreviated, time: .omitted)
    }
}
