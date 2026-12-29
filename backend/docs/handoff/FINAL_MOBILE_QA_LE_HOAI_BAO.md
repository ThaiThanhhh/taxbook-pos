# FINAL MOBILE INTEGRATION & QA — LÊ HOÀI BẢO

## Kiểm tra Android/Firebase tại Backend `e05c2a5`

Checkpoint Firebase/Sales của Quang Dũng `bfa6f66` và #58 `a7b0e16`
đã có trong #92. Flutter 3.50.4 thấy `emulator-5560` chạy Android 14
(API 34). Lượt Android E2E trên bản tích hợp vẫn **BLOCKED** do máy kiểm
thử thiếu bốn Firebase client options, quyền ADC cùng project test
và số/OTP test đã đăng ký. `AUTH_PIN_PEPPER` lấy từ cấu hình sandbox
cục bộ. Verifier hiện hành từ chối Auth Emulator và Flutter chưa nối
SDK vào Auth Emulator. Quang Dũng là đầu mối Firebase test.

Kiểm tra riêng trên PostgreSQL 17 cô lập: Auth HTTP 14/14 và đăng ký
HTTP 13/13 với verifier fixture, Sales/FR-08/Full Refund 5/5 và Tax
sandbox Q3/Q4 2/2. Verifier unit + Gateway 20/20. Flutter interceptor,
khôi phục phiên và Sales Sync 19/19 trên test runner. Kết quả thiết bị
6A.5.5 trước đây của Dũng giữ làm bằng chứng theo đúng checkpoint.
Xem [cấu hình sandbox và replay](MOBILE_REAL_AUTH_INTEGRATION.md).

## QA Sales–Mobile 6A

Flutter analyze đạt theo cờ CI. Bộ non-golden trên bản ghép #92 + 6A +
#103 đạt **1.040 PASS, 0 FAIL, 1 SKIP**.

Flutter Dio và SQLite gọi Backend thật. Catalog giữ stable ID và revision
1/2/3 qua thao tác ẩn bằng `is_active=false`. Replay tồn kho giữ một lần
nhập. Mất ACK của Sales rồi đóng/mở SQLite và retry giữ một đơn, một
payment, hai bút toán và một hóa đơn sandbox. Ledger ghi đúng ngày Việt
Nam. Dũng có bằng chứng Android tại 6A.5.5, còn lượt Android #92/#103
chờ cấu hình Firebase test trên máy hiện tại. 21 ảnh Golden baseline giữ
nguyên. Không suy ra nghiệm thu thiết bị từ Flutter runner.


## Hợp đồng Mobile sau BA vòng 2

- M-52 và xác nhận OCR nhận `tax_details` gồm mục đích kinh doanh, loại và số/ảnh chứng từ, nhóm chi phí và mã ngành tùy chọn. Backend ghi tác nhân/thời điểm và tự đánh giá. OCR có thể gửi `payment_method` lúc xác nhận.
- M-71 hiển thị `expense_review`, lý do từng phiếu bị loại, tổng chưa trừ và số phiếu thiếu thông tin. Khi chốt INCOME, người dùng bổ sung chứng từ hoặc chủ động gửi `acknowledge_excluded_expenses: true`. Kết quả thử luôn có `official: false`.
- M-61 dùng `other_inflow_vnd` và `other_outflow_vnd` cho Thẻ hoặc khoản chưa phân loại. Tổng Cashflow và CASH/BANK hiện hữu vẫn được trả.

Repository: [ThaiThanhhh/taxbook-pos](https://github.com/ThaiThanhhh/taxbook-pos)  
PR: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)  
Lịch sử các checkpoint CI được ghi bên dưới. Cập nhật nghiệm thu mới nhất nằm ở cuối file; CI gần nhất được kiểm tra gắn với HEAD `75386abe2e9754daf438d9e48208f64f2a14d05e` trước commit ảnh/tài liệu mới.
Nhánh: `codex/integration-ledger-tax-reports`

## Hợp đồng từ review BA

