import Foundation

/// A year, month, day or place of groups, nested in that order. Places contain the groups.
public struct DateSection: Identifiable, Hashable, Sendable {
    public enum Level: String, Codable, Hashable, Sendable, CaseIterable { case year, month, day, place }

    /// The level matters: January 1 starts a year, a month and a day at the same instant.
    public struct ID: Codable, Hashable, Sendable {
        public let level: Level
        /// For a place, the start of its day.
        public let start: Date
        public let place: String?
    }

    public let id: ID
    public let children: [DateSection]
    /// Every group in this section, in display order.
    public let groups: [ShotGroup]

    /// Sections and groups appear in the order of `groups`, which must be sorted by date.
    /// Returning to a place later in the day adds to its section.
    public static func years(of groups: [ShotGroup], calendar: Calendar = .current,
                             place: (ShotGroup) -> String) -> [DateSection] {
        sections(of: groups, levels: Level.allCases[...], calendar: calendar, place: place)
    }

    /// The sections that contain `group`, outermost first.
    public static func path(to group: ShotGroup, calendar: Calendar = .current, place: (ShotGroup) -> String) -> [ID] {
        Level.allCases.map { id(of: group, level: $0, calendar: calendar, place: place) }
    }

    private static func sections(of groups: [ShotGroup], levels: ArraySlice<Level>, calendar: Calendar,
                                 place: (ShotGroup) -> String) -> [DateSection] {
        guard let level = levels.first else { return [] }
        var order: [ID] = []
        var members: [ID: [ShotGroup]] = [:]
        for group in groups {
            let id = id(of: group, level: level, calendar: calendar, place: place)
            if members[id] == nil { order.append(id) }
            members[id, default: []].append(group)
        }
        return order.map { id in
            let children = sections(of: members[id]!, levels: levels.dropFirst(), calendar: calendar, place: place)
            return DateSection(id: id, children: children,
                               groups: children.isEmpty ? members[id]! : children.flatMap(\.groups))
        }
    }

    private static func id(of group: ShotGroup, level: Level, calendar: Calendar, place: (ShotGroup) -> String) -> ID {
        let component: Calendar.Component = switch level {
        case .year: .year
        case .month: .month
        case .day, .place: .day
        }
        let date = group.shots[0].info.date
        return ID(level: level, start: calendar.dateInterval(of: component, for: date)?.start ?? date,
                  place: level == .place ? place(group) : nil)
    }
}
