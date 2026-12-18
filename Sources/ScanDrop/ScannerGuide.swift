import ScanCore
import SwiftUI

extension ScannerProfile {
    var setupSummary: String {
        if direct { return L("Direkt per WLAN in einen Netzwerkordner · einmal in ScanSnap Home einrichten") }
        if home { return L("Über ScanSnap Home · der Empfangsdienst muss auf dem Mac laufen") }
        if isSnap { return L("PDF aus einer kompatiblen Scan-Software übernehmen. Prüfe die Treiber für dein System.") }
        return L("Mit macOS scannen, wenn das Gerät dort verfügbar ist, oder PDFs aus der Herstellersoftware übernehmen.")
    }
}

struct ScannerGuide: View {
    let desk: Desk
    let profile: ScannerProfile
    @Binding var expanded: Bool

    private var inbox: URL { desk.preferences.inbox }
    private var local: Bool { inbox.path == desk.localInbox.path }
    private var home: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.fujitsu.pfu.ScanSnapHome") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(profile.setupSummary)
            if profile.direct && !local {
                ShareCheck(inbox: inbox, model: profile.model).id(inbox)
            }
            Button(L("Einrichtung und Hilfe"), systemImage: expanded ? "chevron.down" : "chevron.right") {
                expanded.toggle()
            }.buttonStyle(.link)
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    if profile.direct { directInstructions }
                    if profile.home { homeInstructions } else { otherInstructions }
                    if let support = ScannerBrands.supportURL(for: profile.brand) {
                        Link(L("Zur Herstellerseite"), destination: support)
                    }
                }.padding(.vertical, 8)
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var directInstructions: some View {
        Text(
            L(
                "1. Scanner und Mac ins gleiche Netz bringen. Nur den separaten Eingang für das Scannerkonto freigeben. Niemals das Archiv freigeben."
            )
        )
        if local {
            Label(
                L("Aktuell ist der private Mac-Eingang ausgewählt. Wähle unten den separaten WLAN-Eingang."), systemImage: "lock")
        }
        Text(
            L(
                "2. In ScanSnap Home „Profile hinzufügen“ → „Praktische Tipps“ → „Scan in Netzwerkordner“. Gib die SMB-Adresse und das Scannerkonto ein."
            )
        )
        Text(
            L(
                "3. PDF, Duplex, „Am besten“ und niedrige Kompression wählen. Leere Seiten behalten. Profil am Scanner auswählen und den Eingang testen."
            )
        )
        if profile.model.hasPrefix("ScanSnap iX1600") {
            Label(
                L("Der iX1600 verschlüsselt SMB nicht. Nur im vertrauenswürdigen Netz verwenden."),
                systemImage: "exclamationmark.triangle")
        }
        if let url = URL(
            string: "https://www.pfu.ricoh.com/imaging/downloads/manual/scansnap_help/de/pc/topic/ope_scan_nwfolder.html")
        {
            Link(L("Anleitung zum Netzwerkordner"), destination: url)
        }
    }

    @ViewBuilder private var homeInstructions: some View {
        Text(profile.direct ? L("Alternative über den Mac") : L("Mac-Profil einrichten")).fontWeight(.medium)
        Text(
            L(
                "In ScanSnap Home den Scanner verbinden. Im Profil „Mac (Scan zu Datei)“ auswählen, PDF einstellen und den privaten ScanDrop-Eingang als Speicherort wählen."
            )
        )
        if !local {
            Text(
                L(
                    "Für dieses Profil zuerst zum privaten Mac-Eingang wechseln. Alle ausgewählten Modelle teilen sich einen überwachten Eingang."
                )
            )
        }
        if profile.model == "ScanSnap iX110" { Text(L("Prüfe, ob ScanSnap Home 4.2 oder neuer für dein Modell verfügbar ist.")) }
        if let home {
            Button(L("ScanSnap Home öffnen")) {
                if !NSWorkspace.shared.open(home) { desk.error = L("ScanSnap Home konnte nicht geöffnet werden.") }
            }
        } else {
            Text(L("ScanSnap Home ist auf diesem Mac nicht installiert.")).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var otherInstructions: some View {
        if profile.isSnap {
            Text(
                L(
                    "Bei älteren Geräten die PDF auf einem unterstützten Computer erzeugen und in den ScanDrop-Eingang übertragen. Für dieses Modell ist kein aktuelles Mac-Profil bestätigt."
                )
            )
        } else {
            Text(ScannerBrands.guidance(for: profile.brand))
            if !local {
                Text(L("Falls dein Modell „Scan an Netzwerkordner“ unterstützt, prüfe die SMB-Einstellungen im Gerätehandbuch."))
                ShareCheck(inbox: inbox, model: profile.model).id(inbox)
            }
        }
        if !local { Text(L("In den freigegebenen Eingang geschriebene Dateien können für das Scannerkonto sichtbar bleiben.")) }
    }
}
