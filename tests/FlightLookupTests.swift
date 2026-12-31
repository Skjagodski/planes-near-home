import Foundation

@main struct FlightLookupTests {
    static func main() async {
        let when = ISO8601DateFormatter().date(from:"2026-12-30T07:33:21Z")!
        let page = """
        <section data-part="number-header"><dt>Callsign</dt><dd>KLM1214</dd><dt>Aircraft</dt><dd>A321neo · PH-AXL</dd></section>
        <script type="application/ld+json">{"@graph":[{"@type":"Flight","alternateName":"KLM1214","flightNumber":"KL1214","departureAirport":{"iataCode":"ARN"},"arrivalAirport":{"iataCode":"AMS"},"departureTime":"2026-12-30T05:25:00Z","arrivalTime":"2026-12-30T07:38:55Z"}]}</script>
        """
        func lookup(_ time: Date, _ live: String) async -> FlightLookup {
            await FlightLookup.supplement(hex:"486897",call:"KLM1214",observed:time,response:nil,
                localRegistration:nil,localType:nil,helicopter:false) { request in
                switch request.url!.absoluteString {
                case "https://api.adsb.lol/v2/hex/486897": return Data(live.utf8)
                case "https://hexdb.io/api/v1/aircraft/486897":
                    precondition(!live.contains("A21N"))
                    return Data(#"{"ModeS":"486897","Registration":"PH-AXL","Type":"A-321neo"}"#.utf8)
                case "https://map.flights/klm1214": return Data(page.utf8)
                default: fatalError("unexpected URL")
                }
            }
        }
        let current = await lookup(when,#"{"ac":[{"hex":"486897","r":"PH-AXL","t":"A21N","flight":"OTHER"}]}"#)
        precondition(current.sources == ["adsb.lol"] && current.route?.contains("ARN → AMS") == true)
        let past = await lookup(when,#"{"ac":[{"hex":"123456","r":"OTHER","t":"B738"}]}"#)
        precondition(past.sources == ["HexDB"] && past.aircraft["registration"] as? String == "PH-AXL")
        precondition(past.route?.contains("KL1214") == true)
        let old = await lookup(when.addingTimeInterval(-86400),"{}")
        precondition(old.route == nil)
        let different = await lookup(when,#"{"ac":[{"hex":"486897","r":"PH-XYZ","t":"A21N"}]}"#)
        precondition(different.route == nil)
        let complete = await FlightLookup.supplement(hex:"486897",call:"KLM1214",observed:when,
            response:["aircraft":["registration":"PH-AXL","type":"A321neo"],
                      "flightroute":["origin":["iata_code":"ARN"],"destination":["iata_code":"AMS"]]],
            localRegistration:nil,localType:nil,helicopter:false) { _ in fatalError("unnecessary request") }
        precondition(complete.sources == ["adsbdb"])
        let unknown = await FlightLookup.supplement(hex:"ABC123",call:"ABC123",observed:when,response:nil,
            localRegistration:nil,localType:nil,helicopter:false) { request in
            precondition(request.url?.host != "map.flights")
            return nil
        }
        precondition(unknown.route == nil && unknown.sources.isEmpty)
        let stamp = ISO8601DateFormatter().date(from:"2026-12-31T09:11:22Z")!
        let row: FlightLookup.Fields = ["hex":"484f18","flight":"KLM75C  ","r":"PH-BCB","seen":0.1]
        let reply: FlightLookup.Fields = ["now":1798708745500,"ac":[row]]
        let data = try! JSONSerialization.data(withJSONObject:reply)
        let dated = """
        <section data-part="number-header"><dt>Callsign</dt><dd>KLM75C</dd><dt>Aircraft</dt><dd>B738 · PH-BCB</dd></section>
        <script type="application/ld+json">{"@graph":[{"@type":"Flight","alternateName":"KLM75C","flightNumber":"KL1313","departureAirport":{"iataCode":"AMS"},"arrivalAirport":{"iataCode":"WAW"},"departureTime":"2026-12-31T09:05:00Z","arrivalTime":"2026-12-31T11:00:00Z"}]}</script>
        """
        for local in [true,false] {
            var requests = [String]()
            let answer = await FlightLookup.supplement(hex:"484F18",call:local ? "KLM75C" : "484F18",
                observed:stamp,response:["aircraft":["type":"B738"]],localRegistration:nil,
                localType:nil,helicopter:false,recoveredLocally:local,savedRegistration:"PH-BCB") { request in
                requests.append(request.url!.absoluteString)
                return request.url?.host == "map.flights" ? Data(dated.utf8) : data
            }
            let reg = "https://api.adsb.lol/v2/registration/PH-BCB"
            precondition(requests == (local ? [] : [reg]) + ["https://map.flights/klm75c"])
            precondition(answer.recoveredCall == "KLM75C" && answer.route?.contains("KL1313 · AMS → WAW") == true)
        }
        precondition(FlightLookup.liveCall(reply,hex:"484F18",registration:"PH-BCB",observed:when) == nil)
        precondition(FlightLookup.liveCall(reply,hex:"484F18",registration:"PH-XYZ",observed:stamp) == nil)
        precondition(FlightLookup.liveCall(reply,hex:"486897",registration:"PH-BCB",observed:stamp) == nil)
        precondition(RouteCheck.alternative(Data(dated.utf8),call:"KLM75C",registration:"PH-BCB",
            observed:stamp.addingTimeInterval(-1200),strict:true) == nil)
        print("PASS: PH-BCB local priority, registration fallback, stale and mismatched flights")
        print("PASS: live, landed, wrong hex, date and registration, complete primary, unavailable services")
    }
}
