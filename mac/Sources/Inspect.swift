import AVFoundation
import SwiftUI
import WebKit

/// Um vídeo ou áudio que a página oferece.
struct Media: Identifiable, Equatable {
    let url: String
    var title: String?
    var poster: String?
    var duration: Double?
    var height: Int?
    var bytes: Double?
    var cover: NSImage?
    /// Reconhecido pelo yt-dlp: baixa pela página do vídeo, não pelo arquivo.
    var recognized = false
    /// Página que o yt-dlp não conhece: os arquivos dela já aparecem pela detecção do navegador.
    var generic = false
    var measuring = false
    var unknownSize = false

    var id: String { url }
    var ext: String { URL(string: url)?.pathExtension.lowercased() ?? "" }
    var isStream: Bool { ["m3u8", "mpd"].contains(ext) }
    var isAudio: Bool { ["mp3", "m4a", "aac", "ogg", "flac", "wav"].contains(ext) }
    var name: String { title ?? (url.split(separator: "?").first.map(String.init) ?? url).removingPercentEncode.split(separator: "/").last.map(String.init) ?? url }
    var details: String {
        var p = [recognized ? tr("Vídeo", "Video") : isStream ? "Streaming" : isAudio ? tr("Áudio", "Audio") : ext.isEmpty ? tr("Vídeo", "Video") : ext.uppercased()]
        if let height, height > 0 { p.append("\(String(height))p") }
        if let duration, duration.isFinite, duration > 0 {
            p.append(Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        }
        if let bytes { p.append(Media.size(bytes)) }
        return p.joined(separator: " · ")
    }
    static func size(_ b: Double) -> String { "~" + Engine.size(b) }
}

private extension String { var removingPercentEncode: String { removingPercentEncoding ?? self } }

/// Consulta arquivos e páginas sem baixá-los.
@MainActor enum Inspector {
    struct Failure: Error { let message: String }

    private static func request(_ url: URL, referer: String?) async -> (URLSession, URLRequest) {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        // O próprio sistema envia a cada site só os cookies dele.
        for k in await WKWebsiteDataStore.default().httpCookieStore.allCookies() { c.httpCookieStorage?.setCookie(k) }
        var r = URLRequest(url: url)
        r.setValue(Browser.userAgent, forHTTPHeaderField: "User-Agent")
        if let referer, let u = URL(string: referer), let s = u.scheme, let h = u.host {
            r.setValue("\(s)://\(h)\(u.port.map { ":\($0)" } ?? "")/", forHTTPHeaderField: "Referer")
        }
        return (URLSession(configuration: c), r)
    }

    /// Tipo e tamanho de um arquivo, lendo só o cabeçalho da resposta.
    static func head(_ link: String, referer: String?) async -> (type: String, bytes: Double?)? {
        guard let url = URL(string: link) else { return nil }
        var (session, r) = await request(url, referer: referer)
        defer { session.invalidateAndCancel() }
        r.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        guard let (stream, res) = try? await session.bytes(for: r), let h = res as? HTTPURLResponse else { return nil }
        stream.task.cancel()
        guard (200..<300).contains(h.statusCode) else { return nil }
        let total = h.statusCode == 206
            ? h.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Double($0) }
            : h.expectedContentLength > 0 ? Double(h.expectedContentLength) : nil
        return (h.mimeType ?? "", total)
    }

    static func image(_ link: String, referer: String?) async -> NSImage? {
        guard let url = URL(string: link), ["http", "https"].contains(url.scheme ?? "") else { return nil }
        let (session, r) = await request(url, referer: referer)
        defer { session.invalidateAndCancel() }
        guard let (data, _) = try? await session.data(for: r), data.count < 12_000_000 else { return nil }
        return NSImage(data: data)
    }

