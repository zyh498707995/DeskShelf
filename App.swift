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
    let lockButton = NSButton()
    let menuButton = NSButton()
    override init(frame: NSRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 12, weight: .regular); title.lineBreakMode = .byTruncatingTail
        detail.font = .systemFont(ofSize: 10.5, weight: .medium)
        for label in [title, detail] { label.isSelectable = false; addSubview(label) }
        for button in [collapse, lockButton, menuButton] { button.isBordered = false; button.imagePosition = .imageOnly; addSubview(button) }
        collapse.target = self; collapse.action = #selector(toggle); collapse.setAccessibilityLabel("展开或收起收纳框")
        lockButton.target = self
        lockButton.action = #selector(toggleLock)
        menuButton.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "收纳框菜单")
        collapse.toolTip = "展开或收起"; menuButton.toolTip = "收纳框操作"
        menuButton.target = self; menuButton.action = #selector(showMenu); menuButton.setAccessibilityLabel("收纳框菜单")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let size = owner?.model.headerFontSize ?? 12
        collapse.frame = NSRect(x: 9, y: (bounds.height - 28) / 2, width: 28, height: 28)
        title.frame = NSRect(x: 38, y: (bounds.height - size - 5) / 2, width: max(0, bounds.width - 106), height: size + 5)
        detail.frame = title.frame
        lockButton.frame = NSRect(x: bounds.width - 64, y: (bounds.height - 28) / 2, width: 28, height: 28)
        menuButton.frame = NSRect(x: bounds.width - 36, y: (bounds.height - 28) / 2, width: 28, height: 28)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let owner = owner else { return }
        if event.clickCount >= 2 { owner.toggleCollapsed(); return }
        if !owner.model.locked { window?.performDrag(with: event) }
    }
    @objc func toggle() { owner?.toggleCollapsed() }
    @objc func toggleLock() { owner?.toggleLock() }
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
        wantsLayer = true; layer?.masksToBounds = true
        registerForDraggedTypes([.fileURL])
        effect.material = .popover; effect.blendingMode = .behindWindow; effect.state = .active
        effect.alphaValue = 0.22; effect.wantsLayer = true
        addSubview(effect)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout(); updateShape()
    }
    func updateShape() {
        let radius = min(CGFloat(owner?.model.radius ?? 12), min(bounds.width, bounds.height) / 2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.cornerRadius = radius; layer?.masksToBounds = true
        effect.frame = bounds
        effect.layer?.cornerRadius = radius; effect.layer?.masksToBounds = true
        // Backdrop material is rendered by the window server; use its native mask
        // as well as clipping the view layer so it cannot keep the old silhouette.
        let size = bounds.size
        if size.width > 0 && size.height > 0 {
            effect.maskImage = NSImage(size: size, flipped: false) { rect in
                NSColor.black.setFill()
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                return true
            }
        }
        CATransaction.commit()
        needsDisplay = true
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        DispatchQueue.main.async { [weak self] in self?.owner?.render() }
    }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self); owner?.select(nil) }
    override func keyDown(with event: NSEvent) {
        guard let owner = owner else { return }
        let command = event.modifierFlags.contains(.command)
        if command, event.charactersIgnoringModifiers == "r" { owner.selectedTile?.reveal(); return }
        if command, event.charactersIgnoringModifiers == "o" { owner.selectedTile?.open(); return }
        if command, event.keyCode == 51 { if owner.selectedTile?.item.stored == true { owner.selectedTile?.trash() }; return }
        switch event.keyCode {
        case 123: owner.moveSelection(-1)
        case 124: owner.moveSelection(1)
        case 125: owner.moveSelection(owner.columnCount)
        case 126: owner.moveSelection(-owner.columnCount)
        case 36, 76: owner.selectedTile?.open()
        case 53: owner.select(nil)
        default: super.keyDown(with: event)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let m = owner?.model else { return }
        NSGraphicsContext.current?.cgContext.clear(bounds)
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: m.radius, yRadius: m.radius)
        let opaque = Design.reduceTransparency || Design.highContrast
        let fill = m.usesSystemAppearance ? NSColor.windowBackgroundColor.withAlphaComponent(opaque ? 1 : m.opacity) : m.color.withAlphaComponent(opaque ? 1 : m.opacity)
        fill.setFill(); path.fill()
        effect.isHidden = opaque || !m.usesSystemAppearance
        effect.alphaValue = min(0.85, m.opacity)
        (dragHighlighted ? NSColor.controlAccentColor : NSColor.separatorColor.withAlphaComponent(Design.highContrast ? 1 : 0.35)).setStroke()
        path.lineWidth = dragHighlighted ? 2 : 1; path.stroke()
        if dragHighlighted { NSColor.controlAccentColor.withAlphaComponent(0.08).setFill(); path.fill() }
    }
    func urls(_ sender: NSDraggingInfo) -> [URL] { sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dropOperation(sender)
        dragHighlighted = !operation.isEmpty; needsDisplay = true
        return operation
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dropOperation(sender) }
    private func dropOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        let list = urls(sender)
        guard !list.isEmpty && owner?.busy == false else { return [] }
        guard list.allSatisfy({ ShelfItem.applicationURL(for: $0) != nil }) else { return .move }
        return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .link
    }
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
    var sharingPicker: NSSharingServicePicker?
    var hovered = false
    var selected: Bool { owner?.selectedID == item.id }
    init(item: ShelfItem, owner: ShelfController) {
        self.item = item; self.owner = owner; super.init(frame: .zero)
        wantsLayer = true; layer?.cornerRadius = 6
        let url = item.resolvedURL()
        icon.image = NSWorkspace.shared.icon(forFile: url.path); icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true; addSubview(icon)
        label.stringValue = FileManager.default.displayName(atPath: url.path)
        label.alignment = .center; label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2; label.usesSingleLineMode = false; addSubview(label)
        toolTip = "\(url.path)\n双击打开本体 · 拖出可移走 · 右键管理"
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(label.stringValue)
        updateSelectionAppearance()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let tracking = tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(t); tracking = t
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        guard selected || hovered else { return }
        if selected {
            NSColor.white.withAlphaComponent(Design.highContrast ? 0.28 : 0.16).setFill()
        } else {
            NSColor.labelColor.withAlphaComponent(0.05).setFill()
        }
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
    func updateSelectionAppearance() {
        needsDisplay = true
        setAccessibilityValue(selected ? "已选中" : "")
    }
    override func accessibilityPerformShowMenu() -> Bool { showContextMenu(); return true }
    override func layout() {
        super.layout(); guard let m = owner?.model else { return }
        icon.frame = NSRect(x: (bounds.width - m.iconSize) / 2, y: bounds.height - m.iconSize - 6, width: m.iconSize, height: m.iconSize)
        label.frame = NSRect(x: 4, y: 3, width: bounds.width - 8, height: m.iconCaptionHeight)
        label.font = .systemFont(ofSize: m.textSize, weight: .regular)
        label.isHidden = !m.displaysIconNames
        label.textColor = m.labelColor?.color ?? m.ink
        alphaValue = FileManager.default.fileExists(atPath: item.resolvedURL().path) ? 1 : 0.5
    }
    override func mouseDown(with event: NSEvent) {
        guard let owner else { return }
        owner.panel.makeKey()
        owner.panel.makeFirstResponder(owner.background)
        owner.select(item.id)
        if event.clickCount == 2 { open() }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let image = icon.image else { return }
        let drag = NSDraggingItem(pasteboardWriter: item.resolvedURL() as NSURL)
        drag.setDraggingFrame(icon.frame, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        if item.stored != true && ShelfItem.applicationURL(for: item.resolvedURL()) != nil { return .link }
        return [.move, .copy]
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { owner?.refreshFiles() }
    override func accessibilityPerformPress() -> Bool { open(); return true }
    @objc func open() {
        let url = item.resolvedURL()
        guard FileManager.default.fileExists(atPath: url.path) else { owner?.app.alert("文件已不在收纳框", "刷新后将同步真实文件夹的内容。"); owner?.refreshFiles(); return }
        if motion(0.3) > 0 {
            let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
            bounce.values = [1, 0.96, 1]; bounce.keyTimes = [0, 0.4, 1]; bounce.duration = 0.18
            icon.layer?.add(bounce, forKey: "openPulse")
            let glow = CABasicAnimation(keyPath: "opacity"); glow.fromValue = 0.55; glow.toValue = 1; glow.duration = 0.3; layer?.add(glow, forKey: "openGlow")
        }
        NSWorkspace.shared.open(url)
    }
    override func rightMouseDown(with event: NSEvent) { owner?.select(item.id); showContextMenu(event) }
    func showContextMenu(_ event: NSEvent? = nil) {
        let menu = NSMenu()
        var entries: [(String, Selector)] = [("打开本体", #selector(open)), ("在访达中显示", #selector(reveal)), ("共享…", #selector(share)), ("向前排列", #selector(moveEarlier)), ("向后排列", #selector(moveLater))]
        if item.originalPath != nil { entries.append(("移回原来的位置", #selector(restore))) }
        if item.stored == true { entries.append(("移到废纸篓…", #selector(trash))) }
        if item.stored != true { entries.append(("移除快捷入口（保留原项目）", #selector(removeLegacy))) }
        for (name, action) in entries {
            if ["向前排列", "移回原来的位置", "移到废纸篓…"].contains(name) { menu.addItem(.separator()) }
            let entry = NSMenuItem(title: name, action: action, keyEquivalent: ""); entry.target = self; menu.addItem(entry)
        }
        if let event = event { NSMenu.popUpContextMenu(menu, with: event, for: self) }
        else { menu.popUp(positioning: nil, at: NSPoint(x: bounds.midX, y: bounds.midY), in: self) }
    }
    @objc func share() { sharingPicker = NSSharingServicePicker(items: [item.resolvedURL()]); sharingPicker?.show(relativeTo: icon.frame, of: self, preferredEdge: .maxY) }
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
    let empty = NSTextField(wrappingLabelWithString: "拖入应用以创建快捷入口\n拖入文件或文件夹以收纳本体")
    let emptyAdd = NSButton(title: "收纳项目…", target: nil, action: nil)
    let progress = NSProgressIndicator()
    var selectedID: UUID?
    var columnCount = 1
    var selectedTile: ItemTile? { grid.subviews.compactMap { $0 as? ItemTile }.first { $0.item.id == selectedID } }
    func select(_ itemID: UUID?) {
        if itemID != nil { app.clearShelfSelections(except: id) }
        guard selectedID != itemID else { return }
        let previous = selectedTile
        selectedID = itemID
        previous?.updateSelectionAppearance()
        selectedTile?.updateSelectionAppearance()
    }
    func moveSelection(_ offset: Int) {
        guard !model.items.isEmpty else { return }
        let current = model.items.firstIndex { $0.id == selectedID }
        let index = current.map { min(max(0, $0 + offset), model.items.count - 1) } ?? 0
        select(model.items[index].id)
        if let tile = selectedTile { grid.scrollToVisible(tile.frame) }
    }
    var settings: AppearanceController?
    var rendering = false
    var busy = false
    var watcher: DispatchSourceFileSystemObject?
    var dailyWatchers: [DispatchSourceFileSystemObject] = []
    var dailyRefresh: DispatchWorkItem?
    var watchGeneration = UUID()
    var model: Shelf { app.store.library.shelves[app.store.index(id)!] }
    init(app: AppDelegate, shelf: Shelf) {
        self.app = app; self.id = shelf.id
        panel = ShelfPanel(contentRect: shelf.frame, styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = false; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.minSize = NSSize(width: 210, height: 36); panel.delegate = self; panel.contentView = background
        background.owner = self; header.owner = self; background.addSubview(header)
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = grid; background.addSubview(scroll)
        empty.alignment = .center; empty.font = .systemFont(ofSize: 12); grid.addSubview(empty)
        emptyAdd.target = self; emptyAdd.action = #selector(addFiles); emptyAdd.bezelStyle = .rounded; grid.addSubview(emptyAdd)
        progress.style = .spinning; progress.controlSize = .small; progress.isDisplayedWhenStopped = false; header.addSubview(progress)
        rendering = true; panel.setFrame(safeFrame(shelf.frame), display: false); rendering = false
        refreshFiles(); render(); watchDirectory(); appear()
    }
    deinit { watcher?.cancel(); dailyWatchers.forEach { $0.cancel() }; dailyRefresh?.cancel() }
    func safeFrame(_ f: NSRect) -> NSRect {
        let frames = NSScreen.screens.map { $0.visibleFrame }
        if frames.contains(where: { $0.intersects(f) }) { return f }
        let s = frames.first ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        return NSRect(x: s.minX + 60, y: s.maxY - min(f.height, s.height) - 60, width: min(f.width, s.width), height: min(f.height, s.height))
    }
    func appear() {
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in context.duration = motion(0.18); panel.animator().alphaValue = 1 }
    }
    func render() {
        rendering = true; let m = model
        panel.level = m.floating ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        let mask: NSWindow.StyleMask = m.locked || m.isCollapsed ? [.borderless, .nonactivatingPanel] : [.borderless, .resizable, .nonactivatingPanel]
        if panel.styleMask != mask { panel.styleMask = mask }
        panel.title = m.title; header.title.stringValue = m.title
        if m.isDaily { header.title.toolTip = "每天 0:00 切换当天任务；往日文件保留。" }
        header.detail.stringValue = busy ? "正在收纳…" : ""
        header.detail.isHidden = !busy; header.title.isHidden = busy
        header.title.font = .systemFont(ofSize: m.headerFontSize, weight: .regular)
        header.collapse.image = NSImage(systemSymbolName: m.isCollapsed ? "chevron.right" : "chevron.down", accessibilityDescription: "展开或收起")
        header.title.textColor = m.secondaryInk; header.detail.textColor = m.secondaryInk
        header.menuButton.contentTintColor = m.secondaryInk; header.collapse.contentTintColor = m.secondaryInk
        let lockAction = m.locked ? "解锁位置与尺寸" : "锁定位置与尺寸"
        let lockState = m.locked ? "已锁定" : "未锁定"
        header.lockButton.image = NSImage(systemSymbolName: m.locked ? "lock.fill" : "lock.open", accessibilityDescription: lockState)
        header.lockButton.contentTintColor = m.secondaryInk
        header.lockButton.toolTip = lockAction
        header.lockButton.setAccessibilityLabel(lockAction)
        header.lockButton.setAccessibilityValueDescription(lockState)
        header.frame = NSRect(x: 0, y: background.bounds.height - 36, width: background.bounds.width, height: 36); header.needsLayout = true
        header.menuButton.isEnabled = !busy
        progress.frame = NSRect(x: background.bounds.width - 34, y: 10, width: 16, height: 16)
        if busy { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
        header.menuButton.isHidden = busy
        scroll.isHidden = m.isCollapsed
        scroll.frame = NSRect(x: 12, y: 12, width: max(0, background.bounds.width - 24), height: max(0, background.bounds.height - 48))
        for tile in grid.subviews where tile !== empty && tile !== emptyAdd { tile.removeFromSuperview() }
        let width = max(1, scroll.contentSize.width), cellWidth = max(78, m.iconSize + 30)
        let columns = max(1, Int((width + m.spacing) / (cellWidth + m.spacing))); columnCount = columns
        let itemWidth = (width - Double(columns - 1) * m.spacing) / Double(columns), itemHeight = m.iconSize + (m.displaysIconNames ? m.iconCaptionHeight + 13 : 12)
        let rows = (m.items.count + columns - 1) / columns
        let rowsHeight = Double(rows) * itemHeight + Double(max(0, rows - 1)) * m.spacing
        let viewportHeight = scroll.contentSize.height
        let needsScroll = rowsHeight > viewportHeight
        if scroll.hasVerticalScroller != needsScroll { scroll.hasVerticalScroller = needsScroll }
        grid.frame = NSRect(x: 0, y: 0, width: width, height: max(viewportHeight, rowsHeight))
        empty.stringValue = m.isDaily ? "今天还没有 Codex 任务\n新任务会自动出现在这里" : "拖入应用以创建快捷入口\n拖入文件或文件夹以收纳本体"
        empty.isHidden = !m.items.isEmpty; emptyAdd.isHidden = !m.items.isEmpty; emptyAdd.isEnabled = !busy; empty.textColor = m.secondaryInk
        empty.frame = NSRect(x: 10, y: max(12, grid.bounds.height / 2 - 56), width: max(0, width - 20), height: 56)
        emptyAdd.frame = NSRect(x: max(0, (width - 120) / 2), y: max(72, grid.bounds.height / 2 + 12), width: 120, height: 28)
        for (i, item) in m.items.enumerated() {
            let tile = ItemTile(item: item, owner: self)
            tile.frame = NSRect(x: Double(i % columns) * (itemWidth + m.spacing), y: Double(i / columns) * (itemHeight + m.spacing), width: itemWidth, height: itemHeight)
            grid.addSubview(tile); tile.needsLayout = true
        }
        background.updateShape(); background.needsLayout = true; background.needsDisplay = true; panel.invalidateShadow(); rendering = false
    }
    func edit(_ change: (inout Shelf) -> Void) {
        guard let i = app.store.index(id) else { return }
        change(&app.store.library.shelves[i]); render(); app.scheduleSave()
    }
    func add(_ urls: [URL]) {
        guard !busy else { return }
        var applications: [URL] = []
        var files: [URL] = []
        for url in urls where url.isFileURL {
            if let application = ShelfItem.applicationURL(for: url) {
                applications.append(application)
            } else {
                files.append(url)
            }
        }
        if !applications.isEmpty {
            edit { $0.add(applications) }
            app.manager?.reload()
        }
        guard !files.isEmpty else { return }
        let destination = model.isDaily ? app.files.directory(for: model).appendingPathComponent("每日收纳", isDirectory: true) : app.files.directory(for: model)
        do { try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true) }
        catch { app.alert("无法创建收纳文件夹", error.localizedDescription); return }
        edit { $0.storagePath = destination.path; $0.storageBookmark = try? destination.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) }
        busy = true; render()
        let storage = app.files!, shelfID = id, filesToMove = files
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = storage.move(filesToMove, into: destination, shelfID: shelfID)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy = false; self.refreshFiles(); self.watchDirectory()
                self.app.manager?.reload()
                if !result.moved.isEmpty { self.toast("已收纳 \(result.moved.count) 项本体") }
                if !result.errors.isEmpty { self.app.alert("部分项目未移动", result.errors.joined(separator: "\n")) }
            }
        }
    }
    func refreshFiles() {
        if model.isDaily { refreshDaily(); return }
        guard let i = app.store.index(id), model.storagePath != nil else { return }
        let dir = app.files.directory(for: model)
        app.store.library.shelves[i].items = app.files.items(in: dir, shelfID: id, previous: model.items)
        app.store.library.shelves[i].storagePath = dir.path; render(); app.scheduleSave()
    }
    func refreshDaily() {
        guard let root = model.dailyCodexRoot, let i = app.store.index(id) else { return }
        let date = DailyShelf.day()
        let previous = model.dailyDate == date ? model.items : []
        let urls = DailyShelf.urls(root: URL(fileURLWithPath: root), allTasks: model.dailyScope == "tasks")
        let old = Dictionary(previous.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let refreshed = urls.map { url in
            var item = old[url.path] ?? ShelfItem(url: url)
            item.path = url.path; item.stored = true; item.fileIdentity = FileStorage.identity(url)
            return item
        }
        let applications = model.items.filter { $0.stored != true && ShelfItem.applicationURL(for: $0.resolvedURL()) != nil }
        app.store.library.shelves[i].items = refreshed + applications
        app.store.library.shelves[i].dailyDate = date
        app.store.library.shelves[i].title = "Codex · " + date
        if let selectedID = selectedID, !model.items.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
        render(); settings?.sync(); app.scheduleSave(); app.manager?.reload()
    }
    func watchDirectory() {
        watcher?.cancel(); watcher = nil
        dailyWatchers.forEach { $0.cancel() }; dailyWatchers.removeAll()
        let generation = UUID(); watchGeneration = generation
        let dailyRoot = model.dailyCodexRoot
        guard dailyRoot != nil || model.storagePath != nil else { return }
        let directory = dailyRoot == nil ? app.files.directory(for: model) : nil
        // File Provider volumes may block open(O_EVTONLY). Never open watchers
        // on the UI thread; discard a late result if the shelf has changed/closed.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let urls = dailyRoot.map { DailyShelf.watchDirectories(root: URL(fileURLWithPath: $0)) } ?? directory.map { [$0] } ?? []
            let descriptors = Set(urls).compactMap { url -> Int32? in
                let fd = Darwin.open(url.path, O_EVTONLY | O_NONBLOCK)
                return fd >= 0 ? fd : nil
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.watchGeneration == generation else { descriptors.forEach { Darwin.close($0) }; return }
                for fd in descriptors {
                    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
                    source.setEventHandler { [weak self] in
                        guard let self = self else { return }
                        if dailyRoot != nil {
                            self.dailyRefresh?.cancel()
                            let work = DispatchWorkItem { [weak self] in self?.refreshDaily(); self?.watchDirectory() }
                            self.dailyRefresh = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
                        } else { self.refreshFiles() }
                    }
                    source.setCancelHandler { Darwin.close(fd) }
                    if dailyRoot != nil { self.dailyWatchers.append(source) } else { self.watcher = source }
                    source.resume()
                }
            }
        }
    }
    @objc func addFiles() {
        guard !busy else { return }
        let picker = NSOpenPanel(); picker.canChooseFiles = true; picker.canChooseDirectories = true; picker.allowsMultipleSelection = true
        picker.prompt = "加入收纳框"; NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK { add(picker.urls) }
    }
    @objc func openFolder() {
        let url = app.files.directory(for: model)
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        catch { app.alert("无法打开收纳文件夹", error.localizedDescription); return }
        if model.storagePath == nil { edit { $0.storagePath = url.path }; watchDirectory() }
        NSWorkspace.shared.open(url)
    }
    @objc func openDailyArchive() { if let root = model.dailyCodexRoot { NSWorkspace.shared.open(URL(fileURLWithPath: root)) } }
    private var movableShortcutURLs: [URL] {
        model.items.filter { $0.stored != true }.map { $0.resolvedURL() }.filter {
            ShelfItem.applicationURL(for: $0) == nil
        }
    }
    @objc func collectLegacy() {
        let urls = movableShortcutURLs
        guard !urls.isEmpty else { return }
        let a = NSAlert(); a.messageText = "将 \(urls.count) 个旧入口收纳为本体？"; a.informativeText = "以下项目将离开原位置，移入收纳文件夹：\n" + urls.map { $0.lastPathComponent }.joined(separator: "\n")
        a.addButton(withTitle: "移动本体"); a.addButton(withTitle: "取消"); NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { add(urls) }
    }
    func windowDidResize(_ notification: Notification) { if !rendering { recordFrame(); render() } }
    func windowDidMove(_ notification: Notification) { if !rendering { recordFrame() } }
    func windowDidResignKey(_ notification: Notification) { select(nil) }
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
            context.duration = motion(0.20); context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(NSRect(x: old.minX, y: old.maxY - h, width: old.width, height: h), display: true)
        }, completionHandler: { [weak self] in self?.recordFrame(); self?.render() })
    }
    func toast(_ text: String) {
        let label = NSTextField(labelWithString: text); label.alignment = .center; label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .labelColor; label.wantsLayer = true; label.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor; label.layer?.cornerRadius = 6
        label.frame = NSRect(x: 25, y: 20, width: max(150, background.bounds.width - 50), height: 28); label.alphaValue = 0
        background.addSubview(label)
        NSAnimationContext.runAnimationGroup { c in c.duration = motion(0.18); label.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { NSAnimationContext.runAnimationGroup({ c in c.duration = motion(0.3); label.animator().alphaValue = 0 }, completionHandler: { label.removeFromSuperview() }) }
    }
    @objc func showAppearance() { if settings == nil { settings = AppearanceController(owner: self) }; settings?.show() }
    @objc func toggleLock() {
        edit { $0.locked.toggle() }
        settings?.sync()
    }
    @objc func copyStyle() {
        let targets = app.store.library.shelves.filter { $0.id != id }
        guard !targets.isEmpty else { return }
        let selection = ShelfStylePicker(source: model, targets: targets).selectTargets()
        app.applyShelfStyle(from: id, to: selection)
    }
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
        var entries: [(String, Selector)] = [("添加文件、文件夹或应用快捷入口…", #selector(addFiles)), ("在访达中打开真实文件夹", #selector(openFolder)), (model.isCollapsed ? "展开收纳框" : "收起为胶囊", #selector(toggleCollapsed)), ("外观与布局…", #selector(showAppearance)), ("复制样式到…", #selector(copyStyle)), (model.locked ? "解锁位置与尺寸" : "锁定位置与尺寸", #selector(toggleLock)), ("复制视图（共用真实文件夹）", #selector(duplicate))]
        if !movableShortcutURLs.isEmpty { entries.append(("将文件快捷入口收纳为本体…", #selector(collectLegacy))) }
        if model.isDaily { entries.append(("查看往日任务…", #selector(openDailyArchive))) }
        entries.append(("移除桌面框（保留全部文件）…", #selector(removeShelf)))
        for (title, action) in entries {
            if title == "外观与布局…" || title.hasPrefix("移除桌面框") { menu.addItem(.separator()) }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self
            if action == #selector(addFiles) { item.isEnabled = !busy }
            if action == #selector(copyStyle) { item.isEnabled = app.store.library.shelves.count > 1 }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let manage = NSMenuItem(title: "管理收纳框…", action: #selector(AppDelegate.showManager), keyEquivalent: "0"); manage.target = app; menu.addItem(manage)
        menu.autoenablesItems = false
        return menu
    }
    func close() { watchGeneration = UUID(); watcher?.cancel(); dailyWatchers.forEach { $0.cancel() }; dailyRefresh?.cancel(); settings?.panel.close(); panel.close() }
}
