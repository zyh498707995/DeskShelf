import AppKit

final class ShelfStylePicker: NSObject {
    private let alert = NSAlert()
    private let choices: [(id: UUID, button: NSButton)]

    init(source: Shelf, targets: [Shelf]) {
        choices = targets.map { shelf in
            (shelf.id, NSButton(checkboxWithTitle: shelf.title, target: nil, action: nil))
        }
        super.init()

        alert.messageText = "复制「\(source.title)」的样式"
        alert.informativeText = "勾选要应用样式的收纳框。位置、尺寸、锁定状态和里面的项目会保留。"
        alert.addButton(withTitle: "应用样式")
        alert.addButton(withTitle: "取消")
        alert.buttons[0].isEnabled = false

        let width: CGFloat = 320
        let rowHeight: CGFloat = 27
        let listHeight = CGFloat(choices.count) * rowHeight + 8
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: min(listHeight, 245)))
        scroll.hasVerticalScroller = listHeight > 245
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let list = NSView(frame: NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: listHeight))
        for (index, choice) in choices.enumerated() {
            let button = choice.button
            button.target = self
            button.action = #selector(selectionChanged)
            button.toolTip = button.title
            button.lineBreakMode = .byTruncatingTail
            button.frame = NSRect(x: 4, y: listHeight - 4 - CGFloat(index + 1) * rowHeight,
                                  width: list.bounds.width - 8, height: rowHeight)
            list.addSubview(button)
        }
        scroll.documentView = list
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, listHeight - scroll.contentSize.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
        alert.accessoryView = scroll
    }

    func selectTargets() -> Set<UUID> {
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return [] }
        return Set(choices.filter { $0.button.state == .on }.map(\.id))
    }

    @objc private func selectionChanged() {
        alert.buttons[0].isEnabled = choices.contains { $0.button.state == .on }
    }
}

