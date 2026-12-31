import Foundation

/// A year, month, day or place of groups, nested in that order. Places contain the groups.
public struct DateSection: Identifiable, Hashable, Sendable {
    public enum Level: String, Codable, Hashable, Sendable, CaseIterable { case year, month, day, place }

    /// The level matters: January 1 starts a year, a month and a day at the same instant.
    public struct ID: Codable, Hashable, Sendable {
        public let level: Level
        /// For a place, the start of its day.
        public let start: Date
        /// The map cell of the place's first group. Unlike the name, it doesn't change once a name is
        /// looked up, so the section and its rows keep their identity.
        public let place: String?
    }

    public let id: ID
    /// Only places have a name.
    public let name: String?
    public let children: [DateSection]
    /// Every group in this section, in display order.
    public let groups: [ShotGroup]

    /// Sections and groups appear in the order of `groups`, which must be sorted by date.
    /// Returning to a place later in the day adds to its section.
    public static func years(of groups: [ShotGroup], calendar: Calendar = .current,
                             place: (ShotGroup) -> String) -> [DateSection] {
        sections(of: groups, levels: Level.allCases[...], calendar: calendar, place: place)
    }

    /// The sections that contain a group, outermost first.
    public static func path(to groupID: ShotGroup.ID, in sections: [DateSection]) -> [ID] {
        guard let section = sections.first(where: { $0.groups.contains { $0.id == groupID } }) else { return [] }
        return [section.id] + path(to: groupID, in: section.children)
    }

    private static func sections(of groups: [ShotGroup], levels: ArraySlice<Level>, calendar: Calendar,
                                 place: (ShotGroup) -> String) -> [DateSection] {
        guard let level = levels.first else { return [] }
        let component: Calendar.Component = switch level {
        case .year: .year
        case .month: .month
        case .day, .place: .day
        }
        struct Key: Hashable {
            let start: Date
            let name: String?
        }
        var order: [Key] = []
        var members: [Key: [ShotGroup]] = [:]
        for group in groups {
            let date = group.shots[0].info.date
            let key = Key(start: calendar.dateInterval(of: component, for: date)?.start ?? date,
                          name: level == .place ? place(group) : nil)
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(group)
        }
        return order.map { key in
            let groups = members[key]!
            let children = sections(of: groups, levels: levels.dropFirst(), calendar: calendar, place: place)
            return DateSection(
                id: ID(level: level, start: key.start, place: level == .place ? groups[0].cell?.key ?? "none" : nil),
                name: key.name, children: children,
                groups: children.isEmpty ? groups : children.flatMap(\.groups)
            )
        }
    }
}
