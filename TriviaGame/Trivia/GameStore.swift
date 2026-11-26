import SwiftUI

enum Step { case loading, error, noGame, welcome, game, result }
enum ResultView { case original, replay }

/// Trivia state machine: LOADING → WELCOME → GAME → RESULT (+ review, replay, live clock).
@Observable
final class GameStore {
    @ObservationIgnored let session: LiveLikeSession
    @ObservationIgnored private let api: TriviaAPI
    @ObservationIgnored let analytics: Analytics

    var step: Step = .loading
    var instance: JSON = .null
    var instanceId = ""
    var questions: [Question] = []
    var currentIndex = 0
    var isReview = false
    var isReplay = false
    var originalSubmissions: [Submission]?
    var replaySubmissions: [Submission]?
    var resultView: ResultView = .original
    var i18n = I18n(.null)
    var nextPublishTime: Date?

    // Current question's play state
    var selection: [String] = []
    var submitting = false
    var deadline: Date?
    var timerEnded = false

    @ObservationIgnored private var mounted = false
    @ObservationIgnored private var gameCompletedSent = false
    @ObservationIgnored private var advanceScheduled = false
    @ObservationIgnored private var questionToken = 0
    @ObservationIgnored private var questionTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var liveStartTask: Task<Void, Never>?
    @ObservationIgnored private var impressed: Set<String> = []
    @ObservationIgnored private var liveResultDuration: Double?

    init(session: LiveLikeSession, customUserProperties: [String: Any] = [:], customDefaultEventProperties: [String: Any] = [:]) {
        self.session = session
        api = TriviaAPI(s: session)
        analytics = Analytics(api: api, session: session, customUserProperties: customUserProperties,
                              customDefaultEventProperties: customDefaultEventProperties)
    }

    // MARK: - Derived config

    var setting: JSON { instance["setting"] }
    var welcome: JSON { setting["welcome"] }
    var results: JSON { setting["results"] }
    var isLive: Bool { setting["schedule"]["is_live_trivia"].bool == true }
    var publishTime: Date? { parseISODate(setting["schedule"]["publish_time"].string) }
    var current: Question { questions[currentIndex] }
    var timerRunning: Bool { deadline != nil && !timerEnded }

    func t(_ screen: String, _ key: String, cms: String? = nil, _ args: Any...) -> String {
        i18n.t(screen, key, cms: cms, args: args)
    }

    // MARK: - Lifecycle

    func mount() async {
        guard !mounted else { return }
        mounted = true
        analytics.track("session_start")
        Task {
            guard let app = await api.application(), mounted else { return }
            analytics.appName = app["name"].string ?? ""
            analytics.orgId = app["organization_id"].string ?? ""
            analytics.orgName = app["organization_name"].string ?? ""
        }
        await load()
    }

    /// Game removed: stop every timer, task and listener; late responses change nothing.
    func unmount() {
        mounted = false
        cancelQuestionTasks()
        liveStartTask?.cancel()
        analytics.disable()
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        if phase == .background { analytics.stopSession() }
        if phase == .active, isLive, step == .game, !isReview { liveSync() }
    }

    func load() async {
        step = .loading
        do {
            var id = session.instanceId
            if id.isEmpty {
                guard let pick = pickInstance(try await api.instanceList()) else { step = .noGame; return }
                id = pick.id
                nextPublishTime = pick.next
            }
            let inst = try await api.instanceDetails(id)
            guard mounted else { return }
            instance = inst
            instanceId = id
            analytics.instanceId = id
            analytics.instanceName = inst["display_name"].string.nonEmpty ?? "unknown"
            i18n = I18n(inst["whitelabel"]["translations"])
            analytics.language = i18n.lang

            guard let programId = inst["program_id"].string.nonEmpty ?? inst["external_id"].string.nonEmpty else {
                step = .error
                return
            }
            async let widgets = api.programWidgets(programId)
            async let past = api.interactions()
            let w = try await widgets
            let p = (try? await past) ?? []
            guard mounted else { return }
            questions = Question.build(widgets: w, interactions: p)
            if questions.isEmpty { step = .noGame; return }
            enterInitialStep()
        } catch {
            if mounted { step = .error }
        }
    }

