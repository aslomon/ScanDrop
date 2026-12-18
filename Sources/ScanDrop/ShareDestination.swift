import Darwin
import ScanCore
import SwiftUI

extension Desk {
    func copyDestination(_ value: String) {
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        if !board.setString(value, forType: .string) { error = L("Die Adresse konnte nicht kopiert werden.") }
    }
}

extension ShareRecord {
    func addresses(for model: String) -> [String] {
        guard smbShared == 1, smbReadOnly == 0, smbGuestAccess == 0,
            smbSealed == 0 || !model.hasPrefix("ScanSnap iX1600"),
            !smbName.isEmpty, smbName != ".", smbName != "..", smbName.utf8.count <= 255,
            smbName.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\"))) == nil
        else { return [] }
        return Self.addresses().compactMap { address in
            var parts = URLComponents()
            parts.scheme = "smb"
            parts.host = address
            parts.path = "/" + smbName
            return parts.string
        }
    }

    private static func addresses() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var result = Set<String>()
        var node: UnsafeMutablePointer<ifaddrs>? = head
        while let current = node {
            let item = current.pointee
            node = item.ifa_next
            guard let pointer = item.ifa_addr, pointer.pointee.sa_family == AF_INET,
                item.ifa_flags & UInt32(IFF_UP) != 0,
                String(cString: item.ifa_name).hasPrefix("en")
            else { continue }
            let value = UnsafeRawPointer(pointer).loadUnaligned(as: sockaddr_in.self).sin_addr.s_addr.bigEndian
            let octets = [24, 16, 8, 0].map { Int((value >> $0) & 255) }
            guard
                octets[0] == 10 || (octets[0] == 192 && octets[1] == 168)
                    || (octets[0] == 172 && (16...31).contains(octets[1]))
            else { continue }
            result.insert(octets.map(String.init).joined(separator: "."))
        }
        return Array(result.sorted().prefix(8))
    }
}

struct ShareCheck: View {
    let inbox: URL
    let model: String
    @Environment(\.scenePhase) private var phase
    @State private var status = L("Prüfe lokale Freigaben …")
    @State private var addresses: [String] = []
    @State private var copied: String?
    @State private var revision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(status, systemImage: "network").foregroundStyle(.secondary)
            ForEach(addresses, id: \.self) { address in
                HStack {
                    Text(address).textSelection(.enabled).font(.body.monospaced())
                    Spacer()
                    Button(copied == address ? L("Kopiert") : L("Kopieren")) {
                        let board = NSPasteboard.general
                        board.prepareForNewContents(with: .currentHostOnly)
                        if board.setString(address, forType: .string) {
                            copied = address
                        } else {
                            copied = nil; status = L("Adresse konnte nicht kopiert werden.")
                        }
                    }
                }
            }
            Button(L("Freigabe erneut prüfen")) { revision += 1 }.buttonStyle(.link)
        }
        .onChange(of: phase) { if phase == .active { revision += 1 } }
        .task(id: revision) { await refresh() }
    }

    private func refresh() async {
        addresses = []
        copied = nil
        let folder = inbox
        let selected = model
        do {
            let (share, paths) = try await Task.detached(priority: .utility) {
                let info = try ShareRecord.lookup(folder)
                return (info, info?.addresses(for: selected) ?? [])
            }.value
            guard !Task.isCancelled else { return }
            addresses = paths
            status = share?.status(for: model) ?? L("Für diesen Eingang ist keine SMB-Freigabe eingetragen.")
        } catch {
            if !Task.isCancelled { status = L("Die lokalen Freigaben konnten nicht geprüft werden.") }
        }
    }
}
