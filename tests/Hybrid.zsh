#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build
stage=$(mktemp -d "$PWD/build/hybrid.XXXXXX")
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
let testFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
tracker.passages = PassageBook(folder:testFolder)
defer { try? FileManager.default.removeItem(at:testFolder) }
let start = Date()
func snapshot(_ age: Double = 0, timestamp: Date = start) -> Data {
    Data("""
    {"now":\(timestamp.timeIntervalSince1970*1000),"ac":[
    {"hex":"abcdef","flight":"TST123","r":"PH-ABC","lat":52.31,"lon":4.77,"seen_pos":\(age),"alt_baro":"ground","gs":11},
    {"hex":"123456","lat":52.31,"lon":4.77,"seen_pos":0,"alt_baro":200},
    {"hex":"123457","lat":52.31,"lon":4.77,"seen_pos":0,"alt_baro":"ground","category":"C2"},
    {"hex":"123458","lat":52.91,"lon":4.77,"seen_pos":0,"alt_baro":"ground"}]}
    """.utf8)
}
let ground = try Schiphol.positions(snapshot(2),now:start)
precondition(ground.count == 1 && ground[0].0.hex == "ABCDEF" && ground[0].0.supplemental)
precondition(abs(ground[0].1.timeIntervalSince(start)+2) < 0.001)
let stale = try Schiphol.positions(snapshot(60),now:start)
precondition(stale.isEmpty && (try? Schiphol.positions(snapshot(),now:start.addingTimeInterval(60))) == nil)
let taxi = ground[0].0
tracker.mergeGround(ground,now:start)
tracker.updateLocal(start)
precondition(tracker.passages.savedPassages().isEmpty && tracker.listed.count == 1)
tracker.mergeGround(ground,now:start)
precondition(tracker.supplementalTracks[taxi.hex]?.count == 1)
tracker.updateLocal(start.addingTimeInterval(76))
precondition(tracker.listed.isEmpty)
var radio = taxi
radio.supplemental = false
tracker.localPlanes.removeAll(); tracker.tracks.removeAll()
let air = Flight(hex:taxi.hex,call:"TST123",registration:"PH-ABC",type:"ADS-B",coordinate:home,altitude:300,speed:120,track:90,climb:nil,ground:false,seen:0)
tracker.recordLocal(air,at:start.addingTimeInterval(-8),now:start)
tracker.mergeGround(ground,now:start)
precondition(tracker.localPlanes[taxi.hex]!.0.ground == false)
tracker.mergeGround(ground,now:start.addingTimeInterval(10))
tracker.updateLocal(start)
precondition(tracker.planes.count == 1 && tracker.planes[taxi.hex]!.flight.supplemental)
let shifted = try Schiphol.positions(Data(String(decoding:snapshot(timestamp:start.addingTimeInterval(12)),as:UTF8.self).replacingOccurrences(of:"4.77,",with:"4.771,").utf8),now:start.addingTimeInterval(12))
tracker.mergeGround(shifted,now:start.addingTimeInterval(12))
tracker.updateLocal(start.addingTimeInterval(12))
let line = tracker.supplementalLines[taxi.hex]!
precondition(line.pointCount == 2 && tracker.trackLines[taxi.hex] == nil)
let pen = tracker.mapView(mapView,rendererFor:line) as! MKPolylineRenderer
precondition(pen.strokeColor == NSColor.systemOrange)
tracker.airborne.state = .on
tracker.updateFlights()
precondition(tracker.supplementalLines.isEmpty)
precondition(tracker.listed.isEmpty)
tracker.airborne.state = .off
tracker.recordLocal(radio,at:start.addingTimeInterval(15),now:start.addingTimeInterval(15))
tracker.mergeGround(ground,now:start.addingTimeInterval(30))
precondition(!tracker.localPlanes[taxi.hex]!.0.supplemental)
tracker.recordLocal(air,at:start.addingTimeInterval(20),now:start.addingTimeInterval(20))
tracker.mergeGround(ground,now:start.addingTimeInterval(35))
tracker.updateLocal(start.addingTimeInterval(35))
precondition(!tracker.planes[taxi.hex]!.flight.ground && tracker.planes.count == 1)
print("PASS: ICAO merge, filter, radio priority, timestamp, expiry, archive isolation, takeoff")
var feeds = GroundFeeds()
precondition(feeds.due(start) == .fi)
feeds.failed(.fi,code:429,retryAfter:nil,at:start)
precondition(feeds.due(start) == .lol && feeds.status(start).contains("01:00:00"))
feeds.received(.lol,at:start)
precondition(feeds.due(start.addingTimeInterval(14)) == nil)
precondition(feeds.due(start.addingTimeInterval(15)) == .lol)
precondition(feeds.status(start.addingTimeInterval(1)).contains("00:59:59"))
feeds.failed(.lol,code:503,retryAfter:"120",at:start)
precondition(feeds.due(start.addingTimeInterval(119)) == nil && feeds.due(start.addingTimeInterval(120)) == .lol)
precondition(feeds.status(start).contains("00:02:00"))
precondition(feeds.due(start.addingTimeInterval(3600)) == .fi)
feeds.received(.fi,at:start.addingTimeInterval(3600))
precondition(feeds.status(start.addingTimeInterval(3600)) == "Schiphol ground · adsb.fi")
feeds.failed(.fi,code:429,retryAfter:"Thu, 01 Jan 1970 00:03:00 GMT",at:Date(timeIntervalSince1970:0))
precondition(feeds.status(Date(timeIntervalSince1970:1)).contains("00:02:59"))
var recovery = GroundFeeds()
recovery.received(.fi,at:start)
let failedAt = start.addingTimeInterval(15)
precondition(recovery.due(failedAt) == .fi)
recovery.failed(.fi,code:503,retryAfter:nil,at:failedAt)
precondition(recovery.due(failedAt) == .lol)
recovery.received(.lol,at:failedAt)
precondition(recovery.status(failedAt).contains("Schiphol ground · adsb.lol"))
precondition(recovery.due(failedAt.addingTimeInterval(59)) == .lol)
precondition(recovery.due(failedAt.addingTimeInterval(60)) == .fi)
recovery.received(.fi,at:failedAt.addingTimeInterval(60))
precondition(recovery.status(failedAt.addingTimeInterval(60)) == "Schiphol ground · adsb.fi")
let fiData = Data(String(decoding:snapshot(),as:UTF8.self).replacingOccurrences(of:"\"ac\"",with:"\"aircraft\"").utf8)
let fiRows = try Schiphol.positions(fiData,now:start,source:.fi)
precondition(fiRows.count == 1 && fiRows.first?.0.groundSource == .fi)
print("PASS: failover, both cooldowns, Retry-After seconds/date, countdown, primary recovery, adsb.fi schema")
if CommandLine.arguments.contains("--live-fi") {
    tracker.localPlanes.removeAll()
    tracker.supplementalTracks.removeAll()
    tracker.tracks.removeAll()
    tracker.updateLocal(Date())
    tracker.hybrid = true
    tracker.receiver = MainActor.assumeIsolated { SDRplay() } // No start() and no USB access.
    precondition(tracker.groundFeeds.due(Date()) == .fi)
    for i in 1...3 {
        tracker.pollGround(Date())
        let timeout = Date().addingTimeInterval(16)
        while tracker.groundRequest != nil && Date() < timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        }
        tracker.tick()
        print(tracker.age.stringValue)
        precondition(tracker.age.stringValue.contains("Schiphol ground · adsb.fi") && !tracker.age.stringValue.contains("retry "))
        let visible = tracker.planes.values.filter { $0.flight.groundSource == .fi && $0.flight.symbolColor(selected:false) == NSColor.systemOrange }
        precondition(!visible.isEmpty)
        print("sample",i,Date(),tracker.groundFeeds.status(Date()),"orange map annotations",visible.count)
        print("moving tracks",tracker.supplementalLines.keys.compactMap { tracker.planes[$0]?.flight.call }.sorted())
        fflush(stdout)
        if i < 3 {
            RunLoop.main.run(until:Date().addingTimeInterval(Schiphol.interval + 0.3))
        }
    }
    var moved = 0
    for (hex,points) in tracker.supplementalTracks {
        guard let a = points.first, let b = points.last, b.0 > a.0,
              let flight = tracker.planes[hex]?.flight, flight.groundSource == .fi else { continue }
        let metres = CLLocation(latitude:a.1.latitude,longitude:a.1.longitude).distance(from:CLLocation(latitude:b.1.latitude,longitude:b.1.longitude))
        if metres > 25 && tracker.supplementalLines[hex] != nil {
            print(flight.call, Int(metres), "m in", Int(b.0.timeIntervalSince(a.0)), "s")
            moved += 1
        }
    }
    precondition(moved > 0)
    exit(0)
}
if CommandLine.arguments.count > 1 {
    let dir = URL(fileURLWithPath:CommandLine.arguments[1])
    let decoder = ADSBDecoder(reference:home)
    var events = [(Flight,Date,Date)]()
    var ids = Set<String>()
    let frames = try String(contentsOf:dir.appendingPathComponent("frames"),encoding:.utf8)
    for line in frames.split(separator:"\n") {
        let p = line.split(separator:" ")
        guard p.count == 2, p[1].count == 28, let stamp = Double(p[0]) else {continue}
        let t = Date(timeIntervalSince1970:stamp)
        let bytes = stride(from:0,to:28,by:2).map {UInt8(p[1].dropFirst($0).prefix(2),radix:16)!}
        if let f = decoder.decode(bytes,at:t) {
            events.append((f,t,t))
            if !f.ground { ids.insert(f.hex) }
        }
    }
    for path in try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
      where path.pathExtension == "json" && Int(path.deletingPathExtension().lastPathComponent) != nil {
        let data = try Data(contentsOf:path)
        let obj = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        let t = Date(timeIntervalSince1970:(obj["now"] as! Double)/1000)
        for (f,stamp) in try Schiphol.positions(data,now:t,source:.lol) {events.append((f,stamp,t))}
    }
    var n = 0
    var transitioned = Set<String>()
    var lastAir = [String:Date]()
    tracker.localPlanes.removeAll(); tracker.tracks.removeAll()
    for (f,stamp,t) in events.sorted(by:{$0.2 < $1.2}) {
        if !f.supplemental {
            tracker.recordLocal(f,at:stamp,now:t)
            if !f.ground {
                lastAir[f.hex] = stamp
                print("A",f.hex,f.call,stamp.timeIntervalSince1970,f.coordinate.latitude,f.coordinate.longitude,f.altitude ?? -1)
            }
        } else {
            let previous = tracker.localPlanes[f.hex]?.1
            tracker.mergeGround([(f,stamp)],now:t)
            guard tracker.localPlanes[f.hex]?.1 != previous else { continue }
            n += 1
            if lastAir[f.hex] != nil {transitioned.insert(f.hex)}
            print("G",f.hex,f.call,stamp.timeIntervalSince1970,f.coordinate.latitude,f.coordinate.longitude,f.speed ?? -1)
        }
    }
    print("Radio IDs",ids.count,"supplemental points",n,"air to ground",transitioned.sorted())
}
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test" "$@"
