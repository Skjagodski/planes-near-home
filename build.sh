#!/bin/zsh
set -eu
cd "${0:A:h}"
STAGING=$(mktemp -d)
APP_BUILD="$STAGING/Planes Near Home.app"
mkdir -p build
mkdir -p "$APP_BUILD/Contents/MacOS" "$APP_BUILD/Contents/Resources"
for arch in arm64 x86_64; do
    xcrun swiftc -target "$arch-apple-macosx13.0" -module-cache-path "$PWD/build/cache" \
        -swift-version 5 -O -framework AppKit -framework MapKit \
        main.swift ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "build/$arch"
done
xcrun lipo -create build/arm64 build/x86_64 -output "$APP_BUILD/Contents/MacOS/PlanesNearHome"
cp Vliegtuigen.icns "$APP_BUILD/Contents/Resources/AppIcon.icns"
cp docs/Planes-Near-Home-1.38.pdf "$APP_BUILD/Contents/Resources/UserGuide.pdf"
cp docs/Opstartkaart-1.38.pdf "$APP_BUILD/Contents/Resources/Opstartkaart.pdf"
cp KLM78W.csv "$APP_BUILD/Contents/Resources/KLM78W.csv"
mkdir -p "$APP_BUILD/Contents/Resources/screenshots"
cp screenshots/replay-klm78w.png screenshots/replay-138.png "$APP_BUILD/Contents/Resources/screenshots/"
cp README.md "$APP_BUILD/Contents/Resources/README.md"
/usr/bin/python3 - "$APP_BUILD" <<'PY'
import plistlib,sys,pathlib
root=pathlib.Path(sys.argv[1])
info={'CFBundleIconFile':'AppIcon','CFBundleExecutable':'PlanesNearHome','CFBundleIdentifier':'io.github.skjagodski.planesnearhome','CFBundleName':'Planes Near Home','CFBundleDisplayName':'Planes Near Home','CFBundlePackageType':'APPL','CFBundleShortVersionString':'1.38.1','CFBundleVersion':'58','LSMinimumSystemVersion':'13.0','NSHighResolutionCapable':True,'NSPrincipalClass':'NSApplication'}
(root/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
PY
codesign --force --deep --sign - "$APP_BUILD"
codesign --verify --deep --strict "$APP_BUILD"
ditto --norsrc "$APP_BUILD" "build/Planes Near Home.app"
ditto -c -k --keepParent --norsrc "$APP_BUILD" "build/Planes-Near-Home-1.38.1.zip"
echo "$PWD/build/Planes Near Home.app"
