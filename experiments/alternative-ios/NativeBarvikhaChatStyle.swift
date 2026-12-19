// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum BarvikhaChatStyle {
    struct Span:Equatable {let text:String,rgb:UInt32}
    static func serverLine(_ text:String,rgba:UInt32)->String {
        String(format:"{%06X}",rgba >> 8)+text
    }
    static func spans(_ text:String)->[Span] {
        let expression=try! NSRegularExpression(pattern:"\\{([0-9A-Fa-f]{6})\\}")
        let source=String(text.prefix(8192)) as NSString
        var result=[Span](),position=0,rgb:UInt32=0xFFFFFF
        for match in expression.matches(in:source as String,range:NSRange(location:0,length:source.length)) {
            if match.range.location>position {result.append(.init(text:source.substring(with:NSRange(location:position,length:match.range.location-position)),rgb:rgb))}
            rgb=UInt32(source.substring(with:match.range(at:1)),radix:16)!
            position=NSMaxRange(match.range)
        }
        if position<source.length {result.append(.init(text:source.substring(from:position),rgb:rgb))}
        return result
    }
}
#if canImport(UIKit)
extension BarvikhaChatStyle {
    static func attributed(_ lines:[String],font:UIFont)->NSAttributedString {
        let result=NSMutableAttributedString(string:"")
        for (index,line) in lines.enumerated() {
            if index>0 {result.append(NSAttributedString(string:"\n",attributes:[.font:font,.foregroundColor:UIColor.white]))}
            for span in spans(line) {
                let color=UIColor(red:CGFloat((span.rgb >> 16)&255)/255,green:CGFloat((span.rgb >> 8)&255)/255,blue:CGFloat(span.rgb&255)/255,alpha:1)
                result.append(NSAttributedString(string:span.text,attributes:[.font:font,.foregroundColor:color]))
            }
        }
        return result
    }
}
#endif