- M-52 giữ hành vi ghi thực chi. M-61 thêm `cash_inflow_vnd`, `cash_outflow_vnd`, `bank_inflow_vnd`, `bank_outflow_vnd`. Tổng `inflow_vnd`/`outflow_vnd` giữ nguyên và có thể bao gồm tiền thẻ hoặc lịch sử chưa phân loại.
- M-71 dùng `calculation.activity_lines` cho bản nháp, và `TaxPeriod.activity_lines` khi có xác nhận sandbox còn tươi. Đọc PIT toàn hộ từ `pit_ytd_vnd` trong kết quả tính. PIT theo ngành là `null` đối với `INCOME`.
- `GET /reminders` cung cấp nhắc hạn sandbox đã gộp theo kỳ và ngày đến hạn. M-54 vẫn cần chủ Mobile chuyển tab gợi ý sang đọc `suggested_ledger_id`.

## Trạng thái tích hợp hiện hành

| Nhánh | Bằng chứng và phần còn mở |
| --- | --- |
| Dũng · #58 `a7b0e16` | HEAD đã nằm trong lịch sử #92. Product/Inventory clients `30d9184`, onboarding `2803a6d` và Auth/Firebase đã có. Chưa thấy commit mới cho Flutter 6A.1–6A.4 sau khi fetch các nhánh. Tích hợp Catalog, nhập kho, Sales Sync, Invoice, Home và Reports khi có commit nguồn. Giữ Product `is_active=false` khi ngừng kinh doanh. |
| Gia Bảo · #103 `e0e2491` | Merge thử với #92 `5f92e6f` báo năm conflict ở `app.dart`, login controller, OTP page, register info controller/page. Cần giữ Auth challenge/Firebase ID token và semantics vô hiệu hóa sản phẩm khi cập nhật base. Chờ chủ Mobile duyệt 21 golden candidate. |
| Trinh · #101 `8681b31` | 40 test gốc PASS. Regression review FAIL khi CASH mất phản hồi, thử BANK_TRANSFER lỗi rồi gửi lại CASH với key mới. Backend replay an toàn khi Mobile gửi lại cùng key. |
| Trinh · #102 `451f65e` | 31 test Reports và 1 widget retry 404 PASS. Cả #101 và #102 có Flutter analyze exit 0 theo cấu hình CI. #102 đang có base #101. Merge #101 sau khi sửa, rồi đổi base #102 sang `main`, đọc lại diff và kiểm tra CI. |

Kết nối Flutter client tới NestJS/PostgreSQL sandbox đã dùng JWT hợp lệ để xác minh M-52/M-61. Tại lần kiểm tra bàn giao, ADB chưa có thiết bị và ổ đĩa khả dụng khoảng 2,9 GB, dưới dung lượng AVD QA đã yêu cầu. Android/Firebase E2E tiếp tục BLOCKED. Verifier trong sandbox không gửi SMS.

## Tóm tắt kết quả

Phần kiểm thử Flutter/Auth golden đã được cập nhật và đẩy lên PR hiện có. Có 21 ảnh golden Auth được theo dõi cùng test harness dùng theme/font của ứng dụng và Material Icons được đóng gói. Chúng là **baseline đề xuất**, chưa có xác nhận thiết kế từ chủ sở hữu Mobile.

Flutter 3.50.4 / Dart 3.14.4 đã chạy full suite local thành công trước đó (782 test). CI Linux gắn với code HEAD `b0e3cb2` hiện đã hoàn tất: 782/782 proposal và 777/777 base; Backend Ledger/Tax, Sales/Inventory và OpenAPI cũng thành công. HEAD hiện tại `27727df` chỉ thêm báo cáo này; workflow không chạy lại cho đường dẫn tài liệu ngoài bộ lọc.

Debug APK Android x86_64 đã build thành công và được lưu ngoài workspace tại:

`%TEMP%\taxbook-mobile-dev-debug.apk`

Emulator chưa chạy được: lần thử mới nhất báo thiếu khoảng 152 MB cho phân vùng dữ liệu AVD, dù đã giảm cấu hình userdata của AVD QA; emulator vẫn nạp cấu hình 6 GiB. APK chưa được cài hoặc mở. Vì vậy không tuyên bố đã chạy Mobile E2E thật hoặc đã tích hợp Flutter với Backend/PostgreSQL qua emulator.

## Phạm vi nguồn và đóng góp thành viên

