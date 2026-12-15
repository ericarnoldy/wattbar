import AppKit
import IOKit
import IOKit.ps
import ServiceManagement

/// Which number the menu bar shows while plugged in.
enum Mode: String, CaseIterable {
    case powerIn, battery, adapter

    var label: String {
        switch self {
        case .powerIn: return "Power from Charger"
        case .battery: return "Battery Charge Rate"
        case .adapter: return "Charger Rating"
        }
    }
}

/// One snapshot of the power numbers, all in watts.
struct Reading {
    var pluggedIn = false
    var adapterName: String?
    var adapterWatts: Double?  // the most the charger can supply
    var powerIn: Double?       // what the Mac is drawing from it right now
    var systemLoad: Double?    // what the Mac itself is using
    var battery = 0.0          // into (+) or out of (-) the battery
    var percent: Int?

    /// Menu bar text. On battery there is no charger, so it shows the drain as a negative number.
    /// Right after unplugging, the battery still reports its old charging figure for a few
    /// seconds; that shows as "…" rather than a wrong number.
    func title(_ mode: Mode) -> String {
        guard pluggedIn else { return battery < 0 ? Self.short(battery) : "…" }
        switch mode {
        case .powerIn: return Self.short(powerIn ?? adapterWatts ?? 0)
        case .battery: return Self.short(battery)
        case .adapter: return Self.short(adapterWatts ?? 0)
        }
    }

    /// Lines for the top of the dropdown menu.
    var details: [String] {
        let pct = percent.map { " · \($0)%" } ?? ""
        guard pluggedIn else {
            return ["On battery\(pct)", "Battery drain: " + (battery < 0 ? Self.long(-battery) : "updating…")]
        }
        var lines = [(adapterName ?? "Charger") + (adapterWatts.map { " · \(Int($0)) W max" } ?? "")]
        if let powerIn { lines.append("From charger: \(Self.long(powerIn))") }
        lines.append(battery >= 0
            ? "Into battery: \(Self.long(battery))\(pct)"
            : "From battery: \(Self.long(-battery))\(pct)")
        if let systemLoad { lines.append("Mac is using: \(Self.long(systemLoad))") }
        return lines
    }

    static func short(_ watts: Double) -> String { "\(Int(watts.rounded()))w" }
    static func long(_ watts: Double) -> String { String(format: "%.1f W", watts) }
}

/// Reads the battery's entry in the I/O Registry (the same data `ioreg -rc AppleSmartBattery` prints).
func readPower() -> Reading? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }

    var cf: Unmanaged<CFMutableDictionary>?
    guard IORegistryEntryCreateCFProperties(service, &cf, kCFAllocatorDefault, 0) == KERN_SUCCESS,
          let props = (cf?.takeRetainedValue() as NSDictionary?) as? [String: Any] else { return nil }

    // Read as signed: a discharging battery reports negative current.
    func number(_ dict: [String: Any], _ key: String) -> Double? {
        (dict[key] as? NSNumber).map { Double($0.int64Value) }
    }
    let adapter = props["AdapterDetails"] as? [String: Any] ?? [:]
    let telemetry = props["PowerTelemetryData"] as? [String: Any] ?? [:]

    var reading = Reading()
    reading.pluggedIn = props["ExternalConnected"] as? Bool ?? false
    reading.adapterName = adapter["Name"] as? String
    reading.adapterWatts = number(adapter, "Watts")
    reading.powerIn = number(telemetry, "SystemPowerIn").map { $0 / 1000 }    // milliwatts
    reading.systemLoad = number(telemetry, "SystemLoad").map { $0 / 1000 }    // milliwatts
    if let millivolts = number(props, "Voltage"), let milliamps = number(props, "Amperage") {
        reading.battery = millivolts * milliamps / 1_000_000
    }
    reading.percent = number(props, "CurrentCapacity").map { Int($0) }
    return reading
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private let detailItems = (0..<4).map { _ in NSMenuItem() }
    private var modeItems: [NSMenuItem] = []
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")

    private var mode: Mode {
        get { Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .powerIn }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "mode") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "WattBar"  // macOS remembers where you drag it
        item.button?.font = .monospacedDigitSystemFont(
            ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)

        let menu = NSMenu()
        menu.delegate = self
        detailItems.forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Show in Menu Bar"))
        for mode in Mode.allCases {
            let modeItem = NSMenuItem(title: mode.label, action: #selector(pickMode), keyEquivalent: "")
            modeItem.target = self
            modeItem.representedObject = mode.rawValue
            modeItems.append(modeItem)
            menu.addItem(modeItem)
        }
        menu.addItem(.separator())
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Quit WattBar", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
        item.menu = menu

        refresh()

        // The readings only change every so often, so a slow poll is plenty.
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)

        // Update right away when the charger is plugged in or pulled.
        let source = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.refresh() }
        }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    @objc func refresh() {
        guard let reading = readPower() else {
            item.button?.title = "–w"
            detailItems.enumerated().forEach { $1.title = "No battery found"; $1.isHidden = $0 > 0 }
            return
        }
        item.button?.title = reading.title(mode)
        let lines = reading.details
        for (index, detailItem) in detailItems.enumerated() {
            detailItem.isHidden = index >= lines.count
            if index < lines.count { detailItem.title = lines[index] }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        for modeItem in modeItems {
            modeItem.state = modeItem.representedObject as? String == mode.rawValue ? .on : .off
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func pickMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let picked = Mode(rawValue: raw) else { return }
        mode = picked
        refresh()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// `WattBar --print` shows the current reading in the terminal and exits.
if CommandLine.arguments.contains("--print") {
    guard let reading = readPower() else {
        print("No battery found")
        exit(1)
    }
    print(Mode.allCases.map { "\($0.rawValue): \(reading.title($0))" }.joined(separator: "  "))
    reading.details.forEach { print($0) }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
app.run()
