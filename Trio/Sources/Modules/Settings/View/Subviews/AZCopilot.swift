import CoreData
import EventKit
import Foundation
import HealthKit
import SwiftUI
import Swinject
import UserNotifications

struct AZRoutine: Identifiable, Codable {
    var id = UUID()
    var name: String
    var days: [Int]
    var hour: Int
    var minute: Int
    var lead: Int
    var reminders: Bool
    var activity: String?
    var plannedMinutes: Int?
    var effort: String?
    var profileURI: String?
    var finished: [String: Date]?

    var kind: AZSport {
        if let activity { return AZSport(rawValue: activity) ?? .other }
        return AZSport.allCases.first { name.localizedCaseInsensitiveContains($0.rawValue) } ?? .other
    }

    var answers: [String: String] = [:]

    func occurrence(_ day: Date) -> Date? {
        let calendar = Calendar.current
        guard days.contains(calendar.component(.weekday, from: day)) else { return nil }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }

    var prefix: String { "az.routine." + id.uuidString + "." }

    func key(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    func next(after now: Date) -> Date? {
        for offset in 0...7 {
            if let day = Calendar.current.date(byAdding: .day, value: offset, to: now),
               let start = occurrence(day), start > now, answers[key(day)] != "Saltata", finished?[key(day)] == nil { return start }
        }
        return nil
    }
}

enum AZJournal {
    static let directory = URL.applicationSupportDirectory
    static let schedule = directory.appendingPathComponent("AZRoutine-v1.json")
    static let meals = directory.appendingPathComponent("AZFoodJournal-v1.json")

    static func read<T: Decodable>(_ type: T.Type, at file: URL) throws -> [T] {
        do { return try JSONDecoder().decode([T].self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return [] }
    }

    static func write<T: Encodable>(_ items: [T], to file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: file, options: [.atomic, .completeFileProtection])
        var path = file
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try? path.setResourceValues(policy)
    }

