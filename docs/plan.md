# Capere: plan and decisions

Status: **Phases 0, 2 and 3 done; Phase 4 waits on the icon, Phase 5 on App Store Connect; Phase 1 (extension spike) waits on its second round of device checks.** The short version of each decision lives in the Decision log in [AGENTS.md](../AGENTS.md); this file keeps the reasoning.

Reference toolchain: Xcode 27.2, Swift 6.4, iOS 27.2.

---

## 1. Summary

- **Goal:** the clipboard history Android has and iOS lacks. Save text and images from anywhere, see them as a list of cards, and tap one to copy it again.
- **How things get in:** iOS doesn't let an app watch the clipboard or add itself to the text selection menu. Two ways in, then:
  1. **The share sheet:** select text → *Share*, or share an image → *Save to Capere* (an action extension, D2).
  2. **Paste inside the app:** copy as usual, open Capere, tap Paste (D6).
- **The app:** one screen. Paste, Clear and Settings in the toolbar; cards below. Tapping a card copies it, and each card has a share button. Items can be pinned.
- **Settings:** delete items after 15 minutes, 1 hour, 1 day or never; accent color; about and credits.
- **Simple on purpose:** no database, no dependencies, no network, no account. MIT, open source, released on the App Store.

---

## 2. Decisions

### D1. Minimum iOS 27 ✅

Liquid Glass needs iOS 26 or later; iOS 27 is the current system and the reference toolchain, so the codebase carries no `#available` branches. Raising the minimum later is easy; lowering it means auditing every newer API in use.

### D2. Capture: an action extension in the share sheet ✅

