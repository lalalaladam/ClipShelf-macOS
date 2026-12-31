import Foundation
import SQLite3

struct FileBookmark: Codable {
    let data: Data
    let inode: UInt64
    let reference: String?
    let volume: String?

    private static func volumeID(_ url: URL) -> String? {
        try? url.resourceValues(forKeys:[.volumeUUIDStringKey]).volumeUUIDString
    }

    static func create(_ url: URL) -> Self? {
        guard let inode = identifier(url),
              let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return nil }
        let reference = CFURLCreateFileReferenceURL(nil,url as CFURL,nil).map {
            CFURLGetString($0.takeRetainedValue()) as String
        }
        return Self(data:data, inode:inode, reference:reference, volume:volumeID(url))
    }

    private static func identifier(_ url: URL) -> UInt64? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_ino
    }

    func resolve(stale: inout Bool) -> URL? {
        // A bookmark can fall back to the original path after replacement.
        if let url = try? URL(resolvingBookmarkData:data, options:[.withoutUI,.withoutMounting],
                              relativeTo:nil, bookmarkDataIsStale:&stale),
           Self.identifier(url) == inode, volume == nil || Self.volumeID(url) == volume { return url }
        // File reference IDs can change on remount. Require the original volume.
        guard let reference, let volume, let url = NSURL(string:reference)?.filePathURL,
              Self.volumeID(url) == volume, Self.identifier(url) == inode else { return nil }
        stale = true
        return url
    }
}

extension History {
    static func migrateBookmarks() throws {
        var exists = false
        try execute("PRAGMA table_info(clips)") { if str($0,1) == "bookmarks" { exists = true } }
        if !exists { try execute("ALTER TABLE clips ADD COLUMN bookmarks TEXT") }
        var keys = [String]()
        try execute("SELECT key FROM clips WHERE kind IN (2,3) AND bookmarks IS NULL") { keys.append(str($0,0)) }
        for key in keys { _ = try tracked(key) }
    }

    // Called on Recorder.queue. Keep the original key stable for group references.
    static func tracked(_ key: String, replacing index: Int? = nil, with chosen: URL? = nil) throws -> Entry {
        var row: Entry?
        var stored = ""
        try execute("SELECT id,kind,title,app,key,paths,ts,bookmarks FROM clips WHERE key=? AND kind IN (2,3)",[key]) {
            row = decode($0)
            stored = str($0,7)
        }
        guard var entry = row else { throw Issue("文件记录已失效") }
        var links = stored.isEmpty ? entry.paths.map { FileBookmark.create(URL(fileURLWithPath:$0)) }
            : try JSONDecoder().decode([FileBookmark?].self, from:Data(stored.utf8))
        guard links.count == entry.paths.count else { throw Issue("文件书签数量不匹配") }
        var changed = stored.isEmpty
        if let i = index, let url = chosen {
            guard links.indices.contains(i), let link = FileBookmark.create(url) else { throw Issue("无法保存所选文件的书签") }
            links[i] = link
            entry.paths[i] = url.path
            changed = true
        }
        for i in links.indices {
            var stale = false
            guard let url = links[i]?.resolve(stale:&stale) else {
                entry.unresolved.insert(i)
                continue
            }
            let original = URL(fileURLWithPath:entry.paths[i])
            if original.path != url.path && original.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path { continue }
            if stale || entry.paths[i] != url.path {
                entry.paths[i] = url.path
                if let fresh = FileBookmark.create(url) { links[i] = fresh }
                changed = true
            }
        }
        if let i = index, entry.unresolved.contains(i) { throw Issue("无法验证所选文件") }
        if changed {
            entry.title = entry.paths.map { ($0 as NSString).lastPathComponent }.joined(separator:" · ")
            let paths = String(decoding:try JSONEncoder().encode(entry.paths),as:UTF8.self)
            let data = String(decoding:try JSONEncoder().encode(links),as:UTF8.self)
            try execute("UPDATE clips SET paths=?,title=?,bookmarks=? WHERE key=?",[paths,entry.title,data,key])
        }
        return entry.recognizingImage()
    }

    static func resolve(_ rows: [Entry]) throws -> [Entry] {
        try rows.map { item in
            if item.kind == 2 || (item.kind == 1 && !item.paths.isEmpty) { return try tracked(item.hash) }
            var row = item
            if !row.members.isEmpty { row.members = try resolve(row.members) }
            return row
        }
    }
}
