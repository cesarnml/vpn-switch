// The ways to switch without the menu: global shortcuts, and `--use` from a terminal or Raycast.
import AppKit
import Carbon

// MARK: - Global shortcuts

extension Choice {
    var key: (letter: String, code: Int) {
        switch self {
        case .nord: return ("n", kVK_ANSI_N)
        case .tailscale: return ("t", kVK_ANSI_T)
        case .off: return ("o", kVK_ANSI_O)
        }
    }
}

/// ⌃⌥⌘ with a letter, from any app. Carbon's hot keys need no permission from the user.
final class HotKeys {
    static let modifiers: NSEvent.ModifierFlags = [.control, .option, .command]
    private static let signature = OSType(0x56505357)  // "VPSW"
    private var refs: [Choice: EventHotKeyRef] = [:]
    private var installed = false
    private let pressed: (Choice) -> Void

    init(pressed: @escaping (Choice) -> Void) { self.pressed = pressed }

    /// Off until the user asks for them: they'd take these keys from every other app.
    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "shortcuts") }
        set { UserDefaults.standard.set(newValue, forKey: "shortcuts"); update() }
    }

    func holds(_ choice: Choice) -> Bool { refs[choice] != nil }

    func release() {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs = [:]
    }

    func update() {
        release()
        guard enabled else { return }
        install()
        for (i, choice) in Choice.allCases.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(i))
            if RegisterEventHotKey(UInt32(choice.key.code), UInt32(controlKey | optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &ref) == noErr {
                refs[choice] = ref
            }
        }
    }

    private func install() {
        guard !installed else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, info in
            var id = EventHotKeyID()
            guard let info, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                              MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == HotKeys.signature, Choice.allCases.indices.contains(Int(id.id)) else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKeys>.fromOpaque(info).takeUnretainedValue().pressed(Choice.allCases[Int(id.id)])
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil) == noErr
    }
}

// MARK: - Requests from `--use`

/// `--use` runs as its own process. It asks the menu bar app to switch, so two switches never overlap.
/// The app answers right away, then the caller asks again until there is a result.
enum Answer: Equatable {
    case started(ticket: Int32), waiting, done(String), failed(String)

    var data: Data {
        switch self {
        case .started(let ticket): return Data("s\(ticket)".utf8)
        case .waiting: return Data("w".utf8)
        case .done(let text): return Data("d\(text)".utf8)
        case .failed(let text): return Data("f\(text)".utf8)
        }
    }

    init?(_ data: Data) {
        let text = String(decoding: data.dropFirst(), as: UTF8.self)
        switch data.first {
        case UInt8(ascii: "s"): guard let ticket = Int32(text) else { return nil }; self = .started(ticket: ticket)
        case UInt8(ascii: "w"): self = .waiting
        case UInt8(ascii: "d"): self = .done(text)
        case UInt8(ascii: "f"): self = .failed(text)
        default: return nil
        }
    }
}

final class Requests {
    private static func portName(demo: Bool) -> CFString { "com.cesar.VPNSwitch.use\(demo ? ".demo" : "")" as CFString }
    /// Message 0 starts a switch. Any other number is the ticket of one that was started.
    private let start: (Choice, _ ticket: Int32) -> Answer
    private var results: [Int32: Answer] = [:]
    private var lastTicket: Int32 = 0

    init(start: @escaping (Choice, _ ticket: Int32) -> Answer) { self.start = start }

    func finish(_ ticket: Int32, _ answer: Answer) { results[ticket] = answer }

    func answer(_ message: Int32, _ data: Data) -> Answer {
        if message != 0 { return results.removeValue(forKey: message) ?? .waiting }
        guard let choice = Choice(rawValue: String(decoding: data, as: UTF8.self)) else { return .failed("VPNSwitch doesn't know that choice.") }
        lastTicket += 1
        return start(choice, lastTicket)
    }

    func listen(demo: Bool) {
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        guard let port = CFMessagePortCreateLocal(nil, Self.portName(demo: demo), { _, message, data, info in
            guard let info else { return nil }
            let answer = Unmanaged<Requests>.fromOpaque(info).takeUnretainedValue().answer(message, data as Data? ?? Data())
            return Unmanaged.passRetained(answer.data as CFData)
        }, &context, nil) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    /// Runs in the `--use` process. Nil when the menu bar app isn't running, so there's nobody to ask.
    static func ask(_ choice: Choice, demo: Bool) -> Answer? {
        guard let port = CFMessagePortCreateRemote(nil, portName(demo: demo)) else { return nil }
        func send(_ message: Int32, _ data: Data) -> Answer? {
            var reply: Unmanaged<CFData>?
            guard CFMessagePortSendRequest(port, message, data as CFData, 5, 5, CFRunLoopMode.defaultMode.rawValue, &reply) == kCFMessagePortSuccess,
                  let reply else { return nil }
            return Answer(reply.takeRetainedValue() as Data)
        }
        let lost = Answer.failed("VPNSwitch stopped answering. Check its menu to see which VPN is on.")
        guard let first = send(0, Data(choice.rawValue.utf8)) else { return lost }
        guard case .started(let ticket) = first else { return first }
        while true {
            Thread.sleep(forTimeInterval: 0.25)
            guard let next = send(ticket, Data()) else { return lost }
            if next != .waiting { return next }
        }
    }
}

// MARK: - The on-screen message

/// A short message near the bottom of the screen, since a shortcut has no menu to look at and the icon may be hidden.
final class Message {
    private var panel: NSPanel?
    private var hiding: DispatchWorkItem?

    /// Stays until the next message or `hide()`, unless `seconds` is given.
    func show(_ icon: Shield, _ text: String, for seconds: Double? = nil) {
        hiding?.cancel()
        let image = NSImageView(image: icon.menuBarImage(""))
        image.imageScaling = .scaleProportionallyUpOrDown
        image.contentTintColor = .labelColor
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 15, weight: .medium)
        let row = NSStackView(views: [image, label])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 13, left: 18, bottom: 13, right: 20)
        NSLayoutConstraint.activate([image.widthAnchor.constraint(equalToConstant: 22), image.heightAnchor.constraint(equalToConstant: 22)])
        let size = row.fittingSize

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.maskImage = Self.pill(size.height)
        row.frame = background.bounds
        background.addSubview(row)

        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        panel.contentView = background
        // The screen the pointer is on, which is the one being looked at.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: (area.midX - size.width / 2).rounded(), y: area.minY + 90, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        if let seconds {
            let work = DispatchWorkItem { [weak self] in self?.fade() }
            hiding = work
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        }
    }

    func hide() {
        hiding?.cancel()
        panel?.orderOut(nil)
    }

    private func fade() {
        guard let panel else { return }
        let work = DispatchWorkItem { panel.orderOut(nil) }
        hiding = work
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    private static func pill(_ height: CGFloat) -> NSImage {
        let radius = height / 2
        let image = NSImage(size: NSSize(width: height + 1, height: height), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
