using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using static DropApp.Language;

namespace DropApp;

public enum OutputFormat { Mp4, Best, Mp3, M4a }
public enum SubtitleMode { None, File, Embedded }
/// <summary>Como nomear os vídeos de uma playlist: "01 - nome", "playlist - nome", "playlist - 01 - nome" ou só o nome.</summary>
public enum PlaylistNames { Number, Playlist, Both, Title }
/// <summary>O que fazer com os capítulos que o vídeo já traz.</summary>
public enum ChapterMode { Keep, None, Split }
public enum Status { Waiting, Running, Processing, Paused, Done, Failed }

/// <summary>Trecho de um vídeo, em segundos. End nulo = até o fim.</summary>
public sealed record Clip(double Start, double? End)
{
    /// <summary>"1:02:03", "10:30" ou "90".</summary>
    public static double? Seconds(string text)
    {
        var parts = text.Trim().Replace(',', '.').Split(':');
        if (parts.Length > 3) return null;
        var total = 0.0;
        for (var i = 0; i < parts.Length; i++)
        {
            if (!parts[i].All(c => char.IsAsciiDigit(c) || c == '.') || !double.TryParse(parts[i], NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var v) || i > 0 && v >= 60) return null;
            total = total * 60 + v;
        }
        return total;
    }
    public static Clip? Parse(string from, string to)
    {
        bool a = string.IsNullOrWhiteSpace(from), b = string.IsNullOrWhiteSpace(to);
        if (a && b || (a ? 0 : Seconds(from)) is not { } start) return null;
        if (b) return new(start, null);
        return Seconds(to) is { } end && end > start ? new(start, end) : null;
    }
    public static string Number(double v) => v.ToString("0.###", CultureInfo.InvariantCulture);
    /// <summary>"10m00s-15m30s": serve para mostrar e para o nome do arquivo.</summary>
    [JsonIgnore] public string Label
    {
        get
        {
            static string Clock(double v)
            {
                int whole = (int)v, h = whole / 3600, m = whole % 3600 / 60;
                return (h > 0 ? $"{h}h{m:00}" : $"{m}") + "m" + (v - (whole - whole % 60)).ToString("00.##", CultureInfo.InvariantCulture) + "s";
            }
            return Clock(Start) + "-" + (End is { } e ? Clock(e) : Tr("fim", "end"));
        }
    }
}

public sealed record Options
{
    public OutputFormat Format { get; init; } = OutputFormat.Mp4;
    public int MaxHeight { get; init; } = 1080;   // 0 = sem limite
    public int AudioKbps { get; init; }           // 0 = melhor possível
    public SubtitleMode Subtitles { get; init; }
    public string SubtitleLanguages { get; init; } = "";   // vazio = o idioma padrão dos Ajustes
    public bool Playlist { get; init; }
    public string? Folder { get; init; }           // null = a pasta padrão dos Ajustes
    public string? PlaylistFolder { get; init; }   // playlists lembram a própria pasta
    public PlaylistNames Names { get; init; }
    public bool Loose { get; init; }               // sem subpasta com o nome da playlist
    public bool ClipOn { get; init; }              // baixar só um trecho
    public string ClipFrom { get; init; } = "";    // como a pessoa digitou
    public string ClipTo { get; init; } = "";
    public ChapterMode Chapters { get; init; }
    public bool OnlyNew { get; init; }             // playlist: pular o que já foi baixado antes
    /// <summary>Um trecho só faz sentido em um vídeo avulso.</summary>
    [JsonIgnore] public bool Clips => ClipOn && !Playlist;
    [JsonIgnore] public Clip? Clip => Clips ? DropApp.Clip.Parse(ClipFrom, ClipTo) : null;
    public Options NoClip() => this with { ClipOn = false, ClipFrom = "", ClipTo = "" };
    [JsonIgnore] public string? Destination => Playlist ? PlaylistFolder : Folder;
    public Options To(string? folder) => Playlist ? this with { PlaylistFolder = folder } : this with { Folder = folder };
    [JsonIgnore] public bool IsAudio => Format is OutputFormat.Mp3 or OutputFormat.M4a;
}

/// <summary>Falhas que o app sabe explicar. Guardar o tipo, e não o texto, permite trocar de idioma.</summary>
public enum Problem { Drm, Browser, Login, Busy, Unsupported, Folder, Space, Nothing, Exit, Start, Clip }

public static class Problems
{
    public static Problem? Find(string e) =>
        e.Contains("DRM") ? Problem.Drm
        : e.Contains("cookies database") || e.Contains("ecrypt") ? Problem.Browser
        : e.Contains("not a bot") || e.Contains("--cookies") || e.Contains("Sign in") ? Problem.Login
        : e.Contains("HTTP Error 429") ? Problem.Busy
        : e.Contains("Unsupported URL") ? Problem.Unsupported
        : e.Contains("No space left") ? Problem.Space
        : e.Contains("unable to create directory", StringComparison.OrdinalIgnoreCase) || e.Contains("unable to open for writing") ? Problem.Folder : null;

