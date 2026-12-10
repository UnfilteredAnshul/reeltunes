# Project: ReelTunes

## Project Identity
- **Name:** ReelTunes · `applicationId com.buildwithanshul.reeltunes` (permanent — cannot change after the first Play upload) · Dart package `reel_tune` · project folder `E:\Projects\ReelTune`.
- **What it is:** Android Flutter music player for short-form video audio. Paste a TikTok / Instagram Reel / YouTube Shorts link → audio is extracted **on-device** by a bundled CPython + yt-dlp engine → the file is written into the user's own audios folder and played offline with loop/shuffle controls. Also imports existing phone media through SAF (videos play their own audio, nothing copied).
- **Pitch:** 100% on-device library. No cloud, no login, no user database. The audios folder is the source of truth: drop a song in with a file manager and it appears; uninstall the app and the files plus a portable copy of the playlists stay behind.
- **Production status (2026-12-10):** live on Google Play. `1.0.1+18` is uploaded to the Play Console. **1.0.2+19** is built and ready to upload, bundling the back-press fix, instant import playback (including dead queue rows), folder reconnect with real folder names plus separate Skip/Continue, once-per-install reconnect prompt, removed-track memory and reinstall restore (playlists, membership and Free-cap order), pause-on-other-media setting, vinyl disc artwork with an unclipped Home glow, native notification/Motorola display icon, strict safe-area pass, ad error handling, duplicate-link rules, search-source playback (next/back leave the search slice), loop/shuffle persistence across launches, and spelling-tolerant search. Privacy policy, terms, Data safety, content rating and ads declarations are done. Open console work: AdMob "limited ad serving", app-ads.txt, UMP consent form.
- **Owner's standing rules:** short answers, no emoji; sizes in % / rem / em, px only for borders and shadows; accent `kNeonBlue` `#2C8BFF` on an "Acoustic Blue" dark background; never build or push without being asked; the agent never runs UI tests (no screenshots); never build release with the RevenueCat test key — always `goog_cGOTfYvUekciFKVVNAqpWNosUKV`; bump versionCode **and** versionName on every Play upload.

## Tech Stack
- **Flutter** 3.47.8 (`C:\src\flutter\bin`), Material 3, Dart `^3.9.0`.
- **Android:** `minSdk 24`, `targetSdk 36`, SDK 36 at `E:\Android\Sdk`, NDK 28.2.13676358, JDK from Android Studio.
- **Deps (pubspec.yaml):** `just_audio` ^0.10, `audio_session` ^0.2.4, `receive_intent`, `reorderable_grid_view` 2.2.8, `path_provider`, `shared_preferences`, `url_launcher` ^6.2, `file_picker` ^13 (fork: `pickFiles` returns `List<PlatformFile>`, `getDirectoryPath()`), `purchases_flutter` 11.0.0 (RevenueCat → Play Billing), `purchases_admob_flutter` 11.0.0 (impression/click reporting), **`google_mobile_ads` ^8.0.0** (AdMob + UMP), `pdf` ^3.11.3 (local purchase summary), `http` ^1.2.0 (promo codes), `in_app_update` ^5.0.0 (Play update prompt), `cupertino_icons`.
  - **No `just_audio_background` / `audio_service`.** Both were removed; on ColorOS their service sometimes never reached `startForeground`, so the notification never appeared. The media session is Kotlin (`PlaybackService.kt`). `packages/` is empty, no `dependency_overrides`.
  - `flutter_local_notifications` was removed (13-19 fail to compile with AGP 9). Reminders use the native `ReminderScheduler` bridge.
- **Removed:** `ytdlp_flutter` / `youtubedl-android` (GPL-3.0, ffmpeg payload). Nothing GPL ships except `libcrypt` (LGPL-2.1, unmodified, separate `.so`).
- **Device:** adb `E:\Android\Sdk\platform-tools\adb.exe`, serial `PBFIINYP7LGE4PPV` (Realme RMX3381, Android 13). User unlocks and tests manually.
- **No storage permissions for the audios folder.** All media access goes through SAF (`content://` URIs). `WRITE_EXTERNAL_STORAGE` exists only with `maxSdkVersion="28"` for the legacy mkdir path.

## Design System
- Accent `kNeonBlue` `#2C8BFF` (glow, never purple) via `ColorScheme.fromSeed`, light/dark/system; dark surface `#070A12` ("Acoustic Blue"), light surface `#F7FAFF`.
- **Sizing contract — `lib/ui.dart` (`UiMetrics` on `BuildContext`):** `pw(%)` / `ph(%)` percentage of the screen, `rem(n)` type size (1 rem = 16 logical px, scaled by the OS font setting), `em(n, fontSize:)` padding relative to a font size, `u` = 1% of the shortest side for nested spacing, `compact` when width < 370. Borders, radii and shadow blur stay in raw logical pixels.
- **Bottom sheets only** (ColorOS renders dialog scrims invisible). Only exception: the destructive confirmations that Android itself raises.
- Splash = coin loader + "warming up your library…" only, minimum 1.4 s.
- Display name **ReelTunes**; physical folder `ReelTune Audios` (deliberately different spelling, existing data).
- **One sort sheet:** SORT (Manual / Name / Date added + ascending); applies live, `Icons.tune` turns primary when active. Default sort = date added newest first. **Manual sort only inside playlists.** Reset button restores defaults. (The old date-added filter half was removed as dead code — sorting covers it.)
- **Playlists wording everywhere** (model is still `Folder`): chip strip, `Playlists (N)` header with `AnimatedRotation` chevron. List/grid toggle only while expanded.
- **Guide:** dismissible banner → 7-step bottom sheet (also at the top of Settings).
- **Idle nudge:** after 7 s of stillness the import FAB expands into the "Import audio" pill for ~1.8 s and repeats while idle; resets on any touch/scroll/search; paused while audio plays or the page isn't current. On Free the gold "Watch ad · +5" FAB does the same. Both pills are intrinsic-width inside a fixed-width right-aligned slot so **"Add reel" never moves**.
- **Top toast** (`lib/top_toast.dart`): slides in under the status bar, 2.6 s, tap to dismiss, never blocks input. The undo toast is one line, trims long names, and swipes away left or right. Replaces bottom snackbars for failures.
- **Safe area contract:** every screen, page, mini bar, sheet and dialog must clear the system navigation bar. `showModalBottomSheet(useSafeArea: true)` only protects the top, so every sheet wraps its content in `SafeArea(top: false)` (bottom inset). The root `MediaQuery` builder pins `padding.bottom` to `viewPadding.bottom` for auto-hiding nav bars, but only while the keyboard is closed. Dialogs use Material's default `useSafeArea: true`.
- Cover art: a standalone Instagram-style vinyl disc (`lib/cover_art.dart`, `lib/now_playing_disc.dart`) with a blue centre label, concentric grooves and a rotating sheen. No album image on the disc. It spins only for the track that is actually playing (~8 s per rotation) and is drawn natively in the notification too (`PlaybackService.artwork`). `PlaylistArt` remains the deterministic gradient tile. `assets/covers/` is no longer bundled (files still on disk).
- Launcher icon: adaptive (`mipmap-anydpi-v26`), mark at 60% inside the 72 dp safe zone. Store icon `assets/play-store-icon-512.png`, feature graphic `assets/feature-graphic-1024x500.png`.

## Database Schema
No SQL. Two local stores + one mirrored file:
1. **`library.json`** (app documents dir, `app_flutter/library.json`) — fast local source of truth:
   ```json
   { "tracks": [ { "id","title","source","path","fileName","sourceUrl","durationMs","addedAtMs","folderIds": ["f…"] } ],
     "folders": [ { "id","name","emoji" } ] }
   ```
   - `path` is a **`content://` URI** (audios folder or SAF import) — no raw paths since the SAF change.
   - `fileName` is the bridge between the folder and the library, and the key used by the mirror/restore.
   - `sourceUrl` is the original link (empty for imports); duplicate-link detection compares `canonicalLink(sourceUrl)` (host+path, no scheme/query).
   - `source`: `'TikTok' | 'YouTube' | 'Instagram' | 'web'` (extracted) · `'file' | 'video'` (imported).
