#if os(iOS)
import SwiftUI
import UIKit

// A long song list on iPhone and iPad as a UICollectionView whose cells are reused, each cell hosting the same SwiftUI row the list always drew.
// A lazy stack builds a new row view for every song that comes into view and throws it away when it leaves; on a fast scroll or a jump through
// thousands of songs that is a screenful of new rows in one frame. A reused cell updates the row it already holds instead (measured on the iPhone 18 Pro
// simulator, 5,000 songs, the same full rows: a jump 66 ms median and 119 ms worst with the lazy stack, 20 ms and 55 ms here). The page's header and
// controls are the first cell, so the whole page still scrolls as one, and the page's own state, menus and sheets stay in the page.

/// What a track list needs to draw itself as a collection: the page above the rows, what follows them, and where the scroll position is remembered.
struct MusicTrackCollectionSpec {
    var header: AnyView
    var footer: AnyView?
    var memoryKey: String
    /// New each time the page draws the header and footer again: the cells holding them are updated only then, never when only the list's own
    /// bookkeeping changed (which rows are in view), as the page column never redrew its header for that either.
    let token = UUID()
}

/// Lets the list's SwiftUI side scroll the collection (the jump to the playing song, back to the top).
@MainActor final class MusicTrackCollectionScroller {
    fileprivate weak var view: UICollectionView?
    func scrollToRow(_ i: Int, animated: Bool) {
        guard let v = view, v.numberOfSections > 1, i >= 0, i < v.numberOfItems(inSection: 1) else { return }
        v.scrollToItem(at: IndexPath(item: i, section: 1), at: .centeredVertically, animated: animated)
    }
    func top(animated: Bool) {
        guard let v = view else { return }
        v.setContentOffset(CGPoint(x: 0, y: -v.adjustedContentInset.top), animated: animated)
    }
}

/// The page around the collection: it measures the width for the page margins, keeps the back-to-top button, and hands the collection the environment
/// the rows read (cells host their own SwiftUI, which starts from a fresh environment).
struct MusicTrackCollectionPage: View {
    let spec: MusicTrackCollectionSpec
    let count: Int
    let version: Int
    /// Changes whenever what a row shows can change (picking, the row style, the width): the rows in view are updated then, and only then.
    let rowsToken: Int
    let scroller: MusicTrackCollectionScroller
    let row: (Int) -> AnyView
    let visibility: (Int, Bool) -> Void
    let onContentWidth: (CGFloat) -> Void
    @State private var available: CGFloat = 0
    @State private var away = false
    @Environment(\.self) private var environment
    @Environment(\.musicBottomReserve) private var bottomReserve
    @Environment(\.musicTopReserve) private var topReserve
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let frame = MusicPageFrame.resolve(available: available)
        MusicTrackCollectionView(spec: spec, count: count, version: version, rowsToken: rowsToken, scroller: scroller, row: row, visibility: visibility, environment: environment,
                                 margin: frame.leadingEdge, top: MusicSpace.sm + topReserve, bottom: MusicPageFrame.bottomInset + bottomReserve,
                                 onAway: { if $0 != away { away = $0 } })
            .ignoresSafeArea(.container, edges: .bottom)
            .onGeometryChange(for: CGFloat.self) { ($0.size.width / 8).rounded() * 8 } action: { w in
                if abs(w - available) > 0.5 { available = w; onContentWidth(MusicPageFrame.resolve(available: w).contentWidth) }
            }
            .overlay(alignment: .bottom) {
                ZStack {
                    if away, MusicBackToTopButton.offered {
                        MusicBackToTopButton { scroller.top(animated: !reduceMotion) }
                            .padding(.bottom, MusicPageFrame.bottomInset + bottomReserve).transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .animation(reduceMotion ? nil : AnimationTokens.standard, value: away)
            }
    }
}

private struct MusicTrackCollectionView: UIViewRepresentable {
    let spec: MusicTrackCollectionSpec
    let count: Int
    let version: Int
    let rowsToken: Int
    let scroller: MusicTrackCollectionScroller
    let row: (Int) -> AnyView
    let visibility: (Int, Bool) -> Void
    let environment: EnvironmentValues
    let margin: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    let onAway: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICollectionView {
        var config = UICollectionLayoutListConfiguration(appearance: .plain)
        config.showsSeparators = false
        config.backgroundColor = .clear
        let view = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        view.backgroundColor = .clear
        view.showsVerticalScrollIndicator = false
        view.keyboardDismissMode = .interactive
        view.allowsSelection = false
        // Keyboard focus goes to the row's own controls (play, like, the song menu), as in every other list, not also to the cell around them.
        view.allowsFocus = false
        view.contentInset = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        context.coordinator.attach(view)
        scroller.view = view
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let c = context.coordinator
        // Kept out of sight under another tab: nothing is taken in until it shows again, so a switch away costs nothing here, and the first pass
        // back compares with what the cells last drew. One scroll view takes the status-bar tap: the one on screen.
        // Hidden in UIKit too, so keyboard focus and VoiceOver skip it.
        view.scrollsToTop = !environment.musicScrollPaused
        view.isHidden = environment.musicScrollPaused
        if environment.musicScrollPaused { return }
        let old = c.parent
        c.parent = self
        scroller.view = view
        if old.top != top || old.bottom != bottom { view.contentInset = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0) }
        if old.spec.memoryKey != spec.memoryKey { c.keyChanged(view) }
        let rowsChanged = old.count != count || old.version != version
        let footerChanged = (old.spec.footer == nil) != (spec.footer == nil)
        if rowsChanged || footerChanged {
            // Only the rows (and what follows them) are reloaded: the header cell, with the filter field the person may be typing in, stays.
            UIView.performWithoutAnimation { view.reloadSections(IndexSet(integersIn: 1...2)) }
        }
        // The cells on screen take what changed, in place: the header and footer when the page drew them again, the rows when what they show
        // changed. Rows read the playing song, likes and downloads themselves, so those reach them without this.
        // What every cell reads from the page's environment: the margin, the text size, light or dark, the accent (a theme change).
        let o = old.environment, n = environment
        let lookChanged = old.margin != margin || o.dynamicTypeSize != n.dynamicTypeSize || o.colorScheme != n.colorScheme || o.laydioAccent != n.laydioAccent
            || o.musicLayoutClass != n.musicLayoutClass || o.musicRowNumberDigits != n.musicRowNumberDigits
        let pageChanged = old.spec.token != spec.token || lookChanged
        let rowsDiffer = !rowsChanged && (old.rowsToken != rowsToken || lookChanged)
        c.refreshVisible(view, page: pageChanged, rows: rowsDiffer)
        // A remembered place waits for its rows: try once this pass is laid out (scrolling alone would not tell when the rows arrived).
        DispatchQueue.main.async { [weak view] in if let view { c.tryRestore(view) } }
    }

