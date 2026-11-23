import SwiftUI

enum Slot: String {
    case ipa, cert, prov
    var ext: String {
        switch self { case .ipa: return "ipa"; case .cert: return "p12"; case .prov: return "mobileprovision" }
    }
    var title: String {
        switch self { case .ipa: return "App"; case .cert: return "Certificate"; case .prov: return "Profile" }
    }
    var hint: String {
        switch self { case .ipa: return "Choose an .ipa"; case .cert: return "Choose a .p12"; case .prov: return "Choose a .mobileprovision" }
    }
    var icon: String {
        switch self { case .ipa: return "app.gift"; case .cert: return "key"; case .prov: return "doc.text" }
    }
}

struct ContentView: View {
    @State private var names: [Slot: String] = [:]
    @State private var password = ""
    @State private var remember = true
    @State private var bundleId = ""
    @State private var name = ""
    @State private var version = ""
    @State private var busy = false
    @State private var result: SignResult?
    @State private var error: String?

    private var ready: Bool { names[.ipa] != nil && names[.cert] != nil && names[.prov] != nil && !busy }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    card("1  App") { fileRow(.ipa) }
                    card("2  Certificate & profile") {
                        fileRow(.cert)
                        fileRow(.prov)
                        SecureField("Certificate password", text: $password)
                            .padding(12)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        Toggle("Remember on this device", isOn: $remember).font(.subheadline)
                        if names[.cert] != nil && names[.prov] != nil {
                            Text("Certificate and profile are saved. Tap a row to replace.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    DisclosureGroup("Optional changes") {
                        VStack(spacing: 10) {
                            field("Bundle ID", $bundleId)
                            field("Display name", $name)
                            field("Version", $version)
                        }.padding(.top, 8)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                    Button(action: sign) {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? "Signing…" : "Sign IPA").bold()
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(!ready)

                    if let r = result { resultView(r) }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("IPA Signer")
            .safeAreaInset(edge: .top) {
                if let e = error {
                    HStack(alignment: .top) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(e).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                        Button { error = nil } label: { Image(systemName: "xmark") }
                    }
                    .foregroundStyle(.white).padding(12)
                    .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }
            }
        }
        .onAppear(perform: restore)
        .onOpenURL { url in
            // Files shared to the app via "Open in" / share sheet
            let ext = url.pathExtension.lowercased()
            guard let slot = [Slot.ipa, .cert, .prov].first(where: { $0.ext == ext }) else {
                error = "Unsupported file: \(url.lastPathComponent)"
                return
            }
            importFile(url, into: slot)
        }
    }

    // MARK: pieces
    func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    func field(_ label: String, _ text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    }

    func fileRow(_ slot: Slot) -> some View {
        Button {
            error = nil
            DocPicker.shared.present { url in importFile(url, into: slot) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: names[slot] == nil ? slot.icon : "checkmark.circle.fill")
                    .foregroundStyle(names[slot] == nil ? Color.secondary : Color.green).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.title).font(.subheadline).foregroundStyle(.secondary)
                    Text(names[slot] ?? slot.hint).lineLimit(1).truncationMode(.middle).foregroundStyle(.primary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    func resultView(_ r: SignResult) -> some View {
        VStack(spacing: 12) {
            if let url = r.output {
                Label("Signed successfully", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green).font(.headline)
                ShareLink(item: url) {
                    Label("Share / Save signed IPA", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
                Text("Also saved in Files > IPA Signer > Signed").font(.footnote).foregroundStyle(.secondary)
            } else {
                Label("Signing failed", systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.headline)
            }
            if !r.log.isEmpty {
                Text(r.log).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: logic
    func dest(_ s: Slot) -> URL { Signer.inputs.appendingPathComponent("\(s.rawValue).\(s.ext)") }

    func restore() {
        for s in [Slot.cert, .prov] where FileManager.default.fileExists(atPath: dest(s).path) {
            names[s] = UserDefaults.standard.string(forKey: "name-\(s.rawValue)") ?? "Saved \(s.title.lowercased())"
        }
        if password.isEmpty { password = Keychain.load() }
    }

    func importFile(_ url: URL, into target: Slot) {
        guard url.pathExtension.lowercased() == target.ext else {
            error = "That was \(url.lastPathComponent). Please choose a .\(target.ext) file."
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let d = dest(target)
        try? FileManager.default.removeItem(at: d)
        do {
            try FileManager.default.copyItem(at: url, to: d)
            names[target] = url.lastPathComponent
            result = nil
            UserDefaults.standard.set(url.lastPathComponent, forKey: "name-\(target.rawValue)")
            if target == .ipa {
                UserDefaults.standard.set(url.deletingPathExtension().lastPathComponent, forKey: "ipa-base")
            }
        } catch {
            self.error = "Couldn't import \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func sign() {
        busy = true
        result = nil
        if remember { Keychain.save(password) } else { Keychain.clear() }
        // zsign names nothing itself, but we name the output after the original IPA
        let base = UserDefaults.standard.string(forKey: "ipa-base") ?? "app"
        let ipa = Signer.inputs.appendingPathComponent("\(base).ipa")
        try? FileManager.default.removeItem(at: ipa)
        try? FileManager.default.moveItem(at: dest(.ipa), to: ipa)
        let req = SignRequest(ipa: ipa, p12: dest(.cert), prov: dest(.prov), password: password,
                              bundleId: bundleId.trimmingCharacters(in: .whitespaces),
                              name: name.trimmingCharacters(in: .whitespaces),
                              version: version.trimmingCharacters(in: .whitespaces))
        Task.detached {
            let r = Signer.run(req)
            try? FileManager.default.removeItem(at: ipa)
            await MainActor.run {
                result = r
                busy = false
                names[.ipa] = nil
            }
        }
    }
}
