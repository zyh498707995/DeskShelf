import AppKit

final class LibraryController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    unowned let app: AppDelegate
    let window: NSWindow
    let table = NSTableView()
    let detail = NSView()
    var selectedID: UUID?
    init(app: AppDelegate) {
        self.app = app
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 440), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = "DeskShelf"; window.subtitle = "收纳框"; window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 640, height: 400); window.setFrameAutosaveName("DeskShelf.Library")
        let split = NSSplitViewController()
        let sidebar = NSViewController(); let side = NSVisualEffectView(); side.material = .sidebar; side.blendingMode = .behindWindow; sidebar.view = side
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("shelf")); column.title = "收纳框"; table.addTableColumn(column)
        table.headerView = nil; table.style = .sourceList; table.rowHeight = 36; table.delegate = self; table.dataSource = self
        table.setAccessibilityLabel("收纳框列表"); table.allowsEmptySelection = false
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let add = NSButton(title: "新建收纳框", image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!, target: app, action: #selector(AppDelegate.newShelf)); add.bezelStyle = .rounded
        let sideStack = Design.stack([scroll, add], spacing: 12); Design.pin(sideStack, in: side, inset: 12)
        sideStack.bottomAnchor.constraint(equalTo: side.bottomAnchor, constant: -12).isActive = true
        scroll.widthAnchor.constraint(equalTo: sideStack.widthAnchor).isActive = true
        let sideItem = NSSplitViewItem(sidebarWithViewController: sidebar); sideItem.minimumThickness = 180; sideItem.maximumThickness = 260
        let content = NSViewController(); content.view = detail
        split.addSplitViewItem(sideItem); split.addSplitViewItem(NSSplitViewItem(viewController: content)); window.contentViewController = split
        reload()
    }
    func show() { reload(); NSApp.activate(ignoringOtherApps: true); if !window.isVisible { window.center() }; window.makeKeyAndOrderFront(nil) }
    func reload() {
        table.reloadData()
        let index = app.store.library.shelves.firstIndex { $0.id == selectedID } ?? 0
        if !app.store.library.shelves.isEmpty { table.selectRowIndexes(IndexSet(integer: min(index, app.store.library.shelves.count - 1)), byExtendingSelection: false) }
        showDetail()
    }
    func numberOfRows(in tableView: NSTableView) -> Int { app.store.library.shelves.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let shelf = app.store.library.shelves[row]
        let cell = NSTableCellView(); let text = NSTextField(labelWithString: shelf.title); text.lineBreakMode = .byTruncatingTail
        let image = NSImageView(); image.image = NSImage(systemSymbolName: "tray", accessibilityDescription: nil)
        cell.addSubview(image); cell.addSubview(text); image.translatesAutoresizingMaskIntoConstraints = false; text.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6), image.centerYAnchor.constraint(equalTo: cell.centerYAnchor), image.widthAnchor.constraint(equalToConstant: 18), text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8), text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6), text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        cell.textField = text; cell.imageView = image; return cell
    }
    func tableViewSelectionDidChange(_ notification: Notification) { showDetail() }
    func showDetail() {
        detail.subviews.forEach { $0.removeFromSuperview() }
        let index = table.selectedRow
        guard app.store.library.shelves.indices.contains(index) else {
            Design.pin(Design.stack([Design.label("还没有收纳框"), Design.label("点击左侧“新建收纳框”开始。", secondary: true)]), in: detail, inset: 24); return
        }
        let shelf = app.store.library.shelves[index]; selectedID = shelf.id
        let title = Design.label(shelf.title); title.font = .systemFont(ofSize: 17, weight: .semibold)
        let status = Design.label("\(shelf.items.count) 个项目 · \(shelf.isCollapsed ? "已收起" : "已展开")\(shelf.locked ? " · 已锁定" : "")", secondary: true)
        let description = Design.label("文件保存在真实文件夹中。桌面收纳框是这个文件夹的视图。", secondary: true)
        let path = Design.label(app.files.directory(for: shelf).path, secondary: true); path.isSelectable = true
        func button(_ title: String, _ action: Selector) -> NSButton { let b = NSButton(title: title, target: self, action: action); b.bezelStyle = .rounded; return b }
        let actions = NSStackView(views: [button("显示收纳框", #selector(reveal)), button("收纳项目…", #selector(add))]); actions.spacing = 8
        let settings = NSStackView(views: [button("外观与布局…", #selector(settings)), button("在访达中打开", #selector(folder))]); settings.spacing = 8
        let line = NSBox(); line.boxType = .separator
        let stack = Design.stack([title, status, actions, line, Design.label("存放位置"), path, description, settings, button("移除桌面框…", #selector(remove))], spacing: 16)
        Design.pin(stack, in: detail, inset: 24)
        for view in [title, status, line, path, description] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }
    var controller: ShelfController? { selectedID.flatMap { app.controllers[$0] } }
    @objc func reveal() { controller?.panel.makeKeyAndOrderFront(nil); app.hidden = false; app.rebuildMenu() }
    @objc func add() { controller?.addFiles() }
    @objc func settings() { controller?.showAppearance() }
    @objc func folder() { controller?.openFolder() }
    @objc func remove() { controller?.removeShelf(); reload() }
}
