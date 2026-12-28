# MyCrew: an iPhone and iPad app for Kiro Crew

MyCrew is an open source iOS app for [Kiro Crew](https://github.com/kirodotdev/KiroCrew). Your agents work on your Mac, and you stay with them from your phone or tablet: read and write in your sessions, talk to your bots, and allow or reject what they want to do.

Kiro Crew has no iPhone or iPad app of its own yet ([people ask for one](https://github.com/kirodotdev/KiroCrew/issues/2779)). This one is native, written in SwiftUI, and connects with a QR code.

**Unofficial. Not made or supported by Amazon or Kiro.**

[![Checks](https://github.com/clovercoderr/mycrew-ios/actions/workflows/checks.yml/badge.svg)](https://github.com/clovercoderr/mycrew-ios/actions/workflows/checks.yml)
[![Security](https://github.com/clovercoderr/mycrew-ios/actions/workflows/security.yml/badge.svg)](https://github.com/clovercoderr/mycrew-ios/actions/workflows/security.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/clovercoderr/mycrew-ios/badge)](https://scorecard.dev/viewer/?uri=github.com/clovercoderr/mycrew-ios)

![MyCrew on iPad: the sessions, a chat that waits for approval, and the crew that works for it](docs/pictures/ipad-dark.png)

| Sessions | A reply | Your approval | Themes |
|---|---|---|---|
| ![Kiro Crew sessions on iPhone](docs/pictures/sessions-dark.png) | ![A reply with steps, code and a changed file](docs/pictures/reply-dark.png) | ![A card that asks before a command runs](docs/pictures/approval-dark.png) | ![The page with all themes](docs/pictures/themes.png) |

## What it can do

- **Sessions:** read, write, start new ones, stop a reply, quote a part of it.
- **Approvals:** see the command an agent wants to run, then allow or reject it.
- **Crew:** see who works for a chat, who is done and who needs you.
- **Files:** open the files your agents edited, and see the lines that changed.
- **Bots:** talk to each of them, with photos, files or your voice.
- **Looks:** all 21 themes of Kiro Crew, your own colours, and any text size.
- **Several devices:** each iPhone or iPad scans its own code.

## What you need

- A Mac with Kiro Crew. MyCrew was tested with version 0.17.0.
- An iPhone or iPad with iOS 26 or newer.
- An `https` address for your Mac: [Tailscale](https://tailscale.com), or your own domain, also behind Cloudflare Access.
- To build it: Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and an Apple developer team. There is no finished app to download.

## Build it

```
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

Write your own bundle id and team id into `Config/Local.xcconfig`. Git ignores that file. Then:

```
xcodegen generate
open MyCrew.xcodeproj
```

Choose your device and press Run. `tools/install.sh` does the same without opening Xcode.

## Connect

1. In Kiro Crew on your Mac, set the public address and show the QR code for your phone.
2. In MyCrew, tap "Scan QR code". You can also paste the link.
3. If your address has its own sign-in, such as Cloudflare Access, MyCrew shows that page first.

A code works for about 5 minutes. Treat it like a password. Each device scans its own code.

Your sign-in is stored in the Keychain of that one device. It is not in backups, and MyCrew sends it only to the address you connected to. MyCrew has no server of its own and collects nothing.

## What is missing

- Notifications: Kiro Crew has none for native apps.
- The browser view of Kiro Crew.
- A setting made in MyCrew never changes the settings on your Mac. This is on purpose.

**A Kiro Crew update can break MyCrew.** It uses the same private routes as Kiro Crew's own page, and they may change at any time. A check looks at every new release and opens an issue when something is gone. [PROTOCOL.md](PROTOCOL.md) says how the two talk and what to do after an update.

## The parts

- `CrewKit/`: everything that knows how the server talks. After a Kiro Crew update, only this should need a change.
- `MyCrew/`: the app. Fonts, sizes and corners are in `MyCrew/Theme.swift`, the colours of all themes in `MyCrew/Resources/themes.json`.
- `CrewKitTests/`, `MyCrewUITests/`: the tests.
- `tools/`: a pretend server for the tests, the check against Kiro Crew, and a script for new features.

## Sizes

There are two, both kept on each device. **App zoom** makes everything larger, like the zoom of a web page. **Chat text size** is for the conversation only and multiplies with it. Both are one factor in the environment, see `MyCrew/Zoom.swift`. So views use `zoomPadding`, `zoomFrame` and `zoomOffset`; SwiftUI's own `padding` and `frame` are only for lengths that were measured on screen. Alerts, menus, the camera and web pages keep the size iOS gives them.

`TEST_RUNNER_ZOOM=150 xcodebuild test ...` runs the screen tests at another zoom.

## Test it

You need no Kiro Crew for this. In one window:

```
tools/run.sh fake
```

In another:

```
xcodebuild test -project MyCrew.xcodeproj -scheme MyCrew -destination 'platform=iOS Simulator,name=<your simulator>'
```

To try the app by hand, paste `http://127.0.0.1:5610/?token=demo` in the simulator. `http://localhost:5610/?token=demo` is the same behind a pretend domain sign-in. Plain `http` works for this Mac only.

## Help

[CONTRIBUTING.md](CONTRIBUTING.md) says how to add something, [SECURITY.md](SECURITY.md) how to report a hole, [CHANGELOG.md](CHANGELOG.md) what is new.

If MyCrew helps you, a star helps others find it.

## Licence

[Apache 2.0](LICENSE). The ghosts and theme colours come from Kiro Crew; see [NOTICE](NOTICE) and [THIRD-PARTY.md](THIRD-PARTY.md).
