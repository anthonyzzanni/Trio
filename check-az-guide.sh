#!/bin/bash
set -eu
d=Trio/Sources/Modules/Settings/View/Subviews
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
cat "$d/AZMealGuide.swift"
sed -n '/^struct FoodPortion:/,/^}/p' "$d/SmartFoodView.swift"
echo 'enum Fixture {'
sed -n '/private static let table:/,/private static let guideCatalog = examples + /p' "$d/SmartFoodView.swift" | sed '/@State/d'
sed -n '/private static let guideCatalog = examples + /,/^    ]/p' "$d/SmartFoodView.swift" | tail -n +2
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
print("Verifica guida riuscita")
EOF
} > "$tmp/main.swift"
swift "$tmp/main.swift"
