import Foundation
import Security
import CoreLocation

// SDRconnect listens on all interfaces. Use a fresh private certificate and
// credentials for each run, and accept only that certificate on loopback.
private final class LocalTrust: NSObject, URLSessionDelegate {
    let certificate: Data
    init(_ certificate: Data) { self.certificate = certificate }
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.host == "127.0.0.1", let trust = space.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first, SecCertificateCopyData(leaf) as Data == certificate else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

@MainActor final class SDRplay {
    private let helper = Process()
    private var worker: Task<Void,Never>?
    private var connection: URLSessionWebSocketTask?
    private var lastActivity = Date()
    private var retryAt = Date.distantFuture
    private(set) var message = "Starting SDRconnect…"
    private(set) var count = 0
    private(set) var lastReport: Date?
    var onPosition: ((Flight,Date) -> Void)?
    private let port = Int.random(in: 49152...65535)
    private let password = UUID().uuidString
    private let program = "/Applications/SDRconnect.app/Contents/MacOS/SDRconnect_headless"

    func start(reference: CLLocationCoordinate2D) {
        guard FileManager.default.isExecutableFile(atPath: program) else {
            message = "Install SDRconnect in Applications, then select SDRplay again."
            return
        }
        worker = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do { try await self.run(reference: reference) }
            catch {
                await MainActor.run {
                    if self.worker != nil { self.fail(error.localizedDescription) }
                }
            }
        }
    }

    func stop() {
        worker?.cancel()
        worker = nil
        connection?.cancel(with: .goingAway, reason: nil)
        connection = nil
        if helper.isRunning { helper.terminate() }
    }

    private func fail(_ reason: String) {
        stop()
        message = reason + " Retrying in 15 s."
        retryAt = Date().addingTimeInterval(15)
    }

    func check(_ date: Date) -> Bool {
        if worker != nil {
            if date.timeIntervalSince(lastActivity) > 18 {
                fail("No samples. Check USB and close other RSP apps.")
            } else if connection != nil && !helper.isRunning {
                fail("SDRconnect stopped.")
            }
        }
        return date >= retryAt
    }

    nonisolated private func prepareTLS(_ folder: URL) throws -> Data {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        func openssl(_ args: [String]) throws {
            let process = Process()
            process.currentDirectoryURL = folder
            process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
            process.arguments = args
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw RadioProblem(message: "Cannot prepare secure SDRconnect session.")
            }
        }
        try openssl(["req","-x509","-newkey","rsa:2048","-nodes","-keyout","key.pem",
                     "-out","cert.pem","-days","1","-subj","/CN=localhost"])
        try openssl(["pkcs12","-export","-in","cert.pem","-inkey","key.pem","-out","sdr.pfx",
                     "-passout","pass:" + password])
        try openssl(["x509","-in","cert.pem","-outform","der","-out","cert.der"])
        return try Data(contentsOf: folder.appendingPathComponent("cert.der"))
    }

    nonisolated private func run(reference: CLLocationCoordinate2D) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let trust = LocalTrust(try prepareTLS(folder))
        let session = URLSession(configuration: .ephemeral, delegate: trust, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "wss://127.0.0.1:\(port)/")!
        let socket = session.webSocketTask(with: url)
        try await MainActor.run {
            try Task.checkCancellation()
            helper.executableURL = URL(fileURLWithPath: program)
            helper.arguments = ["--websocket_port=\(port)",
                                "--websocket_pfxfile=" + folder.appendingPathComponent("sdr.pfx").path,
                                "--websocket_pfxpassword=" + password,
                                "--websocket_user=tracker","--websocket_pass=" + password]
            helper.standardOutput = FileHandle.nullDevice
            helper.standardError = FileHandle.nullDevice
            try helper.run()
            connection = socket
            message = "Looking for the RSP1B…"
        }
        try await Task.sleep(nanoseconds: 2_500_000_000)
        socket.maximumMessageSize = 16 * 1024 * 1024
        socket.resume()
        func send(_ event: String, _ key: String = "", _ value: String = "") async throws {
            let json = try JSONSerialization.data(withJSONObject: ["event_type":event,"property":key,"value":value])
            try await socket.send(.string(String(decoding: json, as: UTF8.self)))
        }
        struct Reply: Decodable {
            let event_type: String
            let property: String?
            let value: String?
        }
        func reply() async throws -> Reply {
            try Task.checkCancellation()
            guard case .string(let text) = try await socket.receive() else {
                throw RadioProblem(message: "Unexpected SDRconnect response.")
            }
            return try JSONDecoder().decode(Reply.self, from: Data(text.utf8))
        }
        func get(_ key: String) async throws -> String {
            try await send("get_property",key)
            while true {
                let item = try await reply()
                if item.event_type == "get_property_response", item.property == key { return item.value ?? "" }
            }
        }
        guard try await reply().event_type == "auth_request" else {
            throw RadioProblem(message: "SDRconnect authentication unavailable.")
        }
        try await send("auth","tracker",password)
        guard try await reply().value == "true" else { throw RadioProblem(message: "SDRconnect login failed.") }
        while true {
            let devices = try await get("valid_devices").components(separatedBy: ",")
            if let index = devices.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("RSP1B") }) {
                try await send("selected_device","",String(index))
                break
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        try await Task.sleep(nanoseconds: 700_000_000)
        guard try await get("active_device").hasPrefix("RSP1B") else {
            throw RadioProblem(message: "Cannot select RSP1B.")
        }
        try await send("set_property","audio_mute","true")
        try await send("device_stream_enable","","true")
        while try await get("started") != "true" { try await Task.sleep(nanoseconds: 300_000_000) }
        let settings = [("audio_mute","true"),("device_sample_rate","6000000"),
                        ("device_center_frequency","1090000000"),("device_vfo_frequency","1090000000")]
        for (key,value) in settings {
            try await send("set_property",key,value)
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        for (key,value) in settings {
            guard try await get(key) == value else { throw RadioProblem(message: "RSP1B setup failed: " + key) }
        }
        try await send("iq_stream_enable","","true")
        let receiver = ModeSReceiver()
        let decoder = ADSBDecoder(reference: reference)
        var lastUpdate = Date.distantPast
        var latest: Date?
        while !Task.isCancelled {
            let packet = try await socket.receive()
            guard case .data(let data) = packet, data.starts(with:[2,0]) else { continue }
            let now = Date()
            var positions = [Flight]()
            receiver.receive(data) { bytes in
                latest = now
                if let flight = decoder.decode(bytes, at: now) { positions.append(flight) }
            }
            if !positions.isEmpty || now.timeIntervalSince(lastUpdate) >= 0.5 {
                lastUpdate = now
                DispatchQueue.main.async { [weak self, positions, latest, count = receiver.count] in
                    guard let self, self.worker != nil else { return }
                    self.lastActivity = now
                    self.message = "RSP1B · 1090 MHz"
                    self.count = count
                    self.lastReport = latest
                    for flight in positions { self.onPosition?(flight,now) }
                }
            }
        }
    }
}
