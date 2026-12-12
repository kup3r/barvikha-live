import SwiftUI
import Darwin

@main struct EmbeddedLauncherApp: App {
    @StateObject private var model = LauncherModel()
    @StateObject private var client = EmbeddedClient()
    @State private var showDiagnostics = false
    var body: some Scene {
        WindowGroup {
            LauncherView(model: model, nativePlay: { client.launch(model,online:true) }, nativeDiagnostics: { showDiagnostics = true }).preferredColorScheme(.dark)
                .sheet(isPresented: $showDiagnostics) {
                    NativeDiagnosticsView(root: model.resourceRoot, server: model.selected, onlineLaunch: {
                        showDiagnostics = false
                        _ = client.launch(model, online: true)
                    }, offlineLaunch: {showDiagnostics=false;_ = client.launch(model,online:false)}, customLaunch: {server in
                        showDiagnostics=false;_ = client.launch(model,online:true,serverOverride:server)
                    })
                }
        }
    }
}

@MainActor final class EmbeddedClient: ObservableObject {
    private var preparing = false
    private var started = false
    private var monitor: Task<Void, Never>?
    func launch(_ model: LauncherModel, online: Bool = true, serverOverride: Server? = nil) -> Bool {
        let launchID=UUID().uuidString
        let requested=online ? (serverOverride ?? model.selected) : nil
        NativeDiagnostics.launchIntent(root:model.resourceRoot,id:launchID,online:online,server:requested)
        guard let receipt = model.installedResources, receipt.complete else {
            if online { model.alert = "Сначала установи файлы игры в лаунчере."; return true }
            return false
        }
        guard !online || ((serverOverride ?? model.selected) != nil && LauncherValidation.validNickname(model.nickname)) else {
            model.alert = "Выбери сервер и укажи корректный никнейм для сетевого теста."
            return true
        }
        let server = online ? (serverOverride ?? model.selected) : nil
        let current = NativeGameBridge.hostStatus()
        if current["active"] as? Bool == true || current["starting"] as? Bool == true {
            model.resourceStatus = "Встроенный клиент ещё работает"
            model.alert="Клиент уже работает. Сначала выйди через меню паузы или заверши его в диагностике, затем выбери нужный сервер."
            return true
        }
        guard !preparing, !started else { return true }
        preparing = true; model.resourceBusy = true
        model.resourceProgress = 0
        model.resourceStatus = "Подготовка файлов встроенного движка…"
        NativeGameBridge.showLoading(progress: 0, message: "Подготовка файлов…")
        NativeDiagnostics.record(root: model.resourceRoot, progress: 0, message: model.resourceStatus)
        let source = model.resourceRoot.appendingPathComponent(receipt.directory)
        let work = model.resourceRoot.appendingPathComponent("NativeExperiment")
        let name = LauncherValidation.validNickname(model.nickname) ? model.nickname : "Kuper_Test"
        Task {
            defer { preparing = false; model.resourceBusy = false }
            do {
                let root = try await Task.detached(priority: .utility) {
                    try autoreleasepool {
                    let prepared = try PreparedGameFiles.prepare(receipt, source: source, work: work) { value, message in
                        Task { @MainActor in
                            model.resourceProgress = value * 0.8; model.resourceStatus = message
                            NativeGameBridge.showLoading(progress: value * 0.8, message: message)
                            NativeDiagnostics.record(root: model.resourceRoot, progress: value * 0.8, message: message)
                        }
                    }
                    guard let plan = Bundle.main.url(forResource: "world-global-textures", withExtension: "json") else { throw ResourceError.unsafePath }
                    try WorldTextureDictionaries.prepare(root: prepared, planData: Data(contentsOf: plan)) { value, message in
                        Task { @MainActor in
                            model.resourceProgress = 0.8 + value * 0.2; model.resourceStatus = message
                            NativeGameBridge.showLoading(progress: 0.8 + value * 0.2, message: message)
                            NativeDiagnostics.record(root: model.resourceRoot, progress: 0.8 + value * 0.2, message: message)
                        }
                    }
                    try OfflineTestContent.install(root: prepared, offlineOnly: !online, baseline: source, ownServer:serverOverride != nil)
                    var session:[String:Any]=["offlineOnly":!online,"nickname":name,"launchID":launchID,"version":"0.13.0","contentProfile":serverOverride != nil ? "barvikha-foundation-v1" : "standard"]
                    if let server {session["host"]=server.host;session["port"]=server.port}
                    try JSONSerialization.data(withJSONObject:session,options:[.sortedKeys]).write(to:prepared.appendingPathComponent("barvikha-session.json"),options:.atomic)
                    return prepared
                    }
                }.value
                NativeGameBridge.showLoading(progress: -1, message: "Запуск движка…")
                await Task.yield()
                let result: [String: Any]
                if let server { result = NativeGameBridge.startOnline(atRoot: root.path, nickname: name, host: server.host, port: server.port) }
                else { result = NativeGameBridge.startOffline(atRoot: root.path, nickname: name) }
                NativeDiagnostics.record(root: model.resourceRoot, progress: 1, message: "Результат запуска: \(result)")
                if result["started"] as? Bool == true {
                    started = true
                    model.resourceStatus = "Запуск игры…"
                    observeExit(model, online: online)
                } else {
                    NativeGameBridge.hideLoading()
                    model.resourceStatus = "Встроенный движок загружен, но кэш ещё требует адаптации."
                    model.alert = "\(online ? "Сетевой тест не запущен" : "Игра не запущена").\n\(result["error"] ?? "Неизвестный результат")\n\nПодробности сохранены в диагностике клиента."
                }
            } catch {
                NativeGameBridge.hideLoading()
                model.resourceStatus = error.localizedDescription; model.alert = error.localizedDescription
                NativeDiagnostics.record(root: model.resourceRoot, progress: model.resourceProgress, message: error.localizedDescription)
            }
        }
        return true
    }
    private func observeExit(_ model: LauncherModel, online: Bool) {
        monitor?.cancel()
        monitor = Task { [weak self, weak model] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
                guard let self, let model else { return }
                let status = NativeGameBridge.hostStatus()
                // An unknown ABI/status must never unlock preparation, which
                // deletes old working copies. A live engine may still use one.
                guard status["available"] as? Bool == true else { continue }
                let active = status["active"] as? Bool == true
                let starting = status["starting"] as? Bool == true
                if !active && !starting {
                    NativeGameBridge.endPresentation()
                    self.started = false
                    self.monitor = nil
                    model.resourceStatus = "Клиент завершён. Можно запустить игру снова."
                    if let code = status["lastResult"] as? Int, code != 0 {
                        model.alert = "Встроенный клиент завершился с кодом \(code)."
                    }
                    return
                }
                if active && !starting {
                    model.resourceStatus = online ? "Запущен сетевой тест. Подключение проверяет игровой клиент." : "Встроенный клиент работает"
                    // Online login/dialog UI belongs to the engine and must be
                    // reachable before a playable character / custom HUD exists.
                    if online { NativeGameBridge.hideLoading() }
                }
            }
        }
    }
}

