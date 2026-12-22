using System.Net;
using System.Text.Json;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using static DropApp.Language;

namespace DropApp;

/// <summary>Um vídeo ou áudio que a página oferece.</summary>
public sealed class Media
{
    public required string Url { get; init; }
    public string? Title { get; set; }
    public string? Poster { get; set; }
    public double? Duration { get; set; }
    public int? Height { get; set; }
    public double? Bytes { get; set; }
    public Bitmap? Cover { get; set; }
    public bool Recognized { get; init; }   // baixa pela página do vídeo, não pelo arquivo
    public bool Generic { get; init; }      // página que o yt-dlp não conhece: os arquivos já vêm da detecção
    public bool Measuring { get; set; }
    public bool UnknownSize { get; set; }

    public string Ext => Uri.TryCreate(Url, UriKind.Absolute, out var u) ? Path.GetExtension(u.AbsolutePath).TrimStart('.').ToLowerInvariant() : "";
    public bool IsStream => Ext is "m3u8" or "mpd";
    public bool IsAudio => Ext is "mp3" or "m4a" or "aac" or "ogg" or "flac" or "wav";
    public string Name => Title ?? Uri.UnescapeDataString(Url.Split('?')[0]).Split('/', StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? Url;
    public string Details
    {
        get
        {
            List<string> p = [Recognized ? Tr("Vídeo", "Video") : IsStream ? "Streaming" : IsAudio ? Tr("Áudio", "Audio") : Ext == "" ? Tr("Vídeo", "Video") : Ext.ToUpperInvariant()];
            if (Height > 0) p.Add($"{Height}p");
            if (Duration is { } d and > 0 && double.IsFinite(d)) { var t = TimeSpan.FromSeconds(Math.Round(d)); p.Add(t.TotalHours >= 1 ? $"{(int)t.TotalHours}:{t:mm\\:ss}" : $"{t.Minutes}:{t:ss}"); }
            if (Bytes is { } b) p.Add("~" + Engine.Size(b));
            return string.Join(" · ", p);
        }
    }
}

public enum Kind { All, Video, Audio }
public enum Length { Any, Short, Medium, Long }

/// <summary>O que há para baixar em uma página. Só é usada na thread da interface.</summary>
public sealed class PageMedia
{
    public string? Url { get; private set; }
    public string Title { get; set; } = "";
    public string? UserAgent { get; set; }
    public bool Session { get; init; }      // veio do navegador do Drop
    public bool Analyzing { get; private set; }
    public string? Error { get; private set; }
    public event Action? Changed;

    readonly List<Media> found = [];
    List<Media> recognized = [];
    readonly HashSet<string> pending = [];
    CancellationTokenSource? analysis;
    (string?, Options)? analyzed;
    int visit;      // muda a cada página: respostas atrasadas são descartadas

    /// <summary>Sem sons curtos de interface nem o mesmo arquivo servido por endereços diferentes.</summary>
    public List<Media> All
    {
        get
        {
            var known = found.Count == 0 ? recognized : recognized.Where(r => !r.Generic).ToList();
            HashSet<(string, double)> seen = [];
            return [.. known, .. found.Where(m => m.Bytes is not { } b || !(m.IsAudio && b < 60_000) && !known.Any(r => r.Bytes == b) && seen.Add((m.Name, b)))];
        }
    }
    public static List<Media> Filter(List<Media> all, string search, Kind kind, Length length)
    {
        var words = Engine.Fold(search).Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return all.Where(m => (kind == Kind.All || m.IsAudio == (kind == Kind.Audio)) && length switch
        {
            Length.Short => m.Duration <= 240, Length.Medium => m.Duration is > 240 and <= 1200, Length.Long => m.Duration > 1200, _ => true,
        } && (words.Length == 0 || Engine.Fold(m.Name) is var n && words.All(n.Contains))).ToList();
    }

    public void Go(string? url)
    {
        if (url?.Split('#')[0] == Url?.Split('#')[0]) return;
        Url = url; visit++;
        analysis?.Cancel(); analysis = null; analyzed = null;
        found.Clear(); recognized = []; pending.Clear(); Analyzing = false; Error = null;
        Changed?.Invoke();
    }

