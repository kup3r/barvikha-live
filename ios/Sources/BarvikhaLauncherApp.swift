import SwiftUI

@main struct BarvikhaLauncherApp: App {
    @StateObject private var model = LauncherModel()
    var body: some Scene { WindowGroup { LauncherView(model: model).preferredColorScheme(.dark) } }
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @State private var showServers = false
    @State private var showSettings = false
    @State private var showNewsList = false
    @State private var activeNews: ProjectNews?
    private let words = ["one","two","three","four","five","six","seven","eight","nine"]
    private let warm = Color(red: 1, green: 0.31, blue: 0.15)
    private var total: String { model.serverCounts.isEmpty ? "—" : String(model.config.servers.reduce(0) { $0 + (model.serverCounts[$1.address]?.players ?? 0) }) }

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 960, geometry.size.height / 540)
            stage.frame(width: 960, height: 540).scaleEffect(scale)
                .frame(width: 960 * scale, height: 540 * scale)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .background(LinearGradient(colors: [Color(red: 0.098, green: 0.118, blue: 0.133), Color(red: 0.153, green: 0.039, blue: 0.016)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .statusBarHidden(true)
        .task { await model.refresh() }
        .sheet(item: $activeNews) { news in
            ScrollView { Text(news.text).font(.custom("TTNorms-Bold", size: 17)).padding(28).frame(maxWidth: .infinity, alignment: .leading) }
                .background(Color(red: 0.1, green: 0.11, blue: 0.12))
        }
        .confirmationDialog("Настройки", isPresented: $showSettings, titleVisibility: .visible) {
            Button("Обновить онлайн") { Task { await model.refresh() } }
            Button("Выбрать сервер") { showServers = true }
            Button("Игровой клиент ReSA") { model.needsReSAInstall = false; model.alert = "Сервер открывается во внешнем ReSA. Для онлайн-игры ReSA требует свою учётную запись. Ник задаётся в ReSA. Совместимость с модом Барвихи ещё не подтверждена." }
            if model.config.iosCache != nil { Button("Кэш для встроенного клиента") { model.download() } }
        }
        .confirmationDialog("Последние новости", isPresented: $showNewsList, titleVisibility: .visible) {
            ForEach(model.config.news) { news in Button(news.text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").first ?? "Новость") { activeNews = news } }
        }
        .alert("Барвиха · Revival", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            if model.needsReSAInstall { Button("Официальный сайт ReSA") { model.openReSADownload() } }
            Button("Понятно", role: .cancel) { model.alert = nil }
        } message: { Text(model.alert ?? "") }
    }

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            artwork("background_left_part", x: 0, y: 0, w: 480, h: 540)
            artwork("background_right_part", x: 480, y: 0, w: 480, h: 540)
            sidebar
            chrome
            newsColumns
            if showServers { serverPicker }
        }.frame(width: 960, height: 540)
    }

    private var sidebar: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.125, green: 0.082, blue: 0.082), Color(red: 0.059, green: 0.055, blue: 0.055)], startPoint: .top, endPoint: .bottom).frame(width: 60, height: 540)
            assetButton("total_online", x: 7, y: 11, w: 47, h: 25, label: "Обновить онлайн") { Task { await model.refresh() } }
            Text(total).font(.custom("TTNorms-ExtraLight", size: 14)).foregroundStyle(warm).rotationEffect(.degrees(-8)).frame(width: 60, height: 20).position(x: 30, y: 45)
            ForEach(Array(model.config.servers.enumerated()), id: \.element.id) { index, server in
                if model.selectedID == server.id { Rectangle().fill(Color.yellow).frame(width: 3, height: 53).position(x: 1.5, y: 86.5 + CGFloat(index) * 53) }
                assetButton("server_icon_\(words[index])", x: 11, y: 65 + CGFloat(index) * 53, w: 38, h: 43, label: "Сервер \(server.name)") { model.selectedID = server.id; showServers = true }
            }
        }.frame(width: 60, height: 540)
    }

    private var chrome: some View {
        Group {
            HStack(spacing: 3) {
                Text("Никнейм:").font(.custom("TTNorms-ExtraLight", size: 10)).foregroundStyle(.gray)
                TextField("Name_Surname", text: $model.nickname).font(.custom("TTNorms-Bold", size: 12)).textInputAutocapitalization(.never).autocorrectionDisabled().foregroundStyle(.white)
            }.padding(.horizontal, 5).frame(width: 155, height: 28).overlay(Rectangle().stroke(Color(red: 0.173, green: 0.2, blue: 0.224), lineWidth: 1)).position(x: 165.5, y: 29)
            assetButton("ic_settings_enabled", x: 913, y: 13, w: 40, h: 40, label: "Настройки") { showSettings = true }
            if let server = model.selected {
                assetButton("server_icon_\(words[server.id-1])", x: 105, y: 169, w: 38, h: 44, label: "Выбор сервера") { showServers = true }
                Button { showServers = true } label: {
                    Text("БАРВИХА\n\(server.name.uppercased())").font(.custom("TTNorms-Bold", size: 14)).foregroundStyle(.white).multilineTextAlignment(.leading).frame(width: 230, height: 42, alignment: .leading)
                }.buttonStyle(.plain).accessibilityIdentifier("selectedServer").position(x: 264, y: 195)
                artwork("online", x: 485, y: 164, w: 79, h: 22)
                Text(model.serverCounts[server.address].map { String($0.players) } ?? "—").font(.custom("TTNorms-ExtraLight", size: 20)).foregroundStyle(warm).rotationEffect(.degrees(-8)).frame(width: 70, height: 28).position(x: 525, y: 198)
            }
            assetButton("play_button_enabled", x: 247, y: 478, w: 175, h: 66, label: "Играть через ReSA") { model.prepareLaunch() }
            assetButton("donate_enabled", x: 924, y: 204, w: 36, h: 130, label: "Магазин") { model.needsReSAInstall = false; model.alert = "Магазин возрождённого проекта ещё не подключён." }
            artwork("logo", x: 904, y: 475, w: 56, h: 56)
            Text("Внешний ReSA · тест совместимости").font(.custom("TTNorms-ExtraLight", size: 7)).foregroundStyle(Color(red: 0.64, green: 0.55, blue: 0.51)).frame(width: 800, height: 10).position(x: 475, y: 533)
        }
    }

    private var newsColumns: some View {
        Group {
            newsButton(0, x: 105, y: 218, w: 476, h: 268)
            artwork("last_news", x: 582, y: 52, w: 257, h: 111)
            newsButton(1, x: 585, y: 164, w: 250, h: 141)
            newsButton(2, x: 585, y: 315, w: 250, h: 141)
            Button("ЕЩЁ НОВОСТИ") { showNewsList = true }.buttonStyle(.plain).font(.custom("TTNorms-ExtraLight", size: 11)).foregroundStyle(.white)
                .frame(width: 114, height: 29).background(Color(red: 0.36, green: 0.286, blue: 0.267).opacity(0.47), in: RoundedRectangle(cornerRadius: 10)).position(x: 711, y: 470.5)
        }
    }

    private var serverPicker: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.72).frame(width: 960, height: 540).onTapGesture { showServers = false }
            artwork("background_donate", x: 230, y: 122, w: 500, h: 296)
            ForEach(Array(model.config.servers.enumerated()), id: \.element.id) { index, server in
                Button { model.selectedID = server.id; model.selectionChanged(); showServers = false } label: {
                    ZStack(alignment: .top) {
                        Image("server_background_\(index == 8 ? "five" : words[index])_enabled").resizable().frame(width: 77, height: 77)
                        Image("server_icon_\(words[index])").resizable().scaledToFit().frame(width: 27, height: 29).offset(y: 11)
                        VStack(spacing: 3) {
                            Text(server.name.uppercased()).font(.custom("TTNorms-Bold", size: 7)).lineLimit(1).minimumScaleFactor(0.8)
                            Text("\(model.serverCounts[server.address].map { String($0.players) } ?? "—") / \(model.serverCounts[server.address]?.maxplayers ?? 850)").font(.custom("TTNorms-ExtraLight", size: 10))
                        }.foregroundStyle(.white).frame(width: 75).offset(y: 45)
                    }.frame(width: 77, height: 77)
                }.buttonStyle(.plain).frame(width: 77, height: 77).contentShape(Rectangle()).accessibilityLabel("Сервер \(server.name)").accessibilityIdentifier("serverCard_\(server.id)").position(x: 298.5 + CGFloat(index % 5) * 91, y: 218.5 + CGFloat(index / 5) * 104)
            }
            assetButton("close_enabled", x: 700, y: 135, w: 16, h: 16, label: "Закрыть выбор сервера") { showServers = false }
        }.frame(width: 960, height: 540)
    }

    private func artwork(_ name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        Image(name).resizable().frame(width: w, height: h).position(x: x + w/2, y: y + h/2).accessibilityHidden(true).allowsHitTesting(false)
    }
    private func assetButton(_ name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(name).resizable().frame(width: w, height: h) }.buttonStyle(.plain).frame(width: w, height: h).contentShape(Rectangle()).accessibilityLabel(label).position(x: x + w/2, y: y + h/2)
    }
    private func newsButton(_ index: Int, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        Button { if model.config.news.indices.contains(index) { activeNews = model.config.news[index] } } label: {
            Image("original_news_\(index)").resizable().scaledToFill().frame(width: w, height: h).clipped().clipShape(RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain).frame(width: w, height: h).contentShape(Rectangle()).accessibilityLabel("Новость \(index+1)").position(x: x + w/2, y: y + h/2)
    }
}
