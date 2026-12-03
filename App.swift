import AppKit
import QuartzCore

func motion(_ duration: Double) -> Double { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration }
final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
final class DragHeader: NSView {
    weak var owner: ShelfController?
    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "本体收纳")
    let collapse = NSButton()
    let menuButton = NSButton()
    override init(frame: NSRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 12, weight: .regular); title.lineBreakMode = .byTruncatingTail
        detail.font = .systemFont(ofSize: 10.5, weight: .medium)
        for label in [title, detail] { label.isSelectable = false; addSubview(label) }
        for button in [collapse, menuButton] { button.isBordered = false; button.imagePosition = .imageOnly; addSubview(button) }
        collapse.target = self; collapse.action = #selector(toggle); collapse.setAccessibilityLabel("展开或收起收纳框")
        menuButton.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "收纳框菜单")
        menuButton.target = self; menuButton.action = #selector(showMenu); menuButton.setAccessibilityLabel("收纳框菜单")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let size = owner?.model.headerFontSize ?? 12
        collapse.frame = NSRect(x: 9, y: (bounds.height - 22) / 2, width: 22, height: 22)
        title.frame = NSRect(x: 38, y: (bounds.height - size - 5) / 2, width: max(0, bounds.width - 80), height: size + 5)
        detail.frame = title.frame
        menuButton.frame = NSRect(x: bounds.width - 33, y: (bounds.height - 22) / 2, width: 22, height: 22)
    }
    override func mouseDown(with event: NSEvent) {
        guard let owner = owner else { return }
        if event.clickCount >= 2 { owner.toggleCollapsed(); return }
        if !owner.model.locked { window?.performDrag(with: event) }
    }
    @objc func toggle() { owner?.toggleCollapsed() }
    @objc func showMenu() {
        guard let owner = owner else { return }
        owner.makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: menuButton.bounds.height), in: menuButton)
    }
    override func rightMouseDown(with event: NSEvent) { if let menu = owner?.makeMenu() { NSMenu.popUpContextMenu(menu, with: event, for: self) } }
}
final class PassthroughEffect: NSVisualEffectView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
final class ShelfBackground: NSView {
    weak var owner: ShelfController?
    var dragHighlighted = false
    let effect = PassthroughEffect()
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        effect.material = .hudWindow; effect.blendingMode = .behindWindow; effect.state = .active
        effect.alphaValue = 0.22; effect.wantsLayer = true
        addSubview(effect)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout(); effect.frame = bounds.insetBy(dx: 1, dy: 1)
        effect.layer?.cornerRadius = owner?.model.radius ?? 22; effect.layer?.masksToBounds = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let m = owner?.model else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: m.radius, yRadius: m.radius)
        let top = m.color.blended(withFraction: 0.10, of: .white) ?? m.color
        NSGradient(starting: top, ending: m.color)?.draw(in: path, angle: -90)
        (dragHighlighted ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.25)).setStroke()
        path.lineWidth = dragHighlighted ? 2.5 : 0.8; path.stroke()
        if dragHighlighted { NSColor.controlAccentColor.withAlphaComponent(0.17).setFill(); path.fill() }
        if !m.isCollapsed {
            NSColor.white.withAlphaComponent(0.04).setFill()
            NSRect(x: 18, y: bounds.height - 36, width: max(0, bounds.width - 36), height: 0.5).fill()
            let grip = NSBezierPath(); grip.lineWidth = 1.3
            NSColor.white.withAlphaComponent(0.28).setStroke()
            for i in 0..<3 { let k = Double(i) * 4; grip.move(to: NSPoint(x: bounds.width - 20 + k, y: 8)); grip.line(to: NSPoint(x: bounds.width - 8, y: 20 - k)) }; grip.stroke()
        }
    }
    func urls(_ sender: NSDraggingInfo) -> [URL] { sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let valid = !urls(sender).isEmpty && owner?.busy == false
        dragHighlighted = valid; needsDisplay = true
        return valid ? .move : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.busy == true || urls(sender).isEmpty ? [] : .move }
    override func draggingExited(_ sender: NSDraggingInfo?) { dragHighlighted = false; needsDisplay = true }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !urls(sender).isEmpty && owner?.busy == false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let list = urls(sender); dragHighlighted = false; needsDisplay = true
        guard !list.isEmpty else { return false }
        owner?.add(list); return true
    }
    override func rightMouseDown(with event: NSEvent) { if let menu = owner?.makeMenu() { NSMenu.popUpContextMenu(menu, with: event, for: self) } }
}
final class ItemTile: NSView, NSDraggingSource {
    weak var owner: ShelfController?
    let item: ShelfItem
    let icon = NSImageView()
    let label = NSTextField(labelWithString: "")
    var tracking: NSTrackingArea?
    init(item: ShelfItem, owner: ShelfController) {
        self.item = item; self.owner = owner; super.init(frame: .zero)
        wantsLayer = true; layer?.cornerRadius = 12
        let url = item.resolvedURL()
        icon.image = NSWorkspace.shared.icon(forFile: url.path); icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true; addSubview(icon)
        label.stringValue = FileManager.default.displayName(atPath: url.path)
        label.alignment = .center; label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2; label.usesSingleLineMode = false; addSubview(label)
        toolTip = "\(url.path)\n双击打开本体 · 拖出可移走 · 右键管理"
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(label.stringValue)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let tracking = tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(t); tracking = t
    }
    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = NSColor.clear.cgColor }
    override func layout() {
        super.layout(); guard let m = owner?.model else { return }
        icon.frame = NSRect(x: (bounds.width - m.iconSize) / 2, y: bounds.height - m.iconSize - 6, width: m.iconSize, height: m.iconSize)
        label.frame = NSRect(x: 4, y: 3, width: bounds.width - 8, height: 34)
        label.font = .systemFont(ofSize: m.textSize, weight: .medium)
        label.textColor = m.lightText ? .white : NSColor(white: 0.08, alpha: 1)
        alphaValue = FileManager.default.fileExists(atPath: item.resolvedURL().path) ? 1 : 0.5
    }
    override func mouseDown(with event: NSEvent) { if event.clickCount >= 2 { open() } }
    override func mouseDragged(with event: NSEvent) {
        guard let image = icon.image else { return }
        let drag = NSDraggingItem(pasteboardWriter: item.resolvedURL() as NSURL)
        drag.setDraggingFrame(icon.frame, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { [.move, .copy] }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { owner?.refreshFiles() }
    override func accessibilityPerformPress() -> Bool { open(); return true }
    @objc func open() {
        let url = item.resolvedURL()
        guard FileManager.default.fileExists(atPath: url.path) else { owner?.app.alert("文件已不在收纳框", "刷新后将同步真实文件夹的内容。"); owner?.refreshFiles(); return }
        if motion(0.3) > 0 {
            let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
            bounce.values = [1, 0.85, 1.12, 0.98, 1]; bounce.keyTimes = [0, 0.2, 0.52, 0.8, 1]; bounce.duration = 0.32
            icon.layer?.add(bounce, forKey: "openPulse")
            let glow = CABasicAnimation(keyPath: "opacity"); glow.fromValue = 0.55; glow.toValue = 1; glow.duration = 0.3; layer?.add(glow, forKey: "openGlow")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + motion(0.12)) { NSWorkspace.shared.open(url) }
    }
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        var entries: [(String, Selector)] = [("打开本体", #selector(open)), ("在访达中显示", #selector(reveal)), ("向前排列", #selector(moveEarlier)), ("向后排列", #selector(moveLater))]
        if item.originalPath != nil { entries.append(("移回原来的位置", #selector(restore))) }
        if item.stored == true { entries.append(("移到废纸篓…", #selector(trash))) }
        if item.stored != true { entries.append(("移除旧版入口（保留原文件）", #selector(removeLegacy))) }
        for (name, action) in entries { let entry = NSMenuItem(title: name, action: action, keyEquivalent: ""); entry.target = self; menu.addItem(entry) }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc func reveal() { NSWorkspace.shared.activateFileViewerSelecting([item.resolvedURL()]) }
    @objc func trash() {
        guard let owner = owner else { return }
        let a = NSAlert(); a.messageText = "将“\(label.stringValue)”移到废纸篓？"
        a.informativeText = "这是收纳文件夹里的本体，可以在访达废纸篓中恢复。"
        a.addButton(withTitle: "移到废纸篓"); a.addButton(withTitle: "取消"); NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn {
            do { try FileManager.default.trashItem(at: item.resolvedURL(), resultingItemURL: nil); owner.refreshFiles() }
            catch { owner.app.alert("未能移到废纸篓", error.localizedDescription) }
        }
    }
    @objc func removeLegacy() { owner?.edit { $0.items.removeAll { $0.id == self.item.id } } }
    @objc func restore() {
        guard let owner = owner else { return }
        do { try owner.app.files.restore(item); owner.refreshFiles(); owner.toast("已移回原位置") }
        catch { owner.app.alert("未能移回原位置", error.localizedDescription) }
    }
    @objc func moveEarlier() { reorder(-1) }
    @objc func moveLater() { reorder(1) }
    func reorder(_ offset: Int) {
        owner?.edit { m in
            guard let i = m.items.firstIndex(where: { $0.id == self.item.id }) else { return }
            let j = min(max(0, i + offset), m.items.count - 1); if i != j { m.items.swapAt(i, j) }
        }
    }
}
final class GridView: NSView { override var isFlipped: Bool { true } }
final class ShelfController: NSObject, NSWindowDelegate {
    unowned let app: AppDelegate
    let id: UUID
    let panel: ShelfPanel
    let background = ShelfBackground(frame: .zero)
    let header = DragHeader(frame: .zero)
    let scroll = NSScrollView()
    let grid = GridView(frame: .zero)
    let empty = NSTextField(wrappingLabelWithString: "拖进来，真正收好\n\n文件夹、应用、文件都可以\n拖入后移动本体，双击打开")
    var settings: AppearanceController?
    var rendering = false
    var busy = false
    var watcher: DispatchSourceFileSystemObject?
    var model: Shelf { app.store.library.shelves[app.store.index(id)!] }
    init(app: AppDelegate, shelf: Shelf) {
        self.app = app; self.id = shelf.id
        panel = ShelfPanel(contentRect: shelf.frame, styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.minSize = NSSize(width: 210, height: 36); panel.delegate = self; panel.contentView = background
        background.owner = self; header.owner = self; background.addSubview(header)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.documentView = grid; background.addSubview(scroll)
        empty.alignment = .center; empty.font = .systemFont(ofSize: 13); grid.addSubview(empty)
        rendering = true; panel.setFrame(safeFrame(shelf.frame), display: false); rendering = false
        refreshFiles(); render(); watchDirectory(); appear()
    }
    deinit { watcher?.cancel() }
    func safeFrame(_ f: NSRect) -> NSRect {
        let frames = NSScreen.screens.map { $0.visibleFrame }
        if frames.contains(where: { $0.intersects(f) }) { return f }
        let s = frames.first ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        return NSRect(x: s.minX + 60, y: s.maxY - min(f.height, s.height) - 60, width: min(f.width, s.width), height: min(f.height, s.height))
    }
    func appear() {
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in context.duration = motion(0.28); panel.animator().alphaValue = 1 }
    }
    func render() {
        rendering = true; let m = model
        panel.level = m.floating ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.styleMask = m.locked || m.isCollapsed ? [.borderless, .nonactivatingPanel] : [.borderless, .resizable, .nonactivatingPanel]
        panel.title = m.title; header.title.stringValue = m.title
        header.detail.stringValue = busy ? "正在收纳…" : ""
        header.detail.isHidden = !busy; header.title.isHidden = busy
        header.title.font = .systemFont(ofSize: m.headerFontSize, weight: .regular)
        header.collapse.image = NSImage(systemSymbolName: m.isCollapsed ? "chevron.right" : "chevron.down", accessibilityDescription: "展开或收起")
        let ink: NSColor = m.lightText ? .white : NSColor(white: 0.08, alpha: 1)
        header.title.textColor = ink.withAlphaComponent(0.70); header.detail.textColor = ink.withAlphaComponent(0.6)
        header.menuButton.contentTintColor = ink.withAlphaComponent(0.45); header.collapse.contentTintColor = ink.withAlphaComponent(0.45)
        header.frame = NSRect(x: 0, y: background.bounds.height - 36, width: background.bounds.width, height: 36); header.needsLayout = true
        scroll.isHidden = m.isCollapsed
        scroll.frame = NSRect(x: 12, y: 12, width: max(0, background.bounds.width - 24), height: max(0, background.bounds.height - 48))
        for tile in grid.subviews where tile !== empty { tile.removeFromSuperview() }
        let width = max(1, scroll.contentSize.width), cellWidth = max(78, m.iconSize + 30)
        let columns = max(1, Int((width + m.spacing) / (cellWidth + m.spacing)))
        let itemWidth = (width - Double(columns - 1) * m.spacing) / Double(columns), itemHeight = m.iconSize + 47
        let rows = max(1, Int(ceil(Double(m.items.count) / Double(columns))))
        grid.frame = NSRect(x: 0, y: 0, width: width, height: max(scroll.contentSize.height, Double(rows) * (itemHeight + m.spacing)))
        empty.isHidden = !m.items.isEmpty; empty.textColor = ink.withAlphaComponent(0.64)
        empty.frame = NSRect(x: 10, y: max(12, grid.bounds.height / 2 - 56), width: max(0, width - 20), height: 112)
        for (i, item) in m.items.enumerated() {
            let tile = ItemTile(item: item, owner: self)
            tile.frame = NSRect(x: Double(i % columns) * (itemWidth + m.spacing), y: Double(i / columns) * (itemHeight + m.spacing), width: itemWidth, height: itemHeight)
            grid.addSubview(tile); tile.needsLayout = true
        }
        background.needsLayout = true; background.needsDisplay = true; rendering = false
    }
    func edit(_ change: (inout Shelf) -> Void) {
        guard let i = app.store.index(id) else { return }
        change(&app.store.library.shelves[i]); render(); app.scheduleSave()
    }
    func add(_ urls: [URL]) {
        guard !busy else { return }
        if urls.contains(where: { $0.pathExtension.lowercased() == "app" }) {
            let a = NSAlert(); a.messageText = "移动应用本体到收纳框？"
            a.informativeText = "应用会离开原位置；正在运行的应用无法移动，部分应用的自动更新可能依赖原安装位置。文件不会变成快捷方式。"
            a.addButton(withTitle: "移动本体"); a.addButton(withTitle: "取消"); NSApp.activate(ignoringOtherApps: true)
            if a.runModal() != .alertFirstButtonReturn { return }
        }
        let destination = app.files.directory(for: model)
        do { try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true) }
        catch { app.alert("无法创建收纳文件夹", error.localizedDescription); return }
        edit { $0.storagePath = destination.path; $0.storageBookmark = try? destination.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) }
        busy = true; render()
        let storage = app.files!, shelfID = id
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = storage.move(urls, into: destination, shelfID: shelfID)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy = false; self.refreshFiles(); self.watchDirectory()
                if !result.moved.isEmpty { self.toast("已收纳 \(result.moved.count) 项本体") }
                if !result.errors.isEmpty { self.app.alert("部分项目未移动", result.errors.joined(separator: "\n")) }
            }
        }
    }
    func refreshFiles() {
        guard let i = app.store.index(id), model.storagePath != nil else { return }
        let dir = app.files.directory(for: model)
        app.store.library.shelves[i].items = app.files.items(in: dir, shelfID: id, previous: model.items)
        app.store.library.shelves[i].storagePath = dir.path; render(); app.scheduleSave()
    }
    func watchDirectory() {
        watcher?.cancel(); watcher = nil
        guard model.storagePath != nil else { return }
        let fd = Darwin.open(app.files.directory(for: model).path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in self?.refreshFiles() }; source.setCancelHandler { Darwin.close(fd) }
        watcher = source; source.resume()
    }
    @objc func addFiles() {
        let picker = NSOpenPanel(); picker.canChooseFiles = true; picker.canChooseDirectories = true; picker.allowsMultipleSelection = true
        picker.prompt = "移动本体到收纳框"; NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK { add(picker.urls) }
    }
    @objc func openFolder() {
        let url = app.files.directory(for: model)
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        catch { app.alert("无法打开收纳文件夹", error.localizedDescription); return }
        if model.storagePath == nil { edit { $0.storagePath = url.path }; watchDirectory() }
        NSWorkspace.shared.open(url)
    }
    @objc func collectLegacy() {
        let urls = model.items.filter { $0.stored != true }.map { $0.resolvedURL() }
        guard !urls.isEmpty else { return }
        let a = NSAlert(); a.messageText = "将 \(urls.count) 个旧入口收纳为本体？"; a.informativeText = "以下项目将离开原位置，移入收纳文件夹：\n" + urls.map { $0.lastPathComponent }.joined(separator: "\n")
        a.addButton(withTitle: "移动本体"); a.addButton(withTitle: "取消"); NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { add(urls) }
    }
    func windowDidResize(_ notification: Notification) { if !rendering { recordFrame(); render() } }
    func windowDidMove(_ notification: Notification) { if !rendering { recordFrame() } }
    func recordFrame() {
        guard let i = app.store.index(id) else { return }
        let f = panel.frame
        app.store.library.shelves[i].x = f.minX; app.store.library.shelves[i].y = f.minY
        app.store.library.shelves[i].width = f.width; app.store.library.shelves[i].height = f.height; app.scheduleSave()
    }
    @objc func toggleCollapsed() {
        let m = model, old = panel.frame, collapse = !m.isCollapsed
        let h = collapse ? 36 : max(160, m.expandedHeight ?? 300)
        edit { $0.collapsed = collapse; if collapse { $0.expandedHeight = old.height } }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = motion(0.26); context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(NSRect(x: old.minX, y: old.maxY - h, width: old.width, height: h), display: true)
        }, completionHandler: { [weak self] in self?.recordFrame(); self?.render() })
    }
    func toast(_ text: String) {
        let label = NSTextField(labelWithString: text); label.alignment = .center; label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .white; label.wantsLayer = true; label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor; label.layer?.cornerRadius = 10
        label.frame = NSRect(x: 25, y: 20, width: max(150, background.bounds.width - 50), height: 28); label.alphaValue = 0
        background.addSubview(label)
        NSAnimationContext.runAnimationGroup { c in c.duration = motion(0.18); label.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { NSAnimationContext.runAnimationGroup({ c in c.duration = motion(0.3); label.animator().alphaValue = 0 }, completionHandler: { label.removeFromSuperview() }) }
    }
    @objc func showAppearance() { if settings == nil { settings = AppearanceController(owner: self) }; settings?.show() }
    @objc func toggleLock() { edit { $0.locked.toggle() } }
    @objc func duplicate() {
        var copy = model; copy.id = UUID(); copy.title += " 副本"; copy.x += 30; copy.y -= 30
        // The new frame displays the same real folder; no files are copied.
        app.create(copy)
    }
    @objc func removeShelf() {
        guard !busy else { toast("文件正在移动，请稍候"); return }
        let a = NSAlert(); a.messageText = "移除“\(model.title)”桌面收纳框？"
        a.informativeText = "真实收纳文件夹及其中全部文件会保留。可在访达中继续使用，或重新拖入新的收纳框。"
        a.addButton(withTitle: "只移除框"); a.addButton(withTitle: "取消"); NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { app.remove(id) }
    }
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        var entries: [(String, Selector)] = [("收纳文件／文件夹／应用本体…", #selector(addFiles)), ("在访达中打开真实文件夹", #selector(openFolder)), (model.isCollapsed ? "展开收纳框" : "收起为胶囊", #selector(toggleCollapsed)), ("外观与布局…", #selector(showAppearance)), (model.locked ? "解锁位置与尺寸" : "锁定位置与尺寸", #selector(toggleLock)), ("复制视图（共用真实文件夹）", #selector(duplicate))]
        if model.items.contains(where: { $0.stored != true }) { entries.append(("将旧版入口收纳为本体…", #selector(collectLegacy))) }
        entries.append(("移除桌面框（保留全部文件）…", #selector(removeShelf)))
        for (title, action) in entries { let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item) }
        return menu
    }
    func close() { watcher?.cancel(); settings?.panel.close(); panel.close() }
}