    public void Found(string url, string? poster, double duration, int height, bool link)
    {
        if (url.Length > 8192 || !Uri.TryCreate(url, UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https")) return;
        if (poster == "") poster = null;
        if (found.Find(m => m.Url == url) is { } old)
        {
            var cover = old.Poster == null && poster != null;
            var same = !cover && (duration <= 0 || old.Duration == duration) && (height <= 0 || old.Height == height);
            old.Poster ??= poster;
            if (duration > 0) old.Duration = duration;
            if (height > 0) old.Height = height;
            if (cover) _ = LoadCover(old);
            if (!same) Changed?.Invoke();
            return;
        }
        if (found.Count + pending.Count >= 200 || !pending.Add(url)) return;
        _ = Inspect(new Media { Url = url, Poster = poster, Duration = duration > 0 ? duration : null, Height = height > 0 ? height : null }, link);
    }

    async Task Inspect(Media m, bool link)
    {
        var now = visit;
        // Um link só entra na lista depois de confirmado como arquivo de mídia; se não for, fica em "pending" e não é consultado de novo.
        if (!link) { found.Add(m); pending.Remove(m.Url); Changed?.Invoke(); }
        var h = await Head(m.Url);
        if (now != visit) return;
        if (link)
        {
            if (h == null || h.Value.Type.StartsWith("text/html") || found.Any(f => f.Url == m.Url)) return;
            pending.Remove(m.Url); found.Add(m);
        }
        if (!m.IsStream) m.Bytes = h?.Bytes;
        Changed?.Invoke();
        await LoadCover(m);
    }

    async Task LoadCover(Media m)
    {
        if (m.Cover != null || m.Poster == null) return;
        try
        {
            using var http = await Client(m.Poster);
            using var r = await http.GetAsync(m.Poster);
            if (!r.IsSuccessStatusCode) return;
            var data = await r.Content.ReadAsByteArrayAsync();
            m.Cover = await Task.Run(() => Bitmap.DecodeToWidth(new MemoryStream(data), 208));
            Changed?.Invoke();
        }
        catch (Exception e) when (e is not OutOfMemoryException) { }   // capa é enfeite: sem ela, aparece o ícone
    }

    async Task<HttpClient> Client(string url)
    {
        var jar = new CookieContainer();
        if (Session) foreach (var c in await DropApp.Session.For(url)) try { jar.Add(c); } catch (CookieException) { }
        var http = new HttpClient(new SocketsHttpHandler { CookieContainer = jar, AutomaticDecompression = DecompressionMethods.All }) { Timeout = TimeSpan.FromSeconds(15), MaxResponseContentBufferSize = 12_000_000 };
        if (UserAgent != null) http.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", UserAgent);
        if (Engine.Origin(Url) is { } r) http.DefaultRequestHeaders.Referrer = new Uri(r);
        return http;
    }

    /// <summary>Tipo e tamanho de um arquivo, lendo só o cabeçalho da resposta.</summary>
    async Task<(string Type, double? Bytes)?> Head(string url)
    {
        try
        {
            using var http = await Client(url);
            using var q = new HttpRequestMessage(HttpMethod.Get, url);
            q.Headers.Range = new(0, 0);
            using var r = await http.SendAsync(q, HttpCompletionOption.ResponseHeadersRead);
            if (!r.IsSuccessStatusCode) return null;
            return (r.Content.Headers.ContentType?.MediaType ?? "", r.StatusCode == HttpStatusCode.PartialContent ? r.Content.Headers.ContentRange?.Length : r.Content.Headers.ContentLength);
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException) { return null; }
    }

    /// <summary>Procura na página os vídeos que o yt-dlp conhece (um vídeo, um canal, uma playlist).</summary>
    public async Task Analyze(Options options, bool again = false)
    {
        if (Url is not { } page || !again && analyzed == (page, options)) return;
        analysis?.Cancel();
        var stop = analysis = new CancellationTokenSource();
        analyzed = (page, options); Analyzing = true; Error = null; recognized = [];
        Changed?.Invoke();
        var (list, error) = await Probe(page, options, false, stop.Token);
        if (stop.IsCancellationRequested) return;
        recognized = list; Error = error; Analyzing = false;
        Changed?.Invoke();
        using var gate = new SemaphoreSlim(8);
        await Task.WhenAll(list.Select(async m => { await gate.WaitAsync(); try { if (!stop.IsCancellationRequested) await LoadCover(m); } finally { gate.Release(); } }));
    }

    /// <summary>Tamanho de um item sob demanda: cada consulta é um pedido a mais ao site.</summary>
    public async Task Measure(Media m, Options options)
    {
        m.Measuring = true; Changed?.Invoke();
        var (list, _) = await Probe(m.Url, options with { Playlist = false }, !m.Recognized, CancellationToken.None);
        var r = list.FirstOrDefault();
        m.Measuring = false; m.Height = r?.Height ?? m.Height; m.Duration ??= r?.Duration; m.Bytes = r?.Bytes; m.UnknownSize = r?.Bytes == null; m.Poster ??= r?.Poster;
        Changed?.Invoke();
        await LoadCover(m);
    }

    async Task<(List<Media>, string?)> Probe(string link, Options o, bool referer, CancellationToken cancel)
    {
        var cookies = Session ? await DropApp.Session.CookieFile(link, referer ? Url : null) : null;
        using var stop = CancellationTokenSource.CreateLinkedTokenSource(cancel);
        stop.CancelAfter(TimeSpan.FromSeconds(75));
        try
        {
            string? json = null, error = null;
            string[] args = [.. Engine.Base, "--no-warnings", "--flat-playlist", "--playlist-end", "200", "-J", o.Playlist ? "--yes-playlist" : "--no-playlist",
                .. Engine.Selection(o), .. referer ? Engine.Referer(Url) : [],
                .. cookies != null ? ["--cookies", cookies] : Store.Shared.Data.Browser is { Length: > 0 } b ? new[] { "--cookies-from-browser", b } : [], "--", link];
            await Task.Run(() => Engine.Run(args, l => { if (l.StartsWith('{')) json = l; else if (Event.Parse(l) is Event.Error e) error ??= Problems.Find(e.Message)?.Text(null) ?? e.Message; }, stop.Token));
            if (json == null) return ([], error ?? Tr("Não consegui analisar esta página.", "Couldn't analyze this page."));
            return (await Task.Run(() => Parse(JsonDocument.Parse(json).RootElement, link)), null);
        }
        catch (Exception e) when (e is IOException or JsonException or System.ComponentModel.Win32Exception) { return ([], Tr("Não consegui analisar esta página: ", "Couldn't analyze this page: ") + e.Message); }
        finally { if (cookies != null) File.Delete(cookies); }
    }

    public static List<Media> Parse(JsonElement o, string link)
    {
        var generic = o.Str("extractor_key") is "Generic" or "HTML5MediaEmbed";
        if (o.Get("entries") == null) return [Make(o, link, generic)];
        HashSet<string> seen = [];
        List<Media> list = [];
        foreach (var e in Flat(o))
            if ((e.Str("_type") == "url" ? e.Str("url") : e.Str("webpage_url")) is { } u && u.StartsWith("http") && !u.Contains("__youtubedl_smuggle") && seen.Add(u))
                list.Add(Make(e, u, generic));
        return list;
    }
    /// <summary>Um canal vem dividido em abas, cada uma com sua própria lista.</summary>
    static IEnumerable<JsonElement> Flat(JsonElement o) => o.Get("entries") is { ValueKind: JsonValueKind.Array } a
        ? a.EnumerateArray().Where(e => e.ValueKind == JsonValueKind.Object).SelectMany(Flat) : [o];

    static Media Make(JsonElement o, string url, bool generic)
    {
        var duration = o.Num("duration");
        double? Size(JsonElement f) => f.Num("filesize") ?? f.Num("filesize_approx") ?? f.Num("tbr") * duration * 125;
        // O áudio separado às vezes não informa tamanho; ele pesa pouco perto do vídeo.
        var parts = o.Get("requested_formats") is { ValueKind: JsonValueKind.Array } r ? r.EnumerateArray().Select(Size).ToList() : [Size(o)];
        var thumbs = o.Get("thumbnails") is { ValueKind: JsonValueKind.Array } t ? t.EnumerateArray().Select(x => x.Str("url")).LastOrDefault(x => x != null) : null;
        return new Media
        {
            Url = url, Title = o.Str("title"), Poster = o.Str("thumbnail") ?? thumbs, Duration = duration, Height = (int?)o.Num("height"),
            Bytes = parts.FirstOrDefault() != null ? parts.Sum() : null, Recognized = true, Generic = generic,
        };
    }

    public void Enqueue(IReadOnlyCollection<Media> items)
    {
        foreach (var m in items)
            if (m.Recognized) Store.Shared.AddFromBrowser(m.Url, title: m.Name, thumbnail: m.Poster, session: Session);
            // O número evita que dois arquivos da mesma página disputem o mesmo nome.
            else Store.Shared.AddFromBrowser(m.Url, Url, found.Count > 1 ? $"{Title} {found.IndexOf(m) + 1}" : Title, null, m.Poster, Session);
        Store.Shared.ClearClip();
    }
}
