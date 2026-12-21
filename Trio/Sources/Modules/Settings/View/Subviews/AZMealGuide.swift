import Foundation

struct AZMealLine: Identifiable, Codable, Equatable {
    var id = UUID()
    let phrase: String
    var choice: String
    var grams: String
    let assumed: Bool

    static func parse(_ text: String, catalog: [FoodPortion]) -> [Self] {
        let aliases = [
            "pesto":"Pesto alla genovese", "pesto genovese":"Pesto alla genovese",
            "cotoletta":"Cotoletta impanata", "cotoletta di pollo":"Cotoletta impanata",
            "cotoletta alla milanese":"Cotoletta impanata",
            "zucchina":"Zucchine crude", "zucchine":"Zucchine crude", "passata":"Passata di pomodoro",
            "olio evo":"Olio di oliva", "spaghetti":"Pasta secca", "penne":"Pasta secca",
            "pomodori":"Pomodoro crudo", "melanzane":"Melanzane crude", "peperoni":"Peperoni crudi",
            "cipolla":"Cipolla cruda", "basilico":"Basilico fresco", "aglio":"Aglio crudo",
            "pasta di lenticchie": "Pasta di lenticchie secca", "pasta d lenticchie": "Pasta di lenticchie secca",
            "pasta di lenticchie rosse": "Pasta di lenticchie secca", "pasta cotta": "Pasta di grano cotta",
            "pasta": "Pasta secca", "pasta cruda": "Pasta secca", "carne": "Manzo magro cotto",
            "bistecca": "Manzo magro cotto", "manzo": "Manzo magro cotto", "fagiolini": "Fagiolini bolliti",
            "pollo": "Petto di pollo arrosto senza pelle", "pizza": "Pizza margherita", "pane": "Pane italiano",
            "olio": "Olio di oliva", "riso": "Riso bianco a grano lungo cotto", "uova": "Uovo sodo",
            "yogurt": "Yogurt greco bianco magro"
        ]
        let portions = ["pesto":25, "cotoletta":150, "zucchine":150, "passata":80, "basilico":3, "aglio":3, "cipolla":30, "pasta":80, "riso":150, "carne":100, "manzo":100, "fagiolini":150, "olio":10,
                        "pane":50, "uovo":50, "pizza":350, "mela":150, "banana":120, "yogurt":125,
                        "lenticchie":150, "pollo":120, "petto":120, "gelato":80]
        func sub(_ s: String, _ pattern: String, _ replacement: String = "") -> String {
            s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let raw = sub(text.lowercased(), #"(?<=\d),(?=\d)"#, ".")
        let normalized = sub(raw, #"\s+al\s+(?=pesto\b)"#, ";")
        let parts = sub(normalized, #"[,;+\n]|\s+(?:e|ed|poi|con)\s+|\s+d\s+(?=una?\b)"#, ";")
        let recipes = [
            "carne alla pizzaiola": ["150 g manzo", "80 g passata", "10 g olio"],
            "pasta al pomodoro": ["80 g pasta", "80 g passata", "5 g olio", "3 g basilico"],
            "spaghetti al pomodoro": ["80 g pasta", "80 g passata", "5 g olio", "3 g basilico"],
            "pasta alle zucchine": ["80 g pasta", "150 g zucchine", "5 g olio"],
            "pasta al tonno": ["80 g pasta", "60 g tonno", "5 g olio"],
            "caprese": ["125 g mozzarella", "150 g pomodoro", "5 g olio", "3 g basilico"]
        ]
        let partsList = parts.split(separator: ";").map { sub(String($0), #"^(?:oggi )?(?:mangio |ho mangiato |aggiungo )?(?:una porzione di |una fetta di |un piatto di )?"#) }
        return partsList.flatMap { rawPart -> [Self] in
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if let ingredients = recipes[part] {
                return parse(ingredients.joined(separator: ","), catalog: catalog).map {
                    Self(phrase: part + " · " + $0.choice, choice: $0.choice, grams: $0.grams, assumed: true)
                }
            }
            let phrase = sub(String(part), #"[?!“”]|\.$"#)
            guard !phrase.isEmpty else { return [] }
            var key = sub(phrase, #"^(?:oggi )?(?:mangio |ho mangiato |aggiungo )?"#)
            let weight = #"\b\d+(?:\.\d+)?\s*(?:grammi|gr|g)\b"#
            let amount = key.range(of: weight, options: .regularExpression).map { sub(String(key[$0]), #"[^\d.]"#) }
            key = sub(key, weight)
            key = sub(key, #"\s+"#, " ")
            key = sub(key, #"^(?:(?:un|una|il|la|dei|del|della) )?(?:(?:fetta|porzione|piatto) )?(?:(?:di|d) )?"#)
            key = sub(key, #"\s+da$"#)
            let name = aliases[key] ?? catalog.first {
                $0.name.lowercased() == key || ($0.name.lowercased().hasPrefix(key + " ") && key.count >= 4)
            }?.name ?? ""
            let first = String(name.lowercased().split(separator: " ").first ?? "")
            let standard = name == "Pasta di grano cotta" ? 180 : portions[first] ?? 100
            return [Self(phrase: phrase, choice: name, grams: amount ?? (name.isEmpty ? "" : String(standard)), assumed: amount == nil)]
        }
    }
}


struct AZMealDraft: Codable, Equatable {
    var text: String
    var rows: [AZMealLine]
    var items: [FoodPortion]
    var time: Date
    var target: UUID?
    var empty: Bool { text.isEmpty && rows.isEmpty && items.isEmpty }
}

struct AZReviewedGrams: Equatable {
    let carbs: Decimal
    let fat: Decimal
    let protein: Decimal

    init?(_ c: String, _ f: String, _ p: String) {
        func read(_ s: String) -> Decimal? {
            guard s.range(of: #"^[0-9]{1,3}$"#, options: .regularExpression) != nil else { return nil }
            return Decimal(string: s)
        }
        guard let c = read(c), let f = read(f), let p = read(p), c + f + p > 0 else { return nil }
        carbs = c
        fat = f
        protein = p
    }
}
