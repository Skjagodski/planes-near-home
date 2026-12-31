import Foundation
import CoreLocation

// At 6 MS/s each half of a Mode S bit spans three complex samples.
// Preserve incomplete frames across SDRconnect's WebSocket boundaries.
final class ModeSReceiver {
    private var tail = [Float]()
    private var energy = [Float]()
    private(set) var count = 0

    func receive(_ data: Data, onMessage: ([UInt8]) -> Void) {
        guard data.count >= 6, (data.count - 2) % 4 == 0 else { return }
        let samples = (data.count - 2) / 4
        let size = tail.count + samples
        if energy.count < size { energy = Array(repeating: 0, count: size) }
        for i in tail.indices { energy[i] = tail[i] }
        data.withUnsafeBytes { bytes in
            for i in 0..<samples {
                let real = Float(bytes.loadUnaligned(fromByteOffset: 2 + i * 4, as: Int16.self))
                let imag = Float(bytes.loadUnaligned(fromByteOffset: 4 + i * 4, as: Int16.self))
                energy[tail.count + i] = (real * real + imag * imag).squareRoot()
            }
        }
        let frameLength = 720
        let end = max(0, size - frameLength + 1)
        tail = Array(energy[end..<size])
        guard end > 0 else { return }
        for i in 0..<(size - 2) {
            energy[i] = energy[i] + energy[i+1] + energy[i+2]
        }
        var i = 0
        while i < end {
            // The four pulses of the 8 microsecond preamble.
            if energy[i] > energy[i+3], energy[i+6] > energy[i+9],
               energy[i+21] > energy[i+18], energy[i+27] > energy[i+30] {
                let pulse = energy[i] + energy[i+6] + energy[i+21] + energy[i+27]
                let quiet = energy[i+12] + energy[i+15] + energy[i+36] + energy[i+39]
                if pulse > 1.65 * quiet, let bytes = message(at: i+48) {
                    count += 1
                    onMessage(bytes)
                    i += frameLength
                    continue
                }
            }
            i += 1
        }
    }

    private func message(at start: Int) -> [UInt8]? {
        var bytes = [UInt8]()
        var crc: UInt32 = 0
        var byte: UInt8 = 0
        for bit in 0..<112 {
            let offset = start + bit * 6
            let value: UInt8 = energy[offset] > energy[offset+3] ? 1 : 0
            byte = (byte << 1) | value
            // DF17 carries ADS-B transmissions from a Mode S aircraft.
            if bit == 4 && byte != 17 { return nil }
            if bit % 8 == 7 { bytes.append(byte) }
            crc = (crc << 1) | UInt32(value)
            if crc & 0x1000000 != 0 { crc ^= 0x1fff409 }
        }
        return crc == 0 ? bytes : nil
    }
}

private struct CPR {
    let time: Date
    let lat: Double
    let lon: Double
    let odd: Bool

    private func zones(_ latitude: Double) -> Int {
        if abs(latitude) >= 87 { return abs(latitude) == 87 ? 2 : 1 }
        let cosine = cos(latitude * .pi / 180)
        return Int(floor(2 * .pi / acos(1 - (1 - cos(.pi / 30)) / (cosine * cosine))))
    }

    // A single surface frame is unambiguous within 45 NM of the receiver.
    // Use the nearest cell on the 90-degree grid, never an airborne CPR pair.
    func surface(near ref: CLLocationCoordinate2D) -> CLLocationCoordinate2D? {
        guard CLLocationCoordinate2DIsValid(ref) else { return nil }
        func nearest(_ origin: Double, _ fraction: Double, _ zones: Int) -> Double {
            let step = 90 / Double(max(1, zones - (odd ? 1 : 0)))
            return step * (floor(origin / step - fraction + 0.5) + fraction)
        }
        let latitude = nearest(ref.latitude, lat, 60)
        guard abs(latitude) <= 90 else { return nil }
        let raw = nearest(ref.longitude, lon, zones(latitude))
        let longitude = raw > 180 ? raw - 360 : raw < -180 ? raw + 360 : raw
        let point = CLLocation(latitude: latitude, longitude: longitude)
        guard point.distance(from: CLLocation(latitude: ref.latitude, longitude: ref.longitude)) <= 45 * 1852 else { return nil }
        return point.coordinate
    }

    // Global airborne Compact Position Reporting, using the newest frame's grid.
    func position(with previous: CPR) -> CLLocationCoordinate2D? {
        guard previous.odd != odd, (0...10).contains(time.timeIntervalSince(previous.time)) else { return nil }
        let evenFrame = odd ? previous : self
        let oddFrame = odd ? self : previous
        func wrap(_ n: Int, _ period: Int) -> Int { (n % period + period) % period }
        let j = Int(floor(59 * evenFrame.lat - 60 * oddFrame.lat + 0.5))
        func latitude(_ frame: CPR, _ n: Int) -> Double {
            let angle = 360 * (Double(wrap(j,n)) + frame.lat) / Double(n)
            return angle >= 270 ? angle - 360 : angle
        }
        let a = latitude(evenFrame,60)
        let b = latitude(oddFrame,59)
        guard abs(a) <= 90, abs(b) <= 90, zones(a) == zones(b) else { return nil }
        let n = zones(a)
        let m = Int(floor(evenFrame.lon * Double(n-1) - oddFrame.lon * Double(n) + 0.5))
        let columns = max(1, n - (odd ? 1 : 0))
        let longitude = 360 * (Double(wrap(m,columns)) + lon) / Double(columns)
        return .init(latitude: odd ? b : a, longitude: longitude >= 180 ? longitude - 360 : longitude)
    }
}

