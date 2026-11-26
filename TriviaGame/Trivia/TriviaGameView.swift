import SwiftUI

/// The game. Receives the session from `initLiveLike()`; never creates or loads a profile.
/// `customUserProperties` / `customDefaultEventProperties` are the integrator analytics hooks.
struct TriviaGameView: View {
    @State private var store: GameStore
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    init(session: LiveLikeSession, customUserProperties: [String: Any] = [:], customDefaultEventProperties: [String: Any] = [:]) {
        _store = State(initialValue: GameStore(session: session, customUserProperties: customUserProperties,
                                               customDefaultEventProperties: customDefaultEventProperties))
    }

    var body: some View {
        ZStack {
            StageBackground()
            VStack(spacing: 0) {
                if store.i18n.canSwitch, store.step != .loading { settingsBar }
                screen.frame(maxWidth: 640)
            }
        }
        .foregroundStyle(Theme.text)
        .environment(\.layoutDirection, store.i18n.isRTL ? .rightToLeft : .leftToRight)
        .sheet(isPresented: $showSettings) { SettingsSheet(store: store) }
        .task { await store.mount() }
        .onDisappear {
            store.unmount()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in store.scenePhaseChanged(phase) }
        // Keep the screen awake during questions (native wake lock).
        .onChange(of: store.step, initial: true) { _, step in UIApplication.shared.isIdleTimerDisabled = step == .game }
    }

    @ViewBuilder private var screen: some View {
        switch store.step {
        case .loading:
            StatusView(icon: nil, message: nil)
        case .error:
            StatusView(icon: "exclamationmark.triangle.fill", message: store.t("status_screen", "error_text"),
                       actionLabel: store.t("status_screen", "retry_label")) { Task { await store.load() } }
        case .noGame:
            StatusView(icon: "moon.stars.fill", message: store.t("status_screen", "no_game_text"))
        case .welcome:
            WelcomeView(store: store)
        case .game:
            GameView(store: store)
        case .result:
            ResultScreen(store: store)
        }
    }

    private var settingsBar: some View {
        HStack {
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.title3).foregroundStyle(Theme.textMuted).padding(12)
            }
            .accessibilityLabel(store.t("settings_screen", "settings_title"))
        }
        .padding(.horizontal, 8)
    }
}

struct SettingsSheet: View {
    let store: GameStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Picker(store.t("settings_screen", "language"), selection: Binding(get: { store.i18n.lang }, set: store.setLanguage)) {
                    ForEach(store.i18n.languages, id: \.self) { Text(store.i18n.nativeName($0)).tag($0) }
                }
            }
            .navigationTitle(store.t("settings_screen", "settings_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(store.t("settings_screen", "done_label")) { dismiss() } }
        }
        .presentationDetents([.medium])
    }
}