    static func nextReminder() -> Date? {
        guard UserDefaults.standard.bool(forKey: "az.showRoutineTime"),
              let routines = try? read(AZRoutine.self, at: schedule) else { return nil }
        let now = Date()
        return routines.compactMap { $0.next(after: now) }.filter { $0.timeIntervalSince(now) <= 7200 }.min()
    }
}

struct AZCopilot: View {
    let resolver: Resolver
    @ObservedObject private var monitor = AZWorkoutMonitor.shared
    @State private var sport: AZSport = .other
    @State private var planned = 90
    @State private var effort = "Da definire"
    @State private var preset = ""
    @State private var changing: AZRoutine?
    @State private var showProfiles = false
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "orderPosition", ascending: true)],
                  predicate: NSPredicate.allOverridePresets) private var overrides: FetchedResults<OverrideStored>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "orderPosition", ascending: true)],
                  predicate: NSPredicate.allTempTargetPresets) private var targets: FetchedResults<TempTargetStored>

    private var profiles: [AZProfileReference] {
        let changes = overrides.map { item in
            AZProfileReference(id: item.objectID.uriRepresentation().absoluteString,
                               name: "Override · " + (item.name ?? "Senza nome"),
                               target: item.target, percentage: item.percentage, duration: item.indefinite ? nil : item.duration)
        }
        let goals = targets.map { item in
            AZProfileReference(id: item.objectID.uriRepresentation().absoluteString,
                               name: "Obiettivo · " + (item.name ?? "Senza nome"),
                               target: item.target, percentage: nil, duration: item.duration)
        }
        return changes + goals
    }

    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @AppStorage("az.showRoutineTime") private var live = false
    @State private var routines: [AZRoutine] = []
    @State private var title = ""
    @State private var days = Set<Int>()
    @State private var time = Date()
    @State private var lead = 30
    @State private var notify = false
    @State private var saving = false
    @State private var locked = true
    @State private var errorText = ""
    @State private var calendarEvents: [String] = []
    @State private var calendarStore = EKEventStore()
    private let week = [2,3,4,5,6,7,1]
    private let labels = ["", "Dom", "Lun", "Mar", "Mer", "Gio", "Ven", "Sab"]

    private func load() {
        do {
            routines = try AZJournal.read(AZRoutine.self, at: AZJournal.schedule)
            locked = false
        } catch { locked = true; errorText = "Archivio non leggibile. Riprova con iPhone sbloccato." }
    }

    private func store(_ values: [AZRoutine]) -> Bool {
        guard !locked else { return false }
        do {
            try AZJournal.write(values, to: AZJournal.schedule)
            routines = values
            return true
        } catch { errorText = "Impossibile salvare la routine."; return false }
    }

    private func remove(_ item: AZRoutine) {
        guard store(routines.filter { $0.id != item.id }) else { return }
        let ids = week.map { item.prefix + String($0) } + [item.prefix + "later"]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    private func remind(_ item: AZRoutine, on day: Int?) async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw CocoaError(.userCancelled)
        }
        let content = UNMutableNotificationContent()
        content.title = "Trio AZ · Routine"
        content.body = "Confermi la routine? Apri Funzioni → Copilot per rispondere."
        content.interruptionLevel = .passive
        let trigger: UNNotificationTrigger
        if let day {
            let minutes = item.hour * 60 + item.minute - item.lead
            var date = DateComponents()
            date.weekday = minutes < 0 ? (day == 1 ? 7 : day - 1) : day
            date.hour = ((minutes + 1440) % 1440) / 60
            date.minute = (minutes + 1440) % 60
            trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
        } else {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: 900, repeats: false)
        }
        let id = item.prefix + (day.map { String($0) } ?? "later")
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func add() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let calendar = Calendar.current
        let item = AZRoutine(name: title.trimmingCharacters(in: .whitespacesAndNewlines), days: week.filter(days.contains),
                             hour: calendar.component(.hour, from: time), minute: calendar.component(.minute, from: time),
                             lead: lead, reminders: notify, activity: sport.rawValue,
                             plannedMinutes: planned, effort: effort, profileURI: preset.isEmpty ? nil : preset)
        guard !item.days.isEmpty, !item.name.isEmpty else { return }
        if item.reminders {
            do {
                let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
                guard pending.count + item.days.count <= 40,
                      routines.filter({ $0.reminders }).reduce(0, { $0 + $1.days.count }) + item.days.count <= 12 else {
                    errorText = "Spazio riservato agli allarmi di Trio. Salva senza promemoria."
                    return
                }
                for day in item.days { try await remind(item, on: day) }
            } catch {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: week.map { item.prefix + String($0) })
                errorText = "Promemoria non attivati. Verifica le autorizzazioni o salva senza promemoria."
                return
            }
        }
        if store(routines + [item]) {
            title = ""; days = []; notify = false; sport = .other; preset = ""; effort = "Da definire"; planned = 90
        } else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: week.map { item.prefix + String($0) })
        }
    }

    private func answer(_ item: AZRoutine, date: Date, status: String) {
        guard let index = routines.firstIndex(where: { $0.id == item.id }) else { return }
        var values = routines
        values[index].answers[item.key(date)] = status
        if store(values) {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [item.prefix + "later"])
        }
    }

    @ViewBuilder private func profileSummary(_ item: AZRoutine) -> some View {
        let minutes = item.plannedMinutes ?? 90
        let intensity = item.effort ?? "Da definire"
        if item.kind.workout != nil {
            Text("\(item.kind.rawValue) · \(minutes) min · \(intensity)").font(.subheadline)
        } else {
            Text(item.kind.rawValue).font(.subheadline)
        }
            if let uri = item.profileURI {
                if let profile = profiles.first(where: { $0.id == uri }) {
                    Text("Associato · " + profile.name).font(.subheadline.bold())
                    Text(profile.info).font(.caption)
                } else { Text("Preset non disponibile. Rivedi l’associazione.").foregroundStyle(.orange) }
            }
            Button("Sport e preset") { changing = item }.buttonStyle(.borderless)
    }

    private func row(_ item: AZRoutine, day: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.name).font(.headline)
            Text(item.days.map { labels[$0] }.joined(separator: " · ") + String(format: "   %02d:%02d", item.hour, item.minute))
            if item.reminders { Text("Promemoria con \(item.lead) min di anticipo").font(.caption) }
            profileSummary(item)
            if let start = item.occurrence(day) {
                Text("Oggi · " + (item.answers[item.key(day)] ?? "Da confermare")).foregroundStyle(.secondary)
                HStack {
                    Button("Conferma") { answer(item, date: start, status: "Confermata") }
                    Button("Oggi no") { answer(item, date: start, status: "Saltata") }
                    Button("+15 min") {
                        Task {
                            do {
                                let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
                                guard pending.count < 40 else { throw CocoaError(.userCancelled) }
                                try await remind(item, on: nil)
                                errorText = "Nuovo promemoria tra 15 minuti."
                            } catch { errorText = "Rinvio non disponibile." }
                        }
                    }
                }.buttonStyle(.borderless)
            }
            if item.kind.workout != nil {
                AZSessionStatus(item: item, now: day, workouts: monitor.workouts) { date, end in
                    guard let index = routines.firstIndex(where: { $0.id == item.id }) else { return }
                    var values = routines
                    var history = values[index].finished ?? [:]
                    history[item.key(date)] = end
                    values[index].finished = history
                    _ = store(values)
                }
                Button("Verifica profili attivi in Trio") { showProfiles = true }.buttonStyle(.borderless)
            }
            if let next = item.next(after: day) {
                Text("Prossima · " + next.formatted(date: .abbreviated, time: .shortened)).font(.caption)
            }
            let yes = item.answers.values.filter { $0 == "Confermata" }.count
            if !item.answers.isEmpty {
                Text("\(yes) conferme su \(item.answers.count) risposte").font(.caption)
                if item.answers.count >= 3 && yes * 2 < item.answers.count {
                    Text("Hai saltato spesso questa routine. Vuoi rivedere il giorno o l’orario?").font(.footnote)
                }
            }
        }
    }

    private var scheduleEditor: some View {
        Section("Nuova routine") {
            TextField("Tennis, lavoro, cena…", text: $title)
            Button("Prova martedì e giovedì · Tennis") { title = "Tennis"; days = [3,5]; sport = .tennis; preset = "" }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                ForEach(week, id: \.self) { d in
                    Button {
                        if days.contains(d) { days.remove(d) } else { days.insert(d) }
                    } label: {
                        Text(labels[d]).fontWeight(days.contains(d) ? .bold : .regular)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(days.contains(d) ? Color.accentColor.opacity(0.3) : Color.clear, in: Capsule())
                    }.buttonStyle(.borderless).accessibilityValue(days.contains(d) ? "Selezionato" : "Non selezionato")
                }
            }
            DatePicker("Orario", selection: $time, displayedComponents: .hourAndMinute)
            AZSportFields(kind: $sport, minutes: $planned, effort: $effort, profile: $preset, profiles: profiles)
            Toggle("Promemoria settimanali", isOn: $notify)
            if notify { Stepper("Anticipo di \(lead) min", value: $lead, in: 0...120, step: 5) }
            Button("Salva routine") { Task { await add() } }
                .disabled(locked || saving || days.isEmpty || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.disabled(saving)
    }

    private func agenda() async {
        do {
            guard try await calendarStore.requestFullAccessToEvents() else { throw CocoaError(.userCancelled) }
            let start = Date()
            let filter = calendarStore.predicateForEvents(withStart: start, end: start.addingTimeInterval(86400), calendars: nil)
            let events = calendarStore.events(matching: filter).sorted { $0.startDate < $1.startDate }
            calendarEvents = events.prefix(12).map { $0.startDate.formatted(date: .abbreviated, time: .shortened) + " · " + ($0.title ?? "Evento") }
            if calendarEvents.isEmpty { errorText = "Nessun evento nelle prossime 24 ore." }
        } catch { calendarEvents = []; errorText = "Calendario non disponibile." }
    }

    var body: some View {
        Form {
            Section {
                NavigationLink { SmartFoodView() } label: { Label("Pasto intelligente", systemImage: "fork.knife") }
                NavigationLink { AZReview(routines: routines) } label: { Label("Abitudini e glicemia", systemImage: "chart.xyaxis.line") }
                NavigationLink {
                    AZHealthView { weekday, slot in
                        title = "Tennis"; sport = .tennis; preset = ""
                        days = [weekday]
                        time = Calendar.current.date(bySettingHour: slot, minute: 0, second: 0, of: Date()) ?? Date()
                        notify = false
                    }
                } label: { Label("Salute e Apple Watch", systemImage: "applewatch") }
                Text("Solo osservazioni. Nessun comando al microinfusore o modifica della terapia. I promemoria non sono allarmi glicemici.").font(.footnote)
            }.listRowBackground(Color.chart)
            Section("Fine attività") {
                Toggle("Rileva da Salute", isOn: Binding(get: { monitor.enabled }, set: { value in
                    Task { await monitor.setEnabled(value) }
                })).disabled(monitor.changing)
                Text(monitor.status).font(.footnote)
                Text("Copilot chiude solo la sessione sportiva. Per controllare o terminare un override o un obiettivo temporaneo apri le regolazioni di Trio. La durata del preset è indipendente da quella dell’allenamento.").font(.footnote)
                Button("Apri regolazioni di Trio") { showProfiles = true }
            }.listRowBackground(Color.chart)
            Section("Settimana") {
                if routines.isEmpty { Text("Scegli una routine e i giorni in cui si ripete.") }
                ForEach(routines) { item in
                    TimelineView(.periodic(from: .now, by: 60)) { context in row(item, day: context.date) }
                }.onDelete { indices in
                    let selected = indices.map { routines[$0] }
                    for item in selected { remove(item) }
                }
                Toggle("Orario nella Dynamic Island espansa", isOn: $live)
                Text("Se l’attività in tempo reale è attiva, al prossimo aggiornamento mostra l’orario della routine nelle due ore precedenti. Scorri a sinistra per eliminare una routine.")
                    .font(.caption)
            }.listRowBackground(Color.chart)
            scheduleEditor.listRowBackground(Color.chart)
            Section("Calendario") {
                Button("Leggi le prossime 24 ore") { Task { await agenda() } }
                ForEach(calendarEvents.indices, id: \.self) { i in Text(calendarEvents[i]) }
                if !calendarEvents.isEmpty { Button("Nascondi eventi") { calendarEvents = [] } }
            }.listRowBackground(Color.chart)
        }
        .navigationTitle("Copilot")
        .scrollContentBackground(.hidden)
        .background(appState.trioBackgroundColor(for: scheme))
        .onAppear { load() }
        .sheet(isPresented: $showProfiles) {
            NavigationStack { Adjustments.RootView(resolver: resolver) }
        }
        .sheet(item: $changing) { item in
            AZRoutineEdit(item: item, profiles: profiles) { updated in
                guard let i = routines.firstIndex(where: { $0.id == updated.id }) else { return }
                var copy = routines
                copy[i] = updated
                if store(copy) { changing = nil }
            }
        }
        .onChange(of: phase) { _, value in if value != .active { calendarEvents = [] } }
        .alert("Copilot", isPresented: Binding(get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } })) {
            Button("OK") { errorText = "" }
        } message: { Text(errorText) }
    }
}

