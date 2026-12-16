import Cocoa
import Carbon.HIToolbox

/// Register just one shortcut, without monitoring keystrokes from other apps.
final class PanelShortcut {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let show: () -> Void
    private static let identifier = EventHotKeyID(signature: 0x45585348, id: 1) // EXSH

    init?(show: @escaping () -> Void) {
        self.show = show
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let result = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                    EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == PanelShortcut.identifier.signature,
                  key.id == PanelShortcut.identifier.id else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<PanelShortcut>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async(execute: shortcut.show)
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr,
              RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(controlKey | optionKey | cmdKey),
                                  Self.identifier, target, UInt32(kEventHotKeyExclusive),
                                  &hotKey) == noErr else { return nil }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// The status menu remains the single source of actions, checkmarks and submenus.
final class ControlPanel: NSPanel {
    private let status = NSTextField(labelWithString: "")
    private let stack = NSStackView()
    private var rows: [(NSMenuItem, NSButton)] = []

    init(menu: NSMenu, shortcutAvailable: Bool) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                   backing: .buffered, defer: false)
        title = "ExtraShot"
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        stack.widthAnchor.constraint(equalToConstant: 340).isActive = true
        status.font = .systemFont(ofSize: 14, weight: .semibold)
        status.lineBreakMode = .byTruncatingTail
        status.widthAnchor.constraint(equalToConstant: 308).isActive = true
        stack.addArrangedSubview(status)

        for item in menu.items.dropFirst() {
            if item.isSeparatorItem {
                let line = NSBox()
                line.boxType = .separator
                line.widthAnchor.constraint(equalToConstant: 308).isActive = true
                stack.addArrangedSubview(line)
                continue
            }
            let button = NSButton(title: item.title, target: self, action: #selector(selectRow(_:)))
            button.alignment = .left
            button.bezelStyle = .roundRect
            button.imagePosition = .imageLeading
            button.widthAnchor.constraint(equalToConstant: 308).isActive = true
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            rows.append((item, button))
            stack.addArrangedSubview(button)
        }
        let hint = NSTextField(labelWithString: shortcutAvailable
            ? "⌃⌥⌘E  ·  Show controls" : "Shortcut unavailable. Reopen via Spotlight.")
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(hint)
        contentView = stack
        refresh()
    }

    func refresh() {
        for (item, button) in rows {
            button.isHidden = item.isHidden
            button.isEnabled = item.isEnabled
            let symbol = item.submenu != nil ? "chevron.right" :
                (item.state == .on ? "checkmark" : item.state == .mixed ? "minus" : nil)
            button.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            button.setAccessibilityLabel(item.title + (item.state == .on ? ", selected" : ""))
        }
        setContentSize(stack.fittingSize)
    }

    func updateStatus(_ text: String) {
        status.stringValue = text
        status.toolTip = text
    }

    func present() {
        refresh()
        if !isVisible {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let area = screen?.visibleFrame {
                setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    @objc private func selectRow(_ sender: NSButton) {
        guard let (item, _) = rows.first(where: { $0.1 === sender }),
              !item.isHidden, item.isEnabled else { return }
        if let submenu = item.submenu {
            submenu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.maxX, y: sender.bounds.maxY), in: sender)
        } else if let action = item.action {
            NSApp.sendAction(action, to: item.target, from: item)
        }
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
}
