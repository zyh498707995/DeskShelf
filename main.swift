import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store!
    var files: FileStorage!
    var controllers: [UUID: ShelfController] = [:]
    var status: NSStatusItem!
    var saveTimer: Timer?
    var hidden = false
    var failing = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        let dataOverride = ProcessInfo.processInfo.environment["DESKSHELF_DATA_DIR"].map { URL(fileURLWithPath: $0) }
        do { store = try Store(directory: dataOverride) }
        catch { alert("DeskShelf 无法读取布局", error.localizedDescription); NSApp.terminate(nil); return }
        files = FileStorage(dataDirectory: store.directory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "DeskShelf 桌面收纳") { image.isTemplate = true; status.button?.image = image }
        else { status.button?.title = "▦" }
        rebuildMenu()
        if store.library.shelves.isEmpty {
            var shelf = Shelf()
            if let frame = NSScreen.main?.visibleFrame { shelf.x = frame.minX + 50; shelf.y = frame.maxY - shelf.height - 50 }
            create(shelf)
        } else {
            for shelf in store.library.shelves { controllers[shelf.id] = ShelfController(app: self, shelf: shelf) }
        }
    }
    func rebuildMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: "DeskShelf · 桌面收纳", action: nil, keyEquivalent: ""); menu.addItem(title); menu.addItem(.separator())
        for (text, action, key) in [("新建收纳框", #selector(newShelf), "n"), (hidden ? "显示所有收纳框" : "隐藏所有收纳框", #selector(toggleHidden), "h"), ("把收纳框移回当前屏幕", #selector(resetPositions), ""), ("打开布局数据文件夹", #selector(openData), ""), ("导出布局…", #selector(exportLayout), ""), ("关于与使用说明", #selector(about), ""), ("退出 DeskShelf", #selector(quit), "q")] {
            let item = NSMenuItem(title: text, action: action, keyEquivalent: key); item.target = self; menu.addItem(item)
        }
        status.menu = menu
    }
    @objc func newShelf() {
        var shelf = Shelf(); shelf.title = "收纳框 \(store.library.shelves.count + 1)"
        if let frame = NSScreen.main?.visibleFrame { let offset = Double(store.library.shelves.count % 6) * 28; shelf.x = frame.minX + 60 + offset; shelf.y = frame.maxY - shelf.height - 60 - offset }
        create(shelf)
    }
    func create(_ shelf: Shelf) {
        store.library.shelves.append(shelf)
        controllers[shelf.id] = ShelfController(app: self, shelf: shelf)
        if hidden { controllers[shelf.id]?.panel.orderOut(nil) }
        scheduleSave()
    }
    func remove(_ id: UUID) {
        controllers[id]?.close(); controllers.removeValue(forKey: id)
        store.library.shelves.removeAll { $0.id == id }; scheduleSave()
    }
    @objc func toggleHidden() {
        hidden.toggle()
        for c in controllers.values { if hidden { c.panel.orderOut(nil) } else { c.appear() } }
        rebuildMenu()
    }
    @objc func resetPositions() {
        guard let f = NSScreen.main?.visibleFrame else { return }
        for (i, c) in controllers.values.enumerated() {
            let offset = Double(i % 6) * 26
            c.panel.setFrameOrigin(NSPoint(x: f.minX + 50 + offset, y: f.maxY - c.panel.frame.height - 50 - offset))
            c.recordFrame(); c.panel.orderFrontRegardless()
        }
        hidden = false; rebuildMenu()
    }
    @objc func openData() { NSWorkspace.shared.open(store.directory) }
    @objc func exportLayout() {
        let picker = NSSavePanel(); picker.nameFieldStringValue = "DeskShelf-layout.json"; NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK, let url = picker.url {
            do { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; try e.encode(store.library).write(to: url, options: .atomic) }
            catch { alert("导出失败", error.localizedDescription) }
        }
    }
    @objc func about() {
        alert("DeskShelf 0.2.0 · 桌面收纳", "把文件夹、应用或文件拖进收纳框会移动本体，双击打开。\n\n• 拖动标题移动，拖边缘缩放\n• 双击标题展开收起，点 ••• 调整外观\n• 右键入口可调整顺序或重新指定位置\n• 移除收纳框不会删除真实收纳文件夹\n• 菜单栏 ▦ 可创建更多收纳框\n\n免费开源 · 无网络请求 · 只在明确拖入时移动本体\n布局导出含本机文件路径，请勿直接公开。")
    }
    func scheduleSave() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in self?.save() }
    }
    func save() {
        do { try store?.save(); failing = false }
        catch { if !failing { failing = true; alert("布局保存失败", "原布局不会被覆盖。\n\(error.localizedDescription)") } }
    }
    func alert(_ title: String, _ text: String) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = text
        alert.addButton(withTitle: "好"); NSApp.activate(ignoringOtherApps: true); alert.runModal()
    }
    @objc func quit() { save(); NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if controllers.values.contains(where: { $0.busy }) { alert("文件正在移动", "请等待收纳完成后退出，避免中断跨磁盘复制。"); return .terminateCancel }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) { saveTimer?.invalidate(); save() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        for c in controllers.values { c.panel.orderFrontRegardless() }
        return true
    }
}

