# App Store listing

Text for App Store Connect and the release checklist, kept here so they are reviewed like code.

## Name and subtitle

- **Name:** Capere
- **Subtitle (en):** Clipboard history
- **Subtitle (es):** Historial del portapapeles

## Description

**English**

Capere keeps a history of the text and images you save, so you can copy them again with one tap.

- Save from any app: share text or an image to Capere.
- Or copy as usual, open Capere and tap Paste.
- Tap a card to copy it again, or share it.
- Extract the text in an image and copy it line by line.
- Pin what you want to keep. Everything else can be deleted automatically after 15 minutes, 1 hour or 1 day, or never.

Private by design: no account, no network access, no analytics. Everything stays on your iPhone, and Capere never reads your clipboard unless you tap Paste.

Open source under the MIT license.

**Español**

Capere guarda un historial de los textos y las imágenes que guardas, para copiarlos de nuevo con un toque.

- Guarda desde cualquier app: comparte un texto o una imagen con Capere.
- O copia como siempre, abre Capere y toca Pegar.
- Toca una tarjeta para copiarla de nuevo, o compártela.
- Extrae el texto de una imagen y cópialo línea por línea.
- Fija lo que quieras conservar. Lo demás se puede borrar solo después de 15 minutos, 1 hora o 1 día, o nunca.

Privada por diseño: sin cuenta, sin acceso a la red, sin analíticas. Todo se queda en tu iPhone, y Capere nunca lee tu portapapeles a menos que toques Pegar.

Código abierto con licencia MIT.

## What's New in 1.1.0

**English**

- Extract the text in an image: swipe right on it, or touch and hold it, and copy the text line by line.
- Images shared from some apps are now saved.
- A simpler icon that looks good tinted.
- Delete is always red.

**Español**

- Extrae el texto de una imagen: deslízala a la derecha o mantenla presionada, y copia el texto línea por línea.
- Ahora se guardan las imágenes compartidas desde algunas apps.
- Un ícono más simple que se ve bien teñido.
- Eliminar siempre es rojo.

## Keywords

- **en:** clipboard,history,copy,paste,pasteboard,snippets,notes,save,text,images,ocr
- **es:** portapapeles,historial,copiar,pegar,guardar,texto,imágenes,notas,ocr,extraer

## App information

- **Category:** Utilities; secondary: Productivity.
- **Support URL:** https://github.com/adrhem/capere/issues
- **Privacy policy URL:** https://adrhem.github.io/capere/privacy (GitHub Pages serves `docs/` from `main`)
- **Copyright:** 2026 Adrián Hernández
- **Age rating:** every questionnaire answer is No or None.
- **Content rights:** no third-party content.
- **Price:** free, in every country or region except China mainland (it needs a security assessment and an AI content declaration). iPhone only: not on Apple silicon Macs or Apple Vision Pro, where it is untested.

## Privacy

- **Privacy label:** Data Not Collected.
- **Export compliance:** answered by `ITSAppUsesNonExemptEncryption = NO` in every target's Info.plist.

## Screenshots

iPhone with Dynamic Island, medium display (1206 × 2622), from the `iPhone 18 Pro` simulator; App Store Connect uses them for every iPhone size. Five per language, in order: the list, the share sheet with Capere, search, dark mode, Settings. Build them from a Release build (Debug adds a section to Settings). The sample items must be in the public domain: quotes from authors whose works are out of copyright (Lovecraft, Poe, Bécquer) and an old artwork (Hokusai's *The Great Wave*).

## App Review notes

Capere is a clipboard history. It adds two entries to the share sheet: the "Save to Capere" action and "Capere" in the app row.

To try it:
1. In Safari, select some text and tap Share. Choose "Capere" in the app row, or scroll down to "Save to Capere" (the first time it may be under More / Edit Actions).
2. Open Capere: the text is there. Tap the card to copy it.
3. In Photos, share a photo the same way; it appears in Capere as an image card.
4. In Capere, the Paste button (top right) adds what's on the clipboard. It's the system paste control, so there's no paste alert; the app never reads the clipboard on its own.

No account, no network access, no in-app purchases.

## Release checklist

For the maintainer; `make archive` and `make upload` sign with the Xcode account's team.

1. Bump `MARKETING_VERSION` in [Config/Shared.xcconfig](../Config/Shared.xcconfig) in a pull request. The build number needs no bump: App Store Connect raises it on every upload ([Config/ExportOptions.plist](../Config/ExportOptions.plist)).
2. `make check`, then `make device` and try every share sheet entry, Paste, copy, search, pin and delete on an iPhone.
3. First release only: in App Store Connect, *Apps > + > New App*: iOS, name "Capere", primary language English (U.S.), the app's bundle ID, SKU `capere`. Fill *App Information*, *Pricing and Availability* and *App Privacy* from this file, and add the Spanish (Mexico) localization. `make upload` fails until the app exists.
4. `make upload`, then wait for the build to finish processing (App Store Connect sends an email).
5. Optional: test the build through TestFlight. Internal testers (members of the team) get it without review.
6. On the version page: screenshots, description, keywords, support URL, copyright, *What's New* (from the second version on), the build, the App Review notes above and a contact. Choose a manual release.
7. *Add for Review*, then *Submit for Review*.
8. Once approved: release it, tag the merged commit (`git tag v1.0.0`, `git push origin v1.0.0`) and link the App Store page from the README.
