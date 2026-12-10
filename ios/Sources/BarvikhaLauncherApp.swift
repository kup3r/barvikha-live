import SwiftUI

@main struct BarvikhaLauncherApp: App {
    @StateObject private var model = LauncherModel()
    var body: some Scene {
        WindowGroup { LauncherView(model: model).preferredColorScheme(.dark) }
    }
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    private let accent = Color(red: 0.42, green: 0.49, blue: 0.98)
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("БАРВИХА").font(.system(size: 38, weight: .black, design: .rounded))
                    Text("ROLEPLAY  /  ВОЗРОЖДЕНИЕ").font(.caption.weight(.bold)).tracking(2).foregroundStyle(accent)
                }
                Image("launcher_art")
                    .resizable().scaledToFill().frame(height: 180).clipped().clipShape(RoundedRectangle(cornerRadius: 18))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Твой персонаж").font(.title3.bold())
                    TextField("Name_Surname", text: $model.nickname)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding().background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    Text("Сервер").font(.title3.bold()).padding(.top, 6)
                    Picker("Сервер", selection: $model.selectedID) {
                        ForEach(model.config.servers) { server in
                            Text(String(format: "%02d · %@", server.id, server.name)).tag(server.id)
                        }
                    }.pickerStyle(.menu).tint(accent)
                    if let selected = model.selected { Text(selected.address).font(.callout.monospaced()).foregroundStyle(.secondary) }
                    Text(model.online).font(.callout).foregroundStyle(.secondary)
                    Button { Task { await model.refresh() } } label: {
                        HStack {
                            if model.refreshing { ProgressView().tint(.white) }
                            Text("Обновить онлайн").frame(maxWidth: .infinity)
                        }.padding(14)
                    }.disabled(model.refreshing).buttonStyle(.plain)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("Файлы игры").font(.title3.bold())
                    Text(model.status).font(.callout).foregroundStyle(.secondary)
                    if model.downloading { ProgressView().tint(accent) }
                    Button(model.downloading ? "Отменить загрузку" : "Скачать кэш для iOS") { model.download() }
                        .frame(maxWidth: .infinity).padding(16)
                        .background(accent.opacity(model.config.iosCache == nil ? 0.3 : 1), in: RoundedRectangle(cornerRadius: 14))
                        .disabled(model.config.iosCache == nil)
                    Button("Открыть сервер в ReSA · тест") { model.prepareLaunch() }
                        .frame(maxWidth: .infinity).padding(16)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                    Text("Нужен отдельно установленный ReSA. Совместимость с Барвихой ещё не подтверждена. Ник задаётся в ReSA; Android-кэш из этого лаунчера туда не передаётся.")
                        .font(.footnote).foregroundStyle(.orange.opacity(0.9))
                }
            }.padding(24).frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
        }.background(Color(red: 0.06, green: 0.065, blue: 0.095))
            .foregroundStyle(.white)
            .onChange(of: model.selectedID) { _ in model.selectionChanged() }
            .alert("Барвиха · Revival", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
                if model.needsReSAInstall {
                    Button("Официальный сайт ReSA") { model.openReSADownload() }
                }
                Button("Понятно", role: .cancel) { model.alert = nil }
            } message: { Text(model.alert ?? "") }
    }
}
