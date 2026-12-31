import AppKit
import CullioCore
import Foundation
import SwiftUI

enum ScanRange: String, Codable, CaseIterable, Identifiable {
    case month = "Last 30 Days", year = "Last Year", all = "All Photos"
    var id: Self { self }
    var since: Date? {
        switch self {
        case .month: Calendar.current.date(byAdding: .day, value: -30, to: .now)
        case .year: Calendar.current.date(byAdding: .year, value: -1, to: .now)
        case .all: nil
        }
    }
}

enum Similarity: String, Codable, CaseIterable, Identifiable {
    case strict = "Nearly Identical", normal = "Similar", loose = "Loosely Similar"
    var id: Self { self }
    var threshold: Double {
        switch self {
        case .strict: 0.15
        case .normal: 0.18
        case .loose: 0.4
        }
    }
}

enum SidebarItem: Hashable {
    case section(DateSection.ID)
    case group(ShotGroup.ID)
}

/// A group as the user saw it.
struct OpenedGroup: Codable, Equatable {
    let photos: [ShotInfo]
    let keepers: Set<ShotInfo.ID>

    init(_ group: ShotGroup) {
        photos = group.shots.map(\.info)
        keepers = group.keepers
    }
}

@MainActor @Observable
final class LibraryModel {
    enum Phase: Equatable {
        case welcome, waitingForAccess, denied
        case scanning(done: Int, total: Int)
        case results
    }

    let source: any PhotoSource
    private let scanner: LibraryScanner
    private let placeNamer: PlaceNamer
    private var placeTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var rescanTask: Task<Void, Never>?
    /// Nil when sessions aren't saved, as for a demo folder.
    private let sessionURL: URL?
    private var saveTask: Task<Void, Never>?
    private var hasStarted = false

    var phase = Phase.welcome
    // Changing any of these scans again. Finished analyses are cached, so that is usually quick.
    var range = ScanRange.month { didSet { if range != oldValue { settingChanged() } } }
    /// Seconds.
    var window: TimeInterval = 60 { didSet { if window != oldValue { settingChanged() } } }
    var similarity = Similarity.normal { didSet { if similarity != oldValue { settingChanged() } } }
    var includeDocuments = false { didSet { if includeDocuments != oldValue { settingChanged() } } }

    /// Whether there are results to show, even if a new scan is running.
    private(set) var hasScanned = false
    private(set) var groups: [ShotGroup] = [] {
        didSet {
            sortedYears = nil
            saveSoon()
            noteOpened()
        }
    }
    /// Outlasts `groups`, which every scan replaces.
    private var decisions = Decisions()
    /// Every group that was shown side by side. An overview shows only one photo of each, so that doesn't count.
    @ObservationIgnored private var opened: [ShotGroup.ID: OpenedGroup] = [:]
    /// The other sections in the sidebar are collapsed. Not saved, so every launch starts with only the years.
    var expanded: Set<DateSection.ID> = []
    private var placeNames: [MapCell: String] = [:] { didSet { sortedYears = nil } }
    /// Goes up with every finished scan, so that views load their pictures again.
    private(set) var scanCount = 0
    var photoCount = 0
    var skippedCount = 0
    var selection: SidebarItem? {
        didSet {
            guard selection != oldValue else { return }
            saveSoon()
            resetCandidate()
            noteOpened()
        }
    }
    /// The shot compared with the best one.
    var candidateID: ShotInfo.ID?
    var isZoomed = false
    /// The arrow keys then move the slider instead of changing the shot.
    @ObservationIgnored var isSliderFocused = false
    var zoomAnchor = UnitPoint.center

    var isDeleting = false
    var message: String?

    convenience init() {
        if let folder = ProcessInfo.processInfo.environment["CULLIO_FOLDER"] {
            self.init(source: FolderSource(folder: URL(filePath: folder)))
            range = .all
        } else {
            self.init(source: PhotosLibrarySource(), sessionURL: Session.defaultURL,
                      cache: AnalysisCache(url: AnalysisCache.defaultURL), placeNamer: PlaceNamer(url: PlaceNamer.defaultURL))
        }
    }

