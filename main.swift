import AppKit
import MapKit
import Foundation

let exampleLocation = CLLocationCoordinate2D(latitude: 52.31, longitude: 4.77)
var home = exampleLocation
var endpoint: URL {
    URL(string: "https://api.adsb.lol/v2/lat/\(home.latitude)/lon/\(home.longitude)/dist/35")!
}
var support: URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Planes Near Home")
        .appendingPathComponent("\(home.latitude)_\(home.longitude)", isDirectory: true)
}

func savedLocation() -> CLLocationCoordinate2D? {
    guard let values = UserDefaults.standard.array(forKey: "homeCoordinates") as? [Double],
          values.count == 2 else { return nil }
    let location = CLLocationCoordinate2D(latitude: values[0], longitude: values[1])
    return CLLocationCoordinate2DIsValid(location) ? location : nil
}

func chooseLocation() -> CLLocationCoordinate2D? {
    let dialog = NSAlert()
    dialog.messageText = "Choose your home location"
    dialog.informativeText = """
    Enter latitude and longitude in decimal degrees. Use negative values for south or west. The example is Schiphol Airport.

    Internet mode sends these coordinates to adsb.lol. You can use a nearby landmark. Apple Maps loads the surrounding area.
    """
    dialog.addButton(withTitle: "Save")
    dialog.addButton(withTitle: "Cancel")
    let latitude = NSTextField(string: String(home.latitude))
    let longitude = NSTextField(string: String(home.longitude))
    let fields = NSStackView(views: [NSTextField(labelWithString: "Latitude"), latitude,
                                     NSTextField(labelWithString: "Longitude"), longitude])
    fields.orientation = .vertical
    fields.alignment = .leading
    fields.frame = NSRect(x: 0, y: 0, width: 280, height: 110)
    for field in [latitude, longitude] {
        field.widthAnchor.constraint(equalToConstant: 275).isActive = true
    }
    dialog.accessoryView = fields
    dialog.window.initialFirstResponder = latitude
    func value(_ field: NSTextField) -> Double? {
        Double(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "."))
    }
    while dialog.runModal() == .alertFirstButtonReturn {
        if let lat = value(latitude), let lon = value(longitude),
           (-90...90).contains(lat), (-180...180).contains(lon) {
            UserDefaults.standard.set([lat, lon], forKey: "homeCoordinates")
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        dialog.messageText = "Use latitude −90 to 90 and longitude −180 to 180."
    }
    return nil
}

