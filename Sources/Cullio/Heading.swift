import CullioCore
import Foundation

/// "1 photo", "2 photos"
func counted(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

/// The window title for what is selected: the date, with the place and time below it.
struct Heading {
    var title: String
    var subtitle: String

    static let unknownPlace = "No Location"

    init(group: ShotGroup, place: String) {
        let date = group.shots[0].info.date
        title = date.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let time = date.formatted(date: .omitted, time: .shortened)
        subtitle = place == Self.unknownPlace ? time : "\(place), \(time)"
    }

    init(section: DateSection, place: (ShotGroup) -> String) {
        let start = section.id.start
        title = switch section.id.level {
        case .year: start.formatted(.dateTime.year())
        case .month: start.formatted(.dateTime.month(.wide).year())
        case .day, .place: start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        }
        var parts: [String] = []
        let places = Self.summary(of: section.groups.map(place))
        if !places.isEmpty { parts.append(places) }
        switch section.id.level {
        case .year, .month:
            parts.append(counted(section.groups.count, "group"))
        case .day, .place:
            let dates = section.groups.flatMap { $0.shots.map(\.info.date) }
            let times = [dates.min()!, dates.max()!].map { $0.formatted(date: .omitted, time: .shortened) }
            parts.append(times[0] == times[1] ? times[0] : "\(times[0]) – \(times[1])")
        }
        subtitle = parts.joined(separator: ", ")
    }

    /// "Lisbon", "Lisbon and Paris", or "Lisbon and 3 more places".
    private static func summary(of places: [String]) -> String {
        var unique: [String] = []
        for place in places where place != unknownPlace && !unique.contains(place) { unique.append(place) }
        guard unique.count > 2 else { return unique.joined(separator: " and ") }
        return "\(unique[0]) and \(unique.count - 1) more places"
    }
}