    /// Saves nothing by default.
    init(source: any PhotoSource, sessionURL: URL? = nil, cache: AnalysisCache = AnalysisCache(url: nil),
         placeNamer: PlaceNamer = PlaceNamer(url: nil)) {
        self.source = source
        self.sessionURL = sessionURL
        self.placeNamer = placeNamer
        scanner = LibraryScanner(source: source, cache: cache)
    }

    // MARK: Session

    /// Brings back the last session and looks for changes. Only a first launch waits for the user to start a scan.
    func start() {
        guard !hasStarted else { return }
        restoreSession()
        hasStarted = true
        ReviewAction.installKeyMonitor(for: self)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
        guard source.hasAccess || hasScanned else { return }
        Task {
            // macOS forgets the permission when an ad hoc signed app is rebuilt.
            if !source.hasAccess {
                phase = .waitingForAccess
                guard await source.requestAccess() else { phase = .denied; return }
            }
            if hasScanned { phase = .results }
            namePlaces()
            scan()
        }
    }

    func restoreSession() {
        guard let sessionURL else { return }
        let session: Session
        do {
            guard let saved = try Session.load(from: sessionURL) else { return }
            session = saved
        } catch {
            // The next save would overwrite it.
            let backup = Session.setAside(sessionURL)
            message = "Your last session couldn't be read, so Cullio is starting over."
                + (backup.map { " The old file was kept as \($0.lastPathComponent)." } ?? "")
            return
        }
        range = session.range
        window = session.window
        similarity = session.similarity
        includeDocuments = session.includeDocuments
        opened = session.opened ?? [:]
        groups = session.groups
        decisions = session.decisions ?? Decisions(madeIn: session.groups)
        photoCount = session.photoCount
        skippedCount = session.skippedCount
        selection = session.selectedSection.map(SidebarItem.section) ?? session.selection.map(SidebarItem.group)
        hasScanned = session.hasScanned
    }