2. **`.reeltunes-library.json`** inside the audios folder — portable mirror (folders + `{name,title,source,sourceUrl,durationMs,addedAtMs,folderIds}` + `trialStartMs` + `grant {untilMs,lifetime,code}`). Written ~700 ms after every library change and after a code redeem; read back on the first launch after a reinstall, matched by file name.
3. **`Download/ReelTunes/consent.json`** — durable legal-acceptance copy written through the native `ConsentBridge` (survives reinstall). `SharedPreferences` keeps the fast copy.
4. **SharedPreferences:** `themeMode`, `folderView`, `trackView`, `firstRunDone`, `rangeMin/rangeMax`, `confirmDelete`, `confirmRemove`, `confirmPlaylistDelete`, `playDuringCalls`, `lowerVolumeForOtherAudio`, `surviveRecentsSwipe`, `sortBy`, `sortAsc`, `guideBannerDismissed`, `playlistsExpanded`, `loopHistory` (last 12 custom counts), `hiddenFileNames`, `trialStartMs`, `trialDeclined`, `proPurchased/proTrial/proWillRenew/proEndsMs/proProductId`, purchase history JSON, `grantUntilMs/grantLifetime/grantCode/grantEffectsRemoved`, `promoCodes`, `promoLog`, `promoDeviceId`, `promoInstallId`, `lastTrackId`, `recentTrackIds`, `debugPro` / `debugFree`, consent keys, coin wallet keys. The old admin-token keys (`promoCodesToken`, `adminUnlocked`) are no longer read or written.
   - Android-side prefs (`reeltunes_folder`): SAF tree URI + resolved root document id.
   - Not persisted on purpose: search text.

## Storage model (SAF audios folder)
- The user links a folder once (`FolderBridge.link`, `ACTION_OPEN_DOCUMENT_TREE`, read+write persistable grant). If they pick `Download`, the app steps into / creates `ReelTune Audios`.
- **Why:** Android 13+ denies raw paths in Download/DCIM/Movies even with `READ_MEDIA_*` (verified: `touch /sdcard/Download/...` → permission denied as the app UID). SAF is the only Play-safe route.
- **Save path:** yt-dlp writes into the app cache → `FolderBridge.save` copies bytes into the folder (optionally a playlist sub-folder). The cache copy is deleted.
- **Discovery:** `LibrarySync.sync()` runs on launch and on `AppLifecycleState.resumed`.
- **Remove vs delete:** "Remove from ReelTunes" unlists and remembers `fileName`; "Delete audio and file" is confirmed and deletes the document. Removing/deleting the playing track advances to the next audio.
- **Duplicate protection:** re-import opens a Skip / Add anyway sheet; re-pasting the *same* saved link (after `canonicalLink` strips scheme, `www.`, query and trailing slash) asks the same question. Different reels from the same account are never treated as duplicates.
- **Reinstall:** the SAF grant is revoked, the user links the same folder once → mirror restores playlists/titles/order, scan restores files.

## Engine (extraction)
- **Payload (all in the APK, no runtime downloads):** CPython 3.12 (PSF-2.0), QuickJS (MIT, via yt-dlp `--js-runtimes quickjs`), yt-dlp **2026.10.26** zipapp (Unlicense), zlib/OpenSSL from the CPython distribution. No ffmpeg.
- **GPL strip:** `tools/repack_engine.py` rebuilds `libpython.zip.so` without readline/history/gdbm and the GPL-linked modules; verified 0 GPL strings.
- **Packaging:** `android/app/src/main/jniLibs/<abi>/` holds `libpython.so`, `libpython.zip.so`, `libqjs.so`, `libytdlp.so` for arm64-v8a / armeabi-v7a / x86_64. Requires `extractNativeLibs="true"` + `useLegacyPackaging=true`.
- **`EngineBridge.kt`:** unpacks the stdlib zip to `files/python-3.12/usr`, materialises the zip's symlink stubs (`libz.so.1` ships as 13 bytes of text) via `Os.symlink`, then runs `libpython.so` with `PYTHONHOME=<usr>`, `LD_LIBRARY_PATH=<usr>/lib`, `SSL_CERT_FILE=<usr>/etc/tls/cert.pem`, `TMPDIR=cache`. Streams stdout/stderr, reports progress, supports cancel.
- **Dart side:** `lib/engine.dart` (channel wrapper), `lib/extractor.dart` (naming, cache→folder save, Track creation). **yt-dlp updates only ship through Play releases.**

## Auth Flow
None — no account, no login. Playback/library access is anonymous. The plan (Free / trial / Pro) comes from `lib/entitlements.dart` (trial clock + store state + code grants); purchases go through RevenueCat → Play Billing (`lib/billing.dart`). Code grants are server-validated by the Cloudflare Worker; the app only ever holds `grantUntilMs / grantLifetime / grantCode / grantEffectsRemoved`.

## Routing (screens)
Bottom navigation: **Home / Library / Search / More**.

- **RootScreen (main.dart)** — instant `runApp`; store init + ≥1.4 s splash; `LibrarySync.init()`; legal consent gate (`ConsentService.load()` → `showConsentDialog` when `needsAgreement`); first-run `FirstRunSheet` when nothing is linked; share-intent listener; lifecycle observer re-scans and calls `PromoEngine.syncGrantEffects()`; one Play in-app update check per process after launch (`lib/update_check.dart`, silently skipped on sideloaded builds). `IndexedStack` of the 4 nav screens with `BottomNavigationBar` (accent `#2C8BFF`).
- **HomeScreen** — featured banner, recently played, playlists, import FAB column, "Add reel" FAB. AppBar: Settings + coin shop (Free only). Recently played cards use Hero tag `home-` and open the player with `heroPrefix: 'home-'`. Bottom padding tightened so there is no empty scrollable space below "Everything stays on this phone."
- **LibraryScreen** — always-visible search bar, filter chips, playlist chip strip, tracks list/grid.
- **SearchScreen** — same library content with search pre-focused.
- **SettingsScreen** — Appearance, storage, playback (confirmations, keep playing during calls, lower volume for other audio, survive-recents-swipe), privacy (Ad privacy choices), legal, Pro card, redeem code, restore purchases, reminders, debug tiers. **No code dashboard row — admin is web only.**
- **PlayerSheet** — caption, title, source, seek slider, **volume slider + speaker mute**, loop chips (Smart / Custom range; tapping the active chip = no loop), animated transport, queue. Free tier gets the banner in the strip below the controls (inside `SafeArea`, above the nav bar). Listens to `AppStore` too, so a rename updates instantly. Opening the page never starts playback; the play button starts the remembered track when nothing is loaded.
- **AddReelSheet** — URL (+`initialUrl` from share), optional name, playlist multi-select, "Extract & save audio", "Or import an audio file instead". Rejects unsupported links (`linkProblem`) and asks Skip / Add anyway on duplicates.
- Menus: track long-press (rearrange / rename / playlists / remove / delete), playlist long-press (rearrange / shuffle / rename / emoji / delete), sort & filter, guide, folder create, delete/remove confirmations, duplicate import/link sheets.

