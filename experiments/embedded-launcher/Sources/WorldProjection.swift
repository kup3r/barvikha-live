import Foundation

enum WorldProjection {
    static func apply(source: URL, root: URL) throws {
        let fm = FileManager.default
        let aliases = [
            "models/game.img":"texdb/gta3.img", "models/gta3.img":"texdb/gta3.img",
            "models/interiors.img":"texdb/gta_int.img", "models/gta_int.img":"texdb/gta_int.img",
            "models/multiplayer.img":"texdb/samp.img", "models/multiplayer_col.img":"texdb/SAMPCOL.img",
            "models/clothes.img":"texdb/player.img", "models/player.img":"texdb/player.img",
            "models/anim.img":"anim/anim.img", "models/cuts.img":"anim/cuts.img",
            "models/carrec.img":"data/paths/carrec.img", "models/script.img":"data/script/script.img",
            "models/multiplayer_script.img":"SAMP/script.img"
        ]
        for (destination, origin) in aliases {
            let input = try GameResourceInstaller.safeURL(root: source, path: origin)
            let output = try GameResourceInstaller.safeURL(root: root, path: destination)
            try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
            try NativeProjection.independentCopy(input, to: output)
        }
        // The old Android loader tolerated upper-case/backslash references.
        // Resolve each real file against the projected tree before launch.
        var index: [String: String] = [:]
        let enumeration = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])!
        for case let file as URL in enumeration {
            if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                let relative = String(file.path.dropFirst(root.path.count + 1))
                index[relative.lowercased()] = relative
            }
        }
        let directives: Set<String> = ["IDE","IPL","IMG","COLFILE","MODELFILE","TEXDICTION"]
        var resolved: [[String: String]] = []
        for config in ["data/default.dat", "data/gta.dat"] {
            let location = root.appendingPathComponent(config)
            guard fm.fileExists(atPath: location.path) else { continue }
            let original = try String(contentsOf: location, encoding: .utf8)
            var rewritten: [String] = []
            for line in original.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") { rewritten.append(line); continue }
                var parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
                guard let command = parts.first, directives.contains(command.uppercased()), parts.count >= 2 else { rewritten.append(line); continue }
                let requested = parts.last!.replacingOccurrences(of: "\\", with: "/")
                guard let actual = index[requested.lowercased()] else {
                    throw LegacyTextureAdapter.Failure(message: "В кэше не найден файл карты: \(requested)")
                }
                parts[parts.count-1] = actual
                rewritten.append(parts.joined(separator: " "))
                resolved.append(["config":config,"requested":requested,"resolved":actual])
            }
            try rewritten.joined(separator: "\n").write(to: location, atomically: true, encoding: .utf8)
        }
        let report: [String: Any] = ["aliases":aliases,"resolvedReferences":resolved,"gameplayConfirmed":false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: root.appendingPathComponent("world-paths.json"), options: .atomic)
    }
}
