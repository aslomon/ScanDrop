import Foundation
import IOKit
import Network
import Observation
import ScanCore

struct DiscoveredScanner: Identifiable {
    let id: String
    let name: String
    let transport: String
}

@MainActor @Observable
final class ScannerDiscovery {
    private(set) var registrations: [RegisteredScanSnap] = []
    private var usb: [UInt64: DiscoveredScanner] = [:]
    private var services: [String: Set<String>] = [:]
    private var unavailable: Set<String> = []
    private var usbFailed = false
    @ObservationIgnored private var browsers: [String: NWBrowser] = [:]
    @ObservationIgnored private var monitor: USBScannerMonitor?

    var devices: [DiscoveredScanner] {
        let names = services.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        let network = names.sorted().prefix(64).map {
            DiscoveredScanner(id: "bonjour-\($0)", name: $0, transport: L("Bonjour · ungeprüft"))
        }
        return usb.values.sorted { $0.id < $1.id } + network
    }

    var message: String? {
        var notices: [String] = []
        if usbFailed { notices.append(L("USB-Erkennung nicht verfügbar.")) }
        if !unavailable.isEmpty {
            notices.append(L("Bonjour-Suche eingeschränkt. Prüfe die Verbindung und die Freigabe für „Lokales Netzwerk“."))
        }
        return notices.isEmpty ? nil : notices.joined(separator: " ")
    }

    func start(includeNetwork: Bool) {
        stop()
        refreshRegistrations()
        monitor = USBScannerMonitor { [weak self] identifier, scanner in
            self?.usb[identifier] = scanner
        }
        usbFailed = monitor == nil
        if usbFailed { usb.removeAll() }
        guard includeNetwork else { return }
        for type in ["_uscan._tcp", "_uscans._tcp", "_scanner._tcp"] {
            browse(type)
        }
    }

    func refreshRegistrations() {
        registrations = RegisteredScanSnap.load()
    }

    func stop() {
        monitor = nil
        for browser in browsers.values { browser.cancel() }
        browsers.removeAll()
        services.removeAll()
        unavailable.removeAll()
        usb.removeAll()
        usbFailed = false
    }

    isolated deinit {
        for browser in browsers.values { browser.cancel() }
    }

    private func browse(_ type: String) {
        let browser = NWBrowser(for: .bonjour(type: type, domain: "local."), using: .tcp)
        browsers[type] = browser
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browsers[type] === browser, !self.unavailable.contains(type) else { return }
                self.services[type] = Set(
                    results.lazy.compactMap { result -> String? in
                        guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                        return displayName(name)
                    }.prefix(64))
            }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browsers[type] === browser else { return }
                switch state {
                case .waiting, .failed:
                    self.unavailable.insert(type)
                    self.services[type] = nil
                case .ready: self.unavailable.remove(type)
                default: break
                }
            }
        }
        browser.start(queue: .main)
    }
}

private func displayName(_ raw: String) -> String? {
    let clean = raw.unicodeScalars.prefix(96).filter {
        !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
    }
    let name = ScannerProfile.clean(String(String.UnicodeScalarView(clean)))
    return name.isEmpty ? nil : name
}

@MainActor
private final class USBScannerMonitor {
    // Route main-queue callbacks by live iterator without storing object pointers in C.
    private static var handlers: [io_iterator_t: () -> Void] = [:]
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let update: (UInt64, DiscoveredScanner?) -> Void

    init?(update: @escaping (UInt64, DiscoveredScanner?) -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        self.update = update
        IONotificationPortSetDispatchQueue(port, .main)
        guard observe(kIOTerminatedNotification, removed: true),
            observe(kIOFirstMatchNotification, removed: false)
        else { return nil }
    }

    isolated deinit {
        for iterator in iterators {
            Self.handlers[iterator] = nil
            IOObjectRelease(iterator)
        }
        IONotificationPortDestroy(port)
    }

    private func observe(_ event: String, removed: Bool) -> Bool {
        guard let match = IOServiceMatching("IOUSBHostDevice") else { return false }
        var iterator: io_iterator_t = 0
        let status = IOServiceAddMatchingNotification(
            port, event, match,
            { _, token in
                MainActor.assumeIsolated { USBScannerMonitor.handlers[token]?() }
            }, nil, &iterator)
        guard status == KERN_SUCCESS else { return false }
        iterators.append(iterator)
        Self.handlers[iterator] = { [weak self] in self?.drain(iterator, removed: removed) }
        drain(iterator, removed: removed)
        return true
    }

    private func drain(_ iterator: io_iterator_t, removed: Bool) {
        while true {
            let device = IOIteratorNext(iterator)
            guard device != IO_OBJECT_NULL else { return }
            defer { IOObjectRelease(device) }
            var identifier: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(device, &identifier) == KERN_SUCCESS else { continue }
            if removed {
                update(identifier, nil)
            } else if let name = scannerName(device) {
                update(identifier, DiscoveredScanner(id: "usb-\(identifier)", name: name, transport: "USB"))
            }
        }
    }

    private func scannerName(_ device: io_object_t) -> String? {
        let key = "USB Product Name" as CFString
        guard let property = IORegistryEntryCreateCFProperty(device, key, nil, 0),
            let raw = property.takeRetainedValue() as? String, let name = displayName(raw)
        else { return nil }
        guard
            ScanSnapCatalog.model(in: name) != nil || ScannerBrands.looksLikeScanner(name)
                || name.localizedCaseInsensitiveContains("ScanSnap")
                || name.localizedCaseInsensitiveContains("document scanner")
                || name.localizedCaseInsensitiveContains("flatbed scanner")
        else { return nil }
        return name
    }
}
