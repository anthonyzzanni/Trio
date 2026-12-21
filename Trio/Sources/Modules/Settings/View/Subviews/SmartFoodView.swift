import Foundation
import PhotosUI
import SwiftUI
import Vision
import UserNotifications

// Standalone food journal. No writes to Trio treatments, HealthKit or Nightscout.
struct FoodPortion: Codable, Identifiable, Equatable {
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

struct FoodRecord: Codable, Identifiable {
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

    private let file = AZJournal.meals
    @State private var recipeName = ""
    @State private var recipeWeight = ""
    @State private var checkAfter = 0
    @State private var mealTime = Date()
    @State private var barcode = ""
    @State private var detected = ""
    @State private var product: FoodPortion?
    @State private var busy = false
    private static let table: [(String, Double, Double, Double, Int)] = [
        ("Pizza surgelata al formaggio cotta", 26.82, 12.28, 10.36, 170317),
        ("Pasta secca", 71.47, 1.51, 13.04, 168927),
        ("Riso bianco a grano lungo cotto", 27.77, 0.28, 2.69, 168935),
        ("Pane italiano", 46.01, 2.73, 9.49, 174913),
        ("Pane integrale", 36.71, 3.5, 12.45, 172688),
        ("Mozzarella a basso sodio", 3.1, 17.1, 27.5, 167735),
        ("Parmigiano a basso sodio", 3.7, 29.99, 41.6, 167705),
        ("Latte intero 3,25%", 4.8, 3.25, 3.15, 171265),
        ("Yogurt greco bianco magro", 3.6, 0.39, 10.19, 170894),
        ("Uovo sodo", 1.12, 10.61, 12.58, 173424),
        ("Petto di pollo arrosto senza pelle", 0.0, 3.57, 31.02, 171477),
        ("Salmone atlantico allevato cotto", 0.0, 12.35, 22.1, 175168),
        ("Tonno al naturale sgocciolato", 0.0, 0.82, 25.51, 171986),
        ("Patate bollite senza buccia", 18.13, 0.1, 1.87, 170114),
        ("Mela con buccia", 11.41, 0.17, 0.26, 171688),
        ("Banana", 20.24, 0.33, 1.09, 173944),
        ("Arancia", 9.35, 0.12, 0.94, 169097),
        ("Uva", 17.2, 0.16, 0.72, 174683),
        ("Pera Bartlett", 11.91, 0.16, 0.39, 167776),
        ("Fragole", 5.68, 0.3, 0.67, 167762),
        ("Pomodoro crudo", 2.69, 0.2, 0.88, 170457),
        ("Carote crude", 6.78, 0.24, 0.93, 170393),
        ("Broccoli bolliti", 3.88, 0.41, 2.38, 168510),
        ("Lenticchie cotte", 12.23, 0.38, 9.02, 172421),
        ("Ceci cotti", 19.82, 2.59, 8.86, 173757),
        ("Mandorle tostate al miele", 14.2, 49.9, 18.17, 168592),
        ("Olio di oliva", 0.0, 100.0, 0.0, 171413),
        ("Zucchero", 99.98, 0.0, 0.0, 169655),
        ("Miele", 82.2, 0.0, 0.3, 169640),
        ("Cioccolato fondente 45–59%", 54.17, 31.28, 4.88, 170271),
        ("Avena", 55.67, 6.9, 16.89, 169705),
        ("Burro salato", 0.06, 81.11, 0.85, 173410),
        ("Avocado", 1.83, 14.66, 2.0, 171705),
        ("Gelato alla vaniglia light", 29.16, 4.83, 4.78, 167572),
        ("Kiwi verde", 11.66, 0.52, 1.14, 168153),
        ("Prosciutto cotto magro", 1.5, 5.53, 20.93, 167871)
    ]
    private static let examples = table.map { row in
        FoodPortion(name: row.0, weight: 100, quarters: 4, carbs: row.1, fat: row.2, protein: row.3,
                    source: "USDA SR Legacy · FDC " + String(row.4))
    } + [FoodPortion(name: "Pizza margherita", weight: 350, quarters: 4, carbs: 30, fat: 8, protein: 9, source: "Esempio indicativo · ricetta variabile")]