private struct AZGlucosePoint: Sendable {
    let date: Date
    let value: Int

    static func fetch(from start: Date) async throws -> [AZGlucosePoint] {
        let context = CoreDataStack.shared.newTaskContext()
        return try await context.perform {
            let request = GlucoseStored.fetchRequest()
            request.predicate = NSPredicate(format: "date >= %@ AND glucose > 0 AND isManual == NO", start as NSDate)
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: true)]
            return try context.fetch(request).compactMap { row -> AZGlucosePoint? in
                guard let date = row.date else { return nil }
                return AZGlucosePoint(date: date, value: Int(row.glucose))
            }
        }
    }

    static func nearest(_ time: Date, in readings: [AZGlucosePoint]) -> Int? {
        var low = 0
        var high = readings.count
        while low < high {
            let mid = (low + high) / 2
            if readings[mid].date < time { low = mid + 1 } else { high = mid }
        }
        let candidates = [low - 1, low].filter { readings.indices.contains($0) }.map { readings[$0] }
        let closest = candidates.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) }
        guard let closest, abs(closest.date.timeIntervalSince(time)) <= 600 else { return nil }
        return closest.value
    }
}

private struct AZReview: View {
    let routines: [AZRoutine]
    @State private var days = 30
    @State private var details: [String] = []
    @State private var patterns: [String] = []
    @State private var status = ""
    @State private var window = 3

