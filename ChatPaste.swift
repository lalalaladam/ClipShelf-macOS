import AppKit
enum ChatPart {
    case text(String)
    case png(Data)
    static func prepare(_ items:[Entry]) throws ->[ChatPart] {
        let text=items.filter{$0.kind==0}.map{$0.title}.joined(separator:"\n")
        var result:[ChatPart]=text.isEmpty ? []:[.text(text)]
        for item in items where item.kind==1 {
            result.append(.png(try pngData(item)))
        }
        return result
    }
    func write(_ b:NSPasteboard)->Bool {
        b.clearContents()
        switch self {
        case .text(let s):return b.setString(s,forType:.string)
        case .png(let data):return b.setData(data,forType:.png)
        }
    }
}
func axValue(_ element:AXUIElement,_ attr:String)->CFTypeRef? {
    var value:CFTypeRef?
    return AXUIElementCopyAttributeValue(element,attr as CFString,&value) == .success ? value:nil
}
func chatDomain(_ s:String)->Bool {
    guard let u=URL(string:s),u.scheme=="https",let host=u.host?.lowercased() else{return false}
    return ["chatgpt.com","chat.openai.com"].contains(host)
}
func chatDestination(_ dest:NSRunningApplication)->Bool {
    let id=dest.bundleIdentifier ?? ""
    if ["com.openai.codex","com.openai.chat"].contains(id){return true}
    guard AXIsProcessTrusted(),["com.google.Chrome","com.apple.Safari","company.thebrowser.Browser","com.microsoft.edgemac","org.mozilla.firefox","com.brave.Browser"].contains(id) else{return false}
    let appAX=AXUIElementCreateApplication(dest.processIdentifier)
    AXUIElementSetMessagingTimeout(appAX,0.15)
    if let win=axValue(appAX,"AXFocusedWindow"),CFGetTypeID(win)==AXUIElementGetTypeID(),
       let url=axValue(win as! AXUIElement,"AXDocument") as? String,chatDomain(url){return true}
    var obj=axValue(appAX,"AXFocusedUIElement")
    for _ in 0..<20 {
        guard let node=obj,CFGetTypeID(node)==AXUIElementGetTypeID() else{break}
        let el=node as! AXUIElement
        if axValue(el,"AXRole") as? String=="AXWebArea" {
            let v=axValue(el,"AXURL")
            return chatDomain((v as? URL)?.absoluteString ?? (v as? String ?? ""))
        }
        obj=axValue(el,"AXParent")
    }
    return false
}
final class PendingChat {
    var monitor:Any?
    var timer:Timer?
    var activation:NSObjectProtocol?
    var images=[Entry]()
    var token=0
    var run=0
    var plain=false
    var busy=false
    var forced:pid_t?
    var text=""
    var rich=[(NSPasteboard.PasteboardType,Data)]()
    let board:NSPasteboard
    init(_ b:NSPasteboard = .general){board=b}
    func stop(){
        if let m=monitor {NSEvent.removeMonitor(m)}
        if let a=activation {NSWorkspace.shared.notificationCenter.removeObserver(a)}
        activation=nil;monitor=nil
        timer?.invalidate();timer=nil
        run+=1;images=[];rich=[];text="";busy=false;forced=nil
    }
    func valid()->Bool{
        if board.changeCount != token {stop();return false}
        return !images.isEmpty
    }
    func wrote(){
        token=board.changeCount
        if board.name == NSPasteboard.general.name {Recorder.previous=token}
    }
    func publish(_ asText:Bool,force:Bool=false){
        guard valid(),force || plain != asText else{return}
        if asText {
            guard ChatPart.text(text).write(board) else{stop();return}
        }else{
            let item=NSPasteboardItem()
            for (type,data) in rich {item.setData(data,forType:type)}
            board.clearContents()
            guard board.writeObjects([item]) else{stop();return}
        }
        plain=asText;wrote()
    }
    func wantsText(_ dest:NSRunningApplication)->Bool{
        if dest.bundleIdentifier=="com.tencent.xinWeChat" {return false}
        return forced==dest.processIdentifier || chatDestination(dest)
    }
    func sync(){
        guard valid(),let dest=NSWorkspace.shared.frontmostApplication,dest.processIdentifier != getpid() else{return}
        if busy {return}
        publish(wantsText(dest))
    }
    func arm(_ rows:[Entry],initial:NSRunningApplication?,manual:Bool=false,testing:Bool=false)throws{
        let item=try richItem(rows)
        let formats=item.types.compactMap{t in item.data(forType:t).map{(t,$0)}}
        stop()
        rich=formats
        text=rows.filter{$0.kind==0 || $0.kind==6}.map{$0.kind==6 ? $0.title.replacingOccurrences(of:"\u{fffc}",with:""):$0.title}.joined(separator:"\n")
        images=rows.flatMap{$0.pieces()}.filter{$0.kind==1}
        forced=manual ? initial?.processIdentifier:nil
        token=board.changeCount
        publish(initial.map(wantsText) ?? false,force:true)
        guard !images.isEmpty else{throw Issue("组合写入失败")}
        if testing{return}
        activation=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in
            guard let self=self,self.valid() else{return}
            if self.busy {self.run+=1;self.busy=false;self.publish(true,force:true)}
            self.sync()
        }
        timer=Timer.scheduledTimer(withTimeInterval:0.55,repeats:true){[weak self] _ in self?.sync()}
        guard AXIsProcessTrusted() else{return}
        monitor=NSEvent.addGlobalMonitorForEvents(matching:.keyDown){[weak self] e in
            guard !e.isARepeat,e.keyCode==9,e.modifierFlags.intersection([.command,.shift,.option,.control]) == .command,
                  let dest=NSWorkspace.shared.frontmostApplication else{return}
            self?.handle(dest)
        }
    }
    func handle(_ dest:NSRunningApplication){
        guard valid(),!busy,dest.isActive,wantsText(dest) else{return}
        let ax=AXUIElementCreateApplication(dest.processIdentifier)
        guard let field=axValue(ax,"AXFocusedUIElement") else{return}
        busy=true;run+=1
        next(0,run,dest,ax,field)
    }
    func next(_ i:Int,_ current:Int,_ dest:NSRunningApplication,_ ax:AXUIElement,_ field:CFTypeRef){
        DispatchQueue.main.asyncAfter(deadline:.now()+(i==0 ? 0.5:0.85)){
            guard self.run==current,self.valid() else{return}
            guard i<self.images.count,dest.isActive,!dest.isTerminated,!shelf.window.isVisible,
                  let f=axValue(ax,"AXFocusedUIElement"),CFEqual(f,field),
                  let d=try? pngData(self.images[i]),dest.isActive,self.valid(),
                  ChatPart.png(d).write(self.board) else{
                self.busy=false;self.publish(true,force:true);self.sync();return
            }
            self.wrote()
            for down in [true,false] {
                let event=CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:down)
                event?.flags = .maskCommand;event?.postToPid(dest.processIdentifier)
            }
            self.next(i+1,current,dest,ax,field)
        }
    }
}
