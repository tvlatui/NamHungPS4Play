# Design: Việt Hóa Game Trực Tuyến (Live Game Translation) cho HUNG NEXUS (PS4 Remote Play)

**Date:** 2026-12-11  
**Target Repositories:**
- iOS App: `/home/tvlatui/namhung-ps4play-ios` (`HUNG NEXUS`, SwiftUI + Metal + VideoToolbox + Apple Vision)
- Backend Server: `/home/tvlatui/namhung-home` (`server.js`, Node 22 + Gemini Flash Lite + Google Translate fallback)

---

## 1. Intent & Why

Người dùng đã stream PS4 Pro lên iPhone (14 Pro Max) mượt mà ở 1080p 60fps bằng **HUNG NEXUS**, và muốn chơi các tựa game tiếng Anh/ngoại ngữ (Diablo III, Elden Ring, God of War, Hogwarts Legacy, v.v.) hiểu ngay nội dung bằng tiếng Việt mà không phải dừng game rút máy khác quét Google Lens.

Ba loại nội dung ưu tiên cần dịch khi chơi:
1. **Phụ đề nói chuyện (Subtitles)** — chạy liên tục ở cạnh dưới màn hình.
2. **Lời thoại nhân vật (Character Dialogue)** — xuất hiện theo từng câu trong cutscene hoặc hội thoại NPC.
3. **Bảng nhiệm vụ & hướng dẫn (Quest Log / Tutorial Popups)** — khung chữ nhiều đoạn xuất hiện ở giữa hoặc góc trên/trái/phải màn hình.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- **Không ảnh hưởng 60fps Remote Play:** OCR chạy bất đồng bộ trên hàng đợi nền từ `CVPixelBuffer` có sẵn trong `VideoMetalRenderer` (zero screenshot, không block Main Thread hay Metal render loop).
- **2 chế độ Hybrid bổ trợ nhau:**
  1. **`SUB` (Phụ đề trực tiếp tự động):** Bật/tắt 1 chạm, tự quét vùng thoại/phụ đề (~2 lần/giây), chỉ gọi dịch khi văn bản thay đổi thực sự, hiện dải phụ đề tiếng Việt sắc nét, không chặn cảm ứng điều khiển.
  2. **`DỊCH` (Quét bảng toàn màn hình 1 chạm):** Quét toàn bộ khung hình hiện tại bằng Apple Vision, gom nhóm các dòng gần nhau thành từng khung đoạn văn và dán lớp tiếng Việt **đè đúng vị trí hình học của từng khung chữ gốc** trên màn hình (tự kh khớp chính xác cả 3 chế độ tỉ lệ `fit` / `zoom` / `fill`).
- **Dịch văn phong game tự nhiên + tốc độ nhanh (~0.7s):** Dùng `POST /api/ps4/translate` trên server `namhung-home` (tận dụng khóa **Gemini Flash Lite** sẵn có + tự lấy tên game PS4 đang chạy để dịch đúng thuật ngữ RPG) kết hợp **cache 2 tầng** (trên iPhone + trên Server) để các câu/nhãn lặp lại dịch trong **0ms**.
- **Không bao giờ "chết" dịch:** Nếu Gemini lỗi/hết quota → Server tự dự phòng sang Google Translate. Nếu Server không gọi được (mất PIN/restart) → App iOS tự dự phòng gọi thẳng Google Translate.
- **Điều khiển rảnh tay với tay cầm Vader 4 Pro:** Hỗ trợ phím tắt tay cầm tùy chọn (mặc định `L1 + Options`, có thể đổi/tắt trong Lobby) để kích hoạt/đóng `DỊCH` toàn màn hình mà không đụng nút chiến đấu hay nút giữ `Share` (GoldHEN Cheat Menu).