    private func refresh() async {
        details = []; patterns = []; status = "Lettura del diario…"
        let now = Date()
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -days, to: now) ?? now
        do {
            let entries = try AZJournal.read(FoodRecord.self, at: AZJournal.meals).filter { $0.date >= start && $0.date <= now }
            let readings = try await AZGlucosePoint.fetch(from: start.addingTimeInterval(-1200))
            guard !Task.isCancelled else { return }
            let grouped = Dictionary(grouping: entries) { entry in
                entry.items.map { $0.name.lowercased() }.sorted().joined(separator: " + ")
            }
            for name in grouped.keys.sorted() {
                guard let meals = grouped[name] else { continue }
                let dates = Set(meals.map { cal.startOfDay(for: $0.date) })
                let near = meals.filter { meal in
                    let a = cal.component(.hour, from: meal.date) * 60 + cal.component(.minute, from: meal.date)
                    let b = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
                    return min(abs(a-b), 1440-abs(a-b)) <= 60 && cal.isDateInWeekend(meal.date) == cal.isDateInWeekend(now)
                }
                let count = Set(near.map { cal.startOfDay(for: $0.date) }).count
                if count >= 3 { patterns.append("\(name) · \(count) giorni simili a quest’ora (±1 ora). È anche il pasto di oggi?") }
                var pairs: [Int] = []
                for meal in meals {
                    let after = meal.date.addingTimeInterval(Double(window) * 3600)
                    guard after <= now,
                          let a = AZGlucosePoint.nearest(meal.date, in: readings),
                          let b = AZGlucosePoint.nearest(after, in: readings) else { continue }
                    pairs.append(b - a)
                }
                let info = "\(name) · \(dates.count) giorni · \(pairs.count)/\(meals.count) confronti"
                if pairs.count >= 3 {
                    let mean = Int((Double(pairs.reduce(0,+)) / Double(pairs.count)).rounded())
                    let higher = pairs.filter { $0 > 0 }.count
                    details.append(info + "\nVariazione media a +\(window) h: \(mean) mg/dL. Valore più alto in \(higher) casi.")
                } else { details.append(info + "\nServono almeno 3 coppie di letture.") }
            }
            status = "\(entries.count) pasti nel diario · \(readings.filter { $0.date >= start }.count) letture in Trio"
        } catch { if !Task.isCancelled { status = "Diario o letture non disponibili." } }
    }

    private func responseSummary(_ item: AZRoutine) -> String {
        var confirmed = 0
        var total = 0
        for offset in 0..<days {
            guard let date = Calendar.current.date(byAdding: .day, value: -offset, to: Date()),
                  let response = item.answers[item.key(date)] else { continue }
            total += 1
            if response == "Confermata" { confirmed += 1 }
        }
        return "\(item.name) · \(confirmed) conferme su \(total) risposte"
    }

    var body: some View {
        List {
            Section {
                Picker("Giorni", selection: $days) {
                    ForEach([7,30,90], id: \.self) { Text("\($0) g").tag($0) }
                }.pickerStyle(.segmented)
                Text(status)
            }
            Section("A quest’ora") {
                if patterns.isEmpty { Text("Nessuna abitudine registrata in almeno tre giorni simili.") }
                ForEach(patterns.indices, id: \.self) { i in Text(patterns[i]) }
                NavigationLink("Apri diario pasti") { SmartFoodView() }
            }
            Section("Pasti e glicemia") {
                Picker("Confronto dopo", selection: $window) {
                    ForEach([1,2,3,4,5], id: \.self) { Text("\($0) h").tag($0) }
                }.pickerStyle(.segmented)
                Text("Confronto fra la lettura più vicina al pasto e quella successiva all’intervallo scelto (±10 min). Stessi nomi, anche con porzioni diverse. Altri pasti, attività, insulina e dati simulati possono influire. Non usare per decisioni terapeutiche.")
                    .font(.footnote)
                ForEach(details.indices, id: \.self) { i in Text(details[i]) }
            }
            Section("Routine nel periodo") {
                ForEach(routines) { item in
                    Text(responseSummary(item))
                }
            }
        }
        .navigationTitle("Abitudini")
        .task(id: days * 10 + window) { await refresh() }
    }
}

