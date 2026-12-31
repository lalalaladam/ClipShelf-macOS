import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Temporary {
    static func isTemporary(_ url:URL)->Bool {
        let path=url.standardizedFileURL.path
        return path.hasPrefix(fm.temporaryDirectory.standardizedFileURL.path+"/")
            || path.hasPrefix("/private/tmp/") || path.hasPrefix("/tmp/")
            || path.contains("/shared-pasteboard/items/")
            || path.contains("/com.tencent.xinWeChat/Data/Documents/xwechat_files/") && path.contains("/temp/")
            || path.contains("/com.tencent.xinWeChat/Data/tmp/")
    }
    static func snapshot(_ doc:NSAttributedString,source:String,now:Date)throws {
        let stripped=NSMutableAttributedString(attributedString:doc)
        var keys=[String]()
        var index=0
        while index<doc.length {
            var range=NSRange()
            let attr=doc.attribute(.attachment,at:index,effectiveRange:&range)
            if let att=attr as? NSTextAttachment {
                guard let data=att.fileWrapper?.regularFileContents ?? att.contents,
                      let image=CGImageSourceCreateWithData(data as CFData,nil),
                      let type=CGImageSourceGetType(image),UTType(type as String)?.conforms(to:.image)==true else {
                    throw Issue("富文本包含不支持的附件")
                }
                let name=try Recorder.store(data,date:now)
                for pos in range.location..<NSMaxRange(range) {
                    keys.append("\(pos):"+name)
                }
                stripped.removeAttribute(.attachment,range:range)
                stripped.mutableString.replaceCharacters(in:range,with:String(repeating:" ",count:range.length))
            }
            index=NSMaxRange(range)
        }
        let rtf=try stripped.data(from:NSRange(location:0,length:stripped.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
        let ts=now.timeIntervalSinceReferenceDate
        if !keys.isEmpty {try History.syncImages(source:source)}
        let title=doc.string
        try History.put(6,title,source,paths:[rtf.base64EncodedString()]+keys,time:ts)
    }
    static func record(_ paths:[String],flat:Data?,source:String,now:Date)throws {
        var keys=[String]()
        var storedImage=false
        for path in paths {
            let url=URL(fileURLWithPath:path)
            let ext=url.pathExtension.lowercased()
            if isTemporary(url) {
                if paths.count==1 && ext=="rtfd" {
                    do {
                        let doc=flat.flatMap{NSAttributedString(rtfd:$0,documentAttributes:nil)}
                        let value=try doc ?? NSAttributedString(url:url,options:[.documentType:NSAttributedString.DocumentType.rtfd],documentAttributes:nil)
                        try snapshot(value,source:source,now:now)
                        return
                    } catch { /* Keep the reference when the original cannot be decoded. */ }
                }
                if ["png","jpeg","jpg","tif","tiff","bmp","webp","heic","heif","gif"].contains(ext),
                   let name=try? autoreleasepool(invoking:{try Recorder.store(Data(contentsOf:url),date:now)}) {
                    keys.append(name);storedImage=true
                    continue
                }
            }
            keys.append(path)
        }
        if storedImage {try History.syncImages(source:source)}
        if !storedImage {
            try History.put(2,paths.map{($0 as NSString).lastPathComponent}.joined(separator:" · "),source,paths:paths,time:now.timeIntervalSinceReferenceDate)
        } else if keys.count>1 {
            var items=[Entry]()
            for key in keys {
                if key.hasPrefix("/") {
                    let title=(key as NSString).lastPathComponent
                    let hash=try History.put(2,title,source,paths:[key],time:now.timeIntervalSinceReferenceDate)
                    items.append(Entry(id:0,kind:2,title:title,source:source,hash:hash))
                } else {items.append(Entry(id:0,kind:1,title:"图片",source:source,hash:key))}
            }
            try History.saveGroup(items)
        }
    }
}

extension Entry {
    func restoredDocument(width:CGFloat?=nil)throws->NSAttributedString {
        guard kind==6,let encoded=paths.first,let bytes=Data(base64Encoded:encoded),
              let doc=NSMutableAttributedString(rtf:bytes,documentAttributes:nil) else{throw Issue("富文本数据不可用")}
        for ref in paths.dropFirst() {
            let p=ref.split(separator:":")
            guard p.count==2,let pos=Int(p[0]),pos>=0,pos<doc.length,
                  p[1].range(of:"^[0-9a-f]{64}[.]png$",options:.regularExpression) != nil else{throw Issue("图片引用不可用")}
            let name=String(p[1])
            let url=historyRoot.appendingPathComponent(name)
            try DocumentIssue.check(url)
            let data=try Data(contentsOf:url,options:.mappedIfSafe)
            let wrapper=FileWrapper(regularFileWithContents:data)
            wrapper.preferredFilename="Image-\(pos).png"
            let attachment=NSTextAttachment(fileWrapper:wrapper)
            if let width=width,let image=NSImage(data:data),image.size.width>width {
                image.size=NSSize(width:width,height:width*image.size.height/image.size.width)
                attachment.attachmentCell=NSTextAttachmentCell(imageCell:image)
                attachment.bounds=NSRect(origin:.zero,size:image.size)
            }
            doc.replaceCharacters(in:NSRange(location:pos,length:1),with:NSAttributedString(attachment:attachment))
        }
        return doc
    }
    func pieces()->[Entry] {
        guard kind==6 else{return [self]}
        var result=[Entry]()
        var start=0
        let parts=title.components(separatedBy:"\u{fffc}")
        for (i,ref) in paths.dropFirst().enumerated() {
            let key=String(ref.split(separator:":").last ?? "")
            if i<parts.count && !parts[i].isEmpty {result.append(Entry(id:id,kind:0,title:parts[i],source:source,hash:hash+"-t"+String(i)))}
            result.append(Entry(id:id,kind:1,title:"图片",source:source,hash:key,linked:historyRoot.appendingPathComponent(key)))
            start=i+1
        }
        let end=parts.dropFirst(start).joined(separator:"\u{fffc}")
        if !end.isEmpty {result.append(Entry(id:id,kind:0,title:end,source:source,hash:hash+"-end"))}
        for i in result.indices where i>0 {result[i].inline=true}
        return result
    }
}
