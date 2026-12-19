// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum CheckQuickDeck {
    static func main() {
        precondition(CommandLine.arguments.count == 3)
        let suite = CommandLine.arguments[2]
        guard let prefs = UserDefaults(suiteName: suite) else { fatalError("missing isolated defaults") }
        var checks = 0
        func check(_ passed: Bool, _ what: String) { precondition(passed, what); checks += 1 }
        switch CommandLine.arguments[1] {
        case "write":
            prefs.removePersistentDomain(forName: suite)
            let cards = BarvikhaDeckEntry.allCases
            check(Set(cards.map { $0.card.command }) == Set(["/jobs","/taxi","/city","/landmarks","/ads","/poll","/mycars","/journal","/docs"]), "only menu routes")
            check(cards.count == 9 && Set(cards.map(\.rawValue)).count == cards.count, "distinct fixed keys")
            check(cards.allSatisfy { !$0.rawValue.hasPrefix("/") && !$0.card.command.contains(" ") && !$0.card.title.isEmpty }, "no draft, parameters, or blank title")
            var deck = BarvikhaQuickDeck(in: prefs)
            check(deck.pins == [.jobs,.taxi,.city], "defaults")
            check(deck.toggle(.garage, in:prefs) == .added, "fourth")
            check(deck.toggle(.polls, in:prefs) == .full && deck.pins == [.jobs,.taxi,.city,.garage], "fifth must not evict another pin")
            check(deck.toggle(.taxi, in:prefs) == .removed, "remove")
            check(deck.toggle(.polls, in:prefs) == .added && deck.pins == [.jobs,.city,.garage,.polls], "add at end after removal")
            for entry in deck.pins { _ = deck.toggle(entry, in:prefs) }
            check(BarvikhaQuickDeck(in:prefs).pins.isEmpty, "empty layout is intentional")
            prefs.set([42,"/alogin secret","taxi","taxi","/transfer 12 100","bogus","city","jobs","garage","polls"] as [Any],forKey:BarvikhaQuickDeck.key)
            var filtered = BarvikhaQuickDeck(in:prefs)
            check(filtered.pins == [.taxi,.city,.jobs,.garage], "unknown, duplicate, excess and nonstring settings are never commands")
            check(filtered.toggle(.city,in:prefs) == .removed && filtered.toggle(.documents,in:prefs) == .added, "edit filtered list")
            let stored = prefs.persistentDomain(forName: suite)
            check(stored?.count == 1 && stored?[BarvikhaQuickDeck.key] as? [String] == ["taxi","jobs","garage","documents"], "only allowlisted IDs persisted")
            check(prefs.synchronize(), "flush private test suite")
        case "read":
            check(BarvikhaQuickDeck(in:prefs).pins == [.taxi,.jobs,.garage,.documents], "fresh process restores customized order")
            prefs.set(5,forKey:BarvikhaQuickDeck.key)
            check(BarvikhaQuickDeck(in:prefs).pins == BarvikhaQuickDeck.initial, "malformed preference")
            prefs.removePersistentDomain(forName:suite)
            var transition = BarvikhaPauseTransition()
            check(transition.begin() && !transition.begin(), "one dismissal, one selected command")
        default: fatalError("unknown phase")
        }
        print("Quick deck \(CommandLine.arguments[1]): \(checks) checks passed")
    }
}
