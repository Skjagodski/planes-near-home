import Foundation
import CoreLocation

struct RouteCheck {
    typealias Point = (Date, CLLocationCoordinate2D)
    let position: CLLocationCoordinate2D
    let course: Double
    let observed: Date

    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let rad = Double.pi / 180
        let x = a.latitude * rad, y = b.latitude * rad, d = (b.longitude-a.longitude) * rad
        let angle = atan2(sin(d)*cos(y), cos(x)*sin(y)-sin(x)*cos(y)*cos(d))
        return (angle/rad + 360).truncatingRemainder(dividingBy:360)
    }

    // Use up to one minute of recent movement when no ADS-B track is available.
    static func from(_ points: [Point]) -> RouteCheck? {
        guard let (time,end) = points.last else { return nil }
        let here = CLLocation(latitude:end.latitude,longitude:end.longitude)
        for (start,coord) in points {
            let elapsed = time.timeIntervalSince(start)
            guard elapsed >= 2, elapsed <= 60 else { continue }
            let distance = here.distance(from:CLLocation(latitude:coord.latitude,longitude:coord.longitude))
            if distance >= 300 && distance/elapsed < 400 {
                return RouteCheck(position:end,course:bearing(coord,end),observed:time)
            }
        }
        return nil
    }

    struct Warning {
        let track: Double, bearing: Double, airport: String
        var note = ""
        var trackText: String { String(format:"%03d°",Int(track.rounded())%360) }
        var bearingText: String { String(format:"%03d°",Int(bearing.rounded())%360) }
        var deltaText: String {
            let d = abs(track-bearing)
            return String(format:"%.0f°",min(d,360-d))
        }
        var summary: String { "Track " + trackText + " · to " + airport + " " + bearingText + " · difference " + deltaText }
        func adding(_ text:String) -> Warning {
            var result = self
            result.note = text
            return result
        }
    }

    func warning(destination: [String:Any]) -> Warning? {
        guard let lat = destination["latitude"] as? Double, let lon = destination["longitude"] as? Double,
              (-90...90).contains(lat), (-180...180).contains(lon), (0...360).contains(course),
              CLLocation(latitude:lat,longitude:lon).distance(from:CLLocation(latitude:position.latitude,longitude:position.longitude)) >= 50000 else { return nil }
        let direct = Self.bearing(position,.init(latitude:lat,longitude:lon))
        let diff = abs(direct-course)
        guard min(diff,360-diff) >= 75 else { return nil }
        let code = ["iata_code","icao_code"].compactMap { destination[$0] as? String }
            .first { (3...4).contains($0.count) && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
        return Warning(track:course,bearing:direct,airport:code ?? "airport")
    }

    // Read the public flight page's structured schedule. A callsign may be reused.
    static func alternative(_ data: Data, call: String, registration: String?, observed: Date, strict: Bool = false) -> String? {
        guard let html = String(data:data,encoding:.utf8),
              let header = html.components(separatedBy:"<section data-part=\"number-header\">").dropFirst().first?.components(separatedBy:"</section>").first,
              header.contains("<dd>" + call + "</dd>") else { return nil }
        if strict {
            guard let registration, header.contains(" · " + registration + "</dd>") else { return nil }
        }
        if let registration, registration != "Unknown",
           let field = header.components(separatedBy:"<dt>Aircraft</dt><dd>").dropFirst().first?.components(separatedBy:"</dd>").first,
           field.contains(" · "), !field.hasSuffix(" · " + registration) { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        func date(_ value: Any?) -> Date? {
            guard let s = value as? String else { return nil }
            return iso.date(from:s) ?? plain.date(from:s)
        }
        for block in html.components(separatedBy:"<script type=\"application/ld+json\">").dropFirst() {
            guard let json = block.components(separatedBy:"</script>").first,
                  let object = try? JSONSerialization.jsonObject(with:Data(json.utf8)) as? [String:Any],
                  let graph = object["@graph"] as? [[String:Any]],
                  let flight = graph.first(where: { $0["@type"] as? String == "Flight" }),
                  (flight["alternateName"] as? String ?? call) == call,
                  let number = flight["flightNumber"] as? String,
                  let start = date(flight["departureTime"]), let end = date(flight["arrivalTime"]),
                  end > start, !strict || (start...end).contains(observed), observed >= start.addingTimeInterval(-3600), observed <= end.addingTimeInterval(3*3600),
                  let origin = flight["departureAirport"] as? [String:Any],
                  let destination = flight["arrivalAirport"] as? [String:Any],
                  let a = origin["iataCode"] as? String, let b = destination["iataCode"] as? String,
                  a.count == 3, b.count == 3 else { continue }
            let names = [origin,destination].compactMap { $0["name"] as? String }
            let airports = names.count == 2 ? "\n" + names.joined(separator:" → ") : ""
            return "map.flights · " + number + " · " + a + " → " + b + airports
        }
        // Some live pages omit JSON-LD. Read only the current flight, never the history table.
        func between(_ source: String, _ prefix: String, _ suffix: String) -> String? {
            guard let start = source.range(of:prefix)?.upperBound,
                  let end = source.range(of:suffix,range:start..<source.endIndex)?.lowerBound else { return nil }
            return String(source[start..<end])
        }
        guard header.contains("<dt>Callsign</dt><dd>" + call + "</dd>"),
              let title = between(html,"<h1>","</h1>"), title.hasSuffix(" · " + call),
              let number = title.components(separatedBy:" · ").first,
              number.range(of:"^[A-Z0-9]{2,8}$",options:.regularExpression) != nil,
              let ends = between(html,"<section data-part=\"ends\">","</section>"),
              let dep = between(ends,"<div data-end=\"dep\">","</div>"),
              let arr = between(ends,"<div data-end=\"arr\">","</div>"),
              let a = between(dep,"<h2>Departure · ","</h2>"),
              let b = between(arr,"<h2>Arrival · ","</h2>"),
              [a,b].allSatisfy({ $0.range(of:"^[A-Z]{3}$",options:.regularExpression) != nil }),
              header.contains("<dt>" + a + " → " + b + "</dt>") else { return nil }
        func time(_ block:String, _ label:String) -> Date? {
            date(between(block,"<dt>" + label + "</dt><dd><time datetime=\"","\""))
        }
        guard let start = time(dep,"Observed take-off") ?? time(dep,"Planned"),
              let end = time(arr,"Observed landing") ?? time(arr,"Estimated arrival") ?? time(arr,"Planned"),
              end > start, end.timeIntervalSince(start) < 86400,
              (start...end).contains(observed) else { return nil }
        return "map.flights · " + number + " · " + a + " → " + b
    }

    static func mapRequest(call: String, agent: String) -> URLRequest? {
        guard (2...8).contains(call.count), call.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let url = URL(string:"https://map.flights/" + call.lowercased()) else { return nil }
        var request = URLRequest(url:url,timeoutInterval:6)
        request.setValue(agent,forHTTPHeaderField:"User-Agent")
        request.setValue("en",forHTTPHeaderField:"Accept-Language")
        return request
    }

    static func lookup(_ observation: RouteCheck?, call: String, response: [String:Any]?,
                       agent: String, completion: @escaping (Warning?) -> Void) {
        guard let observation, let route = response?["flightroute"] as? [String:Any],
              let destination = route["destination"] as? [String:Any],
              let warning = observation.warning(destination:destination) else { completion(nil); return }
        let unavailable = warning.adding("map.flights · no matching flight available. Route uncertain.")
        guard let request = mapRequest(call:call,agent:agent) else { completion(unavailable); return }
        let registration = (response?["aircraft"] as? [String:Any])?["registration"] as? String
        URLSession.shared.dataTask(with:request) { data, reply, _ in
            guard (reply as? HTTPURLResponse)?.statusCode == 200,
                  reply?.url?.host == "map.flights", let data,
                  let result = Self.alternative(data,call:call,registration:registration,observed:observation.observed) else {
                completion(unavailable); return
            }
            completion(warning.adding(result + "\nScheduled routes may differ from the actual flight."))
        }.resume()
    }
}
