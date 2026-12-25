# Lyrics Drive

A free personal Spotify lyrics companion for iPhone and CarPlay. Based on the MIT-licensed [lyrics-carplay](https://github.com/darsy29/lyrics-carplay) project, with a timeline widget, CarPlay Live Activity layout, startup Shortcuts, background-session opt-in, error handling and cloud build workflow added.

## What it does

Version 1.3.1 adds a read-only `/me/player` fallback when the current-track endpoint has no usable song, bypasses local HTTP response caching, distinguishes empty sessions (204), null items, non-track content and missing positions, and exposes preparation errors. Existing installations retain their existing permission until the user chooses “更新 Spotify 只读授权” in Settings and confirms Spotify authorization. Neither endpoint is guaranteed to expose a long-inactive paused song. Missing positions never become fabricated zero-second bookmarks. This revision requires physical-device retesting; it has not fixed the reported empty-result scenario until that test passes.

Version 1.3 adds automatic departure standby. With the feature enabled by default, app activation, existing active sync, and system-scheduled BGAppRefresh opportunities attempt to read Spotify's paused track and cache a paused-position bookmark with its complete lyrics. This preparation neither starts music nor starts a location session. The background request's 15-minute earliest date is not a fixed interval or delivery guarantee. Spotify may return no item for an inactive session. A confirmed playing/different track invalidates the older bookmark. The existing Start shortcut (which should run after the automation's Play action) may consume a bookmark less than 24 hours old once, anchoring estimated progress to the shortcut start time rather than elapsed time since preparation. The next valid Spotify response takes precedence. This does not verify that offline playback resumed, nor detect offline track/seek/pause changes. Background App Refresh must be allowed; forced termination and iOS scheduling can prevent preparation. Open the updated app once to register the task. A separate optional Prepare shortcut is also provided, but no departure-time tap is required for the scheduled attempts.

Version 1.2 persists complete timestamped lyrics for up to 30 songs for 30 days in device-only shared Keychain storage (512 KB total cap). Once a song has synced, a network failure keeps its original playback anchor and full pre-scheduled lyric timeline instead of clearing the song after 30 seconds. The Live Activity continues estimated line updates while the app is running; the card identifies estimated progress and stops claiming the last line is current at the predicted song end. On reconnection, a fresh Spotify response reconciles position, pause and track changes. Offline pauses, seeking or track changes cannot be detected through the cloud API, and iOS background suspension or widget scheduling can still delay presentation. The cache stores lyrics only, not audio, passwords, or extra account data.

Version 1.1 improves the real-car 1.0 experience: loading screens no longer become persisted widget timelines, delayed widget requests are rejected if newer playback or a Stop action has arrived, and successful polls keep the shared playback anchor fresh without reloading the widget every five seconds. Live Activities renew their stale deadline during long verses and pauses. Both CarPlay cards default to lyrics only, using a larger 28 pt type size and wrapped lines; Settings adds 18–40 pt size, system/rounded/serif/monospaced typefaces, title/next-line toggles and upward transitions on lyric changes. The preview reuses the extension's actual lyric view. These are per-line transitions, not a continuously running marquee; animation and update timing remain controlled by iOS/CarPlay. Very long lines or extreme font sizes can still exceed the card's physical space.

- Reads the currently playing Spotify song and position with **read-only OAuth PKCE** authorization.
- Looks up time-synced lyrics from **LRCLIB** first, then checks **KuGou** and **LiriQo** for Chinese tracks that are missing synced lyrics. These lookups require no additional account or API key.
- Displays the current and next line in a **system-small WidgetKit widget**, eligible for CarPlay's widget screen.
- Supplies a separate **Live Activity** with the small CarPlay presentation, Lock Screen and Dynamic Island layouts.
- Follows pauses, seeks and track changes while the sync engine runs. Lines advance from timestamps; no invented karaoke timing for plain lyrics.
- Provides “启动 Spotify 歌词” / “停止 Spotify 歌词” Shortcuts actions for CarPlay and Spotify-open automations.
- Supports a manual +/-5 second offset for audio-route latency.

This is a **prototype until compiled, installed and tested on a physical iPhone and CarPlay**. A successful build does not verify on-car behavior. Widgets use system-scheduled timeline entries, not a guaranteed continuously scrolling canvas. iOS can delay widget refreshes and background work. The app does not alter Spotify's own CarPlay player or pin a tile to an arbitrary position.

## Cost and accounts

No app subscription, lyrics subscription, paid API, push server or paid Apple developer membership is required by this code. A pre-existing **Spotify Premium** account is needed to own a personal Spotify Development Mode app under Spotify's current requirements. Normal network traffic applies. Free Apple signing expires after 7 days and must be renewed.

The software uses free third-party services; their availability, limits, catalog coverage and future terms are outside this project's control. Not every song has synchronized lyrics.

## Windows-only build path

You do not need to own a Mac:

1. Put this source in a new **public GitHub repository**. It contains no Apple password, Spotify password, Client Secret, login tokens or signing certificates. Standard GitHub-hosted macOS Actions runners are free for public repositories under GitHub's current policy.
2. Open **Actions → Build iPhone IPA → Run workflow**. Optionally enter the Spotify **Client ID**, a public 32-character application identifier. Do **not** enter a Client Secret. Leaving it blank lets you enter the ID in the iPhone app later.
3. The workflow selects installed Xcode 26+, runs the core synchronization tests, builds the app and widget with signing disabled, verifies the bundle structure and uploads **LyricsDrive-unsigned-IPA**.
4. Download and unzip that artifact. It contains `LyricsDrive-unsigned.ipa`, `SHA256SUMS.txt` and build provenance.
5. Sign and install the IPA locally with a compatible Windows sideloading tool, for example [Sideloadly](https://sideloadly.io). Apple sign-in stays in that local tool. **Keep the widget extension and its shared keychain access when signing.** Removing extensions removes the widget and Live Activity. This project's precise signing compatibility must be verified on the target device.

Poki Setup is not used to install this application. It is specialized for Poki, not a general Xcode compiler or arbitrary IPA installer.

## One-time Spotify setup

In your [Spotify Developer Dashboard](https://developer.spotify.com/dashboard), create or reuse your personal app, enable Web API/iOS and add this exact redirect:

```
lyricscarplay://spotify-callback
```

Keep any still-used existing valid callbacks. Add your listening account under User Management if Spotify requires it. Read-only scopes `user-read-currently-playing` and `user-read-playback-state` are requested. The latter reads playback state and Connect device information for the fallback query; old credentials remain usable for the original query until explicitly reauthorized. The app does not request playback modification, library modification, email, payments or playlist access.

The Client ID is public. The Client Secret is not used. Passwords are entered only in Spotify's authorization sheet, never in this app's text fields. OAuth checks PKCE and a random state. Tokens are stored in an after-first-unlock, device-only shared Keychain item for the app and its widget.

## iPhone / CarPlay setup

1. Open Lyrics Drive and connect Spotify. If the build has no embedded Client ID, enter it first.
2. Play a song in Spotify. Return to Lyrics Drive and tap **启动歌词**.
3. Allow Live Activities in iOS. For continuous background synchronization, opt in to the location permission described below.
4. On the iPhone: **Settings → General → CarPlay → your vehicle → Widgets**. Add **Lyrics Drive / Spotify 同步歌词**. The car and iOS decide its location and available screen layout.
5. In Shortcuts, create a personal automation: **CarPlay → Connects → Run Immediately → 启动 Spotify 歌词**. Create a second one for **Disconnects → 停止 Spotify 歌词**.
6. Optionally add **App → Spotify → Is Opened → Run Immediately → 启动 Spotify 歌词** to start when you open Spotify, including outside the car.

The app cannot create personal Shortcuts automations or grant iOS permissions for you. Configure and test these before driving. “始终允许” location authorization is recommended for a CarPlay automation starting while the phone app is in the background. Do not force-quit Lyrics Drive while it should synchronize.

## Background session and privacy

The original upstream application can be suspended shortly after moving to the background. This adaptation offers an explicit drive session using coarse Core Location updates so the sync engine can remain eligible for background execution. This is an experimental personal-use approach, **not a guarantee of continuous execution or an App Store approval claim**. There is no silent-audio playback and it does not take Spotify's audio session.

- A visible system location indicator may appear. This can consume battery.
- The location delegate discards coordinates without reading, saving or transmitting them.
- Stopping lyrics stops location updates and ends the Live Activity. Use the disconnect automation.
- If you decline location, foreground lyrics and already-scheduled widget lines remain available, but detecting background track changes is not reliable.
- Lyric lookups send song title, first artist, album and duration to LRCLIB. The Chinese catalog fallback sends title and artist to KuGou, and title, artist and duration to LiriQo. Lyric providers receive no Spotify tokens or account details.
- No analytics, ad SDKs or backend server. Full lyrics for the current song and credentials are shared only locally between the app and extension.

## Verification before calling this complete

The included Swift tests cover multi-timestamp LRC, metadata, offsets, instrumental gaps, position estimation, repeated lines, pauses, seeks and timeline endpoints. CI additionally compiles both native targets and checks the packaged extension, URL scheme and matching Keychain group.

The following require actual device confirmation, and have **not** been established by the source alone:

- OAuth callback completes; app and widget can both read the shared Keychain after re-signing.
- The widget appears in the vehicle widget gallery, and the Live Activity appears in CarPlay.
- Playback, pause, skip, seeking and audio offset remain aligned.
- Lyrics continue after locking the phone for at least 10 minutes; no location prompt blocks automation.
- CarPlay reconnect and Spotify-open automations work; disconnect stops location.
- Missing lyrics, network loss, API 429 and expired login show honest fallback states.
- Free signature renewal retains the widget and login.

## Local Mac build (optional)

```
brew install xcodegen
swift test
SPOTIFY_CLIENT_ID=<public-client-id> bash scripts/build-ipa.sh
```

For Xcode device signing, generate the project, choose your team on both targets and adjust `LYRICSDRIVE_BUNDLE_ID` if necessary. Use the same shared Keychain group on both.

## License and attribution

MIT; see [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md). Lyrics belong to their respective rights holders. This is independent of Spotify and Apple.
