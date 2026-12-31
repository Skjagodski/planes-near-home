#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build
stage=$(mktemp -d "$PWD/build/surface.XXXXXX")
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
// Junzi Sun, The 1090 Megahertz Riddle, ch. 6, surface CPR example.
func bytes(_ text:String) -> [UInt8] {
    stride(from:0,to:text.count,by:2).map { UInt8(text.dropFirst($0).prefix(2),radix:16)! }
}
let pair = ["8C4841753AAB238733C8CD4020B1","8C4841753A8A35323FAEBDAC702D"].map(bytes)
// Feed 6 MS/s IQ across packet boundaries, including a bad CRC.
func waveform(_ frame:[UInt8]) -> [Int16] {
    var samples = Array(repeating:Int16(0),count:2*720)
    func pulse(_ start:Int) { for t in start..<start+3 { samples[t*2] = 10000 } }
    for t in [0,6,21,27] { pulse(t) }
    for i in 0..<112 {
        let bit = (frame[i/8] >> (7-i%8)) & 1
        pulse(48 + 6*i + (bit == 1 ? 0 : 3))
    }
    return samples
}
let iq = ModeSReceiver()
var bad = pair[0]
bad[13] ^= 1
let stream = waveform(pair[0]) + waveform(bad) + waveform(pair[1])
var recovered = [[UInt8]]()
for start in stride(from:0,to:stream.count,by:500) {
    var packet = Data([2,0])
    Array(stream[start..<min(start+500,stream.count)]).withUnsafeBytes { packet.append(contentsOf:$0) }
    iq.receive(packet) { recovered.append($0) }
}
precondition(recovered == pair)
let ref = CLLocationCoordinate2D(latitude:52.31,longitude:4.77)
let decoder = ADSBDecoder(reference:ref)
let now = Date()
precondition(ADSBDecoder().decode(pair[0],at:now) == nil)
for (i,msg) in recovered.enumerated() {
    let f = ADSBDecoder(reference:ref).decode(msg,at:now)!
    precondition(f.ground && f.altitude == nil && f.hex == "484175")
    precondition(abs(f.coordinate.latitude - [52.3230400,52.3206071][i]) < 0.000001)
    precondition(abs(f.coordinate.longitude - [4.7304726,4.7347347][i]) < 0.000001)
    precondition(f.track == [140.625,98.4375][i] && f.speed == [18,16][i])
}
for (code,knots) in [(0,nil),(1,0.0),(2,0.125),(8,0.875),(9,1),(12,1.75),(13,2),(38,14.5),(39,15),(93,69),(94,70),(108,98),(109,100),(123,170),(124,175),(125,nil),(127,nil)] as [(Int,Double?)] {
    precondition(ADSBDecoder.movement(code) == knots)
}
var stop = pair[0]
for tc in 5...8 {
    stop[4] = UInt8(tc<<3); stop[5] = 0x10
    let f = decoder.decode(stop,at:now)!
    precondition(f.ground && f.speed == 0 && f.track == nil)
}
var vehicle = stop
vehicle[4] = 0x12
let other = ADSBDecoder(reference:ref)
_ = other.decode(vehicle,at:now)
precondition(other.decode(stop,at:now) == nil)
let even = bytes("8D40621D58C382D690C8AC2863A7")
let odd = bytes("8D40621D58C386435CC412692AD6")
stop[1...3] = even[1...3]
precondition(decoder.decode(even,at:now) == nil)
precondition(decoder.decode(stop,at:now)!.ground)
precondition(decoder.decode(odd,at:now) == nil)
let airborne = decoder.decode(even,at:now)!
precondition(!airborne.ground && airborne.speed == nil)
let taxi = decoder.decode(pair[1],at:now)!
tracker.localPlanes[taxi.hex] = (taxi,now)
tracker.localPlanes[airborne.hex] = (airborne,now)
tracker.airborne.state = .on
tracker.updateLocal(now)
precondition(tracker.planes.count == 1 && tracker.planes[taxi.hex] == nil)
tracker.airborne.state = .off
tracker.updateLocal(now)
precondition(tracker.planes.count == 2 && tracker.status.stringValue.contains("1 on ground"))
for selected in [true,false] {
    let p = tracker.planes[taxi.hex]!
    let v = PlaneView(annotation:p,reuseIdentifier:nil)
    v.chosen = selected
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:40,pixelsHigh:40,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
    let c = bitmap.colorAt(x:20,y:20)!
    precondition(c.redComponent > 0.8 && c.blueComponent < 0.35 && c.greenComponent < 0.8)
}
print("PASS: Schiphol CPR even/odd, speed, track, vehicle, landing, takeoff, filter and rendered orange symbols")
if CommandLine.arguments.count > 1 {
    let liveDecoder = ADSBDecoder(reference:ref)
    var count = 0, air = 0, ground = 0
    var ids = Set<String>()
    for line in try String(contentsOfFile:CommandLine.arguments[1],encoding:.utf8).split(separator:"\n") {
        let parts = line.split(separator:" ")
        guard parts.count == 2, parts[1].count == 28 else {continue}
        count += 1
        if let f = liveDecoder.decode(bytes(String(parts[1])),at:Date(timeIntervalSince1970:Double(parts[0])!)) {
            if f.ground { ground += 1; ids.insert(f.hex) } else { air += 1 }
        }
    }
    print("RSP1B messages",count,"airborne positions",air,"ground positions",ground,"ground IDs",ids.count)
    for path in CommandLine.arguments.dropFirst(2) {
        tracker.flights = try parse(Data(contentsOf:URL(fileURLWithPath:path)))
        tracker.fetched = Date()
        tracker.updateFlights()
        print("Internet",tracker.status.stringValue,tracker.planes.values.filter{$0.flight.ground}.count)
    }
}
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test" "$@"
