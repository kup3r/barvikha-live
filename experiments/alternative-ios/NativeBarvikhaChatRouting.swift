import Foundation

enum BarvikhaChatChannel: String, CaseIterable {
    case ordinary, nrp, shout, action, description, family, vip, admin, work
    var title: String {
        switch self {
        case .ordinary: return "RP чат"
        case .nrp: return "NRP чат"
        case .shout: return "Крик"
        case .action: return "Действие"
        case .description: return "Описание"
        case .family: return "Семья"
        case .vip: return "VIP"
        case .admin: return "Админы"
        case .work: return "Работа"
        }
    }
    var prefix: String {
        switch self {
        case .ordinary: return ""
        case .nrp: return "/b "
        case .shout: return "/s "
        case .action: return "/me "
        case .description: return "/do "
        case .family: return "/fam "
        case .vip: return "/vip "
        case .admin: return "/a "
        case .work: return "/work "
        }
    }
    var hint: String {
        switch self {
        case .ordinary: return "Игроки рядом · 20 м"
        case .nrp: return "Вне роли · игроки рядом · 20 м"
        case .shout: return "Крик · игроки рядом · 40 м"
        case .action: return "Ролевое действие · 20 м"
        case .description: return "Описание ситуации · 20 м"
        case .family: return "Участники вашей семьи"
        case .vip: return "Игроки с VIP"
        case .admin: return "Только администрация"
        case .work: return "Коллеги по работе"
        }
    }
}

enum BarvikhaChatRouting {
    enum Failure: String, Error {
        case empty = "Введите сообщение"
        case unsupported = "Поддерживаются русский, латиница и обычные знаки; уберите эмодзи и служебные символы"
        case tooLong = "Сообщение слишком длинное (максимум 100 символов, команда — 1024 байта)"
    }
    static func wireText(_ draft: String, channel: BarvikhaChatChannel) throws -> String {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.empty }
        guard !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let bytes = text.data(using: .windowsCP1251, allowLossyConversion: false),
              String(data: bytes, encoding: .windowsCP1251) == text else { throw Failure.unsupported }
        if text.hasPrefix("/") {
            guard bytes.count <= 1024 else { throw Failure.tooLong }
            return text
        }
        guard bytes.count <= 100 else { throw Failure.tooLong }
        return channel.prefix + text
    }
}

enum BarvikhaChatScrollback {
    static let limit=240
    static let followDistance=24.0

    static func window(_ lines:[String])->[String] {Array(lines.suffix(limit))}
    static func followsNewest(distance:Double)->Bool {distance<=followDistance}

    /// UTF-16 units removed from the front of overlapping server snapshots.
    /// Reconnection or a complete history replacement has no retained anchor.
    static func removedPrefix(_ old:[String],_ new:[String],displayLength:(String)->Int)->Int? {
        guard !old.isEmpty,!new.isEmpty else{return nil}
        for size in stride(from:min(old.count,new.count),through:1,by:-1) {
            if old.suffix(size).elementsEqual(new.prefix(size)) {
                return old.dropLast(size).reduce(0){$0+displayLength($1)+1}
            }
        }
        return nil
    }
}

/// Never serialized. Only known argument-free commands and low-risk public drafts
/// are kept; authentication, private channels, links and token-like values are not.
final class BarvikhaChatRecents {
    struct Entry:Equatable {let draft:String,channel:BarvikhaChatChannel}
    private(set) var entries=[Entry]()
    private static let safeCommands:Set<String>=["/help","/mm","/stats","/inv","/jobs","/gps","/mycars","/quests","/family","/fwar","/housing","/wallet"]
    private static let publicChannels:Set<BarvikhaChatChannel>=[.ordinary,.nrp,.shout,.action,.description]
    private static let credentialWords=["парол","пин","секрет","токен","логин","код","ключ","кошел","карта","password","passphrase","token","secret","login","code","credential","apikey","api key","seed","wallet","otp","pin","key","recovery"]
    private static let letters=CharacterSet.letters.union(CharacterSet(charactersIn:" .,!?:;—"))

    func record(_ draft:String,channel:BarvikhaChatChannel) {
        let line=draft.trimmingCharacters(in:.whitespacesAndNewlines),lower=line.lowercased()
        let entry:Entry
        if lower.hasPrefix("/") {
            guard Self.safeCommands.contains(lower) else{return}
            entry=Entry(draft:lower,channel:.ordinary)
        } else {
            guard Self.publicChannels.contains(channel),line.count<=100,
                  line.split(separator:" ").count>=2,
                  line.unicodeScalars.allSatisfy(Self.letters.contains),
                  !Self.credentialWords.contains(where:lower.contains) else{return}
            entry=Entry(draft:line,channel:channel)
        }
        entries.removeAll{$0==entry};entries.insert(entry,at:0)
        if entries.count>12 {entries.removeLast(entries.count-12)}
    }

    func clear() {entries.removeAll(keepingCapacity:false)}
}