    static func dismantleUIView(_ view: UICollectionView, coordinator: Coordinator) { coordinator.detach() }

    @MainActor final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var parent: MusicTrackCollectionView
        private var headCell: UICollectionView.CellRegistration<UICollectionViewCell, Int>!
        private var rowCell: UICollectionView.CellRegistration<UICollectionViewCell, Int>!
        private var footCell: UICollectionView.CellRegistration<UICollectionViewCell, Int>!
        /// The remembered place still to restore, and until when it may be (a stale target must never pull the page down later).
        private var pending: Double?
        private var pendingUntil = Date.distantPast
        private var away = false
        #if DEBUG
        nonisolated(unsafe) private var testToken: NSObjectProtocol?
        #endif

        init(_ parent: MusicTrackCollectionView) { self.parent = parent }

        func attach(_ view: UICollectionView) {
            // Registrations are made here: UIKit refuses one made inside cellForItemAt.
            headCell = .init { [unowned self] cell, _, _ in self.configureHeader(cell) }
            rowCell = .init { [unowned self] cell, _, i in self.configureRow(cell, i) }
            footCell = .init { [unowned self] cell, _, _ in self.configureFooter(cell) }
            view.dataSource = self
            view.delegate = self
            arm(parent.spec.memoryKey)
            #if DEBUG
            testToken = NotificationCenter.default.addObserver(forName: MusicScrollMemory.testScroll, object: nil, queue: .main) { [weak self, weak view] note in
                guard ProcessInfo.processInfo.environment["LAYDIO_TESTING"] != nil, let y = note.userInfo?["y"] as? Double, let key = note.object as? String else { return }
                MainActor.assumeIsolated {
                    guard let self, let view, key == self.parent.spec.memoryKey else { return }
                    self.pending = nil
                    let maxY = max(0, view.contentSize.height - view.bounds.height + view.adjustedContentInset.top + view.adjustedContentInset.bottom)
                    view.setContentOffset(CGPoint(x: 0, y: min(y, maxY) - view.adjustedContentInset.top), animated: false)
                }
            }
            #endif
        }

