import Foundation

/// Server-owned character names; the SA-MP login remains unchanged.
struct BarvikhaPlayerNames {
    struct Record: Equatable {
        let latin: String, russian: String, enabled: Bool
        var display: String {enabled ? russian:latin}
    }
    private(set) var records: [UInt16: Record] = [:]
    static let prefix = "~BVN1~"
    static func valid(_ name: String, latin: Bool = false) -> Bool {
        guard let bytes=name.data(using:.windowsCP1251,allowLossyConversion:false),
              (3...24).contains(bytes.count),String(data:bytes,encoding:.windowsCP1251)==name else {return false}
        return name.unicodeScalars.allSatisfy {s in
            let v=s.value
            return (65...90).contains(v) || (97...122).contains(v) || (48...57).contains(v)
                || "_[]()$@.=".unicodeScalars.contains(s)
                || (!latin && ((0x410...0x44f).contains(v) || v==0x401 || v==0x451))
        }
    }
    /// Only called for actual server ClientMessage RPC93, never player chat.
    mutating func consume(_ line: String) -> UInt16? {
        guard line.hasPrefix(Self.prefix) else {return nil}
        let fields=line.dropFirst(Self.prefix.count).split(separator:"|",omittingEmptySubsequences:false).map(String.init)
        guard fields.count>=2,let id=UInt16(fields[1]),id<1000 else {return nil}
        if fields==["D",String(id)] {records.removeValue(forKey:id);return id}
        guard fields.count==5,fields[0]=="N",["0","1"].contains(fields[2]),Self.valid(fields[3],latin:true),
              fields[4].isEmpty || Self.valid(fields[4]),fields[2]=="0" || !fields[4].isEmpty else {return nil}
        records[id]=Record(latin:fields[3],russian:fields[4],enabled:fields[2]=="1");return id
    }
    mutating func forget(_ id:UInt16) {records.removeValue(forKey:id)}
    mutating func joined(_ id:UInt16,latin:String) {
        if let record=records[id],record.latin != latin {records.removeValue(forKey:id)}
    }
    func display(_ id:UInt16,roster:[UInt16:String],localID:UInt16?,nickname:String,streamName:String?=nil)->String {
        records[id]?.display ?? roster[id] ?? streamName ?? (localID==id ? nickname:"Игрок \(id)")
    }
}
