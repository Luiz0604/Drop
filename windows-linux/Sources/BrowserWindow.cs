using System.Net;
using System.Text.Json;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform;
using Avalonia.Threading;
using static DropApp.Language;

namespace DropApp;

/// <summary>Lista do que dá para baixar de uma página, com busca, filtros e seleção múltipla.</summary>
public sealed class PickerWindow : Window
{
    readonly PageMedia page;
    readonly HashSet<string> chosen = [];
    readonly StackPanel list = new() { Spacing = 6, Margin = new(14, 0, 14, 8) };
    readonly TextBox search = Ui.Input(Tr("Buscar pelo título", "Search by title"));
    readonly TextBlock count = Ui.Text(Tr("Nesta página", "On this page"), 16, null, FontWeight.SemiBold);
    readonly Button all, download;
    Kind kind; Length length;
    bool queued;

    public PickerWindow(PageMedia page)
    {
        this.page = page;
        Title = Tr("Nesta página", "On this page"); Width = 560; Height = 600; MinWidth = 440; MinHeight = 360; WindowStartupLocation = WindowStartupLocation.CenterOwner;
        all = Ui.Button(Tr("Selecionar", "Select"), ToggleAll);
        download = Ui.Button(Tr("Escolha o que baixar", "Choose what to download"), Download, true);
        download.HorizontalAlignment = HorizontalAlignment.Stretch; download.MinHeight = 40; download.CornerRadius = new(20); download.Margin = new(14, 4, 14, 14);
        search.TextChanged += (_, _) => Refresh();
        Ui.Dress(this, new Grid
        {
            RowDefinitions = new("Auto,Auto,*,Auto"), RowSpacing = 10,
            Children =
            {
                Ui.Columns("*,Auto", count, all).Do(g => g.Margin = new(18, 14, 14, 0)).At(row: 0),
                Ui.Columns("*,Auto,Auto", Ui.Pill(search, 18).Do(p => p.Padding = new(4, 0)),
                    Ui.Choice(Tr("Tipo", "Type"), [(Kind.All, Tr("Vídeo e áudio", "Video and audio")), (Kind.Video, Tr("Só vídeo", "Video only")), (Kind.Audio, Tr("Só áudio", "Audio only"))], kind, k => { kind = k; Refresh(); }),
                    Ui.Choice(Tr("Duração", "Length"), [(Length.Any, Tr("Qualquer duração", "Any length")), (Length.Short, Tr("Até 4 min", "Up to 4 min")), (Length.Medium, Tr("4 a 20 min", "4 to 20 min")), (Length.Long, Tr("Mais de 20 min", "Over 20 min"))], length, l => { length = l; Refresh(); }))
                    .Do(g => { g.Margin = new(14, 0); g.ColumnSpacing = 6; }).At(row: 1),
                new ScrollViewer { Content = list }.At(row: 2), download.At(row: 3),
            },
        });
        page.Changed += Later;
        Closed += (_, _) => page.Changed -= Later;
        Refresh();
        _ = page.Analyze(Store.Shared.Data.Options);
    }

    /// <summary>Muitas capas chegam juntas: junta os avisos em um só redesenho.</summary>
    void Later()
    {
        if (queued) return;
        queued = true;
        DispatcherTimer.RunOnce(() => { queued = false; Refresh(); }, TimeSpan.FromMilliseconds(120));
    }

    List<Media> Visible => PageMedia.Filter(page.All, search.Text ?? "", kind, length);
    // Age só sobre o que a busca mostra; o resto da seleção continua.
    void ToggleAll()
    {
        var ids = Visible.Select(m => m.Url).ToList();
        if (ids.All(chosen.Contains)) chosen.ExceptWith(ids); else chosen.UnionWith(ids);
        Refresh();
    }
    void Download()
    {
        if (Store.Shared.ClipIssue is { } issue) { count.Text = issue; return; }
        page.Enqueue(page.All.Where(m => chosen.Contains(m.Url)).ToList()); Close();
    }

