import AppKit
import ImageCaptureCore
import ScanCore
import SwiftUI

struct MacScannerSection: View {
    let desk: Desk
    let discovery: MacScannerDiscovery
    @State private var session: MacScannerSession?
    @State private var issue: String?

    private var imageCapture: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Image_Capture")
    }

    var body: some View {
        Section(L("Mit dem Mac scannen")) {
            if discovery.scanners.isEmpty && discovery.issue == nil {
                Text(L("Kein Scanner über „Digitale Bilder“ gefunden. Geräte mit Ordnerprofil können weiter PDFs senden."))
                    .foregroundStyle(.secondary)
            }
            ForEach(discovery.scanners) { scanner in
                LabeledContent {
                    Button(L("Scannen …")) { open(scanner) }
                        .accessibilityLabel(L("Mit %@ scannen", scanner.name))
                } label: {
                    Label(scanner.name, systemImage: "scanner")
                        .lineLimit(2)
                }
            }
            if let imageCapture {
                Button(L("Digitale Bilder öffnen")) { openImageCapture(imageCapture) }
            }
            if let issue = issue ?? discovery.issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .sheet(item: $session) { presented in
            MacScannerSheet(session: presented, desk: desk)
        }
    }

    private func open(_ scanner: MacScannerDevice) {
        guard discovery.scanners.contains(where: { $0.id == scanner.id }) else {
            issue = L("macOS meldet diesen Scanner nicht mehr.")
            return
        }
        do {
            let files = try MacScannerFiles(root: desk.store.root, inbox: desk.preferences.inbox)
            issue = nil
            session = MacScannerSession(scanner: scanner, files: files)
        } catch {
            issue = error.localizedDescription
        }
    }

    private func openImageCapture(_ url: URL) {
        issue = nil
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil else { return }
            Task { @MainActor in issue = L("Digitale Bilder konnte nicht geöffnet werden.") }
        }
    }
}

@MainActor
struct MacScannerDevice: Identifiable {
    let device: ICScannerDevice
    let id: ObjectIdentifier
    let name: String
}

@MainActor @Observable
final class MacScannerDiscovery: NSObject, ICDeviceBrowserDelegate {
    private var browser: ICDeviceBrowser?
    private var locations = ICDeviceLocationTypeMask.local.rawValue
    private(set) var scanners: [MacScannerDevice] = []
    private(set) var issue: String?

    func start(includeNetwork: Bool) {
        stop()
        if includeNetwork {
            locations |= ICDeviceLocationTypeMask.bonjour.rawValue | ICDeviceLocationTypeMask.shared.rawValue
        }
        guard let mask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.scanner.rawValue | locations) else {
            issue = L("Die macOS-Scannersuche konnte nicht gestartet werden.")
            return
        }
        let browser = ICDeviceBrowser()
        browser.browsedDeviceTypeMask = mask
        browser.delegate = self
        self.browser = browser
        browser.start()
    }

    func stop() {
        browser?.delegate = nil
        browser?.stop()
        browser = nil
        scanners = []
        issue = nil
        locations = ICDeviceLocationTypeMask.local.rawValue
    }

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        scheduleRefresh(ObjectIdentifier(browser))
    }

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        scheduleRefresh(ObjectIdentifier(browser))
    }

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, deviceDidChangeName device: ICDevice) {
        scheduleRefresh(ObjectIdentifier(browser))
    }

    nonisolated func deviceBrowserDidEnumerateLocalDevices(_ browser: ICDeviceBrowser) {
        scheduleRefresh(ObjectIdentifier(browser))
    }

    private nonisolated func scheduleRefresh(_ identifier: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, let browser, ObjectIdentifier(browser) == identifier else { return }
            scanners = (browser.devices ?? []).compactMap { device in
                guard device.type.rawValue & locations != 0, let scanner = device as? ICScannerDevice else { return nil }
                let name = ScannerProfile.clean(scanner.name ?? "")
                return MacScannerDevice(
                    device: scanner, id: ObjectIdentifier(scanner),
                    name: name.isEmpty ? L("Scanner") : String(name.prefix(96)))
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}
