# Live Game Translation (Việt Hóa Game Trực Tuyến) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Hybrid 2-mode live Vietnamese game translator (`SUB` auto-tracking subtitles + `DỊCH` one-tap full-screen AR overlay) to the **HUNG NEXUS** iOS Remote Play app backed by a quota-guarded `POST /api/ps4/translate` endpoint on `namhung-home`.

**Architecture:** `VideoMetalRenderer` exposes zero-copy `CVPixelBuffer` snapshots plus active `scaleX/scaleY` uniforms. `GameTranslator` runs Apple Vision `VNRecognizeTextRequest` off the main thread, deduplicates subtitle changes, groups full-screen observations into paragraph blocks, and calls `POST /api/ps4/translate` on `namhung-home` (Gemini Flash Lite with 6 RPM / 300 RPD anti-starvation guard, LRU cache, non-blocking 60s UDP DDP game-name context, and Google Translate fallback; plus direct iOS Google Translate fallback). `StreamView`, `GamepadManager`, and `PS4LobbyView` wire the floating `SUB`/`DỊCH` buttons, hit-transparent overlays, `L1+Options`/`R1+Options` shortcut, and lobby settings.

**Tech Stack:** Node.js 22 (`namhung-home/server.js`, `ps4-service.js`), Swift 5.9 / SwiftUI / Vision / Metal / GameController (`namhung-ps4play-ios`), XcodeGen + GitHub Actions (`macos-15`).

**Spec:** `/home/tvlatui/namhung-ps4play-ios/docs/superpowers/specs/2026-12-11-live-game-translation-design.md`

## Global Constraints
- iOS Deployment Target: `iOS 16.0+` (`project.yml`, `SWIFT_VERSION: 5.9`, `xcodeVersion: 15.4`, GitHub Actions `macos-15`). Use `Vision.framework` (no iOS 18-only APIs).
- `POST /api/ps4/translate` MUST sit behind `isRequestAuthorized(req)` in `/home/tvlatui/namhung-home/server.js` and MUST NEVER leak any Gemini API key.
- Gemini quota anti-starvation guard: max `6` requests per sliding `60_000 ms` window and max `300` requests per calendar day (`Asia/Ho_Chi_Minh`) for PS4 translation; prefer `po.apiKey` over `fr.apiKey` when two distinct keys exist; proactively downgrade to Google Translate (`engine: "google-guard"`) before Gemini hits HTTP 429.
- Theme compliance: all new settings in `PS4LobbyView.swift` MUST use `CyberTheme.*` tokens (compatible with both Daylight Minimal and Cyberpunk Dark); `StreamView.swift` video overlays use high-contrast dark glass over video.
- Never modify or delete `/home/tvlatui/namhung-pos/db/namhung.sqlite`.
- Never bind `◯` (`Bit.circle`) to dismiss `ScreenTranslateOverlayView`; dismiss only via screen tap, `DỊCH` button, or re-pressing the configured `screenScanShortcut` (`L1 + Options` / `R1 + Options`).
- Marketing version bump: `"3.4.0"` in `/home/tvlatui/namhung-ps4play-ios/project.yml`, and `Vision.framework` added to target `dependencies`.

## Review Focus
1. **Stale/out-of-order async translation overwriting newer subtitle:** A slow Gemini call (`~1.2s`) for line A finishes after a fast cache hit or line B starts; `GameTranslator` MUST compare `subSeq` and discard stale responses.
2. **Gemini JSON batch returning wrong array length or wrapped markdown fences:** Gemini occasionally wraps JSON in ```` ```json ... ``` ```` or merges 2 items into 1; server MUST strip fences, verify `Array.isArray(arr) && arr.length === missing.length`, and transparently fall back to Google Translate when mismatched.
3. **Overlay dismissal & `Options` suppression on `L1 + Options` shortcut:** Holding `L1` and pressing `Options` MUST fire `onScreenTranslateShortcut` once (0.6s debounce) AND suppress `Bit.options` from reaching the PS4 during the press so the game's pause menu does not flicker open.
4. **Full-screen overlay clipping / off-screen coordinates in `.zoom` and `.fill` scale modes:** When `scaleX > 1` or `scaleY > 1`, Vision blocks near video edges can map slightly outside `0...viewWidth` or `0...viewHeight`; coordinate mapper MUST clamp boxes cleanly inside safe bounds and drop blocks completely outside the visible viewport.
5. **Lifecycle cleanup on stream disconnect / backgrounding:** Stopping Remote Play or backgrounding iOS MUST cancel live subtitle timers, drop `screenOverlays`, and clear `isLiveSubEnabled = false` so no background OCR or network requests keep firing.

