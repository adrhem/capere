# Capere

A clipboard history for iOS. Save text and images from anywhere, and copy them again with one tap.

*Capere* is Latin for "to take".

<p align="center">
  <img src="docs/demo.gif" width="300" alt="Capere's list of saved items: a pinned Isaac Asimov quote, a Julio Cortázar poem and a photo. Searching &quot;vacios&quot; finds the poem, accents ignored.">
</p>

> **Status:** version 1.0, coming soon to the App Store. The design decisions are in [docs/plan.md](docs/plan.md).

## How it works

iOS doesn't let apps keep a history of what you copy, or add themselves to the menu that appears when you select text. Capere uses what iOS does allow:

- **From any app:** select text (or open an image) and choose *Share > Save to Capere*. The first time, it's under *More*: move it into Favorites to keep it at the top of the list.
- **From the clipboard:** copy as usual, open Capere and tap Paste.

Capere shows what you saved as a list of cards, newest first. Tap a card to copy it again, or share it. Pin the ones you want to keep; the rest can be deleted automatically after 15 minutes, 1 hour or 1 day, or never.

## Principles

- Native frameworks only: SwiftUI, Liquid Glass, the share sheet. No dependencies.
- Private by design: no network, no analytics, no account. Everything stays on your iPhone, and Capere never reads the clipboard unless you tap Paste. See the [privacy policy](docs/privacy.md).
- One screen, simple on purpose.

## Requirements

- An iPhone with iOS 27 or later (iPad isn't supported)
- Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Building

The Xcode project is generated from `project.yml` and is not committed, so you never need the Xcode GUI. Day-to-day commands are `make` targets; they run in `/bin/sh`, so they work from any shell.

```sh
brew install xcodegen xcode-build-server

make          # list every target
make hooks    # once per clone: lint + test before every push
make test     # package tests on macOS, no simulator
make run      # generate the project, build, and launch on the iPhone 18 Pro simulator
make run SIM="iPhone 18 Pro Max"   # another simulator
```

The full list is in [AGENTS.md](AGENTS.md#commands); each target's raw command is in the [Makefile](Makefile).

### Signing for a device

Simulator builds need no signing setup. For a device, create `Config/Local.xcconfig` (gitignored) with your team ID, and your own bundle ID unless you are the maintainer:

```
DEVELOPMENT_TEAM = ABCDE12345
APP_BUNDLE_IDENTIFIER = com.example.capere
```

The extensions' bundle IDs (`<your ID>.action`, `<your ID>.share`) and the App Group (`group.<your ID>`) follow from it.

Then, once:

1. Sign in to Xcode under *Settings > Accounts* with an Apple ID on that team. This is the only step that needs the Xcode GUI.
2. Connect the iPhone by USB, unlock it and tap *Trust This Computer*.
3. Turn on *Settings > Privacy & Security > Developer Mode* on the iPhone (it restarts), then confirm *Turn On* after unlocking.

`make device` builds, installs and launches the app on the first connected iPhone (`DEVICE=<UDID>` picks another; `xcrun devicectl list devices` lists them). The first run registers the device, the App IDs and the App Group on the team.

### Editor setup (VS Code)

Install the Swift extension. SourceKit-LSP understands `Packages/CapereKit` on its own; for the app and the extension it needs xcode-build-server. Run `make lsp` once (it builds, then writes `Capere/buildServer.json`), then *Swift: Restart LSP Server*. Build again after adding files.

## Known issues

- **"Save to Capere" shows a blank icon in the share sheet's actions list.** iOS 27 draws a placeholder grid in dark mode and a black square in light mode. What we tried that didn't fix it: a transparent template PNG (as Bitwarden's action ships), a one-layer Icon Composer icon, a view-based action, renaming the icon set, a new build number, and reinstalling and restarting the device. The action works; "Capere" in the app row shows its icon.

## Contributing

Agents and humans: read [AGENTS.md](AGENTS.md) first. It holds the conventions, commands and decision log. The App Store listing and the release checklist are in [docs/app-store.md](docs/app-store.md).

## License

[MIT](LICENSE). The app icon uses third-party works listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
