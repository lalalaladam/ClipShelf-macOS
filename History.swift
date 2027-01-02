import AppKit
import SQLite3
import CryptoKit
import Carbon

enum History {
    static let root=historyRoot.deletingLastPathComponent()
    static var db:OpaquePointer?
    static func execute(_ sql:String,_ values:[String]=[],row:((OpaquePointer)->Void)?=nil) throws {
        var stmt:OpaquePointer?
        defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK, let s=stmt else{throw Issue("历史库查询失败")}
        for (i,v) in values.enumerated(){sqlite3_bind_text(s,Int32(i+1),v,Int32(v.utf8.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self))}
        while true {
            let rc=sqlite3_step(s)
            if rc==SQLITE_DONE{return}
            guard rc==SQLITE_ROW else{throw Issue("历史库读写失败")}
            row?(s)
        }
    }
    static func open()throws{
        try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:root.path)
        guard sqlite3_open(root.appendingPathComponent("History.sqlite").path,&db)==SQLITE_OK else{throw Issue("无法打开历史库")}
        sqlite3_busy_timeout(db,1500)
        try execute("PRAGMA secure_delete=ON")
        try execute("CREATE TABLE IF NOT EXISTS clips(id INTEGER PRIMARY KEY,kind INTEGER,title TEXT,app TEXT,key TEXT UNIQUE,paths TEXT,ts REAL)")
        try execute("CREATE TABLE IF NOT EXISTS snippets(id INTEGER PRIMARY KEY,name TEXT NOT NULL,keyword TEXT NOT NULL,category TEXT NOT NULL,body TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS snippetTerms(id INTEGER PRIMARY KEY,extras TEXT NOT NULL,aliases TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS snippetOrder(query TEXT NOT NULL,id INTEGER NOT NULL,position INTEGER NOT NULL,PRIMARY KEY(query,id))")
        try execute("CREATE TABLE IF NOT EXISTS snippetCategories(name TEXT PRIMARY KEY NOT NULL)")
        try execute("INSERT OR IGNORE INTO snippetCategories VALUES('默认')")
        try execute("INSERT OR IGNORE INTO snippetCategories SELECT DISTINCT category FROM snippets")
        try execute("CREATE INDEX IF NOT EXISTS byTime ON clips(ts DESC,id DESC)")
        var hasRemoved=false
        try execute("PRAGMA table_info(clips)") { if str($0,1)=="removed" {hasRemoved=true} }
        if !hasRemoved {try execute("ALTER TABLE clips ADD COLUMN removed INTEGER NOT NULL DEFAULT 0")}
        try prune()
        try migrateBookmarks()
        try syncImages(source:"ClipShelf")
    }
    static func prune() throws {
        let cutoff=Calendar(identifier:.gregorian).date(byAdding:.month,value:-3,to:Date())!
        try execute("DELETE FROM clips WHERE (kind IN (0,2,4) OR (kind=6 AND json_array_length(paths)=1)) AND ts<?",[String(cutoff.timeIntervalSinceReferenceDate)])
        try execute("DELETE FROM clips WHERE (kind IN (3,5) OR (kind=6 AND json_array_length(paths)>1)) AND ts<?",[String(Date.timeIntervalSinceReferenceDate-604800)])
    }
    @discardableResult static func put(_ kind:Int,_ title:String,_ source:String,paths:[String]=[],image:String?=nil,time:Double=Date.timeIntervalSinceReferenceDate)throws ->String{
        let kind=(kind==2 && !paths.isEmpty && paths.allSatisfy{["png","jpg","jpeg","gif","heic","heif","bmp","tiff","tif","webp"].contains(($0 as NSString).pathExtension.lowercased())}) ? 3:kind
        let json=String(decoding:try JSONEncoder().encode(paths),as:UTF8.self)
        var key=image ?? SHA256.hash(data:Data((String(kind)+(kind==0 ? title:json)).utf8)).map{String(format:"%02x",$0)}.joined()
        if kind==2 || kind==3 {
            var matches=[String]()
            try execute("SELECT key FROM clips WHERE kind IN (2,3) AND (paths=? OR key=?)",[json,key]){matches.append(str($0,0))}
            var reuse:String?
            for candidate in matches {
                let old=try tracked(candidate)
                if old.paths==paths && old.unresolved.isEmpty {reuse=candidate;break}
            }
            key=reuse ?? (matches.contains(key) ? UUID().uuidString:key)
        }
        try execute("INSERT INTO clips(kind,title,app,key,paths,ts) VALUES(?,?,?,?,?,?) ON CONFLICT(key) DO UPDATE SET removed=0,ts=excluded.ts,app=excluded.app,title=excluded.title",[String(kind),title,source,key,json,String(time)])
        if kind==2 || kind==3 {_ = try tracked(key)}
        return key
    }
    static func markCopied(_ items:[Entry]) throws {
        guard !items.contains(where:{$0.snippet != nil}) else{return}
        if items.count>1 {try saveGroup(items);return}
        guard let row=items.first else{return}
        try execute("UPDATE clips SET ts=? WHERE key=?",[String(Date.timeIntervalSinceReferenceDate),row.hash])
    }
    static func saveGroup(_ entries:[Entry]) throws {
        let items=expanded(entries)
        guard items.count>1 else{return}
        let keys=items.map{$0.hash}
        let counts=[0,1,2,6].map {k in items.filter{$0.kind==k}.count}
        let summary=zip(counts,["段文字","张图片","组文件","份富文本"]).compactMap{n,label in n==0 ? nil:"\(n)"+label}.joined(separator:" · ")
        let kind=counts[1]>0 || items.contains{$0.kind==6 && $0.paths.count>1} ? 5:4
        try put(kind,"组合 · "+summary,"ClipShelf",paths:keys)
        try removeBroken()
    }
    static func removeBroken() throws {
        try execute("DELETE FROM clips WHERE kind=6 AND EXISTS (SELECT 1 FROM json_each(clips.paths) j WHERE j.key>0 AND NOT EXISTS (SELECT 1 FROM clips AS img WHERE img.key=substr(j.value,instr(j.value,':')+1) AND img.kind=1))")
        try execute("DELETE FROM clips WHERE kind IN (4,5) AND EXISTS (SELECT 1 FROM json_each(clips.paths) j WHERE NOT EXISTS (SELECT 1 FROM clips AS member WHERE member.key=j.value AND member.kind NOT IN (4,5)))")
    }
    static func decode(_ s:OpaquePointer)->Entry{
        let kind=Int(sqlite3_column_int(s,1)),key=str(s,4)
        var e=Entry(id:sqlite3_column_int64(s,0),kind:kind==3 ? 2:kind,title:str(s,2),source:str(s,3),hash:key,linked:kind==1 ? historyRoot.appendingPathComponent(key):nil)
        if kind>=2 {e.paths=(try? JSONDecoder().decode([String].self,from:Data(str(s,5).utf8))) ?? []}
        e.time=sqlite3_column_double(s,6)
        return e
    }
    static func str(_ s:OpaquePointer,_ i:Int32)->String{
        String(decoding:UnsafeBufferPointer(start:sqlite3_column_text(s,i),count:Int(sqlite3_column_bytes(s,i))),as:UTF8.self)
    }
    static func syncImages(source:String)throws{
        var known=[String:Double]()
        try execute("SELECT key,ts FROM clips WHERE kind=1"){s in known[str(s,0)]=sqlite3_column_double(s,1)}
        for e in Recorder.list(prune:true){
            if let old=known.removeValue(forKey:e.hash),old>=e.time-0.0001 {continue}
            try put(1,e.title,source,image:e.hash,time:e.time)
        }
        for k in known.keys {try execute("DELETE FROM clips WHERE key=?",[k])}
        try removeBroken()
    }
    static func deleteRecords(_ entries:[Entry]) throws {
        // Keep image keys for disk sync, and members still needed by saved groups.
        try execute("SAVEPOINT deleteRecord")
        do {
            for entry in entries {
                try execute("UPDATE clips SET removed=1 WHERE id=? AND key=?",[String(entry.id),entry.hash])
            }
            try execute("""
                DELETE FROM clips WHERE removed=1 AND kind<>1 AND NOT EXISTS (
                    SELECT 1 FROM clips g, json_each(g.paths) j
                    WHERE g.kind IN (4,5) AND g.removed=0 AND j.value=clips.key
                )
                """)
            try execute("RELEASE deleteRecord")
        } catch {
            try? execute("ROLLBACK TO deleteRecord")
            try? execute("RELEASE deleteRecord")
            throw error
        }
    }
    static func count() throws -> Int {
        var total=0
        try execute("SELECT count(*) FROM clips WHERE removed=0") { total=Int(sqlite3_column_int64($0,0)) }
        return total
    }
    static func page(_ query:String,before:Entry?=nil,limit:Int=50)throws->[Entry]{
        var args=[String]()
        var sql="SELECT id,kind,title,app,key,paths,ts FROM clips WHERE removed=0"
        if !query.isEmpty {sql+=" AND (instr(lower(title),lower(?))>0 OR instr(lower(app),lower(?))>0 OR (kind IN (4,5) AND EXISTS(SELECT 1 FROM json_each(clips.paths) j JOIN clips m ON m.key=j.value WHERE instr(lower(m.title),lower(?))>0)))";args += [query,query,query]}
        if let e=before {sql+=" AND (ts,id)<(CAST(? AS REAL),CAST(? AS INTEGER))";args += [String(e.time),String(e.id)]}
        var result=[Entry]()
        try execute(sql+" ORDER BY ts DESC,id DESC LIMIT \(limit)",args){s in
            result.append(decode(s))
        }
        for i in result.indices where [4,5].contains(result[i].kind) {
            var members=[Entry]()
            try execute("SELECT c.id,c.kind,c.title,c.app,c.key,c.paths,c.ts FROM clips g,json_each(g.paths) j JOIN clips c ON c.key=j.value WHERE g.id=? AND c.kind NOT IN (4,5) ORDER BY j.key",[String(result[i].id)]){members.append(decode($0))}
            result[i].members=members
        }
        result.removeAll{[4,5].contains($0.kind) && $0.members.count != $0.paths.count}
        return try resolve(result)
    }
}
var shortcut:EventHotKeyRef?
func bindShortcut()->OSStatus {
    var spec=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
    let rc=InstallEventHandler(GetApplicationEventTarget(),{_,_,_ in
        DispatchQueue.main.async {
            guard NSApp.modalWindow==nil else{return}
            shelf.togglePanel()
        }
        return noErr
    },1,&spec,nil,nil)
    guard rc==noErr else{return rc}
    return RegisterEventHotKey(UInt32(kVK_ANSI_C),UInt32(cmdKey|optionKey),EventHotKeyID(signature:0x43534846,id:1),GetApplicationEventTarget(),0,&shortcut)
}
