import SwiftData
import SwiftUI

/// Accès direct à une mesure, liste des repères et notes de prononciation du morceau.
struct MarksPanel: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let score: Score
    let reader: ReaderController

    @State private var target: Int?

    var body: some View {
        NavigationStack {
            List {
                Section("Aller à une mesure") {
                    MeasureField(measures: reader.measures, selection: $target, onSubmit: goToTarget)
                    Button("Aller à la mesure", action: goToTarget)
                        .disabled(target == nil)
                }

                Section {
                    ForEach(marks) { mark in
                        row(for: mark)
                    }
                } header: {
                    Text("Repères")
                } footer: {
                    Text("Touche longuement une mesure de la partition pour ajouter un rappel ou un lien.")
                }

                Section {
                    NavigationLink("Notes de prononciation") {
                        PronunciationEditor(score: score)
                    }
                }
            }
            .navigationTitle("Repères")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(minWidth: 380, minHeight: 520)
    }

    private var marks: [ScoreMark] {
        score.marks.sorted { $0.measure < $1.measure }
    }

    private func row(for mark: ScoreMark) -> some View {
        Button {
            reader.go(toMeasure: mark.measure)
            dismiss()
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mark.text)
                        .foregroundStyle(.primary)
                    Text(subtitle(for: mark))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: mark.destination == nil ? "text.bubble" : "arrow.turn.down.right")
            }
        }
        .swipeActions {
            Button("Supprimer", systemImage: "trash", role: .destructive) {
                modelContext.delete(mark)
                try? modelContext.save()
            }
            NavigationLink {
                MarkEditor(score: score, measures: reader.measures, measure: mark.measure, mark: mark)
            } label: {
                Label("Modifier", systemImage: "pencil")
            }
        }
    }

    private func subtitle(for mark: ScoreMark) -> String {
        let start = "Mesure \(number(mark.measure))"
        guard let destination = mark.destination else { return start }
        return "\(start) → \(number(destination))"
    }

    private func number(_ index: Int) -> String {
        reader.measures.indices.contains(index) ? reader.measures[index].number : "?"
    }

    private func goToTarget() {
        guard let target else { return }
        reader.go(toMeasure: target)
        dismiss()
    }
}

/// Saisie d'un numéro imprimé. Si plusieurs mesures le portent, propose de choisir laquelle.
private struct MeasureField: View {
    let measures: [ScoreMeasure]
    @Binding var selection: Int?
    var onSubmit: () -> Void = {}

    @State private var number = ""

    var body: some View {
        TextField("Numéro de mesure", text: $number)
            .keyboardType(.numbersAndPunctuation)
            .submitLabel(.go)
            .onSubmit(onSubmit)
            .onChange(of: number) {
                // À l'ouverture, le numéro reprend une mesure déjà choisie : la garder.
                if selection.map(matches.contains) != true { selection = matches.first }
            }
            .onAppear {
                if let selection, measures.indices.contains(selection) { number = measures[selection].number }
            }

        if matches.count > 1 {
            Picker("Laquelle ?", selection: $selection) {
                ForEach(Array(matches.enumerated()), id: \.element) { position, index in
                    Text("Page \(measures[index].page + 1), n° \(position + 1)").tag(Optional(index))
                }
            }
        } else if matches.isEmpty, !number.isEmpty {
            Text("Aucune mesure ne porte ce numéro.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var matches: [Int] {
        let wanted = number.trimmingCharacters(in: .whitespaces)
        return measures.indices.filter { measures[$0].carries(wanted) }
    }
}

/// Crée ou modifie le repère d'une mesure.
struct MarkEditor: View {
    private enum Kind: Hashable { case reminder, link }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let score: Score
    let measures: [ScoreMeasure]
    let measure: Int
    var mark: ScoreMark?

    @State private var kind = Kind.reminder
    @State private var text = ""
    @State private var destination: Int?
    @State private var saveError: String?
    @State private var isReady = false

    var body: some View {
        Form {
            if isReady {
                Picker("Type", selection: $kind) {
                    Text("Rappel").tag(Kind.reminder)
                    Text("Lien").tag(Kind.link)
                }
                .pickerStyle(.segmented)

                Section {
                    TextField(kind == .reminder ? "« Oo » fermé" : "2e fois à B", text: $text)
                } footer: {
                    Text(kind == .reminder
                         ? "Le rappel s’affiche au-dessus de la mesure."
                         : "Toucher le lien sur la partition mène à la mesure d’arrivée.")
                }

                if kind == .link {
                    Section("Mesure d’arrivée") {
                        MeasureField(measures: measures, selection: $destination)
                    }
                }

                if let mark {
                    Button("Supprimer le repère", role: .destructive) { delete(mark) }
                }
            }
        }
        .navigationTitle("Mesure \(measures.indices.contains(measure) ? measures[measure].number : "?")")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer", action: save)
                    .disabled(trimmedText.isEmpty || (kind == .link && destination == nil))
            }
        }
        .onAppear {
            guard !isReady else { return }
            if let mark {
                kind = mark.destination == nil ? .reminder : .link
                text = mark.text
                destination = mark.destination
            }
            isReady = true
        }
        .interactiveDismissDisabled(hasChanges)
        .saveErrorAlert($saveError)
    }

    private var hasChanges: Bool {
        guard isReady else { return false }
        let arrival = kind == .link ? destination : nil
        return trimmedText != mark?.text ?? "" || arrival != mark?.destination
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let arrival = kind == .link ? destination : nil
        if let mark {
            mark.text = trimmedText
            mark.destination = arrival
        } else {
            score.marks.append(ScoreMark(measure: measure, text: trimmedText, destination: arrival))
        }
        commit()
    }

    private func delete(_ mark: ScoreMark) {
        modelContext.delete(mark)
        commit()
    }

    private func commit() {
        do {
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
        }
    }
}

/// Notes libres sur la prononciation du morceau entier.
private struct PronunciationEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let score: Score

    @State private var draft = ""
    @State private var isCancelled = false
    @State private var saveError: String?

    var body: some View {
        Form {
            Section {
                TextEditor(text: $draft)
                    .frame(minHeight: 160)
                    .accessibilityLabel("Notes de prononciation")
            } footer: {
                Text("Pour tout le morceau. Un rappel posé sur une mesure s’affiche sur la partition.")
            }
        }
        .navigationTitle("Prononciation")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler") {
                    isCancelled = true
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer", action: save)
            }
        }
        .onAppear { draft = score.pronunciation }
        // Toucher hors du panneau le ferme sans prévenir : le texte est gardé, sauf après « Annuler ».
        .onDisappear {
            if !isCancelled, draft != score.pronunciation { save() }
        }
        .saveErrorAlert($saveError)
    }

    private func save() {
        score.pronunciation = draft
        do {
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
        }
    }
}

extension View {
    func saveErrorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Annotation non enregistrée",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