## Components / Lib (per file)
### lib/entitlements.dart
- `Entitlements.I` (`ChangeNotifier`) — single source of truth for the plan. Trial clock (`trialStartMs`, 7 days, starts at first folder link, adopted from the mirror), `purchased` (+ expiry, 3-day offline grace), `billingTrial`, `willRenew`, `subscriptionEndsAt`, `debugPro`, `debugFree`, `isPro = !debugFree && (purchased || debugPro || codeGrantActive || trialActive)`, `capped`, `showAds` (`capped && !CoinWallet.adFree`), `maxTracks` (25 + coin bonus, up to 50), `maxPlaylists` (2), `canUseCustomRange`, Smart `smartMin/Max`, `importBlockReason`, `dueTrialReminder`, `setStoreEntitlement`, `statusLabel`, debug tier controls. Code grants: `codeGrantActive`, `grantCodeRaw` (survives a switch-off), `codeGrantEffectsRemoved` / `setCodeGrantEffectsRemoved` (dashboard claw-back), `setCodeGrant` / `clearCodeGrant`, `codeGrantMirror` / `adoptCodeGrant`.
### lib/billing.dart
- RevenueCat wrapper. `init()` (no-op without `RC_ANDROID_KEY`), `refresh()`, `loadOfferings()`, `planView`, `annualSaving`, `packageFor`, `purchase`, `purchasePlan`, `restore`, `_mapError`, `_apply(CustomerInfo)` → `Entitlements.setStoreEntitlement`. `PurchaseReport{success,cancelled,pending,unavailable,failed}`.
### lib/models.dart
- `Track`, `Folder` + JSON; enums `AppThemeMode`, `ViewMode`, `RtLoop`, `SortBy`; `AppStore.I` with tracks/folders, prefs, filters, Free cap (`_freeCapIds`), `hiddenByFreeCap`, `reorderVisibleTracks`, `trackById/BySourceUrl/ByFileName`, `addTrack`, `removeTrackKeepFile`, `removeTrack`, `recentTrackIds` (newest first, dedup, cap 20; seeded from `lastTrackId`), `save()` (local JSON + mirror).
- `addedAtMs` is the **add moment** (not file mtime); batch imports get `base + added` so the newest import is on top. Removing then re-adding puts the item at the top of "Recently added".
- `lastPositionMs` + `lastTrackId` persisted in SharedPreferences; written by `RtPlayer.savePosition()` on `paused`/`inactive`/`detached` lifecycle states. `removeTrack` clears both when the removed track was the last-played one.
- `pauseForOtherMedia` (default on), `sleepTimerOn`, `sleepTimerMinutes` (default 30) — persisted toggles. `pauseForOtherMedia` pauses ReelTunes when another app starts audio; `lowerVolumeForOtherAudio` only applies when it is off. The waveform feature was removed in 1.0.1 and will return later.
- `insertTrack` dedups by `fileName` (a folder scan may have re-added the same file while the undo bar was up). `removeTrackKeepFile` records full metadata (`toMap()`) into `removedTracks` so a reinstall can offer "Add all" or "Keep them out". `restoreAllRemoved` brings them back at `base + i` (newest first).
### lib/folder_access.dart
- Dart wrapper for `com.buildwithanshul.reeltunes/folder`: `state`, `link`, `unlink`, `scan`, `save`, `readText`, `writeText`, `delete`; models `LinkedFolder`, `FolderFile`.
### lib/library_sync.dart
- `init`, `link`, `unlink`, `sync`, `mirror`, `restoreIfEmpty`, `ensureFolderAccess()`, `reLinkFolder()`.
### lib/player.dart — `RtPlayer.I`
- One process-wide `just_audio` player. `_boot()` creates the `AudioPlayer(handleInterruptions: false)` after the session is configured; every op goes through `_whenReady()`. Looping: with a loop mode active every track is armed `LoopMode.one`; a position-wrap counter counts passes and the **final pass flips to `LoopMode.off` at its start**; `_targetLoops` random in `rangeMin..rangeMax` (Smart samples `loopHistory`, +1 under 30 s); queue end → seek(0) + play. `RtLoop.off` arms `LoopMode.off` immediately. `unawaited(_ap.play())` everywhere. `removeIfCurrent(id)` is index-surgical (queue fixed first, `_queueSurgery` guards platform events, then `removeAudioSourceAt`). The playlist is always **flat** (`setAudioSources([...], initialIndex:)`), never nested.
- Shuffle: one cycle = a permutation of the context (`_shuffled`), dealt by Fisher–Yates with `Random.secure()`; `_nextCycle` re-deals until the order differs from the cycle that just finished **and** does not open on the same audio. CSPRNG instead of a time seed is what killed "the second shuffle looked identical".
- Audio focus: `_onInterruption` asks Android via `PlatformUi.inCall()` to tell a real call from another media app. A call follows "Keep playing during calls" (hold the pass with a 700 ms `play()` re-assert when allowed). Other media follows "Pause when other media plays" (default on) and pauses; when that is off, a duck is either allowed through or focus is reclaimed per "Lower volume for other audio". **Nothing ever resumes on its own** when an interruption ends — that was the `_reclaimFocus` auto-play bug.
- `volume` 0..1 (`setVolume`, `toggleMute` with `_volumeBeforeMute`), session-only by design.
- Pushes title/artist/art/position/playing state into `PlaybackNotification` (Kotlin `PlaybackService`); button callbacks come back through `handleCommand`.
- `play(t, resumeAtMs:)` — on a fresh launch where nothing is loaded, the remembered track (`lastTrackId`) resumes from `lastPositionMs` instead of 0:00. Tapping any row while a track is loaded restarts from the head.
- `pause()` / `stopFromSystem()` call `savePosition()` so `lastPositionMs` is bookmarked to prefs when the app goes to the background; a system kill (memory pressure on a call / another app) does not lose the listening spot.
### lib/media_notification.dart
- `PlaybackNotification` — `MethodChannel('com.buildwithanshul.reeltunes/playback')`. `available` flag for Settings diagnostics, `onPlay/onPause/onToggle/onNext/onPrev/onSeek/onStop` callbacks, `show/update/hide`, and `handleCommand`. Dart owns playback; Kotlin owns only the session UI.
### lib/ads.dart
- AdMob entry point. `Ads extends ChangeNotifier`; `init()` (idempotent) loads the unit preference, initializes `MobileAds`, runs the **UMP** flow, preloads rewarded + app-open. `privacyOptionsRequired()` / `showPrivacyOptions()` power Settings → Ad privacy choices (falls back to Google ad settings when AdMob has no form).
- `AdBanner` — anchored **adaptive** banner (`getLargeAnchoredAdaptiveBannerAdSizeWithOrientation`); used above the mini bar **and** in the bottom strip of the player page (Free only — `AdBanner` renders zero height for Pro). The platform view is only made visible after `onAdLoaded`, with a `surface`-coloured `ColoredBox` behind it so no black bar shows while loading. 12 px gap from the mini bar (placement-policy safe). Load failures **and setup throws** retry with backoff 30 s → 60 s → 2 min; a successful load cancels the pending retry; resets on `AppLifecycleState.resumed` and on unit change.
- Full-screen formats: `showRewarded` returns `unavailable` / `dismissedEarly` / `earned`; `showDownloadAd` returns `false` only when nothing could run, and callers still proceed (the import/download is never blocked). Both return immediately when the SDK never initialised instead of waiting 6–8 s, and both drop preloaded ads when `showAds` turns off.
- `PlaylistAdCard` — inline `AdSize.banner` in the lists.
- `showRewarded()` / `showDownloadAd()` / `maybeShowAppOpen()` **wait for the ad to close** (`Completer` closed from `onAdDismissedFullScreenContent` / `onAdFailedToShowFullScreenContent`) before resolving, so the reward/coin path is never disposed early. `RewardedOutcome{earned, dismissed, failed}`.
- Every step logs `RTADS: …` (request, loaded, impression, failed(code,msg), retry, rewarded earned/dismissed, app-open, init failure) — grep `RTADS` in logcat.
### lib/ad_config.dart
- The only place ad ids live. Live app id `ca-app-pub-5837741403938321~1070877733`; units banner `…/1283639888`, rewarded `…/4971428445`, app-open `…/1962121722`, playlist `…/2022006489`; also `…/1020962184`. Google sample units are the fallback. `useTestAds` = `ADMOB_TEST_ADS=true` or the debug Settings switch (persisted).
### lib/coins.dart
- `CoinWallet.I` — local ledger: `balance`, `adFree`/`adFreeUntil`, `bonusTracks`, `coinsPerAd` (5), `adFreeCost` (20) / 24 h, `extraTracksCost` (25) / +25 slots for 30 days, `addFromAd`, `add`, `spend`, `buyAdFree`, `buyExtraTracks`, `debugGrant`/`debugReset`, expiry `Timer`. Local until an AdMob SSV worker exists.
### lib/shop_sheet.dart
- `showShopSheet()`: balance header, gold **Watch ad · +5 coins**, the two perks with live expiry, note that Pro removes the limits. `CoinBalanceChip` is the gold app-bar pill.
### lib/extractor.dart
- `extractAndAdd(store,url,{title,folderIds,onStatus})`: `Engine.getVideoInfo` → sanitised name → yt-dlp into the cache → `LibrarySync.ensureFolderAccess()` → `FolderAccess.save` → Track with `fileName`, `sourceUrl`, URI, duration.
### lib/link_rules.dart
- `linkProblem(raw)` → null or one actionable sentence: `https` only, ≤2048 chars, YouTube Shorts / Instagram Reels / Facebook / TikTok allowlist. Also `linkRejectedMessage` and `canonicalLink`.
### lib/engine.dart · lib/extraction_errors.dart
- Method-channel wrapper (`getVideoInfo`, `downloadAudio` with progress + cancel, `cancel`). `extraction_errors.dart` maps yt-dlp text to one plain sentence and holds the in-app error guide.
### lib/consent.dart
- `ConsentService.I` + `showConsentDialog` — legal gate before any import/playback. Fast copy in prefs, durable copy in `Download/ReelTunes/consent.json` via the native `ConsentBridge` channel (`com.buildwithanshul.reeltunes/consent`). Accept = explicit button; no dismissal by tapping outside.
### lib/cover_art.dart · lib/ui.dart · lib/first_time_card.dart
- `kNeonBlue`, 68 cover indices, glow helpers. `UiMetrics` sizing extension (see Design System). First-run card shown on Home.
### lib/top_toast.dart · lib/error_report.dart
- Overlay top toast, single instance, slide+fade, tap to dismiss. `rootMessengerKey`, `reportError` (debugPrint + microtask-deferred single toast), `installErrorReporting`.
### lib/library.dart · lib/home_screen.dart · lib/sheets.dart · lib/main.dart · lib/settings_screen.dart
- Library: chip strip, playlist header/collapse, sort+filter sheet, guide bar, idle FAB, rearrange, track/playlist menus, always-mounted MiniBar, SAF import (`_pickMedia`, `importMediaFiles`, `importMediaFolder`, `importAudioFile`, `_askDuplicateImport`).
  - **TrackTile / _TrackCard**: artwork takes ~70% of the grid cell (`flex: 7`), name + small play row below. The small play button starts the audio **without** opening the player page; tapping the name/artwork opens it. List rows get the same right-side play button.
  - **Hero morph**: source-prefixed tags (`lib-`, `home-`, `mini-`, `search-`) so the cover morphs out of the tapped card/mini bar into the player page without duplicate-tag crashes across the always-mounted IndexedStack tabs.
  - **Delete undo**: the entry is removed immediately, the file delete is delayed 3.8 s, and a 3.5 s Undo toast is shown (even with confirmations off). Undo re-inserts at the old index and restores `lastTrackId`/`lastPositionMs`.
  - **Grid duration**: `mmss` shows under the source name when known; imported files show `-` until played once (file metadata is not read at import time).
