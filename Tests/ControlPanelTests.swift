import Cocoa

/// Run in a logged-in macOS session. No power, Keychain or login-item access.
@main
final class ControlPanelTests: NSObject {
    private var received: NSMenuItem?

    @objc private func selectItem(_ sender: NSMenuItem) {
        received = sender
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let target = ControlPanelTests()
        let menu = NSMenu()
        menu.addItem(withTitle: "Status", action: nil, keyEquivalent: "")
        let action = menu.addItem(withTitle: "Toggle", action: #selector(selectItem(_:)), keyEquivalent: "")
        action.target = target
        let off = menu.addItem(withTitle: "Turn Off", action: nil, keyEquivalent: "")
        off.isHidden = true
        let panel = ControlPanel(menu: menu, shortcutAvailable: false)
        panel.updateStatus("Sleep Enabled")
        let stack = panel.contentView as! NSStackView
        let buttons = stack.arrangedSubviews.compactMap { $0 as? NSButton }
        let labels = stack.arrangedSubviews.compactMap { $0 as? NSTextField }
        precondition(!panel.isVisible && buttons.count == 2)
        precondition(labels.first?.stringValue == "Sleep Enabled")
        precondition(labels.last?.stringValue.contains("Spotlight") == true)
        precondition(buttons[1].isHidden && buttons[0].image == nil)
        buttons[0].performClick(nil)
        precondition(target.received === action)
        let height = panel.frame.height
        off.isHidden = false
        action.state = .on
        action.isEnabled = false
        panel.refresh()
        precondition(!buttons[1].isHidden && buttons[0].image != nil)
        precondition(!buttons[0].isEnabled && panel.frame.height > height)
        print("Control panel checks passed")
    }
}
