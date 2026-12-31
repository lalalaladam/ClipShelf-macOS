import AppKit
import Quartz
import Carbon

// NSScrollView can switch to legacy scrollbars when the input device changes.
// Keep this preview indicator independent of the system scrollbar preference.
final class PreviewScrollView: NSScrollView {
    private let thumb = CALayer()
    let upArrow = NSButton()
    let downArrow = NSButton()

    private func installArrow(_ button:NSButton, up:Bool) {
        let label = up ? "向上滚动一屏" : "向下滚动一屏"
        button.title = ""
        button.setAccessibilityLabel(label)
        button.image = NSImage(systemSymbolName:up ? "chevron.up" : "chevron.down",
                               accessibilityDescription:label)?.withSymbolConfiguration(
                                .init(pointSize:13,weight:.bold))
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = #selector(pagePreview(_:))
        button.isHidden = true
        addSubview(button, positioned:.above, relativeTo:contentView)
    }

    private let railWidth: CGFloat = 25
    private let trackInset: CGFloat = 34
    var indicatorFrame: NSRect { thumb.frame }

    override func tile() {
        super.tile()
        contentView.setFrameSize(NSSize(width:max(0,bounds.width-railWidth),height:bounds.height))
    }

    override func layout() {
        super.layout()
        updateEdges()
    }

    @objc private func updateEdges() {
        let visible = contentView.bounds
        let height = documentView?.frame.height ?? 0
        let x = bounds.maxX - 24
        let near:CGFloat = 5
        let far = bounds.height - 29
        upArrow.frame = NSRect(x:x,y:isFlipped ? near : far,width:24,height:24)
        downArrow.frame = NSRect(x:x,y:isFlipped ? far : near,width:24,height:24)
        upArrow.isHidden = height <= visible.height || visible.minY <= 0.5
        downArrow.isHidden = height <= visible.height || height-visible.maxY <= 0.5
    }

    @objc private func pagePreview(_ sender:NSButton) {
        guard let document=documentView else{return}
        let visible=contentView.bounds
        // Keep a few lines of context between pages.
        let step=max(1,visible.height-64)
        let y=visible.minY + (sender === upArrow ? -step : step)
        contentView.scroll(to:NSPoint(x:visible.minX,y:max(0,min(y,document.frame.height-visible.height))))
        reflectScrolledClipView(contentView)
    }
    private var lastOffset: CGFloat = 0
    private var hideTimer: Timer?
    var indicatorVisible: Bool { thumb.superlayer != nil && (thumb.opacity > 0 || thumb.animation(forKey:"fade") != nil) }

