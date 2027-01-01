import AppKit
import MapKit

struct ReplayPoint {
    let time: Date
    let coordinate: CLLocationCoordinate2D
    let ground: Bool
    var supplement = false
    // Same units as Flight and the archive: feet, knots, degrees.
    var altitude: Double? = nil
    var speed: Double? = nil
    var track: Double? = nil

    var readout: String {
        func display(_ value: Double?, scale: Double, unit: String) -> String {
            guard let value, value.isFinite else { return "—" }
            return String(format:"%.0f", value * scale) + unit
        }
        let height = ground ? "Ground" : "Altitude " + display(altitude, scale:0.3048, unit:" m")
        let velocity = display(speed, scale:1.852, unit:" km/h")
        let direction: String
        if let track, track.isFinite {
            let degrees = Int(track.truncatingRemainder(dividingBy:360).rounded())
            direction = String(format:"%03d°", (degrees + 360) % 360)
        } else { direction = "—" }
        return "\(height)     ·     Speed \(velocity)     ·     Track \(direction)"
    }

    func connects(to previous: ReplayPoint) -> Bool {
        supplement == previous.supplement && time.timeIntervalSince(previous.time) <= 45
    }

    static func example(_ url: URL) throws -> [ReplayPoint] {
        try String(contentsOf:url, encoding:.utf8).split(separator:"\n").map { line in
            let a = line.split(separator:",")
            guard a.count == 4, let t = Double(a[0]), let lat = Double(a[1]), let lon = Double(a[2])
            else { throw CocoaError(.fileReadCorruptFile) }
            return ReplayPoint(time:Date(timeIntervalSince1970:t), coordinate:.init(latitude:lat,longitude:lon),
                               ground:a[3]=="G", supplement:a[3]=="G")
        }
    }

    static func lines(_ points: [ReplayPoint]) -> [MKPolyline] {
        var result = [MKPolyline]()
        var start = 0
        for end in points.indices where end == points.count-1 || !points[end+1].connects(to:points[end]) {
            if end > start {
                let coords = points[start...end].map(\.coordinate)
                let line = MKPolyline(coordinates:coords,count:coords.count)
                if points[start].supplement { line.title = "Internet ground" }
                result.append(line)
            }
            start = end+1
        }
        return result
    }
}

// A snapshot and its own map keep incoming updates out of the replay.
final class Replay: NSObject, MKMapViewDelegate {
    let bar = NSStackView()
    let slider = NSSlider()
    let play = NSButton(title:"Play",target:nil,action:nil)
    let live = NSButton(title:"Live",target:nil,action:nil)
    let label = NSTextField(labelWithString:"")
    let measurements = NSTextField(labelWithString:"")
    private let host = NSView()
    private var aboveBar: NSLayoutConstraint?
    private var screen: MKMapView?
    private var marker: Plane?
    private var timer: Timer?
    private var call = ""
    private var rotor = false
    private var archive = false
    private let clock = DateFormatter()
    var onFrame: (() -> Void)?
    var returnLive: (() -> Void)?
    private(set) var points = [ReplayPoint]()
    var active: Bool { screen != nil }
    var position: CLLocationCoordinate2D? { marker?.coordinate }
    var index: Int { Int(slider.doubleValue.rounded()) }
    var playing: Bool { timer != nil }

    func attach(_ map: MKMapView, archive: Bool = false) -> NSView {
        self.archive = archive
        clock.dateFormat = "HH:mm:ss"
        bar.orientation = .vertical
        bar.alignment = .centerX
        bar.spacing = 4
        measurements.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
        measurements.textColor = .systemTeal
        measurements.toolTip = "Recorded altitude, ground speed and track. A dash means no value was recorded."
        measurements.setAccessibilityLabel("Recorded flight data")
        bar.edgeInsets = NSEdgeInsets(top:8,left:10,bottom:8,right:10)
        label.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        slider.minValue = 0
        slider.isContinuous = true
        slider.setAccessibilityLabel("Recorded position")
        slider.target = self; slider.action = #selector(scrub)
        play.target = self; play.action = #selector(toggle)
        live.target = self; live.action = #selector(back)
        live.toolTip = "Return to the live map"
        let controls = NSStackView(views:[play,slider,label,live])
        controls.spacing = 8
        bar.addArrangedSubview(controls)
        bar.addArrangedSubview(measurements)
        controls.widthAnchor.constraint(equalTo:bar.widthAnchor,constant:-20).isActive = true
        bar.isHidden = true
        host.addSubview(map); host.addSubview(bar)
        map.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        // The live map owns its zoom buttons. Reserve the full bar height
        // whenever controls are visible, and reclaim it after deselection.
        aboveBar = map.bottomAnchor.constraint(equalTo:bar.topAnchor)
        let fullHeight = map.bottomAnchor.constraint(equalTo:host.bottomAnchor)
        fullHeight.priority = NSLayoutConstraint.Priority(1)
        NSLayoutConstraint.activate([
            map.leadingAnchor.constraint(equalTo:host.leadingAnchor), map.trailingAnchor.constraint(equalTo:host.trailingAnchor),
            map.topAnchor.constraint(equalTo:host.topAnchor), fullHeight,
            bar.leadingAnchor.constraint(equalTo:host.leadingAnchor),bar.trailingAnchor.constraint(equalTo:host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo:host.bottomAnchor),bar.heightAnchor.constraint(greaterThanOrEqualToConstant:40),
            slider.widthAnchor.constraint(greaterThanOrEqualToConstant:110),
            play.widthAnchor.constraint(equalToConstant:76),label.widthAnchor.constraint(equalToConstant:230)])
        bar.wantsLayer = true
        bar.appearance = NSAppearance(named:.darkAqua)
        bar.layer?.backgroundColor = NSColor(calibratedWhite:0.11,alpha:0.96).cgColor
        return host
    }

