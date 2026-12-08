// SwiftUI's list-reordering helpers, which shared library code also uses.
#if !canImport(SwiftUI)
import Foundation

extension Array {
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moved = source.map { self[$0] }
        let before = source.filter { $0 < destination }.count
        for i in source.reversed() { remove(at: i) }
        insert(contentsOf: moved, at: destination - before)
    }
    mutating func remove(atOffsets offsets: IndexSet) {
        for i in offsets.reversed() { remove(at: i) }
    }
}
#endif