Đã fetch các remote refs và rà soát nhánh tích hợp cùng source Mobile liên quan. Các thay đổi Mobile của Gia Bảo và Mai Trinh được kiểm tra đã hiện diện trong `origin/main` và được đưa vào nhánh PR #92 bằng merge checkpoint `60afd1a`; không cherry-pick lại hoặc ghi đè nhánh của hai thành viên.

- **Gia Bảo:** Auth/session, local database theo tài khoản, onboarding, POS/cart/payment và khung sync/offline.
- **Mai Trinh:** UI shell và các màn nghiệp vụ; các thay đổi liên quan cursor pagination, `Idempotency-Key`, thuế/đối soát/nhắc hạn theo nhánh đã kiểm tra.
- **Lê Hoài Bảo:** tích hợp nhánh mới nhất đã có trong main; cải thiện test harness Auth golden, pin Flutter trong workflow, đóng gói font icon có attribution, tạo Linux golden candidate workflow, thêm 21 ảnh candidate, so sánh base/proposal bằng cùng harness và ghi bằng chứng/giới hạn.

Đây là tổng hợp theo source/commit; không thay cho approval hoặc nghiệm thu của từng tác giả.

## Auth Golden Test

- Ban đầu Git history không có baseline PNG cho các đường dẫn Auth golden; `mobile/.gitignore` từng loại trừ thư mục golden.
- Đã giữ ngoại lệ theo dõi các PNG trong `test/features/auth/presentation/goldens/`; các failure diffs khác vẫn bị ignore.
- Harness dùng BeVietnamPro, `AppTheme.light()`, tắt debug banner và font Material Icons được bundle để tránh phụ thuộc vị trí Flutter SDK của runner.
- 21 PNG được render trên Linux bằng Flutter 3.50.4. Đây là **đề xuất**, không phải baseline đã duyệt. Cần chủ Mobile đối chiếu UI/UX trước khi đóng dấu nghiệm thu.
- Lần CI Linux trước trên HEAD `8e80f12`: 782/782 proposal, 777/777 base; analyze thành công.
- Lần CI mới trên HEAD `b0e3cb2`: Flutter base và proposal đang chạy, chưa có số test cuối. Job `auth-golden-candidates` hiển thị SKIPPED vì chỉ áp dụng cho `workflow_dispatch`; hai job full-suite PR vẫn chạy bình thường. Không bỏ qua full-suite.

## Kết quả kiểm thử có bằng chứng

| Hạng mục | Kết quả thực tế | Phạm vi / giới hạn |
|---|---|---|
| Flutter full suite local | PASS 782/782 tại lần chạy trên source Mobile hiện hành trước commit chỉ cập nhật handoff | Không phải emulator/E2E với Backend |
| Auth golden local | 23 test case trong bốn file đã PASS trước khi thay ảnh Windows bằng ảnh Linux | Kết quả cross-platform mới nhất là CI Linux |
| Flutter analyze local | Exit 0 với `--no-fatal-infos --no-fatal-warnings`; 146 chẩn đoán mức info, chủ yếu deprecation | Không khẳng định warning-free |
| Flutter CI trên `8e80f12` | PASS: base 777/777, proposal 782/782; analyze PASS | HEAD trước commit tài liệu cuối |
| Flutter CI trên `b0e3cb2` | PASS: base 777/777, proposal 782/782; analyze PASS trên cả hai | Commit `27727df` chỉ thay đổi tài liệu QA |
| Android debug APK | PASS build x86_64 | Chưa cài/chạy do AVD không boot |
| AVD `TaxBookPOS_QA` | BLOCKED: emulator báo cần 7,372.8 MB, khả dụng 7,220.52 MB | Không có thiết bị Android khả dụng theo `flutter devices` |
| Web demo `http://127.0.0.1:4317/#sales` | HTTP 200; HTML, CSS, JS và `/state?household=demo-a` đều 200; Chrome console không có lỗi | Demo sandbox, không đại diện Mobile E2E |
| Giao dịch demo 150.000 VND | Chrome đang hiển thị Tạp hóa Hoa Mai, GOODS_DISTRIBUTION, tiền mặt 0, chuyển khoản 150.000, đã ghi sổ; payload state báo revenue 150.000 và entry_count 1 | Đây là trạng thái sandbox đã có trong PostgreSQL demo; không tạo thêm giao dịch trong lượt xác minh này |
| Backend local cho Mobile | Không có listener ở cổng 3000 | `mobile/config/env/dev.json` bật Fake Auth và Fake Sync |

