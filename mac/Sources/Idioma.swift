import Foundation

/// Idioma do app: português ou inglês, trocado nos Ajustes sem reabrir.
enum Language {
    static var english = UserDefaults.standard.string(forKey: "language") == "en"
    static var locale: Locale { Locale(identifier: english ? "en_US" : "pt_BR") }
    /// Os menus do sistema (Editar, Janela…) seguem esta escolha a partir da próxima abertura.
    static func applyToMenus() { UserDefaults.standard.set([english ? "en" : "pt-BR"], forKey: "AppleLanguages") }
}
func tr(_ pt: String, _ en: String) -> String { Language.english ? en : pt }

/// Idiomas de legenda. O padrão cobre as variações de código que os sites usam para o mesmo idioma.
enum SubtitleLanguage {
    static let all: [(id: String, pt: String, en: String, pattern: String)] = [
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
    ]
    /// Escolhas do menu; "pt,en" baixa as duas.
    static var choices: [String] { ["pt,en"] + all.map(\.id) }
    static func name(_ ids: String) -> String {
        ids.split(separator: ",").map { id in
            all.first { $0.id == id }.map { tr($0.pt, $0.en) } ?? String(id)
        }.joined(separator: " + ")
    }
    /// Para o botão: "PT + EN" ou o nome do idioma.
    static func short(_ ids: String) -> String {
        ids.contains(",") ? ids.uppercased().replacingOccurrences(of: ",", with: " + ") : name(ids)
    }
    /// Um código fora da lista (de ajustes antigos) segue como está.
    static func patterns(_ ids: String) -> String {
        ids.split(separator: ",").map { id in all.first { $0.id == id }.map { "(\($0.pattern))" } ?? String(id) }.joined(separator: ",")
    }
}
