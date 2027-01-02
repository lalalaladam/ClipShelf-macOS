import Carbon
import Quartz
import CryptoKit
import AppKit
import SQLite3
import ImageIO
import UniformTypeIdentifiers

let fm = FileManager.default
let cache = CommandLine.arguments.contains("--test") ? fm.temporaryDirectory.appendingPathComponent(UUID().uuidString) : fm.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent((Bundle.main.bundleIdentifier ?? "io.github.lalalaladam.clipshelf.macos") + "/Exports")
struct Issue: LocalizedError {
    var message:String
    init(_ s:String){message=s}
    var errorDescription:String? { message }
}
func expanded(_ rows:[Entry])->[Entry] {
    var seen=Set<String>()
    return rows.flatMap{[4,5].contains($0.kind) ? $0.members:[$0]}.filter{seen.insert($0.hash).inserted}
}
struct Entry {
    var snippet:Snippet?
    var members=[Entry]()
    var inline=false
    let id:Int64, kind:Int
    var title:String
    let source:String, hash:String
    var unresolved=IndexSet()
    var linked:URL?=nil
    var time:Double=0
    var paths=[String]()
    var isImageRow:Bool {
        switch kind {
        case 1: return true
        case 2:
            return !paths.isEmpty && paths.allSatisfy {
                UTType(filenameExtension:($0 as NSString).pathExtension)?.conforms(to:.image)==true
            }
        case 4,5: return !members.isEmpty && members.allSatisfy(\.isImageRow)
        default: return false
        }
    }
    var url:URL {linked ?? historyRoot.appendingPathComponent(hash)}
    func files() throws -> [URL] {
        guard unresolved.isEmpty else {throw Issue("请先重新关联失联文件")}
        guard !paths.isEmpty, paths.allSatisfy({$0.hasPrefix("/")}) else {throw Issue("无法解析文件路径")}
        return paths.map{URL(fileURLWithPath:$0)}
    }
    func recognizingImage() -> Entry {
        guard kind==2,let paths=try? files(),paths.count==1,let path=paths.first,
              ["png","jpg","jpeg","heic","heif","bmp","tiff","tif","webp"].contains(path.pathExtension.lowercased()) else{return self}
        var image=Entry(id:id,kind:1,title:path.lastPathComponent,source:source,hash:hash,linked:path)
        image.paths=self.paths;image.time=time
        return image
    }
    var imageIssue:DocumentIssue {
        do {try DocumentIssue.check(url);return .invalidImage}
        catch {return DocumentIssue.classify(error)}
    }
    var unavailable:String {imageIssue.rawValue}
    func image(_ size:Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:size,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return nil}
        return NSImage(cgImage:cg,size:.zero)
    }
}
func cleanup(_ board:NSPasteboard) {
    guard let dirs=try? fm.contentsOfDirectory(at:cache,includingPropertiesForKeys:[.creationDateKey]) else{return}
    guard let items=board.pasteboardItems else{return}
    let current=items.compactMap{$0.string(forType:.fileURL)}.compactMap{URL(string:$0)?.standardizedFileURL.path}
    for dir in dirs {
        guard let info=try? dir.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.creationDateKey,.contentModificationDateKey]), info.isSymbolicLink==false else{continue}
        let legacy=UUID(uuidString:dir.lastPathComponent) != nil
        let png=dir.lastPathComponent.range(of:"^Image-[a-f0-9]{64}[.]png$",options:.regularExpression) != nil && info.isRegularFile==true
        let path=dir.standardizedFileURL.path
        guard legacy || png, let date=legacy ? info.creationDate : info.contentModificationDate,
              date.timeIntervalSinceNow < -604800,!current.contains(where:{$0==path || $0.hasPrefix(path+"/")}) else{continue}
        try? fm.removeItem(at:dir)
    }
}
func cachedPNG(_ row:Entry) throws -> URL {
    let data:Data
    do {data=try Data(contentsOf:row.url,options:.mappedIfSafe)} catch {throw Issue(row.unavailable)}
    let key=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
    let url=cache.appendingPathComponent("Image-"+key+".png")
    try fm.createDirectory(at:cache,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    if let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),info.isRegularFile==true,info.isSymbolicLink==false,(info.fileSize ?? 0)>0 {
        try fm.setAttributes([.modificationDate:Date()],ofItemAtPath:url.path)
    } else {
        if row.url.deletingLastPathComponent().standardizedFileURL == historyRoot.standardizedFileURL, clonefile(row.url.path,url.path,0)==0 {
            try fm.setAttributes([.modificationDate:Date()],ofItemAtPath:url.path)
            return url
        }
        try pngData(row).write(to:url,options:.atomic)
    }
    return url
}
func pngData(_ row:Entry) throws -> Data {
    if row.linked != nil && row.url.pathExtension.lowercased()=="png" {
        guard let data=try? Data(contentsOf:row.url),data.starts(with:[137,80,78,71,13,10,26,10]),
              let src=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetStatus(src) == .statusComplete else {throw Issue(row.unavailable)}
        return data
    }
    let bytes=NSMutableData()
    guard let src=CGImageSourceCreateWithURL(row.url as CFURL,nil) else {throw row.imageIssue}
    guard let dst=CGImageDestinationCreateWithData(bytes,UTType.png.identifier as CFString,1,nil) else {throw Issue("无法创建 PNG")}
    CGImageDestinationAddImageFromSource(dst,src,0,nil)
    guard CGImageDestinationFinalize(dst) else {throw Issue("PNG 转换失败")}
    return bytes as Data
}
func export(_ rows:[Entry],_ board:NSPasteboard) throws -> Int {
    guard !rows.isEmpty else {throw Issue("请先选择记录")}
    var objects=[NSPasteboardWriting]()
    if rows.contains(where:{$0.kind==6}) {
        guard !rows.contains(where:{$0.kind==2}) else{throw Issue("富文本和普通文件请分开复制")}
        objects=[try richItem(rows)]
    } else if rows.allSatisfy({$0.kind==0}) {
        objects=[rows.map{$0.title}.joined(separator:"\n") as NSString]
    } else if rows.contains(where:{$0.kind==0}) {
        guard !rows.contains(where:{$0.kind==2}) else {throw Issue("文本可与图片混选，请取消文件选择")}
        objects=[try richItem(rows)]
    } else {
        for row in rows {
            try autoreleasepool {
                if row.kind==2 {
                    for url in try row.files(){
                        try DocumentIssue.check(url)
                        objects.append(url as NSURL)
                    }
                } else {
                    let url=try cachedPNG(row)
                    objects.append(url as NSURL)
                }
            }
        }
    }
    board.clearContents()
    guard board.writeObjects(objects) else {throw Issue("剪贴板写入失败")}
    return rows.contains{$0.kind==0} ? rows.count : objects.count
}
let app=NSApplication.shared
func copyPaths(_ selection:[Entry],to board:NSPasteboard)throws -> (count:Int,skipped:Bool) {
    let rows=try Recorder.queue.sync {try History.resolve(expanded(selection))}
    var paths=[String](),seen=Set<String>(),skipped=false
    for row in rows.flatMap({$0.pieces()}) {
        let urls:[URL]
        if row.kind==1 && row.paths.isEmpty {urls=[row.url]}
        else if row.kind==2 || row.kind==1 {urls=try row.files()}
        else {skipped=true;continue}
        for url in urls where seen.insert(url.path).inserted {
            guard fm.fileExists(atPath:url.path) else {throw Issue("文件已失效，未复制路径")}
            paths.append(url.path)
        }
    }
    guard !paths.isEmpty else {throw Issue("没有可复制的路径，⌘C 可复制内容")}
    board.clearContents()
    guard board.setString(paths.joined(separator:"\n"),forType:.string) else {throw Issue("路径复制失败")}
    Recorder.record(board,source:"ClipShelf")
    return (paths.count,skipped)
}

final class HistoryTable:NSTableView {
    // Row labels and keyword hints are display-only. Route their clicks to the table.
    override func hitTest(_ point:NSPoint)->NSView? {
        let hit=super.hitTest(point)
        if hit is NSTextField || hit is NSImageView || hit is NSTableCellView {return self}
        return hit
    }
    var snippetMenu:((Int)->NSMenu?)?
    override func menu(for event:NSEvent)->NSMenu? {
        snippetMenu?(row(at:convert(event.locationInWindow,from:nil)))
    }
    override func rightMouseDown(with event:NSEvent) {
        if let menu=menu(for:event) { NSMenu.popUpContextMenu(menu,with:event,for:self) }
    }