- Sheets: `AddReelSheet`, `PlayerSheet`, playlist sheets, guide sheet, emoji picker, `showInputSheet`, `showPaywallSheet` (live Play prices, plans, purchase/restore/manage), `showTrialReminderSheet`, `showConsentDialog`.
  - **PlayerSheet**: `heroPrefix` param; Hero cover follows the track actually on screen (`widget.track.id` when loaded, `t.id` when resuming). Title is a `_AudioMarquee` (continuous right-to-left roll for long names, one row). The vinyl disc spins only for the loaded track. Sleep timer (`_SleepTimerButton`) beside the volume control: free users get fixed 30 minutes + an ad; Pro users pick 30/60/90 min / 2 h / 3 h / custom. Volume icon + slider recolored to `kNeonBlue`. The whole page clears the system nav bar (`bottomNavigationBar: SafeArea` for the ad strip).
  - **Playlist delete**: both the confirmed and silent ("don't ask") paths go through `_deleteFolderWithUndo` — every deletion has a 3.5 s Undo; audios stay in the library, only the playlist goes away. Playlist membership removal also shows an undo toast.
  - **Guide**: opening paragraph describes what the app is; entries for Shuffle & Loops, Volume & Ads, Staying where you are, After a reinstall, Undo a removal, Calls and background, Sleep timer. (Waveform entry removed with the feature.)
- settings: guide card, appearance, storage, playback switches (confirmations, keep playing during calls, pause when other media plays, lower volume for other audio, survive-recents-swipe, sleep timer), feedback mailto, privacy + terms rows, Pro card, redeem code, restore purchases, reminders, debug tiers (force Pro/Free, trial jump/end/reset, coin balance, "Use test ad units", ads readout). Sleep timer: free users locked to 30 minutes + ad on start; Pro toggles on/off and picks presets/custom from the player page.
### lib/promo.dart
- `PromoEngine` (ChangeNotifier): normalise (uppercase, strip `space - _`), local code registry (`promoCodes`), redemption log (`promoLog`, 500 rows), per-device once check (`promoDeviceId`), grant application through `Entitlements.setCodeGrant`. Built-ins `ANSHUL2012` (lifetime Pro, debug only) and `FREEVERSION` (clears store/debug/grant and ends the trial, debug only) live in `kDebugMode` branches and are compiled out of release.
- `redeem()` posts to the Worker first; the local registry is the offline fallback for codes created on this phone. `syncGrantEffects()` runs on launch/resume: asks `GET /api/grant?code=` and, when the owner pressed **Remove effects**, clears that code grant (`Entitlements.clearCodeGrant` + mirror). A Play purchase and a live trial are never touched. **No admin methods, no admin token, no server cache — all admin work lives in the web dashboard.**
### lib/promo_api.dart
- HTTP transport only: `POST /api/redeem`, `GET /api/grant?code=`. Base URL `https://reeltunes-codes.buildwise.workers.dev`, overridable with `--dart-define=PROMO_API=…`. Throws `PromoApiException` on network/5xx so the engine can fall back; 4xx answers are authoritative.
### lib/redeem_sheet.dart
- `showRedeemSheet` — code field (uppercase, 24 chars), busy state, inline error, success pops with a `PromoResult` the caller toasts. States the "codes add time, Play owns price" rule.
### Android
- **MainActivity** — engine bridge, folder bridge, consent bridge, SAF media picker channel, `platform` channel (`moveTaskToBack`, `inCall`), notification permission request. Back on the root screen is handled by `PopScope(canPop: false)` in Dart → `moveTaskToBack(true)`, so the task (and playback/notification) survives instead of the process being killed. `onDestroy` clears playback unless `isChangingConfigurations` or `surviveRecentsSwipe` is on.
- **PlaybackService.kt** — `MediaSessionCompat` + `MediaStyle` notification, `foregroundServiceType="mediaPlayback"`; `PlaybackLink.kt` wires the service and MainActivity to the `playback` MethodChannel. Notification, lock screen, headset and Bluetooth buttons all go through this one session. Why: `audio_service` never reached `startForeground` on ColorOS.
- **FolderBridge.kt** — SAF link/unlink/scan/save/text/delete/open, `probe()` grant check, `ensureDefaultFolder()` creates `Downloads/ReelTune Audios`.
- **ConsentBridge.kt** — reads/writes `Download/ReelTunes/consent.json` through `MediaStore` (raw mkdir on API ≤ 28).
- **EngineBridge.kt** — CPython launcher (unpack, symlinks, TLS, progress, cancel).
- **ReminderScheduler.kt / ReminderReceiver.kt / BootReceiver.kt** — AlarmManager reminders, restored after reboot/update.
- **Manifest** — INTERNET, FOREGROUND_SERVICE(+MEDIA_PLAYBACK), WAKE_LOCK, POST_NOTIFICATIONS, SCHEDULE_EXACT_ALARM, RECEIVE_BOOT_COMPLETED, BILLING, WRITE_EXTERNAL_STORAGE(`maxSdkVersion=28`); `PlaybackService`, reminder/boot receivers, SEND share target, `singleTask`, mailto query, AdMob `APPLICATION_ID` = `ca-app-pub-5837741403938321~1070877733`.
- **build.gradle.kts** — `applicationId com.buildwithanshul.reeltunes`, `minSdk 24`, `useLegacyPackaging = true`, `doNotStrip "**/*.zip.so"`; release signed with `android/upload-keystore.jks` (alias `upload`), credentials in `android/key.properties`, both gitignored. Release adds `proguard-rules.pro`.
- **proguard-rules.pro** — keeps Room's generated `WorkDatabase_Impl.<init>()`; without it R8 full mode kills the process before Flutter starts (bug 43).

## Build & Deploy
```powershell
cd E:\Projects\ReelTune
flutter analyze                                  # gate: zero errors/warnings (style infos only)
flutter test

# Play bundle (always this key, never the test key)
flutter build appbundle --release --dart-define=RC_ANDROID_KEY=goog_cGOTfYvUekciFKVVNAqpWNosUKV
# add --dart-define=ADMOB_TEST_ADS=true while AdMob throttles live units

# Phone build of the same config
flutter build apk --release --target-platform android-arm64 --dart-define=RC_ANDROID_KEY=goog_cGOTfYvUekciFKVVNAqpWNosUKV
& E:\Android\Sdk\platform-tools\adb.exe -s PBFIINYP7LGE4PPV install -r build\app\outputs\flutter-apk\app-release.apk
```
- **No build without explicit approval.** The user runs device tests; the agent reads logcat.
- Local APKs use the upload key, so a Play-signed install must be **uninstalled** first (`adb uninstall com.buildwithanshul.reeltunes`) — that wipes app data; the folder mirror restores playlists.
- **versionCode rule:** it comes from `pubspec.yaml` (`version: 0.0.6+15`). Play burns every uploaded code even if the release is deleted. Bump both `versionName` and the trailing code before every upload. Renaming an AAB does nothing.
- Artifacts: `build\app\outputs\bundle\release\app-release.aab` (~112 MB), `build\app\outputs\flutter-apk\app-release.apk` (~61 MB arm64 release, ~157 MB debug 3-ABI).
- Web deploys: `npx wrangler deploy --config worker/codes/wrangler.jsonc` and `npx wrangler deploy --config privacy/wrangler.jsonc`.