---

### Task 1: Backend PS4 Game-Name Cache & `POST /api/ps4/translate` Endpoint

**Files:**
- Modify: `/home/tvlatui/namhung-home/ps4-service.js:359-405` and exports (`module.exports`)
- Create: `/home/tvlatui/namhung-home/ps4-translate-service.js`
- Modify: `/home/tvlatui/namhung-home/Dockerfile:4`
- Modify: `/home/tvlatui/namhung-home/server.js:5620-5635` (right after `/api/ps4/cheats/*` routes)

**Interfaces:**
- Produces in `ps4-service.js`:
  - `getCachedRunningAppName(): string` — returns cached `runningAppName` immediately; if older than `60_000 ms`, triggers one non-blocking background `queryDdpStatus(PS4_IP, 800)` refresh without awaiting it. `getStatus()` also updates this cache whenever `ddp` succeeds.
- Produces in `ps4-translate-service.js`:
  - `createPs4TranslateService({ resolveGeminiKeys, getRunningGameName })` returning `{ translateBatch(payload), _testHooks }`
  - `translateBatch({ texts, sourceLang, mode, engine, gameHint }) -> Promise<{ ok: true, engine: string, game: string, translations: string[], cachedCount: number, ms: number }>`
- Produces HTTP route in `server.js` (behind `isRequestAuthorized`):
  - `POST /api/ps4/translate`

- [ ] **Step 1: Add non-blocking `getCachedRunningAppName()` to `/home/tvlatui/namhung-home/ps4-service.js`**
  - Maintain `cachedRunningAppName = ''`, `cachedRunningAppAt = 0`, `runningAppProbeInFlight = false`.
  - Update `cachedRunningAppName` & `cachedRunningAppAt` inside `getStatus()` whenever `ddp` returns headers (including clearing to `''` if `powerState !== 'on'`).
  - Implement `getCachedRunningAppName()`: if `Date.now() - cachedRunningAppAt > 60_000 && !runningAppProbeInFlight`, fire detached async `queryDdpStatus(PS4_IP, 800)` updating `cachedRunningAppName` & `cachedRunningAppAt` (resetting flag in `finally`), and immediately return current `cachedRunningAppName`.
  - Export `getCachedRunningAppName` in `module.exports`.

- [ ] **Step 2: Create `/home/tvlatui/namhung-home/ps4-translate-service.js`**
  - Validate input: `texts` array of `1...24` strings, trim each, total chars `<= 6000`; `sourceLang` in `['auto', 'en', 'ja', 'zh', 'ko']`; `mode` in `['subtitle', 'screen']`; `engine` in `['ai', 'google']`.
  - Implement 2,000-entry LRU cache (`Map` delete+re-insert on hit), keyed by `${engine}|${sourceLang}|${mode}|${normalizedText}`.
  - Implement Gemini quota guard:
    - Sliding window array `geminiTimestamps` (prune `< now - 60_000`), cap `MAX_RPM = 6`.
    - Daily counter `{ dayKey: YYYY-MM-DD (Asia/Ho_Chi_Minh), count }`, cap `MAX_RPD = 300`.
    - Key selection via `resolveGeminiKeys()`: prefer `posKey` if present, else `frigateKey`.
    - If `engine === 'ai'` and key exists and `rpm < 6 && rpd < 300`, record timestamp/day count and call `generativelanguage.googleapis.com/v1beta/models/gemini-flash-lite-latest:generateContent` (timeout `4500ms`, `temperature: 0.1`, `responseMimeType: "application/json"`).
    - Prompt instructs: translate every string in the input JSON array into natural Vietnamese RPG/gaming style for game `<gameName>`, keep numbers/button icons/short proper names intact, preserve exact length and order, return ONLY a JSON string array.
    - Strip accidental markdown fences (` ```json ... ``` `) before `JSON.parse`; verify `Array.isArray(parsed) && parsed.length === missing.length && parsed.every(s => typeof s === 'string')`.
  - Implement Google Translate helper (`translateViaGoogle(items, sourceLang)`):
    - Uses `https://translate.googleapis.com/translate_a/single?client=gtx&sl=${sl}&tl=vi&dt=t&q=...` (timeout `4000ms`), running up to 6 concurrent fetches (each item cleanly translated with zero delimiter-corruption risk!).
    - Triggered when `engine === 'google'` (`usedEngine = 'google'`), when quota guard trips (`usedEngine = 'google-guard'`), or when Gemini fails/mismatches (`usedEngine = 'google-fallback'`).
  - Cache all successful translations and return `{ ok: true, engine: usedEngine, game, translations, cachedCount, ms }`.

