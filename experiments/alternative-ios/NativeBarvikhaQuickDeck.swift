// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Menu-only allowlist. Preference identifiers are deliberately not commands.
enum BarvikhaDeckEntry: String, CaseIterable {
    case city, jobs, taxi, landmarks, classifieds, polls, garage, journal, documents

    var card: (title: String, symbol: String, command: String) {
        switch self {
        case .city: return ("Город", "building.2", "/city")
        case .jobs: return ("Биржа труда", "briefcase", "/jobs")
        case .taxi: return ("Служба такси", "car.side", "/taxi")
        case .landmarks: return ("Места города", "mappin.and.ellipse", "/landmarks")
        case .classifieds: return ("Доска объявлений", "list.bullet.rectangle", "/ads")
        case .polls: return ("Городские опросы", "chart.bar", "/poll")
        case .garage: return ("Мой гараж", "car.2", "/mycars")
        case .journal: return ("Журнал дел", "book", "/journal")
        case .documents: return ("Мои документы", "person.text.rectangle", "/docs")
        }
    }
}

struct BarvikhaQuickDeck {
    static let key = "barvikha.quickDeck.pins.v1"
    static let limit = 4
    static let initial: [BarvikhaDeckEntry] = [.jobs, .taxi, .city]
    private(set) var pins: [BarvikhaDeckEntry]
    enum Change: Equatable { case added, removed, full }

    init(in defaults: UserDefaults = .standard) {
        guard let raw = defaults.array(forKey: Self.key) else { pins = Self.initial; return }
        pins = []
        for case let id as String in raw {
            guard let entry = BarvikhaDeckEntry(rawValue: id), !pins.contains(entry) else { continue }
            pins.append(entry)
            if pins.count == Self.limit { break }
        }
    }

    @discardableResult mutating func toggle(_ entry: BarvikhaDeckEntry, in defaults: UserDefaults = .standard) -> Change {
        let result: Change
        if let index = pins.firstIndex(of: entry) { pins.remove(at: index); result = .removed }
        else if pins.count == Self.limit { return .full }
        else { pins.append(entry); result = .added }
        defaults.set(pins.map(\.rawValue), forKey: Self.key)
        return result
    }
}
