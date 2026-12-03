import AppKit

struct FileMove: Codable {
    var source: String
    var destination: String
    var date = Date()
    var completed = false
    var identity: String?
}
struct MoveResult {
    var moved: [FileMove] = []
    var errors: [String] = []
}
enum StorageError: LocalizedError {
    case conflict(String), recursive, runningApp, missing
    var errorDescription: String? {
        switch self {
        case .conflict(let name): return "“\(name)”已存在，未覆盖。"
        case .recursive: return "不能把文件夹移入它自己或它的子文件夹。"
        case .runningApp: return "应用正在运行，请先退出该应用再收纳。"
        case .missing: return "原文件已不存在。"
        }
    }
}
final class FileStorage {
    static func identity(_ url: URL) -> String? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return "\(info.st_dev):\(info.st_ino)" }
        return nil
    }
    let root: URL
    let historyDirectory: URL
    init(dataDirectory: URL, root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("DeskShelf 收纳", isDirectory: true)
        historyDirectory = dataDirectory.appendingPathComponent("MoveHistory", isDirectory: true)
    }
    func directory(for shelf: Shelf) -> URL {
        if let root = shelf.dailyCodexRoot { return DailyShelf.directory(root: URL(fileURLWithPath: root)) }
        if let data = shelf.storageBookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { return url }
        }
        if let path = shelf.storagePath { return URL(fileURLWithPath: path, isDirectory: true) }
        let name = String(shelf.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").prefix(48))
        return root.appendingPathComponent("\(name.isEmpty ? "收纳框" : name)-\(shelf.id.uuidString.prefix(6))", isDirectory: true)
    }
    func history(for id: UUID) -> [FileMove] {
        let url = historyDirectory.appendingPathComponent("\(id).json")
        guard let data = try? Data(contentsOf: url), let records = try? JSONDecoder().decode([FileMove].self, from: data) else { return [] }
        return records
    }
    func move(_ urls: [URL], into destination: URL, shelfID: UUID) -> MoveResult {
        var result = MoveResult(); let fm = FileManager.default
        do { try fm.createDirectory(at: destination, withIntermediateDirectories: true); try fm.createDirectory(at: historyDirectory, withIntermediateDirectories: true) }
        catch { result.errors.append(error.localizedDescription); return result }
        var records = history(for: shelfID)
        for source in urls {
            let target = destination.appendingPathComponent(source.lastPathComponent)
            do {
                guard fm.fileExists(atPath: source.path) else { throw StorageError.missing }
                let src = source.resolvingSymlinksInPath().standardizedFileURL.path
                let dst = target.resolvingSymlinksInPath().standardizedFileURL.path
                if src == dst { continue }
                if dst.hasPrefix(src + "/") { throw StorageError.recursive }
                if source.pathExtension.lowercased() == "app", NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.standardizedFileURL == source.standardizedFileURL }) { throw StorageError.runningApp }
                if fm.fileExists(atPath: target.path) { throw StorageError.conflict(source.lastPathComponent) }
                let pending = FileMove(source: source.path, destination: target.path)
                // Persist intended origin first; the actual directory is always the source of truth.
                records.append(pending)
                try JSONEncoder().encode(records).write(to: historyDirectory.appendingPathComponent("\(shelfID).json"), options: .atomic)
                try fm.moveItem(at: source, to: target)
                records[records.count - 1].completed = true
                records[records.count - 1].identity = Self.identity(target)
                try JSONEncoder().encode(records).write(to: historyDirectory.appendingPathComponent("\(shelfID).json"), options: .atomic)
                result.moved.append(records[records.count - 1])
            } catch { result.errors.append("\(source.lastPathComponent)：\(error.localizedDescription)") }
        }
        return result
    }
    func items(in directory: URL, shelfID: UUID, previous: [ShelfItem]) -> [ShelfItem] {
        let records = history(for: shelfID).filter { $0.completed }
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let previousByPath = Dictionary(previous.map { ($0.resolvedURL().standardizedFileURL.path, $0) }, uniquingKeysWith: { first, _ in first })
        var items = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.map { url -> ShelfItem in
            let identity = Self.identity(url)
            let old = previousByPath[url.standardizedFileURL.path]
            var item = old?.fileIdentity == identity ? (old ?? ShelfItem(url: url)) : ShelfItem(url: url)
            item.path = url.path; item.stored = true; item.fileIdentity = identity
            if item.originalPath == nil { item.originalPath = records.last(where: { $0.identity == identity && identity != nil })?.source }
            return item
        }
        // Keep old shortcut entries until the owner explicitly chooses to move their originals.
        for item in previous where item.stored != true && item.resolvedURL().deletingLastPathComponent().standardizedFileURL != directory.standardizedFileURL {
            if FileManager.default.fileExists(atPath: item.resolvedURL().path) { items.append(item) }
        }
        let oldOrder = Dictionary(previous.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return items.enumerated().sorted { (oldOrder[$0.element.id] ?? (100000 + $0.offset)) < (oldOrder[$1.element.id] ?? (100000 + $1.offset)) }.map { $0.element }
    }
    func restore(_ item: ShelfItem) throws {
        guard let path = item.originalPath else { return }
        let source = item.resolvedURL(), target = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: target.path) { throw StorageError.conflict(target.lastPathComponent) }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: target)
    }
}
