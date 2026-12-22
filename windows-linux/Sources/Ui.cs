using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Controls.Shapes;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform;
using Avalonia.Styling;
using static DropApp.Language;
using Path = Avalonia.Controls.Shapes.Path;

namespace DropApp;

/// <summary>Peças visuais: vidro translúcido, cantos redondos, um só tom de destaque.</summary>
public static class Ui
{
    public static readonly Color Accent = Color.Parse("#6E62F5");
    public static readonly IBrush AccentBrush = new SolidColorBrush(Accent);
    static readonly IBrush Glass = new SolidColorBrush(Colors.White, 0.08), Edge = new SolidColorBrush(Colors.White, 0.14), Card = new SolidColorBrush(Colors.White, 0.055);
    public static readonly IBrush Dim = new SolidColorBrush(Colors.White, 0.62), Red = new SolidColorBrush(Color.Parse("#FF7A7A"));

    // Ícones em traço, numa grade de 24.
    public const string Down = "M12 5v14M6 13l6 6 6-6", Globe = "M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18M3 12h18M12 3c3 3 3.6 6 3.6 9s-.6 6-3.6 9c-3-3-3.6-6-3.6-9s.6-6 3.6-9",
        Gear = "M4 7h9M17 7h3M15 5v4M4 17h3M11 17h9M9 15v4", Close = "M6 6l12 12M18 6L6 18", Pause = "M9 5v14M15 5v14", Play = "M8 5l11 7-11 7z",
        Again = "M19 12a7 7 0 1 1-2.2-5.1M19 4v4h-4", Folder = "M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z", List = "M9 6h11M9 12h11M9 18h11M4 6h.5M4 12h.5M4 18h.5",
        Back = "M15 5l-7 7 7 7", Next = "M9 5l7 7-7 7", Film = "M4 5h16v14H4zM8 5v14M16 5v14M4 12h16", Note = "M9 18V6l10-2v12M9 18a2.5 2.5 0 1 1-5 0a2.5 2.5 0 1 1 5 0M19 16a2.5 2.5 0 1 1-5 0a2.5 2.5 0 1 1 5 0";

    public static Control Icon(string data, double size = 16, IBrush? brush = null) => new Viewbox
    {
        Width = size, Height = size,
        Child = new Canvas { Width = 24, Height = 24, Children = { new Path { Data = Geometry.Parse(data), Stroke = brush ?? Brushes.White, StrokeThickness = 1.9, StrokeLineCap = PenLineCap.Round, StrokeJoin = PenLineJoin.Round } } },
    };
    public static TextBlock Text(string s, double size = 14, IBrush? brush = null, FontWeight weight = FontWeight.Normal) =>
        new() { Text = s, FontSize = size, Foreground = brush ?? Brushes.White, FontWeight = weight, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };

