import SwiftUI
import PhotosUI

// MARK: - Theme

enum Theme {
    static let bg = Color(red: 0.03, green: 0.04, blue: 0.09)
    static let blue = Color(red: 0.25, green: 0.55, blue: 1.0)
    static let violet = Color(red: 0.55, green: 0.33, blue: 1.0)
    static let pink = Color(red: 1.0, green: 0.35, blue: 0.75)
    static let mint = Color(red: 0.2, green: 0.9, blue: 0.6)
    static let accent = LinearGradient(colors: [blue, violet], startPoint: .leading, endPoint: .trailing)
    static let stroke = LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.03)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
}

enum Slot: String, CaseIterable {
    case ipa, cert, prov
    var ext: String {
        switch self { case .ipa: return "ipa"; case .cert: return "p12"; case .prov: return "mobileprovision" }
    }
    var title: String {
        switch self { case .ipa: return "App"; case .cert: return "Certificate"; case .prov: return "Profile" }
    }
    var hint: String {
        switch self { case .ipa: return "Tap to choose an .ipa"; case .cert: return ".p12"; case .prov: return ".mobileprovision" }
    }
    var icon: String {
        switch self { case .ipa: return "shippingbox.fill"; case .cert: return "key.fill"; case .prov: return "person.text.rectangle.fill" }
    }
    var colors: [Color] {
        switch self {
        case .ipa: return [Theme.blue, Theme.violet]
        case .cert: return [Color.orange, Theme.pink]
        case .prov: return [Theme.mint, Theme.blue]
        }
    }
}

// MARK: - Root view

struct ContentView: View {
    @State private var names: [Slot: String] = [:]
    @State private var password = ""
    @State private var remember = true
    @State private var bundleId = ""
    @State private var name = ""
    @State private var version = ""
    @State private var showOptions = false
    @State private var original = AppInfo()
    @State private var iconItem: PhotosPickerItem?
    @State private var icon: UIImage?
    @State private var signedWith: String?
    @State private var showLog = false
    @State private var busy = false
    @State private var result: SignResult?
    @State private var error: String?
    @ObservedObject private var installer = Installer.shared

    private var hasApp: Bool { names[.ipa] != nil }
    private var hasIdentity: Bool { names[.cert] != nil && names[.prov] != nil }
    private var ready: Bool { hasApp && hasIdentity && !busy }
    private var customKey: String { [bundleId, name, version, icon.map { "\(ObjectIdentifier($0).hashValue)" } ?? "-"].joined(separator: "\u{1}") }
    /// True after a successful sign when something in Customize was edited since.
    private var customChanged: Bool { result?.ok == true && signedWith != nil && signedWith != customKey }
    private var step: Int { result?.ok == true ? 3 : (hasApp && hasIdentity ? 2 : (hasApp || hasIdentity ? 1 : 0)) }

    var body: some View {
        ZStack {
            AuroraBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    header
                    StepBar(step: step)
                    if let e = error { errorBanner(e) }
                    appCard
                    identityCard
                    optionsCard
                    signButton
                    if let r = result { resultCard(r) }
                    Text("Signed on-device · nothing leaves your phone")
                        .font(.caption2).foregroundStyle(.white.opacity(0.35)).padding(.top, 4)
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: restore)
        .onOpenURL { url in
            let ext = url.pathExtension.lowercased()
            guard let slot = Slot.allCases.first(where: { $0.ext == ext }) else {
                error = "Unsupported file: \(url.lastPathComponent)"
                return
            }
            importFile(url, into: slot)
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 54, height: 54)
                    .shadow(color: Theme.violet.opacity(0.6), radius: 16)
                Image(systemName: "signature").font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("IPA Signer").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                Text("Sign any app, right on your iPhone").font(.subheadline).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(.top, 24)
    }

    private var appCard: some View {
        GlassCard {
            SectionLabel(number: 1, title: "Choose app", done: hasApp)
            FileTile(slot: .ipa, name: names[.ipa], large: true) { pick(.ipa) }
        }
    }

