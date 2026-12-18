import AppKit
import ImageCaptureCore
import Quartz
import ScanCore
import SwiftUI

@MainActor
struct MacScannerSession: Identifiable {
    let id = UUID()
    let scanner: MacScannerDevice
    let files: MacScannerFiles
}

struct MacScannerSheet: View {
    let session: MacScannerSession
    let desk: Desk
    @Environment(\.dismiss) private var dismiss
    @State private var progress = 0
    @State private var received = 0
    @State private var pending = Set<URL>()
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(session.scanner.name).font(.headline)
            Text(L("Wähle für mehrere Seiten nach Möglichkeit PDF und scanne ein Dokument pro Auftrag."))
                .foregroundStyle(.secondary)
            MacScannerNativeView(session: session, receive: receive, report: { issue = $0 })
                .frame(minWidth: 650, idealWidth: 750, minHeight: 450, idealHeight: 550)
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            HStack {
                if progress > 0 {
                    ProgressView().controlSize(.small)
                    Text(L("Scan wird übernommen …"))
                } else if received == 1 {
                    Label(L("1 Datei zur Prüfung übernommen"), systemImage: "checkmark.circle")
                } else if received > 1 {
                    Label(L("%lld Dateien zur Prüfung übernommen", received), systemImage: "checkmark.circle")
                }
                Spacer()
                Button(L("Schließen")) { dismiss() }
                    .disabled(progress > 0)
            }
        }
        .padding(20)
    }

    private func receive(_ file: URL) {
        guard pending.insert(file.standardizedFileURL).inserted else { return }
        progress += 1
        let files = session.files
        Task { @MainActor in
            defer {
                progress -= 1
                pending.remove(file.standardizedFileURL)
            }
            do {
                let intake = try await files.prepare(file)
                guard !desk.knownStamps.contains(intake.stamp) else { return }
                try desk.enqueue(intake, fromScanner: true)
                received += 1
            } catch {
                issue = error.localizedDescription
            }
        }
    }
}

private struct MacScannerNativeView: NSViewRepresentable {
    let session: MacScannerSession
    let receive: (URL) -> Void
    let report: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(receive: receive, report: report)
    }

    func makeNSView(context: Context) -> IKScannerDeviceView {
        let view = IKScannerDeviceView(frame: .zero)
        context.coordinator.viewID = ObjectIdentifier(view)
        view.delegate = context.coordinator
        view.transferMode = .fileBased
        view.downloadsDirectory = session.files.directory
        view.displaysDownloadsDirectoryControl = false
        view.displaysPostProcessApplicationControl = false
        view.postProcessApplication = nil
        view.documentName = "Scan"
        view.scanControlLabel = L("Scannen")
        view.hasDisplayModeSimple = true
        view.hasDisplayModeAdvanced = true
        view.mode = .advanced
        view.scannerDevice = session.scanner.device
        return view
    }

    func updateNSView(_ view: IKScannerDeviceView, context: Context) {}

    static func dismantleNSView(_ view: IKScannerDeviceView, coordinator: Coordinator) {
        coordinator.viewID = nil
        view.delegate = nil
        view.scannerDevice = nil
    }

    @MainActor
    final class Coordinator: NSObject, IKScannerDeviceViewDelegate {
        var viewID: ObjectIdentifier?
        private let receive: (URL) -> Void
        private let report: (String) -> Void

        init(receive: @escaping (URL) -> Void, report: @escaping (String) -> Void) {
            self.receive = receive
            self.report = report
        }

        nonisolated func scannerDeviceView(_ scannerDeviceView: IKScannerDeviceView!, didScanTo url: URL!, error: (any Error)!) {
            let identifier = scannerDeviceView.map { ObjectIdentifier($0) }
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, let identifier, viewID == identifier else { return }
                guard !failed, let url else {
                    report(L("Der Scanner konnte keine Datei liefern."))
                    return
                }
                receive(url)
            }
        }

        nonisolated func scannerDeviceView(_ scannerDeviceView: IKScannerDeviceView!, didEncounterError error: (any Error)!) {
            let identifier = scannerDeviceView.map { ObjectIdentifier($0) }
            Task { @MainActor [weak self] in
                guard let self, let identifier, viewID == identifier else { return }
                report(L("Der Scanner meldet einen Fehler. Prüfe das Gerät und versuche es erneut."))
            }
        }
    }
}
