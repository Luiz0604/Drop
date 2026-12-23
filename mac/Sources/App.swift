import SwiftUI
import UniformTypeIdentifiers

@main struct DropApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var store = Store.shared
    init() { Language.applyToMenus() }
    var body: some Scene {
        Window("Drop", id: "main") {
            ContentView().id(store.language).environmentObject(store).frame(minWidth: 600, minHeight: 460)
                .containerBackground(.thinMaterial, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(width: 720, height: 600)
        Window(tr("Navegador", "Browser"), id: "browser") {
            BrowserView().id(store.language).environmentObject(store).frame(minWidth: 860, minHeight: 520)
                .containerBackground(.thinMaterial, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 760)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        Settings { SettingsView().id(store.language).environmentObject(store) }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Browser.discardCookieFiles()
        Updater.prepare()
        Task { await Updater.shared.update(automatic: true) }
        // Uso pelo terminal: Drop --add <link> | --browse <página>
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--browse"), i + 1 < a.count { Browser.shared.show(a[i + 1]) }
        if let i = a.firstIndex(of: "--add"), i + 1 < a.count { Store.shared.add(text: a[i + 1]) }
    }
    /// drop://add?url=<link>. Só preenche o campo: uma página não pode iniciar downloads sozinha.
    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls {
            let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems
            if let link = q?.first(where: { $0.name == "url" })?.value, !Engine.links(in: link).isEmpty {
                Store.shared.draft = link
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) { Store.shared.stopAll(); Browser.discardCookieFiles() }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var browser = Browser.shared
    @Environment(\.openWindow) private var openWindow
    @State private var showHistory = false
    @State private var message: String?
    @State private var confirmDuplicate = false
    @State private var dropping = false
    private var hasLink: Bool { !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 18) {
            tabs
            VStack(spacing: 12) {
                linkField
                OptionsBar(options: $store.options)
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
                if !Engine.hasFFmpeg {
                    Label(tr("ffmpeg não encontrado: juntar vídeo com áudio e converter não vai funcionar.", "ffmpeg not found: merging video with audio and converting won't work."),
                          systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 28)
            if showHistory { history } else { queue }
        }
        .padding(.top, 12)
        .ignoresSafeArea(edges: .top)
        .background { Aura().ignoresSafeArea() }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 22).strokeBorder(.indigo, lineWidth: 3).padding(8).ignoresSafeArea()
            }
        }
        .animation(.smooth(duration: 0.3), value: showHistory)
        .animation(.smooth(duration: 0.3), value: store.queue.map(\.id))
        .onChange(of: browser.showRequest, initial: true) { _, n in if n > 0 { openWindow(id: "browser") } }
        .onDrop(of: [.url, .plainText], isTargeted: $dropping, perform: drop)
        .confirmationDialog(tr("Você já baixou este link. Baixar de novo?", "You've already downloaded this link. Download again?"), isPresented: $confirmDuplicate) {
            Button(tr("Baixar de novo", "Download again")) { add() }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        }
    }

    var tabs: some View {
        ZStack {
            Picker(tr("Lista", "List"), selection: $showHistory) {
                Text(tr("Fila", "Queue") + (store.queue.isEmpty ? "" : "  \(store.queue.count)")).tag(false)
                Text(tr("Histórico", "History")).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().tint(.indigo)
            HStack(spacing: 8) {
                Spacer()
                Button { browser.show() } label: { Image(systemName: "globe").frame(width: 18, height: 18) }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .help(tr("Navegador: baixar direto da página", "Browser: download straight from the page")).accessibilityLabel(tr("Abrir navegador", "Open browser"))
                SettingsLink { Image(systemName: "gearshape").frame(width: 18, height: 18) }
                    .buttonStyle(.glass).buttonBorderShape(.circle).help(tr("Ajustes", "Settings")).accessibilityLabel(tr("Ajustes", "Settings"))
            }
        }.padding(.horizontal, 16)
    }

    var linkField: some View {
        HStack(spacing: 10) {
            Image(systemName: "link").foregroundStyle(.secondary)
            TextField(tr("Cole um link de vídeo", "Paste a video link"), text: $store.draft, axis: .vertical)
                .textFieldStyle(.plain).font(.title3).lineLimit(1...4).onSubmit(submit)
            if !hasLink {
                Button(tr("Colar", "Paste")) {
                    if let s = NSPasteboard.general.string(forType: .string) { store.draft = s }
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Button(action: submit) {
                Image(systemName: "arrow.down").font(.title3.weight(.semibold)).frame(width: 26, height: 26)
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(.indigo).disabled(!hasLink)
            .help(tr("Baixar", "Download")).accessibilityLabel(tr("Baixar", "Download"))
        }
        .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 8)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 27))
    }

    @ViewBuilder var queue: some View {
        if store.queue.isEmpty {
            Placeholder(symbol: "drop", title: tr("Nada na fila", "Nothing in the queue"), text: tr("Cole um link ou arraste-o para cá.", "Paste a link or drag it here."))
        } else {
            rows { ForEach(store.queue) { QueueRow(item: $0) } }
        }
    }

    @ViewBuilder var history: some View {
        if store.history.isEmpty {
            Placeholder(symbol: "clock", title: tr("Histórico vazio", "No history yet"), text: tr("O que você baixar aparece aqui.", "What you download shows up here."))
        } else {
            rows {
                ForEach(store.history) { HistoryRow(item: $0) { showHistory = false } }
                Button(tr("Limpar histórico", "Clear history")) { store.clearHistory() }
                    .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).padding(.top, 6)
                    .help(tr("Remove só a lista; os arquivos continuam no disco", "Only clears the list; the files stay on disk"))
            }
        }
    }

    func rows<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView {
            LazyVStack(spacing: 8, content: content).padding(.horizontal, 28).padding(.bottom, 24)
        }.scrollEdgeEffectStyle(.soft, for: .all)
    }

    func submit() {
        guard !Engine.links(in: store.draft).isEmpty else {
            message = tr("Não encontrei nenhum link válido no texto.", "No valid link found in the text.")
            return
        }
        if let issue = store.clipIssue { message = issue; return }
        if store.alreadyDownloaded(store.draft).isEmpty { add() } else { confirmDuplicate = true }
    }
    func add() {
        message = store.add(text: store.draft) == 0 ? tr("Este link já está na fila.", "This link is already in the queue.") : nil
        store.draft = ""; showHistory = false
    }
    func drop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers {
            let take: (String?) -> Void = { s in
                guard let s else { return }
                DispatchQueue.main.async { store.draft = s; submit() }
            }
            if p.canLoadObject(ofClass: URL.self) { _ = p.loadObject(ofClass: URL.self) { u, _ in take(u?.absoluteString) } }
            else { _ = p.loadObject(ofClass: String.self) { s, _ in take(s) } }
        }
        return true
    }
}

