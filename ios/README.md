# Kite

An iOS launcher that runs HTML apps full screen, with no browser bars, so they feel like real apps.

## What it does

- Shows your HTML apps on a dark home-screen-style grid. Tap one to open it.
- Opens each app full screen: no status bar, no address bar, no bounce, no pinch zoom, no long-press pop-ups.
- Gives every app its own local web origin (`kiteapp://<id>/`). Saves, `fetch`, ES modules and workers behave the same way they do on a web server, and apps can't read each other's data.
- **To leave an app, hold three fingers on the screen.** A sheet opens with Close and Reload.
- PIP.EXE from this repo comes pre-installed.

## Adding apps

- **+ › Import HTML or Zip:** for a single `.html` file, or a `.zip` of a whole site. Kite unwraps a zip that holds a single folder.
- **+ › Import Folder:** for a folder from Files or iCloud Drive.
- **+ › Add Website:** for a URL. It opens full screen with no Safari bars.
- **Share sheet:** in Files, use Share › Kite on an `.html` or `.zip`.
- **Files app:** Kite's library appears at *On My iPhone › Kite*. Any folder there with an `.html` page in it becomes an app. Pull down on the grid to refresh.

Kite opens `index.html` if the app has one. Otherwise it opens the first `.html` page it finds, looking up to two folders deep.

The icon comes from the page's `apple-touch-icon` or `icon` link, or from a file such as `icon.png`. You can also pick one from Photos.

## Per-app options (long-press an icon)

| Option | What it does |
| --- | --- |
| Rename | Changes the name on the grid. |
| Choose Icon | Uses a picture from Photos as the icon. |
| Orientation | Rotate freely, or lock to portrait or landscape. |
| Keep Clear of Notch | Keeps the page out of the notch and home-indicator areas. Apps run edge to edge by default. |
| Copy Launch Link | Copies `kitelauncher://open/<id>`. In Shortcuts, an *Open URL* action with this link can be added to the Home Screen with its own icon, and it opens Kite straight into that app. |
| Delete | Removes the app's files and saved data. |

## Getting the IPA

Each push that changes `ios/`, `index.html` or `js/` runs `.github/workflows/ios.yml` on a macOS runner. The run builds an unsigned `Kite.ipa` and publishes it as the **kite-latest** release. Download it from the Releases page, then sign and install it with your usual sideloading tool. With a free Apple ID the signature expires after 7 days, and you sign it again.

## Building on a Mac

```sh
brew install xcodegen
cd ios && xcodegen generate && open Kite.xcodeproj
```

Pick your team under Signing & Capabilities, then run.

## Code

| File | What it holds |
| --- | --- |
| `Kite/App.swift` | App and scene delegates: launch links and files shared to Kite. |
| `Kite/Library.swift` | The app library: scanning folders, importing, icons, per-app settings. |
| `Kite/LauncherView.swift` | The SwiftUI grid and its menus. |
| `Kite/PlayerViewController.swift` | The full-screen web view, the three-finger exit and the native-feel tweaks. |
| `Kite/LocalSchemeHandler.swift` | Serves an app's folder over `kiteapp://`, including byte ranges for media. |
| `project.yml` | XcodeGen spec. It also copies PIP.EXE into the app bundle. |
