import SwiftUI
#if os(macOS)
import AppKit
#else
import AVFoundation
#endif

@main
struct LaydioApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(LaydioAppDelegate.self) private var delegate
    #endif
    @State private var settings = AppSettings.shared
    @State private var state = AppState()
    @State private var container = AppContainer()

    init() {
        TestIsolation.installProcessWideIsolation()
        #if os(iOS)
        // Music and podcasts keep playing with the screen locked and from the background.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        MusicNotifier.registerBackgroundTask()
        #endif
    }

    var body: some Scene {
        WindowGroup("Laydio", id: "main") {
            LaydioRootView()
                #if os(macOS)
                .background(LaydioSettingsOpener())
                #endif
                .environment(settings)
                .environment(state)
                .environment(\.container, container)
                .environment(\.artwork, container.artwork)
                .laydioTheme(settings)
                .onOpenURL { LaydioLinks.open($0, toasts: state.toasts) }
                .onContinueUserActivity(MusicHandoff.activityType) { MusicHub.shared.handoff.receive($0) }
                .task {
                    PodcastsHub.shared.attach(container: container)
                    LiveRadioHub.shared.attach(artwork: container.artwork)
                    #if os(iOS)
                    LaydioPhoneBridge.shared.start()
                    #endif
                }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(width: 1440, height: 900)
        #endif
        .commands { LaydioCommands() }
        #if os(macOS)
        Settings {
            LaydioSettingsWindowRoot().environment(settings)
        }
        #endif
    }
}

#if os(macOS)
final class LaydioAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        LaydioUpdater.shared.start()
    }

    /// Closing the last window quits Laydio, except while the mini player is the only thing on screen (the main window is only hidden then).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !MainActor.assumeIsolated { MusicMiniPlayerController.shared.keepsAppAlive }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // What was saved a moment ago (a like and its date) is on disk before Laydio ends.
        MainActor.assumeIsolated { MusicHub.shared.library.flush(); PodcastsHub.shared.player.flush() }
    }
}
#endif

/// Opens a `laydio://` link (or a Music automation link) handed to the app by the system.
@MainActor
enum LaydioLinks {
    static func open(_ url: URL, toasts: ToastCenter) {
        if MusicAutomation.handle(url) { return }
        guard let link = DeepLink.parse(url) else {
            toasts.show("That link isn't one Laydio understands.", symbol: "link.badge.plus", kind: .warning)
            return
        }
        switch link {
        case .music(let target): Task { await MusicHub.shared.openLink(target) }
        }
    }
}

/// The app's menu commands beyond Music's own key handling (which lives in `MusicDesktopSurfaces`).
struct LaydioCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { LaydioUpdater.shared.checkForUpdates() }
                .disabled(!LaydioUpdater.shared.isAvailable)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { MusicSurfaceState.shared.showShortcuts = true }
                .keyboardShortcut("/", modifiers: .command)
        }
    }
}