### GitHub Actions của HEAD hiện tại

- [CI/OpenAPI — run 51181958430](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51181958430): `kiem-thu` và `kiem-tra-openapi` SUCCESS.
- [Sales/Inventory — run 51181958443](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51181958443): SUCCESS.
- [Backend Ledger/Tax — run 51181958509](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51181958509): SUCCESS toàn job; npm ci, lint, build/test embedded PostgreSQL, PostgreSQL 16, production audit, migration rehearsal, demo lặp và benchmark đều thành công.
- [Mobile Flutter — run 51181958413](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51181958413): SUCCESS; full suite base 777/777, proposal 782/782; analyze thành công cả hai.

Không ghi các run đang chạy thành PASS.

## Mobile feature coverage

Repository có unit/widget test cho Auth/session, household/account DB, POS/cart, payment, sync/outbox retry, Ledger, Tax, Reports và export. Tập test này không chứng minh tất cả luồng tích hợp thật. Chưa thực hiện end-to-end trên thiết bị cho:

- Đăng nhập/đăng ký/OTP/refresh token tới Backend thật.
- Tạo giao dịch Mobile và xác nhận payload/row PostgreSQL xuyên ứng dụng.
- Cash/transfer/split payment, cancellation/refund qua Mobile với API thật.
- Offline retry sau khởi động lại và đối chiếu ngày ghi sổ.
- Household isolation qua phiên Auth thật.
- OCR, CSV reconciliation và export file từ UI Mobile.

Lý do chính: AVD không boot được và cấu hình dev hiện bật Fake Auth/Fake Sync; Backend Mobile URL `10.0.2.2:3000` không có server lắng nghe. Các test unit/widget hiện có vẫn hữu ích nhưng không thay thế các E2E trên.

## PR và commit

PR #92 vẫn OPEN, Draft, base `main`, mergeable; chưa có review approval được ghi nhận và không merge vào main.

Các commit tiếp tục trên nhánh sau checkpoint `60afd1a`, đều dùng Git author Lê Hoài Bảo:

| SHA | Nội dung |
|---|---|
| `ace3ad9` | Auth golden harness dùng theme/font ứng dụng |
| `1e8419c` | Ghi Flutter pin và trạng thái candidate |
| `c4332b3` | Làm mới lockfile tương thích |
| `01f79a7` | Android Gradle Plugin tương thích Flutter 3.50.4 |
| `7bc3b61` | Ghi bằng chứng tích hợp Mobile và giới hạn |
| `ddc6307` | Làm rõ ignore rule cho golden proposal |
| `5470af9` | Bundle Material Icons kèm attribution |
| `39c16ee` | Workflow tạo golden candidate trên Linux |
| `4b65b3a` | Thêm 21 PNG Linux-rendered candidate |
| `fdd3577` | Dùng cùng Auth harness khi so base/proposal |
| `8e80f12` | Ghi CI và giới hạn AVD |

## Cập nhật nghiệm thu mới nhất (2026-12-23)

Kết quả trên các checkpoint `8e80f12` và `b0e3cb2` ở trên là lịch sử. Các workflow PR cũng xanh trên HEAD `a05300726fb6db6bd3392608b462f95e8186ce11`: [Mobile 51187104293](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104293), [CI/OpenAPI 51187104138](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104138), [Sales/Inventory 51187104130](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104130), [Backend Ledger/Tax 51187104288](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104288). Mobile: base 777/777 và proposal 782/782, analyze pass. Đây là HEAD hiện hành đã kiểm tra; nếu tài liệu tiếp tục thay đổi, xác minh CI trên HEAD mới.

Trong browser demo thật, nút tạo giao dịch được bấm với Tạp hóa Hoa Mai, `GOODS_DISTRIBUTION`, 150.000 VND, 0 tiền mặt và 150.000 chuyển khoản. API trả HTTP 200, `duplicate=false`; sau reload giao dịch còn trong state PostgreSQL-backed. Gửi lại cùng request trả `duplicate=true`, doanh thu và entry count không đổi. Browser acceptance đạt 12/12 trên PostgreSQL test schemas. Ảnh nằm trong `backend/demo-web/screenshots/`, gồm `11-sales-150k-transfer.png`.