    private func enterInitialStep() {
        if isLive, publishTime != nil { liveSync(); return }
        guard let first = questions.firstIndex(where: { !$0.isLocked }) else {
            isReview = true
            step = .result
            return
        }
        if welcome["skip"].bool == true {
            analytics.track("click_play")
            showQuestion(first)
            step = .game
        } else {
            currentIndex = first
            step = .welcome
        }
    }

    /// No instanceId given: play the instance that is current by its schedule.
    private func pickInstance(_ list: [JSON]) -> (id: String, next: Date?)? {
        let sorted = list
            .compactMap { i in parseISODate(i["setting"]["schedule"]["publish_time"].string).map { (i, $0) } }
            .sorted { $0.1 < $1.1 }
        let now = Date()
        var picked: (inst: JSON, live: Bool, next: Date?)?
        for (n, (cur, curT)) in sorted.enumerated() {
            let schedule = cur["setting"]["schedule"]
            let live = schedule["is_live_trivia"].bool == true
            if n == sorted.count - 1 { picked = (cur, live, nil); break }
            let nextT = sorted[n + 1].1
            if now < curT { picked = (cur, live, nil); break }
            if now > curT && now < nextT {
                if !live { picked = (cur, false, nextT); break }
                let until = parseISODate(schedule["show_until"].string) ?? nextT.addingTimeInterval(-3600)
                if now < until { picked = (cur, true, nextT); break }
            }
        }
        guard let picked, picked.live || picked.inst["active"].string == "ACTIVE",
              let id = picked.inst["instance_id"].string else { return nil }
        return (id, picked.next)
    }

    // MARK: - Welcome

    func start() {
        analytics.track("click_play")
        showQuestion(questions.firstIndex { !$0.isLocked } ?? 0)
        step = .game
    }

    // MARK: - Live trivia

