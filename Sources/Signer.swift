import Foundation
import Security

struct SignRequest {
    var ipa: URL, p12: URL, prov: URL
    var password: String, bundleId: String, name: String, version: String
    var icon: URL? = nil
}

struct SignResult {
    var ok: Bool
    var log: String
    var output: URL?
    var appName = ""
    var bundleId = ""
    var version = ""
}

enum Signer {
    static var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    static var inputs: URL {
        let u = docs.appendingPathComponent("Inputs")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Runs zsign in-process, capturing its console output.
    static func run(_ r: SignRequest) -> SignResult {
        let fm = FileManager.default
        let outDir = docs.appendingPathComponent("Signed")
        try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        let base = r.ipa.deletingPathExtension().lastPathComponent
        let out = outDir.appendingPathComponent("\(base)-signed.ipa")
        try? fm.removeItem(at: out)

        let tmp = fm.temporaryDirectory.appendingPathComponent("zsign-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        var args = ["zsign", "-k", r.p12.path, "-p", r.password, "-m", r.prov.path,
                    "-o", out.path, "-z", "6", "-t", tmp.path]
        if !r.bundleId.isEmpty { args += ["-b", r.bundleId] }
        if !r.name.isEmpty { args += ["-n", r.name] }
        if !r.version.isEmpty { args += ["-r", r.version] }
        if let icon = r.icon { args += ["-I", icon.path] }
        args.append(r.ipa.path)

        let logPath = tmp.appendingPathComponent("log.txt").path
        fflush(stdout); fflush(stderr)
        let savedOut = dup(1), savedErr = dup(2)
        let fd = open(logPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        dup2(fd, 1); dup2(fd, 2)

        var cargs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
        cargs.append(nil)
        let code = zsign_run(Int32(args.count), &cargs)
        cargs.forEach { free($0) }

        fflush(stdout); fflush(stderr)
        dup2(savedOut, 1); dup2(savedErr, 2)
        close(savedOut); close(savedErr); close(fd)

        var log = (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? ""
        if !r.password.isEmpty { log = log.replacingOccurrences(of: r.password, with: "••••") }
        log = log.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        let ok = code == 0 && fm.fileExists(atPath: out.path)
        var res = SignResult(ok: ok, log: log.trimmingCharacters(in: .whitespacesAndNewlines), output: ok ? out : nil)
        // zsign prints the final values as ">>> AppName: \tX" etc.
        func value(_ key: String) -> String {
            for line in log.components(separatedBy: "\n").reversed() where line.hasPrefix(">>> \(key):") && !line.contains("->") {
                return line.dropFirst(key.count + 5).trimmingCharacters(in: .whitespaces)
            }
            return ""
        }
        res.appName = value("AppName")
        res.bundleId = value("BundleId")
        res.version = value("Version")
        return res
    }
}

struct AppInfo: Equatable {
    var bundleId = ""
    var name = ""
    var version = ""

    /// Reads bundle ID, display name and version from the IPA's main Info.plist.
    static func read(from ipa: URL) -> AppInfo? {
        var buf: UnsafeMutablePointer<UInt8>?
        var len = 0
        guard ipa_read_info_plist(ipa.path, &buf, &len) == 0, let buf else { return nil }
        let data = Data(bytes: buf, count: len)
        free(buf)
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        func s(_ k: String) -> String { (plist[k] as? String) ?? "" }
        var info = AppInfo()
        info.bundleId = s("CFBundleIdentifier")
        info.name = [s("CFBundleDisplayName"), s("CFBundleName")].first { !$0.isEmpty } ?? ""
        info.version = [s("CFBundleShortVersionString"), s("CFBundleVersion")].first { !$0.isEmpty } ?? ""
        return info
    }
}

enum Keychain {
    private static let account = "p12-password"
    static func save(_ s: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = Data(s.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
    static func load() -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                kSecReturnData as String: true]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    static func clear() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account] as CFDictionary)
    }
}
