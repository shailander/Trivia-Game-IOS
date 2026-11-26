# Trivia Game (iOS)

A native SwiftUI trivia app built on LiveLike Arcade (`trivia@1.24.0`, `common@1.0.0`). Questions and gameplay
settings come from the LiveLike CMS when the app runs, so you change a quiz in the CMS, not in code.

## Requirements

- Xcode 16 or newer (built and tested with Xcode 27.2)
- iOS 17.0+ (iPhone and iPad)
- No third-party dependencies

## Run in Xcode

1. Open `TriviaGame.xcodeproj` (double-click it, or `open TriviaGame.xcodeproj`).
2. In the toolbar, choose the **TriviaGame** scheme and an iPhone simulator, e.g. *iPhone 17 Pro*.
3. Press **⌘R** (Product → Run).

The app creates an anonymous LiveLike profile, loads the configured instance and shows the welcome screen.

### Run on a real iPhone

1. Plug in the iPhone (or pair it over Wi-Fi) and pick it as the run destination.
2. Select the **TriviaGame** target → **Signing & Capabilities** → choose your **Team**.
   If Xcode says the bundle ID is taken, change `com.livelike.TriviaGame` to one you own.
3. Press **⌘R**. The first time, trust the developer on the phone under
   *Settings → General → VPN & Device Management*.

### Build an app for TestFlight / the App Store

1. Set the run destination to **Any iOS Device (arm64)**.
2. **Product → Archive**.
3. In the Organizer, click **Distribute App** → **App Store Connect**.

Set the version and build number in the target's **General** tab (`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`).

## Configuration

The defaults are in `TriviaGame/Trivia/Config.swift`:

| Setting | Value |
|---|---|
| Environment | `production` (`development` / `staging` also available) |
| Client ID | `B9CeMpt1IaCSmkKJh4tszF9UO51sN0df4Gk2Wd6G` |
| Game ID | `G-01J98XY718P2DYDE12CFXWCBBY` |
| Instance ID | `I-01M86GR79DY7VW6HSEFZ3XZKZ1` (set to `""` to auto-pick the current one by schedule) |

### Overriding at launch

Launch arguments override the defaults, so one build can play any quiz. In Xcode:
**Product → Scheme → Edit Scheme… → Run → Arguments → Arguments Passed On Launch**, then add e.g.:

```
-instanceId I-XXXXXXXXXXXXXXXXXXXXXXXXXX
-accessToken eyJhbGciOi...   # play as a signed-in LiveLike user instead of anonymous
-lang fr                     # force a UI language the instance has translations for
```

`clientId`, `gameId`, `instanceId` and `accessToken` also accept the snake_case spelling (`instance_id`, …).

### Resetting the player

The anonymous profile is stored in the Keychain under `livelike-user-auth-<clientId>`. To start fresh,
delete the app from the simulator or device (or *Device → Erase All Content and Settings* in the Simulator).

## What the CMS controls

All of these are set per instance in the LiveLike CMS; the app reads them when it runs:

- Welcome screen on/off, how-to-play block, start button label
- Question timers (countdown or progress bar), feedback and points, auto-advance, submit button
- Result title, total points, answer review, sharing, "Play again", call-to-action button
- Live (time-synced) trivia
- Translations and the language picker

The look (colours, fonts) comes from `TriviaGame/Trivia/Theme.swift`, not the CMS. Edit that one file to re-theme.

## Project layout

```
TriviaGame/
  TriviaGameApp.swift        App entry
  LiveLike/InitLiveLike.swift  Gets the LiveLike profile (the only place that does), then mounts the game
  Trivia/
    Config.swift             Environments, IDs, game constants
    API.swift                One helper per endpoint (Arcade + LiveLike REST)
    Question.swift           Merges question widgets with past answers
    GameStore.swift          Game state machine: welcome → game → result, review, replay, live
    Analytics.swift          Batched analytics events
    I18n.swift               Translations and built-in English strings
    Theme.swift              Colours, fonts, shared components
    TriviaGameView.swift     Game root view + settings sheet
    Screens/                 Welcome, Game, Result
livelike/arcade.json         Arcade doc versions this code was built against (used for upgrades)
```

## Upgrading

`livelike/arcade.json` records which Arcade docs this was built from. Ask Claude Code (with the Arcade Game Builder
MCP) to check for game updates; it compares this file with the latest versions and lists the upgrade steps.