    /// Saves within a second, so a run of changes is written once.
    private func saveSoon() {
        guard hasStarted, sessionURL != nil, saveTask == nil else { return }
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1))
            save()
        }
    }

    func save() {
        saveTask = nil
        guard let sessionURL else { return }
        // If this fails, the next launch falls back to the previous session.
        var selectedID: ShotGroup.ID?
        var sectionID: DateSection.ID?
        switch selection {
        case .group(let id): selectedID = id
        case .section(let id): sectionID = id
        case nil: break
        }
        try? Session(range: range, window: window, similarity: similarity, includeDocuments: includeDocuments,
                     hasScanned: hasScanned, groups: groups, photoCount: photoCount, skippedCount: skippedCount,
                     selection: selectedID, selectedSection: sectionID,
                     decisions: decisions, opened: opened).save(to: sessionURL)
    }

    // MARK: Scanning

    /// Scans once the settings have been left alone for a moment, so dragging the slider scans once.
    private func settingChanged() {
        saveSoon()
        guard hasScanned, hasStarted else { return }
        rescanTask?.cancel()
        rescanTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { scan() }
        }
    }

    var showsResults: Bool { hasScanned && (phase == .results || isScanning) }
    var isScanning: Bool { if case .scanning = phase { true } else { false } }

    func scan() {
        guard !isDeleting else { return }
        rescanTask?.cancel()
        scanTask?.cancel()
        phase = .scanning(done: 0, total: 0)
        let options = ScanOptions(since: range.since, window: window, threshold: similarity.threshold,
                                  includeDocuments: includeDocuments)
        scanTask = Task {
            guard await source.requestAccess() else {
                if !Task.isCancelled { phase = .denied }
                return
            }
            do {
                let result = try await scanner.scan(options) { done, total in
                    await self.report(done: done, total: total)
                }
                guard !Task.isCancelled else { return }
                show(result)
            } catch {
                // A cancelled scan was either replaced or already put back by `cancelScan`.
                guard !Task.isCancelled else { return }
                phase = hasScanned ? .results : .welcome
                message = "The scan failed: \(error.localizedDescription)"
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        phase = hasScanned ? .results : .welcome
    }

    private func report(done: Int, total: Int) {
        if !Task.isCancelled { phase = .scanning(done: done, total: total) }
    }

    private func show(_ result: ScanResult) {
        groups = result.groups.map(decisions.applied)
        hasScanned = true
        scanCount += 1
        photoCount = result.photoCount
        skippedCount = result.skippedCount
        phase = .results
        namePlaces()
        selectSomething()
        resetCandidate()
    }

    // MARK: Places

    /// The groups as the sidebar shows them. Views read this several times per update, and sorting takes a while.
    var years: [DateSection] {
        // Read even when there is nothing to sort, so that views keep observing both.
        let (groups, _) = (groups, placeNames)
        if let sortedYears { return sortedYears }
        let years = DateSection.years(of: groups, place: placeLabel)
        sortedYears = years
        return years
    }
    @ObservationIgnored private var sortedYears: [DateSection]?

    private func placeLabel(_ group: ShotGroup) -> String {
        guard let cell = group.cell else { return Heading.unknownPlace }
        return placeNames[cell] ?? cell.label
    }

    private func namePlaces() {
        placeTask?.cancel()
        let cells = groups.compactMap(\.cell).filter { placeNames[$0] == nil }
        guard !cells.isEmpty else { return }
        placeTask = Task {
            await placeNamer.resolve(cells) { cell, name in await self.setName(name, for: cell) }
        }
    }

    private func setName(_ name: String, for cell: MapCell) {
        placeNames[cell] = name
        // Two areas with the same name become one section, which may have been the selected one.
        selectSomething()
    }

    // MARK: Reviewing

    var selectedGroup: ShotGroup? {
        guard case .group(let id) = selection else { return nil }
        return groups.first { $0.id == id }
    }

    var selectedSection: DateSection? {
        guard case .section(let id) = selection else { return nil }
        var level = years
        while !level.isEmpty {
            if let match = level.first(where: { $0.id == id }) { return match }
            level = level.flatMap(\.children)
        }
        return nil
    }

    var canReview: Bool { selectedGroup != nil && phase == .results && message == nil && !isDeleting }

    var heading: Heading? {
        if let selectedGroup { return Heading(group: selectedGroup, place: placeLabel(selectedGroup)) }
        return selectedSection.map { Heading(section: $0, place: placeLabel) }
    }

    /// Selects a group and opens the sidebar down to it.
    func open(_ id: ShotGroup.ID) {
        selection = .group(id)
        expanded.formUnion(DateSection.path(to: id, in: years))
    }

    /// Falls back to the first group when the selected item is gone.
    private func selectSomething() {
        guard selectedGroup == nil, selectedSection == nil else { return }
        guard let first = groups.first else { selection = nil; return }
        // At launch the sidebar stays collapsed.
        if expanded.isEmpty { selection = .group(first.id) } else { open(first.id) }
    }

    var candidate: ScoredShot? { selectedGroup?.shots.first { $0.id == candidateID } }

    private func resetCandidate() {
        guard let group = selectedGroup else { candidateID = nil; return }
        candidateID = group.shots.filter { $0.id != group.bestID }.max { $0.score.total < $1.score.total }?.id
        isZoomed = false
    }

    func moveCandidate(by step: Int) {
        guard let group = selectedGroup else { return }
        let others = group.shots.filter { $0.id != group.bestID }
        guard let index = others.firstIndex(where: { $0.id == candidateID }) else { return }
        candidateID = others[(index + step + others.count) % others.count].id
    }

    func toggleKeep(_ id: ShotInfo.ID?) {
        guard let id else { return }
        update { group in
            if !group.toggleKeep(id) { message = "To delete every photo in this group, choose Reject All." }
        }
    }

    func makeBest(_ id: ShotInfo.ID?) {
        guard let id, let previous = selectedGroup?.bestID, previous != id else { return }
        update { $0.makeBest(id) }
        candidateID = previous
    }

    func toggleRejectAll() {
        update { group in
            if group.isRejected { group.undoRejectAll() } else { group.rejectAll() }
        }
    }

    /// Approves the selected group and moves on, or takes the approval back.
    func toggleApproval() {
        guard let group = selectedGroup else { return }
        update { $0.setApproved(!group.isApproved) }
        if !group.isApproved { selectNextPending() }
    }

    private func noteOpened() {
        if let group = selectedGroup { opened[group.id] = OpenedGroup(group) }
    }

    /// Leaves out groups the user hasn't opened, or that have changed since. About one in eight has a
    /// different shot in it, which would be deleted unseen.
    func approveOpened() {
        var approved = 0, skipped = 0
        groups = groups.map { group in
            if group.isApproved { return group }
            guard opened[group.id] == OpenedGroup(group) else { skipped += 1; return group }
            var group = group
            group.setApproved(true)
            decisions.remember(group)
            approved += 1
            return group
        }
        if skipped > 0 {
            message = "Approved \(counted(approved, "group")). \(counted(skipped, "group")) "
                + (skipped == 1 ? "was skipped, because you haven't opened it yet."
                                : "were skipped, because you haven't opened them yet.")
        }
    }

    private func update(_ change: (inout ShotGroup) -> Void) {
        guard !isDeleting, let id = selectedGroup?.id,
              let index = groups.firstIndex(where: { $0.id == id }) else { return }
        var group = groups[index]
        change(&group)
        if group != groups[index] {
            decisions.remember(group)
            groups[index] = group
        }
        if groups[index].bestID == candidateID { resetCandidate() }
    }

    private func selectNextPending() {
        let groups = years.flatMap(\.groups)
        guard let id = selectedGroup?.id, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        if let next = (groups[(index + 1)...] + groups[..<index]).first(where: { !$0.isApproved }) {
            open(next.id)
        }
    }

    // MARK: Deleting

    var approvedRejectCount: Int { groups.filter(\.isApproved).reduce(0) { $0 + $1.rejects.count } }

    func deleteApproved() {
        guard !isDeleting, !isScanning else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            let approved = groups.filter(\.isApproved)
            // The library may have changed since the scan, so look again right before deleting.
            let plan = DeletionPlan(groups: approved, current: await source.current(approved.flatMap { $0.shots.map(\.id) }))
            let ids = plan.ids
            guard !ids.isEmpty else {
                message = "Nothing was deleted, because the library has changed. Scan again to refresh."
                return
            }
            do {
                guard try await source.delete(ids) else { return }
                let gone = Set(ids)
                decisions.forget(gone)
                photoCount -= gone.count
                // What the user kept stays in the list as long as there is something to compare, as after a scan.
                // Skipped groups stay as they are.
                groups = groups.compactMap { group in
                    group.shots.contains { gone.contains($0.id) } ? group.removing(gone).map(decisions.applied) : group
                }
                selectSomething()
                resetCandidate()
                message = "Deleted \(counted(ids.count, "photo"))."
                    + (source is PhotosLibrarySource ? " You can restore them from Recently Deleted in Photos for about 30 days." : "")
                if plan.skippedGroups > 0 {
                    message! += " \(plan.skippedGroups) approved \(plan.skippedGroups == 1 ? "group was" : "groups were")"
                        + " skipped, because the photos changed since the scan. Scan again to refresh."
                }
            } catch {
                message = "The photos could not be deleted: \(error.localizedDescription)"
            }
        }
    }
}
