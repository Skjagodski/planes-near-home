import Foundation
import CoreLocation

// Keep the supplemental feed independent of the home coordinates, internet
// mode's cache and the receiver's archive. Dates refer to positions, not HTTP.
enum Schiphol {
    static let interval: TimeInterval = 15
    static let lifetime: TimeInterval = 75
    static let centre = CLLocation(latitude: 52.31, longitude: 4.77)

    static func positions(_ data: Data, now: Date, source: GroundSource = .fi) throws -> [(Flight,Date)] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let stamp = number(root["now"]) else { throw URLError(.cannotParseResponse) }
        let epoch = stamp > 1e12 ? stamp / 1000 : stamp
        let date = Date(timeIntervalSince1970: epoch)
        guard (-5...45).contains(now.timeIntervalSince(date)) else { throw URLError(.badServerResponse) }
        return try parse(data).compactMap { row -> (Flight,Date)? in
            guard row.ground, row.hex.utf8.count == 6, row.hex.allSatisfy(\.isHexDigit),
                  row.seen <= 45,
                  centre.distance(from: CLLocation(latitude:row.coordinate.latitude,
                                                     longitude:row.coordinate.longitude)) <= 5 * 1852 else { return nil }
            let observed = min(now, date.addingTimeInterval(-row.seen))
            guard now.timeIntervalSince(observed) <= 45 else { return nil }
            let flight = Flight(hex:row.hex.uppercased(), call:row.call, registration:row.registration,
                                type:row.type, coordinate:row.coordinate, altitude:nil, speed:row.speed,
                                track:row.track, climb:nil, ground:true, seen:0,
                                rotorCategory:row.rotorCategory, supplemental:true, groundSource:source)
            return (flight,observed)
        }
    }

    static func accepts(_ flight: Flight, at stamp: Date, over prior: (Flight,Date)?, now: Date) -> Bool {
        guard flight.ground, flight.supplemental else { return false }
        guard let (old, time) = prior else { return true }
        let gap = stamp.timeIntervalSince(time)
        guard gap > 0 else { return false }
        // Give the radio a full poll interval, including during takeoff.
        if !old.supplemental && now.timeIntervalSince(time) < interval { return false }
        let a = CLLocation(latitude:old.coordinate.latitude, longitude:old.coordinate.longitude)
        let b = CLLocation(latitude:flight.coordinate.latitude, longitude:flight.coordinate.longitude)
        return a.distance(from:b) <= 250 + gap * (old.ground ? 110 : 160)
    }
}

enum GroundSource: String, CaseIterable {
    // Declaration order is the polling and recovery priority.
    case fi = "adsb.fi", lol = "adsb.lol"
    var endpoint: URL {
        let base = self == .lol ? "https://api.adsb.lol" : "https://opendata.adsb.fi/api"
        return URL(string:base + "/v2/lat/52.31/lon/4.77/dist/5")!
    }
}

struct GroundFeeds {
    private var blocked: [GroundSource:(until:Date, limited:Bool)] = [:]
    private var nextPoll = Date.distantPast
    private var active: GroundSource?

    func due(_ now: Date) -> GroundSource? {
        guard now >= nextPoll else { return nil }
        return GroundSource.allCases.first { (blocked[$0]?.until ?? .distantPast) <= now }
    }

    mutating func received(_ source: GroundSource, at now: Date) {
        blocked[source] = nil
        active = source
        nextPoll = now.addingTimeInterval(Schiphol.interval)
    }

    mutating func failed(_ source: GroundSource, code: Int?, retryAfter: String?, at now: Date) {
        let limited = code == 429
        var delay: Double = limited ? 3600 : 60
        if let value = retryAfter?.trimmingCharacters(in:.whitespacesAndNewlines) {
            if let seconds = Double(value), seconds.isFinite, seconds >= 0 {
                delay = seconds
            } else {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier:"en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT:0)
                formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
                if let date = formatter.date(from:value) { delay = date.timeIntervalSince(now) }
            }
        }
        blocked[source] = (now.addingTimeInterval(max(60,delay)),limited)
        if active == source { active = nil }
        nextPoll = now
    }

    func status(_ now: Date) -> String {
        var lines = [String]()
        if let active { lines.append("Schiphol ground · " + active.rawValue) }
        for source in GroundSource.allCases {
            guard let wait = blocked[source], wait.until > now else { continue }
            let remaining = Int(min(999999999,ceil(wait.until.timeIntervalSince(now))))
            let clock = String(format:"%02d:%02d:%02d",remaining/3600,remaining/60%60,remaining%60)
            lines.append(source.rawValue + (wait.limited ? " limited" : " offline") + " · retry " + clock)
        }
        if active == nil && lines.count < 2 { lines.insert("Checking Schiphol ground…",at:0) }
        return lines.joined(separator:"\n")
    }
}

extension App {
    func stopSupplement() {
        groundRequest?.cancel()
        groundRequest = nil
    }

    func pollGround(_ now: Date) {
        guard hybrid, receiver != nil, airborne.state != .on, groundRequest == nil,
              let source = groundFeeds.due(now) else { return }
        var request = URLRequest(url:source.endpoint, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:12)
        request.setValue(FlightLookup.agent, forHTTPHeaderField:"User-Agent")
        let token = UUID()
        groundToken = token
        let task = URLSession.shared.dataTask(with:request) { [weak self] data,response,_ in
            let http = response as? HTTPURLResponse
            DispatchQueue.main.async {
                guard let self, self.groundToken == token, self.groundRequest != nil else { return }
                self.groundRequest = nil
                guard self.hybrid, self.receiver != nil, self.airborne.state != .on else { return }
                let date = Date()
                guard http?.statusCode == 200, let data,
                      let reports = try? Schiphol.positions(data, now:date, source:source) else {
                    self.groundFeeds.failed(source, code:http?.statusCode,
                        retryAfter:http?.value(forHTTPHeaderField:"Retry-After"), at:date)
                    self.pollGround(date)
                    return
                }
                self.groundFeeds.received(source, at:date)
                self.mergeGround(reports, now:date)
                self.updateLocal(date)
            }
        }
        groundRequest = task
        task.resume()
    }

    func mergeGround(_ reports: [(Flight,Date)], now: Date) {
        for (flight,stamp) in reports where Schiphol.accepts(flight, at:stamp, over:localPlanes[flight.hex], now:now) {
            recordLocal(flight, at:stamp, now:now)
        }
    }
}