    override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) {rightMouseDown(with:event); return }
        if window?.isKeyWindow==false,event.clickCount==1,
           event.modifierFlags.intersection([.shift,.command,.control,.option]).isEmpty {
            let index=row(at:convert(event.locationInWindow,from:nil))
            if index>=0 {selectRowIndexes([index],byExtendingSelection:false)}
        }
        super.mouseDown(with:event)
    }
}
final class HistoryRow:NSTableRowView {
    override var interiorBackgroundStyle:NSView.BackgroundStyle { .normal }
    override func drawSelection(in dirtyRect:NSRect) {
        let dark=NSAppearance.currentDrawing().bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        NSColor.systemBlue.withAlphaComponent(dark ? 0.32:0.15).setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:8,yRadius:8).fill()
    }
    override var isEmphasized:Bool {
        get { true }
        set { super.isEmphasized=true }
    }
}
class Shelf:NSObject,NSTableViewDataSource,NSTableViewDelegate,NSTextFieldDelegate,NSApplicationDelegate {
    let window=Popup(contentRect:NSMakeRect(0,0,840,538),styleMask:[.borderless],backing:.buffered,defer:false)
    let search=NSTextField()
    let documents=DocumentPane(frame:NSMakeRect(395,49,430,446))
    var inLibrary=false
    var manager:SnippetManager?
    let manageButton=NSButton(title:"",target:nil,action:nil)
    let snippetLink=NSButton(title:"",target:nil,action:nil)
    let addSnippet=NSButton(title:"＋ 添加 Snippet",target:nil,action:nil)
    let editSnippet=NSButton(title:"编辑…",target:nil,action:nil)
    let table=HistoryTable(), preview=NSImageView(), detail=NSTextView(), pane=PreviewScrollView()
    final class Notice:NSTextField {
        override var stringValue:String {
            didSet {isHidden=stringValue.isEmpty || stringValue.hasPrefix("已载入 ")}
        }
    }
    let status=Notice(labelWithString:"")
    let metadata=NSTextField(labelWithString:"")
    let summary=NSTextField(labelWithString:"")
    let sizes=OperationQueue()
    let lengths=NSCache<NSString,NSNumber>()
    var generation=0
    func showSize(_ items:[Entry]) {
        generation += 1
        let token=generation
        sizes.cancelAllOperations()
        let images=items.filter{$0.kind==1}
        let prefix="图片 \(images.count) 张 · PNG 合计 "
        summary.stringValue=images.isEmpty ? "" : prefix+"计算中…"
        guard !images.isEmpty else{return}
        let job=BlockOperation()
        job.addExecutionBlock { [weak self,weak job] in
            guard let self=self else{return}
            var total=0
            for row in images {
                if job?.isCancelled != false {return}
                let key=row.hash as NSString
                if let size=self.lengths.object(forKey:key){total+=size.intValue;continue}
                guard let n=autoreleasepool(invoking:{try? pngData(row).count}) else {
                    DispatchQueue.main.async {if token==self.generation {self.summary.stringValue=prefix+"无法计算，请刷新"}}
                    return
                }
                self.lengths.setObject(NSNumber(value:n),forKey:key)
                total+=n
            }
            let label=prefix+ByteCountFormatter.string(fromByteCount:Int64(total),countStyle:.file)
            DispatchQueue.main.async {if token==self.generation {self.summary.stringValue=label}}
        }
        sizes.addOperation(job)
    }
    static let imageDate:DateFormatter = {
        let formatter=DateFormatter()
        formatter.dateFormat="yyyy-MM-dd HH:mm:ss"
        return formatter
    }()
    var rows=[Entry]()
    var selected:[Entry] {table.selectedRowIndexes.compactMap{rows.indices.contains($0) ? rows[$0]:nil}}
    func associate(_ row:Entry,_ index:Int,_ url:URL)throws {
        let updated=try Recorder.queue.sync {try History.tracked(row.hash,replacing:index,with:url)}
        guard !updated.unresolved.contains(index) else {throw Issue("无法定位所选文件")}
        for i in rows.indices {
            if rows[i].hash==row.hash {rows[i]=updated}
            else {rows[i].members=rows[i].members.map{$0.hash==row.hash ? updated:$0}}
        }
        lengths.removeAllObjects()
        table.reloadData(forRowIndexes:IndexSet(rows.indices),columnIndexes:[0])
        update()
    }
    lazy var choose=NSButton(title:"选择原图…",target:self,action:#selector(relink))
    @objc func relink() {
        guard let r=selected.last,let old=r.linked else{return}
        let panel=NSOpenPanel()
        panel.directoryURL=old.deletingLastPathComponent()
        panel.message="请选择 "+old.lastPathComponent+(r.paths.isEmpty ? "，仅对本次会话生效":"")
        panel.allowedContentTypes=[.image]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        if !r.paths.isEmpty {do{try associate(r,0,url)}catch{status.stringValue=error.localizedDescription};return}
        guard url.lastPathComponent==old.lastPathComponent else{status.stringValue="请选择同名原图";return}
        var replacement=r
        replacement.linked=url
        guard replacement.image(110) != nil else {status.stringValue=replacement.unavailable;return}
        if let i=rows.firstIndex(where:{$0.id==r.id}) {
            rows[i]=replacement
            lengths.removeObject(forKey:r.hash as NSString)
            table.reloadData(forRowIndexes:[i],columnIndexes:[0])
        }
        update()
    }
    let pending=PendingChat()
    var target:NSRunningApplication?

    func application(_ application:NSApplication,open urls:[URL]){
        guard urls.first?.absoluteString=="clipshelf-local://show" else{return}
        togglePanel()
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        if test {return}
        DispatchQueue.global(qos: .utility).async { PreviewScratch.cleanOrphans() }
        Recorder.start()
        let rc=bindShortcut()
        func reportAccess(_ trusted:Bool) {
            let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "unknown"
            let state="build=\(build) pid=\(getpid()) hotkey=\(rc) accessibility=\(trusted)"
            Recorder.queue.async{try? state.write(to:History.root.appendingPathComponent("runtime.txt"),atomically:true,encoding:.utf8)}
        }
        let trusted=AXIsProcessTrusted()
        reportAccess(trusted)
        if !trusted && CommandLine.arguments.contains("--verify-accessibility") {
            _=AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
            let deadline=Date().addingTimeInterval(600)
            Timer.scheduledTimer(withTimeInterval:2,repeats:true){ timer in
                let granted=AXIsProcessTrusted()
                if granted || Date()>deadline {reportAccess(granted);timer.invalidate()}
            }
        }
        if !CommandLine.arguments.contains("--background") && !window.isVisible {present()}
        let debug=CommandLine.arguments.contains("--background")
        if debug {NSLog("ClipShelf image recorder ready")}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        togglePanel()
        return false
    }
    private var outsideMonitor:Any?
    private func stopOutsideMonitor(){
        if let monitor=outsideMonitor {NSEvent.removeMonitor(monitor);outsideMonitor=nil}
    }
    func watchOutsideClicks(){
        stopOutsideMonitor()
        outsideMonitor=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){[weak self] event in
            guard let self=self,event.window !== self.window else{return}
            self.outsideClick(at:NSEvent.mouseLocation)
        }
    }
    func outsideClick(at point:NSPoint){
        guard outsideMonitor != nil,window.isVisible,app.modalWindow==nil,window.attachedSheet==nil,
              !window.frame.contains(point) else{return}
        if window.looking,let panel=QLPreviewPanel.shared(),panel.frame.contains(point){return}
        if app.windows.contains(where:{$0.isVisible && $0.frame.contains(point)}) {return}
        dismiss()
    }
    func applicationWillTerminate(_ notification:Notification){stopOutsideMonitor();window.closeLook()}
    func applicationDidResignActive(_ n:Notification){
        if app.modalWindow==nil {pendingReveal=nil;documents.reset();stopOutsideMonitor();window.closeLook();window.orderOut(nil)}
    }
    var pendingReveal:(()->Void)?
    func reveal(){
        guard let show=pendingReveal else{return}
        pendingReveal=nil
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        show()
    }
    func togglePanel(){
        if pendingReveal != nil {pendingReveal=nil;revision+=1;loading=false;return}
        if window.isVisible || window.looking {dismiss()} else {present()}
    }
    func present(){
        let input=TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if !test {Recorder.poll()}
        let front=NSWorkspace.shared.frontmostApplication
        target=front?.processIdentifier==getpid() ? nil:front
        showingAll=false
        inLibrary=false
        search.stringValue=""
        window.closeLook()
        let screen=NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main
        if let f=screen?.visibleFrame {window.setFrameOrigin(NSPoint(x:f.midX-420,y:f.midY-210))}
        pendingReveal={ [weak self] in
            guard let self=self else{return}
            app.activate(ignoringOtherApps:true)
            self.window.makeKeyAndOrderFront(nil)
            self.window.makeFirstResponder(self.search)
            self.window.followInput(input)
            self.watchOutsideClicks()
        }
        refresh()
    }
    @objc func hidePanel(){if app.modalWindow==nil {dismiss();app.hide(nil)}}
    func dismiss(){
        pendingReveal=nil
        documents.reset()
        documents.missing=[];documents.onLocate=nil
        stopOutsideMonitor()
        window.closeLook()
        window.orderOut(nil)
        if app.isActive && manager?.window.isVisible != true {app.hide(nil)}
        replacingPage=true
        search.stringValue="";revision+=1;rows=[];table.reloadData();preview.image=nil;detail.string=""
        if status.stringValue != firstPageLabel {status.stringValue=firstPageLabel}
    }
    func setup(){
        window.title="ClipShelf"
        window.isReleasedWhenClosed=false
        window.animationBehavior = .none
        window.isOpaque=false;window.backgroundColor = .clear;window.hasShadow=true
        window.level = .floating;window.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        window.hidesOnDeactivate=true;window.isMovableByWindowBackground=true
        let back=Glass(frame:NSMakeRect(0,0,840,538))
        window.contentView=back
        func add(_ v:NSView,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat){
            v.frame=NSMakeRect(x,y,w,h);back.addSubview(v)
        }
        search.placeholderString="搜索剪贴板历史";search.delegate=self;search.focusRingType = .none
        search.font = .systemFont(ofSize:16);search.isBordered=false;search.drawsBackground=false
        let magnifier=NSImageView(image:NSImage(systemSymbolName:"magnifyingglass",accessibilityDescription:"搜索")!)
        magnifier.imageScaling = .scaleProportionallyUpOrDown;magnifier.contentTintColor = .secondaryLabelColor
        add(magnifier,10,511,16,16);add(search,32,508,796,22)
        decode.maxConcurrentOperationCount=3
        table.target=self;table.doubleAction=#selector(doubleClick)
        let line=NSBox();line.boxType = .separator;add(line,0,500,840,1)
        let scroll=NSScrollView();scroll.drawsBackground=false
        add(scroll,4,37,377,428)
        expandButton.target=self
        expandButton.action=#selector(toggleHistory)
        expandButton.bezelStyle = .rounded
        expandButton.font = .systemFont(ofSize:13,weight:.medium)
        expandButton.isHidden=true
        add(expandButton,8,5,368,29)
        let col=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("entry"))
        table.frame=NSMakeRect(0,0,377,428);col.width=377;table.addTableColumn(col);table.headerView=nil;table.rowHeight=28;table.intercellSpacing = .zero
        table.style = .plain;table.backgroundColor = .clear
        table.allowsMultipleSelection=true;table.delegate=self;table.dataSource=self
        scroll.documentView=table;scroll.hasVerticalScroller=true;scroll.autohidesScrollers=true
        let divider=NSBox();divider.boxType = .separator;add(divider,385,8,1,462)
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer=true
        add(preview,395,49,430,446)
        add(pane,395,49,440,446)
        add(choose,535,240,150,34);choose.isHidden=true
        detail.frame=NSMakeRect(0,0,415,446);detail.isEditable=false;detail.isRichText=true;detail.importsGraphics=true;detail.isVerticallyResizable=true;detail.font = .systemFont(ofSize:sidebarPreviewFontSize)
        detail.textContainerInset=NSMakeSize(11,11);detail.autoresizingMask = .width
        window.contentView?.addSubview(documents)
        pane.documentView=detail
        pane.setupIndicator()
        pane.drawsBackground=false
        detail.drawsBackground=false
        sizes.maxConcurrentOperationCount=1
        add(metadata,403,6,414,18);metadata.alignment = .right
        for v in [summary,status,metadata]{v.textColor = .secondaryLabelColor;v.font = .systemFont(ofSize:12);v.lineBreakMode = .byTruncatingTail}
        add(summary,403,25,414,18);summary.alignment = .right
        add(status,10,38,362,24)
        status.drawsBackground=true;status.backgroundColor = .windowBackgroundColor
        status.alignment = .center;status.isHidden=true
        let menu=NSMenu()
        for (title,items) in [("ClipShelf",[("隐藏","q",#selector(hidePanel)),("关闭","w",#selector(NSWindow.performClose(_:)))]),("编辑",[("全选","a",#selector(NSText.selectAll(_:))),("拷贝","c",#selector(NSText.copy(_:))),("粘贴","v",#selector(NSText.paste(_:))),("剪切","x",#selector(NSText.cut(_:)))])] {
            let item=NSMenuItem();menu.addItem(item);let sub=NSMenu(title:title);item.submenu=sub
            for (name,key,action) in items {let entry=sub.addItem(withTitle:name,action:action,keyEquivalent:key);if key=="q"{entry.target=self}}
        }
        setupSnippets()
        app.mainMenu=menu
        NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] e in
            guard let s=self,e.window===s.window,app.modalWindow==nil else{return e}
            s.window.inputBegan()
            let cmd=e.modifierFlags.contains(.command)
            let editing=s.search.currentEditor() as? NSTextView
            if cmd && e.modifierFlags.contains(.option) && e.keyCode==kVK_ANSI_C {
                if !e.isARepeat {s.togglePanel()}
                return nil
            }
            if editing?.hasMarkedText()==true {return e}
            if e.keyCode==kVK_Delete && e.modifierFlags.intersection([.command,.option,.control,.shift]) == [.option,.command] {
                if !e.isARepeat {s.deleteSelection()}
                return nil
            }
            if e.keyCode==kVK_ANSI_P && e.modifierFlags.intersection([.command,.option,.control,.shift]) == [.option,.command] {
                if !e.isARepeat {s.copySelectionPaths()}
                return nil
            }
            if cmd && e.keyCode==kVK_ANSI_C {
                if e.modifierFlags.contains(.shift) {s.performCopy(false,chat:true)}
                else if !s.copyHighlightedText(to:.general) {s.copyRows()}
                return nil
            }
            if cmd {
                switch e.charactersIgnoringModifiers {
                case "r":s.refresh()
                case "q","w":s.dismiss()
                case "f":s.window.makeFirstResponder(s.search)
                case "a" where editing==nil || s.search.stringValue.isEmpty:s.table.selectAll(nil)
                default:return e
                }
                return nil
            }
            switch e.keyCode {
            case 53:if s.window.looking{s.window.closeLook()}else if s.inLibrary{s.switchLibrary()}else{s.dismiss()}
            case 36,76:s.performCopy(true,chat:e.modifierFlags.contains(.option))
            case 49 where (editing==nil || s.search.stringValue.isEmpty) && !s.selected.isEmpty:
                if !e.isARepeat {
                    do{let rows=s.selected;try s.window.toggleLook(Recorder.queue.sync {try History.resolve(rows)})}catch{s.status.stringValue=error.localizedDescription}
                }
            case 125,126:
                s.window.makeFirstResponder(s.table)
                s.navigateHistory(e)
            default:
                if editing==nil && e.characters?.isEmpty==false && !e.modifierFlags.contains(.function) && !e.modifierFlags.contains(.control) {
                    s.window.makeFirstResponder(s.search)
                    s.search.currentEditor()?.keyDown(with:e)
                } else {return e}
            }
            return nil
        }

    }
    let expandButton=NSButton(title:"展开全部",target:nil,action:nil)
    let recentLimit=15
    var showingAll=false
    var totalRows=0
    func updateExpansion() {
        expandButton.isHidden = inLibrary || !search.stringValue.isEmpty || totalRows<=recentLimit
        expandButton.title = showingAll ? "收起" : "展开全部"
    }
    private var adjustingHistory=false
    private var advanceAfterExpansion=false

