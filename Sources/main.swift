// VPNSwitch: a menu bar switch between NordVPN and Tailscale. See README.md for why each step is what it is.
import AppKit
import ServiceManagement
import Sparkle
import SystemConfiguration

// MARK: - State

enum VPN: String, CaseIterable {
    case nord, tailscale
    var title: String { self == .nord ? "NordVPN" : "Tailscale" }
    /// Also the interface type macOS gives the app's VPN profiles.
    var bundleID: String { self == .nord ? "com.nordvpn.NordVPN" : "io.tailscale.ipn.macos" }
}

/// `idle`: the tunnel is up but carries nothing. Tailscale sits like this when it is started without being told to connect.
enum TunnelState: String {
    case missing, off, busy, idle, on
    var isDown: Bool { self == .off || self == .missing }
}

/// What the menu and `--use` offer.
enum Choice: String, CaseIterable {
    case nord, tailscale, off
    var vpn: VPN? { VPN(rawValue: rawValue) }
    var menuTitle: String { vpn.map { "Use \($0.title)" } ?? "Turn Both Off" }
    var progress: String { vpn.map { "Switching to \($0.title)…" } ?? "Turning both off…" }
    var icon: Shield { self == .nord ? .lock : self == .tailscale ? .nodes : .slash }
    var done: String { vpn.map { "\($0.title) is on" } ?? "Both are off" }
    var failure: String { vpn.map { "Couldn't finish switching to \($0.title)" } ?? "Couldn't finish turning both off" }
}

struct Snapshot: Equatable {
    var nord: TunnelState
    var tailscale: TunnelState
    var nordAutoReconnect: Bool

    subscript(_ vpn: VPN) -> TunnelState { vpn == .nord ? nord : tailscale }
    var bothOff: Bool { nord.isDown && tailscale.isDown }
    /// The VPN that is on by itself, if exactly one is.
    var active: VPN? {
        switch (nord, tailscale) {
        case (.on, .off), (.on, .missing): return .nord
        case (.off, .on), (.missing, .on): return .tailscale
        default: return nil
        }
    }
}

// MARK: - Switching

struct SwitchError: LocalizedError { let errorDescription: String? }

/// What the switcher may do to the Mac. The self-test swaps in a fake.
protocol VPNControl {
    func snapshot() -> Snapshot
    func tailscaleUp() throws
    func tailscaleDown() throws
    func stopTunnel(_ vpn: VPN)
    func nordConnect() throws
    /// Opens the app in the background, if it isn't open, and gives it time to get ready.
    func openApp(_ vpn: VPN) throws
    /// Asks the app to quit, never forces it. False if it is still open afterwards.
    func quitApp(_ vpn: VPN) -> Bool
    func wait(_ seconds: Double)
}

struct Switcher {
    let control: VPNControl

    func run(_ choice: Choice) throws {
        guard let vpn = choice.vpn else { return try turnBothOff() }
        try run(to: vpn)
        try quit([vpn == .nord ? .tailscale : .nord], but: "\(vpn.title) is on")
    }

    private func run(to target: VPN) throws {
        let now = control.snapshot()
        for vpn in VPN.allCases where now[vpn] == .missing {
            throw SwitchError(errorDescription: "\(vpn.title) has no VPN profile on this Mac. Open it and connect once.")
        }
        if now.active == target && (target == .tailscale || now.nordAutoReconnect) { return }
        if target == .tailscale { try toTailscale() } else { try toNord() }
    }

