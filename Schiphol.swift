import Foundation
import CoreLocation

// Keep the supplemental feed independent of the home coordinates, internet
// mode's cache and the receiver's archive. Dates refer to positions, not HTTP.
enum Schiphol {
    static let endpoint = URL(string: "https://api.adsb.lol/v2/lat/52.31/lon/4.77/dist/5")!
    static let interval: TimeInterval = 15
    static let lifetime: TimeInterval = 75
    static let centre = CLLocation(latitude: 52.31, longitude: 4.77)

    static func positions(_ data: Data, now: Date) throws -> [(Flight,Date)] {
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
                                rotorCategory:row.rotorCategory, supplemental:true)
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

extension App {
    func stopSupplement() {
        groundRequest?.cancel()
        groundRequest = nil
        groundNote = ""
    }

    func pollGround(_ now: Date) {
        guard hybrid, receiver != nil, airborne.state != .on, groundRequest == nil,
              now >= nextGround else { return }
        nextGround = now.addingTimeInterval(Schiphol.interval)
        var request = URLRequest(url:Schiphol.endpoint, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:12)
        request.setValue("PlanesNearHome/1.33 (Schiphol ground)", forHTTPHeaderField:"User-Agent")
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
                      let reports = try? Schiphol.positions(data, now:date) else {
                    let limited = http?.statusCode == 429
                    let retry = http?.value(forHTTPHeaderField:"Retry-After").flatMap(Double.init) ?? (limited ? 3600 : 60)
                    self.nextGround = date.addingTimeInterval(max(60,retry))
                    self.groundNote = limited ? "Ground feed rate limited" : "Ground feed unavailable"
                    return
                }
                self.groundNote = "Schiphol ground · adsb.lol"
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