    @State private var descriptionText = ""
    @State private var lines: [AZMealLine] = []
    @State private var editingMeal: UUID?

    static let guideCatalog = examples + [
        FoodPortion(name: "Pesto alla genovese", weight: 100, quarters: 4, carbs: 6, fat: 47, protein: 5, source: "Esempio indicativo · controlla la confezione"),
        FoodPortion(name: "Cotoletta impanata", weight: 100, quarters: 4, carbs: 15, fat: 13, protein: 20, source: "Esempio indicativo · verifica carne, panatura e cottura"),
        FoodPortion(name: "Zucchine crude", weight: 100, quarters: 4, carbs: 2.1, fat: 0.3, protein: 1.2, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Passata di pomodoro", weight: 100, quarters: 4, carbs: 4, fat: 0.2, protein: 1.5, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Melanzane crude", weight: 100, quarters: 4, carbs: 2.9, fat: 0.2, protein: 1, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Peperoni crudi", weight: 100, quarters: 4, carbs: 4, fat: 0.3, protein: 1, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Cipolla cruda", weight: 100, quarters: 4, carbs: 7.6, fat: 0.1, protein: 1.1, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Basilico fresco", weight: 100, quarters: 4, carbs: 1, fat: 0.6, protein: 3.2, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Aglio crudo", weight: 100, quarters: 4, carbs: 31, fat: 0.5, protein: 6.4, source: "Stima indicativa · verifica ingredienti e peso"),
        FoodPortion(name: "Pasta di lenticchie secca", weight: 100, quarters: 4, carbs: 50, fat: 2, protein: 25, source: "Esempio indicativo · controlla la confezione"),
        FoodPortion(name: "Pasta di grano cotta", weight: 100, quarters: 4, carbs: 29, fat: 1, protein: 6, source: "Stima indicativa · varia con la cottura"),
        FoodPortion(name: "Manzo magro cotto", weight: 100, quarters: 4, carbs: 0, fat: 8, protein: 28, source: "Esempio indicativo · verifica taglio e cottura"),
        FoodPortion(name: "Fagiolini bolliti", weight: 100, quarters: 4, carbs: 4.7, fat: 0.3, protein: 1.9, source: "Stima indicativa · senza olio")
    ]

    private static let draftURL = AZJournal.directory.appendingPathComponent("AZFoodDraft-v1.json")
    @State private var draftStatus = ""
    @State private var discard = false
    @State private var draftReady = false
    private var snapshot: AZMealDraft {
        AZMealDraft(text: descriptionText, rows: lines, items: plate, time: mealTime, target: editingMeal)
    }

    private func persist() {
        guard draftReady else { return }
        let value = snapshot
        do {
            try AZJournal.write(value.empty ? [] : [value], to: Self.draftURL)
            draftStatus = value.empty ? "" : "Bozza salvata su questo iPhone"
        } catch {
            draftStatus = "Bozza non salvata. Sblocca iPhone e riprova."
        }
    }

    private func restore() {
        do {
            if let saved = try AZJournal.read(AZMealDraft.self, at: Self.draftURL).first {
                descriptionText = saved.text
                lines = saved.rows
                plate = saved.items
                mealTime = min(saved.time, Date())
                editingMeal = records.first(where: { $0.id == saved.target })?.id
            }
            draftReady = true
        } catch {
            draftStatus = "Bozza non leggibile. Riapri la schermata con iPhone sbloccato."
        }
    }

    private func online(_ phrase: String) -> URL? {
        var url = URLComponents(string: "https://it.openfoodfacts.org/cgi/search.pl")
        url?.queryItems = [URLQueryItem(name: "search_terms", value: phrase), URLQueryItem(name: "action", value: "process")]
        return url?.url
    }

