#!/usr/bin/env bash
# Genuine iOS Simulator storyboard capture for compiled `.stebe` applications.
# Renders every screen, sheet, alert, confirmationDialog, Picker, DatePicker, and TabView using
# Apple's actual iPhone iOS UIKit & Liquid Glass engine (zero Mac Catalyst chrome discrepancies).
#
# Usage: run_stebe_sim_storyboard.sh <swiftDir> <storyboardHostSwift> <outDir> [simUDID]

set -euo pipefail

if [[ $# -lt 3 ]]; then
    echo "Usage: $0 <swiftDir> <storyboardHostSwift> <outDir> [simUDID]" >&2
    exit 2
fi

SWIFT_DIR="$1"
STORYBOARD_HOST_SWIFT="$2"
OUT_DIR="$3"
SIM_UDID="${4:-${STEBE_SIM_UDID:-booted}}"

mkdir -p "$OUT_DIR/renders"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE_ROOT="${TMPDIR:-/tmp}/stebe-sim-storyboard-cache-v3"
mkdir -p "$CACHE_ROOT/core" "$CACHE_ROOT/dylib" "$CACHE_ROOT/hosts"

SDK_PATH="$(xcrun --sdk iphonesimulator --show-sdk-path)"
IOS_SDK_VERSION="${STEBE_IOS_SDK_VERSION:-$(xcrun --sdk iphonesimulator --show-sdk-version)}"
IOS_DEPLOYMENT_TARGET="${STEBE_IOS_DEPLOYMENT_TARGET:-27.0}"
TARGET_TRIPLE="arm64-apple-ios${IOS_DEPLOYMENT_TARGET}-simulator"
BUNDLE_ID="local.stebe.sim-storyboard-host"

eval "$(python3 - "$SWIFT_DIR" "$STORYBOARD_HOST_SWIFT" "$SCRIPT_DIR" "$IOS_SDK_VERSION:$IOS_DEPLOYMENT_TARGET" <<'PY'
import hashlib, pathlib, shlex, sys

swift_dir = pathlib.Path(sys.argv[1]).resolve()
storyboard_host = pathlib.Path(sys.argv[2]).resolve()
exp_dir = pathlib.Path(sys.argv[3]).resolve()
sdk_ver = sys.argv[4]

def file_has_at_main(txt: str) -> bool:
    for line in txt.splitlines():
        if line.lstrip().startswith("@main"):
            return True
    return False

host_text = storyboard_host.read_text(encoding="utf-8", errors="ignore")
host_has_main = file_has_at_main(host_text)

app_swift_files = []
has_component_bounds_key = False
has_text_bounds_key = False
has_control_bounds_key = False
has_export_modal_hook = False
for p in sorted(swift_dir.glob("*.swift")):
    rp = p.resolve()
    if rp == storyboard_host or p.name == storyboard_host.name:
        continue
    txt = p.read_text(encoding="utf-8", errors="ignore")
    if host_has_main and p.name == "Application.swift" and file_has_at_main(txt):
        continue
    if "struct StebeComponentBoundsKey" in txt:
        has_component_bounds_key = True
    if "struct StebeTextBoundsKey" in txt:
        has_text_bounds_key = True
    if "struct StebeControlBoundsKey" in txt:
        has_control_bounds_key = True
    if "StebeExportModalHook" in txt:
        has_export_modal_hook = True
    app_swift_files.append(str(rp))
if "struct StebeComponentBoundsKey" in host_text:
    has_component_bounds_key = True
if "struct StebeTextBoundsKey" in host_text:
    has_text_bounds_key = True
if "struct StebeControlBoundsKey" in host_text:
    has_control_bounds_key = True
if "StebeExportModalHook" in host_text:
    has_export_modal_hook = True

exp_files = [
    str(exp_dir / "InvisibleCatalystHost.swift"),
    str(exp_dir / "IphoneSystemColourPalette.swift"),
    str(exp_dir / "LiveLayerToHtmlFragmentExporter.swift"),
    str(exp_dir / "StebeExporterHarnessMain.swift"),
]

def hash_files(tag, paths):
    h = hashlib.sha256()
    h.update(tag.encode())
    for p_str in paths:
        p = pathlib.Path(p_str)
        h.update(p.name.encode())
        h.update(b"\0")
        h.update(p.read_bytes())
        h.update(b"\0")
    return h.hexdigest()[:20]

dylib_src = str(exp_dir / "IosCoreTextDynamicTypeInterposer.c")
dylib_hash = hash_files(f"sim-dylib-v3:{sdk_ver}:", [dylib_src])
core_hash = hash_files(f"sim-core-v3:{sdk_ver}:", exp_files)
app_inputs = app_swift_files + [str(storyboard_host)]
bridge_flags = f"{int(has_component_bounds_key)}:{int(has_text_bounds_key)}:{int(has_control_bounds_key)}:{int(has_export_modal_hook)}"
host_hash = hash_files(f"sim-host-v3:{sdk_ver}:{dylib_hash}:{core_hash}:{bridge_flags}:", app_inputs)

print(f"DYLIB_HASH={shlex.quote(dylib_hash)}")
print(f"CORE_HASH={shlex.quote(core_hash)}")
print(f"HOST_HASH={shlex.quote(host_hash)}")
print(f"HAS_COMPONENT_BOUNDS_KEY={1 if has_component_bounds_key else 0}")
print(f"HAS_TEXT_BOUNDS_KEY={1 if has_text_bounds_key else 0}")
print(f"HAS_CONTROL_BOUNDS_KEY={1 if has_control_bounds_key else 0}")
print(f"HAS_EXPORT_MODAL_HOOK={1 if has_export_modal_hook else 0}")
print("EXP_INPUTS=(" + " ".join(shlex.quote(p) for p in exp_files) + ")")
print("APP_INPUTS=(" + " ".join(shlex.quote(p) for p in app_inputs) + ")")
PY
)"

DYLIB_PATH="$CACHE_ROOT/dylib/libStebeSimInterposer-${DYLIB_HASH}.dylib"
CORE_DIR="$CACHE_ROOT/core/$CORE_HASH"
CORE_OBJ="$CORE_DIR/StebeLayerExporterCore.o"
CACHE_DIR="$CACHE_ROOT/hosts/$HOST_HASH"
APP_BUNDLE="$CACHE_DIR/StebeSimStoryboardHost.app"

if [[ ! -f "$DYLIB_PATH" ]]; then
    DYLIB_TMP="$(mktemp -d "${TMPDIR:-/tmp}/stebe-sim-dylib.XXXXXX")"
    xcrun --sdk iphonesimulator clang \
        -isysroot "$SDK_PATH" \
        -target "$TARGET_TRIPLE" \
        -dynamiclib \
        -install_name @rpath/libStebeSimInterposer.dylib \
        "$SCRIPT_DIR/IosCoreTextDynamicTypeInterposer.c" \
        -framework CoreText \
        -framework CoreGraphics \
        -framework CoreFoundation \
        -o "$DYLIB_TMP/libStebeSimInterposer.dylib"
    codesign -s - --force "$DYLIB_TMP/libStebeSimInterposer.dylib" >/dev/null 2>&1
    mv "$DYLIB_TMP/libStebeSimInterposer.dylib" "$DYLIB_PATH"
    rm -r "$DYLIB_TMP"
fi

if [[ ! -f "$CORE_OBJ" ]]; then
    CORE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/stebe-sim-core.XXXXXX")"
    xcrun --sdk iphonesimulator swiftc \
        -sdk "$SDK_PATH" \
        -target "$TARGET_TRIPLE" \
        -swift-version 6 \
        -parse-as-library \
        -whole-module-optimization \
        -Onone \
        -D STEBE_EXPORT_HOST \
        -D STEBE_NATIVE_STORYBOARD_ONLY \
        -module-name StebeLayerExporterCore \
        -emit-module \
        -emit-module-path "$CORE_TMP/StebeLayerExporterCore.swiftmodule" \
        -emit-object \
        "${EXP_INPUTS[@]}" \
        -o "$CORE_TMP/StebeLayerExporterCore.o"

    mkdir -p "$CACHE_ROOT/core"
    if [[ -d "$CORE_DIR" ]]; then rm -r "$CORE_DIR"; fi
    mv "$CORE_TMP" "$CORE_DIR"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
    BUILD_TMP="$(mktemp -d "${TMPDIR:-/tmp}/stebe-sim-build.XXXXXX")"
    mkdir -p "$BUILD_TMP/StebeSimStoryboardHost.app/Frameworks"
    cp "$DYLIB_PATH" "$BUILD_TMP/StebeSimStoryboardHost.app/Frameworks/libStebeSimInterposer.dylib"
    cat > "$BUILD_TMP/StebeSimStoryboardHost.app/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>StebeSimStoryboardHost</string>
<key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
<key>CFBundleName</key><string>StebeSimStoryboardHost</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>${IOS_DEPLOYMENT_TARGET}</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
</dict>
</dict></plist>
EOF

    EXTRA_HOST_INPUTS=()
    if [[ "$HAS_COMPONENT_BOUNDS_KEY" -eq 1 || "$HAS_TEXT_BOUNDS_KEY" -eq 1 || "$HAS_CONTROL_BOUNDS_KEY" -eq 1 || "$HAS_EXPORT_MODAL_HOOK" -eq 1 ]]; then
        BRIDGE_SWIFT="$BUILD_TMP/StebeComponentBoundsBridge.swift"
        python3 - "$BRIDGE_SWIFT" "$HAS_COMPONENT_BOUNDS_KEY" "$HAS_TEXT_BOUNDS_KEY" "$HAS_CONTROL_BOUNDS_KEY" "$HAS_EXPORT_MODAL_HOOK" <<'PY'
import pathlib, sys

out_path = pathlib.Path(sys.argv[1])
has_comp = sys.argv[2] == "1"
has_text = sys.argv[3] == "1"
has_ctrl = sys.argv[4] == "1"
has_modal = sys.argv[5] == "1"

lines = [
    "#if STEBE_EXPORT_HOST",
    "import Foundation",
    "import SwiftUI",
    "import StebeLayerExporterCore",
    "",
    "@MainActor",
    "@objc(StebeComponentBoundsBridge)",
    "final class StebeComponentBoundsBridge: NSObject {",
    "    @objc static func install() {",
    "        StebeExporterJobRegistry.preferenceCollectorWrapper = { content, collector in",
    "            var wrapped = content",
]
if has_comp:
    lines += [
        "            wrapped = AnyView(",
        "                wrapped.backgroundPreferenceValue(StebeComponentBoundsKey.self) { entries in",
        "                    GeometryReader { proxy in",
        "                        let rootOrigin = proxy.frame(in: .global).origin",
        "                        let resolved = entries.map { entry in",
        "                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)",
        "                            return ResolvedComponentInstanceBounds(",
        "                                instanceId: entry.instanceID,",
        "                                componentName: entry.componentName,",
        "                                recordId: entry.recordID,",
        "                                framePt: rect",
        "                            )",
        "                        }",
        "                        let _ = collector.updateRootOrigin(rootOrigin)",
        "                        let _ = collector.updateComponentBounds(resolved)",
        "                        Color.clear",
        "                    }",
        "                }",
        "            )",
    ]
if has_text:
    lines += [
        "            wrapped = AnyView(",
        "                wrapped.backgroundPreferenceValue(StebeTextBoundsKey.self) { entries in",
        "                    GeometryReader { proxy in",
        "                        let rootOrigin = proxy.frame(in: .global).origin",
        "                        let resolved = entries.map { entry in",
        "                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)",
        "                            return ResolvedTextBounds(",
        "                                text: entry.text,",
        "                                copyKey: entry.copyKey,",
        "                                framePt: rect",
        "                            )",
        "                        }",
        "                        let _ = collector.updateRootOrigin(rootOrigin)",
        "                        let _ = collector.updateTrackedTexts(resolved)",
        "                        Color.clear",
        "                    }",
        "                }",
        "            )",
    ]
if has_ctrl:
    lines += [
        "            wrapped = AnyView(",
        "                wrapped.backgroundPreferenceValue(StebeControlBoundsKey.self) { entries in",
        "                    GeometryReader { proxy in",
        "                        let rootOrigin = proxy.frame(in: .global).origin",
        "                        let resolved = entries.map { entry in",
        "                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)",
        "                            return ResolvedControlBounds(",
        "                                controlId: entry.controlID,",
        "                                label: entry.label,",
        "                                framePt: rect",
        "                            )",
        "                        }",
        "                        let _ = collector.updateRootOrigin(rootOrigin)",
        "                        let _ = collector.updateTrackedControls(resolved)",
        "                        Color.clear",
        "                    }",
        "                }",
        "            )",
    ]
lines += [
    "            return wrapped",
    "        }",
]
if has_modal:
    lines += [
        "        StebeExportModalHook.wrapSheet = { sheetContent in",
        "            StebeExporterJobRegistry.wrapModalSheetContent(sheetContent)",
        "        }",
    ]
lines += [
    "    }",
    "}",
    "#endif",
    "",
]
out_path.write_text("\n".join(lines), encoding="utf-8")
PY
        EXTRA_HOST_INPUTS+=("$BRIDGE_SWIFT")
    fi

    xcrun --sdk iphonesimulator swiftc \
        -sdk "$SDK_PATH" \
        -target "$TARGET_TRIPLE" \
        -swift-version 6 \
        -parse-as-library \
        -Onone \
        -I "$CORE_DIR" \
        -L "$BUILD_TMP/StebeSimStoryboardHost.app/Frameworks" \
        -lStebeSimInterposer \
        -Xlinker -rpath -Xlinker @executable_path/Frameworks \
        -D STEBE_EXPORT_HOST \
        -D STEBE_NATIVE_STORYBOARD_ONLY \
        -module-name StebeSimStoryboardHost \
        "${APP_INPUTS[@]}" \
        "${EXTRA_HOST_INPUTS[@]}" \
        "$CORE_OBJ" \
        -o "$BUILD_TMP/StebeSimStoryboardHost.app/StebeSimStoryboardHost"

    codesign -s - --force "$BUILD_TMP/StebeSimStoryboardHost.app/Frameworks/libStebeSimInterposer.dylib" >/dev/null 2>&1
    codesign -s - --force "$BUILD_TMP/StebeSimStoryboardHost.app" >/dev/null 2>&1
    mkdir -p "$CACHE_DIR"
    if [[ -d "$APP_BUNDLE" ]]; then rm -r "$APP_BUNDLE"; fi
    mv "$BUILD_TMP/StebeSimStoryboardHost.app" "$APP_BUNDLE"
    rm -r "$BUILD_TMP"
fi

ABS_RENDERS="$(cd "$OUT_DIR/renders" && pwd)"
rm -f "$ABS_RENDERS/_stebe_export_done"

xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl install "$SIM_UDID" "$APP_BUNDLE"
SIMCTL_CHILD_STEBE_EXPORT_OUTPUT_DIR="$ABS_RENDERS" \
SIMCTL_CHILD_STEBE_STORYBOARD_APPEARANCES="${STEBE_STORYBOARD_APPEARANCES:-light}" \
    xcrun simctl launch --console "$SIM_UDID" "$BUNDLE_ID"

if [[ ! -f "$ABS_RENDERS/_stebe_export_done" ]]; then
    echo "run_stebe_sim_storyboard.sh: simulator export did not complete cleanly" >&2
    exit 1
fi
rm -f "$ABS_RENDERS/_stebe_export_done"