    private var identityCard: some View {
        GlassCard {
            SectionLabel(number: 2, title: "Signing identity", done: hasIdentity)
            HStack(spacing: 12) {
                FileTile(slot: .cert, name: names[.cert]) { pick(.cert) }
                FileTile(slot: .prov, name: names[.prov]) { pick(.prov) }
            }
            HStack(spacing: 10) {
                Image(systemName: "lock.fill").foregroundStyle(.white.opacity(0.45))
                SecureField("", text: $password, prompt: Text("Certificate password").foregroundColor(.white.opacity(0.35)))
                    .foregroundStyle(.white)
            }
            .padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08)))

            Toggle(isOn: $remember) {
                Label(hasIdentity ? "Saved on this device" : "Remember on this device",
                      systemImage: hasIdentity && remember ? "checkmark.shield.fill" : "shield")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            .tint(Theme.violet)
        }
    }

    private var optionsCard: some View {
        GlassCard {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { showOptions.toggle() }
            } label: {
                HStack {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Theme.accent)
                    Text("Customize").font(.headline).foregroundStyle(.white)
                    Text("optional").font(.caption).foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .foregroundStyle(.white.opacity(0.5))
                        .rotationEffect(.degrees(showOptions ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showOptions {
                VStack(spacing: 10) {
                    iconRow
                    GlassField(icon: "number", placeholder: "Bundle ID", text: $bundleId)
                    GlassField(icon: "textformat", placeholder: "Display name", text: $name)
                    GlassField(icon: "tag", placeholder: "Version", text: $version)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if customChanged {
                Button(action: sign) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Re-sign with changes").font(.headline)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Theme.accent, in: Capsule())
                    .shadow(color: Theme.violet.opacity(0.5), radius: 12, y: 4)
                }
                .buttonStyle(PressStyle())
                .disabled(!ready)
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: customChanged)
        .onChange(of: iconItem) { item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    if let data, let img = UIImage(data: data) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { icon = img }
                    } else {
                        error = "Couldn't load that image. Try another one."
                    }
                    iconItem = nil
                }
            }
        }
    }

    private var iconRow: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $iconItem, matching: .images) {
                HStack(spacing: 12) {
                    ZStack {
                        if let icon {
                            Image(uiImage: icon).resizable().scaledToFill()
                        } else {
                            Color.white.opacity(0.06)
                            Image(systemName: "photo.badge.plus").font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("App icon").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text(icon == nil ? "Tap to choose from Photos" : "Tap to change")
                            .font(.caption).foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if icon != nil {
                Button {
                    withAnimation { icon = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.4))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08)))
    }

    /// Square, opaque 1024px PNG for zsign's -I option.
    private func iconPNG(_ img: UIImage) -> URL? {
        let side: CGFloat = 1024
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let data = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
            let s = img.size
            let k = max(side / s.width, side / s.height) // aspect-fill, centered
            let w = s.width * k, h = s.height * k
            img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        let url = Signer.inputs.appendingPathComponent("icon.png")
        return (try? data.write(to: url)) != nil ? url : nil
    }

    private var signButton: some View {
        Button(action: sign) {
            HStack(spacing: 10) {
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "wand.and.stars")
                }
                Text(busy ? "Signing…" : "Sign IPA").font(.system(size: 18, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white.opacity(ready || busy ? 1 : 0.4))
            .frame(maxWidth: .infinity).frame(height: 60)
            .background {
                if ready || busy {
                    Capsule().fill(LinearGradient(colors: [Theme.blue, Theme.violet, Theme.pink],
                                                  startPoint: .leading, endPoint: .trailing))
                        .shadow(color: Theme.violet.opacity(0.7), radius: 20, y: 6)
                        .overlay(Shimmer(active: busy).clipShape(Capsule()))
                } else {
                    Capsule().fill(Color.white.opacity(0.07))
                        .overlay(Capsule().stroke(Color.white.opacity(0.08)))
                }
            }
        }
        .buttonStyle(PressStyle())
        .disabled(!ready)
        .animation(.easeInOut(duration: 0.25), value: ready)
    }

    private func resultCard(_ r: SignResult) -> some View {
        GlassCard(glow: r.ok ? Theme.mint : .red) {
            VStack(spacing: 14) {
                ZStack {
                    Circle().fill((r.ok ? Theme.mint : Color.red).opacity(0.18)).frame(width: 74, height: 74)
                    Image(systemName: r.ok ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .font(.system(size: 38)).foregroundStyle(r.ok ? Theme.mint : .red)
                }
                Text(r.ok ? "Signed & ready" : "Signing failed")
                    .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)

                if let url = r.output {
                    Text(url.lastPathComponent).font(.footnote).foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1).truncationMode(.middle)
                    Button {
                        installer.install(ipa: url, bundleId: r.bundleId, name: r.appName, version: r.version)
                    } label: {
                        HStack(spacing: 8) {
                            if installer.active { ProgressView().tint(.black) } else { Image(systemName: "arrow.down.app.fill") }
                            Text(installer.active ? "Installing…" : "Install").font(.headline)
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(Theme.mint, in: Capsule())
                        .shadow(color: Theme.mint.opacity(0.5), radius: 14, y: 4)
                    }
                    .buttonStyle(PressStyle())

                    if !installer.status.isEmpty {
                        Text(installer.status).font(.footnote.weight(.medium))
                            .foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                    }

                    ShareLink(item: url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(Color.white.opacity(0.08), in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.12)))
                    }
                    Text("Also in Files › IPA Signer › Signed").font(.caption).foregroundStyle(.white.opacity(0.4))
                }

                if !r.log.isEmpty {
                    Button {
                        withAnimation { showLog.toggle() }
                    } label: {
                        Label(showLog ? "Hide log" : "Show log", systemImage: "terminal")
                            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                    }
                    if showLog || !r.ok {
                        ScrollView {
                            Text(r.log).font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        }
                        .frame(maxHeight: 220)
                        .padding(12)
                        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .transition(.scale(scale: 0.95).combined(with: .opacity))
    }

    private func errorBanner(_ e: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(e).font(.footnote).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            Button { withAnimation { error = nil } } label: {
                Image(systemName: "xmark").foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(14)
        .background(Color.red.opacity(0.25), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.red.opacity(0.5)))
    }

    // MARK: Logic

    func dest(_ s: Slot) -> URL { Signer.inputs.appendingPathComponent("\(s.rawValue).\(s.ext)") }

    func pick(_ slot: Slot) {
        error = nil
        DocPicker.shared.present { url in importFile(url, into: slot) }
    }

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
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                names[target] = url.lastPathComponent
                result = nil
            }
            UserDefaults.standard.set(url.lastPathComponent, forKey: "name-\(target.rawValue)")
            if target == .ipa {
                UserDefaults.standard.set(url.deletingPathExtension().lastPathComponent, forKey: "ipa-base")
                // Show the app's current bundle ID, name and version, ready to edit
                let info = AppInfo.read(from: d) ?? AppInfo()
                original = info
                bundleId = info.bundleId
                name = info.name
                version = info.version
                icon = nil // a custom icon belongs to the previous app
            }
        } catch {
            self.error = "Couldn't import \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func sign() {
        withAnimation { busy = true; result = nil; showLog = false }
        installer.stop()
        installer.status = ""
        if remember { Keychain.save(password) } else { Keychain.clear() }
        let base = UserDefaults.standard.string(forKey: "ipa-base") ?? "app"
        let ipa = Signer.inputs.appendingPathComponent("\(base).ipa")
        try? FileManager.default.removeItem(at: ipa)
        try? FileManager.default.moveItem(at: dest(.ipa), to: ipa)
        // Only send fields the user actually changed
        func changed(_ v: String, _ orig: String) -> String {
            let t = v.trimmingCharacters(in: .whitespaces)
            return t == orig ? "" : t
        }
        let req = SignRequest(ipa: ipa, p12: dest(.cert), prov: dest(.prov), password: password,
                              bundleId: changed(bundleId, original.bundleId),
                              name: changed(name, original.name),
                              version: changed(version, original.version),
                              icon: icon.flatMap(iconPNG))
        let keep = dest(.ipa)
        let key = customKey
        Task.detached {
            let r = Signer.run(req)
            // Keep the original IPA so it can be re-signed with new settings
            try? FileManager.default.moveItem(at: ipa, to: keep)
            await MainActor.run {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                    result = r
                    busy = false
                    signedWith = key
                }
                UINotificationFeedbackGenerator().notificationOccurred(r.ok ? .success : .error)
                // Go straight to the install prompt once signing succeeds
                if r.ok, let url = r.output {
                    installer.install(ipa: url, bundleId: r.bundleId, name: r.appName, version: r.version)
                }
            }
        }
    }
}

