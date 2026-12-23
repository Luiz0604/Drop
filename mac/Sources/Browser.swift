import SwiftUI
import WebKit

/// Navegador do próprio Drop. Tem sessão separada da dos outros navegadores do Mac.
@MainActor final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    static let shared = Browser()

    @Published var address = ""
    @Published var title = ""
    @Published var media: [Media] = []
    /// O que o yt-dlp reconheceu na página aberta.
    @Published var recognized: [Media] = []
    @Published var analyzing = false
    @Published var analysisError: String?
    /// Sem sons curtos de interface nem o mesmo arquivo servido por endereços diferentes.
    var all: [Media] {
        var seen = Set<String>()
        let recognized = media.isEmpty ? recognized : recognized.filter { !$0.generic }
        return recognized + media.filter { m in
            guard let b = m.bytes else { return true }
            if m.isAudio && b < 60_000 || recognized.contains(where: { $0.bytes == b }) { return false }
            return seen.insert("\(m.name) \(b)").inserted
        }
    }
    @Published var loading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var error: String?
    /// Muda quando alguém pede para mostrar a janela do navegador.
    @Published var showRequest = 0

    /// Identificação usual dos navegadores WebKit, com o nome do Drop no fim.
    private static let product: String = {
        let safari = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] as? String
        return "Version/\(safari ?? "26.0") Safari/605.1.15 Drop/1.0"
    }()
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) " + product

    let web: WKWebView
    private var analysis: Task<Void, Never>?
    private var analyzed = ""
    private var pending = Set<String>()
    private var watchers: [NSKeyValueObservation] = []

    /// Observa o que a página carrega. Roda isolado: a página não vê nem altera este código.
    private static let detector = """
    (() => {
      const re = /\\.(m3u8|mpd|mp4|m4v|webm|mov|mp3|m4a|aac|ogg|flac|wav)$/i;
      let seen = new Map(), page = '';
      const abs = u => { try { return u ? new URL(u, location.href).href : ''; } catch (e) { return ''; } };
      const send = (u, info, force) => {
        const x = abs(u);
        if (!/^https?:/.test(x) || !(force || re.test(new URL(x).pathname))) return;
        const m = Object.assign({url: x}, info), key = JSON.stringify(m);
        if (seen.get(x) === key || (seen.has(x) && !info)) return;
        seen.set(x, key);
        webkit.messageHandlers.media.postMessage(m);
      };
      new PerformanceObserver(l => l.getEntries().forEach(e => send(e.name))).observe({type: 'resource', buffered: true});
      const scan = () => {
        const here = location.href.split('#')[0];
        if (here !== page) { page = here; seen = new Map(); }
        document.querySelectorAll('video, audio').forEach(m => {
          const info = {poster: abs(m.poster), duration: isFinite(m.duration) ? m.duration : 0, height: m.videoHeight || 0};
          if (m.currentSrc) send(m.currentSrc, info, true);
          m.querySelectorAll('source').forEach(s => s.src && s.src !== m.currentSrc && send(s.src, {poster: info.poster}, true));
        });
        document.querySelectorAll('a[href]').forEach(a => {
          if (re.test(a.pathname)) send(a.href, {link: true, poster: abs(a.querySelector('img')?.currentSrc)});
        });
      };
      setInterval(scan, 1500);
      document.addEventListener('play', scan, true);
    })();
    """

    private override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Sem isto, sites como o Google entregam uma página de login simplificada.
        config.applicationNameForUserAgent = Self.product
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        let world = WKContentWorld.world(name: "drop")
        config.userContentController.addUserScript(WKUserScript(source: Self.detector, injectionTime: .atDocumentStart,
                                                                forMainFrameOnly: false, in: world))
        web.configuration.userContentController.add(self, contentWorld: world, name: "media")
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        watchers = [
            web.observe(\.url) { [weak self] w, _ in MainActor.assumeIsolated { self?.urlChanged(w.url) } },
            web.observe(\.title) { [weak self] w, _ in MainActor.assumeIsolated { self?.title = w.title ?? "" } },
            web.observe(\.isLoading) { [weak self] w, _ in MainActor.assumeIsolated { self?.loading = w.isLoading } },
            web.observe(\.canGoBack) { [weak self] w, _ in MainActor.assumeIsolated { self?.canGoBack = w.canGoBack } },
            web.observe(\.canGoForward) { [weak self] w, _ in MainActor.assumeIsolated { self?.canGoForward = w.canGoForward } },
        ]
    }

    private func urlChanged(_ url: URL?) {
        guard let s = url?.absoluteString, s != address else { return }
        // Sites como o YouTube trocam de vídeo sem recarregar a página.
        if s.split(separator: "#").first != address.split(separator: "#").first { reset() }
        address = s
    }

    func show(_ link: String? = nil) {
        if let link { go(link) }
        showRequest += 1
    }

    /// Aceita endereço completo, domínio ou termos de busca.
    func go(_ text: String) {
        guard let url = Self.destination(text) else { return }
        error = nil; reset()
        web.load(URLRequest(url: url))
    }
    static func destination(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil { return u }
        if !t.contains(" "), t.contains("."), let u = URL(string: "https://" + t), u.host != nil { return u }
        var c = URLComponents(string: "https://duckduckgo.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: t)]
        return c.url
    }

    var pageURL: String? {
        guard let u = web.url, ["http", "https"].contains(u.scheme ?? "") else { return nil }
        return u.absoluteString
    }

    func clearData() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        web.reload()
    }

    // MARK: Cookies para o yt-dlp

    private static let cookieDir = FileManager.default.temporaryDirectory.appendingPathComponent("drop-session")

    static func discardCookieFiles() { try? FileManager.default.removeItem(at: cookieDir) }

    private static func cookies(for links: [String?]) async -> [HTTPCookie] {
        let sites = Set(links.compactMap(Engine.site))
        return await WKWebsiteDataStore.default().httpCookieStore.allCookies()
            .filter { Engine.site("https://" + $0.domain.drop { $0 == "." }).map(sites.contains) ?? false }
    }
    /// Há alguma sessão deste site no navegador do Drop?
    static func hasLogin(for links: [String?]) async -> Bool { await !cookies(for: links).isEmpty }

    /// Grava a sessão em um arquivo temporário que só este usuário lê; é apagado quando o download termina.
    /// Leva só os cookies dos sites envolvidos no download.
    static func cookieFile(for links: [String?]) async -> URL? {
        let cookies = await cookies(for: links)
        let lines = cookies.filter { c in ![c.name, c.value, c.domain, c.path].contains { $0.contains { "\t\r\n".contains($0) } } }.map { c in
            [(c.isHTTPOnly ? "#HttpOnly_" : "") + c.domain, c.domain.hasPrefix(".") ? "TRUE" : "FALSE", c.path,
             c.isSecure ? "TRUE" : "FALSE", String(Int(c.expiresDate?.timeIntervalSince1970 ?? 0)), c.name, c.value]
                .joined(separator: "\t")
        }
        let text = "# Netscape HTTP Cookie File\n" + lines.joined(separator: "\n") + "\n"
        let fm = FileManager.default
        try? fm.createDirectory(at: cookieDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = cookieDir.appendingPathComponent(UUID().uuidString)
        return fm.createFile(atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) ? file : nil
    }

    // MARK: WebKit

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let o = message.body as? [String: Any], let s = o["url"] as? String, s.count < 8192, let u = URL(string: s),
              ["http", "https"].contains(u.scheme ?? "") else { return }
        found(s, poster: o["poster"] as? String, duration: o["duration"] as? Double, height: o["height"] as? Int,
              link: o["link"] as? Bool ?? false)
    }

    private func reset() {
        analysis?.cancel(); analysis = nil; analyzed = ""
        media = []; recognized = []; analyzing = false; analysisError = nil; pending = []
    }

    private func found(_ url: String, poster: String? = nil, duration: Double? = nil, height: Int? = nil, link: Bool = false) {
        var m = Media(url: url)
        m.poster = poster.flatMap { $0.isEmpty ? nil : $0 }
        m.duration = duration.flatMap { $0 > 0 ? $0 : nil }
        m.height = height.flatMap { $0 > 0 ? $0 : nil }
        if let i = media.firstIndex(where: { $0.url == url }) {
            let newPoster = media[i].poster == nil && m.poster != nil
            media[i].poster = media[i].poster ?? m.poster
            media[i].duration = m.duration ?? media[i].duration
            media[i].height = m.height ?? media[i].height
            if newPoster { Task { await loadCover(url) } }
            return
        }
        guard media.count + pending.count < 200, pending.insert(url).inserted else { return }
        // Um link só entra na lista depois de confirmado como arquivo de mídia.
        if !link { media.append(m); pending.remove(url) }
        Task {
            let h = await Inspector.head(url, referer: pageURL)
            if link {
                guard pending.remove(url) != nil else { return }   // mudou de página
                guard let h, !h.type.hasPrefix("text/html"), !media.contains(where: { $0.url == url }) else { return }
                media.append(m)
            }
            if !m.isStream { edit(url) { $0.bytes = h?.bytes } }
            await loadCover(url)
        }
    }

    private func edit(_ url: String, _ f: (inout Media) -> Void) {
        if let i = recognized.firstIndex(where: { $0.url == url }) { f(&recognized[i]) }
        else if let i = media.firstIndex(where: { $0.url == url }) { f(&media[i]) }
    }

    private func loadCover(_ url: String) async {
        guard let m = all.first(where: { $0.url == url }), m.cover == nil else { return }
        if let p = m.poster, let image = await Inspector.image(p, referer: pageURL) {
            edit(url) { $0.cover = image }
        } else if !m.recognized, !m.isStream, !m.isAudio {
            let (image, duration) = await Inspector.frame(url)
            edit(url) { $0.cover = $0.cover ?? image; $0.duration = $0.duration ?? duration }
        }
    }

    /// Procura na página aberta os vídeos que o yt-dlp conhece (um vídeo, um canal, uma playlist).
    func analyze(_ options: Options) {
        guard let page = pageURL else { return }
        let key = "\(page) \(options)"
        guard key != analyzed else { return }
        analysis?.cancel()
        analyzed = key; analyzing = true; analysisError = nil; recognized = []
        analysis = Task {
            do {
                let list = try await Inspector.probe(page, options: options, referer: nil)
                guard !Task.isCancelled else { return }
                recognized = list.filter { r in !media.contains { $0.url == r.url } }
                analyzing = false
                await withTaskGroup(of: Void.self) { g in
                    for r in recognized { g.addTask { await self.loadCover(r.url) } }
                }
            } catch {
                guard !Task.isCancelled else { return }
                analyzing = false
                analysisError = (error as? Inspector.Failure)?.message ?? error.localizedDescription
            }
        }
    }
    func retry(_ options: Options) { analyzed = ""; analyze(options) }

    /// Descobre o tamanho de um item sob demanda: cada consulta é um pedido a mais ao site.
    func measure(_ m: Media, _ options: Options) async {
        edit(m.url) { $0.measuring = true }
        var o = options; o.playlist = false
        let r = try? await Inspector.probe(m.url, options: o, referer: m.recognized ? nil : pageURL).first
        edit(m.url) {
            $0.measuring = false
            $0.height = r?.height ?? $0.height; $0.duration = $0.duration ?? r?.duration
            $0.bytes = r?.bytes; $0.unknownSize = r?.bytes == nil; $0.poster = $0.poster ?? r?.poster
        }
        await loadCover(m.url)
    }

    func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { error = nil }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { reset() }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let e = e as NSError
        // 102 = carregamento trocado por download; cancelado = o usuário mudou de página.
        if e.code != NSURLErrorCancelled && e.code != 102 { error = e.localizedDescription }
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if r.canShowMIMEType { return .allow }
        if let u = r.response.url, r.response.mimeType.map({ $0.hasPrefix("video/") || $0.hasPrefix("audio/") || $0.contains("mpegurl") }) == true {
            found(u.absoluteString)
        }
        return .cancel
    }
    /// Links que abririam outra janela seguem na mesma; pop-ups sem clique são ignorados.
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if a.navigationType == .linkActivated { w.load(a.request) }
        return nil
    }
}

