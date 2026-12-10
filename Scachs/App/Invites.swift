import SwiftUI
import Security

/// Friends who come with your code, for the rose quartz. There is no account: an install is a random number kept in
/// the keychain, and the server (server/functions) only knows which code each one used. Nothing is sent until you
/// ask for your code or type someone's.
enum Invites {
    static let site = URL(string: "https://scachs.pages.dev")!
    static let codeKey = "inviteCode"

    static var code: String? { UserDefaults.standard.string(forKey: codeKey) }
    static func link(_ code: String) -> URL { site.appending(path: "invita").appending(queryItems: [URLQueryItem(name: "c", value: code)]) }

    /// The code in an invitation link: scachs://invite/CODE.
    static func code(from url: URL) -> String? {
        guard url.scheme == "scachs", url.host() == "invite" else { return nil }
        let code = url.lastPathComponent.uppercased()
        return code.count == 6 ? code : nil
    }

    enum Failure: String, Error {
        case unknown, own = "self", used, offline

        var message: String {
            switch self {
            case .unknown: String(localized: "Aquest codi no existeix")
            case .own: String(localized: "Aquest és el teu propi codi")
            case .used: String(localized: "Ja havies fet servir un codi")
            case .offline: String(localized: "Ara no hi ha manera de connectar")
            }
        }
    }

    private struct Me: Decodable { var code: String; var friends: Int; var invited: Bool }
    private struct Done: Decodable { var ok: Bool }
    private struct Refusal: Decodable { var error: String }

    /// Gets your code, making it the first time, and how many have used it.
    @MainActor static func refresh() async throws {
        let me: Me = try await post("me")
        UserDefaults.standard.set(me.code, forKey: codeKey)
        Progress.shared.setInvites(friends: me.friends, invited: me.invited)
    }

    /// Looks for friends who came since last time. Only someone who asked for a code has anything to ask the server.
    @MainActor static func catchUp() async {
        if code != nil { try? await refresh() }
    }

    @MainActor static func redeem(_ code: String) async throws {
        let _: Done = try await post("redeem", ["code": code.trimmingCharacters(in: .whitespaces).uppercased()])
        Progress.shared.setInvites(invited: true)
        // Using a code leaves a record on the server, so show yours and the way to delete it.
        try? await refresh()
    }

    /// Takes your code and who you came with off the server.
    @MainActor static func forget() async throws {
        let _: Done = try await post("forget")
        UserDefaults.standard.removeObject(forKey: codeKey)
        Progress.shared.forgetInvites()
    }

    private static func post<T: Decodable>(_ route: String, _ fields: [String: String] = [:]) async throws -> T {
        var request = URLRequest(url: site.appending(path: "api/\(route)"), timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode(fields.merging(["install": install]) { $1 })
        guard let (data, response) = try? await URLSession.shared.data(for: request), let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.offline }
        guard status == 200 else {
            throw (try? JSONDecoder().decode(Refusal.self, from: data)).flatMap { Failure(rawValue: $0.error) } ?? .offline
        }
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw Failure.offline }
        return value
    }

    /// Stays through reinstalls, so one phone counts as one friend.
    private static var install: String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.jsolee.scachs.invite", kSecAttrAccount as String: "install"]
        var item: CFTypeRef?
        if SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data, let stored = String(data: data, encoding: .utf8) { return stored }
        let new = UUID().uuidString
        SecItemAdd(query.merging([kSecValueData as String: Data(new.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
        return new
    }
}

/// Under the rose quartz series: your code to send, and the place for a friend's.
struct InviteRow: View {
    @AppStorage(Invites.codeKey) private var code = ""
    @State private var typing = false
    @State private var typed = ""
    @State private var busy = false
    @State private var note: String?
    @State private var forgetting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 18) {
                if code.isEmpty {
                    Button("Aconsegueix el teu codi") { run { try await Invites.refresh() } }
                } else {
                    ShareLink(item: Invites.link(code), message: Text("Juga amb mi a Scachs. El meu codi és \(code).")) {
                        HStack(spacing: 6) { Image(systemName: "square.and.arrow.up"); Text("Convida") }
                    }
                }
                Button("Tinc un codi") { typed = ""; typing = true }
                Spacer(minLength: 0)
            }
            .font(Theme.text(14, .semibold)).foregroundStyle(Mineral.rose.light).frame(minHeight: 44).disabled(busy)
            if !code.isEmpty {
                HStack {
                    Text("El teu codi: \(code)").font(Theme.text(13)).foregroundStyle(Theme.tin).textSelection(.enabled)
                    Spacer()
                    Button("Esborra'l") { forgetting = true }.font(Theme.text(13)).foregroundStyle(Theme.muted).frame(minHeight: 32)
                }
            }
            if let note { Text(verbatim: note).font(Theme.text(13)).foregroundStyle(Theme.muted) }
        }
        .alert("El codi del teu amic", isPresented: $typing) {
            TextField("ABC234", text: $typed).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Fes-lo servir") {
                run {
                    try await Invites.redeem(typed)
                    note = String(localized: "Codi acceptat. El peó de quars rosa és teu.")
                }
            }
            Button("Més tard", role: .cancel) {}
        }
        .confirmationDialog("Vols esborrar el teu codi del servidor? Els amics que ja han vingut es queden comptats aquí.", isPresented: $forgetting, titleVisibility: .visible) {
            Button("Esborra'l", role: .destructive) { run { try await Invites.forget() } }
        }
        .task { if !code.isEmpty { try? await Invites.refresh() } }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true
        note = nil
        Task { @MainActor in
            do { try await work() } catch { note = (error as? Invites.Failure ?? .offline).message }
            busy = false
        }
    }
}
