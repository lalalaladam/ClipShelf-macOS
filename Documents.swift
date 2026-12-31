import AppKit
import Quartz
import PDFKit

enum DocumentIssue: String, LocalizedError {
    case missing="原文件不存在"
    case denied="没有读取权限"
    case unknown="无法读取文件"
    case invalidImage="无法解码图片"
    case expired="图片缓存不存在，可能已过期"
    var errorDescription:String? {rawValue}
    static func classify(_ error:Error)->DocumentIssue {
        if let issue=error as? DocumentIssue {return issue}
        let e=error as NSError
        if (e.domain==NSCocoaErrorDomain && [4,260].contains(e.code)) ||
            (e.domain==NSPOSIXErrorDomain && [Int(ENOENT),Int(ENOTDIR)].contains(e.code)) {return .missing}
        if (e.domain==NSCocoaErrorDomain && e.code==257) ||
            (e.domain==NSPOSIXErrorDomain && [Int(EPERM),Int(EACCES)].contains(e.code)) {return .denied}
        return .unknown
    }
    static func check(_ url:URL)throws {
        if access(url.path,R_OK) != 0 {
            let issue=classify(NSError(domain:NSPOSIXErrorDomain,code:Int(errno)))
            if issue == .missing && url.deletingLastPathComponent().standardizedFileURL == historyRoot.standardizedFileURL {throw DocumentIssue.expired}
            throw issue
        }
    }
}
final class DocumentPane:NSView {
    let pdf=PDFView()
    private(set) var quick:QLPreviewView?
    let controls=NSStackView()
    let pager=NSView()
    let back=NSButton(),forward=NSButton()
    let pageNumber=NSTextField(labelWithString:"—")
    var slideTotal:Int?
    var slideTimer:Timer?
    var missing=IndexSet()
    var onLocate:((Int,URL)throws->Void)?
    var files=[URL]()
    var index=0
    var token=0
    let message=NSTextField(wrappingLabelWithString:"")
    lazy var locate=NSButton(title:"选择原文件…",target:self,action:#selector(authorize))
    override init(frame:NSRect){
        super.init(frame:frame)
        isHidden=true
        let area=NSRect(x:0,y:36,width:frame.width,height:frame.height-36)
        pdf.frame=area;pdf.autoScales=true;pdf.displayMode = .singlePageContinuous
        pdf.displayDirection = .vertical;pdf.displaysPageBreaks=true
        addSubview(pdf)
        message.frame=NSRect(x:15,y:205,width:frame.width-30,height:86)
        message.alignment = .center;message.textColor = .secondaryLabelColor
        addSubview(message)
        locate.frame=NSRect(x:frame.width/2-75,y:157,width:150,height:32)
        addSubview(locate)
        controls.frame=NSRect(x:3,y:0,width:frame.width-6,height:34)
        controls.spacing=5;controls.distribution = .gravityAreas
        addSubview(controls)
        pager.frame=NSRect(x:frame.width-137,y:0,width:134,height:34)
        pager.isHidden=true;addSubview(pager)
        for (button,x,icon,title) in [(back,0,"chevron.left","上一页"),(forward,104,"chevron.right","下一页")] {
            button.frame=NSRect(x:x,y:4,width:30,height:26)
            button.image=NSImage(systemSymbolName:icon,accessibilityDescription:title)
            button.imagePosition = .imageOnly;button.bezelStyle = .regularSquare
            button.isBordered=false;button.toolTip=title
            button.target=self;button.action=#selector(turnSlide(_:))
            pager.addSubview(button)
        }
        pageNumber.frame=NSRect(x:30,y:9,width:74,height:16)
        pageNumber.alignment = .center
        pageNumber.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
        pager.addSubview(pageNumber)
    }
    required init?(coder:NSCoder){fatalError()}
    func reset(){
        token+=1
        slideTimer?.invalidate();slideTimer=nil
        pager.isHidden=true;controls.frame.size.width=bounds.width-6
        pdf.document=nil;pdf.isHidden=true
        quick?.close();quick?.removeFromSuperview();quick=nil
        message.stringValue="";locate.isHidden=true
        for v in controls.arrangedSubviews {controls.removeArrangedSubview(v);v.removeFromSuperview()}
        files=[];isHidden=true
    }
    func button(_ name:String,_ action:Selector){
        let b=NSButton(title:name,target:self,action:action)
        b.controlSize = .small;controls.addArrangedSubview(b)
    }
    func show(_ urls:[URL],at position:Int=0) {
        reset()
        guard urls.indices.contains(position) else{return}
        files=urls;index=position;isHidden=false
        let url=urls[position],current=token
        if urls.count>1 {
            button("‹",#selector(previousFile))
            controls.addArrangedSubview(NSTextField(labelWithString:"\(index+1)/\(urls.count)"))
            button("›",#selector(nextFile))
        }
        let name=NSTextField(labelWithString:url.lastPathComponent)
        name.lineBreakMode = .byTruncatingMiddle;name.toolTip=url.path
        name.font = .systemFont(ofSize:11)
        name.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        controls.addArrangedSubview(name)
        if missing.contains(index) {
            message.stringValue="无法定位原文件，请重新关联"
            locate.isHidden=false
            return
        }
        message.stringValue="正在载入…"
        DispatchQueue.main.asyncAfter(deadline:.now()+0.09){[weak self] in
            guard self?.token==current else{return}
            DispatchQueue.global(qos:.userInitiated).async {
                var problem:String?
                var denied=false
                var document:PDFDocument?
                do {
                    try DocumentIssue.check(url)
                    let values=try url.resourceValues(forKeys:[.isDirectoryKey])
                    if values.isDirectory != true {
                        let handle=try FileHandle(forReadingFrom:url);try handle.close()
                    }
                    if url.pathExtension.lowercased()=="pdf" {
                        document=PDFDocument(url:url)
                        if document==nil {try DocumentIssue.check(url);problem="无法解析 PDF，请检查文件格式"}
                        else if document?.isLocked==true {problem="PDF 已加密，请在外部应用中解锁后查看"}
                    }
                }catch{let reason=DocumentIssue.classify(error);problem=reason.rawValue;denied=reason == .denied}
                let slides=["pptx","pptm","ppsx","ppsm"].contains(url.pathExtension.lowercased())
                let total=slides && problem==nil ? slideCount(url):nil
                let result=document,issue=problem,offerAccess=denied
                DispatchQueue.main.async { [weak self] in
                    guard let self=self,self.token==current else{return}
                    self.message.stringValue=issue ?? ""
                    if issue != nil {self.locate.isHidden = !offerAccess;return}
                    if let doc=result {
                        self.pdf.document=doc;self.pdf.isHidden=false;self.pdf.autoScales=true
                        self.button("−",#selector(self.smaller));self.button("适合",#selector(self.fit))
                        self.button("+",#selector(self.larger))
                    } else if let q=QLPreviewView(frame:self.pdf.frame,style:.normal) {
                        q.autostarts=false;q.shouldCloseWithWindow=false
                        self.quick=q;self.addSubview(q);q.previewItem=url as NSURL
                        if slides {self.startSlides(total)}
                    } else {self.message.stringValue="无法内嵌预览，请按空格快速查看"}
                }
            }
        }
    }
    @objc func previousFile(){show(files,at:(index+files.count-1)%files.count)}
    @objc func nextFile(){show(files,at:(index+1)%files.count)}
    @objc func smaller(){pdf.zoomOut(nil)}
    @objc func larger(){pdf.zoomIn(nil)}
    @objc func fit(){pdf.autoScales=true}
    @objc func authorize(){
        guard files.indices.contains(index) else{return}
        let old=files[index],panel=NSOpenPanel()
        panel.canChooseDirectories=true
        panel.directoryURL=old.deletingLastPathComponent()
        panel.message="请选择原文件 "+old.lastPathComponent
        guard panel.runModal() == .OK,let chosen=panel.url else{return}
        if let action=onLocate {do{try action(index,chosen)}catch{message.stringValue=error.localizedDescription};return}
        guard chosen.standardizedFileURL==old.standardizedFileURL else{message.stringValue="原文件位置不同，请重新复制该文件";return}
        show(files,at:index)
    }
}

// Count slides in presentation order without extracting the presentation to disk.
private func slideCount(_ url:URL)->Int? {
    let task=Process(),pipe=Pipe()
    task.executableURL=URL(fileURLWithPath:"/usr/bin/unzip")
    task.arguments=["-p",url.path,"ppt/presentation.xml"]
    task.standardOutput=pipe;task.standardError=FileHandle.nullDevice
    task.standardInput=FileHandle.nullDevice
    do {
        try task.run()
        defer {pipe.fileHandleForReading.closeFile();task.waitUntilExit()}
        var data=Data()
        while let chunk=try pipe.fileHandleForReading.read(upToCount:65536),!chunk.isEmpty {
            guard data.count+chunk.count<=4*1024*1024 else{return nil}
            data.append(chunk)
        }
        guard let xml=try? XMLDocument(data:data,options:.nodeLoadExternalEntitiesNever),
              let nodes=try? xml.nodes(forXPath:"/*/*[local-name()='sldIdLst']/*[local-name()='sldId']"),
              !nodes.isEmpty else{return nil}
        return nodes.count
    } catch {return nil}
}

extension DocumentPane {
    func startSlides(_ total:Int?) {
        slideTotal=total
        controls.frame.size.width=bounds.width-145
        pager.isHidden=false
        let timer=Timer(timeInterval:0.25,repeats:true){[weak self] _ in self?.syncSlides()}
        slideTimer=timer
        RunLoop.main.add(timer,forMode:.common)
        syncSlides()
    }
    // Quick Look's display state is opaque. Fall back to native preview if unavailable.
    var slideIndex:Int? {
        guard let state=quick?.displayState as? [String:Any],
              let n=state["CurrentPage"] as? Int,n>=0,n<1000000 else{return nil}
        return n
    }
    func syncSlides(){
        guard let n=slideIndex else {
            pageNumber.stringValue="—"
            back.isEnabled=false;forward.isEnabled=false
            pageNumber.toolTip="页码不可用，可按空格快速查看"
            return
        }
        if let total=slideTotal,n>=total {slideTotal=nil}
        pageNumber.stringValue=slideTotal.map{"\(n+1) / \($0)"} ?? "第 \(n+1) 页"
        pageNumber.toolTip=nil
        back.isEnabled=n>0
        forward.isEnabled=slideTotal.map{n+1<$0} ?? true
    }
    @objc func turnSlide(_ sender:NSButton){
        guard let n=slideIndex,var state=quick?.displayState as? [String:Any] else{return}
        let next=n+(sender===forward ? 1:-1)
        guard next>=0,next<(slideTotal ?? Int.max) else{return}
        state["CurrentPage"]=next
        quick?.displayState=state
        syncSlides()
    }
}
