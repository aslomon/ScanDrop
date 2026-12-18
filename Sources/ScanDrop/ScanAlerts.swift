import AppKit
import ScanCore
import SwiftUI
import UserNotifications

enum ScanAlertStyle: String, Codable, CaseIterable {
    case interactive, system, off

    var title: String {
        switch self {
        case .interactive: L("Schnellablage oben rechts")
        case .system: L("macOS-Mitteilung")
        case .off: L("Aus")
        }
    }
}

struct AlertPreferences: View {
    let desk: Desk
    var body: some View {
        Picker(
            L("Bei neuen Scans"),
            selection: Binding(
                get: { desk.preferences.alertStyle ?? .interactive },
                set: { value in
                    desk.change { $0.alertStyle = value }
                    desk.alerts.clear()
                }
            )
        ) {
            ForEach(ScanAlertStyle.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if desk.preferences.alertStyle ?? .interactive == .interactive {
            Toggle(
                L("Seitenvorschau bei neuen Scans"),
                isOn: Binding(
                    get: { desk.preferences.showAlertPreview != false },
                    set: { value in desk.change { $0.showAlertPreview = value } }
                )
            )
        }
        if desk.nextReview != nil {
            Button(L("Schnellablage anzeigen")) { desk.alerts.presentPending(desk: desk) }
        }
    }
}

private final class QuickFilingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onArrow: ((Bool) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, isKeyWindow, let onArrow,
            event.modifierFlags.intersection([.command, .shift, .control, .option]).isEmpty,
            event.keyCode == 123 || event.keyCode == 124
        {
            if !event.isARepeat { onArrow(event.keyCode == 124) }
            return
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        onArrow = nil
        super.resignKey()
    }
}

@MainActor
final class ScanAlerts: NSObject, UNUserNotificationCenterDelegate {
    private weak var desk: Desk?
    private var panel: QuickFilingPanel?
    private var activeID: String?
    private var waiting: [String] = []
    private var browsingPending = false
    private var timeout: Task<Void, Never>?

    func connect(_ desk: Desk) {
        self.desk = desk
        UNUserNotificationCenter.current().delegate = self
    }

    func arrival(_ item: Receipt, desk: Desk) async {
        guard desk.notificationsEnabled else { return }
        switch desk.preferences.alertStyle ?? .interactive {
        case .interactive: present(item, desk: desk)
        case .off: return
        case .system:
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .authorized, desk.preferences.alertStyle == .system
            else { return }
            let content = UNMutableNotificationContent()
            content.title = "ScanDrop"
            content.body = item.alertTitle
            content.threadIdentifier = "scans"
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: nil)
            do { try await center.add(request) } catch { desk.error = error.localizedDescription }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list] }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let id = response.notification.request.identifier
        await open(id)
    }

    func open(_ id: String) {
        guard let desk, let receipt = receipt(id) else { return }
        if let original = receipt.repeatOf, let first = self.receipt(original) {
            desk.openReceipt(first)
        } else {
            desk.openReceipt(receipt)
        }
        desk.showReceiptRequest = UUID()
        dismiss(id)
    }

    private func receipt(_ id: String) -> Receipt? {
        desk?.items.first(where: { $0.id == id }) ?? desk?.repeats.first(where: { $0.id == id })
    }

    func present(_ item: Receipt, desk: Desk) {
        guard activeID != item.id, !waiting.contains(item.id) else { return }
        if activeID != nil {
            if waiting.count < 20 { waiting.append(item.id) }
            return
        }
        show(item, desk: desk)
    }

    func presentPending(desk: Desk) {
        let pending = desk.items.filter(\.isPending).sorted { $0.received < $1.received }.map(\.id)
        guard !pending.isEmpty else { return }
        if let activeID, pending.contains(activeID) {
            browsingPending = true
            waiting = pending.filter { $0 != activeID }
            hold(activeID)
            panel?.orderFrontRegardless()
        } else {
            clear()
            browsingPending = true
            waiting = pending
            showNext(desk: desk)
        }
    }

    func hold(_ id: String) {
        if activeID == id { timeout?.cancel() }
    }

    func focus(_ id: String, onArrow: @escaping (Bool) -> Void) {
        guard activeID == id else { return }
        hold(id)
        panel?.makeKey()
        panel?.onArrow = onArrow
    }

    func clear() {
        waiting.removeAll()
        browsingPending = false
        closePanel()
    }

    func dismiss(_ id: String) {
        guard activeID == id else { return }
        closePanel()
        if let desk { showNext(desk: desk) }
    }

    private func show(_ item: Receipt, desk: Desk) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let box = QuickFilingPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        box.isReleasedWhenClosed = false
        box.title = "ScanDrop"
        box.isOpaque = false
        box.backgroundColor = .clear
        box.hasShadow = true
        box.level = .floating
        box.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
        box.hidesOnDeactivate = false
        box.becomesKeyOnlyIfNeeded = true
        box.contentView = NSHostingView(
            rootView: QuickFiling(desk: desk, arrival: item, openedFromMenu: browsingPending).tint(Color.scan))
        let width = QuickFiling.panelWidth
        let height = QuickFiling.panelHeight
        let visible = screen.visibleFrame
        box.setFrame(
            NSRect(x: visible.maxX - width - 16, y: visible.maxY - height - 16, width: width, height: height), display: true)
        panel = box
        activeID = item.id
        box.orderFrontRegardless()
        if !browsingPending { scheduleDismissal(item.id) }
    }

    private func scheduleDismissal(_ id: String) {
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.dismiss(id)
        }
    }

    private func closePanel() {
        timeout?.cancel()
        timeout = nil
        activeID = nil
        panel?.onArrow = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    private func showNext(desk: Desk) {
        while !waiting.isEmpty {
            guard let item = receipt(waiting.removeFirst()), !browsingPending || item.isPending else { continue }
            show(item, desk: desk)
            return
        }
        browsingPending = false
    }
}

extension Receipt {
    var alertTitle: String {
        if repeatOf != nil { return L("Duplikat erkannt · keine zweite Ablage") }
        if stage == .filed { return L("Scan abgelegt") }
        if stage == .failed { return L("Scan konnte nicht verarbeitet werden") }
        if suspectedRepeat { return L("Mögliches Duplikat") }
        return pages == 1 ? L("Neuer Scan · 1 Seite") : L("Neuer Scan · %lld Seiten", pages)
    }
}
