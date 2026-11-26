import Foundation

/// Trivia lookup order: CMS translation (current lang) → CMS translation (default lang) → built-in English
/// → CMS `setting.*` fallback → "". Empty/whitespace values are skipped at every step.
struct I18n {
    let translations: JSON
    let defaultLang: String
    var lang: String

    init(_ translations: JSON) {
        self.translations = translations
        defaultLang = translations["default_lang"].string ?? "en"
        let available = translations["localization"].keys
        if let forced = UserDefaults.standard.string(forKey: "lang"), available.contains(forced) {
            lang = forced
        } else if let device = Locale.current.language.languageCode?.identifier, device != "en", available.contains(device) {
            lang = device
        } else {
            lang = defaultLang
        }
    }

    var languages: [String] { translations["localization"].keys }
    var canSwitch: Bool { translations["allow_lang_switch"].bool == true && languages.count > 1 }
    var isRTL: Bool { ["ar", "he", "fa", "ur"].contains(lang) }

    func nativeName(_ code: String) -> String {
        Locale(identifier: code).localizedString(forLanguageCode: code)?.capitalized(with: Locale(identifier: code)) ?? code
    }

    /// `args` replace each `_` placeholder in order.
    func t(_ screen: String, _ key: String, cms: String? = nil, _ args: Any...) -> String {
        t(screen, key, cms: cms, args: args)
    }

    func t(_ screen: String, _ key: String, cms: String?, args: [Any]) -> String {
        let candidates = [
            translations["localization"][lang]["screens"][screen][key].string,
            translations["localization"][defaultLang]["screens"][screen][key].string,
            Self.builtIn[screen]?[key],
            cms,
        ]
        let text = candidates.compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        guard !args.isEmpty else { return text }
        var parts = text.components(separatedBy: "_")
        var out = parts.removeFirst()
        for (i, part) in parts.enumerated() { out += (i < args.count ? "\(args[i])" : "_") + part }
        return out
    }

    /// Translated question text (display only; matching uses the original).
    func question(_ widgetId: String, original: String) -> String {
        item(widgetId)?["question"].string.nonEmpty ?? original
    }

    func option(_ widgetId: String, index: Int, original: String) -> String {
        guard index < 4 else { return original }
        return item(widgetId)?["option_\(index + 1)"].string.nonEmpty ?? original
    }

    private func item(_ widgetId: String) -> JSON? {
        translations["data"]["questions"]["items"][lang].array.first { $0["id"].string == widgetId }
    }

    static let builtIn: [String: [String: String]] = [
        "welcome_screen": [
            "game_title": "Weekly Trivia",
            "game_subtext": "",
            "button_label": "Start",
            "how_to_play_title": "How to play",
            "how_to_play_text": "<p>You'll take part in 5 rounds of trivia questions.</p><p>Each round features 4 multiple-choice questions.</p><p>Points are awarded for correct answers.</p><p>Good luck and swing for the win!</p>",
            "countdown_title": "Trivia starts in",
            "days": "Days", "hours": "Hours", "minutes": "Minutes", "seconds": "Seconds",
        ],
        "qna_screen": [
            "question_counter_label": "Question _ of _",
            "pick_option_label": "Pick _ option",
            "correct_answer_feedback_text": "Correct answer!",
            "incorrect_answer_feedback_text": "Incorrect answer!",
            "next_button_label": "Next",
            "back_button_label": "Back",
            "submit_button_label": "Submit",
            "submitted_button_label": "Submitted",
            "selected_label": "Selected",
            "correct_label": "Correct",
            "incorrect_label": "Incorrect",
        ],
        "result_screen": [
            "result_title": "",
            "title_above_90": "Amazing! You're a trivia champion!",
            "title_50_to_90": "Great job! You really know your stuff!",
            "title_below_50": "Nice try! Better luck next time!",
            "score_summary_text": "You got _ out of _ correct",
            "share_result_text": "Share result",
            "result_share_msg": "",
            "next_trivia_on_text": "Next trivia on",
            "see_you_then_text": "See you then",
            "next_best_action_button_label": "Next Best Action",
            "play_again_button_label": "Play again",
            "original_result_label": "Original result",
            "replay_result_label": "Replay result",
            "points_label": "Points",
            "question_chip_label": "Question _",
        ],
        "settings_screen": [
            "settings_title": "Settings",
            "language": "Language",
            "done_label": "Done",
        ],
        "status_screen": [
            "error_text": "Sorry, something went wrong. Please try again later.",
            "no_game_text": "No trivia right now. Check back soon!",
            "retry_label": "Try again",
        ],
    ]
}

extension Optional where Wrapped == String {
    var nonEmpty: String? {
        guard let self, !self.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return self
    }
}

/// CMS HTML → plain text. Rendering as plain `Text` is the sanitizer: no markup, links or scripts survive.
func plainText(fromHTML html: String) -> String {
    var s = html
    for (pattern, replacement) in [("(?i)<br\\s*/?>", "\n"), ("(?i)</p>|</div>|</li>|</h[1-6]>", "\n"), ("(?i)<li[^>]*>", "• "), ("<[^>]+>", "")] {
        s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
    for (entity, char) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"] {
        s = s.replacingOccurrences(of: entity, with: char)
    }
    return s.components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}
