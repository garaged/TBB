#!/usr/bin/env python3
"""Check TBB's app catalogs for missing Spanish strings and unsafe format changes."""
import collections
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FORMAT = re.compile(r"%(?:(\d+)\$)?(lld|ld|d|@|f)")
SWIFT_LITERAL = re.compile(
    r'(?:Text|Label|Button|Picker|Section|TextField|SecureField|DatePicker|'
    r'ContentUnavailableView|ProgressView|Toggle|navigationTitle|accessibilityLabel|'
    r'accessibilityHint|alert|confirmationDialog)\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"'
)
LOCALIZED_LITERAL = re.compile(r'String\(localized:\s*"([^"\\]*(?:\\.[^"\\]*)*)"')


def placeholders(text):
    result = []
    sequential = 0
    for match in FORMAT.finditer(text.replace("%%", "")):
        index, kind = match.groups()
        if index is None:
            sequential += 1
            index = sequential
        result.append((int(index), kind))
    return collections.Counter(result)


def check_catalog(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("sourceLanguage") != "en":
        raise ValueError(f"{path}: expected English source language")
    for key, entry in data["strings"].items():
        unit = entry.get("localizations", {}).get("es", {}).get("stringUnit", {})
        translated = unit.get("value", "")
        if unit.get("state") != "translated" or not translated:
            raise ValueError(f"{path}: missing Spanish translation for {key!r}")
        if placeholders(key) != placeholders(translated):
            raise ValueError(f"{path}: format placeholders differ for {key!r}")
    return data["strings"]


def main():
    strings = check_catalog(ROOT / "Apps/TBB/Localizable.xcstrings")
    info = check_catalog(ROOT / "Apps/TBB/InfoPlist.xcstrings")
    if "NSFaceIDUsageDescription" not in info:
        raise ValueError("Missing localized Face ID usage description")
    missing = set()
    for path in (ROOT / "Sources/TBBAppShell").glob("*.swift"):
        content = path.read_text(encoding="utf-8")
        for pattern in (SWIFT_LITERAL, LOCALIZED_LITERAL):
            for match in pattern.finditer(content):
                key = match.group(1)
                if r"\(" not in key and key and key not in strings:
                    missing.add((path.name, key))
    if missing:
        raise ValueError("Missing catalog entries: " + repr(sorted(missing)))
    watch_source = ROOT / "Apps/TBBWatch/TBBWatchApp.swift"
    watch_catalog = ROOT / "Apps/TBBWatch/es.lproj/Localizable.strings"
    translated = set(re.findall(r'^"([^"]+)"\s*=\s*"[^"]+";', watch_catalog.read_text(encoding="utf-8"), re.MULTILINE))
    watch_keys = {match.group(1) for match in SWIFT_LITERAL.finditer(watch_source.read_text(encoding="utf-8"))}
    missing_watch = watch_keys - translated - {"TBB"}
    if missing_watch:
        raise ValueError("Missing Watch Spanish translations: " + repr(sorted(missing_watch)))
    print(f"Localization check passed for {len(strings)} app strings and Face ID usage text.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