    void Refresh()
    {
        var items = page.All; var visible = Visible;
        list.Children.Clear();
        list.Children.AddRange(visible.Select(Row));
        if (page.Analyzing) list.Children.Add(Ui.Line(10, new ProgressBar { IsIndeterminate = true, Width = 90, MinWidth = 90, Height = 4 }, Ui.Text(Tr("Procurando vídeos na página…", "Looking for videos on the page…"), 13, Ui.Dim)).Do(l => l.Margin = new(10)));
        else if (items.Count == 0)
            list.Children.Add(Ui.Column(12, Ui.Text(page.Error ?? Tr("Nenhum vídeo encontrado. Dê play na página e abra a lista de novo.", "No videos found. Press play on the page and open the list again."), 13, Ui.Dim).Do(t => t.TextWrapping = TextWrapping.Wrap),
                Ui.Button(Tr("Procurar de novo", "Search again"), () => _ = page.Analyze(Store.Shared.Data.Options, true))).Do(c => c.Margin = new(10)));
        else if (visible.Count == 0) list.Children.Add(Ui.Text(Tr("Nada na lista combina com a busca.", "Nothing in the list matches your search."), 13, Ui.Dim).Do(t => t.Margin = new(10)));
        Totals(visible);
    }
    void Totals(List<Media> visible)
    {
        ((TextBlock)all.Content!).Text = visible.Count > 0 && visible.All(m => chosen.Contains(m.Url)) ? Tr("Limpar seleção", "Clear selection") : $"{Tr("Selecionar", "Select")} {visible.Count}";
        all.IsVisible = visible.Count > 0;
        var picked = page.All.Where(m => chosen.Contains(m.Url)).ToList();
        var known = picked.Where(m => m.Bytes != null).ToList();
        ((TextBlock)download.Content!).Text = picked.Count == 0 ? Tr("Escolha o que baixar", "Choose what to download")
            : $"{Tr("Baixar", "Download")} {picked.Count}" + (known.Count == 0 ? "" : $" · ~{Engine.Size(known.Sum(m => m.Bytes!.Value))}" + (known.Count < picked.Count ? Tr(" ou mais", " or more") : ""));
        download.IsEnabled = picked.Count > 0;
    }

    Control Row(Media m)
    {
        var check = new CheckBox
        {
            IsChecked = chosen.Contains(m.Url), HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Content = Ui.Columns("Auto,*", Ui.Cover(104, 58, m.IsAudio, m.Cover),
                Ui.Column(3, Ui.Text(m.Name).Do(t => { t.TextWrapping = TextWrapping.Wrap; t.MaxLines = 2; }), Ui.Text(m.Details, 12, Ui.Dim)).Do(c => c.VerticalAlignment = VerticalAlignment.Center)),
        };
        Avalonia.Automation.AutomationProperties.SetName(check, m.Name);
        check.IsCheckedChanged += (_, _) => { if (check.IsChecked == true) chosen.Add(m.Url); else chosen.Remove(m.Url); Totals(Visible); };
        Control side = m.Bytes != null ? new Panel() : m.Measuring || m.UnknownSize ? Ui.Text(m.Measuring ? Tr("Medindo…", "Checking…") : Tr("Tamanho não informado", "Size not provided"), 12, Ui.Dim)
            : Ui.Button(Tr("Ver tamanho", "Check size"), () => _ = page.Measure(m, Store.Shared.Data.Options)).Do(b => { b.MinHeight = 28; b.Padding = new(10, 0); b.FontSize = 12; });
        return Ui.Row(Ui.Columns("*,Auto", check, side));
    }
}

/// <summary>Navegador do próprio Drop, com sessão separada da dos outros navegadores.</summary>
public sealed class BrowserWindow : Window
{
    static BrowserWindow? shared;
    static bool quitting;
    static string Folder => System.IO.Path.Combine(Engine.Home, "navegador");
    static string WipeMark => System.IO.Path.Combine(Engine.Home, "limpar-navegador");