/// Luz suave atrás do vidro, para ele ter o que refratar.
struct Aura: View {
    var body: some View {
        GeometryReader { g in
            ZStack {
                Circle().fill(.indigo.opacity(0.30)).frame(width: g.size.width * 0.8)
                    .position(x: g.size.width * 0.18, y: 0)
                Circle().fill(.cyan.opacity(0.20)).frame(width: g.size.width * 0.6)
                    .position(x: g.size.width * 0.85, y: g.size.height * 0.12)
                Circle().fill(.pink.opacity(0.12)).frame(width: g.size.width * 0.6)
                    .position(x: g.size.width * 0.7, y: g.size.height)
            }.blur(radius: 90)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Placeholder: View {
    let symbol: String, title: String, text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 38, weight: .light)).foregroundStyle(.indigo)
            Text(title).font(.title3.weight(.medium))
            Text(text).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 50)
    }
}

/// Fileira que quebra em mais linhas quando falta largura.
struct Flow: Layout {
    var spacing = 8.0
    var centered = true
    private func rows(_ width: Double, _ v: Subviews) -> [(items: [(Int, CGSize)], width: Double, height: Double)] {
        var out: [(items: [(Int, CGSize)], width: Double, height: Double)] = []
        for i in v.indices {
            let s = v[i].sizeThatFits(.unspecified)
            if let l = out.last, l.width + spacing + s.width <= width {
                out[out.count - 1] = (l.items + [(i, s)], l.width + spacing + s.width, max(l.height, s.height))
            } else { out.append(([(i, s)], s.width, s.height)) }
        }
        return out
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: r.map(\.width).max() ?? 0, height: r.map(\.height).reduce(0, +) + spacing * Double(max(r.count - 1, 0)))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for r in rows(b.width + 0.5, subviews) {
            var x = b.minX + (centered ? (b.width - r.width) / 2 : 0)
            for (i, s) in r.items {
                subviews[i].place(at: CGPoint(x: x, y: y + (r.height - s.height) / 2), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += r.height + spacing
        }
    }
}

struct OptionsBar: View {
    @EnvironmentObject var store: Store
    @Binding var options: Options
    var centered = true
    /// Falso depois que o download começou: o arquivo parcial já está na pasta.
    var movable = true
    var body: some View {
        GlassEffectContainer(spacing: 8) {
            Flow(centered: centered) {
                Menu(options.format.label) {
                    Picker(tr("Formato", "Format"), selection: $options.format) {
                        ForEach(OutputFormat.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.inline)
                }.help(tr("Formato", "Format")).accessibilityLabel("\(tr("Formato", "Format")): \(options.format.label)")
                if options.format.isAudio {
                    Menu(audio(options.audioKbps)) {
                        Picker(tr("Qualidade do áudio", "Audio quality"), selection: $options.audioKbps) {
                            ForEach([0, 320, 192, 128], id: \.self) { Text(audio($0)).tag($0) }
                        }.pickerStyle(.inline)
                    }.help(tr("Qualidade do áudio", "Audio quality"))
                } else {
                    Menu(video(options.maxHeight)) {
                        Picker(tr("Qualidade do vídeo", "Video quality"), selection: $options.maxHeight) {
                            ForEach([0, 2160, 1440, 1080, 720, 480, 360], id: \.self) { Text(video($0)).tag($0) }
                        }.pickerStyle(.inline)
                    }.help(tr("Qualidade do vídeo", "Video quality"))
                    subtitles
                }
                if !options.clips { chapters }
                if !options.playlist {
                    chip(tr("Só um trecho", "Just a clip"), "scissors", $options.clipOn)
                        .help(tr("Baixar só uma parte do vídeo", "Download only part of the video"))
                    if options.clipOn { clip }
                }
                chip(tr("Playlist inteira", "Whole playlist"), "list.bullet", $options.playlist)
                if options.playlist {
                    chip(tr("Só os novos", "Only new ones"), "sparkles", $options.newOnly)
                        .help(tr("Pula o que você já baixou desta playlist ou canal com esta opção ligada, mesmo que tenha apagado o arquivo", "Skips what you already downloaded from this playlist or channel with this option on, even if you deleted the file"))
                }
                if movable {
                    destination
                    if options.playlist { names }
                }
            }
        }
        .menuStyle(.button).buttonStyle(.glass).buttonBorderShape(.capsule)
    }

    var subtitles: some View {
        Menu {
            Picker(tr("Legendas", "Subtitles"), selection: $options.subtitleMode) {
                Text(tr("Sem legendas", "No subtitles")).tag(SubtitleMode.none)
                Text(tr("Em arquivo separado (.srt)", "In a separate file (.srt)")).tag(SubtitleMode.file)
                Text(tr("Dentro do vídeo", "Inside the video")).tag(SubtitleMode.embedded)
            }.pickerStyle(.inline)
            if options.subtitleMode != .none {
                Picker(tr("Idioma", "Language"), selection: $options.subtitleLanguages) {
                    Text("\(tr("Padrão", "Default")): \(SubtitleLanguage.name(store.subtitleDefault))").tag("")
                    LanguageChoices(current: options.subtitleLanguages)
                }.pickerStyle(.inline)
            }
        } label: {
            let language = SubtitleLanguage.short(options.subtitleLanguages.isEmpty ? store.subtitleDefault : options.subtitleLanguages)
            switch options.subtitleMode {
            case .none: Text(tr("Sem legendas", "No subtitles"))
            case .file: Text(tr("Legendas .srt: ", ".srt subtitles: ") + language)
            case .embedded: Text(tr("Legendas no vídeo: ", "Embedded subtitles: ") + language)
            }
        }.help(tr("Legendas e idioma", "Subtitles and language"))
    }

    var chapters: some View {
        Menu(options.chapters.short) {
            Picker(tr("Capítulos", "Chapters"), selection: $options.chapters) {
                ForEach(ChapterMode.allCases) { Text($0.label).tag($0) }
            }.pickerStyle(.inline)
        }.help(tr("Capítulos, quando o vídeo tiver", "Chapters, when the video has them"))
    }

    var clip: some View {
        HStack(spacing: 6) {
            TextField("0:00", text: $options.clipFrom).accessibilityLabel(tr("Início do trecho", "Clip start"))
            Text(tr("até", "to")).foregroundStyle(.secondary)
            TextField(tr("fim", "end"), text: $options.clipTo).accessibilityLabel(tr("Fim do trecho", "Clip end"))
        }
        .textFieldStyle(.plain).multilineTextAlignment(.center).monospacedDigit()
        .frame(width: 150, height: 24).padding(.horizontal, 10)
        .glassEffect(options.clip == nil && !(options.clipFrom + options.clipTo).isEmpty ? .regular.tint(.red.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .help(tr("Por exemplo, 10:00 até 15:30. Deixe um dos lados vazio para usar o começo ou o fim do vídeo.", "For example, 10:00 to 15:30. Leave one side empty to use the video's beginning or end."))
    }

    var destination: some View {
        let chosen = options.destination
        let title = options.playlist ? tr("Pasta da playlist", "Playlist folder") : tr("Pasta de destino", "Destination folder")
        return Menu {
            Picker(title, selection: Binding(get: { chosen ?? "" }, set: { options.destination = $0.isEmpty ? nil : $0 })) {
                Text("\(tr("Padrão", "Default")): \(name(store.folder))").tag("")
                ForEach(store.recentFolders + (chosen.map { store.recentFolders.contains($0) ? [] : [$0] } ?? []), id: \.self) { Text(name($0)).tag($0) }
            }.pickerStyle(.inline)
            Button(tr("Escolher outra pasta…", "Choose another folder…")) {
                if let f = Self.askFolder(chosen ?? store.folder) { store.remember(f); options.destination = f }
            }
        } label: { Label(name(chosen ?? store.folder), systemImage: "folder").labelStyle(.titleAndIcon) }
            .help("\(title): \(chosen ?? store.folder)").accessibilityLabel("\(title): \(name(chosen ?? store.folder))")
    }

    var names: some View {
        Menu {
            Picker(tr("Nome dos vídeos", "Video names"), selection: $options.names) {
                ForEach(PlaylistNames.allCases) { Text($0.label).tag($0) }
            }.pickerStyle(.inline)
            Toggle(tr("Criar subpasta com o nome da playlist", "Create a subfolder named after the playlist"), isOn: $options.subfolder)
        } label: { Label(options.names.short, systemImage: "textformat").labelStyle(.titleAndIcon) }
            .help(tr("Como nomear os vídeos da playlist", "How to name the playlist's videos"))
    }

    func name(_ path: String) -> String { FileManager.default.displayName(atPath: path) }
    static func askFolder(_ current: String) -> String? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = URL(fileURLWithPath: current)
        p.prompt = tr("Escolher", "Choose")
        return p.runModal() == .OK ? p.url?.path : nil
    }
    func audio(_ k: Int) -> String { k == 0 ? tr("Qualidade máxima", "Highest quality") : "\(k) kbps" }
    func video(_ h: Int) -> String { h == 0 ? tr("Qualidade máxima", "Highest quality") : tr("Até ", "Up to ") + (h == 2160 ? "4K" : "\(String(h))p") }
    /// Ligado = vidro colorido com visto; desligado = vidro neutro.
    func chip(_ title: String, _ symbol: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Label(title, systemImage: on.wrappedValue ? "checkmark" : symbol)
                .foregroundStyle(on.wrappedValue ? Color.white : Color.primary)
                .padding(.horizontal, 12).frame(height: 24).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(on.wrappedValue ? .regular.tint(.indigo).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }
}

/// Idiomas de legenda para um menu, incluindo um código antigo que não esteja na lista.
struct LanguageChoices: View {
    let current: String
    var body: some View {
        let extra = current.isEmpty || SubtitleLanguage.choices.contains(current) ? [] : [current]
        ForEach(extra + SubtitleLanguage.choices, id: \.self) { Text(SubtitleLanguage.name($0)).tag($0) }
    }
}

struct Thumb: View {
    let item: Item
    var body: some View {
        AsyncImage(url: item.thumbnail.flatMap(URL.init)) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: {
            ZStack {
                Rectangle().fill(.quaternary)
                Image(systemName: item.options.format.isAudio ? "music.note" : "film").foregroundStyle(.secondary)
            }
        }
        .frame(width: 92, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct IconButton: View {
    let name: String, help: String, action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: name).frame(width: 26, height: 26).contentShape(.circle) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(help).accessibilityLabel(help)
    }
}

extension View {
    func card() -> some View {
        padding(10).background(.primary.opacity(0.05), in: .rect(cornerRadius: 18))
    }
}

struct QueueRow: View {
    @EnvironmentObject var store: Store
    let item: Item
    @State private var editing = false
    var active: Bool { item.status == .running || item.status == .processing }
    var body: some View {
        HStack(spacing: 14) {
            Thumb(item: item)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.headline).fontWeight(.medium).lineLimit(1)
                if active || item.status == .paused {
                    if let f = item.fraction { ProgressView(value: f).tint(.indigo) }
                    else if active { ProgressView().progressViewStyle(.linear).tint(.indigo) }
                }
                if item.status == .failed {
                    Text(item.note).font(.caption).foregroundStyle(.red).lineLimit(3).textSelection(.enabled)
                    if item.needsLogin {
                        Menu(tr("Entrar na conta…", "Sign in…")) {
                            Button(tr("Pelo navegador do Drop", "With Drop's browser")) { Browser.shared.show(item.page ?? item.url) }
                            Divider()
                            ForEach(Engine.browsers, id: \.id) { b in Button(tr("Usar login do \(b.name)", "Use \(b.name)'s login")) { store.useLogin(b.id) } }
                        }
                        .menuStyle(.button).buttonStyle(.glass).controlSize(.small).fixedSize()
                        .help(tr("Pelo Drop: entre na conta e clique em Baixar esta página", "In Drop: sign in and click Download this page"))
                    }
                } else {
                    Text(item.note).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                if !active && item.completes == nil {
                    IconButton(name: "slider.horizontal.3", help: tr("Mudar formato, qualidade, legendas e pasta", "Change format, quality, subtitles and folder")) { editing = true }
                        .popover(isPresented: $editing, arrowEdge: .bottom) {
                            OptionsBar(options: Binding(get: { item.options }, set: { store.edit(item.id, $0) }), movable: item.began != true)
                                .frame(width: 440).padding(14)
                        }
                }
                if active || item.status == .waiting { IconButton(name: "pause.fill", help: tr("Pausar", "Pause")) { store.pause(item.id) } }
                if item.status == .paused { IconButton(name: "play.fill", help: tr("Continuar", "Resume")) { store.resume(item.id) } }
                if item.status == .failed { IconButton(name: "arrow.clockwise", help: tr("Tentar de novo", "Try again")) { store.resume(item.id) } }
                IconButton(name: "xmark", help: tr("Remover da fila", "Remove from queue")) { store.remove(item.id) }
            }
        }.card()
    }
}

struct HistoryRow: View {
    @EnvironmentObject var store: Store
    let item: Item
    var queued: () -> Void = {}
    var urls: [URL] { item.files.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) } }
    var body: some View {
        HStack(spacing: 14) {
            Thumb(item: item)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.headline).fontWeight(.medium).lineLimit(1)
                Text([item.site, item.options.format.label, item.added.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Language.locale)),
                      urls.isEmpty && item.nothingNew != true ? tr("arquivo não encontrado", "file not found") : item.remark]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                if item.options.playlist && item.options.newOnly {
                    IconButton(name: "arrow.clockwise", help: tr("Procurar vídeos novos", "Check for new videos")) { store.checkNew(item); queued() }
                }
                if let first = urls.first {
                    IconButton(name: "play.fill", help: tr("Abrir", "Open")) { NSWorkspace.shared.open(first) }
                    IconButton(name: "folder", help: tr("Mostrar no Finder", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                }
                IconButton(name: "xmark", help: tr("Tirar do histórico", "Remove from history")) { store.forget(item.id) }
            }
        }.card()
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var updater = Updater.shared
    var body: some View {
        Form {
            Picker(tr("Idioma do app", "App language"), selection: $store.language) {
                Text("Português").tag("pt")
                Text("English").tag("en")
            }
            LabeledContent(tr("Pasta padrão", "Default folder")) {
                HStack {
                    Text(store.folder).lineLimit(1).truncationMode(.middle)
                    Button(tr("Escolher…", "Choose…")) { if let f = OptionsBar.askFolder(store.folder) { store.folder = f } }
                }
            }
            Picker(tr("Idioma padrão das legendas", "Default subtitle language"), selection: $store.subtitleDefault) {
                LanguageChoices(current: store.subtitleDefault)
            }
            Stepper(tr("Downloads ao mesmo tempo", "Simultaneous downloads") + ": \(store.maxConcurrent)", value: $store.maxConcurrent, in: 1...8)
            Stepper(tr("Partes simultâneas por download", "Simultaneous parts per download") + ": \(store.fragments)", value: $store.fragments, in: 1...16)
            Picker(tr("Limite de velocidade", "Speed limit"), selection: $store.speedLimit) {
                Text(tr("Sem limite", "No limit")).tag(0)
                ForEach([500, 1000, 2000, 5000, 10_000, 20_000], id: \.self) { Text(Engine.size(Double($0) * 1000) + "/s").tag($0) }
            }
            if store.speedLimit > 0 {
                Text(tr("Vale para cada download, a partir do próximo: com \(store.maxConcurrent) ao mesmo tempo, o total pode chegar a \(Engine.size(Double(store.speedLimit * store.maxConcurrent) * 1000))/s. Trechos não seguem o limite.",
                        "Applies to each download, starting with the next one: with \(store.maxConcurrent) at once, the total can reach \(Engine.size(Double(store.speedLimit * store.maxConcurrent) * 1000))/s. Clips don't follow the limit."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker(tr("Usar também o login do", "Also use login from"), selection: $store.browser) {
                Text(tr("Nenhum outro", "No other browser")).tag("")
                ForEach(Engine.browsers, id: \.id) { Text($0.name).tag($0.id) }
            }
            Text(tr("Quando um site exige conta, o Drop usa o login feito no navegador dele. Se escolher outro, os cookies desse navegador são lidos primeiro; o macOS pode pedir autorização.", "When a site requires an account, Drop uses the login from its own browser. If you choose another, that browser's cookies are read first; macOS may ask for permission."))
                .font(.caption).foregroundStyle(.secondary)
            LabeledContent(tr("Navegador do Drop", "Drop's browser")) {
                Button(tr("Sair das contas e limpar dados", "Sign out and clear data")) { Task { await Browser.shared.clearData() } }
            }
            LabeledContent(tr("Motor de download", "Download engine")) {
                VStack(alignment: .trailing, spacing: 6) {
                    HStack {
                        if updater.busy { ProgressView().controlSize(.small) }
                        Picker("", selection: Binding(get: { updater.chosen }, set: updater.choose)) {
                            Text(tr("Sempre a mais nova", "Always the latest") + (updater.chosen.isEmpty ? " (\(updater.version))" : "")).tag("")
                            Divider()
                            ForEach(updater.versions, id: \.self) { v in
                                Text(v == Updater.bundled.version ? v + " (original)" : v).tag(v)
                            }
                        }.labelsHidden().fixedSize()
                        Button(tr("Procurar agora", "Check now")) { Task { await updater.update() } }.disabled(updater.busy)
                    }
                    if !updater.status.isEmpty { Text(updater.status).font(.caption).foregroundStyle(.secondary) }
                }
            }
            Text(tr("O Drop procura um motor (yt-dlp) mais novo toda vez que abre e confere o arquivo oficial antes de instalar. Se um site parar de funcionar depois disso, escolha uma versão anterior.", "Drop looks for a newer engine (yt-dlp) every time it opens and verifies the official file before installing. If a site stops working after that, choose an earlier version."))
                .font(.caption).foregroundStyle(.secondary)
        }.formStyle(.grouped).frame(width: 480)
    }
}
