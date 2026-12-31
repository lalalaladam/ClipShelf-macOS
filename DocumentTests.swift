import AppKit
import PDFKit
import Quartz

func verifyTemporary(_ b:NSPasteboard,_ picture:Entry)throws {
    let data=try pngData(picture)
    let doc=NSMutableAttributedString(string:"测试 🧩",attributes:[.font:NSFont.boldSystemFont(ofSize:17)])
    for i in 0..<2 {
        let f=FileWrapper(regularFileWithContents:data)
        f.preferredFilename="photo-\(i).png"
        doc.append(NSAttributedString(attachment:NSTextAttachment(fileWrapper:f)))
        doc.append(NSAttributedString(string:"行\(i)"))
    }
    let wrapper=try doc.fileWrapper(from:NSRange(location:0,length:doc.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtfd])
    let rtfd=cache.appendingPathComponent("test-copy.rtfd")
    try wrapper.write(to:rtfd,options:.atomic,originalContentsURL:nil)
    let img=cache.appendingPathComponent("test-copy.png")
    try data.write(to:img)
    for file in [img,rtfd] {
        for _ in 0..<3{
            b.clearContents();b.writeObjects([file as NSURL])
            Recorder.record(b,source:"Transient")
        }
        Recorder.queue.sync{}
        try fm.removeItem(at:file)
    }
    let stored=try History.page("Transient").filter{$0.kind==6}
    precondition(stored.count==1 && stored[0].paths.count==3 && Recorder.list().count==1)
    let restored=try stored[0].restoredDocument()
    precondition(restored.string==doc.string)
    precondition((restored.attribute(.font,at:0,effectiveRange:nil) as? NSFont)?.pointSize==17)
    let e=stored[0]
    for r in e.pieces() where r.kind==1 {
        let actual=try pngData(r)
        precondition(actual==data)
    }
    _=try export(stored,b)
    precondition(NSAttributedString(rtfd:b.data(forType:.rtfd)!,documentAttributes:nil)?.string==doc.string)
    print("temp original gone, RTFD layout, 2 identical attachments, 1 PNG, replay OK")
}
func verifyDocs(_ pane:DocumentPane)throws {
    func wait(_ duration:Double=0.5){RunLoop.current.run(until:Date(timeIntervalSinceNow:duration))}
    let file=cache.appendingPathComponent("preview.pdf")
    let pdf=PDFDocument()
    for i in 0..<2 {pdf.insert(PDFPage(),at:i)}
    precondition(pdf.write(to:file))
    let word=cache.appendingPathComponent("preview.docx")
    let doc=NSAttributedString(string:"TEST WORD")
    let data=try doc.data(from:NSRange(location:0,length:doc.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.officeOpenXML])
    try data.write(to:word)
    pane.show([file,word]);wait()
    precondition(pane.pdf.document?.pageCount==2)
    pane.pdf.goToNextPage(nil);pane.larger();pane.fit()
    pane.nextFile();wait(0.8)
    precondition(pane.quick?.previewItem?.previewItemURL?.path==word.path)
    pane.show([word]);pane.show([file]);wait()
    precondition(pane.pdf.document?.pageCount==2 && pane.quick==nil)
    try fm.removeItem(at:word)
    pane.show([word]);wait()
    precondition(pane.message.stringValue=="原文件不存在" && pane.locate.isHidden)
    for code in [EPERM,EACCES] {
        precondition(DocumentIssue.classify(NSError(domain:NSPOSIXErrorDomain,code:Int(code))) == .denied)
    }
    precondition(DocumentIssue.classify(CocoaError(.fileReadNoPermission)) == .denied)
    precondition(DocumentIssue.classify(CocoaError(.fileReadNoSuchFile)) == .missing)
    precondition(DocumentIssue.classify(NSError(domain:NSPOSIXErrorDomain,code:Int(EIO))) == .unknown)
    do {try DocumentIssue.check(word);preconditionFailure()} catch DocumentIssue.missing {}
    let broken=cache.appendingPathComponent("bad.pdf")
    try Data("invalid".utf8).write(to:broken)
    pane.show([broken]);wait()
    precondition(pane.message.stringValue.contains("解析") && pane.locate.isHidden)
    pane.reset()
    print("PDFKit 2 pages, Office Quick Look item, fast switch and missing file OK")
}

