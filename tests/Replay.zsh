#!/bin/zsh
set -eu
cd "$0:A:h:h"
mkdir -p build
stage=$(mktemp -d "$PWD/build/replay.XXXXXX")
sed '/^if CommandLine.arguments.contains("--self-test")/,$d' main.swift > "$stage/main.swift"
cp KLM78W.csv "$stage"
cat >> "$stage/main.swift" <<'SWIFT'
_ = NSApplication.shared
let tracker = App()
let folder = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("fixture")
let book = PassageBook(folder:folder)
tracker.passages = book
let samples = try ReplayPoint.example(URL(fileURLWithPath:"KLM78W.csv"))
precondition(samples.count == 46 && samples.filter(\.ground).count == 39)
let lines = ReplayPoint.lines(samples)
precondition(lines.map(\.pointCount) == [7,39])
let start = Date().addingTimeInterval(-760)
func feed(_ p:ReplayPoint, offset:Double = 0) {
    let t = start.addingTimeInterval(p.time.timeIntervalSince(samples[0].time)+offset)
    let f = Flight(hex:"486953",call:"KLM78W",registration:"PH-NXX",type:"E295",coordinate:p.coordinate,
        altitude:p.ground ? nil : 1000,speed:p.ground ? 0 : 100,track:p.ground ? 0 : 118,climb:nil,ground:p.ground,seen:0,supplemental:p.supplement)
    tracker.recordLocal(f,at:t,now:t)
}
let win = FlightWindow(contentRect:.init(x:0,y:0,width:620,height:460),styleMask:[.titled],backing:.buffered,defer:false)
tracker.window = win
win.contentView = tracker.replay.attach(tracker.map)
tracker.map.delegate = tracker
tracker.map.showsZoomControls = true
tracker.table.addTableColumn(NSTableColumn(identifier:.init("flight")))
tracker.table.delegate = tracker; tracker.table.dataSource = tracker
tracker.airborne.state = .off
for p in samples.dropLast() { feed(p) }
tracker.updateLocal(Date())
tracker.choose("486953")
let r = tracker.replay
precondition(r.points.count == 45)
func checkLayout(_ replay: Replay) {
    replay.bar.window!.contentView!.layoutSubtreeIfNeeded()
    precondition(replay.bar.bounds.height >= 40 && replay.slider.bounds.width >= 110)
    let maps = replay.bar.superview!.subviews.compactMap { $0 as? MKMapView }
    precondition(maps.count == (replay.active ? 2 : 1))
    for map in maps {
        precondition(map.frame.minY == replay.bar.frame.maxY && map.frame.height > 100)
    }
}
for size in [NSSize(width:590,height:460),NSSize(width:840,height:800)] {
    win.setContentSize(size)
    checkLayout(r)
}
tracker.clearSelection()
win.contentView!.layoutSubtreeIfNeeded()
precondition(r.bar.isHidden && tracker.map.frame == win.contentView!.bounds)
tracker.choose("486953")
checkLayout(r)
r.slider.doubleValue = 1; r.scrub()
precondition(r.measurements.stringValue.contains("305 m") && r.measurements.stringValue.contains("185 km/h") && r.measurements.stringValue.contains("118°"))
r.slider.doubleValue = 7; r.scrub()
precondition(r.measurements.stringValue.contains("Ground") && r.measurements.stringValue.contains("0 km/h") && r.measurements.stringValue.contains("000°"))
checkLayout(r)
precondition(r.position?.latitude == samples[7].coordinate.latitude)
precondition(r.active && r.label.stringValue.contains("Gap"))
feed(samples.last!)
tracker.updateLocal(Date())
precondition(r.index == 7 && r.points.count == 45)
r.toggle()
RunLoop.current.run(until:Date().addingTimeInterval(1.5))
precondition(r.index > 7 && r.playing)
r.toggle()
precondition(!r.playing)
r.back()
tracker.updateFlights()
precondition(!r.active && r.points.count == 46 && r.index == 45)
let saved = book.savedPassages()
precondition(saved.count == 1 && saved[0].call == "KLM78W")
let archived = book.positions(saved[0])
precondition(archived.count == 46 && archived.last!.supplement && archived.last!.coordinate.latitude == 52.301602)
precondition(archived.first?.altitude == 1000 && archived.first?.speed == 100 && archived.first?.track == 118)
precondition(archived.last?.speed == 0 && archived.last?.track == 0 && archived.last?.altitude == nil)
precondition(samples.first!.readout.contains("Altitude —"))
book.show()
func descendants(_ v:NSView) -> [NSView] { [v] + v.subviews.flatMap { descendants($0) } }
let content = book.replay.bar.window!.contentView!
content.layoutSubtreeIfNeeded()
let views = descendants(content)
let duration = views.compactMap { $0 as? NSPopUpButton }.first { $0.itemTitles.contains("Unlimited") }!
let keep = views.compactMap { $0 as? NSButton }.first { $0.title=="Keep this track forever" }!
let table = views.compactMap { $0 as? NSTableView }.first!
precondition(!keep.isEnabled && duration.title=="1 month")
table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
precondition(keep.isEnabled && keep.state == .off)
keep.performClick(nil)
precondition(keep.state == .on && book.savedPassages()[0].kept)
duration.selectItem(withTitle:"Unlimited")
_ = duration.sendAction(duration.action,to:duration.target)
precondition(PassageBook(folder:folder).lifetime == .forever)
keep.performClick(nil)
precondition(keep.state == .off && !book.savedPassages()[0].kept)
print("PASS: track protection, period menu and persistence")
book.display(saved[0],samples:archived)
let h = book.replay
checkLayout(h)
h.play.performClick(nil)
checkLayout(h)
precondition(h.active && h.playing)
h.slider.doubleValue = 44; h.scrub()
precondition(h.index == 44 && !h.playing)
h.toggle()
RunLoop.current.run(until:Date().addingTimeInterval(1.6))
precondition(!h.playing && h.index == 45 && h.position?.longitude == 4.755883)
for bar in [r,h] {
    bar.bar.window?.contentView?.layoutSubtreeIfNeeded()
    precondition(bar.slider.bounds.width >= 110 && bar.bar.bounds.height >= 25)
    print("Bar",bar.bar.bounds.size,"slider",bar.slider.bounds.size)
    if let rep = bar.bar.bitmapImageRepForCachingDisplay(in:bar.bar.bounds) {
        bar.bar.cacheDisplay(in:bar.bar.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:bar === r ? "build/main133.png" : "build/history133.png"))
    }
}
h.live.performClick(nil)
precondition(!h.active)
book.showExample()
precondition(h.points.count == 46 && h.playing && h.active)
h.back()
book.display(saved[0],samples:Array(archived.prefix(1)))
precondition(!h.play.isEnabled && !h.slider.isEnabled)
print("PASS KLM78W: live 45 + 1, saved 46, 7 radio + 39 ground, gap, seek, timer, pause, end, Live, bundled example, single point")
if CommandLine.arguments.count > 1 {
    let old = PassageBook(folder:URL(fileURLWithPath:CommandLine.arguments[1]))
    for p in old.savedPassages() where p.call == "KLM78W" {
        let data = old.positions(p)
        precondition(data.count > 1)
        old.show(); old.display(p,samples:data)
        old.replay.toggle()
        precondition(old.replay.playing)
        old.replay.back()
        print("PASS old KLM78W",p.hex,data.count)
    }
}
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test" "$@"