final class AppearanceController: NSObject, NSTextFieldDelegate {
    unowned let owner: ShelfController
    let panel: NSPanel
    let titleField = NSTextField()
    let folderField = Design.label("", secondary: true)
    let colorWell = NSColorWell()
    let labelColorWell = NSColorWell()
    let resetLabelColor = NSButton(title: "恢复自动", target: nil, action: nil)
    let namesToggle = NSButton(checkboxWithTitle: "显示图标名称", target: nil, action: nil)
    let mode = NSPopUpButton()
    let lightToggle = NSButton(checkboxWithTitle: "自定义背景使用浅色文字", target: nil, action: nil)
    let topToggle = NSButton(checkboxWithTitle: "始终置顶", target: nil, action: nil)
    let lockToggle = NSButton(checkboxWithTitle: "锁定位置与尺寸", target: nil, action: nil)
    var sliders: [Int: NSSlider] = [:]
    var labels: [Int: NSTextField] = [:]
    var steps: [Int: [Double]] = [:]
    var customControls: [NSControl] = []
    init(owner: ShelfController) {
        self.owner = owner
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: owner.model.isDaily ? 580 : 520), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.hidesOnDeactivate = false
        panel.title = "收纳框设置"; panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 460, height: owner.model.isDaily ? 560 : 500); panel.setFrameAutosaveName("DeskShelf.Inspector")
        let tabs = NSTabView(); tabs.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView(); panel.contentView = content
        content.addSubview(tabs)
        NSLayoutConstraint.activate([tabs.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16), tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16), tabs.topAnchor.constraint(equalTo: content.topAnchor, constant: 16), tabs.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16)])
        titleField.isEditable = !owner.model.isDaily
        titleField.stringValue = owner.model.title; titleField.delegate = self; titleField.setAccessibilityLabel("收纳框名称")
        topToggle.target = self; topToggle.action = #selector(toggleTop(_:))
        lockToggle.target = self; lockToggle.action = #selector(toggleLock(_:))
        let folder = folderField; folder.stringValue = owner.app.files.directory(for: owner.model).path; folder.isSelectable = true
        let open = NSButton(title: "在访达中打开", target: owner, action: #selector(ShelfController.openFolder)); open.bezelStyle = .rounded
        var dailyViews: [NSView] = []
        if owner.model.isDaily {
            dailyViews = [Design.label("每日任务收纳", secondary: false), Design.label("每天 0:00 按本机日期切换。旧文件继续保留在 Codex 日期文件夹中；睡眠时会在唤醒后切换。", secondary: true), NSButton(title: "查看往日任务…", target: owner, action: #selector(ShelfController.openDailyArchive))]
        }
        addTab("通用", views: [row("名称", titleField), topToggle, Design.label("置顶后会显示在其他应用窗口之上。", secondary: true), lockToggle, separator(), Design.label("文件存放位置"), folder, row("", open), Design.label("拖入应用会创建快捷入口。拖入普通文件会移动本体，重名时不会覆盖。移除桌面框会保留文件。", secondary: true)] + dailyViews, to: tabs)
        mode.addItems(withTitles: ["跟随系统", "自定义配色"]); mode.target = self; mode.action = #selector(changeMode)
        mode.setAccessibilityLabel("外观模式")
        colorWell.color = NSColor(srgbRed: owner.model.red, green: owner.model.green, blue: owner.model.blue, alpha: 1)
        colorWell.target = self; colorWell.action = #selector(changeColor); colorWell.setAccessibilityLabel("背景颜色")
        colorWell.widthAnchor.constraint(equalToConstant: 52).isActive = true
        lightToggle.target = self; lightToggle.action = #selector(toggleText(_:))
        customControls = [colorWell, lightToggle]
        labelColorWell.target = self
        labelColorWell.action = #selector(changeLabelColor)
        labelColorWell.setAccessibilityLabel("图标文字颜色")
        labelColorWell.widthAnchor.constraint(equalToConstant: 52).isActive = true
        resetLabelColor.target = self
        resetLabelColor.action = #selector(restoreLabelColor)
        resetLabelColor.bezelStyle = .rounded
        let labelColorControls = NSStackView(views: [labelColorWell, resetLabelColor])
        labelColorControls.spacing = 8
        namesToggle.target = self
        namesToggle.action = #selector(toggleIconNames(_:))
        let presets = NSStackView(); presets.spacing = 6
        for (i, name) in ["深海", "森林", "暖沙", "淡紫"].enumerated() {
            let button = NSButton(title: name, target: self, action: #selector(preset(_:))); button.bezelStyle = .rounded; button.tag = i; presets.addArrangedSubview(button)
        }
        addTab("外观", views: [row("模式", mode), Design.label("跟随系统时，背景和文字会随浅色、深色及辅助功能设置变化。", secondary: true), sliderRow(0, "背景不透明度", [0.08, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.78, 0.9, 1]), sliderRow(1, "圆角", stride(from: 0.0, through: 44.0, by: 4).map { $0 }), separator(), row("背景颜色", colorWell), lightToggle, row("配色预设", presets)], to: tabs)
        addTab("布局", views: [sliderRow(5, "标题字号", stride(from: 10.0, through: 20.0, by: 1).map { $0 }), sliderRow(2, "图标大小", [28, 36, 42, 48, 56, 64, 72, 80, 88]), sliderRow(3, "文件名字号", stride(from: 10.0, through: 18.0, by: 1).map { $0 }), sliderRow(4, "图标间距", stride(from: 4.0, through: 30.0, by: 2).map { $0 }), namesToggle, row("图标文字颜色", labelColorControls), separator(), Design.label("拖动标题移动位置，拖动边缘调整尺寸。双击标题可展开或收起。", secondary: true), Design.label("选中文件后可用方向键切换，Return 打开，⌘R 在访达中显示。所有更改自动保存。", secondary: true)], to: tabs)
        sync()
    }
    func separator() -> NSBox { let box = NSBox(); box.boxType = .separator; box.heightAnchor.constraint(equalToConstant: 1).isActive = true; return box }
    func row(_ name: String, _ control: NSView) -> NSView {
        let label = Design.label(name); label.widthAnchor.constraint(equalToConstant: 96).isActive = true
        let row = NSStackView(views: [label, control]); row.spacing = 12; row.alignment = .centerY
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 28).isActive = true
        return row
    }
    func sliderRow(_ tag: Int, _ name: String, _ values: [Double]) -> NSView {
        let slider = NSSlider(value: 0, minValue: 0, maxValue: Double(values.count - 1), target: self, action: #selector(slide(_:)))
        slider.numberOfTickMarks = values.count
        slider.allowsTickMarkValuesOnly = true
        slider.isContinuous = true
        slider.tag = tag
        slider.setAccessibilityLabel(name)
        sliders[tag] = slider
        steps[tag] = values
        let valueLabel = Design.label(""); valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular); valueLabel.alignment = .right
        valueLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true; labels[tag] = valueLabel
        let controls = NSStackView(views: [slider, valueLabel]); controls.spacing = 8
        return row(name, controls)
    }
    func addTab(_ title: String, views: [NSView], to tabs: NSTabView) {
        let item = NSTabViewItem(identifier: title); item.label = title
        let view = NSView(); let stack = Design.stack(views, spacing: 12); Design.pin(stack, in: view)
        for child in views { child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        item.view = view; tabs.addTabViewItem(item)
    }
    func show() { sync(); NSApp.activate(ignoringOtherApps: true); if !panel.isVisible { panel.center() }; panel.makeKeyAndOrderFront(nil) }
    func sync() {
        titleField.stringValue = owner.model.title
        folderField.stringValue = owner.app.files.directory(for: owner.model).path
        mode.selectItem(at: owner.model.usesSystemAppearance ? 0 : 1)
        lightToggle.state = owner.model.lightText ? .on : .off
        topToggle.state = owner.model.floating ? .on : .off; lockToggle.state = owner.model.locked ? .on : .off
        customControls.forEach { $0.isEnabled = !owner.model.usesSystemAppearance }
        let model = owner.model
        namesToggle.state = model.displaysIconNames ? .on : .off
        labelColorWell.color = model.labelColor?.color ?? model.ink
        labelColorWell.isEnabled = model.displaysIconNames
        resetLabelColor.isEnabled = model.displaysIconNames && model.labelColor != nil
        sliders[3]?.isEnabled = model.displaysIconNames
        let current = [model.opacity, model.radius, model.iconSize, model.textSize, model.spacing, model.headerFontSize]
        for (tag, slider) in sliders {
            guard let values = steps[tag] else { continue }
            let value = current[tag]
            if let index = values.indices.min(by: { abs(values[$0] - value) < abs(values[$1] - value) }) {
                slider.doubleValue = Double(index)
            }
            let readable = tag == 0 ? "\(Int((value * 100).rounded()))%" : "\(Int(value.rounded()))"
            labels[tag]?.stringValue = readable
            slider.setAccessibilityValueDescription(readable)
        }
    }
    func controlTextDidChange(_ notification: Notification) { owner.edit { $0.title = String(titleField.stringValue.prefix(80)) }; owner.app.manager?.reload() }
    @objc func changeMode() { owner.edit { $0.appearanceMode = mode.indexOfSelectedItem == 0 ? "system" : "custom" }; sync() }
    @objc func changeColor() {
        guard let c = colorWell.color.usingColorSpace(.sRGB) else { return }
        owner.edit { $0.red = c.redComponent; $0.green = c.greenComponent; $0.blue = c.blueComponent }; sync()
    }
    @objc func slide(_ slider: NSSlider) {
        guard let values = steps[slider.tag] else { return }
        let index = Int(slider.doubleValue.rounded())
        guard values.indices.contains(index) else { return }
        let value = values[index]
        owner.edit { model in
            switch slider.tag {
            case 0: model.opacity = value
            case 1: model.radius = value
            case 2: model.iconSize = value
            case 3: model.textSize = value
            case 4: model.spacing = value
            case 5: model.titleSize = value
            default: break
            }
        }
        sync()
    }
    @objc func changeLabelColor() {
        guard let color = labelColorWell.color.usingColorSpace(.sRGB) else { return }
        owner.edit { $0.labelColor = ShelfLabelColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent) }
        resetLabelColor.isEnabled = true
    }
    @objc func restoreLabelColor() {
        owner.edit { $0.labelColor = nil }
        sync()
    }
    @objc func toggleIconNames(_ button: NSButton) {
        owner.edit { $0.showIconNames = button.state == .on }
        sync()
    }
    @objc func toggleText(_ button: NSButton) {
        owner.edit { $0.lightText = button.state == .on }
        sync()
    }
    @objc func toggleTop(_ button: NSButton) { owner.edit { $0.floating = button.state == .on } }
    @objc func toggleLock(_ button: NSButton) { owner.edit { $0.locked = button.state == .on } }
    @objc func preset(_ button: NSButton) {
        let colors: [(Double, Double, Double, Bool)] = [(0.12,0.20,0.31,true),(0.13,0.30,0.25,true),(0.90,0.82,0.68,false),(0.72,0.65,0.88,false)]
        let c = colors[button.tag]; owner.edit { $0.appearanceMode = "custom"; $0.red = c.0; $0.green = c.1; $0.blue = c.2; $0.lightText = c.3 }
        colorWell.color = NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1); sync()
    }
}
