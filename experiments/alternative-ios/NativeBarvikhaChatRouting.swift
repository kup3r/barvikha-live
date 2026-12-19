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
