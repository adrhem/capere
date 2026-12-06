# Capere: design decisions

Why Capere is built the way it is. The short version of each decision lives in the Decision log in [AGENTS.md](../AGENTS.md); this file keeps the reasoning, so a decision isn't re-discussed without new information. A change to one of them starts with a proposal.

Reference toolchain: Xcode 27.2, Swift 6.4, iOS 27.2.

---

## Overview

- **Goal:** the clipboard history Android has and iOS lacks. Save text and images from anywhere, see them as a list of cards, and tap one to copy it again.
- **How things get in:** iOS doesn't let an app watch the clipboard or add itself to the text selection menu. That leaves two ways in:
  1. **The share sheet:** select text or an image → *Share* → *Capere* in the app row, or *Save to Capere* in the actions list (D2).
  2. **Paste inside the app:** copy as usual, open Capere, tap Paste (D6).
- **The app:** one screen of cards. Settings, Paste and a menu with Clear History at the top; Search at the bottom. Tapping a card copies it, and each card has a share button. Items can be pinned.
- **Settings:** delete items after 15 minutes, 1 hour, 1 day or never; accent color; about.
- **Simple on purpose:** no database, no dependencies, no network, no account.

---

## D1. Minimum iOS 27

Liquid Glass needs iOS 26 or later; iOS 27 is the current system and the reference toolchain, so the codebase carries no `#available` branches. Raising the minimum later is easy; lowering it means auditing every newer API in use.

## D2. Capture through the share sheet

