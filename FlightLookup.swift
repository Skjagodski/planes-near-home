import Foundation

/// Additional information for a single observation. Never send the observer's location.
struct FlightLookup {
    typealias Fields = [String:Any]
    typealias Fetch = (URLRequest) async -> Data?
    static let agent = "PlanesNearHome/1.27.2 (+https://github.com/Skjagodski/planes-near-home)"
    var aircraft: Fields = [:]
    var sources: [String] = []
    var route: String?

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
            result.merge(["registration":reg],from:"adsb.lol")
        }
        if let type = localType, type != "ADS-B" { result.merge(["type":type],from:"adsb.lol") }

        func json(_ address: String) async -> Fields {
            guard let url = URL(string:address) else { return [:] }
            var req = URLRequest(url:url,timeoutInterval:5)
            req.setValue(agent,forHTTPHeaderField:"User-Agent")
            guard let data = await fetch(req),
                  let dict = try? JSONSerialization.jsonObject(with:data) as? Fields else { return [:] }
            return dict
        }
        let missingRoute = !helicopter && name != id && !hasRoute(response?["flightroute"] as? Fields)
        @Sendable func page() async -> Data? {
            guard missingRoute, let request = RouteCheck.mapRequest(call:name,agent:agent) else { return nil }
            return await fetch(request)
        }
        async let schedule = page()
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
        if let html = await schedule {
            result.route = RouteCheck.alternative(html,call:name,registration:text(result.aircraft["registration"]),observed:observed)
        }
        return result
    }
}
