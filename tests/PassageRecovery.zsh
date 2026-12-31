#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build
stage=$(mktemp -d "$PWD/build/recovery.XXXXXX")
sed '/^if CommandLine.arguments.contains("--self-test")/,$d' main.swift > "$stage/main.swift"
cat >> "$stage/main.swift" <<'SWIFT'
import SQLite3
_ = NSApplication.shared
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
var other: OpaquePointer?
precondition(sqlite3_open(folder.appendingPathComponent("Passages.sqlite").path, &other) == SQLITE_OK)
defer { sqlite3_close(other) }
func sql(_ query: String) {
    precondition(sqlite3_exec(other, query, nil, nil, nil) == SQLITE_OK, query)
}
func count(_ query: String) -> Int {
    var stmt: OpaquePointer?
    precondition(sqlite3_prepare_v2(other,query,-1,&stmt,nil) == SQLITE_OK)
    defer { sqlite3_finalize(stmt) }
    precondition(sqlite3_step(stmt) == SQLITE_ROW)
    return Int(sqlite3_column_int(stmt,0))
}
func waitForRetry(_ seconds: Double = 1.3) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}
sql("BEGIN EXCLUSIVE")
let book = PassageBook(folder: folder)
func point(_ i: Int) {
    let flight = Flight(hex:"abcdef",call:"TEST",registration:"",type:"",coordinate:.init(latitude:home.latitude + 0.1/Double(i),longitude:home.longitude),altitude:nil,speed:nil,track:nil,climb:nil,ground:false,seen:0,rotorCategory:i==1)
    book.record(flight, at: Date(timeIntervalSince1970:Double(i)))
}
point(1)
sql("COMMIT")
waitForRetry()
let total = "SELECT count(*) FROM track_points"
precondition(count(total)==1)
print("Startup under exclusive lock passed")
sql("BEGIN IMMEDIATE")
for i in 2...151 { point(i) }
waitForRetry(0.4)
precondition(count(total)==1)
sql("COMMIT")
waitForRetry()
precondition(count(total)==151 && count("SELECT count(*) FROM passages")==1)
precondition(count("SELECT count(*) FROM track_points WHERE nearest=151")==151)
precondition(count("SELECT nearest FROM helicopter_passes")==151)
print("Writer contention, repeated retry, batching and nearest point passed")
sql("BEGIN")
sql("SELECT * FROM passages")
point(152)
book.remember("ph-xyz", for:"ABCDEF")
precondition(count(total)==151)
sql("COMMIT")
waitForRetry()
precondition(count(total)==152 && count("SELECT max(stamp) FROM track_points")==152)
point(800)
precondition(count(total)==153 && count("SELECT count(*) FROM passages")==2)
precondition(count("SELECT count(*) FROM pragma_foreign_key_check")==0)
book.remember("Unknown", for:"abcdef")
book.remember("abcdef", for:"abcdef")
let reopened = PassageBook(folder:folder)
let matching = reopened.savedPassages().filter { $0.matches(Passage.normalize("phxyz")) }
precondition(matching.count == 2 && matching.allSatisfy { $0.registration == "PH-XYZ" })
print("Registration saved after lock, earlier and later passes matched on reopen")
print("Blocked COMMIT, unattended recovery and subsequent passage passed")
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test"