### Non-Goals
- Không dịch giọng nói âm thanh (Speech-to-Text / Audio Dubbing) trong phạm vi này — chỉ dịch văn bản hiển thị trên hình ảnh game.
- Không sửa file game / tạo patch Việt hóa fPKG trên PS4.
- Không tích hợp OCR vào web browser `namhung-ps4play`; chỉ tích hợp vào app iOS native **HUNG NEXUS**.

### Anti-Goals (Thất bại dù code chạy được)
- Làm tụt FPS, giật hình, hoặc tăng độ trễ đầu vào tay cầm khi bật `SUB`.
- Nhảy chữ dịch loạn xạ vào số damage / tên quái / thanh máu lúc đánh nhau.
- Lớp phụ đề hoặc nút dịch chặn chạm vào nút ảo `TouchOverlayView` hoặc che khuất tầm nhìn trung tâm khi đang đánh nhau.
- Gửi ảnh nén nặng lên AI liên tục gây trễ 3–4 giây và đốt hết quota Gemini.
- Phím tắt tay cầm đụng vào nút PS (`Hold Select`), nút Touchpad (`View`), GoldHEN Cheat Menu (`Hold Share`), hoặc tổ hợp chiêu cuối (`L3 + R3`).

---

## 3. Approaches Considered

| Phương án | Cơ chế | Đánh đổi | Kết luận |
|---|---|---|---|
| **Cách 1 — Hybrid 2 chế độ (Apple Vision OCR + Server Gemini/Google)** | `SUB` tự động bám vùng phụ đề + `DỊCH` bấm 1 chạm dán đè toàn màn hình đúng vị trí từng khung chữ | Cần bấm 1 nhịp khi mở bảng hướng dẫn ở giữa/góc màn hình; đổi lại lúc đánh nhau màn hình cực sạch, tốc độ ~0.7s, siêu tiết kiệm quota | **ĐƯỢC CHỌN (User đã chốt)** |
| Cách 2 — Full-screen Auto Overlay liên tục | Tự quét & dán đè toàn màn hình mỗi 1–1.5s | Bắt nhầm số damage/tên đồ rơi trong Diablo III gây rối mắt & đốt quota AI | Loại |
| Cách 3 — Gửi ảnh khung hình trực tiếp lên Gemini Vision | Không dùng OCR trên máy, gửi JPEG lên AI đọc & dịch | Trễ 2–4 giây/lần, không theo kịp phụ đề nói chuyện và tốn gấp ~10x token | Loại |

---

## 4. Constraints
- **iOS Deployment Target:** `iOS 16.0+` (`project.yml`, Xcode `15.4` / GitHub Actions `macos-15` + `xcodegen`). Không dùng API độc quyền iOS 18 (như SwiftUI `Translation.framework`) làm đường chính; dùng **`Vision.framework`** (có sẵn từ iOS 13+).
- **Auth & Network:** `POST /api/ps4/translate` nằm sau `isRequestAuthorized(req)` trong `namhung-home/server.js` (tự động mở cho mạng LAN `192.168.1.x` / Tailscale và cookie PIN từ `HTTPCookieStorage.shared` trên `https://home.namhung.site`), tuyệt đối không lộ khóa Gemini ra client.
- **Theme Compliance:** Mọi thành phần cài đặt mới trong `PS4LobbyView.swift` dùng semantic tokens `CyberTheme.*` (tự động tương thích cả **Daylight Minimal** và **Cyberpunk Dark** như phần còn lại của app). Lớp phủ trên màn hình stream (`StreamView.swift`) nằm trên nền video game tối nên dùng hộp kính mờ tối (`Color.black.opacity(0.78)` + chữ trắng/vàng nhạt độ tương phản cao, chuẩn phụ đề điện ảnh).
- **Bảo toàn dữ liệu:** Không chạm tới `/home/tvlatui/namhung-pos/db/namhung.sqlite` (chỉ đọc qua `resolveActiveGeminiConfig()` có sẵn trong `namhung-home/server.js`).

---

## 5. Detailed Design

### 5.1. Backend: `POST /api/ps4/translate` (`/home/tvlatui/namhung-home/server.js`)