// MARK: - Components

struct AuroraBackground: View {
    @State private var move = false
    var body: some View {
        ZStack {
            Theme.bg
            Circle().fill(Theme.blue).frame(width: 340).blur(radius: 120)
                .offset(x: move ? -120 : -60, y: move ? -320 : -260)
            Circle().fill(Theme.violet).frame(width: 300).blur(radius: 120)
                .offset(x: move ? 150 : 90, y: move ? -120 : -40)
            Circle().fill(Theme.pink.opacity(0.7)).frame(width: 260).blur(radius: 130)
                .offset(x: move ? -80 : 40, y: move ? 360 : 300)
        }
        .opacity(0.55)
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { move = true }
        }
    }
}

struct GlassCard<Content: View>: View {
    var glow: Color? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
            .shadow(color: (glow ?? .black).opacity(glow == nil ? 0.3 : 0.35), radius: glow == nil ? 12 : 24, y: 8)
    }
}

struct SectionLabel: View {
    let number: Int
    let title: String
    let done: Bool
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(done ? AnyShapeStyle(Theme.mint) : AnyShapeStyle(Color.white.opacity(0.1)))
                    .frame(width: 26, height: 26)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.black)
                } else {
                    Text("\(number)").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                }
            }
            Text(title).font(.headline).foregroundStyle(.white)
            Spacer()
        }
    }
}