    /// Tailscale first: NordVPN's "always connect" rule undoes any stop, and macOS drops that rule once another VPN starts.
    private func toTailscale() throws {
        // Only a fresh start drops the rule, so a tunnel that is already up has to stop first.
        let now = control.snapshot()
        if now.tailscale != .off && now.nordAutoReconnect {
            control.stopTunnel(.tailscale)
            _ = until(10) { $0.tailscale == .off }
        }
        try control.tailscaleUp()
        guard until(20, { $0.tailscale == .on }) else {
            tailscaleOff()
            throw SwitchError(errorDescription: "Tailscale didn't connect. Check whether it needs you to sign in. NordVPN wasn't turned off, but its auto-reconnect is off now: pick Use NordVPN to turn that back on.")
        }
        if control.snapshot().nord != .off { control.stopTunnel(.nord) }
        guard until(15, { $0.nord == .off }), stays(5, { $0.nord == .off }) else {
            throw SwitchError(errorDescription: "Tailscale is on, but NordVPN came back or didn't stop. Click Disconnect in the NordVPN app.")
        }
        guard control.snapshot().tailscale == .on else {
            throw SwitchError(errorDescription: "Tailscale dropped while NordVPN was turning off. No VPN is on now.")
        }
    }

    private func toNord() throws {
        // Tailscale's command line tool starts the tunnel by itself, so only use it when the tunnel is already up.
        if control.snapshot().tailscale != .off { tailscaleOff() }
        try control.nordConnect()
        guard until(30, { $0.nord == .on && $0.nordAutoReconnect }) else {
            let on = control.snapshot().nord == .on
            throw SwitchError(errorDescription: on
                ? "NordVPN is on, but its auto-reconnect is still off. Disconnect and reconnect it in the NordVPN app."
                : "NordVPN didn't connect. Open the NordVPN app and connect there. You may have no VPN on right now.")
        }
        // Tailscale's own rule may have restarted it before NordVPN took over.
        if control.snapshot().tailscale != .off { control.stopTunnel(.tailscale) }
        guard until(10, { $0.tailscale == .off }), stays(5, { $0.active == .nord }) else {
            throw SwitchError(errorDescription: "The switch to NordVPN didn't settle. Check both VPN apps.")
        }
    }

    /// Both apps have an auto-reconnect rule that undoes any stop from outside. macOS leaves the VPN off when the app itself stops
    /// it, and both do that when they quit. (NordVPN's rule still reads as on afterwards, so don't go by that.) A tunnel can be up while its app is closed; then the app has to open first.
    private func turnBothOff() throws {
        for vpn in VPN.allCases {
            for _ in 0..<2 where !control.snapshot()[vpn].isDown {
                try control.openApp(vpn)
                _ = control.quitApp(vpn)
                _ = until(5) { $0[vpn].isDown }
            }
            guard control.snapshot()[vpn].isDown else {
                throw SwitchError(errorDescription: "\(vpn.title) didn't turn off. Open the \(vpn.title) app and disconnect it there.")
            }
        }
        try quit(VPN.allCases, but: "Both VPNs are off")
        guard stays(5, { $0.bothOff }) else {
            throw SwitchError(errorDescription: "Both VPNs were off, but one came back. Check both VPN apps.")
        }
    }

    private func quit(_ apps: [VPN], but status: String) throws {
        let open = apps.filter { !control.quitApp($0) }.map(\.title)
        if !open.isEmpty { throw SwitchError(errorDescription: "\(status), but \(open.joined(separator: " and ")) didn't quit. \(open.count == 1 ? "Quit it from its own menu" : "Quit them from their own menus").") }
    }

    private func tailscaleOff() {
        try? control.tailscaleDown()
        if !until(5, { $0.tailscale == .off }) { control.stopTunnel(.tailscale) }
    }

    private func until(_ seconds: Double, _ test: (Snapshot) -> Bool) -> Bool {
        for _ in 0..<Int(seconds * 2) {
            if test(control.snapshot()) { return true }
            control.wait(0.5)
        }
        return test(control.snapshot())
    }

    private func stays(_ seconds: Double, _ test: (Snapshot) -> Bool) -> Bool {
        for _ in 0..<Int(seconds * 2) {
            control.wait(0.5)
            if !test(control.snapshot()) { return false }
        }
        return true
    }
}

// MARK: - The real Mac

struct Service { let id: String; let vpn: VPN; let onDemand: Bool }

struct SystemControl: VPNControl {
    static let tailscaleTool = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"

