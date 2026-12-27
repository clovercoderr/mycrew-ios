import Foundation

public enum CrewError: Error, Equatable, Sendable {
    /// No route to the Mac, or its tunnel is down.
    case unreachable
    /// A front door such as Cloudflare Access wants its own sign-in first. The Kiro Crew sign-in is untouched.
    case frontDoor
    /// The link was refused; codes last about five minutes.
    case linkExpired
    /// Kiro Crew no longer accepts this device's sign-in.
    case signedOut
    /// The server said no, with its own code.
    case refused(status: Int, code: String, message: String)
    case busy(retryAfter: TimeInterval)
    /// The answer no longer has the shape this app knows.
    case incompatible(String)
    /// The request may or may not have arrived. Read the chat again before offering to resend.
    case unconfirmed
    /// Something answers at this address, but it is not Kiro Crew.
    case notKiroCrew
}
