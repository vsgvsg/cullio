import CoreGraphics
import Foundation

/// Where photos come from. Every method is safe to call from any thread.
public protocol PhotoSource: Sendable {
    /// Whether photos can be read now, without asking the user.
    var hasAccess: Bool { get }
    func requestAccess() async -> Bool
    /// Photos taken since `date`, or all of them, oldest first.
    func shots(since date: Date?) async throws -> [ShotInfo]
    /// The best locally available image, upright, with a long edge of at most `maxPixels`.
    /// Never downloads anything.
    func image(for id: String, maxPixels: Int) async -> CGImage?
    /// Fresh metadata for those of `ids` that still exist, in any order.
    func current(_ ids: [String]) async -> [ShotInfo]
    /// Returns false if the user cancelled.
    func delete(_ ids: [String]) async throws -> Bool
}
