import Testing

/// Suites that change the same process-wide value run one after another, even in a parallel run: `.serialized` on a suite alone does not reach across suites.
@Suite("Shared state: library identity", .serialized) enum LibraryIdentityGroup {}
@Suite("Shared state: explore memory", .serialized) enum ExploreMemoryGroup {}
@Suite("Shared state: display language", .serialized) enum DisplayLanguageGroup {}
