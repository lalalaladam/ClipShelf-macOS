import AppKit
import UniformTypeIdentifiers

struct SnippetArchive:Codable {
    var groups:[String]
    var records:[Snippet]
    var orders:[String:[Int64]]?

    static func categories() throws -> [String] {
        var names=[String]()
        try History.execute("SELECT name FROM snippetCategories ORDER BY name='默认' DESC,name COLLATE NOCASE"){
            names.append(History.str($0,0))
        }
        return names
    }

    static func read() throws -> Self {
        try Self(groups:categories(),records:Snippet.matches("").compactMap{$0.snippet},orders:Snippet.orders())
    }

    static func write<T>(_ work:() throws -> T) throws -> T {
        try History.execute("SAVEPOINT manageSnippets")
        do {
            let result=try work()
            try History.execute("RELEASE manageSnippets")
            return result
        } catch {
            try? History.execute("ROLLBACK TO manageSnippets")
            try? History.execute("RELEASE manageSnippets")
            throw error
        }
    }

    static func changeGroup(_ old:String?,to name:String?) throws {
        guard old != "默认" else{throw Issue("默认分类不能修改")}
        try write {
            if let name {
                guard !name.isEmpty,try !categories().contains(name) else{throw Issue("请输入未使用的分类名")}
                try History.execute("INSERT INTO snippetCategories VALUES(?)",[name])
            }
            if let old {
                try History.execute("UPDATE snippets SET category=? WHERE category=?",[name ?? "默认",old])
                try History.execute("DELETE FROM snippetCategories WHERE name=?",[old])
            }
        }
    }

    func restore() throws -> Int {
        try Self.write {
            for name in groups where !name.isEmpty {
                try History.execute("INSERT OR IGNORE INTO snippetCategories VALUES(?)",[name])
            }
            func key(_ item:Snippet)->[[String]] {[[item.name,item.category,item.body],item.keywords,item.aliases ?? []]}
            let current=try Self.read()
            var available=Dictionary(grouping:current.records,by:key)
            var mapped=[Int64:Int64]()
            var added=0
            for var item in records.reversed() {
                guard !item.name.isEmpty,!item.category.isEmpty else{throw Issue("备份中存在空名称或空分类")}
                let fields=key(item),source=item.id
                if let match=available[fields]?.popLast() {
                    mapped[source]=match.id
                } else {
                    item.id=0
                    mapped[source]=try item.save()
                    added+=1
                }
            }
            for (query,ids) in orders ?? [:] where current.orders?[query.lowercased()]==nil {
                try Snippet.setOrder(query,ids.compactMap{mapped[$0]})
            }
            return added
        }
    }
}

