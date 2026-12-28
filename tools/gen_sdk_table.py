#!/usr/bin/env python3
"""Generate lang/src/sdk_swiftui_table.blood from Apple's iOS SDK symbol graph.

Uses `xcrun swift-symbolgraph-extract` (structured JSON, zero regexes) over
SwiftUICore and SwiftUI so the Stebe compiler automatically knows every iOS 27
View/Shape/Text/Image/ToolbarContent/DynamicViewContent modifier, its official
SDK deprecation replacement, imperative/presentation boundaries, and ButtonRole
cases with zero user-facing sync command.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile

TARGET = "arm64-apple-ios27.0"
OWNER_TYPES = {
    "View",
    "Shape",
    "InsettableShape",
    "Text",
    "Image",
    "ToolbarContent",
    "DynamicViewContent",
}

# Stebe's two compiler-lowered declarative view modifiers (not in Apple SDK).
STEBE_CUSTOM_DECLARATIVE = {"role", "concentricBorder"}

# Declarative DynamicViewContent edit bindings that start with "on" but are NOT
# imperative lifecycle callbacks.
ALLOWED_ON_MODIFIERS = {"onDelete", "onMove"}

# Non-`on*` SDK modifiers that perform imperative side effects, raw gestures,
# environment/preference plumbing, or unmanaged modal/navigation presentation
# (all managed declaratively by Stebe `flow` state machines).
IMPERATIVE_OR_PRESENTATION_MODIFIERS = {
    "task",
    "refreshable",
    "gesture",
    "simultaneousGesture",
    "highPriorityGesture",
    "defersSystemGestures",
    "renameAction",
    "userActivity",
    "handlesExternalEvents",
    "transaction",
    "transformEnvironment",
    "transformPreference",
    "transformAnchorPreference",
    "anchorPreference",
    "overlayPreferenceValue",
    "backgroundPreferenceValue",
    "sheet",
    "fullScreenCover",
    "popover",
    "alert",
    "confirmationDialog",
    "dismissalConfirmationDialog",
    "navigationDestination",
    "inspector",
    "fileImporter",
    "fileExporter",
    "fileMover",
}


def blood_escape(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("$", "$$")
        .replace("\n", " ")
        .strip()
    )


def extract_sdk_data():
    sdk_path = subprocess.check_output(
        ["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True
    ).strip()
    sdk_name = os.path.basename(sdk_path)
    out_dir = tempfile.mkdtemp(prefix="stebe-sdk-sg-")
    try:
        for mod in ("SwiftUICore", "SwiftUI"):
            subprocess.run(
                [
                    "xcrun",
                    "swift-symbolgraph-extract",
                    "-module-name",
                    mod,
                    "-target",
                    TARGET,
                    "-sdk",
                    sdk_path,
                    "-output-dir",
                    out_dir,
                    "-omit-extension-block-symbols",
                    "-skip-synthesized-members",
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

        modifiers = {}
        button_roles = set()
        for fn in sorted(os.listdir(out_dir)):
            if not fn.endswith(".symbols.json"):
                continue
            with open(os.path.join(out_dir, fn), encoding="utf-8") as fh:
                data = json.load(fh)
            for sym in data.get("symbols", []):
                kind = sym.get("kind", {}).get("identifier", "")
                pc = sym.get("pathComponents", [])
                if (
                    len(pc) == 2
                    and pc[0] == "ButtonRole"
                    and kind == "swift.type.property"
                    and not pc[1].startswith("_")
                ):
                    button_roles.add(pc[1])
                if kind != "swift.method" or len(pc) != 2:
                    continue
                owner, raw_name = pc[0], pc[1]
                if owner not in OWNER_TYPES:
                    continue
                name = raw_name.split("(", 1)[0]
                if not name or name.startswith("_"):
                    continue
                modifiers.setdefault(name, []).append(sym)
        return sdk_name, modifiers, sorted(button_roles)
    finally:
        shutil.rmtree(out_dir)


def is_ios_deprecated(sym: dict) -> dict | None:
    for av in sym.get("availability", []):
        if av.get("domain") in ("iOS", "*", "Swift") and (
            "deprecated" in av or av.get("isUnconditionallyDeprecated")
        ):
            return av
    return None


def classify(modifiers: dict):
    deprecated = {}
    imperative = set()
    declarative = set(STEBE_CUSTOM_DECLARATIVE)

    for name, syms in sorted(modifiers.items()):
        non_depr = 0
        depr_meta = None
        for s in syms:
            d = is_ios_deprecated(s)
            if d is not None:
                if depr_meta is None:
                    depr_meta = d
            else:
                non_depr += 1

        if non_depr == 0 and depr_meta is not None:
            renamed = depr_meta.get("renamed")
            message = depr_meta.get("message")
            if renamed:
                repl = f".{renamed}"
            elif message:
                repl = message
            else:
                repl = "its modern SwiftUI replacement"
            deprecated[name] = repl
            continue

        if (
            (name.startswith("on") and name not in ALLOWED_ON_MODIFIERS)
            or name in IMPERATIVE_OR_PRESENTATION_MODIFIERS
            or name.endswith("Gesture")
        ):
            imperative.add(name)
        else:
            declarative.add(name)

    return sorted(declarative), sorted(imperative), sorted(deprecated.items())


def format_list_fn(fn_name: str, items: list[str], cols: int = 8) -> list[str]:
    lines = [f"priv fn {fn_name}(name: str) -> bool {{"]
    lines.append("    let items = [")
    for i in range(0, len(items), cols):
        chunk = ", ".join(f'"{x}"' for x in items[i : i + cols])
        lines.append(f"        {chunk},")
    lines.append("    ]")
    lines.append("    for x in items { if x == name { return true } }")
    lines.append("    false")
    lines.append("}")
    return lines


def emit_blood(sdk_name: str, declarative: list[str], imperative: list[str], deprecated: list[tuple[str, str]], button_roles: list[str]) -> str:
    # Split declarative list into 3 balanced buckets by first letter for fast lookup and tiny functions.
    b1 = [x for x in declarative if x[0] <= "g"]
    b2 = [x for x in declarative if "h" <= x[0] <= "p"]
    b3 = [x for x in declarative if x[0] >= "q"]

    lines = [
        "namespace stebe",
        "",
        f"// Auto-generated from Apple {sdk_name} ({TARGET}) via lang/scripts/gen_sdk_table.py.",
        "// Do not hand-edit: re-run `python3 lang/scripts/gen_sdk_table.py` on SDK updates.",
        "",
        "pub fn sdk_is_declarative_modifier(name: str) -> bool {",
        "    if name.is_empty() { return false }",
        "    let c = name.byte(0)",
        "    if c <= 103 { return sdk_decl_a_g(name) }",
        "    if c <= 112 { return sdk_decl_h_p(name) }",
        "    sdk_decl_q_z(name)",
        "}",
        "",
        "pub fn sdk_is_imperative_modifier(name: str) -> bool {",
        "    sdk_imperative_list(name)",
        "}",
        "",
        "pub fn sdk_deprecated_replacement(name: str) -> str {",
    ]
    for name, repl in deprecated:
        lines.append(f'    if name == "{name}" {{ return "{blood_escape(repl)}" }}')
    lines.extend([
        '    ""',
        "}",
        "",
        "pub fn sdk_is_valid_button_role(name: str) -> bool {",
        "    let roles = [" + ", ".join(f'"{r}"' for r in button_roles) + "]",
        "    for r in roles { if r == name { return true } }",
        "    false",
        "}",
        "",
    ])
    lines.extend(format_list_fn("sdk_decl_a_g", b1))
    lines.append("")
    lines.extend(format_list_fn("sdk_decl_h_p", b2))
    lines.append("")
    lines.extend(format_list_fn("sdk_decl_q_z", b3))
    lines.append("")
    lines.extend(format_list_fn("sdk_imperative_list", imperative))
    lines.append("")
    return "\n".join(lines)


def main():
    script_dir = os.path.dirname(os.path.abspath(__file__))
    out_path = os.path.normpath(os.path.join(script_dir, "..", "src", "sdk_swiftui_table.blood"))
    sdk_name, modifiers, button_roles = extract_sdk_data()
    declarative, imperative, deprecated = classify(modifiers)
    content = emit_blood(sdk_name, declarative, imperative, deprecated, button_roles)
    line_count = content.count("\n")
    if line_count > 350:
        sys.stderr.write(f"ERROR: generated {out_path} has {line_count} lines (> 350 limit)\n")
        sys.exit(1)
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write(content)
    print(
        f"Generated {out_path} ({line_count} lines) from {sdk_name}: "
        f"{len(declarative)} declarative, {len(imperative)} imperative/presentation, "
        f"{len(deprecated)} deprecated, {len(button_roles)} ButtonRole cases"
    )


if __name__ == "__main__":
    main()
