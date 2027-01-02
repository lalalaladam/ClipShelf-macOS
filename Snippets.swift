import AppKit
import SQLite3

struct Snippet:Codable {
    var id:Int64=0
    var name="", keyword="", category="默认", body=""

    func save() throws {
        try History.execute("INSERT OR IGNORE INTO snippetCategories VALUES(?)",[category])
        let fields=[name,keyword,category,body]
        if id==0 {
            try History.execute("INSERT INTO snippets(name,keyword,category,body) VALUES(?,?,?,?)",fields)
        } else {
            try History.execute("UPDATE snippets SET name=?,keyword=?,category=?,body=? WHERE id=?",fields+[String(id)])
        }
    }

    func remove() throws {
        try History.execute("DELETE FROM snippets WHERE id=?",[String(id)])
    }

    static func matches(_ query:String) throws -> [Entry] {
        let q=query.lowercased()
        var buckets=Array(repeating:[Entry](),count:5)
        try History.execute("SELECT id,name,keyword,category,body FROM snippets ORDER BY id DESC") { s in
            let item=Snippet(id:sqlite3_column_int64(s,0),name:History.str(s,1),keyword:History.str(s,2),
                             category:History.str(s,3),body:History.str(s,4))
            let key=item.keyword.lowercased()
            let rank:Int
            if q.isEmpty || key==q {rank=0}
            else if key.hasPrefix(q) {rank=1}
            else if item.name.lowercased().contains(q) {rank=2}
            else if item.body.lowercased().contains(q) {rank=3}
            else if key.contains(q) || item.category.lowercased().contains(q) {rank=4}
            else {return}
            buckets[rank].append(Entry(snippet:item,id:-item.id,kind:0,title:item.body,
                                       source:item.category,hash:"snippet-\(item.id)"))
        }
        return buckets.flatMap{$0}
    }
}

