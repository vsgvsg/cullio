import CoreLocation
import Foundation

/// A patch of the map roughly 500 m across. Only its center is ever sent to Apple, never a photo's exact position.
public struct MapCell: Hashable, Codable, Sendable {
    static let size = 0.005
    let row: Int
    let column: Int

    public init(latitude: Double, longitude: Double) {
        row = Int((latitude / Self.size).rounded())
        column = Int((longitude / Self.size).rounded())
    }

    var key: String { "\(row),\(column)" }
    public var latitude: Double { Double(row) * Self.size }
    public var longitude: Double { Double(column) * Self.size }

    /// Coordinates, for when there is no name.
    public var label: String {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(3))
        return "\(latitude.formatted(format)), \(longitude.formatted(format))"
    }
}

/// Turns map cells into place names, asking Apple's geocoder once per cell and remembering the answer.
public actor PlaceNamer {
    /// Returns nil if the place has no name. Throws if the service can't be reached or refuses for now.
    public typealias Geocode = @Sendable (MapCell) async throws -> String?

    private struct Entry: Codable {
        let cell: MapCell
        let name: String?
    }

    private let url: URL?
    private let geocode: Geocode
    private let pause: Duration
    private let retryDelay: Duration
    private var names: [MapCell: String?]?

    /// Pass a nil `url` to remember names in memory only. Apple allows roughly 50 lookups a minute.
    public init(url: URL?, pause: Duration = .milliseconds(1200), retryDelay: Duration = .seconds(30),
                geocode: @escaping Geocode = PlaceNamer.appleGeocode) {
        self.url = url
        self.pause = pause
        self.retryDelay = retryDelay
        self.geocode = geocode
    }

    public static var defaultURL: URL { URL.cachesDirectory.appending(path: "Cullio/places.json") }

    /// Reports each name as it becomes known, remembered ones first. Gives up after repeated
    /// failures, such as when offline; cells without a name are tried again on the next call.
    public func resolve(_ cells: [MapCell], onName: @Sendable (MapCell, String) async -> Void) async {
        load()
        var seen: Set<MapCell> = []
        var unknown: [MapCell] = []
        for cell in cells where seen.insert(cell).inserted {
            if let known = names?[cell] {
                if let name = known { await onName(cell, name) }
            } else {
                unknown.append(cell)
            }
        }
        defer { save() }
        var failures = 0
        var index = 0
        while index < unknown.count, failures < 3, !Task.isCancelled {
            do {
                let cell = unknown[index]
                let name = try await geocode(cell)
                names?[cell] = .some(name)
                if let name, !Task.isCancelled { await onName(cell, name) }
                failures = 0
                index += 1
                if index % 25 == 0 { save() }
                if index < unknown.count { try await Task.sleep(for: pause) }
            } catch {
                failures += 1
                if failures < 3 { try? await Task.sleep(for: retryDelay) }
            }
        }
    }

    public static func appleGeocode(_ cell: MapCell) async throws -> String? {
        do {
            let location = CLLocation(latitude: cell.latitude, longitude: cell.longitude)
            guard let place = try await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
            return name(neighborhood: place.subLocality, city: place.locality, area: place.administrativeArea,
                        country: place.country, other: place.name)
        } catch let error as CLError where error.code == .geocodeFoundNoResult || error.code == .geocodeFoundPartialResult {
            return nil
        }
    }

    /// The two most specific parts, such as "Alfama, Lisbon" or "Grand Canyon, AZ".
    static func name(neighborhood: String?, city: String?, area: String?, country: String?, other: String?) -> String? {
        var parts: [String] = []
        for part in [neighborhood, city, area, country] {
            if let part, !part.isEmpty, !parts.contains(part) { parts.append(part) }
        }
        return parts.isEmpty ? other : parts.prefix(2).joined(separator: ", ")
    }

    private func load() {
        guard names == nil else { return }
        var loaded: [MapCell: String?] = [:]
        if let url, let data = try? Data(contentsOf: url), let entries = try? JSONDecoder().decode([Entry].self, from: data) {
            for entry in entries { loaded[entry.cell] = .some(entry.name) }
        }
        names = loaded
    }

    private func save() {
        guard let url, let names,
              let data = try? JSONEncoder().encode(names.map { Entry(cell: $0.key, name: $0.value) }) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