    /// Puts the player where the shared clock is: countdown, a question (timer from `timeLeft`), or RESULT.
    func liveSync() {
        guard let t0 = publishTime else { return }
        liveStartTask?.cancel()
        let now = Date()
        if now < t0 {
            step = .welcome
            liveStartTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(t0.timeIntervalSinceNow))
                guard !Task.isCancelled, let self, self.mounted else { return }
                self.analytics.track("click_play")
                self.liveSync()
            }
            return
        }
        var t = ceil(now.timeIntervalSince(t0))
        var index = questions.count
        var timeLeft = 0.0, resultLeft = 0.0
        for (i, q) in questions.enumerated() {
            let ti = Double(q.timeInterval)
            let slot = ti + q.resultDuration
            if t > slot { t -= slot; continue }
            let over = t > ti
            timeLeft = over ? 0 : ti - t
            resultLeft = over ? q.resultDuration - (t - ti) : q.resultDuration
            index = (timeLeft == 0 && resultLeft == 0) ? i + 1 : i
            t = -1
            break
        }
        if t > 0 || index >= questions.count { goToResult(); return }
        let keep = step == .game && index == currentIndex
        step = .game
        showQuestion(index, liveTimeLeft: timeLeft, liveResult: resultLeft, keepSelection: keep)
    }

    // MARK: - Game

    private func showQuestion(_ index: Int, liveTimeLeft: Double? = nil, liveResult: Double? = nil, keepSelection: Bool = false) {
        cancelQuestionTasks()
        questionToken += 1
        currentIndex = index
        let q = questions[index]
        if !keepSelection { selection = q.selected }
        submitting = false
        timerEnded = false
        advanceScheduled = false
        deadline = nil
        liveResultDuration = liveResult

        if !isReview && !isReplay && !impressed.contains(q.widgetId) {
            impressed.insert(q.widgetId)
            api.impression(q.impressionUrl)
        }
        guard !isReview else { return }

        if q.isLocked {
            if isLive {
                advanceScheduled = true
                run(after: (liveTimeLeft ?? 0) + (liveResult ?? q.resultDuration)) { $0.next() }
            }
            return
        }
        if q.timeInterval > 0 {
            let seconds = liveTimeLeft ?? Double(q.timeInterval)
            deadline = Date().addingTimeInterval(seconds)
            run(after: seconds) { $0.onTimerEnd() }
        }
    }

    func select(_ option: String) {
        let q = current
        guard !isReview, !q.isLocked, !timerEnded, !submitting else { return }
        if q.isMultiSelect {
            guard !selection.contains(option) else { return }
            selection.append(option)
            if selection.count > q.totalCorrectChoices { selection.removeFirst() }
        } else {
            selection = [option]
        }
        if q.timeInterval == 0 && !q.nextBtnEnabled && selection.count == q.totalCorrectChoices {
            Task { await submit() }
        }
    }

    func submit() async {
        let i = currentIndex, token = questionToken
        let q = questions[i]
        guard !submitting, !q.isLocked, !isReview else { return }
        submitting = true
        let sel = selection
        let choice = q.submitChoice(for: sel)
        let isFirstAnswer = questions.allSatisfy { !$0.isLocked }
        var correct = false
        if isReplay {
            correct = choice?.isCorrect ?? false // local only
        } else if let choice {
            let res = await api.submit(choice.answerUrl)
            correct = res?["is_correct"].bool ?? choice.isCorrect
            if res != nil && isFirstAnswer { api.credit(instanceId: instanceId) }
        }
        guard mounted else { return }
        questions[i].selected = sel.count == q.totalCorrectChoices ? sel : []
        questions[i].isCorrect = correct
        questions[i].isAnswered = true
        guard token == questionToken else { return }
        submitting = false
        scheduleAdvance()
    }

    private func onTimerEnd() {
        timerEnded = true
        if current.isLocked { scheduleAdvance() }
        else if !submitting { Task { await submit() } } // submit() schedules the advance
    }

    /// Advancing rules (screens/game): auto after `resultDuration`, or wait for the timer, or manual Next.
    private func scheduleAdvance() {
        guard !advanceScheduled, current.isLocked else { return }
        let delay: Double
        if isLive && !isReplay {
            guard !timerRunning else { return }
            delay = liveResultDuration ?? current.resultDuration
        } else if current.showNextQuestion || (deadline != nil && timerEnded) {
            delay = current.resultDuration
        } else {
            return // no timer, no auto-advance: player taps Next
        }
        advanceScheduled = true
        run(after: delay) { $0.next() }
    }

    func next() {
        if isLive && !isReplay { liveSync(); return }
        if let n = questions.indices.first(where: { $0 > currentIndex && !questions[$0].isLocked }) {
            showQuestion(n)
        } else {
            goToResult()
        }
    }

    func primaryAction() {
        if isReview { backToResult() }
        else if current.isLocked { next() }
        else { Task { await submit() } }
    }

    var showsButton: Bool {
        let q = current
        let manualNext = !isLive && !q.showNextQuestion && deadline == nil
        return isReview || q.nextBtnEnabled || (q.isLocked && manualNext)
    }

    var buttonLabel: String {
        let q = current
        if isReview { return t("qna_screen", "back_button_label") }
        if q.isLocked {
            return timerRunning || isLive
                ? t("qna_screen", "submitted_button_label", cms: q.submittedLabel)
                : t("qna_screen", "next_button_label")
        }
        return t("qna_screen", "submit_button_label", cms: q.nextBtnLabel)
    }

    var buttonEnabled: Bool {
        let q = current
        if isReview { return true }
        if q.isLocked { return !timerRunning && !isLive }
        return selection.count == q.totalCorrectChoices && !submitting && !timerEnded
    }

    // MARK: - Result

    func goToResult() {
        cancelQuestionTasks()
        deadline = nil
        if isReplay { finishReplay(); return }
        if step == .game && !isReview {
            let total = questions.count
            analytics.track("game_completed", [
                "number_of_questions": total,
                "win_percentage": Double(correctCount) / Double(total) * 100,
                "is_journey_final_step": true,
            ])
            if !gameCompletedSent && questions.allSatisfy(\.isLocked) {
                gameCompletedSent = true
                api.gameCompleted(instanceId: instanceId)
            }
        }
        isReview = true
        step = .result
    }

    func backToResult() {
        cancelQuestionTasks()
        step = .result
    }

    func review(_ index: Int) {
        guard results["review_questions"].bool == true else { return }
        isReview = true
        showQuestion(index)
        step = .game
    }

    var correctCount: Int { questions.filter(\.isCorrect).count }
    var originalCorrect: Int { originalSubmissions?.filter(\.isCorrect).count ?? correctCount }
    var totalPoints: Int { questions.reduce(0) { $0 + $1.earnedPoints } }
    var scorePercent: Double { questions.isEmpty ? 0 : ceil(Double(correctCount) / Double(questions.count) * 100) }

    /// Title always uses the ORIGINAL run's score.
    var resultTitle: String {
        if results["title_type"].string == "STATIC_MSG" {
            return t("result_screen", "result_title", cms: results["title_txt"].string)
        }
        let pct = questions.isEmpty ? 0 : ceil(Double(originalCorrect) / Double(questions.count) * 100)
        if pct >= 90 { return t("result_screen", "title_above_90", cms: results["gte_90"].string) }
        if pct >= 50 { return t("result_screen", "title_50_to_90", cms: results["gte_50"].string) }
        return t("result_screen", "title_below_50", cms: results["lt_50"].string)
    }

    var shareEnabled: Bool { results["share"]["enabled"].bool == true }

    var shareText: String {
        let msg = t("result_screen", "result_share_msg", cms: results["share"]["msg"].string)
            .replacingOccurrences(of: "{{score}}", with: "\(originalCorrect)")
            .replacingOccurrences(of: "{{totalQuestions}}", with: "\(questions.count)")
        let link = results["share"]["deep_link"].string ?? ""
        return link.isEmpty ? msg : "\(msg)\n\(link)"
    }

    /// Only absolute http(s) URLs; rejects javascript:, data:, relative and bare-domain values.
    var nextBestAction: (label: String, url: URL)? {
        let nba = results["next_best_action"]
        guard let url = URL(string: nba["url"].string ?? ""), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil else { return nil }
        return (t("result_screen", "next_best_action_button_label", cms: nba["label"].string), url)
    }

    var replayEnabled: Bool { results["replay_mode"].bool == true && !isLive }

    // MARK: - Replay

    func playAgain() {
        analytics.track("click_play_again")
        if originalSubmissions == nil { originalSubmissions = questions.map(\.submission) }
        for i in questions.indices {
            questions[i].submission = Submission(selected: [], isCorrect: false, isAnswered: false, isAlreadyAnswered: false)
        }
        isReplay = true
        isReview = false
        showQuestion(0)
        step = .game
    }

    private func finishReplay() {
        isReplay = false
        isReview = true
        replaySubmissions = questions.map(\.submission)
        resultView = .replay
        step = .result
    }

    func setResultView(_ view: ResultView) {
        guard let subs = view == .original ? originalSubmissions : replaySubmissions else { return }
        resultView = view
        for i in questions.indices where i < subs.count { questions[i].submission = subs[i] }
    }

    // MARK: - Language

    func setLanguage(_ lang: String) {
        guard lang != i18n.lang else { return }
        i18n.lang = lang
        analytics.language = lang
        analytics.track("language_switched", ["language": lang])
    }

    // MARK: - Tasks

    private func run(after seconds: Double, _ action: @escaping (GameStore) -> Void) {
        questionTasks.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, seconds)))
            guard !Task.isCancelled, let self, self.mounted else { return }
            action(self)
        })
    }

    private func cancelQuestionTasks() {
        questionTasks.forEach { $0.cancel() }
        questionTasks = []
    }
}