        func detach() {
            #if DEBUG
            if let testToken { NotificationCenter.default.removeObserver(testToken) }
            #endif
        }

        deinit {
            #if DEBUG
            if let testToken { NotificationCenter.default.removeObserver(testToken) }
            #endif
        }

        // MARK: cells

        private func host(_ content: AnyView) -> some View { content.environment(\.self, parent.environment) }

        private func configureHeader(_ cell: UICollectionViewCell) {
            cell.contentConfiguration = UIHostingConfiguration { host(parent.spec.header) }
                .margins(.horizontal, parent.margin).margins(.vertical, 0)
        }
        private func configureRow(_ cell: UICollectionViewCell, _ i: Int) {
            guard i < parent.count else { return }
            cell.contentConfiguration = UIHostingConfiguration { host(parent.row(i)) }
                .margins(.horizontal, parent.margin).margins(.vertical, 0)
        }
        private func configureFooter(_ cell: UICollectionViewCell) {
            cell.contentConfiguration = UIHostingConfiguration { host(parent.spec.footer ?? AnyView(EmptyView())) }
                .margins(.horizontal, parent.margin).margins(.vertical, 0)
        }

        func refreshVisible(_ view: UICollectionView, page: Bool, rows: Bool) {
            guard page || rows else { return }
            for path in view.indexPathsForVisibleItems {
                guard let cell = view.cellForItem(at: path) else { continue }
                switch path.section {
                case 0: if page { configureHeader(cell) }
                case 1: if rows { configureRow(cell, path.item) }
                default: if page { configureFooter(cell) }
                }
            }
        }

        func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }
        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            switch section { case 0: 1; case 1: parent.count; default: parent.spec.footer == nil ? 0 : 1 }
        }
        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            switch indexPath.section {
            case 0: collectionView.dequeueConfiguredReusableCell(using: headCell, for: indexPath, item: 0)
            case 1: collectionView.dequeueConfiguredReusableCell(using: rowCell, for: indexPath, item: indexPath.item)
            default: collectionView.dequeueConfiguredReusableCell(using: footCell, for: indexPath, item: 0)
            }
        }

        // A reused cell does not appear again when it takes another song, so the rows' coming and going is told from here.
        func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
            if indexPath.section == 1, indexPath.item < parent.count { parent.visibility(indexPath.item, true) }
        }
        func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
            if indexPath.section == 1, indexPath.item < parent.count { parent.visibility(indexPath.item, false) }
        }

        // MARK: scroll memory (the same rules as every other page: `MusicScrollTrackingModern`)

        private func arm(_ key: String) {
            pending = MusicScrollMemory.shared.offset(for: key)
            pendingUntil = Date().addingTimeInterval(2)
        }

        func keyChanged(_ view: UICollectionView) {
            // From the top first: the old list's offset never carries over; the new key's place is restored once its rows are tall enough.
            arm(parent.spec.memoryKey)
            view.setContentOffset(CGPoint(x: 0, y: -view.adjustedContentInset.top), animated: false)
            setAway(false)
        }

        private func setAway(_ now: Bool) {
            guard now != away else { return }
            away = now
            parent.onAway(now)
        }

        /// Restores the remembered place once the content is tall enough for it. True while a restore is still waiting.
        @discardableResult func tryRestore(_ scrollView: UIScrollView) -> Bool {
            guard let p = pending else { return false }
            if Date() > pendingUntil { pending = nil; return false }
            let viewport = scrollView.bounds.height - scrollView.adjustedContentInset.top - scrollView.adjustedContentInset.bottom
            guard viewport > 0, MusicScrollStore.canRestore(y: p, contentHeight: scrollView.contentSize.height, viewport: viewport) else { return true }
            pending = nil
            scrollView.setContentOffset(CGPoint(x: 0, y: p - scrollView.adjustedContentInset.top), animated: false)
            return false
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if tryRestore(scrollView) { return }
            let y = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
            MusicScrollMemory.shared.record(parent.spec.memoryKey, y)
            setAway(MusicScrollStore.isAway(y: y, was: away))
        }

        /// The person's own scrolling ends any restore at once.
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { pending = nil }
    }
}
#endif
