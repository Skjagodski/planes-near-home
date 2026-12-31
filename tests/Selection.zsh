#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build
stage=$(mktemp -d "$PWD/build/selection.XXXXXX")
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
tracker.flights = try parse(Data(#"{"ac":[{"hex":"abc123","flight":"TEST1","lat":52.34,"lon":4.74,"seen_pos":1},{"hex":"486a30","flight":"LIFELN1","lat":52.29,"lon":4.82,"seen_pos":1}]}"#.utf8))
tracker.fetched = Date()
tracker.updateFlights()
win.contentView!.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(0.35))
let a = tracker.listed[0], b = tracker.listed[1]
tracker.closest[a.hex] = (1,Date(),home)
func checkReset() {
    tracker.updateFlights()
    precondition(tracker.selection == nil && tracker.table.selectedRow == -1)
    precondition(tracker.ray == nil && tracker.passageMarker == nil && !tracker.infoButton.isEnabled)
    precondition(tracker.detail.stringValue.hasPrefix("Select an aircraft"))
    precondition(tracker.closest[a.hex] != nil && tracker.planes.count == 2)
}
func mouse(_ type:NSEvent.EventType,_ p:NSPoint) {
    win.sendEvent(NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!)
}
func click(_ p:NSPoint) { mouse(.leftMouseDown,p); mouse(.leftMouseUp,p) }
tracker.choose(a.hex)
precondition(tracker.infoButton.isEnabled && tracker.passageMarker != nil && tracker.ray != nil)
win.sendEvent(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:win.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!)
checkReset()
print("PASS Esc and refresh")
tracker.choose(a.hex)
click(NSPoint(x:700,y:310))
precondition(tracker.selection == a.hex)
let blank = NSPoint(x:115,y:140)
mouse(.leftMouseDown,blank)
mouse(.leftMouseDragged,NSPoint(x:125,y:150))
mouse(.leftMouseUp,blank)
precondition(tracker.selection == a.hex)
click(blank)
checkReset()
print("PASS blank map, drag and outside map")
for f in [a,b] {
    tracker.choose(f.hex)
    let p = mapView.convert(f.coordinate,toPointTo:nil)
    print("map",p, mapView.view(for:tracker.planes[f.hex]!) != nil)
    precondition(mapView.bounds.contains(p))
    precondition(tracker.canClear(at:p,selected:f.hex))
    click(p)
    tracker.updateFlights()
    tracker.mapView(mapView,didSelect: PlaneView(annotation: tracker.planes[f.hex],reuseIdentifier:nil))
    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    checkReset()
    mouse(.leftMouseDown,p)
    tracker.mapView(mapView,didSelect: PlaneView(annotation: tracker.planes[f.hex],reuseIdentifier:nil))
    mouse(.leftMouseUp,p)
    precondition(tracker.selection == f.hex)
    tracker.clearSelection()
}
print("PASS repeated aircraft and helicopter clicks")
tracker.choose(a.hex)
let otherPoint = mapView.convert(b.coordinate,toPointTo:nil)
mouse(.leftMouseDown,otherPoint)
tracker.mapView(mapView,didSelect: PlaneView(annotation: tracker.planes[b.hex],reuseIdentifier:nil))
mouse(.leftMouseUp,otherPoint)
precondition(tracker.selection == b.hex && tracker.infoButton.isEnabled)
print("PASS switching to another aircraft")
tracker.clearSelection()
let list = tracker.table
list.frame = NSRect(x:600,y:100,width:290,height:360)
list.headerView = nil
list.rowHeight = 48
list.tableColumns[0].width = 280
list.target = tracker
list.action = #selector(App.frameClickedFlight)
let scroll = NSScrollView(frame:list.frame)
scroll.documentView = list
win.contentView!.addSubview(scroll)

list.reloadData()
win.contentView!.layoutSubtreeIfNeeded()
func clickRow(_ i:Int) {
    let point = list.convert(NSPoint(x:80,y:list.rect(ofRow:i).midY),to:nil)
    click(point)
}
for (index,f) in [a,b].enumerated() {
    tracker.choose(f.hex)
    tracker.updateFlights()
    clickRow(index)
    checkReset()
}
print("PASS Nearest aircraft: repeat after refresh for plane and helicopter")
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test"
