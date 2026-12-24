import SwiftUI

/// Partition proposée pour une liste de concert.
struct SetlistChoice: Identifiable {
    let id: AnyHashable
    let title: String
    let details: String?
    /// Un exemple jamais ouvert n'a pas encore de copie locale : elle est créée à l'enregistrement.
    let score: () -> Score?
}

/// Choisit les partitions d'une liste de concert. L'ordre des ajouts devient celui du programme.
struct SetlistPicker: View {
    @Environment(\.dismiss) private var dismiss
    let choices: [SetlistChoice]
    @State var selection: [AnyHashable]
    let onSave: ([Score]) -> Void

    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(matches) { choice in
                let rank = selection.firstIndex(of: choice.id)
                Button {
                    if let rank { selection.remove(at: rank) } else { selection.append(choice.id) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(choice.title).foregroundStyle(.primary)
                            if let details = choice.details {
                                Text(details).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if let rank {
                            Image(systemName: "\(min(rank + 1, 50)).circle.fill").foregroundStyle(.tint)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(rank == nil ? [] : .isSelected)
            }
            .searchable(text: $query, prompt: "Rechercher une partition")
            .navigationTitle("Programme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        onSave(selection.compactMap { id in choices.first { $0.id == id }?.score() })
                        dismiss()
                    }
                }
            }
        }
    }

    private var matches: [SetlistChoice] {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return choices }
        return choices.filter { "\($0.title) \($0.details ?? "")".localizedStandardContains(wanted) }
    }
}
