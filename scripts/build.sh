#!/usr/bin/env bash
# Build the relocatable Stebe macOS package (Blood 0.0.25 workspace + pinned SwiftSyntax lifter + optical redline).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="${1:-$root/dist/stebe}"
mkdir -p "$dest/canvas" "$dest/swift/StebeLayerExporter" "$dest/swift/OpticalRedline"
dest="$(cd "$dest" && pwd)"

(
    cd "$root"
    "${BLOOD:-blood}" build --release stebe.driver.main -o "$dest/stebe"
)
(
    cd "$root/tools/stebe-syntax"
    swift build -c release
    cp .build/release/stebe-syntax "$dest/stebe-syntax"
)
cp -R "$root/canvas/." "$dest/canvas/"
cp "$root/swift/OpticalRedline/optical_redline.swift" "$dest/swift/OpticalRedline/"
xcrun swiftc -O "$dest/swift/OpticalRedline/optical_redline.swift" -o "$dest/swift/OpticalRedline/optical_redline"
cd "$root/swift/StebeLayerExporter"
cp Info.plist InvisibleCatalystHost.swift IphoneSystemColourPalette.swift \
    IosCoreTextDynamicTypeInterposer.c RenderDynamicTypePreset.swift ScrollObservation.swift \
    LiveLayerToHtmlFragmentExporter.swift \
    StebeComponentBoundsBridge.swift StebeExporterHarnessMain.swift \
    retag_ios_macho_to_catalyst.sh run_stebe_storyboard.sh run_stebe_sim_storyboard.sh \
    "$dest/swift/StebeLayerExporter/"
printf 'Built %s/stebe and %s/stebe-syntax\n' "$dest" "$dest"
