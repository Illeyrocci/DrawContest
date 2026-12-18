"""Install pinned, official development wheels into the project-local interpreter."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

PINS = {
    "numpy-2.2.6-cp312-cp312-win_amd64.whl": "c1f9540be57940698ed329904db803cf7a402f3fc200bfe599334c9bd84a40b2",
    "pillow-11.2.1-cp312-cp312-win_amd64.whl": "14e33b28bf17c7a38eede290f77db7c664e4eb01f7869e37fa98a5aa95978941",
    "filelock-3.18.0-py3-none-any.whl": "c401f4f8377c4464e6db25fff06205fd89bdd83b65eb0488ed1b160f780e21de",
    "typing_extensions-4.13.2-py3-none-any.whl": "a439e7c04b49fec3e5d3e2beaa21755cadbbdc391694e28ccdd36ca4a1408f8c",
    "sympy-1.13.3-py3-none-any.whl": "54612cf55a62755ee71824ce692986f23c88ffa77207b30c1368eda4a7060f73",
    "mpmath-1.3.0-py3-none-any.whl": "a0b2b9fe80bbcd81a6647ff13108738cfb482d481d826cc0e02f5b35e5c88d2c",
    "networkx-3.4.2-py3-none-any.whl": "df5d4365b724cf81b8c6a7312509d0c22386097011ad1abe274afd5e9d3bbc5f",
    "jinja2-3.1.6-py3-none-any.whl": "85ece4451f492d0c13c5dd7c13a64681a86afae63a5f347908daf103ce6d2f67",
    "MarkupSafe-3.0.2-cp312-cp312-win_amd64.whl": "8e06879fc22a25ca47312fbe7c8264eb0b662f6db27cb2d3bbbc74b1df4b9b87",
    "fsspec-2025.3.2-py3-none-any.whl": "2daf8dc3d1dfa65b6aa37748d112773a7a08416f6c70d96b264c96476ecaf711",
    "setuptools-80.9.0-py3-none-any.whl": "062d34222ad13e0cc312a4c02d73f059e86a4acbfbdea8f8f76b28c99f306922",
}


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("downloads", type=Path)
    parser.add_argument("interpreter", type=Path)
    parser.add_argument("--torch", type=Path)
    args = parser.parse_args()
    destination = args.interpreter.resolve() / "Lib" / "site-packages"
    destination.mkdir(parents=True, exist_ok=True)
    installed = []
    files = [(args.downloads / name, expected) for name, expected in PINS.items()]
    if args.torch:
        files.append((args.torch, None))
    for wheel, expected in files:
        actual = digest(wheel)
        if expected and actual != expected:
            raise ValueError(f"SHA-256 mismatch for {wheel.name}")
        with zipfile.ZipFile(wheel) as archive:
            for member in archive.infolist():
                target = (destination / member.filename).resolve()
                if not target.is_relative_to(destination):
                    raise ValueError(f"Unsafe wheel path {member.filename}")
            archive.extractall(destination)
        installed.append({"file": str(wheel.resolve()), "sha256": actual, "bytes": wheel.stat().st_size})
        print(f"Installed {wheel.name}", flush=True)
    (args.interpreter / "python312._pth").write_text(
        "python312.zip\n.\nLib/site-packages\n../../tools\nimport site\n", encoding="ascii"
    )
    (args.interpreter / "installed-wheels.json").write_text(
        json.dumps(installed, indent=2) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
