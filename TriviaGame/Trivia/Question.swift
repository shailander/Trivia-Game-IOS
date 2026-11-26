import Foundation

struct DisplayChoice: Hashable {
    let description: String
    let isCorrect: Bool
}

struct SubmitChoice {
    let id: String
    let description: String
    let isCorrect: Bool
    let answerUrl: String
}

struct Submission {
    var selected: [String]
    var isCorrect: Bool
    var isAnswered: Bool
    var isAlreadyAnswered: Bool
}

/// One question: a `text-quiz` widget merged with this profile's past interaction.
struct Question {
    let widgetId: String
    let impressionUrl: String
    let question: String
    let isMultiSelect: Bool
    let displayChoices: [DisplayChoice]   // custom_data.choices: what to show
    let submitChoices: [SubmitChoice]     // widget.choices: what to POST (multi = '#'-joined combos)
    let totalCorrectChoices: Int
    let timeInterval: Int                 // seconds, 0 = no timer
    let isProgressBar: Bool
    let feedbackEnabled: Bool
    let showNextQuestion: Bool
    let nextBtnEnabled: Bool
    let nextBtnLabel: String
    let submittedLabel: String
    let resultDuration: Double
    let points: Int
    let incorrectPoints: Int

    var selected: [String] = []
    var isCorrect = false
    var isAnswered = false        // this session
    var isAlreadyAnswered = false // earlier session

    var isLocked: Bool { isAnswered || isAlreadyAnswered }
    var earnedPoints: Int { isCorrect ? points : incorrectPoints }

    var submission: Submission {
        get { Submission(selected: selected, isCorrect: isCorrect, isAnswered: isAnswered, isAlreadyAnswered: isAlreadyAnswered) }
        set { selected = newValue.selected; isCorrect = newValue.isCorrect; isAnswered = newValue.isAnswered; isAlreadyAnswered = newValue.isAlreadyAnswered }
    }

    /// The submittable choice for a selection; incomplete selections submit `NO_ATTEMPT`.
    func submitChoice(for selection: [String]) -> SubmitChoice? {
        let answer = selection.count == totalCorrectChoices ? selection.joined(separator: "#") : TriviaConfig.noAttempt
        return submitChoices.first { $0.description == answer }
    }

    static func build(widgets: [JSON], interactions: [JSON]) -> [Question] {
        var past: [String: JSON] = [:]
        for i in interactions { if let id = i["widget_id"].string { past[id] = i } }

        return widgets
            .filter { $0["kind"].string == "text-quiz" }
            .compactMap { w -> (sort: Double, q: Question)? in
                guard let id = w["id"].string else { return nil }
                let cd = w["custom_data"].parsedIfString
                let display = cd["choices"].array.map {
                    DisplayChoice(description: ($0["description"].string ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                  isCorrect: $0["is_correct"].bool == true)
                }
                let submit = w["choices"].array.map {
                    SubmitChoice(id: $0["id"].string ?? "",
                                 description: ($0["description"].string ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                 isCorrect: $0["is_correct"].bool == true,
                                 answerUrl: $0["answer_url"].string ?? "")
                }
                let btn = cd["next_btn"]
                var q = Question(
                    widgetId: id,
                    impressionUrl: w["impression_url"].string ?? "",
                    question: w["question"].string ?? "",
                    isMultiSelect: cd["question_type"].string == "MULTI_SELECT",
                    displayChoices: display,
                    submitChoices: submit,
                    totalCorrectChoices: max(1, display.filter(\.isCorrect).count),
                    timeInterval: max(0, cd["time_interval"].int ?? 0),
                    isProgressBar: cd["timer_type"].string == "PROGRESS_BAR",
                    feedbackEnabled: cd["feedback_enabled"].bool == true,
                    showNextQuestion: cd["show_next_question"].bool == true,
                    nextBtnEnabled: btn["enabled"].bool ?? true,
                    nextBtnLabel: btn["label"].string ?? "",
                    submittedLabel: btn["submitted_label"].string ?? "Submitted",
                    resultDuration: cd["result_duration"].double ?? 4,
                    points: cd["points"].int ?? 0,
                    incorrectPoints: cd["incorrect_points"].int ?? 0
                )
                if let p = past[id], let choiceId = p["choice_id"].string, !choiceId.isEmpty {
                    let choice = submit.first { $0.id == choiceId }
                    if let choice, choice.description != TriviaConfig.noAttempt {
                        q.selected = choice.description.components(separatedBy: "#")
                    }
                    q.isCorrect = p["is_correct"].bool == true
                    q.isAlreadyAnswered = true
                }
                return (cd["sort_id"].double ?? .greatestFiniteMagnitude, q)
            }
            .sorted { $0.sort < $1.sort }
            .map(\.q)
    }
}
