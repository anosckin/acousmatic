import Foundation

/// Copy for a failure, ready to show. The title names what failed; the message
/// says what that means for the user and what to do next. Never generic: a
/// "Something Went Wrong" title tells the user nothing.
struct UserFacingError: Equatable, Sendable {
    let title: String
    let message: String
}