    public static string Text(this Problem p, string? detail) => p switch
    {
        Problem.Drm => Tr("Este vídeo é protegido por DRM e não pode ser baixado.", "This video is DRM-protected and can't be downloaded."),
        Problem.Browser => Tr("Não consegui ler o login do outro navegador. Entre na sua conta pelo navegador do Drop.", "Couldn't read the other browser's login. Sign in with Drop's browser."),
        Problem.Login => Tr("O site exige login para este vídeo. Entre na sua conta pelo navegador do Drop ou use o login de outro navegador.",
            "The site requires you to sign in for this video. Sign in with Drop's browser or use another browser's login."),
        Problem.Busy => Tr("O site recusou por excesso de pedidos. Espere alguns minutos e tente de novo.", "The site refused because of too many requests. Wait a few minutes and try again."),
        Problem.Unsupported => Tr("Este site ou link não é suportado.", "This site or link isn't supported."),
        Problem.Folder => Tr("Não consegui gravar na pasta de destino. Veja se ela ainda existe ou escolha outra.", "Couldn't write to the destination folder. Check that it still exists or choose another."),
        Problem.Space => Tr("Não há espaço livre suficiente no disco.", "There isn't enough free disk space."),
        Problem.Clip => Tr("Não consegui baixar esse trecho. Veja se o início e o fim estão certos e dentro da duração do vídeo.", "Couldn't download that clip. Check that the start and end are correct and within the video's length."),
        Problem.Nothing => Tr("Nenhum vídeo encontrado neste link.", "No video found at this link."),
        Problem.Start => Tr("Não consegui iniciar o download: ", "Couldn't start the download: ") + detail,
        _ => Tr($"O download falhou (código {detail}).", $"The download failed (code {detail})."),
    };
}

public sealed class Item
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Url { get; set; } = "";
    public Options Options { get; set; } = new();
    public string Folder { get; set; } = "";
    public string Title { get; set; } = "";
    public string? Thumbnail { get; set; }
    public string? Site { get; set; }
    public Status Status { get; set; }
    public double? Fraction { get; set; }
    public string Detail { get; set; } = "";
    public List<string> Files { get; set; } = [];
    public string? Error { get; set; }
    public Problem? Problem { get; set; }
    public bool SomeFailed { get; set; }
    public bool Began { get; set; }         // já há arquivo parcial na pasta de destino
    public DateTime? HeldUntil { get; set; } // o site pediu uma pausa
    public bool NoSubtitles { get; set; }   // o vídeo não tem legenda no idioma escolhido
    public DateTime Added { get; set; } = DateTime.Now;
    public bool Session { get; set; }       // usar o login feito no navegador do Drop
    public Problem? Refused { get; set; }  // por que passou a usar o login do Drop sozinho
    public string? Page { get; set; }       // página onde a mídia estava
    public string? Name { get; set; }       // título da página, para mídia sem nome próprio
    public bool MissingSubtitles { get; set; }
    public bool SubtitlesBusy { get; set; } // legenda recusada por excesso de pedidos
    public DateTime? RetryAt { get; set; }
    public int Attempts { get; set; }
    public Guid? Completes { get; set; }    // item do histórico que só espera a legenda
    public bool Found { get; set; }         // a playlist foi lida e tem vídeos
    public string? PlaylistTitle { get; set; }
    public bool NothingNew { get; set; }    // "só os novos": não havia nenhum
    public bool NoChapters { get; set; }    // pediu para separar, mas o vídeo não tem capítulos
    public bool Restart { get; set; }       // opções mudaram: não aproveitar o arquivo parcial
    [JsonIgnore] public bool Active => Status is Status.Running or Status.Processing;
    [JsonIgnore] public bool NeedsLogin => Status == Status.Failed && (Problem is DropApp.Problem.Login or DropApp.Problem.Browser || Error?.Contains("exige login") == true);
    [JsonIgnore] public string Headline => Completes != null && !Title.StartsWith("Legendas: ") ? Tr("Legendas: ", "Subtitles: ") + Title : Options.Clip is { } c ? $"{Title} ({c.Label})" : Title;
    /// <summary>Situação na fila.</summary>
    [JsonIgnore] public string Note => Status switch
    {
        Status.Failed => Problem?.Text(Error) ?? Error ?? Tr("Falhou", "Failed"),
        Status.Paused => Tr("Pausado", "Paused"),
        Status.Waiting when HeldUntil is { } h && h > DateTime.Now => Tr("O site pediu uma pausa. Nova tentativa às ", "The site asked for a break. Trying again at ") + Time(h),
        Status.Waiting => Tr("Aguardando", "Waiting"),
        _ => Detail,
    };
    /// <summary>Ressalva no histórico.</summary>
    [JsonIgnore] public string Remark => NothingNew ? Tr("nada novo desde a última vez", "nothing new since last time")
        : MissingSubtitles ? Tr("sem alguma legenda: o site recusou", "some subtitles missing: the site refused")
        : NoSubtitles ? Options.Playlist ? Tr("algum vídeo não tem legenda no idioma escolhido", "some videos have no subtitles in the chosen language") : Tr("sem legenda no idioma escolhido", "no subtitles in the chosen language")
        : SomeFailed ? Tr("alguns itens falharam", "some items failed")
        : NoChapters ? Options.Playlist ? Tr("algum vídeo não tem capítulos", "some videos have no chapters") : Tr("este vídeo não tem capítulos", "this video has no chapters") : Detail;
    public Item Copy() => (Item)MemberwiseClone();
}

