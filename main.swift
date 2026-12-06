import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store!
    var files: FileStorage!
    var controllers: [UUID: ShelfController] = [:]
    var status: NSStatusItem!
    var saveTimer: Timer?
    var manager: LibraryController?
    var dailyTimer: Timer?
    var dailyObservers: [NSObjectProtocol] = []
    var accessibilityObserver: NSObjectProtocol?
    private var shelfClickMonitors: [Any] = []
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
        applyAppearance(UserDefaults.standard.string(forKey: "appearance") ?? "system")
        installMainMenu()
        installShelfClickMonitors()
        rebuildMenu()
        if store.library.shelves.isEmpty {
            var shelf = Shelf()
            if let frame = NSScreen.main?.visibleFrame { shelf.x = frame.minX + 50; shelf.y = frame.maxY - shelf.height - 50 }
            create(shelf)
        } else {
            for shelf in store.library.shelves { controllers[shelf.id] = ShelfController(app: self, shelf: shelf) }
        }
    }
    func clearShelfSelections(except shelfID: UUID? = nil) {
        for (id, controller) in controllers where id != shelfID {
            controller.select(nil)
        }
    }

    private func installShelfClickMonitors() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            if let panel = event.window as? ShelfPanel, let content = panel.contentView {
                let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
                if content.hitTest(point) is ItemTile { return event }
            }
            self?.clearShelfSelections()
            return event
        }) {
            shelfClickMonitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            self?.clearShelfSelections()
        }) {
            shelfClickMonitors.append(global)
        }
    }

    func setupDailyRotation() {
        dailyTimer?.invalidate()
        dailyTimer = Timer(fire: DailyShelf.nextMidnight(), interval: 0, repeats: false) { [weak self] _ in self?.rotateDaily() }
        if let timer = dailyTimer { RunLoop.main.add(timer, forMode: .common) }
    }
    func rotateDaily() {
        for controller in controllers.values where controller.model.isDaily && !controller.busy { controller.refreshDaily(); controller.watchDirectory() }
        setupDailyRotation()
    }
    @objc func enableDailyShelf() {
        if let existing = controllers.values.first(where: { $0.model.isDaily }) { existing.panel.makeKeyAndOrderFront(nil); return }
        var shelf = Shelf(); shelf.title = "Codex · " + DailyShelf.day()
        shelf.dailyCodexRoot = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Codex").path
        shelf.dailyScope = "tasks"; shelf.width = 400; shelf.height = 320
        if let frame = NSScreen.main?.visibleFrame { shelf.x = max(frame.minX + 20, frame.maxX - shelf.width - 24); shelf.y = frame.maxY - shelf.height - 30 }
        create(shelf); controllers[shelf.id]?.panel.makeKeyAndOrderFront(nil); setupDailyRotation()
    }
    func installMainMenu() {
        let main = NSMenu()
        func group(_ name: String, _ entries: [(String, Selector, String, AnyObject?)]) {
            let root = NSMenuItem(); root.title = name; let menu = NSMenu(title: name); root.submenu = menu; main.addItem(root)
            for (title, selector, key, target) in entries {
                let item = NSMenuItem(title: title, action: selector, keyEquivalent: key); item.target = target; menu.addItem(item)
            }
        }
        group("DeskShelf", [("关于 DeskShelf", #selector(about), "", self), ("管理收纳框…", #selector(showManager), "0", self), ("收纳框设置…", #selector(activeSettings), ",", self), ("退出 DeskShelf", #selector(quit), "q", self)])
        group("文件", [("新建收纳框", #selector(newShelf), "n", self), ("Codex 每日收纳", #selector(enableDailyShelf), "", self), ("打开所选项目", #selector(activeOpen), "o", self), ("收纳项目…", #selector(activeAdd), "", self)])
        group("编辑", [("撤销", Selector(("undo:")), "z", nil), ("剪切", #selector(NSText.cut(_:)), "x", nil), ("复制", #selector(NSText.copy(_:)), "c", nil), ("粘贴", #selector(NSText.paste(_:)), "v", nil), ("全选", #selector(NSText.selectAll(_:)), "a", nil)])
        group("显示", [("显示或隐藏收纳框", #selector(toggleHidden), "h", self), ("找回收纳框", #selector(resetPositions), "", self), ("跟随系统外观", #selector(systemAppearance), "", self), ("浅色外观", #selector(lightAppearance), "", self), ("深色外观", #selector(darkAppearance), "", self)])
        let windowItem = NSMenuItem(); windowItem.title = "窗口"; let windows = NSMenu(title: "窗口"); windowItem.submenu = windows; main.addItem(windowItem); NSApp.windowsMenu = windows
        NSApp.mainMenu = main
        setupDailyRotation()
        dailyObservers.append(NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in self?.rotateDaily() })
        dailyObservers.append(NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in self?.rotateDaily() })
        dailyObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.rotateDaily() })
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.controllers.values.forEach { $0.render() } }
    }
    func applyAppearance(_ mode: String) {
        NSApp.appearance = mode == "light" ? NSAppearance(named: .aqua) : (mode == "dark" ? NSAppearance(named: .darkAqua) : nil)
        UserDefaults.standard.set(mode, forKey: "appearance")
        controllers.values.forEach { $0.render() }
    }
    @objc func systemAppearance() { applyAppearance("system") }
    @objc func lightAppearance() { applyAppearance("light") }
    @objc func darkAppearance() { applyAppearance("dark") }
    var activeController: ShelfController? { controllers.values.first { $0.panel.isKeyWindow } ?? manager?.controller ?? controllers.values.first }
    @objc func showManager() { if manager == nil { manager = LibraryController(app: self) }; manager?.show() }
    @objc func activeSettings() { activeController?.showAppearance() }
    @objc func activeOpen() { activeController?.selectedTile?.open() }
    @objc func activeAdd() { activeController?.addFiles() }
    func rebuildMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: "DeskShelf · 桌面收纳", action: nil, keyEquivalent: ""); menu.addItem(title); menu.addItem(.separator())
        for (text, action, key) in [("管理收纳框…", #selector(showManager), "0"), ("新建收纳框", #selector(newShelf), "n"), ("Codex 每日收纳", #selector(enableDailyShelf), ""), (hidden ? "显示所有收纳框" : "隐藏所有收纳框", #selector(toggleHidden), "h"), ("把收纳框移回当前屏幕", #selector(resetPositions), ""), ("打开布局数据文件夹", #selector(openData), ""), ("导出布局…", #selector(exportLayout), ""), ("关于与使用说明", #selector(about), ""), ("退出 DeskShelf", #selector(quit), "q")] {
            let item = NSMenuItem(title: text, action: action, keyEquivalent: key); item.target = self; menu.addItem(item)
            if ["新建收纳框", "把收纳框移回当前屏幕", "导出布局…", "关于与使用说明"].contains(text) { menu.addItem(.separator()) }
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
        scheduleSave(); manager?.reload()
    }
    func applyShelfStyle(from sourceID: UUID, to targetIDs: Set<UUID>) {
        let changed = store.library.applyShelfStyle(from: sourceID, to: targetIDs)
        guard !changed.isEmpty else { return }
        for id in changed {
            controllers[id]?.render()
            controllers[id]?.settings?.sync()
        }
        scheduleSave()
    }
    func remove(_ id: UUID) {
        controllers[id]?.close(); controllers.removeValue(forKey: id)
        store.library.shelves.removeAll { $0.id == id }; scheduleSave(); manager?.reload()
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
        alert("DeskShelf \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3") · 桌面收纳", "拖入应用会添加快捷入口，拖入文件或文件夹会移动本体。双击打开。\n\n• 拖动标题移动，拖边缘缩放\n• 双击标题展开收起，点 ••• 调整外观\n• 单击选中，方向键切换，Return 打开\n• 右键可分享、调整顺序或移回原位\n• 移除收纳框不会删除真实收纳文件夹\n• 菜单栏 ▦ 可创建更多收纳框\n\n免费开源 · 无网络请求 · 只在明确拖入时移动本体\n布局导出含本机文件路径，请勿直接公开。")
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
    func applicationWillTerminate(_ notification: Notification) {
        shelfClickMonitors.forEach(NSEvent.removeMonitor)
        saveTimer?.invalidate()
        save()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showManager()
        return true
    }
}

func selfTest() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeskShelf-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let original = root.appendingPathComponent("original.txt"); let bytes = Data("keep this file".utf8); try bytes.write(to: original)
    let folder = root.appendingPathComponent("folder"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let bundle = root.appendingPathComponent("Test App.app", isDirectory: true)
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    let linkedBundle = root.appendingPathComponent("Test App Link.app")
    try FileManager.default.createSymbolicLink(at: linkedBundle, withDestinationURL: bundle)
    let application = ShelfItem.applicationURL(for: linkedBundle)
    precondition(application == bundle.resolvingSymlinksInPath(), "An app link must resolve to the original bundle")
    precondition(ShelfItem.applicationURL(for: original) == nil, "Regular files must still use file storage")
    var launcher = Shelf()
    launcher.add([application!, application!])
    precondition(launcher.items.count == 1 && launcher.items[0].stored != true)
    precondition(FileManager.default.fileExists(atPath: bundle.path), "Adding an app shortcut must retain the original")
    let store = try Store(directory: root.appendingPathComponent("data"))
    var shelf = Shelf(); shelf.add([original, original, folder])
    precondition(shelf.items.count == 2, "Duplicate entries must be ignored")
    shelf.opacity = 0.37; shelf.radius = 17; shelf.title = "测试分类框"; shelf.x = -100
    precondition(shelf.displaysIconNames && shelf.labelColor == nil)
    shelf.showIconNames = false
    let labelColor = ShelfLabelColor(red: 0.25, green: 0.5, blue: 0.75)
    shelf.labelColor = labelColor
    store.library.shelves.append(shelf); try store.save()
    let restored = try Store(directory: store.directory)
    precondition(!restored.library.shelves[0].displaysIconNames && restored.library.shelves[0].labelColor == labelColor)
    precondition(restored.library.shelves[0].opacity == 0.37 && restored.library.shelves[0].title == shelf.title)
    var selected = Shelf()
    selected.title = "要应用的收纳框"
    selected.x = 22; selected.y = 34; selected.width = 250; selected.height = 220
    selected.locked = true
    selected.add([folder])
    let untouched = Shelf()
    var styleTest = Library(shelves: [shelf, selected, untouched])
    precondition(styleTest.applyShelfStyle(from: shelf.id, to: [shelf.id, selected.id]) == [selected.id])
    let styled = styleTest.shelves[1]
    precondition(styled.opacity == shelf.opacity && styled.radius == shelf.radius)
    precondition(styled.labelColor == labelColor && !styled.displaysIconNames)
    precondition(styled.id == selected.id && styled.title == selected.title && styled.frame == selected.frame)
    precondition(styled.locked && styled.items == selected.items)
    precondition(styleTest.shelves[2].opacity == untouched.opacity && styleTest.shelves[2].labelColor == nil)
    precondition(styleTest.applyShelfStyle(from: shelf.id, to: []).isEmpty)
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
    var legacyJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(shelf)) as! [String: Any]
    legacyJSON.removeValue(forKey: "appearanceMode"); legacyJSON.removeValue(forKey: "titleSize")
    let legacy = try JSONDecoder().decode(Shelf.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
    precondition(!legacy.usesSystemAppearance && legacy.headerFontSize == 12, "Existing custom appearance must survive migration")
    var modern = Shelf(); modern.titleSize = 18
    let modernCopy = try JSONDecoder().decode(Shelf.self, from: JSONEncoder().encode(modern))
    precondition(modernCopy.usesSystemAppearance && modernCopy.headerFontSize == 18)
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let late = ISO8601DateFormatter().date(from: "2026-12-03T14:59:59Z")!
    var japanese = Calendar(identifier: .japanese); japanese.timeZone = calendar.timeZone
    precondition(DailyShelf.day(late, calendar: japanese) == "2026-12-03", "Codex folders always use Gregorian years, even with Japanese calendar preferences")
    let midnight = DailyShelf.nextMidnight(after: late, calendar: calendar)
    precondition(DailyShelf.day(late, calendar: calendar) == "2026-12-03")
    precondition(DailyShelf.day(midnight, calendar: calendar) == "2026-12-04")
    precondition(midnight.timeIntervalSince(late) == 1)
    let codex = root.appendingPathComponent("Codex")
    let today = DailyShelf.directory(root: codex)
    let task = today.appendingPathComponent("sample-task")
    let output = task.appendingPathComponent("outputs")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try bytes.write(to: output.appendingPathComponent("document.txt"))
    precondition(DailyShelf.urls(root: codex, allTasks: true).map { $0.lastPathComponent } == ["sample-task"])
    precondition(DailyShelf.urls(root: codex, allTasks: false).map { $0.lastPathComponent } == ["document.txt"])
    let yesterday = codex.appendingPathComponent("2000-01-01")
    try FileManager.default.createDirectory(at: yesterday, withIntermediateDirectories: true)
    try bytes.write(to: yesterday.appendingPathComponent("keep.txt"))
    _ = DailyShelf.urls(root: codex, allTasks: true)
    let oldDayBytes = try Data(contentsOf: yesterday.appendingPathComponent("keep.txt")); precondition(oldDayBytes == bytes)
    print("PASS: daily calendar midnight rollover, task/output scopes, previous-day file retention")
    print("PASS: layout persistence, bookmarks, backups, legacy preservation, actual file/folder moves, origin restoration, collision protection, recursive-move rejection")
}
if CommandLine.arguments.contains("--self-test") {
    do { try selfTest() } catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
} else {
    let app = NSApplication.shared; let delegate = AppDelegate()
    app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
}