    static T Style<T>(this T b, string label, Action click, bool accent) where T : Button
    {
        b.CornerRadius = new(17); b.MinHeight = 34; b.BorderThickness = new(1);
        b.Background = accent ? AccentBrush : Glass; b.BorderBrush = Edge; b.Foreground = Brushes.White;
        b.VerticalContentAlignment = VerticalAlignment.Center; b.HorizontalContentAlignment = HorizontalAlignment.Center;
        Avalonia.Automation.AutomationProperties.SetName(b, label);
        b.Click += (_, _) => click();
        return b;
    }
    public static Button Button(string label, Action click, bool accent = false) =>
        new Button { Content = new TextBlock { Text = label, TextTrimming = TextTrimming.CharacterEllipsis }, Padding = new(16, 0) }.Style(label, click, accent);
    public static Button Round(string icon, string help, Action click, bool accent = false, double size = 34)
    {
        var b = new Button { Content = Icon(icon, size * 0.47), Width = size, Height = size, Padding = new(0) }.Style(help, click, accent);
        b.MinHeight = size; b.CornerRadius = new(size / 2);
        ToolTip.SetTip(b, help);
        return b;
    }
    public static Button Plain(string icon, string help, Action click)
    {
        var b = Round(icon, help, click, false, 30);
        b.Background = Brushes.Transparent; b.BorderThickness = new(0);
        return b;
    }
    public static ComboBox Choice<T>(string label, (T Value, string Text)[] items, T value, Action<T> set)
    {
        var c = new ComboBox { ItemsSource = items.Select(i => i.Text).ToArray(), CornerRadius = new(17), MinHeight = 34, Padding = new(14, 0, 0, 0), Background = Glass, BorderBrush = Edge, SelectedIndex = Array.FindIndex(items, i => Equals(i.Value, value)) };
        Avalonia.Automation.AutomationProperties.SetName(c, label);
        ToolTip.SetTip(c, label);
        c.SelectionChanged += (_, _) => { if (c.SelectedIndex >= 0) set(items[c.SelectedIndex].Value); };
        return c;
    }
    public static TextBox Input(string hint) => new()
    {
        PlaceholderText = hint, Background = Brushes.Transparent, BorderThickness = new(0), VerticalContentAlignment = VerticalAlignment.Center, FontSize = 15,
        Resources = { ["TextControlBackgroundFocused"] = Brushes.Transparent, ["TextControlBackgroundPointerOver"] = Brushes.Transparent, ["TextControlBorderThemeThicknessFocused"] = new Thickness(0) },
    };
    public static Border Pill(Control child, double radius = 24) => new() { Child = child, CornerRadius = new(radius), Background = Glass, BorderBrush = Edge, BorderThickness = new(1), Padding = new(8, 4) };
    public static Border Row(Control child) => new() { Child = child, CornerRadius = new(18), Background = Card, Padding = new(10) };
    public static StackPanel Line(double gap, params Control[] c) { var p = new StackPanel { Orientation = Orientation.Horizontal, Spacing = gap, VerticalAlignment = VerticalAlignment.Center }; p.Children.AddRange(c); return p; }
    public static StackPanel Column(double gap, params Control[] c) { var p = new StackPanel { Spacing = gap }; p.Children.AddRange(c); return p; }
    public static T At<T>(this T c, int column = 0, int row = 0) where T : Control { Grid.SetColumn(c, column); Grid.SetRow(c, row); return c; }
    public static Grid Columns(string spec, params Control[] c) { var g = new Grid { ColumnDefinitions = new(spec), ColumnSpacing = 12 }; for (var i = 0; i < c.Length; i++) g.Children.Add(c[i].At(i)); return g; }
    public static Control Empty(string icon, string title, string text) => new StackPanel
    {
        Spacing = 8, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, Margin = new(24),
        Children = { Icon(icon, 40, AccentBrush), new TextBlock { Text = title, FontSize = 18, FontWeight = FontWeight.Medium, HorizontalAlignment = HorizontalAlignment.Center },
            new TextBlock { Text = text, Foreground = Dim, TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center } },
    };
    public static Border Cover(double w, double h, bool audio, IImage? image) => new()
    {
        Width = w, Height = h, CornerRadius = new(10), ClipToBounds = true, Background = image != null ? new ImageBrush(image as IImageBrushSource) { Stretch = Stretch.UniformToFill } : Glass,
        Child = image != null ? null : Icon(audio ? Note : Film, 20, Dim),
    };