| Option | Where it shows | Pros | Cons |
|---|---|---|---|
| **Action extension** (`com.apple.ui-services`) | The actions list: *Copy*, *Save to Files*… | Matches what it does (it's an action, not a destination); sits next to *Copy*; can be moved into Favorites | Monochrome icon; starts out under *More* |
| **Share extension** (`com.apple.share-services`) | The app row: AirDrop, Messages, chat apps… | Color icon, easy to find | That row is for sending to someone; it shares its slots with the apps people send things with |
| Custom keyboard | Any text field | Closest to Android (some keyboards show the clipboard history) | Switching keyboards, *Full Access* to touch the clipboard, can't insert images. A lot of work for a worse result |

- **Both extensions ship, with the same code.** "Save to Capere" (`CapereAction`, no UI: the sheet closes once the items are saved) and "Capere" in the app row (`CapereShare`, a checkmark that closes itself, or a cross when nothing could be saved). Each is a thin target around the same `Saver`; the difference is the `Info.plist`. Each one is where some people look first.
- **Activation rule:** text, a web URL (saved as text) and up to 20 images. Anything else (PDFs, videos, contacts) doesn't offer Capere.
- **Images go in as files:** `loadFileRepresentation` copies the bytes and never decodes them. Extensions have a tight memory limit (~120 MB), and a decoded 48 MP photo would exceed it. When an app hands over only an in-memory image (no file), it's encoded once as PNG, up to 16 MP (a bigger one wouldn't fit the extension's memory once decoded). It's read with `loadItem`, deprecated but the only call that reads an image registered the pre-iOS 11 way (Telegram: a `UIImage` under `public.image`, which `loadObject` can't coerce).
- **Some apps offer only `public.image`** (no concrete format, no file extension): the file is named after the format ImageIO finds in its bytes.
- **Text comes in different classes:** apps register `public.plain-text` as a string, as data, or as an attributed string, and asking for the wrong one fails ("could not coerce an item to class NSString"). Each is tried in turn. Messages hands over plain-text data that is a keyed archive of a string; it's unarchived (secure coding, strings only), never saved as is.
- **Limits:** text up to 1 MB, so every card can read its whole text without stalling the list.
- The loading lives in CapereKit (`Store+ItemProvider.swift`), shared by both extensions and by Paste, and tested on the simulator.

## D3. Storage: files in the App Group container, no database

The app and the extensions are separate processes, so the data lives in a shared App Group container.

| Option | Pros | Cons |
|---|---|---|
| **One file per item** | No code to write a schema, migrate it or sync it between processes; every save is one atomic file write; deleting means deleting a file | No queries (not needed: a list sorted by date) |
| SwiftData (App Group) | Native, `@Query` | Changes made by an extension aren't reliably picked up by an app that's already open; migrations |
| SQLite (GRDB or the C API) | Correct across processes (WAL) | A dependency or C boilerplate, and a schema, for a list of a few hundred items |
| UserDefaults | Already there | Not for images or for unbounded data |

**Chosen: files.** A clipboard is a list sorted by date, and the file system already does that.

- **Layout:** `Items/<sha256>.<ext>` in the App Group container. Text is `.txt` (UTF-8); images keep their bytes and extension (`.heic`, `.jpg`, `.png`, `.gif`).
- **Order:** the file's modification date, newest first.
- **No duplicates for free:** the name is the content's hash, so saving the same text or image again only moves it to the top (updates its date), as Android does.
- **Pinned items:** `Pinned/<sha256>.<ext>`. Pinning and unpinning move the file; auto-delete (D5) and Clear (D6) skip that folder. Pinned items show first, then the rest, each group newest first. Saving content that's already pinned only updates its date. If the same content ends up in both folders (an extension saved it while the app pinned it), it shows once, pinned.
- **Atomic writes:** each save writes a hidden temporary file (already protected) and renames it into place, so a reader never sees half a file. The temporary file is removed whether the save succeeds or fails, and pruning (D5) removes one left by an extension iOS killed mid-save.
- **Across processes:** an extension runs while Capere is in the background, so the app rereads the folders each time it becomes active (`scenePhase == .active`). No notifications between processes.
- **Protection:** `NSFileProtectionComplete` (a clipboard may hold passwords; the app and the extensions only run unlocked). Excluded from iCloud backup: it's short-lived data.
- **Thumbnails** aren't stored: ImageIO (`CGImageSourceCreateThumbnailAtIndex`) downsamples to the card's size, off the main thread and only while the card is on screen.
- **The layout is a contract.** An app update must read what the previous version wrote; a change to it ships with a one-time move at launch.

## D4. Preferences in App Group `UserDefaults`

Retention (D5) and accent color, through `@AppStorage(store: UserDefaults(suiteName: appGroup))`. The extensions read both: retention to prune, and the color for the share extension's checkmark.

## D5. Auto-delete by age

- *Delete Items After*: 15 minutes, 1 hour, 1 day, Never. It applies to each item from the moment it was saved (or last re-saved, D3), not as a wipe of everything every 15 minutes. Pinned items are never deleted. Unpinning counts as saving again, so an item pinned long ago isn't deleted the moment it's unpinned.
- **Default: Never.** Nothing disappears unless the user chooses it.
- **When:** each time the app becomes active, and on each save from an extension. The list also hides items as they expire while it's open (it redraws every minute), so an expired item is never shown even if it's still on disk.
- `ponytail:` no background task. An expired item stays on disk until the app or an extension runs next. Upgrade path: a `BGAppRefreshTask`, which iOS runs when it decides to, so it guarantees nothing either.
- Pure logic in `CapereKit`, with the clock injected (`now: Date`), tested.

## D6. Copying and pasting inside the app

- **Paste:** the system paste control (text, URLs and images), so iOS doesn't show the "Allow Paste" alert. It's UIKit's `UIPasteControl` rather than SwiftUI's `PasteButton`, which always draws a filled background: the UIKit one takes a background close to the bar's, so only its icon shows, in the accent color. iOS keeps it opaque and fixes its colors once made, so a new accent or appearance makes a new control. **The app never reads the clipboard on its own** (that would bring the alert up on every launch).
- **Tap a card = copy.** Haptic feedback plus a short "Copied" message on glass. Images are copied with their original bytes and type (`UIPasteboard.setItems`).
- **One visible button per card: Share** (`ShareLink`). A second "copy" button would duplicate the tap. A context menu (long press) offers Copy, Share, Pin or Unpin, and Delete; swipe to delete.
- **Clear History** lives in the "…" menu: it's rare and destructive, so it's one tap away, behind the menu. It asks for confirmation with the count ("23 items will be deleted. Pinned items stay.") and keeps pinned items.
- **Accessibility:** each card is one button ("Copy: <preview>") with Pin and Delete as accessibility actions; Share stays its own button, since an accessibility action can't present the share sheet.

## D7. UI

- **One screen:** `NavigationStack` with a list of cards. Top bar: Settings (gear) on the left; Paste and a "…" menu with Clear History on the right. Bottom bar: Search on the right, within the thumb's reach. The "Copied" message sits above the bottom bar.
- **Cards:** text shows up to 6 lines; images as a thumbnail with the card's width; the relative date ("5 min ago") in secondary text; a pin mark on pinned items.
- **Search:** text only, from a search button at the bottom that opens the field (`searchable`, minimized). Every word of the query must appear, in any order, ignoring case and accents (`localizedStandardContains`): "robotica asimov" finds "La primera ley de la robótica por Isaac Asimov". No index: the texts are read from their files on each search, which is fast enough for a few hundred items (`ponytail:` in `ClipboardView`).
- **Empty state:** `ContentUnavailableView` saying how to add items ("Share text or an image to Capere, or paste it here"). It's the only onboarding.
- **Liquid Glass:** system components only (toolbar, buttons, sheets), so the glass comes for free. **No `glassEffect` on the cards:** Apple keeps glass for the control layer, and content goes underneath.
- **Settings** (sheet), in this order: Clipboard (*Delete Items After*, a menu picker), Appearance (accent color: a palette of 8 presets, saved by name, not a free `ColorPicker`), About (version, source code, MIT license, credits).
- **Icon:** an Icon Composer file (`Capere/AppIcon.icon`) with light, dark and tinted variants: only the Heroicons *clipboard-document-check* glyph (MIT), with no word or lines, so it reads well when tinted.
- **Languages:** String Catalogs in English and Spanish (`Localizable.xcstrings` per target, `InfoPlist.xcstrings` for the action's name). The build extracts new UI strings into them.
- The copy rules in AGENTS.md (*UI copy & Settings guidelines*) apply.

## D8. Project layout and tooling

- XcodeGen (`project.yml`); the generated `.xcodeproj` is gitignored, and `project.yml` is the source of truth.
- `Config/Shared.xcconfig` (committed) defines `APP_BUNDLE_IDENTIFIER = me.bincat.capere`; a gitignored `Config/Local.xcconfig` sets `DEVELOPMENT_TEAM`, and a contributor's own `APP_BUNDLE_IDENTIFIER`.
- **Everything derives from that one ID:** the app's bundle ID is `$(APP_BUNDLE_IDENTIFIER)`, the extensions' `$(APP_BUNDLE_IDENTIFIER).action` and `.share`, and the App Group `group.$(APP_BUNDLE_IDENTIFIER)` (`APP_GROUP`), used by every target's entitlements and an `Info.plist` key the code reads (`AppGroup` in CapereKit). It can't derive from `PRODUCT_BUNDLE_IDENTIFIER`: that differs per target, so each extension would get a group of its own and share nothing. A contributor changes only their ID.
- **Three targets:** the app, the action extension and the share extension.
- **One local package, `Packages/CapereKit`, with one module:** the item model, the store (D3) and retention (D5). Foundation, CryptoKit, ImageIO and UniformTypeIdentifiers only, plus UIKit for reading item providers. Every target uses it; `swift test` on macOS tests it with no simulator.
- **No dependencies.** Adding one is a decision of its own.
- Makefile as the single source of commands, `swift format`, a pre-push hook, Swift 6 with complete strict concurrency, Swift Testing.
- CI on GitHub Actions runs `make check` on every push to `main` and every pull request.

## D9. Privacy

- No network, no analytics, nothing leaves the device. App Store privacy label: *Data Not Collected*.
- `PrivacyInfo.xcprivacy` in every target: required-reason APIs `UserDefaults` (`1C8F.1`, App Group) and file timestamps (`C617.1`, files in the container).
- `ITSAppUsesNonExemptEncryption = NO`: SHA-256 for file names is not encryption, and TestFlight stops asking on every build.
- Debug builds log what each extension receives (types, sizes, timing; never the content) to a file in the container, shown in Settings. Release builds compile it out.

## D10. Extract text from images

- **Vision on the device** (`RecognizeTextRequest`, the engine behind Live Text), with the language detected: no network, no new permission, no dependency. It runs only when asked, so a save stays a plain copy (D2) and nothing is stored besides the image.
- **Where:** "Extract Text" in an image card's context menu (touch and hold), as its leading swipe action (swipe right) and as an accessibility action.
- **What:** a sheet with one row per recognized line, in Vision's order (down one column, then the next). Tap a row to copy it; *Copy All* copies every line, one per line. The rows just copied get a checkmark; an empty result, or an image Vision can't read, says so.
- Not VisionKit's Live Text overlay: selecting on the image itself is harder to do line by line. Searching images by their text would need the text cached, so it stays an idea.

---

## Ideas

Not commitments. Each one starts with a proposal.

- **Save the clipboard with one gesture (the closest to Android).** An App Intent, "Save to Capere", that takes text or an image. A Shortcut (*Get Clipboard → Save to Capere*) runs it from Back Tap, the Action button or a Control Center control. Open questions: whether the intent can run without opening the app, and whether Shortcuts shows the paste alert.
- **A widget** with the latest items; tapping one copies it (an interactive widget with an App Intent).
- **Undo after deleting:** a few seconds' "Undo" message after a swipe or Clear History. It needs the delete held back (or a copy kept) with the item's date and pinned state; most useful for Clear History.
- **Select several items** ("Select" in the "…" menu) to delete or pin them at once.
- **iCloud sync** between devices. Universal Clipboard already covers copying between one person's devices.
