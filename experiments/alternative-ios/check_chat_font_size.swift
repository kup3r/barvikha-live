// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main
struct CheckChatFontSize {
    static func main(){
        precondition(CommandLine.arguments.count==3)
        let phase=CommandLine.arguments[1],suite=CommandLine.arguments[2]
        guard let defaults=UserDefaults(suiteName:suite) else{preconditionFailure("Missing isolated suite")}
        var checks=0
        func check(_ value:Bool,_ label:String){precondition(value,label);checks+=1}
        switch phase {
        case "write":
            defaults.removePersistentDomain(forName:suite)
            let options=BarvikhaChatFontSize.allCases
            check(options==[.compact,.standard,.large],"three bounded choices")
            check(options.map(\.hudPoints)==[10,11,15],"known HUD sizes")
            check(options.map(\.historyPoints)==[12,13,18],"known history sizes")
            check(BarvikhaChatFontSize.saved(in:defaults) == .standard,"no setting preserves the old 11/13pt size")
            defaults.set("9000",forKey:BarvikhaChatFontSize.preferenceKey)
            check(BarvikhaChatFontSize.saved(in:defaults) == .standard,"arbitrary or stale values never control the font")
            defaults.set(["large"],forKey:BarvikhaChatFontSize.preferenceKey)
            check(BarvikhaChatFontSize.saved(in:defaults) == .standard,"unexpected defaults type falls back")
            for size in options{
                size.save(in:defaults)
                check(BarvikhaChatFontSize.saved(in:defaults)==size,"choice applies immediately")
            }
            let stored=defaults.persistentDomain(forName:suite)
            check(stored?.count==1 && (stored?[BarvikhaChatFontSize.preferenceKey] as? String)=="large","only the fixed display value is stored")
            check(defaults.synchronize(),"flush the isolated test process before starting the reader")
        case "read":
            check(BarvikhaChatFontSize.saved(in:defaults) == .large,"new process restores the chosen size")
            BarvikhaChatFontSize.reset(in:defaults)
            check(BarvikhaChatFontSize.saved(in:defaults) == .standard,"reset restores the original sizes")
            check(defaults.object(forKey:BarvikhaChatFontSize.preferenceKey)==nil,"reset clears the persisted value")
            defaults.removePersistentDomain(forName:suite)
        default:preconditionFailure("Unknown phase")
        }
        print("Chat font size \(phase): \(checks) checks passed")
    }
}