Kết quả này là web sandbox, không phải Mobile E2E. Giới hạn emulator, không có backend trên cổng 3000 và Fake Auth/Sync trong `mobile/config/env/dev.json` vẫn còn như phần trên. 21 ảnh Auth là candidate chờ chủ Mobile duyệt. PR #92 vẫn Draft; không có approval nào được suy diễn.

Xem [FINAL_TEST_REPORT.md](FINAL_TEST_REPORT.md) cho số liệu test, benchmark, audit và skip; xem [FINAL_ACCEPTANCE_LE_HOAI_BAO.md](FINAL_ACCEPTANCE_LE_HOAI_BAO.md) cho ma trận nghiệm thu.

## Auth golden acceptance

Đã kiểm tra trực quan đủ 21 PNG. CI checkpoint `3520188` xác nhận full suite base/proposal 777/782 pass. Owner đã xác nhận phone+PIN rồi OTP là đúng nghiệp vụ; không còn conflict nghiệp vụ PIN/OTP. Tuy nhiên 21 golden harness hiện dựng route legacy `/login/phone` và không chụp route mới `/auth/login` phone+PIN. Còn một API contract gap: Mobile `AuthApi` gọi OTP legacy (phone+raw OTP), Backend yêu cầu challenge + Firebase ID token; Mobile thiếu Firebase client package/config và sandbox verifier không gửi SMS. Bảng ảnh cùng dẫn chứng integration này nằm trong [FINAL_AUTH_GOLDEN_ACCEPTANCE.md](FINAL_AUTH_GOLDEN_ACCEPTANCE.md).
| `b0e3cb2` | Cập nhật FINAL_HANDOFF với kết quả mới nhất |

## Cần hỗ trợ / bước tiếp

1. **Gia Bảo hoặc chủ sở hữu Mobile:** duyệt trực quan 21 Auth golden proposal theo UI/UX đã thống nhất.
2. **Môi trường chạy:** giải phóng thêm dung lượng/điều chỉnh AVD để emulator có thể cấp userdata; hiện thiếu khoảng 152 MB theo log dù cấu hình AVD đã được hạ.
3. **Backend/Mobile integration:** chạy backend sandbox trên cổng 3000 với PostgreSQL test, sau đó chạy E2E thật; cấu hình hiện bật fake Auth/Sync nên cần môi trường test phù hợp.
4. **Tấn Tài:** review bằng chứng kiểm thử và PR theo quy trình; chưa có review nào được giả định.
5. Các run `51181958413` và `51181958509` đã hoàn tất SUCCESS trên code HEAD `b0e3cb2`. HEAD `27727df` chỉ thêm tài liệu QA nên không kích hoạt lại workflow theo path filters.

## Kết luận

Các sửa đổi harness, workflow và golden candidate đã được push; kiểm thử Flutter và CI trước đó có bằng chứng đạt. Web demo đang phản hồi HTTP 200 và trạng thái giao dịch sandbox 150.000 VND hiển thị khớp payload được đọc từ demo API.

Chưa thể nghiệm thu toàn bộ Mobile E2E: AVD không khởi động, không có Backend Mobile trên cổng 3000 và dev config dùng Fake Auth/Sync. Golden images chưa được chủ sở hữu Mobile xác nhận. Các workflow bắt buộc đã xanh trên code HEAD `b0e3cb2`; HEAD `27727df` chỉ thêm báo cáo và không làm thay đổi source/test/workflow.


## Cập nhật self-acceptance V3 — xác minh HEAD `dfee97c` (23/12/2026)

**GitHub:** PR #92 mở, Draft, base `main`, mergeable; chưa có review decision. Không merge vào main.

**Auth:** chủ sản phẩm xác nhận quy trình đăng ký bằng điện thoại → OTP xác minh → đặt PIN → đăng nhập bằng PIN; quên PIN/đổi số cần OTP. Đã đối chiếu Mobile `LoginCoordinator`/`RegistrationCoordinator` và Backend Auth challenge/Firebase proof, PIN endpoint, household onboarding và refresh rotation. Tích hợp hai commit của Quang Dũng `b3166d6` và `5ca0a21` bằng merge commit `4aeec2e`, không sửa PR #58 (vẫn Draft). Firebase-enabled client chỉ chạy Android dev; không có Firebase test configuration để xác nhận OTP SMS E2E và không gửi SMS thật. Backend Auth CI dùng verifier test double.

