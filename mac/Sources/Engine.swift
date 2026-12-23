import AppKit
import CryptoKit
import Foundation
@preconcurrency import UserNotifications

enum OutputFormat: String, Codable, CaseIterable, Identifiable {
    case mp4, best, mp3, m4a
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mp4: tr("MP4 (compatível)", "MP4 (compatible)")
        case .best: tr("Melhor qualidade", "Best quality")
        case .mp3: tr("Só áudio (MP3)", "Audio only (MP3)")
        case .m4a: tr("Só áudio (M4A)", "Audio only (M4A)")
        }
    }
    var isAudio: Bool { self == .mp3 || self == .m4a }
}

enum SubtitleMode: Hashable { case none, file, embedded }

/// Como nomear os vídeos de uma playlist.
enum PlaylistNames: String, Codable, CaseIterable, Identifiable {
    case number, playlist, both, title
    var id: String { rawValue }
    var label: String {
        switch self {
        case .number: tr("01 - Nome do vídeo", "01 - Video name")
        case .playlist: tr("Nome da playlist - Nome do vídeo", "Playlist name - Video name")
        case .both: tr("Nome da playlist - 01 - Nome do vídeo", "Playlist name - 01 - Video name")
        case .title: tr("Só o nome do vídeo", "Video name only")
        }
    }
    var short: String {
        switch self {
        case .number: tr("01 - Vídeo", "01 - Video")
        case .playlist: tr("Playlist - Vídeo", "Playlist - Video")
        case .both: tr("Playlist - 01 - Vídeo", "Playlist - 01 - Video")
        case .title: tr("Só o nome", "Name only")
        }
    }
}

/// O que fazer com os capítulos que o vídeo já traz.
enum ChapterMode: String, Codable, CaseIterable, Identifiable {
    case keep, none, split
    var id: String { rawValue }
    var label: String {
        switch self {
        case .keep: tr("Manter dentro do arquivo", "Keep inside the file")
        case .none: tr("Sem capítulos", "No chapters")
        case .split: tr("Separar também em um arquivo por capítulo", "Also split into one file per chapter")
        }
    }
    var short: String {
        switch self {
        case .keep: tr("Com capítulos", "With chapters")
        case .none: tr("Sem capítulos", "No chapters")
        case .split: tr("Um arquivo por capítulo", "One file per chapter")
        }
    }
}

/// Trecho de um vídeo, em segundos.
struct Clip: Equatable {
    var start: Double, end: Double?   // nil = até o fim

