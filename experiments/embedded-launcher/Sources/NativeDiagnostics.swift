import SwiftUI

enum NativeDiagnostics {
    static func launchIntent(root:URL,id:String,online:Bool,server:Server?) {
        var intent:[String:Any]=["launchID":id,"time":ISO8601DateFormatter().string(from:Date()),"requestedMode":online ? "online" : "offline"]
        if let server {intent["endpoint"]=server.address}
        try? FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        if let data=try? JSONSerialization.data(withJSONObject:intent,options:[.sortedKeys]) {try? data.write(to:root.appendingPathComponent("launch-intent.json"),options:.atomic)}
    }
    static func record(root: URL, progress: Double, message: String) {
        let value: [String: Any] = ["time":ISO8601DateFormatter().string(from: Date()),"progress":progress,"message":message,"memory":NativeGameBridge.memoryStatus()]
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted,.sortedKeys]) {
            try? data.write(to: root.appendingPathComponent("native-preparation.json"), options: .atomic)
        }
    }
    static func export(root: URL) throws -> URL {
        let fm = FileManager.default
        var text = "Барвиха · встроенный клиент\n" + ISO8601DateFormatter().string(from: Date()) + "\n\n"
        let info = Bundle.main.infoDictionary ?? [:]
        text += "Версия: \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))\n"
        text += "Система: \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
        text += "Память при экспорте: \(NativeGameBridge.memoryStatus())\n"
        if let data = try? JSONSerialization.data(withJSONObject: NativeGameBridge.hudStatus(), options: [.sortedKeys]), let status = String(data: data, encoding: .utf8) { text += "HUD: \(status)\n" }
        if let data = try? JSONSerialization.data(withJSONObject: NativeGameBridge.hostStatus(), options: [.sortedKeys]), let status = String(data: data, encoding: .utf8) {
            text += "Host: \(status)\n"
        }
        var candidates: [(relative: String, file: URL)] = [("native-preparation.json",root.appendingPathComponent("native-preparation.json"))]
        candidates.append(("launch-intent.json",root.appendingPathComponent("launch-intent.json")))
        let work = root.appendingPathComponent("NativeExperiment")
        for relative in (try? ResourcePathIndex.files(in: work)) ?? [] {
            let file = work.appendingPathComponent(relative)
            if file.pathExtension == "log" || file.pathExtension == "json" { candidates.append(("NativeExperiment/"+relative,file)) }
        }
        for (relative, file) in candidates.sorted(by: { $0.relative < $1.relative }) {
            guard let properties = try? fm.attributesOfItem(atPath: file.path), properties[.type] as? FileAttributeType == .typeRegular,
                  let size = properties[.size] as? NSNumber, let reader = try? FileHandle(forReadingFrom: file) else { continue }
            do {
                try reader.seek(toOffset: size.uint64Value > 262144 ? size.uint64Value - 262144 : 0)
                let data = try reader.readToEnd() ?? Data()
                try reader.close()
                text += "\n=== \(relative) ===\n" + (String(data: data, encoding: .utf8) ?? "Не текстовый файл") + "\n"
            } catch { try? reader.close() }
            if text.utf8.count > 2_000_000 { break }
        }
        let output = root.appendingPathComponent("Diagnostics")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let file = output.appendingPathComponent("barvikha-client-report.txt")
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}

struct NativeDiagnosticsView: View {
    let root: URL
    var server: Server? = nil
    var onlineLaunch: (() -> Void)? = nil
    var offlineLaunch: (() -> Void)? = nil
    var customLaunch: ((Server) -> Void)? = nil
    @AppStorage("customServerHost") private var customHost=""
    @AppStorage("customServerPort") private var customPort="5125"
    @State private var report: URL?
    @State private var status = "Сбор отчёта…"
    var body: some View {
        ScrollView {
        VStack(spacing: 22) {
            Text("Диагностика клиента").font(.title2.bold())
            Text(status).multilineTextAlignment(.center)
            if let server, let onlineLaunch {
                Text("Сетевой тест · \(server.name)\n\(server.address)").multilineTextAlignment(.center)
                Text("Проверка входа настоящим клиентом. Совместимость с этим CRMP-сервером и успешное подключение ещё не подтверждены.").font(.caption).multilineTextAlignment(.center)
                Button("Проверить подключение к серверу", action: onlineLaunch).buttonStyle(.borderedProminent)
            }
            if let customLaunch {
                Divider()
                Text("Наш сервер · Maze Host").font(.headline)
                TextField("IP или домен из панели хостинга",text:$customHost).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                TextField("UDP-порт",text:$customPort).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                Text("Для своего сервера включается профиль моделей Барвихи: скин 8 и Bugatti Divo в слоте 411.").font(.caption)
                Button("Играть на нашем сервере") {
                    if let server=CustomServerEndpoint.parse(host:customHost,port:customPort) {customLaunch(server)}
                    else {status="Укажи IP/домен и порт от 1 до 65535."}
                }.buttonStyle(.borderedProminent)
            }
            if let offlineLaunch { Button("Автономная проверка карты и управления",action:offlineLaunch).buttonStyle(.bordered) }
            if let report { ShareLink("Сохранить отчёт", item: report).buttonStyle(.borderedProminent) }
            Button("Завершить встроенный клиент") { NativeGameBridge.requestStop(); status = "Запрос завершения отправлен. Обнови отчёт после выхода." }.buttonStyle(.bordered)
            Button("Обновить отчёт") { collect() }
        }.padding(30).frame(maxWidth: .infinity)
        }.preferredColorScheme(.dark).onAppear { collect() }
    }
    private func collect() {
        do { report = try NativeDiagnostics.export(root: root); status = "Отчёт содержит этап подготовки, пути карты и журналы движка. Он сохраняется на устройстве; отправка выбирается вручную." }
        catch { status = error.localizedDescription }
    }
}

enum CustomServerEndpoint {
    static func parse(host:String,port:String)->Server? {
        let name=host.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,name.count<=253,name.range(of:#"\A[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?\z"#,options:.regularExpression) != nil,
              !name.contains(".."),let number=Int(port.trimmingCharacters(in:.whitespacesAndNewlines)),(1...65535).contains(number) else {return nil}
        let labels=name.split(separator:".",omittingEmptySubsequences:false)
        guard labels.allSatisfy({ !$0.isEmpty && $0.count<=63 && $0.first != "-" && $0.last != "-" }) else {return nil}
        if name.allSatisfy({$0.isNumber || $0=="."}) {
            guard labels.count==4,labels.allSatisfy({Int($0).map{(0...255).contains($0)} ?? false}) else {return nil}
        }
        return Server(id:100,name:"Наш сервер",host:name,port:number)
    }
}