**Mai Trinh:** PR #18 (daily profit), #19 (top products), #21 (Ledger screen) và #25 (Tax screen) đã merge; nhánh của Mai cho reports daily-profit, top-products và tax-calculation là ancestor của nhánh tích hợp. PR #23 OCR cũng đã merge. Không cherry-pick lại. Flutter suite kiểm tra UI/repository contracts; chưa có kết nối Flutter runtime tới backend sandbox chung nên không tuyên bố Mobile→PostgreSQL E2E.

**Sửa mới trên PR #92:** `1475b01` thêm `OTHER` vào household validation/OpenAPI bằng migration forward `015_household_other_sector.sql` và integration/DTO tests; `e0c3238` cập nhật secure-storage regression test cho atomic access/refresh session; `dfee97c` đổi fixture ngành không hợp lệ từ `OTHER` sang `UNKNOWN`. Lần CI `e0c3238` có 950 pass/1 fail vì fixture cũ đó; đã sửa và CI xanh trên `dfee97c`.

**Kết quả CI trên đúng HEAD `dfee97c464670928b933bfc9fbf2ae5c5fb5cc8f`:** [CI 51364634898](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634898), [Backend Sales/Inventory 51364634973](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634973), [Backend Ledger/Tax 51364635048](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364635048), [Mobile Flutter 51364634875](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634875) đều SUCCESS. Flutter base 777/777, proposal 951/951; analyze exit 0 với flags `--no-fatal-infos --no-fatal-warnings` (có diagnostic info/deprecation). Backend Jest 283 passed, 93 skipped; real PostgreSQL workflow, migration rehearsal, demo hai lần, benchmark và production audit đều thành công; production audit ghi 0 vulnerabilities. 93 Jest skip còn lại là các test có điều kiện/fixture ngoài phạm vi lệnh suite; xem log workflow cho danh sách. `auth-golden-candidates` bị skip do chỉ chạy khi dispatch thủ công, không phải test thất bại.

**Workstation:** household integration tests 21/21; Ledger 130 pass/2 skip; Reports 4 pass/1 skip. Migration rehearsal local không chạy vì không cấu hình `TEST_DATABASE_URL`; không có fallback sang `DATABASE_URL`. CI PostgreSQL isolated đã chạy rehearsal thành công.

**Giới hạn:** không có cấu hình Firebase sandbox để chạy OTP client thật; không có Mobile-to-Backend shared sandbox proof. 21 golden là candidate technical baselines, chưa có Figma/source design để ký duyệt pixels. PR #92 vẫn cần review nhóm; không nhận approval thay reviewer.
## Trạng thái hiện hành — Task 5

- Flutter CI tại `5c92ba6` chạy toàn bộ base và proposal, gồm 21 ảnh Auth golden. Ca live Gateway cần ba biến `TAXBOOK_UAT_*` và được chạy riêng trong Task 3, đạt 1/1 với Flutter API client, NestJS, AI #97 và PostgreSQL. Đây là kiểm thử API client. Android/Firebase E2E vẫn cần emulator hoặc thiết bị và cấu hình Firebase test.
- QA Auth #104 chạy phone + PIN → challenge → xác minh OTP với verifier test → JWT Backend → Ledger/refresh, trên hai hộ. Cả hai ca pull Sync cần `GET /sync/changes`; route vẫn chưa triển khai ở #92. Mã `fake-access-*` bị Gateway từ chối với 401.
- M-52 #101 và M-61 #102 vẫn trên PR riêng. #102 chứa #101. M-52 hiển thị phương thức thanh toán nhưng chưa gửi khi lưu chi phí. M-61 cần từ chối số vượt giới hạn trước khi parse. Dashboard, Ledger, Daily Profit, Top Products và màn nhắc hạn có kiểm thử widget/repository; tải tờ khai và luồng snapshot/alert riêng trên Android chưa được nghiệm thu.
- #103 của Gia Bảo còn xung đột với luồng Firebase/Auth tích hợp ở `app.dart`, login controller, OTP page và hai file register info. Giữ 21 baseline cho lần review giao diện của chủ Mobile.
