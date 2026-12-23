using System.Text.Json;
using System.Text.Json.Serialization;
using Avalonia.Threading;
using static DropApp.Language;

namespace DropApp;

public sealed class Saved
{
    public Options Options { get; set; } = new();
    public string Folder { get; set; } = "";
    public int MaxConcurrent { get; set; } = 3;
    public int Fragments { get; set; } = 4;
    public int SpeedLimit { get; set; }         // de cada download, em KB/s (0 = sem limite)
    public string Browser { get; set; } = "";   // navegador cujo login é usado (vazio = nenhum)
    public string SubtitleDefault { get; set; } = "";
    public string Language { get; set; } = "pt";
    public List<string> RecentFolders { get; set; } = [];
    public List<Item> Queue { get; set; } = [];
    public List<Item> History { get; set; } = [];
}

[JsonSourceGenerationOptions(UseStringEnumConverter = true)]
[JsonSerializable(typeof(Saved))]
[JsonSerializable(typeof(Options), TypeInfoPropertyName = "DropOptions")]
partial class SavedJson : JsonSerializerContext;

/// <summary>Fila, histórico e ajustes. Só é usada na thread da interface.</summary>
public sealed class Store
{
    public static readonly Store Shared = new();
    public readonly Saved Data;
    public event Action? Changed;
    /// <summary>Opções ou padrões mudaram: as barras de opções se redesenham.</summary>
    public event Action? OptionsChanged;
    public event Action? LanguageChanged;
    public List<Item> Queue => Data.Queue;
    public List<Item> History => Data.History;

    readonly Dictionary<Guid, CancellationTokenSource> running = [];
    readonly Dictionary<string, DateTime> cooldown = [];   // site → quando pode voltar a pedir
    static string FilePath => Path.Combine(Engine.Home, "drop.json");

