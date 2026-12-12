import Foundation

enum OfflineTestContent {
    static func replaceDefinition(in data: String, id: Int, replacement: String) throws -> String {
        var replaced = 0
        let lines = data.components(separatedBy: .newlines).map { line -> String in
            guard line.split(separator: ",", omittingEmptySubsequences: false).first?.trimmingCharacters(in: .whitespaces) == String(id) else { return line }
            replaced += 1; return replacement
        }
        guard replaced == 1 else { throw LegacyTextureAdapter.Failure(message: "Не найдена единственная запись модели \(id)") }
        return lines.joined(separator: "\n")
    }
    static func definition(_ data: String, id: Int, newID: Int) throws -> String {
        let matches = data.components(separatedBy: .newlines).filter { $0.split(separator: ",", omittingEmptySubsequences: false).first?.trimmingCharacters(in: .whitespaces) == String(id) }
        guard matches.count == 1, let comma = matches[0].firstIndex(of: ",") else { throw ResourceError.unsafePath }
        return String(newID)+String(matches[0][comma...])
    }
    static func install(root: URL) throws {
        let fm = FileManager.default
        let vehicles = root.appendingPathComponent("data/vehicles.ide"), peds = root.appendingPathComponent("data/peds.ide")
        let vehicleSource = try String(contentsOf: root.appendingPathComponent("SAMP/vehicles.ide"), encoding: .utf8)
        let pedSource = try String(contentsOf: root.appendingPathComponent("SAMP/peds.ide"), encoding: .utf8)
        let divo = try definition(vehicleSource, id: 15145, newID: 411)
        guard divo.contains("bugattidivo") else { throw ResourceError.unsafePath }
        let skin = try definition(pedSource, id: 8, newID: 8)
        guard skin.contains("1chel_v_kepke") else { throw ResourceError.unsafePath }
        try replaceDefinition(in: String(contentsOf: vehicles, encoding: .utf8), id: 411, replacement: divo).write(to: vehicles, atomically: true, encoding: .utf8)
        try replaceDefinition(in: String(contentsOf: peds, encoding: .utf8), id: 8, replacement: skin).write(to: peds, atomically: true, encoding: .utf8)
        let scripts = root.appendingPathComponent("mods/AL Loader/scripts")
        let assets = root.appendingPathComponent("mods/AL Loader/barvikha-hud")
        try fm.createDirectory(at: scripts, withIntermediateDirectories: true)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        guard let script = Bundle.main.url(forResource: "barvikha_hud", withExtension: "lua") else { throw ResourceError.unsafePath }
        try Data(contentsOf: script).write(to: scripts.appendingPathComponent("barvikha_hud.lua"), options: .atomic)
        for name in ["armoricon", "global_wallet_icon", "s_turn_left", "s_turn_right"] {
            guard let input = Bundle.main.url(forResource: name, withExtension: "png") else { throw ResourceError.unsafePath }
            try Data(contentsOf: input).write(to: assets.appendingPathComponent(name+".png"), options: .atomic)
        }
        let report: [String: Any] = ["car":"bugattidivo", "originalCarID":15145, "offlineSlot":411, "skin":"1chel_v_kepke", "skinID":8,
                                   "HUD":"AL Loader script", "runtimeConfirmed":false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: root.appendingPathComponent("offline-test-content.json"), options: .atomic)
    }
}
