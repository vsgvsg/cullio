import Foundation

/// A year, month or day of groups. Years contain months, months contain days, days contain groups.
public struct DateSection: Identifiable, Hashable, Sendable {
    public enum Level: Hashable, Sendable, CaseIterable { case year, month, day }

    /// The level matters: January 1 starts a year, a month and a day at the same instant.
    public struct ID: Hashable, Sendable {
        public let level: Level
        public let start: Date
    }

    public let id: ID
    public let children: [DateSection]
    /// Every group in this section, including those of its children.
    public let groups: [ShotGroup]

    /// Keeps the order of `groups`, which must be sorted by date.
    public static func years(of groups: [ShotGroup], calendar: Calendar = .current) -> [DateSection] {
        sections(of: groups, levels: Level.allCases[...], calendar: calendar)
    }

    /// The sections that contain `group`, outermost first.
    public static func path(to group: ShotGroup, calendar: Calendar = .current) -> [ID] {
        Level.allCases.map { id(of: group, level: $0, calendar: calendar) }
    }

    private static func sections(of groups: [ShotGroup], levels: ArraySlice<Level>, calendar: Calendar) -> [DateSection] {
        guard let level = levels.first else { return [] }
        var runs: [(id: ID, groups: [ShotGroup])] = []
        for group in groups {
            let id = id(of: group, level: level, calendar: calendar)
            if runs.last?.id == id { runs[runs.count - 1].groups.append(group) } else { runs.append((id, [group])) }
        }
        return runs.map {
            DateSection(id: $0.id, children: sections(of: $0.groups, levels: levels.dropFirst(), calendar: calendar),
                        groups: $0.groups)
        }
    }

    private static func id(of group: ShotGroup, level: Level, calendar: Calendar) -> ID {
        let component: Calendar.Component = switch level {
        case .year: .year
        case .month: .month
        case .day: .day
        }
        let date = group.shots[0].info.date
        return ID(level: level, start: calendar.dateInterval(of: component, for: date)?.start ?? date)
    }
}
