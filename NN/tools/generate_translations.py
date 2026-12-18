"""Embed a complete dictionary with reviewed sense overrides in Java source."""
import csv
import hashlib
import json
from pathlib import Path

LANGUAGES = ["kr", "ru", "es", "it", "fr", "de"]
COLORS = ["black", "white", "gray", "brown", "red", "orange", "yellow", "green", "cyan", "blue", "purple", "pink", "beige"]
LOCAL_COLORS = {
    "kr": ["검정색", "흰색", "회색", "갈색", "빨간색", "주황색", "노란색", "초록색", "청록색", "파란색", "보라색", "분홍색", "베이지색"],
    "ru": ["чёрный", "белый", "серый", "коричневый", "красный", "оранжевый", "жёлтый", "зелёный", "бирюзовый", "синий", "фиолетовый", "розовый", "бежевый"],
    "es": ["negro", "blanco", "gris", "marrón", "rojo", "naranja", "amarillo", "verde", "cian", "azul", "violeta", "rosa", "beige"],
    "it": ["nero", "bianco", "grigio", "marrone", "rosso", "arancione", "giallo", "verde", "ciano", "blu", "viola", "rosa", "beige"],
    "fr": ["noir", "blanc", "gris", "marron", "rouge", "orange", "jaune", "vert", "cyan", "bleu", "violet", "rose", "beige"],
    "de": ["schwarz", "weiß", "grau", "braun", "rot", "orange", "gelb", "grün", "cyan", "blau", "violett", "rosa", "beige"],
}
HEADERS = ["색상", "цвет", "color", "colore", "couleur", "Farbe"]
BLANK = ["빈 화면", "пусто", "vacío", "vuoto", "vide", "leer"]


def quoted(value):
    return json.dumps(value, ensure_ascii=False)


def main():
    labels = Path("categories.txt").read_text(encoding="utf-8-sig").splitlines()
    base = Path("tools/translations")
    data = json.loads((base / "imported.json").read_text(encoding="utf-8"))
    overrides = list(csv.DictReader((base / "overrides.tsv").open(encoding="utf-8", newline=""), delimiter="\t"))
    if len({row["en"] for row in overrides}) != len(overrides):
        raise ValueError("Duplicate reviewed override")
    for row in overrides:
        if row["en"] not in labels:
            raise ValueError("Unknown override: " + row["en"])
        for language in LANGUAGES:
            data[language][row["en"]] = row[language]
    for language in LANGUAGES:
        if set(data[language]) != set(labels):
            raise ValueError("Incomplete translation dictionary for " + language)
        for label in labels:
            if not data[language][label].strip() or any(ord(c) < 32 for c in data[language][label]):
                raise ValueError(f"Invalid {language} translation for {label}")
    lines = [
        "import java.util.*;", "",
        "/** Fixed offline translations. Neural weights and class scores are never changed. */",
        "final class PixelArtTranslations {",
        "    private PixelArtTranslations() {}",
        '    static final String[] LANGUAGES = {"kr", "ru", "es", "it", "fr", "de"};',
        "    private static final String[] COLORS = {" + ", ".join(map(quoted, COLORS)) + "};",
        "    private static final String[][] LOCAL_COLORS = {",
    ]
    lines.extend("        {" + ", ".join(map(quoted, LOCAL_COLORS[lang])) + "}," for lang in LANGUAGES)
    lines.extend([
        "    };",
        "    private static final String[] COLOR_LABELS = {" + ", ".join(map(quoted, HEADERS)) + "};",
        "    private static final String[] BLANK = {" + ", ".join(map(quoted, BLANK)) + "};",
        "",
        "    static String language(String value) {",
        '        if (value == null || value.trim().isEmpty()) return "en";',
        "        String code = value.trim().toLowerCase(Locale.ROOT);",
        '        if (code.equals("ko")) code = "kr";',
        '        if (code.equals("en")) return code;',
        "        for (String supported : LANGUAGES) if (code.equals(supported)) return code;",
        '        throw new IllegalArgumentException("Supported languages: en, kr, ru, es, it, fr, de");',
        "    }",
        "",
        "    static String translate(String english, String language) {",
        "        String code = language(language);",
        '        if (code.equals("en")) return english;',
        "        int local = Arrays.asList(LANGUAGES).indexOf(code);",
        '        if (english.equals("blank")) return BLANK[local];',
        "        int space = english.indexOf(' ');",
        "        if (space < 0) return english;",
        "        int color = Arrays.asList(COLORS).indexOf(english.substring(0, space));",
        "        String[] category = Dictionary.OBJECTS.get(english.substring(space+1));",
        "        // Future, unknown vocabulary entries preserve the English verdict.",
        "        // All 1,800 categories in the bundled model are covered and tested.",
        "        if (color < 0 || category == null) return english;",
        '        return category[local] + " (" + COLOR_LABELS[local] + ": " + LOCAL_COLORS[local][color] + ")";',
        "    }",
        "",
        "    static boolean hasCategory(String english) { return Dictionary.OBJECTS.containsKey(english); }",
        "    static int categoryCount() { return Dictionary.OBJECTS.size(); }",
        "    private static final class Dictionary {",
        "        static final Map<String, String[]> OBJECTS = create();",
        "    }",
        "    private static Map<String, String[]> create() {",
        "        Map<String, String[]> result = new HashMap<String, String[]>();",
    ])
    for group in range((len(labels)+249)//250):
        lines.append(f"        load{group}(result);")
    lines.extend(["        return Collections.unmodifiableMap(result);", "    }", "",
                  "    private static void add(Map<String, String[]> target, String english, String... local) {",
                  '        if (local.length != 6 || target.put(english, local) != null) throw new IllegalStateException("Invalid translation table");',
                  "    }"])
    for first in range(0, len(labels), 250):
        lines.append(f"    private static void load{first//250}(Map<String, String[]> target) {{")
        for label in labels[first:first+250]:
            lines.append("        add(target, " + ", ".join(map(quoted, [label] + [data[lang][label] for lang in LANGUAGES])) + ");")
        lines.append("    }")
    lines.append("}")
    destination = Path("PixelArtTranslations.java")
    destination.write_text("\n".join(lines)+"\n", encoding="utf-8")
    with (base / "categories.tsv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["en"]+LANGUAGES)
        writer.writerows([label]+[data[lang][label] for lang in LANGUAGES] for label in labels)
    (base / "coverage.json").write_text(json.dumps({
        "categories": len(labels), "languages": LANGUAGES, "category_translations": len(labels)*6,
        "colors": len(COLORS), "color_translations": len(COLORS)*6, "blank_translations": 6,
        "reviewed_sense_overrides": len(overrides), "runtime_network_calls": 0,
        "vocabulary_sha256": hashlib.sha256(Path("categories.txt").read_bytes()).hexdigest(),
        "java_source_sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
        "source": "Machine-translated noun glossary with reviewed object-sense overrides; generation is development-only",
    }, indent=2)+"\n", encoding="utf-8")
    print(f"Embedded {len(labels)*6} category and {len(COLORS)*6} color translations; {len(overrides)} reviewed overrides")


if __name__ == "__main__":
    main()