struct WebPage: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { Browser.shared.web }
    func updateNSView(_ v: WKWebView, context: Context) {}
}

struct BrowserView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var browser = Browser.shared
    @State private var typed = ""
    @State private var showMedia = false
    @State private var message: String?
    @FocusState private var editing: Bool

    var body: some View {
        VStack(spacing: 0) {
            bar.padding(.leading, 84).padding(.trailing, 14).padding(.vertical, 10)
            ZStack {
                WebPage()
                if browser.address.isEmpty {
                    Placeholder(symbol: "globe", title: tr("Abra a página do vídeo", "Open the video's page"),
                                text: tr("Navegue, dê play, e o Drop lista o que der para baixar.", "Browse, press play, and Drop lists what can be downloaded."))
                        .background(.background)
                }
                if let e = browser.error {
                    Placeholder(symbol: "wifi.exclamationmark", title: tr("Não consegui abrir a página", "Couldn't open the page"), text: e).background(.background)
                }
            }
            tray.padding(.horizontal, 14).padding(.vertical, 10)
        }
        .ignoresSafeArea(edges: .top)
        .background { Aura().ignoresSafeArea() }
        .onAppear { typed = browser.address; if typed.isEmpty { editing = true } }
        .onChange(of: browser.address) { _, a in if !editing { typed = a } }
        .onChange(of: editing) { _, e in if !e { typed = browser.address } }
    }

    var bar: some View {
        HStack(spacing: 8) {
            nav("chevron.left", tr("Voltar", "Back"), browser.canGoBack) { browser.web.goBack() }
            nav("chevron.right", tr("Avançar", "Forward"), browser.canGoForward) { browser.web.goForward() }
            HStack(spacing: 8) {
                Image(systemName: browser.address.hasPrefix("https") ? "lock.fill" : "globe").font(.caption).foregroundStyle(.secondary)
                TextField(tr("Endereço ou busca", "Address or search"), text: $typed).textFieldStyle(.plain).focused($editing)
                    .onSubmit { let t = typed; editing = false; browser.go(t) }
                IconButton(name: browser.loading ? "xmark" : "arrow.clockwise", help: browser.loading ? tr("Parar", "Stop") : tr("Recarregar", "Reload")) {
                    if browser.loading { browser.web.stopLoading() } else { browser.web.reload() }
                }
            }
            .padding(.leading, 14).padding(.trailing, 6).frame(height: 34)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    func nav(_ symbol: String, _ help: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }
            .buttonStyle(.glass).buttonBorderShape(.circle).disabled(!enabled).help(help).accessibilityLabel(help)
    }

    var tray: some View {
        HStack(spacing: 10) {
            OptionsBar(options: $store.options, centered: false).frame(maxWidth: .infinity, alignment: .leading)
            if let message { Text(message).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            Button { showMedia.toggle() } label: {
                Label(browser.all.isEmpty ? tr("Ver vídeos da página", "Show videos on page") : "\(browser.all.count) \(tr("na página", "on page"))",
                      systemImage: "play.rectangle.on.rectangle").monospacedDigit()
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).fixedSize().disabled(browser.address.isEmpty)
            .help(tr("Escolher um ou vários vídeos e áudios desta página", "Choose one or more videos and audio files from this page"))
            .popover(isPresented: $showMedia, arrowEdge: .top) { MediaPicker { done($0) } }
            Button { if store.clipIssue != nil { done(0) } else if let u = browser.pageURL { store.addFromBrowser(u, page: nil, name: nil); store.options.clipOn = false; done(1) } } label: {
                Label(tr("Baixar esta página", "Download this page"), systemImage: "arrow.down")
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(.indigo).fixedSize().disabled(browser.address.isEmpty)
        }
    }

    func done(_ n: Int) {
        showMedia = false
        message = n == 0 ? store.clipIssue : n == 1 ? tr("Adicionado à fila", "Added to queue") : tr("\(n) itens na fila", "\(n) items queued")
        Task { try? await Task.sleep(for: .seconds(3)); message = nil }
    }
}

/// Lista do que dá para baixar da página, com seleção múltipla.
struct MediaPicker: View {
    @EnvironmentObject var store: Store
    @ObservedObject var browser = Browser.shared
    @State private var chosen = Set<String>()
    @State private var search = ""
    @State private var kind = Kind.all
    @State private var length = Length.any
    let done: (Int) -> Void

    enum Kind: CaseIterable {
        case all, video, audio
        var label: String {
            switch self { case .all: tr("Vídeo e áudio", "Video and audio"); case .video: tr("Só vídeo", "Video only"); case .audio: tr("Só áudio", "Audio only") }
        }
    }
    enum Length: CaseIterable {
        case any, short, medium, long
        var label: String {
            switch self {
            case .any: tr("Qualquer duração", "Any length"); case .short: tr("Até 4 min", "Up to 4 min")
            case .medium: tr("De 4 a 20 min", "4 to 20 min"); case .long: tr("Mais de 20 min", "Over 20 min")
            }
        }
        func accepts(_ d: Double?) -> Bool {
            guard self != .any else { return true }
            guard let d else { return false }
            return switch self { case .short: d <= 240; case .medium: d > 240 && d <= 1200; default: d > 1200 }
        }
    }
    var visible: [Media] { Self.filter(browser.all, search, kind, length) }
    static func filter(_ all: [Media], _ search: String, _ kind: Kind, _ length: Length) -> [Media] {
        let words = search.split(separator: " ")
        return all.filter { m in
            (kind == .all || m.isAudio == (kind == .audio)) && length.accepts(m.duration)
                && words.allSatisfy { m.name.localizedStandardContains($0) }
        }
    }

    var picked: [Media] { browser.all.filter { chosen.contains($0.id) } }
    var total: String {
        let known = picked.compactMap(\.bytes)
        guard !known.isEmpty else { return "" }
        return " · " + Media.size(known.reduce(0, +)) + (known.count < picked.count ? tr(" ou mais", " or more") : "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("Nesta página", "On this page")).font(.headline)
                Spacer()
                if !browser.all.isEmpty {
                    // Age só sobre o que a busca mostra; o resto da seleção continua.
                    let ids = visible.map(\.id), full = !ids.isEmpty && chosen.isSuperset(of: ids)
                    Button(full ? tr("Limpar seleção", "Clear selection") : "\(tr("Selecionar", "Select")) \(ids.count)") {
                        if full { chosen.subtract(ids) } else { chosen.formUnion(ids) }
                    }.buttonStyle(.plain).foregroundStyle(.indigo).disabled(ids.isEmpty)
                }
            }.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
            if browser.all.count > 1 { filters.padding(.horizontal, 12).padding(.bottom, 8) }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(visible) { row($0) }
                    if visible.isEmpty && !browser.all.isEmpty {
                        Text(tr("Nada na lista combina com a busca.", "Nothing in the list matches your search.")).foregroundStyle(.secondary).padding(16)
                    }
                    if browser.analyzing {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Procurando vídeos na página…", "Looking for videos on the page…")) }
                            .foregroundStyle(.secondary).padding(12)
                    } else if browser.all.isEmpty {
                        VStack(spacing: 8) {
                            Text(browser.analysisError ?? tr("Nenhum vídeo encontrado. Dê play na página e abra a lista de novo.", "No videos found. Press play on the page and open the list again."))
                                .multilineTextAlignment(.center).foregroundStyle(.secondary)
                            Button(tr("Procurar de novo", "Search again")) { browser.retry(store.options) }.buttonStyle(.glass)
                        }.padding(16)
                    }
                }.padding(.horizontal, 12)
            }
            Button { download() } label: {
                Text(picked.isEmpty ? tr("Escolha o que baixar", "Choose what to download") : "\(tr("Baixar", "Download")) \(picked.count)\(total)")
                    .monospacedDigit().frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.capsule).controlSize(.large).tint(.indigo)
            .disabled(picked.isEmpty).padding(12)
        }
        .frame(width: 480, height: 480)
        .onAppear { browser.analyze(store.options) }
    }

    var filters: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("Buscar pelo título", "Search by title"), text: $search).textFieldStyle(.plain)
                if !search.isEmpty { IconButton(name: "xmark.circle.fill", help: tr("Limpar busca", "Clear search")) { search = "" } }
            }
            .padding(.leading, 12).padding(.trailing, 4).frame(height: 30).background(.primary.opacity(0.07), in: .capsule)
            Menu {
                Picker(tr("Tipo", "Type"), selection: $kind) { ForEach(Kind.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
                Picker(tr("Duração", "Length"), selection: $length) { ForEach(Length.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
            } label: {
                Image(systemName: kind == .all && length == .any ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
            .menuStyle(.button).buttonStyle(.glass).buttonBorderShape(.capsule).fixedSize()
            .help(tr("Filtrar por tipo e duração", "Filter by type and length")).accessibilityLabel(tr("Filtrar", "Filter"))
        }
    }

    func row(_ m: Media) -> some View {
        let on = chosen.contains(m.id)
        return HStack(spacing: 12) {
            Button { if on { chosen.remove(m.id) } else { chosen.insert(m.id) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(on ? Color.indigo : Color.secondary)
                    ZStack {
                        Rectangle().fill(.quaternary)
                        if let c = m.cover { Image(nsImage: c).resizable().aspectRatio(contentMode: .fill) }
                        else { Image(systemName: m.isAudio ? "music.note" : "film").foregroundStyle(.secondary) }
                    }.frame(width: 104, height: 58).clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.name).lineLimit(2).truncationMode(.middle)
                        Text(m.details).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            if m.measuring { ProgressView().controlSize(.small) }
            else if m.unknownSize { Text(tr("Tamanho não informado", "Size not provided")).font(.caption).foregroundStyle(.secondary) }
            else if m.bytes == nil {
                Button(tr("Ver tamanho", "Check size")) { Task { await browser.measure(m, store.options) } }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(.indigo)
            }
        }.card()
    }

    func download() {
        guard store.clipIssue == nil else { return done(0) }
        Self.enqueue(picked, browser: browser, store: store)
        store.options.clipOn = false
        done(picked.count)
    }
    static func enqueue(_ items: [Media], browser: Browser, store: Store) {
        let page = browser.pageURL, several = browser.media.count > 1
        for m in items {
            if m.recognized {
                store.addFromBrowser(m.url, page: nil, name: nil, title: m.name, thumbnail: m.poster)
            } else {
                // O número evita que dois arquivos da mesma página disputem o mesmo nome.
                let n = (browser.media.firstIndex { $0.url == m.url } ?? 0) + 1
                store.addFromBrowser(m.url, page: page, name: several ? "\(browser.title) \(n)" : browser.title, thumbnail: m.poster)
            }
        }
    }
}
