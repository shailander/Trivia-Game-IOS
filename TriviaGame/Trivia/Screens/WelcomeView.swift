import SwiftUI

struct WelcomeView: View {
    let store: GameStore

    private var howToPlay: JSON { store.welcome["how_to_play"] }

    var body: some View {
        VStack(spacing: 24) {
            ScrollView {
                VStack(spacing: 20) {
                    medallion.padding(.top, 32)
                    Text(store.t("welcome_screen", "game_title", cms: store.instance["display_name"].string))
                        .font(Theme.fontDisplay)
                        .multilineTextAlignment(.center)
                    let subtitle = store.t("welcome_screen", "game_subtext")
                    if !subtitle.isEmpty {
                        Text(subtitle).font(Theme.fontBody).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
                    }
                    if howToPlay["enabled"].bool == true { howToPlayCard }
                }
                .padding(.horizontal, 24)
            }
            footer.padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private var medallion: some View {
        ZStack {
            Circle().fill(Theme.primary).frame(width: 112, height: 112)
                .shadow(color: Theme.primary.opacity(0.55), radius: 28)
            Text("?").font(.system(size: 72, weight: .black, design: .rounded)).foregroundStyle(Theme.textOnPrimary)
        }
        .accessibilityHidden(true)
    }

    private var howToPlayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.t("welcome_screen", "how_to_play_title", cms: howToPlay["title"].string))
                .font(Theme.fontTitle).foregroundStyle(Theme.primary)
            Text(plainText(fromHTML: store.t("welcome_screen", "how_to_play_text", cms: howToPlay["body"].string)))
                .font(Theme.fontBody).foregroundStyle(Theme.text).lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusLG))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusLG).stroke(Theme.optionBorder))
    }

    @ViewBuilder private var footer: some View {
        if store.isLive, let t0 = store.publishTime, t0 > Date() {
            LiveCountdown(store: store, target: t0)
        } else {
            Button(store.t("welcome_screen", "button_label", cms: store.welcome["start_btn_label"].string), action: store.start)
                .buttonStyle(QuizButtonStyle())
        }
    }
}

/// Live trivia: countdown to `publish_time`. The store moves to GAME at 0.
struct LiveCountdown: View {
    let store: GameStore
    let target: Date

    var body: some View {
        VStack(spacing: 12) {
            Text(store.t("welcome_screen", "countdown_title")).font(Theme.fontLabel).foregroundStyle(Theme.textMuted)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(target.timeIntervalSince(context.date).rounded(.up)))
                HStack(spacing: 10) {
                    unit(left / 86400, "days")
                    unit(left % 86400 / 3600, "hours")
                    unit(left % 3600 / 60, "minutes")
                    unit(left % 60, "seconds")
                }
            }
        }
    }

    private func unit(_ value: Int, _ key: String) -> some View {
        VStack(spacing: 4) {
            Text(String(format: "%02d", value)).font(.system(size: 30, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.primary)
            Text(store.t("welcome_screen", key)).font(.caption).foregroundStyle(Theme.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusMD))
        .accessibilityElement(children: .combine)
    }
}
