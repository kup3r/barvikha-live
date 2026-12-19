// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The preference stores a fixed display option, never chat or player data.
enum BarvikhaChatFontSize:String,CaseIterable {
    case compact,standard,large

    static let preferenceKey="barvikha.chatFontSize"
    var title:String {
        switch self {
        case .compact:return "Маленький"
        case .standard:return "Обычный"
        case .large:return "Крупный"
        }
    }
    var hudPoints:CGFloat {
        switch self {
        case .compact:return 10
        case .standard:return 11
        case .large:return 15
        }
    }
    var historyPoints:CGFloat {
        switch self {
        case .compact:return 12
        case .standard:return 13
        case .large:return 18
        }
    }
    static func saved(in defaults:UserDefaults = .standard)->Self {
        defaults.string(forKey:preferenceKey).flatMap(Self.init(rawValue:)) ?? .standard
    }
    func save(in defaults:UserDefaults = .standard){defaults.set(rawValue,forKey:Self.preferenceKey)}
    static func reset(in defaults:UserDefaults = .standard){defaults.removeObject(forKey:preferenceKey)}
}
