#if os(macOS)
import SwiftUI
import AppKit

/// Settings is its own window on the Mac, as in System Settings: Command-comma opens it, it can sit beside the music, and a click in the
/// main window does not close it. Anything in the app that used to open the Settings sheet asks for it here, on the right pane.
@MainActor
@Observable
final class LaydioSettingsWindowState {
    static let shared = LaydioSettingsWindowState()
    var route = MusicSettingsRoute()
    /// Counts the requests to open the window; `LaydioSettingsOpener` (a view in the main window) answers each one.
    private(set) var requests = 0

    func open(_ tab: MusicSettingsTab, anchor: String? = nil) {
        route = MusicSettingsRoute(tab: tab, anchor: anchor)
        requests += 1
    }

    /// After a Settings row that goes to a page ("Open"), the main window comes forward and Settings stays where it is.
    func showMainWindow() {
        let main = NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true && $0.canBecomeMain }
        main?.deminiaturize(nil)
        main?.makeKeyAndOrderFront(nil)
    }
}

/// Opens the Settings window when something asks for it. The window can only be opened from a view (`openSettings`): sending the menu action from code
/// does nothing on current macOS, which is why the sidebar's Settings item and every "Open Settings" link used to do nothing.
struct LaydioSettingsOpener: View {
    @Environment(\.openSettings) private var openSettings
    private let state = LaydioSettingsWindowState.shared

    var body: some View {
        Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            .onChange(of: state.requests) { _, _ in
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
    }
}

struct LaydioSettingsWindowRoot: View {
    @Environment(AppSettings.self) private var settings
    private let state = LaydioSettingsWindowState.shared

    var body: some View {
        // The same accent as every other screen: the person's pick (or the theme's), or the Material palette they chose. Never the playing cover,
        // so switches, sliders and the open pane keep one steady colour. Modifiers apply inside-out: the Material theme reads the base set last.
        MusicSettingsPage(hub: MusicHub.shared, route: state.route, onClose: { state.showMainWindow() }, windowed: true)
            .modifier(LaydioSettingsTint())
            .musicMaterialTheme(for: [])
            .environment(\.laydioAccent, ColorTokens.accent)
            .environment(\.musicTint, nil)
            .laydioTheme(settings)
            .id(settings.theme)                                 // a theme change redraws every colour at once
            .background(LaydioSettingsWindowStyler())
    }
}

private struct LaydioSettingsTint: ViewModifier {
    @Environment(\.laydioAccent) private var accent
    func body(content: Content) -> some View { content.tint(accent) }
}

/// Makes the window look like System Settings: no title, no toolbar, no title-bar band; the page runs to the top edge and the window buttons float over it.
private struct LaydioSettingsWindowStyler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { StylerView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class StylerView: NSView {
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }
            w.titleVisibility = .hidden
            w.styleMask.insert(.fullSizeContentView)
            w.isMovableByWindowBackground = true
            w.toolbar = nil                                     // no toolbar, no title bar: only the window buttons float over the sidebar
            w.titlebarSeparatorStyle = .none
            w.setContentSize(NSSize(width: max(w.frame.width, 860), height: max(w.frame.height, 640)))
            clearTitlebar(w)
            // The system redraws its title bar when the window is shown, activated or resized; clear it again each time.
            DispatchQueue.main.async { [weak self] in if let w = self?.window { self?.clearTitlebar(w) } }
            let nc = NotificationCenter.default
            observers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didResizeNotification, NSWindow.didUpdateNotification].map { name in
                nc.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let w = self?.window { self?.clearTitlebar(w) } } }
            }
        }

        /// No band behind the window buttons: the title bar is transparent and its blur layer is hidden, so the page colour runs to the top edge.
        private func clearTitlebar(_ w: NSWindow) {
            w.titlebarAppearsTransparent = true
            guard let bar = w.standardWindowButton(.closeButton)?.superview?.superview else { return }
            hideBlur(in: bar)
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                var v: NSView? = w.standardWindowButton(kind)
                while let x = v, x !== bar.superview { x.isHidden = false; v = x.superview }
            }
        }

        private func hideBlur(in view: NSView) {
            for v in view.subviews {
                if v is NSVisualEffectView { v.isHidden = true } else { hideBlur(in: v) }
            }
        }
    }
}
#endif
