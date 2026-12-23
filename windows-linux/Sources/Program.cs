using System.Collections.Concurrent;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Input;
using Avalonia.Input.Platform;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform.Storage;
using Avalonia.Styling;
using Avalonia.Themes.Fluent;
using Avalonia.Threading;
using static DropApp.Language;

namespace DropApp;

public static class Program
{
    static FileStream? single;
    [STAThread]
    public static int Main(string[] args)
    {
        Directory.CreateDirectory(Engine.Home);
        // Duas cópias abertas gravariam uma por cima da fila da outra.
        try { single = new FileStream(System.IO.Path.Combine(Engine.Home, "aberto"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None); }
        catch (IOException) { return 0; }
        Session.Discard();
        try { Directory.Delete(Engine.TempFolder, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        Session.Source = BrowserWindow.Cookies;
        BrowserWindow.WipeIfAsked();
        Updater.Prepare();
        _ = Task.Run(() => Updater.Update(automatic: true));
        return Build().StartWithClassicDesktopLifetime(args, ShutdownMode.OnMainWindowClose);
    }
    public static AppBuilder Build() => AppBuilder.Configure<App>().UsePlatformDetect();
}

public sealed class App : Application
{
    public override void Initialize()
    {
        Styles.Add(new FluentTheme { Palettes = { [ThemeVariant.Dark] = new ColorPaletteResources { Accent = Ui.Accent } } });
        RequestedThemeVariant = ThemeVariant.Dark;
        Name = "Drop";
    }
    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime d) d.MainWindow = new MainWindow(d.Args?.FirstOrDefault(a => a.StartsWith("http")));
        base.OnFrameworkInitializationCompleted();
    }
}

public sealed class MainWindow : Window
{
    readonly Store store = Store.Shared;
    TextBox link = new();
    TextBlock message = null!;
    StackPanel rows = null!;
    Panel body = null!;
    Button queueTab = null!, historyTab = null!;
    readonly Dictionary<Guid, (string Shape, Action<Item> Update, Control View)> built = [];
    bool history, quitting;

    public MainWindow(string? start)
    {
        Title = "Drop"; Width = 760; Height = 620; MinWidth = 620; MinHeight = 460;
        link.Text = start;
        Build();
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DropEvent, (_, e) => { if (e.DataTransfer.TryGetText() is { } t && Engine.Links(t).Count > 0) { link.Text = t; Submit(); } });
        store.Changed += Refresh;
        store.LanguageChanged += Build;
        Closing += OnClosing;
    }