    /// "1:02:03", "10:30" ou "90".
    static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for (i, p) in parts.enumerated() {
            guard p.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let v = Double(p), i == 0 || v < 60 else { return nil }
            total = total * 60 + v
        }
        return total
    }
    init?(_ from: String, _ to: String) {
        func blank(_ t: String) -> Bool { t.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !(blank(from) && blank(to)), let start = blank(from) ? 0 : Self.seconds(from) else { return nil }
        self.start = start
        if !blank(to) {
            guard let e = Self.seconds(to), e > start else { return nil }
            end = e
        }
    }
    static func number(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    /// "10m00s-15m30s": serve para mostrar e para o nome do arquivo.
    var label: String {
        func clock(_ v: Double) -> String {
            let whole = Int(v), h = whole / 3600, m = whole % 3600 / 60, s = v - Double(whole - whole % 60)
            let text = Self.number((s * 100).rounded() / 100)
            return (h > 0 ? "\(h)h" : "") + (h > 0 && m < 10 ? "0" : "") + "\(m)m" + (s < 10 ? "0" : "") + text + "s"
        }
        return clock(start) + "-" + (end.map(clock) ?? tr("fim", "end"))
    }
}

struct Options: Codable, Equatable {
    var format: OutputFormat = .mp4
    var maxHeight = 1080          // 0 = sem limite
    var audioKbps = 0             // 0 = melhor possível
    var subtitles = false
    var subtitleLanguages = ""    // vazio = o idioma padrão dos Ajustes
    var playlist = false
    // Opcionais: ajustes salvos por versões antigas não têm estes campos.
    var embedSubtitles: Bool?
    var folder: String?           // nil = a pasta padrão dos Ajustes
    var playlistFolder: String?   // playlists lembram a própria pasta
    var playlistNames: PlaylistNames?
    var playlistLoose: Bool?      // sem subpasta com o nome da playlist
    var clipping: Bool?           // baixar só um trecho
    var clipStart: String?, clipEnd: String?   // como a pessoa digitou
    var chapterMode: ChapterMode?
    var onlyNew: Bool?            // playlist: pular o que já foi baixado antes
    var chapters: ChapterMode { get { chapterMode ?? .keep } set { chapterMode = newValue == .keep ? nil : newValue } }
    var newOnly: Bool { get { onlyNew == true } set { onlyNew = newValue ? true : nil } }
    var clipOn: Bool { get { clipping == true } set { clipping = newValue ? true : nil; if !newValue { clipStart = nil; clipEnd = nil } } }
    var clipFrom: String { get { clipStart ?? "" } set { clipStart = newValue } }
    var clipTo: String { get { clipEnd ?? "" } set { clipEnd = newValue } }
    /// Um trecho só faz sentido em um vídeo avulso.
    var clips: Bool { clipOn && !playlist }
    var clip: Clip? { clips ? Clip(clipFrom, clipTo) : nil }
    var destination: String? {
        get { playlist ? playlistFolder : folder }
        set { if playlist { playlistFolder = newValue } else { folder = newValue } }
    }
    var names: PlaylistNames { get { playlistNames ?? .number } set { playlistNames = newValue } }
    var subfolder: Bool { get { playlistLoose != true } set { playlistLoose = !newValue } }
    var subtitleMode: SubtitleMode {
        get { !subtitles ? .none : embedSubtitles == true ? .embedded : .file }
        set { subtitles = newValue != .none; if subtitles { embedSubtitles = newValue == .embedded } }
    }
}

enum Status: String, Codable { case waiting, running, processing, paused, done, failed }

/// Falhas que o app sabe explicar. Guardar o tipo, e não o texto, permite trocar de idioma.
enum Problem: String, Codable {
    case drm, safari, browser, login, busy, unsupported, folder, space, nothing, exit, clip

    init?(_ e: String) {
        if e.contains("DRM") { self = .drm }
        else if e.contains("Operation not permitted") && e.lowercased().contains("cookies") { self = .safari }
        else if e.contains("cookies database") || e.contains("decrypt") { self = .browser }
        else if e.contains("not a bot") || e.contains("--cookies") || e.contains("Sign in") { self = .login }
        else if e.contains("HTTP Error 429") { self = .busy }
        else if e.contains("Unsupported URL") { self = .unsupported }
        else if e.contains("No space left") { self = .space }
        else if e.lowercased().contains("unable to create directory") || e.contains("unable to open for writing") { self = .folder }
        else { return nil }
    }
    var aboutLogin: Bool { self == .login || self == .browser || self == .safari }
    func text(_ detail: String?) -> String {
        switch self {
        case .drm: tr("Este vídeo é protegido por DRM e não pode ser baixado.", "This video is DRM-protected and can't be downloaded.")
        case .safari: tr("O macOS bloqueou a leitura do login do Safari. Libere o Drop em Ajustes do Sistema → Privacidade e Segurança → Acesso Total ao Disco, ou use outro navegador.",
                         "macOS blocked access to your Safari login. Allow Drop in System Settings → Privacy & Security → Full Disk Access, or use another browser.")
        case .browser: tr("Não consegui ler o login do outro navegador. Entre na sua conta pelo navegador do Drop.",
                          "Couldn't read the other browser's login. Sign in with Drop's browser.")
        case .login: tr("O site exige login para este vídeo. Entre na sua conta pelo navegador do Drop ou use o login de outro navegador.",
                        "The site requires you to sign in for this video. Sign in with Drop's browser or use another browser's login.")
        case .busy: tr("O site recusou por excesso de pedidos. Espere alguns minutos e tente de novo.", "The site refused because of too many requests. Wait a few minutes and try again.")
        case .unsupported: tr("Este site ou link não é suportado.", "This site or link isn't supported.")
        case .folder: tr("Não consegui gravar na pasta de destino. Veja se ela ainda existe ou escolha outra.", "Couldn't write to the destination folder. Check that it still exists or choose another.")
        case .space: tr("Não há espaço livre suficiente no disco.", "There isn't enough free disk space.")
        case .clip: tr("Não consegui baixar esse trecho. Veja se o início e o fim estão certos e dentro da duração do vídeo.",
                       "Couldn't download that clip. Check that the start and end are correct and within the video's length.")
        case .nothing: tr("Nenhum vídeo encontrado neste link.", "No video found at this link.")
        case .exit: tr("O download falhou (código \(detail ?? "?")).", "The download failed (code \(detail ?? "?")).")
        }
    }
}

struct Item: Identifiable, Codable {
    var id = UUID()
    var url: String
    var options: Options
    var folder: String
    var title: String
    var thumbnail: String?
    var site: String?
    var status: Status = .waiting
    var fraction: Double?
    var detail = ""
    var files: [String] = []
    var error: String?
    var problem: Problem?
    var someFailed: Bool?
    var began: Bool?            // já há arquivo parcial na pasta de destino
    var heldUntil: Date?        // o site pediu uma pausa
    var noSubtitles: Bool?      // o vídeo não tem legenda no idioma escolhido
    var missingSubtitles: Bool?
    var subtitlesBusy: Bool?    // legenda recusada por excesso de pedidos
    // Nova tentativa automática quando o site pede uma pausa:
    var retryAt: Date?
    var attempts: Int?
    var found: Bool?            // a playlist foi lida e tem vídeos
    var playlistTitle: String?
    var nothingNew: Bool?       // "só os novos": não havia nenhum
    var noChapters: Bool?       // pediu para separar, mas o vídeo não tem capítulos
    var completes: UUID?    // item do histórico que só espera a legenda
    var restart: Bool?      // opções mudaram: não aproveitar o arquivo parcial
    var added = Date()
    // Só para o que veio do navegador do Drop:
    var session: Bool?      // usar o login feito nele
    var page: String?       // página onde a mídia estava
    var name: String?       // título da página, para mídia sem nome próprio
    var refused: Problem?   // por que passou a usar o login do Drop sozinho
    var needsLogin: Bool { status == .failed && (problem?.aboutLogin == true || error?.contains("exige login") == true) }

    var headline: String { plainHeadline + (options.clip.map { " (\($0.label))" } ?? "") }
    private var plainHeadline: String { completes != nil && !title.hasPrefix("Legendas: ") ? tr("Legendas: ", "Subtitles: ") + title : title }
    /// Situação na fila.
    var note: String {
        switch status {
        case .failed: return problem?.text(error) ?? error ?? tr("Falhou", "Failed")
        case .paused: return tr("Pausado", "Paused")
        case .waiting:
            guard let heldUntil, heldUntil > Date() else { return tr("Aguardando", "Waiting") }
            let time = heldUntil.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Language.locale))
            return tr("O site pediu uma pausa. Nova tentativa às \(time)", "The site asked for a break. Trying again at \(time)")
        default: return detail
        }
    }
    /// Ressalva no histórico.
    var remark: String {
        if nothingNew == true { return tr("nada novo desde a última vez", "nothing new since last time") }
        if missingSubtitles == true { return tr("sem alguma legenda: o site recusou", "some subtitles missing: the site refused") }
        if noSubtitles == true {
            return options.playlist ? tr("algum vídeo não tem legenda no idioma escolhido", "some videos have no subtitles in the chosen language")
                : tr("sem legenda no idioma escolhido", "no subtitles in the chosen language")
        }
        if someFailed == true { return tr("alguns itens falharam", "some items failed") }
        if noChapters == true {
            return options.playlist ? tr("algum vídeo não tem capítulos", "some videos have no chapters") : tr("este vídeo não tem capítulos", "this video has no chapters")
        }
        return detail
    }
}

/// Uma linha emitida pelo yt-dlp, no formato que `Engine.arguments` pede.
enum Event: Equatable {
    case meta(title: String, thumbnail: String?, site: String?)
    case progress(done: Double, total: Double?, speed: Double?, eta: Double?)
    case processing
    case file(String)
    case error(String)
    case subtitleFailed(busy: Bool)
    case noSubtitles
    case noChapters

