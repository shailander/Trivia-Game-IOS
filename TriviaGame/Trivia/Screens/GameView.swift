import SwiftUI

struct GameView: View {
    let store: GameStore

    private var q: Question { store.current }
    /// Locked questions show the recorded answer; open ones show the live selection.
    private var shownSelection: [String] { q.isLocked || store.isReview ? q.selected : store.selection }
    private var showFeedback: Bool { store.isReview || (q.feedbackEnabled && q.isLocked) }
    private var showPoints: Bool {
        showFeedback && (q.points > 0 || q.incorrectPoints > 0) && !store.isReplay && store.resultView != .replay
            && (!store.isReview || store.results["show_points"].bool == true)
    }

    var body: some View {
        VStack(spacing: 16) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(store.i18n.question(q.widgetId, original: q.question))
                        .font(Theme.fontTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    if q.isMultiSelect {
                        Text(store.t("qna_screen", "pick_option_label", q.totalCorrectChoices))
                            .font(Theme.fontLabel).foregroundStyle(Theme.textMuted)
                    }
                    VStack(spacing: 12) {
                        ForEach(Array(q.displayChoices.enumerated()), id: \.offset) { i, choice in
                            OptionTile(letter: letter(i),
                                       text: store.i18n.option(q.widgetId, index: i, original: choice.description),
                                       mark: mark(choice), stateLabel: stateLabel(mark(choice))) {
                                store.select(choice.description)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            if showFeedback { feedback.padding(.horizontal, 20) }
            if store.showsButton {
                Button(action: store.primaryAction) {
                    if store.submitting { ProgressView().tint(Theme.textOnPrimary) } else { Text(store.buttonLabel) }
                }
                .buttonStyle(QuizButtonStyle())
                .disabled(!store.buttonEnabled)
                .padding(.horizontal, 20)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 20)
        .animation(.easeOut(duration: Theme.durationBase), value: showFeedback)
        .id(store.currentIndex)
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Text(store.t("qna_screen", "question_counter_label", store.currentIndex + 1, store.questions.count))
                    .font(Theme.fontLabel).foregroundStyle(Theme.textMuted)
                Spacer()
                if store.timerRunning, let deadline = store.deadline, !q.isLocked, !q.isProgressBar {
                    CountdownBadge(deadline: deadline)
                }
            }
            if store.timerRunning, let deadline = store.deadline, !q.isLocked, q.isProgressBar {
                TimerBar(deadline: deadline, total: Double(q.timeInterval))
            }
        }
        .padding(.horizontal, 20)
    }

    private var feedback: some View {
        HStack(spacing: 10) {
            Image(systemName: q.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(q.isCorrect ? Theme.correct : Theme.incorrect)
            Text(store.t("qna_screen", q.isCorrect ? "correct_answer_feedback_text" : "incorrect_answer_feedback_text"))
                .font(Theme.fontButton)
            Spacer()
            if showPoints {
                Text("+\(q.earnedPoints)")
                    .font(Theme.fontButton).foregroundStyle(Theme.textOnPrimary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.points, in: Capsule())
            }
        }
        .padding(14)
        .background(q.isCorrect ? Theme.correctSurface : Theme.incorrectSurface, in: RoundedRectangle(cornerRadius: Theme.radiusMD))
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }

    private func letter(_ i: Int) -> String {
        i < 26 ? String(UnicodeScalar(UInt8(65 + i))) : "\(i + 1)"
    }

    private func mark(_ choice: DisplayChoice) -> OptionTile.Mark {
        let picked = shownSelection.contains(choice.description)
        if showFeedback {
            if choice.isCorrect { return .correct }
            return picked ? .incorrect : .normal
        }
        return picked ? .selected : .normal
    }

    private func stateLabel(_ mark: OptionTile.Mark) -> String {
        switch mark {
        case .normal: ""
        case .selected: store.t("qna_screen", "selected_label")
        case .correct: store.t("qna_screen", "correct_label")
        case .incorrect: store.t("qna_screen", "incorrect_label")
        }
    }
}

struct OptionTile: View {
    enum Mark { case normal, selected, correct, incorrect }
    let letter: String
    let text: String
    let mark: Mark
    let stateLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(letter)
                    .font(Theme.fontButton)
                    .frame(width: 36, height: 36)
                    .foregroundStyle(mark == .normal ? Theme.text : Theme.textOnPrimary)
                    .background(badge, in: Circle())
                Text(text).font(Theme.fontBody.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let icon { Image(systemName: icon).font(.title3).foregroundStyle(border) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: Theme.radiusMD))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD).stroke(border, lineWidth: mark == .normal ? 1 : 2.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .animation(.easeOut(duration: Theme.durationFast), value: mark)
        .accessibilityValue(stateLabel)
        .accessibilityAddTraits(mark == .selected ? .isSelected : [])
    }

    private var background: Color {
        switch mark {
        case .normal: Theme.option
        case .selected: Theme.optionSelected
        case .correct: Theme.correctSurface
        case .incorrect: Theme.incorrectSurface
        }
    }

    private var border: Color {
        switch mark {
        case .normal: Theme.optionBorder
        case .selected: Theme.accent
        case .correct: Theme.correct
        case .incorrect: Theme.incorrect
        }
    }

    private var badge: Color { mark == .normal ? Theme.surface : border }

    private var icon: String? {
        switch mark {
        case .normal: nil
        case .selected: "circle.inset.filled"
        case .correct: "checkmark.circle.fill"
        case .incorrect: "xmark.circle.fill"
        }
    }
}

/// Remaining time is computed from the fixed deadline, so it stays right after backgrounding.
struct CountdownBadge: View {
    let deadline: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let left = max(0, Int(deadline.timeIntervalSince(context.date).rounded(.up)))
            let warn = left <= 5
            Label("\(left)s", systemImage: "timer")
                .font(Theme.fontButton.monospacedDigit())
                .foregroundStyle(warn ? Theme.timerWarning : Theme.timer)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(warn ? Theme.timerWarning : Theme.timer, lineWidth: 1.5))
        }
    }
}

struct TimerBar: View {
    let deadline: Date
    let total: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let left = max(0, deadline.timeIntervalSince(context.date))
            let fraction = total > 0 ? min(1, left / total) : 0
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surface)
                    Capsule().fill(left <= 5 ? Theme.timerWarning : Theme.timer).frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 10)
            .accessibilityLabel("\(Int(left.rounded(.up)))s")
        }
    }
}
