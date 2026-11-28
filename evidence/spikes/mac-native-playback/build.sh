#!/bin/bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/../../.." && pwd)"
build_dir="$repo_dir/output/mac-native-playback"
app_dir="$build_dir/Shizzle Native Check.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
swiftc -O -parse-as-library \
  "$repo_dir/evidence/spikes/mac-native-playback/AudioOutputs.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/VideoPresentation.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/SharedLibrary.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/Publication.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/LibraryPopover.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/RemoteMixer.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/NativeDesign.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/NativeKeyboard.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/WorkflowDashboard.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/StageUI.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/SourceImport.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/NativePlayerApp.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/PlayerChecks.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/LibraryChecks.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/NativeUIChecks.swift" \
  "$repo_dir/evidence/spikes/mac-native-playback/NativePlayback.swift" \
  -o "$app_dir/Contents/MacOS/NativePlayback"
printf '%s\n' "$repo_dir" > "$app_dir/Contents/Resources/repository-path.txt"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>NativePlayback</string>
<key>CFBundleIdentifier</key><string>systems.shizzle.native-playback-check</string>
<key>CFBundleName</key><string>Shizzle Native Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [[ $# -gt 0 ]]; then
  python3 - "$1" "$app_dir/Contents/Resources/manifest-path.txt" <<'PY'
import sys
from pathlib import Path
manifest = Path(sys.argv[1]).resolve(strict=True)
Path(sys.argv[2]).write_text(str(manifest) + '\n')
PY
fi
printf '%s\n' "$app_dir"
