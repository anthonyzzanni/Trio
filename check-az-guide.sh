#!/bin/bash
set -eu
d=Trio/Sources/Modules/Settings/View/Subviews
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
cat "$d/AZMealGuide.swift"
sed -n '/^struct FoodPortion:/,/^}/p' "$d/SmartFoodView.swift"
echo 'enum Fixture {'
sed -n '/private static let table:/,/static let guideCatalog = examples + /p' "$d/SmartFoodView.swift" | sed '/@State/d'
sed -n '/static let guideCatalog = examples + /,/^    ]/p' "$d/SmartFoodView.swift" | tail -n +2
echo 'static func parse(_ s:String) -> [AZMealLine] { AZMealLine.parse(s, catalog: guideCatalog) }'
echo '}'
cat <<'EOF'
let sample = Fixture.parse("pasta d lenticchie?, una fetta di carne d una porzione di fagiolini")
precondition(sample.map { $0.choice } == ["Pasta di lenticchie secca","Manzo magro cotto","Fagiolini bolliti"])
precondition(sample.map { $0.grams } == ["80","100","150"])
precondition(Fixture.parse("pasta e lenticchie").map { $0.choice } == ["Pasta secca","Lenticchie cotte"])
precondition(Fixture.parse("82,5 g di pasta di lenticchie, mela 110g").map { $0.grams } == ["82.5","110"])
precondition(Fixture.parse("cibo sconosciuto").first?.choice == "")
precondition(Fixture.parse("pasta cotta")[0].choice == "Pasta di grano cotta")
let menu = Fixture.parse("pasta e zucchine , carne alla pizzaiola")
precondition(menu.map { $0.choice } == ["Pasta secca", "Zucchine crude", "Manzo magro cotto", "Passata di pomodoro", "Olio di oliva"])
precondition(menu.map { $0.grams } == ["80", "150", "150", "80", "10"])
precondition(menu.allSatisfy { $0.assumed })
let snapshot = AZMealDraft(text: "pasta", rows: menu, items: [], time: Date(timeIntervalSince1970: 1234567890), target: UUID())
let restored = try JSONDecoder().decode(AZMealDraft.self, from: JSONEncoder().encode(snapshot))
precondition(restored == snapshot)
for key in ["pasta al pomodoro", "caprese", "pasta al tonno", "pasta alle zucchine"] {
    let ingredients = Fixture.parse(key)
    precondition(ingredients.count >= 3 && ingredients.allSatisfy { !$0.choice.isEmpty })
}
for phrase in ["pasta e pesto , cotoletta", "pasta al pesto e una cotoletta"] {
    precondition(Fixture.parse(phrase).map { $0.choice } == ["Pasta secca", "Pesto alla genovese", "Cotoletta impanata"])
}
precondition(Fixture.parse("pasta e zucchine, cotoletta").count == 3)
precondition(AZReviewedGrams("15","2","4")?.carbs == 15)
for v in ["-3", "1000", "1.5", "", "0"] { precondition(AZReviewedGrams(v, "0", "0") == nil) }
print("Verifica guida riuscita")
EOF
} > "$tmp/main.swift"
swift "$tmp/main.swift"
