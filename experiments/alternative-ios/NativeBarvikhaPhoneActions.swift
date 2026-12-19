// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

enum BarvikhaPhonePage:Equatable {
    case home,sim
    var apps:[BarvikhaPhoneApp] {
        switch self{
        case .home:return [.account,.call,.inbox,.write,.sim,.accept,.decline,.hangup,.conversation,.contacts,.missed]
        case .sim:return [.account,.shop,.insertSIM,.ejectSIM,.topUp,.backToPhone]
        }
    }
}

/// A short landscape viewport scrolls rather than shrinking buttons below 44 pt.
struct BarvikhaPhoneGrid {
    static let gap=7.0
    let columns:Int,rows:Int,tileWidth:Double,tileHeight:Double
    var contentHeight:Double{rows==0 ? 0:Double(rows)*tileHeight+Double(rows-1)*Self.gap}
    init(width:Double,height:Double,count:Int){
        columns=width>=146 ? 3:width>=95 ? 2:1
        rows=(max(0,count)+columns-1)/columns
        tileWidth=max(0,(width-Double(columns-1)*Self.gap)/Double(columns))
        let heightPerRow=rows>0 ? (height-Double(rows-1)*Self.gap)/Double(rows):44
        tileHeight=max(44,min(57,heightPerRow))
    }
}

enum BarvikhaPhoneApp: String {
    case account,call,inbox,write,sim,shop,insertSIM,ejectSIM,topUp,backToPhone,accept,decline,hangup,conversation,contacts,missed

    var title: String {
        switch self{
        case .missed:return "Пропущенные"
        case .contacts:return "Контакты"
        case .account:return "Мой номер"
        case .call:return "Позвонить"
        case .inbox:return "Входящие"
        case .write:return "Написать"
        case .sim:return "SIM и баланс"
        case .shop:return "SIM-магазин"
        case .insertSIM:return "Вставить SIM"
        case .ejectSIM:return "Извлечь SIM"
        case .topUp:return "Пополнить"
        case .backToPhone:return "Назад"
        case .accept:return "Ответить"
        case .decline:return "Отклонить"
        case .hangup:return "Завершить"
        case .conversation:return "Разговор"
        }
    }
    var symbol:String {
        switch self{
        case .missed:return "clock.arrow.circlepath"
        case .contacts:return "person.2.fill"
        case .account:return "simcard.fill"
        case .call:return "phone.fill"
        case .inbox:return "tray.fill"
        case .write:return "square.and.pencil"
        case .sim:return "creditcard.fill"
        case .shop:return "cart.fill"
        case .insertSIM:return "arrow.down.to.line"
        case .ejectSIM:return "eject.fill"
        case .topUp:return "plus.circle.fill"
        case .backToPhone:return "chevron.left"
        case .accept:return "phone.arrow.down.left"
        case .decline:return "phone.down.fill"
        case .hangup:return "xmark"
        case .conversation:return "bubble.left.fill"
        }
    }
    var needsNumber:Bool{self == .call || self == .write}
    var needsText:Bool{self == .write || self == .conversation}
    var needsAmount:Bool{self == .topUp}
    var localPage:BarvikhaPhonePage? {
        switch self{case .sim:return .sim;case .backToPhone:return .home;default:return nil}
    }
    var command:String? {
        switch self{
        case .missed:return "/phone missed"
        case .contacts:return "/phone contacts"
        case .account:return "/phone"
        case .inbox:return "/phone inbox"
        case .shop:return "/simshop"
        case .insertSIM:return "/phone insert"
        case .ejectSIM:return "/phone eject"
        case .accept:return "/phone answer"
        case .decline:return "/phone decline"
        case .hangup:return "/phone hangup"
        case .sim,.backToPhone,.topUp,.call,.write,.conversation:return nil
        }
    }
    func compose(number:String="",text:String="",amount:String="")->String?{
        if needsAmount {
            let input=amount.trimmingCharacters(in:.whitespacesAndNewlines)
            guard (1...5).contains(input.utf8.count),input.utf8.allSatisfy({(48...57).contains($0)}),
                  let value=Int(input),(1...10_000).contains(value)else{return nil}
            return "/phone topup \(value)"
        }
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