    /// <summary>Monta a janela; roda de novo quando o idioma muda.</summary>
    void Build()
    {
        message = Ui.Text("", 13, Ui.Dim); rows = new() { Spacing = 8, Margin = new(28, 0, 28, 24) }; body = new(); built.Clear();
        queueTab = Ui.Button(Tr("Fila", "Queue"), () => Show(false)); historyTab = Ui.Button(Tr("Histórico", "History"), () => Show(true));
        link = Ui.Input(Tr("Cole um link de vídeo", "Paste a video link")).Do(l => l.Text = link.Text);
        link.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Submit(); } };
        var field = Ui.Pill(new Grid
        {
            ColumnDefinitions = new("*,Auto,Auto,Auto"), ColumnSpacing = 6,
            Children = { link.At(0), Ui.Plain(Ui.Folder, Tr("Colar", "Paste"), Paste).At(1), Ui.Round(Ui.List, Tr("Ver o que há no link e escolher", "See what's in the link and choose"), ListLink).At(2), Ui.Round(Ui.Down, Tr("Baixar", "Download"), Submit, true, 38).At(3) },
        });
        ((Button)((Grid)field.Child!).Children[1]).Content = Ui.Text(Tr("Colar", "Paste"), 13, Ui.Dim);
        ((Button)((Grid)field.Child!).Children[1]).Width = 56;
        var top = new Panel
        {
            Children = { Ui.Line(4, queueTab, historyTab).Do(p => p.HorizontalAlignment = HorizontalAlignment.Center),
                Ui.Line(8, Ui.Round(Ui.Globe, Tr("Navegador: baixar direto da página", "Browser: download straight from the page"), () => BrowserWindow.Open(this)), Ui.Round(Ui.Gear, Tr("Ajustes", "Settings"), () => new SettingsWindow().ShowDialog(this))).Do(p => p.HorizontalAlignment = HorizontalAlignment.Right) },
        };
        message.HorizontalAlignment = HorizontalAlignment.Center; message.IsVisible = false; message.TextWrapping = TextWrapping.Wrap;
        body.Children.Add(new ScrollViewer { Content = rows });
        Ui.Dress(this, new Grid
        {
            RowDefinitions = new("Auto,Auto,*"), RowSpacing = 18,
            Children = { top.Do(t => t.Margin = new(16, 14, 16, 0)).At(row: 0),
                Ui.Column(12, field, Ui.SharedOptions(), message).Do(c => c.Margin = new(28, 0)).At(row: 1), body.At(row: 2) },
        });
        Refresh();
    }

    async void OnClosing(object? s, WindowClosingEventArgs e)
    {
        if (quitting) return;
        e.Cancel = true; quitting = true;
        Hide(); BrowserWindow.Quit();
        await store.StopAll();
        Session.Discard();
        Close();
    }

    void Show(bool h) { history = h; Refresh(); }
    async void Paste() { if (Clipboard is { } c && await c.TryGetTextAsync() is { } t) link.Text = t.Trim(); }
    void Say(string? text) { message.Text = text; message.IsVisible = text != null; }

    async void Submit()
    {
        var text = link.Text ?? "";
        if (Engine.Links(text).Count == 0) { Say(Tr("Não encontrei nenhum link válido no texto.", "No valid link found in the text.")); return; }
        if (store.ClipIssue is { } issue) { Say(issue); return; }
        if (store.AlreadyDownloaded(text) && !await Ask(Tr("Você já baixou este link. Baixar de novo?", "You've already downloaded this link. Download again?"), Tr("Baixar de novo", "Download again"))) return;
        Say(store.Add(text) == 0 ? Tr("Este link já está na fila.", "This link is already in the queue.") : null);
        link.Text = ""; Show(false);
    }
    void ListLink()
    {
        if (Engine.Links(link.Text ?? "").FirstOrDefault() is not { } u) { Say(Tr("Cole antes o link de um vídeo, canal ou playlist.", "First paste the link to a video, channel, or playlist.")); return; }
        Say(null);
        var page = new PageMedia(); page.Go(u);
        new PickerWindow(page).Show(this);
    }
    async Task<bool> Ask(string question, string yes)
    {
        var w = new Window { Title = "Drop", Width = 380, SizeToContent = SizeToContent.Height, CanResize = false, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        Ui.Dress(w, Ui.Column(18, Ui.Text(question).Do(t => t.TextWrapping = TextWrapping.Wrap), Ui.Line(8, Ui.Button(Tr("Cancelar", "Cancel"), () => w.Close(false)), Ui.Button(yes, () => w.Close(true), true)).Do(l => l.HorizontalAlignment = HorizontalAlignment.Right)).Do(c => c.Margin = new(22)));
        return await w.ShowDialog<bool?>(this) == true;
    }

    void Refresh()
    {
        ((TextBlock)queueTab.Content!).Text = Tr("Fila", "Queue") + (store.Queue.Count == 0 ? "" : $"  {store.Queue.Count}");
        queueTab.Background = history ? Brushes.Transparent : Ui.AccentBrush; historyTab.Background = history ? Ui.AccentBrush : Brushes.Transparent;
        var items = history ? store.History : store.Queue;
        while (body.Children.Count > 1) body.Children.RemoveAt(1);
        if (items.Count == 0) body.Children.Add(history ? Ui.Empty(Ui.Again, Tr("Histórico vazio", "No history yet"), Tr("O que você baixar aparece aqui.", "What you download shows up here.")) : Ui.Empty(Ui.Down, Tr("Nada na fila", "Nothing in the queue"), Tr("Cole um link ou arraste-o para cá.", "Paste a link or drag it here.")));

        // Só refaz a linha quando ela muda de forma; o progresso atualiza no lugar.
        var views = new List<Control>();
        foreach (var i in items)
        {
            var shape = $"{history}{i.Status}{i.NeedsLogin}{i.Thumbnail}{i.Fraction is null}{i.Completes}{i.Began}";
            if (!built.TryGetValue(i.Id, out var b) || b.Shape != shape)
            {
                var (view, update) = history ? HistoryRow(i) : QueueRow(i);
                built[i.Id] = b = (shape, update, view);
            }
            b.Update(i);
            views.Add(b.View);
        }
        if (history && items.Count > 0) views.Add(Ui.Button(Tr("Limpar histórico", "Clear history"), store.ClearHistory).Do(x => { x.HorizontalAlignment = HorizontalAlignment.Center; ToolTip.SetTip(x, Tr("Remove só a lista; os arquivos continuam no disco", "Only clears the list; the files stay on disk")); }));
        foreach (var gone in built.Keys.Except(items.Select(i => i.Id)).ToList()) built.Remove(gone);
        if (!views.SequenceEqual(rows.Children) || history) { rows.Children.Clear(); rows.Children.AddRange(views); }
    }

    static readonly ConcurrentDictionary<string, Task<Bitmap?>> covers = new();
    static Border Cover(Item i)
    {
        var b = Ui.Cover(92, 52, i.Options.IsAudio, null);
        if (i.Thumbnail is { } url) Load();
        return b;
        async void Load()
        {
            if (await covers.GetOrAdd(url, Fetch) is not { } image) return;
            b.Child = null; b.Background = new ImageBrush(image) { Stretch = Stretch.UniformToFill };
        }
        static async Task<Bitmap?> Fetch(string u)
        {
            try
            {
                using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(20), MaxResponseContentBufferSize = 12_000_000 };
                var data = await http.GetByteArrayAsync(u);
                return await Task.Run(() => Bitmap.DecodeToWidth(new MemoryStream(data), 184));
            }
            catch (Exception e) when (e is not OutOfMemoryException) { return null; }
        }
    }

    (Control, Action<Item>) QueueRow(Item i)
    {
        var id = i.Id;
        var title = Ui.Text("", 14, null, FontWeight.Medium);
        var detail = Ui.Text("", 12, i.Status == Status.Failed ? Ui.Red : Ui.Dim);
        detail.TextWrapping = TextWrapping.Wrap; detail.MaxLines = 3;
        var bar = new ProgressBar { Minimum = 0, Maximum = 1, Height = 4, MinHeight = 4, CornerRadius = new(2), IsIndeterminate = i.Active && i.Fraction == null, IsVisible = i.Active || i.Status == Status.Paused && i.Fraction != null };
        var column = Ui.Column(5, title, bar, detail).Do(c => c.VerticalAlignment = VerticalAlignment.Center);
        if (i.NeedsLogin)
        {
            var menu = new MenuFlyout();
            void Option(string text, Action act) { var m = new MenuItem { Header = text }; m.Click += (_, _) => act(); menu.Items.Add(m); }
            Option(Tr("Pelo navegador do Drop", "With Drop's browser"), () => BrowserWindow.Open(this, i.Page ?? i.Url));
            foreach (var (b, name) in Engine.Browsers) Option(Tr($"Usar login do {name}", $"Use {name}'s login"), () => store.UseLogin(b));
            column.Children.Add(new Button { Content = Tr("Entrar na conta…", "Sign in…"), Flyout = menu, CornerRadius = new(14), Padding = new(12, 4) });
        }
        var actions = Ui.Line(2);
        void Act(bool when, string icon, string help, Action act) { if (when) actions.Children.Add(Ui.Plain(icon, help, act)); }
        if (!i.Active && i.Completes == null)
        {
            var edit = Ui.Plain(Ui.Gear, Tr("Mudar formato, qualidade, legendas e pasta", "Change format, quality, subtitles and folder"), () => { });
            var flyout = new Flyout { Content = new Border { Width = 420, Padding = new(6), Child = Ui.OptionsBar(() => store.Queue.Find(q => q.Id == id)?.Options ?? i.Options, o => store.Edit(id, o), !i.Began) } };
            edit.Flyout = flyout;
            actions.Children.Add(edit);
        }
        Act(i.Active || i.Status == Status.Waiting, Ui.Pause, Tr("Pausar", "Pause"), () => store.Pause(id));
        Act(i.Status == Status.Paused, Ui.Play, Tr("Continuar", "Resume"), () => store.Resume(id));
        Act(i.Status == Status.Failed, Ui.Again, Tr("Tentar de novo", "Try again"), () => store.Resume(id));
        Act(true, Ui.Close, Tr("Remover da fila", "Remove from queue"), () => store.Remove(id));
        return (Ui.Row(Ui.Columns("Auto,*,Auto", Cover(i), column, actions)), x =>
        {
            title.Text = x.Headline; bar.Value = x.Fraction ?? 0;
            detail.Text = x.Note;
        });
    }

    (Control, Action<Item>) HistoryRow(Item i)
    {
        var id = i.Id;
        var title = Ui.Text(i.Headline, 14, null, FontWeight.Medium);
        var detail = Ui.Text("", 12, Ui.Dim);
        var actions = Ui.Line(2);
        if (i.Options is { Playlist: true, OnlyNew: true }) actions.Children.Add(Ui.Plain(Ui.Again, Tr("Procurar vídeos novos", "Check for new videos"), () => { store.CheckNew(i); Show(false); }));
        if (i.Files.FirstOrDefault(File.Exists) is { } file)
        {
            actions.Children.Add(Ui.Plain(Ui.Play, Tr("Abrir", "Open"), () => Engine.Open(file)));
            actions.Children.Add(Ui.Plain(Ui.Folder, Tr("Mostrar na pasta", "Show in folder"), () => Engine.Reveal(file)));
        }
        actions.Children.Add(Ui.Plain(Ui.Close, Tr("Tirar do histórico", "Remove from history"), () => store.Forget(id)));
        return (Ui.Row(Ui.Columns("Auto,*,Auto", Cover(i), Ui.Column(5, title, detail).Do(c => c.VerticalAlignment = VerticalAlignment.Center), actions)), x =>
            detail.Text = string.Join(" · ", new[] { x.Site, Ui.Label(x.Options.Format), Day(x.Added), x.NothingNew || x.Files.Any(File.Exists) ? x.Remark : Tr("arquivo não encontrado", "file not found") }.Where(t => !string.IsNullOrEmpty(t))));
    }
}