**Request JSON:**
```json
{
  "texts": ["Defeat the Skeleton King...", "Objective: Royal Crypts"],
  "sourceLang": "auto",
  "mode": "screen",
  "engine": "ai",
  "gameHint": "Diablo III"
}
```
- `texts`: mảng `1...24` chuỗi văn bản cần dịch (tổng giới hạn <= 6,000 ký tự).
- `sourceLang`: `"auto"` | `"en"` | `"ja"` | `"zh"` | `"ko"`.
- `mode`: `"subtitle"` (tối ưu câu thoại ngắn, tự nhiên) | `"screen"` (tối ưu bảng nhiệm vụ/hướng dẫn, giữ cấu trúc ngắn gọn vừa khung).
- `engine`: `"ai"` (Gemini Flash Lite → fallback Google Translate) | `"google"` (gọi thẳng Google Translate, không dùng quota Gemini).
- `gameHint`: tùy chọn; nếu trống, server gọi `ps4Service.getCachedRunningAppName()` (cache in-memory với cơ chế **stale-while-revalidate 60 giây** dùng 1 gói UDP DDP nhẹ `192.168.1.8:987` chạy nền, chỉ kích hoạt khi có request `/api/ps4/translate` và đồng thời cập nhật mỗi khi `/api/ps4/status` chạy — **không bao giờ chặn request dịch**).

**Bảo vệ Quota Gemini (Anti-Starvation cho Camera Frigate & POS):**
- Vì khóa Gemini được dùng chung cho phân tích Camera AI Frigate 24/7 và cảnh báo Kho ban đêm (hạn mức ~15 RPM / 1,000 RPD), `/api/ps4/translate` **áp đặt trần mềm riêng cho dịch game**: tối đa **6 RPM** (trong cửa sổ trượt 60 giây) và **300 RPD/ngày**.
- Nếu hệ thống có 2 khóa tách biệt (POS và Frigate), ưu tiên dùng khóa POS trước; nếu dùng chung khóa thì vẫn tuân thủ trần mềm 6 RPM / 300 RPD để luôn giữ tối thiểu 60–70% quota an toàn cho Camera AI & POS.
- Khi vượt trần mềm (ví dụ cảnh hội thoại chạy cực nhanh), server **chủ động chuyển mượt sang Google Translate** trước khi chạm ngưỡng `429` của Gemini (trả về `"engine": "google-guard"`), sau đó tự quay lại Gemini ngay khi hết cửa sổ 60 giây.

**Caching & Batching:**
- Server giữ **in-memory LRU cache** (tối đa `2,000` mục, key = `engine + '|' + sourceLang + '|' + normalizedText`).
- Tách những câu đã có trong cache trả về ngay; chỉ gửi những câu chưa có cache thành **1 request batch duy nhất** (đánh số JSON array `["...", "..."]` với `responseMimeType: "application/json"`) lên `gemini-flash-lite-latest` (timeout 4.5 giây).
- Nếu Gemini trả lỗi, timeout, parse sai số lượng phần tử, hoặc thiếu API key → tự động fallback sang `https://translate.googleapis.com/translate_a/single?client=gtx&sl=<src>&tl=vi&dt=t&q=...` (gộp bằng separator ít xuất hiện hoặc song song tối đa 6 câu) để đảm bảo **luôn trả về đúng số phần tử tương ứng `texts.length`**.

**Response JSON:**
```json
{
  "ok": true,
  "engine": "gemini",
  "game": "Diablo III: Reaper of Souls – Ultimate Evil Edition",
  "translations": ["Tiêu diệt Xương Vương...", "Mục tiêu: Hầm Mộ Hoàng Gia"],
  "cachedCount": 1,
  "ms": 680
}
```

---

### 5.2. iOS Video Frame Capture & Geometry Mapping (`VideoDecoderMetal.swift`)

