using System.Globalization;

namespace DropApp;

/// <summary>Idioma do app: português ou inglês, trocado nos Ajustes sem reabrir.</summary>
public static class Language
{
    public static bool English;
    public static string Tr(string pt, string en) => English ? en : pt;
    public static string Time(DateTime t) => t.ToString(English ? "h:mm tt" : "HH:mm", CultureInfo.InvariantCulture);
    public static string Day(DateTime t) => t.ToString(English ? "MMM d, yyyy" : "dd/MM/yyyy", CultureInfo.InvariantCulture) + " " + Time(t);
}

/// <summary>Idiomas de legenda. O padrão cobre as variações de código que os sites usam para o mesmo idioma.</summary>
public static class SubtitleLanguage
{
    static readonly (string Id, string Pt, string En, string Pattern)[] All =
    [
        ("pt", "Português (Brasil)", "Portuguese (Brazil)", "pt([-_](BR|br))?|por"),
        ("pt-PT", "Português (Portugal)", "Portuguese (Portugal)", "pt[-_]PT"),
        ("en", "Inglês", "English", "en([-_][A-Z][A-Z])?|eng"),
        ("es", "Espanhol", "Spanish", "es([-_]([A-Z][A-Z]|419))?|spa"),
        ("fr", "Francês", "French", "fr([-_][A-Z][A-Z])?|fre|fra"),
        ("de", "Alemão", "German", "de([-_][A-Z][A-Z])?|ger|deu"),
        ("it", "Italiano", "Italian", "it([-_][A-Z][A-Z])?|ita"),
        ("ja", "Japonês", "Japanese", "ja([-_]JP)?|jpn"),
        ("ko", "Coreano", "Korean", "ko([-_]KR)?|kor"),
        ("zh-Hans", "Chinês simplificado", "Chinese (Simplified)", "zh([-_](Hans|CN))?|chi|zho"),
        ("zh-Hant", "Chinês tradicional", "Chinese (Traditional)", "zh[-_](Hant|TW|HK)"),
        ("ru", "Russo", "Russian", "ru([-_]RU)?|rus"),
        ("ar", "Árabe", "Arabic", "ar([-_][A-Z][A-Z])?|ara"),
        ("hi", "Hindi", "Hindi", "hi([-_]IN)?|hin"),
        ("nl", "Holandês", "Dutch", "nl([-_][A-Z][A-Z])?|dut|nld"),
        ("pl", "Polonês", "Polish", "pl([-_]PL)?|pol"),
        ("tr", "Turco", "Turkish", "tr([-_]TR)?|tur"),
        ("uk", "Ucraniano", "Ukrainian", "uk([-_]UA)?|ukr"),
    ];
    /// <summary>Escolhas do menu; "pt,en" baixa as duas.</summary>
    public static IEnumerable<string> Choices(string current) =>
        (string[])[.. current == "" || current == "pt,en" || All.Any(l => l.Id == current) ? Array.Empty<string>() : [current], "pt,en", .. All.Select(l => l.Id)];
    public static string Name(string ids) => string.Join(" + ", ids.Split(',').Select(i => All.FirstOrDefault(l => l.Id == i) is { Id: not null } l ? Language.Tr(l.Pt, l.En) : i));
    public static string Short(string ids) => ids.Contains(',') ? ids.ToUpperInvariant().Replace(",", " + ") : Name(ids);
    /// <summary>Um código fora da lista (de ajustes antigos) segue como está.</summary>
    public static string Patterns(string ids) => string.Join(',', ids.Split(',').Select(i => All.FirstOrDefault(l => l.Id == i) is { Id: not null } l ? $"({l.Pattern})" : i));
}
