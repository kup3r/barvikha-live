// SPDX-License-Identifier: AGPL-3.0-only

enum BarvikhaPauseShortcut: String, CaseIterable {
    case bank, vip

    var title: String {self == .bank ? "Банк" : "VIP"}
    var accessibilityHint: String {
        self == .bank ? "Открывает банковское меню сервера" : "Открывает меню VIP сервера"
    }

    func command(openedGeneration: UInt64,currentGeneration: UInt64,playable: Bool,uncovered: Bool)->String? {
        guard playable,uncovered,openedGeneration==currentGeneration else{return nil}
        return self == .bank ? "/bank" : "/vipmenu"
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