public static class Fluent { public static T Do<T>(this T x, Action<T> f) { f(x); return x; } }

public sealed class SettingsWindow : Window
{
    public SettingsWindow() { Build(); Store.Shared.LanguageChanged += Build; Updater.Changed += EngineLater; Closed += (_, _) => { Store.Shared.LanguageChanged -= Build; Updater.Changed -= EngineLater; Store.Shared.Save(); }; }

    readonly ContentControl engine = new();
    readonly TextBlock engineStatus = Ui.Text("", 12, Ui.Dim).Do(t => t.TextWrapping = TextWrapping.Wrap);
    void EngineLater() => Dispatcher.UIThread.Post(ShowEngine);
    /// <summary>Lista de versões do motor; é refeita quando uma chega ou é escolhida.</summary>
    void ShowEngine()
    {
        var pinned = Updater.Pinned;
        engine.Content = Ui.Line(10,
            Ui.Choice(Tr("Versão do motor", "Engine version"),
                [("", Tr("Sempre a mais nova", "Always the latest") + (pinned == "" ? $" ({Updater.Current.Version})" : "")),
                 .. Updater.Available.Select(i => (i.Version, i.Version == Updater.Bundled.Version ? i.Version + " (original)" : i.Version))],
                pinned, v => Dispatcher.UIThread.Post(() => Updater.Choose(v))),
            Ui.Button(Tr("Procurar agora", "Check now"), () => _ = Task.Run(() => Updater.Update())).Do(b => b.IsEnabled = !Updater.Busy));
        engineStatus.Text = Updater.Status; engineStatus.IsVisible = Updater.Status != "";
    }