## Bugs & Gotchas (hit & fixed — empirical)
1. **Gradle `excludes` deletes the engine** — use `doNotStrip` + `useLegacyPackaging=true`.
2. **ColorOS renders dialog scrims invisible** — use bottom sheets.
3. **Sheet + keyboard** — `isScrollControlled` + `Padding(bottom: viewInsets.bottom)`.
4. **Bottom sheets capture the store once** — wrap in `ListenableBuilder(AppStore.I)`.
5. **Shuffle repeated** — a time-seeded `Random` could deal the same permutation twice. Now Fisher–Yates on `Random.secure()`, and `_nextCycle` re-deals unless the order and the opening audio both differ from the cycle just played.
6. **`AudioPlayer.play()` completes when playback stops** — never await it; `unawaited(...)`.
7. **Stale-APK install trap** — gate installs on a fresh "Built" line.
8. **Error-reporter wedge** — never show a SnackBar synchronously in a frame; microtask + one at a time.
9. **Scoped storage blocks folder listing** — raw `ls /sdcard/Download` is denied as the app UID; SAF only.
10. **App could not write to Download at all** — proven with `run-as touch`; this is why the SAF save path exists.
11. **Engine: `library "libandroid-support.so" not found`** — `PYTHONHOME` / `LD_LIBRARY_PATH` must point at `python-3.12/usr` (+ `/lib`).
12. **Zip stores symlinks as text** — `libz.so.1` arrived as 13 bytes; the unpacker turns stubs into real `Os.symlink` links.
13. **`CERTIFICATE_VERIFY_FAILED`** — no trust store on Android; set `SSL_CERT_FILE=<usr>/etc/tls/cert.pem`.
14. **YouTube `HTTP Error 403`** — bundled yt-dlp was a year old; updated to 2026.10.26 (SHA-256 verified).
15. **Instagram "isn't available to everyone"** — audience-restricted reel; requires cookies the app deliberately does not ship.
16. **Raw `PlatformException(…, null, null)` toasts** — replaced by a generic top toast.
17. **Folder scan re-adds removed tracks** — `hiddenFileNames` suppresses them until re-added.
18. **Delete semantics** — "Remove from ReelTunes" unlists; "Delete audio and file" is confirmed and only deletes documents inside the linked folder.
19. **Two apps after the package rename** — old `com.reeltune.app.reel_tune` had to be uninstalled; its 431-track metadata is kept in `backup/old_library.json`.
20. **Recents-swipe must clear the media notification** — broadcast `ACTION_NOTIFICATION_DELETE` by class name.
21. **`adb shell` path mangling on Windows** — quote paths; `pm grant` is blocked on this ColorOS build.
22. **Stock FAB `isExtended` does not animate** — custom intrinsic-width pill in a fixed-width slot.
23. **Media-session skip restarted the track** — `just_audio_background` returned the current index under `repeatMode == one`. Moot now: the fork is gone and the native service calls Dart's skip.
24. **Media notification survived Recents swipe** — the old fork's `onTaskRemoved()` was a no-op; the native service stops only when paused.
25. **Mojibake in `library.dart`** — a PowerShell rewrite re-encoded the file. Scan for `[\u00C2\u00C3\u00C5\u00E2\u00F0\uFFFD]` after any shell-based file edit.
26. **Do not use `Set-Content -Encoding utf8` on Dart sources** — produced mojibake. Use `[System.IO.File]::WriteAllText(path, text, UTF8Encoding($false))`.
27. **Rename is display-only** — the file on disk keeps its old name.
28. **Removing the playing track stopped playback** — `removeIfCurrent` removes from engine *and* queue, seeks to the replacement index and resumes.
29. **Remove-from-queue desynced title and audio** — nested `ConcatenatingAudioSource`; fixed with a flat playlist + state-first removal + `_queueSurgery`.
30. **Mini bar was conditional** — now always mounted so the banner ad has a stable slot.
31. **`use_build_context_synchronously` after awaits** — guard `context.mounted`; import helpers take `BuildContext?`.
32. **Over-cap Free library was invisible-bug-shaped** — `_baseVisible()` filters to the newest `maxTracks`; a notice row explains hidden files and every add path asks the same cap.
33. **Widget survives Recents swipe + player buttons dead when killed** — the widget receiver needs `onDisabled`/`onDeleted` and a background path; still open.
34. **Loop stutter on final pass** — detect the position wrap and switch to `LoopMode.off` at the start of the final pass.
35. **No hot reload on playlist changes** — listeners must propagate to `_TracksView` on every `_persist()`.
36. **Free restrictions did not re-apply** when Pro/perk lapsed — every gate must re-evaluate.
37. **`flutter_local_notifications` removed** — 13-19 fail with AGP 9; native `ReminderScheduler` instead.
38. **"Audio handler not initialised" + app stuck on loading** — an awaited background-service init hung on ColorOS. Keep `runApp()` first; playback init is lazy.
39. **"Source error (0)" — audios present but unplayable** — Android dropped the SAF grant. `FolderBridge.probe()` + `folderAccessLost` + reconnect prompt + stop-instead-of-skip on a dead folder.
40. **Playlist counts didn't refresh** — `const _FoldersGrid()` / `const _FoldersList()` skipped rebuilds; `const` removed at both call sites.
41. **Notification player killed by Recents swipe** — native service keeps running while playing.
42. **No media notification on Android 13+** — `POST_NOTIFICATIONS` was never declared/requested. Added and requested in `MainActivity`.
43. **Release build died before the splash ("ReelTunes keeps stopping")** — R8 full mode stripped Room's generated `WorkDatabase_Impl.<init>()`; WorkManager instantiates it by reflection inside `InitializationProvider`. Fixed in `proguard-rules.pro`.
44. **RevenueCat "Wrong API Key" closes release builds** — never pass `RC_ANDROID_KEY=test_…` to a release build. Only `goog_…`.
45. **AdMob UMP consent unconfigured** — log: "Publisher misconfiguration … no form(s) configured for the input app ID". Ads still load; Settings falls back to Google's ad settings until a message exists in AdMob → Privacy & messaging.
46. **Paywall said "Manage subscription" on a fresh install** — `isPro` is true before a folder is linked; added `Entitlements.paidPro` for the paywall's branch.
47. **Rewarded ad played but no coins** — `Ad.show()` resolves when the ad is *presented*, not when it closes, so the old code disposed it immediately and the reward callback never fired. Fixed by awaiting a `Completer` closed from `onAdDismissedFullScreenContent` / `onAdFailedToShowFullScreenContent` in `showRewarded`, `showDownloadAd` and `maybeShowAppOpen`. Verified in logcat: `RTADS: rewarded earned`, `rewarded dismissed · earned=true`.
48. **Banner showed a black bar** — a fixed 320×50 request left the platform view black while empty. Use the anchored adaptive size, mount the view only after `onAdLoaded`, and put a `surface`-coloured `ColoredBox` behind it. Gap to the mini bar raised to 12 px for placement-policy safety.
49. **Live banners fail with `error 3` + `HTTP 403` while rewarded fills** — the AdMob **account** is under "limited ad serving"; the banner request is refused server-side. Not a code bug. Google's sample units ignore the limit, so **local/phone builds ship `ADMOB_TEST_ADS=true`**; the Play bundle for 0.0.6+15 went out with live units to stay inside AdMob policy (banners simply do not fill until the account limit lifts). Lifting needs a verified app, complete identity/payment checks, app-ads.txt on the developer-website domain, and real traffic.
50. **In-app code dashboard was still shipping as dead code** — its Settings entry was removed in `937bfee` (before version 9), but `lib/code_admin.dart` stayed in the repo and `PromoEngine` still carried the admin API. Deleted 2026-11-15; admin is web-only.
51. **`test/widget_test.dart` was stale** — asserted the text "ReelTune", which no longer exists, and the app needs plugins + a 1.4 s splash. Replaced with `test/link_rules_test.dart`.
52. **Dead top-level helpers** — `linkAllowed`, `currentPurchaseRecord`, `importAudioPickFolder`, `downloadErrorFor`, `firstRunDefaultPathHint`, `_dateFrom`, `_toggleSearch`, `_searchOpen`, `expandedWidth`, `emoji.dart` were unreferenced. Removed; `flutter analyze` went from 33 issues (2 warnings) to 27 infos, 0 errors/warnings.
53. **Call playback went silent until the next audio** — `play()` is rejected while the call UI owns audio focus, so one attempt was not enough. "Keep playing during calls" now holds the pass with a 700 ms re-assert (`_callHold`), and headphone unplug clears the hold.
54. **Music restarted by itself after reels / another app went quiet** — `_onInterruption` used to resume on interruption end. Removed: an interruption never starts playback; only the user does.
55. **Tapping the mini bar auto-played** — `openPlayerPage(startPlayback: !loaded)`. Opening the page is a look; the play button starts the remembered track (`play(t, context: …)` when `current == null`).
56. **Volume dipped on every WhatsApp notification** — the OS ducking the media stream for transient focus, not app code. `_reclaimFocus()` drops and re-requests GAIN focus on a duck; Settings → **Lower volume for other audio** (default **off**) restores the old soft dip.
57. **No volume control on the big player** — slider + speaker button added; the button mutes (`_volumeBeforeMute`) and the icon flips to muted at 0.
58. **Unticking a playlist asked "remove from playlist?"** — symmetric with adding, so it is silent now. Removing from ReelTunes / deleting the file still confirms.
59. **Nested menu was a dead end** — the playlist picker only had swipe-to-dismiss. Added a back arrow (`showFolderPick` returns `true`) that reopens the track menu.
60. **"Restore effects" did nothing** — the remove path called `clearCodeGrant()`, erasing `grantCode`, so the device could never be matched to the code again. Removing now only sets `grantEffectsRemoved` (grant, code and end time stay on disk); restore flips it off. Installs already hit by the old behaviour are rebuilt from the local redemption log (`_newestRedeemableLogEntry`).
61. **Play in-app update prompt** — `in_app_update` checks once per process, Play-installed builds only; sideloaded builds and every failure are swallowed. So testers on Play builds get the prompt, local `adb install` builds do not.
62. **Imported files show `-` duration until first play** — folder imports don't read file metadata at import time; duration comes from the engine stream after play. Grid card now shows `mmss` under the source when known.
63. **Grid view had no duration display** — artwork is ~70% of the cell (`flex: 7`), name + play row below; `mmss` duration added under the source name when known.
64. **Waveform + sleep timer added** — `_WaveformBar` below the name / above playback line (only while playing, toggleable in Settings); `_SleepTimerButton` beside volume (free: fixed 30 min + ad; Pro: presets + custom).
65. **Home screen had empty scrollable space** — bottom padding under "Everything stays on this phone" tightened from 18% to 4% of screen height.
66. **Volume control recolored** — icon, slider track/thumb, and percentage text now use `kNeonBlue` (`#2C8BFF`).
67. **Background-death mitigation** — `RtPlayer.savePosition()` writes `lastPositionMs` on `paused`/`inactive`/`detached`; relaunch resumes the remembered track from the bookmarked spot.
68. **Share-intent race** — `_showShareSheet` queues a second share if one is already open, then shows it after the first closes; no more "sheet doesn't open until restart."
69. **Player name marquee** — short names (one line) stay centered and still; long names roll right-to-left in a continuous marquee. Measured with `TextPainter` so only names that overflow are animated.
70. **Player waveform** — `_WaveformBar` with gradient bars (`kNeonBlue` → darker blue), space always reserved when Settings → Show waveform is on (no layout jump), bars animate only while playing.
71. **Sleep timer position** — moved from beside the volume slider to beside the advanced looping chips; "Custom range (min-max)x" renamed to just "Custom"; free users get fixed 30 min + ad, Pro users pick presets/custom.
72. **Volume control** — sleep timer removed from the volume row; icon, slider track/thumb, and percentage text use `kNeonBlue`.
73. **Waveform is truly live** — each bar oscillates independently with a sine wave (`AnimationController`, 700 ms cycle) so the shape constantly shifts while audio plays, like a live wallpaper.
74. **Waveform styling** — bars ~75% wider, gradient top white → bottom blue (`kNeonBlue`), height +18% on main player.
75. **Miniplayer waveform** — waveform spans the top of the miniplayer card when Settings → Show waveform is on; compact short height so it never collides with the free-tier ad banner.
76. **Waveform toggle** — long-press the waveform on the main player to turn it off (flips `showWaveform` in Settings). *The whole waveform feature was removed in 1.0.1 and will return later; entries 64 and 70–76 are history.*
77. **Back killed the process and the notification** — `MainActivity.onBackPressed` finished the activity. Root screen now uses `PopScope(canPop: false)` → native `moveTaskToBack(true)`; playback keeps running and the notification stays. Only a Recents swipe (or force stop with "survive" off) stops it.
78. **Every sheet sat behind the system nav bar** — `showModalBottomSheet(useSafeArea: true)` only applies the top inset. All 15+ sheets now wrap content in `SafeArea(top: false)`; the mini bar no longer adds a second bottom inset above `BottomNavigationBar`; dialogs keep Material's safe default; the global `MediaQuery` builder skips the nav-bar pin while the keyboard is open.
79. **Newly imported files failed until restart** — the SAF grant for the picked tree was not kept and the fresh `content://` paths were built from an unreadable tree. `FolderAccess.keepAccess` keeps the grant, `_healPicked` rebuilds paths from the folder scan, and `LibrarySync.repairDeadPaths()` + one retry in `_startCurrent` make the new file playable immediately. If a sibling row in the context queue is still dead, `_pruneDeadQueueRows()` drops it (keeping the tapped row) and reloads, so one bad file can no longer fail the whole `setAudioSources` call until the next launch scan repairs it.
80. **Reconnect was a multi-popup dead end** — one scrollable sheet lists every lost folder by its real folder name (never "Imported files"), with its own Reconnect button, "Re-import all audio/video files" on by default, and `N files not found in this folder` per row plus a total. **Skip** and **Continue** are separate buttons: Continue stays disabled until at least one folder connects; Skip dismisses the prompt for this install only (persisted `reconnectPromptSeen`, not mirrored). The sheet is shown once after a reinstall; afterwards the same list lives in Settings → Storage.
81. **Removed audios came back on reimport** — `removedTracks` metadata is remembered; after reconnecting, the app offers to restore them (default: keep them out). Choosing restore reimports the whole folder and clears removed/hidden names.
82. **Duplicate warning fired for different reels** — identity is `canonicalLink(sourceUrl)` (host + path only), so `?igsh=`/`utm_*`, `www.` and trailing slashes are ignored, but two different reels from the same account never match. Unit tests in `test/link_rules_test.dart` pin both cases.
83. **Ad failures were silent or hung** — no-fill, offline and SDK-init failure now fail fast (no 6–10 s dead wait), banner setup throws schedule the same 30 s → 60 s → 2 min backoff as load failures, and preloaded ads are dropped the moment Pro/trial/ad-free turns on.
84. **Undo toast was a multi-line block** — now one line, whitespace-collapsed, long names ellipsized, and swipe-dismissible in either direction.
85. **Vinyl glow was cut off on Home** — a horizontal `ListView` clips at its top edge, so the disc's `BoxShadow` ended in a straight line under "Recently Played". The row reserves `cardW × 0.24` of top padding, grows the sliver by the same amount, and paints with `clipBehavior: Clip.none`.
86. **Motorola media widget had no app icon** — the adaptive launcher icon had no `monochrome` layer, `roundIcon` was undeclared, and the media session never set `METADATA_KEY_DISPLAY_ICON`. All three are now supplied (monochrome = launcher foreground, round icon, plus the foreground bitmap as display icon).
87. **Reinstall lost playlists / membership / removed memory** — `restoreIfEmpty()` now restores **every** mirrored track (not just files already in the audios folder) with `folderIds`, `sourceTree`, `addedAtMs` and hidden/removed records, because `LibrarySync.link()` restores before it scans. Playlist IDs therefore match membership again, and a lapsed Pro plan hides by newest `addedAtMs` exactly as before the reinstall.
88. **Reconnect prompt every launch** — the old check treated a file-only grant (no tree grant) as lost. `_sourceFolderReadable()` now accepts any remembered document that still opens, and a per-install `reconnectPromptSeen` pref stops the sheet from returning after the first answer.
89. **Reinstall hung on "warming up your library…"** — `hiddenFileNames`, `recentTrackIds` and `recentSearches` fell back to `const []` (unmodifiable). When the mirror restore appended a hidden name it threw `Unsupported operation: Cannot add to an unmodifiable list`, the exception escaped the boot closure, and `ready` was never set. They now use growable `<String>[]` lists, and the whole consent + `LibrarySync.init()` step is wrapped in try/catch so a bad mirror can never strand the splash again.
90. **Playing from search stuck on the same audio** — Next/Back replayed the tapped match because the queue was built from the search slice. The first fix only covered `TrackTile.onPlay`; the normal tap goes through `PlayerSheet.initState` with no source list. `openPlayerPage`/`PlayerSheet` now take `sourceContextTracks`, search passes `visibleTracksSorted`, and `RtPlayer.play(sourceContext:)` builds the cycle from the full source (active playlist, or All from the nav-bar search). "playing from Search" label removed — it resolves to All/playlist name like everywhere else.
91. **Loop mode and shuffle did not survive reopening** — `setLoop`/`toggleShuffle` assigned plain fields that only reached SharedPreferences on an unrelated `save()`, and `RtPlayer.loop` defaults to smart at process start (the mini-bar path never called `play()` to sync it). Loop/shuffle now persist via `AppStore.setLoopMode`/`setShuffleOn` (`_mutateSetting`, immediate flush) and `RtPlayer.restorePersistedModes()` runs at boot, on player-page open, and in every `play()`. A stored customRange is demoted to smart live-only for lapsed Pro; the stored value returns with Pro.
92. **Misspelled searches found nothing** — the tolerant fallback only ran when exact search returned zero rows, and letter-order matching misses transpositions. Search now unions exact matches (first) with fuzzy matches (`lib/search_fuzzy.dart`: subsequence or Damerau edit distance ≤1, ≤2 for 7+ letter tokens; under 3 letters exact/subsequence only). Unit tests in `test/search_fuzzy_test.dart` (12/12 total pass). Verified on the realme RMX3381 (2026-12-10).