1. Thêm hàm thread-safe trên `VideoMetalRenderer`:
   ```swift
   func snapshotLatestFrame() -> (pixelBuffer: CVPixelBuffer, width: Int, height: Int, scaleX: Float, scaleY: Float)?
   ```
   - Khóa `frameLock`, đọc `latestPixelBuffer` (ARC tự retain tham chiếu an toàn; VideoToolbox trả buffer mới cho mỗi frame nên giữ 1 frame ~40ms cho Vision đọc là hoàn toàn an toàn, không copy bộ nhớ CPU).
   - Lưu lại `lastScaleX`, `lastScaleY`, `lastVideoWidth`, `lastVideoHeight` trong `draw(in:)` để trả kèm trong `snapshotLatestFrame()`.
2. Công thức quy đổi tọa độ Apple Vision → SwiftUI View `(viewW, viewH)`:
   - Vision trả `boundingBox` chuẩn hóa `[0, 1]` gốc **dưới-trái** (`visionY = 0` ở đáy video).
   - Chuyển sang NDC của quad video:
     - `u0 = bbox.minX`, `u1 = bbox.maxX`
     - `vTop = 1.0 - bbox.maxY`, `vBot = 1.0 - bbox.minY` (tọa độ từ đỉnh video xuống đáy `[0, 1]`).
   - Áp dụng `scaleX`, `scaleY` giống hệt vertex shader `nh_vertex`:
     - Trên màn hình `viewSize`, vùng hiển thị video có kích thước `dispW = viewW * CGFloat(scaleX)`, `dispH = viewH * CGFloat(scaleY)`, lệch biên `offX = (viewW - dispW) * 0.5`, `offY = (viewH - dispH) * 0.5`.
     - Suy ra `CGRect` trên màn hình SwiftUI:
       ```swift
       x = offX + u0 * dispW
       y = offY + vTop * dispH
       w = (u1 - u0) * dispW
       h = (vBot - vTop) * dispH
       ```
   - Kết quả: Khớp **chính xác 100%** ở cả `16:9 Chuẩn`, `Zoom nhẹ`, và `Tràn viền 14 Pro Max`!

---

### 5.3. iOS Engine: `GameTranslator.swift` (`Sources/Engine/GameTranslator.swift`)

`@MainActor final class GameTranslator: ObservableObject` với cấu hình lưu bền trong `UserDefaults`:
- `isLiveSubEnabled: Bool` (trạng thái bật/tắt dịch phụ đề trực tiếp; reset về `false` khi ngắt kết nối stream).
- `isScanningScreen: Bool` (hiển thị trạng thái đang quét 1 chạm).
- `subtitleText: String` & `subtitleOriginal: String` (câu phụ đề đang hiển thị).
- `screenOverlays: [TranslatedOverlayBlock]` (mảng khối chữ phủ toàn màn hình: `id`, `normalizedRect`, `original`, `translated`, `scaleX`, `scaleY`).
- `lastEngineBadge: String` (`"AI"`, `"GG"`, `"CACHE"` — hiển thị tinh tế trên pill).
- `errorToast: String?`.

**Cài đặt người dùng (lưu `UserDefaults`, chỉnh được trong `PS4LobbyView`):**
- `sourceLanguage`: `.auto` (mặc định: `en-US`, `ja-JP`, `zh-Hans`, `ko-KR`), `.english` (`en-US` — nhanh & chính xác nhất cho game tiếng Anh), `.japanese`, `.chinese`.
- `subtitleRegion`: `.bottom` (mặc định: 30% đáy, bỏ lề 10% trái/phải), `.bottomWide` (42% đáy — hợp game hội thoại RPG giữa-dưới), `.top` (30% trên).
- `translationEngine`: `.ai` (mặc định: Gemini Flash Lite qua Server Nam Hùng + dự phòng Google), `.googleOnly` (Google Dịch nhanh, không tốn quota AI).
- `subtitleFontSize`: `.small` (`14pt`), `.medium` (`17pt` — mặc định), `.large` (`21pt`).
- `showOriginalText: Bool` (mặc định `false` — nếu bật sẽ hiện dòng chữ gốc mờ nhỏ phía trên dòng tiếng Việt).
- `screenScanShortcut`: `.l1Options` (mặc định), `.r1Options`, `.disabled`.

