#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build
stage=$(mktemp -d "$PWD/build/fade.XXXXXX")
sed '/^if CommandLine.arguments.contains("--self-test")/,$d' main.swift > "$stage/main.swift"
cat >> "$stage/main.swift" <<'SWIFT'
_ = NSApplication.shared
let tracker = App()
let win = FlightWindow(contentRect:NSRect(x:0,y:0,width:900,height:600),styleMask:[.titled],backing:.buffered,defer:false)
tracker.window = win
win.tracker = tracker
let mapView = tracker.map
mapView.frame = NSRect(x:0,y:0,width:600,height:600)
win.contentView!.addSubview(mapView)
mapView.delegate = tracker
mapView.setRegion(MKCoordinateRegion(center:home,latitudinalMeters:20000,longitudinalMeters:20000),animated:false)
tracker.table.dataSource = tracker
tracker.table.delegate = tracker
tracker.table.addTableColumn(NSTableColumn(identifier:.init("flight")))
let snapshot = ISO8601DateFormatter().date(from:"2026-12-31T09:48:19Z")!
let local = Data(#"{"ac":[{"hex":"4BA950","flight":"THY8VH","lat":52.31922,"lon":4.82064,"seen_pos":0},{"hex":"4BC8C5","flight":"PGT1251","lat":52.31913,"lon":4.819,"seen_pos":0}]}"#.utf8)
let flights130 = try parse(local)
let now130 = Date()
for f in flights130 {
    let last = ISO8601DateFormatter().date(from:f.call == "THY8VH" ? "2026-12-31T09:44:28Z" : "2026-12-31T09:47:02Z")!
    tracker.localPlanes[f.hex] = (f,now130.addingTimeInterval(last.timeIntervalSince(snapshot)))
}
tracker.updateLocal(now130)
tracker.updateOpacities(now130)
let old = tracker.planes[flights130.first { $0.call == "THY8VH" }!.hex]!
let recent = tracker.planes[flights130.first { $0.call == "PGT1251" }!.hex]!
print("THY8VH",old.opacity,"PGT1251",recent.opacity)
precondition(abs(old.opacity - 0.39733) < 0.001 && abs(recent.opacity - 0.808) < 0.001)
func centreAlpha(_ plane:Plane, selected:Bool) -> CGFloat {
    let v = PlaneView(annotation:plane,reuseIdentifier:nil)
    v.chosen = selected
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:40,pixelsHigh:40,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.colorAt(x:20,y:20)!.alphaComponent
}
for p in [old,recent] {
    for selected in [true,false] {precondition(abs(centreAlpha(p,selected:selected)-p.opacity)<0.01)}
}
let historical = Plane(old.flight)
precondition(centreAlpha(historical,selected:false) == 1)
tracker.localPlanes[old.flight.hex] = (old.flight,now130)
tracker.updateOpacities(now130)
precondition(old.opacity == 1)
tracker.updateLocal(now130.addingTimeInterval(600))
precondition(tracker.planes.isEmpty)
for isLocal in [true,false] {
    let delay = isLocal ? 5 : 180
    var prev:CGFloat = 1
    for t in 0..<(isLocal ? 600 : 900) {
        let opacity = Plane.opacity(age:Double(t),local:isLocal)
        precondition(t <= delay ? opacity == 1 : opacity < prev && opacity >= 0.1)
        prev = opacity
    }
}
print("PASS: actual symbol opacity, selection, fresh report, expiry, history and both polling intervals")
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test"