    static func parse(_ line: String) -> Event? {
        if line.hasPrefix("BX_META ") {
            guard let data = line.dropFirst(8).data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return .meta(title: o["title"] as? String ?? tr("Sem título", "Untitled"),
                         thumbnail: o["thumbnail"] as? String, site: o["extractor_key"] as? String)
        }
        if line.hasPrefix("BX_PROG ") {
            let p = line.dropFirst(8).split(separator: "|", omittingEmptySubsequences: false).map { Double($0) }
            guard p.count == 5, let done = p[0] else { return nil }
            return .progress(done: done, total: p[1] ?? p[2], speed: p[3], eta: p[4])
        }
        if line.hasPrefix("BX_POST") { return .processing }
        if line.hasPrefix("BX_FILE ") { return .file(String(line.dropFirst(8))) }
        if line == "BX_SUBS 0" { return .noSubtitles }
        if line == "BX_CAPS 0" { return .noChapters }
        if line.hasPrefix("WARNING: "), line.contains("Unable to download video subtitles") {
            return .subtitleFailed(busy: line.contains("HTTP Error 429"))
        }
        if line.hasPrefix("ERROR: ") { return .error(String(line.dropFirst(7))) }
        return nil
    }
}

enum Engine {
    static var ytdlp: String { Updater.current.path }
    /// Navegadores instalados cujo login o yt-dlp sabe ler.
    static let browsers: [(id: String, name: String)] = [
        ("chrome", "Chrome", "com.google.Chrome"), ("safari", "Safari", "com.apple.Safari"),
        ("firefox", "Firefox", "org.mozilla.firefox"), ("edge", "Edge", "com.microsoft.edgemac"),
        ("brave", "Brave", "com.brave.Browser"),
    ].filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.2) != nil }.map { ($0.0, $0.1) }

    /// As ferramentas que vêm no app têm preferência.
    static let toolDirs = [Bundle.main.bundlePath + "/Contents/Resources", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    static var hasFFmpeg: Bool {
        toolDirs.contains { FileManager.default.isExecutableFile(atPath: $0 + "/ffmpeg") }
    }

    /// O deno é usado quando existe; o QuickJS embutido resolve nos outros computadores.
    static var base: [String] {
        ["--ignore-config", "--js-runtimes", "quickjs:" + Bundle.main.bundlePath + "/Contents/Resources/qjs"]
    }

    static func arguments(item: Item, fragments: Int, browser: String, cookies: String?, listing: Listing? = nil, limit: Int = 0) -> [String] {
        let o = item.options, folder = item.folder, clip = o.clip
        var a = base + ["--newline", "--no-simulate", "--progress", "--continue",
                 "--no-overwrites", "--windows-filenames", "--embed-metadata",
                 // Com limite, uma parte por vez: o motor aplicaria o limite a cada parte.
                 "--concurrent-fragments", String(limit > 0 ? 1 : fragments),
                 "--print", "before_dl:BX_META %(.{title,thumbnail,extractor_key})j",
                 "--print", "after_move:BX_FILE %(filepath)s",
                 "--progress-template",
                 "download:BX_PROG %(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s",
                 "--progress-template", "postprocess:BX_POST",
                 "--paths", folder]
        if limit > 0 { a += ["--limit-rate", String(limit * 1000)] }
        let whole = o.playlist && listing?.single != true
        var output = whole ? playlistOutput(o, listing)
            : ["--output", "\(fileName(item.name) ?? "%(title).180B")\(clip.map { " (\($0.label))" } ?? "") [%(id).40B].%(ext)s"]
        if let clip {
            a += ["--download-sections", "*\(Clip.number(clip.start))-\(clip.end.map(Clip.number) ?? "inf")", "--no-embed-chapters"]
        } else if o.chapters != .keep {
            // Ao separar, as marcas do vídeo inteiro sobrariam erradas em cada parte.
            a += ["--no-embed-chapters"]
            if o.chapters == .split {
                a += ["--split-chapters", "--print", "before_dl:BX_CAPS %(chapters&1|0)s"]
                output += ["--output", "chapter:" + output.last!.dropLast(".%(ext)s".count) + "/%(section_number)02d - %(section_title|\(tr("Capítulo", "Chapter"))).100B.%(ext)s"]
            }
        }
        a += [whole ? "--yes-playlist" : "--no-playlist"] + output
        if whole && o.newOnly { a += ["--download-archive", archive(item, listing)] }
        a += selection(o)
        // Legenda ou capa que falha vira aviso em vez de cancelar o download.
        a += ["--ignore-errors"] + (item.restart == true ? ["--no-continue"] : [])
        if o.subtitles && !o.format.isAudio {
            // "no-keep-subs" apaga o .srt depois de embutir.
            if o.subtitleMode == .embedded { a += ["--embed-subs", "--compat-options", "no-keep-subs"] }
            a += ["--write-subs", "--write-auto-subs",
                  "--sub-langs", SubtitleLanguage.patterns(o.subtitleLanguages.isEmpty ? "pt,en" : o.subtitleLanguages),
                  "--print", "before_dl:BX_SUBS %(requested_subtitles&1|0)s", "--convert-subs", "srt", "--sleep-subtitles", "3"]
            // A legenda vem do vídeo inteiro: sem isto ficaria fora de sincronia com o trecho.
            if let clip {
                a += ["--sub-format", "vtt/best", "--postprocessor-args",
                      "SubtitlesConvertor+ffmpeg_o:-ss \(clip.start)" + (clip.end.map { " -t \($0 - clip.start)" } ?? "")]
            }
            // O WebM não aceita legendas SRT; o MKV aceita.
            if o.subtitleMode == .embedded && o.format == .best { a += ["--merge-output-format", "mkv", "--remux-video", "mkv"] }
        }
        if o.format.isAudio { a += ["--embed-thumbnail", "--convert-thumbnails", "jpg", "--print", "before_dl:\(Keeper.mark)%(filename)s"] }
        a += referer(item.page)
        return a + login(browser, cookies) + ["--", item.url]
    }
    /// Registro do que já foi baixado de uma playlist, por formato: quem já tem os vídeos ainda pode pedir o MP3.
    static func archive(_ item: Item, _ listing: Listing?) -> String {
        let folder = Updater.folder.deletingLastPathComponent().appendingPathComponent("playlists")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = listing?.entries.first.map(\.list).flatMap { $0 == "NA" ? nil : $0 } ?? item.url
        let key = "\(site(item.url) ?? "")|\(list)|\(item.options.format.rawValue)"
        return folder.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".txt").path
    }
    static func login(_ browser: String, _ cookies: String?) -> [String] {
        if let cookies { return ["--cookies", cookies] }
        return browser.isEmpty ? [] : ["--cookies-from-browser", browser]
    }

    /// O que a playlist tem, lido antes de baixar para acertar os nomes.
    struct Listing: Equatable {
        struct Entry: Equatable { var index: Int, list: String, listTitle: String, title: String? }
        var entries: [Entry] = []
        /// O link é de um vídeo só, mesmo com "Playlist inteira" ligado.
        var single: Bool { entries.isEmpty }
        var digits: Int { max(2, String(entries.map(\.index).max() ?? 0).count) }

        static func parse(_ output: String) -> Listing? {
            let rows = output.split(separator: "\n").filter { $0.hasPrefix("{") }
                .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            guard !rows.isEmpty else { return nil }
            return Listing(entries: rows.compactMap { o in
                guard let n = (o["playlist_index"] as? NSNumber)?.intValue else { return nil }
                return Entry(index: n, list: o["playlist_id"] as? String ?? "NA", listTitle: o["playlist_title"] as? String ?? "", title: o["title"] as? String)
            })
        }
        /// Vídeos que ficariam com o nome de outro. Sem título na lista não dá para saber, então entram também.
        func twins(acrossLists: Bool) -> [Entry] {
            var seen = Set<String>()
            return entries.filter { e in
                guard let t = e.title.flatMap(Engine.fileName) else { return true }
                return !seen.insert((acrossLists ? "" : e.listTitle + "/") + t.lowercased()).inserted
            }
        }
    }
    static func listArguments(_ item: Item, browser: String, cookies: String?) -> [String] {
        base + ["--no-warnings", "--ignore-errors", "--flat-playlist", "--yes-playlist", "--print", "%(.{title,playlist_id,playlist_title,playlist_index})j"]
            + referer(item.page) + login(browser, cookies) + ["--", item.url]
    }

    static func playlistOutput(_ o: Options, _ listing: Listing?) -> [String] {
        let list = "%(playlist_title|Playlist).60B - ", number = "%(playlist_index|0)0\(listing?.digits ?? 2)d - "
        let prefix = switch o.names { case .number: number; case .playlist: list; case .both: list + number; case .title: "" }
        var a: [String] = [], twin = ""
        // Sem número, vídeos de nome igual disputariam o mesmo arquivo: os repetidos ganham a posição na playlist.
        let twins = listing?.twins(acrossLists: o.names == .title && !o.subfolder)
        if o.names == .title || o.names == .playlist, twins != [] {
            let which = twins.map { "(?=(?:" + $0.map { NSRegularExpression.escapedPattern(for: "\($0.index)|\($0.list)") }.joined(separator: "|") + ")$)" } ?? ""
            a = ["--parse-metadata", "%(playlist_index)d|%(playlist_id)s:^\(which)(?P<drop_twin>[0-9]+)"]
            twin = "%(drop_twin& [{}]|)s"
        }
        return a + ["--output", (o.subfolder ? "%(playlist_title|Playlist).120B/" : "") + prefix + "%(title).140B" + twin + ".%(ext)s"]
    }

    /// Roda o yt-dlp e devolve tudo que ele escreveu. Cancelar a tarefa encerra o processo.
    static func output(_ arguments: [String], timeout: Double) async throws -> Data {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: ytdlp)
        p.arguments = arguments
        p.environment = environment
        p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
        let limit = Task { try await Task.sleep(for: .seconds(timeout)); p.terminate() }
        defer { limit.cancel() }
        let data = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let ended = try p.begin()
            return await withCheckedContinuation { (k: CheckedContinuation<Data, Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    let d = pipe.fileHandleForReading.readDataToEndOfFile()
                    ended.wait()
                    k.resume(returning: d)
                }
            }
        } onCancel: { if p.isRunning { p.terminate() } }
        try Task.checkCancellation()
        return data
    }

    /// Formato e qualidade escolhidos.
    static func selection(_ o: Options) -> [String] {
        let res = o.maxHeight > 0 ? "res:\(o.maxHeight)" : "res"
        // Alguns sites listam o manifesto (.mpd, .m3u8) como se fosse um vídeo.
        let video = "bv*[ext!~='^(mpd|m3u8)$']+ba[ext!~='^(mpd|m3u8)$']/b[ext!~='^(mpd|m3u8)$']"
        switch o.format {
        case .mp4: return ["-f", video, "-S", "vcodec:h264,vext:mp4,\(res),acodec:aac", "--merge-output-format", "mp4", "--remux-video", "mp4"]
        case .best: return ["-f", video, "-S", res]
        case .mp3, .m4a: return ["-f", "ba[ext!~='^(mpd|m3u8)$']/b[height<=720][ext!~='^(mpd|m3u8)$']/b[ext!~='^(mpd|m3u8)$']", "-x", "--audio-format", o.format.rawValue, "--audio-quality", o.audioKbps > 0 ? "\(o.audioKbps)K" : "0"]
        }
    }
    static func referer(_ page: String?) -> [String] {
        guard let u = page.flatMap(URL.init), let scheme = u.scheme, let host = u.host else { return [] }
        return ["--add-headers", "Referer:\(scheme)://\(host)\(u.port.map { ":\($0)" } ?? "")/"]
    }
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = toolDirs.joined(separator: ":")
        env["PYTHONIOENCODING"] = "utf-8"
        return env
    }

    /// Domínio principal de um link: cookies e pausas valem para o site todo.
    static func site(_ link: String?) -> String? {
        guard var host = link.flatMap(URL.init)?.host?.lowercased() else { return nil }
        if host.allSatisfy({ $0.isNumber || $0 == "." }) || host.contains(":") { return host }
        host = ["youtu.be": "youtube.com", "www.youtube-nocookie.com": "youtube.com", "fb.watch": "facebook.com",
                "twitter.com": "x.com", "www.twitter.com": "x.com", "redd.it": "reddit.com", "v.redd.it": "reddit.com"][host] ?? host
        let p = host.split(separator: ".")
        // Terminações de dois níveis, como com.br e co.uk.
        let double = p.count > 2 && p.last!.count == 2
            && ["com", "co", "net", "org", "gov", "edu", "ac", "art", "blog", "tv", "ne", "or", "go"].contains(p[p.count - 2])
        return p.suffix(double ? 3 : 2).joined(separator: ".")
    }

    /// Título da página como parte fixa do modelo de nome do yt-dlp.
    static func fileName(_ name: String?) -> String? {
        let clean = (name ?? "").components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters))
            .joined(separator: " ").trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return clean.isEmpty ? nil : String(clean.prefix(80)).replacingOccurrences(of: "%", with: "%%")
    }

    /// Links http(s) de um texto qualquer, sem repetição e na ordem.
    static func links(in text: String) -> [String] {
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var seen = Set<String>()
        return d.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            guard let u = $0.url, ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
            return seen.insert(u.absoluteString).inserted ? u.absoluteString : nil
        }
    }

    static func size(_ b: Double) -> String {
        Int64(b).formatted(ByteCountFormatStyle(style: .file, spellsOutZero: false, locale: Language.locale))
    }
    static func describe(done: Double, total: Double?, speed: Double?, eta: Double?) -> String {
        func size(_ b: Double) -> String { Engine.size(b) }
        var parts = [total.map { "\(size(done)) \(tr("de", "of")) \(size($0))" } ?? size(done)]
        if let speed { parts.append(size(speed) + "/s") }
        if let eta, eta > 0 {
            let s = Int(eta)
            let t = s >= 3600 ? "\(s / 3600)h\(s % 3600 / 60)min" : s >= 60 ? "\(s / 60)min" : "\(s)s"
            parts.append(tr("faltam \(t)", "\(t) left"))
        }
        return parts.joined(separator: " · ")
    }
}