    func navigateHistory(_ event:NSEvent) {
        let plainDown=event.keyCode==125 && event.modifierFlags.intersection([.shift,.command,.option,.control]).isEmpty
        if plainDown && search.stringValue.isEmpty && totalRows>recentLimit &&
            rows.count==recentLimit && table.selectedRowIndexes==[recentLimit-1] {
            if !showingAll { toggleHistory() }
            // Coalesce repeats while the first additional batch is in flight.
            advanceAfterExpansion=loading
            return
        }
        advanceAfterExpansion=false
        table.keyDown(with:event)
    }

    // Appending or removing trailing rows must not rebuild an unchanged preview.
    private func resizeHistory(keeping selection:IndexSet) {
        let previous=table.selectedRowIndexes
        adjustingHistory=true
        table.noteNumberOfRowsChanged()
        if table.selectedRowIndexes != selection {
            table.selectRowIndexes(selection,byExtendingSelection:false)
        }
        adjustingHistory=false
        if previous != table.selectedRowIndexes { update() }
    }

    @objc func toggleHistory() {
        guard search.stringValue.isEmpty, !replacingPage, totalRows>recentLimit else{return}
        showingAll.toggle()
        if showingAll {
            moreRows=true
            fetch()
        } else {
            revision+=1
            advanceAfterExpansion=false
            loading=false
            moreRows=false
            let keep=table.selectedRowIndexes.intersection(IndexSet(0..<recentLimit))
            rows=Array(rows.prefix(recentLimit))
            resizeHistory(keeping:keep.isEmpty ? [0] : keep)
            table.scrollRowToVisible(0)
            countLabel()
        }
        updateExpansion()
    }
    var firstPageLabel=""
    var replacingPage=false
    var revision=0
    var moreRows=false
    var loading=false
    let decode=OperationQueue()
    @objc func refresh(){applyFilter()}
    func controlTextDidChange(_ obj:Notification){applyFilter()}
    func deleteSelection(){
        let items=selected
        guard items.allSatisfy({$0.snippet==nil}) else{NSSound.beep();return}
        guard !replacingPage,!items.isEmpty,let index=table.selectedRowIndexes.first else{return}
        do {
            try Recorder.queue.sync {try History.deleteRecords(items)}
            if window.looking {window.closeLook()}
            applyFilter(selecting:index)
        } catch {status.stringValue=error.localizedDescription}
    }
    func applyFilter(selecting index:Int=0){
        updateLibrary()
        advanceAfterExpansion=false
        replacingPage=true
        expandButton.isHidden=true
        revision+=1
        table.deselectAll(nil)
        rows=[];table.reloadData();update()
        moreRows=true;loading=false
        fetch(selecting:index)
    }
    func fetch(selecting index:Int=0){
        guard moreRows && !loading else{return}
        loading=true
        let v=revision,q=search.stringValue,anchor=rows.last
        let library=inLibrary
        let compact=q.isEmpty && !showingAll && !library
        let limit=compact ? recentLimit : max(50,index+1)
        let existing=q.isEmpty ? [] : Array(rows.prefix{$0.snippet != nil})
        Recorder.queue.async {
            let total=q.isEmpty && anchor==nil && !library ? try? History.count() : nil
            let result=try? History.searchPage(q,library:library,anchor:anchor,existing:existing,limit:limit)
            DispatchQueue.main.async{
                guard self.revision==v else{return}
                self.loading=false
                let advance=self.advanceAfterExpansion
                self.advanceAfterExpansion=false
                guard let (page,more)=result else{self.replacingPage=false;self.status.stringValue="无法读取历史库";self.reveal();return}
                self.moreRows = !compact && more
                if anchor==nil {
                    self.totalRows=total ?? 0
                    self.updateExpansion()
                }
                self.rows.append(contentsOf:page)
                if anchor==nil {
                    self.table.reloadData()
                    if !page.isEmpty {
                        let target=min(index,page.count-1)
                        self.table.selectRowIndexes([target],byExtendingSelection:false)
                        self.table.scrollRowToVisible(target)
                    }
                } else {
                    let selection=self.table.selectedRowIndexes
                    let next=self.recentLimit
                    let move=advance && self.window.isVisible && self.showingAll &&
                        self.search.stringValue.isEmpty && selection==[next-1] && self.rows.count>next
                    self.resizeHistory(keeping:move ? [next] : selection)
                    if move { self.table.scrollRowToVisible(next) }
                }
                self.replacingPage=false
                self.countLabel()
                if anchor==nil && q.isEmpty && !library {self.firstPageLabel=self.status.stringValue}
                if anchor==nil && self.pendingReveal != nil {
                    // Give the initial preview up to 50 ms before showing.
                    if page.first?.kind==1 || isMixedPreview(expanded(self.selected)) {
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.05){
                            if self.revision==v {self.reveal()}
                        }
                    } else {self.reveal()}
                }
            }
        }
    }
    func countLabel(){
        guard !replacingPage else{return}
        var label="已载入 \(rows.count) 条     已选 \(table.numberOfSelectedRows) 条"
        if let failure=Recorder.failure {label=failure}
        if shortcut==nil && !test {label="⌥⌘C 注册失败，请检查快捷键冲突"}
        if status.stringValue != label {status.stringValue=label}
    }
    @objc func doubleClick(){
        let idx=table.clickedRow
        guard rows.indices.contains(idx) else{return}
        table.selectRowIndexes([idx],byExtendingSelection:false)
        pasteRows()
    }
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int)->NSTableRowView? {
        let id=NSUserInterfaceItemIdentifier("historyRow")
        if let view=tableView.makeView(withIdentifier:id,owner:self) as? HistoryRow {return view}
        let view=HistoryRow()
        view.identifier=id
        view.isEmphasized=true
        return view
    }
    private var sourceIcons=[String:NSImage]()
    private func sourceIcon(_ name:String)->NSImage? {
        guard !name.isEmpty,!name.contains("/") else{return nil}
        if let image=sourceIcons[name] {return image}
        let workspace=NSWorkspace.shared
        if let image=workspace.runningApplications.first(where:{$0.localizedName==name})?.icon {
            sourceIcons[name]=image
            return image
        }
        let folders=["/Applications","/System/Applications","/System/Applications/Utilities",
                     "/Applications/Utilities",NSHomeDirectory()+"/Applications","/System/Library/CoreServices"]
        for folder in folders {
            let path=folder+"/"+name+".app"
            if fm.fileExists(atPath:path) {
                let image=workspace.icon(forFile:path)
                sourceIcons[name]=image
                return image
            }
        }
        return nil
    }
    func numberOfRows(in tableView:NSTableView)->Int {rows.count}
    func tableView(_ t:NSTableView,viewFor c:NSTableColumn?,row:Int)->NSView? {
        if row>=rows.count-10 {fetch()}
        let r=rows[row], cell=NSTableCellView(), icon=NSImageView()
        let group=[4,5].contains(r.kind)
        let isImage=r.isImageRow
        if r.snippet != nil {
            icon.image=NSImage(systemSymbolName:"star.fill",accessibilityDescription:"Snippet")
            icon.contentTintColor = .systemOrange
        } else if !group,let appIcon=sourceIcon(r.source) {
            icon.image=appIcon
        } else if group || !isImage {
            let symbol=group ? "square.stack.3d.up":(r.kind==0 || r.kind==6 ? "text.alignleft":"doc.on.doc")
            icon.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            icon.contentTintColor = .secondaryLabelColor
        }
        icon.setAccessibilityLabel(r.source)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.frame=NSMakeRect(6,5,18,18)
        cell.addSubview(icon)
        var labelX:CGFloat=30
        if isImage {
            // Use the source slot when the app is unknown, so the symbol only appears once.
            let marker=icon.image == nil ? icon:NSImageView()
            marker.image=NSImage(systemSymbolName:"photo.fill",accessibilityDescription:"图片")
            marker.setAccessibilityLabel("图片")
            marker.contentTintColor = .systemBlue
            if marker !== icon {
                marker.imageScaling = .scaleProportionallyUpOrDown
                marker.frame=NSMakeRect(labelX,5,18,18)
                cell.addSubview(marker)
                labelX=marker.frame.maxX+4
            }
        }
        var title=String((r.snippet?.name ?? r.title).prefix(200))
        if r.kind==1 && r.paths.isEmpty {
            title=r.time>0 ? "图片  ·  "+Self.imageDate.string(from:Date(timeIntervalSinceReferenceDate:r.time)):"图片"
        } else if group && title.hasPrefix("组合 · ") {title.removeFirst(5)}
        let label=NSTextField(labelWithString:title.split(whereSeparator:{$0.isNewline}).joined(separator:" "))
        label.maximumNumberOfLines=1
        label.lineBreakMode = r.paths.isEmpty ? .byTruncatingTail:.byTruncatingMiddle
        label.font = .systemFont(ofSize:15)
        label.frame=NSMakeRect(labelX,4,360-labelX,20)
        if let key=r.snippet?.keywordLabel,!key.isEmpty {
            let hint=NSTextField(labelWithString:key)
            hint.textColor = .secondaryLabelColor
            hint.font = .systemFont(ofSize:12)
            hint.lineBreakMode = .byTruncatingTail
            let width=min(136,hint.intrinsicContentSize.width+4)
            hint.frame=NSMakeRect(360-width,6,width,16)
            label.frame.size.width-=width+8
            cell.addSubview(hint)
        }
        cell.addSubview(label)
        return cell
    }
    func tableViewSelectionDidChange(_ notification:Notification){
        guard !adjustingHistory else{return}
        advanceAfterExpansion=false
        update()
    }
    func update(){

        let items=selected
        editSnippet.isHidden = items.count != 1 || items.first?.snippet == nil
        metadata.frame=editSnippet.isHidden ? NSMakeRect(403,6,414,18):NSMakeRect(475,6,342,18)
        documents.reset()
        documents.missing=[];documents.onLocate=nil
        showSize(expanded(items).flatMap{$0.pieces()})
        countLabel()
        if items.count==1,let row=items.first {
            let date=row.time>0 ? Date(timeIntervalSinceReferenceDate:row.time).formatted(date:.abbreviated,time:.shortened):""
            metadata.stringValue=[row.source,date].filter{!$0.isEmpty}.joined(separator:"   ·   ")
        } else {metadata.stringValue=""}
        let entry=items.last,token=generation
        pane.resetIndicator()
        preview.image=nil;preview.isHidden=true;pane.isHidden=false;choose.isHidden=true
        detail.setSelectedRange(NSRange(location:0,length:0))
        detail.textStorage?.setAttributedString(NSAttributedString(string:""))
        detail.typingAttributes=[.font:NSFont.systemFont(ofSize:sidebarPreviewFontSize),.foregroundColor:NSColor.labelColor]
        let parts=expanded(items)
        let files=parts.filter{$0.kind==2}
        if !files.isEmpty && (files.count==parts.count || files.contains(where:{!$0.unresolved.isEmpty})) {
            let refs=files.flatMap { row in row.paths.indices.map { (row,$0) } }
            let urls=refs.map { URL(fileURLWithPath:$0.0.paths[$0.1]) }
            documents.missing=IndexSet(refs.indices.filter {refs[$0].0.unresolved.contains(refs[$0].1)})
            documents.onLocate={ [weak self] position,url in
                let (row,i)=refs[position]
                try self?.associate(row,i,url)
            }
            pane.isHidden=true
            documents.show(urls,at:documents.missing.first ?? 0)
            return
        }
        if isMixedPreview(parts) {
            let width=max(100,pane.contentSize.width-48)
            DispatchQueue.main.asyncAfter(deadline:.now()+(pendingReveal == nil ? 0.05 : 0)){
                guard self.generation==token else{return}
                self.decode.addOperation{
                    let doc=previewDocument(parts,width:width)
                    DispatchQueue.main.async{
                        guard self.generation==token else{return}
                        self.detail.textStorage?.setAttributedString(doc)
                        self.detail.scrollToBeginningOfDocument(nil)
                        self.reveal()
                    }
                }
            }
            return
        }
        if let r=entry,r.kind==1 {
            DispatchQueue.main.asyncAfter(deadline:.now()+(pendingReveal == nil ? 0.045 : 0)){
                guard self.generation==token else{return}
                self.decode.addOperation{
                    let img=r.image(1100)
                    let reason=img==nil ? r.imageIssue:nil
                    DispatchQueue.main.async{
                        guard self.generation==token else{return}
                        self.preview.image=img;self.preview.isHidden=img==nil
                        self.pane.isHidden=img != nil;self.detail.string=reason?.rawValue ?? ""
                        self.choose.isHidden=reason != .denied || r.linked==nil
                        self.reveal()
                    }
                }
            }
            return
        }
        if let r=entry,preview.isHidden {
            switch r.kind {
            case 4,5,6:
                detail.string=r.members.enumerated().map{i,m in
                    "\(i+1). "+(m.kind==1 ? "▧ 图片  ":"")+m.title
                }.joined(separator:"\n\n")
            case 0:detail.string=r.title
            case 2:detail.string=(try? r.files().map{$0.path}.joined(separator:"\n")) ?? "文件信息不可用"
            default:detail.string=r.unavailable
            }
            detail.scrollToBeginningOfDocument(nil)
        }
    }
    func copyHighlightedText(to board:NSPasteboard)->Bool {
        guard let editor=window.firstResponder as? NSTextView,
              editor===detail || editor===search.currentEditor(),
              editor.selectedRange().length>0 else{return false}
        let value=editor.attributedString().attributedSubstring(from:editor.selectedRange())
        let hasAttachment=value.string.contains("\u{fffc}")
        pending.stop()
        board.clearContents()
        if hasAttachment {return board.writeObjects([value])}
        return board.setString(value.string,forType:.string)
    }
    func copySelectionPaths(){
        do {
            let result=try copyPaths(selected,to:.general)
            Recorder.previous=NSPasteboard.general.changeCount
            pending.stop()
            if !result.skipped {dismiss();return}
            status.stringValue="已复制 \(result.count) 条路径，已跳过文本"
        } catch {status.stringValue=error.localizedDescription}
        let message=status.stringValue
        DispatchQueue.main.asyncAfter(deadline:.now()+1.6){[weak self] in
            if self?.status.stringValue==message {self?.countLabel()}
        }
    }
    @objc func copyRows(){performCopy(false)}
    @objc func pasteRows(){performCopy(true)}
    func performCopy(_ paste:Bool,chat:Bool=false){
        do {
            let selection=expanded(selected)
            let items=try Recorder.queue.sync {try History.resolve(selection)}
            let mixed=(items.contains{$0.kind==6 && $0.paths.count>1} || (items.contains{$0.kind==1} && items.contains{$0.kind==0})) && !items.contains{$0.kind==2}
            if mixed {
                try pending.arm(items,initial:target,manual:chat)
            } else {
                _=try export(items,.general)
                pending.stop()
                Recorder.previous=NSPasteboard.general.changeCount
                cleanup(.general)
            }
            Recorder.queue.async{
                do{try History.markCopied(items)}catch{DispatchQueue.main.async{Recorder.failure="历史排序更新失败"}}
            }
            if paste && !AXIsProcessTrusted(){
                _=AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                status.stringValue="已复制，请按 ⌘V 或授权辅助功能"
                return
            }
            if paste && (target==nil || target?.isTerminated==true) {
                status.stringValue="已复制，请切回目标应用按 ⌘V";return
            }
            let dest=target
            let token=Recorder.previous
            dismiss()
            guard paste,let dest=dest,!dest.isTerminated else{return}
            dest.activate(options:[])
            DispatchQueue.main.asyncAfter(deadline:.now()+0.18){
                guard dest.isActive,NSPasteboard.general.changeCount==token,!self.window.isVisible else{return}
                if mixed {self.pending.handle(dest)}
                for down in [true,false] {
                    let event=CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:down)
                    event?.flags = .maskCommand;event?.postToPid(dest.processIdentifier)
                }
            }
        } catch {status.stringValue=error.localizedDescription;status.toolTip=error.localizedDescription}
    }
}
let shelf=Shelf()
let test=CommandLine.arguments.contains("--test")
if !test {app.setActivationPolicy(.accessory)}
app.delegate=shelf
shelf.setup()
if test {
    let b=NSPasteboard.withUniqueName()
    defer {b.releaseGlobally();sqlite3_close(History.db);try? fm.removeItem(at:cache)}
    try History.open()
    try verifySnippets()
    try verifyPreviewCleanup()
    try verifyBookmarks()
    let old=Date.timeIntervalSinceReferenceDate-86400*100
    try History.put(0,"old","Retention",time:old)
    try History.put(2,"old.txt","Retention",paths:["/tmp/old.txt"],time:old)
    try History.put(2,"old.png","Retention",paths:["/tmp/old.png"],time:Date.timeIntervalSinceReferenceDate-86400*8)
    try History.put(0,"keep","Retention",time:Date.timeIntervalSinceReferenceDate-86400*80)
    try History.prune()
    let remaining=try History.page("Retention")
    precondition(remaining.count==1 && remaining.first?.title=="keep")
    print("retention OK")
    try History.execute("BEGIN")
    for i in 0..<5551 {try History.put(0,"sample \(i)","Test")}
    try History.execute("COMMIT")
    let first=try History.page(""),second=try History.page("",before:first.last)
    precondition(first.count==50 && second.count==50 && Set((first+second).map{$0.id}).count==100)
    let found=try History.page("sample 1000")
    precondition(found.count==1)
    b.clearContents();b.setString("中文 🧩",forType:.string)
    Recorder.record(b,source:"Test");Recorder.record(b,source:"Test")
    Recorder.queue.sync{}
    let text=try History.page("中文")
    precondition(text.count==1 && text[0].title=="中文 🧩")
    b.clearContents();b.setString("secret",forType:.string);b.setString("1",forType:.init("org.nspasteboard.ConcealedType"))
    Recorder.record(b,source:"Test");Recorder.queue.sync{}
    let hidden=try History.page("secret")
    precondition(hidden.isEmpty)
    let f=cache.appendingPathComponent("sample.rtf")
    try "{\\rtf1 Test}".write(to:f,atomically:true,encoding:.utf8)
    b.clearContents();b.writeObjects([f as NSURL]);Recorder.record(b,source:"Finder");Recorder.queue.sync{}
    let file=try History.page("Finder")
    let links=try file[0].files()
    precondition(links.first?.path==f.path)
    let img=NSImage(size:NSSize(width:50,height:50))
    img.lockFocus();NSColor.blue.setFill();NSRect(x:0,y:0,width:50,height:50).fill();img.unlockFocus()
    b.clearContents();b.setData(img.tiffRepresentation!,forType:.tiff)
    for _ in 0..<2 {Recorder.record(b,source:"ImageTest")}
    Recorder.queue.sync{}
    let pics=try History.page("ImageTest")
    precondition(pics.count==1 && pics[0].image(100) != nil)
    let oldCount=b.changeCount
    let noPath=try? copyPaths(text,to:b)
    precondition(noPath==nil && oldCount==b.changeCount)
    let notice=try copyPaths(file+pics+text+file,to:b)
    precondition(notice.skipped && notice.count==2 && b.string(forType:.string)==f.path+"\n"+pics[0].url.path)
    let pathText=f.path+"\n"+pics[0].url.path
    _=try copyPaths(file+pics,to:b)
    let recorded=try Recorder.queue.sync {try History.page("")}
    precondition(recorded.first?.title==pathText && recorded.first?.kind==0)
    precondition(recorded.filter{$0.title==pathText}.count==1)
    print("path copy, history and dedup OK")
    if CommandLine.arguments.contains("--look") {
        app.finishLaunching()
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps:true)
        shelf.window.makeKeyAndOrderFront(nil)
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.3))
        func settle(){RunLoop.current.run(until:Date(timeIntervalSinceNow:0.25))}
        shelf.refresh();settle()
        let list=shelf.table
        shelf.snippetLink.performClick(nil);settle()
        precondition(shelf.inLibrary && shelf.rows.isEmpty && !shelf.addSnippet.isHidden)
        let timer=Timer(timeInterval:0.2,repeats:false){ _ in
            guard let modal=app.modalWindow else{fatalError("Missing snippet editor")}
            func views(_ v:NSView)->[NSView] { [v]+v.subviews.flatMap(views) }
            let controls=views(modal.contentView!)
            let fields=controls.compactMap{$0 as? NSTextField}.filter{$0.isEditable && !($0 is NSComboBox)}
            fields.first{$0.placeholderString=="例如：工作邮箱"}!.stringValue="演示"
            fields.first{$0.placeholderString=="回车或逗号添加关键词"}!.objectValue=["demo51","demo 53"]
            controls.compactMap{$0 as? NSTextView}.first{!$0.isFieldEditor}!.string="第一行\n第二行"
            controls.compactMap{$0 as? NSButton}.first{$0.title=="保存"}!.performClick(nil)
        }
        RunLoop.main.add(timer,forMode:.modalPanel)
        shelf.addSnippet.performClick(nil);settle()
        precondition(shelf.selected.first?.snippet?.name=="演示" && !shelf.editSnippet.isHidden)
        let demo=shelf.selected.first!.snippet!
        precondition(demo.keywords==["demo51","demo 53"])
        shelf.snippetLink.performClick(nil);settle()
        shelf.search.stringValue="demo51";shelf.refresh();settle()
        precondition(shelf.snippetLink.isHidden && shelf.detail.string=="第一行\n第二行")
        _=try export(shelf.selected,b)
        precondition(b.string(forType:.string)==demo.body)
        try Recorder.queue.sync {try demo.remove()}
        shelf.search.stringValue="";shelf.refresh();settle()
        print("Snippet editor, unified search, preview and pasteboard OK")
        try verifySnippetManager(shelf)
        shelf.present();settle()
        let photo=shelf.rows.firstIndex(where:{$0.kind==1})!
        list.selectRowIndexes([photo],byExtendingSelection:false);settle()
        let originalImage=shelf.preview.image!
        let previewGeneration=shelf.generation
        shelf.expandButton.performClick(nil);settle()
        precondition(list.numberOfRows>15 && shelf.preview.image===originalImage && shelf.generation==previewGeneration)
        shelf.expandButton.performClick(nil);settle()
        precondition(list.numberOfRows==15 && shelf.preview.image===originalImage && shelf.generation==previewGeneration)
        print("Same selected photo and preview generation across expand/collapse OK")
        func arrow(_ down:Bool,_ repeated:Bool=false) {
            let key=down ? "\u{f701}" : "\u{f700}"
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.numericPad,.function],
                timestamp:0,windowNumber:shelf.window.windowNumber,context:nil,characters:key,
                charactersIgnoringModifiers:key,isARepeat:repeated,keyCode:down ? 125:126)!
            shelf.navigateHistory(event)
        }
        shelf.window.makeFirstResponder(list)
        list.selectRowIndexes([13],byExtendingSelection:false)
        arrow(true)
        precondition(list.selectedRow==14 && !shelf.showingAll)
        arrow(true,true);arrow(true,true);settle()
        precondition(list.selectedRow==15 && shelf.showingAll)
        arrow(true,true);precondition(list.selectedRow==16)
        arrow(false);arrow(false);precondition(list.selectedRow==14 && shelf.showingAll)
        shelf.toggleHistory()
        arrow(true);arrow(false);settle()
        precondition(list.selectedRow==13 && shelf.showingAll)
        shelf.toggleHistory()
        list.selectRowIndexes([14],byExtendingSelection:false)
        arrow(true);settle()
        precondition(list.selectedRow==15)
        shelf.toggleHistory()
        precondition(list.selectedRow==0 && !shelf.showingAll)
        print("Down tap, hold, reverse, pending cancellation and collapse OK")
        list.deselectAll(nil)
        let finderPhoto=Entry(id:-90,kind:2,title:"IMG_3821.HEIC",source:"Finder",hash:"finder-photo",paths:["/tmp/IMG_3821.HEIC"]).recognizingImage()
        var photos=Entry(id:-91,kind:4,title:"组合 · 2张图片",source:"ClipShelf",hash:"photos")
        photos.members=[pics[0],finderPhoto]
        var mixedFiles=file[0]
        mixedFiles.paths+=finderPhoto.paths
        precondition(photos.isImageRow && !mixedFiles.isImageRow)
        shelf.rows=[text[0],pics[0],file[0],finderPhoto,photos]
        shelf.table.reloadData()
        shelf.window.displayIfNeeded();shelf.table.layoutSubtreeIfNeeded();shelf.table.scrollRowToVisible(1)
        func rowIcons(_ index:Int)->[NSImageView] {
            let cell=shelf.table.view(atColumn:0,row:index,makeIfNecessary:true)!
            return cell.subviews.compactMap{$0 as? NSImageView}
        }
        func rowIcon(_ index:Int)->NSImageView {rowIcons(index)[0]}
        for index in 0...4 {
            let icons=rowIcons(index)
            precondition(icons.count==(index>=3 ? 2:1))
            let blue=icons.filter{$0.image != nil && $0.contentTintColor == .systemBlue}
            precondition(blue.count==([1,3,4].contains(index) ? 1:0))
        }
        let photoCell=list.view(atColumn:0,row:3,makeIfNecessary:true)!
        let photoLabel=photoCell.subviews.compactMap{$0 as? NSTextField}.first!
        precondition(rowIcon(3).image==rowIcon(2).image && photoLabel.stringValue==finderPhoto.title)
        precondition(rowIcon(3).frame.maxX<rowIcons(3)[1].frame.minX && rowIcons(3)[1].frame.maxX<photoLabel.frame.minX)
        print("Blue photo icon, source, filename and spacing OK")
        precondition(rowIcon(2).image != nil && rowIcon(2).contentTintColor == nil)
        precondition(rowIcon(0).image != nil && rowIcon(0).contentTintColor != nil)
        print("Finder app icon and unknown source fallback OK")
        let listTop=shelf.table.enclosingScrollView!.frame.maxY
        precondition(shelf.search.frame.maxX==828 && shelf.search.frame.height==22)
        precondition(shelf.search.frame.minY>listTop && listTop==shelf.pane.frame.maxY-30)
        precondition(shelf.documents.frame.maxY==listTop+30 && shelf.preview.frame.maxY==listTop+30)
        precondition(shelf.table.menu == nil)
        let selectionBeforeClick=shelf.table.selectedRowIndexes
        for right in [true,false] {
            let click=NSEvent.mouseEvent(with:right ? .rightMouseDown:.leftMouseDown,
                location:shelf.table.convert(NSPoint(x:50,y:40),to:nil),
                modifierFlags:right ? []:.control,timestamp:0,windowNumber:shelf.window.windowNumber,
                context:nil,eventNumber:0,clickCount:1,pressure:1)!
            precondition(shelf.table.menu(for:click) == nil)
            if right {shelf.table.rightMouseDown(with:click)} else {shelf.table.mouseDown(with:click)}
            precondition(shelf.table.selectedRowIndexes==selectionBeforeClick)
        }
        print("History right-click and control-click disabled OK")
        let iconX=rowIcon(0).convert(rowIcon(0).bounds,to:shelf.window.contentView).minX
        print("icon left inset",iconX)
        precondition((8...14).contains(iconX))
        let pitch=shelf.table.rect(ofRow:1).minY-shelf.table.rect(ofRow:0).minY
        precondition(pitch==28 && shelf.table.visibleRect.height>=15*pitch)
        print("history row pitch",pitch,"visible height",shelf.table.visibleRect.height)
        shelf.watchOutsideClicks()
        let rect=shelf.table.rect(ofRow:1)
        let point=shelf.table.convert(NSPoint(x:rect.midX,y:rect.midY),to:nil)
        shelf.outsideClick(at:shelf.window.convertPoint(toScreen:point))
        func click(_ type:NSEvent.EventType)->NSEvent {
            NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:shelf.window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        app.postEvent(click(.leftMouseUp),atStart:true)
        precondition(shelf.window.contentView?.hitTest(point) === shelf.table)
        shelf.window.sendEvent(click(.leftMouseDown))
        precondition(shelf.window.isVisible && shelf.table.selectedRow==1)
        print("in-window selection OK")
        try verifyDocs(shelf.documents)
        verifySlides(shelf.documents)
        try shelf.window.toggleLook([text[0],pics[0],file[0]])
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.5))
        let q=QLPreviewPanel.shared()!
        print("Quick Look:",shelf.window.isMainWindow,shelf.window.isKeyWindow,q.currentController as Any,q.isVisible,q.dataSource === shelf.window,q.currentPreviewItem != nil)
        for i in 0..<3 {
            q.currentPreviewItemIndex=i
            RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
            print("item",i,q.currentPreviewItem?.previewItemURL?.pathExtension ?? "-")
            precondition(q.currentPreviewItem?.previewItemURL?.pathExtension==["txt","png","rtf"][i])
        }
        shelf.window.closeLook()
        let long=Entry(id:-77,kind:0,title:String(repeating:"字",count:1600)+"末尾",source:"Test",hash:"long")
        let parts=[text[0],pics[0],long]
        let expected=parts[0].title+"\n\u{fffc}\n"+long.title
        var group=Entry(id:-88,kind:5,title:"组合",source:"Test",hash:"group")
        group.members=parts
        shelf.rows=[group];shelf.table.reloadData()
        shelf.table.selectRowIndexes([0],byExtendingSelection:false);shelf.update()
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.35))
        precondition(shelf.detail.string==expected)
        precondition((shelf.detail.attributedString().attribute(.font,at:0,effectiveRange:nil) as? NSFont)?.pointSize==14)
        try shelf.window.toggleLook([group])
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.45))
        let url=q.currentPreviewItem!.previewItemURL!
        let restored=try NSAttributedString(url:url,options:[.documentType:NSAttributedString.DocumentType.rtfd],documentAttributes:nil)
        precondition(url.pathExtension=="rtfd" && restored.string==expected)
        shelf.window.closeLook()
        precondition(!fm.fileExists(atPath:url.path))
        print("inline and native RTFD: full text, attachment, order, cleanup OK")
        shelf.rows=[long];shelf.table.reloadData()
        shelf.table.selectRowIndexes([0],byExtendingSelection:false);shelf.update()
        precondition(shelf.detail.string==long.title && shelf.detail.font?.pointSize==14)
        let scrollPreview=shelf.pane
        func checkPreviewWidth(){
            scrollPreview.layoutSubtreeIfNeeded()
            precondition(!scrollPreview.hasVerticalScroller)
            precondition(scrollPreview.contentSize.width == 415)
            precondition(scrollPreview.contentView.frame.maxX < scrollPreview.upArrow.frame.minX)
            precondition(scrollPreview.contentView.frame.maxX < scrollPreview.downArrow.frame.minX)
        }
        checkPreviewWidth()
        shelf.detail.layoutManager?.ensureLayout(for:shelf.detail.textContainer!)
        settle()
        func checkEdges(_ top:Bool,_ bottom:Bool){
            precondition(scrollPreview.upArrow.isHidden == !top && scrollPreview.downArrow.isHidden == !bottom)
            for button in [scrollPreview.upArrow,scrollPreview.downArrow] where !button.isHidden {
                let center=NSPoint(x:button.frame.midX,y:button.frame.midY)
                precondition(scrollPreview.hitTest(scrollPreview.convert(center,to:scrollPreview.superview)) === button)
            }
        }
        checkEdges(false,true)
        scrollPreview.downArrow.performClick(nil);settle()
        precondition(scrollPreview.contentView.bounds.minY>0)
        scrollPreview.upArrow.performClick(nil);settle()
        checkEdges(false,true)
        let width=shelf.detail.frame.width
        precondition(shelf.detail.frame.height>scrollPreview.contentSize.height)
        func wheel(){
            let cg=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:-96,wheel2:0,wheel3:0)!
            scrollPreview.scrollWheel(with:NSEvent(cgEvent:cg)!)
            settle()
        }
        wheel()
        checkPreviewWidth()
        precondition(scrollPreview.contentView.bounds.minY>0 && shelf.detail.frame.width==width)
        checkEdges(true,true)
        precondition(scrollPreview.indicatorVisible)
        let thumb=scrollPreview.indicatorFrame
        precondition(thumb.minX>scrollPreview.contentView.frame.maxX && scrollPreview.bounds.contains(thumb))
        for arrow in [scrollPreview.upArrow,scrollPreview.downArrow] {
            precondition(!thumb.intersects(arrow.frame) && thumb.midX==arrow.frame.midX)
        }
        print("Separate arrow and thumb rail OK")
        RunLoop.current.run(until:Date(timeIntervalSinceNow:1.1))
        checkPreviewWidth()
        precondition(!scrollPreview.indicatorVisible)
        checkEdges(true,true)
        shelf.detail.scrollToEndOfDocument(nil)
        settle()
        checkEdges(true,false)
        print("Preview overlay appeared during scroll and faded OK")
        shelf.rows=[text[0]];shelf.table.reloadData()
        shelf.table.selectRowIndexes([0],byExtendingSelection:false);shelf.update()
        settle();wheel()
        checkPreviewWidth()
        precondition(!scrollPreview.indicatorVisible && scrollPreview.contentView.bounds.minY==0 && shelf.detail.frame.width==width)
        checkEdges(false,false)
        print("Arrow hit testing, clicks, top, middle, end, short OK")
        print("Short and long preview scrolling, stable width OK",width)
        print("14 pt text and mixed preview OK")
        shelf.detail.string="Download Apps example"
        shelf.window.makeFirstResponder(shelf.detail)
        shelf.detail.setSelectedRange(NSRange(location:9,length:12))
        precondition(shelf.copyHighlightedText(to:b) && b.string(forType:.string)=="Apps example")
        shelf.window.makeFirstResponder(shelf.table)
        precondition(!shelf.copyHighlightedText(to:b))
        shelf.window.orderFront(nil)
        shelf.window.resignKey()
        precondition(shelf.window.isVisible && !shelf.window.isKeyWindow)
        shelf.togglePanel()
        precondition(!shelf.window.isVisible)
        print("preview selection, row priority and visible non-key toggle OK")
        for _ in 0..<3 {
            shelf.window.makeKeyAndOrderFront(nil)
            shelf.watchOutsideClicks()
            let outside=NSPoint(x:shelf.window.frame.minX-50,y:shelf.window.frame.midY)
            for p in [NSPoint(x:120,y:474),NSPoint(x:130,y:378),NSPoint(x:650,y:245),NSPoint(x:675,y:20)] {
                shelf.outsideClick(at:shelf.window.convertPoint(toScreen:p))
                precondition(shelf.window.isVisible)
            }
            precondition(shelf.window.isVisible)
            shelf.outsideClick(at:outside)
            precondition(!shelf.window.isVisible)
            shelf.window.orderFront(nil)
            shelf.outsideClick(at:outside)
            precondition(shelf.window.isVisible)
            shelf.dismiss()
        }
        print("outside click dismissal and monitor removal OK")
    }
    try shelf.window.prepare([text[0],pics[0],file[0]])
    shelf.window.clearFiles()
    let sample=Entry(id:-22,kind:0,title:"第一行\n- 中文 & <test>\n末尾",source:"Test",hash:"test")
    let steps=try ChatPart.prepare([sample,pics[0],pics[0],pics[0]])
    precondition(steps.count==4 && steps[0].write(b))
    precondition(b.string(forType:.string)==sample.title && b.data(forType:.html)==nil)
    let original=try pngData(pics[0])
    for step in steps.dropFirst(){
        precondition(step.write(b) && b.data(forType:.png)==original && b.string(forType:.string)==nil && b.data(forType:.html)==nil)
    }
    precondition(chatDomain("https://chatgpt.com/c/123") && !chatDomain("https://chatgpt.com.example.org"))
    print("chat domain, text and three PNG transfers OK")
    for old in [second[42],file[0],text[0],pics[0]] {
        try History.markCopied([old])
        try History.syncImages(source:"ClipShelf")
        let latest=try History.page("")
        precondition(latest.first?.id==old.id && latest.first?.source==old.source)
    }
    print("single recency after sync OK")
    try verifyTemporary(b,pics[0])
    for _ in 0..<100 {try History.markCopied([text[0],pics[0]])}
    let groups=try History.page("组合")
    let top=try History.page("")
    precondition(groups.count==1 && top[0].members.map{$0.hash}==[text[0].hash,pics[0].hash])
    try History.saveGroup([groups[0],pics[0]])
    let again=try History.page("中文")
    precondition(again.count==2 && again[0].members.count==2 && Recorder.list().count==1)
    let session=PendingChat(b)
    try session.arm([text[0],pics[0]],initial:nil,testing:true)
    for _ in 0..<10 {
        session.publish(true);precondition(b.string(forType:.string)==text[0].title && b.data(forType:.html)==nil)
        _=ChatPart.png(original).write(b);session.wrote();session.publish(true,force:true)
        precondition(session.valid() && b.string(forType:.string)==text[0].title)
        session.publish(false);precondition(b.data(forType:.rtfd) != nil && b.data(forType:.html) != nil)
    }
    b.clearContents();b.setString("external",forType:.string);session.publish(true)
    precondition(!session.valid() && b.string(forType:.string)=="external")
    print("10 format round trips + outside copy OK")
    print("100 repeated groups, flattened overlaps, one PNG OK")
    _=try export([text[0],pics[0]],b)
    precondition(b.data(forType:.rtfd) != nil)
    _=try export(pics,b)
    precondition(b.string(forType:.fileURL) != nil)
    try fm.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-604900)],ofItemAtPath:pics[0].url.path)
    try History.syncImages(source:"test")
    let expired=try History.page("ImageTest")
    let richExpired=try History.page("Transient")
    precondition(richExpired.isEmpty)
    let gone=try History.page("组合")
    precondition(gone.isEmpty)
    precondition(expired.isEmpty && !fm.fileExists(atPath:pics[0].url.path))
    shelf.refresh()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.3))
    precondition(shelf.rows.count==15 && shelf.table.doubleAction != nil)
    let t=shelf.table
    let expectedTotal=try Recorder.queue.sync {try History.count()}
    precondition(shelf.totalRows==expectedTotal)
    precondition(!shelf.expandButton.isHidden && shelf.expandButton.title=="展开全部")
    precondition(!shelf.moreRows && t.view(atColumn:0,row:0,makeIfNecessary:true)?.toolTip==nil)
    t.selectRowIndexes([1,3],byExtendingSelection:false)
    shelf.expandButton.performClick(nil)
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
    precondition(shelf.rows.count>15 && t.selectedRowIndexes==[1,3] && shelf.expandButton.title=="收起")
    let loaded=shelf.rows.count
    t.scrollRowToVisible(loaded-1)
    _=t.view(atColumn:0,row:loaded-1,makeIfNecessary:true)
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.25))
    precondition(shelf.rows.count>loaded && Set(shelf.rows.map{$0.id}).count==shelf.rows.count)
    shelf.toggleHistory()
    precondition(t.numberOfRows==15 && t.selectedRowIndexes==[1,3])
    precondition(shelf.expandButton.title=="展开全部")
    shelf.toggleHistory()
    shelf.toggleHistory()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
    precondition(t.numberOfRows==15 && !shelf.moreRows)
    shelf.search.stringValue="sample 1000"
    shelf.refresh()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
    precondition(shelf.rows.first?.title=="sample 1000" && shelf.expandButton.isHidden)
    shelf.search.stringValue=""
    shelf.refresh()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
    precondition(t.numberOfRows==15)
    print("Recent limit, total, expand, collapse, stale fetch and full search OK")
    shelf.window.makeFirstResponder(shelf.search)
    precondition(t.selectedRow==0)
    func checkHighlight(_ n:Int){
        let row=t.rowView(atRow:n,makeIfNecessary:true)!
        precondition(row is HistoryRow && row.isSelected && row.isEmphasized)
    }
    for mode in [NSAppearance.Name.aqua,.darkAqua] {
        let row=HistoryRow(frame:NSMakeRect(0,0,320,43))
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:320,pixelsHigh:43,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSAppearance(named:mode)!.performAsCurrentDrawingAppearance {row.drawSelection(in:row.bounds)}
        NSGraphicsContext.restoreGraphicsState()
        let y=row.isFlipped ? 0:42
        precondition(bitmap.colorAt(x:160,y:y)!.alphaComponent==0)
        let glass=Glass(frame:row.bounds)
        glass.appearance=NSAppearance(named:mode)
        glass.updateGlass()
        precondition(glass.tint.isHidden == (mode == .darkAqua))
        precondition(glass.tint.layer!.backgroundColor!.alpha >= 0.81)
        let alpha=bitmap.colorAt(x:160,y:21)!.alphaComponent
        precondition(alpha>0.1 && alpha<0.4)
        print(mode.rawValue,"tint and selection OK")
    }
    checkHighlight(0)
    shelf.window.makeFirstResponder(t)
    t.selectRowIndexes([1,2],byExtendingSelection:false)
    checkHighlight(1);checkHighlight(2)
    shelf.window.makeFirstResponder(shelf.search)
    checkHighlight(1);checkHighlight(2)
    let initial=shelf.firstPageLabel
    precondition(initial.contains("已选 1 条") && shelf.status.stringValue.contains("已选 2 条"))
    for _ in 0..<3 {
        shelf.dismiss()
        shelf.refresh()
        precondition(shelf.status.stringValue==initial)
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
        precondition(!shelf.replacingPage && shelf.status.stringValue==initial)
    }
    shelf.search.stringValue=UUID().uuidString
    shelf.refresh()
    precondition(shelf.status.stringValue==initial)
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
    precondition(shelf.status.stringValue.contains("已载入 0 条"))
    shelf.showingAll=true
    shelf.window.orderOut(nil)
    shelf.present()
    precondition(!shelf.window.isVisible && shelf.pendingReveal != nil)
    shelf.togglePanel()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
    precondition(!shelf.window.isVisible && shelf.pendingReveal == nil)
    for _ in 0..<3 {
        shelf.present()
        precondition(!shelf.window.isVisible)
        let deadline=Date(timeIntervalSinceNow:2)
        while !shelf.window.isVisible && Date()<deadline {
            RunLoop.current.run(until:Date(timeIntervalSinceNow:0.005))
        }
        precondition(shelf.window.isVisible && shelf.table.numberOfRows==15 && shelf.table.selectedRow==0)
        precondition(shelf.status.stringValue==initial && shelf.table.rowView(atRow:0,makeIfNecessary:false) != nil)
        shelf.dismiss()
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
    }
    let key=try History.put(0,"unique deletion test","test")
    shelf.search.stringValue="unique deletion test"
    shelf.refresh()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
    precondition(shelf.selected.first?.hash==key)
    shelf.deleteSelection()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
    precondition(shelf.rows.isEmpty && shelf.selected.isEmpty)
    try History.put(0,"unique deletion test","test")
    let restored=try History.page("unique deletion test")
    precondition(restored.count==1)
    try History.put(0,"unique deletion test second","test")
    try History.put(0,"unique deletion test third","test")
    shelf.refresh()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
    shelf.table.selectRowIndexes([0,2],byExtendingSelection:false)
    precondition(shelf.selected.count==2)
    let survivor=shelf.rows[1].hash
    shelf.deleteSelection()
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
    precondition(shelf.rows.count==1 && shelf.selected.first?.hash==survivor)
    print("single deletion, recopy and noncontiguous deletion OK")
    print("first page ready on reveal and pending toggle cancellation OK")
    print("stable count across 3 reopen cycles, real empty search OK")
    print("default, multi and search focus selection OK")
    print("SQLite 5551, paging, full search, text, files, PNG, dedup, concealed, mixed, UI OK")
} else {app.run()}
