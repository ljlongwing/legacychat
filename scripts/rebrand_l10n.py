"""LegacyChat: rename FluffyChat in the translation files (lib/l10n/*.arb).

Translations come from FluffyChat's Weblate, so re-run this after merging
upstream changes, then `flutter gen-l10n`. Only values change, never keys.
"""
import glob
import json

REPLACE = [
    ("fluffychat.im", "github.com/ljlongwing/legacychat"),
    ("FluffyChat", "LegacyChat"),
    ("Fluffychat", "LegacyChat"),
]

for path in glob.glob("lib/l10n/*.arb"):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    changed = False
    for key, value in data.items():
        if key.startswith("@") or not isinstance(value, str):
            continue
        new = value
        for old, rep in REPLACE:
            new = new.replace(old, rep)
        if new != value:
            data[key] = new
            changed = True
    if changed:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False, indent=4)
            f.write("\n")