    /// Quadro do próprio vídeo, para quando a página não tem capa.
    static func frame(_ link: String) async -> (NSImage?, Double?) {
        guard let url = URL(string: link) else { return (nil, nil) }
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter { matches($0, url) }
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPCookiesKey: cookies, AVURLAssetHTTPUserAgentKey: Browser.userAgent])
        guard let d = try? await asset.load(.duration).seconds, d.isFinite, d > 0 else { return (nil, nil) }
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 320, height: 320)
        g.requestedTimeToleranceBefore = .positiveInfinity; g.requestedTimeToleranceAfter = .positiveInfinity
        let cg = try? await g.image(at: CMTime(seconds: min(d * 0.1, 10), preferredTimescale: 600)).image
        return (cg.map { NSImage(cgImage: $0, size: .zero) }, d)
    }
    private static func matches(_ c: HTTPCookie, _ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !c.isSecure || url.scheme == "https" else { return false }
        let d = c.domain.lowercased()
        return d.hasPrefix(".") ? host == d.dropFirst() || host.hasSuffix(d) : host == d
    }

    /// Pergunta ao yt-dlp o que há no link, com a mesma qualidade que será baixada.
    static func probe(_ link: String, options: Options, referer: String?) async throws -> [Media] {
        let cookies = await Browser.cookieFile(for: [link, referer])
        defer { cookies.map { try? FileManager.default.removeItem(at: $0) } }
        let arguments = Engine.base + ["--no-warnings", "--flat-playlist", "--playlist-end", "200", "-J",
                       options.playlist ? "--yes-playlist" : "--no-playlist"]
            + Engine.selection(options) + Engine.referer(referer)
            + (cookies.map { ["--cookies", $0.path] } ?? []) + ["--", link]
        let data = try await Engine.output(arguments, timeout: 75)
        let lines = data.split(separator: 10)
        guard let json = lines.last(where: { $0.first == UInt8(ascii: "{") }),
              let o = try? JSONSerialization.jsonObject(with: Data(json)) as? [String: Any] else {
            let e = lines.lazy.compactMap { l -> String? in
                if case let .error(m)? = Event.parse(String(decoding: l, as: UTF8.self)) { return Problem(m)?.text(nil) ?? m } else { return nil }
            }.first
            throw Failure(message: e ?? tr("Não consegui analisar esta página.", "Couldn't analyze this page."))
        }
        return parse(o, link: link)
    }

    static func parse(_ o: [String: Any], link: String) -> [Media] {
        let generic = ["Generic", "HTML5MediaEmbed"].contains(o["extractor_key"] as? String ?? "")
        func item(_ e: [String: Any], _ u: String) -> Media { var m = media(e, url: u); m.generic = generic; return m }
        guard o["entries"] != nil else { return [item(o, link)] }
        // Um canal vem dividido em abas, cada uma com sua própria lista.
        func flat(_ o: [String: Any]) -> [[String: Any]] {
            (o["entries"] as? [Any])?.compactMap { $0 as? [String: Any] }.flatMap(flat) ?? [o]
        }
        var seen = Set<String>()
        return flat(o).compactMap { e in
            guard let u = (e["_type"] as? String == "url" ? e["url"] : e["webpage_url"]) as? String,
                  u.hasPrefix("http"), !u.contains("__youtubedl_smuggle"), seen.insert(u).inserted else { return nil }
            return item(e, u)
        }
    }

    private static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    private static func media(_ o: [String: Any], url: String) -> Media {
        let duration = number(o["duration"])
        func size(_ f: [String: Any]) -> Double? {
            number(f["filesize"]) ?? number(f["filesize_approx"])
                ?? number(f["tbr"]).flatMap { t in duration.map { t * $0 * 125 } }
        }
        let parts = (o["requested_formats"] as? [[String: Any]])?.map(size) ?? [size(o)]
        // O áudio separado às vezes não informa tamanho; ele pesa pouco perto do vídeo.
        let known = parts.compactMap { $0 }, enough = parts.first.flatMap { $0 } != nil
        let thumbs = (o["thumbnails"] as? [[String: Any]])?.compactMap { $0["url"] as? String }
        return Media(url: url, title: o["title"] as? String, poster: o["thumbnail"] as? String ?? thumbs?.last,
                     duration: duration, height: number(o["height"]).map { Int($0) },
                     bytes: enough ? known.reduce(0, +) : nil, recognized: true)
    }
}
