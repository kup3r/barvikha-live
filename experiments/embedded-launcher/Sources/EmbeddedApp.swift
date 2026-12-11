import SwiftUI
import Darwin

@main struct EmbeddedLauncherApp: App {
    @StateObject private var model = LauncherModel()
    @StateObject private var client = EmbeddedClient()
    var body: some Scene {
        WindowGroup {
            LauncherView(model: model, nativePlay: { client.launch(model) }).preferredColorScheme(.dark)
        }
    }
}

@MainActor final class EmbeddedClient: ObservableObject {
    private var preparing = false
    private var started = false
    func launch(_ model: LauncherModel) -> Bool {
        guard let receipt = model.installedResources, receipt.complete else { return false }
        guard !preparing, !started else { return true }
        preparing = true; model.resourceBusy = true
        model.resourceStatus = "Подготовка файлов встроенного движка…"
        let source = model.resourceRoot.appendingPathComponent(receipt.directory)
        let work = model.resourceRoot.appendingPathComponent("NativeExperiment")
        let name = LauncherValidation.validNickname(model.nickname) ? model.nickname : "Kuper_Test"
        Task {
            defer { preparing = false; model.resourceBusy = false }
            do {
                let root = try await Task.detached(priority: .utility) {
                    let projected = try NativeProjection.prepare(receipt, source: source, work: work)
                    try LegacyTextureAdapter.prepare(root: projected)
                    return projected
                }.value
                let result = NativeGameBridge.startOffline(atRoot: root.path, nickname: name)
                if result["started"] as? Bool == true {
                    started = true
                    model.resourceStatus = "Запрос offline-запуска принят. Игровой мир проверяется отдельно."
                } else {
                    model.resourceStatus = "Встроенный движок загружен, но кэш ещё требует адаптации."
                    model.alert = "Экспериментальный клиент пока не запустил игру.\n\(result["error"] ?? "Неизвестный результат")\n\nОнлайн-подключение в этой сборке не выполняется."
                }
            } catch { model.resourceStatus = error.localizedDescription; model.alert = error.localizedDescription }
        }
        return true
    }
}

enum NativeProjection {
    static func prepare(_ receipt: ResourceReceipt, source: URL, work: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        for old in try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil) where old.lastPathComponent.hasPrefix("job-") {
            guard old.deletingLastPathComponent().standardizedFileURL == work.standardizedFileURL else { throw ResourceError.unsafePath }
            try fm.removeItem(at: old)
        }
        let free = try work.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard free >= 2_800_000_000 else { throw NSError(domain: "NativeProjection", code: 1, userInfo: [NSLocalizedDescriptionKey:"Для подготовки моделей и текстур нужно ещё около 2,8 ГБ свободно сверх установленного кэша."]) }
        let staging = work.appendingPathComponent("job-"+UUID().uuidString)
        let root = staging.appendingPathComponent("Documents")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            for file in receipt.files {
                let input = try GameResourceInstaller.safeURL(root: source, path: file.path)
                let output = try GameResourceInstaller.safeURL(root: root, path: file.path)
                guard (try fm.attributesOfItem(atPath: input.path)[.type] as? FileAttributeType) == .typeRegular else { throw ResourceError.unsafePath }
                try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                try independentCopy(input, to: output)
            }
            let upper = root.appendingPathComponent("Textures"), lower = root.appendingPathComponent("textures")
            if fm.fileExists(atPath: upper.path) {
                let temporary = root.appendingPathComponent("texture-case-normalization")
                try fm.moveItem(at: upper, to: temporary); try fm.moveItem(at: temporary, to: lower)
            }
            let text = root.appendingPathComponent("Text")
            if fm.fileExists(atPath: text.path) {
                let temporary = root.appendingPathComponent("text-case-normalization")
                try fm.moveItem(at: text, to: temporary)
                try fm.moveItem(at: temporary, to: root.appendingPathComponent("TEXT"))
            }
            let aliases = ["textures/game.img":"texdb/gta3.img", "textures/interiors.img":"texdb/gta_int.img", "textures/multiplayer.img":"texdb/samp.img", "textures/mpcoll.img":"texdb/SAMPCOL.img", "textures/player.img":"texdb/player.img", "data/script/main.scm":"SAMP/main.scm", "data/gta.dat":"SAMP/gta.dat"]
            for (destination, origin) in aliases {
                let input = try GameResourceInstaller.safeURL(root: source, path: origin)
                let output = try GameResourceInstaller.safeURL(root: root, path: destination)
                try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
                try independentCopy(input, to: output)
            }
            // Old jobs were removed before staging was created. Comparing a
            // directory URL from enumeration with a non-directory URL can mark
            // this very job as different because of a trailing slash.
            return root
        } catch {
            guard staging.deletingLastPathComponent().standardizedFileURL == work.standardizedFileURL else { throw ResourceError.unsafePath }
            try? fm.removeItem(at: staging); throw error
        }
    }
    private static func independentCopy(_ input: URL, to output: URL) throws {
        // APFS clones have independent inodes and preserve the canonical cache
        // even if an experimental engine writes to its working copy.
        let status = input.path.withCString { source in
            output.path.withCString { destination in clonefile(source, destination, 0) }
        }
        if status != 0 {
            if FileManager.default.fileExists(atPath: output.path) { try FileManager.default.removeItem(at: output) }
            try FileManager.default.copyItem(at: input, to: output)
        }
    }
}
