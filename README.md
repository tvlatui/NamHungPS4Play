# Nam Hùng PS4 Play — Native iOS App (IPA)

Ứng dụng PS4 Pro Remote Play thuần iOS (SwiftUI + VideoToolbox + Metal 120Hz CAS Sharpening + Apple Opus + `GCController` + `CoreHaptics`) tối ưu riêng cho **iPhone 14 Pro Max** và tay cầm **Flydigi Vader 4 Pro**.

## Tính năng chính
- **1080p @ 60fps lên tới 30–50 Mbps** trực tiếp từ PS4 Pro qua lõi C `libchiaki` (độ trễ ~15ms, không cần PSN).
- **Giải mã phần cứng VideoToolbox + Shader Metal CAS Sharpening** giúp 1080p siêu sắc nét trên màn OLED 2796×1290 của 14 Pro Max; hỗ trợ chuyển nhanh 3 chế độ hiển thị (*16:9 Chuẩn*, *Zoom nhẹ*, *Tràn viền 14 Pro Max*).
- **Hỗ trợ đầy đủ Flydigi Vader 4 Pro** (chế độ Bluetooth Xbox/iOS) + **Rung 2 mô-tơ (CoreHaptics)** + tự map `View` = Touchpad, `View + Menu` = nút PS, `View + D-Pad Trái/Phải` = nửa trái/phải Touchpad cho game PS1.
- **Nhập khóa 1 chạm từ Server Ubuntu:** bấm **⬇️ Nhập khóa từ Server** (khi cùng Wi-Fi) để tự lấy IP PS4 (`<IP_PS4>`) và khóa Remote Play offline từ `http://<IP_SERVER>:8096/api/export-ios-profile`.

## Cách tự động build file `.ipa` (miễn phí bằng GitHub Actions, không cần máy Mac)
1. Tạo 1 repository GitHub mới (có thể để **Private**).
2. Đẩy toàn bộ thư mục `/home/tvlatui/namhung-ps4play-ios` lên GitHub:
   ```bash
   cd /home/tvlatui/namhung-ps4play-ios
   git init && git add . && git commit -m "Initial NamHungPS4Play iOS app"
   git branch -M main
   git remote add origin https://github.com/<USERNAME>/<REPO>.git
   git push -u origin main
   ```
3. Mở tab **Actions** trên GitHub → chờ workflow **`Build NamHungPS4Play iOS IPA`** chạy xong (~5 phút) → tải mục **`NamHungPS4Play-iOS-IPA`** giải nén ra file **`NamHungPS4Play.ipa`**.
4. Sideload **`NamHungPS4Play.ipa`** lên iPhone 14 Pro Max bằng **SideStore / AltStore / Sideloadly** (ký lại mỗi 7 ngày).