extension Process {
    /// Inicia e devolve quem espera o fim. O waitUntilExit do sistema às vezes perde o aviso de término fora da
    /// thread principal e nunca volta.
    func begin() throws -> DispatchSemaphore {
        let ended = DispatchSemaphore(value: 0)
        terminationHandler = { _ in ended.signal() }
        try run()
        return ended
    }
}

/// Ao extrair o áudio, o motor aproveita um vídeo de mesmo nome que já esteja na pasta e depois o apaga.
/// Guarda um segundo nome para esse arquivo e o devolve no fim. Usado só pela thread que lê a saída.
final class Keeper {
    static let mark = "BX_SRC "
    private var pending = Data(), kept: [(original: URL, copy: URL)] = []

    func read(_ data: Data) {
        pending.append(data)
        while let nl = pending.firstIndex(of: 10) {
            let line = String(decoding: pending[pending.startIndex..<nl], as: UTF8.self)
            pending.removeSubrange(pending.startIndex...nl)
            if line.hasPrefix(Self.mark) { keep(URL(fileURLWithPath: String(line.dropFirst(Self.mark.count)))) }
        }
    }
    private func keep(_ file: URL) {
        let fm = FileManager.default, copy = file.deletingLastPathComponent().appendingPathComponent("." + file.lastPathComponent + ".drop")
        // O app foi fechado no meio da outra vez: o vídeo volta para o lugar.
        if !fm.fileExists(atPath: file.path) { try? fm.moveItem(at: copy, to: file) }
        guard fm.fileExists(atPath: file.path), !kept.contains(where: { $0.original == file }) else { return }
        try? fm.removeItem(at: copy)
        // Discos sem esse recurso (exFAT) ganham uma cópia de verdade.
        do { try fm.linkItem(at: file, to: copy) } catch { try? fm.copyItem(at: file, to: copy) }
        kept.append((file, copy))
    }
    func restore() {
        let fm = FileManager.default
        for k in kept where fm.fileExists(atPath: k.copy.path) {
            if fm.fileExists(atPath: k.original.path) { try? fm.removeItem(at: k.copy) } else { try? fm.moveItem(at: k.copy, to: k.original) }
        }
    }
}

