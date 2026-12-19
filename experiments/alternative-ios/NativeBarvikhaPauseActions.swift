// SPDX-License-Identifier: AGPL-3.0-only

enum BarvikhaPauseShortcut: String, CaseIterable {
    case bank, vip, quests, journal, help

    static let profilePair:[Self]=[.bank,.vip]
    var title:String {
        switch self {
        case .bank:return "Банк"
        case .vip:return "VIP"
        case .quests:return "Задания"
        case .journal:return "Куда дальше?"
        case .help:return "Справка сервера"
        }
    }
    var accessibilityHint:String {
        switch self {
        case .bank:return "Открывает банковское меню сервера"
        case .vip:return "Открывает меню VIP сервера"
        case .quests:return "Открывает серверный список заданий и прогресс"
        case .journal:return "Открывает серверный журнал дел: работа, первые шаги и GPS"
        case .help:return "Открывает обычную справку сервера"
        }
    }

    func command(openedGeneration:UInt64,currentGeneration:UInt64,playable:Bool,uncovered:Bool)->String? {
        guard playable,uncovered,openedGeneration==currentGeneration else{return nil}
        switch self {
        case .bank:return "/bank"
        case .vip:return "/vipmenu"
        case .quests:return "/quests"
        case .journal:return "/journal"
        case .help:return "/help"
        }
    }
}

/// Ignore repeated taps while UIKit is closing a pause panel.
struct BarvikhaPauseTransition {
    private(set) var finishing=false
    mutating func begin()->Bool {
        guard !finishing else{return false}
        finishing=true;return true
    }
}