    /// <summary>Monta a janela; roda de novo quando o idioma muda.</summary>
    void Build()
    {
        var s = Store.Shared; var d = s.Data;
        Title = Tr("Ajustes", "Settings"); Width = 520; SizeToContent = SizeToContent.Height; CanResize = false; WindowStartupLocation = WindowStartupLocation.CenterOwner;
        static Control Field(string name, Control c) => Ui.Columns("*,Auto", Ui.Text(name), c);
        static TextBlock Note(string t) => Ui.Text(t, 12, Ui.Dim).Do(x => x.TextWrapping = TextWrapping.Wrap);
        static NumericUpDown Number(int v, int max, Action<int> set)
        {
            var n = new NumericUpDown { Minimum = 1, Maximum = max, Value = v, Increment = 1, FormatString = "0", Width = 130 };
            n.ValueChanged += (_, e) => { if (e.NewValue is { } x) set((int)x); };
            return n;
        }
        var folder = Ui.Text(d.Folder, 13, Ui.Dim); folder.MaxWidth = 230; ToolTip.SetTip(folder, d.Folder);
        var choose = Ui.Button(Tr("Escolher…", "Choose…"), async () =>
        {
            if (await Ui.AskFolder(d.Folder) is { } p) { folder.Text = p; ToolTip.SetTip(folder, p); s.SetDefaults(x => x.Folder = p); }
        });
        var status = Note(""); status.IsVisible = false;
        var limitNote = Note(Tr("Vale para cada download, a partir do próximo; vários ao mesmo tempo somam. Trechos não seguem o limite.", "Applies to each download, starting with the next one; simultaneous downloads add up. Clips don't follow the limit."));
        limitNote.IsVisible = d.SpeedLimit > 0;
        foreach (Control c in new Control[] { engine, engineStatus }) (c.Parent as Panel)?.Children.Remove(c);   // saem da montagem anterior
        ShowEngine();
        Ui.Dress(this, Ui.Column(16,
            // O redesenho espera a lista terminar de avisar a escolha.
            Field(Tr("Idioma do app", "App language"), Ui.Choice(Tr("Idioma do app", "App language"), [("pt", "Português"), ("en", "English")], d.Language, l => Dispatcher.UIThread.Post(() => s.SetLanguage(l)))),
            Field(Tr("Pasta padrão", "Default folder"), Ui.Line(10, folder, choose)),
            Field(Tr("Idioma padrão das legendas", "Default subtitle language"), Ui.Choice(Tr("Idioma padrão das legendas", "Default subtitle language"),
                SubtitleLanguage.Choices(d.SubtitleDefault).Select(l => (l, SubtitleLanguage.Name(l))).ToArray(), d.SubtitleDefault, l => s.SetDefaults(x => x.SubtitleDefault = l))),
            Field(Tr("Downloads ao mesmo tempo", "Simultaneous downloads"), Number(d.MaxConcurrent, 8, v => d.MaxConcurrent = v)),
            Field(Tr("Partes simultâneas por download", "Simultaneous parts per download"), Number(d.Fragments, 16, v => d.Fragments = v)),
            Field(Tr("Limite de velocidade", "Speed limit"), Ui.Choice(Tr("Limite de velocidade", "Speed limit"),
                [(0, Tr("Sem limite", "No limit")), .. new[] { 500, 1000, 2000, 5000, 10_000, 20_000 }.Select(k => (k, Engine.Size(k * 1000.0) + "/s"))], d.SpeedLimit, v => { d.SpeedLimit = v; s.Save(); limitNote.IsVisible = v > 0; })),
            limitNote,
            Field(Tr("Usar também o login do", "Also use login from"), Ui.Choice(Tr("Navegador", "Browser"), [("", Tr("Nenhum outro", "No other browser")), .. Engine.Browsers], d.Browser, s.SetBrowser)),
            Note(OperatingSystem.IsWindows() ? Tr("Quando um site exige conta, o Drop usa o login feito no navegador dele. Se escolher outro, ele é lido primeiro. No Windows, o Chrome e o Edge não permitem essa leitura.", "When a site requires an account, Drop uses the login from its own browser. If you choose another, it is read first. On Windows, Chrome and Edge don't allow this.")
                : Tr("Quando um site exige conta, o Drop usa o login feito no navegador dele. Se escolher outro, os cookies desse navegador são lidos primeiro.", "When a site requires an account, Drop uses the login from its own browser. If you choose another, that browser's cookies are read first.")),
            Field(Tr("Navegador do Drop", "Drop's browser"), Ui.Button(Tr("Sair das contas e limpar dados", "Sign out and clear data"), async () => { await BrowserWindow.ClearData(); status.Text = Tr("Contas do navegador do Drop encerradas.", "Signed out of all accounts in Drop's browser."); status.IsVisible = true; })),
            status,
            Field(Tr("Motor", "Engine"), engine), engineStatus,
            Note(Tr("O Drop procura um motor (yt-dlp) mais novo toda vez que abre e confere o arquivo oficial antes de instalar. Se um site parar de funcionar depois disso, escolha uma versão anterior.", "Drop looks for a newer engine (yt-dlp) every time it opens and verifies the official file before installing. If a site stops working after that, choose an earlier version."))).Do(c => c.Margin = new(24)));
    }
}