enum NativeProjection {
    static func prepare(_ receipt: ResourceReceipt, source: URL, work: URL, progress: (Double, String) -> Void = { _,_ in }) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        for old in try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil) where old.lastPathComponent.hasPrefix("job-") {
            guard old.deletingLastPathComponent().standardizedFileURL.path == work.standardizedFileURL.path else { throw ResourceError.unsafePath }
            try fm.removeItem(at: old)
        }
        let free = try work.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard free >= 3_400_000_000 else { throw NSError(domain: "NativeProjection", code: 1, userInfo: [NSLocalizedDescriptionKey:"Для подготовки моделей и словарей текстур нужно ещё около 3,4 ГБ свободно сверх установленного кэша."]) }
        let staging = work.appendingPathComponent("job-"+UUID().uuidString)
        let root = staging.appendingPathComponent("Documents")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            for (index, file) in receipt.files.enumerated() {
                let input = try GameResourceInstaller.safeURL(root: source, path: file.path)
                let output = try GameResourceInstaller.safeURL(root: root, path: file.path)
                guard (try fm.attributesOfItem(atPath: input.path)[.type] as? FileAttributeType) == .typeRegular else { throw ResourceError.unsafePath }
                try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                try independentCopy(input, to: output)
                if index % 20 == 0 || index + 1 == receipt.files.count {
                    progress(0.65 * Double(index + 1) / Double(max(1, receipt.files.count)), "Подготовка файлов: \(index + 1)/\(receipt.files.count)")
                }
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
            try LegacyModelAdapter.prepare(root: root) { value, message in progress(0.65 + value * 0.35, message) }
            let aliases = ["textures/game.img":"texdb/gta3.img", "textures/interiors.img":"texdb/gta_int.img", "textures/multiplayer.img":"texdb/samp.img", "textures/mpcoll.img":"texdb/SAMPCOL.img", "textures/player.img":"texdb/player.img", "data/script/main.scm":"SAMP/main.scm", "data/gta.dat":"SAMP/gta.dat"]
            for (destination, origin) in aliases {
                let input = try GameResourceInstaller.safeURL(root: root, path: origin)
                let output = try GameResourceInstaller.safeURL(root: root, path: destination)
                try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
                try independentCopy(input, to: output)
            }
            progress(1, "Проверка путей карты и моделей…")
            try WorldProjection.apply(root: root)
            // Old jobs were removed before staging was created. Comparing a
            // directory URL from enumeration with a non-directory URL can mark
            // this very job as different because of a trailing slash.
            return root
        } catch {
            if let missing = error as? WorldProjection.MissingReference {
                if let data = try? JSONSerialization.data(withJSONObject: missing.diagnostic, options: [.prettyPrinted,.sortedKeys]) {
                    try? data.write(to: work.appendingPathComponent("last-world-error.json"), options: .atomic)
                }
            }
            guard staging.deletingLastPathComponent().standardizedFileURL.path == work.standardizedFileURL.path else { throw ResourceError.unsafePath }
            try? fm.removeItem(at: staging); throw error
        }
    }
    static func independentCopy(_ input: URL, to output: URL) throws {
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
