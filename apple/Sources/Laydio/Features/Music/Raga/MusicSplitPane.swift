import SwiftUI

/// A list beside its detail on a wide screen; on a phone the list sits above the detail, so neither is squeezed to a sliver.
struct MusicSplitPane<List: View, Detail: View>: View {
    var listWidth: CGFloat = 220
    var compactListHeight: CGFloat = 220
    @ViewBuilder var list: List
    @ViewBuilder var detail: Detail
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .compact {
            VStack(alignment: .leading, spacing: MusicSpace.md) {
                list.frame(maxWidth: .infinity, maxHeight: compactListHeight, alignment: .topLeading)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            HStack(alignment: .top, spacing: MusicSpace.md) {
                list.frame(width: listWidth)
                detail
            }
        }
    }
}