@MainActor final class Store: ObservableObject {
    static let shared = Store()

    @Published var queue: [Item] = []
    @Published var history: [Item] = []
    @Published var draft = ""
    @Published var options: Options { didSet { save(options, "options") } }
    @Published var folder: String { didSet { UserDefaults.standard.set(folder, forKey: "folder") } }
    /// Últimas pastas escolhidas, para não precisar procurar de novo.
    @Published var recentFolders: [String] { didSet { UserDefaults.standard.set(recentFolders, forKey: "recentFolders") } }
    @Published var subtitleDefault: String { didSet { UserDefaults.standard.set(subtitleDefault, forKey: "subtitleDefault") } }
    @Published var language: String {
        didSet {
            UserDefaults.standard.set(language, forKey: "language")
            if !Updater.shared.busy { Updater.shared.status = "" }   // o aviso estava no idioma anterior
            Language.english = language == "en"
            Language.applyToMenus()
        }
    }
    @Published var maxConcurrent: Int { didSet { UserDefaults.standard.set(maxConcurrent, forKey: "concurrent"); pump() } }
    @Published var fragments: Int { didSet { UserDefaults.standard.set(fragments, forKey: "fragments") } }

    /// Limite de velocidade de cada download, em KB/s (0 = sem limite).
    @Published var speedLimit: Int { didSet { UserDefaults.standard.set(speedLimit, forKey: "speedLimit") } }

    /// Outro navegador cujo login é usado primeiro (vazio = nenhum). O do Drop entra sozinho quando este falha ou o site exige conta.
    @Published var browser: String { didSet { UserDefaults.standard.set(browser, forKey: "browser"); unreadable = false } }
    private var unreadable = false   // não deu para ler o login dele: não insistir a cada link
    private var loginSource: String { unreadable ? "" : browser }