    private var basket: some View {
        Section {
            if !draftStatus.isEmpty {
                Label(draftStatus, systemImage: "doc.text")
                    .font(.footnote)
            }
            if !plate.isEmpty {
                Text("In bozza · " + plate.map { $0.name }.joined(separator: ", ")).font(.headline)
                summary(plate)
                Text("Per aggiungere un’altra portata, descrivila qui sotto. Conferma il pasto nel Totale del piatto.").font(.caption)
            }
            if !snapshot.empty {
                Button("Elimina bozza", role: .destructive) { discard = true }
                    .confirmationDialog("Eliminare la bozza e tutte le portate?", isPresented: $discard, titleVisibility: .visible) {
                        Button("Elimina bozza", role: .destructive) {
                            plate = []
                            lines = []
                            descriptionText = ""
                            editingMeal = nil
                            mealTime = Date()
                            checkAfter = 0
                        }
                    }
            }
        }
    }

    private func estimate(_ line: AZMealLine) -> FoodPortion? {
        guard var item = Self.guideCatalog.first(where: { $0.name == line.choice }),
              let grams = number(line.grams), grams > 0, grams <= 10000 else { return nil }
        item.id = line.id
        item.weight = grams
        return item
    }

    private func guidedRow(_ binding: Binding<AZMealLine>) -> some View {
        let line = binding.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            Text(line.phrase).bold()
            Picker("Alimento", selection: binding.choice) {
                Text("Da identificare").tag("")
                ForEach(Self.guideCatalog) { food in Text(food.name).tag(food.name) }
            }
            field("Grammi", binding.grams)
            if let last = records.sorted(by: { $0.date > $1.date }).flatMap({ $0.items }).first(where: { $0.name == line.choice }) {
                Button("Usa ultima porzione · " + formatted(last.grams) + " g") {
                    binding.wrappedValue.grams = formatted(last.grams)
                }.buttonStyle(.borderless)
            }
            if line.choice.isEmpty, let url = online(line.phrase) {
                SwiftUI.Link("Cerca su Open Food Facts", destination: url)
                Text("Aprendo il link invii questa voce al sito. Verifica i dati e inseriscili manualmente.").font(.caption)
            }
            if let item = estimate(line) {
                Text((line.assumed ? "Peso iniziale ipotizzato. " : "") + item.source)
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Valori per questa porzione") { summary([item]) }
            } else {
                Text("Scegli un alimento e indica i grammi. Se manca, inseriscilo a mano nella sezione successiva.")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
    }

    private var guided: some View {
        let foods = lines.compactMap { estimate($0) }
        return Section {
            TextField("Es. 80 g di pasta di lenticchie, una fetta di carne e fagiolini", text: $descriptionText, axis: .vertical)
                .lineLimit(2...5).focused($editing)
                .disabled(!lines.isEmpty)
            if lines.isEmpty {
                Button("Stima le porzioni") {
                    editing = false
                    lines = AZMealLine.parse(descriptionText, catalog: Self.guideCatalog)
                    if lines.isEmpty { message = "Indica almeno un alimento." }
                }.disabled(descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button("Correggi la descrizione") { lines = [] }
                ForEach($lines) { line in guidedRow(line) }.onDelete { lines.remove(atOffsets: $0) }
                if foods.count == lines.count {
                    Text("Stima delle nuove porzioni").font(.headline)
                    summary(foods)
                    if !plate.isEmpty {
                        Text("Totale con il piatto in bozza").font(.headline)
                        summary(plate + foods)
                    }
                    Button(plate.isEmpty ? "Aggiungi alla bozza" : "Aggiungi altra portata") {
                        if plate.isEmpty && editingMeal == nil { mealTime = Date() }
                        plate += foods
                        lines = []
                        descriptionText = ""
                        editing = false
                    }
                }
            }
        } header: { Text("Cosa mangi oggi?") } footer: {
            Text("Controlla le ricette proposte, soprattutto olio e condimenti. Scorri a sinistra per togliere ingredienti duplicati. Scrivi o detta un alimento per volta separandoli con virgole. Controlla ingredienti, pesi a crudo o cotto e condimenti. Le porzioni proposte sono ipotesi. Solo diario locale, mai per calcolare boli.")
        }
    }

    private var matches: [FoodPortion] {
        let terms = search.lowercased().split(separator: " ").filter { $0.count >= 3 }
        return Self.guideCatalog.filter { food in
            search.isEmpty || food.name.localizedCaseInsensitiveContains(search) ||
                terms.contains { food.name.localizedCaseInsensitiveContains(String($0)) }
        }
    }

    private func lookup() async {
        let code = barcode
        guard [8,12,13,14].contains(code.count), code.allSatisfy({ $0.isASCII && $0.isNumber }),
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/" + code + ".json?fields=product_name,nutriments") else {
            message = "Verifica il codice a barre."
            return
        }
        busy = true
        defer { busy = false }
        do {
            var request = URLRequest(url: url)
            request.setValue("TrioAZFood/1.0 (github.com/anthonyzzanni/Trio)", forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (bytes, _) = try await session.data(for: request)
            let json = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            guard let item = json?["product"] as? [String: Any], let title = item["product_name"] as? String,
                  let values = item["nutriments"] as? [String: Any],
                  let c = values["carbohydrates_100g"] as? Double, let f = values["fat_100g"] as? Double,
                  let p = values["proteins_100g"] as? Double, min(c,f,p) >= 0, c+f+p <= 100 else {
                message = "Prodotto assente o valori incompleti. Usa l’etichetta."
                return
            }
            if code == barcode {
                product = FoodPortion(name: title, weight: 100, quarters: 4, carbs: c, fat: f, protein: p,
                                      source: "Open Food Facts · " + code)
            }
        } catch { message = "Ricerca non riuscita. Controlla la rete." }
    }

    private var scan: some View {
        Section("Foto del piatto o della confezione") {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Analizza una foto", systemImage: "viewfinder")
            }
            if !detected.isEmpty {
                Text("Ipotesi da verificare · " + detected).font(.footnote)
                Button("Aggiungi il suggerimento alla descrizione") {
                    descriptionText += (descriptionText.isEmpty ? "" : ", ") + detected
                    detected = ""
                }.disabled(!lines.isEmpty)
                Button("Cerca nel catalogo") { search = detected }
            }
            TextField("Codice a barre", text: $barcode).keyboardType(.numberPad).focused($editing)
                .onChange(of: barcode) { _, _ in product = nil }
            Button("Cerca codice su Open Food Facts") { Task { await lookup() } }
                .disabled(busy || barcode.isEmpty)
            if let product {
                Text(product.name)
                summary([product])
                Button("Usa i valori per 100 g") { choose(product); weight = "" }
            }
            SwiftUI.Link("Open Food Facts · Licenza ODbL", destination: URL(string: "https://world.openfoodfacts.org/data")!)
            Text("Solo il codice viene inviato su richiesta a Open Food Facts (ODbL). Controlla l’etichetta e usa solo prodotti con dati per 100 g, non per 100 ml. La foto è analizzata sul dispositivo e non misura peso o ingredienti.")
                .font(.caption)
        }
    }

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
        detected = ""
        barcode = ""
        product = nil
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
        detected = ""
        barcode = ""
        product = nil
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
                ForEach(Array(matches.prefix(search.isEmpty ? 3 : 12))) { food in
                    Button(food.name) { choose(food); weight = "" }
                }
                Text("Cerca anche con la dettatura della tastiera. Stime USDA SR Legacy per 100 g, carboidrati totali meno fibra. La margherita è un esempio. Controlla sempre la tua ricetta.")
                    .font(.caption)
                Button("Azzera campi") { search = ""; reset() }
            } header: { Text("Cerca o inserisci un alimento") }
            scan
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
                        if plate.isEmpty { mealTime = Date() }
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
            try AZJournal.write(updated, to: file)
            records = updated
            return true
        } catch {
            message = "Salvataggio non riuscito. Riprova con iPhone sbloccato."
            return false
        }
    }

    private func checkLater(_ record: FoodRecord, hours: Int) async {
        let delay = record.date.addingTimeInterval(Double(hours) * 3600).timeIntervalSinceNow
        guard delay > 1 else { message = "Pasto salvato. L’orario del promemoria è già passato."; return }
        let center = UNUserNotificationCenter.current()
        do {
            let pending = await center.pendingNotificationRequests()
            guard pending.count < 40, try await center.requestAuthorization(options: [.alert]) else {
                throw CocoaError(.userCancelled)
            }
            let note = UNMutableNotificationContent()
            note.title = "Trio AZ · Diario"
            note.body = "Vuoi rivedere l’andamento dopo il pasto? Apri Copilot → Abitudini e glicemia."
            note.interruptionLevel = .passive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let id = "az.meal." + record.id.uuidString
            try await center.add(UNNotificationRequest(identifier: id, content: note, trigger: trigger))
            if !records.contains(where: { $0.id == record.id }) {
                center.removePendingNotificationRequests(withIdentifiers: [id])
            }
        } catch { message = "Pasto salvato senza promemoria. Verifica le autorizzazioni." }
    }

    private func makeRecipe() {
        let title = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let total = number(recipeWeight), total > 0 else {
            message = "Inserisci nome e peso finale della ricetta."
            return
        }
        let c = plate.reduce(0.0) { $0 + $1.factor * $1.carbs }
        let f = plate.reduce(0.0) { $0 + $1.factor * $1.fat }
        let p = plate.reduce(0.0) { $0 + $1.factor * $1.protein }
        guard c+f+p <= total else { message = "Il peso finale è inferiore alla somma dei nutrienti."; return }
        let food = FoodPortion(name: title, weight: total, quarters: 4, carbs: 100*c/total, fat: 100*f/total,
                               protein: 100*p/total, source: "Ricetta personale · " + plate.map { $0.name }.joined(separator: ", "))
        choose(food)
        plate = []
        weight = ""
        recipeWeight = ""
        recipeName = ""
        message = "Ricetta pronta nei campi sopra. Inserisci il peso della porzione consumata e aggiungila al piatto."
    }

    private var journal: some View {
        Group {
            if !plate.isEmpty {
                Section {
                    if let id = editingMeal, let original = records.first(where: { $0.id == id }) {
                        Text("Integrazione del " + original.date.formatted(date: .abbreviated, time: .shortened))
                        Text("Totale aggiornato").bold()
                        summary(original.items + plate)
                        Button("Torna alla bozza separata") { editingMeal = nil; mealTime = Date() }
                        Text("Solo aggiunte").bold()
                    } else {
                        DatePicker("Ora del pasto", selection: $mealTime, in: ...Date())
                    }
                    ForEach(plate) { item in
                        Text(item.name + " · " + formatted(item.grams) + " g")
                    }.onDelete { plate.remove(atOffsets: $0); if plate.isEmpty { editingMeal = nil } }
                    summary(plate)
                    DisclosureGroup("Calcola una ricetta dagli ingredienti") {
                        Text("Usa il peso finale dopo la cottura. Questa azione sostituisce gli ingredienti in bozza con la scheda della ricetta.").font(.footnote)
                        TextField("Nome ricetta", text: $recipeName).focused($editing)
                        field("Peso finale (g)", $recipeWeight)
                        Button("Converti in ricetta") { makeRecipe() }
                    }
                    if editingMeal == nil {
                        Picker("Promemoria dopo il pasto", selection: $checkAfter) {
                        Text("Nessuno").tag(0)
                        ForEach(1...5, id: \.self) { Text("\($0) h").tag($0) }
                    }
                    }
                    Button(editingMeal == nil ? "Conferma nel diario locale" : "Conferma aggiunte al pasto") { confirm = true }.disabled(locked)
                } header: { Text("Totale del piatto") }
            }
            Section {
                ForEach(records) { record in
                    DisclosureGroup(record.date.formatted(date: .abbreviated, time: .shortened)) {
                        ForEach(record.items) { item in
                            Text(item.name + " · " + formatted(item.grams) + " g · " + item.source)
                        }
                        summary(record.items)
                        if !plate.isEmpty {
                            Button("Seleziona per integrare · conferma nel totale sopra") {
                                editingMeal = record.id
                            }.disabled(locked)
                        }
                        Button("Riutilizza il pasto") { plate = record.items.map { item in var copy = item; copy.id = UUID(); return copy }; mealTime = Date() }.disabled(!plate.isEmpty)
                    }
                }.onDelete { indices in
                    var copy = records
                    copy.remove(atOffsets: indices)
                    if indices.contains(where: { records[$0].id == editingMeal }) { editingMeal = nil }
                    let ids = indices.map { "az.meal." + records[$0].id.uuidString }
                    if save(copy) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }
                }
            } header: { Text("Pasti confermati") } footer: {
                Text("Per integrare un pasto, prepara le nuove porzioni in bozza e apri il pasto qui. Scorri a sinistra per eliminare. I pasti confermati alimentano i suggerimenti per frequenza. Le foto non vengono salvate dall’app. La descrizione, le porzioni guidate e le portate aggiunte restano sul dispositivo.")
            }
        }
    }

    var body: some View {
        Form {
            basket.listRowBackground(Color.chart)
            guided.listRowBackground(Color.chart)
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
                records = try AZJournal.read(FoodRecord.self, at: file)
                restore()
                locked = false
                loaded = true
            } catch {
                message = "Diario non leggibile. Salvataggio bloccato per proteggere i dati esistenti."
            }
        }
        .onChange(of: snapshot) { _, _ in persist() }
        .onDisappear { persist() }
        .alert("Diario pasti", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("OK") { message = "" }
        } message: { Text(message) }
        .confirmationDialog("Hai verificato i valori del piatto?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Salva solo nel diario") {
                if let id = editingMeal {
                    guard let index = records.firstIndex(where: { $0.id == id }) else { return }
                    var updated = records
                    updated[index].items += plate
                    if save(updated) {
                        editingMeal = nil
                        plate = []
                        checkAfter = 0
                        mealTime = Date()
                    }
                    return
                }
                let entry = FoodRecord(date: mealTime, items: plate)
                if save([entry] + records) {
                    let delay = checkAfter
                    if delay > 0 { Task { await checkLater(entry, hours: delay) } }
                    plate = []
                    mealTime = Date()
                    checkAfter = 0
                }
            }
            Button("Annulla", role: .cancel) { editingMeal = nil }
        }
        .task(id: photo) {
            guard let selection = photo else { return }
            detected = ""; barcode = ""; product = nil
            labelText = "Lettura in corso…"
            do {
                let data = try await selection.loadTransferable(type: Data.self)
                let result = try await Task.detached(priority: .userInitiated) { () throws -> (String, String, String) in
                    guard let data else { return ("","","") }
                    let request = VNRecognizeTextRequest()
                    request.recognitionLanguages = ["it-IT", "en-US"]
                    request.recognitionLevel = .accurate
                    let codes = VNDetectBarcodesRequest()
                    let classify = VNClassifyImageRequest()
                    try VNImageRequestHandler(data: data, options: [:]).perform([request, codes, classify])
                    let labels = ["pizza":"Pizza", "banana":"Banana", "apple":"Mela", "bread":"Pane", "pasta":"Pasta",
                                  "rice":"Riso", "strawberry":"Fragole", "avocado":"Avocado", "orange":"Arancia",
                                  "grape":"Uva", "pear":"Pera", "tomato":"Pomodoro", "chocolate":"Cioccolato"]
                    let guessed = (classify.results ?? []).filter { $0.confidence > 0.45 }.compactMap {
                        labels[$0.identifier.lowercased()]
                    }.first ?? ""
                    let raw = codes.results?.first?.payloadStringValue ?? ""
                    let code = raw.allSatisfy { $0.isNumber } && raw.count <= 14 ? raw : ""
                    let words = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                    return (words, guessed, code)
                }.value
                guard !Task.isCancelled else { return }
                detected = result.1
                barcode = result.2
                labelText = result.0.isEmpty ? "Nessun testo rilevato. Verifica il prodotto manualmente." : result.0
            } catch {
                if !Task.isCancelled { labelText = "Foto non leggibile. Inserisci i valori a mano." }
            }
        }
    }
}
