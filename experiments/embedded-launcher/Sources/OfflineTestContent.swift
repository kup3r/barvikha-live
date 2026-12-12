import Foundation

enum OfflineTestContent {
    static func installPedDefinition(in data: String, id: Int, replacement: String) throws -> String {
        guard replacement.rangeOfCharacter(from: .newlines) == nil,
              replacement.split(separator: ",", omittingEmptySubsequences: false).count >= 3,
              let replacementID = replacement.split(separator: ",", omittingEmptySubsequences: false).first,
              Int(replacementID.trimmingCharacters(in: .whitespaces)) == id else { throw ResourceError.unsafePath }
        var lines = data.components(separatedBy: .newlines)
        var sectionStart: Int?, sectionEnd: Int?
        var matches: [Int] = []
        var inside = false
        for (index, line) in lines.enumerated() {
            let content = (line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").trimmingCharacters(in: .whitespaces)
            if content.lowercased() == "peds" {
                guard sectionStart == nil else { throw LegacyTextureAdapter.Failure(message: "В файле моделей несколько секций peds") }
                sectionStart = index; inside = true; continue
            }
            if inside && content.lowercased() == "end" { sectionEnd = index; inside = false; continue }
            if inside, let first = content.split(separator: ",", omittingEmptySubsequences: false).first,
               Int(first.trimmingCharacters(in: .whitespaces)) == id { matches.append(index) }
        }
        guard sectionStart != nil, let end = sectionEnd, matches.count <= 1 else {
            throw LegacyTextureAdapter.Failure(message: "Некорректная секция peds для модели \(id): найдено записей \(matches.count)")
        }
        if let index = matches.first { lines[index] = replacement }
        else { lines.insert(replacement, at: end) }
        return lines.joined(separator: "\n")
    }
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
    static func installModelDefinitions(root: URL) throws {
        let vehicles = root.appendingPathComponent("data/vehicles.ide"), peds = root.appendingPathComponent("data/peds.ide")
        let vehicleSource = try String(contentsOf: root.appendingPathComponent("SAMP/vehicles.ide"), encoding: .utf8)
        let pedSource = try String(contentsOf: root.appendingPathComponent("SAMP/peds.ide"), encoding: .utf8)
        let divo = try definition(vehicleSource, id: 15145, newID: 411)
        guard divo.contains("bugattidivo") else { throw ResourceError.unsafePath }
        let skin = try definition(pedSource, id: 8, newID: 8)
        guard skin.contains("1chel_v_kepke") else { throw ResourceError.unsafePath }
        // Model 8 is absent from the stock ped table. Add it inside the peds
        // section, or replace its single existing row on a later launch.
        // Validate both tables before changing either working file.
        let updatedVehicles = try replaceDefinition(in: String(contentsOf: vehicles, encoding: .utf8), id: 411, replacement: divo)
        let updatedPeds = try installPedDefinition(in: String(contentsOf: peds, encoding: .utf8), id: 8, replacement: skin)
        try updatedVehicles.write(to: vehicles, atomically: true, encoding: .utf8)
        try updatedPeds.write(to: peds, atomically: true, encoding: .utf8)
    }
    static func restoreOnlineDefinitions(root: URL, baseline: URL) throws {
        let tables = try ["data/peds.ide", "data/vehicles.ide"].map { path in (path,try Data(contentsOf: baseline.appendingPathComponent(path))) }
        for (path,data) in tables { try data.write(to: root.appendingPathComponent(path), options: .atomic) }
    }
    static func install(root: URL, offlineOnly: Bool = true, baseline: URL? = nil, ownServer: Bool = false) throws {
        let fm = FileManager.default
        if offlineOnly || ownServer { try installModelDefinitions(root: root) }
        else if let baseline { try restoreOnlineDefinitions(root: root, baseline: baseline) }
        else { throw ResourceError.unsafePath }
        try JSONSerialization.data(withJSONObject: ["offlineOnly":offlineOnly], options: [.sortedKeys]).write(to: root.appendingPathComponent("barvikha-session.json"), options: .atomic)
        let scripts = root.appendingPathComponent("mods/AL Loader/scripts")
        let assets = root.appendingPathComponent("mods/AL Loader/barvikha-hud")
        try fm.createDirectory(at: scripts, withIntermediateDirectories: true)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        guard let script = Bundle.main.url(forResource: "barvikha_hud", withExtension: "lua") else { throw ResourceError.unsafePath }
        try Data(contentsOf: script).write(to: scripts.appendingPathComponent("barvikha_hud.lua"), options: .atomic)
        let libraries=root.appendingPathComponent("mods/AL Loader/lib")
        try fm.createDirectory(at:libraries,withIntermediateDirectories:true)
        guard let network=Bundle.main.url(forResource:"barvikha_network",withExtension:"lua") else {throw ResourceError.unsafePath}
        try Data(contentsOf:network).write(to:libraries.appendingPathComponent("barvikha_network.lua"),options:.atomic)
        guard let bundledAssets = Bundle.main.resourceURL?.appendingPathComponent("HUD"),
              fm.fileExists(atPath: bundledAssets.appendingPathComponent("radar_atlas.png").path) else { throw ResourceError.unsafePath }
        for input in try fm.contentsOfDirectory(at: bundledAssets, includingPropertiesForKeys: [.isRegularFileKey]) {
            guard try input.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            try Data(contentsOf: input).write(to: assets.appendingPathComponent(input.lastPathComponent), options: .atomic)
        }
        // The physical log reported ProggyClean fallback and absent native
        // fonts. Reuse the real cache fonts at the paths requested by this host.
        let fonts = root.appendingPathComponent("fonts")
        try fm.createDirectory(at: fonts, withIntermediateDirectories: true)
        for (source, target) in [("arial-b.ttf","arial_bold.ttf"),("sampaux3.ttf","sampaux3.ttf")] {
            try Data(contentsOf: root.appendingPathComponent("SAMP/fonts/\(source)")).write(to: fonts.appendingPathComponent(target), options: .atomic)
        }
        let report: [String: Any] = ["car":"bugattidivo", "originalCarID":15145, "offlineSlot":411, "skin":"1chel_v_kepke", "skinID":8,
                                   "HUD":"AL Loader script and native UIKit adapter", "offlineOnly":offlineOnly, "testModelOverridesInstalled":offlineOnly || ownServer, "contentProfile":ownServer ? "barvikha-foundation-v1" : "standard", "runtimeConfirmed":false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: root.appendingPathComponent("offline-test-content.json"), options: .atomic)
    }
}
