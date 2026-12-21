import SwiftUI

struct AZMealReview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [AZMealLine]
    @State private var reviewing = false
    @State private var carbs = ""
    @State private var fat = ""
    @State private var protein = ""
    @State private var verified = false
    @State private var refused = false
    private let includeFatProtein: Bool
    private let apply: (AZReviewedGrams, Bool) -> Bool

    init(description: String, includeFatProtein: Bool, apply: @escaping (AZReviewedGrams, Bool) -> Bool) {
        _rows = State(initialValue: AZMealLine.parse(description, catalog: SmartFoodView.guideCatalog))
        self.includeFatProtein = includeFatProtein
        self.apply = apply
    }

    private func portion(_ row: AZMealLine) -> FoodPortion? {
        let input = row.grams.replacingOccurrences(of: ",", with: ".")
        guard input.range(of: #"^[0-9]{1,4}(\.[0-9]{1,3})?$"#, options: .regularExpression) != nil,
              let g = Double(input), g > 0,
              var food = SmartFoodView.guideCatalog.first(where: { $0.name == row.choice }) else { return nil }
        food.weight = g
        return food
    }

    private var ingredients: some View {
        let foods = rows.compactMap { portion($0) }
        return Section {
            ForEach($rows) { $row in
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.phrase).bold()
                    Picker("Alimento", selection: $row.choice) {
                        Text("Da identificare").tag("")
                        ForEach(SmartFoodView.guideCatalog) { item in Text(item.name).tag(item.name) }
                    }
                    HStack {
                        Text(row.assumed ? "Peso proposto (g)" : "Peso (g)")
                        TextField("Grammi", text: $row.grams)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if let item = portion(row) {
                        Text(item.source).font(.caption).foregroundStyle(.secondary)
                        Text("Carboidrati stimati · " + (item.carbs * item.factor).formatted(.number.precision(.fractionLength(0...1))) + " g")
                            .font(.footnote)
                    } else {
                        Text("Verifica alimento e peso. Se manca, torna all’inserimento manuale.").foregroundStyle(.orange)
                    }
                }
            }
            Button("Rivedi i totali") {
                func total(_ key: KeyPath<FoodPortion, Double>) -> String {
                    String(Int(foods.reduce(0.0) { $0 + $1[keyPath: key] * $1.factor }.rounded()))
                }
                carbs = total(\.carbs)
                fat = total(\.fat)
                protein = total(\.protein)
                verified = false
                refused = false
                reviewing = true
            }.disabled(foods.isEmpty || foods.count != rows.count)
        } header: { Text("Verifica ogni porzione") } footer: {
            Text("Stime indicative. Controlla peso a crudo o cotto, etichetta, ricetta e condimenti. Annulla per correggere la descrizione.")
        }
    }

    private func field(_ title: String, _ value: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField("g", text: value).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .onChange(of: value.wrappedValue) { verified = false; refused = false }
            Text("g")
        }
    }

    private var totals: some View {
        let values = AZReviewedGrams(carbs, includeFatProtein ? fat : "0", includeFatProtein ? protein : "0")
        return Section {
            Button("Rivedi gli ingredienti") { reviewing = false }
            field("Carboidrati", $carbs)
            if includeFatProtein {
                field("Grassi", $fat)
                field("Proteine", $protein)
            } else {
                Text("Solo carboidrati. La conversione di grassi e proteine è disattivata.")
            }
            Text("Stime arrotondate al grammo. Confrontale con peso e valori nutrizionali verificati e correggile prima di proseguire. Trio ricalcolerà la raccomandazione.")
            Toggle("Ho verificato i grammi", isOn: $verified)
            if values == nil { Text("Inserisci grammi interi da 0 a 999 e almeno un valore positivo.").foregroundStyle(.orange) }
            if refused { Text("Importazione bloccata. Controlla i limiti e i campi di Trattamenti.").foregroundStyle(.orange) }
            Button("Compila i campi di Trattamenti") {
                guard verified, let values else { return }
                refused = !apply(values, includeFatProtein)
            }.disabled(!verified || values == nil)
        } header: { Text("Totali modificabili") } footer: {
            Text("Questo passaggio non registra il pasto e non eroga insulina.")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if reviewing { totals } else { ingredients }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Pasto intelligente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } } }
        }
    }
}
