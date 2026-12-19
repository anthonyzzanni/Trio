import Foundation
import PhotosUI
import SwiftUI
import Vision

// Standalone food journal. No writes to Trio treatments, HealthKit or Nightscout.
private struct FoodPortion: Codable, Identifiable {
    var id = UUID()
    var name: String
    var weight: Double
    var quarters: Int
    var carbs: Double
    var fat: Double
    var protein: Double
    var source: String
    var grams: Double { weight * Double(quarters) / 4 }
    var factor: Double { grams / 100 }
}

private struct FoodRecord: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var items: [FoodPortion]
}

struct SmartFoodView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AppState.self) private var appState
    @State private var records: [FoodRecord] = []
    @State private var plate: [FoodPortion] = []
    @State private var search = ""
    @State private var name = ""
    @State private var weight = ""
    @State private var quarters = 4
    @State private var carbs = ""
    @State private var fat = ""
    @State private var protein = ""
    @State private var source = "Valori personali"
    @State private var photo: PhotosPickerItem?
    @State private var labelText = ""
    @State private var message = ""
    @State private var confirm = false
    @State private var locked = true
    @State private var loaded = false
    @FocusState private var editing: Bool

    private let file = URL.applicationSupportDirectory.appendingPathComponent("AZFoodJournal-v1.json")
    private let examples = [
        FoodPortion(name: "Pizza margherita", weight: 350, quarters: 4, carbs: 30, fat: 8, protein: 9, source: "Esempio indicativo"),
        FoodPortion(name: "Pasta secca", weight: 80, quarters: 4, carbs: 72, fat: 1.5, protein: 13, source: "Esempio indicativo"),
        FoodPortion(name: "Riso cotto", weight: 150, quarters: 4, carbs: 28, fat: 0.3, protein: 2.7, source: "Esempio indicativo")
    ]

    private var query: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func number(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard cleaned.range(of: #"^[0-9]+([.][0-9]{1,3})?$"#, options: .regularExpression) != nil,
              let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    private var draft: FoodPortion? {
        guard !query.isEmpty, let w = number(weight), w > 0, w <= 10000,
              let c = number(carbs), let f = number(fat), let p = number(protein),
              c + f + p <= 100.000001 else { return nil }
        return FoodPortion(name: query, weight: w, quarters: quarters, carbs: c, fat: f, protein: p, source: source)
    }

    private func formatted(_ n: Double) -> String {
        n.formatted(.number.locale(Locale(identifier: "it_IT")).grouping(.never).precision(.fractionLength(0...3)))
    }

    private func choose(_ food: FoodPortion) {
        editing = false
        search = ""
        name = food.name
        weight = formatted(food.weight)
        quarters = food.quarters
        carbs = formatted(food.carbs)
        fat = formatted(food.fat)
        protein = formatted(food.protein)
        source = food.source
        photo = nil
        labelText = ""
    }

    private func reset() {
        editing = false
        name = ""
        weight = ""
        quarters = 4
        carbs = ""
        fat = ""
        protein = ""
        source = "Valori personali"
        photo = nil
        labelText = ""
    }

    private var frequent: [FoodPortion] {
        let items = records.flatMap { $0.items }.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        let groups = Dictionary(grouping: items) { $0.name.lowercased() }
        return groups.values.sorted {
            if $0.count == $1.count { return ($0.first?.name ?? "") < ($1.first?.name ?? "") }
            return $0.count > $1.count
        }.prefix(5).compactMap { $0.first }
    }

    private func summary(_ items: [FoodPortion]) -> some View {
        let c = items.reduce(0.0) { $0 + $1.carbs * $1.factor }
        let f = items.reduce(0.0) { $0 + $1.fat * $1.factor }
        let p = items.reduce(0.0) { $0 + $1.protein * $1.factor }
        return VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Carboidrati", value: formatted(c) + " g")
            LabeledContent("Grassi", value: formatted(f) + " g")
            LabeledContent("Proteine", value: formatted(p) + " g")
            LabeledContent("Energia stimata", value: formatted((4 * (c + p) + 9 * f).rounded()) + " kcal")
        }.monospacedDigit()
    }

    private func field(_ title: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("g", text: binding)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
                .accessibilityLabel(Text(title))
                .focused($editing)
        }
    }

    private var editor: some View {
        Group {
            Section {
                Text("Diario separato da Trio. Verifica peso ed etichetta. Le stime non vanno usate per calcolare boli e non registrano trattamenti.")
                    .font(.footnote)
                TextField("Cerca nei pasti e negli esempi", text: $search).focused($editing)
                ForEach(frequent) { food in
                    Button { choose(food) } label: {
                        Label(food.name + " · " + formatted(food.grams) + " g", systemImage: "clock.arrow.circlepath")
                    }
                }
                ForEach(examples.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { food in
                    Button("Esempio · " + food.name) { choose(food) }
                }
                Button("Azzera campi") { search = ""; reset() }
            } header: { Text("Cerca o inserisci un alimento") }
            Section {
                TextField("Nome del piatto o prodotto", text: $name).focused($editing)
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Leggi etichetta da foto", systemImage: "text.viewfinder")
                }
                if !labelText.isEmpty {
                    Text(labelText).font(.footnote).textSelection(.enabled)
                    Text("Controlla la colonna per 100 g e trascrivi i tre valori. Non sommare zuccheri e grassi saturi ai totali.")
                        .font(.caption)
                }
                field("Carboidrati", $carbs)
                field("Grassi", $fat)
                field("Proteine", $protein)
                TextField("Fonte o ricetta", text: $source).focused($editing)
            } header: { Text("Grammi per 100 g di prodotto") }
            Section {
                field("Peso intero (g)", $weight)
                Picker("Parte consumata", selection: $quarters) {
                    Text("¼").tag(1)
                    Text("½").tag(2)
                    Text("¾").tag(3)
                    Text("Intera").tag(4)
                }.pickerStyle(.segmented)
                if let food = draft {
                    Text("Porzione di " + formatted(food.grams) + " g").font(.headline)
                    summary([food])
                    Button("Aggiungi al piatto") {
                        plate.append(food)
                        reset()
                    }
                } else {
                    Text("Inserisci nome, peso e tutti i nutrienti, anche se pari a zero. La somma non può superare 100 g.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: { Text("Porzione") }
        }
    }

    private func save(_ updated: [FoodRecord]) -> Bool {
        guard !locked else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtection])
            records = updated
            return true
        } catch {
            message = "Salvataggio non riuscito. Riprova con iPhone sbloccato."
            return false
        }
    }

    private var journal: some View {
        Group {
            if !plate.isEmpty {
                Section {
                    ForEach(plate) { item in
                        Text(item.name + " · " + formatted(item.grams) + " g")
                    }.onDelete { plate.remove(atOffsets: $0) }
                    summary(plate)
                    Button("Conferma nel diario locale") { confirm = true }.disabled(locked)
                } header: { Text("Totale del piatto") }
            }
            Section {
                ForEach(records) { record in
                    DisclosureGroup(record.date.formatted(date: .abbreviated, time: .shortened)) {
                        ForEach(record.items) { item in
                            Text(item.name + " · " + formatted(item.grams) + " g · " + item.source)
                        }
                        summary(record.items)
                        Button("Riutilizza il pasto") { plate = record.items }.disabled(!plate.isEmpty)
                    }
                }.onDelete { indices in
                    var copy = records
                    copy.remove(atOffsets: indices)
                    _ = save(copy)
                }
            } header: { Text("Pasti confermati") } footer: {
                Text("Scorri a sinistra per eliminare. I pasti confermati alimentano i suggerimenti per frequenza. Le foto non vengono salvate dall’app. Le bozze si perdono uscendo.")
            }
        }
    }

    var body: some View {
        Form {
            editor.listRowBackground(Color.chart)
            journal.listRowBackground(Color.chart)
        }
        .scrollContentBackground(.hidden)
        .background(appState.trioBackgroundColor(for: scheme))
        .navigationTitle("Pasto intelligente")
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fine") { editing = false }
            }
        }
        .onAppear {
            guard !loaded else { return }
            do {
                if FileManager.default.fileExists(atPath: file.path) {
                    records = try JSONDecoder().decode([FoodRecord].self, from: Data(contentsOf: file))
                }
                locked = false
                loaded = true
            } catch {
                message = "Diario non leggibile. Salvataggio bloccato per proteggere i dati esistenti."
            }
        }
        .alert("Diario pasti", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("OK") { message = "" }
        } message: { Text(message) }
        .confirmationDialog("Hai verificato i valori del piatto?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Salva solo nel diario") {
                if save([FoodRecord(items: plate)] + records) { plate = [] }
            }
            Button("Annulla", role: .cancel) {}
        }
        .task(id: photo) {
            guard let selection = photo else { return }
            labelText = "Lettura in corso…"
            do {
                let data = try await selection.loadTransferable(type: Data.self)
                let result = try await Task.detached(priority: .userInitiated) { () throws -> String in
                    guard let data else { return "" }
                    let request = VNRecognizeTextRequest()
                    request.recognitionLanguages = ["it-IT", "en-US"]
                    request.recognitionLevel = .accurate
                    try VNImageRequestHandler(data: data, options: [:]).perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                }.value
                guard !Task.isCancelled else { return }
                labelText = result.isEmpty ? "Testo non rilevato. Prova una foto più nitida." : result
            } catch {
                if !Task.isCancelled { labelText = "Foto non leggibile. Inserisci i valori a mano." }
            }
        }
    }
}