    Store()
    {
        try { Data = JsonSerializer.Deserialize(File.ReadAllText(FilePath), SavedJson.Default.Saved) ?? new(); }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException)
        {
            if (e is JsonException) File.Copy(FilePath, FilePath + ".danificado", true);
            Data = new();
        }
        if (Data.Folder == "") Data.Folder = Engine.DownloadsFolder();
        DropApp.Language.English = Data.Language == "en";
        if (Data.SubtitleDefault == "")
        {
            // Até a versão 1.1 o idioma padrão ficava junto das opções, em código.
            var old = Data.Options.SubtitleLanguages;
            Data.SubtitleDefault = old is "" or "pt.*,en" ? "pt,en" : old;
            Data.Options = Data.Options with { SubtitleLanguages = "" };
        }
        // Downloads interrompidos ao fechar voltam pausados, prontos para continuar.
        foreach (var i in Queue)
        {
            if (i.Status != Status.Failed) i.Status = Status.Paused;
            i.RetryAt = i.HeldUntil = null;
        }
    }

    public void Save()
    {
        if (History.Count > 500) History.RemoveRange(500, History.Count - 500);
        Directory.CreateDirectory(Engine.Home);
        File.WriteAllText(FilePath + ".novo", JsonSerializer.Serialize(Data, SavedJson.Default.Saved));
        File.Move(FilePath + ".novo", FilePath, true);
    }
    void Commit() { Save(); Pump(); Changed?.Invoke(); }
    Item? Find(Guid id) => Queue.Find(i => i.Id == id);

    public void SetOptions(Options o) { Data.Options = o; Save(); OptionsChanged?.Invoke(); }
    public void SetDefaults(Action<Saved> change) { change(Data); Save(); OptionsChanged?.Invoke(); }
    public void SetLanguage(string l) { Data.Language = l; DropApp.Language.English = l == "en"; Save(); Updater.ClearStatus(); LanguageChanged?.Invoke(); OptionsChanged?.Invoke(); }
    public void Remember(string folder)
    {
        Data.RecentFolders = [folder, .. Data.RecentFolders.Where(f => f != folder).Take(4)];
        Save();
    }
    /// <summary>Troca "padrão" pelo valor de agora: mudar os Ajustes depois não mexe no que já está na fila.</summary>
    public Options Resolved(Options o) => (o.Playlist ? o.NoClip() : o with { OnlyNew = false }) with
    {
        SubtitleLanguages = o.SubtitleLanguages == "" ? Data.SubtitleDefault : o.SubtitleLanguages,
        Folder = o.Folder ?? Data.Folder, PlaylistFolder = o.PlaylistFolder ?? Data.Folder,
    };

    /// <summary>O que falta para o trecho escolhido valer.</summary>
    public string? ClipIssue => Data.Options is not { Clips: true, Clip: null } o ? null
        : o.ClipFrom.Trim() + o.ClipTo.Trim() == "" ? Tr("Preencha o início ou o fim do trecho.", "Fill in the start or end of the clip.")
        : Tr("Confira o trecho: use o formato 10:00, com o fim depois do início.", "Check the clip: use the 10:00 format, with the end after the start.");
    /// <summary>O trecho é de um vídeo só: não pode valer para o próximo link.</summary>
    public void ClearClip() { if (Data.Options.ClipOn) SetOptions(Data.Options.NoClip()); }

    /// <summary>Procura de novo em uma playlist já baixada e traz só o que entrou depois.</summary>
    public void CheckNew(Item old)
    {
        if (Queue.Any(q => q.Url == old.Url && q.Options == old.Options)) return;
        Queue.Add(new Item { Url = old.Url, Options = old.Options, Folder = old.Folder, Title = old.Title, Thumbnail = old.Thumbnail, Site = old.Site, Session = old.Session, Page = old.Page, Name = old.Name });
        Commit();
    }

    public int Add(string text)
    {
        var o = Resolved(Data.Options);
        var fresh = Engine.Links(text).Where(u => !Queue.Any(q => q.Url == u && q.Options == o)).ToList();
        Queue.AddRange(fresh.Select(u => new Item { Url = u, Options = o, Folder = o.Destination!, Title = u }));
        ClearClip();
        Commit();
        return fresh.Count;
    }

    public void AddFromBrowser(string url, string? page = null, string? name = null, string? title = null, string? thumbnail = null, bool session = true)
    {
        var o = Resolved(Data.Options);
        // Itens avulsos escolhidos com "Playlist inteira" ligado vão para a pasta que a tela mostrava.
        if (page != null || title != null) o = o with { Folder = o.Destination, Playlist = false };
        // Um item que falhou por falta de login é refeito com a sessão do navegador.
        if (Queue.Find(q => q.Url == url && (q.Options == o || q.NeedsLogin)) is { } old)
        {
            old.Session |= session;
            if (old.Status is Status.Failed or Status.Paused) Resume(old.Id);
            return;
        }
        Queue.Add(new Item
        {
            Url = url, Options = o, Folder = o.Destination!, Page = page, Name = name, Thumbnail = thumbnail,
            Title = new[] { title, name, url }.First(t => !string.IsNullOrEmpty(t))!, Session = session,
        });
        Commit();
    }

    // Outro trecho ou uma busca por novidades não é repetição.
    public bool AlreadyDownloaded(string text) => !Data.Options.Clips && !(Data.Options.Playlist && Data.Options.OnlyNew) && Engine.Links(text) is var l && History.Any(h => l.Contains(h.Url) && h.Files.Any(File.Exists));

    public void Pause(Guid id)
    {
        if (Find(id) is { } i) i.Status = Status.Paused;
        Stop(id); Commit();
    }
    public void Resume(Guid id)
    {
        if (Find(id) is not { } i) return;
        // Pedido da pessoa vale mais que a espera automática.
        if (Engine.Site(i.Url) is { } s)
        {
            cooldown.Remove(s);
            foreach (var j in Queue.Where(j => j.RetryAt == null && Engine.Site(j.Url) == s)) j.HeldUntil = null;
        }
        // A pessoa pode ter liberado o acesso ao outro navegador.
        if (i is { Status: Status.Failed, Refused: Problem.Browser }) { unreadable = false; i.Session = false; }
        i.Status = Status.Waiting; i.Error = null; i.Problem = null; i.RetryAt = i.HeldUntil = null; i.Attempts = 0; i.Refused = null;
        Commit();
    }
    /// <summary>Troca formato, qualidade, legendas ou pasta de um item que ainda não está baixando.</summary>
    public void Edit(Guid id, Options o)
    {
        o = Resolved(o);
        if (Find(id) is not { } i || i.Active || i.Options == o) return;
        // O arquivo parcial é de outro formato: continuar dele estragaria o vídeo.
        if (i.Options.Format != o.Format || i.Options.MaxHeight != o.MaxHeight || i.Options.Clip != o.Clip) { i.Restart = true; i.Fraction = null; }
        i.Options = o;
        // Depois de começar, a pasta fica: o arquivo parcial está nela.
        if (!i.Began) i.Folder = o.Destination!;
        Commit();
    }
    public void UseLogin(string browser)
    {
        SetBrowser(browser);
        foreach (var i in Queue.Where(q => q.NeedsLogin).ToList()) { i.Session = false; Resume(i.Id); }
    }
    public void SetBrowser(string browser) { Data.Browser = browser; unreadable = false; Save(); }
    bool unreadable;   // não deu para ler o login do outro navegador: não insistir a cada link
    /// <summary>Outro navegador lido primeiro. O do Drop entra sozinho quando este falha ou o site exige conta.</summary>
    public string LoginSource => unreadable ? "" : Data.Browser;
    public void Remove(Guid id) { Stop(id); Queue.RemoveAll(i => i.Id == id); Commit(); }
    public void Forget(Guid id) { History.RemoveAll(i => i.Id == id); Commit(); }
    public void ClearHistory() { History.Clear(); Commit(); }
    void Stop(Guid id) { if (running.TryGetValue(id, out var c)) c.Cancel(); }
    /// <summary>Encerra tudo e espera os processos saírem (no máximo alguns segundos).</summary>
    public async Task StopAll()
    {
        foreach (var c in running.Values) c.Cancel();
        for (var i = 0; i < 50 && running.Count > 0; i++) await Task.Delay(100);
        Save();
    }

    void Pump()
    {
        var now = DateTime.Now;
        while (running.Count < Data.MaxConcurrent && Queue.Find(i => i.Status == Status.Waiting && !running.ContainsKey(i.Id) && !(i.RetryAt > now)
                   && !Queue.Any(q => q != i && q.Url == i.Url && q.Folder == i.Folder && running.ContainsKey(q.Id))   // usariam os mesmos arquivos temporários
                   && !(Engine.Site(i.Url) is { } s && cooldown.TryGetValue(s, out var c) && c > now)) is { } next)
        {
            // Sem o vídeo no lugar, buscar a legenda baixaria tudo de novo.
            if (next.Completes is { } done && History.Find(h => h.Id == done)?.Files.Any(File.Exists) != true) { Queue.Remove(next); continue; }
            _ = Start(next);
        }
    }

    async Task Start(Item i)
    {
        var id = i.Id;
        using var stop = running[id] = new CancellationTokenSource();
        i.Status = Status.Running; i.Detail = i.Options.Playlist ? Tr("Lendo a playlist…", "Reading the playlist…") : Tr("Analisando o link…", "Checking the link…");
        i.Fraction = null; i.Error = null; i.Problem = null; i.HeldUntil = null; i.MissingSubtitles = i.SubtitlesBusy = i.NoSubtitles = i.SomeFailed = i.Found = i.NothingNew = i.NoChapters = false;
        // "Só os novos" não repete o que já baixou antes de uma pausa: a lista continua de onde estava.
        if (!i.Options.OnlyNew) i.Files = [];
        string? cookies = null;
        var code = -1;
        var keeper = new Keeper();
        if (i.Options is { Clips: true, Clip: null }) { running.Remove(id); i.Status = Status.Failed; i.Problem = Problem.Clip; i.Error = ""; Changed?.Invoke(); return; }
        try
        {
            if (i.Session) cookies = await Session.CookieFile(i.Url, i.Page);
            if (i.Refused == Problem.Login && cookies == null)
            {
                // O site exige conta e ninguém entrou nela pelo Drop: repetir o pedido não adianta.
                running.Remove(id);
                if (i.Active) { i.Session = false; i.Refused = null; i.Status = Status.Failed; i.Problem = Problem.Login; i.Error = ""; }
                Commit(); return;
            }
            Engine.Listing? listing = null;
            if (i.Options.Playlist && !stop.IsCancellationRequested) listing = await Task.Run(() => Engine.List(i, i.Refused != null ? "" : LoginSource, cookies, stop.Token));
            i.Found = listing is { Single: false }; i.PlaylistTitle = listing?.Entries.Select(e => e.ListTitle).FirstOrDefault(t => t != "");
            if (!stop.IsCancellationRequested)
                code = await Task.Run(() => Engine.Run(Engine.Arguments(i, Data.Fragments, i.Refused != null ? "" : LoginSource, cookies, listing, Data.SpeedLimit), l =>
                {
                    keeper.Read(l);
                    if (Event.Parse(l) is { } e) Dispatcher.UIThread.Post(() => { if (!stop.IsCancellationRequested || e is Event.File) Apply(e, i); });   // um vídeo pode terminar no instante da pausa
                }, stop.Token));
        }
        catch (Exception e) when (e is IOException or System.ComponentModel.Win32Exception or UnauthorizedAccessException) { i.Problem = Problem.Start; i.Error = e.Message; }
        finally { keeper.Restore(); if (cookies != null) File.Delete(cookies); }
        // As últimas linhas ainda podem estar na fila da interface.
        await Dispatcher.UIThread.InvokeAsync(() => { }, DispatcherPriority.Background);
        running.Remove(id);
        if (Queue.Contains(i) && i.Active && !stop.IsCancellationRequested) Finished(i, code);
        Commit();
    }

    void Apply(Event e, Item i)
    {
        switch (e)
        {
            case Event.Meta m: i.Title = string.IsNullOrEmpty(i.Name) ? m.Title : i.Name; i.Thumbnail = m.Thumbnail ?? i.Thumbnail; i.Site = m.Site;
                if (i.Options.Clips) i.Detail = Tr("Baixando o trecho…", "Downloading the clip…");   // sem porcentagem: o motor não informa
                break;
            case Event.Progress p when i.Active:
                i.Status = Status.Running; i.Restart = false; i.Began = true;
                i.Fraction = p.Total > 0 ? Math.Min(p.Done / p.Total.Value, 1) : null; i.Detail = Engine.Describe(p); break;
            case Event.Processing when i.Status == Status.Running: i.Status = Status.Processing; i.Fraction = null; i.Detail = Tr("Finalizando arquivo…", "Finishing the file…"); break;
            case Event.File f when !i.Files.Contains(f.Path): i.Files.Add(f.Path); break;
            case Event.Error x: i.Error = x.Message; i.Problem = Problems.Find(x.Message) ?? (i.Options.Clips && x.Message.Contains("ffmpeg exited") ? Problem.Clip : null); break;
            case Event.NoChapters: i.NoChapters = true; break;
            case Event.NoSubtitles: i.NoSubtitles = true; break;
            case Event.SubtitleFailed s: i.MissingSubtitles = true; i.SubtitlesBusy |= s.Busy; break;
        }
        Changed?.Invoke();
    }

    void Finished(Item i, int code)
    {
        if (i.Completes is { } done)
        {
            // Segunda passada, só pela legenda: o vídeo já está no histórico.
            if (i.SubtitlesBusy && Postpone(i)) return;
            Queue.Remove(i);
            if (!i.MissingSubtitles && i.Files.Count > 0 && History.Find(h => h.Id == done) is { } h0) { h0.Detail = ""; h0.MissingSubtitles = false; }
        }
        else if (i.Files.Count > 0)
        {
            var h = i.Copy();
            h.Status = Status.Done; h.Fraction = 1; h.RetryAt = null; h.Restart = false;
            h.Detail = ""; h.Error = null; h.Problem = null; h.SomeFailed = code != 0; h.Title = i.PlaylistTitle ?? i.Title;
            History.Insert(0, h);
            Queue.Remove(i);
            if (i.SubtitlesBusy && !i.Options.Playlist)
            {
                var again = i.Copy();
                again.Id = Guid.NewGuid(); again.Completes = h.Id; again.Attempts = 0; again.Files = [];
                Queue.Add(again);
                Postpone(again);
            }
        }
        else if (code == 0 && i.Error == null && i.Options.OnlyNew && i.Found)
        {
            Queue.Remove(i);
            i.Status = Status.Done; i.Fraction = 1; i.Detail = ""; i.NothingNew = true; i.Title = i.PlaylistTitle ?? i.Title;
            // Só a última conferência sem novidade fica na lista.
            History.RemoveAll(h => h.NothingNew && h.Url == i.Url && h.Options == i.Options);
            History.Insert(0, i);
        }
        else
        {
            if (i.Problem == Problem.Busy && Postpone(i)) return;
            if (i.Problem == Problem.Login && !i.Session || i.Problem == Problem.Browser && i.Refused == null)
            {
                // Tenta de novo, uma vez, com o login feito no navegador do Drop.
                if (i.Problem == Problem.Browser) unreadable = true;
                i.Session = true; i.Refused = i.Problem; i.Status = Status.Waiting; i.Error = null; i.Problem = null;
                return;
            }
            i.Status = Status.Failed; i.Fraction = null;
            if (i.Error == null) { i.Problem = code == 0 ? Problem.Nothing : Problem.Exit; i.Error = code.ToString(); }
        }
    }

    public static TimeSpan[] RetryDelays = [TimeSpan.FromMinutes(5), TimeSpan.FromMinutes(15), TimeSpan.FromMinutes(30)];
    /// <summary>Agenda nova tentativa e segura os outros pedidos ao mesmo site até lá. Falso = tentativas esgotadas.</summary>
    bool Postpone(Item i)
    {
        if (i.Attempts >= RetryDelays.Length) return false;
        var wait = RetryDelays[i.Attempts++];
        var at = DateTime.Now + wait;
        i.RetryAt = at; i.Status = Status.Waiting; i.Fraction = null; i.Error = null; i.Problem = null; i.HeldUntil = at;
        if (Engine.Site(i.Url) is { } s)
        {
            if (!cooldown.TryGetValue(s, out var c) || c < at) cooldown[s] = at;
            foreach (var j in Queue.Where(j => j.Status == Status.Waiting && Engine.Site(j.Url) == s)) j.HeldUntil = at;
        }
        DispatcherTimer.RunOnce(Commit, wait + TimeSpan.FromMilliseconds(500));
        return true;
    }
}
