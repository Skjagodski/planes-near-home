import Foundation
import CoreLocation

@main struct Test {
    static func main() throws {
        let when = Date(timeIntervalSince1970:1798563900)
        let here = CLLocationCoordinate2D(latitude:52.1,longitude:5.25)
        let north = ["latitude":54.0,"longitude":5.25]
        func check(_ angle:Double) -> RouteCheck {
            RouteCheck(position:here,course:angle,observed:when)
        }
        precondition(check(359).warning(destination:north) == nil)
        precondition(check(74).warning(destination:north) == nil)
        precondition(check(75).warning(destination:north) != nil)
        precondition(check(180).warning(destination:["latitude":52.2,"longitude":5.25]) == nil)
        precondition(check(180).warning(destination:[:]) == nil)
        precondition(RouteCheck.from([(when,here)]) == nil)
        let old = when.addingTimeInterval(-61)
        precondition(RouteCheck.from([(old,here),(when,here)]) == nil)
        let test = RouteCheck.from([(when.addingTimeInterval(-50),.init(latitude:52.19,longitude:5.31)),(when,here)])!
        precondition((200...204).contains(test.course))
        precondition(test.warning(destination:["latitude":49.0128,"longitude":2.55]) == nil)
        let route = ["destination":["latitude":52.35139,"longitude":13.49389]]
        let response: [String:Any] = ["aircraft":["registration":"F-GKXZ"],"flightroute":route]
        precondition(test.warning(destination:route["destination"]!) != nil)
        let berlin: [String:Any] = ["latitude":52.35139,"longitude":13.49389,"iata_code":"BER"]
        let warning = check(201).warning(destination:berlin)!
        precondition(warning.trackText == "201°" && warning.bearingText == "084°")
        precondition(warning.deltaText == "117°" && warning.airport == "BER")
        precondition(check(270).warning(destination:north)?.deltaText == "90°")
        precondition(check(286).warning(destination:north) == nil)
        var fallback = false
        RouteCheck.lookup(check(201),call:"?",response:response,agent:"test") { result in
            fallback = result?.deltaText == "117°" && result?.note.contains("uncertain") == true
        }
        precondition(fallback)
        let sample = """
        <section data-part="number-header"><dd>AFR23QF</dd><dt>Aircraft</dt><dd>A320 · F-GKXZ</dd></section>
        <script type="application/ld+json">{"@graph":[{"@type":"Flight","flightNumber":"AF1525","departureAirport":{"iataCode":"RVN"},"arrivalAirport":{"iataCode":"CDG"},"departureTime":"2026-12-29T14:05:00.000Z","arrivalTime":"2026-12-29T17:55:00.000Z"}]}</script>
        """
        let data = Data(sample.utf8)
        precondition(RouteCheck.alternative(data,call:"AFR23QF",registration:"F-GKXZ",observed:test.observed)?.contains("RVN → CDG") == true)
        precondition(RouteCheck.alternative(data,call:"AFR23QF",registration:"OTHER",observed:test.observed) == nil)
        precondition(RouteCheck.alternative(data,call:"OTHER",registration:nil,observed:test.observed) == nil)
        precondition(RouteCheck.alternative(Data(),call:"AFR23QF",registration:nil,observed:test.observed) == nil)
        let later = RouteCheck(position:here,course:201,observed:when.addingTimeInterval(86400))
        precondition(RouteCheck.alternative(data,call:"AFR23QF",registration:nil,observed:later.observed) == nil)
        for observation in [nil,check(84)] {
            var skipped = false
            RouteCheck.lookup(observation,call:"AFR23QF",response:response,agent:"test") { skipped = $0 == nil }
            precondition(skipped)
        }
        print("Offline tests passed")
        if CommandLine.arguments.contains("--online") {
            let done = DispatchSemaphore(value:0)
            RouteCheck.lookup(test,call:"AFR23QF",response:response,agent:"PlanesNearHome/1.23 (+https://github.com/Skjagodski/planes-near-home)") {
                print($0.map { $0.summary + "\n" + $0.note } ?? "No check")
                done.signal()
            }
            precondition(done.wait(timeout:.now()+20) == .success)
        }
    }
}
