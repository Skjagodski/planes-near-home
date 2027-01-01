import AppKit
import SQLite3
import MapKit

struct Passage {
    let hex: String, call: String
    let meters: Int
    let time: Date
    var rotorCategory = false
    var knownRegistration = ""
    var kept = false, hasTrack = true, favourite = false
    var registration: String { Rotorcraft.isHLP(hex) ? "PH-HLP" : knownRegistration }
    static func normalize(_ text: String) -> String {
        text.uppercased().filter { !$0.isWhitespace && !"-‐‑–—".contains($0) }
    }
    func matches(_ normalized: String) -> Bool {
        guard !normalized.isEmpty else { return true }
        return [call, hex, registration, Rotorcraft.lifeliner(call) ?? "",
                helicopter ? "helicopter" : ""].contains { Self.normalize($0).contains(normalized) }
    }
    var helicopter: Bool {
        rotorCategory || Rotorcraft.isHLP(hex) || Rotorcraft.lifeliner(call) != nil
    }
}

final class PassageBook: NSObject, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, MKMapViewDelegate {
    let replay = Replay()
    private var exampleVisible = false
    private let map = MKMapView()
    private let caption = NSTextField(labelWithString: "Select a pass to view its track.")
    private var db: OpaquePointer?
    private let table = NSTableView()
    private let search = NSSearchField()
    private var allRows: [Passage] = []
    private var rows: [Passage] = []
    private var window: NSWindow?
    private var lastRefresh = Date.distantPast
    private var failure: String?
    private var ready = false
    private var pendingRegistrations = [String:String]()
    private var learned = [String:String]()

    private func enqueue(_ raw: String?, for address: String) {
        let hex = address.uppercased()
        guard hex.count == 6, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let value = FlightLookup.text(raw)?.uppercased(), value != hex,
              value.range(of: "^[A-Z0-9]+(-[A-Z0-9]+)*$", options: .regularExpression) != nil,
              (3...16).contains(value.count), value.contains(where: { $0.isLetter }),
              !["NONE","UNASSIGNED","BLOCKED","PRIVATE","UNKNOWN","N-A"].contains(value),
              (pendingRegistrations[hex] ?? learned[hex]) != value else { return }
        pendingRegistrations[hex] = value
    }

    func learn(_ flights: [Flight]) {
        for f in flights { enqueue(f.registration, for:f.hex) }
        if !pendingRegistrations.isEmpty && !scheduled { flush() }
    }

    func remember(_ registration: String?, for hex: String) {
        enqueue(registration, for:hex)
        if !pendingRegistrations.isEmpty && !scheduled { flush() }
    }

    private var scheduled = false
    private var delay = 0.25
    private var skipped = 0
    private var pending: ArraySlice<(flight: Flight, stamp: Double, meters: Double)> = []