    /// <summary>Janela com vidro do sistema quando existe (Windows 11, alguns Linux) e luzes suaves ao fundo.</summary>
    public static void Dress(Window w, Control content)
    {
        w.RequestedThemeVariant = ThemeVariant.Dark;
        w.TransparencyLevelHint = [WindowTransparencyLevel.Mica, WindowTransparencyLevel.AcrylicBlur, WindowTransparencyLevel.None];
        w.Background = Brushes.Transparent;
        w.TransparencyBackgroundFallback = new SolidColorBrush(Color.Parse("#1D1C26"));
        using (var s = AssetLoader.Open(new Uri("avares://Drop/Assets/drop.png"))) w.Icon = new WindowIcon(s);
        static Border Light(string color, double x, double y, double r) => new()
        {
            IsHitTestVisible = false,
            Background = new RadialGradientBrush
            {
                Center = new(x, y, RelativeUnit.Relative), GradientOrigin = new(x, y, RelativeUnit.Relative), RadiusX = new(r, RelativeUnit.Relative), RadiusY = new(r, RelativeUnit.Relative),
                GradientStops = { new(Color.Parse(color), 0), new(Color.FromArgb(0, 0x1D, 0x1C, 0x26), 1) },
            },
        };
        w.Content = new Panel { Children = { new Border { Background = new SolidColorBrush(Color.Parse("#1D1C26"), 0.9) }, Light("#665A4FF0", 0.12, 0, 0.75), Light("#3D29B6D8", 0.9, 0.08, 0.6), Light("#26E0608A", 0.75, 1, 0.6), content } };
    }

    static (int, string)[] Heights => [(0, Tr("Qualidade máxima", "Highest quality")), .. new[] { 2160, 1440, 1080, 720, 480, 360 }.Select(h => (h, Tr("Até ", "Up to ") + (h == 2160 ? "4K" : $"{h}p")))];
    public static string Label(OutputFormat f) => f switch
    {
        OutputFormat.Mp4 => Tr("MP4 (compatível)", "MP4 (compatible)"), OutputFormat.Best => Tr("Melhor qualidade", "Best quality"),
        OutputFormat.Mp3 => Tr("Só áudio (MP3)", "Audio only (MP3)"), _ => Tr("Só áudio (M4A)", "Audio only (M4A)"),
    };
    /// <summary>Nome curto de uma pasta; a raiz de um disco aparece inteira.</summary>
    static string FolderName(string f) => System.IO.Path.GetFileName(f.TrimEnd('/', '\\')) is { Length: > 0 } n ? n : f;
    public static async Task<string?> AskFolder(string current)
    {
        var w = ((Avalonia.Controls.ApplicationLifetimes.IClassicDesktopStyleApplicationLifetime)Application.Current!.ApplicationLifetime!).MainWindow!;
        var r = await w.StorageProvider.OpenFolderPickerAsync(new()
        {
            Title = Tr("Escolher pasta", "Choose folder"), SuggestedStartLocation = Directory.Exists(current) ? await w.StorageProvider.TryGetFolderFromPathAsync(new Uri(current)) : null,
        });
        return r.FirstOrDefault() is { } f ? Avalonia.Platform.Storage.StorageProviderExtensions.TryGetLocalPath(f) : null;
    }
    static ToggleButton Toggle(string label, bool on, Action<bool> set)
    {
        var t = new ToggleButton { Content = label, IsChecked = on, CornerRadius = new(17), MinHeight = 34, Padding = new(16, 0), BorderThickness = new(1), BorderBrush = Edge, VerticalContentAlignment = VerticalAlignment.Center };
        t.IsCheckedChanged += (_, _) => set(t.IsChecked == true);
        return t;
    }

    /// <summary>As opções da próxima entrada na fila, iguais na janela principal e no navegador.</summary>
    public static WrapPanel SharedOptions() => OptionsBar(() => Store.Shared.Data.Options, Store.Shared.SetOptions);

