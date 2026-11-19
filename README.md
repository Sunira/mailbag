# Mailbag

An iPhone app for scanning, reading and keeping postcards. Scan the front and back, let Mailbag read the Postcrossing ID and message off the back, then tuck the card into your mailbag. It knows which cards still need registering, which ones are still travelling, and which countries you've heard from.

SwiftUI + SwiftData, built for the iOS 27 SDK (Xcode 27, Swift 6 language mode). No third-party dependencies.

<p align="center">
  <img src="docs/images/collection.png" width="240" alt="The Mailbag: received postcards from Finland, Japan, Portugal and the Netherlands, with an Unregistered stamp on the Japanese card">
  <img src="docs/images/detail-front.png" width="240" alt="A postcard from Finland: the front tilted on the table, then the back in an airmail frame">
  <img src="docs/images/review.png" width="240" alt="Review screen: front and back scans, with the ID PT-873421 and the country Portugal read from the back">
</p>

> The cards in these screenshots are samples drawn for this README (`docs/images/sample-cards`), not real mail.

## What it does

### Your mailbag

The home screen is the collection, split into **Received**, **Sent** (arrived) and **Travelling** (sent, not arrived yet), plus a **Stamps** page. Swipe between the pages or tap a pill. Cards sit slightly tilted, like they're on a table, and the masthead shrinks into a slim bar as you scroll. Search matches country names and IDs, and each card's context menu has Edit, Rotate, Move to and Delete.

A received card that hasn't been registered on Postcrossing yet wears a red **Unregistered** ink stamp, so the ones that need attention stand out.

### Stamps

Every stamp on a card's back (up to four) is cut out when you save it and kept on the **Stamps** page (cards sent to you; stamps on cards you sent can be included in Settings), with a perforated edge, by date or by country. Cards saved before stamps were kept are searched the first time the app opens. Each card's page shows its stamps: tap one to adjust it, hold it to remove it, or **Add a stamp** if one was missed. The cut-out screen takes Rectangle, Triangle, Diamond and Round stamps, straightens crooked ones, and turns sideways ones upright; shaped stamps keep their outline, perforated along each edge. Tap a stamp on the Stamps page to open its card.

### Scanning

"Scan a postcard" opens a custom viewfinder: dark, with corner guides that follow the card, a Front/Back toggle, a Photo/Color choice and a postmark-style shutter. The card is outlined live, but nothing is captured until you press the shutter. The front is straightened on the spot; the back goes to Review as photographed so it can be trimmed with undo.

The Simulator has no camera, so there the button (and the Photos button beside it) imports a front and back from Photos instead.

### Review: what we found

Mailbag reads the back with Vision's on-device text recognition. It finds the Postcrossing ID (forgiving spaced hyphens, en dashes and O/0, I/1 mix-ups), names the country from the ID's prefix, and takes the left half of the card as the message. If the guess is off, **Choose area** lets you drag a box over the handwriting and re-read just that.

Every field stays editable. Both scans can be rotated, cropped by dragging the corners, or retaken. "Also save to Photos" keeps a copy in your library, optionally in a Mailbag album. **Tuck it into the mailbag** saves it, and a card from a country you didn't have yet gets a "new country" postmark moment.

Optionally, Settings can send the back to **Claude** or **OpenAI** with your own API key (kept in the Keychain) for better handwriting reading. It's off by default.

### The postcard

<p>
  <img src="docs/images/detail-unregistered.png" width="240" alt="An unregistered card from Japan with a Register on Postcrossing button">
  <img src="docs/images/detail-registered.png" width="240" alt="A registered card from Finland with a green Registered stamp">
</p>

Each card shows its front, the back in an airmail frame, the transcribed message and its ID. Tap either side to open a full-screen viewer with pinch zoom.