- [ ] **Step 3: Wire `POST /api/ps4/translate` into `/home/tvlatui/namhung-home/server.js` and `/home/tvlatui/namhung-home/Dockerfile`**
  - Add `ps4-translate-service.js` to `COPY` in `Dockerfile`.
  - Require `createPs4TranslateService` in `server.js`, pass `resolveGeminiKeys` (reading `posApiKey` from POS SQLite via existing read-only logic + `frigateApiKey` from `resolveActiveGeminiConfig()`) and `getRunningGameName: ps4Service.getCachedRunningAppName`.
  - Add route `POST /api/ps4/translate` right after `/api/ps4/cheats/delete` (inside protected `/api/*` section).

- [ ] **Step 4: Syntax-check, unit-test edge cases (Review Focus #2 & quota guard), rebuild & live-verify `namhung-home`**
  - Run Node 22 Docker syntax check on `ps4-service.js`, `ps4-translate-service.js`, `server.js`.
  - Run inline Node 22 unit assertions testing: (a) LRU cache hit returns `cachedCount: 1` with 0 network calls, (b) Gemini markdown-fenced JSON parsing works, (c) Gemini array length mismatch falls back to Google cleanly, (d) 7th call inside 60s returns `engine: 'google-guard'` without invoking Gemini.
  - Run `cd /home/tvlatui/namhung-home && docker compose up -d --build && sleep 3`.
  - Verify live `POST http://127.0.0.1:8090/api/ps4/translate` with `{"texts":["Defeat the Skeleton King in the Royal Crypts."],"sourceLang":"en","mode":"subtitle","engine":"ai","gameHint":"Diablo III"}` returns HTTP 200, `"ok": true`, Vietnamese translation, and second identical call returns `"cachedCount": 1` in `< 20ms`.

---

### Task 2: Zero-Copy Frame Snapshot & Geometry Mapping in `VideoDecoderMetal.swift`

**Files:**
- Modify: `/home/tvlatui/namhung-ps4play-ios/Sources/Engine/VideoDecoderMetal.swift:20-35, 160-245`

**Interfaces:**
- Produces structs & methods:
  - `struct VideoFrameSnapshot { let pixelBuffer: CVPixelBuffer; let width: Int; let height: Int; let scaleX: Float; let scaleY: Float }`
  - `VideoMetalRenderer.snapshotLatestFrame() -> VideoFrameSnapshot?`
  - `VideoFrameSnapshot.mapVisionRect(_ visionRect: CGRect, in viewSize: CGSize) -> CGRect?` (returns `nil` if completely outside viewport, otherwise clamped inside `viewSize` — satisfies Review Focus #4).

- [ ] **Step 1: Store latest render transform in `VideoMetalRenderer`**
  - Add `private var lastScaleX: Float = 1.0`, `private var lastScaleY: Float = 1.0`, `private var lastVideoWidth: Int = 1920`, `private var lastVideoHeight: Int = 1080` guarded by `frameLock`.
  - Update them inside `draw(in:)` right after computing `sx`, `sy`.

- [ ] **Step 2: Implement `snapshotLatestFrame()` and `VideoFrameSnapshot.mapVisionRect(_:in:)`**
  - `snapshotLatestFrame()` locks `frameLock`, returns `nil` if `!_isRenderingAllowed` or `latestPixelBuffer == nil`, else returns `VideoFrameSnapshot(pixelBuffer: pb, width: lastVideoWidth, height: lastVideoHeight, scaleX: lastScaleX, scaleY: lastScaleY)`.
  - `mapVisionRect(_ bbox: CGRect, in viewSize: CGSize) -> CGRect?`:
    - `dispW = viewSize.width * CGFloat(scaleX)`, `dispH = viewSize.height * CGFloat(scaleY)`
    - `offX = (viewSize.width - dispW) * 0.5`, `offY = (viewSize.height - dispH) * 0.5`
    - `raw = CGRect(x: offX + bbox.minX * dispW, y: offY + (1.0 - bbox.maxY) * dispH, width: bbox.width * dispW, height: bbox.height * dispH)`
    - Intersect `raw` with `CGRect(origin: .zero, size: viewSize)`; return `nil` if intersection width `< 12` or height `< 8`, else return intersected rect.

---

### Task 3: Gamepad Shortcut (`L1 + Options` / `R1 + Options`) & `RemotePlaySession` Lifecycle Wiring

**Files:**
- Modify: `/home/tvlatui/namhung-ps4play-ios/Sources/Engine/GamepadManager.swift:21-75, 110-135, 360-415`
- Modify: `/home/tvlatui/namhung-ps4play-ios/Sources/Engine/RemotePlaySession.swift:48-65, 100-145, 953-990`
- Modify: `/home/tvlatui/namhung-ps4play-ios/project.yml:28, 59-75`

**Interfaces:**
- Produces in `GamepadManager.swift`:
  - `enum ScreenTranslateShortcut: String, CaseIterable, Identifiable { case l1Options, r1Options, disabled }` with `.label` and `.badgeText` (`"L1+OPT"`, `"R1+OPT"`, `""`).
  - `@Published var screenTranslateShortcut: ScreenTranslateShortcut` (default `.l1Options`, persisted under `"nh_ps4_translate_shortcut_v1"`).
  - `var onScreenTranslateShortcut: (() -> Void)?`
- Consumes in `RemotePlaySession.swift`:
  - Owns `let translator = GameTranslator()` (created in Task 4) and forwards `screenTranslateShortcut` + wires `gamepad.onScreenTranslateShortcut` -> `translator.toggleScreenTranslate(from: metalBox)` + calls `translator.stopAll()` inside `stop(...)` and `handleDidEnterBackground()` (Review Focus #5).

- [ ] **Step 1: Add `Vision.framework` and bump version to `"3.4.0"` in `project.yml`**
  - Add `- sdk: Vision.framework` under `dependencies:`.
  - Update `MARKETING_VERSION: "3.4.0"`.

- [ ] **Step 2: Implement `ScreenTranslateShortcut` and `Options` suppression in `GamepadManager.swift`**
  - Add `private var translateComboHeld: Bool = false`, `private var lastTranslateTriggerAt: CFTimeInterval = 0`, `private var suppressOptionsUntil: CFTimeInterval = 0`.
  - In `poll()`: detect combo `(screenTranslateShortcut == .l1Options && gp.leftShoulder.isPressed && menuPressed)` or `(screenTranslateShortcut == .r1Options && gp.rightShoulder.isPressed && menuPressed)`.
  - On rising edge (`!translateComboHeld` and `now - lastTranslateTriggerAt >= 0.60`): set `translateComboHeld = true`, `lastTranslateTriggerAt = now`, `suppressOptionsUntil = now + 0.35`, trigger light haptic, dispatch `onScreenTranslateShortcut?()` on `DispatchQueue.main`.
  - When combo is active or `now < suppressOptionsUntil`, clear `Bit.options` from `mask` (and clear `Bit.l1` / `Bit.r1` while combo held) so the PS4 pause menu never flickers (Review Focus #3).
  - Reset `translateComboHeld = false` once `menuPressed == false`.

- [ ] **Step 3: Wire `translator` lifecycle in `RemotePlaySession.swift`**
  - Add `let translator = GameTranslator()` and `@Published var screenTranslateShortcut: ScreenTranslateShortcut` synced with `gamepad.screenTranslateShortcut`.
  - In `init()`: bind `gamepad.onScreenTranslateShortcut = { [weak self] in guard let self, self.isConnected else { return }; Task { @MainActor in self.translator.toggleScreenTranslate(from: self.metalBox) } }` and forward `translator.objectWillChange`.
  - In `stop(putToBed:)` and background transition: call `Task { @MainActor in self.translator.stopAll() }`.

---

### Task 4: Build `GameTranslator.swift` (Apple Vision OCR + Grouping + 3-Tier Fallback)

**Files:**
- Create: `/home/tvlatui/namhung-ps4play-ios/Sources/Engine/GameTranslator.swift`

**Interfaces:**
- Produces:
  - Enums persisted in `UserDefaults`:
    - `GameSourceLanguage: String, CaseIterable, Identifiable` (`.auto`, `.english`, `.japanese`, `.chinese`)
    - `SubtitleRegionPreset: String, CaseIterable, Identifiable` (`.bottom`, `.bottomWide`, `.top`)
    - `TranslationEngineMode: String, CaseIterable, Identifiable` (`.ai`, `.googleOnly`)
    - `SubtitleFontScale: String, CaseIterable, Identifiable` (`.small`, `.medium`, `.large`)
  - `struct TranslatedOverlayBlock: Identifiable { let id: UUID; let visionRect: CGRect; let scaleX: Float; let scaleY: Float; let original: String; let translated: String }`
  - `@MainActor final class GameTranslator: ObservableObject` with:
    - `@Published var isLiveSubEnabled: Bool`
    - `@Published var isScanningScreen: Bool`
    - `@Published var subtitleText: String`
    - `@Published var subtitleOriginal: String`
    - `@Published var screenOverlays: [TranslatedOverlayBlock]`
    - `@Published var lastEngineBadge: String`
    - `@Published var statusToast: String?`
    - Settings `@Published` vars: `sourceLanguage`, `subtitleRegion`, `translationEngine`, `subtitleFontSize`, `showOriginalText`.
    - Methods: `toggleLiveSub(from metalBox: MetalViewBox)`, `toggleScreenTranslate(from metalBox: MetalViewBox)`, `rescanScreen(from metalBox: MetalViewBox)`, `dismissScreenOverlay()`, `stopAll()`.

- [ ] **Step 1: Implement OCR worker & text-noise filtering in `GameTranslator.swift`**
  - Dedicated serial queue `DispatchQueue(label: "vn.namhung.ps4play.ocr", qos: .userInitiated)`.
  - `recognizeText(pixelBuffer:regionOfInterest:accurate:languages:) -> [(text: String, box: CGRect, confidence: Float)]` using `VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])` + `VNRecognizeTextRequest`.
  - Noise filter (`isMeaningfulGameText(_ s: String) -> Bool`): strips whitespace, requires at least 2 letters (or >= 2 CJK/Kana/Hangul chars), rejects pure numbers/HUD patterns (`HP`, `MP`, `FPS`, `LV`, `EXP` alone, or `> 60%` digits/symbols).
  - Similarity check (`normalizedSimilarity(_ a: String, _ b: String) -> Double`) using Dice coefficient on character bigrams (`>= 0.88` skips re-translation).

- [ ] **Step 2: Implement `mergeObservationsIntoBlocks` for full-screen quest/tutorial boards**
  - Sort observations top-to-bottom (`1 - box.maxY`), then left-to-right (`box.minX`).
  - Merge line B into block A when vertical gap `<= max(A.lineHeight, B.lineHeight) * 1.45` AND horizontal overlap `>= 0.35 * min(A.width, B.width)` (or left edges within `0.04` and similar column).
  - Keep top `18` blocks by `(area * 0.4 + min(charCount, 120) / 120.0 * 0.6)`, preserving reading order.

- [ ] **Step 3: Implement Live Subtitle loop (`550ms` cadence) with `subSeq` anti-race & auto-fade (Review Focus #1 & #5)**
  - `subSeq: UInt64` incremented on each new translation trigger or `stopAll()`; discard response if `mySeq != subSeq || !isLiveSubEnabled`.
  - Consecutive empty counter: after 2 empty ticks (~1.1s), schedule fade-out clearing `subtitleText` after 1.5s; also hard idle fade-out after 4.0s if text stops updating.
  - On-device LRU cache (500 entries, keyed by `engine|lang|mode|normalizedText`) for 0ms repeats.

- [ ] **Step 4: Implement 3-tier translation network client**
  - Tier 1: `POST <UserDefaults "nh_hub_server_url" ?? "https://home.namhung.site">/api/ps4/translate` (`HTTPCookieStorage.shared`, timeout `5.0s`).
  - Tier 2 (if Tier 1 fails with network error and URL is not already `192.168.1.21:8090`): `POST http://192.168.1.21:8090/api/ps4/translate` (timeout `4.0s`).
  - Tier 3 (fallback if both fail or HTTP 401): direct iOS `GET https://translate.googleapis.com/translate_a/single?client=gtx&sl=...&tl=vi&dt=t&q=...` via `TaskGroup` so translation works even offline from home server.

---

### Task 5: Stream UI Overlays, Lobby Settings, Build & Verification

**Files:**
- Modify: `/home/tvlatui/namhung-ps4play-ios/Sources/UI/StreamView.swift:40-235`
- Modify: `/home/tvlatui/namhung-ps4play-ios/Sources/UI/PS4LobbyView.swift:295-310`

**Interfaces:**
- Consumes `session.translator` (`@ObservedObject var translator: GameTranslator` or via `session`) and `session.metalBox`.

- [ ] **Step 1: Add floating `SUB` & `DỊCH` buttons and overlays to `StreamView.swift`**
  - Add `@ObservedObject var translator: GameTranslator` (or pass `session.translator` directly into compact subviews `TranslateFloatingButtons`, `SubtitleOverlayView`, `ScreenTranslateOverlayView` so SwiftUI diffs only the overlay views at 60fps without redrawing the whole `StreamView`!).
  - Place `TranslateFloatingButtons` immediately to the right of `PSFloatingButton` at top-left:
    - `SUB` chamfered pill (`captions.bubble.fill`): Cyan glow when `translator.isLiveSubEnabled`, subtle translucent when off.
    - `DỊCH` chamfered pill (`text.viewfinder` or `ProgressView` while `isScanningScreen`): Amber glow when `!translator.screenOverlays.isEmpty`.
  - Render `SubtitleOverlayView` above `TouchOverlayView` with `.allowsHitTesting(false)`, positioned at bottom (`padding(.bottom, session.showTouchOverlay ? 74 : 18)`) or top when `subtitleRegion == .top`, respecting `subtitleFontSize` (`14/17/21pt`) and `showOriginalText`.
  - Render `ScreenTranslateOverlayView` inside `GeometryReader` when `!translator.screenOverlays.isEmpty`:
    - Transparent tap-catcher backdrop calling `translator.dismissScreenOverlay()`.
    - Positioned cards for each `TranslatedOverlayBlock` using `VideoFrameSnapshot.mapVisionRect` (`Color.black.opacity(0.86)`, `CyberTheme.yellow.opacity(0.65)` border, `.minimumScaleFactor(0.55)`).
    - Compact top-center control pill: `"🔍 Đã dịch \(count) vùng (\(engine)) • Chạm màn hình\(shortcutSuffix) để đóng"` + `"↻ Quét lại"` button.
  - Show `translator.statusToast` through existing `showNotice(...)`.

- [ ] **Step 2: Add `// VIỆT HÓA GAME TRỰC TUYẾN` settings card to `PS4LobbyView.swift`**
  - Add a `CyberPanelCard(accent: CyberTheme.cyan, cut: 15)` between Controller Config and Manual Key Config using existing `CyberSectionHeader`, `CyberDropdown`, and `CyberToggleRow` (100% theme-safe for Daylight Minimal & Cyberpunk Dark):
    - `NGÔN NGỮ GAME` (`sourceLanguage`)
    - `BỘ DỊCH` (`translationEngine`)
    - `VÙNG QUÉT PHỤ ĐỀ` (`subtitleRegion`)
    - `CỠ CHỮ PHỤ ĐỀ` (`subtitleFontSize`)
    - `PHÍM TẮT QUÉT TOÀN MÀN HÌNH` (`session.screenTranslateShortcut`)
    - `HIỆN KÈM DÒNG TIẾNG GỐC` (`showOriginalText`)

- [ ] **Step 3: Audit theme compliance, commit & push `tvlatui/NamHungPS4Play` v3.4.0, monitor GitHub Actions & sync SideStore IPA**
  - Run `grep` check on modified Swift files to confirm zero hardcoded dark-only `colorScheme` or light-breaking colors in `PS4LobbyView.swift`.
  - Commit spec + plan + Swift implementation in `/home/tvlatui/namhung-ps4play-ios` and `git push origin main`.
  - Poll GitHub Actions workflow on `tvlatui/NamHungPS4Play` until build completes `success`, then trigger SideStore proxy sync on `https://home.namhung.site/api/ios-ps4play/source.json?sync=1` and verify `3.4.0` is live and ready for 1-tap SideStore update.
