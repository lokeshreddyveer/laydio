import SwiftUI

/// The window: Laydio's opening over the Music shell (which carries Podcasts as one of its destinations).
struct LaydioRootView: View {
    static var shooting: Bool {
        #if DEBUG && os(macOS)
        LaydioWindowShots.isOn
        #else
        false
        #endif
    }
    @State private var opening = OpeningCoordinator.shared
    @State private var showOpening = !TestIsolation.isIsolated && !LaydioRootView.shooting
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            MusicMainView()
                .modifier(MusicDesktopSurfaces(hub: .shared))
                .modifier(LaydioAmbientDriver(hub: .shared))
                // Colours are read from the theme in force while a view is drawn: a new theme draws Music again. Where you are, the queue and the
                // scroll places live in the models and the scroll memory, not in these views, so they stay.
                .id("\(settings.theme.rawValue)-\(settings.typeface.rawValue)")
            if showOpening {
                #if os(iOS)
                LaydioTouchOpeningView { endOpening() }
                    .transition(.opacity)
                    .zIndex(10)
                #else
                LaydioOpeningView { endOpening() }
                    .transition(.opacity)
                    .zIndex(10)
                #endif
            }
        }
        .overlay { ToastHost(center: appState.toasts).ignoresSafeArea(.keyboard) }
        .sheet(isPresented: Bindable(MusicChromeState.shared).noticesOpen) { MusicActivitySheet(hub: .shared) }
        .sheet(isPresented: Bindable(MusicSongFinder.shared).isPresented) { MusicSongFinderSheet(finder: .shared) }
        .background(ThemeBackdrop().ignoresSafeArea().id("\(settings.theme.rawValue)-\(settings.typeface.rawValue)"))
        .onAppear { opening.isVisible = showOpening }
        .onChange(of: scenePhase) { _, phase in
            // Coming forward is a good moment to look for news; going back is when iOS can be asked for a background look later.
            if phase == .active, !TestIsolation.isIsolated { Task { let hub = MusicHub.shared; await hub.notices.runChecks(hub: hub, background: false) } }
            if phase == .background, !TestIsolation.isIsolated { MusicHub.shared.flushForExit(endingPlay: false) }
            #if os(iOS)
            if phase == .background, !TestIsolation.isIsolated { MusicNotifier.scheduleBackgroundTask() }
            #endif
        }
        #if DEBUG && os(iOS)
        .task { if ProcessInfo.processInfo.environment["LAYDIO_SETUP_STEP"] != nil { try? await Task.sleep(for: .seconds(3)); MusicChromeState.shared.setupOpen = true } }
        #endif
        #if os(iOS)
        // a link or a system launch is never held behind the opening
        .onOpenURL { _ in if showOpening { endOpening() } }
        #endif
        #if DEBUG && os(macOS)
        .task { await LaydioWindowShots.run() }
        #endif
    }

    private func endOpening() {
        withAnimation(AnimationTokens.scene) { showOpening = false }
        opening.isVisible = false
    }
}