func verifyBookmarks() throws {
    let first=cache.appendingPathComponent("before.txt")
    let second=cache.appendingPathComponent("other.pdf")
    let folder=cache.appendingPathComponent("moved")
    try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    let moved=folder.resolvingSymlinksInPath().appendingPathComponent("after.txt")
    try Data("one".utf8).write(to:first)
    try Data("two".utf8).write(to:second)
    let key=try History.put(2,"before","BookmarkTest",paths:[first.path,second.path])
    try History.execute("UPDATE clips SET bookmarks=NULL WHERE key=?",[key])
    try History.migrateBookmarks()
    try fm.moveItem(at:first,to:moved)
    try Data("replacement".utf8).write(to:first)
    let updated=try History.tracked(key)
    precondition(updated.paths.map{URL(fileURLWithPath:$0).resolvingSymlinksInPath()}==[moved,second].map{$0.resolvingSymlinksInPath()} && updated.unresolved.isEmpty)
    let newKey=try History.put(2,"new","BookmarkTest",paths:[first.path,second.path])
    precondition(newKey != key)
    try fm.removeItem(at:second)
    let broken=try History.tracked(key)
    precondition(broken.unresolved==[1] && (try? broken.files())==nil)
    let repaired=try History.tracked(key,replacing:1,with:first)
    try History.migrateBookmarks()
    let saved=try History.tracked(key)
    precondition(saved.paths==[updated.paths[0],first.path] && saved.unresolved.isEmpty && saved.id==repaired.id)
    try History.execute("DELETE FROM clips WHERE app='BookmarkTest'")
    print("bookmark migration, move + rename, path reuse, missing member and relink OK")
}

func verifySlides(_ pane:DocumentPane){
    guard let path=ProcessInfo.processInfo.environment["CLIPSHELF_TEST_PPTX"],
          let count=Int(ProcessInfo.processInfo.environment["CLIPSHELF_TEST_SLIDES"] ?? ""),count>2 else{return}
    func waitFor(_ predicate:()->Bool){
        let deadline=Date(timeIntervalSinceNow:8)
        while !predicate() && Date()<deadline {RunLoop.current.run(until:Date(timeIntervalSinceNow:0.05))}
        precondition(predicate(),"Slide state: \(pane.pageNumber.stringValue), total \(String(describing:pane.slideTotal))")
    }
    pane.show([URL(fileURLWithPath:path),cache.appendingPathComponent("preview.pdf")])
    waitFor{pane.pageNumber.stringValue=="1 / \(count)"}
    precondition(!pane.back.isEnabled && pane.forward.isEnabled && !pane.pager.isHidden)
    precondition(pane.controls.frame.maxX<pane.pager.frame.minX && pane.pager.frame.maxY<pane.pdf.frame.minY)
    pane.forward.performClick(nil)
    waitFor{pane.pageNumber.stringValue=="2 / \(count)"}
    pane.quick?.displayState=["CurrentPage":count-1]
    waitFor{!pane.forward.isEnabled && pane.pageNumber.stringValue=="\(count) / \(count)"}
    pane.back.performClick(nil)
    waitFor{pane.pageNumber.stringValue=="\(count-1) / \(count)"}
    pane.nextFile()
    precondition(pane.pager.isHidden && pane.slideTimer==nil)
    pane.reset()
    print("PPTX \(count) slides, navigation, sync, bounds, layout and cleanup OK")
}

func verifyPreviewCleanup() throws {
    let root = cache.appendingPathComponent("orphan-test")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let live = try PreviewScratch.create(in: root)
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    try child.run()
    child.waitUntilExit()
    let prefix = "ClipShelf-Preview-" + String(child.processIdentifier) + "-"
    let orphan = root.appendingPathComponent(prefix + UUID().uuidString)
    let link = root.appendingPathComponent(prefix + UUID().uuidString)
    let unrelated = root.appendingPathComponent(prefix + "not-a-uuid")
    let legacy = root.appendingPathComponent("ClipShelf-Preview-" + UUID().uuidString)
    for dir in [orphan, unrelated, legacy] {
        try fm.createDirectory(at: dir, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
    }
    try Data([1]).write(to: orphan.appendingPathComponent("sample.txt"))
    try fm.createSymbolicLink(at: link, withDestinationURL: live)
    PreviewScratch.cleanOrphans(in: root)
    precondition(!fm.fileExists(atPath: orphan.path))
    for dir in [link, live, unrelated, legacy] { precondition(fm.fileExists(atPath: dir.path)) }
    print("Orphan preview cleanup and exclusions OK")
}