final class SnippetManager:NSObject,NSTableViewDelegate,NSTableViewDataSource,NSSearchFieldDelegate {
    unowned let owner:Shelf
    let window=NSWindow(contentRect:NSMakeRect(0,0,900,540),
                        styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    let sidebar=NSTableView(),list=NSTableView(),search=NSSearchField(),count=NSTextField(labelWithString:"")
    let move=NSPopUpButton(frame:.zero,pullsDown:true)
    var archive=SnippetArchive(groups:[],records:[])
    var group:String?
    var visible=[Snippet]()
    var refreshing=false
    var buttons=[String:NSButton]()

    init(owner:Shelf) {
        self.owner=owner
        super.init()
        window.title="Snippets 管理"
        window.isReleasedWhenClosed=false
        window.contentMinSize=NSMakeSize(800,400)
        window.center()
        window.setFrameAutosaveName("SnippetManager")
        let top:NSView.AutoresizingMask=[.minYMargin]
        let right:NSView.AutoresizingMask=[.minXMargin]
        func add(_ view:NSView,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ mask:NSView.AutoresizingMask=[]) {
            view.frame=NSMakeRect(x,y,w,h)
            view.autoresizingMask=mask
            window.contentView!.addSubview(view)
        }
        func button(_ title:String,_ action:Selector,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ mask:NSView.AutoresizingMask=[]) {
            let b=NSButton(title:title,target:self,action:action)
            b.bezelStyle = .rounded
            buttons[title]=b
            add(b,x,y,width,30,mask)
        }
        for (title,x) in [("分类",20),("Snippets",232)] {
            let label=NSTextField(labelWithString:title)
            label.font = .systemFont(ofSize:14,weight:.semibold)
            add(label,CGFloat(x),501,152,22,top)
        }
        search.placeholderString="搜索名称、关键词或内容"
        search.delegate=self
        add(search,625,498,255,28,[.minXMargin,.minYMargin])
        for table in [sidebar,list] {
            let scroll=NSScrollView()
            scroll.borderType = .bezelBorder
            scroll.hasVerticalScroller=true
            scroll.autohidesScrollers=true
            let left=table===sidebar
            add(scroll,left ? 18:230,94,left ? 200:652,394,left ? [.height]:[.height,.width])
            table.frame=scroll.contentView.bounds
            table.style = left ? .sourceList:.inset
            table.rowHeight=28
            table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
            table.allowsMultipleSelection = !left
            table.allowsEmptySelection = !left
            if left {table.headerView=nil}
            let columns:[(String,CGFloat)]=left ? [("分类",180)]:[("名称",150),("关键词",100),("内容",175),("分类",145)]
            for (title,width) in columns {
                let c=NSTableColumn(identifier:NSUserInterfaceItemIdentifier(title))
                c.title=title
                c.minWidth=65
                c.width=width
                if !left {c.sortDescriptorPrototype=NSSortDescriptor(key:title,ascending:true)}
                table.addTableColumn(c)
            }
            scroll.hasHorizontalScroller = !left
            scroll.documentView=table
            table.delegate=self
            table.dataSource=self
        }
        list.registerForDraggedTypes([dragType])
        list.setDraggingSourceOperationMask(.move,forLocal:true)
        list.setDraggingSourceOperationMask([],forLocal:false)
        list.target=self
        list.doubleAction=#selector(edit)
        button("＋",#selector(createGroup),16,57,38)
        button("－",#selector(removeGroup),55,57,38)
        button("重命名",#selector(renameGroup),96,57,86)
        buttons["＋"]?.toolTip="新建分类"
        buttons["－"]?.toolTip="删除分类"
        button("＋ 添加",#selector(create),228,57,85)
        button("编辑",#selector(edit),315,57,68)
        button("删除",#selector(remove),385,57,68)
        add(move,457,58,112,28)
        count.alignment = .right
        count.textColor = .secondaryLabelColor
        add(count,674,63,204,20,right)
        button("导入…",#selector(loadBackup),16,13,80)
        button("导出…",#selector(backup),98,13,80)
        button("完成",#selector(finish),798,13,86,right)
        add(orderHint,230,18,330,20)
        orderHint.textColor = .secondaryLabelColor
        orderHint.font = .systemFont(ofSize:12)
        button("恢复默认排序",#selector(resetOrder),568,13,126)
        window.initialFirstResponder=search
    }

    func show() {
        if !window.isVisible {group=nil;search.stringValue=""}
        reload()
        window.makeKeyAndOrderFront(nil)
    }
    @objc func finish(){window.close()}
    func reload() {
        do {archive=try Recorder.queue.sync {try SnippetArchive.read()}}
        catch {NSAlert(error:error).runModal();return}
        refreshing=true
        if let group,!archive.groups.contains(group) {self.group=nil}
        sidebar.reloadData()
        let index=group.flatMap{archive.groups.firstIndex(of:$0)}.map{$0+1} ?? 0
        sidebar.selectRowIndexes([index],byExtendingSelection:false)
        sidebar.scrollRowToVisible(index)
        move.removeAllItems()
        move.addItem(withTitle:"移至分类…")
        for name in archive.groups {
            move.menu?.addItem(withTitle:name,action:#selector(moveSelection(_:)),keyEquivalent:"").target=self
        }
        refreshing=false
        filter()
    }
    func didSave(_ item:Snippet) {
        group=item.category
        search.stringValue=""
        reload()
        if let i=visible.firstIndex(where:{item.id==0 ? $0.name==item.name:$0.id==item.id}) {
            list.selectRowIndexes([i],byExtendingSelection:false)
            list.scrollRowToVisible(i)
        }
    }
    func value(_ item:Snippet,_ key:String)->String {
        switch key {
        case "名称":return item.name
        case "关键词":return item.keywordLabel
        case "分类":return item.category
        default:return item.body
        }
    }
    let orderHint=NSTextField(labelWithString:"")
    let dragType=NSPasteboard.PasteboardType("io.github.lalalaladam.clipshelf.snippet-row")
    var query:String {search.stringValue.lowercased()}
    var ranked:[Snippet] {Snippet.ranked(archive.records,query,archive.orders?[query] ?? [])}

    @objc func resetOrder() {
        let q=query
        change {try Snippet.setOrder(q,[])}
    }

    func tableView(_ table:NSTableView,pasteboardWriterForRow row:Int)->NSPasteboardWriting? {
        guard table===list,!query.isEmpty,visible.indices.contains(row) else{return nil}
        let writer=NSPasteboardItem()
        writer.setString(String(visible[row].id),forType:dragType)
        return writer
    }

    func tableView(_ table:NSTableView,validateDrop info:NSDraggingInfo,proposedRow row:Int,
                   proposedDropOperation operation:NSTableView.DropOperation)->NSDragOperation {
        guard table===list,info.draggingSource as? NSTableView === list,!query.isEmpty,row>=0 else{return []}
        list.setDropRow(row,dropOperation:.above)
        return .move
    }

    func tableView(_ table:NSTableView,acceptDrop info:NSDraggingInfo,row:Int,
                   dropOperation operation:NSTableView.DropOperation)->Bool {
        guard table===list,info.draggingSource as? NSTableView === list else{return false}
        let ids=(info.draggingPasteboard.pasteboardItems ?? []).compactMap{$0.string(forType:dragType).flatMap(Int64.init)}
        return reorder(Set(ids),before:row)
    }

    func reorder(_ ids:Set<Int64>,before row:Int)->Bool {
        let q=query,original=visible.map{$0.id}
        guard !q.isEmpty,!ids.isEmpty,ids.isSubset(of:Set(original)),(0...original.count).contains(row) else{return false}
        let index=original.prefix(row).filter{!ids.contains($0)}.count
        var changed=original.filter{!ids.contains($0)}
        changed.insert(contentsOf:original.filter{ids.contains($0)},at:index)
        guard changed != original else{return true}
        // Reorder just the visible category's slots within the complete search results.
        var iterator=changed.makeIterator()
        let slots=Set(original)
        let order=ranked.map{slots.contains($0.id) ? iterator.next()! : $0.id}
        do {
            try Recorder.queue.sync {try Snippet.setOrder(q,order)}
            reload()
            list.selectRowIndexes(IndexSet(visible.indices.filter{ids.contains(visible[$0].id)}),byExtendingSelection:false)
            if owner.window.isVisible {owner.refresh()}
            return true
        } catch {NSAlert(error:error).runModal();return false}
    }

    func filter() {
        let custom=archive.orders?[query] != nil
        buttons["恢复默认排序"]?.isHidden = !custom
        orderHint.stringValue=query.isEmpty ? "输入搜索词后，可拖动结果调整顺序" :
            (custom ? "已保存此搜索词的顺序 · 拖动可调整":"拖动条目，为此搜索词保存顺序")
        if !query.isEmpty && !list.sortDescriptors.isEmpty {list.sortDescriptors=[]}
        visible=ranked.filter{group==nil || $0.category==group}
        if query.isEmpty,let sort=list.sortDescriptors.first,let key=sort.key {
            visible.sort {a,b in
                value(a,key).localizedStandardCompare(value(b,key)) == (sort.ascending ? .orderedAscending:.orderedDescending)
            }
        }
        list.deselectAll(nil)
        list.reloadData()
        updateButtons()
    }
    var selection:[Snippet] {list.selectedRowIndexes.compactMap{visible.indices.contains($0) ? visible[$0]:nil}}
    func updateButtons() {
        let n=list.numberOfSelectedRows
        count.stringValue="共 \(visible.count) 条 · 已选 \(n) 条"
        buttons["编辑"]?.isEnabled=n==1
        buttons["删除"]?.isEnabled=n>0
        move.isEnabled=n>0
        for title in ["－","重命名"] {buttons[title]?.isEnabled=group != nil && group != "默认"}
    }
    func controlTextDidChange(_ obj:Notification){filter()}
    func tableView(_ tableView:NSTableView,sortDescriptorsDidChange oldDescriptors:[NSSortDescriptor]) {filter()}
    func tableViewSelectionDidChange(_ notification:Notification) {
        guard !refreshing else{return}
        if notification.object as? NSTableView === sidebar {
            let i=sidebar.selectedRow-1
            group=archive.groups.indices.contains(i) ? archive.groups[i]:nil
            filter()
        } else {updateButtons()}
    }
    func numberOfRows(in tableView:NSTableView)->Int {tableView===sidebar ? archive.groups.count+1:visible.count}
    func tableView(_ table:NSTableView,viewFor column:NSTableColumn?,row:Int)->NSView? {
        let left=table===sidebar
        var text=left ? (row==0 ? "全部 Snippets":archive.groups[row-1]):value(visible[row],column?.title ?? "")
        if !left && !query.isEmpty && column?.title=="名称" {text="≡  \(row+1)   "+text}
        let cell=NSTableCellView()
        let label=NSTextField(labelWithString:String(text.prefix(200)).components(separatedBy:.newlines).joined(separator:" "))
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines=1
        if !left {label.toolTip=String(text.prefix(500))}
        label.frame=NSMakeRect(left ? 26:3,5,max(30,(column?.width ?? 100)-(left ? 34:8)),18)
        cell.frame=NSMakeRect(0,0,column?.width ?? 100,28)
        label.autoresizingMask=[.width]
        cell.addSubview(label)
        cell.textField=label
        if left {
            let icon=NSImageView(frame:NSMakeRect(2,5,18,18))
            icon.image=NSImage(systemSymbolName:row==0 ? "square.grid.2x2":"folder",accessibilityDescription:nil)
            icon.contentTintColor = .controlAccentColor
            cell.addSubview(icon)
        }
        return cell
    }

    func change(_ work:() throws -> Void) {
        do {
            try Recorder.queue.sync {try work()}
            reload()
            if owner.window.isVisible {owner.refresh()}
        } catch {NSAlert(error:error).runModal()}
    }
    func confirm(_ title:String,_ detail:String)->Bool {
        let alert=NSAlert()
        alert.messageText=title
        alert.informativeText=detail
        alert.addButton(withTitle:"取消")
        alert.addButton(withTitle:"删除").hasDestructiveAction=true
        return alert.runModal() == .alertSecondButtonReturn
    }
    @objc func createGroup(){groupDialog(nil)}
    @objc func renameGroup(){if let group {groupDialog(group)}}
    func groupDialog(_ old:String?) {
        let alert=NSAlert()
        alert.messageText=old==nil ? "新建分类":"重命名分类"
        let field=NSTextField(frame:NSMakeRect(0,0,300,24))
        field.stringValue=old ?? ""
        alert.accessoryView=field
        alert.addButton(withTitle:"保存")
        alert.addButton(withTitle:"取消")
        alert.window.initialFirstResponder=field
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        let name=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if old==name {return}
        change {
            try SnippetArchive.changeGroup(old,to:name)
            group=name
        }
    }
    @objc func removeGroup() {
        guard let group,confirm("删除分类“\(group)”？","此分类中的所有条目都会移至「默认」，包括当前未显示的条目。") else{return}
        change {try SnippetArchive.changeGroup(group,to:nil)}
    }
    @objc func create(){owner.editor(Snippet(category:group ?? "默认"),fromManager:true)}
    @objc func edit(){if selection.count==1,let item=selection.first {owner.editor(item,fromManager:true)}}
    @objc func remove() {
        let items=selection
        guard !items.isEmpty,confirm("删除选中的 \(items.count) 条 Snippet？","此操作无法撤销。") else{return}
        change {try SnippetArchive.write {for item in items {try item.remove()}}}
    }
    @objc func moveSelection(_ sender:NSMenuItem) {
        let items=selection
        let name=sender.title
        change {
            try SnippetArchive.write {
                for var item in items {item.category=name;try item.save()}
            }
        }
    }
    @objc func backup() {
        let panel=NSSavePanel()
        panel.allowedContentTypes=[.json]
        panel.nameFieldStringValue="Snippets.json"
        panel.message="导出所有分类及正文。文件为明文，请妥善保管。"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {try JSONEncoder().encode(archive).write(to:url,options:.atomic)}
        catch {NSAlert(error:error).runModal()}
    }
    @objc func loadBackup() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.json]
        panel.message="选择 ClipShelf 的 Snippets 备份。已有条目将保留。"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            let incoming=try JSONDecoder().decode(SnippetArchive.self,from:Data(contentsOf:url))
            let n=try Recorder.queue.sync {try incoming.restore()}
            group=nil
            search.stringValue=""
            reload()
            if owner.window.isVisible {owner.refresh()}
            let alert=NSAlert()
            alert.messageText="已导入 \(n) 条，跳过 \(incoming.records.count-n) 条重复记录"
            alert.runModal()
        } catch {NSAlert(error:error).runModal()}
    }
}

func verifySnippetManager(_ shelf:Shelf) throws {
    func settle(){RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))}
    let sample=Snippet(name:"地址",keyword:"addr",category:"个人信息",body:"第一行\n第二行")
    let archive=SnippetArchive(groups:["个人信息","工作"],records:[sample,sample,Snippet(name:"邮箱",keyword:"mail",category:"工作",body:"demo@example.com")])
    let decoded=try JSONDecoder().decode(SnippetArchive.self,from:JSONEncoder().encode(archive))
    try Recorder.queue.sync {
        try History.execute("SAVEPOINT managerTest")
        let added=try decoded.restore()
        let repeated=try decoded.restore()
        precondition(added==3 && repeated==0)
    }
    shelf.snippetLink.performClick(nil);settle()
    shelf.manageButton.performClick(nil);settle()
    let m=shelf.manager!
    precondition(m.window.isVisible && !shelf.window.isVisible && m.list.numberOfRows==3)
    m.list.sortDescriptors=[NSSortDescriptor(key:"关键词",ascending:true)]
    precondition(m.visible.first?.keyword=="addr")
    m.sidebar.selectRowIndexes([m.archive.groups.firstIndex(of:"个人信息")!+1],byExtendingSelection:false)
    precondition(m.visible.count==2)
    m.list.selectAll(nil)
    m.moveSelection(m.move.menu!.item(withTitle:"工作")!)
    precondition(m.visible.isEmpty)
    try Recorder.queue.sync {
        try SnippetArchive.changeGroup("工作",to:"演示")
        try SnippetArchive.changeGroup("演示",to:nil)
    }
    m.group="默认"
    m.reload()
    precondition(m.visible.count==3)
    m.search.stringValue="mail"
    m.filter()
    precondition(m.visible.count==1)
    try Recorder.queue.sync {
        try Snippet(name:"协和一",keyword:"a",body:"甲",extras:["mail","邮箱"],aliases:["旧名"]).save()
        try Snippet(name:"协和二",keyword:"b",body:"乙 mail",extras:["邮箱"]).save()
        let alias=try Snippet.matches("旧名")
        precondition(alias.map{$0.title}==["甲"])
    }
    m.reload()
    precondition(m.visible.count==3 && m.visible.last?.body=="乙 mail")
    let last=m.visible.last!.id
    precondition(m.tableView(m.list,pasteboardWriterForRow:2) != nil && m.reorder([last],before:0))
    m.search.stringValue="协和"
    m.filter()
    precondition(m.visible.count==2 && m.reorder([last],before:2))
    try Recorder.queue.sync {
        let a=try Snippet.matches("MAIL"),b=try Snippet.matches("协和")
        precondition(a.first?.title=="乙 mail" && b.first?.title=="甲")
        let saved=try SnippetArchive.read()
        for item in saved.records {try item.remove()}
        _=try saved.restore()
        let restored=try Snippet.matches("mail")
        precondition(restored.first?.title=="乙 mail")
    }
    m.resetOrder()
    precondition(m.visible.first?.body=="乙 mail")
    m.search.stringValue="mail"
    m.filter()
    precondition(m.visible.first?.body=="乙 mail")
    m.resetOrder()
    m.search.stringValue=""
    m.finish()
    print("Multiple keywords, aliases, query-specific moves, backup and reset OK")
    try Recorder.queue.sync {
        try History.execute("ROLLBACK TO managerTest")
        try History.execute("RELEASE managerTest")
    }
    print("Snippet manager window, filter, sort, move, categories, JSON round trip OK")
}
