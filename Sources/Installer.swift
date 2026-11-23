import Foundation
import Network
import UIKit

/// Installs a signed IPA on this device the same way Feather does:
/// a tiny HTTP server on 127.0.0.1 serves the IPA, and iOS is pointed at an
/// itms-services:// link whose HTTPS manifest comes from a plist generator.
final class Installer: ObservableObject {
    static let shared = Installer()

    /// HTTPS manifest generator (receives bundle ID, name, version and the local URL).
    static let manifestGenerator = "https://api.palera.in/genPlist"

    @Published var status = ""
    @Published var active = false

    private var listener: NWListener?
    private var fileURL: URL?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private let queue = DispatchQueue(label: "installer.server")

    func install(ipa: URL, bundleId: String, name: String, version: String) {
        stop()
        guard !bundleId.isEmpty else {
            set("Couldn't read the app's bundle ID. Try signing again.", active: false)
            return
        }
        fileURL = ipa
        let port = UInt16.random(in: 4000...8000)
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            l.newConnectionHandler = { [weak self] c in self?.handle(c) }
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    DispatchQueue.main.async {
                        self?.openInstall(port: port, bundleId: bundleId,
                                          name: name.isEmpty ? "App" : name,
                                          version: version.isEmpty ? "1.0" : version)
                    }
                case .failed(let e):
                    self?.set("Local server failed: \(e.localizedDescription)", active: false)
                default: break
                }
            }
            l.start(queue: queue)
            listener = l
            bgTask = UIApplication.shared.beginBackgroundTask { [weak self] in self?.stop() }
            set("Starting installer…", active: true)
        } catch {
            set("Couldn't start installer: \(error.localizedDescription)", active: false)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }

    // MARK: - itms-services

    private func openInstall(port: UInt16, bundleId: String, name: String, version: String) {
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0 }
        let fetch = "http://127.0.0.1:\(port)/app.ipa"
        let manifest = "\(Self.manifestGenerator)?bundleid=\(enc(bundleId))&name=\(enc(name))&version=\(enc(version))&fetchurl=\(enc(fetch))"
        guard let url = URL(string: "itms-services://?action=download-manifest&url=\(enc(manifest))") else {
            set("Couldn't build install link.", active: false)
            return
        }
        set("Tap Install on the popup…", active: true)
        UIApplication.shared.open(url) { [weak self] ok in
            if !ok { self?.set("iOS refused the install link.", active: false) }
        }
    }

    // MARK: - Minimal HTTP server

    private func handle(_ c: NWConnection) {
        c.start(queue: queue)
        readHeader(c, Data())
    }

    private func readHeader(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            guard let self else { return }
            var b = buf
            if let data { b.append(data) }
            if let r = b.range(of: Data("\r\n\r\n".utf8)) {
                self.respond(c, head: String(decoding: b[..<r.lowerBound], as: UTF8.self))
            } else if done || err != nil || b.count > 65536 {
                c.cancel()
            } else {
                self.readHeader(c, b)
            }
        }
    }

    private func respond(_ c: NWConnection, head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2, parts[1].hasPrefix("/app.ipa"),
              let url = fileURL,
              let fh = try? FileHandle(forReadingFrom: url),
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value,
              size > 0
        else {
            let body = "Not found"
            let h = "HTTP/1.1 404 Not Found\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            c.send(content: Data(h.utf8), completion: .contentProcessed { _ in c.cancel() })
            return
        }

        var start: UInt64 = 0
        var end: UInt64 = size - 1
        var partial = false
        if let rl = lines.first(where: { $0.lowercased().hasPrefix("range:") }),
           let eq = rl.range(of: "bytes=") {
            let spec = rl[eq.upperBound...].split(separator: "-", omittingEmptySubsequences: false)
            if let s = UInt64(spec[0].trimmingCharacters(in: .whitespaces)) { start = min(s, size - 1) }
            if spec.count > 1, let e = UInt64(spec[1].trimmingCharacters(in: .whitespaces)) { end = min(e, size - 1) }
            partial = true
        }
        let length = end >= start ? end - start + 1 : 0

        var h = "HTTP/1.1 \(partial ? "206 Partial Content" : "200 OK")\r\n"
        h += "Content-Type: application/octet-stream\r\nContent-Length: \(length)\r\n"
        h += "Accept-Ranges: bytes\r\nConnection: close\r\n"
        if partial { h += "Content-Range: bytes \(start)-\(end)/\(size)\r\n" }
        h += "\r\n"

        let isHead = parts[0] == "HEAD"
        if !isHead { set("Installing… check your Home Screen", active: true) }
        c.send(content: Data(h.utf8), completion: .contentProcessed { [weak self] _ in
            if isHead { fh.closeFile(); c.cancel(); return }
            try? fh.seek(toOffset: start)
            self?.sendChunks(c, fh, remaining: length)
        })
    }

    private func sendChunks(_ c: NWConnection, _ fh: FileHandle, remaining: UInt64) {
        if remaining == 0 {
            fh.closeFile()
            c.send(content: nil, contentContext: .finalMessage, isComplete: true,
                   completion: .contentProcessed { _ in c.cancel() })
            set("Installing… check your Home Screen", active: false)
            return
        }
        let chunk = fh.readData(ofLength: Int(min(remaining, 1 << 20)))
        if chunk.isEmpty { fh.closeFile(); c.cancel(); return }
        c.send(content: chunk, completion: .contentProcessed { [weak self] err in
            if err != nil { fh.closeFile(); c.cancel(); return }
            self?.sendChunks(c, fh, remaining: remaining - UInt64(chunk.count))
        })
    }

    private func set(_ s: String, active: Bool) {
        DispatchQueue.main.async {
            self.status = s
            self.active = active
        }
    }
}