func number(_ value: Any?) -> Double? { guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }; return n.doubleValue }
func distance(_ point: CLLocationCoordinate2D) -> Double { CLLocation(latitude: home.latitude, longitude: home.longitude).distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) / 1000 }
func bearing(_ point: CLLocationCoordinate2D) -> Double {
    let a = home.latitude * .pi / 180, b = point.latitude * .pi / 180, d = (point.longitude-home.longitude) * .pi / 180
    return (atan2(sin(d)*cos(b), cos(a)*sin(b)-sin(a)*cos(b)*cos(d)) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
}
func compass(_ degrees: Double) -> String { ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"][Int((degrees + 22.5)/45) % 8] }
enum Rotorcraft {
    // Identification frame TC 4, category 7 (A7). A callsign describes a service,
    // not a particular airframe, so never infer a registration from it.
    static let types: Set<String> = [
        "EC35","EC45","EC30","EC20","EC25","EC55","EC75","H145","H160","H175",
        "AS50","AS55","AS65","AS32","A109","A119","A139","A169","A189","B06",
        "B407","B412","B429","B505","B212","B430","B47G","BK17","BO15",
        "R22","R44","R66","S76","S92","S61","S70","H60","H47","H64","NH90","MD52","MD60","MD90"
    ]
    static func lifeliner(_ call: String) -> String? {
        let id = call.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard ["LIFELN1","LIFELN2","LIFELN3","LIFELN4"].contains(id) else { return nil }
        return "Lifeliner " + id.suffix(1)
    }
    static func isHLP(_ hex: String, _ registration: String = "") -> Bool {
        hex.uppercased() == "486A30" || registration.uppercased() == "PH-HLP"
    }
}

struct Flight {
    let hex: String, call: String, registration: String, type: String
    let coordinate: CLLocationCoordinate2D
    let altitude: Double?, speed: Double?, track: Double?, climb: Double?
    let ground: Bool, seen: Double
    var rotorCategory = false
    var supplemental = false
    var groundSource: GroundSource?
    var isHelicopter: Bool {
        rotorCategory || Rotorcraft.isHLP(hex, registration) ||
        Rotorcraft.lifeliner(call) != nil || Rotorcraft.types.contains(type.uppercased())
    }
    var displayRegistration: String { Rotorcraft.isHLP(hex, registration) ? "PH-HLP" : registration }
    var displayType: String {
        if Rotorcraft.isHLP(hex, registration) { return "H135" }
        return isHelicopter && ["ADS-B","Unknown"].contains(type) ? "Helicopter" : type
    }
    var groundLabel: String {
        if let speed { return speed > 0 ? "Moving on ground" : "Stopped on ground" }
        return "On the ground"
    }
    func symbolColor(selected: Bool) -> NSColor {
        ground ? .systemOrange : (selected ? .systemYellow : .systemCyan)
    }
    var km: Double { distance(coordinate) }
}
func parse(_ data: Data) throws -> [Flight] {
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = (root["ac"] ?? root["aircraft"]) as? [[String: Any]] else { throw NSError(domain: "Flight data", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unexpected data format."]) }
    var ids = Set<String>()
    return rows.compactMap { row -> Flight? in
        guard let hex = row["hex"] as? String, !hex.isEmpty, ids.insert(hex).inserted,
              let lat = number(row["lat"]), let lon = number(row["lon"]), abs(lat) <= 90, abs(lon) <= 180,
              let seen = number(row["seen_pos"]), seen >= 0, seen <= 120 else { return nil }
        guard !["GND","EMER"].contains(row["t"] as? String ?? ""), !["C1","C2","C3"].contains(row["category"] as? String ?? "") else { return nil }
        let call = (row["flight"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Flight(hex: hex, call: call.isEmpty ? hex.uppercased() : call, registration: row["r"] as? String ?? "Unknown", type: row["t"] as? String ?? "Unknown", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), altitude: number(row["alt_baro"]), speed: number(row["gs"]), track: number(row["track"]), climb: number(row["baro_rate"]), ground: row["alt_baro"] as? String == "ground", seen: seen, rotorCategory: (row["category"] as? String)?.uppercased() == "A7")
    }.sorted { $0.km < $1.km }
}
final class Plane: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var flight: Flight
    // Historical Passages annotations keep their default full opacity.
    var opacity: CGFloat = 1
    static func opacity(age: TimeInterval, local: Bool) -> CGFloat {
        // Allow normal gaps between position reports, including the internet polling interval.
        let delay: TimeInterval = local ? 5 : 180
        let elapsed = max(0, age - delay)
        if elapsed <= 300 { return 1 - 0.8 * elapsed / 300 }
        let remaining = (local ? 600.0 : 900.0) - delay - 300
        return max(0.1, 0.2 - 0.1 * (elapsed - 300) / remaining)
    }
    var title: String? { flight.call }
    init(_ flight: Flight) { self.flight = flight; coordinate = flight.coordinate }
    func update(_ next: Flight) { flight = next; coordinate = next.coordinate }
}
final class PlaneView: MKAnnotationView {
    override var isFlipped: Bool { false }
    var chosen = false { didSet { needsDisplay = true } }
    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = NSRect(x: 0, y: 0, width: 40, height: 40)
        canShowCallout = false; collisionMode = .circle; displayPriority = .required
        if let f = (annotation as? Plane)?.flight {
            setAccessibilityLabel((f.isHelicopter ? "Helicopter " : "Aircraft ") + f.call)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    // Keep the side profile upright. The small rim marker shows ground track.
    private func drawHelicopter(_ flight: Flight) {
        let ink = flight.symbolColor(selected: chosen)
        ink.setFill(); ink.setStroke()
        if let track = flight.track {
            let angle = CGFloat(track) * .pi / 180
            NSBezierPath(ovalIn: NSRect(x:18.5+16*sin(angle),y:18.5+16*cos(angle),width:3,height:3)).fill()
        }
        let transform = NSAffineTransform()
        if let track = flight.track, track > 180 {
            transform.translateX(by:40,yBy:0); transform.scaleX(by:-1,yBy:1)
        }
        transform.concat()
        func line(_ x: CGFloat,_ y: CGFloat,_ x2: CGFloat,_ y2: CGFloat,_ width: CGFloat = 2) {
            let p = NSBezierPath()
            p.lineWidth = width; p.lineCapStyle = .round
            p.move(to: NSPoint(x:x,y:y)); p.line(to: NSPoint(x:x2,y:y2)); p.stroke()
        }
        line(12,29,33,29); line(22,29,22,25)
        line(8,23,17,20,3); line(7,20.5,9,25.5); line(5.5,24,10.5,22)
        line(20,16,19,12); line(27,16,26,12)
        line(16,12,30,12); line(30,12,32,13.5)
        let cabin = NSBezierPath()
        cabin.move(to: NSPoint(x:20,y:15))
        cabin.curve(to:NSPoint(x:20,y:25),controlPoint1:NSPoint(x:13,y:15),controlPoint2:NSPoint(x:13,y:25))
        cabin.line(to:NSPoint(x:24,y:25))
        cabin.curve(to:NSPoint(x:29,y:15),controlPoint1:NSPoint(x:32,y:25),controlPoint2:NSPoint(x:38,y:15))
        cabin.close(); cabin.fill()
        NSColor(calibratedWhite:0.09,alpha:1).setFill()
        let glass = NSBezierPath()
        glass.move(to:NSPoint(x:25,y:23))
        glass.curve(to:NSPoint(x:31,y:19),controlPoint1:NSPoint(x:28,y:23),controlPoint2:NSPoint(x:30,y:21))
        glass.line(to:NSPoint(x:25,y:19)); glass.close(); glass.fill()
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let plane = annotation as? Plane else { return }
        // Fade the disc and glyph together, keeping the selection ring legible.
        let context = NSGraphicsContext.current?.cgContext
        let faded = plane.opacity < 1
        if faded {
            context?.saveGState()
            context?.setAlpha(plane.opacity)
            context?.beginTransparencyLayer(auxiliaryInfo:nil)
        }
        NSColor(calibratedWhite: 0.06, alpha: 0.83).setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2)).fill()
        NSGraphicsContext.saveGraphicsState()
        if plane.flight.isHelicopter {
            drawHelicopter(plane.flight)
        } else {
            let transform = NSAffineTransform()
            transform.translateX(by:20,yBy:20)
            transform.rotate(byDegrees:CGFloat(-(plane.flight.track ?? 0)))
            transform.concat()
            let path = NSBezierPath()
            let shape: [(CGFloat,CGFloat)] = [(0,15),(-3,4),(-13,-1),(-13,-4),(-3,-2),(-2,-10),(-6,-13),(0,-10),(6,-13),(2,-10),(3,-2),(13,-4),(13,-1),(3,4)]
            path.move(to: NSPoint(x: shape[0].0, y: shape[0].1))
            for p in shape.dropFirst() { path.line(to: NSPoint(x:p.0,y:p.1)) }; path.close()
            plane.flight.symbolColor(selected: chosen).setFill(); path.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        if faded {
            context?.endTransparencyLayer()
            context?.restoreGState()
        }
        if chosen { NSColor.systemYellow.setStroke(); let circle = NSBezierPath(ovalIn: bounds.insetBy(dx:1.5,dy:1.5)); circle.lineWidth = 2; circle.stroke() }
    }
}
// Observe the main window only. MapKit still handles its own gestures and
// annotation selection, including clicks on a different aircraft.
final class FlightWindow: NSWindow {
    weak var tracker: App?
    private var rowClick: (point: NSPoint, id: String)?
    private var candidate: (point: NSPoint, id: String)?

    override func sendEvent(_ event: NSEvent) {
        guard let app = tracker, attachedSheet == nil else { return super.sendEvent(event) }
        switch event.type {
        case .keyDown where event.keyCode == 53 && app.selection != nil &&
                event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty:
            candidate = nil
            app.clearSelection()
            return
        case .leftMouseDown:
            candidate = nil
            rowClick = nil
            let point = event.locationInWindow
            if let id = app.selection, app.isSelectedRow(at: point, id: id),
               event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                // Capture only repeat clicks. NSTableView handles new rows normally.
                rowClick = (point, id)
                return
            }
            if app.map.bounds.contains(app.map.convert(point, from: nil)) {
                app.clearedPlaneID = nil
            }
            // Take the snapshot before MapKit can change its selected annotation.
            if let id = app.selection, app.canClear(at: event.locationInWindow, selected: id) {
                candidate = (event.locationInWindow, id)
            }
        case .leftMouseDragged:
            candidate = nil
            rowClick = nil
        case .leftMouseUp:
            if let row = rowClick {
                rowClick = nil
                let point = event.locationInWindow
                if app.selection == row.id, app.isSelectedRow(at: point, id: row.id),
                   hypot(point.x - row.point.x, point.y - row.point.y) < 4 {
                    app.clearSelection()
                }
                return
            }
            let click = candidate
            candidate = nil
            super.sendEvent(event)
            if let click, app.selection == click.id,
               hypot(click.point.x - event.locationInWindow.x, click.point.y - event.locationInWindow.y) < 4 {
                app.clearSelection()
            }
            return
        default: break
        }
        super.sendEvent(event)
    }
}

final class App: NSObject, NSApplicationDelegate, MKMapViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var window: NSWindow!
    var radioPanel: RadioPanel?
    lazy var passages = PassageBook()
    let replay = Replay()
    private var recentPoints = [String:[ReplayPoint]]()

    func rememberPoint(_ f: Flight, at time: Date) {
        let key = f.hex
        if let last = recentPoints[key]?.last {
            guard time > last.time else { return }
            if time.timeIntervalSince(last.time) >= 600 { recentPoints[key] = [] }
        }
        recentPoints[key,default:[]].append(ReplayPoint(time:time,coordinate:f.coordinate,ground:f.ground,supplement:f.supplemental,altitude:f.altitude,speed:f.speed,track:f.track))
    }
    private func refreshReplay() {
        guard !replay.active else { return }
        guard let id = selection, let f = planes[id]?.flight else { replay.reset(); return }
        replay.load(recentPoints[id] ?? [],call:f.call,rotor:f.isHelicopter)
    }
    private func resumeLive() {
        replay.reset()
        if let id = selection, let f = planes[id]?.flight { map.setCenter(f.coordinate,animated:false) }
        if selection == nil { detail.stringValue = "Select an aircraft on the map or in the list." }
        refreshReplay(); updateDetail()
        window.makeKeyAndOrderFront(nil)
    }
    @objc func lookupFlight() {
        guard let f = listed.first(where: { $0.hex == selection }) else { return }
        let received = (localPlanes[f.hex]?.1 ?? fetched ?? Date()).addingTimeInterval(-f.seen)
        let movement = f.track.map { RouteCheck(position:f.coordinate,course:$0,observed:received) }
            ?? RouteCheck.from(tracks[f.hex] ?? [])
        passages.flightInfo(hex:f.hex,call:f.call,received:received,flight:f,observation:f.ground ? nil : movement)
    }
    let infoButton = NSButton(title:"Flight info…",target:nil,action:nil)
    let radioButton = NSButton(title:"Radio…",target:nil,action:nil)
    let map = MKMapView(), table = NSTableView(), status = NSTextField(labelWithString: "Loading data…")
    let detail = NSTextField(wrappingLabelWithString: "Select an aircraft on the map or in the list.")
    let title = NSTextField(labelWithString: "Planes Near Home")
    let credit = NSTextField(wrappingLabelWithString:"adsb.lol · updates about every 3 minutes\nPositions are delayed and shown as received.")
    let age = NSTextField(wrappingLabelWithString: "")
    let airborne = NSButton(checkboxWithTitle: "Airborne only", target: nil, action: nil)
    let nearby = NSButton(checkboxWithTitle: "Within 15 km only", target: nil, action: nil)
    var flights: [Flight] = [], listed: [Flight] = [], planes: [String:Plane] = [:], selection: String?
    var fetched: Date?, nextFetch = Date.distantPast, inFlight = false, failure: String?
    var hybrid = false
    var groundRequest: URLSessionDataTask?
    var groundToken = UUID()
    var groundFeeds = GroundFeeds()
    var receiver: SDRplay?
    var localURL: URL?
    var localOffset: UInt64 = 0
    var remainder = Data()
    var localPlanes: [String:(Flight,Date)] = [:]
    let source = NSPopUpButton()
    var passageMarker: MKPointAnnotation?
    var closest: [String:(km: Double, time: Date, coordinate: CLLocationCoordinate2D)] = [:]
    let passageTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        formatter.timeZone = .autoupdatingCurrent
        return formatter
    }()
    var tracks: [String:[(Date, CLLocationCoordinate2D)]] = [:]
    var trackLines: [String:MKPolyline] = [:]
    var supplementalTracks: [String:[(Date, CLLocationCoordinate2D)]] = [:]
    var supplementalLines: [String:MKPolyline] = [:]
    var timer: Timer?, ray: MKPolyline?
    let refresh = NSButton(title: "Refresh", target: nil, action: nil)
    var fixtureMode = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        if !CommandLine.arguments.contains("--fixture") {
            NSApp.activate(ignoringOtherApps: true)
            guard let location = savedLocation() ?? chooseLocation() else {
                NSApp.terminate(nil)
                return
            }
            home = location
        }
        let mainWindow = FlightWindow(contentRect: NSRect(x:0,y:0,width:1180,height:800), styleMask:[.titled,.closable,.miniaturizable,.resizable], backing:.buffered,defer:false)
        mainWindow.tracker = self
        window = mainWindow
        window.title = "Planes Near Home \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")"; window.minSize = NSSize(width:930,height:650); window.center(); window.setFrameAutosaveName("FlightHomeWindow")
        let root = NSView(); root.translatesAutoresizingMaskIntoConstraints = false; window.contentView = root
        map.translatesAutoresizingMaskIntoConstraints = false; map.delegate = self; map.mapType = .standard; map.showsCompass = true; map.showsScale = true; map.showsZoomControls = true; map.isRotateEnabled = false; map.isPitchEnabled = false
        map.appearance = NSAppearance(named: .darkAqua)
        let viewport = replay.attach(map)
        viewport.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(viewport)
        replay.onFrame = { [weak self] in self?.updateDetail() }
        replay.returnLive = { [weak self] in self?.resumeLive() }
        if !CommandLine.arguments.contains("--fixture") { passages.scheduleCleanup() }
        passages.replay.returnLive = { [weak self] in self?.passages.hideHistory(); self?.resumeLive() }
        let panel = NSStackView(); panel.orientation = .vertical; panel.alignment = .leading; panel.spacing = 12; panel.edgeInsets = NSEdgeInsets(top:20,left:18,bottom:16,right:18); panel.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(panel)
        title.font = .systemFont(ofSize:23,weight:.semibold)
        let address = NSButton(title: "Change home…", target: self, action: #selector(changeHome))
        address.bezelStyle = .inline
        let center = NSButton(title:"Center on home",target:self,action:#selector(centerHome))
        radioButton.target = self;radioButton.action = #selector(openRadio)
        infoButton.target = self; infoButton.action = #selector(lookupFlight); infoButton.isEnabled = false
        let historyButton = NSButton(title:"Passages…",target:passages,action:#selector(PassageBook.show))
        let tools = NSStackView(views:[refresh,historyButton,infoButton])
        let homeControls = NSStackView(views:[center,radioButton]);homeControls.orientation = .horizontal;homeControls.spacing = 10
        let ranges = NSSegmentedControl(labels:["Local","City","Region"], trackingMode:.selectOne,target:self,action:#selector(rangeChanged(_:))); ranges.selectedSegment = 1
        nearby.target = self; nearby.action = #selector(filterChanged)
        airborne.toolTip = "Uncheck to include ground traffic. Orange symbols show positions on the ground."
        airborne.target = self; airborne.action = #selector(filterChanged); airborne.state = .on
        refresh.target = self; refresh.action = #selector(requestRefresh)
        status.font = .systemFont(ofSize:12); status.maximumNumberOfLines = 2
        age.font = .systemFont(ofSize:12); age.textColor = .secondaryLabelColor
        detail.font = .systemFont(ofSize:15); detail.maximumNumberOfLines = 0
        let line = NSBox(); line.boxType = .separator
        let heading = NSTextField(labelWithString:"Nearest aircraft"); heading.font = .systemFont(ofSize:13,weight:.semibold)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.borderType = .noBorder; scroll.translatesAutoresizingMaskIntoConstraints = false
        table.target = self
        table.action = #selector(frameClickedFlight)
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("flight")); column.width = 288; table.addTableColumn(column); table.headerView = nil; table.rowHeight = 48; table.delegate = self; table.dataSource = self; table.allowsEmptySelection = true; table.usesAlternatingRowBackgroundColors = true; scroll.documentView = table
        credit.font = .systemFont(ofSize:11); credit.textColor = .secondaryLabelColor
        source.addItems(withTitles:["Internet · adsb.lol","My antenna","Choose another antenna log…","SDRplay RSP1B","SDRplay + Schiphol ground"]); source.target=self; source.action=#selector(changeSource)
        for view in [title,address,homeControls,source,ranges,airborne,nearby,tools,status,age,line,detail,heading,scroll,credit] as [NSView] { panel.addArrangedSubview(view) }
        for view in [status,age,line,detail,scroll,credit] as [NSView] { view.widthAnchor.constraint(equalTo:panel.widthAnchor,constant:-36).isActive = true }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant:130).isActive = true
        detail.heightAnchor.constraint(greaterThanOrEqualToConstant:160).isActive = true
        NSLayoutConstraint.activate([viewport.leadingAnchor.constraint(equalTo:root.leadingAnchor),viewport.topAnchor.constraint(equalTo:root.topAnchor),viewport.bottomAnchor.constraint(equalTo:root.bottomAnchor),viewport.trailingAnchor.constraint(equalTo:panel.leadingAnchor),panel.trailingAnchor.constraint(equalTo:root.trailingAnchor),panel.topAnchor.constraint(equalTo:root.topAnchor),panel.bottomAnchor.constraint(equalTo:root.bottomAnchor),panel.widthAnchor.constraint(equalToConstant:340)])
        let marker = MKPointAnnotation(); marker.coordinate = home; marker.title = "Home"; map.addAnnotation(marker)
        setRange(20000)
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
        if let index = CommandLine.arguments.firstIndex(of:"--fixture"), CommandLine.arguments.count > index+1 {
            fixtureMode = true
            do { flights = try parse(Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[index+1]))); fetched = Date(); updateFlights(); status.stringValue = "TEST DATA — recorded positions"; if let flight = listed.first { choose(flight.hex) } } catch { status.stringValue = error.localizedDescription }
        } else if UserDefaults.standard.bool(forKey: "useSDRplay") {
            source.selectItem(at: UserDefaults.standard.bool(forKey:"schipholGround") ? 4 : 3)
            changeSource()
        } else if (UserDefaults.standard.object(forKey: "useOwnAntenna") as? Bool)
                    ?? (UserDefaults.standard.data(forKey: "antennaLogBookmark") != nil) {
            source.selectItem(at: 1)
            changeSource()
        } else { loadCache(); fetch() }
        timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in self?.tick() }
    }
    func setupMenu() {
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Planes Near Home",
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        menu.addItem(appItem)

        let help = NSMenu(title: "Help")
        for (title, resource, shortcut) in [
            ("English User Guide (PDF)…", "UserGuide", "?"),
            ("Nederlandse opstartkaart (PDF)…", "Opstartkaart", "")
        ] {
            let item = help.addItem(withTitle: title, action: #selector(openUserGuide(_:)),
                                    keyEquivalent: shortcut)
            item.target = self
            item.representedObject = resource
        }
        help.addItem(.separator())
        let creditItem = help.addItem(withTitle: "Schiphol ground data · adsb.fi",
                                      action: #selector(openGroundSource), keyEquivalent: "")
        creditItem.target = self
        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpItem.submenu = help
        menu.addItem(helpItem)
        NSApp.mainMenu = menu
        NSApp.helpMenu = help
    }

    @objc private func openGroundSource() {
        NSWorkspace.shared.open(URL(string: "https://adsb.fi/")!)
    }

    @objc private func openUserGuide(_ sender: NSMenuItem) {
        guard let resource = sender.representedObject as? String,
              let url = Bundle.main.url(forResource: resource, withExtension: "pdf"),
              NSWorkspace.shared.open(url) else {
            let alert = NSAlert()
            alert.messageText = "Could not open the user guide."
            alert.informativeText = "Check your default PDF viewer or reinstall Planes Near Home."
            alert.runModal()
            return
        }
    }

    @objc func changeHome() {
        guard let next = chooseLocation(),
              next.latitude != home.latitude || next.longitude != home.longitude else { return }
        let notice = NSAlert()
        notice.messageText = "Reopen Planes Near Home to use the new location."
        notice.informativeText = "Each location has its own saved passes."
        notice.addButton(withTitle: "Quit")
        notice.runModal()
        NSApp.terminate(nil)
    }
    @objc func openRadio() {
        if radioPanel == nil { radioPanel = RadioPanel() }
        radioPanel?.setPlane(listed.first(where: { $0.hex == selection })?.call)
        radioPanel?.window?.center();radioPanel?.showWindow(nil);radioPanel?.window?.makeKeyAndOrderFront(nil)
    }
    func setRange(_ meters: Double) { map.setRegion(MKCoordinateRegion(center:home,latitudinalMeters:meters,longitudinalMeters:meters),animated:true) }
    @objc func centerHome() { map.setCenter(home,animated:true) }
    @objc func rangeChanged(_ sender: NSSegmentedControl) { setRange([7000.0,20000.0,45000.0][sender.selectedSegment]) }
    @objc func filterChanged() {
        if hybrid {
            if airborne.state == .on { stopSupplement() }
            else { pollGround(Date()) }
        }
        updateFlights()
    }
    func newestLog(in folder: URL, saved: URL?) -> URL? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        var candidates = Set<URL>()
        for directory in Set([folder, saved?.deletingLastPathComponent()].compactMap { $0 }) {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
            candidates.formUnion(files.filter { $0.pathExtension.lowercased() == "csv" })
        }
        if let saved { candidates.insert(saved) }
        return candidates.compactMap { url -> (URL, Date)? in
            guard !url.lastPathComponent.lowercased().hasSuffix("-uat.csv"),
                  let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                  let date = info.contentModificationDate,
                  let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { file.closeFile() }
            let prefix = file.readData(ofLength: 128)
            guard String(decoding: prefix, as: UTF8.self).hasPrefix("ICAO,Flight,Alt,Speed,Track,Lat / Lon,") else { return nil }
            return (url, date)
        }.max { ($0.1, $0.0.path) < ($1.1, $1.0.path) }?.0
    }

    @objc func changeSource() {
        var url: URL?
        let browse = source.indexOfSelectedItem == 2
        let supplement = source.indexOfSelectedItem == 4
        let useSDRplay = source.indexOfSelectedItem == 3 || supplement
        if !useSDRplay && source.indexOfSelectedItem != 0 {
            let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers/de.roskosch.sdr-receiver/Data/Documents")
            var stale = false
            let saved = UserDefaults.standard.data(forKey: "antennaLogBookmark").flatMap {
                try? URL(resolvingBookmarkData: $0, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
            }
            let candidate = newestLog(in: folder, saved: saved) ?? saved ?? folder.appendingPathComponent("Schiphol-live.csv")
            if !browse, let handle = try? FileHandle(forReadingFrom: candidate) {
                handle.closeFile()
                url = candidate
            } else {
                let panel = NSOpenPanel()
                panel.title = "Open active ADS-B log"
                panel.message = "Select the CSV file that SDR-Receiver is writing to."
                let path = NSTextField(labelWithString: candidate.path)
                path.isSelectable = true
                path.sizeToFit()
                panel.accessoryView = path
                panel.directoryURL = candidate.deletingLastPathComponent()
                guard panel.runModal() == .OK, let chosen = panel.url else {
                    source.selectItem(at: receiver != nil ? (hybrid ? 4 : 3) : (localURL == nil ? 0 : 1))
                    return
                }
                url = chosen
            }
            source.selectItem(at: 1)
            if let data = try? url?.bookmarkData() {
                UserDefaults.standard.set(data, forKey: "antennaLogBookmark")
            }
        }
        stopSupplement()
        hybrid = supplement
        UserDefaults.standard.set(hybrid, forKey:"schipholGround")
        if hybrid { airborne.state = .off }
        // Changing only the ground feed must not restart the radio.
        if useSDRplay && receiver != nil {
            if !hybrid {
                supplementalTracks.removeAll()
                for (id,entry) in localPlanes where entry.0.supplemental {
                    localPlanes.removeValue(forKey:id)
                    tracks.removeValue(forKey:id)
                }
            }
            updateLocal(Date())
            pollGround(Date())
            return
        }
        receiver?.stop()
        receiver = nil
        UserDefaults.standard.set(useSDRplay, forKey: "useSDRplay")
        replay.reset(); recentPoints.removeAll()
        closest.removeAll(); tracks.removeAll(); supplementalTracks.removeAll()
        UserDefaults.standard.set(url != nil, forKey: "useOwnAntenna")
        localURL = url
        credit.isHidden = url != nil || useSDRplay
        flights = []; fetched = nil; failure = nil; localPlanes.removeAll(); remainder.removeAll()
        localOffset = 0; updateFlights()
        if useSDRplay {
            refresh.isEnabled = false
            startReceiver()
        } else if let url {
            if let file = try? FileHandle(forReadingFrom: url) {
                localOffset = file.seekToEndOfFile(); file.closeFile()
            }
            refresh.isEnabled = false
            pollLocal()
        } else { loadCache(); tick() }
    }
    func pollLocal() {
        guard let url = localURL else { return }
        let now = Date()
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { file.closeFile() }
            let end = file.seekToEndOfFile()
            if end < localOffset { closest.removeAll(); tracks.removeAll(); localOffset = 0; remainder.removeAll(); localPlanes.removeAll() }
            file.seek(toFileOffset: localOffset)
            let data = file.readData(ofLength: 262144)
            localOffset += UInt64(data.count); remainder.append(data)
            while let newline = remainder.firstIndex(of: 10) {
                let line = String(decoding: remainder.prefix(upTo:newline), as: UTF8.self)
                remainder.removeSubrange(...newline)
                var columns = [String](), field = "", quoted = false
                for c in line {
                    if c == "\"" { quoted.toggle() }
                    else if c == "," && !quoted { columns.append(field); field = "" }
                    else { field.append(c) }
                }
                columns.append(field)
                guard columns.count >= 11 else { continue }
                let id = columns[0].trimmingCharacters(in:.whitespaces)
                let coords = columns[5].split(separator:",").compactMap { Double($0.trimmingCharacters(in:.whitespaces)) }
                guard id.count == 6, id.allSatisfy({ $0.isHexDigit }), coords.count == 2, abs(coords[0]) <= 90, abs(coords[1]) <= 180 else { continue }
                func value(_ i:Int) -> Double? {
                    Double(columns[i].trimmingCharacters(in:.whitespacesAndNewlines).prefix { $0.isNumber || ".-".contains($0) })
                }
                let flight = Flight(hex:id,call:columns[1].isEmpty ? id : columns[1],registration:id,type:"ADS-B",coordinate:.init(latitude:coords[0],longitude:coords[1]),altitude:value(2).map{$0/0.3048},speed:value(3).map{$0/1.852},track:value(4),climb:nil,ground:false,seen:0)
                let received = now.addingTimeInterval(-max(0,value(10) ?? 0))
                recordLocal(flight, at: received, now: now)
            }
            failure = nil
        } catch { failure = "Cannot read log: " + error.localizedDescription }
        updateLocal(now)
        age.stringValue = "My antenna · " + url.lastPathComponent
    }

    func recordLocal(_ flight: Flight, at received: Date, now: Date) {
        let id = flight.hex
        if let previous = localPlanes[id], received < previous.1 { return }
        guard now.timeIntervalSince(received) < 600 else { return }
        if let previous = localPlanes[id], received.timeIntervalSince(previous.1) >= 600 {
            closest.removeValue(forKey: id)
        }
        if !flight.supplemental && flight.km < (closest[id]?.km ?? .infinity) {
            closest[id] = (flight.km, received, flight.coordinate)
        }
        rememberPoint(flight,at:received)
        passages.record(flight, at:received)
        localPlanes[id] = (flight,received)
        // A missing part of the approach is not a straight taxiway. Keep
        // segments from different sources separate, including after takeoff.
        func appendPoint(_ points: inout [(Date,CLLocationCoordinate2D)]) {
            if let last = points.last, last.1.latitude == flight.coordinate.latitude,
               last.1.longitude == flight.coordinate.longitude { points.removeLast() }
            points.append((received,flight.coordinate))
        }
        if flight.supplemental {
            if let last = supplementalTracks[id]?.last, received.timeIntervalSince(last.0) > 45 {
                supplementalTracks[id] = []
            }
            appendPoint(&supplementalTracks[id,default:[]])
        } else {
            if let last = supplementalTracks[id]?.last,
               last.0 > (tracks[id]?.last?.0 ?? .distantPast) { tracks[id] = [] }
            appendPoint(&tracks[id,default:[]])
        }
    }

    func startReceiver() {
        let radio = SDRplay()
        receiver = radio
        radio.onPosition = { [weak self] flight, date in
            self?.recordLocal(flight, at: date, now: Date())
        }
        radio.start(reference: home)
        age.stringValue = radio.message
        status.stringValue = "Waiting for new ADS-B positions…"
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopSupplement()
        receiver?.stop()
    }

    func updateLocal(_ now: Date) {
        localPlanes = localPlanes.filter { now.timeIntervalSince($0.value.1) < ($0.value.0.supplemental ? Schiphol.lifetime : 600) }
        closest = closest.filter { localPlanes[$0.key] != nil }
        tracks = tracks.compactMapValues { points in
            let recent = points.filter { now.timeIntervalSince($0.0) < 600 }
            return recent.isEmpty ? nil : recent
        }
        supplementalTracks = supplementalTracks.compactMapValues { points in
            guard let last = points.last, now.timeIntervalSince(last.0) < Schiphol.lifetime else { return nil }
            return points.filter { now.timeIntervalSince($0.0) < 600 }
        }
        flights = localPlanes.values.map { $0.0 }.sorted { $0.km < $1.km }
        fetched = now; updateFlights()
        if flights.isEmpty && failure == nil { status.stringValue = "Waiting for new ADS-B positions…" }
    }
    @objc func requestRefresh() { fetch() }
    func tick() {
        if let radio = receiver {
            let now = Date()
            if radio.check(now) {
                startReceiver()
                return
            }
            pollGround(now)
            updateLocal(now)
            let recent = radio.lastReport.map { " · \(max(0,Int(now.timeIntervalSince($0)))) s ago" } ?? ""
            age.stringValue = "\(radio.message)\n\(radio.count) ADS-B messages\(recent)"
            if hybrid {
                let note = airborne.state == .on ? "Ground feed paused" : groundFeeds.status(now)
                age.stringValue += "\n" + note
            }
            if CommandLine.arguments.contains("--diagnostics") { writeDiagnostics() }
            return
        }
        if localURL != nil { pollLocal(); return }
        let now = Date()
        if let date = fetched {
            let seconds = max(0,Int(now.timeIntervalSince(date)))
            age.stringValue = "Received \(seconds/60)m \(seconds%60)s ago\nPosition age is shown for each aircraft."
            if seconds >= 900 && !planes.isEmpty { updateFlights() }
            else { updateOpacities(now) }
            if selection != nil { updateDetail() }
        }
        refresh.isEnabled = !fixtureMode && !inFlight && now >= nextFetch
        if !fixtureMode && now >= nextFetch && !inFlight { fetch() }
    }
    func loadCache() {
        guard let saved = try? Data(contentsOf:support.appendingPathComponent("cache.json")), let root = try? JSONSerialization.jsonObject(with:saved) as? [String:Any] else { return }
        if let next = root["next"] as? Double { nextFetch = Date(timeIntervalSince1970:next) }
        if let stamp = root["fetched"] as? Double, let base64 = root["data"] as? String, let data = Data(base64Encoded:base64), let decoded = try? parse(data) { flights = decoded; fetched = Date(timeIntervalSince1970:stamp); cachedData = data; updateFlights() }
    }
    var cachedData: Data?
    func saveCache() {
        do {
            try FileManager.default.createDirectory(at:support,withIntermediateDirectories:true)
            var object: [String:Any] = ["next":nextFetch.timeIntervalSince1970]
            if let date = fetched, let data = cachedData { object["fetched"] = date.timeIntervalSince1970; object["data"] = data.base64EncodedString() }
            try JSONSerialization.data(withJSONObject:object).write(to:support.appendingPathComponent("cache.json"),options:.atomic)
        } catch { NSLog("Could not save cache: %@",error.localizedDescription) }
    }
    func fetch() {
        guard receiver == nil, localURL == nil, !fixtureMode, !inFlight, Date() >= nextFetch else { return }
        inFlight = true; nextFetch = Date().addingTimeInterval(180); saveCache(); refresh.isEnabled = false
        status.stringValue = "Loading flights…"
        var request = URLRequest(url:endpoint); request.timeoutInterval = 25; request.cachePolicy = .reloadIgnoringLocalCacheData; request.setValue("PlanesNearHome/1.38.1 (180s interval)",forHTTPHeaderField:"User-Agent")
        URLSession.shared.dataTask(with:request) { [weak self] data,response,error in
            DispatchQueue.main.async {
                guard let self = self else { return }; self.inFlight = false
                guard self.receiver == nil, self.localURL == nil else { return }
                if let error = error { self.failure = "Connection failed: \(error.localizedDescription)" }
                else if let response = response as? HTTPURLResponse, response.statusCode == 200, let data = data {
                    do {
                        self.flights = try parse(data)
                        self.passages.learn(self.flights)
                        let now = Date()
                        for f in self.flights { self.rememberPoint(f,at:now.addingTimeInterval(-f.seen)) }
                        self.fetched = Date(); self.cachedData = data; self.failure = nil; self.updateFlights() } catch { self.failure = error.localizedDescription }
                } else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    self.failure = code == 429 ? "Rate limit reached. Retrying in an hour." : "Data temporarily unavailable (HTTP \(code))."
                    if code == 429 {
                        let retry = (response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Retry-After").flatMap(Double.init) ?? 3600
                        self.nextFetch = Date().addingTimeInterval(max(180,retry))
                        self.failure = "Rate limit reached. Retrying in \(Int(max(180,retry)/60)) minutes."
                    }
                }
                self.saveCache(); self.updateStatus(); self.tick()
                if CommandLine.arguments.contains("--diagnostics") { self.writeDiagnostics() }
            }
        }.resume()
    }
    func updateStatus() {
        let ground = listed.filter(\.ground).count
        let summary = ground > 0 ? "\(ground) on ground (orange)" : "nearest first"
        status.stringValue = failure ?? "\(listed.count) aircraft · \(summary)"
    }
    func updateOpacities(_ now: Date) {
        for (id,plane) in planes {
            let localTime = localPlanes[id]?.1
            guard let stamp = localTime ?? fetched else { continue }
            let age = now.timeIntervalSince(stamp) + plane.flight.seen
            let opacity = plane.flight.supplemental
                ? CGFloat(min(1,max(0.1,(Schiphol.lifetime - age) / (Schiphol.lifetime - 20))))
                : Plane.opacity(age:age, local:localTime != nil)
            if opacity != plane.opacity {
                plane.opacity = opacity
                map.view(for:plane)?.needsDisplay = true
            }
        }
    }
    private func syncLines(_ existing: [String:MKPolyline], _ tracks: [String:[(Date,CLLocationCoordinate2D)]],
                           visible keys: Set<String>, supplemental: Bool) {
        var lines = existing
        for id in Set(lines.keys).union(keys) {
            let coords = keys.contains(id) ? tracks[id]?.map { $0.1 } ?? [] : []
            if let old = lines[id] {
                if old.pointCount == coords.count && coords.enumerated().allSatisfy({ let a = old.points()[$0.offset], b = MKMapPoint($0.element); return a.x == b.x && a.y == b.y }) { continue }
                map.removeOverlay(old)
                lines.removeValue(forKey: id)
            }
            if coords.count >= 2 {
                let line = MKPolyline(coordinates: coords, count: coords.count)
                if supplemental { line.title = "Internet ground" }
                lines[id] = line
                map.addOverlay(line)
            }
        }
        if supplemental { supplementalLines = lines } else { trackLines = lines }
    }
    func updateFlights() {
        let cutoff = Date().addingTimeInterval(-3600)
        recentPoints = recentPoints.compactMapValues { samples in
            guard let last = samples.last, last.time >= cutoff else { return nil }
            if samples[0].time >= cutoff { return samples }
            return Array(samples.drop(while: { $0.time < cutoff }))
        }
        defer { refreshReplay() }
        let fresh = fetched.map { Date().timeIntervalSince($0) < 900 } ?? false
        listed = fresh ? flights.filter { (nearby.state != .on || $0.km <= 15) && (airborne.state != .on || !$0.ground) } : []
        let keys = Set(listed.map(\.hex))
        syncLines(trackLines, tracks, visible:keys, supplemental:false)
        syncLines(supplementalLines, supplementalTracks, visible:airborne.state == .on ? [] : keys, supplemental:true)
        for id in Array(planes.keys) where !keys.contains(id) { if let p = planes.removeValue(forKey:id) { map.removeAnnotation(p) } }
        for flight in listed {
            if let plane = planes[flight.hex] { plane.update(flight); map.view(for:plane)?.needsDisplay = true }
            else { let plane = Plane(flight); planes[flight.hex] = plane; map.addAnnotation(plane) }
        }
        updateOpacities(Date())
        table.reloadData()
        if let id = selection, let index = listed.firstIndex(where:{$0.hex == id}) { table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false) }
        else if selection != nil { selection = nil; detail.stringValue = fresh ? "Aircraft no longer visible. Select another one." : "Data is over 15 minutes old. Waiting for new positions."; removeRay() }
        radioPanel?.setPlane(listed.first(where: { $0.hex == selection })?.call)
        updateDetail(); updateStatus(); if let selected = selection { updateRay(selected) }
    }
    func removeRay() { if let ray = ray { map.removeOverlay(ray) }; ray = nil }
    func canClear(at point: NSPoint, selected: String) -> Bool {
        guard map.bounds.contains(map.convert(point, from: nil)) else { return false }
        var target = contentHit(at: point)
        while let view = target, view !== map {
            if let aircraft = view as? PlaneView {
                return (aircraft.annotation as? Plane)?.flight.hex == selected
            }
            if view is MKAnnotationView || view is NSControl { return false }
            target = view.superview
        }
        return target === map
    }
    private func contentHit(at point: NSPoint) -> NSView? {
        guard let root = window.contentView else { return nil }
        return root.hitTest(root.superview?.convert(point, from: nil) ?? point)
    }
    func isSelectedRow(at point: NSPoint, id: String) -> Bool {
        guard let hit = contentHit(at: point), hit === table || hit.isDescendant(of: table) else { return false }
        let row = table.row(at: table.convert(point, from: nil))
        return listed.indices.contains(row) && table.selectedRow == row && listed[row].hex == id
    }
    // MapKit may deliver didSelect after mouseUp. Ignore that aircraft until
    // the next map gesture, even if a position update arrives in between.
    var clearedPlaneID: String?
    func clearSelection() {
        replay.reset()
        guard let id = selection else { return }
        clearedPlaneID = id
        selection = nil
        if let plane = planes[id] {
            (map.view(for: plane) as? PlaneView)?.chosen = false
        }
        for item in map.selectedAnnotations where item is Plane {
            map.deselectAnnotation(item, animated: false)
        }
        table.deselectAll(nil)
        removeRay()
        radioPanel?.setPlane(nil)
        detail.stringValue = "Select an aircraft on the map or in the list."
        updateDetail()
    }
    func choose(_ id: String) {
        if id != selection { replay.reset() }
        defer { refreshReplay() }
        selection = id
        radioPanel?.setPlane(listed.first(where: { $0.hex == id })?.call)
        for (key,plane) in planes { (map.view(for:plane) as? PlaneView)?.chosen = key == id }
        if let index = listed.firstIndex(where:{$0.hex == id}), table.selectedRow != index { table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false); table.scrollRowToVisible(index) }
        updateDetail(); updateRay(id)
    }
    func updateRay(_ id: String) {
        removeRay()
        if let flight = listed.first(where:{$0.hex == id}) { var coords = [home,flight.coordinate]; let line = MKPolyline(coordinates:&coords,count:2); ray = line; map.addOverlay(line) }
    }
    func updatePassageMarker() {
        guard let id = selection, let nearest = closest[id] else {
            if let marker = passageMarker { map.removeAnnotation(marker); passageMarker = nil }
            return
        }
        let label = "\(Int((nearest.km * 1000).rounded())) m · \(passageTime.string(from: nearest.time))"
        if let marker = passageMarker, marker.title == label,
           marker.coordinate.latitude == nearest.coordinate.latitude,
           marker.coordinate.longitude == nearest.coordinate.longitude { return }
        if let marker = passageMarker { map.removeAnnotation(marker) }
        let marker = MKPointAnnotation()
        marker.coordinate = nearest.coordinate
        marker.title = label
        passageMarker = marker
        map.addAnnotation(marker)
    }
    func updateDetail() {
        if replay.active { detail.stringValue = "Replay · " + replay.label.stringValue + "\nThe list below stays live."; infoButton.isEnabled = false; return }
        infoButton.isEnabled = selection != nil
        updatePassageMarker()
        guard let id = selection, let f = listed.first(where:{$0.hex == id}) else { return }
        let height = f.ground ? f.groundLabel + (f.supplemental ? " · " + (f.groundSource?.rawValue ?? "Internet") : "") : f.altitude.map { String(format:"Altitude: %.0f m above sea level",$0*0.3048) } ?? "Altitude unknown"
        let speed = f.speed.map { String(format:"Speed: %.0f km/h",$0*1.852) } ?? "Speed unknown"
        let course = f.track.map { String(format:"Track: %.0f°",$0) } ?? "Track unknown"
        let seconds = Int(f.seen + max(0,Date().timeIntervalSince(localPlanes[f.hex]?.1 ?? fetched ?? Date())))
        detail.stringValue = "\(f.call) · \(f.displayType)\n\(f.displayRegistration)\(f.isHelicopter && f.displayType != "Helicopter" ? " · Helicopter" : "")\n\n\(String(format:"%.1f",f.km)) km · \(compass(bearing(f.coordinate))) of home\n\(height)\n\(speed) · \(course)\nPosition: \(seconds/60)m \(seconds%60)s old"
        if let nearest = closest[id] {
            let meters = Int((nearest.km * 1000).rounded())
            detail.stringValue += "\nClosest observed: \(meters) m at \(passageTime.string(from: nearest.time))"
        }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { listed.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let f = listed[row], label = NSTextField(labelWithString:"\(f.call)   ·   \(String(format:"%.1f",f.km)) km\n\(f.displayType)  ·  \(f.ground ? f.groundLabel.lowercased() : f.altitude.map { String(format:"%.0f m",$0*0.3048) } ?? "altitude unknown")  ·  \(compass(bearing(f.coordinate)))")
        if let received = localPlanes[f.hex]?.1 {
            let seconds = max(0, Int(Date().timeIntervalSince(received)))
            label.stringValue += " · \(seconds / 60)m \(seconds % 60)s ago"
        }
        label.font = .systemFont(ofSize:12); label.maximumNumberOfLines = 2; return label
    }
    @objc func frameClickedFlight() {
        guard listed.indices.contains(table.clickedRow) else { return }
        let flight = listed[table.clickedRow]
        if flight.supplemental {
            map.setRegion(MKCoordinateRegion(center:flight.coordinate,latitudinalMeters:1400,longitudinalMeters:1400),animated:true)
            return
        }
        let origin = MKMapPoint(home)
        let minimumSpan = 1000 * MKMapPointsPerMeterAtLatitude(home.latitude)
        var bounds = MKMapRect(x: origin.x - minimumSpan / 2, y: origin.y - minimumSpan / 2,
                               width: minimumSpan, height: minimumSpan)
        let positions = tracks[flight.hex]?.map { $0.1 } ?? []
        for coordinate in positions + [flight.coordinate] + [closest[flight.hex]?.coordinate].compactMap({ $0 }) {
            bounds = bounds.union(MKMapRect(origin: MKMapPoint(coordinate), size: MKMapSize(width: 1, height: 1)))
        }
        let margin = NSEdgeInsets(top: 60, left: 88, bottom: 60, right: 88)
        map.setVisibleMapRect(bounds, edgePadding: margin, animated: true)
    }
    func tableViewSelectionDidChange(_ notification: Notification) { if table.selectedRow >= 0 && table.selectedRow < listed.count { choose(listed[table.selectedRow].hex) } }
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if let marker = passageMarker, annotation === marker {
            let view = MKAnnotationView(annotation: marker, reuseIdentifier: nil)
            let label = NSTextField(labelWithString: marker.title ?? "")
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            label.textColor = .white
            label.alignment = .center
            label.sizeToFit()
            let width = label.frame.width + 12
            view.frame.size = NSSize(width: width, height: 56)
            label.frame = NSRect(x: 0, y: 36, width: width, height: 20)
            label.wantsLayer = true
            label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
            label.layer?.cornerRadius = 5
            view.addSubview(label)
            let dot = NSView(frame: NSRect(x: width / 2 - 6, y: 22, width: 12, height: 12))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 6
            dot.layer?.backgroundColor = NSColor.systemPink.cgColor
            dot.layer?.borderColor = NSColor.white.cgColor
            dot.layer?.borderWidth = 2
            view.addSubview(dot)
            view.isEnabled = false
            view.displayPriority = .required
            view.zPriority = .max
            view.setAccessibilityLabel("Closest observed: " + (marker.title ?? ""))
            return view
        }
        if let plane = annotation as? Plane { let view = PlaneView(annotation:plane,reuseIdentifier:nil); view.chosen = selection == plane.flight.hex; return view }
        let marker = MKMarkerAnnotationView(annotation:annotation,reuseIdentifier:nil); marker.markerTintColor = .systemOrange; marker.glyphImage = NSImage(systemSymbolName:"house.fill",accessibilityDescription:"Home"); marker.displayPriority = .required; marker.canShowCallout = true; return marker
    }
    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        guard let plane = view.annotation as? Plane else { return }
        if plane.flight.hex == clearedPlaneID {
            mapView.deselectAnnotation(plane, animated: false)
            return
        }
        choose(plane.flight.hex)
    }
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        let renderer = MKPolylineRenderer(overlay:overlay)
        if overlay === ray {
            renderer.strokeColor = NSColor.systemYellow.withAlphaComponent(0.65)
            renderer.lineWidth = 2
            renderer.lineDashPattern = [5,5]
        } else {
            renderer.strokeColor = (overlay as? MKPolyline)?.title == "Internet ground" ? .systemOrange : .systemTeal
            renderer.lineWidth = 3
        }
        return renderer
    }
    func writeDiagnostics() {
        let report: [String:Any] = ["messages":receiver?.count ?? 0,"reception":age.stringValue,"count":flights.count,"listed":listed.count,"selected":selection ?? "", "status":status.stringValue,"fetched":fetched?.timeIntervalSince1970 ?? 0,"detail":detail.stringValue]
        if let data = try? JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]) { try? data.write(to:FileManager.default.temporaryDirectory.appendingPathComponent("planes-near-home-diagnostics.json"), options: .atomic) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
import CoreFoundation
if CommandLine.arguments.contains("--self-test") {
    let sample = Data(#"{"ac":[{"hex":"486a30","flight":"LIFELN1","lat":52,"lon":4,"seen_pos":1},{"hex":"def123","lat":52.5,"lon":4.5,"seen_pos":2}]}"#.utf8)
    let input = CommandLine.arguments.drop(while: { $0 != "--self-test" }).dropFirst().first
    let flights: [Flight]
    do {
        let data = try input.map { try Data(contentsOf: URL(fileURLWithPath:$0)) } ?? sample
        flights = try parse(data)
    } catch {
        fputs("Cannot read self-test input: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
    precondition(!flights.isEmpty && flights.allSatisfy { $0.seen <= 120 })
    precondition(zip(flights,flights.dropFirst()).allSatisfy { $0.km <= $1.km })
    precondition(distance(home) < 0.001)
    precondition(compass(0) == "north" && compass(359) == "north" && compass(225) == "southwest")
    let testRows = Data(#"{"ac":[{"hex":"486a30","flight":"LIFELN1","lat":52,"lon":4,"seen_pos":1},{"hex":"abc123","category":"A7","lat":52,"lon":4,"seen_pos":1},{"hex":"123abc","t":"EC35","lat":52,"lon":4,"seen_pos":1},{"hex":"def123","t":"B738","category":"A3","lat":52,"lon":4,"seen_pos":1}]}"#.utf8)
    let testFlights = try parse(testRows)
    precondition(testFlights.filter(\.isHelicopter).count == 3)
    precondition(testFlights.first { $0.hex == "486a30" }?.displayRegistration == "PH-HLP")
    precondition(Rotorcraft.lifeliner("lifeln1 ") == "Lifeliner 1" && Rotorcraft.lifeliner("LIFELN10") == nil)
    let saved = Passage(hex:"486A30", call:"LIFELN1", meters:4186, time:Date())
    for term in ["PH-HLP","phhlp","PH HLP","486a30","lifeln1","Lifeliner 1","heli",""] {
        precondition(saved.helicopter && saved.matches(Passage.normalize(term)))
    }
    let other = Passage(hex:"ABC123", call:"LIFELN1", meters:100, time:Date())
    precondition(!other.matches(Passage.normalize("PH-HLP")) && !saved.matches("KLM"))
    print("PASS: passage search and helicopter registration")
    // Decode an identification message followed by two airborne position frames.
    for category: UInt8 in [0x27, 0x23, 0x1f] {
        let decoder = ADSBDecoder()
        let now = Date()
        var bytes = [UInt8](repeating:0,count:14)
        bytes[4] = category
        _ = decoder.decode(bytes,at:now)
        bytes[4] = 11 << 3
        _ = decoder.decode(bytes,at:now)
        bytes[6] = 4
        let decoded = decoder.decode(bytes,at:now)
        precondition(decoded?.isHelicopter == (category == 0x27))
    }
    print("PASS: helicopter classification, Lifeliner and ADS-B A7 decoding")
    let malformed = Data("{\"ac\":[{\"hex\":\"bad\",\"lat\":100,\"lon\":4,\"seen_pos\":0},{\"hex\":\"stale\",\"lat\":52,\"lon\":4,\"seen_pos\":999}]}".utf8)
    let invalid = try parse(malformed)
    precondition(invalid.isEmpty)
    print("PASS: \(flights.count) aircraft, sorting, distance, bearings and invalid/stale positions")
} else {
    let app = NSApplication.shared; let delegate = App(); app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
}