func selfTest() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeskShelf-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let original = root.appendingPathComponent("original.txt"); let bytes = Data("keep this file".utf8); try bytes.write(to: original)
    let folder = root.appendingPathComponent("folder"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let store = try Store(directory: root.appendingPathComponent("data"))
    var shelf = Shelf(); shelf.add([original, original, folder])
    precondition(shelf.items.count == 2, "Duplicate entries must be ignored")
    shelf.opacity = 0.37; shelf.radius = 17; shelf.title = "测试分类框"; shelf.x = -100
    store.library.shelves.append(shelf); try store.save()
    let restored = try Store(directory: store.directory)
    precondition(restored.library.shelves[0].opacity == 0.37 && restored.library.shelves[0].title == shelf.title)
    precondition(restored.library.shelves[0].items[0].resolvedURL().resolvingSymlinksInPath().path == original.resolvingSymlinksInPath().path)
    restored.library.shelves[0].items.removeAll(); try restored.save()
    let originalAfter = try Data(contentsOf: original)
    precondition(originalAfter == bytes, "Removing references must never change originals")
    precondition(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("layout.previous.json").path))
    try Data("invalid layout".utf8).write(to: store.url)
    var rejected = false
    do { _ = try Store(directory: store.directory) } catch { rejected = true }
    let retained = try Data(contentsOf: store.url)
    precondition(rejected && retained == Data("invalid layout".utf8))
    let sourceDir = root.appendingPathComponent("move-source")
    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    let one = sourceDir.appendingPathComponent("one.txt"); try bytes.write(to: one)
    let project = sourceDir.appendingPathComponent("project"); try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    try bytes.write(to: project.appendingPathComponent("nested.txt"))
    let storage = FileStorage(dataDirectory: root.appendingPathComponent("storage-data"), root: root.appendingPathComponent("shelves"))
    var box = Shelf(); let destination = storage.directory(for: box)
    let moved = storage.move([one, project], into: destination, shelfID: box.id)
    precondition(moved.moved.count == 2 && moved.errors.isEmpty)
    precondition(!FileManager.default.fileExists(atPath: one.path) && !FileManager.default.fileExists(atPath: project.path))
    let movedBytes = try Data(contentsOf: destination.appendingPathComponent("project/nested.txt"))
    precondition(movedBytes == bytes, "Folder payload must survive an actual move")
    box.items = storage.items(in: destination, shelfID: box.id, previous: [])
    precondition(box.items.count == 2 && box.items.allSatisfy { $0.stored == true && $0.originalPath != nil })
    let oneItem = box.items.first { $0.resolvedURL().lastPathComponent == "one.txt" }!
    try storage.restore(oneItem)
    let restoredBytes = try Data(contentsOf: one); precondition(restoredBytes == bytes)
    precondition(!FileManager.default.fileExists(atPath: oneItem.resolvedURL().path))
    let collide = sourceDir.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: collide, withIntermediateDirectories: true)
    let conflict = storage.move([collide], into: destination, shelfID: box.id)
    precondition(conflict.moved.isEmpty && !conflict.errors.isEmpty && FileManager.default.fileExists(atPath: collide.path))
    let recursive = storage.move([sourceDir], into: sourceDir.appendingPathComponent("nested"), shelfID: UUID())
    precondition(recursive.moved.isEmpty && !recursive.errors.isEmpty)
    print("PASS: layout persistence, bookmarks, backups, legacy preservation, actual file/folder moves, origin restoration, collision protection, recursive-move rejection")
}
if CommandLine.arguments.contains("--self-test") {
    do { try selfTest() } catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
} else {
    let app = NSApplication.shared; let delegate = AppDelegate()
    app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
}
