import AppKit

final class AppearanceController: NSObject, NSTextFieldDelegate {
    unowned let owner: ShelfController
    let panel: NSPanel
    let titleField = NSTextField()
    let colorWell = NSColorWell()
    var lightToggle: NSButton?
    var sliders: [Int: NSSlider] = [:]
    var labels: [Int: NSTextField] = [:]
    init(owner: ShelfController) {
        self.owner = owner
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 584), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        panel.title = "外观与布局"; panel.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 390, height: 584)); panel.contentView = content
        func text(_ value: String, _ x: Double, _ y: Double, _ width: Double = 110) {
            let label = NSTextField(labelWithString: value); label.frame = NSRect(x: x, y: y, width: width, height: 22); content.addSubview(label)
        }
        text("收纳框名称", 24, 534)
        titleField.frame = NSRect(x: 135, y: 533, width: 230, height: 26)
        titleField.stringValue = owner.model.title; titleField.delegate = self; content.addSubview(titleField)
        text("背景颜色", 24, 488)
        colorWell.frame = NSRect(x: 135, y: 486, width: 66, height: 28)
        colorWell.color = NSColor(srgbRed: owner.model.red, green: owner.model.green, blue: owner.model.blue, alpha: 1)
        colorWell.target = self; colorWell.action = #selector(changeColor); content.addSubview(colorWell)
        let specs: [(Int, String, Double, Double, Double)] = [
            (0, "背景透明度", 0.08, 1, owner.model.opacity),
            (1, "圆角", 0, 44, owner.model.radius),
            (2, "图标大小", 28, 88, owner.model.iconSize),
            (3, "文件名字号", 10, 18, owner.model.textSize),
            (4, "图标间距", 4, 30, owner.model.spacing),
            (5, "标题字号", 10, 20, owner.model.headerFontSize)
        ]
        for (i, name, min, max, value) in specs {
            let y = 438 - Double(i) * 44
            text(name, 24, y)
            let slider = NSSlider(value: value, minValue: min, maxValue: max, target: self, action: #selector(slide(_:)))
            slider.frame = NSRect(x: 133, y: y, width: 170, height: 24); slider.tag = i; slider.isContinuous = true
            slider.setAccessibilityLabel(name); content.addSubview(slider); sliders[i] = slider
            let label = NSTextField(labelWithString: ""); label.frame = NSRect(x: 312, y: y, width: 58, height: 22)
            label.alignment = .right; label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            content.addSubview(label); labels[i] = label
        }
        let light = NSButton(checkboxWithTitle: "浅色文字（深色背景适用）", target: self, action: #selector(toggleText(_:)))
        light.frame = NSRect(x: 24, y: 158, width: 330, height: 24); light.state = owner.model.lightText ? .on : .off; content.addSubview(light); lightToggle = light
        let top = NSButton(checkboxWithTitle: "始终置顶（默认只放在桌面层）", target: self, action: #selector(toggleTop(_:)))
        top.frame = NSRect(x: 24, y: 124, width: 340, height: 24); top.state = owner.model.floating ? .on : .off; content.addSubview(top)
        text("快速配色", 24, 86)
        for (i, name) in ["深海", "森林", "暖沙", "淡紫"].enumerated() {
            let button = NSButton(title: name, target: self, action: #selector(preset(_:))); button.tag = i
            button.frame = NSRect(x: 113 + Double(i) * 64, y: 81, width: 62, height: 28); content.addSubview(button)
        }
        let hint = NSTextField(wrappingLabelWithString: "拖动收纳框标题移动位置，拖动边缘调整尺寸。\n颜色和透明度实时生效，布局自动保存。")
        hint.frame = NSRect(x: 24, y: 21, width: 340, height: 45); hint.textColor = .secondaryLabelColor; hint.font = .systemFont(ofSize: 12); content.addSubview(hint)
        updateLabels()
    }
    func show() { NSApp.activate(ignoringOtherApps: true); panel.center(); panel.makeKeyAndOrderFront(nil) }
    func updateLabels() {
        for (i, slider) in sliders { labels[i]?.stringValue = i == 0 ? "\(Int(slider.doubleValue * 100))%" : "\(Int(slider.doubleValue))" }
    }
    func controlTextDidChange(_ notification: Notification) { owner.edit { $0.title = String(titleField.stringValue.prefix(80)) } }
    @objc func changeColor() {
        guard let c = colorWell.color.usingColorSpace(.sRGB) else { return }
        owner.edit { $0.red = c.redComponent; $0.green = c.greenComponent; $0.blue = c.blueComponent }
    }
    @objc func slide(_ slider: NSSlider) {
        owner.edit { m in
            switch slider.tag { case 0: m.opacity = slider.doubleValue; case 1: m.radius = slider.doubleValue; case 2: m.iconSize = slider.doubleValue; case 3: m.textSize = slider.doubleValue; case 4: m.spacing = slider.doubleValue; default: m.titleSize = slider.doubleValue }
        }
        updateLabels()
    }
    @objc func toggleText(_ button: NSButton) { owner.edit { $0.lightText = button.state == .on } }
    @objc func toggleTop(_ button: NSButton) { owner.edit { $0.floating = button.state == .on } }
    @objc func preset(_ button: NSButton) {
        let colors: [(Double, Double, Double, Bool)] = [(0.12,0.20,0.31,true),(0.13,0.30,0.25,true),(0.90,0.82,0.68,false),(0.72,0.65,0.88,false)]
        let c = colors[button.tag]
        owner.edit { $0.red = c.0; $0.green = c.1; $0.blue = c.2; $0.lightText = c.3 }
        lightToggle?.state = c.3 ? .on : .off
        colorWell.color = NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }
}