private struct AZHealthView: View {
    let propose: (Int, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var habits: [Int: Int] = [:]
    private let dayLabels = ["", "domenica", "lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato"]
    @State private var health = HKHealthStore()
    @State private var metrics: [String] = []
    @State private var training: [String] = []
    @State private var busy = false
    @State private var feedback = ""
    @State private var days = 7

    private func samples(_ type: HKSampleType, _ start: Date, _ end: Date) async throws -> [HKSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) {
                _, rows, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: rows ?? []) }
            }
            health.execute(query)
        }
    }

    private func sum(_ type: HKQuantityType, _ start: Date, _ end: Date, _ unit: HKUnit) async throws -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) {
                _, stats, error in
                if let error, (error as NSError).code != HealthKit.HKError.Code.errorNoData.rawValue {
                    continuation.resume(throwing: error)
                } else { continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit)) }
            }
            health.execute(query)
        }
    }

    private func read() async {
        busy = true; habits = [:]; metrics = []; training = []; feedback = ""
        defer { busy = false }
        guard HKHealthStore.isHealthDataAvailable() else { feedback = "Salute non disponibile."; return }
        let steps = HKQuantityType(.stepCount)
        let energy = HKQuantityType(.activeEnergyBurned)
        let heart = HKQuantityType(.heartRate)
        let sleep = HKCategoryType(.sleepAnalysis)
        let work = HKObjectType.workoutType()
        let now = Date()
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -days, to: now) ?? today
        do {
            try await health.requestAuthorization(toShare: [], read: [steps, energy, heart, sleep, work])
            if let count = try await sum(steps, today, now, .count()) {
                metrics.append("Passi oggi · \(Int(count))")
            }
            if let kcal = try await sum(energy, today, now, .kilocalorie()) {
                metrics.append("Energia attiva oggi · \(Int(kcal)) kcal")
            }
            if let sample = try await samples(heart, today, now).first as? HKQuantitySample {
                let bpm = Int(sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
                metrics.append("Frequenza alle " + sample.endDate.formatted(date: .omitted, time: .shortened) + " · \(bpm) bpm")
            }
            let since = now.addingTimeInterval(-86400)
            let sleepData = try await samples(sleep, since, now).compactMap { $0 as? HKCategorySample }
            var until = since
            var duration = 0.0
            for row in sleepData.sorted(by: { $0.startDate < $1.startDate }) where [1,3,4,5].contains(row.value) {
                let end = min(row.endDate, now)
                duration += max(0, end.timeIntervalSince(max(until, row.startDate, since)))
                until = max(until, end)
            }
            if duration > 0 { metrics.append("Sonno nelle ultime 24 ore · \(Int(duration / 3600)) h \(Int(duration / 60) % 60) min") }
            let workouts = try await samples(work, start, now).compactMap { $0 as? HKWorkout }
            let points = try await AZGlucosePoint.fetch(from: start.addingTimeInterval(-7200))
            var tennis: [Int] = []
            var sessions: [Int: Set<Date>] = [:]
            for workout in workouts where workout.endDate <= now {
                let sport: String
                switch workout.workoutActivityType {
                case .tennis:
                    sport = "Tennis"
                    let slot = 24 * cal.component(.weekday, from: workout.startDate) + cal.component(.hour, from: workout.startDate)
                    sessions[slot, default: []].insert(cal.startOfDay(for: workout.startDate))
                case .walking: sport = "Camminata"
                case .running: sport = "Corsa"
                case .cycling: sport = "Ciclismo"
                case .swimming: sport = "Nuoto"
                default: sport = "Allenamento"
                }
                let before = AZGlucosePoint.nearest(workout.startDate, in: points)
                let end = AZGlucosePoint.nearest(workout.endDate, in: points)
                let later = workout.endDate.addingTimeInterval(3600)
                let after = later <= now ? AZGlucosePoint.nearest(later, in: points) : nil
                if sport == "Tennis", let before, let end { tennis.append(end - before) }
                let line = [before,end,after].map { $0.map { String($0) } ?? "—" }.joined(separator: " → ")
                training.append(sport + " · " + workout.startDate.formatted(date: .abbreviated, time: .shortened) +
                    " · \(Int(workout.duration / 60)) min\n" + line + " mg/dL")
            }
            habits = sessions.mapValues { $0.count }.filter { $0.value >= 3 }
            if tennis.count >= 3 {
                let mean = Int((Double(tennis.reduce(0,+)) / Double(tennis.count)).rounded())
                metrics.append("Tennis · variazione media tra inizio e fine su \(tennis.count) sessioni: \(mean) mg/dL")
            }
            feedback = "Le voci assenti possono dipendere dai permessi o da dati mancanti."
        } catch { feedback = "Lettura incompleta. Controlla i permessi di Salute e riprova." }
    }

    var body: some View {
        List {
            Section {
                Text("Lettura facoltativa da Salute, comprese le fonti Apple Watch. I risultati restano in memoria solo in questa schermata.")
                Picker("Allenamenti", selection: $days) {
                    ForEach([7,30,90], id: \.self) { Text("\($0) g").tag($0) }
                }.pickerStyle(.segmented).disabled(busy)
                    .onChange(of: days) { _, _ in habits = [:]; metrics = []; training = []; feedback = "" }
                Button(busy ? "Lettura…" : "Leggi da Salute") { Task { await read() } }.disabled(busy)
                Text(feedback).font(.footnote)
            }
            Section("Riepilogo") {
                ForEach(metrics.indices, id: \.self) { i in Text(metrics[i]) }
            }
            if !habits.isEmpty {
                Section("Routine riconosciute") {
                    ForEach(habits.keys.sorted(), id: \.self) { slot in
                        let label = dayLabels[slot / 24]
                        let hour = slot % 24
                        Button {
                            propose(slot / 24, hour)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading) {
                                Text("Tennis · " + label + String(format: " %02d:00–%02d:59", hour, hour))
                                Text("Rilevato in \(habits[slot] ?? 0) giorni. Prepara routine da verificare.").font(.caption)
                            }
                        }
                    }
                    Text("Controlla l’orario e salva la bozza nella schermata precedente. Nessuna attivazione automatica.").font(.footnote)
                }
            }
            Section("Allenamenti registrati") {
                Text("Glicemia in Trio a inizio, fine e un’ora dopo (±10 minuti). Il trattino indica un dato mancante. Possibili dati simulati o duplicati. Nessuna indicazione di terapia.").font(.footnote)
                ForEach(training.indices, id: \.self) { i in Text(training[i]) }
            }
        }.navigationTitle("Salute e Watch")
    }
}