/// <summary>Uma linha emitida pelo yt-dlp, no formato que Engine.Arguments pede.</summary>
public abstract record Event
{
    public sealed record Meta(string Title, string? Thumbnail, string? Site) : Event;
    public sealed record Progress(double Done, double? Total, double? Speed, double? Eta) : Event;
    public sealed record Processing : Event;
    public sealed record File(string Path) : Event;
    public sealed record Error(string Message) : Event;
    public sealed record SubtitleFailed(bool Busy) : Event;
    public sealed record NoSubtitles : Event;
    public sealed record NoChapters : Event;

    static double? Num(string s) => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null;

    public static Event? Parse(string line)
    {
        if (line.StartsWith("BX_META "))
        {
            try
            {
                var o = JsonDocument.Parse(line[8..]).RootElement;
                return new Meta(o.Str("title") ?? Tr("Sem título", "Untitled"), o.Str("thumbnail"), o.Str("extractor_key"));
            }
            catch (JsonException) { return null; }
        }
        if (line.StartsWith("BX_PROG "))
        {
            var p = line[8..].Split('|').Select(Num).ToArray();
            return p.Length == 5 && p[0] is { } done ? new Progress(done, p[1] ?? p[2], p[3], p[4]) : null;
        }
        if (line.StartsWith("BX_POST")) return new Processing();
        if (line.StartsWith("BX_FILE ")) return new File(line[8..]);
        if (line == "BX_SUBS 0") return new NoSubtitles();
        if (line == "BX_CAPS 0") return new NoChapters();
        if (line.StartsWith("WARNING: ") && line.Contains("Unable to download video subtitles")) return new SubtitleFailed(line.Contains("HTTP Error 429"));
        if (line.StartsWith("ERROR: ")) return new Error(line[7..]);
        return null;
    }
}

public static class JsonExtensions
{
    public static JsonElement? Get(this JsonElement o, string k) =>
        o.ValueKind == JsonValueKind.Object && o.TryGetProperty(k, out var v) && v.ValueKind != JsonValueKind.Null ? v : null;
    public static string? Str(this JsonElement o, string k) => o.Get(k) is { ValueKind: JsonValueKind.String } v ? v.GetString() : null;
    public static double? Num(this JsonElement o, string k) => o.Get(k) is { ValueKind: JsonValueKind.Number } v ? v.GetDouble() : null;
}

