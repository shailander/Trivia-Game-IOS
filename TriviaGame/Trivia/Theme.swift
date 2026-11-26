import SwiftUI

/// "Classic Quiz Show": deep indigo stage, spotlight gold, bold rounded type.
/// Every colour/font/radius lives here; screens use roles only, so a re-theme is a one-file change.
enum Theme {
    // Base roles
    static let background = Color(hex: 0x120D38)
    static let backgroundTop = Color(hex: 0x2A1D74)
    static let surface = Color(hex: 0x221A5A)
    static let surfaceRaised = Color(hex: 0x2F2578)
    static let text = Color.white
    static let textMuted = Color(hex: 0xC9C3F2)
    static let primary = Color(hex: 0xFFC83D)
    static let primaryDisabled = Color(hex: 0x4A4180)
    static let textOnPrimary = Color(hex: 0x1B1446)
    static let accent = Color(hex: 0xFFC83D)
    static let correct = Color(hex: 0x2ECC71)
    static let correctSurface = Color(hex: 0x17533A)
    static let incorrect = Color(hex: 0xFF5A5F)
    static let incorrectSurface = Color(hex: 0x5E1F33)
    static let timer = Color(hex: 0xFFC83D)
    static let timerWarning = Color(hex: 0xFF5A5F)

    // Trivia roles
    static let option = surfaceRaised
    static let optionBorder = Color.white.opacity(0.14)
    static let optionSelected = Color(hex: 0x4A3A12)
    static let chipCorrect = correct
    static let chipIncorrect = incorrect
    static let textOnChip = Color(hex: 0x14102E)
    static let points = primary
    static let playAgainButton = surfaceRaised
    static let nbaButton = Color(hex: 0x6EC6FF)
    static let shareButton = primary

    // Type
    static let fontDisplay = Font.system(size: 34, weight: .black, design: .rounded)
    static let fontTitle = Font.system(.title2, design: .rounded).weight(.heavy)
    static let fontBody = Font.system(.body, design: .rounded)
    static let fontLabel = Font.system(.subheadline, design: .rounded).weight(.semibold)
    static let fontButton = Font.system(.headline, design: .rounded).weight(.heavy)

    // Shape, space, motion
    static let radiusSM: CGFloat = 10
    static let radiusMD: CGFloat = 16
    static let radiusLG: CGFloat = 24
    static let space: CGFloat = 16
    static let durationFast = 0.15
    static let durationBase = 0.3
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Stage backdrop: indigo gradient with a gold spotlight from above.
struct StageBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.backgroundTop, Theme.background], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.primary.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

struct QuizButtonStyle: ButtonStyle {
    var background = Theme.primary
    var foreground = Theme.textOnPrimary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.fontButton)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, Theme.space)
            .foregroundStyle(isEnabled ? foreground : Theme.textMuted)
            .background(isEnabled ? background : Theme.primaryDisabled, in: RoundedRectangle(cornerRadius: Theme.radiusMD))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: Theme.durationFast), value: configuration.isPressed)
    }
}

/// Full-screen loader / error / no-game.
struct StatusView: View {
    let icon: String?
    let message: String?
    var actionLabel: String?
    var action: (() -> Void)?

    var body: some View {
        ZStack {
            StageBackground()
            VStack(spacing: Theme.space) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 48)).foregroundStyle(Theme.primary)
                } else {
                    ProgressView().tint(Theme.primary).controlSize(.large)
                }
                if let message {
                    Text(message).font(Theme.fontBody).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                }
                if let actionLabel, let action {
                    Button(actionLabel, action: action).buttonStyle(QuizButtonStyle()).frame(maxWidth: 240)
                }
            }
            .padding(32)
        }
    }
}

/// Celebration for scores ≥ 60%. Callers skip it under Reduce Motion.
struct Confetti: View {
    private struct Piece { let x, delay, speed, spin, size: Double; let color: Color }
    @State private var start = Date()
    @State private var pieces: [Piece] = (0..<90).map { _ in
        Piece(x: .random(in: 0...1), delay: .random(in: 0...0.9), speed: .random(in: 0.35...0.7),
              spin: .random(in: 2...6), size: .random(in: 6...11),
              color: [Theme.primary, Theme.correct, Theme.incorrect, Theme.nbaButton, .white].randomElement()!)
    }

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { gc, size in
                let t = context.date.timeIntervalSince(start)
                for p in pieces {
                    let lt = t - p.delay
                    guard lt > 0 else { continue }
                    let y = lt * p.speed * size.height - 20
                    guard y < size.height + 20 else { continue }
                    let x = p.x * size.width + sin(lt * p.spin) * 18
                    var piece = gc
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(lt * p.spin))
                    piece.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 3, width: p.size, height: p.size * 0.6)), with: .color(p.color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .ignoresSafeArea()
    }
}