    func setupIndicator() {
        hasVerticalScroller = false
        wantsLayer = true
        thumb.cornerRadius = 2.5
        thumb.opacity = 0
        layer?.addSublayer(thumb)
        installArrow(upArrow,up:true)
        installArrow(downArrow,up:false)
        updateEdges()
        documentView?.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector:#selector(updateEdges),
            name:NSView.frameDidChangeNotification, object:documentView)
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector:#selector(offsetChanged),
            name:NSView.boundsDidChangeNotification, object:contentView)
    }

    func resetIndicator() {
        hideTimer?.invalidate()
        hideTimer = nil
        thumb.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumb.opacity = 0
        CATransaction.commit()
        lastOffset = 0
    }

    @objc private func offsetChanged() {
        updateEdges()
        let viewport = contentView.bounds.height
        let height = documentView?.frame.height ?? 0
        guard viewport > 2*trackInset, height > viewport else { resetIndicator(); return }
        let offset = min(max(0,contentView.bounds.minY),height-viewport)
        guard offset != lastOffset else { return }
        lastOffset = offset
        let track = viewport-2*trackInset
        let length = min(track,max(24,track*viewport/height))
        let top = trackInset+(track-length)*offset/(height-viewport)
        let y = isFlipped ? top : viewport-top-length
        thumb.removeAnimation(forKey:"fade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumb.frame = NSRect(x:bounds.width-14.5,y:y,width:5,height:length)
        thumb.zPosition = 1
        effectiveAppearance.performAsCurrentDrawingAppearance {
            thumb.backgroundColor = NSColor.labelColor.withAlphaComponent(0.42).cgColor
        }
        thumb.opacity = 1
        CATransaction.commit()
        hideTimer?.invalidate()
        let timer = Timer(timeInterval:0.55,repeats:false) { [weak self] _ in
            guard let self else { return }
            let fade = CABasicAnimation(keyPath:"opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.18
            self.resetIndicator()
            self.thumb.add(fade,forKey:"fade")
            self.lastOffset = self.contentView.bounds.minY
        }
        hideTimer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
}

enum PreviewScratch {
    private static let prefix = "ClipShelf-Preview-"

    static func create(in root: URL = fm.temporaryDirectory) throws -> URL {
        let name = prefix + String(getpid()) + "-" + UUID().uuidString
        let dir = root.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        return dir
    }

    static func cleanOrphans(in root: URL = fm.temporaryDirectory) {
        // Older directories have no process ID, so we cannot establish ownership.
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                     options: .skipsHiddenFiles) else { return }
        for dir in dirs where dir.lastPathComponent.hasPrefix(prefix) {
            let parts = dir.lastPathComponent.dropFirst(prefix.count).split(separator: "-", maxSplits: 1,
                                                                          omittingEmptySubsequences: false)
            guard parts.count == 2, let pid = pid_t(parts[0]), pid > 0, String(pid) == parts[0],
                  let uuid = UUID(uuidString: String(parts[1])), uuid.uuidString == parts[1],
                  kill(pid, 0) == -1, errno == ESRCH else { continue }
            var info = stat()
            guard lstat(dir.path, &info) == 0, info.st_uid == geteuid(),
                  info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o777 == 0o700 else { continue }
            try? fm.removeItem(at: dir)
        }
    }
}

final class Glass:NSView {
    let effect=NSVisualEffectView()
    let tint=NSView()
    override init(frame:NSRect){
        super.init(frame:frame)
        wantsLayer=true;layer?.cornerRadius=18;layer?.masksToBounds=true
        effect.frame=bounds;effect.autoresizingMask=[.width,.height]
        effect.material = .popover;effect.blendingMode = .behindWindow;effect.state = .active
        addSubview(effect)
        tint.frame=bounds
        tint.autoresizingMask=[.width,.height]
        tint.wantsLayer=true
        addSubview(tint)
        updateGlass()
    }
    required init?(coder:NSCoder){fatalError()}
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();updateGlass()}
    func updateGlass(){
        let light=effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua
        tint.isHidden = !light
        let opacity:CGFloat=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1:0.82
        tint.layer?.backgroundColor=NSColor(white:0.97,alpha:opacity).cgColor
    }
}

