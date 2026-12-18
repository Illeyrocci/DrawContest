"""Development-only importer for downloaded dictionary translation responses.

Java runtime uses the generated literal table, never this importer or a service.
"""
import csv
import hashlib
import json
from pathlib import Path
import re

LANGUAGES = ["kr", "ru", "es", "it", "fr", "de"]


def main():
    labels = Path("categories.txt").read_text(encoding="utf-8-sig").splitlines()
    known = set(labels)
    translated = {lang: {} for lang in LANGUAGES}
    sources = []
    problems = []
    for path in sorted((Path.home() / "Downloads").glob("json*.txt"), key=lambda p: p.stat().st_mtime):
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, list) or not data or not isinstance(data[0], list):
            continue
        original = "".join(part[1] or "" for part in data[0])
        marker = re.search(r"NNLANG_(kr|ru|es|it|fr|de)_WORDS_(\d+)", original)
        if not marker:
            continue
        language = marker[1]
        sources.append({"file": path.name, "language": language, "batch": int(marker[2]),
                        "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
        for part in data[0]:
            source, target = (part[1] or "").strip(), (part[0] or "").strip()
            if source.startswith("NNLANG_"):
                continue
            source_lines, target_lines = source.splitlines(), target.splitlines()
            if len(source_lines) != len(target_lines):
                problems.append([language, source, target])
                continue
            for english, local in zip(source_lines, target_lines):
                english, local = english.strip(), re.sub(r"\s+", " ", local).strip()
                if english not in known or not local:
                    problems.append([language, english, local])
                    continue
                translated[language][english] = local
    output = Path("tools/translations")
    output.mkdir(exist_ok=True)
    missing = {language: [label for label in labels if label not in translated[language]] for language in LANGUAGES}
    identical = {language: [label for label in labels if translated[language].get(label, "").casefold() == label.casefold()]
                 for language in LANGUAGES}
    report = {"coverage": {lang: len(translated[lang]) for lang in LANGUAGES},
              "missing": missing, "identical_to_english": identical, "unaligned": problems, "sources": sources}
    (output / "import-report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (output / "imported.json").write_text(json.dumps(translated, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    with (output / "categories.tsv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["en"] + LANGUAGES)
        writer.writerows([label] + [translated[lang].get(label, "") for lang in LANGUAGES] for label in labels)
    print(json.dumps({"coverage": report["coverage"], "missing": missing, "unaligned": problems}, ensure_ascii=True))


if __name__ == "__main__":
    main()