    private var processes: [UUID: Process] = [:]
    private var buffers: [UUID: Data] = [:]
    private var cooldown: [String: Date] = [:]   // site → quando pode voltar a pedir
    private var starting: [UUID: Task<Void, Never>] = [:]   // lendo o login ou a playlist antes de iniciar

    private init() {
        let d = UserDefaults.standard
        var saved: Options = Self.load("options") ?? Options()
        // Até a versão 1.1 o idioma padrão ficava junto das opções, em código.
        let old = saved.subtitleLanguages
        subtitleDefault = d.string(forKey: "subtitleDefault") ?? (old.isEmpty || old == "pt.*,en" ? "pt,en" : old)
        if d.string(forKey: "subtitleDefault") == nil { saved.subtitleLanguages = "" }
        options = saved
        language = Language.english ? "en" : "pt"
        recentFolders = d.stringArray(forKey: "recentFolders") ?? []
        folder = d.string(forKey: "folder")
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path
        maxConcurrent = d.object(forKey: "concurrent") as? Int ?? 3
        fragments = d.object(forKey: "fragments") as? Int ?? 4
        speedLimit = d.integer(forKey: "speedLimit")
        browser = d.string(forKey: "browser") ?? ""
        history = Self.load("history") ?? []
        // Downloads interrompidos ao fechar voltam pausados, prontos para continuar.
        queue = (Self.load("queue") ?? [Item]()).map {
            var i = $0
            if i.status != .failed { i.status = .paused }
            i.retryAt = nil; i.heldUntil = nil
            return i
        }
        // Grava já a mudança acima, para ela não se repetir na próxima abertura.
        d.set(subtitleDefault, forKey: "subtitleDefault"); save(options, "options")
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: key)
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func persist() { save(queue, "queue"); save(Array(history.prefix(500)), "history") }

    // MARK: Fila

    /// Troca "padrão" pelo valor de agora: mudar os Ajustes depois não mexe no que já está na fila.
    func resolved(_ o: Options) -> Options {
        var o = o
        if o.subtitleLanguages.isEmpty { o.subtitleLanguages = subtitleDefault }
        o.folder = o.folder ?? folder; o.playlistFolder = o.playlistFolder ?? folder
        if o.playlist { o.clipOn = false } else { o.newOnly = false }
        return o
    }
    /// O que falta para o trecho escolhido valer.
    var clipIssue: String? {
        guard options.clips, options.clip == nil else { return nil }
        return options.clipFrom.isEmpty && options.clipTo.isEmpty ? tr("Preencha o início ou o fim do trecho.", "Fill in the start or end of the clip.")
            : tr("Confira o trecho: use o formato 10:00, com o fim depois do início.", "Check the clip: use the 10:00 format, with the end after the start.")
    }
    func remember(_ folder: String) {
        recentFolders = Array(([folder] + recentFolders.filter { $0 != folder }).prefix(5))
    }

    @discardableResult func add(text: String) -> Int {
        let o = resolved(options)
        let new = Engine.links(in: text).filter { u in !queue.contains { $0.url == u && $0.options == o } }
        queue += new.map { Item(url: $0, options: o, folder: o.destination!, title: $0) }
        options.clipOn = false   // o trecho é de um vídeo só: não pode valer para o próximo link
        persist(); pump()
        return new.count
    }

    func addFromBrowser(_ url: String, page: String?, name: String?, title: String? = nil, thumbnail: String? = nil) {
        var o = resolved(options)
        // Itens avulsos escolhidos com "Playlist inteira" ligado vão para a pasta que a tela mostrava.
        if page != nil || title != nil { o.folder = o.destination; o.playlist = false }
        // Um item que falhou por falta de login é refeito com a sessão do navegador.
        if let i = queue.firstIndex(where: { $0.url == url && ($0.options == o || $0.needsLogin) }) {
            queue[i].session = true
            if queue[i].status == .failed || queue[i].status == .paused { resume(queue[i].id) }
            return
        }
        var item = Item(url: url, options: o, folder: o.destination!, title: (title ?? name).flatMap { $0.isEmpty ? nil : $0 } ?? url)
        item.session = true; item.page = page; item.name = name; item.thumbnail = thumbnail
        queue.append(item)
        persist(); pump()
    }

    /// Procura de novo em uma playlist já baixada e traz só o que entrou depois.
    func checkNew(_ old: Item) {
        guard !queue.contains(where: { $0.url == old.url && $0.options == old.options }) else { return }
        var item = Item(url: old.url, options: old.options, folder: old.folder, title: old.title)
        item.thumbnail = old.thumbnail; item.site = old.site; item.session = old.session; item.page = old.page; item.name = old.name
        queue.append(item)
        persist(); pump()
    }

    func alreadyDownloaded(_ text: String) -> [Item] {
        // Outro trecho ou uma busca por novidades não é repetição.
        if options.clips || options.playlist && options.newOnly { return [] }
        let links = Set(Engine.links(in: text))
        return history.filter { links.contains($0.url) && $0.files.contains { FileManager.default.fileExists(atPath: $0) } }
    }