final class Popup:NSPanel,QLPreviewPanelDataSource,QLPreviewPanelDelegate {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
    private var urls=[URL]()
    private var temp:URL?
    private var epoch=0
    private var inherited:TISInputSource?
    var looking:Bool {QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible==true}
    override func acceptsPreviewPanelControl(_ panel:QLPreviewPanel!)->Bool {true}
    override func beginPreviewPanelControl(_ panel:QLPreviewPanel!){
        panel.dataSource=self;panel.delegate=self
    }
    override func endPreviewPanelControl(_ panel:QLPreviewPanel!){
        panel.dataSource=nil;panel.delegate=nil
    }
    func numberOfPreviewItems(in panel:QLPreviewPanel!)->Int {urls.count}
    func previewPanel(_ panel:QLPreviewPanel!,previewItemAt index:Int)->QLPreviewItem! {
        guard urls.indices.contains(index) else{return nil}
        return urls[index] as NSURL
    }
    func clearFiles(){
        urls=[]
        if let dir=temp {try? fm.removeItem(at:dir)}
        temp=nil
    }
    func closeLook(){
        if looking {QLPreviewPanel.shared()?.orderOut(nil)}
        clearFiles()
    }
    func windowWillClose(_ notification:Notification){clearFiles()}
    func prepare(_ rows:[Entry])throws{
        clearFiles()
        do {
            let entries=expanded(rows)
            if isMixedPreview(entries) {
                let dir=try PreviewScratch.create()
                temp=dir
                let url=dir.appendingPathComponent("图文组合.rtfd")
                let doc=previewDocument(entries,width:650,portable:true)
                let file=try doc.fileWrapper(from:NSRange(location:0,length:doc.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtfd])
                try file.write(to:url,options:.atomic,originalContentsURL:nil)
                urls=[url]
                return
            }
            for (i,r) in entries.enumerated(){
                switch r.kind {
                case 0:
                    if temp==nil {
                        temp=try PreviewScratch.create()
                    }
                    let u=temp!.appendingPathComponent("文本-\(i+1).txt")
                    try r.title.write(to:u,atomically:true,encoding:.utf8)
                    urls.append(u)
                case 1:urls.append(r.url)
                case 2:urls.append(contentsOf:try r.files())
                default:break
                }
            }
            guard !urls.isEmpty else{throw Issue("请先选择记录")}
            for url in urls {try DocumentIssue.check(url)}
        }catch{clearFiles();throw error}
    }
    func toggleLook(_ rows:[Entry]) throws {
        if looking {closeLook();makeKeyAndOrderFront(nil);return}
        try prepare(rows)
        guard let panel=QLPreviewPanel.shared() else{clearFiles();throw Issue("系统快速查看不可用")}
        makeMain();panel.updateController()
        if panel.dataSource == nil {panel.dataSource=self;panel.delegate=self}
        panel.level = .floating
        panel.reloadData()
        panel.currentPreviewItemIndex=0
        panel.makeKeyAndOrderFront(nil)
    }
    func previewPanel(_ panel:QLPreviewPanel!,handle event:NSEvent!)->Bool {
        guard event.type == .keyDown else{return false}
        if [49,53].contains(event.keyCode) {closeLook();makeKeyAndOrderFront(nil);return true}
        if [125,126].contains(event.keyCode) {
            let t=shelf.table
            let n=t.selectedRow+(event.keyCode==125 ? 1 : -1)
            if shelf.rows.indices.contains(n){
                t.selectRowIndexes([n],byExtendingSelection:false);t.scrollRowToVisible(n)
                do{try prepare(shelf.selected);panel.reloadData();panel.currentPreviewItemIndex=0}
                catch{closeLook();shelf.status.stringValue=error.localizedDescription}
            }
            return true
        }
        return false
    }
    func followInput(_ src:TISInputSource?){
        epoch+=1
        let ticket=epoch
        guard let src=src else{return}
        inherited=src
        for delay in [0.0,0.045,0.085,0.125,0.165,0.21,0.30] {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay){
                guard self.epoch==ticket,self.isKeyWindow,app.isActive,
                      (self.firstResponder as? NSTextView)?.hasMarkedText() != true else{return}
                if delay==0.30 {self.inherited=nil}
                let now=TISCopyCurrentKeyboardInputSource().takeRetainedValue()
                if !CFEqual(now,src){TISSelectInputSource(src)}
            }
        }
    }
    func inputBegan(){
        epoch+=1
        if let src=inherited, isKeyWindow,(firstResponder as? NSTextView)?.hasMarkedText() != true,
           !CFEqual(TISCopyCurrentKeyboardInputSource().takeRetainedValue(),src){TISSelectInputSource(src)}
        inherited=nil
    }
}

func isMixedPreview(_ entries:[Entry])->Bool {
    (entries.contains{$0.kind==6} || (entries.contains{$0.kind==1} && entries.contains{$0.kind==0})) && entries.allSatisfy{[0,1,6].contains($0.kind)}
}

let sidebarPreviewFontSize:CGFloat=14

func previewDocument(_ entries:[Entry],width:CGFloat,portable:Bool=false)->NSAttributedString {
    let doc=NSMutableAttributedString(string:"")
    let style=NSMutableParagraphStyle()
    style.paragraphSpacing=10
    let attributes:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:portable ? 16:sidebarPreviewFontSize),.foregroundColor:portable ? NSColor.black:NSColor.labelColor,.paragraphStyle:style]
    func append(_ s:String){doc.append(NSAttributedString(string:s,attributes:attributes))}
    for (i,e) in entries.enumerated(){
        if i>0 {append("\n")}
        if e.kind==6 {
            do{doc.append(try e.restoredDocument(width:portable ? nil:width))}
            catch{append("〔\(error.localizedDescription)〕")}
            continue
        }
        if e.kind==0 {append(e.title);continue}
        autoreleasepool {
            guard let image=e.image(Int(width*2)),image.size.width>0 else{append("〔\(e.unavailable)〕");return}
            let scale=min(1,width/image.size.width)
            let size=NSSize(width:image.size.width*scale,height:image.size.height*scale)
            image.size=size
            let attachment:NSTextAttachment
            if portable {
                guard let data=image.tiffRepresentation else {append("〔图片不可用〕");return}
                let wrapper=FileWrapper(regularFileWithContents:data)
                wrapper.preferredFilename="preview-\(i).tiff"
                attachment=NSTextAttachment(fileWrapper:wrapper)
            } else {
                attachment=NSTextAttachment()
                attachment.attachmentCell=NSTextAttachmentCell(imageCell:image)
            }
            attachment.bounds=NSRect(origin:.zero,size:size)
            doc.append(NSAttributedString(attachment:attachment))
        }
    }
    return doc
}
