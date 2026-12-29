# ĐT13 POS — mobile (Flutter)

App bán hàng và tính thuế cho hộ kinh doanh, offline-first. Android + iOS.

| Thành phần | Lựa chọn |
|---|---|
| Flutter / Dart | Flutter 3.50.4 / Dart 3.14.4 (`sdk: ^3.12.0`); matches `.github/workflows/mobile.yml` |
| State | `flutter_riverpod` 3 + `riverpod_annotation`/`riverpod_generator` |
| Routing | `go_router` |
| Network | `dio` (`lib/core/network/api_client.dart`) |
| Token | `flutter_secure_storage` 11.2.0; rủi ro: plugin native, cần thử trên máy thật |
| Lint | `flutter_lints` + rule nghiêm hơn trong `analysis_options.yaml` |
| UI | Material 3, font Be Vietnam Pro (offline), token trong `lib/core/theme/` |

## Cài đặt lần đầu

```bash
cd mobile
flutter pub get
dart run build_runner build -d     # sinh *.g.dart (không commit, trừ lib/core/db/app_database.g.dart)
```

Khi đang code provider: `dart run build_runner watch -d`.

## Chạy

Môi trường chọn bằng `--dart-define-from-file` (các file trong `config/env/`):

```bash
flutter run --dart-define-from-file=config/env/dev.json
flutter run --dart-define-from-file=config/env/staging.json
flutter run --release --dart-define-from-file=config/env/prod.json
```

Chạy Firebase Phone Auth thật trên Android dev cần cấu hình Firebase client của
project qua `--dart-define` (không commit giá trị project):

```bash
flutter run --dart-define-from-file=config/env/dev.json \
  --dart-define=ENABLE_FAKE_AUTH=false \
  --dart-define=FIREBASE_API_KEY=<api-key> \
  --dart-define=FIREBASE_APP_ID=<android-app-id> \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=<sender-id> \
  --dart-define=FIREBASE_PROJECT_ID=<project-id>
```

Thiếu một trong bốn define bắt buộc sẽ báo lỗi rõ ràng khi bật Firebase Auth.
Chế độ demo `ENABLE_FAKE_AUTH=true` không khởi tạo Firebase và không gửi SMS.

- `dev.json` trỏ tới `http://10.0.2.2:3000/api/v1` (localhost của máy host, nhìn từ Android emulator).
  iOS simulator hoặc máy thật: sửa thành `http://localhost:3000/api/v1` hoặc IP LAN của máy chạy backend.
  Mock Prism (`docker compose up mock`) chạy ở cổng `4010`.
- HTTP cleartext chỉ được bật ở bản debug Android (`android/app/src/debug/AndroidManifest.xml`)
  và cho mạng local trên iOS (`NSAllowsLocalNetworking`).
- Không ghi secret vào `config/env/*.json`; các file này được commit.

## F04 — phiên đăng nhập local

- Giữ interface `TokenStorage`; provider production dùng `SecureTokenStorage` với
  `flutter_secure_storage` **11.2.0** (khóa phiên bản). `build_runner` vẫn 2.16.2.
- Rủi ro: plugin native Keystore/Keychain, cần rebuild và kiểm trên thiết bị thật;
  unit/widget test chỉ kiểm adapter bằng mock, không chứng minh mã hóa native.
- Splash chờ đọc token xong mới mở `/sales` hoặc `/login`; lỗi kho khóa ở lại
  Splash với nút Thử lại. Android dùng `resetOnError: false`, không tự xóa kho.
- Dev/staging: đúng 6 chữ số ASCII mới lưu `dev-token`; đây không phải OTP thật.
  Prod không lưu token và hiện “Chưa nối máy chủ”. Chưa gọi API xác thực.
- Đăng xuất chờ xóa đúng key access token rồi về `/login`, không gọi DB/xóa orders.
- Android hiện minSdk 24. Backup rules chỉ loại hai shared preferences của plugin,
  không thay chính sách backup DB. iOS cần kiểm Keychain/signing trên macOS trước phát hành.

Thử Android thật sau khi `flutter pub get` (dừng/chạy lại app, không chỉ hot reload):
1. Dev hoặc staging: nhập `12345`, bấm đăng nhập → vẫn `/login`.
2. Nhập `123456` → `/sales`; force-stop rồi mở lại → qua Splash đến `/sales`,
   không xuất hiện `/login`.
