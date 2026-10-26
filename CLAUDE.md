# Mailbag: project instructions for Claude Code

Mailbag is an iPhone app for scanning postcards (front and back), reading the Postcrossing ID and message from the back, and keeping a collection. The owner is an experienced engineer (React/TypeScript background, has shipped Swift/SwiftUI side projects) and an active Postcrossing member, so Postcrossing terms are real requirements, not flavor.

See @README.md for architecture and the reasoning behind key decisions.

## Current state (read this first)

- The code was written in a chat session **without access to a Mac, so it has never been compiled.** Treat the first job as: generate the project, build, fix compile errors and warnings, run the tests, then run it on a simulator.
- Target: iOS 27 SDK, Xcode 27, Swift 6 language mode with complete strict concurrency. iPhone only, portrait, light mode.
- The project is defined by `project.yml` (XcodeGen). **Never hand-edit `Mailbag.xcodeproj`**; change `project.yml` and regenerate.

## Commands

```sh
xcodegen generate                                   # after adding/removing files or changing project.yml
xcrun simctl list devices available                 # pick a simulator name for the commands below
xcodebuild -project Mailbag.xcodeproj -scheme Mailbag \
  -destination 'platform=iOS Simulator,name=<SIMULATOR>' build
xcodebuild -project Mailbag.xcodeproj -scheme Mailbag \
  -destination 'platform=iOS Simulator,name=<SIMULATOR>' test
```

The Simulator has no camera; "Scan a postcard" falls back to the Photos importer there. Real scanning needs a physical device.

## Design spec (the source of truth for look and feel)

The design lives on a Claude design canvas the owner can open; you can't, so the essentials are here.

- **Type:** Fraunces for display and "handwritten" text, always with SOFT 100 and WONK 1, and opsz tracking point size. Instrument Sans for interface text. DM Mono for postal data (IDs, dates, small uppercase labels with ~1.6 tracking). Always use `.mailbagFont(_:)`; never `Font.custom` or system fonts for visible text.
- **Palette** (`Palette` in `Theme/Theme.swift`): Paper `#F6F1E7`, Card `#FFFDF7`, Ink `#1F2A44`, Ink muted `#5B6275`, Rule `#CFC6B4`, Hairline `#E2D9C6`, Airmail red `#C8453A`, Airmail blue `#2F5DA8`, Night `#141B2E`, Success `#2E7A57`.
- **Signature motif:** the airmail stripe (red/paper/blue/paper diagonal bands). Postcards sit slightly tilted like they're on a table. Primary action is an airmail-red capsule.
- **Tone:** whimsical but polished. Whimsy comes from type, tilt and postal details, never from emoji, gradients or novelty fonts.
- **Screens:** 1 Mailbag (collection, filters Received / Sent / Travelling), 2 Scan (dark viewfinder, corner guides, Front/Back toggle, postmark-style shutter), 3 Review (detected fields, "Also save to Photos" row, "Tuck it into the mailbag"), 4 Postcard (front tilted, back in an airmail frame, Flip / Save to Photos / Mark as registered).

## Conventions

- SwiftUI + SwiftData + Observation. No third-party dependencies without asking.
- Views are MainActor; services (`Services/`) are nonisolated. Vision work stays off the main actor.
- Keep parsing and other logic pure and covered by Swift Testing tests in `MailbagTests/`.
- Accessibility is required: 44pt touch targets, labels on icon-only buttons, Dynamic Type support, 4.5:1 text contrast.
- Photos: add-only access by default; request full access only for the "Mailbag album" option.
- Every SwiftData property keeps a default value so CloudKit sync can be switched on later.

## Roadmap, in order

1. Get it compiling, tests passing, running on a simulator and on the owner's iPhone.
2. ~~Replace the VisionKit document camera with a custom viewfinder~~ Done (2026-10-22): `Features/Scan/DocumentScanner.swift` + `Services/CameraSession.swift`, manual shutter only, Photo/Color picker.
3. Dark palette built from Night `#141B2E`.
4. iCloud sync via CloudKit.
5. ~~Stamp close-ups cropped from the back scan~~ Done (2026-10-26): Stamps page + `Features/Stamps/`, `Services/StampFinder.swift`.

Ask before changing the look of anything in the design spec above.