    func pause(_ id: UUID) {
        update(id) { $0.status = .paused }
        stop(id); persist()
    }
    func resume(_ id: UUID) {
        // Pedido da pessoa vale mais que a espera automática.
        if let s = Engine.site(queue.first(where: { $0.id == id })?.url) {
            cooldown[s] = nil
            for j in queue.indices where queue[j].retryAt == nil && Engine.site(queue[j].url) == s { queue[j].heldUntil = nil }
        }
        if let i = queue.first(where: { $0.id == id }), i.status == .failed, i.refused == .browser || i.refused == .safari {
            // A pessoa pode ter liberado o acesso ao outro navegador.
            unreadable = false; update(id) { $0.session = nil }
        }
        update(id) { $0.status = .waiting; $0.error = nil; $0.problem = nil; $0.retryAt = nil; $0.heldUntil = nil; $0.attempts = nil; $0.refused = nil }
        persist(); pump()
    }
    /// Troca formato, qualidade, legendas ou pasta de um item que ainda não está baixando.
    func edit(_ id: UUID, _ new: Options) {
        let o = resolved(new)
        update(id) { i in
            guard i.status != .running, i.status != .processing, i.options != o else { return }
            // O arquivo parcial é de outro formato: continuar dele estragaria o vídeo.
            if i.options.format != o.format || i.options.maxHeight != o.maxHeight || i.options.clip != o.clip { i.restart = true; i.fraction = nil }
            i.options = o
            // Depois de começar, a pasta fica: o arquivo parcial está nela.
            if i.began != true { i.folder = o.destination! }
        }
        persist()
    }
    /// Passa a usar o login do navegador e refaz tudo que falhou por falta dele.
    func useLogin(_ browser: String) {
        self.browser = browser
        queue.filter(\.needsLogin).forEach { i in update(i.id) { $0.session = nil }; resume(i.id) }
    }
    func remove(_ id: UUID) {
        stop(id); queue.removeAll { $0.id == id }
        persist(); pump()
    }
    func clearHistory() { history = []; persist() }
    func forget(_ id: UUID) { history.removeAll { $0.id == id }; persist() }
    func stopAll() { starting.values.forEach { $0.cancel() }; processes.values.forEach { $0.interrupt() }; persist() }

    private func stop(_ id: UUID) {
        starting[id]?.cancel()
        processes[id]?.interrupt()   // SIGINT: o yt-dlp encerra limpo e mantém o .part
    }
    private func update(_ id: UUID, _ f: (inout Item) -> Void) {
        if let i = queue.firstIndex(where: { $0.id == id }) { f(&queue[i]) }
    }

    /// O mesmo link na mesma pasta usa os mesmos arquivos temporários (MP4 e MP3, por exemplo): um por vez.
    private func twinRunning(_ i: Item) -> Bool {
        queue.contains { $0.id != i.id && $0.url == i.url && $0.folder == i.folder && (processes[$0.id] != nil || starting[$0.id] != nil) }
    }
    private func pump() {
        // Um item retomado espera o processo anterior dele terminar de sair.
        let now = Date()
        while processes.count + starting.count < maxConcurrent,
              let next = queue.first(where: {
                  $0.status == .waiting && processes[$0.id] == nil && starting[$0.id] == nil && $0.retryAt ?? now <= now
                      && Engine.site($0.url).flatMap { cooldown[$0] } ?? now <= now && !twinRunning($0)
              }) {
            start(next)
        }
    }

    static var retryDelays: [TimeInterval] = [5 * 60, 15 * 60, 30 * 60]

    /// Agenda nova tentativa e segura os outros pedidos ao mesmo site até lá. Falso = tentativas esgotadas.
    private func postpone(_ i: Int) -> Bool {
        let n = queue[i].attempts ?? 0
        guard n < Self.retryDelays.count else { return false }
        let wait = Self.retryDelays[n], at = Date().addingTimeInterval(wait)
        queue[i].attempts = n + 1; queue[i].retryAt = at; queue[i].status = .waiting
        queue[i].fraction = nil; queue[i].error = nil; queue[i].problem = nil; queue[i].heldUntil = at
        if let s = Engine.site(queue[i].url) {
            cooldown[s] = max(cooldown[s] ?? at, at)
            for j in queue.indices where queue[j].status == .waiting && Engine.site(queue[j].url) == s { queue[j].heldUntil = at }
        }
        Task { try? await Task.sleep(for: .seconds(wait + 0.5)); pump() }
        return true
    }

    private func start(_ item: Item) {
        // Sem o vídeo no lugar, buscar a legenda baixaria tudo de novo.
        if let done = item.completes, !(history.first { $0.id == done }?.files.contains { FileManager.default.fileExists(atPath: $0) } ?? false) {
            queue.removeAll { $0.id == item.id }; return persist()
        }
        update(item.id) {
            $0.status = .running; $0.detail = item.options.playlist ? tr("Lendo a playlist…", "Reading the playlist…") : tr("Analisando o link…", "Checking the link…")
            $0.fraction = nil; $0.error = nil; $0.problem = nil
            // "Só os novos" não repete o que já baixou antes de uma pausa: a lista continua de onde estava.
            if !$0.options.newOnly { $0.files = [] }
            $0.found = nil; $0.nothingNew = nil; $0.noChapters = nil
            $0.missingSubtitles = nil; $0.subtitlesBusy = nil; $0.noSubtitles = nil; $0.someFailed = nil; $0.heldUntil = nil
        }
        if item.options.clips && item.options.clip == nil {
            update(item.id) { $0.status = .failed; $0.problem = .clip; $0.error = "" }
            return persist()
        }
        guard item.session == true || item.options.playlist else { return launch(item, cookies: nil, listing: nil) }
        starting[item.id] = Task {
            if item.refused == .login, await !Browser.hasLogin(for: [item.url, item.page]) {
                // O site exige conta e ninguém entrou nela pelo Drop: repetir o pedido não adianta.
                starting[item.id] = nil
                if queue.first(where: { $0.id == item.id })?.status == .running {
                    update(item.id) { $0.session = nil; $0.refused = nil; $0.status = .failed; $0.problem = .login; $0.error = "" }
                    notify(tr("Download falhou", "Download failed"), item.title)
                }
                persist(); return pump()
            }
            let file = item.session == true ? await Browser.cookieFile(for: [item.url, item.page]) : nil
            var listing: Engine.Listing?
            if item.options.playlist,
               let out = try? await Engine.output(Engine.listArguments(item, browser: loginSource, cookies: file?.path), timeout: 180) {
                listing = .parse(String(decoding: out, as: UTF8.self))
            }
            let stopped = Task.isCancelled
            starting[item.id] = nil
            // Pode ter sido pausado ou removido enquanto o login ou a playlist era lida.
            if !stopped, queue.first(where: { $0.id == item.id })?.status == .running { launch(item, cookies: file, listing: listing) }
            else { file.map { try? FileManager.default.removeItem(at: $0) }; pump() }
        }
    }