public static partial class Engine
{
    /// <summary>Dados do app. DROP_HOME serve para testes.</summary>
    public static readonly string Home = Environment.GetEnvironmentVariable("DROP_HOME")
        ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolderOption.Create), "Drop");
    public static readonly string Tools = Environment.GetEnvironmentVariable("DROP_TOOLS") ?? Path.Combine(AppContext.BaseDirectory, "tools");
    static readonly string Exe = OperatingSystem.IsWindows() ? ".exe" : "";
    public static string Tool(string name) => Path.Combine(Tools, name + Exe);
    public static string TempFolder => Path.Combine(Home, "temp");

    /// <summary>Navegadores cujo login o yt-dlp consegue ler. No Windows, Chrome e Edge bloqueiam essa leitura.</summary>
    public static readonly (string Id, string Name)[] Browsers = FindBrowsers();
    static (string, string)[] FindBrowsers()
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        (string, string, string[])[] all = OperatingSystem.IsWindows()
            ? [("firefox", "Firefox", [Path.Combine(roaming, "Mozilla", "Firefox")])]
            : [("firefox", "Firefox", [$"{home}/.mozilla/firefox", $"{home}/.config/mozilla/firefox", $"{home}/snap/firefox", $"{home}/.var/app/org.mozilla.firefox"]),
               ("chrome", "Chrome", [$"{home}/.config/google-chrome"]), ("chromium", "Chromium", [$"{home}/.config/chromium"]),
               ("brave", "Brave", [$"{home}/.config/BraveSoftware"]), ("edge", "Edge", [$"{home}/.config/microsoft-edge"])];
        return all.Where(b => b.Item3.Any(Directory.Exists)).Select(b => (b.Item1, b.Item2)).ToArray();
    }

    public static IEnumerable<string> Base => ["--ignore-config", "--encoding", "utf-8", "--js-runtimes", "quickjs:" + Tool("qjs"), "--ffmpeg-location", Tools];

    public static List<string> Arguments(Item item, int fragments, string browser, string? cookies, Listing? listing = null, int limit = 0)
    {
        var o = item.Options; var clip = o.Clip;
        List<string> a = [.. Base, "--newline", "--no-simulate", "--progress", "--continue", "--no-overwrites", "--windows-filenames", "--embed-metadata",
            // Com limite, uma parte por vez: o motor aplicaria o limite a cada parte.
            "--concurrent-fragments", (limit > 0 ? 1 : fragments).ToString(),
            "--print", "before_dl:BX_META %(.{title,thumbnail,extractor_key})j",
            "--print", "after_move:BX_FILE %(filepath)s",
            "--progress-template", "download:BX_PROG %(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s",
            "--progress-template", "postprocess:BX_POST", "--paths", item.Folder];
        if (limit > 0) a.AddRange(["--limit-rate", (limit * 1000L).ToString()]);
        var whole = o.Playlist && listing?.Single != true;
        List<string> output = whole ? [.. PlaylistOutput(o, listing)] : ["--output", (FileName(item.Name) ?? "%(title).180B") + (clip != null ? $" ({clip.Label})" : "") + " [%(id).40B].%(ext)s"];
        if (clip != null)
            a.AddRange(["--download-sections", $"*{Clip.Number(clip.Start)}-{(clip.End is { } e ? Clip.Number(e) : "inf")}", "--no-embed-chapters"]);
        else if (o.Chapters != ChapterMode.Keep)
        {
            // Ao separar, as marcas do vídeo inteiro sobrariam erradas em cada parte.
            a.Add("--no-embed-chapters");
            if (o.Chapters == ChapterMode.Split)
            {
                a.AddRange(["--split-chapters", "--print", "before_dl:BX_CAPS %(chapters&1|0)s"]);
                // No Windows o caminho inteiro tem limite: a pasta e o nome ficam mais curtos.
                var folder = output[^1][..^".%(ext)s".Length];
                if (OperatingSystem.IsWindows()) folder = folder.Replace("%(title).180B", "%(title).80B").Replace("%(title).100B", "%(title).60B");
                output.AddRange(["--output", $"chapter:{folder}/%(section_number)02d - %(section_title|{Tr("Capítulo", "Chapter")}).{(OperatingSystem.IsWindows() ? 50 : 100)}B.%(ext)s"]);
            }
        }
        a.Add(whole ? "--yes-playlist" : "--no-playlist");
        a.AddRange(output);
        if (whole && o.OnlyNew) a.AddRange(["--download-archive", Archive(item, listing)]);
        a.AddRange(Selection(o));
        // Legenda ou capa que falha vira aviso em vez de cancelar o download.
        a.Add("--ignore-errors");
        if (item.Restart) a.Add("--no-continue");
        if (o.Subtitles != SubtitleMode.None && !o.IsAudio)
        {
            // "no-keep-subs" apaga o .srt depois de embutir.
            if (o.Subtitles == SubtitleMode.Embedded) a.AddRange(["--embed-subs", "--compat-options", "no-keep-subs"]);
            a.AddRange(["--write-subs", "--write-auto-subs", "--sub-langs", SubtitleLanguage.Patterns(o.SubtitleLanguages == "" ? "pt,en" : o.SubtitleLanguages),
                "--print", "before_dl:BX_SUBS %(requested_subtitles&1|0)s", "--convert-subs", "srt", "--sleep-subtitles", "3"]);
            // A legenda vem do vídeo inteiro: sem isto ficaria fora de sincronia com o trecho.
            if (clip != null) a.AddRange(["--sub-format", "vtt/best", "--postprocessor-args",
                $"SubtitlesConvertor+ffmpeg_o:-ss {Clip.Number(clip.Start)}" + (clip.End is { } end ? $" -t {Clip.Number(end - clip.Start)}" : "")]);
            // O WebM não aceita legendas SRT; o MKV aceita.
            if (o.Subtitles == SubtitleMode.Embedded && o.Format == OutputFormat.Best) a.AddRange(["--merge-output-format", "mkv", "--remux-video", "mkv"]);
        }
        if (o.IsAudio) a.AddRange(["--embed-thumbnail", "--convert-thumbnails", "jpg", "--print", $"before_dl:{Keeper.Mark}%(filename)s"]);
        a.AddRange(Referer(item.Page));
        a.AddRange([.. Login(browser, cookies), "--", item.Url]);
        return a;
    }
    /// <summary>Registro do que já foi baixado de uma playlist, por formato: quem já tem os vídeos ainda pode pedir o MP3.</summary>
    static string Archive(Item item, Listing? listing)
    {
        var folder = Path.Combine(Home, "playlists");
        Directory.CreateDirectory(folder);
        var list = listing?.Entries.Select(e => e.List).FirstOrDefault() is { } l and not "NA" ? l : item.Url;
        return Path.Combine(folder, Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes($"{Site(item.Url)}|{list}|{item.Options.Format}")))[..24] + ".txt");
    }
    static string[] Login(string browser, string? cookies) => cookies != null ? ["--cookies", cookies] : browser != "" ? ["--cookies-from-browser", browser] : [];

    /// <summary>O que a playlist tem, lido antes de baixar para acertar os nomes.</summary>
    public sealed record Listing(List<(int Index, string List, string ListTitle, string? Title)> Entries)
    {
        /// <summary>O link é de um vídeo só, mesmo com "Playlist inteira" ligado.</summary>
        public bool Single => Entries.Count == 0;
        public int Digits => Math.Max(2, Entries.Select(e => e.Index).DefaultIfEmpty().Max().ToString().Length);

        public static Listing? Parse(IReadOnlyCollection<string> lines)
        {
            if (lines.Count == 0) return null;
            var rows = lines.Select(l => JsonDocument.Parse(l).RootElement);
            return new(rows.Where(o => o.Num("playlist_index") != null)
                .Select(o => ((int)o.Num("playlist_index")!.Value, o.Str("playlist_id") ?? "NA", o.Str("playlist_title") ?? "", o.Str("title"))).ToList());
        }
        /// <summary>Vídeos que ficariam com o nome de outro. Sem título na lista não dá para saber, então entram também.</summary>
        public List<(int Index, string List)> Twins(bool acrossLists)
        {
            HashSet<string> seen = [];
            return Entries.Where(e => FileName(e.Title) is not { } n || !seen.Add((acrossLists ? "" : e.ListTitle + "/") + n.ToLowerInvariant())).Select(e => (e.Index, e.List)).ToList();
        }
    }

    public static async Task<Listing?> List(Item item, string browser, string? cookies, CancellationToken stop)
    {
        List<string> lines = [];
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(stop);
        limit.CancelAfter(TimeSpan.FromMinutes(3));
        await Run([.. Base, "--no-warnings", "--ignore-errors", "--flat-playlist", "--yes-playlist", "--print", "%(.{title,playlist_id,playlist_title,playlist_index})j",
            .. Referer(item.Page), .. Login(browser, cookies), "--", item.Url], l => { if (l.StartsWith('{')) lock (lines) lines.Add(l); }, limit.Token);
        try { return Listing.Parse(lines); } catch (JsonException) { return null; }
    }

    static string[] PlaylistOutput(Options o, Listing? listing)
    {
        // O Windows ainda limita o caminho inteiro a 260 letras em muitos programas.
        var (folder, name, title) = OperatingSystem.IsWindows() ? (60, 40, 100) : (120, 60, 140);
        string list = $"%(playlist_title|Playlist).{name}B - ", number = $"%(playlist_index|0)0{listing?.Digits ?? 2}d - ", twin = "";
        var prefix = o.Names switch { PlaylistNames.Number => number, PlaylistNames.Playlist => list, PlaylistNames.Both => list + number, _ => "" };
        string[] a = [];
        // Sem número, vídeos de nome igual disputariam o mesmo arquivo: os repetidos ganham a posição na playlist.
        var twins = listing?.Twins(o.Names == PlaylistNames.Title && o.Loose);
        if (o.Names is PlaylistNames.Title or PlaylistNames.Playlist && twins is not { Count: 0 })
        {
            var which = twins == null ? "" : "(?=(?:" + string.Join('|', twins.Select(t => Regex.Escape($"{t.Index}|{t.List}"))) + ")$)";
            a = ["--parse-metadata", $"%(playlist_index)d|%(playlist_id)s:^{which}(?P<drop_twin>[0-9]+)"];
            twin = "%(drop_twin& [{}]|)s";
        }
        return [.. a, "--output", (o.Loose ? "" : $"%(playlist_title|Playlist).{folder}B/") + prefix + $"%(title).{title}B{twin}.%(ext)s"];
    }

    public static string[] Selection(Options o)
    {
        // Alguns sites listam o manifesto (.mpd, .m3u8) como se fosse um vídeo.
        const string no = "[ext!~='^(mpd|m3u8)$']", video = $"bv*{no}+ba{no}/b{no}";
        var res = o.MaxHeight > 0 ? $"res:{o.MaxHeight}" : "res";
        return o.Format switch
        {
            OutputFormat.Mp4 => ["-f", video, "-S", $"vcodec:h264,vext:mp4,{res},acodec:aac", "--merge-output-format", "mp4", "--remux-video", "mp4"],
            OutputFormat.Best => ["-f", video, "-S", res],
            _ => ["-f", $"ba{no}/b[height<=720]{no}/b{no}", "-x", "--audio-format", o.Format == OutputFormat.Mp3 ? "mp3" : "m4a",
                  "--audio-quality", o.AudioKbps > 0 ? $"{o.AudioKbps}K" : "0"],
        };
    }

    public static string? Origin(string? page) => Uri.TryCreate(page, UriKind.Absolute, out var u) && u.Scheme is "http" or "https" ? new Uri(page!).GetLeftPart(UriPartial.Authority) + "/" : null;
    public static string[] Referer(string? page) => Origin(page) is { } r ? ["--add-headers", "Referer:" + r] : [];

    static readonly Dictionary<string, string> Alias = new()
    {
        ["youtu.be"] = "youtube.com", ["www.youtube-nocookie.com"] = "youtube.com", ["fb.watch"] = "facebook.com",
        ["twitter.com"] = "x.com", ["www.twitter.com"] = "x.com", ["redd.it"] = "reddit.com", ["v.redd.it"] = "reddit.com",
    };
    static readonly HashSet<string> SecondLevel = ["com", "co", "net", "org", "gov", "edu", "ac", "art", "blog", "tv", "ne", "or", "go"];

    /// <summary>Domínio principal de um link: cookies e pausas valem para o site todo.</summary>
    public static string? Site(string? link)
    {
        if (!Uri.TryCreate(link, UriKind.Absolute, out var u) || u.Host == "") return null;
        var host = u.Host.ToLowerInvariant();
        if (u.HostNameType is UriHostNameType.IPv4 or UriHostNameType.IPv6) return host;
        host = Alias.GetValueOrDefault(host, host);
        var p = host.Split('.', StringSplitOptions.RemoveEmptyEntries);
        var n = p.Length > 2 && p[^1].Length == 2 && SecondLevel.Contains(p[^2]) ? 3 : 2;   // com.br, co.uk
        return string.Join('.', p.TakeLast(n));
    }

    public static string? FileName(string? name)
    {
        var clean = new string((name ?? "").Select(c => "/\\:*?\"<>|".Contains(c) || char.IsControl(c) ? ' ' : c).ToArray()).Trim(' ', '.');
        if (clean == "") return null;
        if (clean.Length > 80) clean = clean[..(char.IsHighSurrogate(clean[79]) ? 79 : 80)];
        return clean.Replace("%", "%%");
    }

    [GeneratedRegex(@"https?://[^\s<>""']+", RegexOptions.IgnoreCase)] private static partial Regex LinkPattern();
    public static List<string> Links(string text) => LinkPattern().Matches(text).Select(m => m.Value.TrimEnd('.', ',', ')', ';'))
        .Where(l => Uri.TryCreate(l, UriKind.Absolute, out _)).Distinct().ToList();

    public static string Size(double b)
    {
        string[] unit = ["bytes", "KB", "MB", "GB", "TB"];
        var i = 0;
        while (b >= 1000 && i < unit.Length - 1) { b /= 1000; i++; }
        return b.ToString(i < 2 ? "0" : "0.#", CultureInfo.InvariantCulture).Replace('.', English ? '.' : ',') + " " + unit[i];
    }
    public static string Describe(Event.Progress p)
    {
        List<string> s = [p.Total is { } t ? $"{Size(p.Done)} {Tr("de", "of")} {Size(t)}" : Size(p.Done)];
        if (p.Speed is { } v) s.Add(Size(v) + "/s");
        if (p.Eta is { } e and > 0)
        {
            var left = e >= 3600 ? $"{(int)e / 3600}h{(int)e % 3600 / 60}min" : e >= 60 ? $"{(int)e / 60}min" : $"{(int)e}s";
            s.Add(Tr("faltam " + left, left + " left"));
        }
        return string.Join(" · ", s);
    }
    /// <summary>Texto sem acentos nem maiúsculas, para buscas.</summary>
    public static string Fold(string s)
    {
        const string from = "áàâãäåéèêëíìîïóòôõöúùûüçñ", to = "aaaaaaeeeeiiiiooooouuuucn";
        return new string(s.ToLowerInvariant().Select(c => from.IndexOf(c) is var i and >= 0 ? to[i] : c).ToArray());
    }

    /// <summary>Inicia o yt-dlp. A pasta temporária é própria e some no fim: ele se descompacta nela, e um cancelamento deixaria sobras.</summary>
    public static async Task<int> Run(IEnumerable<string> arguments, Action<string> line, CancellationToken stop)
    {
        var temp = Path.Combine(TempFolder, Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temp);
        using var p = new Process();
        p.StartInfo = new ProcessStartInfo(Updater.Current.Path)
        {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true,
            StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var a in arguments) p.StartInfo.ArgumentList.Add(a);
        foreach (var k in new[] { "TMP", "TEMP", "TMPDIR" }) p.StartInfo.Environment[k] = temp;
        p.StartInfo.Environment["PYTHONIOENCODING"] = "utf-8";
        p.StartInfo.Environment["PATH"] = Tools + Path.PathSeparator + Environment.GetEnvironmentVariable("PATH");
        try
        {
            p.OutputDataReceived += (_, e) => { if (e.Data != null) line(e.Data); };
            p.ErrorDataReceived += (_, e) => { if (e.Data != null) line(e.Data); };
            p.Start();
            p.StandardInput.Close();
            p.BeginOutputReadLine(); p.BeginErrorReadLine();
            await using (stop.Register(() => Stop(p))) await p.WaitForExitAsync(CancellationToken.None).ConfigureAwait(false);
            return p.ExitCode;
        }
        finally { for (var i = 0; i < 5 && !Remove(temp); i++) await Task.Delay(200).ConfigureAwait(false); }
    }
    static bool Remove(string folder) { try { Directory.Delete(folder, true); return true; } catch (DirectoryNotFoundException) { return true; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; } }

    [LibraryImport("libc", EntryPoint = "kill")] private static partial int Signal(int pid, int signal);
    static void Stop(Process p)
    {
        try
        {
            // Fora do Windows dá para pedir que ele encerre limpo; nos dois casos o .part fica para continuar depois.
            if (OperatingSystem.IsWindows()) p.Kill(true);
            else
            {
                _ = Signal(p.Id, 2);
                // Quem ignora o pedido (ou demora demais) é encerrado à força, junto com o ffmpeg.
                _ = Task.Delay(4000).ContinueWith(_ => { try { if (!p.HasExited) p.Kill(true); } catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception or AggregateException) { } });
            }
        }
        catch (InvalidOperationException) { }
    }
    public static void Open(string target)
    {
        try { Process.Start(new ProcessStartInfo(target) { UseShellExecute = true })?.Dispose(); } catch (System.ComponentModel.Win32Exception) { }
    }
    public static void Reveal(string file)
    {
        if (OperatingSystem.IsWindows()) Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{file}\""))?.Dispose();
        else Open(Path.GetDirectoryName(file)!);
    }
    public static string DownloadsFolder()
    {
        if (OperatingSystem.IsLinux())
        {
            try
            {
                using var p = Process.Start(new ProcessStartInfo("xdg-user-dir", "DOWNLOAD") { RedirectStandardOutput = true })!;
                var d = p.StandardOutput.ReadToEnd().Trim();
                if (Directory.Exists(d)) return d;
            }
            catch (System.ComponentModel.Win32Exception) { }
        }
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return Directory.Exists(Path.Combine(home, "Downloads")) ? Path.Combine(home, "Downloads") : home;
    }
}