    /// Reads the VPN profiles; NordVPN has one per protocol.
    static func services() -> [Service] {
        guard let prefs = SCPreferencesCreate(nil, "VPNSwitch" as CFString, nil),
              let all = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else { return [] }
        return all.compactMap { service in
            guard let outer = SCNetworkServiceGetInterface(service),
                  let inner = SCNetworkInterfaceGetInterface(outer),
                  let type = SCNetworkInterfaceGetInterfaceType(inner) as String?,
                  let vpn = VPN.allCases.first(where: { $0.bundleID == type }),
                  let id = SCNetworkServiceGetServiceID(service) as String? else { return nil }
            let config = SCNetworkInterfaceGetConfiguration(outer) as? [String: Any]
            return Service(id: id, vpn: vpn, onDemand: (config?["OnDemandEnabled"] as? NSNumber)?.boolValue ?? false)
        }
    }

    static func state(of service: Service) -> TunnelState {
        guard let link = SCNetworkConnectionCreateWithServiceID(nil, service.id as CFString, nil, nil) else { return .missing }
        switch SCNetworkConnectionGetStatus(link) {
        case .disconnected: return .off
        case .connecting, .disconnecting: return .busy
        case .connected:
            let extended = SCNetworkConnectionCopyExtendedStatus(link) as? [String: Any]
            return extended?["IPv4"] == nil ? .idle : .on
        default: return .missing
        }
    }

    static func openApps() -> Set<VPN> {
        Set(VPN.allCases.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty })
    }

    func snapshot() -> Snapshot {
        let services = Self.services()
        func combined(_ vpn: VPN) -> TunnelState {
            let states = services.filter { $0.vpn == vpn }.map(Self.state)
            return [.on, .idle, .busy, .off].first(where: states.contains) ?? .missing
        }
        return Snapshot(nord: combined(.nord), tailscale: combined(.tailscale),
                        nordAutoReconnect: services.contains { $0.vpn == .nord && $0.onDemand })
    }

    // Plain `up` and `down`: any extra flag makes Tailscale re-check every setting. They keep the user's settings as they are.
    func tailscaleUp() throws { try run(Self.tailscaleTool, ["up"], timeout: 25) }
    func tailscaleDown() throws { try run(Self.tailscaleTool, ["down"], timeout: 10) }

    func stopTunnel(_ vpn: VPN) {
        for service in Self.services() where service.vpn == vpn && Self.state(of: service) != .off {
            try? run("/usr/sbin/scutil", ["--nc", "stop", service.id], timeout: 5)
        }
    }

    func nordConnect() throws { try run("/usr/bin/open", ["-g", "nordvpn://connect"], timeout: 10) }

    func openApp(_ vpn: VPN) throws {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: vpn.bundleID).isEmpty else { return }
        try run("/usr/bin/open", ["-g", "-b", vpn.bundleID], timeout: 10)
        wait(5)
    }

    func quitApp(_ vpn: VPN) -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: vpn.bundleID)
        apps.forEach { $0.terminate() }
        // Asks the system directly: `isTerminated` only updates while the main thread is free, and `--use` keeps it busy.
        for _ in 0..<20 {
            if apps.allSatisfy({ kill($0.processIdentifier, 0) != 0 }) { return true }
            wait(0.5)
        }
        return false
    }

    func wait(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func run(_ tool: String, _ arguments: [String], timeout: Double) throws {
        let process = Process(), done = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(["TAILSCALE_BE_CLI": "1"]) { $1 }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        if done.wait(timeout: .now() + timeout) == .timedOut { process.terminate() }
    }
}

// MARK: - Updates

/// Sparkle, with quiet reminders: a daily check that finds an update adds a menu item
/// instead of opening a window over whatever the user is doing.
final class Updates: NSObject, SPUStandardUserDriverDelegate {
    private(set) var ready: String?  // version waiting for the user, if any
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)

    func start() { controller.startUpdater() }

    var automatic: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Also brings up an update that a daily check already found.
    func check() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { ready = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() { ready = nil }
}

