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
let now = ISO8601DateFormatter().date(from:"2027-03-31T12:00:00Z")!
let cut = PassageBook.Lifetime.month.cutoff(now)!
precondition(Calendar.current.component(.day,from:cut)==28)
let at = Int(cut.timeIntervalSince1970)
let book = PassageBook(folder:folder)
precondition(book.lifetime == .month)
for i in 1...17 {
    let t = i == 17 ? at : at - 100*i
    sql("INSERT INTO passages VALUES('485B2F','ZXP24',449,\(t),\(t))")
    sql("INSERT INTO track_points VALUES('485B2F',\(t),\(t),52,4)")
    sql("INSERT INTO replay_ground VALUES('485B2F',\(t),\(i==16 ? at+1 : t),52,4,1)")
    sql("INSERT INTO helicopter_passes VALUES('485B2F',\(t))")
}
sql("INSERT INTO registrations VALUES('485B2F','PH-PXX')")
let target = book.savedPassages().first { $0.time.timeIntervalSince1970 == Double(at-100) }!
try book.protect(target,enabled:true)
sql("PRAGMA foreign_keys=ON")
sql("UPDATE passages SET nearest=nearest+1 WHERE nearest=\(at-100)")
try book.setLifetime(.forever)
let reopened = PassageBook(folder:folder)
precondition(reopened.lifetime == .forever)
let kept = reopened.savedPassages().filter { $0.kept }
precondition(kept.count==1 && kept[0].time.timeIntervalSince1970==Double(at-99))
func prune(_ expected:Int) throws {
    let n = try reopened.pruneBatch(now:now)
    precondition(n==expected)
}
try prune(0)
try reopened.setLifetime(.quarter)
try prune(0)
try reopened.setLifetime(.month)
sql("BEGIN EXCLUSIVE")
do { _ = try reopened.pruneBatch(now:now); fatalError() } catch {}
sql("ROLLBACK")
sql("CREATE TRIGGER blocked BEFORE DELETE ON track_points BEGIN SELECT RAISE(ABORT,'rollback test'); END")
do { _ = try reopened.pruneBatch(now:now); fatalError() } catch {}
precondition(count("SELECT count(*) FROM replay_ground")==17)
sql("DROP TRIGGER blocked")
try prune(12); try prune(2); try prune(0)
let rows = reopened.savedPassages()
precondition(rows.count==17 && rows.allSatisfy { $0.helicopter && $0.registration=="PH-PXX" && $0.meters==449 })
precondition(rows.filter { $0.hasTrack }.count==3)
precondition(reopened.positions(kept[0]).count==2)
try reopened.setLifetime(.week)
try prune(2)
try reopened.protect(kept[0],enabled:false)
try prune(1)
precondition(count("SELECT count(*) FROM track_points")==0 && count("SELECT count(*) FROM replay_ground")==0)
precondition(count("SELECT count(*) FROM pragma_foreign_key_check")==0)
precondition(PassageBook(folder:folder).lifetime == .week)
print("PASS: calendar month, four choices, protection across restart and closest-point update, locks, rollback, ground tracks, summaries")
SWIFT
xcrun swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 "$stage/main.swift" ADSB.swift SDRplay.swift Schiphol.swift RouteCheck.swift FlightLookup.swift RouteCompass.swift Passages.swift Replay.swift RadioLink.swift RadioPanel.swift -o "$stage/test"
"$stage/test"
