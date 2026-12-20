import Foundation

struct AZMealLine: Identifiable {
    let id = UUID()
    let phrase: String
    var choice: String
    var grams: String
    let assumed: Bool

    static func parse(_ text: String, catalog: [FoodPortion]) -> [Self] {
        let aliases = [
            "pasta di lenticchie": "Pasta di lenticchie secca", "pasta d lenticchie": "Pasta di lenticchie secca",
            "pasta di lenticchie rosse": "Pasta di lenticchie secca", "pasta cotta": "Pasta di grano cotta",
            "pasta": "Pasta secca", "pasta cruda": "Pasta secca", "carne": "Manzo magro cotto",
            "bistecca": "Manzo magro cotto", "manzo": "Manzo magro cotto", "fagiolini": "Fagiolini bolliti",
            "pollo": "Petto di pollo arrosto senza pelle", "pizza": "Pizza margherita", "pane": "Pane italiano",
            "olio": "Olio di oliva", "riso": "Riso bianco a grano lungo cotto", "uova": "Uovo sodo",
            "yogurt": "Yogurt greco bianco magro"
        ]
        let portions = ["pasta":80, "riso":150, "carne":100, "manzo":100, "fagiolini":150, "olio":10,
                        "pane":50, "uovo":50, "pizza":350, "mela":150, "banana":120, "yogurt":125,
                        "lenticchie":150, "pollo":120, "petto":120, "gelato":80]
        func sub(_ s: String, _ pattern: String, _ replacement: String = "") -> String {
            s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let raw = sub(text.lowercased(), #"(?<=\d),(?=\d)"#, ".")
        let parts = sub(raw, #"[,;+\n]|\s+(?:e|ed|poi|con)\s+|\s+d\s+(?=una?\b)"#, ";")
        return parts.split(separator: ";").compactMap { part in
            let phrase = sub(String(part), #"[?!“”]|\.$"#)
            guard !phrase.isEmpty else { return nil }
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
            return Self(phrase: phrase, choice: name, grams: amount ?? (name.isEmpty ? "" : String(standard)), assumed: amount == nil)
        }
    }
}
