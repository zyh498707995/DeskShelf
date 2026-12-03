import AppKit

// Shared semantic tokens; NSColor resolves against each window's effective appearance.
enum Design {
    static let header: CGFloat = 36
    static let inset: CGFloat = 12
    static let corner: CGFloat = 12
    static var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    static var highContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    static func label(_ text: String, secondary: Bool = false) -> NSTextField {
        let view = NSTextField(wrappingLabelWithString: text)
        view.font = .systemFont(ofSize: secondary ? 11 : 13)
        view.textColor = secondary ? .secondaryLabelColor : .labelColor
        return view
    }
    static func stack(_ views: [NSView], spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .vertical
        stack.alignment = .leading; stack.spacing = spacing
        return stack
    }
    static func pin(_ child: NSView, in parent: NSView, inset: CGFloat = 20) {
        child.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            child.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            child.bottomAnchor.constraint(lessThanOrEqualTo: parent.bottomAnchor, constant: -inset)
        ])
    }
}
extension Shelf {
    var usesSystemAppearance: Bool { appearanceMode == "system" }
    var ink: NSColor { usesSystemAppearance ? .labelColor : (lightText ? .white : NSColor(white: 0.08, alpha: 1)) }
    var secondaryInk: NSColor { usesSystemAppearance ? .secondaryLabelColor : ink.withAlphaComponent(0.72) }
}