**Pipeline OCR & Gom nhóm khối chữ (chạy trên `DispatchQueue(label: "vn.namhung.ocr", qos: .userInitiated)`):**
1. **Live Subtitle Loop (`SUB`):**
   - Timer chu kỳ **550ms** (không chồng lặp nhờ cờ `ocrInFlight`).
   - Lấy `snapshotLatestFrame()`. Nếu không có frame → bỏ qua.
   - Chạy `VNRecognizeTextRequest` với `recognitionLevel = .fast` (hoặc `.accurate` khi không phải Latin như Nhật/Trung), `usesLanguageCorrection = true`, `regionOfInterest` tương ứng `subtitleRegion` (lưu ý tọa độ `regionOfInterest` của Vision gốc **dưới-trái**, nên đáy 30% là `CGRect(x: 0.08, y: 0.03, width: 0.84, height: 0.28)`).
   - Lọc nhiễu: bỏ chuỗi quá ngắn (< 3 ký tự chữ cái), chuỗi chỉ toàn số/ký hiệu (`HP 1240/1240`, `FPS`, `+450`), chuỗi có confidence `< 0.35`.
   - Sắp xếp các dòng theo thứ tự từ trên xuống dưới, nối thành đoạn phụ đề sạch.
   - **Chống dịch lặp thông minh:**
     - Chuẩn hóa chữ thường + bỏ dấu câu vụn.
     - Nếu giống >= **88%** (so sánh độ tương đồng ký tự / từ) với câu vừa dịch trước đó → **không gọi API**, chỉ giữ nguyên phụ đề hiện tại và gia hạn bộ đếm ẩn tự động (**4.0 giây** không thấy chữ thì fade-out phụ đề sạch màn hình).
     - Nếu rỗng liên tiếp 2 nhịp (~1.1s) sau khi chữ biến mất → bắt đầu đếm ngược fade-out nhanh (1.5s) để phụ đề biến mất mượt theo đúng cảnh game.
     - Kiểm tra on-device LRU cache (500 câu) → nếu trúng thì hiển thị ngay **0ms**!
     - Nếu là câu mới → gọi `translateBatch([text], mode: "subtitle")` với cơ chế hủy/bỏ qua kết quả cũ (request sequence ID `subSeq`) để không bao giờ câu cũ ghi đè câu mới!
2. **One-Tap Full-Screen Scan (`DỊCH`):**
   - Bấm nút `DỊCH` trên thanh trên cùng (hoặc bấm phím tắt tay cầm `L1 + Options`):
     - Nếu đang mở lớp phủ `screenOverlays` → **đóng lớp phủ ngay** (toggle tiện lợi 1 nút!).
     - Nếu đang đóng → lấy `snapshotLatestFrame()`, chạy `VNRecognizeTextRequest` với `recognitionLevel = .accurate` trên **toàn khung hình** (`regionOfInterest = CGRect(x: 0.01, y: 0.01, width: 0.98, height: 0.98)`).
   - **Thuật toán gom nhóm dòng thành hộp đoạn văn (`mergeObservationsIntoBlocks`):**
     - Sắp xếp các dòng nhận diện theo cột/đỉnh từ trên xuống dưới.
     - Hai dòng được gộp chung vào 1 khung nếu:
       - Khoảng cách dọc giữa đáy dòng trên và đỉnh dòng dưới `<= 1.45 × chiều cao dòng`, VÀ
       - Chiều ngang có vùng giao nhau (overlap >= 35%) hoặc lệch mép trái `<= 0.05` với độ rộng tương đương (giữ tách biệt cột trái / cột phải trong bảng nhiệm vụ RPG!).
     - Lọc bỏ block chỉ có số/ký tự rác, giữ tối đa **18 khối** ưu tiên theo diện tích & độ dài chữ.
   - Gửi **1 request batch duy nhất** chứa toàn bộ `N` khối lên server (`mode: "screen"`), nhận về `N` bản dịch tiếng Việt và hiển thị đồng loạt lên `ScreenTranslateOverlayView`.

