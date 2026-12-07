#!/usr/bin/env python3
"""
Static verification script for AuralysGlass-iOS.
Runs on Windows, Linux, and macOS to verify Swift source structure,
balanced delimiters, conditional compilation blocks, asset catalogs,
Info.plist XML, and opaque 1024x1024 AppIcon compliance.
"""

import json
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def strip_swift_strings_and_comments(code: str) -> str:
    """Remove comments and string literals to safely check brace/paren balance."""
    out = []
    i = 0
    n = len(code)
    in_line_comment = False
    block_comment_depth = 0
    in_string = False
    in_multiline_string = False
    raw_hashes = 0

    while i < n:
        ch = code[i]
        nxt = code[i + 1] if i + 1 < n else ""

        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
                out.append("\n")
            i += 1
            continue

        if block_comment_depth > 0:
            if ch == "/" and nxt == "*":
                block_comment_depth += 1
                i += 2
            elif ch == "*" and nxt == "/":
                block_comment_depth -= 1
                i += 2
            else:
                if ch == "\n":
                    out.append("\n")
                i += 1
            continue

        if in_multiline_string:
            if code[i:i + 3] == '"""':
                in_multiline_string = False
                i += 3
            else:
                if ch == "\n":
                    out.append("\n")
                i += 1
            continue

        if in_string:
            if ch == "\\" and raw_hashes == 0:
                if nxt == "(":
                    # Keep string interpolation delimiters balanced as whitespace placeholder
                    i += 2
                    depth = 1
                    while i < n and depth > 0:
                        if code[i] == "(":
                            depth += 1
                        elif code[i] == ")":
                            depth -= 1
                        i += 1
                    continue
                i += 2
                continue
            if ch == '"':
                if raw_hashes == 0:
                    in_string = False
                    i += 1
                    continue
                elif code[i + 1:i + 1 + raw_hashes] == "#" * raw_hashes:
                    in_string = False
                    i += 1 + raw_hashes
                    raw_hashes = 0
                    continue
            i += 1
            continue

        # Detect raw strings #"..."#
        if ch == "#":
            j = i
            while j < n and code[j] == "#":
                j += 1
            if j < n and code[j] == '"':
                raw_hashes = j - i
                in_string = True
                i = j + 1
                continue

        if ch == "/" and nxt == "/":
            in_line_comment = True
            i += 2
            continue

        if ch == "/" and nxt == "*":
            block_comment_depth = 1
            i += 2
            continue

        if code[i:i + 3] == '"""':
            in_multiline_string = True
            i += 3
            continue

        if ch == '"':
            in_string = True
            raw_hashes = 0
            i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def check_swift_file(path: Path) -> list[str]:
    errors = []
    text = path.read_text(encoding="utf-8")
    cleaned = strip_swift_strings_and_comments(text)

    stack = []
    pairs = {")": "(", "]": "[", "}": "{"}
    for idx, ch in enumerate(cleaned):
        if ch in "([{":
            stack.append(ch)
        elif ch in ")]}":
            if not stack or stack[-1] != pairs[ch]:
                errors.append(f"{path.relative_to(ROOT)}: unmatched '{ch}'")
                break
            stack.pop()
    if stack:
        errors.append(f"{path.relative_to(ROOT)}: unclosed delimiters {stack}")

    # Verify #if / #endif balance
    if_count = len(re.findall(r"^\s*#if\b", text, flags=re.MULTILINE))
    endif_count = len(re.findall(r"^\s*#endif\b", text, flags=re.MULTILINE))
    if if_count != endif_count:
        errors.append(f"{path.relative_to(ROOT)}: unbalanced #if ({if_count}) vs #endif ({endif_count})")

    # Verify no hardcoded secret keys / cookies
    if re.search(r"SAPISID\s*=\s*[A-Za-z0-9_-]{12,}", text):
        errors.append(f"{path.relative_to(ROOT)}: potential hardcoded SAPISID cookie detected")

    return errors


def check_png_icon(path: Path) -> list[str]:
    errors = []
    if not path.exists():
        return [f"Missing AppIcon PNG: {path.relative_to(ROOT)}"]
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return [f"{path.relative_to(ROOT)}: invalid PNG signature"]
    w, h, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    if (w, h) != (1024, 1024):
        errors.append(f"{path.relative_to(ROOT)}: expected 1024x1024, got {w}x{h}")
    if color_type != 2:
        errors.append(f"{path.relative_to(ROOT)}: AppIcon must be opaque RGB (color_type=2), got {color_type}")
    return errors


def main() -> int:
    errors: list[str] = []

    # 1. Check required root files
    required_files = [
        ROOT / "project.yml",
        ROOT / "AuralysGlass" / "Info.plist",
        ROOT / ".github" / "workflows" / "build-ipa.yml",
        ROOT / "AuralysGlass" / "App" / "AuralysGlassApp.swift",
    ]
    for f in required_files:
        if not f.exists():
            errors.append(f"Missing required file: {f.relative_to(ROOT)}")

    # 2. Validate Info.plist XML
    plist_path = ROOT / "AuralysGlass" / "Info.plist"
    if plist_path.exists():
        try:
            ET.parse(plist_path)
        except ET.ParseError as exc:
            errors.append(f"Info.plist XML parse error: {exc}")

    # 3. Validate all JSON asset files
    for json_file in (ROOT / "AuralysGlass" / "Resources").rglob("*.json"):
        try:
            json.loads(json_file.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            errors.append(f"{json_file.relative_to(ROOT)}: invalid JSON ({exc})")

    # 4. Validate AppIcon 1024x1024 opaque RGB PNG
    icon_path = ROOT / "AuralysGlass" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
    errors.extend(check_png_icon(icon_path))

    # 5. Validate all Swift source & test files
    swift_files = sorted(ROOT.rglob("*.swift"))
    if len(swift_files) < 15:
        errors.append(f"Expected >= 15 Swift files, found {len(swift_files)}")

    for sf in swift_files:
        errors.extend(check_swift_file(sf))

    # 6. Validate Metal shader files
    metal_files = sorted(ROOT.rglob("*.metal"))
    if not metal_files:
        errors.append("Expected at least 1 Metal shader file (*.metal)")
    for mf in metal_files:
        errors.extend(check_swift_file(mf))
        mtext = mf.read_text(encoding="utf-8")
        has_stitchable = "[[ stitchable ]]" in mtext
        has_render_pipeline = ("vertex " in mtext and "fragment " in mtext)
        if not (has_stitchable or has_render_pipeline):
            errors.append(f"{mf.relative_to(ROOT)}: missing [[ stitchable ]] or vertex/fragment Metal entrypoints")

    if errors:
        print("VERIFICATION FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print(f"ALL CHECKS PASSED: {len(swift_files)} Swift files, {len(metal_files)} Metal shaders, Assets, Info.plist, AppIcon (1024x1024 RGB), and CI config verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
