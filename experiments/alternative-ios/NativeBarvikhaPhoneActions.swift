// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

enum BarvikhaPhoneApp: String,CaseIterable {
    case account,call,inbox,write,shop,accept,decline,hangup,conversation

    var title: String {
        switch self{
        case .account:return "Мой номер"
        case .call:return "Позвонить"
        case .inbox:return "Входящие"
        case .write:return "Написать"
        case .shop:return "SIM-магазин"
        case .accept:return "Ответить"
        case .decline:return "Отклонить"
        case .hangup:return "Завершить"
        case .conversation:return "Разговор"
        }
    }
    var symbol:String {
        switch self{
        case .account:return "simcard.fill"
        case .call:return "phone.fill"
        case .inbox:return "tray.fill"
        case .write:return "square.and.pencil"
        case .shop:return "cart.fill"
        case .accept:return "phone.arrow.down.left"
        case .decline:return "phone.down.fill"
        case .hangup:return "xmark"
        case .conversation:return "bubble.left.fill"
        }
    }
    var needsNumber:Bool{self == .call || self == .write}
    var needsText:Bool{self == .write || self == .conversation}
    var command:String? {
        switch self{
        case .account:return "/phone"
        case .inbox:return "/phone inbox"
        case .shop:return "/simshop"
        case .accept:return "/phone answer"
        case .decline:return "/phone decline"
        case .hangup:return "/phone hangup"
        case .call,.write,.conversation:return nil
        }
    }
    func compose(number:String="",text:String="")->String?{
        if let command{return command}
        let number=number.trimmingCharacters(in:.whitespacesAndNewlines)
        if needsNumber {
            guard (5...6).contains(number.utf8.count),number.utf8.allSatisfy({(48...57).contains($0)}) else{return nil}
        }
        let draft=text.trimmingCharacters(in:.whitespacesAndNewlines)
        if needsText {
            guard !draft.isEmpty,!draft.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}),
                  let bytes=draft.data(using:.windowsCP1251,allowLossyConversion:false),
                  bytes.count<=80,String(data:bytes,encoding:.windowsCP1251)==draft else{return nil}
        }
        switch self{
        case .call:return "/phone call \(number)"
        case .write:return "/sms \(number) \(draft)"
        case .conversation:return "/pchat \(draft)"
        default:return nil
        }
    }
}