// MARK: - Menu bar

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let control: VPNControl
    let demo: Bool
    let updates = Updates()
    let message = Message()
    lazy var hotKeys = HotKeys { [weak self] in self?.start($0, from: .shortcut) }
    lazy var requests = Requests { [weak self] choice, ticket in
        guard let self else { return .failed("VPNSwitch is quitting.") }
        if let current = self.switchingTo { return .failed("VPNSwitch is busy: \(current.progress)") }
        self.start(choice, from: .request(ticket))
        return .started(ticket: ticket)
    }
    var statusItem: NSStatusItem!
    var links: [SCNetworkConnection] = []
    var watched: Set<String> = []
    var openApps: Set<VPN> = []
    var appWatch: NSKeyValueObservation?
    var switchingTo: Choice?

    /// Where a switch was asked for. The menu's own icon says enough; the others get a message on screen.
    enum Source { case menu, shortcut, request(Int32) }

    /// `demo` switches a fake Mac, to try the app without touching a VPN.
    init(demo: Bool) {
        self.demo = demo
        control = demo ? FakeControl(.on, .off, auto: true, pace: 0.3) : SystemControl()
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        refresh()
        // Not the launch and quit notifications: macOS doesn't send those for menu bar apps.
        appWatch = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, SystemControl.openApps() != self.openApps else { return }
                self.refresh()
            }
        }
        hotKeys.update()
        requests.listen(demo: demo)
        if !demo { updates.start() }
    }

    /// macOS calls back on every VPN change, and when apps open or quit, so nothing polls while idle.
    func watch() {
        let ids = Set(SystemControl.services().map(\.id))
        guard ids != watched else { return }
        for link in links { SCNetworkConnectionUnscheduleFromRunLoop(link, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) }
        links = ids.compactMap { id in
            var context = SCNetworkConnectionContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                                     retain: nil, release: nil, copyDescription: nil)
            guard let link = SCNetworkConnectionCreateWithServiceID(nil, id as CFString, { _, _, info in
                guard let info else { return }
                Unmanaged<AppDelegate>.fromOpaque(info).takeUnretainedValue().refresh()
            }, &context) else { return nil }
            SCNetworkConnectionScheduleWithRunLoop(link, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            return link
        }
        watched = ids
    }

    func refresh() {
        watch()
        openApps = SystemControl.openApps()
        let look = Self.look(control.snapshot(), openApps: openApps, switchingTo: switchingTo)
        statusItem?.button?.image = look.icon.menuBarImage(look.lines.joined(separator: ", "), dot: look.dot)
        statusItem?.button?.toolTip = look.lines.joined(separator: "\n")
    }

    /// `lines` go at the top of the menu, one each, to keep it narrow.
    static func look(_ now: Snapshot, openApps: Set<VPN>, switchingTo: Choice?) -> (icon: Shield, dot: Bool, lines: [String]) {
        if let choice = switchingTo { return (.arrows, false, [choice.progress]) }
        // A tunnel can be up while its app is closed. It still uses memory, so it counts as open.
        let bothOpen = VPN.allCases.allSatisfy { openApps.contains($0) || !now[$0].isDown }
        let alsoOpen = bothOpen ? VPN.allCases.filter { now[$0] != .on }.map { "\($0.title) open" } : []
        let on = VPN.allCases.filter { now[$0] == .on }.map { "\($0.title) is on" }
        switch now.active {
        case .nord: return (.lock, bothOpen, [now.nordAutoReconnect ? "NordVPN is on" : "NordVPN is on, auto-reconnect is off"] + alsoOpen)
        case .tailscale: return (.nodes, bothOpen, on + alsoOpen)
        case nil:
            // The "!" already says both are running, so it needs no dot.
            if now.nord == .on { return (.warning, false, on + alsoOpen) }
            if now.nord == .busy || now.tailscale == .busy { return (.arrows, bothOpen, ["A VPN is connecting or disconnecting"] + alsoOpen) }
            if now.tailscale == .on { return (.warning, false, on + alsoOpen) }
            return (.slash, bothOpen, ["No VPN is on"] + alsoOpen)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        let now = control.snapshot()
        menu.removeAllItems()
        for line in Self.look(now, openApps: openApps, switchingTo: switchingTo).lines {
            let header = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
        }
        menu.addItem(.separator())
        for choice in Choice.allCases {
            let item = add(menu, choice.menuTitle, #selector(choose(_:)))
            item.representedObject = choice.rawValue
            if hotKeys.holds(choice) {
                item.keyEquivalent = choice.key.letter
                item.keyEquivalentModifierMask = HotKeys.modifiers
            }
            if let vpn = choice.vpn {
                item.state = now.active == vpn ? .on : now[vpn] == .on || now[vpn] == .idle ? .mixed : .off
                item.isEnabled = switchingTo == nil && now[vpn] != .missing
            } else {
                item.state = now.bothOff ? .on : .off
                item.isEnabled = switchingTo == nil
            }
        }
        menu.addItem(.separator())
        add(menu, "Launch at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        add(menu, "Keyboard Shortcuts", #selector(toggleShortcuts)).state = hotKeys.enabled ? .on : .off
        menu.addItem(.separator())
        // Installing restarts VPNSwitch, so it waits until a switch is done.
        add(menu, updates.ready.map { "Install VPNSwitch \($0)…" } ?? "Check for Updates…", #selector(checkForUpdates)).isEnabled = switchingTo == nil
        add(menu, "Check for Updates Daily", #selector(toggleDailyCheck)).state = updates.automatic ? .on : .off
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit VPNSwitch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @discardableResult
    func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc func choose(_ item: NSMenuItem) {
        guard let choice = (item.representedObject as? String).flatMap(Choice.init) else { return }
        start(choice, from: .menu)
    }

    /// Every switch goes through here, one at a time.
    func start(_ choice: Choice, from source: Source) {
        guard switchingTo == nil else { return }
        switchingTo = choice
        refresh()
        if case .menu = source {} else { message.show(.arrows, choice.progress) }
        DispatchQueue.global(qos: .userInitiated).async { [control] in
            let result = Result { try Switcher(control: control).run(choice) }
            DispatchQueue.main.async { self.finish(choice, from: source, result) }
        }
    }

    private func finish(_ choice: Choice, from source: Source, _ result: Result<Void, Error>) {
        switchingTo = nil
        refresh()
        switch (source, result) {
        case (.shortcut, .success): message.show(choice.icon, choice.done, for: 1.6)
        case (.request(let ticket), .success):
            // Raycast and the terminal show the result themselves.
            message.hide()
            requests.finish(ticket, .done(choice.done))
        case (.request(let ticket), .failure(let error)): requests.finish(ticket, .failed(error.localizedDescription))
        default: break
        }
        // Raycast only says that a command failed, so the reason always shows here.
        if case .failure(let error) = result {
            message.hide()
            // Not from the main queue's own block: that would hold up the next switch until the alert is closed.
            RunLoop.main.perform { self.show(error, choice) }
        }
    }

    func show(_ error: Error, _ choice: Choice) {
        let alert = NSAlert()
        alert.messageText = choice.failure
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc func checkForUpdates() { updates.check() }

    @objc func toggleDailyCheck() { updates.automatic.toggle() }

    @objc func toggleShortcuts() { hotKeys.enabled.toggle() }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSSound.beep() }
    }
}

// MARK: - Self test (VPNSwitch --selftest). Uses a fake Mac; never touches a real VPN.

final class FakeControl: VPNControl {
    var now: Snapshot
    var log: [String] = []
    var tailscaleConnects = true, nordConnects = true, nordComesBack = false, downWorks = true, quits = true, quitStops = true
    var open: Set<VPN> = []
    let pace: Double  // seconds per wait: 0 in tests, more in the demo
    init(_ nord: TunnelState, _ tailscale: TunnelState, auto: Bool, pace: Double = 0) {
        self.pace = pace
        now = Snapshot(nord: nord, tailscale: tailscale, nordAutoReconnect: auto)
    }
    func snapshot() -> Snapshot { now }
    func tailscaleUp() { log.append("up"); if now.tailscale == .off { now.nordAutoReconnect = false }; now.tailscale = tailscaleConnects ? .on : .idle }
    func tailscaleDown() { log.append("down"); if downWorks { now.tailscale = .off } }
    func stopTunnel(_ vpn: VPN) {
        log.append("stop \(vpn.rawValue)")
        if vpn == .tailscale { now.tailscale = .off }
        else if !now.nordAutoReconnect { now.nord = .off }  // macOS undoes the stop while the rule is on
    }
    func nordConnect() { log.append("connect"); if nordConnects { now.nord = .on; now.nordAutoReconnect = true } }
    func openApp(_ vpn: VPN) { if open.insert(vpn).inserted { log.append("open \(vpn.rawValue)") } }
    func quitApp(_ vpn: VPN) -> Bool {
        guard open.contains(vpn) else { return true }
        log.append("quit \(vpn.rawValue)")
        guard quits else { return false }
        open.remove(vpn)
        if quitStops { if vpn == .nord { now.nord = .off } else { now.tailscale = .off } }
        return true
    }
    func wait(_ seconds: Double) { Thread.sleep(forTimeInterval: pace); if nordComesBack && now.nord == .off && (log.contains("stop nord") || log.contains("quit nord")) { now.nord = .on } }
}

func selfTest() -> Int32 {
    var failures = 0
    func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }
    func go(_ fake: FakeControl, _ choice: Choice) -> String? {
        do { try Switcher(control: fake).run(choice); return nil } catch { return error.localizedDescription }
    }

    var f = FakeControl(.on, .off, auto: true)
    check("to Tailscale: succeeds", go(f, .tailscale) == nil && f.now.active == .tailscale)
    check("to Tailscale: starts it before stopping NordVPN", f.log == ["up", "stop nord"])

    f = FakeControl(.on, .off, auto: true); f.tailscaleConnects = false
    check("Tailscale won't connect: reports it", go(f, .tailscale) != nil)
    check("Tailscale won't connect: NordVPN stays on", f.now.nord == .on && f.log == ["up", "down"])
    f = FakeControl(.on, .off, auto: true); f.tailscaleConnects = false; f.downWorks = false
    check("Tailscale won't connect or go down: stops its tunnel", go(f, .tailscale)?.contains("auto-reconnect") == true && f.now.active == .nord)

    f = FakeControl(.on, .idle, auto: true)
    check("both up, NordVPN rule on: restarts Tailscale to drop it", go(f, .tailscale) == nil && f.log == ["stop tailscale", "up", "stop nord"])

    f = FakeControl(.on, .off, auto: true); f.nordComesBack = true
    check("NordVPN comes back: reports it", go(f, .tailscale)?.contains("NordVPN came back") == true)

    f = FakeControl(.off, .on, auto: false)
    check("to NordVPN: succeeds", go(f, .nord) == nil && f.now.active == .nord && f.now.nordAutoReconnect)
    check("to NordVPN: Tailscale off first", f.log == ["down", "connect"])

    f = FakeControl(.off, .on, auto: false); f.downWorks = false
    check("Tailscale ignores down: stops its tunnel", go(f, .nord) == nil && f.log == ["down", "stop tailscale", "connect"])

    f = FakeControl(.off, .off, auto: false)
    check("both off: never runs Tailscale's tool", go(f, .nord) == nil && f.log == ["connect"])

    f = FakeControl(.on, .idle, auto: false)
    check("both up, NordVPN rule lost: repairs", go(f, .nord) == nil && f.now.active == .nord && f.now.nordAutoReconnect)

    f = FakeControl(.off, .on, auto: false); f.nordConnects = false
    check("NordVPN won't connect: reports it", go(f, .nord)?.contains("didn't connect") == true)

    f = FakeControl(.on, .off, auto: true)
    check("already there: does nothing", go(f, .nord) == nil && f.log.isEmpty)
    f = FakeControl(.on, .missing, auto: true)
    check("missing profile: refuses", go(f, .tailscale) != nil && f.log.isEmpty)

    f = FakeControl(.on, .off, auto: true); f.open = [.nord, .tailscale]
    check("to Tailscale: quits NordVPN last", go(f, .tailscale) == nil && f.log == ["up", "stop nord", "quit nord"] && f.open == [.tailscale])
    f = FakeControl(.off, .on, auto: false); f.open = [.nord, .tailscale]
    check("to NordVPN: quits Tailscale last", go(f, .nord) == nil && f.log == ["down", "connect", "quit tailscale"] && f.open == [.nord])
    f = FakeControl(.on, .off, auto: true); f.open = [.nord]; f.tailscaleConnects = false
    check("a failed switch quits nothing", go(f, .tailscale) != nil && f.open == [.nord])
    f = FakeControl(.on, .off, auto: true); f.open = [.nord]; f.quits = false
    check("NordVPN won't quit: reports it", go(f, .tailscale)?.contains("NordVPN didn't quit") == true && f.now.active == .tailscale)

    f = FakeControl(.on, .off, auto: true); f.open = [.nord]
    check("both off from NordVPN: quits it, leaves Tailscale alone", go(f, .off) == nil && f.now.bothOff && f.log == ["quit nord"])
    f = FakeControl(.off, .on, auto: false)
    check("both off from Tailscale with its app closed: opens it to quit it", go(f, .off) == nil && f.now.bothOff && f.log == ["open tailscale", "quit tailscale"])
    f = FakeControl(.on, .idle, auto: true); f.open = [.nord, .tailscale]
    check("both off with both up", go(f, .off) == nil && f.now.bothOff && f.log == ["quit nord", "quit tailscale"])
    f = FakeControl(.off, .off, auto: true)
    check("both already off with NordVPN's rule still on: leaves it", go(f, .off) == nil && f.log.isEmpty)
    f = FakeControl(.off, .off, auto: false); f.open = [.nord, .tailscale]
    check("both already off: just quits the apps", go(f, .off) == nil && f.open.isEmpty && f.log == ["quit nord", "quit tailscale"])
    f = FakeControl(.on, .missing, auto: true); f.open = [.nord]
    check("both off without Tailscale", go(f, .off) == nil && f.now.bothOff)
    f = FakeControl(.on, .off, auto: true); f.open = [.nord]; f.quitStops = false
    check("NordVPN won't turn off: reports it", go(f, .off)?.contains("NordVPN didn't turn off") == true)
    f = FakeControl(.on, .off, auto: true); f.open = [.nord]; f.nordComesBack = true
    check("both off, NordVPN comes back: reports it", go(f, .off) != nil)

    func look(_ name: String, _ nord: TunnelState, _ tailscale: TunnelState, _ open: Set<VPN>, _ icon: Shield, dot: Bool, _ lines: [String]) {
        let look = AppDelegate.look(Snapshot(nord: nord, tailscale: tailscale, nordAutoReconnect: true), openApps: open, switchingTo: nil)
        check("look: \(name)", look.icon == icon && look.dot == dot && look.lines == lines)
    }
    look("Tailscale alone", .off, .on, [.tailscale], .nodes, dot: false, ["Tailscale is on"])
    look("Tailscale on, NordVPN open", .off, .on, [.nord, .tailscale], .nodes, dot: true, ["Tailscale is on", "NordVPN open"])
    look("Tailscale on with its app closed, NordVPN open", .off, .on, [.nord], .nodes, dot: true, ["Tailscale is on", "NordVPN open"])
    look("NordVPN on, Tailscale open", .on, .off, [.nord, .tailscale], .lock, dot: true, ["NordVPN is on", "Tailscale open"])
    look("no VPN, one app open", .off, .off, [.nord], .slash, dot: false, ["No VPN is on"])
    look("no VPN, both apps open", .off, .off, [.nord, .tailscale], .slash, dot: true, ["No VPN is on", "NordVPN open", "Tailscale open"])
    look("both on", .on, .on, [.nord, .tailscale], .warning, dot: false, ["NordVPN is on", "Tailscale is on"])
    look("NordVPN on, Tailscale idle", .on, .idle, [.nord], .warning, dot: false, ["NordVPN is on", "Tailscale open"])
    f = FakeControl(.off, .on, auto: false); f.open = [.nord, .tailscale]
    check("Tailscale already on: picking it just quits NordVPN", go(f, .tailscale) == nil && f.log == ["quit nord"])

    for answer in [Answer.started(ticket: 12), .waiting, .done("Tailscale is on"), .failed("NordVPN didn't connect…"), .failed("")] {
        check("request answer survives the trip: \(answer)", Answer(answer.data) == answer)
    }
    check("request answer: nonsense is refused", Answer(Data()) == nil && Answer(Data("sx".utf8)) == nil && Answer(Data("?".utf8)) == nil)
    var asked: [Choice] = []
    let requests = Requests { choice, ticket in asked.append(choice); return .started(ticket: ticket) }
    check("request: starts the choice", requests.answer(0, Data("off".utf8)) == .started(ticket: 1) && asked == [.off])
    check("request: waits until it's done", requests.answer(1, Data()) == .waiting)
    requests.finish(1, .done("Both are off"))
    check("request: hands over the result once", requests.answer(1, Data()) == .done("Both are off") && requests.answer(1, Data()) == .waiting)
    check("request: refuses an unknown choice", { if case .failed = requests.answer(0, Data("wifi".utf8)) { return asked.count == 1 }; return false }())
    check("shortcuts: one letter each", Set(Choice.allCases.map(\.key.letter)).count == Choice.allCases.count)

    // Argument-domain defaults last only as long as this process, so the user's own setting stays as it is.
    func shortcuts(_ on: Bool) -> [String] {
        UserDefaults.standard.setVolatileDomain(["shortcuts": on], forName: UserDefaults.argumentDomain)
        let app = AppDelegate(demo: true), menu = NSMenu()
        app.hotKeys.update()
        app.menuNeedsUpdate(menu)
        defer { app.hotKeys.release() }
        let keys = menu.items.filter { $0.keyEquivalentModifierMask == HotKeys.modifiers && !$0.keyEquivalent.isEmpty }
        return keys.map { "\($0.title) \($0.keyEquivalent)" } + menu.items.filter { $0.title == "Keyboard Shortcuts" && $0.state == .on }.map(\.title)
    }
    check("menu: shortcuts off shows no keys", shortcuts(false).isEmpty)
    check("menu: shortcuts on shows a key for each choice", shortcuts(true) == ["Use NordVPN n", "Use Tailscale t", "Turn Both Off o", "Keyboard Shortcuts"])

    for icon in Shield.allCases {
        check("icon \(icon.rawValue)", icon.menuBarImage("").tiffRepresentation != nil)
    }
    print(failures == 0 ? "all passed" : "\(failures) failed")
    return failures == 0 ? 0 : 1
}

// MARK: - Entry

let arguments = CommandLine.arguments
let demo = arguments.contains("--demo")  // the real app on a fake Mac; also for `--use`
if arguments.contains("--selftest") { exit(selfTest()) }
if arguments.contains("--status") {
    let now = SystemControl().snapshot()
    print("nordvpn: \(now.nord.rawValue)\ntailscale: \(now.tailscale.rawValue)\nnordvpn auto-reconnect: \(now.nordAutoReconnect ? "on" : "off")")
    print("apps open: \(VPN.allCases.filter(SystemControl.openApps().contains).map(\.title).joined(separator: ", "))")
    exit(0)
}
if let i = arguments.firstIndex(of: "--use") {
    guard i + 1 < arguments.count, let choice = Choice(rawValue: arguments[i + 1]) else { print("usage: --use nord|tailscale|off"); exit(64) }
    switch Requests.ask(choice, demo: demo) {
    case .done(let text): print(text); exit(0)
    case .failed(let text): print(text); exit(1)
    case nil where demo: print("no demo is running"); exit(1)
    default: break  // the menu bar app isn't running, so switch from here
    }
    do { try Switcher(control: SystemControl()).run(choice); print(choice.done); exit(0) }
    catch { print(error.localizedDescription); exit(1) }
}

let app = NSApplication.shared
let delegate = AppDelegate(demo: demo)
app.delegate = delegate
app.run()
