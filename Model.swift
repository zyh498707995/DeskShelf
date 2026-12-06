import AppKit

struct ShelfItem: Codable, Equatable {
    var id = UUID()
    var path: String
    var bookmark: Data?
    var originalPath: String?
    var stored: Bool?
    var fileIdentity: String?
    init(url: URL) {
        path = url.path
        bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }
    static func applicationURL(for url: URL) -> URL? {
        guard url.isFileURL else { return nil }
        let isAlias = (try? url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true
        let target = isAlias ? (try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])) ?? url : url
        let resolved = target.standardizedFileURL.resolvingSymlinksInPath()
        return resolved.pathExtension.lowercased() == "app" ? resolved : nil
    }

    func resolvedURL() -> URL {
        if stored == true { return URL(fileURLWithPath: path) }
        if let data = bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { return url }
        }
        return URL(fileURLWithPath: path)
    }
}
struct ShelfLabelColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    var color: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

struct Shelf: Codable {
    var id = UUID()
    var title = "我的收纳框"
    var x: Double = 100
    var y: Double = 160
    var width: Double = 360
    var height: Double = 300
    var red: Double = 0.16
    var green: Double = 0.22
    var blue: Double = 0.32
    var opacity: Double = 0.78
    var radius: Double = 12
    var iconSize: Double = 48
    var textSize: Double = 12
    var labelColor: ShelfLabelColor?
    var showIconNames: Bool?
    var displaysIconNames: Bool { showIconNames ?? true }
    var iconCaptionHeight: Double { max(34, ceil(textSize * 2.45)) }
    var titleSize: Double?
    var headerFontSize: Double { min(20, max(10, titleSize ?? 12)) }
    var spacing: Double = 12
    var appearanceMode: String? = "system"
    var lightText = true
    var floating = false
    var locked = false
    var items: [ShelfItem] = []
    var dailyCodexRoot: String?
    var dailyScope: String?
    var dailyDate: String?
    var isDaily: Bool { dailyCodexRoot != nil }
    var storagePath: String?
    var storageBookmark: Data?
    var collapsed: Bool?
    var expandedHeight: Double?
    var isCollapsed: Bool { collapsed ?? false }
    var color: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: opacity) }
    var frame: NSRect { NSRect(x: x, y: y, width: width, height: height) }
    mutating func applyStyle(from source: Shelf) {
        red = source.red
        green = source.green
        blue = source.blue
        opacity = source.opacity
        radius = source.radius
        iconSize = source.iconSize
        textSize = source.textSize
        titleSize = source.titleSize
        spacing = source.spacing
        appearanceMode = source.appearanceMode
        lightText = source.lightText
        labelColor = source.labelColor
        showIconNames = source.showIconNames
    }

    mutating func add(_ urls: [URL]) {
        var paths = Set(items.map { $0.resolvedURL().standardizedFileURL.resolvingSymlinksInPath().path })
        for url in urls where url.isFileURL {
            let key = url.standardizedFileURL.resolvingSymlinksInPath().path
            if paths.insert(key).inserted { items.append(ShelfItem(url: url)) }
        }
    }
}
struct Library: Codable {
    var version = 1
    var shelves: [Shelf] = []

    mutating func applyShelfStyle(from sourceID: UUID, to targetIDs: Set<UUID>) -> [UUID] {
        guard let source = shelves.first(where: { $0.id == sourceID }) else { return [] }
        var changed: [UUID] = []
        for index in shelves.indices {
            let id = shelves[index].id
            guard id != sourceID, targetIDs.contains(id) else { continue }
            shelves[index].applyStyle(from: source)
            changed.append(id)
        }
        return changed
    }
}
final class Store {
    let directory: URL
    let url: URL
    var library: Library
    init(directory: URL? = nil) throws {
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DeskShelf")
        self.directory = root
        self.url = root.appendingPathComponent("layout.json")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            do {
                library = try JSONDecoder().decode(Library.self, from: data)
                guard library.version == 1 else { throw NSError(domain: "DeskShelf", code: 1, userInfo: [NSLocalizedDescriptionKey: "布局版本高于当前软件，请更新 DeskShelf。原布局未修改。"] ) }
            } catch {
                // Never overwrite a layout that cannot be understood.
                throw NSError(domain: "DeskShelf", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法读取布局。原文件已保留：\(url.path)\n\(error.localizedDescription)"])
            }
        } else { library = Library() }
    }
    func save() throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        if FileManager.default.fileExists(atPath: url.path) {
            let backup = directory.appendingPathComponent("layout.previous.json")
            let old = try Data(contentsOf: url)
            try old.write(to: backup, options: .atomic)
        }
        try data.write(to: url, options: .atomic)
    }
    func index(_ id: UUID) -> Int? { library.shelves.firstIndex { $0.id == id } }
}