    readonly NativeWebView web = new();
    readonly PageMedia page = new() { Session = true };
    TextBox address = null!;
    Button items = null!;
    TextBlock message = null!;
    readonly Border top = new(), bottom = new();
    readonly TaskCompletionSource ready = new();
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1.5) };
    bool scanning;

    /// <summary>O que a página já carregou ou oferece. Só lê; não altera nada nela.</summary>
    const string Detector = """
    (() => {
      const re = /\.(m3u8|mpd|mp4|m4v|webm|mov|mp3|m4a|aac|ogg|flac|wav)$/i, out = [];
      const abs = u => { try { return u ? new URL(u, location.href).href : ''; } catch (e) { return ''; } };
      const add = (u, i, force) => { const x = abs(u); if (/^https?:/.test(x) && (force || re.test(new URL(x).pathname))) out.push(Object.assign({url: x}, i)); };
      performance.setResourceTimingBufferSize(3000);
      performance.getEntriesByType('resource').forEach(e => add(e.name));
      document.querySelectorAll('video, audio').forEach(m => {
        const p = abs(m.poster);
        if (m.currentSrc) add(m.currentSrc, {poster: p, duration: isFinite(m.duration) ? m.duration : 0, height: m.videoHeight || 0}, true);
        m.querySelectorAll('source').forEach(s => s.src && s.src !== m.currentSrc && add(s.src, {poster: p}, true));
      });
      document.querySelectorAll('a[href]').forEach(a => { if (re.test(a.pathname || '')) { const i = a.querySelector('img'); add(a.href, {link: true, poster: i ? abs(i.currentSrc) : ''}); } });
      return JSON.stringify({page: location.href, title: document.title, agent: navigator.userAgent, items: out.slice(0, 400)});
    })()
    """;

    BrowserWindow()
    {
        Width = 1100; Height = 760; MinWidth = 720; MinHeight = 480;
        BuildBars();
        Store.Shared.LanguageChanged += BuildBars;
        web.EnvironmentRequested += (_, e) =>
        {
            const string product = "Version/26.0 Safari/605.1.15 Drop/1.1";
            switch (e)
            {
                case WindowsWebView2EnvironmentRequestedEventArgs w: w.UserDataFolder = Folder; break;
                case GtkWebViewEnvironmentRequestedEventArgs g: g.BaseDataDirectory = Folder; g.BaseCacheDirectory = System.IO.Path.Combine(Folder, "cache"); break;
                case LinuxWpeWebViewEnvironmentRequestedEventArgs l: l.DataDirectory = Folder; l.CacheDirectory = System.IO.Path.Combine(Folder, "cache"); break;
                case AppleWKWebViewEnvironmentRequestedEventArgs a: a.ApplicationNameForUserAgent = product; break;
            }
        };
        web.AdapterCreated += (_, _) => ready.TrySetResult();
        web.NewWindowRequested += (_, e) => { e.Handled = true; if (e.Request is { Scheme: "http" or "https" } u) web.Navigate(u); };
        web.NavigationCompleted += (_, e) => { if (!e.IsSuccess) Say(Tr("Não consegui abrir a página.", "Couldn't open the page.")); _ = Scan(); };
        timer.Tick += (_, _) => _ = Scan();
        timer.Start();
        page.Changed += Count;
        Closing += (_, e) => { if (!quitting) { e.Cancel = true; Hide(); } };   // continua viva: é dela que vem o login dos downloads

        Ui.Dress(this, new Grid { RowDefinitions = new("Auto,*,Auto"), Children = { top.At(row: 0), web.At(row: 1), bottom.At(row: 2) } });
    }

    /// <summary>As barras são refeitas quando o idioma muda; a página aberta fica como está.</summary>
    void BuildBars()
    {
        Title = Tr("Navegador do Drop", "Drop's browser");
        address = Ui.Input(Tr("Endereço ou busca", "Address or search")).Do(a => a.Text = page.Url);
        address.KeyDown += (_, e) => { if (e.Key == Key.Enter) Go(address.Text ?? ""); };
        message = Ui.Text("", 13, Ui.Dim);
        items = Ui.Button("", () => new PickerWindow(page).Show(this));
        var get = Ui.Button(Tr("Baixar esta página", "Download this page"), () => { if (Store.Shared.ClipIssue is { } issue) Say(issue); else if (page.Url is { } u) { Store.Shared.AddFromBrowser(u); Store.Shared.ClearClip(); Say(Tr("Adicionado à fila", "Added to queue")); } }, true);
        top.Child = Ui.Columns("Auto,Auto,Auto,*", Ui.Round(Ui.Back, Tr("Voltar", "Back"), () => web.GoBack()), Ui.Round(Ui.Next, Tr("Avançar", "Forward"), () => web.GoForward()), Ui.Round(Ui.Again, Tr("Recarregar", "Reload"), () => web.Refresh()),
            Ui.Pill(address, 18).Do(p => p.Padding = new(4, 0))).Do(g => { g.Margin = new(12, 10); g.ColumnSpacing = 8; });
        bottom.Child = Ui.Columns("*,Auto,Auto,Auto", Ui.SharedOptions().Do(o => { o.HorizontalAlignment = HorizontalAlignment.Left; o.ItemsAlignment = WrapPanelItemsAlignment.Start; }), message, items, get)
            .Do(g => { g.Margin = new(12, 10); g.ColumnSpacing = 8; });
        Count();
    }
    void Count() => ((TextBlock)items.Content!).Text = page.All.Count is var n and > 0 ? $"{n} {Tr("na página", "on page")}" : Tr("Ver vídeos da página", "Show videos on page");

    static BrowserWindow Create() => shared ??= new BrowserWindow();
    public static void Open(Window owner, string? url = null)
    {
        var w = Create();
        if (w.WindowState == WindowState.Minimized) w.WindowState = WindowState.Normal;
        w.Show(); w.Activate();
        if (url != null) w.Go(url); else if (w.page.Url == null) w.Go("https://duckduckgo.com/");
    }
    public static void Quit() { quitting = true; shared?.timer.Stop(); shared?.Close(); }

    /// <summary>Aceita endereço completo, domínio ou termos de busca.</summary>
    public static Uri? Destination(string text)
    {
        var t = text.Trim();
        if (t == "") return null;
        if (Uri.TryCreate(t, UriKind.Absolute, out var u) && u.Scheme is "http" or "https") return new Uri(t);
        if (!t.Contains(' ') && t.Contains('.') && Uri.TryCreate("https://" + t, UriKind.Absolute, out var d)) return d;
        return new Uri("https://duckduckgo.com/?q=" + Uri.EscapeDataString(t));
    }
    async void Go(string text)
    {
        if (Destination(text) is not { } u) return;
        if (await Task.WhenAny(ready.Task, Task.Delay(8000)) != ready.Task)
        {
            Say(OperatingSystem.IsWindows() ? Tr("Falta o WebView2 da Microsoft neste Windows.", "Microsoft's WebView2 is missing on this Windows PC.") : Tr("Falta o WebKitGTK 4.1 neste Linux.", "WebKitGTK 4.1 is missing on this Linux system."));
            return;
        }
        web.Navigate(u); web.Focus();
    }
    async void Say(string t) { message.Text = t; await Task.Delay(5000); if (message.Text == t) message.Text = ""; }

    async Task Scan()
    {
        if (scanning || !ready.Task.IsCompleted) return;
        scanning = true;
        try
        {
            if (await web.InvokeScript(Detector) is not { Length: > 2 } raw) return;
            var o = JsonDocument.Parse(raw).RootElement;
            if (o.ValueKind == JsonValueKind.String) o = JsonDocument.Parse(o.GetString()!).RootElement;   // o Windows devolve o texto entre aspas
            if (o.Str("page") is not { } url || !url.StartsWith("http")) return;
            page.Go(url); page.Title = o.Str("title") ?? ""; page.UserAgent = o.Str("agent");
            if (!address.IsFocused) address.Text = url;
            foreach (var i in o.GetProperty("items").EnumerateArray())
                page.Found(i.Str("url") ?? "", i.Str("poster"), i.Num("duration") ?? 0, (int)(i.Num("height") ?? 0), i.Get("link") != null);
        }
        catch (Exception e) when (e is JsonException or InvalidOperationException or OperationCanceledException) { }   // página ainda carregando
        finally { scanning = false; }
    }

    /// <summary>Um download com login pode ser retomado sem o navegador ter sido aberto nesta vez.</summary>
    public static async Task<IReadOnlyList<Cookie>> Cookies()
    {
        var w = Create();
        if (!w.ready.Task.IsCompleted && !w.IsVisible) { w.WindowState = WindowState.Minimized; w.Show(); }
        if (await Task.WhenAny(w.ready.Task, Task.Delay(8000)) != w.ready.Task || w.web.TryGetCookieManager() is not { } m) return [];
        return await m.GetCookiesAsync();
    }
    public static async Task ClearData()
    {
        // Os cookies saem agora; o resto dos dados, ao abrir de novo, quando nada estiver em uso.
        File.WriteAllText(WipeMark, "");
        var cookies = await Cookies();
        if (shared!.web.TryGetCookieManager() is { } m) foreach (var c in cookies) m.DeleteCookie(c);
        shared.web.Refresh();
    }
    public static void WipeIfAsked()
    {
        if (!File.Exists(WipeMark)) return;
        try { if (Directory.Exists(Folder)) Directory.Delete(Folder, true); File.Delete(WipeMark); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