enum AZSport: String, CaseIterable {
    case tennis = "Tennis", run = "Corsa", gym = "Palestra", bike = "Ciclismo", walk = "Camminata"
    case swim = "Nuoto", work = "Lavoro", rest = "Riposo", food = "Pasti", other = "Altro"

    var workout: HKWorkoutActivityType? {
        switch self {
        case .tennis: return .tennis
        case .run: return .running
        case .gym: return .traditionalStrengthTraining
        case .bike: return .cycling
        case .walk: return .walking
        case .swim: return .swimming
        default: return nil
        }
    }

    func matches(_ type: HKWorkoutActivityType) -> Bool {
        workout == type || (self == .gym && type == .functionalStrengthTraining)
    }
}

private struct AZProfileReference: Identifiable {
    let id: String
    let name: String
    let target: NSDecimalNumber?
    let percentage: Double?
    let duration: NSDecimalNumber?

    var info: String {
        var parts = [String]()
        if let target, target.doubleValue > 0 { parts.append("Obiettivo " + target.stringValue + " mg/dL") }
        if let percentage, percentage.isFinite { parts.append("Override " + percentage.formatted() + "%") }
        if let duration { parts.append(duration.stringValue + " min") }
        else { parts.append("Verifica durata in Trio") }
        return parts.joined(separator: " · ")
    }
}

