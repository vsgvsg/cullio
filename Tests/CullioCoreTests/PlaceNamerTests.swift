import Foundation
import Testing
@testable import CullioCore

/// Uses a fake geocoder; nothing here goes online.
@Suite struct PlaceNamerTests {
    private actor Log {
        var asked: [MapCell] = []
        var named: [String] = []
        func ask(_ cell: MapCell) -> Int { asked.append(cell); return asked.count }
        func add(_ name: String) { named.append(name) }
    }

    private let lisbon = MapCell(latitude: 38.7112, longitude: -9.1391)
    private let ocean = MapCell(latitude: 30, longitude: -40)

    @Test func asksOncePerCellAndRemembersOnDisk() async {
        let url = FileManager.default.temporaryDirectory.appending(path: "cullio-places-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let log = Log(), lisbon = lisbon
        for _ in 0..<2 {
            let namer = PlaceNamer(url: url, pause: .zero, retryDelay: .zero) { cell in
                _ = await log.ask(cell)
                return cell == lisbon ? "Lisbon" : nil
            }
            await namer.resolve([lisbon, ocean, lisbon]) { _, name in await log.add(name) }
        }
        #expect(await log.asked == [lisbon, ocean])
        #expect(await log.named == ["Lisbon", "Lisbon"])
    }

    @Test func retriesThenGivesUp() async {
        let log = Log()
        let flaky = PlaceNamer(url: nil, pause: .zero, retryDelay: .zero) { cell in
            if await log.ask(cell) < 3 { throw URLError(.notConnectedToInternet) }
            return "Lisbon"
        }
        await flaky.resolve([lisbon]) { _, name in await log.add(name) }
        #expect(await log.named == ["Lisbon"])

        let offlineLog = Log()
        let offline = PlaceNamer(url: nil, pause: .zero, retryDelay: .zero) { cell in
            _ = await offlineLog.ask(cell)
            throw URLError(.notConnectedToInternet)
        }
        await offline.resolve([lisbon, ocean]) { _, _ in }
        #expect(await offlineLog.asked.count == 3)
    }

    @Test func roundsCoordinates() {
        #expect(MapCell(latitude: 38.7112, longitude: -9.1391) == MapCell(latitude: 38.7095, longitude: -9.1405))
        #expect(abs(lisbon.latitude - 38.71) < 1e-9)
        #expect(abs(lisbon.longitude + 9.14) < 1e-9)
    }

    @Test func picksTheTwoMostSpecificParts() {
        #expect(PlaceNamer.name(neighborhood: "Alfama", city: "Lisbon", area: "Lisbon", country: "Portugal", other: nil) == "Alfama, Lisbon")
        #expect(PlaceNamer.name(neighborhood: nil, city: "Lisbon", area: "Lisbon", country: "Portugal", other: nil) == "Lisbon, Portugal")
        #expect(PlaceNamer.name(neighborhood: nil, city: nil, area: nil, country: nil, other: "Atlantic") == "Atlantic")
    }
}