3. Mở `/settings`, Đăng xuất → `/login`; mở lại vẫn `/login`; dữ liệu đơn còn nguyên.
4. Prod trên dữ liệu sạch: bấm đăng nhập → hiện “Chưa nối máy chủ”, không ghi token.

## Thử 5 đơn offline

1. Trên Android thật, chạy debug bằng `dev.json` (`ENABLE_FAKE_SYNC=true`) và đăng nhập bằng `123456`. Dùng dữ liệu thử riêng; đơn gửi bằng fake không được gửi lại lên server.
2. Bật chế độ máy bay, tắt Wi-Fi nếu máy vẫn bật. Vào Bán hàng và kiểm tra banner mất mạng.
3. Bán và thu tiền 5 đơn, ghi lại 5 số phiếu. Banner vẫn báo mất mạng; trong DB có thêm 5 đơn và 5 dòng outbox `pending`.
4. Buộc dừng app trong Cài đặt Android (không xóa dữ liệu). Mở lại khi vẫn offline, kiểm tra 5 dòng đó vẫn `pending`.
5. Tắt chế độ máy bay, nối Wi-Fi/4G rồi quay lại Bán hàng; chờ banner hiện “Đã gửi hết” nếu không có đơn khác đang chờ.
6. Mở lại app và đối soát DB: đúng 5 số phiếu, 5 dòng outbox tương ứng chuyển sang `done`, mỗi dòng một key riêng, không thêm dòng mới. Có thể lấy `dt13_pos.sqlite` bằng Device Explorer trên bản debug. Fake không kiểm được số tạo trên P2.

## Design system

Font Be Vietnam Pro (OFL) nằm trong `assets/fonts/` — xem `assets/fonts/README.md`
nếu cần tải lại. Không dùng `google_fonts`.

Màn kiểm tra widget: chạy debug rồi mở `/design-gallery`
(có link "Thư viện giao diện" trên các màn placeholder). Route này không có trong bản release.

## Kiểm tra trước khi mở PR

```bash
dart format --set-exit-if-changed lib test
flutter analyze
flutter test
```

Build:

```bash
flutter build apk --dart-define-from-file=config/env/staging.json
flutter build ipa --dart-define-from-file=config/env/prod.json   # cần macOS + Xcode
```

## Cấu trúc

```
lib/
  main.dart            # đọc AppEnv, khởi tạo ProviderScope
  app.dart             # MaterialApp.router
  core/                # Gia Bảo (db, network, router, constants, utils) · Mai Trinh (theme)
    constants/         # AppEnv (flavor, baseUrl), AppConstants
    db/                # LocalDatabase + AppDatabase drift (schema v1, F01)
    network/           # ApiClient, AuthInterceptor, TokenStorage, providers
    router/            # AppRoutes, appRouterProvider, PlaceholderScaffold
    theme/             # AppTheme
    utils/             # AppLogger (thay cho print)
  features/
    auth/              # /splash, /login
    sales/             # /sales, /history       — Gia Bảo
    payment/           # /payment               — Gia Bảo
    sync/              # hàng đợi sync offline  — Gia Bảo
    settings/          # /settings
    ledger/            # Mai Trinh (đang trống)
    reports/           # Mai Trinh (đang trống)
```

Mỗi feature chia `data/` (DTO, datasource, repository impl) → `domain/` (entity,
interface repository, Dart thuần) → `presentation/` (screen, widget, provider UI).
Feature không import trực tiếp lẫn nhau; dùng chung thì đưa vào `core/`.

Thêm màn mới: thêm hằng số vào `AppRoutes`, thêm `GoRoute` trong
`core/router/app_router.dart`. Các test trong `test/app_smoke_test.dart` kiểm tra
mọi route trong `AppRoutes` đều đã được khai báo.

Auth golden PNGs were regenerated on the pinned Linux CI runner with Flutter 3.50.4
using the app's `AppTheme`, BeVietnamPro and the pinned Material Icons font asset in
`assets/fonts`; the font's
Attribution 4.0 license is included beside it (Material Icons by Google). The login
harness disables the debug banner to match `Dt13App`. They are **proposed baselines**
derived from the current UI code, not visual approval from the Mobile owners. CI does not auto-update golden files:
the base and proposal suites compare their renders against these same tracked proposals
so visual changes remain visible.