**Fallback mạng 3 tầng (không bao giờ lỗi trắng):**
1. Thử `HubStore` active URL (`https://home.namhung.site/api/ps4/translate`, dùng `URLSession` với `HTTPCookieStorage.shared`, timeout `5.0s`).
2. Nếu lỗi mạng/DNS (chưa kết nối Internet nhưng cùng Wi-Fi LAN) → thử nhanh `http://192.168.1.21:8090/api/ps4/translate` (timeout `4.0s`).
3. Nếu cả 2 đều thất bại (hoặc server trả 401 chưa mở khóa PIN) → App gọi thẳng Google Translate (`https://translate.googleapis.com/translate_a/single?client=gtx&sl=...&tl=vi&dt=t&q=...`), vẫn giữ nguyên văn bản & tọa độ overlay!

---

### 5.4. iOS UI & Điều khiển (`StreamView.swift`, `GamepadManager.swift`, `PS4LobbyView.swift`)

1. **Nút nổi trên thanh trên cùng của `StreamView.swift`:**
   - Nằm ngay bên cạnh nút **`PS`** góc trên-trái (theo phong cách nút nổi đồng bộ `PSFloatingButton` / `DisconnectFloatingButton`, nhỏ gọn mờ khi HUD ẩn để không che game, sáng rõ khi HUD hiện hoặc khi đang kích hoạt):
     - **`SUB`** (biểu tượng `captions.bubble.fill` — màu Cyan sáng khi đang bật `LIVE SUB`, mờ khi tắt).
     - **`DỊCH`** (biểu tượng `text.viewfinder` — bấm 1 chạm quét toàn màn hình, quay nhẹ `ProgressView` lúc đang dịch ~0.7s, sáng vàng Amber khi đang phủ dịch).
   - Không cần chạm mở thanh HUD trước mới bấm được dịch — luôn bấm được 1 chạm tức thì!
2. **Lớp phủ Phụ đề (`SubtitleOverlayView`):**
   - Đặt ở đáy màn hình (`padding(.bottom, session.showTouchOverlay ? 72 : 18)` để không đè lên thanh nút `SHARE/TOUCHPAD/OPT` khi bật nút ảo!).
   - Nền đen mờ bán trong suốt `Color.black.opacity(0.76)`, viền mỏng `CyberTheme.cyan.opacity(0.35)`, bo góc gọn, bóng chữ nhẹ cho dễ đọc trên mọi nền sáng/tối của game.
   - `.allowsHitTesting(false)` tuyệt đối — mọi cú chạm/vuốt chơi game đi xuyên qua bình thường.
3. **Lớp phủ Dịch toàn màn hình (`ScreenTranslateOverlayView`):**
   - Khi `screenOverlays` không rỗng:
     - Hiển thị từng khung dịch tiếng Việt tại chính xác `CGRect` đã ánh xạ từ `scaleX/scaleY`, nền tối đậm `Color.black.opacity(0.86)` có viền mảnh `CyberTheme.yellow.opacity(0.65)`, chữ trắng sắc nét tự co cỡ chữ (`minimumScaleFactor(0.55)`) để vừa khít khung chữ gốc không bị tràn chèn lên khung kế bên.
     - Trên cùng chính giữa hiện 1 thanh nhỏ gọn: `🔍 Đã dịch N vùng (AI) • Chạm màn hình hoặc bấm L1+OPT để đóng` *(nhãn phím tắt hiển thị động theo cài đặt `screenScanShortcut`; nếu tắt phím tắt thì chỉ hiện `Chạm màn hình để đóng`)* + nút `↻ Quét lại`.
     - Chạm vào bất kỳ vùng trống nào trên màn hình, bấm lại nút `DỊCH`, hoặc bấm lại phím tắt tay cầm (`L1 + Options` / `R1 + Options`) → đóng lớp phủ ngay lập tức. *(Không bắt nút `◯` của tay cầm để tránh xung đột với thao tác quay lại/né đòn trong game.)*