extension Shelf {
    func setupSnippets() {
        for (button,action,frame) in [
            (snippetLink,#selector(switchLibrary),NSMakeRect(9,467,365,29)),
            (addSnippet,#selector(newSnippet),NSMakeRect(8,5,326,29)),
            (manageButton,#selector(manageSnippets),NSMakeRect(337,5,39,29)),
            (editSnippet,#selector(editSelected),NSMakeRect(398,6,70,29))
        ] {
            button.target=self
            button.action=action
            button.bezelStyle = .rounded
            button.frame=frame
            window.contentView?.addSubview(button)
        }
        manageButton.image=NSImage(systemSymbolName:"gearshape",accessibilityDescription:"管理 Snippets")
        manageButton.toolTip="管理 Snippets"
        snippetLink.isBordered=false
        snippetLink.alignment = .left
        snippetLink.font = .systemFont(ofSize:15,weight:.medium)
        snippetLink.imagePosition = .imageLeading
        snippetLink.contentTintColor = .controlAccentColor
        editSnippet.isHidden=true
        table.snippetMenu={ [weak self] row in
            guard let self, self.rows.indices.contains(row), self.rows[row].snippet != nil else{return nil}
            self.table.selectRowIndexes([row],byExtendingSelection:false)
            let menu=NSMenu()
            menu.addItem(withTitle:"编辑…",action:#selector(self.editSelected),keyEquivalent:"").target=self
            menu.addItem(withTitle:"删除 Snippet…",action:#selector(self.removeSelected),keyEquivalent:"").target=self
            return menu
        }
        updateLibrary()
    }

    func updateLibrary() {
        let visible=inLibrary || search.stringValue.isEmpty
        snippetLink.isHidden = !visible
        snippetLink.title=inLibrary ? "  返回剪贴板历史" : "  All Snippets  ›"
        snippetLink.image=NSImage(systemSymbolName:inLibrary ? "chevron.left":"star.square.fill",accessibilityDescription:nil)
        search.placeholderString=inLibrary ? "搜索 Snippets":"搜索剪贴板历史"
        manageButton.isHidden = !inLibrary
        addSnippet.isHidden = !inLibrary
        table.enclosingScrollView?.frame.size.height=visible ? 428:458
    }

    @objc func switchLibrary() {
        window.closeLook()
        inLibrary.toggle()
        search.stringValue=""
        window.makeFirstResponder(search)
        refresh()
    }

    @objc func manageSnippets() {
        if manager==nil {manager=SnippetManager(owner:self)}
        manager?.show()
        dismiss()
    }
    @objc func newSnippet() { if inLibrary { editor(Snippet()) } }
    @objc func editSelected() {
        if selected.count==1,let item=selected.first?.snippet {editor(item)}
    }

    @objc func removeSelected() {
        guard selected.count==1,let item=selected.first?.snippet else{return}
        let alert=NSAlert()
        alert.messageText="删除“\(item.name)”？"
        alert.informativeText="此操作无法撤销。剪贴板历史将保留。"
        alert.addButton(withTitle:"取消")
        alert.addButton(withTitle:"删除").hasDestructiveAction=true
        guard alert.runModal() == .alertSecondButtonReturn else{return}
        do {
            try Recorder.queue.sync {try item.remove()}
            if manager?.window.isVisible==true {manager?.reload()}
            applyFilter(selecting:max(0,table.selectedRow))
        } catch {NSAlert(error:error).runModal()}
    }

    func editor(_ item:Snippet,fromManager:Bool=false) {
        window.closeLook()
        let alert=NSAlert()
        alert.messageText=item.id==0 ? "添加 Snippet":"编辑 Snippet"
        let form=NSView(frame:NSMakeRect(0,0,450,327))
        let name=NSTextField(string:item.name), keyword=NSTextField(string:item.keyword)
        let group=NSComboBox()
        group.stringValue=item.category
        var groups=["默认"]
        do {
            try Recorder.queue.sync {
                groups=try SnippetArchive.categories()
            }
        } catch {NSAlert(error:error).runModal();return}
        group.addItems(withObjectValues:groups)
        name.placeholderString="例如：工作邮箱"
        keyword.placeholderString="仅用于搜索（可选）"
        for (i,pair) in [("名称",name),("关键词",keyword),("分类",group)].enumerated() {
            let y=CGFloat(298-i*34)
            let label=NSTextField(labelWithString:pair.0)
            label.frame=NSMakeRect(0,y+3,56,18)
            pair.1.frame=NSMakeRect(58,y,390,24)
            pair.1.setAccessibilityLabel(pair.0)
            form.addSubview(label)
            form.addSubview(pair.1)
        }
        let label=NSTextField(labelWithString:"内容")
        label.frame=NSMakeRect(0,201,200,20)
        form.addSubview(label)
        let scroll=NSTextView.scrollableTextView()
        scroll.frame=NSMakeRect(0,22,450,175)
        scroll.borderType = .bezelBorder
        let body=scroll.documentView as! NSTextView
        body.isRichText=false
        body.allowsUndo=true
        body.isAutomaticQuoteSubstitutionEnabled=false
        body.isAutomaticDashSubstitutionEnabled=false
        body.isAutomaticTextReplacementEnabled=false
        body.font = .systemFont(ofSize:14)
        body.textContainerInset=NSMakeSize(6,6)
        body.string=item.body
        body.setAccessibilityLabel("内容")
        form.addSubview(scroll)
        let warning=NSTextField(labelWithString:"")
        warning.textColor = .systemRed
        warning.frame=NSMakeRect(0,0,450,19)
        form.addSubview(warning)
        alert.accessoryView=form
        alert.addButton(withTitle:"保存")
        alert.addButton(withTitle:"取消")
        alert.window.initialFirstResponder=name
        defer {if window.isVisible {window.makeFirstResponder(search)}}
        while alert.runModal() == .alertFirstButtonReturn {
            let fields=[name,keyword,group].map{$0.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)}
            guard !fields[0].isEmpty,!body.string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                warning.stringValue="请填写名称和内容"
                alert.window.initialFirstResponder=fields[0].isEmpty ? name:body
                continue
            }
            let value=Snippet(id:item.id,name:fields[0],keyword:fields[1],
                              category:fields[2].isEmpty ? "默认":fields[2],body:body.string)
            do {
                try Recorder.queue.sync {try value.save()}
                if fromManager {manager?.didSave(value);if window.isVisible {refresh()};return}
                if manager?.window.isVisible==true {manager?.reload()}
                if item.id==0 {search.stringValue=""}
                applyFilter(selecting:item.id==0 ? 0:max(0,table.selectedRow))
                return
            } catch {warning.stringValue=error.localizedDescription}
        }
    }
}

extension History {
    // Only history records can be used as the (time, id) pagination cursor.
    static func searchPage(_ query:String,library:Bool,anchor:Entry?,existing:[Entry],limit:Int) throws -> ([Entry],Bool) {
        if library {return (try Snippet.matches(query),false)}
        let first=anchor==nil && !query.isEmpty
        let snippets=first ? try Snippet.matches(query):existing
        let bodies=Set(snippets.map{$0.title})
        var result=first ? snippets:[]
        var cursor=anchor
        while true {
            let page=try page(query,before:cursor,limit:limit)
            result.append(contentsOf:page.filter{$0.kind != 0 || !bodies.contains($0.title)})
            guard page.count==limit else{return (result,false)}
            if result.last?.snippet==nil && !result.isEmpty {return (result,true)}
            cursor=page.last
        }
    }
}

func verifySnippets() throws {
    try History.execute("SAVEPOINT snippetTest")
    defer {
        try? History.execute("ROLLBACK TO snippetTest")
        try? History.execute("RELEASE snippetTest")
    }
    for (name,key,text) in [("A","MAIL","地址\nmail"),("B","mail2","第二条"),("mail C","","第三条"),("D","","mail body")] {
        try Snippet(name:name,keyword:key,body:text).save()
    }
    try History.put(0,"other mail","test")
    try History.put(0,"地址\nmail","test")
    try History.prune()
    let (rows,_)=try History.searchPage("mail",library:false,anchor:nil,existing:[],limit:1)
    precondition(rows.compactMap{$0.snippet?.name}==["A","B","mail C","D"])
    precondition(rows.count==5 && rows.last?.title=="other mail")
    var item=rows[0].snippet!
    item.body="  新内容\n"
    try item.save()
    let updated=try Snippet.matches("新内容")
    precondition(updated.first?.title==item.body)
    try item.remove()
    let remaining=try Snippet.matches("")
    precondition(remaining.count==3)
    print("Snippet ranking, retention, duplicate page, edit and deletion OK")
}