## Release build (Play)
- Upload keystore: `android/upload-keystore.jks` (alias `upload`), credentials in `android/key.properties`, both gitignored — **back them up**. Certificate SHA-256: `81:51:D7:9F:B1:00:2B:D4:3D:61:C8:4A:39:AB:0C:82:A7:9D:94:26:48:E0:4E:71:65:00:44:9A:52:E2:CB:05`.
- Bundle command (live ad units — do **not** put test units in a Play build):
  ```powershell
  flutter build appbundle --release --dart-define=RC_ANDROID_KEY=goog_cGOTfYvUekciFKVVNAqpWNosUKV
  ```
- **Current artifact:** `build\app\outputs\bundle\release\app-release.aab` — versionName **1.0.2**, versionCode **19**, package `com.buildwithanshul.reeltunes`, 112 MB, built 2026-12-10 with live ad units (includes bugs 90–92; commit `46ab3b5`). Not uploaded yet. Production still serves `1.0.1+18` until this bundle rolls out.
- **Last installed build (2026-12-10):** arm64 release APK (`1.0.2+19`, 61.2 MB), same config (`RC_ANDROID_KEY=goog_…`, `ADMOB_TEST_ADS=true`), installed on the realme RMX3381. This build adds search-source playback (bug 90), loop/shuffle persistence (bug 91) and spelling-tolerant search (bug 92); all three verified on device by the owner.
- **Next production target:** upload the built **1.0.2+19** bundle to Play Console. Staged rollout recommended; the bundle already uses the `goog_…` RevenueCat key and live ad units.
- Test ad units belong on internal/closed testing and on phone builds (`--dart-define=ADMOB_TEST_ADS=true`). Production gets live units (bug 49).
- Play updates (same package + signature) keep the SAF grant, so users don't re-link after a normal update.

