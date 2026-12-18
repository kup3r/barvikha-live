// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// A single resource basename, not a path. The authored Barvikha catalogue
/// contains names such as arm-gen and kop-dps; atlas decoding allows these too.
enum BarvikhaModelNamespace {
    enum Invalid:Error,LocalizedError {
        case table(String),entry(String,String)
        var errorDescription:String? {
            switch self {
            case .table(let kind):return "invalid \(kind) model table"
            case .entry(let kind,let id):return "invalid \(kind) model namespace at ID \(id)"
            }
        }
    }
    static func valid(_ value:String)->Bool {
        (1...40).contains(value.utf8.count) && value.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0==95 || $0==45
        }
    }
    static func tables(_ index:[String:Any])throws->[String:[String:String]] {
        var result=[String:[String:String]]()
        for kind in ["vehicles","peds","weapons"] {
            guard let table=index[kind]as?[String:String],!table.isEmpty,table.count<=1024 else{throw Invalid.table(kind)}
            for (id,model) in table {
                guard Int(id).map({(0...65535).contains($0)})==true,valid(model) else{throw Invalid.entry(kind,id)}
            }
            result[kind]=table
        }
        return result
    }
}