    private func launch(_ item: Item, cookies: URL?, listing: Engine.Listing?) {
        let id = item.id, p = Process(), pipe = Pipe()
        update(id) { $0.found = listing.map { !$0.single }; $0.playlistTitle = listing?.entries.first.flatMap { $0.listTitle.isEmpty ? nil : $0.listTitle } }
        p.executableURL = URL(fileURLWithPath: Engine.ytdlp)
        p.arguments = Engine.arguments(item: item, fragments: fragments, browser: loginSource, cookies: cookies?.path, listing: listing, limit: speedLimit)
        p.environment = Engine.environment
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice

        // Lê até o fim da saída e só então trata o término, para não perder as últimas linhas.
        let ended: DispatchSemaphore
        do { ended = try p.begin() } catch {
            cookies.map { try? FileManager.default.removeItem(at: $0) }
            update(id) { $0.status = .failed; $0.error = error.localizedDescription }
            return
        }
        processes[id] = p
        DispatchQueue.global(qos: .utility).async {
            let h = pipe.fileHandleForReading, keeper = Keeper()
            while case let data = h.availableData, !data.isEmpty {
                keeper.read(data)
                DispatchQueue.main.async { self.receive(data, id) }
            }
            ended.wait()
            keeper.restore()
            cookies.map { try? FileManager.default.removeItem(at: $0) }
            let code = p.terminationStatus
            DispatchQueue.main.async { self.finished(id, code) }
        }
    }

    private func receive(_ data: Data, _ id: UUID) {
        var b = buffers[id, default: Data()]
        b.append(data)
        while let nl = b.firstIndex(of: 10) {
            let line = String(decoding: b[b.startIndex..<nl], as: UTF8.self)
            b.removeSubrange(b.startIndex...nl)
            if let e = Event.parse(line) {
                apply(e, id)
                if case .meta = e { persist() }
            }
        }
        buffers[id] = b
    }

    private func apply(_ e: Event, _ id: UUID) {
        update(id) { i in
            switch e {
            case let .meta(title, thumb, site):
                i.title = i.name.flatMap { $0.isEmpty ? nil : $0 } ?? title; i.thumbnail = thumb ?? i.thumbnail; i.site = site
                if i.options.clips { i.detail = tr("Baixando o trecho…", "Downloading the clip…") }   // sem porcentagem: o motor não informa
            case let .progress(done, total, speed, eta):
                guard i.status == .running || i.status == .processing else { return }
                i.status = .running; i.restart = nil; i.began = true
                i.fraction = total.flatMap { $0 > 0 ? min(done / $0, 1) : nil }
                i.detail = Engine.describe(done: done, total: total, speed: speed, eta: eta)
            case .processing:
                guard i.status == .running else { return }
                i.status = .processing; i.fraction = nil; i.detail = tr("Finalizando arquivo…", "Finishing the file…")
            case let .file(path): if !i.files.contains(path) { i.files.append(path) }
            case let .error(msg): i.error = msg; i.problem = Problem(msg) ?? (i.options.clips && msg.contains("ffmpeg exited") ? .clip : nil)
            case .noChapters: i.noChapters = true
            case .noSubtitles: i.noSubtitles = true
            case let .subtitleFailed(busy):
                i.missingSubtitles = true
                if busy { i.subtitlesBusy = true }
            }
        }
    }

    private func finished(_ id: UUID, _ code: Int32) {
        processes[id] = nil; buffers[id] = nil
        defer { persist(); pump() }
        guard let i = queue.firstIndex(where: { $0.id == id }) else { return }   // removido
        guard queue[i].status == .running || queue[i].status == .processing else { return }   // pausado ou retomado
        let missing = queue[i].missingSubtitles == true
        if let done = queue[i].completes {
            // Segunda passada, só pela legenda: o vídeo já está no histórico.
            if queue[i].subtitlesBusy == true, postpone(i) { return }
            let item = queue.remove(at: i)
            if !missing && !item.files.isEmpty, let h = history.firstIndex(where: { $0.id == done }) {
                history[h].detail = ""; history[h].missingSubtitles = nil
            }
        } else if !queue[i].files.isEmpty {
            var item = queue[i]
            item.status = .done; item.fraction = 1; item.retryAt = nil; item.restart = nil
            item.detail = ""; item.error = nil; item.problem = nil; item.someFailed = code == 0 ? nil : true
            item.title = item.playlistTitle ?? item.title
            history.insert(item, at: 0)
            notify(tr("Download concluído", "Download finished"), item.title)
            if item.subtitlesBusy == true && !item.options.playlist {
                queue[i].id = UUID(); queue[i].completes = item.id; queue[i].attempts = nil
                _ = postpone(i)
            } else { queue.remove(at: i) }
        } else if code == 0, queue[i].error == nil, queue[i].options.newOnly, queue[i].found == true {
            var item = queue.remove(at: i)
            item.status = .done; item.fraction = 1; item.detail = ""; item.nothingNew = true
            item.title = item.playlistTitle ?? item.title
            // Só a última conferência sem novidade fica na lista.
            history.removeAll { $0.nothingNew == true && $0.url == item.url && $0.options == item.options }
            history.insert(item, at: 0)
            notify(tr("Nada novo", "Nothing new"), item.title)
        } else {
            if queue[i].problem == .busy, postpone(i) { return }
            if let p = queue[i].problem, p.aboutLogin, queue[i].session != true {
                // Tenta de novo, uma vez, com o login feito no navegador do Drop.
                if p != .login { unreadable = true }
                queue[i].session = true; queue[i].refused = p
                queue[i].status = .waiting; queue[i].error = nil; queue[i].problem = nil
                return
            }
            // Sem conta no Drop, a saída ainda é liberar o Safari: é isso que a mensagem precisa dizer.
            if queue[i].problem == .login, queue[i].refused == .safari { queue[i].problem = .safari }
            queue[i].status = .failed
            queue[i].fraction = nil
            if queue[i].error == nil { queue[i].problem = code == 0 ? .nothing : .exit; queue[i].error = String(code) }
            notify(tr("Download falhou", "Download failed"), queue[i].title)
        }
    }

    private func notify(_ title: String, _ body: String) {
        guard !NSApp.isActive else { return }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        let n = UNUserNotificationCenter.current()
        n.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            if ok { n.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)) }
        }
    }
}