    func load(_ samples: [ReplayPoint], call: String, rotor: Bool) {
        guard !active else { return }
        self.call = call; self.rotor = rotor
        points = samples
        slider.maxValue = Double(max(1,points.count-1))
        slider.doubleValue = Double(max(0,points.count-1))
        play.isEnabled = points.count > 1
        slider.isEnabled = play.isEnabled
        aboveBar?.isActive = true
        bar.isHidden = false
        measurements.stringValue = points.last?.readout ?? ""
        measurements.isHidden = points.isEmpty
        let count = points.count < 2 ? (archive ? "No track" : "Waiting for track") : "\(points.count) positions"
        label.stringValue = "\(call) · \(archive ? "Saved" : "Live") · \(count)"
    }

    func reset() {
        pause()
        screen?.delegate = nil
        screen?.removeFromSuperview()
        aboveBar?.isActive = false
        screen = nil; marker = nil; points = []; bar.isHidden = true
    }
    @objc func back() { reset(); returnLive?() }
    func pause() { timer?.invalidate(); timer = nil; play.title = "Play" }
    @objc func scrub() { pause(); show(index) }
    @objc func toggle() {
        if playing { pause(); return }
        guard points.count > 1 else { return }
        show(index == points.count-1 ? 0 : index)
        play.title = "Pause"
        scheduleNext()
    }
    private func scheduleNext() {
        guard index+1 < points.count else { pause(); return }
        let seconds = points[index+1].time.timeIntervalSince(points[index].time)
        let next = Timer(timeInterval:1,repeats:false) { [weak self] _ in self?.advance() }
        next.fireDate = Date().addingTimeInterval(min(1.2,max(0.05,seconds/15)))
        timer = next
        RunLoop.main.add(next,forMode:.common)
    }
    private func advance() {
        guard index+1 < points.count else { pause(); return }
        show(index+1); scheduleNext()
    }

    private func show(_ i: Int) {
        guard points.indices.contains(i) else { return }
        slider.doubleValue = Double(i)
        let point = points[i]
        measurements.stringValue = point.readout
        defer { onFrame?() }
        let previous = i > 0 ? points[i-1] : point
        let gap = i > 0 && !point.connects(to:previous)
        label.stringValue = "\(call) · \(clock.string(from:point.time)) · \(gap ? "Gap" : "\(i+1)/\(points.count)")"
        let j = i+1 < points.count && points[i+1].connects(to:point) ? i+1 : i
        let a = MKMapPoint(j == i && !gap ? previous.coordinate : point.coordinate)
        let b = MKMapPoint(points[j].coordinate)
        let angle = a.distance(to:b) > 0.1 ? atan2(b.x-a.x,a.y-b.y)*180 / .pi : marker?.flight.track
        let flight = Flight(hex:"",call:call,registration:"",type:"",coordinate:point.coordinate,
                            altitude:point.altitude,speed:point.speed,track:point.track ?? angle,climb:nil,ground:point.ground,seen:0,rotorCategory:rotor)
        if let screen, let marker {
            marker.update(flight)
            screen.view(for:marker)?.needsDisplay = true
            let p = screen.convert(point.coordinate,toPointTo:screen)
            if !screen.bounds.insetBy(dx:27,dy:27).contains(p) { screen.setCenter(point.coordinate,animated:false) }
            return
        }
        let view = MKMapView()
        screen = view
        view.appearance = NSAppearance(named:.darkAqua)
        view.delegate = self; view.showsZoomControls = true
        view.isRotateEnabled = false; view.isPitchEnabled = false
        host.addSubview(view,positioned:.below,relativeTo:bar)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo:host.topAnchor),
            view.bottomAnchor.constraint(equalTo:bar.topAnchor),view.leadingAnchor.constraint(equalTo:host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo:host.trailingAnchor)])
        host.layoutSubtreeIfNeeded()
        let pin = Plane(flight); marker = pin
        view.addAnnotation(pin)
        view.addOverlays(ReplayPoint.lines(points))
        let bounds = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin:MKMapPoint($1.coordinate),size:.init(width:1,height:1))) }
        view.setVisibleMapRect(bounds.insetBy(dx:-1000,dy:-1000),edgePadding:.init(top:40,left:40,bottom:40,right:40),animated:false)
    }
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        PlaneView(annotation:annotation,reuseIdentifier:nil)
    }
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        let r = MKPolylineRenderer(overlay:overlay)
        r.strokeColor = (overlay as? MKPolyline)?.title == "Internet ground" ? .systemOrange : .systemTeal
        r.lineWidth = 3
        return r
    }
}
