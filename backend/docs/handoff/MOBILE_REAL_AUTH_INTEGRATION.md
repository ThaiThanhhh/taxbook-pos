# Mobile với Auth Backend thật

Các commit Auth `b3166d6` và `5ca0a21` đã có trong PR #92. Backend hiện hành dùng `POST /auth/login` để kiểm PIN và trả challenge. `POST /auth/otp/verify` nhận challenge cùng Firebase ID token. Đăng ký dùng `/auth/register/start` rồi `/auth/register`. Máy Thành báo đang dùng một checkout cũ gọi `/auth/otp/request`, và file cấu hình LAN của máy Thành vẫn bật Fake Auth và Fake Sync. Cần chuyển sang source có Login Coordinator và Firebase SDK trước khi chạy app với Auth thật.

## Chạy app Android debug qua Wi-Fi

Trong bản cũ, nếu còn vào được app, chọn **Đăng xuất** trước khi đổi cấu hình. Bản integration tự xóa riêng credential `fake-access-*` hoặc `fake-refresh-*` còn lưu khi dùng Auth thật. Giữ nguyên dữ liệu app, database và offline queue. Những đơn của tài khoản trước tiếp tục thuộc tài khoản đó.

Từ thư mục `mobile`, tạo file local rồi điền `API_BASE_URL` với địa chỉ của Bảo, gồm `/api/v1`:

```powershell
Copy-Item config/env/integration.example.json config/env/integration.local.json
```

Giữ `ENABLE_FAKE_AUTH=false` và `ENABLE_FAKE_SYNC=false`. `PAUSE_OFFLINE_REPLAY=true` tạm dừng worker trong build dev này vì checkout hiện tại gửi `/v1/orders`, còn Backend cung cấp hợp đồng `/sync/sales` khác. Hàng đợi được giữ để đồng bộ sau khi hai hợp đồng khớp nhau. `ENABLE_TAX_DEMO_REMINDERS=true` hiển thị lịch nhắc sandbox có nhãn thử nghiệm. Các file `*.local.json` đã được gitignore.

Khi có Firebase test, đặt `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID` và `FIREBASE_PROJECT_ID` trong `config/env/firebase.local.json` riêng. Full restart để Flutter đọc lại dart-define:

```powershell
flutter pub get
dart run build_runner build
flutter run --debug --dart-define-from-file=config/env/integration.local.json --dart-define-from-file=config/env/firebase.local.json
```

Backend cần `AUTH_PIN_PEPPER`, `FIREBASE_PROJECT_ID` cùng project và Application Default Credentials hợp lệ cho Firebase test. Dùng số điện thoại và OTP test được cấu hình trong Firebase, tránh SMS thật. Verifier LAN hiện hành từ chối Firebase Auth Emulator. Đăng ký mới tạo household riêng. Hộ `report-house-a` chỉ có chủ hộ fixture đang vô hiệu hóa, nên tài khoản đăng nhập thật cần fixture hoặc membership được nhóm cấp sau khi có Firebase test.

## Thử ngay qua Flutter API client

Khi chưa có Firebase test, dùng JWT OWNER do script demo phát ngay trước buổi thử. JWT có hạn 15 phút. Test harness chỉ dùng token trong bộ nhớ và đi qua cùng `ApiClient`, `AuthInterceptor` và `AssistantRepository` của app. JWT này dùng để gọi API, không dùng được ở màn Login và không có refresh token.

```powershell
# Chạy từ mobile, dùng JWT mới nhận riêng và ảnh tổng hợp để thử OCR.
$env:TAXBOOK_UAT_OWNER_JWT = [Net.NetworkCredential]::new('', (Read-Host 'JWT demo OWNER' -AsSecureString)).Password
$env:TAXBOOK_UAT_BASE_URL = Read-Host 'Backend API base URL'
$env:TAXBOOK_UAT_OCR_IMAGE = Read-Host 'Đường dẫn ảnh OCR thử nghiệm'
flutter test --no-pub test/features/assistant/live_gateway_test.dart
Remove-Item Env:TAXBOOK_UAT_OWNER_JWT
```

Ở chế độ Auth thật, Mobile báo lỗi API cho người dùng và không sinh câu trả lời fallback. Deadline Mobile cho Gateway có đủ thời gian để nhận lỗi từ deadline 15 giây của Ask và 20 giây của OCR.

## Kiểm chứng

- Auth HTTP và Registration HTTP đều đạt 13/13 trên PostgreSQL test với verifier fixture, gồm PIN, OTP challenge, JWT, refresh rotation và từ chối replay.
- Cả năm route Auth đang chạy trên LAN trả 422 đối với payload thiếu. Gateway từ chối JWT giả và hết hạn bằng 401. Ledger trả 200 với JWT OWNER hợp lệ.
- Ca Flutter chạy với JWT OWNER trên hai máy đã đọc Ledger, lợi nhuận, kỳ thuế và lịch nhắc, gọi đủ sáu câu hỏi, tải ảnh OCR và nhận 401 khi thay bằng token fake.
- PR #97 có bằng chứng UAT-14 và CI xanh ở cùng head đã review. Còn lỗi tổng Reports khi 404, số đơn bị mặc định, ngân sách thời gian, cộng lũy kế giữa kỳ chồng lấn và provenance của nhắc hạn sandbox. Xem [handoff Gateway](UAT_14_AI_GATEWAY.md).