private struct AZSportFields: View {
    @Binding var kind: AZSport
    @Binding var minutes: Int
    @Binding var effort: String
    @Binding var profile: String
    let profiles: [AZProfileReference]

    var body: some View {
        Picker("Attività", selection: $kind) {
            ForEach(AZSport.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        Stepper("Durata prevista · \(minutes) min", value: $minutes, in: 5...480, step: 5)
        if kind.workout != nil {
            Picker("Intensità prevista", selection: $effort) {
                ForEach(["Da definire", "Leggera", "Moderata", "Intensa"], id: \.self) { Text($0).tag($0) }
            }
        }
        Picker("Preset di riferimento", selection: $profile) {
            Text("Nessuno").tag("")
            ForEach(profiles) { option in Text(option.name).tag(option.id) }
            if !profile.isEmpty, !profiles.contains(where: { $0.id == profile }) {
                Text("Preset non disponibile").tag(profile)
            }
        }
        if let selected = profiles.first(where: { $0.id == profile }) {
            Text(selected.info).font(.footnote)
        }
        Text("Il collegamento è un promemoria. Non avvia il preset. Verifica tutti i parametri nelle regolazioni di Trio.").font(.caption)
    }
}

private struct AZRoutineEdit: View {
    let item: AZRoutine
    let profiles: [AZProfileReference]
    let save: (AZRoutine) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sport: AZSport
    @State private var minutes: Int
    @State private var effort: String
    @State private var preset: String

    init(item: AZRoutine, profiles: [AZProfileReference], save: @escaping (AZRoutine) -> Void) {
        self.item = item
        self.profiles = profiles
        self.save = save
        _sport = State(initialValue: item.kind)
        _minutes = State(initialValue: item.plannedMinutes ?? 90)
        _effort = State(initialValue: item.effort ?? "Da definire")
        _preset = State(initialValue: item.profileURI ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                AZSportFields(kind: $sport, minutes: $minutes, effort: $effort, profile: $preset, profiles: profiles)
                Button("Salva associazione") {
                    var copy = item
                    copy.activity = sport.rawValue
                    copy.plannedMinutes = minutes
                    copy.effort = effort
                    copy.profileURI = preset.isEmpty ? nil : preset
                    save(copy)
                }
            }.navigationTitle(item.name)
                .toolbar { Button("Annulla") { dismiss() } }
        }
    }
}

private struct AZSessionStatus: View {
    let item: AZRoutine
    let now: Date
    let workouts: [HKWorkout]
    let finish: (Date, Date?) -> Void

    private var start: Date? {
        for offset in [0, -1] {
            guard let day = Calendar.current.date(byAdding: .day, value: offset, to: now),
                  let date = item.occurrence(day), date <= now.addingTimeInterval(3600),
                  date > now.addingTimeInterval(-18 * 3600), item.answers[item.key(date)] != "Saltata" else { continue }
            return date
        }
        return nil
    }

    var body: some View {
        if let start {
            let manual = item.finished?[item.key(start)]
            let match = AZWorkoutMonitor.match(item, start: start, workouts: workouts)
            if let end = manual ?? match?.endDate {
                Label("Sessione terminata · " + end.formatted(date: .omitted, time: .shortened), systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Text(manual == nil ? "Rilevata da Salute. Controlla il profilo in Trio." : "Fine manuale. Controlla il profilo in Trio.")
                    .font(.footnote)
                if manual != nil {
                    Button("Annulla fine manuale") { finish(start, nil) }.buttonStyle(.borderless)
                }
            } else {
                let planned = start.addingTimeInterval(Double(item.plannedMinutes ?? 90) * 60)
                Text("Fine prevista · " + planned.formatted(date: .omitted, time: .shortened) + " · Fine non rilevata")
                    .font(.footnote)
                Button("Ho finito · solo diario") { finish(start, now) }.buttonStyle(.borderless)
            }
        }
    }
}

@MainActor
final class AZWorkoutMonitor: ObservableObject {
    static let shared = AZWorkoutMonitor()
    private let health = HKHealthStore()
    private let key = "az.workoutMonitor.v1"
    private var observer: HKObserverQuery?
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "az.workoutMonitor.v1")
    @Published private(set) var changing = false
    @Published private(set) var workouts: [HKWorkout] = []
    @Published private(set) var status = "Facoltativo. Legge gli allenamenti conclusi, senza cambiare l’erogazione."

