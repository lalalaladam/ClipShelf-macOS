import AppKit
import SQLite3

struct Snippet:Codable {
    var id:Int64=0
    var name="", keyword="", category="默认", body=""

    // Keep the first keyword in the original field for Build 52 archives.
    var extras:[String]?
    var aliases:[String]?
    var keywords:[String] {([keyword]+(extras ?? [])).filter{!$0.isEmpty}}
    var keywordLabel:String {keywords.joined(separator:" · ")}

    @discardableResult func save() throws -> Int64 {
        try SnippetArchive.write {
            try History.execute("INSERT OR IGNORE INTO snippetCategories VALUES(?)",[category])
            let fields=[name,keyword,category,body]
            var row=id
            if id==0 {
                try History.execute("INSERT INTO snippets(name,keyword,category,body) VALUES(?,?,?,?)",fields)
                row=sqlite3_last_insert_rowid(History.db)
            } else {
                try History.execute("UPDATE snippets SET name=?,keyword=?,category=?,body=? WHERE id=?",fields+[String(id)])
            }
            let lists=try [extras,aliases].map{String(decoding:try JSONEncoder().encode($0 ?? []),as:UTF8.self)}
            try History.execute("INSERT OR REPLACE INTO snippetTerms VALUES(?,?,?)",[String(row)]+lists)
            return row
        }
    }

    func remove() throws {
        try SnippetArchive.write {
            for table in ["snippetOrder","snippetTerms","snippets"] {
                try History.execute("DELETE FROM \(table) WHERE id=?",[String(id)])
            }
        }
    }

    static func orders(_ query:String?=nil) throws -> [String:[Int64]] {
        var result=[String:[Int64]]()
        let condition=query==nil ? "":" WHERE query=?"
        try History.execute("SELECT query,id FROM snippetOrder"+condition+" ORDER BY position",query.map{[$0]} ?? []) {
            result[History.str($0,0),default:[]].append(sqlite3_column_int64($0,1))
        }
        return result
    }

    static func setOrder(_ query:String,_ ids:[Int64]) throws {
        guard !query.isEmpty else{return}
        try SnippetArchive.write {
            try History.execute("DELETE FROM snippetOrder WHERE query=?",[query.lowercased()])
            for (index,id) in ids.enumerated() {
                try History.execute("INSERT INTO snippetOrder VALUES(?,?,?)",[query.lowercased(),String(id),String(index)])
            }
        }
    }

    static func ranked(_ items:[Snippet],_ query:String,_ order:[Int64])->[Snippet] {
        let q=query.lowercased()
        guard !q.isEmpty else{return items}
        var buckets=Array(repeating:[Snippet](),count:5)
        for item in items {
            let keys=item.keywords.map{$0.lowercased()}
            let rank:Int
            if keys.contains(q) {rank=0}
            else if keys.contains(where:{$0.hasPrefix(q)}) {rank=1}
            else if ([item.name]+(item.aliases ?? [])).contains(where:{$0.lowercased().contains(q)}) {rank=2}
            else if item.body.lowercased().contains(q) {rank=3}
            else if keys.contains(where:{$0.contains(q)}) || item.category.lowercased().contains(q) {rank=4}
            else {continue}
            buckets[rank].append(item)
        }
        let matches=buckets.flatMap{$0}
        guard !order.isEmpty else{return matches}
        let byID=Dictionary(uniqueKeysWithValues:matches.map{($0.id,$0)})
        let saved=Set(order)
        return order.compactMap{byID[$0]}+matches.filter{!saved.contains($0.id)}
    }

    static func matches(_ query:String) throws -> [Entry] {
        var items=[Snippet](),failure:Error?
        try History.execute("""
            SELECT s.id,s.name,s.keyword,s.category,s.body,t.extras,t.aliases
            FROM snippets s LEFT JOIN snippetTerms t ON t.id=s.id ORDER BY s.id DESC
            """) { s in
            var item=Snippet(id:sqlite3_column_int64(s,0),name:History.str(s,1),keyword:History.str(s,2),
                             category:History.str(s,3),body:History.str(s,4))
            if sqlite3_column_type(s,5) != SQLITE_NULL {
                do {
                    item.extras=try JSONDecoder().decode([String].self,from:Data(History.str(s,5).utf8))
                    item.aliases=try JSONDecoder().decode([String].self,from:Data(History.str(s,6).utf8))
                } catch {failure=error}
            }
            items.append(item)
        }
        if let failure {throw failure}
        let q=query.lowercased()
        let order=q.isEmpty ? [] : try orders(q)[q] ?? []
        return ranked(items,q,order).map {item in
            Entry(snippet:item,id:-item.id,kind:0,title:item.body,source:item.category,hash:"snippet-\(item.id)")
        }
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
        let form=NSView(frame:NSMakeRect(0,0,450,405))
        let name=NSTextField(string:item.name)
        let keyword=NSTokenField(),alias=NSTokenField()
        for field in [keyword,alias] {
            field.tokenizingCharacterSet=CharacterSet(charactersIn:",，\n\r")
            field.tokenStyle = .rounded
            field.completionDelay=0
        }
        keyword.objectValue=item.keywords
        alias.objectValue=item.aliases ?? []
        alias.placeholderString="其他可搜索的名称（可选）"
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
        keyword.placeholderString="回车或逗号添加关键词"
        for (i,pair) in [("名称",name),("关键词",keyword),("别名",alias),("分类",group)].enumerated() {
            let y=CGFloat([376,298,264,230][i])
            let label=NSTextField(labelWithString:pair.0)
            label.frame=NSMakeRect(0,y+3,56,18)
            pair.1.frame=NSMakeRect(58,y,390,i==1 ? 68:24)
            pair.1.setAccessibilityLabel(pair.0)
            form.addSubview(label)
            form.addSubview(pair.1)
        }
        keyword.cell?.wraps=true
        keyword.cell?.isScrollable=false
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
            alert.window.makeFirstResponder(nil)
            func tokens(_ field:NSTokenField)->[String] {
                var seen=Set<String>()
                return ((field.objectValue as? [String]) ?? []).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
                    .filter{!$0.isEmpty && seen.insert($0).inserted}
            }
            let keys=tokens(keyword)
            let fields=[name,group].map{$0.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)}
            guard !fields[0].isEmpty,!body.string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                warning.stringValue="请填写名称和内容"
                alert.window.initialFirstResponder=fields[0].isEmpty ? name:body
                continue
            }
            let value=Snippet(id:item.id,name:fields[0],keyword:keys.first ?? "",
                              category:fields[1].isEmpty ? "默认":fields[1],body:body.string,
                              extras:Array(keys.dropFirst()),aliases:tokens(alias))
            do {
                _=try Recorder.queue.sync {try value.save()}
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
