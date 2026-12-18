import ScanCore
import SwiftUI

extension ScanMode {
    var title: String {
        switch self {
        case .documents: L("Dokumente")
        case .finePrint: L("Kleindruck")
        case .numbered: L("Nummeriert")
        }
    }

    var guidance: String {
        switch self {
        case .documents:
            L("Behält die Reihenfolge der PDF bei.")
        case .finePrint:
            L("Die Texterkennung prüft kleine Schrift mit höherer Auflösung. Die Reihenfolge bleibt erhalten.")
        case .numbered:
            L(
                "Sortiert mehrseitige PDFs bei vollständiger, eindeutiger Nummerierung wie „Seite 1 von 6“. Bei unklarer Nummerierung prüfst du die Originalreihenfolge vor dem Ablegen."
            )
        }
    }
}

struct ScanModePicker: View {
    let desk: Desk

    var body: some View {
        Picker(
            L("Scanart"),
            selection: Binding(
                get: { desk.preferences.scanMode ?? .documents },
                set: { mode in desk.change { $0.scanMode = mode } }
            )
        ) {
            ForEach(ScanMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.menu)
    }
}

struct ModeSettings: View {
    let desk: Desk
    let isScanSnap: Bool

    var body: some View {
        Section {
            ScanModePicker(desk: desk)
        } header: {
            Text(L("Verarbeitung neuer PDFs"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text((desk.preferences.scanMode ?? .documents).guidance)
                Text(
                    L(
                        "ScanDrop übernimmt vorhandenen PDF-Text und nutzt sonst lokale OCR. Alle gelieferten Seiten bleiben erhalten."
                    )
                )
                if isScanSnap {
                    Text(L("Am Scanner PDF, Duplex und „Am besten“ wählen. Leere Seiten behalten."))
                }
            }
        }
    }
}
