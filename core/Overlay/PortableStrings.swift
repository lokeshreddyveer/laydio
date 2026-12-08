// `String(localized:)` is Apple-only; the shared catalog lookup is not available here yet, so the English source text is used.
#if !canImport(Darwin)
extension String {
    init(localized text: String) { self = text }
}
#endif