struct FileTile: View {
    let slot: Slot
    let name: String?
    var large = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if large {
                    HStack(spacing: 14) { badge; text; Spacer(); trailing }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { badge; Spacer(); trailing }
                        text
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(name == nil ? 0.04 : 0.08),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(name == nil ? AnyShapeStyle(Color.white.opacity(0.15))
                                              : AnyShapeStyle(LinearGradient(colors: slot.colors, startPoint: .topLeading, endPoint: .bottomTrailing)),
                                  style: StrokeStyle(lineWidth: name == nil ? 1 : 1.5, dash: name == nil ? [6, 5] : []))
            )
        }
        .buttonStyle(PressStyle())
    }

    private var badge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: slot.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 42, height: 42)
                .shadow(color: slot.colors[0].opacity(0.5), radius: 8)
            Image(systemName: slot.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(slot.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            Text(name ?? slot.hint).font(.caption).foregroundStyle(.white.opacity(name == nil ? 0.4 : 0.65))
                .lineLimit(1).truncationMode(.middle)
        }
    }

    private var trailing: some View {
        Image(systemName: name == nil ? "plus.circle.fill" : "checkmark.circle.fill")
            .font(.system(size: 20))
            .foregroundStyle(name == nil ? Color.white.opacity(0.3) : Theme.mint)
    }
}

struct GlassField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.white.opacity(0.45)).frame(width: 18)
            TextField("", text: $text, prompt: Text(placeholder).foregroundColor(.white.opacity(0.35)))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .foregroundStyle(.white)
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08)))
    }
}

struct StepBar: View {
    let step: Int
    private let labels = ["App", "Identity", "Sign", "Done"]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { i in
                VStack(spacing: 6) {
                    Capsule()
                        .fill(i <= step ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)))
                        .frame(height: 5)
                        .shadow(color: i <= step ? Theme.violet.opacity(0.6) : .clear, radius: 6)
                    Text(labels[i]).font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(i <= step ? 0.85 : 0.35))
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: step)
    }
}

struct Shimmer: View {
    let active: Bool
    @State private var phase: CGFloat = -1
    var body: some View {
        GeometryReader { geo in
            if active {
                LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.4)
                    .offset(x: phase * geo.size.width * 1.4)
                    .onAppear {
                        phase = -0.5
                        withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
                    }
            }
        }
        .allowsHitTesting(false)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
