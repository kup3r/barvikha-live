// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// A manually shared location in the game world, without player/host identifiers.
enum BarvikhaWorldEvidence {
    static func make(report:[String:Any], version:String?, build:String?, cache:String?) -> String? {
        guard report["preparedBarvikha"] as? Bool == true,
              report["characterActive"] as? Bool == true,
              let cell=token(report["activeCell"] as? String, limit:32),
              let p=report["feet"] as? [Float],p.count==3,
              p.allSatisfy({$0.isFinite && abs($0)<=50_000}) else{return nil}
        let orientation=(report["cameraHeading"] as? Float).flatMap {
            $0.isFinite && abs($0)<=10_000 ? decimal($0) : nil
        } ?? "?"
        return """
        ReLive: отчёт об участке карты
        Клиент: \(token(version,limit:16) ?? "?") (\(token(build,limit:10) ?? "?"))
        Кэш: \(token(cache,limit:128) ?? "?")
        Ячейка: \(cell)
        X/Y/Z: \(p.map(decimal).joined(separator:" / "))
        Поворот камеры: \(orientation)
        """
    }

    private static func decimal(_ n:Float) -> String {
        String(format:"%.1f",locale:Locale(identifier:"en_US_POSIX"),Double(n))
    }

    private static func token(_ value:String?,limit:Int) -> String? {
        guard let value,!value.isEmpty,value.utf8.count<=limit,value.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==46 || $0==95
        }) else{return nil}
        return value
    }
}