final class ADSBDecoder {
    private let reference: CLLocationCoordinate2D?
    init(reference: CLLocationCoordinate2D? = nil) { self.reference = reference }

    // Lower bound in knots for each ADS-B movement bin.
    static func movement(_ code: Int) -> Double? {
        switch code {
        case 1...8: return Double(code - 1) / 8
        case 9...12: return 1 + Double(code - 9) / 4
        case 13...38: return 2 + Double(code - 13) / 2
        case 39...93: return 15 + Double(code - 39)
        case 94...108: return 70 + Double(code - 94) * 2
        case 109...124: return 100 + Double(code - 109) * 5
        default: return nil
        }
    }

    private struct Aircraft {
        var vehicle = false
        var call: String?
        var rotorCategory = false
        var speed: Double?
        var course: Double?
        var velocityTime = Date.distantPast
        var even: CPR?
        var odd: CPR?
        var last = Date.distantPast
    }
    private var aircraft = [String: Aircraft]()
    private var cleanup = Date.distantPast
    private static let alphabet = Array("#ABCDEFGHIJKLMNOPQRSTUVWXYZ##### ###############0123456789######")

    func decode(_ bytes: [UInt8], at now: Date) -> Flight? {
        guard bytes.count == 14 else { return nil }
        if now.timeIntervalSince(cleanup) > 60 {
            aircraft = aircraft.filter { now.timeIntervalSince($0.value.last) < 600 }
            cleanup = now
        }
        let id = String(format: "%02X%02X%02X", bytes[1], bytes[2], bytes[3])
        let type = Int(bytes[4] >> 3)
        var state = aircraft[id] ?? Aircraft()
        state.last = now
        defer { aircraft[id] = state }
        // Bit numbers are one-based as in the ADS-B extended squitter specification.
        func bits(_ first: Int, _ last: Int) -> Int {
            var value = 0
            for bit in (first-1)..<last {
                value = value * 2 + Int((bytes[bit/8] >> (7-bit%8)) & 1)
            }
            return value
        }
        if (1...4).contains(type) {
            // Category set C includes airport vehicles and obstacles.
            state.vehicle = type == 2 && bits(38,40) != 0
            if type == 4 && bits(38,40) == 7 { state.rotorCategory = true }
            let name = String(stride(from: 41, through: 83, by: 6).map {
                Self.alphabet[bits($0,$0+5)]
            }).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty && !name.contains("#") { state.call = name }
            return nil
        }
        if type == 19 {
            let subtype = bits(38,40)
            let east = bits(47,56) - 1
            let north = bits(58,67) - 1
            guard (1...2).contains(subtype), east >= 0, north >= 0 else { return nil }
            let x = Double(bits(46,46) == 1 ? -east : east)
            let y = Double(bits(57,57) == 1 ? -north : north)
            state.speed = hypot(x,y) * (subtype == 2 ? 4 : 1)
            state.course = x == 0 && y == 0 ? nil : (atan2(x,y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            state.velocityTime = now
            return nil
        }
        let surface = (5...8).contains(type)
        guard surface || (9...18).contains(type) || (20...22).contains(type) else { return nil }
        let frame = CPR(time: now, lat: Double(bits(55,71))/131072, lon: Double(bits(72,88))/131072, odd: bits(54,54) == 1)
        if surface {
            state.even = nil
            state.odd = nil
            state.velocityTime = .distantPast
            guard !state.vehicle, let reference, let position = frame.surface(near: reference) else { return nil }
            let course = bits(45,45) == 1 ? Double(bits(46,52)) * 360 / 128 : nil
            return Flight(hex: id, call: state.call ?? id, registration: id, type: "ADS-B",
                          coordinate: position, altitude: nil, speed: Self.movement(bits(38,44)),
                          track: course, climb: nil, ground: true, seen: 0, rotorCategory: state.rotorCategory)
        }
        if frame.odd { state.odd = frame } else { state.even = frame }
        guard let other = frame.odd ? state.even : state.odd,
              let position = frame.position(with: other) else { return nil }
        var altitude: Double?
        if type <= 18 && bits(48,48) == 1 {
            altitude = Double((bits(41,47)*16 + bits(49,52))*25 - 1000)
        }
        let fresh = now.timeIntervalSince(state.velocityTime) < 30
        return Flight(hex: id, call: state.call ?? id, registration: id, type: "ADS-B",
                      coordinate: position, altitude: altitude, speed: fresh ? state.speed : nil,
                      track: fresh ? state.course : nil, climb: nil, ground: false, seen: 0, rotorCategory: state.rotorCategory)
    }
}