## Legal pages (privacy + terms)
- Source `privacy/` in this repo, deployed as the assets-only worker **`reeltunes-privacy`** (`privacy/wrangler.jsonc`): `npx wrangler deploy --config privacy/wrangler.jsonc`.
- **Privacy:** https://reeltunes-privacy.buildwise.workers.dev/ · **Terms:** https://reeltunes-privacy.buildwise.workers.dev/terms
- URLs in `lib/legal.dart`; opened from Settings → Privacy.
- Icons for both sites are generated from `assets/play-store-icon-512.png` by `.scratch/build_web_icons.py` → `favicon.ico` (16/32/48), `favicon-32.png`, `icon-192.png`, `icon-512.png`, `apple-touch-icon-180.png`. Both sites and the codes dashboard were redeployed and verified live on 2026-11-15 (correct MIME types, new `<link>` tags, `theme-color` `#0A1122`, `og:image` = `icon-512.png`).
- Policy covers: on-device storage, internet use for downloads from a pasted link, RevenueCat, AdMob, permissions, deletion requests, no account. Terms cover: user responsibility for content, Google Play billing, coins/perks expiry, liability, India/Karnataka law.
- Data safety: Purchase history (collected, not shared); Approximate location, App interactions, Diagnostics, Device or other IDs (collected + shared for advertising/analytics/fraud). Content rating: Teen / PEGI 12. Browsers cache favicons aggressively — check in a private tab.

## Code backend (Cloudflare Worker + D1)
- Worker `reeltunes-codes`, source `worker/codes/`, live at https://reeltunes-codes.buildwise.workers.dev. **The web dashboard is the only admin surface** (static `public/` assets + `/api/admin/*`), admin token pasted once into the browser and stored in localStorage.
- D1 database `reeltunes-codes` (`52fe2891-0753-4787-95df-8a3d11c04ad7`), schema `worker/codes/schema.sql`: `codes`, `redemptions`, `redeem_attempts`, `master_devices`. `codes.effects_removed` powers "Remove effects".
- App transport `lib/promo_api.dart`; rules/cache in `lib/promo.dart`. `redeem()` calls the Worker first and falls back to locally created codes when offline. Server codes are never cached as strings, so a revoked code cannot be replayed.
- **Revoke vs Remove effects:** `revoked = 1` only blocks future redemptions; time already granted keeps running. `effects_removed = 1` is the claw-back: `GET /api/grant?code=` → `syncGrantEffects`. Removing only **hides** the grant on the device (`grantEffectsRemoved`, code + end time stay on disk); restore flips it back with the exact remaining time, no re-entry. Devices that lost the grant to the old erase-on-remove behaviour are recovered from the local redemption log. The web dashboard shows an "effects off" badge and a `Remove effects` / `Restore effects` button per code, and both apply on the device's next open.
- Secrets: `ADMIN_TOKEN` and optional `MASTER_CODE`. Never in the APK.
- Redeploy: `npx wrangler deploy --config worker/codes/wrangler.jsonc`. Schema: `npx wrangler d1 execute reeltunes-codes --remote --file=… --config …`.
- Rate limit 5/hour, 20/day per device; one redemption per code per device (unique index).
- Not built: creator ladder, campaign overview, Play Integrity verdicts, signed entitlement tokens.

## Design Decisions
- **On-device bundled engine, no runtime code downloads** — CPython + yt-dlp ride in the APK; updates ship through Play.
- **GPL-free payload** — no ffmpeg; `tools/repack_engine.py` documents the strip.
- **SAF folder as source of truth** — saves, discovery and uninstall survival come from the user's own folder.
- **Portable mirror over a hidden database** — playlists survive reinstall because they live next to the audio.
- **Native media session over audio_service** — the plugin's service never reliably reached `startForeground` on ColorOS; a 12 KB Kotlin service that owns one `MediaSessionCompat` is smaller and starts every time.
- **Wait for the ad to close, not for it to show** — the reward and the coin are granted in the dismissal callback; resolving `show()` early is what silently broke rewards.
- **Test ad units over live units while throttled** — Google's samples bypass account-level limited ad serving, so the ad surfaces stay testable; live units come back with one build flag.
- **Web-only admin** — codes are created, revoked, deleted and clawed back from the Cloudflare dashboard; the APK carries no admin token and no admin UI.
- **Playlists wording, `Folder` model** — renaming the model would touch every call site for no user benefit.
- **Reference imports, never copies** — SAF imports point at the original document and are never deleted.
- **Generic user-facing failures** — one plain sentence; the precise reason stays in logcat.
- **Platform repeat-one for looping** rather than Dart timers (works backgrounded/screen-off).
- **Duplicate identity is content-shaped** — links compare `canonicalLink(sourceUrl)`, files compare `fileName` case-insensitively.
- **RevenueCat over a hand-rolled purchase server** — it verifies receipts with the Play Developer API and restores per Google account.
- **Play owns the prices** — the paywall renders `storeProduct.priceString`.
- **Download ad after the save, not before** — an ad before a slow extraction gets blamed for the wait. 60 s floor so a burst shows one ad.
- **Ads live outside the playback path** — banner above the mini bar, in-list card, post-save interstitial, and the Free-only strip at the bottom of the player page. Nothing overlays the artwork or the transport controls.
- **Queue surgery is index-aligned** — one flat engine playlist, state-first removal, guard flag while the platform catches up.