    /// <summary>Formato, qualidade, legendas, playlist e pasta. "movable" é falso depois que o download começou: o arquivo parcial já está na pasta.</summary>
    public static WrapPanel OptionsBar(Func<Options> get, Action<Options> set, bool movable = true)
    {
        var p = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center, ItemsAlignment = WrapPanelItemsAlignment.Center, ItemSpacing = 8, LineSpacing = 8 };
        var d = Store.Shared.Data;
        object? shown = null;
        object Now() => (get(), d.Folder, d.SubtitleDefault, d.Language);
        // Depois do evento do controle: ele não pode sumir enquanto ainda avisa a mudança.
        void Later() => Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (!Now().Equals(shown)) Build(); });
        void Change(Options o) { set(o); Later(); }
        // Digitar não pode refazer a barra: o campo perderia o cursor.
        Border ClipFields()
        {
            Border box = null!;
            TextBox Field(string hint, string name, string text, Func<Options, string, Options> with)
            {
                var t = new TextBox
                {
                    Text = text, PlaceholderText = hint, Width = 66, MinWidth = 0, MinHeight = 28, FontSize = 14, Padding = new(4, 0), Background = Brushes.Transparent, BorderThickness = new(0),
                    HorizontalContentAlignment = HorizontalAlignment.Center, VerticalContentAlignment = VerticalAlignment.Center,
                    Resources = { ["TextControlBackgroundFocused"] = Brushes.Transparent, ["TextControlBackgroundPointerOver"] = Brushes.Transparent, ["TextControlBorderThemeThicknessFocused"] = new Thickness(0) },
                };
                Avalonia.Automation.AutomationProperties.SetName(t, name);
                t.TextChanged += (_, _) => { var v = t.Text ?? ""; if (with(get(), v) is var o && o != get()) { set(o); shown = Now(); Mark(); } };
                return t;
            }
            void Mark() { var o = get(); box.BorderBrush = o.Clip == null && (o.ClipFrom + o.ClipTo).Trim() != "" ? Red : Edge; }
            box = Pill(Line(2, Field("0:00", Tr("Início do trecho", "Clip start"), get().ClipFrom, (o, v) => o with { ClipFrom = v }), Text(Tr("até", "to"), 13, Dim),
                Field(Tr("fim", "end"), Tr("Fim do trecho", "Clip end"), get().ClipTo, (o, v) => o with { ClipTo = v })), 17);
            box.Padding = new(8, 2); Mark();
            ToolTip.SetTip(box, Tr("Por exemplo, 10:00 até 15:30. Deixe um dos lados vazio para usar o começo ou o fim do vídeo.", "For example, 10:00 to 15:30. Leave one side empty to use the video's beginning or end."));
            return box;
        }
        void Build()
        {
            shown = Now();
            var o = get();
            p.Children.Clear();
            p.Children.Add(Choice(Tr("Formato", "Format"), Enum.GetValues<OutputFormat>().Select(f => (f, Label(f))).ToArray(), o.Format, f => Change(get() with { Format = f })));
            if (o.IsAudio) p.Children.Add(Choice(Tr("Qualidade do áudio", "Audio quality"), [(0, Tr("Qualidade máxima", "Highest quality")), (320, "320 kbps"), (192, "192 kbps"), (128, "128 kbps")], o.AudioKbps, k => Change(get() with { AudioKbps = k })));
            else
            {
                p.Children.Add(Choice(Tr("Qualidade do vídeo", "Video quality"), Heights, o.MaxHeight, h => Change(get() with { MaxHeight = h })));
                p.Children.Add(Choice(Tr("Legendas", "Subtitles"), [(SubtitleMode.None, Tr("Sem legendas", "No subtitles")), (SubtitleMode.File, Tr("Legendas em .srt", "Subtitles in .srt")), (SubtitleMode.Embedded, Tr("Legendas no vídeo", "Embedded subtitles"))], o.Subtitles, s => Change(get() with { Subtitles = s })));
                if (o.Subtitles != SubtitleMode.None)
                    p.Children.Add(Choice(Tr("Idioma das legendas", "Subtitle language"),
                        [("", $"{Tr("Padrão", "Default")}: {SubtitleLanguage.Short(d.SubtitleDefault)}"), .. SubtitleLanguage.Choices(o.SubtitleLanguages).Select(l => (l, SubtitleLanguage.Name(l)))],
                        o.SubtitleLanguages, l => Change(get() with { SubtitleLanguages = l })));
            }
            if (!o.Clips) p.Children.Add(Choice(Tr("Capítulos, quando o vídeo tiver", "Chapters, when the video has them"),
                [(ChapterMode.Keep, Tr("Com capítulos", "With chapters")), (ChapterMode.None, Tr("Sem capítulos", "No chapters")), (ChapterMode.Split, Tr("Separar por capítulo", "Split by chapter"))], o.Chapters, c => Change(get() with { Chapters = c }))
                .Do(c => ToolTip.SetTip(c, Tr("Capítulos, quando o vídeo tiver. Ao separar, o vídeo inteiro também fica.", "Chapters, when the video has them. When splitting, the full video is kept too."))));
            if (!o.Playlist)
            {
                p.Children.Add(Toggle(Tr("Só um trecho", "Just a clip"), o.ClipOn, on => Change(on ? get() with { ClipOn = true } : get().NoClip())).Do(t => ToolTip.SetTip(t, Tr("Baixar só uma parte do vídeo", "Download only part of the video"))));
                if (o.ClipOn) p.Children.Add(ClipFields());
            }
            p.Children.Add(Toggle(Tr("Playlist inteira", "Whole playlist"), o.Playlist, on => Change(get() with { Playlist = on })));
            if (o.Playlist) p.Children.Add(Toggle(Tr("Só os novos", "Only new ones"), o.OnlyNew, on => Change(get() with { OnlyNew = on }))
                .Do(t => ToolTip.SetTip(t, Tr("Pula o que você já baixou desta playlist ou canal com esta opção ligada, mesmo que tenha apagado o arquivo", "Skips what you already downloaded from this playlist or channel with this option on, even if you deleted the file"))));
            if (!movable) return;
            const string other = "?";
            var chosen = o.Destination;
            p.Children.Add(Choice(o.Playlist ? Tr("Pasta da playlist", "Playlist folder") : Tr("Pasta de destino", "Destination folder"),
                [("", $"{Tr("Pasta padrão", "Default folder")}: {FolderName(d.Folder)}"), .. d.RecentFolders.Union(chosen == null ? [] : [chosen]).Select(f => (f, Tr("Pasta: ", "Folder: ") + FolderName(f))), (other, Tr("Escolher outra pasta…", "Choose another folder…"))],
                chosen ?? "", async f =>
                {
                    if (f != other) { Change(get().To(f == "" ? null : f)); return; }
                    var picked = await AskFolder(chosen ?? d.Folder);
                    if (picked != null) { Store.Shared.Remember(picked); set(get().To(picked)); }
                    shown = null; Later();   // mesmo cancelando, a lista volta para a pasta atual
                }).Do(c => ToolTip.SetTip(c, chosen ?? d.Folder)));
            if (!o.Playlist) return;
            p.Children.Add(Choice(Tr("Nome dos vídeos da playlist", "Names of the playlist's videos"),
                [(PlaylistNames.Number, Tr("01 - Vídeo", "01 - Video")), (PlaylistNames.Playlist, Tr("Playlist - Vídeo", "Playlist - Video")), (PlaylistNames.Both, Tr("Playlist - 01 - Vídeo", "Playlist - 01 - Video")), (PlaylistNames.Title, Tr("Só o nome do vídeo", "Video name only"))],
                o.Names, n => Change(get() with { Names = n })));
            p.Children.Add(Toggle(Tr("Criar subpasta", "Create subfolder"), !o.Loose, on => Change(get() with { Loose = !on })).Do(t => ToolTip.SetTip(t, Tr("Subpasta com o nome da playlist", "Subfolder named after the playlist"))));
        }
        Build();
        p.AttachedToVisualTree += (_, _) => { Store.Shared.OptionsChanged += Later; Later(); };
        p.DetachedFromVisualTree += (_, _) => Store.Shared.OptionsChanged -= Later;
        return p;
    }
}
