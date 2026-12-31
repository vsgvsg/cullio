import Foundation
import Vision

/// Library metadata for one photo, available without decoding the image.
public struct ShotInfo: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let date: Date
    public let modified: Date?
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let isFavorite: Bool
    public let isEdited: Bool
    public let isScreenshot: Bool
    /// Where the photo was taken, to within about 500 m.
    public let cell: MapCell?

    public init(id: String, date: Date, modified: Date? = nil, pixelWidth: Int, pixelHeight: Int,
                isFavorite: Bool = false, isEdited: Bool = false, isScreenshot: Bool = false, cell: MapCell? = nil) {
        self.id = id
        self.date = date
        self.modified = modified
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isFavorite = isFavorite
        self.isEdited = isEdited
        self.isScreenshot = isScreenshot
        self.cell = cell
    }

    public var pixelCount: Int { pixelWidth * pixelHeight }
}

/// Raw measurements for one image. Comparable only between similar shots.
public struct ShotMetrics: Codable, Hashable, Sendable {
    /// Edge strength in the sharpest regions of the frame. Unbounded.
    public var sharpness: Double
    /// Long edge of the image that was measured; sharpness is only comparable at equal sizes.
    public var measuredLongEdge: Int
    /// 0...1
    public var aesthetics: Double?
    /// Vision thinks this is a document, receipt, screenshot or similar.
    public var isUtility: Bool
    /// 0...1, nil when no face was found.
    public var faceQuality: Double?
    /// 0 (closed) ... 1 (open), nil when no face was large enough to judge.
    public var eyesOpen: Double?

    public init(sharpness: Double, measuredLongEdge: Int = 1024, aesthetics: Double? = nil,
                isUtility: Bool = false, faceQuality: Double? = nil, eyesOpen: Double? = nil) {
        self.sharpness = sharpness
        self.measuredLongEdge = measuredLongEdge
        self.aesthetics = aesthetics
        self.isUtility = isUtility
        self.faceQuality = faceQuality
        self.eyesOpen = eyesOpen
    }
}

public struct ShotAnalysis: Codable, Sendable {
    public let metrics: ShotMetrics
    public let featurePrint: FeaturePrintObservation
}

/// A shot's score relative to the rest of its group. All values are 0...1.
public struct ShotScore: Codable, Hashable, Sendable {
    public var total: Double
    public var sharpness: Double?
    public var aesthetics: Double?
    public var faceQuality: Double?
    public var eyesOpen: Double?
    public var resolution: Double
}

public struct ScoredShot: Identifiable, Codable, Hashable, Sendable {
    public let info: ShotInfo
    public let score: ShotScore
    public var id: String { info.id }

    public init(info: ShotInfo, score: ShotScore) {
        self.info = info
        self.score = score
    }
}