4. **Phím tắt tay cầm (`GamepadManager.swift` + `RemotePlaySession.swift`):**
   - Thêm callback `onScreenTranslateShortcut: (() -> Void)?` trên `GamepadManager` với debounce `0.6s` (chỉ bắn 1 lần mỗi cú bấm tổ hợp).
   - Hỗ trợ `ScreenTranslateShortcut`:
     - `.l1Options` *(mặc định)*: bấm đồng thời `L1 + Options` → gọi `toggleScreenTranslate()`. (Trong lúc giữ tổ hợp này, suppress bit `options` trong 1 nhịp ngắn để game không bất ngờ bật/tắt menu pause!).
     - `.r1Options`: bấm đồng thời `R1 + Options`.
     - `.disabled`: tắt phím tắt tay cầm (chỉ dùng nút chạm trên màn hình).
5. **Cài đặt Việt hóa trong `PS4LobbyView.swift`:**
   - Thêm 1 thẻ `CyberPanelCard(accent: CyberTheme.cyan)` tiêu đề **`// VIỆT HÓA GAME TRỰC TUYẾN`** ngay dưới thẻ cấu hình stream/tay cầm, gồm các `CyberDropdown` và `CyberToggleRow` đồng bộ 100% với giao diện hiện có (tương thích cả Daylight Minimal & Cyberpunk Dark):
     - Ngôn ngữ game (`Tự động`, `Tiếng Anh (Nhanh nhất)`, `Tiếng Nhật`, `Tiếng Trung`)
     - Bộ dịch (`AI Game Gemini (Mượt + dự phòng Google)`, `Google Dịch (Siêu tiết kiệm)`)
     - Vùng quét phụ đề (`Cạnh dưới (30%)`, `Giữa-Dưới (42%)`, `Cạnh trên (30%)`)
     - Cỡ chữ phụ đề (`Nhỏ`, `Vừa`, `Lớn`)
     - Phím tắt quét toàn màn hình (`L1 + Options`, `R1 + Options`, `Tắt`)
     - Công tắc `HIỆN KÈM DÒNG TIẾNG GỐC`
6. **Version & Build (`project.yml`):**
   - Thêm `- sdk: Vision.framework` vào `dependencies` của target `NamHungPS4Play`.
   - Tăng `MARKETING_VERSION` lên `"3.4.0"` và đẩy lên `tvlatui/NamHungPS4Play` để GitHub Actions build `.ipa` + tự cập nhật SideStore `source.json` trên `home.namhung.site/api/ios-ps4play/`.

---

## 6. What's Left to the Builder
- Tinh chỉnh chi tiết ngưỡng gom nhóm dòng (`mergeObservationsIntoBlocks`), bộ lọc nhiễu OCR (chống các số HUD/FPS/damage), và padding/font scaling của các hộp overlay sao cho đẹp mắt trên màn hình ngang iPhone 14 Pro Max.
- Thiết kế prompt Gemini ngắn gọn nhất để tốc độ phản hồi luôn dưới ~1 giây và giữ nguyên tên riêng/chỉ số số học khi cần.
- Đảm bảo không rò rỉ bộ nhớ `CVPixelBuffer` và hủy sạch timer/task OCR khi `StreamView` đóng hoặc app xuống nền.
- Kiểm tra cú pháp Node 22 trên `namhung-home/server.js`, rebuild container `namhung-home`, và theo dõi GitHub Actions build `NamHungPS4Play` v3.4.0 đạt `success` + đồng bộ proxy `.ipa` trên `home.namhung.site`.
