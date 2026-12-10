import SwiftUI

struct LauncherGeometry {
    let width: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
    var railX: CGFloat { leading }
    var rightWidth: CGFloat { min(294, max(230, (width - leading - trailing) * 0.26)) }
    var rightX: CGFloat { width - trailing - 70 - rightWidth }
    var heroX: CGFloat { leading + 85 }
    var heroWidth: CGFloat { rightX - heroX - 22 }
    var heroHeight: CGFloat { min(336, heroWidth * 9 / 16) }
    var heroY: CGFloat { 470 - heroHeight }
    var newsHeight: CGFloat { rightWidth * 9 / 16 }
}

@main struct BarvikhaLauncherApp: App {
    @StateObject private var model = LauncherModel()
    var body: some Scene { WindowGroup { LauncherView(model: model).preferredColorScheme(.dark) } }
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @State private var showServers = false
    @State private var showSettings = false
    @State private var showStore = false
    @State private var showNewsList = false
    @State private var showFiles = false
    @State private var graphicsTab = false
    @State private var resetConfirmation = false
    @State private var activeNews: ProjectNews?
    @State private var amount = ""
    private let words = ["one","two","three","four","five","six","seven","eight","nine"]
    private let warm = Color(red: 1, green: 0.31, blue: 0.15)
    private var total: String { model.serverCounts.isEmpty ? "—" : String(model.config.servers.reduce(0) { $0 + (model.serverCounts[$1.address]?.players ?? 0) }) }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { screen in
                let scale = max(screen.size.height, 1) / 540
                let width = screen.size.width / scale
                let layout = LauncherGeometry(width: width, leading: safe.safeAreaInsets.leading / scale, trailing: safe.safeAreaInsets.trailing / scale)
                stage(layout).frame(width: width, height: 540).scaleEffect(scale, anchor: .topLeading)
                    .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
            }.ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task { await model.refresh() }
        .alert("Сбросить настройки игры?", isPresented: $resetConfirmation) {
            Button("Сбросить", role: .destructive) { model.resetGameSettings() }
            Button("Отмена", role: .cancel) { }
        } message: { Text("FPS, строки чата и шрифт вернутся к исходным значениям. Установленные файлы сохранятся.") }
        .alert("Барвиха · Revival", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            if model.needsReSAInstall { Button("Официальный сайт ReSA") { model.openReSADownload() } }
            Button("Понятно", role: .cancel) { model.alert = nil }
        } message: { Text(model.alert ?? "") }
    }

    private func stage(_ g: LauncherGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            Image("background_left_part").resizable().scaledToFill().frame(width: g.width/2, height: 540).clipped().position(x: g.width/4, y: 270).allowsHitTesting(false)
            Image("background_right_part").resizable().scaledToFill().frame(width: g.width/2, height: 540).clipped().position(x: g.width*0.75, y: 270).allowsHitTesting(false)
            sidebar(g)
            HStack(spacing: 3) {
                Text("Никнейм:").font(.custom("TTNorms-ExtraLight", size: 11)).foregroundStyle(.gray)
                TextField("Name_Surname", text: $model.nickname).font(.custom("TTNorms-Bold", size: 13)).textInputAutocapitalization(.never).autocorrectionDisabled()
            }.padding(.horizontal, 6).frame(width: 175, height: 30).overlay(Rectangle().stroke(Color.white.opacity(0.15))).position(x: g.leading + 178, y: 29)
            assetButton("ic_settings_enabled", x: g.width-g.trailing-50, y: 12, w: 40, h: 40, label: "Настройки") { graphicsTab = false; showSettings = true }
            if let server = model.selected {
                assetButton("server_icon_\(words[server.id-1])", x: g.heroX, y: g.heroY-51, w: 39, h: 43, label: "Выбор сервера") { showServers = true }
                Button { showServers = true } label: {
                    Text("БАРВИХА\n\(server.name.uppercased())").font(.custom("TTNorms-Bold", size: 17)).multilineTextAlignment(.leading).frame(width: 240, height: 43, alignment: .leading)
                }.buttonStyle(.plain).accessibilityIdentifier("selectedServer").position(x: g.heroX+166, y: g.heroY-27)
                artwork("online", x: g.heroX+g.heroWidth-85, y: g.heroY-50, w: 79, h: 22)
                Text(model.serverCounts[server.address].map { String($0.players) } ?? "—").font(.custom("TTNorms-ExtraLight", size: 21)).foregroundStyle(warm).rotationEffect(.degrees(-8)).position(x: g.heroX+g.heroWidth-43, y: g.heroY-13)
            }
            newsButton(0, x: g.heroX, y: g.heroY, w: g.heroWidth, h: g.heroHeight)
            assetButton(model.resourceBusy ? "play_button_disabled" : "play_button_enabled", x: g.heroX+(g.heroWidth-190)/2, y: 470, w: 190, h: 66, label: "Играть") { showFiles = true }.disabled(model.resourceBusy)
            artwork("last_news", x: g.rightX-8, y: 34, w: g.rightWidth+16, h: 100)
            newsButton(1, x: g.rightX, y: 146, w: g.rightWidth, h: g.newsHeight)
            newsButton(2, x: g.rightX, y: 158+g.newsHeight, w: g.rightWidth, h: g.newsHeight)
            Button("ЕЩЁ НОВОСТИ") { showNewsList = true }.buttonStyle(.plain).font(.custom("TTNorms-ExtraLight", size: 13))
                .frame(width: 145, height: 30).background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10)).position(x: g.rightX+g.rightWidth/2, y: 173+2*g.newsHeight)
            assetButton("donate_enabled", x: g.width-g.trailing-36, y: 204, w: 36, h: 130, label: "Магазин") { showStore = true }
            artwork("logo", x: g.width-g.trailing-56, y: 475, w: 56, h: 56)
            if model.resourceBusy {
                Text(model.resourceStatus).font(.custom("TTNorms-ExtraLight", size: 12)).frame(width: g.width-g.leading-g.trailing-20, alignment: .leading).position(x: g.width/2, y: 519)
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: g.width-g.leading-g.trailing, height: 5).position(x: (g.leading+g.width-g.trailing)/2, y: 537.5)
                Rectangle().fill(LinearGradient(colors: [.yellow,.orange,.red], startPoint: .leading, endPoint: .trailing)).frame(width: max(1,(g.width-g.leading-g.trailing)*min(1,max(0,model.resourceProgress))), height: 5).position(x: g.leading+(g.width-g.leading-g.trailing)*min(1,max(0,model.resourceProgress))/2, y: 537.5).accessibilityElement().accessibilityLabel("Загрузка файлов игры").accessibilityIdentifier("gameDownloadProgress")
            } else {
                Text(model.installedResources == nil ? "Полный кэш ещё не установлен · встроенный клиент не подключён" : model.resourceStatus).font(.custom("TTNorms-ExtraLight", size: 9)).foregroundStyle(.white.opacity(0.6)).position(x: g.width/2, y: 532)
            }
            if showSettings { settings(g) }
            if showStore { store(g) }
            if showNewsList { newsList(g) }
            if let news = activeNews { newsDetail(news, g: g) }
            if showFiles { files(g) }
            if showServers { serverPicker(g) }
        }.foregroundStyle(.white).frame(width: g.width, height: 540)
    }

    private func sidebar(_ g: LauncherGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.125, green: 0.082, blue: 0.082), Color(red: 0.059, green: 0.055, blue: 0.055)], startPoint: .top, endPoint: .bottom).frame(width: 60, height: 540).position(x: g.railX+30, y: 270)
            assetButton("total_online", x: g.railX+7, y: 11, w: 47, h: 25, label: "Обновить онлайн") { Task { await model.refresh() } }
            Text(total).font(.custom("TTNorms-ExtraLight", size: 14)).foregroundStyle(warm).rotationEffect(.degrees(-8)).position(x: g.railX+30, y: 45)
            ForEach(Array(model.config.servers.enumerated()), id: \.element.id) { index, server in
                if model.selectedID == server.id { Rectangle().fill(Color.yellow).frame(width: 3, height: 53).position(x: g.railX+1.5, y: 86.5+CGFloat(index)*53) }
                assetButton("server_icon_\(words[index])", x: g.railX+11, y: 65+CGFloat(index)*53, w: 38, h: 43, label: "Сервер \(server.name)") { model.selectedID = server.id; showServers = true }
            }
        }
    }

    private func settings(_ g: LauncherGeometry) -> some View {
        let x = (g.width-650)/2
        return ZStack(alignment: .topLeading) {
            dim(g) { showSettings = false }
            artwork("background_settings", x: x, y: 78, w: 650, h: 384)
            assetButton(graphicsTab ? "client_disabled" : "client_enabled", x: x, y: 78, w: 325, h: 61, label: "Вкладка Клиент") { graphicsTab = false }
            assetButton(graphicsTab ? "graphics_enabled" : "graphics_disabled", x: x+325, y: 78, w: 325, h: 61, label: "Вкладка Графика") { graphicsTab = true }
            assetButton("close_enabled", x: x+626, y: 86, w: 16, h: 16, label: "Закрыть настройки") { showSettings = false }
            if !graphicsTab {
                VStack(spacing: 2) {
                    Text("Никнейм").font(.custom("TTNorms-ExtraLight", size: 13)).foregroundStyle(.white.opacity(0.6))
                    TextField("Name_Surname", text: $model.nickname).font(.custom("TTNorms-Bold", size: 17)).multilineTextAlignment(.center).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("settingsNickname")
                }.frame(width: 210, height: 43).position(x: x+145, y: 172)
                artwork("edit_enabled", x: x+266, y: 159, w: 22, h: 20)
                caption("Ваше игровое имя", x: x+330, y: 151, w: 285, h: 44)
                Button("Барвиха \(model.selected?.name ?? "")  ▾") { showServers = true }.buttonStyle(.plain).font(.custom("TTNorms-ExtraLight", size: 17)).frame(width: 270, height: 36).position(x: x+160, y: 220)
                caption("Выбор сервера", x: x+330, y: 202, w: 285, h: 36)
                assetButton("reinstall_game_enabled", x: x+30, y: 250, w: 270, h: 48, label: "Переустановить игру") { showSettings = false; showFiles = true }
                caption("Полный кэш, карта и модели игры", x: x+330, y: 250, w: 285, h: 48)
                assetButton("reset_settings_enabled", x: x+30, y: 305, w: 270, h: 48, label: "Сбросить настройки") { resetConfirmation = true }
                caption("Вернуть FPS, чат и шрифт к исходным значениям", x: x+330, y: 305, w: 285, h: 48)
                HStack { Text("УВЕДОМЛЕНИЯ").font(.custom("TTNorms-Bold", size: 16)); Toggle("", isOn: .constant(false)).labelsHidden().disabled(true) }.frame(width: 270).position(x: x+165, y: 390)
                caption("Push-сервис ещё не подключён", x: x+330, y: 368, w: 285, h: 44)
            } else {
                Text("FPS").font(.custom("TTNorms-Bold", size: 17)).position(x: x+60, y: 185)
                choices([30,60,90], value: $model.fps, prefix: "FPS").position(x: x+199, y: 185)
                caption("Ограничение кадров в игре", x: x+330, y: 162, w: 285, h: 46)
                Text("ЧАТ").font(.custom("TTNorms-Bold", size: 17)).position(x: x+60, y: 238)
                choices([8,12,16], value: $model.chatLines, prefix: "Строк чата").position(x: x+199, y: 238)
                caption("Количество строк в чате", x: x+330, y: 215, w: 285, h: 46)
                assetButton("extra_materials_enabled", x: x+30, y: 277, w: 270, h: 48, label: "Улучшенная графика") { showSettings = false; showFiles = true }
                caption("Дополнительные материалы входят в полный кэш", x: x+330, y: 277, w: 285, h: 48)
                Toggle("ЖИРНЫЙ ШРИФТ", isOn: $model.boldGameFont).font(.custom("TTNorms-Bold", size: 16)).frame(width: 270).position(x: x+165, y: 361).accessibilityIdentifier("boldGameFont")
                caption("Стиль шрифта в игре", x: x+330, y: 338, w: 285, h: 46)
            }
            caption("Параметры игры сохраняются. Встроенный движок пока не подключён.", x: x+30, y: 423, w: 590, h: 27, size: 12)
        }
    }

    private func choices(_ options: [Int], value: Binding<Int>, prefix: String) -> some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button { value.wrappedValue = option } label: {
                    Text(String(option)).font(.custom("TTNorms-ExtraLight", size: 18)).frame(width: 47, height: 31).background(value.wrappedValue == option ? Color.orange.opacity(0.5) : .clear).overlay(Rectangle().stroke(Color.orange.opacity(0.65), lineWidth: value.wrappedValue == option ? 1 : 0))
                }.buttonStyle(.plain).accessibilityLabel("\(prefix) \(option)").accessibilityAddTraits(value.wrappedValue == option ? .isSelected : [])
            }
        }.frame(width: 150, height: 33)
    }

    private func store(_ g: LauncherGeometry) -> some View {
        let x = (g.width-680)/2
        return ZStack(alignment: .topLeading) {
            dim(g) { showStore = false }
            artwork("donate_background", x: x, y: 70, w: 680, h: 400)
            assetButton("close_enabled", x: x+642, y: 88, w: 20, h: 20, label: "Закрыть магазин") { showStore = false }
            Text("ПОПОЛНИТЬ\nСЧЁТ").font(.custom("TTNorms-Bold", size: 29)).rotationEffect(.degrees(-7)).position(x: x+125, y: 139)
            Button("\(model.selected?.name ?? "Выберите сервер")  ▾") { showServers = true }.buttonStyle(.plain).font(.custom("TTNorms-ExtraLight", size: 17)).frame(width: 245, height: 32).position(x: x+394, y: 110)
            TextField("Введите никнейм", text: $model.nickname).font(.custom("TTNorms-ExtraLight", size: 18)).textInputAutocapitalization(.never).autocorrectionDisabled().frame(width: 235, height: 32).overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.5)).frame(height: 1) }.position(x: x+394, y: 151)
            HStack { Text("Сумма:"); TextField("0", text: $amount).keyboardType(.numberPad).frame(width: 95) }.font(.custom("TTNorms-ExtraLight", size: 18)).frame(width: 235).position(x: x+394, y: 191)
            assetButton("pay_enabled", x: x+323, y: 206, w: 142, h: 42, label: "К оплате") { model.alert = "Оплата не подключена к возрождённому проекту. Деньги не списываются." }
            Text("ОПЛАТА ПОКА НЕДОСТУПНА").font(.custom("TTNorms-Bold", size: 11)).foregroundStyle(.orange).position(x: x+394, y: 260)
            Text("ЧТО МОЖНО КУПИТЬ?").font(.custom("TTNorms-Bold", size: 18)).position(x: x+340, y: 289)
            artwork("price", x: x+80, y: 302, w: 520, h: 164)
        }
    }

    private func newsList(_ g: LauncherGeometry) -> some View {
        let x = (g.width-680)/2
        return ZStack(alignment: .topLeading) {
            dim(g) { showNewsList = false }
            artwork("background_more_news", x: x, y: 70, w: 680, h: 400)
            artwork("project_news", x: x+160, y: 76, w: 360, h: 85)
            assetButton("close_enabled", x: x+642, y: 88, w: 20, h: 20, label: "Закрыть новости") { showNewsList = false }
            ScrollView {
                LazyVGrid(columns: [GridItem(.fixed(245), spacing: 40),GridItem(.fixed(245))], spacing: 22) {
                    ForEach(Array(model.config.news.enumerated()), id: \.element.id) { index, news in
                        Button { activeNews = news } label: { Image("original_news_\(index)").resizable().scaledToFill().frame(width: 245, height: 138).clipped().clipShape(RoundedRectangle(cornerRadius: 5)) }.buttonStyle(.plain).accessibilityLabel("Архив новостей \(index+1)")
                    }
                }.padding(.vertical, 5)
            }.frame(width: 560, height: 285).position(x: g.width/2, y: 307)
        }
    }

    private func newsDetail(_ news: ProjectNews, g: LauncherGeometry) -> some View {
        let x = (g.width-720)/2
        return ZStack(alignment: .topLeading) {
            dim(g) { activeNews = nil }
            artwork("background_more_news", x: x, y: 55, w: 720, h: 430)
            assetButton("close_enabled", x: x+682, y: 70, w: 20, h: 20, label: "Закрыть статью") { activeNews = nil }
            ScrollView { Text(news.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.custom("TTNorms-Bold", size: 18)).frame(maxWidth: .infinity, alignment: .leading).padding(25) }.frame(width: 670, height: 360).position(x: g.width/2, y: 280)
        }
    }

    private func files(_ g: LauncherGeometry) -> some View {
        let x = (g.width-700)/2
        return ZStack(alignment: .topLeading) {
            dim(g) { showFiles = false }
            artwork("background_settings", x: x, y: 65, w: 700, h: 410)
            Text("ФАЙЛЫ ИГРЫ").font(.custom("TTNorms-Bold", size: 25)).position(x: g.width/2, y: 101)
            assetButton("close_enabled", x: x+663, y: 82, w: 20, h: 20, label: "Закрыть файлы игры") { showFiles = false }
            VStack(alignment: .leading, spacing: 15) {
                Text("Полный кэш Барвихи · \(String(format: "%.2f", Double(model.config.gameResources.bytes) / 1000000000)) ГБ загрузки").font(.custom("TTNorms-Bold", size: 20))
                Text(model.config.gameResources.notice).font(.custom("TTNorms-ExtraLight", size: 17))
                Text(model.resourceStatus).font(.custom("TTNorms-Bold", size: 17)).accessibilityIdentifier("resourceStatus")
                if model.resourceBusy { ProgressView(value: model.resourceProgress).tint(.orange) }
                HStack(spacing: 15) {
                    if model.resourceBusy {
                        panelButton("Отменить загрузку") { model.cancelResources() }
                        panelButton("Вернуться на главный экран") { showFiles = false }
                    } else {
                        panelButton(model.installedResources?.complete != true ? "Установить полный кэш" : "Переустановить полный кэш") { model.installResources(); showFiles = false }
                        if model.installedResources != nil { panelButton("Проверить файлы") { model.verifyResources() } }
                    }
                }
                Text("Встроенный игровой движок пока не подключён. Файлы карты и кэш устанавливаются отдельно от него.").font(.custom("TTNorms-ExtraLight", size: 15)).foregroundStyle(.orange)
                Button("Отдельный тест через ReSA") { model.prepareLaunch() }.buttonStyle(.plain).font(.custom("TTNorms-ExtraLight", size: 14)).foregroundStyle(.white.opacity(0.65))
            }.frame(width: 630, height: 310, alignment: .topLeading).position(x: g.width/2, y: 299)
        }
    }

    private func serverPicker(_ g: LauncherGeometry) -> some View {
        let x = (g.width-650)/2
        return ZStack(alignment: .topLeading) {
            dim(g) { showServers = false }
            artwork("background_donate", x: x, y: 80, w: 650, h: 383)
            ForEach(Array(model.config.servers.enumerated()), id: \.element.id) { index, server in
                Button { model.selectedID = server.id; model.selectionChanged(); showServers = false } label: {
                    ZStack(alignment: .top) {
                        Image("server_background_\(index == 8 ? "five" : words[index])_enabled").resizable().frame(width: 100, height: 100)
                        Image("server_icon_\(words[index])").resizable().scaledToFit().frame(width: 35, height: 38).offset(y: 14)
                        VStack(spacing: 4) {
                            Text(server.name.uppercased()).font(.custom("TTNorms-Bold", size: 10)).lineLimit(1).minimumScaleFactor(0.75)
                            Text("\(model.serverCounts[server.address].map { String($0.players) } ?? "—") / \(model.serverCounts[server.address]?.maxplayers ?? 850)").font(.custom("TTNorms-ExtraLight", size: 14))
                        }.frame(width: 98).offset(y: 58)
                    }.frame(width: 100, height: 100)
                }.buttonStyle(.plain).accessibilityLabel("Сервер \(server.name)").accessibilityIdentifier("serverCard_\(server.id)").position(x: x+90+CGFloat(index%5)*119, y: 205+CGFloat(index/5)*135)
            }
            assetButton("close_enabled", x: x+618, y: 94, w: 20, h: 20, label: "Закрыть выбор сервера") { showServers = false }
        }
    }

    private func dim(_ g: LauncherGeometry, action: @escaping () -> Void) -> some View { Color.black.opacity(0.72).frame(width: g.width, height: 540).onTapGesture(perform: action) }
    private func caption(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, size: CGFloat = 16) -> some View { Text(text).font(.custom("TTNorms-ExtraLight", size: size)).foregroundStyle(.white.opacity(0.75)).frame(width: w, height: h, alignment: .leading).position(x: x+w/2, y: y+h/2) }
    private func artwork(_ name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View { Image(name).resizable().frame(width: w, height: h).position(x: x+w/2, y: y+h/2).accessibilityHidden(true).allowsHitTesting(false) }
    private func assetButton(_ name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        let hitWidth = name == "close_enabled" ? max(44, w) : w
        let hitHeight = name == "close_enabled" ? max(44, h) : h
        return Button(action: action) {
            Image(name).resizable().frame(width: w, height: h)
                .frame(width: hitWidth, height: hitHeight).contentShape(Rectangle())
        }.buttonStyle(.plain).frame(width: hitWidth, height: hitHeight)
            .accessibilityLabel(label).position(x: x+w/2, y: y+h/2)
            .zIndex(name == "close_enabled" ? 10 : 0)
    }
    private func panelButton(_ label: String, action: @escaping () -> Void) -> some View { Button(label, action: action).buttonStyle(.plain).font(.custom("TTNorms-Bold", size: 16)).foregroundStyle(.black).padding(.horizontal, 16).frame(height: 40).background(LinearGradient(colors: [.yellow,.orange], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 6)) }
    private func newsButton(_ index: Int, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View { Button { if model.config.news.indices.contains(index) { activeNews = model.config.news[index] } } label: { Image("original_news_\(index)").resizable().scaledToFill().frame(width: w, height: h).clipped().clipShape(RoundedRectangle(cornerRadius: 5)) }.buttonStyle(.plain).frame(width: w, height: h).contentShape(Rectangle()).accessibilityLabel("Новость \(index+1)").position(x: x+w/2, y: y+h/2) }
}