Registration is one tap. **Register on Postcrossing** copies the ID and opens the site's register page inside Mailbag with the ID already filled in; once you've submitted it there, **Mark registered** turns the card's red stamp into a green **Registered** postmark. Cardzilla IDs go to Cardzilla's form instead (with the front photo attached), and if you registered somewhere else, "Already registered? Mark it" does just that. Sent cards get **Mark as arrived**, which moves them from Travelling to Sent. While a sent card with a Postcrossing ID is still travelling, **Upload the front to Postcrossing** opens that card's upload page inside Mailbag with the front scan attached; you press the site's own Upload. Postcrossing only takes the sender's picture until the card is registered, and only you see it until then.

### Sharing front and back

<p>
  <img src="docs/images/share-menu.png" width="240" alt="Share menu: Front and back, one image; Front and back, two images; Front only">
  <img src="docs/images/export-front-and-back.jpg" width="240" alt="Exported image: the front above the back on paper, captioned From Finland, Oct 23, 2026, FI-4821937">
</p>

The share button exports **front and back as one image** (stacked on paper with a small caption of where it's from, the date and the ID; portrait cards sit side by side), **as two images**, or **the front only**. The share sheet also has Save Image.

### Countries map

<img src="docs/images/countries.png" width="240" align="right" alt="Countries: 4 countries so far, a world map with Finland, Japan, the Netherlands and Portugal filled in, and a list of cards per country">

The globe button opens a world map of every country your cards came from, or went to, with a count per country. It's drawn from Natural Earth outlines with a SwiftUI `Canvas`, so there's no map library.

<br clear="right">

### Year in post

<img src="docs/images/year-in-post.jpg" width="240" align="right" alt="Year in post poster: Your 2026 so far, 4 cards in, 2 out, 6 countries on a world map, the farthest card from Japan, four stamps and 6 letters with 3 pen pals">

**Your year in post** on the Countries screen turns a year into one shareable poster: cards in and out, the countries on a map (and how many are new), the farthest card, a few stamps, and letters swapped with pen pals. Pick a whole calendar year or this year so far. Pen pal cards count only under Pen pals, as they stay off the map.

The farthest card is measured from home, which is the country most of your sent cards' IDs start with (or the phone's region), using country centres read off the map (`Model/CountryCentres.swift`, made by `scripts/make-country-centres.py`). The poster is a SwiftUI view drawn with `ImageRenderer` at 1080 pixels wide, the same on screen as in the shared image.

<br clear="right">

### Settings

<img src="docs/images/settings.png" width="240" align="right" alt="Settings: scan size Small, Medium or Large, space used, and Read cards with AI: Off, Claude or OpenAI">

Choose how large scans are kept (Small, Medium or Large, from 1,280 to 3,200 pixels on the long edge), see how much space the mailbag uses, shrink cards you've already saved, and set up AI reading.

<br clear="right">

## Getting it running

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
2. In `project.yml`, set `bundleIdPrefix`, both `PRODUCT_BUNDLE_IDENTIFIER`s and `DEVELOPMENT_TEAM`.
3. `xcodegen generate && open Mailbag.xcodeproj`
4. Pick your iPhone as the run destination (Developer Mode must be on: Settings › Privacy & Security › Developer Mode) and run.

The `.xcodeproj` is generated, so keep it out of git and re-run `xcodegen` after adding files. The deployment target is iOS 27, so use an iOS 27 simulator.

From the command line:

```sh
xcodegen generate
xcodebuild -project Mailbag.xcodeproj -scheme Mailbag \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

`scripts/dev-loop.sh` builds and installs to a connected iPhone, then rebuilds whenever a `.rebuild` file appears in the project folder (write `test` into it to run the tests on a simulator instead). Output goes to `build.log`.

**Trying it in the Simulator:** drag a front and a back from `docs/images/sample-cards` into the Simulator window to add them to Photos, then tap the Photos button in Mailbag and pick the front first, then the back. `scripts/make-sample-cards.py` redraws the samples.

## How it maps to the design

| Design artboard | Code |
| --- | --- |
| 1 · Mailbag | `Features/Collection/CollectionView.swift` |
| 2 · Scan | `Features/Scan/DocumentScanner.swift` (custom viewfinder) + `Services/CameraSession.swift` |
| 3 · Review | `Features/Review/ReviewView.swift` + `ReviewDraft.swift` |
| 4 · Postcard | `Features/Detail/PostcardDetailView.swift`, `RegisterWebView.swift` |
| Countries | `Features/Countries/` |
| Year in post | `Features/YearInPost/`, `Model/YearInPost.swift` |
| Stamps | `Features/Stamps/` + `Services/StampFinder.swift` |
| Type & color | `Theme/Theme.swift`, `Theme/Components.swift` |

## Decisions worth knowing

- **Scanning uses a custom viewfinder**, not VisionKit's document camera, because VisionKit gives apps no control over auto-capture or its default filter. `CameraSession` (AVFoundation) shows the preview, outlines the card live with `CardTrimmer`'s `VNDetectRectanglesRequest` (steadied by `CardSmoother`), and only takes a picture when the shutter is pressed. The front is straightened with `CIPerspectiveCorrection` on the scan screen; the back is passed on as photographed so Review can trim it with undo. The Photo/Color choice (`ScanLook`, remembered between scans, Photo by default) is picked before each shot; Color uses Core Image's document enhancer.
- **OCR** is Vision's `VNRecognizeTextRequest` on the back. `PostcrossingParser` finds the ID, maps its prefix to a country name, and treats the left half of the card as the message. Every field stays editable, and handwriting recognition will be hit-and-miss. AI reading (`Services/AIReader.swift`) is opt-in, uses the user's own key, and runs on top of on-device OCR, which stays the fallback.
- **Registering** happens in a `WKWebView` with the persistent website data store, so signing in to Postcrossing happens once. A page script fills the ID into the register form (Postcrossing splits it into country code and number) and never touches a form with a password field. The user always presses the site's own Register button; marking the card is a separate, small action.
- **Photos saving** uses two permission levels. Add-only access is the default and the lighter prompt. Full access is requested only if the user turns on "Keep them in a Mailbag album", because add-only access can't create or fill albums. With limited access, scans still save, just without the album.
- **Fonts** (Fraunces, Instrument Sans, DM Mono, all under the OFL) are bundled and built through Core Text with explicit variation axes. Fraunces' default instance is 9pt Black, and `Font.custom` can't set its Soft/Wonk axes. Optical size tracks point size, and every style scales with Dynamic Type.
- **SwiftData model** gives every property a default, so turning on CloudKit sync later is a one-line `ModelConfiguration` change.
- **Stamps** are found by `StampFinder` in the top-right of the back: Vision's rectangle detection plus patches of colour. Beyond the largest rectangle, only colourful ones count (and tilted ones always need colour), so round postmarks aren't taken for stamps. A patch round just one band of a stamp replaces it, since cancellation lines can make Vision outline only part of one; a patch holding two rectangles is two stamps side by side. Each `Stamp` is its own SwiftData model (a card has many), saved as a small image with its handles on the back, shape and turns, so Adjust starts where it was cut. `StampCutter` straightens rectangles and cuts other shapes along their outline with transparency.
- **The countries map** draws Natural Earth's 1:110m country outlines (public domain). `Resources/WorldMap.json` holds them already projected to Equal Earth, keyed by ISO country code; countries too small for that scale are single dots. Typed country names are matched to codes in `Model/Countries.swift`.
- **Light mode only** for now (`.preferredColorScheme(.light)`); the palette is drawn on paper.
- **Deployment target is iOS 27.0.** Nothing newer than iOS 17 APIs is used, so you can lower it in `project.yml` to reach more phones.

## Good next steps

1. A dark palette (the design's Night `#141B2E` is the starting point)
2. iCloud sync via CloudKit
