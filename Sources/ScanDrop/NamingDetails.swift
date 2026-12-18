import ScanCore
import SwiftUI

struct NamingDetails: View {
    let desk: Desk
    let item: Receipt
    @Binding var name: String
    let locked: Bool

    var body: some View {
        if item.stage == .review || item.nameDecision != nil {
            let proposal = item.nameDecision ?? desk.preferences.names.suggest(item)
            Section(L("Wie entsteht der Name?")) {
                LabeledContent(L("Originalname"), value: item.source.lastPathComponent)
                LabeledContent(L("Vorlage"), value: proposal.custom ? proposal.kind.title : NamingKind.general.title)
                Text(proposal.stem + ".pdf").fontWeight(.medium).textSelection(.enabled)
                if proposal.parts.allSatisfy({ $0.value.isEmpty || $0.field == .date }),
                    !proposal.parts.contains(where: { $0.field == .original }), proposal.parts.count > 1
                {
                    Text(L("Für einen unterscheidbaren Namen bleibt der Originalname erhalten.")).font(.caption)
                }
                ForEach(proposal.parts, id: \.field) { part in
                    VStack(alignment: .leading, spacing: 3) {
                        LabeledContent(
                            part.field.title, value: part.value.isEmpty ? L("Nicht erkannt · ausgelassen") : part.value)
                        if let source = part.source, !source.isEmpty, source != part.value {
                            Text(source).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }
                if item.stage == .review {
                    Button(L("Vorschlag übernehmen")) { name = proposal.stem }
                        .disabled(locked || name == proposal.stem)
                } else if item.name != proposal.stem {
                    Text(L("Der Dateiname wurde vor der Ablage angepasst.")).foregroundStyle(.secondary)
                }
            }
        }
    }
}