    static func match(_ routine: AZRoutine, start: Date, workouts: [HKWorkout]) -> HKWorkout? {
        let eligible = workouts.filter {
            routine.kind.matches($0.workoutActivityType) &&
                abs($0.startDate.timeIntervalSince(start)) <= 3600 &&
                $0.endDate > $0.startDate && $0.endDate <= Date() &&
                ($0.metadata?[HKMetadataKeyWasUserEntered] as? Bool) != true
        }
        return eligible.count == 1 ? eligible.first : nil
    }

    func setEnabled(_ value: Bool) async {
        guard !changing, HKHealthStore.isHealthDataAvailable() else { return }
        changing = true
        defer { changing = false }
        let type = HKObjectType.workoutType()
        if value {
            do {
                try await health.requestAuthorization(toShare: [], read: [type])
                UserDefaults.standard.set(Date(), forKey: key + ".since")
                enabled = true
                UserDefaults.standard.set(true, forKey: key)
                await resumeIfEnabled()
            } catch { status = "Salute non disponibile. Controlla i permessi." }
        } else {
            enabled = false
            UserDefaults.standard.set(false, forKey: key)
            if let observer { health.stop(observer) }
            observer = nil
            workouts = []
            try? await health.disableBackgroundDelivery(for: type)
            status = "Rilevamento disattivato."
        }
    }

    func resumeIfEnabled() async {
        guard enabled, HKHealthStore.isHealthDataAvailable() else { return }
        let type = HKObjectType.workoutType()
        if observer == nil {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                Task { @MainActor in
                    defer { completion() }
                    guard let self, self.enabled, error == nil else { return }
                    await self.refresh()
                }
            }
            observer = query
            health.execute(query)
            do {
                try await health.enableBackgroundDelivery(for: type, frequency: .immediate)
            } catch {
                await refresh()
                status = "Aggiornamento disponibile alla riapertura di Trio. Verifica le autorizzazioni."
                return
            }
        }
        await refresh()
    }

    private func recent() async throws -> [HKWorkout] {
        let now = Date()
        let predicate = HKQuery.predicateForSamples(withStart: now.addingTimeInterval(-86400), end: now)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, results, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: results as? [HKWorkout] ?? []) }
            }
            health.execute(query)
        }
    }

    private func refresh() async {
        do {
            let events = try await recent()
            guard enabled else { return }
            workouts = events
            status = "Abbina per sport e inizio entro ±1 ora. Salute può aggiornarsi in ritardo. Se mancano dati, verifica i permessi o registra la fine manualmente."
            let routines = try AZJournal.read(AZRoutine.self, at: AZJournal.schedule)
            let now = Date()
            let since = UserDefaults.standard.object(forKey: key + ".since") as? Date ?? now
            var latest: Date?
            for item in routines where item.kind.workout != nil {
                for offset in [0,-1] {
                    guard let day = Calendar.current.date(byAdding: .day, value: offset, to: now),
                          let start = item.occurrence(day), item.answers[item.key(start)] != "Saltata",
                          item.finished?[item.key(start)] == nil,
                          let event = Self.match(item, start: start, workouts: events),
                          event.endDate > since, now.timeIntervalSince(event.endDate) < 7200 else { continue }
                    latest = max(latest ?? event.endDate, event.endDate)
                }
            }
            guard let latest else { return }
            let center = UNUserNotificationCenter.current()
            let permissions = await center.notificationSettings()
            guard enabled, permissions.authorizationStatus == .authorized,
                  latest > (UserDefaults.standard.object(forKey: key + ".since") as? Date ?? now) else { return }
            UserDefaults.standard.set(latest, forKey: key + ".since")
            let note = UNMutableNotificationContent()
            note.title = "Trio AZ · Fine attività"
            note.body = "Allenamento registrato in Salute. Controlla le regolazioni in Trio. Copilot non ha cambiato la terapia."
            note.interruptionLevel = .passive
            try await center.add(UNNotificationRequest(identifier: "az.workout.done", content: note, trigger: nil))
        } catch {
            if enabled { status = "Verifica la fine in Salute o registrala manualmente. Aggiornamento non disponibile." }
        }
    }
}