| Option | Where it shows | Pros | Cons |
|---|---|---|---|
| **Action extension** (`com.apple.ui-services`) | The actions list: *Copy*, *Save to Files*… | Matches what it does (it's an action, not a destination); sits next to *Copy*; can be moved into Favorites at the top of the list | Monochrome icon; hidden under *More* until it's moved into Favorites |
| Share extension (`com.apple.share-services`) | The app row: AirDrop, Messages, chat apps… | Color icon, easy to see | That row is for sending to someone; it shares its slots with the apps people use to send things |
| Custom keyboard | Any text field | Closest to Android (some keyboards show the clipboard history) | Switching keyboards, *Full Access* to touch the clipboard, can't insert images. A lot of work for a worse result |

- **Chosen: an action extension, "Save to Capere".** A share extension is the same code with a different `Info.plist`; it's the fallback if the spike shows the action is hard to reach.
- **Activation rule:** text, a web URL (saved as text) and up to 20 images. Anything else (PDFs, videos, contacts) doesn't offer the action.
- **Images go in as files:** `loadFileRepresentation` copies the bytes and never decodes them. Extensions have a tight memory limit (~120 MB), and a decoded 48 MP photo would exceed it. When an app hands over only an in-memory image (no file), it's encoded as PNG.
- **Feedback:** with UI, a checkmark that closes itself; without UI, the sheet just closes. The spike picks one (Phase 1).
- **An app can ship both.** The spike tries the action and a share extension side by side; it decides whether the share extension ships too (an icon in the app row), replaces the action, or goes.
- **Text comes in different classes:** some apps register `public.plain-text` as data or an attributed string, and asking for a `String` fails. The extension tries each in turn.
- **Some apps offer only `public.image`** (no concrete format, no file extension): the file is named after the format ImageIO finds in its bytes.

**Spike (Phase 1). The extension passes if:**
1. It shows up and saves from Safari (selected text, a page URL), Notes, Photos (one and several photos), Messages and at least two third-party chat apps.
2. A large photo (48 MP HEIC) and 20 photos at once save without the extension being killed.
3. A saved image, copied back from Capere, pastes into Messages, Notes and the same chat apps (D6).

### D3. Storage: files in the App Group container, no database ✅

The app and the extension are separate processes, so the data lives in a shared App Group container.

| Option | Pros | Cons |
|---|---|---|
| **One file per item** | No code to write a schema, migrate it or sync it between processes; every save is one atomic file write; deleting means deleting a file | No queries (not needed: a list sorted by date) |
| SwiftData (App Group) | Native, `@Query` | Changes made by the extension aren't reliably picked up by an app that's already open; migrations |
| SQLite (GRDB or the C API) | Correct across processes (WAL) | A dependency or C boilerplate, and a schema, for a list of a few hundred items |
| UserDefaults | Already there | Not for images or for unbounded data |

**Chosen: files.** A clipboard is a list sorted by date, and the file system already does that.

- **Layout:** `Items/<sha256>.<ext>` in the App Group container. Text is `.txt` (UTF-8); images keep their bytes and extension (`.heic`, `.jpg`, `.png`, `.gif`).
- **Order:** the file's modification date, newest first.
- **No duplicates for free:** the name is the content's hash, so saving the same text or image again only moves it to the top (updates its date), as Android does.
- **Pinned items:** `Pinned/<sha256>.<ext>`. Pinning and unpinning move the file; auto-delete (D5) and Clear (D6) skip that folder. Pinned items show first, then the rest, each group newest first. Saving content that's already pinned only updates its date.
- **Across processes:** the extension runs while Capere is in the background, so the app rereads the folders each time it becomes active (`scenePhase == .active`). No notifications between processes.
- **Protection:** `NSFileProtectionComplete` (a clipboard may hold passwords; the app and the extension only run unlocked). Excluded from iCloud backup: it's short-lived data.
- **Thumbnails** aren't stored: ImageIO (`CGImageSourceCreateThumbnailAtIndex`) downsamples to the card's size, off the main thread and only while the card is on screen.
- **The layout is a contract.** An app update must read what the previous version wrote; a change to it ships with a one-time move at launch.

### D4. Preferences in App Group `UserDefaults` ✅

Retention (D5) and accent color, through `@AppStorage(store: UserDefaults(suiteName: appGroup))`. The extension reads both: retention to prune, and the color for its own UI if it has one.

### D5. Auto-delete by age ✅

- *Delete Items After*: 15 minutes, 1 hour, 1 day, Never. It applies to each item from the moment it was saved (or last re-saved, D3), not as a wipe of everything every 15 minutes. Pinned items are never deleted. Unpinning counts as saving again, so an item pinned long ago isn't deleted the moment it's unpinned.
- **Default: Never.** Nothing disappears unless the user chooses it.
- **When:** each time the app becomes active, and on each save from the extension. The list also hides expired items, so one is never shown even if it's still on disk.
- `ponytail:` no background task. An expired item stays on disk until the app or the extension runs next. Upgrade path: a `BGAppRefreshTask`, which iOS runs when it decides to, so it guarantees nothing either.
- Pure logic in `CapereKit`, with the clock injected (`now: Date`), tested.

### D6. Copying and pasting inside the app ✅

- **Paste:** SwiftUI's `PasteButton` (text, URLs and images). It's the system button, so iOS doesn't show the "Allow Paste" alert. **The app never reads the clipboard on its own** (that would bring the alert up on every launch).
- **Tap a card = copy.** Haptic feedback plus a short "Copied" message on glass. Images are copied with their original bytes and type (`UIPasteboard.setItems`); if the spike shows a destination rejecting HEIC, a JPEG copy is added to the same item.
- **One visible button per card: Share** (`ShareLink`). A second "copy" button would duplicate the tap. A context menu (long press) offers Copy, Share, Pin or Unpin, and Delete; swipe to delete.
- **Clear** asks for confirmation (`confirmationDialog`) and keeps pinned items.
- **Accessibility:** each card is one button ("Copy: <preview>") with Share, Pin and Delete as accessibility actions.

### D7. UI ✅

- **One screen:** `NavigationStack` with a list of cards. Toolbar: Settings (gear) on the left; Clear and Paste on the right.
- **Cards:** text shows up to 6 lines; images as a thumbnail with the card's width; the relative date ("5 min ago") in secondary text; a pin mark on pinned items.
- **Empty state:** `ContentUnavailableView` showing how to save: "Share text or an image and choose Save to Capere". It's the only onboarding, and it matters, because the action starts out hidden under *More*.
- **Liquid Glass:** system components only (toolbar, buttons, sheets), so the glass comes for free. **No `glassEffect` on the cards:** Apple keeps glass for the control layer, and content goes underneath.
- **Settings** (sheet), in this order: Clipboard (*Delete Items After*, a menu picker), Appearance (accent color: a palette of ~8 presets, saved by name, not a free `ColorPicker`), About (version, GitHub repository, MIT license, credits).
- **Icon** made with Icon Composer (layered, Liquid Glass, with light, dark and tinted variants). The action extension needs a monochrome glyph.
- **Languages:** String Catalog with English and Spanish from the start.
- The copy rules in AGENTS.md (*UI copy & Settings guidelines*) apply.

### D8. Project layout and tooling ✅

- XcodeGen (`project.yml`); the generated `.xcodeproj` is gitignored. Analogy: Expo's prebuild, where `app.json` is the source of truth and the native folder is disposable.
- `Config/Shared.xcconfig` (committed) defines `APP_BUNDLE_IDENTIFIER = me.bincat.capere`; a gitignored `Config/Local.xcconfig` sets `DEVELOPMENT_TEAM`, and a contributor's own `APP_BUNDLE_IDENTIFIER`.
- **Everything derives from that one ID:** the app's bundle ID is `$(APP_BUNDLE_IDENTIFIER)`, the extension's `$(APP_BUNDLE_IDENTIFIER).action`, and the App Group `group.$(APP_BUNDLE_IDENTIFIER)` (`APP_GROUP`), used by both targets' entitlements and an `Info.plist` key the code reads (`AppGroup` in CapereKit). It can't derive from `PRODUCT_BUNDLE_IDENTIFIER`: that differs per target, so the extension would get a group of its own and share nothing. A contributor changes only their ID.
- **Two targets:** the app and the action extension.
- **One local package, `Packages/CapereKit`, with one module:** the item model, the store (D3) and retention (D5). Foundation, CryptoKit, ImageIO and UniformTypeIdentifiers only. The app and the extension both use it; `swift test` on macOS tests it with no simulator.
- **No dependencies.** Adding one is a decision of its own.
- Makefile as the single source of commands, `swift format`, a pre-push hook, Swift 6 with complete strict concurrency, Swift Testing.
- CI on GitHub Actions running `make check` on every push to `main` and every pull request: free for public repositories, macOS runners included.

### D9. Privacy ✅

- No network, no analytics, nothing leaves the device. App Store privacy label: *Data Not Collected*.
- `PrivacyInfo.xcprivacy` in the app and in the extension: required-reason APIs `UserDefaults` (`1C8F.1`, App Group) and file timestamps (`C617.1`, files in the container).
- `ITSAppUsesNonExemptEncryption = NO` in both `Info.plist`s: SHA-256 for file names is not encryption, and TestFlight stops asking on every build.

---

## 3. Phases

Ordered by dependency. Every step ends with something verifiable and a proposed commit message.

### Phase 0: Scaffolding
- [x] LICENSE (MIT), README.md, AGENTS.md, CLAUDE.md, this plan.
- [x] .gitignore, .swift-format, .githooks, `.mcp.json` (XcodeBuildMCP, pinned).
- [x] `project.yml` (app + action extension, App Group, iOS 27), `Config/Shared.xcconfig`, Makefile. The Info.plists and entitlements are generated from `project.yml` (gitignored).
- [x] `Packages/CapereKit` with `AppGroup` (the shared container, read from `Info.plist`) and its test; an app that launches to its empty state; an action extension that accepts a request and saves nothing yet.
- **Verify:** `make check` passes; `make run` opens the app on the simulator.

### Phase 1: Extension spike (D2)
- [x] Two extensions with the same save: the "Save to Capere" action (no UI) and a "Capere" share extension in the app row (a checkmark, target `CapereShare`). They write whatever they receive to `Spike/` in the App Group container, and log the types each attachment offers, the time and the memory left.
- [x] First device run: text failed to load ("could not coerce to NSString") and images from apps that offer only `public.image` saved without an extension. Both fixed (D2).
- [x] A debug screen in the app that lists it, shows the log and copies an item back (the original bytes; or the original plus a JPEG).
- [ ] Check D2's criteria 1–3 on a device (the simulator has no chat apps and no 48 MP photos); delete what doesn't ship.
- **Verify:** results written into D2 and D6; action, share extension or both decided.

### Phase 2: The store (CapereKit)
- [x] Save text and image (atomically, named by SHA-256), a re-save moves the item to the top, list pinned first then newest first, pin and unpin, delete one, clear (pinned kept), prune by age with the clock injected (pinned kept). `Store` and `Retention` in CapereKit.
- **Verify:** `make test` covers save, duplicates, order, pinning, prune and clear.

### Phase 3: The screen
- [x] List of cards, tap to copy (haptic + message), Share, context menu (Pin included), swipe to delete, Paste (`PasteButton`), Clear with confirmation, empty state.
- [x] The extensions use the store (`Saver`; the provider loading lives in CapereKit, shared with Paste); the app rereads it on becoming active. Debug builds keep the spike's log, in Settings.
- **Verify:** save from Safari and Photos, open Capere, copy a card and paste it elsewhere; paste from inside the app; pin an item and Clear.

### Phase 4: Settings and polish
- [x] Settings sheet (retention, accent color, About), pruning on becoming active and on every save. The list also hides items as they expire while it's open (it redraws every minute).
- [x] String Catalogs in English and Spanish (`Localizable.xcstrings` per target, `InfoPlist.xcstrings` for the action's name).
- [ ] Icon (Icon Composer) and the extension glyph; VoiceOver pass on a device.
- **Verify:** with 15 minutes, an unpinned item saved 16 minutes ago doesn't show and its file is gone, and a pinned one stays; the accent color changes the app and the extension.

### Phase 5: Release
- [ ] App IDs for the app and the extension, with the App Group capability (`xcodebuild -allowProvisioningUpdates` registers them on the first device build).
- [x] `PrivacyInfo.xcprivacy` (D9, `Config/`, copied into every target), CI (`make check` on every push to `main` and every pull request, on GitHub's `xcode-27` runner).
- [x] `make archive` and `make upload` (an App Store build through `xcodebuild -exportArchive`, `Config/ExportOptions.plist`; App Store Connect manages the build number).
- [ ] The app record in App Store Connect, then the first TestFlight build (needs the icon).
- [ ] App Store listing: screenshots, description, privacy label, and App Review notes explaining how to reach *Save to Capere* (the action starts under *More*). Draft text in [app-store.md](app-store.md).
- **Verify:** a TestFlight build installs and saves from the share sheet; the App Store submission is accepted.

### Optional (unscheduled)
Ideas, not commitments. Each one starts with a proposal.

- **Save the clipboard with one gesture (the closest to Android).** An App Intent, "Save to Capere", that takes text or an image. A Shortcut (*Get Clipboard → Save to Capere*) runs it from Back Tap (*Accessibility > Touch > Back Tap*), the Action button or a Control Center control (`ControlWidget`). Copy as usual, then double-tap the back of the phone. Spike first: whether the intent can run without opening the app, and whether Shortcuts shows the paste alert.
- **A widget** with the latest items; tapping one copies it (an interactive widget with an App Intent). Spike: writing to the clipboard from a widget's intent.
- **Search,** if the list ever gets long (with *Never*).
- **iCloud sync** between devices. Universal Clipboard already covers copying between one person's devices.

---

## 4. Resolved questions

1. **Minimum iOS 27** (D1).
2. **Items can be pinned:** pinned items survive auto-delete and Clear (D3, D5, D6).
3. **Distribution:** `make device` for development, TestFlight, then the App Store (Phase 5).
4. **Auto-delete defaults to Never** (D5).
