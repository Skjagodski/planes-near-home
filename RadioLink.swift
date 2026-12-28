import Foundation
import Darwin

struct RadioProblem: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
struct AirChannel {
    let label: String
    let hz: Int
    init(_ text: String) throws {
        let parts = text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".").split(separator:".",omittingEmptySubsequences:false)
        guard parts.count == 2, parts[0].count == 3, parts[1].count == 3,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let major = Int(parts[0]), let minor = Int(parts[1]) else {
            throw RadioProblem(message:"Enter an airband channel with three decimal places, e.g. 119.055.")
        }
        let khz = major*1000+minor, remainder = khz % 25
        guard khz >= 118000, khz <= 136990, [0,5,10,15].contains(remainder) else { throw RadioProblem(message:"Invalid VHF airband channel.") }
        hz = (khz-remainder)*1000 + (remainder == 10 ? 8333 : remainder == 15 ? 16667 : 0)
        label = String(format:"%d.%03d",major,minor)
    }
}
struct RadioState {
    let hz: Double
    let mode: String
    let bandwidth: Int
    var description: String {
        let value = String(format:"%.6f MHz · %@",hz/1_000_000,mode)
        return bandwidth > 0 ? value+" · \(bandwidth) Hz" : value
    }
}
final class RadioLink {
    private let fd: Int32
    private var buffered = Data()
    init(port: Int) throws {
        guard (1...65535).contains(port) else { throw RadioProblem(message:"Invalid port number.") }
        let handle = socket(AF_INET,SOCK_STREAM,0)
        guard handle >= 0 else { throw RadioProblem(message:"Cannot open radio connection.") }
        var yes: Int32 = 1, timeout = timeval(tv_sec:3,tv_usec:0)
        setsockopt(handle,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout.size(ofValue:yes)))
        setsockopt(handle,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout.size(ofValue:timeout)))
        setsockopt(handle,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout.size(ofValue:timeout)))
        var address = sockaddr_in(); address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size);address.sin_family = sa_family_t(AF_INET);address.sin_port = UInt16(port).bigEndian
        inet_pton(AF_INET,"127.0.0.1",&address.sin_addr)
        let result = withUnsafePointer(to:&address) { $0.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.connect(handle,$0,socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard result == 0 else { Darwin.close(handle);throw RadioProblem(message:"Cannot reach SDR-Receiver at 127.0.0.1:\(port). Enable the Hamlib server and check the port.") }
        fd = handle
    }
    deinit { Darwin.close(fd) }
    private func send(_ command: String) throws {
        let bytes = Array((command+"\n").utf8)
        try bytes.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let size = Darwin.write(fd,raw.baseAddress!.advanced(by:offset),raw.count-offset)
                guard size > 0 else { throw RadioProblem(message:"Could not send radio command.") };offset += size
            }
        }
    }
    private func line() throws -> String {
        while true {
            if let end = buffered.firstIndex(of:10) {
                let data = buffered.prefix(upTo:end);buffered.removeSubrange(...end)
                guard let text = String(data:data,encoding:.utf8) else { throw RadioProblem(message:"Unreadable reply from SDR-Receiver.") }
                let textLine = text.trimmingCharacters(in:.whitespacesAndNewlines)
                if textLine.hasPrefix("RPRT "), textLine != "RPRT 0" { throw RadioProblem(message:"SDR-Receiver rejected the command (\(textLine)). Check the radio connection and enable ‘Read and tune’.") }
                return textLine
            }
            guard buffered.count < 4096 else { throw RadioProblem(message:"SDR-Receiver reply too long.") }
            var bytes = [UInt8](repeating:0,count:1024)
            let size = Darwin.read(fd,&bytes,bytes.count)
            guard size > 0 else { throw RadioProblem(message:"Incomplete reply. Connection closed or timed out.") }
            buffered.append(contentsOf:bytes.prefix(size))
        }
    }
    private func set(_ command: String) throws { try send(command);let response = try line();guard response == "RPRT 0" else { throw RadioProblem(message:"Unexpected tuning reply: \(response)") } }
    func readState() throws -> RadioState {
        try send("f");let value = try line()
        guard let hz = Double(value), hz.isFinite, hz > 0 else { throw RadioProblem(message:"Frequency unavailable. Connect the IC-R8600 in SDR-Receiver.") }
        try send("m");let mode = try line(), band = try line()
        guard ["AM","SAM","AMS","NFM","FM","WFM","USB","LSB","CW","CWR"].contains(mode),let width = Int(band) else { throw RadioProblem(message:"Unknown receive mode from SDR-Receiver.") }
        return RadioState(hz:hz,mode:mode,bandwidth:width)
    }
    func tune(_ channel: AirChannel) throws -> RadioState {
        _ = try readState() // An available receiver must answer before any write.
        try set("F \(channel.hz)")
        let state = try readState()
        guard abs(state.hz-Double(channel.hz)) <= 2 else { throw RadioProblem(message:"Frequency mismatch after tuning: \(state.description). Check SDR-Receiver.") }
        return state
    }
}
