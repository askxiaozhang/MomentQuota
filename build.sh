#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
DEST="${1:-build}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/moment-reminder.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/MomentQuota.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macosx13.0 Sources/Core.swift Sources/main.swift -o "$APP/Contents/MacOS/Reminder" -framework AppKit -framework SwiftUI -framework UserNotifications
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>MomentQuota</string>
<key>CFBundleDisplayName</key><string>MomentQuota</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
<key>CFBundleIdentifier</key><string>io.github.momentquota.reminder</string>
<key>CFBundleExecutable</key><string>Reminder</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.5.0</string>
<key>CFBundleVersion</key><string>7</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
</dict></plist>
PLIST
xcrun swift Tools/make-icon.swift "$STAGE/AppIcon.iconset"
python3 - "$STAGE/AppIcon.iconset" "$APP/Contents/Resources/AppIcon.icns" <<'ICON'
from pathlib import Path
import struct, sys
source, dest = map(Path, sys.argv[1:])
chunks = []
for size, standard, retina in [(16, b'icp4', b'ic11'), (32, b'icp5', b'ic12'),
                               (128, b'ic07', b'ic13'), (256, b'ic08', b'ic14'),
                               (512, b'ic09', b'ic10')]:
    for suffix, tag in [('', standard), ('@2x', retina)]:
        png = (source / f'icon_{size}x{size}{suffix}.png').read_bytes()
        chunks.append(tag + struct.pack('>I', len(png) + 8) + png)
body = b''.join(chunks)
dest.write_bytes(b'icns' + struct.pack('>I', len(body) + 8) + body)
ICON
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
ditto --norsrc "$APP" "$DEST/MomentQuota.app"
python3 - "$APP" "$DEST/MomentQuota.zip" <<'PY'
from pathlib import Path
import sys, zipfile
app = Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(app.rglob('*')):
        archive.write(path, path.relative_to(app.parent))
PY
echo "$DEST/MomentQuota.app"
