# Mobile với Auth Backend thật

Các commit Auth `b3166d6` và `5ca0a21` đã có trong PR #92. Backend hiện hành dùng `POST /auth/login` để kiểm PIN và trả challenge. `POST /auth/otp/verify` nhận challenge cùng Firebase ID token. Đăng ký dùng `/auth/register/start` rồi `/auth/register`. Máy Thành báo đang dùng một checkout cũ gọi `/auth/otp/request`, và file cấu hình LAN của máy Thành vẫn bật Fake Auth và Fake Sync. Cần chuyển sang source có Login Coordinator và Firebase SDK trước khi chạy app với Auth thật.

## Chạy Android trên sandbox 6A

Dùng PostgreSQL riêng `taxbook_sales_test`, Backend NestJS chỉ lắng nghe
loopback và `REPORTS_MODE=DEMO`. Trên Android Emulator, cấu hình Mobile
với `API_BASE_URL=http://10.0.2.2:3000/api/v1`. Nếu dùng `adb reverse`,
chọn `http://127.0.0.1:3000/api/v1` và chuyển tiếp cùng cổng Backend.

Trong `mobile/config/env/integration.local.json` đặt:

```json
{
  "API_BASE_URL": "http://10.0.2.2:3000/api/v1",
  "FLAVOR": "dev",
  "ENABLE_FAKE_AUTH": "false",
  "ENABLE_FAKE_SYNC": "false",
  "PAUSE_OFFLINE_REPLAY": "true",
  "ENABLE_BACKEND_CATALOG_READ": "true",
  "ENABLE_BACKEND_CATALOG_WRITE": "true",
  "ENABLE_BACKEND_SALES_SYNC": "true"
}
```

Ở 6A, `PAUSE_OFFLINE_REPLAY=true` chặn worker cũ và là điều kiện bật
Catalog Write trong sandbox. Khi ba cờ Catalog Read, Catalog Write và
Sales Sync cùng bật, app chạy worker Sales theo scope tài khoản và hộ,
gửi `POST /sync/sales`. Giữ `device_id`, `client_op_id` và payload
gốc khi retry. Giữ Backend `SALES_POSTING_V2` tắt cho client 6A mặc
định. Nếu chuyển từ build fake, đăng xuất trước khi đổi cấu hình. App
loại credential fake cũ và giữ queue theo scope gốc.

Quang Dũng phụ trách cấu hình Firebase test. Cần Android app options
`FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`
và `FIREBASE_PROJECT_ID` trong `config/env/firebase.local.json`. Backend
cần cùng `FIREBASE_PROJECT_ID`, quyền ADC trên project test và một
`AUTH_PIN_PEPPER` sandbox riêng gồm 32 byte dạng hex. Có thể tạo pepper
cục bộ và giữ cố định trong suốt lượt chạy. Dùng số điện thoại giả định
`+84` và OTP được đăng ký trong Firebase test, ưu tiên hai số để kiểm
cách ly hộ. Cấp ADC và dữ liệu test qua kênh riêng của nhóm.

```powershell
flutter pub get
dart run build_runner build
flutter run --debug --dart-define-from-file=config/env/integration.local.json --dart-define-from-file=config/env/firebase.local.json
```

Verifier hiện hành từ chối `FIREBASE_AUTH_EMULATOR_HOST`. Android
Emulator có thể chạy app kết nối project Firebase test đã cấp. Để dùng
Firebase Auth Emulator cần cấu hình SDK trỏ vào emulator và verifier
riêng cho môi trường test được cách ly. Xem
[Firebase Auth Emulator](https://firebase.google.com/docs/emulator-suite/connect_auth).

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
