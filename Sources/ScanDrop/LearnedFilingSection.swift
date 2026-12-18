import ScanCore
import SwiftUI

struct LearnedFilingSection: View {
    let desk: Desk

    var body: some View {
        Section {
            Toggle(L("Ähnliche Scans automatisch ablegen"), isOn: enabled)
            Text(
                exampleCount == 0
                    ? L("Noch keine bestätigten Beispiele")
                    : L("Bestätigte Beispiele: %lld", exampleCount)
            )
            .foregroundStyle(.secondary)
            if exampleCount > LearnedFiling.maximumExamples {
                Text(
                    L(
                        "Mehr als %lld Beispiele. Neue Scans warten auf Prüfung, sofern keine Ablageregel passt.",
                        LearnedFiling.maximumExamples)
                )
                .foregroundStyle(.secondary)
            }
        } header: {
            Text(L("Aus bestätigten Zuordnungen lernen"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    L(
                        "Ein gemerktes Beispiel kann schon einen Ordner vorschlagen. Für die automatische Ablage müssen die ersten Seiten von mindestens zwei bestätigten Beispielen aus demselben Ordner eindeutig passen."
                    ))
                Text(
                    L(
                        "Ablageregeln haben Vorrang. Unklare Zuordnungen bleiben in der Prüfung. Beispiele kannst du unter „Ordner“ beim Ablageziel vergessen."
                    ))
            }
        }
    }

    private var exampleCount: Int { LearnedFiling.exampleCount(desk.preferences) }

    private var enabled: Binding<Bool> {
        Binding(
            get: { desk.preferences.learnedFiling == true },
            set: { enabled in desk.change { $0.learnedFiling = enabled } })
    }
}