    init(folder: URL = support) {
        super.init()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard sqlite3_open(folder.appendingPathComponent("Passages.sqlite").path, &db) == SQLITE_OK else {
                throw NSError(domain:"Passages", code:1)
            }
            flush()
        } catch { failure = "Save failed: " + error.localizedDescription }
    }
    deinit { sqlite3_close(db) }

    private func prepareSchema() throws {
        try run("CREATE TABLE IF NOT EXISTS passages (hex TEXT, call TEXT, meters INTEGER, nearest REAL, last REAL, PRIMARY KEY(hex,nearest))")
        try run("CREATE INDEX IF NOT EXISTS recent ON passages(hex,last)")
        try run("PRAGMA foreign_keys=ON")
        try run("CREATE TABLE IF NOT EXISTS helicopter_passes (hex TEXT, nearest REAL, PRIMARY KEY(hex,nearest), FOREIGN KEY(hex,nearest) REFERENCES passages(hex,nearest) ON UPDATE CASCADE ON DELETE CASCADE)")
        try run("CREATE TABLE IF NOT EXISTS track_points (hex TEXT, nearest REAL, stamp REAL, lat REAL, lon REAL, PRIMARY KEY(hex,nearest,stamp,lat,lon), FOREIGN KEY(hex,nearest) REFERENCES passages(hex,nearest) ON UPDATE CASCADE)")
        try run("CREATE TABLE IF NOT EXISTS registrations (hex TEXT PRIMARY KEY COLLATE NOCASE, registration TEXT NOT NULL)")
        // Bring the documented KLM1214 example into pre-1.26 histories once.
        try run("INSERT OR IGNORE INTO registrations SELECT '486897','PH-AXL' WHERE EXISTS (SELECT 1 FROM passages WHERE hex='486897')")
        // Keep internet fixes separate from antenna distances and route checks.
        try run("CREATE TABLE IF NOT EXISTS replay_ground (hex TEXT, nearest REAL, stamp REAL, lat REAL, lon REAL, internet INTEGER, PRIMARY KEY(hex,nearest,stamp), FOREIGN KEY(hex,nearest) REFERENCES passages(hex,nearest) ON UPDATE CASCADE ON DELETE CASCADE)")
        // Nullable additions leave old tracks intact, even across a retry.
        for table in ["track_points","replay_ground"] {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db,"PRAGMA table_info(\(table))",-1,&stmt,nil) == SQLITE_OK else { throw dbError() }
            var columns = Set<String>()
            var rc = sqlite3_step(stmt)
            while rc == SQLITE_ROW {
                columns.insert(String(cString:sqlite3_column_text(stmt,1)))
                rc = sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
            guard rc == SQLITE_DONE else { throw dbError() }
            for column in ["altitude_ft","speed_kt","track_deg"] where !columns.contains(column) {
                try run("ALTER TABLE \(table) ADD COLUMN \(column) REAL")
            }
        }
        try prepareRetention()
        try prepareFavourites()
        ready = true
    }
    private func run(_ sql: String) throws {
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        guard result == SQLITE_OK else {
            throw NSError(domain:"Passages",code:Int(result & 0xff),userInfo:[NSLocalizedDescriptionKey:String(cString:sqlite3_errmsg(db))])
        }
    }
    private var notice: String? {
        if let failure = failure { return failure }
        let loss = skipped > 0 ? " · \(skipped) positions skipped" : ""
        if scheduled { return "Passages · Retrying save · \(pending.count) pending" + loss }
        return skipped > 0 ? "Passages" + loss : nil
    }
    func record(_ f: Flight, at date: Date) {
        guard failure == nil, f.hex.count == 6, f.hex.allSatisfy({ $0.isHexDigit }) else { return }
        enqueue(f.registration, for:f.hex)
        if pending.count < 20_000 {
            pending.append((f, date.timeIntervalSince1970, f.km * 1000))
        } else {
            skipped += 1
        }
        if !scheduled { flush() }
    }
    private func resume(after seconds: Double) {
        scheduled = true
        window?.title = notice ?? "Passages"
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.scheduled = false
            self?.flush()
        }
    }
    // Only the main queue touches the connection. Never wait for a lock on the UI thread.
    private func flush() {
        let recovering = delay > 0.25
        do {
            if !ready { try prepareSchema() }
            let changed = !pendingRegistrations.isEmpty
            if changed || !pending.isEmpty {
                let batch = pending.prefix(64)
                try run("BEGIN IMMEDIATE")
                for point in batch { try write(point.flight, point.stamp, point.meters) }
                // Both values are restricted to ASCII letters, digits and hyphens.
                for (hex, value) in pendingRegistrations {
                    try run("INSERT INTO registrations VALUES ('\(hex)','\(value)') ON CONFLICT(hex) DO UPDATE SET registration=excluded.registration")
                }
                try run("COMMIT")
                if changed {
                    learned.merge(pendingRegistrations) { _, latest in latest }
                    pendingRegistrations.removeAll()
                    lastRefresh = .distantPast
                }
                pending.removeFirst(batch.count)
                if pending.isEmpty { pending = [] }
            }
            if !pending.isEmpty { resume(after: 0.01); return }
            delay = 0.25
            if window?.isVisible == true, recovering || Date().timeIntervalSince(lastRefresh) >= 1 { reload() }
        } catch let error as NSError {
            // A reader can block COMMIT even when BEGIN IMMEDIATE succeeded.
            if sqlite3_get_autocommit(db) == 0 { try? run("ROLLBACK") }
            if error.domain == "Passages", error.code == Int(SQLITE_BUSY) || error.code == Int(SQLITE_LOCKED) {
                resume(after: delay)
                delay = min(2, delay * 2)
            } else {
                failure = "Save failed: " + error.localizedDescription
                window?.title = failure ?? "Save failed"
            }
        }
    }
    private func write(_ f: Flight, _ t: Double, _ meters: Double) throws {
        let hex = f.hex.uppercased()
        let values = [f.altitude,f.speed,f.track].map { value -> String in
            guard let value, value.isFinite else { return "NULL" }
            return String(value)
        }.joined(separator:",")
        if f.supplemental {
            // Only extend a recent antenna pass. Never create an internet-only passage.
            try run("""
                INSERT OR IGNORE INTO replay_ground
                SELECT hex,nearest,\(t),\(f.coordinate.latitude),\(f.coordinate.longitude),1,\(values)
                FROM passages p WHERE hex='\(hex)' AND last<=\(t)
                AND (last>\(t-600) OR EXISTS (SELECT 1 FROM replay_ground g
                    WHERE g.hex=p.hex AND g.nearest=p.nearest AND g.stamp>\(t-75) AND g.stamp<=\(t)))
                ORDER BY last DESC LIMIT 1
                """)
            return
        }
        let call = f.call.replacingOccurrences(of:"'",with:"''")
        let recent = "hex='\(hex)' AND last >= \(t-599.999) AND last <= \(t)"
        try run("INSERT INTO passages SELECT '\(hex)','\(call)',\(meters),\(t),\(t) WHERE NOT EXISTS (SELECT 1 FROM passages WHERE \(recent))")
        try run("UPDATE passages SET nearest=CASE WHEN meters>\(meters) THEN \(t) ELSE nearest END, meters=min(meters,\(meters)), last=\(t), call=CASE WHEN '\(call)'='\(hex)' THEN call ELSE '\(call)' END WHERE \(recent)")
        try run("INSERT OR IGNORE INTO track_points SELECT hex,nearest,\(t),\(f.coordinate.latitude),\(f.coordinate.longitude),\(values) FROM passages WHERE \(recent)")
        if f.ground {
            try run("INSERT OR IGNORE INTO replay_ground SELECT hex,nearest,\(t),\(f.coordinate.latitude),\(f.coordinate.longitude),0,NULL,NULL,NULL FROM passages WHERE \(recent)")
        }
        if f.isHelicopter {
            try run("INSERT OR IGNORE INTO helicopter_passes SELECT hex,nearest FROM passages WHERE \(recent)")
        }
    }
    enum Lifetime: Int, CaseIterable {
        case week, month, quarter, forever
        var label: String { ["1 week", "1 month", "3 months", "Unlimited"][rawValue] }
        func cutoff(_ now: Date) -> Date? {
            guard self != .forever else { return nil }
            return Calendar(identifier:.gregorian).date(byAdding:self == .week ? .day : .month,
                value:self == .week ? -7 : self == .month ? -1 : -3, to:now)
        }
    }
    private(set) var lifetime = Lifetime.month
    private let duration = NSPopUpButton(frame:.zero,pullsDown:false)
    private let keep = NSButton(checkboxWithTitle:"Keep this track forever",target:nil,action:nil)
    private var cleanup: DispatchWorkItem?

    struct Favourite: Equatable {
        let registration: String
        let hex: String?
        var line: String { registration + (hex.map { "  " + $0 } ?? "") }
    }

    private func prepareFavourites() throws {
        try run("CREATE TABLE IF NOT EXISTS favorite_aircraft(registration TEXT PRIMARY KEY, hex TEXT UNIQUE)")
        // Resolve an explicit transponder address even before a lookup. Otherwise
        // use the same local registration cache as the Passages search.
        try run("""
            CREATE TEMP VIEW IF NOT EXISTS favorite_addresses AS
            SELECT hex,registration FROM favorite_aircraft WHERE hex IS NOT NULL
            UNION SELECT r.hex,f.registration FROM registrations r JOIN favorite_aircraft f
              ON replace(upper(r.registration),'-','')=replace(f.registration,'-','')
              WHERE f.hex IS NULL
            UNION SELECT '486A30',registration FROM favorite_aircraft
              WHERE hex IS NULL AND replace(registration,'-','')='PHHLP'
            """)
    }

    func favourites() throws -> [Favourite] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT registration,hex FROM favorite_aircraft ORDER BY registration",-1,&stmt,nil) == SQLITE_OK else { throw dbError() }
        defer { sqlite3_finalize(stmt) }
        var values = [Favourite]()
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW:
                let name = String(cString:sqlite3_column_text(stmt,0))
                let address = sqlite3_column_text(stmt,1).map { String(cString:$0) }
                values.append(Favourite(registration:name,hex:address))
            case SQLITE_DONE: return values
            default: throw dbError()
            }
        }
    }

    static func parseFavourites(_ text:String) throws -> [Favourite] {
        var entries = [Favourite]()
        var names = Set<String>(), addresses = Set<String>()
        for (i,line) in text.components(separatedBy:"\n").enumerated() {
            let parts = line.uppercased().split(whereSeparator:{ $0.isWhitespace }).map(String.init)
            guard let name = parts.first else { continue }
            let hex = parts.count == 2 ? parts[1] : nil
            guard parts.count <= 2, (3...16).contains(name.count),
                  name.range(of:"^[A-Z0-9]+(-[A-Z0-9]+)*$",options:.regularExpression) != nil,
                  name.contains(where: { $0.isLetter }),
                  names.insert(Passage.normalize(name)).inserted,
                  hex.map({ $0.count == 6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } && addresses.insert($0).inserted }) ?? true else {
                throw NSError(domain:"Passages",code:1,userInfo:[NSLocalizedDescriptionKey:"Check line \(i+1). Use a unique registration and optionally a unique six-digit hexadecimal ICAO address."])
            }
            entries.append(Favourite(registration:name,hex:hex))
        }
        return entries
    }

    func saveFavourites(_ text:String) throws {
        let list = try Self.parseFavourites(text)
        try run("BEGIN IMMEDIATE")
        do {
            try run("DELETE FROM favorite_aircraft")
            for item in list {
                // Both fields have already passed strict ASCII validation.
                let address = item.hex.map { "'\($0)'" } ?? "NULL"
                try run("INSERT INTO favorite_aircraft VALUES ('\(item.registration)',\(address))")
            }
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
        reload()
    }

    @objc private func editFavourites() {
        let old: [Favourite]
        do { old = try favourites() }
        catch { NSAlert(error:error).runModal(); return }
        let dialog = NSAlert()
        dialog.messageText = "Favourite aircraft"
        dialog.informativeText = """
        Enter one registration per line. Add the ICAO address after a space to recognise an aircraft even before its registration is known. An address takes priority over the registration.

        All available and future tracks for matching aircraft in this archive get a star. Delete a line to stop automatic protection.
        """
        dialog.addButton(withTitle:"Save")
        dialog.addButton(withTitle:"Cancel")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x:0,y:0,width:380,height:160)
        guard let editor = scroll.documentView as? NSTextView else { return }
        editor.isRichText = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.font = .monospacedSystemFont(ofSize:14,weight:.regular)
        editor.textContainerInset = NSSize(width:6,height:6)
        editor.setAccessibilityLabel("Registrations and optional ICAO addresses")
        editor.string = old.map(\.line).joined(separator:"\n")
        editor.setSelectedRange(NSRange(location:editor.string.utf16.count,length:0))
        let hint = NSTextField(labelWithString:"Example: PH-GOV  485920")
        let stack = NSStackView(views:[scroll,hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        scroll.widthAnchor.constraint(equalToConstant:380).isActive = true
        scroll.heightAnchor.constraint(equalToConstant:160).isActive = true
        stack.frame = NSRect(x:0,y:0,width:380,height:190)
        dialog.accessoryView = stack
        dialog.window.initialFirstResponder = editor
        while dialog.runModal() == .alertFirstButtonReturn {
            do {
                let next = try Self.parseFavourites(editor.string)
                if old.contains(where:{ !next.contains($0) }) {
                    let alert = NSAlert()
                    alert.messageText = "Change or remove favourite aircraft?"
                    alert.informativeText = "Tracks no longer protected may expire at the next cleanup. Individually starred tracks stay protected."
                    alert.addButton(withTitle:"Cancel")
                    alert.addButton(withTitle:"Save changes")
                    guard alert.runModal() == .alertSecondButtonReturn else { continue }
                }
                try saveFavourites(editor.string)
                return
            } catch { NSAlert(error:error).runModal() }
        }
    }

    private func prepareRetention() throws {
        try run("CREATE TABLE IF NOT EXISTS kept_tracks(hex TEXT, nearest REAL, PRIMARY KEY(hex,nearest), FOREIGN KEY(hex,nearest) REFERENCES passages(hex,nearest) ON UPDATE CASCADE ON DELETE CASCADE)")
        try run("CREATE TABLE IF NOT EXISTS track_policy(id INTEGER PRIMARY KEY CHECK(id=1), choice INTEGER NOT NULL)")
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT COALESCE((SELECT choice FROM track_policy WHERE id=1),1)",-1,&stmt,nil) == SQLITE_OK else { throw dbError() }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw dbError() }
        lifetime = Lifetime(rawValue:Int(sqlite3_column_int(stmt,0))) ?? .forever
        duration.selectItem(at:lifetime.rawValue)
    }

    private func dbError() -> NSError {
        NSError(domain:"Passages",code:Int(sqlite3_errcode(db)),userInfo:[NSLocalizedDescriptionKey:String(cString:sqlite3_errmsg(db))])
    }

    func setLifetime(_ value: Lifetime) throws {
        try run("INSERT OR REPLACE INTO track_policy VALUES (1,\(value.rawValue))")
        lifetime = value
        duration.selectItem(at:value.rawValue)
    }

    func protect(_ passage: Passage, enabled: Bool) throws {
        let sql = enabled
            ? "INSERT OR IGNORE INTO kept_tracks SELECT hex,nearest FROM track_points WHERE hex=? AND nearest=? LIMIT 1"
            : "DELETE FROM kept_tracks WHERE hex=? AND nearest=?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { throw dbError() }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt,1,(passage.hex as NSString).utf8String,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        sqlite3_bind_double(stmt,2,passage.time.timeIntervalSince1970)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw dbError() }
        guard sqlite3_changes(db)==1 else {
            throw NSError(domain:"Passages",code:0,userInfo:[NSLocalizedDescriptionKey:"Track no longer available. Select the passage again."])
        }
    }

    // Delete complete tracks in short transactions. SQLite reuses the freed pages.
    func pruneBatch(now: Date) throws -> Int {
        guard ready, pending.isEmpty, let limit = lifetime.cutoff(now)?.timeIntervalSince1970 else { return 0 }
        try run("BEGIN IMMEDIATE")
        do {
            try run("CREATE TEMP TABLE IF NOT EXISTS expired(hex TEXT, nearest REAL, PRIMARY KEY(hex,nearest))")
            try run("DELETE FROM expired")
            try run("""
                INSERT INTO expired SELECT p.hex,p.nearest FROM passages p
                WHERE p.last < \(limit)
                AND p.hex NOT IN (SELECT hex FROM favorite_addresses WHERE hex IS NOT NULL)
                AND NOT EXISTS (SELECT 1 FROM kept_tracks k WHERE k.hex=p.hex AND k.nearest=p.nearest)
                AND EXISTS (SELECT 1 FROM track_points t WHERE t.hex=p.hex AND t.nearest=p.nearest)
                AND NOT EXISTS (SELECT 1 FROM replay_ground g WHERE g.hex=p.hex AND g.nearest=p.nearest AND g.stamp>=\(limit))
                LIMIT 12
                """)
            let count = Int(sqlite3_changes(db))
            if count > 0 {
                for name in ["replay_ground","track_points"] {
                    try run("DELETE FROM \(name) WHERE (hex,nearest) IN (SELECT hex,nearest FROM expired)")
                }
            }
            try run("COMMIT")
            return count
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func scheduleCleanup(after seconds: Double = 60) {
        cleanup?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var next = 3600.0
            if !self.ready || !self.pending.isEmpty { next = 60 }
            else {
                do {
                    let count = try self.pruneBatch(now:Date())
                    if count == 12 { next = 0.25 }
                    if count > 0 && self.window?.isVisible == true {
                        self.reload()
                        if let p = self.selectedPass, !p.hasTrack { self.display(p,samples:[]) }
                    }
                } catch {
                    NSLog("Track cleanup deferred: %@",error.localizedDescription)
                    next = 60
                }
            }
            self.scheduleCleanup(after:next)
        }
        cleanup = task
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:task)
    }

    private var selectedPass: Passage? {
        rows.indices.contains(table.selectedRow) && !exampleVisible ? rows[table.selectedRow] : nil
    }
    private func updateKeep() {
        let automatic = selectedPass?.favourite == true && selectedPass?.hasTrack == true
        keep.title = automatic ? "Kept by Favourites" : "Keep this track forever"
        keep.isEnabled = selectedPass?.hasTrack == true && !automatic
        keep.state = automatic || selectedPass?.kept == true ? .on : .off
    }
    func tableViewSelectionDidChange(_ notification: Notification) { updateKeep() }

    @objc private func changeLifetime() {
        guard let value = Lifetime(rawValue:duration.indexOfSelectedItem) else { return }
        defer { duration.selectItem(at:lifetime.rawValue) }
        if value.rawValue < lifetime.rawValue {
            let alert = NSAlert()
            alert.messageText = "Keep tracks for \(value.label)?"
            alert.informativeText = "Older tracks will be permanently deleted unless marked ★. Passage details stay in the list. You can mark tracks before shortening the period."
            alert.addButton(withTitle:"Cancel")
            alert.addButton(withTitle:"Change period")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        do { try setLifetime(value); scheduleCleanup(after:5) }
        catch { NSAlert(error:error).runModal() }
    }

    @objc private func toggleKeep() {
        guard let p = selectedPass else { updateKeep(); return }
        if p.kept, let cutoff = lifetime.cutoff(Date()), p.time < cutoff {
            let alert = NSAlert()
            alert.messageText = "Stop keeping this track?"
            alert.informativeText = "The next cleanup may permanently delete this track. Its passage details will remain."
            alert.addButton(withTitle:"Cancel")
            alert.addButton(withTitle:"Remove protection")
            guard alert.runModal() == .alertSecondButtonReturn else { updateKeep(); return }
        }
        do { try protect(p,enabled:!p.kept) }
        catch { NSAlert(error:error).runModal() }
        reload()
    }

    private func reload() {
        allRows = savedPassages()
        applySearch()
    }
    func savedPassages() -> [Passage] {
        var result = [Passage]()
        lastRefresh = Date()
        var statement: OpaquePointer?
        if db != nil, sqlite3_prepare_v2(db,"SELECT p.hex,call,round(meters),nearest,EXISTS(SELECT 1 FROM helicopter_passes h WHERE h.hex=p.hex AND h.nearest=p.nearest),COALESCE(f.registration,r.registration,''),EXISTS(SELECT 1 FROM kept_tracks k WHERE k.hex=p.hex AND k.nearest=p.nearest),EXISTS(SELECT 1 FROM track_points t WHERE t.hex=p.hex AND t.nearest=p.nearest),f.hex IS NOT NULL FROM passages p LEFT JOIN (SELECT hex,min(registration) AS registration FROM favorite_addresses GROUP BY hex) f ON f.hex=p.hex LEFT JOIN registrations r ON r.hex=p.hex ORDER BY meters,nearest DESC",-1,&statement,nil) == SQLITE_OK {
            while sqlite3_step(statement) == SQLITE_ROW {
                result.append(Passage(hex:String(cString:sqlite3_column_text(statement,0)),call:String(cString:sqlite3_column_text(statement,1)),meters:Int(sqlite3_column_int(statement,2)),time:Date(timeIntervalSince1970:sqlite3_column_double(statement,3)),rotorCategory:sqlite3_column_int(statement,4) != 0,knownRegistration:String(cString:sqlite3_column_text(statement,5)),kept:sqlite3_column_int(statement,6) != 0,hasTrack:sqlite3_column_int(statement,7) != 0,favourite:sqlite3_column_int(statement,8) != 0))
            }
        }
        sqlite3_finalize(statement)
        return result
    }
    func controlTextDidChange(_ notification: Notification) {
        replay.reset(); exampleVisible = false
        table.deselectAll(nil)
        applySearch()
        if !rows.isEmpty { table.scrollRowToVisible(0) }
    }
    private func applySearch() {
        let old = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
        let query = Passage.normalize(search.stringValue)
        rows = query.isEmpty ? allRows : allRows.filter { $0.matches(query) }
        table.reloadData()
        if let old, let i = rows.firstIndex(where: { $0.hex == old.hex && $0.time == old.time }) {
            table.selectRowIndexes(IndexSet(integer:i), byExtendingSelection:false)
        } else if !exampleVisible && !replay.active {
            replay.reset()
            table.deselectAll(nil)
            map.removeAnnotations(map.annotations)
            map.removeOverlays(map.overlays)
            caption.stringValue = rows.isEmpty && !query.isEmpty ? "No matching passages." : "Select a pass to view its track."
        }
        updateKeep()
        let status = allRows.isEmpty ? "waiting for antenna data" : "\(rows.count) of \(allRows.count) · closest first · double-click for flight info"
        window?.title = notice ?? "Passages · " + status
    }
    @objc func show() {
        if window == nil {
            let w = NSWindow(contentRect:NSRect(x:0,y:0,width:720,height:700),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
            w.isReleasedWhenClosed = false
            for (name,width) in [("Flight",137),("Registration",95),("ICAO",90),("Distance",100),("Date and time",210)] {
                let col = NSTableColumn(identifier:.init(name)); col.title = name; col.width = CGFloat(width); table.addTableColumn(col)
            }
            table.delegate = self; table.dataSource = self
            table.target = self; table.action = #selector(showTrack); table.doubleAction = #selector(lookup)
            let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.documentView = table
            map.delegate = self
            map.appearance = NSAppearance(named: .darkAqua)
            search.placeholderString = "Search by flight, ICAO, known registration or helicopter"
            search.setAccessibilityLabel("Search passages")
            search.delegate = self
            let example = NSButton(title:"Example · KLM78W",target:self,action:#selector(showExample))
            let favouritesButton = NSButton(title:"Favourites…",target:self,action:#selector(editFavourites))
            let header = NSStackView(views:[search,favouritesButton,example])
            let viewport = replay.attach(map,archive:true)
            NotificationCenter.default.addObserver(self,selector:#selector(stopReplay),name:NSWindow.willCloseNotification,object:w)
            duration.addItems(withTitles:Lifetime.allCases.map { $0.label })
            duration.selectItem(at:lifetime.rawValue)
            duration.target = self; duration.action = #selector(changeLifetime)
            duration.setAccessibilityLabel("Keep tracks for")
            duration.toolTip = "Only tracks expire. All passages stay in the list."
            keep.target = self; keep.action = #selector(toggleKeep)
            let options = NSStackView(views:[NSTextField(labelWithString:"Keep tracks for"),duration,keep])
            options.spacing = 12
            let stack = NSStackView(views:[header,options,scroll,caption,viewport])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 8
            w.contentView = stack
            header.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive = true
            scroll.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive = true
            scroll.heightAnchor.constraint(equalTo:stack.heightAnchor,multiplier:0.32).isActive = true
            viewport.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive = true
            viewport.heightAnchor.constraint(greaterThanOrEqualToConstant:200).isActive = true
            map.setRegion(MKCoordinateRegion(center:home,latitudinalMeters:20000,longitudinalMeters:20000),animated:false)
            w.minSize = NSSize(width:590,height:520)
            w.center(); window = w
        }
        reload()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(search)
    }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any? {
        let p = rows[row]
        switch column?.identifier.rawValue {
        case "Flight": return (p.kept || (p.favourite && p.hasTrack) ? "★ " : "") + (p.helicopter ? "🚁 " : "") + p.call
        case "Registration": return p.registration
        case "ICAO": return p.hex
        case "Distance": return "\(p.meters) m"
        default: return DateFormatter.localizedString(from:p.time,dateStyle:.medium,timeStyle:.medium)
        }
    }
    @objc private func showTrack() {
        guard rows.indices.contains(table.clickedRow) else { return }
        let p = rows[table.clickedRow]
        exampleVisible = false
        updateKeep()
        display(p, samples:positions(p))
    }

    func hideHistory() { window?.orderOut(nil); exampleVisible = false; table.deselectAll(nil) }
    @objc private func stopReplay() { replay.pause() }
    @objc func showExample() {
        guard let url = Bundle.main.url(forResource:"KLM78W",withExtension:"csv"),
              let points = try? ReplayPoint.example(url), let first = points.first else { return }
        table.deselectAll(nil)
        exampleVisible = true
        display(Passage(hex:"486953",call:"KLM78W",meters:0,time:first.time),samples:points)
        replay.toggle()
    }

    func positions(_ p: Passage) -> [ReplayPoint] {
        var stmt: OpaquePointer?
        let sql = """
            SELECT t.stamp,t.lat,t.lon,g.stamp IS NOT NULL,0,t.altitude_ft,t.speed_kt,t.track_deg FROM track_points t
            LEFT JOIN replay_ground g ON g.hex=t.hex AND g.nearest=t.nearest AND g.stamp=t.stamp AND g.internet=0
            WHERE t.hex=?1 AND t.nearest=?2
            UNION ALL SELECT stamp,lat,lon,1,1,altitude_ft,speed_kt,track_deg FROM replay_ground WHERE hex=?1 AND nearest=?2 AND internet=1
            ORDER BY 1
            """
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt,1,(p.hex as NSString).utf8String,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        sqlite3_bind_double(stmt,2,p.time.timeIntervalSince1970)
        func optional(_ column: Int32) -> Double? {
            sqlite3_column_type(stmt,column) == SQLITE_NULL ? nil : sqlite3_column_double(stmt,column)
        }
        var samples = [ReplayPoint]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            samples.append(ReplayPoint(time:Date(timeIntervalSince1970:sqlite3_column_double(stmt,0)),
                coordinate:.init(latitude:sqlite3_column_double(stmt,1),longitude:sqlite3_column_double(stmt,2)),
                ground:sqlite3_column_int(stmt,3) != 0,supplement:sqlite3_column_int(stmt,4) != 0,
                altitude:optional(5),speed:optional(6),track:optional(7)))
        }
        return samples
    }

    func display(_ p: Passage, samples: [ReplayPoint]) {
        replay.reset()
        replay.load(samples,call:p.call,rotor:p.helicopter)
        map.removeAnnotations(map.annotations)
        map.removeOverlays(map.overlays)
        let coords = samples.map(\.coordinate)
        let nearest = exampleVisible ? nil : samples.first(where: { $0.time == p.time })?.coordinate
        if p.helicopter, let end = coords.last, let closest = nearest,
           MKMapPoint(end).distance(to: MKMapPoint(closest)) > 1 {
            let last = Flight(hex:p.hex, call:p.call, registration:p.hex, type:"ADS-B",
                              coordinate:end, altitude:nil, speed:nil, track:nil, climb:nil,
                              ground:false, seen:0, rotorCategory:true)
            map.addAnnotation(Plane(last))
        }
        let house = MKPointAnnotation(); house.coordinate = home; house.title = "Home"; map.addAnnotation(house)
        var bounds = MKMapRect(origin:MKMapPoint(home),size:MKMapSize(width:1,height:1)).insetBy(dx:-3500,dy:-3500)
        for coord in coords { bounds = bounds.union(MKMapRect(origin:MKMapPoint(coord),size:MKMapSize(width:1,height:1))) }
        map.addOverlays(ReplayPoint.lines(samples))
        if let nearest {
            let dot = MKPointAnnotation(); dot.coordinate = nearest; dot.title = "Closest observed"; map.addAnnotation(dot)
        }
        let time = DateFormatter.localizedString(from:p.time,dateStyle:.medium,timeStyle:.medium)
        caption.stringValue = "\(p.call) · \(p.meters) m · \(time)" + (coords.isEmpty ? " · No saved track" : nearest == nil ? " · Closest point unavailable" : "")
        if exampleVisible { caption.stringValue = "Example · KLM78W · PH-NXX · 31 Dec 2026 · near A64" }
        map.setVisibleMapRect(bounds,edgePadding:NSEdgeInsets(top:45,left:45,bottom:45,right:45),animated:false)
    }
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        let renderer = MKPolylineRenderer(overlay:overlay)
        renderer.strokeColor = (overlay as? MKPolyline)?.title == "Internet ground" ? .systemOrange : .systemTeal; renderer.lineWidth = 3
        return renderer
    }
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if let plane = annotation as? Plane {
            return PlaneView(annotation:plane,reuseIdentifier:nil)
        }
        if annotation.title == "Closest observed" {
            let dot = MKAnnotationView(annotation:annotation,reuseIdentifier:nil)
            dot.frame.size = NSSize(width:14,height:14); dot.wantsLayer = true
            dot.layer?.cornerRadius = 7; dot.layer?.backgroundColor = NSColor.systemPink.cgColor
            dot.layer?.borderWidth = 2; dot.layer?.borderColor = NSColor.white.cgColor
            dot.zPriority = .max; dot.displayPriority = .required; return dot
        }
        let marker = MKMarkerAnnotationView(annotation:annotation,reuseIdentifier:nil)
        marker.markerTintColor = .systemOrange
        marker.glyphImage = NSImage(systemSymbolName:"house.fill",accessibilityDescription:"Home")
        return marker
    }
    @objc private func lookup() {
        guard rows.indices.contains(table.clickedRow) else { return }
        let p = rows[table.clickedRow]
        var points = [RouteCheck.Point]()
        var stmt: OpaquePointer?
        let sql = "SELECT stamp,lat,lon FROM track_points WHERE hex=? AND nearest=? ORDER BY stamp DESC LIMIT 512"
        if sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK {
            sqlite3_bind_text(stmt,1,(p.hex as NSString).utf8String,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
            sqlite3_bind_double(stmt,2,p.time.timeIntervalSince1970)
            while sqlite3_step(stmt) == SQLITE_ROW {
                points.append((Date(timeIntervalSince1970:sqlite3_column_double(stmt,0)),
                               .init(latitude:sqlite3_column_double(stmt,1),longitude:sqlite3_column_double(stmt,2))))
            }
        }
        sqlite3_finalize(stmt)
        flightInfo(hex:p.hex,call:p.call,passage:p,observation:RouteCheck.from(points.reversed()))
    }
}

extension PassageBook {
    func localIdentity(hex:String, observed:Date) -> (call:String?, registration:String?) {
        let id = hex.uppercased(), stamp = observed.timeIntervalSince1970
        let buffered = pending.reversed().first {
            $0.flight.hex.uppercased() == id && abs($0.stamp - stamp) < 600 &&
            FlightLookup.callsign($0.flight.call,hex:id) != nil
        }
        var result = (call:FlightLookup.callsign(buffered?.flight.call,hex:id),
                      registration:pendingRegistrations[id] ?? learned[id])
        // nearest is the closest point, which may be later than the selected observation.
        let sql = """
        SELECT (SELECT call FROM passages p WHERE p.hex=?1 AND p.last>=?2
          AND (p.nearest<=?2 OR EXISTS (SELECT 1 FROM track_points t
            WHERE t.hex=p.hex AND t.nearest=p.nearest AND t.stamp<=?2))
          ORDER BY p.last LIMIT 1), (SELECT registration FROM registrations WHERE hex=?1)
        """
        var stmt: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return result }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt,1,(id as NSString).utf8String,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        sqlite3_bind_double(stmt,2,stamp)
        if sqlite3_step(stmt) == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt,0) {
                result.call = result.call ?? FlightLookup.callsign(String(cString:raw),hex:id)
            }
            if let reg = sqlite3_column_text(stmt,1) { result.registration = result.registration ?? String(cString:reg) }
        }
        return result
    }

func flightInfo(hex:String,call supplied:String,received:Date? = nil,flight:Flight? = nil,passage:Passage? = nil,observation:RouteCheck? = nil) {
    let observed = passage?.time ?? received ?? observation?.observed ?? Date()
    let direct = FlightLookup.callsign(supplied,hex:hex)
    let local = direct == nil ? localIdentity(hex:hex,observed:observed) : nil
    let call = direct ?? local?.call ?? hex
    let hlp = Rotorcraft.isHLP(hex, flight?.registration ?? "")
    let service = Rotorcraft.lifeliner(call)
    let helicopter = hlp || service != nil || flight?.isHelicopter == true || passage?.helicopter == true
    let agent = FlightLookup.agent
    @Sendable func requestFor(_ url: URL) -> URLRequest {
        var request = URLRequest(url:url,timeoutInterval:8)
        request.setValue(agent,forHTTPHeaderField:"User-Agent")
        return request
    }
    var url = URLComponents(string:"https://api.adsbdb.com/v0/aircraft")!
    url.path += "/" + hex
    if call.uppercased() != hex.uppercased() { url.queryItems = [URLQueryItem(name:"callsign",value:call)] }
    guard let address = url.url else { return }
    @Sendable func details(_ response: [String:Any]?, _ error: Error?, check: RouteCheck.Warning? = nil, extra: FlightLookup = FlightLookup()) {
        var lines = [String]()
        if let service { lines.append(service + " · Air ambulance") }
        if hlp {
            lines += ["Airbus H135 · PH-HLP", "ANWB Medical Air Assistance"]
        } else if let ac = response?["aircraft"] as? [String:Any] {
            lines += ["manufacturer","type","registration","registered_owner"].compactMap { FlightLookup.text(ac[$0]) }
        }
        if helicopter {
            if lines.isEmpty { lines.append("Helicopter") }
            if !hlp, let f = flight, response?["aircraft"] == nil {
                if f.displayType != "Helicopter" { lines.append(f.displayType) }
                if f.registration != "Unknown", f.registration != hex { lines.append(f.registration) }
            }
            if let p = passage {
                let stamp = DateFormatter.localizedString(from:p.time,dateStyle:.medium,timeStyle:.medium)
                lines.append("Closest observed: \(p.meters) m · \(stamp)")
            } else if let f = flight {
                lines.append(String(format:"%.1f km from home",f.km))
                if let h = f.altitude { lines.append(String(format:"Altitude: %.0f m above sea level",h*0.3048)) }
                if let speed = f.speed { lines.append(String(format:"Speed: %.0f km/h",speed*1.852)) }
            }
        }
        let routeInfo = response?["flightroute"] as? [String:Any]
        let scheduled = !helicopter && FlightLookup.hasRoute(routeInfo)
        if let route = extra.route { lines.append(route) }
        if scheduled, let route = routeInfo {
            if let number = route["callsign_iata"] as? String { lines.append(number) }
            let airports = ["origin","destination"].compactMap { key -> String? in
                guard let airport = route[key] as? [String:Any] else { return nil }
                return [airport["municipality"] as? String,airport["iata_code"] as? String].compactMap{$0}.joined(separator:" · ")
            }
            if airports.count == 2 { lines.append(airports.joined(separator:" → ")) }
        }
        let message = lines.isEmpty ? (error?.localizedDescription ?? "No matching aircraft or route found.") : lines.joined(separator:"\n")
        let aircraft = response?["aircraft"] as? [String:Any]
        var credits = [String]()
        if let source = extra.callSource { credits.append("Callsign: " + source) }
        if hlp { credits.append("Aircraft identified by Planes Near Home") }
        if !extra.sources.isEmpty { credits.append("Aircraft: " + extra.sources.joined(separator:" · ")) }
        if let check {
            credits.append("⚠ Check route · adsbdb schedule above\n" + check.note)
        } else if scheduled {
            credits.append("Route: adsbdb · scheduled route only. Live status may vary.")
        } else if extra.route != nil {
            credits.append("Scheduled route · actual flight may vary.")
        }
        let source = credits.joined(separator:"\n")
        let photoURL = (aircraft?["url_photo"] as? String).flatMap(URL.init(string:))
        func present(_ photo: Data?, credit: String? = nil, page: URL? = nil) {
            DispatchQueue.main.async {
                let alert = NSAlert()
                let title = extra.recoveredCall ?? call
                alert.messageText = title.uppercased() == hex.uppercased() ? hex : title + " · " + hex
                alert.informativeText = message + (source.isEmpty ? "" : "\n\n" + source)
                var imageView: NSImageView?
                if let photo, let image = NSImage(data: photo), image.isValid {
                    let view = NSImageView(frame:NSRect(x:0,y:0,width:350,height:210))
                    view.image = image
                    view.imageScaling = .scaleProportionallyUpOrDown
                    view.setAccessibilityLabel("Aircraft photo " + (hlp ? "PH-HLP" : (aircraft?["registration"] as? String ?? hex)))
                    imageView = view
                    alert.informativeText += "\nPhoto: " + (credit ?? photoURL?.host ?? "adsbdb")
                } else if aircraft != nil || helicopter {
                    alert.informativeText += "\nNo aircraft photo available."
                }
                if let check {
                    alert.accessoryView = RouteCompass(check,photo:imageView)
                } else {
                    alert.accessoryView = imageView
                }
                alert.addButton(withTitle:"OK")
                if page != nil { alert.addButton(withTitle:"Open photo page") }
                if alert.runModal() == .alertSecondButtonReturn, let page { NSWorkspace.shared.open(page) }
            }
        }
        let registration = hlp ? "PH-HLP" : (aircraft?["registration"] as? String ?? flight?.registration)
        func alternativePhoto(useRegistration: Bool = true) {
            var key = "hex/" + hex
            if useRegistration, let reg = registration, reg != hex, reg != "Unknown",
               !reg.isEmpty, reg.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) {
                key = "reg/" + reg
            }
            guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }),
                  let api = URL(string:"https://api.planespotters.net/pub/photos/" + key) else { present(nil); return }
            let byRegistration = key.hasPrefix("reg/")
            URLSession.shared.dataTask(with:requestFor(api)) { data, _, _ in
                let result = data.flatMap { try? JSONSerialization.jsonObject(with:$0) as? [String:Any] }
                if byRegistration, let matches = result?["photos"] as? [[String:Any]], matches.isEmpty {
                    alternativePhoto(useRegistration:false)
                    return
                }
                guard let entry = (result?["photos"] as? [[String:Any]])?.first,
                      let thumb = entry["thumbnail_large"] as? [String:Any],
                      let path = thumb["src"] as? String, let url = URL(string:path), url.scheme == "https",
                      let name = entry["photographer"] as? String,
                      let link = entry["link"] as? String, let page = URL(string:link), page.scheme == "https" else { present(nil); return }
                URLSession.shared.dataTask(with:requestFor(url)) { bytes, _, _ in
                    present(bytes, credit:name + " · Planespotters.net", page:page)
                }.resume()
            }.resume()
        }
        guard let photoURL, photoURL.scheme == "https" else { alternativePhoto(); return }
        let request = URLRequest(url:photoURL,timeoutInterval:6)
        URLSession.shared.dataTask(with:request) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            if ok, let data, NSBitmapImageRep(data:data) != nil { present(data) } else { alternativePhoto() }
        }.resume()
    }
    if hlp { details(nil,nil); return }
    URLSession.shared.dataTask(with:requestFor(address)) { data, _, error in
        let json = data.flatMap { try? JSONSerialization.jsonObject(with:$0) as? [String:Any] }
        let response = json?["response"] as? [String:Any]
        Task {
            let extra = await FlightLookup.supplement(hex:hex,call:call,observed:observed,response:response,
                localRegistration:flight?.registration,localType:flight?.type,helicopter:helicopter,
                localSource:flight?.groundSource?.rawValue ?? "adsb.lol",
                recoveredLocally:local?.call != nil, savedRegistration:local?.registration ?? passage?.registration)
            if let value = FlightLookup.text(extra.aircraft["registration"]) {
                DispatchQueue.main.async { self.remember(value, for:hex) }
            }
            var merged = response ?? [:]
            merged.removeValue(forKey:"aircraft")
            if !extra.aircraft.isEmpty { merged["aircraft"] = extra.aircraft }
            if let schedule = extra.callsignSchedule { merged["flightroute"] = schedule }
            // Prefer a dated flight matching the recovered callsign and registration.
            if extra.recoveredCall != nil && extra.route != nil { merged.removeValue(forKey:"flightroute") }
            let info = merged
            let checkRoute = !helicopter && FlightLookup.hasRoute(info["flightroute"] as? [String:Any])
            RouteCheck.lookup(checkRoute ? observation : nil,call:extra.recoveredCall ?? call.uppercased(),response:info,agent:agent) { check in
                details(info,error,check:check,extra:extra)
            }
        }
    }.resume()
}
}