## Production readiness (open)
- **Play:** live, versionCode 11 (0.0.3). New personal accounts need a closed test with ≥12 testers for 14 continuous days before production access; the upload path is already proven.
- **AdMob:**
  - **Limited ad serving** is active on the account. Banners return `error 3` / HTTP 403; rewarded occasionally fills. It lifts automatically after app verification, identity/payment checks, app-ads.txt and real traffic. Nothing in the code can speed it up.
  - **app-ads.txt** not published. Use the existing portfolio domain from the Play listing (Google reads the host of the developer website and ignores the path). File at the **root**: `google.com, pub-5837741403938321, DIRECT, f08c47fec0942fa0`. Then AdMob → Apps → ReelTunes → app-ads.txt → Verify.
  - **UMP consent form** not configured (bug 45). Settings falls back to Google ad settings.
- **Coins:** local `CoinWallet`; before scale, move balance/spend to an SSV worker so the APK cannot mint coins.
- **`allowBackup` / `dataExtractionRules`** — audit before the next policy pass.
- Play Console forms (data safety, content rating, target audience, ads, AD_ID) are console-only; the Publisher API cannot fill them.
- Extraction IP/ToS exposure and Play's stance on bundled interpreters remain the headline product risk.
- 16 KB page-size support for `libpython*.so` / `libqjs.so` not verified.

## File Tree
```
E:\Projects\ReelTune\
├─ android/app/build.gradle.kts                # appId, minSdk 24, doNotStrip zip.so, upload keystore
├─ android/app/proguard-rules.pro              # Room keeps for WorkDatabase_Impl.<init>()
├─ android/app/src/main/AndroidManifest.xml    # SAF, PlaybackService, receivers, AdMob app id
├─ android/app/src/main/jniLibs/<abi>/         # libpython.so, libpython.zip.so, libqjs.so, libytdlp.so
├─ android/app/src/main/kotlin/com/buildwithanshul/reeltunes/
│  ├─ MainActivity.kt                          # channels, SAF picker, notification permission
│  ├─ PlaybackService.kt · PlaybackLink.kt     # MediaSessionCompat + MediaStyle + MethodChannel
│  ├─ EngineBridge.kt                          # CPython launcher, unpack, symlinks, TLS, progress
│  ├─ FolderBridge.kt                          # SAF audios folder: link/scan/save/text/delete
│  ├─ ConsentBridge.kt                         # durable consent.json via MediaStore
│  └─ ReminderScheduler.kt · ReminderReceiver.kt · BootReceiver.kt
├─ lib/ (34 files)
│  ├─ main.dart · home_screen.dart · library.dart · sheets.dart · player.dart
│  ├─ models.dart · ui.dart · cover_art.dart · top_toast.dart · update_check.dart
│  ├─ entitlements.dart · billing.dart · purchase_record.dart · receipt_pdf.dart
│  ├─ coins.dart · shop_sheet.dart
│  ├─ ads.dart · ad_config.dart
│  ├─ extractor.dart · engine.dart · link_rules.dart · extraction_errors.dart
│  ├─ library_sync.dart · folder_access.dart
│  ├─ media_notification.dart · notification_service.dart · consent.dart · first_time_card.dart
│  ├─ promo.dart · promo_api.dart · redeem_sheet.dart
│  └─ settings_screen.dart · legal.dart · error_report.dart
├─ privacy/                                    # index.html + terms.html + icon set + wrangler.jsonc
├─ worker/codes/                               # src/index.js (D1 API) + public/ (dashboard + icons)
├─ assets/play-store-icon-512.png · assets/feature-graphic-1024x500.png (covers/ no longer bundled)
├─ test/link_rules_test.dart                   # only test: link allowlist rules
├─ tools/repack_engine.py                      # reproducible GPL strip of libpython.zip.so
├─ .scratch/build_web_icons.py                 # regenerates favicons/icons for both sites
├─ LICENSES/ · THIRD_PARTY_NOTICES.md
├─ backup/old_library.json                     # metadata of the dead old-app library
├─ docs/free-vs-pro.md · docs/ads.md · docs/promo-codes.md · docs/admob-setup.md
├─ pc.md                                       # THIS file
└─ build/                                      # repo-ignored
```

## Skills & MCPs
- **Skills:** `apple-design`, `savefile` (this file + vault copy), `vault` (session logs), `multi-author-commits` (commit rules), `opencode`, plus the Cloudflare skill set installed under `~/.agents/skills`.
- **MCP:** `cloudflare` (remote, `https://mcp.cloudflare.com/mcp`, OAuth) in `~/.config/opencode/opencode.jsonc`. Account `d77090059bcf2448a72aab38cb9a3617`. Deploys run through `npx wrangler deploy` (wrangler is authenticated with broad token permissions).
- **Commit rules (owner `UnfilteredAnshul`):** author = Anshul (`anshul091103@gmail.com`); committer = random pick per commit between Anshul / **Simran Rajpal** (`contact.simran.rajpal@gmail.com`) and **Shreya Rajpal** (`shreya.rajpal111@gmail.com`). Never push unless explicitly asked. Tokens live in Windows Credential Manager only.
- **Identity trap:** `Simran Kaur` and `buildwithsimran@gmail.com` are wrong; `buildwithsimran` is only a GitHub username.

## Purchase summary, cancellation and reminders (2026-11-11)
- **Receipt PDF** — `lib/receipt_pdf.dart` builds a "Purchase summary" with `pdf` and saves it through `FilePicker.saveFile` (SAF). Merchant-of-record disclaimer, test-purchase warning, auto-pay amount/date and a purchase-history table. Nothing is emailed or uploaded.
- **Purchase data** — `lib/purchase_record.dart` + `Entitlements`: latest and original purchase dates, sandbox flag, price string, store label, local history (prefs JSON, max 25, cleared on uninstall). `Billing._apply` fills them from RevenueCat.
- **Cancellation** — Pro sheet has `Cancel subscription` (confirmation explains Pro lasts to period end; opens `Billing.manageUrlFor`). Test Store purchases get a local "End test Pro" path.
- **Reminders** — native `ReminderScheduler` + receivers on channel `com.buildwithanshul.reeltunes/reminders`; alarms at end-3 days, end-1 day and the exact end minute. Auto-renew messages state the amount Play will charge; ending messages state the app returns to Free and nothing is deleted. Schedule mirrored to prefs and restored after reboot/update. Exact timing uses `SCHEDULE_EXACT_ALARM` when granted, otherwise `setAndAllowWhileIdle`.
- **Settings** — reminder toggle, exact-alarm permission row, debug "Send a test reminder", Download purchase summary, Cancel subscription.
- Play declarations unchanged: PDF and reminders are local, no email collected. `SCHEDULE_EXACT_ALARM` may trigger Play's exact-alarm review; if rejected, drop the permission and keep the inexact fallback.

## Remaining work (bugs + features)
1. **Hot reload on playlist changes** — propagate every `_persist()` to `_TracksView`.
2. **Free restriction re-apply** — all gates must re-evaluate when Pro/perk lapses.
3. **AdMob limited ad serving** — console-only; rebuild without `ADMOB_TEST_ADS` once it lifts.
4. **UMP consent form** — create a GDPR / US-states message in AdMob → Privacy & messaging.
5. **app-ads.txt** — publish at the portfolio domain root and verify in AdMob.
6. **AdMob SSV** — move the coin ledger server-side.
7. **Widget after Recents swipe** — receiver `onDisabled`/`onDeleted` and a background path for the buttons.
8. **16 KB page-size** — verify the bundled `.so` files.
