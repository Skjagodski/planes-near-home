import Foundation

/// Additional information for a single observation. Never send the observer's location.
struct FlightLookup {
    typealias Fields = [String:Any]
    typealias Fetch = (URLRequest) async -> Data?
    static let agent = "PlanesNearHome/1.38.1 (+https://github.com/Skjagodski/planes-near-home)"
    var aircraft: Fields = [:]
    var sources: [String] = []
    var route: String?
    var callsignSchedule: Fields?
    var recoveredCall: String?
    var callSource: String?

    static func callsign(_ raw: String?, hex: String) -> String? {
        guard let value = text(raw)?.uppercased(), value != hex.uppercased(),
              value.range(of:"^[A-Z0-9]{2,8}$", options:.regularExpression) != nil else { return nil }
        return value
    }

    // Same ten-minute boundary as local passage grouping. Never attach a later leg.
    static func liveCall(_ data: Fields, hex: String, registration: String, observed: Date) -> String? {
        guard let now = data["now"] as? Double, let rows = data["ac"] as? [Fields] else { return nil }
        let epoch = now > 1e11 ? now / 1000 : now
        let matches = rows.compactMap { row -> String? in
            guard text(row["hex"])?.uppercased() == hex,
                  text(row["r"])?.uppercased() == registration,
                  let seen = row["seen"] as? Double, (0...60).contains(seen),
                  abs(epoch - seen - observed.timeIntervalSince1970) < 600 else { return nil }
            return callsign(row["flight"] as? String,hex:hex)
        }
        return Set(matches).count == 1 ? matches.first : nil
    }

    static func download(_ request: URLRequest) async -> Data? {
        guard let (data,reply) = try? await URLSession.shared.data(for:request),
              (reply as? HTTPURLResponse)?.statusCode == 200,
              reply.url?.scheme == "https", reply.url?.host == request.url?.host else { return nil }
        return data
    }

    static func text(_ value: Any?) -> String? {
        guard let s = (value as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),
              !["", "UNKNOWN", "N/A", "NULL"].contains(s.uppercased()) else { return nil }
        return s
    }

    static func hasRoute(_ route: Fields?) -> Bool {
        ["origin","destination"].allSatisfy { key in
            guard let airport = route?[key] as? Fields else { return false }
            return text(airport["iata_code"]) != nil || text(airport["municipality"]) != nil
        }
    }

    private mutating func merge(_ fields: Fields, from label: String) {
        if let old = Self.text(aircraft["registration"]), let new = Self.text(fields["registration"]),
           old.uppercased() != new.uppercased() { return }
        var used = false
        for (key,value) in fields where Self.text(aircraft[key]) == nil {
            if let s = Self.text(value) {
                aircraft[key] = s
                used = true
            }
        }
        if used && !sources.contains(label) { sources.append(label) }
    }

    static func supplement(hex: String, call: String, observed: Date, response: Fields?,
                           localRegistration: String?, localType: String?, helicopter: Bool,
                           localSource: String = "adsb.lol",
                           recoveredLocally: Bool = false, savedRegistration: String? = nil,
                           fetch: @escaping Fetch = download) async -> FlightLookup {
        var result = FlightLookup()
        let id = hex.uppercased(), name = call.uppercased()
        let candidate = response?["aircraft"] as? Fields ?? [:]
        let reported = text(candidate["mode_s"])?.uppercased()
        let ac = reported == nil || reported == id ? candidate : [:]
        result.aircraft = ac
        if ["manufacturer","type","registration","registered_owner"].contains(where:{ text(ac[$0]) != nil }) {
            result.sources.append("adsbdb")
        }
        if let reg = localRegistration, reg.uppercased() != id {
            result.merge(["registration":reg],from:localSource)
        }
        if let type = localType, type != "ADS-B" { result.merge(["type":type],from:localSource) }

        func json(_ address: String) async -> Fields {
            guard let url = URL(string:address) else { return [:] }
            var req = URLRequest(url:url,timeoutInterval:5)
            req.setValue(agent,forHTTPHeaderField:"User-Agent")
            guard let data = await fetch(req),
                  let dict = try? JSONSerialization.jsonObject(with:data) as? Fields else { return [:] }
            return dict
        }
        if let reg = text(savedRegistration), reg.uppercased() != id {
            result.merge(["registration":reg],from:"Passages")
        }
        if id.count == 6 && id.allSatisfy({ $0.isHexDigit }) {
            if text(result.aircraft["registration"]) == nil || text(result.aircraft["type"]) == nil {
                let live = await json("https://api.adsb.lol/v2/hex/" + id)
                if let row = (live["ac"] as? [Fields])?.first(where:{ text($0["hex"])?.uppercased() == id }) {
                    // A current callsign or route may belong to a later flight of this aircraft.
                    result.merge(["registration":row["r"] ?? "", "type":row["t"] ?? ""],from:"adsb.lol")
                }
            }
            if text(result.aircraft["registration"]) == nil || text(result.aircraft["type"]) == nil {
                let record = await json("https://hexdb.io/api/v1/aircraft/" + id)
                if text(record["ModeS"])?.uppercased() == id {
                    result.merge(["registration":record["Registration"] ?? "",
                                  "manufacturer":record["Manufacturer"] ?? "",
                                  "type":text(record["Type"]) ?? text(record["ICAOTypeCode"]) ?? ""],from:"HexDB")
                }
            }
        }
        let reg = text(result.aircraft["registration"])?.uppercased()
        if recoveredLocally {
            result.recoveredCall = name
            result.callSource = "Passages"
        } else if name == id, !helicopter, let reg, reg != id,
                  reg.range(of:"^[A-Z0-9-]{3,16}$",options:.regularExpression) != nil {
            let live = await json("https://api.adsb.lol/v2/registration/" + reg)
            if let found = liveCall(live,hex:id,registration:reg,observed:observed) {
                result.recoveredCall = found
                result.callSource = "adsb.lol · " + reg
            }
        }
        let resolved = result.recoveredCall ?? name
        let missing = !hasRoute(response?["flightroute"] as? Fields)
        guard !helicopter, callsign(resolved,hex:id) != nil,
              missing || result.recoveredCall != nil else { return result }

        // The combined request can return "unknown aircraft" even for a known route.
        func schedule() async -> Fields? {
            let payload = await json("https://api.adsbdb.com/v0/callsign/" + resolved)
            guard let body = payload["response"] as? Fields,
                  let route = body["flightroute"] as? Fields, hasRoute(route),
                  text(route["callsign_icao"] ?? route["callsign"])?.uppercased() == resolved
            else { return nil }
            return route
        }
        if missing && result.recoveredCall == nil {
            result.callsignSchedule = await schedule()
        }
        if result.callsignSchedule == nil,
           let request = RouteCheck.mapRequest(call:resolved,agent:agent), let html = await fetch(request) {
            result.route = RouteCheck.alternative(html,call:resolved,registration:reg,observed:observed,
                                                  strict:result.recoveredCall != nil)
        }
        // Keep the dated match ahead of a generic schedule for recovered callsigns.
        if missing && result.recoveredCall != nil && result.route == nil {
            result.callsignSchedule = await schedule()
        }
        return result
    }
}
