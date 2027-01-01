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
let book = PassageBook(folder:folder)
func lists(_ b:PassageBook) throws -> [String] { try b.favourites().map(\.line) }
let empty = try lists(book)
precondition(empty.isEmpty)
func record(_ hex:String,_ call:String,_ time:Int) {
    let flight = Flight(hex:hex,call:call,registration:"",type:"",coordinate:.init(latitude:52,longitude:4),altitude:nil,speed:nil,track:nil,climb:nil,ground:false,seen:0)
    book.record(flight,at:Date(timeIntervalSince1970:Double(time)))
}
record("485920","TEST1",1000)
record("ABC123","TEST2",2000)
record("111111","TEST3",3000)
let manual = book.savedPassages().first { $0.call=="TEST1" }!
try book.protect(manual,enabled:true)
try book.saveFavourites("ph-gov 485920\nPH-ABC")
for bad in ["PH-GOV\nPHGOV","XX","PH-ABC ZZZZZZ","PH-ABC 123456\nPH-DEF 123456","BAD';DELETE"] {
    do { try book.saveFavourites(bad);fatalError() } catch {}
}
let b = PassageBook(folder:folder)
let names = try lists(b)
precondition(names==["PH-ABC","PH-GOV  485920"])
record("485920","OTHER",9000)
record("485920","485920",11000)
precondition(b.savedPassages().filter { $0.favourite && $0.matches("PHGOV") }.count==3)
book.remember("PHABC",for:"ABC123")
precondition(b.savedPassages().filter { $0.favourite }.count==4)
sql("INSERT INTO replay_ground(hex,nearest,stamp,lat,lon,internet) SELECT hex,nearest,last+1,52,4,1 FROM passages")
let n = try b.pruneBatch(now:Date())
precondition(n==1 && count("SELECT count(*) FROM replay_ground")==4)
try b.saveFavourites("")
let m = try b.pruneBatch(now:Date())
precondition(m==3 && b.savedPassages().filter { $0.hasTrack && $0.kept }.count==1)
precondition(count("SELECT count(*) FROM passages")==5 && count("SELECT count(*) FROM pragma_foreign_key_check")==0)
print("PASS: prior, future, missing and changed callsigns, delayed registration, restart, duplicate validation, removal, manual star and ground replay")
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test"
