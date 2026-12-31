import AppKit
import ImageIO

private func escapedRTF(_ text:String) -> String {
    var result=""
    for unit in text.utf16 {
        switch unit {
        case 10: result+="\\line "
        case 9: result+="\\tab "
        case 92,123,125:result+="\\"+String(UnicodeScalar(unit)!)
        case 32...126:result+=String(UnicodeScalar(unit)!)
        default:result+="\\u\(Int16(bitPattern:unit))?"
        }
    }
    return result
}
private func hexPNG(_ data:Data)->String {
    let digits=Array("0123456789abcdef".utf8)
    var out=[UInt8]()
    out.reserveCapacity(data.count*2)
    for b in data {out.append(digits[Int(b>>4)]);out.append(digits[Int(b&15)])}
    return String(decoding:out,as:UTF8.self)
}
func richItem(_ rows:[Entry]) throws -> NSPasteboardItem {
    let doc=NSMutableAttributedString(string:"")
    var rtf="{\\rtf1\\ansi\\uc1\\deff0{\\fonttbl{\\f0\\fnil Helvetica;}}\\f0\\fs24 "
    var html="<html><head><meta charset=\"utf-8\"></head><body><!--StartFragment-->"
    var plain=[String]()
    for (index,entry) in rows.enumerated(){
        if index>0 {doc.append(NSAttributedString(string:"\n"))}
        if entry.kind==6 {doc.append(try entry.restoredDocument())}
        else if entry.kind==0 {doc.append(NSAttributedString(string:entry.title))}
        else {
            let f=FileWrapper(regularFileWithContents:try pngData(entry))
            f.preferredFilename="Image-\(index+1).png"
            doc.append(NSAttributedString(attachment:NSTextAttachment(fileWrapper:f)))
        }
    }
    for (index,row) in rows.flatMap({$0.pieces()}).enumerated() {
        if index>0 && !row.inline {rtf+="\\par ";html+="<br>"}
        if row.kind==0 {
            let s=row.title.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
            plain.append(s)

            rtf+=escapedRTF(s)
            html+="<span style=\"white-space:pre-wrap\">"+s.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\n",with:"<br>")+"</span>"
        } else {
            let data=try pngData(row)
            guard let src=CGImageSourceCreateWithData(data as CFData,nil),
                  let props=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [String:Any],
                  let w=props[kCGImagePropertyPixelWidth as String] as? Int,
                  let h=props[kCGImagePropertyPixelHeight as String] as? Int else {throw Issue("无法读取图片尺寸")}
            html+="<img src=\"data:image/png;base64,"+data.base64EncodedString()+"\">"
            rtf+="{\\pict\\pngblip\\picw\(w)\\pich\(h)\\picwgoal\(w*15)\\pichgoal\(h*15) "+hexPNG(data)+"}"
        }
    }
    let bytes=Data((html+"<!--EndFragment--></body></html>").utf8)
    let archive:[String:Any]=["WebMainResource":["WebResourceData":bytes,"WebResourceMIMEType":"text/html","WebResourceTextEncodingName":"UTF-8","WebResourceURL":"about:blank","WebResourceFrameName":""] as [String:Any],"WebSubresources":[]]
    let web=try PropertyListSerialization.data(fromPropertyList:archive,format:.binary,options:0)
    let item=NSPasteboardItem()
    guard let rtfd=doc.rtfd(from:NSRange(location:0,length:doc.length),documentAttributes:[:]),
          item.setData(rtfd,forType:.rtfd),
          item.setData(bytes,forType:.html),
          item.setData(web,forType:.init("com.apple.webarchive")),
          item.setData(Data((rtf+"}").utf8),forType:.rtf),
          item.setString(plain.joined(separator:"\n"),forType:.string)
    else {throw Issue("图文打包失败")}
    return item
}