/// <summary>Ao extrair o áudio, o motor aproveita um vídeo de mesmo nome que já esteja na pasta e depois o apaga.
/// Guarda uma cópia desse arquivo e a devolve no fim.</summary>
public sealed class Keeper
{
    public const string Mark = "BX_SRC ";
    readonly List<(string Original, string Copy)> kept = [];

    public void Read(string line)
    {
        if (!line.StartsWith(Mark) || line[Mark.Length..] is not { Length: > 0 } file) return;
        lock (kept)
        {
            if (kept.Any(k => k.Original == file)) return;
            var copy = Path.Combine(Path.GetDirectoryName(file)!, "." + Path.GetFileName(file) + ".drop");
            try
            {
                // O app foi fechado no meio da outra vez: o vídeo volta para o lugar.
                if (!File.Exists(file) && File.Exists(copy)) File.Move(copy, file);
                if (!File.Exists(file)) return;
                File.Delete(copy);
                // Um segundo nome para o mesmo arquivo é instantâneo; onde não existe, vai uma cópia de verdade.
                if (!Link(file, copy)) File.Copy(file, copy, true);
                kept.Add((file, copy));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }
    public void Restore()
    {
        lock (kept)
            foreach (var (original, copy) in kept)
                try { if (File.Exists(original)) File.Delete(copy); else File.Move(copy, original); }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
    static bool Link(string file, string copy)
    {
        try { return OperatingSystem.IsWindows() ? CreateHardLinkW(copy, file, 0) : link(file, copy) == 0; }
        catch (Exception e) when (e is DllNotFoundException or EntryPointNotFoundException) { return false; }
    }
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateHardLinkW(string copy, string file, nint security);
    [DllImport("libc", CharSet = CharSet.Ansi)] static extern int link(string file, string copy);
}

/// <summary>Motor de download: o que vem no app ou uma versão oficial baixada depois.
/// A cada abertura procura uma mais nova; as anteriores ficam guardadas e podem ser escolhidas nos Ajustes.</summary>
public static class Updater
{
    static readonly string Asset = OperatingSystem.IsWindows() ? "yt-dlp.exe" : OperatingSystem.IsLinux() ? "yt-dlp_linux" : "yt-dlp_macos";
    public static string Folder => Path.Combine(Engine.Home, "motor");
    const string Prefix = "yt-dlp-";
    static readonly string Suffix = OperatingSystem.IsWindows() ? ".exe" : "";
    static string Choice => Path.Combine(Folder, "versao-escolhida");
    /// <summary>Quantas versões baixadas ficam guardadas, além da original e da escolhida (até 40 MB cada).</summary>
    const int Kept = 4;

    /// <summary>Avisa os Ajustes, de qualquer thread, que algo mudou.</summary>
    public static event Action? Changed;
    public static string Status { get; private set; } = "";
    static int busy;
    public static bool Busy => Volatile.Read(ref busy) == 1;
    static void Say(string t) { Status = t; Changed?.Invoke(); }
    /// <summary>O idioma mudou: o aviso estava no anterior.</summary>
    public static void ClearStatus() { if (!Busy) Say(""); }

    public static readonly (string Path, string Version) Bundled = (Engine.Tool("yt-dlp"),
        File.Exists(Path.Combine(Engine.Tools, "versao.txt")) ? File.ReadAllText(Path.Combine(Engine.Tools, "versao.txt")).Trim() : "");
    static IEnumerable<(string Path, string Version)> Installed => !Directory.Exists(Folder) ? [] :
        Directory.GetFiles(Folder, Prefix + "*").Select(f => (f, Path.GetFileName(f)[Prefix.Length..^Suffix.Length]));
    /// <summary>Da mais nova para a mais antiga. As versões são datas (2026.12.12), então a ordem do texto basta.</summary>
    public static List<(string Path, string Version)> Available =>
        [.. Installed.Where(i => i.Version != Bundled.Version).Append(Bundled).OrderByDescending(i => i.Version, StringComparer.Ordinal)];
    /// <summary>Versão fixada pela pessoa; vazio = sempre a mais nova. Só vale enquanto ela existir no computador.</summary>
    public static string Pinned
    {
        get
        {
            try { return File.ReadAllText(Choice).Trim() is { Length: > 0 } v && Available.Any(i => i.Version == v) ? v : ""; }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return ""; }
        }
    }
    public static (string Path, string Version) Current { get { var v = Pinned; var all = Available; return all.Find(i => i.Version == v) is { Path: not null } p ? p : all[0]; } }

    /// <summary>Vale para os próximos downloads; os que estão em andamento terminam no motor em que começaram.</summary>
    public static void Choose(string version)
    {
        Directory.CreateDirectory(Folder);
        if (version == "") File.Delete(Choice); else File.WriteAllText(Choice, version);
        Say("");
    }

    /// <summary>Só ao abrir: um download em andamento ainda lê o arquivo do motor antigo.</summary>
    public static void Prepare()
    {
        try
        {
            var original = Path.Combine(Folder, "usar-original");   // ajuste da versão 1.2
            if (File.Exists(original)) { File.WriteAllText(Choice, Bundled.Version); File.Delete(original); }
            var keep = Current.Version;
            foreach (var i in Installed.OrderByDescending(i => i.Version, StringComparer.Ordinal).Skip(Kept).Where(i => i.Version != keep)) File.Delete(i.Path);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    /// <summary>automatic: na abertura do app. Quem fixou uma versão só é avisado da nova.</summary>
    public static async Task Update(bool automatic = false)
    {
        if (Interlocked.Exchange(ref busy, 1) == 1) return;
        string said;
        try { Say(Tr("Procurando…", "Checking…")); said = await Install(automatic); }
        catch (InvalidDataException e) { said = e.Message; }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException) { said = Tr("Não consegui falar com o GitHub. O motor atual continua valendo.", "Couldn't reach GitHub. The current engine stays in use."); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { said = Tr("Não consegui atualizar: ", "Couldn't update: ") + e.Message; }
        finally { Volatile.Write(ref busy, 0); }
        Say(said);
    }

    static async Task<string> Install(bool automatic)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("Drop/1.4.1");
        var tag = JsonDocument.Parse(await http.GetStringAsync("https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")).RootElement.Str("tag_name");
        if (tag == null || !tag.All(c => char.IsAsciiDigit(c) || c == '.')) return Tr("Não entendi a resposta do GitHub.", "Couldn't understand GitHub's response.");
        var newest = Available[0].Version;
        if (string.CompareOrdinal(tag, newest) <= 0)
            return Current.Version == newest ? Tr("Você já tem a versão mais nova.", "You already have the latest version.")
                : Tr($"A versão mais nova ({newest}) já está na lista.", $"The latest version ({newest}) is already in the list.");
        if (automatic && Pinned != "") return Tr($"Saiu a versão {tag}. Para instalar, clique em Procurar agora.", $"Version {tag} is out. Click Check now to install it.");
        Say(Tr($"Baixando {tag}…", $"Downloading {tag}…"));
        var from = $"https://github.com/yt-dlp/yt-dlp/releases/download/{tag}/";
        await Place(await http.GetByteArrayAsync(from + Asset), await http.GetStringAsync(from + "SHA2-256SUMS"), tag);
        // Quem clicou para atualizar quer a nova. Na abertura, uma versão fixada durante o download continua valendo.
        if (!automatic) File.Delete(Choice);
        return Tr($"Atualizado para {tag}.", $"Updated to {tag}.");
    }

    /// <summary>Só instala se a soma oficial bater e o programa abrir informando a versão esperada.</summary>
    public static async Task Place(byte[] binary, string sums, string tag)
    {
        var hash = Convert.ToHexStringLower(SHA256.HashData(binary));
        if (!sums.Split('\n').Any(l => l.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries) is [var h, var n] && h == hash && n == Asset))
            throw new InvalidDataException(Tr("O arquivo baixado não confere com o oficial. Nada foi alterado.", "The downloaded file doesn't match the official one. Nothing was changed."));
        Directory.CreateDirectory(Folder);
        var temp = Path.Combine(Folder, "baixando" + Suffix);
        await File.WriteAllBytesAsync(temp, binary);
        if (!OperatingSystem.IsWindows()) File.SetUnixFileMode(temp, (UnixFileMode)0b111_101_101);
        try
        {
            var said = "";
            try
            {
                using var p = Process.Start(new ProcessStartInfo(temp, "--ignore-config --version") { RedirectStandardOutput = true, UseShellExecute = false, CreateNoWindow = true })!;
                said = (await p.StandardOutput.ReadToEndAsync()).Trim();
                await p.WaitForExitAsync();
            }
            catch (System.ComponentModel.Win32Exception) { }
            if (said != tag) throw new InvalidDataException(Tr("A versão nova não abriu neste computador. Nada foi alterado.", "The new version didn't open on this computer. Nothing was changed."));
            File.Move(temp, Path.Combine(Folder, Prefix + tag + Suffix), true);
        }
        finally { File.Delete(temp); }
    }
}

/// <summary>Arquivos de cookies: só para o usuário atual, só dos sites envolvidos, apagados no fim do download.</summary>
public static class Session
{
    static string Folder => Path.Combine(Engine.Home, "sessao");
    /// <summary>Quem fornece os cookies do navegador do Drop.</summary>
    public static Func<Task<IReadOnlyList<Cookie>>> Source = () => Task.FromResult<IReadOnlyList<Cookie>>([]);

    public static void Discard() { try { Directory.Delete(Folder, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }

    public static async Task<List<Cookie>> For(params string?[] links)
    {
        var sites = links.Select(Engine.Site).OfType<string>().ToHashSet();
        return (await Source()).Where(c => Engine.Site("https://" + c.Domain.TrimStart('.')) is { } s && sites.Contains(s)).ToList();
    }
    public static async Task<string?> CookieFile(params string?[] links)
    {
        var cookies = await For(links);
        if (cookies.Count == 0) return null;
        var text = new StringBuilder("# Netscape HTTP Cookie File\n");
        foreach (var c in cookies)
        {
            if (new[] { c.Name, c.Value, c.Domain, c.Path }.Any(v => v.AsSpan().IndexOfAny('\t', '\r', '\n') >= 0)) continue;
            long expires = c.Expires > DateTime.UnixEpoch ? new DateTimeOffset(c.Expires.ToUniversalTime()).ToUnixTimeSeconds() : 0;
            text.Append(c.HttpOnly ? "#HttpOnly_" : "").AppendJoin('\t', c.Domain, c.Domain.StartsWith('.') ? "TRUE" : "FALSE", c.Path, c.Secure ? "TRUE" : "FALSE", expires, c.Name, c.Value).Append('\n');
        }
        var o = new FileStreamOptions { Mode = FileMode.CreateNew, Access = FileAccess.Write };
        if (OperatingSystem.IsWindows()) Directory.CreateDirectory(Folder);
        else
        {
            Directory.CreateDirectory(Folder, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
            o.UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite;
        }
        var file = Path.Combine(Folder, Guid.NewGuid().ToString("N"));
        await using var f = new FileStream(file, o);
        await f.WriteAsync(Encoding.UTF8.GetBytes(text.ToString()));
        return file;
    }
}
