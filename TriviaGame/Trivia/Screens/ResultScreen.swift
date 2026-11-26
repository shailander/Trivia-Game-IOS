import SwiftUI

struct ResultScreen: View {
    let store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrate = false
    private static var celebrated = false // once per app launch

    private var isReplayView: Bool { store.resultView == .replay }
    private var showPoints: Bool { store.results["show_points"].bool == true && !isReplayView }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if store.replaySubmissions != nil { viewToggle }
                if !isReplayView {
                    Text(store.resultTitle).font(Theme.fontDisplay).multilineTextAlignment(.center)
                }
                score
                chips
                if showPoints { pointsCard }
                actions
                if let next = store.nextPublishTime { nextTrivia(next) }
            }
            .padding(24)
        }
        .overlay { if celebrate { Confetti() } }
        .task {
            guard !Self.celebrated, !reduceMotion, store.scorePercent >= 60 else { return }
            Self.celebrated = true
            celebrate = true
            try? await Task.sleep(for: .seconds(5))
            celebrate = false
        }
    }

    private var viewToggle: some View {
        HStack(spacing: 8) {
            toggleButton(store.t("result_screen", "original_result_label"), .original)
            toggleButton(store.t("result_screen", "replay_result_label"), .replay)
        }
        .padding(4)
        .background(Theme.surface, in: Capsule())
    }

    private func toggleButton(_ label: String, _ view: ResultView) -> some View {
        let active = store.resultView == view
        return Button(label) { store.setResultView(view) }
            .font(Theme.fontLabel)
            .frame(maxWidth: .infinity, minHeight: 40)
            .foregroundStyle(active ? Theme.textOnPrimary : Theme.text)
            .background(active ? Theme.primary : .clear, in: Capsule())
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var score: some View {
        VStack(spacing: 6) {
            Text("\(store.correctCount)/\(store.questions.count)")
                .font(.system(size: 64, weight: .black, design: .rounded))
                .foregroundStyle(Theme.primary)
            Text(store.t("result_screen", "score_summary_text", store.correctCount, store.questions.count))
                .font(Theme.fontBody).foregroundStyle(Theme.textMuted)
        }
        .accessibilityElement(children: .combine)
    }

    private var chips: some View {
        let canReview = store.results["review_questions"].bool == true
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
            ForEach(store.questions.indices, id: \.self) { i in
                let correct = store.questions[i].isCorrect
                Button { store.review(i) } label: {
                    HStack(spacing: 4) {
                        Text("\(i + 1)").font(Theme.fontButton)
                        Image(systemName: correct ? "checkmark" : "xmark").font(.caption.weight(.black))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Theme.textOnChip)
                    .background(correct ? Theme.chipCorrect : Theme.chipIncorrect, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canReview)
                .accessibilityLabel(store.t("result_screen", "question_chip_label", i + 1))
                .accessibilityValue(store.t("qna_screen", correct ? "correct_label" : "incorrect_label"))
            }
        }
    }

    private var pointsCard: some View {
        HStack {
            Text(store.t("result_screen", "points_label")).font(Theme.fontLabel).foregroundStyle(Theme.textMuted)
            Spacer()
            Text("\(store.totalPoints)").font(Theme.fontTitle).foregroundStyle(Theme.points)
        }
        .padding(18)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusMD))
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 12) {
            if store.replayEnabled {
                Button(store.t("result_screen", "play_again_button_label"), action: store.playAgain)
                    .buttonStyle(QuizButtonStyle(background: Theme.playAgainButton, foreground: Theme.text))
            }
            if let nba = store.nextBestAction {
                Link(destination: nba.url) { Text(nba.label) }
                    .buttonStyle(QuizButtonStyle(background: Theme.nbaButton, foreground: Theme.textOnPrimary))
            }
            if store.shareEnabled {
                ShareLink(item: store.shareText) { Text(store.t("result_screen", "share_result_text")) }
                    .buttonStyle(QuizButtonStyle(background: Theme.shareButton))
                    .simultaneousGesture(TapGesture().onEnded { store.analytics.track("click_share") })
            }
        }
    }

    private func nextTrivia(_ date: Date) -> some View {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: store.i18n.lang)
        formatter.dateFormat = "MMMM d, yyyy, 'at' h:mm a"
        let text = "\(store.t("result_screen", "next_trivia_on_text")): \(formatter.string(from: date)). \(store.t("result_screen", "see_you_then_text"))!"
        return Text(text).font(Theme.fontBody).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
    }
}
