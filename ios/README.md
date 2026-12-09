# NasFlix for iPhone

NasFlix for iPhone (iOS 18 and later). It's the iPhone app of the dx.bi project, renamed: it runs the same engine, with the page's own name replaced by NasFlix at build time.

- Like the Android phone app, it runs Stremio's web app (web.stremio.com) out of sight, in a `WKWebView` kept in the window, with the same scripts: `tv/app/src/main/assets/dxbi-tv.js`, `tv/app/src/mobile/assets/dxbi-engine.js` and the plugin at the repository root, bundled at build time. Its identity includes `dxbi-tv/<version> dxbi-ios`, so the plugin runs as it does in the TV and phone apps.
- `Engine/Page.swift` hosts the page. A WKWebView can only post messages, so the page gets a stand-in for Android's `DxbiTV` bridge that answers from what the app wrote into it (settings, the plugin, the player's state) and posts the rest. There's no `torrentUrl`: an iPhone can't download torrents itself, so they go to a streaming server on the network, or to Real-Debrid.
- `Engine/Stremio.swift` is Stremio as the screens see it, through `dxbi-engine.js`, as Android's `phone/Stremio.kt` is. The screens (`UI/`) are SwiftUI with Liquid Glass.
- `Player/Debrid.swift` gives an iPhone what a torrent needs: a stream that is only a release's hash goes to Real-Debrid (with the key in Settings → Playback), which fetches it and hands back an ordinary link. The player then starts from a payload built here, and the page is told what's playing so where it got to still reaches Stremio.
- Playing goes through Stremio's player route and `dxbi-tv.js`'s handoff, as on Android. The player (`Player/`) is mpv through MPVKit (Streamyfin's GPL build, whose AVFoundation video output makes picture-in-picture possible), presented in its own sideways screen (`PlayerHost`), with lock screen controls, downloads (`Downloads`, a background `URLSession`) and other players (`OtherApp`: Infuse, VLC, Outplayer, SenPlayer). Its wand button switches smoothed motion while a video plays: mpv's interpolation, which blends what it draws into the screen's refresh rate, so a 24 fps film fills a 60 Hz screen.

## Building

- `xcodegen generate` makes `NasFlix.xcodeproj` (XcodeGen reads `project.yml`; the `.xcodeproj` isn't kept in git).
- `ios/` holds everything: `xcodegen generate`, then
  ```
  xcodebuild -project NasFlix.xcodeproj -scheme NasFlix -configuration Release \
    -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
  ```
- The iPhone app needs iOS 26's SDK (Xcode 26).

GitHub Actions builds it on every push that touches the app (`.github/workflows/ios.yml`) and keeps an unsigned `nasflix.ipa` as the run's artifact; publishing a release attaches it to the release. It needs no signing key: LiveContainer, SideStore, AltStore and Sideloadly sign the IPA themselves when they install it. When GitHub's Apple-chip Macs are all busy, run the workflow by hand with `macos-15-intel`.

The app's version is the plugin's, as the Android apps' is.

## NasFlix's name

The page's scripts are shared with the desktop app and the Android apps, so they still say `dx.bi` in the repository. The build replaces the name in the copies it bundles (`sed` on `dx.bi`/`DX.BI` only, in `.github/workflows/ios.yml`): every identifier the app passes in and out (`__dxbiTv`, `__dxbiEngine`, `dxbi-tv.js`, `dxbi.mpv`…) keeps its name.
