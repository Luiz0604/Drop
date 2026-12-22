import CryptoKit
import Foundation

/// Motor de download (yt-dlp): o que vem no app ou uma versão oficial baixada depois.
/// A cada abertura procura uma mais nova; as anteriores ficam guardadas e podem ser escolhidas nos Ajustes.
@MainActor final class Updater: ObservableObject {
    static let shared = Updater()
    @Published private(set) var version = Updater.current.version
    @Published private(set) var versions = Updater.available.map(\.version)
    /// Versão fixada pela pessoa; vazio = sempre a mais nova.
    @Published private(set) var chosen = Updater.pinned ?? ""
    @Published var status = ""
    @Published var busy = false

    private struct Failure: LocalizedError { let errorDescription: String? }

    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.drop.app").appendingPathComponent("motor")
    nonisolated private static let prefix = "yt-dlp-"
    nonisolated static var bundled: (path: String, version: String) {
        (Bundle.main.bundlePath + "/Contents/Resources/yt-dlp",
         Bundle.main.object(forInfoDictionaryKey: "DropEngineVersion") as? String ?? "")
    }
    nonisolated private static var installed: [(path: String, version: String)] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(prefix) }.map { (folder.appendingPathComponent($0).path, String($0.dropFirst(prefix.count))) }
            .filter { FileManager.default.isExecutableFile(atPath: $0.0) }
    }
    /// Da mais nova para a mais antiga. As versões são datas (2026.12.12), então a ordem do texto basta.
    nonisolated static var available: [(path: String, version: String)] {
        ([bundled] + installed.filter { $0.version != bundled.version }).sorted { $0.version > $1.version }
    }
    /// A escolha só vale enquanto a versão existir no computador.
    nonisolated static var pinned: String? {
        UserDefaults.standard.string(forKey: "engineVersion").flatMap { v in available.contains { $0.version == v } ? v : nil }
    }
    nonisolated static var current: (path: String, version: String) {
        let all = available, v = pinned
        return all.first { $0.version == v } ?? all[0]
    }
    private func refresh() {
        version = Self.current.version; versions = Self.available.map(\.version); chosen = Self.pinned ?? ""
    }

    /// Quantas versões baixadas ficam guardadas, além da original e da escolhida (cerca de 40 MB cada).
    nonisolated static let kept = 4
    /// Só ao abrir: um download em andamento ainda lê o arquivo do motor antigo.
    nonisolated static func prepare() {
        let d = UserDefaults.standard
        if d.bool(forKey: "originalEngine") { d.set(bundled.version, forKey: "engineVersion") }   // ajuste da versão 1.2
        d.removeObject(forKey: "originalEngine")
        let keep = current.version
        for i in installed.sorted(by: { $0.version > $1.version }).dropFirst(kept) where i.version != keep { try? FileManager.default.removeItem(atPath: i.path) }
    }

    /// Vale para os próximos downloads; os que estão em andamento terminam no motor em que começaram.
    func choose(_ v: String) {
        UserDefaults.standard.set(v, forKey: "engineVersion")
        refresh(); status = ""
    }

    /// `automatic`: na abertura do app. Quem fixou uma versão só é avisado da nova.
    func update(automatic: Bool = false) async {
        guard !busy else { return }
        busy = true; status = tr("Procurando…", "Checking…")
        defer { busy = false; refresh() }
        do { status = try await install(automatic: automatic) }
        catch is URLError { status = tr("Não consegui falar com o GitHub. O motor atual continua valendo.", "Couldn't reach GitHub. The current engine stays in use.") }
        catch { status = error.localizedDescription }
    }

    private func fetch(_ link: String) async throws -> Data {
        guard let u = URL(string: link), u.scheme == "https" else { throw Failure(errorDescription: tr("Endereço inválido.", "Invalid address.")) }
        let (d, r) = try await URLSession.shared.data(from: u)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(errorDescription: tr("O GitHub não respondeu como esperado. Tente mais tarde.", "GitHub didn't respond as expected. Try again later.")) }
        return d
    }

    private func install(automatic: Bool) async throws -> String {
        let release = try JSONSerialization.jsonObject(with: await fetch("https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")) as? [String: Any]
        guard let tag = release?["tag_name"] as? String, tag.allSatisfy({ $0.isNumber || $0 == "." }) else {
            throw Failure(errorDescription: tr("Não entendi a resposta do GitHub.", "Couldn't understand GitHub's response."))
        }
        guard tag > Self.available[0].version else {
            let newest = Self.available[0].version
            return Self.current.version == newest ? tr("Você já tem a versão mais nova.", "You already have the latest version.")
                : tr("A versão mais nova (\(newest)) já está na lista.", "The latest version (\(newest)) is already in the list.")
        }
        if automatic, Self.pinned != nil {
            return tr("Saiu a versão \(tag). Para instalar, clique em Procurar agora.", "Version \(tag) is out. Click Check now to install it.")
        }
        status = tr("Baixando \(tag)…", "Downloading \(tag)…")
        let base = "https://github.com/yt-dlp/yt-dlp/releases/download/\(tag)/"
        let sums = String(decoding: try await fetch(base + "SHA2-256SUMS"), as: UTF8.self)
        let binary = try await fetch(base + "yt-dlp_macos")
        try await Self.place(binary, sums: sums, tag: tag)
        // Quem clicou para atualizar quer a nova. Na abertura, uma versão fixada durante o download continua valendo.
        if !automatic { UserDefaults.standard.removeObject(forKey: "engineVersion") }
        return tr("Atualizado para \(tag).", "Updated to \(tag).")
    }

    /// Só instala se a soma oficial bater e o programa abrir informando a versão esperada.
    nonisolated static func place(_ binary: Data, sums: String, tag: String) async throws {
        let hash = SHA256.hash(data: binary).map { String(format: "%02x", $0) }.joined()
        guard sums.split(separator: "\n").contains(where: { $0.split(separator: " ").map(String.init) == [hash, "yt-dlp_macos"] }) else {
            throw Failure(errorDescription: tr("O arquivo baixado não confere com o oficial. Nada foi alterado.", "The downloaded file doesn't match the official one. Nothing was changed."))
        }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let temp = folder.appendingPathComponent("baixando"), final = folder.appendingPathComponent(prefix + tag)
        try? fm.removeItem(at: temp)
        defer { try? fm.removeItem(at: temp) }
        try binary.write(to: temp)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp.path)
        let p = Process(), out = Pipe()
        p.executableURL = temp; p.arguments = ["--ignore-config", "--version"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        let ended = try p.begin()
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ended.wait()
        guard said.trimmingCharacters(in: .whitespacesAndNewlines) == tag else {
            throw Failure(errorDescription: tr("A versão nova não abriu neste Mac. Nada foi alterado.", "The new version didn't open on this Mac. Nothing was changed."))
        }
        try? fm.removeItem(at: final)
        try fm.moveItem(at: temp, to: final)
    }
}
