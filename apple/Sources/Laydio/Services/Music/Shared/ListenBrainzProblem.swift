import Foundation

/// Why ListenBrainz is refusing listens even though the token checked out.
enum ListenBrainzProblem: String, Sendable, Equatable {
    case email, rejected
    var message: String {
        switch self {
        case .email: "Verify your MetaBrainz email so ListenBrainz accepts your listens."
        case .rejected: "ListenBrainz no longer accepts this token. Connect again with a new one."
        }
    }
}
