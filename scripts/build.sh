#!/usr/bin/env bash
# Build the relocatable macOS package. Only Apple SDK tools and protoc
# are required on the machine that runs the packaged compiler.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="${1:-$root/dist/stebe}"
mkdir -p "$dest/lang" "$dest/canvas" "$dest/swift/StebeLayerExporter"
dest="$(cd "$dest" && pwd)"

(
    cd "$root/lang"
    "${BLOOD:-blood}" pkg fetch
    "${BLOOD:-blood}" build --release -o "$dest/stebe"
)
cp -R "$root/canvas/." "$dest/canvas/"
cp "$root/lang/optical_redline.swift" "$dest/lang/"
xcrun swiftc -O "$dest/lang/optical_redline.swift" -o "$dest/lang/optical_redline"
cd "$root/swift/StebeLayerExporter"
cp Info.plist InvisibleCatalystHost.swift IphoneSystemColourPalette.swift \
    IosCoreTextDynamicTypeInterposer.c RenderDynamicTypePreset.swift ScrollObservation.swift \
    LiveLayerToHtmlFragmentExporter.swift \
    StebeComponentBoundsBridge.swift StebeExporterHarnessMain.swift \
    retag_ios_macho_to_catalyst.sh run_stebe_storyboard.sh run_stebe_sim_storyboard.sh \
    "$dest/swift/StebeLayerExporter/"
printf 'Built %s/stebe\n' "$dest"
