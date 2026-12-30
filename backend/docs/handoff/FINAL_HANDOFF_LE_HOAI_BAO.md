# Bàn giao cuối — Lê Hoài Bảo · Ledger & Tax

## Bàn giao cho Tấn Tài sau #92

#92 đã merge vào main tại `7fdf0d3`. Tài đã chạy độc lập
[bộ QA TV-14 đến TV-19](QA_BA_TAX_VECTORS_2026_3.md) theo BA
`40f3f69` / `2026.3-draft`. Kết quả TV-16/17 của `c05f5d0` /
`2026.2-draft` chỉ dùng để tái hiện lịch sử.

Nhánh [runner chung `337bb3d`](https://github.com/ThaiThanhhh/taxbook-pos/commit/337bb3d7448c40e1c6995d2c5cd353b9196845de)
là phương án chuẩn cho Stage2 sandbox. Tài đã hoàn thành runner 29 bước
với `backend/migrations/sales-migration-manifest.json`,
`sales_migration_history` và checksum chuẩn hóa LF. Tài báo K0–K9 đạt
15/15 trên Docker PostgreSQL 16. Bảo xác minh tĩnh 29 bước và checksum.

#112 đã merge tại `e1af254` với runner chung và bước seed kiểm checksum
tương thích LF/CRLF. #108 và #109 đã merge. Android/Firebase E2E do
Quang Dũng phụ trách. TLS và nghiệm thu thiết bị cần bằng chứng riêng.

#107 đã merge tại `1e149e1`. Bảo đồng bộ #110 tại `dc66380`, giữ nguyên
mã QA của Tài và CSV BA 19 vector. [Kết quả kiểm thử](FINAL_TEST_REPORT.md)
tách 5 dòng SKIP khỏi 14 dòng PASS của TC-TAX-010. Tài đã xác nhận
[UAT-10 và HTTP](https://github.com/ThaiThanhhh/taxbook-pos/pull/110#issuecomment-8227776159)
tại `d4b9dc2`. Việc còn lại là rà soát diff tài liệu và CI trên HEAD mới của #110.

## Tích hợp sau merge #97 và #102

Main `9e05443` đã gồm #92, #101, #102 (`3cc565b`) và #97 (`9e05443`).
CI sau merge xanh. Trên main, Backend build, 186 ca Ledger/Tax/Reports,
16 ca Tax HTTP/Gateway và 475 ca AI đều đạt. PostgreSQL 16 sandbox và
Gateway thật xác minh Q4 đã xác nhận trong sandbox, `official=false`,
Daily Profit, Cashflow, OCR `LOW_QUALITY`, JWT 401 và cách ly hộ.
Tích hợp AI ở phạm vi sandbox đã hoàn tất.

- #108 `15a2f01` — REQUEST_CHANGES. Khi mở lại kỳ `DEMO_CONFIRMED`,
  Mobile dựng lại kết quả lũy kế từ trường thuế kỳ và gán 0 cho chi phí
  hợp lệ và số đã khai. Probe TV-17 tái hiện VAT YTD 8 triệu thay vì 16
  triệu. Hiển thị trường có thật trong payload hoặc để trống khi thiếu.
  CI proposal 1.114 đạt, 1 skip.
- #109 `11f0ec9` — chờ sửa và review sau #108. Base hiện đúng nhánh
  #108 tại `15a2f01`, ghép thử sạch. Normalizer CSV đổi CRLF sang LF
  trước upload và làm đổi hash import. Tái nhập tệp cũ có thể tạo
  dòng trùng. Normalizer cũng đổi dấu phân cách bên trong trường có
  quote và đoán ngày mơ hồ. Giữ nguyên tệp hợp lệ; thêm regression
  cho import lặp, quote và ngày. CI proposal 1.128 đạt, 1 skip.
- Trinh xử lý #108 trước, rồi chuyển base #109 về main sau merge và
  kiểm tra diff/CI. Quang Dũng phụ trách toàn bộ Firebase, Android
  Firebase E2E, OTP/PIN và tài khoản test.
- Ngọc Thái tích hợp nhánh BA, giữ OpenAPI và JSON thuế của main,
  lấy CSV BA 19 vector. Tấn Tài chốt QA hợp nhất và runner migration.
  Docker Compose và manifest phát hành còn chờ nhóm.

## Đối chiếu migration khi review #110 (lịch sử #113)

[Manifest #113 của Tấn Tài tại `d66fe1c`](https://github.com/ThaiThanhhh/taxbook-pos/blob/d66fe1c/infra/release-manifest.json)
khai báo 25 bước có checksum, gồm 23 migration và hai schema Ledger/Tax.
[Backend Sales CI tại main `9e05443`](https://github.com/ThaiThanhhh/taxbook-pos/blob/9e05443/.github/workflows/backend-sales.yml)
áp dụng 29 SQL. Hai danh sách có cùng 25 file theo cùng thứ tự tương đối.
Sales CI có thêm bốn file trong `backend/migrations/proposals/`:

| File | Vị trí trong Sales CI |
|---|---|
| `ledger-tax-sandbox-guard.sql` | Bước 4, sau migration 003 và trước schema Ledger. |
| `tax-draft-snapshot.sql` | Bước 26, sau migration 026. |
| `snapshot-list-index.sql` | Bước 27, sau SQL snapshot nháp. |
| `tax-demo-confirmation.sql` | Bước 28, trước migration 027. |

Bốn file đã có trong repo của #113. Kết quả 25/25 của Tài xác nhận
phạm vi manifest tại SHA đó. Stage2 hiện thống nhất dùng runner chung 29
bước mô tả ở đầu tài liệu. Bằng chứng
Backend sandbox của Bảo và các lượt QA của Tài được ghi riêng trong
[báo cáo kiểm thử](FINAL_TEST_REPORT.md#bằng-chứng-qa-và-backend-khi-review-110).
Android/Firebase E2E trên bản ghép do Quang Dũng phụ trách. Nghiệm thu TLS
thuộc môi trường triển khai và vẫn chờ bằng chứng.

## Chốt tích hợp trên main `1fe11a0`

#101 đã vào main tại `1fe11a0`. Hai PR sau đã được kiểm tra ở đúng HEAD:

- **#97 `aec84a4`: READY_TO_APPROVE.** Thay đổi AI so với
  `da75ac2` chỉ bỏ một dòng trống trong test OCR. Ghép thử với main đã
  có #101 sạch. AI 475/475 đạt với Tesseract eng/vie. CI hai check
  đạt. PostgreSQL 16 qua Gateway xác nhận trạng thái DEMO_CONFIRMED,
  nhãn sandbox, Profit, Cashflow, OCR LOW_QUALITY, 401 và cách ly hộ.
  Thành đồng bộ main `1fe11a0` và chạy lại CI trước khi merge.
- **#102 `90921b6`: READY_TO_APPROVE.** Base main `1fe11a0`; lịch
  sử #101 đã nằm trong base và diff chỉ còn M-61/Reports cùng điều
  hướng liên quan. Flutter Reports local 31/31 đạt. Flutter CI trên
  proposal ghi 1.102 đạt, một skip. Bốn job chính đều xanh. Các ca
  số tiền sát/vượt ngưỡng, `1e20`, null, ngày sai, 0/0, tổng, CSV và
  retry đạt. Daily Profit gộp trong tab Reports, Top Products giữ,
  lối Nhập chi phí tay có ở Trang chủ. GitHub còn trạng thái review
  cũ CHANGES_REQUESTED cho đến khi ghi review mới.
- Sau #102, Trinh đồng bộ #108 rồi #109. So #108 với #102 còn xung
  đột tại `mobile/lib/features/ledger/data/ledger_repository.dart`,
  `mobile/lib/features/tax/presentation/tax_return_draft_screen.dart`
  và `mobile/test/features/ledger/ledger_repository_test.dart`. #109
  đang đặt base #102, và ghép thử với HEAD #102 mới còn xung đột ở
  `mobile/lib/features/ledger/presentation/bank_statements_screen.dart`,
  `mobile/lib/features/tax/presentation/tax_return_draft_screen.dart`
  và `mobile/test/features/tax/tax_return_draft_screen_test.dart`.
  Giữ chức năng tờ khai/chứng từ từ #108 và phân bổ kênh Cashflow
  từ #109 khi đồng bộ. Chạy lại CI trên HEAD sau khi xử lý.

### Backend demo cho Trinh

Smoke trên Backend từ main, PostgreSQL 16 sandbox và AI #97 ghép thử dùng
`http://127.0.0.1:50756/api/v1`. Listener này đã dừng sau test. AI
`GET /ai/health` trả 200. Backend dùng Reports có JWT để kiểm tra sẵn
sàng vì không khai báo route `/health`. Chưa có URL demo từ xa được cấp.

Khi hai máy ở mạng khác nhau, Trinh chạy Backend local với PostgreSQL
riêng tên `taxbook_sales_test`, áp đúng 29 SQL trong
`.github/workflows/backend-sales.yml` vào DB sạch theo thứ tự, rồi bật
`REPORTS_MODE=DEMO`, `TAX_DEMO_ENABLED=true`, `HOST=127.0.0.1` và
`PORT=3000`. Cấu hình `DATABASE_URL` loopback, `JWT_SECRET` sandbox và
`TAX_CONFIG_DIR=../config/tax` trong môi trường local. Chạy
`npm ci`, `npm run build` rồi `npm run start:prod` từ `backend`
với `NODE_ENV=development`. Android Emulator trên máy Trinh dùng
`API_BASE_URL=http://10.0.2.2:3000/api/v1`. Thiết bị USB dùng
`adb reverse tcp:3000 tcp:3000` và `http://127.0.0.1:3000/api/v1`.

Khi #97 vào main, chạy AI local, đặt `AI_DATA_SOURCE=backend`,
`BACKEND_API_URL=http://127.0.0.1:3000/api/v1` và
`AI_SERVICE_URL=http://127.0.0.1:8000` phía Backend. Có thể dùng
`npm run token:demo -- <household_fixture>` cho API smoke với dữ liệu
giả lập. Token OWNER chỉ thuộc hộ fixture, hạn 15 phút. Giữ token trên
máy, ngoài GitHub. Các luồng đăng nhập Mobile dùng cấu hình test riêng.

**Quang Dũng phụ trách toàn bộ Firebase**, gồm Firebase Android, cấu
hình project, OTP/PIN test, tài khoản test và Android Firebase E2E.
Trinh nhận thông tin đó qua kênh riêng từ Dũng. Phạm vi Bảo là Backend
sandbox và hợp đồng tích hợp.

## Bàn giao sau merge #92

[PR #92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92) đã merge
`e1a5206` vào main `7fdf0d358`. [CI/OpenAPI main](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/52500456673)
và [Backend Ledger/Tax main](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/52500456744)
đều đạt. Lượt hậu merge trong PostgreSQL 16.16 cô lập áp dụng 29/29 SQL,
Backend build đạt, Jest 461/461, Node 189/189 (gồm Reports và migration
rehearsal), Auth HTTP 14/14 và đăng ký 13/13 với verifier fixture.
Đã dừng PostgreSQL thuộc lượt test. Xem [ma trận](FINAL_ACCEPTANCE_LE_HOAI_BAO.md).

### AI, Mobile và triển khai

- Thành: #97 `da75ac2` ghép sạch với main, suite AI sau ghép 475/475.
  GitHub hiển thị APPROVED từ review ở `772fe6d`. Đồng bộ main, chạy CI
  và smoke Tax/Reports trên HEAD mới trước khi merge.
- Trinh: xử lý #101 `0ac59e7` trước, giữ #102 `7819341` trên nền #101
  tới khi #101 vào main. Sau đó chuyển base #102 về main và chốt review
  lại ca chặn số vượt giới hạn. #108 `d7227c4` và #109 `b50515b` tích
  hợp sau #102, ưu tiên #108 rồi đồng bộ #109 để giữ cả hai nhóm chức năng.
  CI hiện có của bốn PR xanh trên base hiện tại. #109 đã sửa FAQ.
- Dũng: Sales Sync gốc `7744cda` và Full Refund gốc `08afdeb` có trong
  main. Nhánh `feature/QDung-sandbox-api-only` tại `644e0c0` thêm chứng
  cứ E2E/QA và launcher ở `7aff4c3` và `644e0c0`. Cần xác nhận SHA
  hai bản sửa mới nếu có, mở PR cho phần code còn thiếu và chạy thiết bị
  trên bản tích hợp cuối bằng Firebase test của Dũng.
- Ngọc Thái: tích hợp nhánh BA `40f3f69` sau #92. Ở xung đột giữ
  `api/openapi.yaml` cùng `tax/tax-params.v1.json` từ main, lấy
  `docs/test-plan/tax-test-vectors.csv` từ BA. Blob CSV
  `658ab632b414d962f827c78a19c2a32141f0e231` khớp fixture Backend.
- Lịch sử tại checkpoint này: #106 `cdf7608` là demo runner cũ. Hướng thay thế hiện tại là runner Stage2 `337bb3d` ở đầu tài liệu.
  Chuỗi CI hiện có 29 file SQL. Chạy lại SQL thô dừng ở bước 001 khi bảng
  đã tồn tại. Cần manifest phát hành có thứ tự, checksum và lịch sử từng
  bước. Compose main chỉ có PostgreSQL và Prism. Invoice Worker,
  Reports, Tax sandbox và một số luồng Sales hiện yêu cầu DB loopback
  nên cấu hình hostname `postgres` cần được xử lý theo thỏa thuận nhóm.
  Lượt review lịch sử này chỉ có live smoke loopback. Lượt
  review triển khai đã ghi nhận AI main trả Profit 503, Cashflow thiếu
  dữ liệu và trạng thái thuế sandbox sai. #97 cung cấp bản sửa contract.

### Xung đột trên các HEAD đã fetch

Các đường dẫn dưới đây tính từ `mobile/`. Ghép thử trực tiếp với main:

- **#101:** `lib/core/router/main_shell_screen.dart`,
  `lib/features/onboarding/presentation/business_setup_screen.dart`.
- **#102:** Hai file #101 cùng
  `lib/features/reports/data/reports_providers.dart` và
  `lib/features/reports/presentation/reports_hub_screen.dart`.
- **#108:** Ghép sạch với main hiện tại. Ghép với #102 hiện có bốn file
  xung đột của nhóm #102, cộng
  `lib/features/ledger/data/ledger_repository.dart`,
  `lib/features/tax/presentation/tax_return_draft_screen.dart` và
  `test/features/ledger/ledger_repository_test.dart`.
- **#109:** Bốn file #102, cộng
  `lib/features/ledger/presentation/bank_statements_screen.dart`,
  `lib/features/tax/presentation/tax_return_draft_screen.dart` và
  `test/features/tax/tax_return_draft_screen_test.dart`. Khi ghép #108
  với #109, bảy file này cùng bốn file sau xung đột:
  `lib/features/ledger/data/ledger_providers.dart`,
  `lib/features/ledger/data/ledger_repository.dart`,
  `test/features/assistant/ocr_confirmation_screen_test.dart` và
  `test/features/ledger/ledger_repository_test.dart`.

## Chốt BA 2026.3-draft ngày 28/12/2026

Ngọc Thái duyệt phần BA qua tin nhắn tại checkpoint `277b97b`, gồm
OpenAPI, cấu hình thuế, 19/19 vector từ `40f3f69` và số thuế Q3/Q4. Bản demo giữ `DRAFT_UNVERIFIED`,
`official=false` và `COURSE_EVALUATION_ONLY`. Kết quả chính thức vẫn
bị chặn bằng HTTP 409 `TAX_POLICY_UNAPPROVED`. Ledger `RENTAL_AGENT`
thiếu loại hoạt động trả 422 và nằm ngoài phạm vi demo. TV-11 đã kiểm
ở engine với `PROPERTY_RENTAL`.

Thứ tự merge đã chốt là #92 vào `main` trước, sau đó tích hợp
`ngoc-thai/BA-lead` (`40f3f69`). Khi xử lý xung đột, giữ nguyên
`api/openapi.yaml` và `tax/tax-params.v1.json` ở #92, gồm mã ngành
`OTHER`, năm mã lỗi Tax và response 422 của route xác nhận sandbox.
Lấy `docs/test-plan/tax-test-vectors.csv` từ BA `40f3f69` (blob Git
`658ab632b414d962f827c78a19c2a32141f0e231`). Đây là đúng bản 19 vector
đã nghiệm thu, trùng byte với fixture 2026.3 của Backend.
Ghép thử trong worktree riêng đã giải quyết đủ ba xung đột theo quy tắc
trên. JSON ở #92 giữ blob `464856f579f78edf5a79dbca2580b746a121254a`.
Kiểm thử HTTP qua PostgreSQL xác nhận cả `/calculate` lẫn `/confirm`
trả 422 `VALIDATION_FAILED` cho Ledger `RENTAL_AGENT` thiếu loại hoạt
động. CI và review trên HEAD cuối là điều kiện merge.

## Tích hợp Sales–Mobile 6A

Flutter analyze đạt theo cờ CI. Bộ non-golden trên bản ghép #92 + 6A +
#103 đạt **1.040 PASS, 0 FAIL, 1 SKIP**.

Checkpoint Dũng `bfa6f66` đã ghép vào nền `413d75a`. #58 tại `a7b0e16`
đã có trong lịch sử. Product API `30d9184` đã có ở Backend, ba file
client/DTO/test Flutter được phục hồi từ checkpoint. Merge giữ tác giả
của Dũng và Gia Bảo. Bản 6A nối Catalog, Inventory, POS, Sales Sync,
Invoice, Home và Reports trên cấu hình sandbox. Rollout Posting v2 giữ
sau feature flag.

Bản ghép #103 giữ HTTP phone/PIN thật, Firebase OTP và đăng ký có đồng ý
điều khoản, lưu token nguyên tử, kiểm PIN cục bộ khi khôi phục, xác minh
household, scope outbox và logout. Chọn điều hướng/UI phù hợp từ #103.
Giữ `is_active=false` cùng bản ghi sản phẩm, thông tin tồn và snapshot đơn.
Phần kiểm PIN chạy ở Backend trong luồng thật của #92.

Sáu file Auth/router/onboarding đã đối chiếu khi ghép là `app.dart`,
`login_controller.dart`, `otp_page.dart`, `register_info_controller.dart`,
`register_info_page.dart` và `welcome_screen.dart`. Conflict thứ bảy là
`product_form_page.dart`. Các file Golden giữ ảnh baseline.

PostgreSQL sạch đạt 646 test Backend, 3 ca migration rehearsal và 3 ca
Reports PostgreSQL. Gateway đạt 4/4. Theo runner HTTP, FR-08 đảo bút toán
gốc theo ngành và Payment, hoàn kho và làm stale snapshot. Full Refund ghi
âm Ledger, giữ phương thức thanh toán, cập nhật Sales/Reports, cách ly hộ
và rollback nếu một phần transaction lỗi. Cả hai chạy với dữ liệu sandbox.
Tax Engine giữ 19/19 vector 2026.3, luồng chính thức vẫn khóa.

Flutter Dio gọi NestJS/PostgreSQL thật, kiểm tạo/sửa/ngừng bán với stable
ID và ba revision. Ca offline giả lập mất ACK, đóng/mở SQLite và retry giữ
một đơn 135.000 VND, một payment và hai bút toán, tồn 100→97, một hóa đơn
`MOCK-DEMO`, ngày Ledger 28/12/2026 theo giờ Việt Nam.

Dũng ghi Android Offline Sales PASS ở checkpoint 6A.5.5. Bản ghép này có
emulator Android nhưng thiếu cấu hình Firebase test được cấp cho máy hiện
tại. Firebase verifier hiện từ chối Auth Emulator. Ca chạy lại Android
Auth/Offline Sales với #103 còn BLOCKED. Không gửi SMS hay dùng dữ liệu
Vincent Store. Full Refund đã kiểm qua HTTP runner. Mobile chưa có màn
full refund trong checkpoint.

Các checkpoint Tax/Reports trước đó được giữ làm bằng chứng lịch sử.


## Nghiệm thu 2026.3-draft

Kết quả hiện hành cho Gate 3 dùng 19 vector BA tại `40f3f69`. Các số liệu
`2026.2-draft` bên dưới là bằng chứng lịch sử. Giảng viên chấp nhận dữ liệu
giả định của nhóm để đánh giá đồ án, phạm vi `COURSE_EVALUATION_ONLY`.
Luồng thuế chính thức vẫn trả `TAX_POLICY_UNAPPROVED`.

Backend chọn `2026.3-draft` khi bật sandbox đọc thuế trên PostgreSQL
`taxbook_sales_test`. ADMIN cần đăng ký fixture mới bằng
`POST /admin/tax-param-sets`. Kỳ đã ghim tham số hoặc đã chốt giữ phiên bản
và kết quả của kỳ đó. Form, cảnh báo và lịch nhắc đi cùng phiên bản BA tương ứng.

TV-14: GTGT 51 triệu, TNCN tỷ lệ 2,5 triệu, TNCN thu nhập 60 triệu.
TV-16: Q3 GTGT 8 triệu, TNCN 1 triệu. TV-17: Q4 GTGT 8 triệu, TNCN
2 triệu. VAT lũy kế sau Q4 là 16 triệu. TV-18 và TV-19: TNCN thu nhập
15 triệu và 0 đồng. TV-11 dùng hoạt động cho thuê thuần có mã rõ ràng,
cách thu nhập không áp dụng.

Bộ PostgreSQL kiểm kỳ Q1 đến Q4, khóa kỳ đã chốt, retry, đảo giao dịch,
kỳ tháng sai lịch, đổi ngưỡng 3/50 tỷ, đọc lại bản lịch sử và xuất bản nháp.
Bản quyết toán TNCN đọc các kỳ đã khai, trừ TNCN đã khai và không phát sinh
VAT mới. Kỳ đã chốt sandbox giữ nguyên; hiện không có API mở lại kỳ.


## Bàn giao BA vòng 2

- Migration tiến tới 027 giữ nguyên phiếu chi cũ và bổ sung ngay sau các bảng Ledger, Tax và sandbox confirmation. Phiếu cũ thiếu metadata xuất hiện trong mục cần bổ sung của dự thảo INCOME.
- `POST /api/v1/tax/demo/prior-declarations` dành cho OWNER/ACCOUNTANT, gửi Idempotency-Key, kỳ/năm, doanh thu theo ngành, chi phí được trừ, VAT/PIT đã khai và mã hoặc ảnh tờ khai. Backend kiểm chồng lấn và dùng số đã khai, có thể trả chênh lệch âm. Thiếu kỳ trước đã vượt ngưỡng trả `409 TAX_INPUT_UNAVAILABLE` với `details[].period_label`.
- `/tax/demo/periods/{period_id}/calculate` tính nháp từ Ledger và dữ liệu kỳ nhập. `/tax/demo/periods/{period_id}/confirm` lưu bản chốt sandbox bất biến. Đọc kỳ đã chốt có `confirmation_status: DEMO_CONFIRMED`, `official: false` và giữ YTD tại lúc chốt.
- AI nhận số YTD theo nguồn và phân biệt số 0, thiếu dữ liệu, số âm và dữ liệu sandbox. Mobile cần nối chứng từ M-52/OCR, lựa chọn xác nhận loại chi và số dư M-61 theo OpenAPI mới.
- Gate 3 của giảng viên và phê duyệt bộ tham số còn mở. Endpoint chính thức giữ `409 TAX_POLICY_UNAPPROVED`.

## Bàn giao sau phản hồi BA

Xem [kết quả UAT](FINAL_ACCEPTANCE_LE_HOAI_BAO.md), [báo cáo test](FINAL_TEST_REPORT.md) và [OpenAPI 0.2.2](../../../api/openapi.yaml). BA đã xác nhận Ledger/sáu ngành và tiêu chí UAT-09. Tax và Reports đang chờ BA review bản sửa.

- M-71 gọi `POST /tax/demo/periods/{period_id}/calculate` bằng JWT OWNER và `Idempotency-Key`, với body `{"pit_method":"RATIO"}` hoặc `{"pit_method":"INCOME"}`. Response sandbox có `official:false`, `source_revision` và `calculation`, gồm tổng hộ và `activity_lines`. Ví dụ một ngày kỳ sandbox có dòng ngành `{"industry_group":"SERVICE","revenue_ytd_vnd":1200000000,"period_revenue_vnd":300000000,"eligible_expense_ytd_vnd":0,"allocated_threshold_vnd":1000000000,"vat_ytd_vnd":60000000,"pit_base_ytd_vnd":200000000,"pit_ytd_vnd":4000000}`.
- M-61 ví dụ `{"date":"2026-12-28","inflow_vnd":0,"outflow_vnd":300,"cash_inflow_vnd":0,"cash_outflow_vnd":100,"bank_inflow_vnd":0,"bank_outflow_vnd":200}`. Không suy chuyển khoản từ phần chênh giữa tổng và các nhóm.
- `GET /reminders` trả `kind:TAX_FILING`, `due_date`, `status`, `filing_period`, `period_label`, `official:false`, `delivered:false`. Bản ghi giữ ID nguồn.
- Chi phí đủ điều kiện và số đã nộp cần nguồn xác minh để hoàn tất INCOME từ sổ và đối trừ các kỳ đã khai. Luồng chính thức vẫn bị guard. Các bản tờ khai kiểm thử mang nhãn sandbox.

## Bàn giao cá nhân sau `5f92e6f`

**PERSONAL_SCOPE_COMPLETE** cho Backend sandbox. Ledger, Sales v2, hủy/hoàn tiền toàn phần, Tax, Reports, AI Gateway, Sync và onboarding sáu ngành có bằng chứng kỹ thuật. Đề nghị **READY_FOR_REVIEW** sau khi check của HEAD bàn giao hoàn tất. Trạng thái Draft do chủ PR quyết định. Xem [ma trận](FINAL_ACCEPTANCE_LE_HOAI_BAO.md), [kết quả test](FINAL_TEST_REPORT.md), [Mobile QA](FINAL_MOBILE_QA_LE_HOAI_BAO.md) và [Checks của #92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92/checks).

| Chủ trì | Đầu vào hoặc việc cần hoàn thành |
| --- | --- |
| Ngọc Thái / giảng viên | Xác nhận UAT-09 chấm theo đề xuất đúng trên toàn bộ dòng mẫu trước bước xác nhận. BA UC-11 giữ chốt/bỏ khớp thủ công. Cung cấp hoặc chỉ rõ phiên bản bảng Gate 3 UAT-10 gồm đầu vào, kỳ, VAT/PIT và số kỳ vọng trên tờ khai. |
| Quang Dũng | Đẩy các commit Flutter 6A.1–6A.4 và chỉ rõ branch/SHA. Backend #58 đã có trong #92. Khi ghép, giữ Product `is_active=false` và kiểm tra Catalog, nhập kho, Sales Sync, Invoice, Home, Reports. |
| Gia Bảo | Cập nhật #103 trên nền Auth tích hợp, xử lý năm conflict và giữ challenge + Firebase ID token. Phối hợp dùng cấu hình test/Firebase và runtime Android phù hợp, xác nhận 21 ảnh golden nếu đúng thiết kế. |
| Thái Văn Thành | Sửa ba ca trong [review #97](https://github.com/ThaiThanhhh/taxbook-pos/pull/97#pullrequestreview-6521428065): biên kỳ được hỏi, nhãn sandbox của kỳ cung cấp YTD và ưu tiên canonical null. |
| Mai Trinh | Sửa #101 để retry payload cũ sau lần thử phương thức khác tái sử dụng key cũ. Sau khi #101 merge, cập nhật base #102 về `main` và xác minh diff M-61 cùng CI. |
| Tấn Tài | Review bằng chứng TC-LED-004, #104 và kết quả sandbox. Chấm UAT-10 khi có bảng Gate 3. |

Thứ tự tích hợp đề xuất tại checkpoint lịch sử này là review #92 trước làm nền Backend, giữ các commit #58 đã có trong lịch sử. Đưa #97 và #103 về base đã cập nhật sau khi xử lý blocker tương ứng. Với Trinh, merge #101 trước rồi mới chuyển base và merge #102. Ghép và nghiệm thu thiết bị sau khi có phần 6A từ Dũng. Các mục dưới đây lưu lịch sử kiểm chứng theo từng checkpoint.

**Chốt kiểm tra:** 21/12/2026 · **Tài khoản GitHub:** `052205001004`
**Repository:** [ThaiThanhhh/taxbook-pos](https://github.com/ThaiThanhhh/taxbook-pos)
**PR demo:** [#83 — feat(demo): add Ledger & Tax mentor web demo](https://github.com/ThaiThanhhh/taxbook-pos/pull/83)
**Main đã fetch:** `d457a2cf15ee5085e2779caa6e982d3d20c42338`
**CI main:** [CI run 50776297431](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50776297431) — success.
**PR #83 source HEAD đã kiểm thử:** `c7c8ff7a86b82e001f0b72abd33611129268e864`; backend, CI và OpenAPI đều SUCCESS. Sau đó chỉ cập nhật tài liệu handoff ở commit `e73ebee87f0f6249bfce69366cc87caf4119f876`.

## Kết luận

Nền Ledger, migration rehearsal, snapshot và demo sandbox có bằng chứng kiểm thử tự động; PR #5, #6, #71 và #74 đã merge. Demo PR #83 được mở rộng trên nhánh riêng, dùng HTTP API NestJS và PostgreSQL test thật cho Ledger, Tax sandbox và Reports. Browser E2E cuối cùng PASS, xác minh split-payment/reversal, 11/11 acceptance checks và tải file PDF/XLSX.

Chưa thể kết luận toàn bộ phạm vi Ledger & Tax đã xong 100%. Tax chính thức và nhiều tích hợp liên nhóm còn phụ thuộc policy BA, Sales/Auth thật, các PR đang mở và review của con người. PR #83 vẫn Draft, base là `codex/v8-tax-demo` (HEAD `68884d65`), chưa base trực tiếp lên main; không có review/approval hoặc comment tại lần kiểm tra. Giữ Draft do PR còn phụ thuộc #77 và diff lớn hơn khuyến nghị review nhỏ của CONTRIBUTING. Không merge và không tuyên bố nghiệm thu thay reviewer.

## Ma trận yêu cầu và trạng thái

| Yêu cầu | Trạng thái | Bằng chứng hoặc phần còn thiếu |
|---|---|---|
| Dashboard tổng quan | DONE_SELF_VERIFIED | Số tổng hợp đọc từ backend Ledger; ảnh `demo-web/screenshots/01-dashboard.png`. |
| Sổ thu chi, lọc ngày/loại, tổng hợp theo kỳ | DONE_SELF_VERIFIED | `GET /api/v1/ledger`, summary service và test Ledger; tiền CASH/BANK không bị cộng lần hai. |
| Nhập giao dịch | DONE_DEMO_VERIFIED | Form gọi backend sandbox; chọn Tạp hóa/Quán cơm/Tiệm sửa xe, chọn ngành API hỗ trợ, số tiền VND nguyên. Fake Sales chỉ là nguồn demo, chưa phải Sales sync production. |
| Split-payment | DONE_DEMO_VERIFIED | Giao dịch 100.000 = CASH 40.000 + QR 60.000; API Ledger ghi dòng thanh toán riêng; browser kiểm tra cả hai dòng. |
| Hủy và reversal | DONE_SELF_VERIFIED | Giữ bút toán gốc, reversal cân bằng và retry không ghi trùng. Hủy demo là toàn phần; refund một phần chưa có API demo. |
| Đối soát CSV | DONE_SELF_VERIFIED | Import/replay, gợi ý, xác nhận/bỏ khớp và khóa kỳ có test. CSV browser tải lên thật. Không coi gợi ý là auto-confirm. |
| Tax snapshot và freshness | DONE_SELF_VERIFIED | Lưu PostgreSQL, đọc qua pool mới, revision 8→9 khi sửa Ledger; `official=false`, `tax_result=null`. |
| Tính/chốt kỳ thuế thử nghiệm | DONE_DEMO_VERIFIED | API sandbox có tính một fixture ngành/kỳ và ghi quyết định demo; trạng thái `official=false`, không phải API khai thuế/chốt pháp lý. |
| Sáu nhóm ngành | PARTIAL | Demo liệt kê đủ sáu; backend Ledger/Tax config hiện nhận `GOODS_DISTRIBUTION`, `SERVICE`, `PRODUCTION_TRANSPORT`, `OTHER`. `RENTAL_AGENT`, `DIGITAL_CONTENT` bị vô hiệu hóa ở UI và chưa được schema/API hỗ trợ. |
| B0, B1, B2, B3 | BLOCKED_MISSING_POLICY | Demo liệt kê mã để review, không gán ngưỡng hoặc công thức. Config API sandbox hiện không cung cấp các khung này. |
| Bảng tính thuế dự thảo | DONE_DEMO_VERIFIED | Bảng thuế GTGT/TNCN đọc dòng tính từ Tax sandbox; hiện chỉ minh họa fixture cấu hình, không phải số thuế chính thức. |
| Cảnh báo ngưỡng, nhắc hạn | DONE_DEMO_VERIFIED | API sandbox với fixture ngưỡng 100.000 và doanh thu 150.000; reminder lưu `delivered=false`, không gửi người dùng. Lịch pháp lý chưa được phê duyệt. |
| PDF/XLSX | DONE_DEMO_VERIFIED | Tải file do backend tạo trong Chrome, HTTP 200, đúng MIME/đuôi file. Các mẫu pháp lý chưa được xác minh. CSV draft đang thuộc PR #87, chưa có trong nhánh PR #83. |
| Daily Profit / Top Products / Cashflow | DONE_DEMO_VERIFIED | Ba endpoint Reports thật đọc Ledger và Sales/Catalog fixture PostgreSQL. Cách tính hiện là DEMO, chưa phải quy tắc kế toán được BA duyệt. |
| Dữ liệu ba cửa hàng | PARTIAL | Có profile và mapping demo; có thể tạo nhiều giao dịch/ngành và split payment trong phiên sandbox. Tên cửa hàng là ngữ cảnh fixture ở phiên, không phải household/account production độc lập. |
| Tích hợp Sales, Auth/Household và Mobile | WAITING_TEAM_INTEGRATION | Sales thật, quyền thành viên production, outbox/mobile retry và nghiệm thu xuyên ứng dụng không được Web Demo giả lập thay thế. Xem dependency bên dưới. |
| Migration production | BLOCKED_TEAM_DB_REVIEW | Rehearsal PostgreSQL sạch/upgrade đạt; chưa có numbering, rollout, backup/restore và migration production được DBA/nhóm duyệt. |

Đối chiếu nguồn: [SRS index](../../../docs/srs/README.md), [OpenAPI](../../../api/openapi.yaml), [CONTRIBUTING](../../../CONTRIBUTING.md), [acceptance evidence](ACCEPTANCE.md), [requirement history](REQUIREMENTS_STATUS.md). Trên nhánh BA mới nhất `ngoc-thai/BA-lead` (`e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9`) có SRS v1, ADR, tax rules v2.0, `tax/tax-params.v1.json` schema 2/version `2026.2-draft` và TV-01…TV-17. Tài liệu/config đều ghi `DRAFT_UNVERIFIED`; chưa được dùng như policy pháp lý đã duyệt. Các ADR hiện ở trạng thái đề xuất/chờ chốt.

## API và dữ liệu

| Nhóm | API đang có trong PR #83 | Dữ liệu chính |
|---|---|---|
| Ledger | `GET /ledger`; `POST /expenses`; `POST /expenses/{id}/confirm`; `POST /bank-statements/import`; `GET /bank-statements/matches`; `POST /bank-statements/{id}/match` | `ledger_entry`, `ledger_household_lock`, `ledger_idempotency`, `expense`, `bank_statement_line` |
| Tax core | `GET /tax/periods`; `GET /tax/params?as_of=...` chỉ trả bộ được duyệt | `tax_period`, `tax_param_set`, `tax_draft_snapshot`; version tham số của kỳ được giữ. |
| Tax demo | `/tax/demo/params`, `/calculate`, `/confirm-preview`, `/confirm`, `/periods/{id}/snapshot`, `/periods/{id}/return-draft`, `/threshold-preview`, `/reminder-preview`, `/threshold-alerts`, `/reminders` | `tax_demo_confirmation`, `tax_demo_threshold_alert`, `tax_demo_reminder`; ràng buộc `official=false`, `delivered=false`. |
| Reports | `GET /reports/daily-profit`, `GET /reports/top-products`, `GET /reports/cashflow` | Đọc Ledger thật; dữ liệu Sales/Catalog là fixture test trong demo, không sửa source Sales của Dũng. |

Không có endpoint calculate/confirm thuế chính thức, API hoàn tiền một phần hoặc dữ liệu Sales/Mobile production được demo này bổ sung.

## Kiểm thử thực tế trên thay đổi demo

| Kiểm tra | Kết quả | Ghi chú |
|---|---|---|
| Build | PASS | `npm run build` / NestJS. |
| Lint | PASS | Một warning có sẵn về `deviceId` chưa dùng trong Sales integration test; không thuộc file demo. |
| Jest | 101 passed, 25 skipped | 5 bộ PostgreSQL Sales/Invoice bỏ qua do sandbox nhóm không có trong local harness. |
| Ledger/Tax tests | 61/61 PASS, 0 skip | Bao gồm idempotency, reversal, household, tax sandbox, freshness và concurrency. |
| Reports unit/property | 4 PASS, 1 skipped trong runner tổng | Reports PostgreSQL tách riêng chạy 1/1 PASS sau khi bootstrap Ledger và tạo Sales fixture tables trên DB demo riêng. |
| Migration rehearsal | 3/3 PASS | PostgreSQL thật; 12 migration, prefix order, replay, checksum, rollback, concurrent runner và legacy upgrade. |
| `demo:ledger` | PASS | 150.000 doanh thu, 50.000 chi phí, 5 entry, snapshot revision 8→9. |
| Browser E2E Chrome | PASS | 11/11 acceptance; report APIs, split-payment 40k/60k, reversal, PDF/XLSX download success; không có browser/API lỗi bất ngờ. Một HTTP 422 với giao dịch 0 đồng là test âm tính dự kiến. |
| Production dependency audit | PASS | `npm audit --omit=dev`: 0 vulnerabilities. |
| Full dependency audit | FAIL/WARNING | 11 dev/tooling advisories: 1 low, 10 moderate (glob/minimatch/Jest/Nest CLI chain). `npm audit fix --dry-run` thay nhiều dependency nhưng vẫn báo lỗi; không chạy fix/force để tránh lockfile change lớn chưa review. |

`npm ci --no-fund` PASS, cài 827 packages theo lockfile; npm báo 11 dev/tooling advisories. Mốc benchmark được ghi nhận trước đó trong [ACCEPTANCE](ACCEPTANCE.md): 100k Ledger, list p50/p95 26.19/28.99 ms; aggregation 18.28/19.33 ms; snapshot 25.88/27.60 ms. Đây là fixture local, không production SLO; benchmark không chạy lại vì thay đổi lần này tập trung UI/demo harness.

Ảnh browser E2E mới: `demo-web/screenshots/07-tax-scope.png` và `08-split-payment-reversal.png`; các ảnh dashboard/bank/snapshot/acceptance cũng được tái tạo. Chrome tải thành công PDF và XLSX thật trong folder download của runner.

## Pull requests, lịch sử và CI

| PR | Trạng thái lúc fetch | CI/review và dependency |
|---|---|---|
| #5 | MERGED → main | Nền Sales/NestJS của Quang Dũng; merge 06/11/2026. |
| #6 | MERGED → main | Ledger & Tax integration; merge 06/11/2026. |
| #71 | MERGED → main | Ledger QA/reconciliation, CI xanh. |
| #74 | MERGED → main | Backend dev dependency security, CI xanh. |
| #73 | OPEN, non-draft | Có backend attempt FAILURE cùng backend SUCCESS; test/OpenAPI checks xanh. Chưa review/merge. |
| #75 | OPEN Draft | Tax property/invariants; CI xanh; phụ thuộc nhánh QA #71. |
| #76 | OPEN Draft | Reports sandbox, CI xanh; base là nhánh Sales của Dũng. |
| #77 | OPEN Draft | Tax demo workflow, CI xanh; base #75. Đây là base của #83. |
| #78 | OPEN Draft | Mobile Issue #72 proposal; Flutter full suite lỗi 21 Auth golden tests ở base lẫn proposal. |
| #82 | OPEN non-draft | Mobile issue #72 follow-up; targeted CI xanh, chưa có approval/merge. Cùng issue với #78. |
| #83 | OPEN Draft | Source HEAD `c7c8ff7a86b82e001f0b72abd33611129268e864` đã xanh: [CI 50924946582](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50924946582), [Backend 50924946577](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50924946577). Commit tiếp theo `e73ebee` chỉ sửa handoff; checks cho commit tài liệu đang chạy. Base #77, không phải main; chưa có review/comment/approval. |
| #84 → #85 → #86 | OPEN Draft | Contract Tax → lifecycle implementation → return-export contract; checks xanh. Các PR đang chờ review; #83 chỉ trình diễn sandbox API hiện có và không thay thế chuỗi này. |
| #87 → #88 → #89 | OPEN Draft | Draft return PDF/XLSX/CSV → alerts/reminders contract → implementation; checks hiện xanh, stacked dependency chain. PR83 chỉ có PDF/XLSX sandbox cũ. |
| #90 → #91 | OPEN Draft | Ledger filter contract/implementation; checks xanh. Chưa tích hợp vào PR83. |
| #92 | OPEN Draft, base main | Backend/OpenAPI pass; Sales test và Flutter base/proposal fail. Không dùng PR92 làm bằng chứng CI xanh cho demo. |
| #58 / #81 | OPEN Draft / OPEN non-draft | #58 Sales offline/lock của Dũng có CI xanh; #81 Mobile UI có targeted CI xanh. Không sửa hoặc thay thế phần của chủ sở hữu. |

PR #76 và #83 cùng chứa các file Reports backend; so sánh nội dung module cho thấy source `backend/src/modules/reports/*` hiện giống nhau. #76 còn có workflow Sales/Catalog riêng, #83 có UI/browser demo. Trước khi merge cần chọn một nguồn module Reports hoặc retarget/rebase để tránh đưa cùng code hai lần; không tạo thêm PR Reports.

CI main mới nhất khi kiểm tra: [run 50776297431](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50776297431) SUCCESS trên main SHA `d457a2c`. PR #83 chưa có reviewer, comment hoặc approval. Theo CONTRIBUTING, PR cần ít nhất một review, CI xanh; PR lớn hơn khuyến nghị 400 dòng nên cần reviewer xác nhận phạm vi/chunking. Giữ PR #83 Draft và không merge.

Git author được xác minh: `Lê Hoài Bảo <lehoaibao.090105@gmail.com>`. Trên refs hiện fetch, Git đếm 255 commit objects có email author này trên tất cả refs; `origin/main` chứa 40; phạm vi PR #83 từ base hiện tại có 42 commit, và cả 42 đều có author `lehoaibao.090105@gmail.com`. Đây là số liệu commit Git (không phải số lượng dòng code hay số PR đã merge). Xem [42 commit của PR #83](https://github.com/ThaiThanhhh/taxbook-pos/pull/83/commits) và [commit list của GitHub author](https://github.com/ThaiThanhhh/taxbook-pos/commits?author=052205001004). Các checkpoint demo gần nhất:

- [52dd9d1c46d4f7e98560b28315947442ad419e9c](https://github.com/ThaiThanhhh/taxbook-pos/commit/52dd9d1c46d4f7e98560b28315947442ad419e9c) — input split-payment và hiển thị tax scope.
- [2081371eb8d9049f724035541e7441fe9468cef1](https://github.com/ThaiThanhhh/taxbook-pos/commit/2081371eb8d9049f724035541e7441fe9468cef1) — Chrome E2E và ảnh nghiệm thu.
- [d44de8a6631c652bc47223133293c45027f2c277](https://github.com/ThaiThanhhh/taxbook-pos/commit/d44de8a6631c652bc47223133293c45027f2c277) — báo cáo handoff ban đầu.
- [12a8e6a5451700af89b013c00b439d37844ea86e](https://github.com/ThaiThanhhh/taxbook-pos/commit/12a8e6a5451700af89b013c00b439d37844ea86e) — chỉnh format tài liệu.
- [a20efa010c0ba8e96e847c230e063eea6153b0aa](https://github.com/ThaiThanhhh/taxbook-pos/commit/a20efa010c0ba8e96e847c230e063eea6153b0aa) — cập nhật SHA/CI trong handoff.
- [234c5ad8bf86da67a6ecc0930f91253626f81983](https://github.com/ThaiThanhhh/taxbook-pos/commit/234c5ad8bf86da67a6ecc0930f91253626f81983) — kiểm tra UI so với payload report/tax API.
- [328c1ab06f242ad4d9bdff8fe8196e8fefeb9ba6](https://github.com/ThaiThanhhh/taxbook-pos/commit/328c1ab06f242ad4d9bdff8fe8196e8fefeb9ba6) và [c7c8ff7a86b82e001f0b72abd33611129268e864](https://github.com/ThaiThanhhh/taxbook-pos/commit/c7c8ff7a86b82e001f0b72abd33611129268e864) — chốt SHA/CI và làm rõ revision code đã kiểm thử.

## Hướng dẫn chạy demo

Điều kiện: Windows, Node.js 22+, npm và PostgreSQL tools. Script khởi chạy một PostgreSQL cluster riêng, không dùng DB production hay DB nhóm.

```powershell
cd backend
npm ci
powershell -NoProfile -ExecutionPolicy Bypass -File .\demo-web\START-DEMO.ps1
```

Mở [http://127.0.0.1:4317](http://127.0.0.1:4317). Trên **Kịch bản tự động**, dùng **Khôi phục dữ liệu demo** để bắt đầu sạch hoặc **Chạy toàn bộ demo** để chạy end-to-end. Hướng dẫn đầy đủ: [README-DEMO](../../demo-web/README-DEMO.md), [kịch bản 5 phút](../../demo-web/docs/DEMO-SCRIPT-5MIN.md), [kịch bản 10 phút](../../demo-web/docs/DEMO-SCRIPT-10MIN.md). Dùng `RUN-TESTS.ps1` để chạy build/lint/test/rehearsal/ledger demo/audit; không dùng script này để thao tác database production.

## Dependency còn chờ và thông tin cần cung cấp

- **Ngọc Thái/BA:** bản parameter set v2 được duyệt và mapping đủ sáu ngành; ngưỡng B0–B3/biên mốc doanh thu; VAT/PIT method và base, phân bổ giảm trừ, nhiều ngành, refund/discount/cancel, năm/period semantics, legal basis, mẫu tờ khai chính thức, lịch kê khai/ngày nghỉ/nhắc hạn. Cần nêu rõ BR/ADR nào là approved và test vector chính thức nào dùng để xác nhận.
- **Quang Dũng:** Sales API/transaction/outbox contract production; sale ID/idempotency semantics; event date/timezone/offline retry; activity/product mapping; split-payment/refund/cancellation mapping; Auth JWT claims, household membership, roles; Catalog schema/migration number và baseline production. Demo Fake Sales không thay thế các phần này.
- **Mai Trinh/Gia Bảo:** Mobile model/endpoint wiring và retry/pagination/offline acceptance; #78/#82 issue #72 overlap cần một phương án tích hợp duy nhất. Flutter Auth golden failures cần chủ sở hữu Mobile xử lý; không xóa/skip test.
- **Tấn Tài:** review evidence của CSV/PG/migration/browser theo checklist và xác nhận test scope/CI. Review/approval phải được ghi trên GitHub; báo cáo này không phải approval.
- **DB owner/mentor:** migration production plan, review/approval PR #83 và các PR stacked theo dependency; mentor có thể xem demo sandbox nhưng không xem đó là tax/legal acceptance.

Không cần chờ các bên trên để xem/chạy Web Demo. Cần họ để bật API/nghiệp vụ chính thức, hợp nhất dependency, chạy E2E hệ thống và đưa PR vào main.

## Cập nhật xác minh — 22/12/2026 (lịch sử)

### BA Tax v2 và PR #85

Đã nhập nguyên trạng nguồn BA của checkpoint này từ `ngoc-thai/BA-lead` tại commit `e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9` vào đúng đường dẫn `tax/tax-params.v1.json` (SHA-256 `404049E6535FDAE8BBB944C2051DDD69B2538900E004B77629E67C28CA7C63BD`). Bộ test vector được lấy từ `docs/test-plan/tax-test-vectors.csv` (SHA-256 `975E3FDF3A337596F9DE10F883049C10A1E540D288B9C608F34028EFFB142EB6`). CSV nguồn có TV-01 đến TV-06; TV-07 đến TV-17 không có trong file này, nên không được báo là vector BA đã xác minh. Những ca còn lại mang nhãn DV và là ca dẫn xuất.

PR #85 hiện vẫn Draft, base `codex/tax-api-contract-pr`, head `bbee268aef37b19f1ea7c5ded4cddd08457649c5`. Hai commit mới đã push:

- `36031a2085165403ca7bd4df465634832ac904ab` — nhập cấu hình và vectors BA nguyên trạng.
- `bbee268aef37b19f1ea7c5ded4cddd08457649c5` — adapter schema v2 cho engine, test sáu nhóm ngành, B0–B3 và activity đặc biệt.

Adapter giữ `DRAFT_UNVERIFIED`, không gán phê duyệt pháp lý. Các chính sách chưa được BA chốt (phân bổ doanh thu chưa phân ngành, lỗ, chi phí thiếu ngành) được ghi thành giả định draft có thể cấu hình. Chưa có state/contract đủ căn cứ để tuyên bố khóa phương pháp qua ranh giới khung hoặc cadence kê khai B3 đã hoàn tất.

CI trên đúng head `bbee268aef37b19f1ea7c5ded4cddd08457649c5` đã xanh: [backend run 51017955817](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51017955817) và [CI run 51017955825](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51017955825). Kiểm thử local trên PostgreSQL cô lập: build PASS; lint PASS (có một warning có sẵn `deviceId` chưa dùng trong Sales review test); Jest 126/126; Ledger + Tax network PostgreSQL 93/93; migration rehearsal 3/3; `npm audit --omit=dev --audit-level=moderate` 0 vulnerability. OpenAPI lint PASS với 22 warning vốn có trên toàn hợp đồng.

### Demo Chrome và giới hạn tích hợp

Ngày 22/12, Chrome đã mở `http://127.0.0.1:4317`; port 4317 tiếp tục được giữ hoạt động. Chạy nút **Chạy toàn bộ demo** trả HTTP 200 và `verified=true`; tổng thu 150.000₫, chi 50.000₫, 5 bút toán. Response xác nhận reversal, replay không ghi trùng, CSV match do người dùng xác nhận, snapshot đọc lại từ pool PostgreSQL rồi thành stale sau chỉnh Ledger, household B không đọc được dữ liệu hộ A, cảnh báo/reminder không gửi (`delivered=false`) và reports demo. Đây là backend demo hiện tại của PR #83; nó chưa lấy adapter mới của #85 vào Tax UI và vẫn dùng `WEB_DEMO_FIXTURE` cũ với bốn nhóm ngành. Không mô tả giao diện hiện tại như đã trình diễn sáu nhóm hoặc B0–B3; việc đó cần tích hợp #85 vào nhánh demo và chạy Browser E2E lại.

Ảnh chụp toàn trang đã được hiển thị trong phiên làm việc. Chrome mở hai link xuất PDF/XLSX; cả hai trả HTTP 200, `Content-Disposition: attachment` và MIME tương ứng (`application/pdf`, `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`). CDP không cung cấp body của response dạng download, vì vậy lượt này xác minh HTTP/header chứ không xác minh bytes của file đã ghi xuống đĩa. Full UI E2E sau khi tích hợp #85 và Flutter suite chưa được chạy lại. Không có thay đổi nào được push vào main, không merge PR và không sửa code Sales/Mobile.

### Bổ sung CSV và BA v2 — 22/12/2026

Đã nối màn Tax của PR #83 thêm tải CSV thật từ backend cạnh PDF/XLSX. Browser E2E sau khi tích hợp nhánh #87 chạy PASS, acceptance 11/11; tải ba định dạng đúng MIME/đuôi file, không có lỗi browser/API ngoài 422 âm tính dự kiến. File CSV đã ghi xuống được kiểm tra byte đầu UTF-8 BOM; nội dung có tiếng Việt, `BẢN NHÁP`, `official=false`, nguồn/version và số liệu snapshot. Do service demo hiện còn dùng `WEB_DEMO_FIXTURE`, việc chọn biểu mẫu chỉ suy luận khung từ doanh thu và method, không thay đổi hoặc tuyên bố xác nhận phép tính thuế. Với fixture hiện tại 150.000 ₫, output chọn B0 cùng `01/TKN-CNKD`, `S1a-HKD`, `01/BK-STK`; test unit bao phủ các mapping B0–B3 và hai phương pháp theo file BA v2. Tất cả vẫn `DRAFT_UNVERIFIED`.

Phát hiện và sửa adapter demo kỳ vọng HTTP 201 trong khi route snapshot khai báo trả HTTP 200. Backend export: build PASS, lint PASS (một warning cũ trong Sales test), 8/8 export unit tests và 6/6 demo integration tests PASS (14 tổng); production audit 0 vulnerability. Integration test xác nhận route export chỉ cho ADMIN, query theo household scope và trả 404 khi đọc chéo hộ. Chạy Chrome test làm mới các ảnh acceptance trong `backend/demo-web/screenshots`; Web Demo tiếp tục chạy tại `http://127.0.0.1:4317`.

Các commit mới trên nhánh #87: `07507e8` (docs BA v2), `e3cf077` (mapping biểu mẫu và export hardening), `592771e` (suy luận khung dự thảo từ ranh giới doanh thu BA), `eb839e8` (test quyền và household isolation). Các commit demo PR #83: `5295493` (sửa snapshot status contract), `c329e02` (UI CSV và browser E2E), `b0ef8de` (hướng dẫn/checklist), `8d4e419` (kết quả browser), `a08b558` (handoff), `fe24b01` (access-control evidence), `609c700` (final handoff). Tại thời điểm ghi nhận, #83 HEAD `609c700` có CI/backend PASS ở [51023677289](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023677289) và [51023677483](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023677483); #87 HEAD `eb839e8` có CI/OpenAPI/backend PASS ở [51023503193](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023503193) và [51023503152](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023503152). PR #83/#87 vẫn Draft và chưa merge; PR #86 HEAD `6c83a85` vẫn Draft, CI/OpenAPI PASS ở [51020476304](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51020476304).

## Xác minh cuối kỳ 22/12/2026 (lịch sử)

Phần này cập nhật và **ghi đè các trạng thái cũ ở trên** khi có khác biệt. PR #83 đang mở và Draft; HEAD GitHub `366f80cfbd67c31256143074cdb10245bf77a0c4`, base `codex/tax-alerts-reminders-impl` (`3d1330d0`). CI hiện có trên HEAD #83: CI/OpenAPI và Backend Ledger/Tax đều SUCCESS. Chưa có review decision/approval. Không merge.

### Nguồn BA và độ đầy đủ vector

Đã đọc `docs/tax-rules/tax-rules.md` cùng `tax/tax-params.v1.json` trên `origin/ngoc-thai/BA-lead`. JSON khai báo `schema_version=2`, `version=2026.2-draft`, `status=DRAFT_UNVERIFIED`, hiệu lực từ `2026-01-01`; đây là cấu hình BA nháp. Tệp test vector ở cùng nhánh chỉ có **TV-01…TV-06** (6 dòng dữ liệu), không có TV-07…TV-17. Vì vậy không ghi nhận 17 vector BA đã được chạy hoặc xác minh. Các test engine bổ sung của backend là regression/derived tests và không được gắn nhãn vector BA chính thức.

### Đối chiếu pháp lý — trạng thái nguồn chính thức

Cổng văn bản Chính phủ xác nhận số hiệu, ngày ban hành/hiệu lực và file ký số của các văn bản dưới đây. PDF đính kèm tải được nhưng phần nội dung là scan, không có text layer có thể trích xuất trong môi trường kiểm tra này. Do đó, các điều/khoản cụ thể bên dưới chỉ là ánh xạ **BA đang tuyên bố**, chưa phải kết luận đã đối chiếu toàn văn. Không dùng bảng này làm tư vấn thuế hoặc bật tính thuế chính thức.

| Chủ đề | Quy tắc/điều khoản BA nêu | Nguồn chính thức và hiệu lực được portal xác nhận | Vector BA hiện có | Trạng thái kỹ thuật/nghiệp vụ |
|---|---|---|---|---|
| Ngưỡng doanh thu | 1 tỷ đồng/năm; NĐ68 Điều 3–6; NĐ141 sửa ngưỡng | [NĐ68/2026](https://vanban.chinhphu.vn/?classid=1&docid=217111&pageid=27160), hiệu lực 05/03/2026; [NĐ141/2026](https://vanban.chinhphu.vn/?docid=217960&pageid=27160), hiệu lực ghi trên portal 01/01/2026 | TV-04, TV-05; mốc 3/50 tỷ chưa có vector BA trong file hiện tại | BA draft; điều khoản/mốc và hiệu lực hồi tố cần người phụ trách pháp lý xác nhận từ toàn văn |
| Thuế GTGT, tỷ lệ theo ngành | Công thức doanh thu × tỷ lệ; BA nêu NĐ68 Điều 3 | [NĐ68/2026](https://vanban.chinhphu.vn/?classid=1&docid=217111&pageid=27160); [Luật GTGT sửa đổi 149/2025](https://vanban.chinhphu.vn/?classid=1&docid=216588&orggroupid=1&pageid=27160), hiệu lực 01/01/2026; [NĐ421/2026](https://vanban.chinhphu.vn/) thay Phụ lục II NĐ181 theo danh mục văn bản portal ngày 26/11/2026 | TV-01…03, TV-05…06 (các ngành hàng hóa/dịch vụ/sản xuất-vận tải) | Tỷ lệ sáu nhóm chưa được đối chiếu pháp lý theo danh mục hoạt động và thay đổi phụ lục GTGT mới |
| TNCN theo tỷ lệ / thu nhập | BA nêu NĐ68 Điều 4; các mức và công thức trong tài liệu BA | [Luật TNCN 109/2025](https://vanban.chinhphu.vn/?docid=216495&pageid=27160), hiệu lực 01/07/2026; [NĐ253/2026](https://vanban.chinhphu.vn/?classid=1&docid=218684&orggroupid=2&pageid=27160) và [TT87/2026](https://vanban.chinhphu.vn/?classid=1&docid=218772&orggroupid=4&pageid=27160), cùng hiệu lực 01/07/2026; [NĐ398/2026](https://vanban.chinhphu.vn/?docid=220138&pageid=27160&typegroupid=4), hiệu lực 29/10/2026, cần đánh giá phạm vi áp dụng | TV-01…06 có cột PIT của BA, nhưng không đủ căn cứ pháp lý; TV-06 không có PIT ratio | Chỉ chạy sandbox/draft. Cần BA/giảng viên giải thích tác động luật và văn bản cuối năm |
| Sáu nhóm ngành và đại lý đặc biệt | `GOODS_DISTRIBUTION`, `SERVICE`, `PRODUCTION_TRANSPORT`, `RENTAL_AGENT`, `DIGITAL_CONTENT`, `OTHER`; activity_code đại lý | BA dẫn NĐ68; không xác nhận được điều/khoản hoặc bảng tỷ lệ từ text của PDF scan | Chỉ TV-01…03 có ba nhóm; không có vector đại lý/RENTAL_AGENT/DIGITAL_CONTENT/OTHER | Enum/config có thể biểu diễn; phân loại đúng ngành và miễn GTGT đại lý vẫn là DRAFT |
| Bốn khung B0–B3 | B0 ≤1 tỷ; B1 >1–≤3 tỷ; B2 >3–≤50 tỷ; B3 >50 tỷ; BA đề xuất `UPPER_INCLUSIVE` | NĐ141 là nguồn BA dẫn cho ngưỡng; chưa xác minh được toàn văn/ngưỡng và cách chọn kỳ | TV-04/05 quanh 1 tỷ; TV-06 4 tỷ; không thấy TV cho đúng/trên 3 tỷ và 50 tỷ trong file BA | Backend có test ranh giới dẫn xuất; không coi là pháp lý đã xác nhận |
| Chi phí được trừ | BA nêu NĐ68 Điều 6, chứng từ/thanh toán không tiền mặt từ ngưỡng BA ghi | NĐ68 portal metadata xác nhận hiệu lực 05/03/2026; nội dung điều khoản chưa đọc được từ scan | TV-01…03, TV-05…06 chứa số chi phí, chưa bao phủ chứng từ/phương thức thanh toán | Validation và cách tính thử nghiệm; điều kiện hợp lệ/5 triệu cần đối chiếu toàn văn và hướng dẫn hiện hành |
| Làm tròn | ADR-017: floor từng sắc thuế × ngành × kỳ; đây là quyết định BA/dự án | Chưa xác nhận là quy tắc pháp luật chỉ từ metadata các văn bản | Test backend số nguyên/BigInt và rounding; BA TV-15 không có trong file vector hiện tại | Kỹ thuật có regression; chưa gán hiệu lực pháp lý cho ADR |
| Nhiều ngành/không tách được doanh thu | ADR-019 phân bổ mức trừ theo tỷ trọng; ngành không tách dùng tỷ lệ cao nhất | Không thấy căn cứ pháp lý trực tiếp được BA trích | Không có TV-14 trong file BA hiện tại; test dự án là derived | Đề xuất policy; chờ BA/giảng viên duyệt |
| Vượt ngưỡng giữa năm và trừ số đã khai | ADR-020 tính lũy kế/nộp bù, chuyển kỳ; BA nêu NĐ68 Điều 8, 12 | NĐ68 metadata đã xác nhận, nhưng NĐ141 và quy định TNCN 2026 cần đọc hợp nhất | Không có TV-16/17 trong file BA hiện tại; có regression engine nội bộ | Đề xuất; chờ BA/giảng viên xác nhận cách nộp bù, kỳ và khóa phương pháp |
| Kỳ kê khai, quyết toán, ngày hạn/nghỉ | BA nêu NĐ68 Điều 8 và TT18; TT50 sửa TT18 | [TT18/2026](https://vanban.chinhphu.vn/?classid=1&docid=217174&orggroupid=4&pageid=27160), hiệu lực 05/03/2026; [TT50/2026](https://vanban.chinhphu.vn/?classid=1&docid=218092&orggroupid=4&pageid=27160), hiệu lực 13/05/2026 | Không có vector kỳ/hạn trong TV-01…06 | Ngày/hạn demo phải gắn nháp; cần kiểm tra điều khoản đã sửa và lịch nghỉ của năm cụ thể |
| Biểu mẫu tờ khai/sổ | BA liệt kê 01/TKN-CNKD, 01/CNKD, 02/CNKD-TNCN-QTT, 01/BK-STK; S1a/S2a–S2e | TT18 và TT50 là nguồn hồ sơ BA nêu; [TT152/2025](https://vanban.chinhphu.vn/?docid=216533&orggroupid=4&pageid=27160) hiệu lực 01/01/2026. File mẫu chính thức chưa được đối chiếu từng trường/phiên bản | Không có vector biểu mẫu | PDF/XLSX/CSV ghi DRAFT, `official=false`; chưa tuyên bố là biểu mẫu pháp lý chính thức |

Điểm nguồn bổ sung: trong khi BA doc ghi chưa đối chiếu toàn văn, portal liệt kê các văn bản 2026 ban hành sau ngày cấu hình BA, trong đó có [NĐ398](https://vanban.chinhphu.vn/?docid=220138&pageid=27160&typegroupid=4) và văn bản thay thế phụ lục GTGT NĐ421. Cần Ngọc Thái/giảng viên quyết định có ảnh hưởng đến hộ kinh doanh, nhóm ngành, thuế suất, mẫu và kỳ nào. Mục NĐ421 cần được thay bằng URL chi tiết khi chủ trì pháp lý gửi hoặc xác nhận bản hợp nhất.

### Kết quả kiểm thử, tích hợp và demo

| Bộ kiểm tra | Kết quả thực tế gần nhất | Giới hạn |
|---|---|---|
| Backend Ledger/Tax | CI PASS ở run [51052735631](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51052735631); Jest cục bộ 268 pass, 93 skipped / 9 skipped suites; Ledger/Tax suite 131/131 PASS | 93 skip chủ yếu các suite có điều kiện PostgreSQL/nhánh module; không quy kết tất cả là lỗi. |
| PostgreSQL/migration | PostgreSQL 16 CI PASS; migration rehearsal 3/3, bao gồm prefix/replay/checksum/rollback/legacy upgrade; demo CLI PASS | Không chạy trên DB production. |
| OpenAPI/CI | run [51052735537](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51052735537) PASS; PR #83 check OpenAPI/CI SUCCESS tại HEAD #83 | Chưa phải phủ mọi response của mọi API/ứng dụng Mobile. |
| Lint/build/audit | Build và lint PASS; `npm audit --omit=dev` 0 production vulnerabilities | Lint có cảnh báo Sales unused `deviceId`; không sửa module Sales. Audit dev/tooling không được gọi là sạch toàn bộ. |
| Backend Sales/Catalog | run [51052735572](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51052735572) FAIL: cleanup test bị DB trigger chặn xóa tax param APPROVED; Invoice outbox test nhận record ID khác | Lỗi trong module/fixture của nhóm khác, hiện có từ run trước; chuyển Dũng xử lý. |
| Mobile | run [51052735564](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51052735564) FAIL 21 golden UI assertions; `flutter analyze` PASS, 761 tests PASS | Không chỉnh Mobile; giao Gia Bảo/Mai Trinh xác nhận expected images/CI. |
| Chrome E2E demo | Bài `backend/demo-web/browser-check.js` chạy với Chrome ở `http://127.0.0.1:4317`; xác minh refund 40.000₫ từ sale split 40.000₫ CASH + 60.000₫ transfer, reversal/sổ, tổng hợp, tải PDF/XLSX/CSV; ảnh tại `backend/demo-web/screenshots/` | Đây là sandbox PostgreSQL fixture, không phải Sales refund endpoint production hoặc khai thuế thật. E2E assertion kiểm tra số hiển thị so với response. |
| Hiệu năng | Benchmark CI run [50691415560](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50691415560): 100k ledger page p50 25.58ms / p95 25.79ms; aggregation p50 13.82 / p95 14.12ms; snapshot p50 17.62 / p95 24.17ms | Một runner PostgreSQL 16, mẫu ít; không phải SLA. CSV 1k: precision 100%, recall unique 100%, recall tính cả ambiguous 85.71%, coverage 60%; không xác nhận tiêu chí ≥80% vì BA chưa chốt mẫu số. |

Demo đang chạy tại [http://127.0.0.1:4317](http://127.0.0.1:4317) và đã mở Chrome. Backend demo dùng PostgreSQL loopback riêng theo `backend/demo-web/DEMO-ENV.ps1`; giữ cửa sổ Chrome và server mở. Hướng dẫn chạy lại: [README-DEMO.md](../../demo-web/README-DEMO.md), kịch bản mentor 5 phút: [DEMO-SCRIPT-5MIN.md](../../demo-web/docs/DEMO-SCRIPT-5MIN.md). Không gọi `STOP-DEMO.ps1` khi người dùng còn đang xem vì script đó dừng cả PostgreSQL cluster demo.

### API/schema và giới hạn bàn giao

Backend tích hợp hiện có Ledger CRUD/list/filter/cursor, Sales accounting adapter/idempotency/reversal/refund sandbox, CSV statement import/suggestions/confirm/unmatch, period summary, persisted Tax Draft Snapshot/freshness, tax config parser v2/Tax Engine sandbox, tax period/export/alerts/reminders sandbox, Reports endpoints và migration rehearsal. Schema PostgreSQL được quản lý bằng migration của repo; không chạy migration production. API được đối chiếu trong `api/openapi.yaml`, các endpoint nháp và sandbox giữ trạng thái draft.

PR #83 vẫn Draft và không được review/approve. PR #92 (`codex/integration-ledger-tax-reports`, HEAD `cb10425c666f27cd360f6b7a69e5698ad4349588`) cũng Draft; các test CI Backend/OpenAPI thành công, nhưng pipeline tổng thể còn fail ở Sales/Catalog và Mobile như bảng trên. Không thể coi toàn hệ thống đã xanh hoặc công việc cá nhân 100% hoàn tất.

### Các xác nhận còn cần thiết

- **Ngọc Thái (BA):** gửi bản hợp nhất/rule table có phê duyệt, mapping 6 nhóm + activity_code, tính B0–B3, chi phí, rounding, multi-sector, vượt ngưỡng giữa năm, kỳ/hạn và mẫu; xác nhận TV-07…TV-17 hoặc cập nhật file để có các vector còn thiếu; đánh giá NĐ398/NĐ421 và văn bản sửa đổi mới.
- **Giảng viên/chủ trì nghiệp vụ:** xác nhận các ADR-019/020/021, xử lý đúng mốc, công thức/chi phí và số đã khai; xác nhận biểu mẫu pháp lý cần xuất.
- **Quang Dũng:** sửa/giải thích hai lỗi test Sales/Invoice; chốt contract Sales refund/outbox, sector/product/payment/offline timestamp và Auth/Household claims.
- **Mai Trinh/Gia Bảo:** review Mobile golden failures, contract model/refresh/retry.
- **Tấn Tài:** review PR #83/#92 và xác nhận test evidence; không có approval nào do tác giả tự tạo.

**Kết luận:** phần Ledger & Tax demo và kỹ thuật có evidence tốt để mentor review. Chưa đủ căn cứ kết luận nghiệp vụ thuế chính thức, chưa đủ để claim full acceptance/merge, vì rule-to-law clause mapping và vector BA còn thiếu, PR đang Draft, và hai nhóm CI liên quan Sales/Catalog + Mobile còn fail.

### Cập nhật cuối phiên — 22/12/2026, Chrome E2E và refund

Bổ sung kiểm chứng sau checkpoint trước: demo sandbox PR #83 đã được khởi động lại trên `http://127.0.0.1:4317` với PostgreSQL riêng; Chrome vẫn mở và server được giữ chạy. Đã sửa khởi tạo proposal refund chạy lặp bằng DDL idempotent, mở route nghiệm thu case 12 và đồng bộ assertion trạng thái JWT với response backend. Đây là sửa lỗi setup/test demo, không thay đổi module Sales.

Browser E2E Chrome chạy PASS trên chính demo này: 15 route; 12/12 kiểm tra giao diện; hoàn 40.000₫ từ giao dịch split CASH 40.000₫ + chuyển khoản 60.000₫; dòng bán gốc còn nguyên, refund/reversal phản ánh doanh thu ròng; Ledger filter, CSV replay/match/unmatch, OCR, snapshot fresh→stale, JWT/RBAC, household isolation, concurrent idempotency, migration rehearsal và Reports được kiểm tra. UI báo cáo và bảng tax đối chiếu với payload API. PDF, XLSX, CSV đều trả HTTP 200, MIME/đuôi file phù hợp và browser xác nhận download thành công; dữ liệu giữ nhãn `BẢN NHÁP`, `official=false`. Không có lỗi JS, HTTP/API bất ngờ; HTTP 422 của sale 0₫ là từ chối mong đợi. Ảnh mới ở `backend/demo-web/screenshots/01-dashboard.png`, `02-bank.png`, `03-snapshot-fresh.png`, `04-snapshot-stale.png`, `05-mobile.png`, `06-acceptance.png`, `07-tax-scope.png`, `08-split-payment-reversal.png`, `09-refund.png`.

Kiểm thử backend Ledger/Tax chạy lại sau thay đổi đạt 115 PASS / 0 FAIL / 2 SKIP (117 tổng). Hai skip là test PostgreSQL disposable schema được guarded theo biến cấu hình riêng; suite đang chạy dùng PostgreSQL test fixture cho các test thực tế, gồm concurrency/refund/rollback/Tax. Build PASS (được gọi bởi `npm run test:ledger`); test này không bao gồm lại toàn bộ lint, unit suites, reports, migration command và audit. Lần gần nhất full `RUN-TESTS.ps1` đã đạt theo bảng ở trên; lint có cảnh báo không thuộc phạm vi về biến `deviceId` của Sales. Không có bằng chứng CI GitHub mới cho commit local này cho đến khi push và workflow hoàn tất.

Bảng trạng thái cũ ở các mục trước tài liệu phản ánh checkpoint lịch sử và có ghi một số đánh giá cũ rằng demo còn 4 ngành/chưa có refund. **Mục này là trạng thái demo hiện hành tại checkpoint Chrome cuối:** sáu nhóm và preview B0–B3 đã có trong PR #83, refund có adapter sandbox, nhưng không phải production Sales refund contract. Phần pháp lý vẫn chưa được xác minh từ toàn văn điều khoản: nguồn BA giữ `DRAFT_UNVERIFIED`; portal metadata không đủ để khẳng định công thức/biểu mẫu; BA vector TV-07…TV-17 còn thiếu. Không bật phép tính chính thức và không coi Browser E2E là nghiệm thu pháp lý.

## V16 checkpoint — PR #92 integration and final blockers

### Source/PR state

All remote branches were fetched at this checkpoint (64 remote branches). Latest BA branch `origin/ngoc-thai/BA-lead` remains at `e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9`; `tax/tax-params.v1.json` is schema 2, version `2026.2-draft`, status `DRAFT_UNVERIFIED`. The BA vector CSV has a header and TV-01…TV-06 only; TV-07…TV-17 are absent from the fetched BA refs. No code or document promotes the parameter set to approved.

Open PRs reviewed include #58, #73, #75–#92. PR #92 remains Draft, base `main`, current head `df3f1eb1c4d3fb3dc9071448b9a1022a6ce25e1c`; no review was fabricated. The integrated branch contains the existing Sales/Auth/Invoice/Catalog, Reports, Tax v2, export, alerts/reminders, Ledger refund and demo work. PR #83 remains a separate Draft demo PR on `codex/tax-alerts-reminders-impl`; its head at the last push is `2edbfaa570799532c5cd31dd73bcd8501808f526`. PR #76/#83 Reports and #78/#82 Mobile overlap remain integration review items; this checkpoint does not create new PRs or merge to main.

### PR #92 regression fixes

- `d53a9d2f5def5f78c150690e60adb7f3c2aba30a` changes the Sales integration fixture from `APPROVED` to `DRAFT_UNVERIFIED` and removes only the fixture draft. This preserves the DB guard that makes approved parameter rows immutable; the test is for Ledger writes in a confirmed period, not tax approval.
- `df3f1eb1c4d3fb3dc9071448b9a1022a6ce25e1c` makes the Invoice outbox claim integration test deterministic against a shared queue: it makes its fixture job oldest due, then checks its own lease predicate instead of claiming and mutating an unrelated queue item.
- Both changes were exercised against a separate PostgreSQL 16 test container. The Backend Sales and Inventory CI workflow passed at [run 51118851833](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118851833); CI/OpenAPI passed at [run 51118851671](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118851671). Backend Ledger/Tax is [run 51118852116](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118852116) and includes PostgreSQL 16, production audit, migration rehearsal, demo and benchmark. Confirm each status on the link before treating it as final.

### Mobile Golden status

The fetched refs and Git object history contain no PNG baseline matching the Auth golden paths. `mobile/.gitignore` deliberately excludes `test/**/goldens/` and `test/**/failures/`; CI reports missing comparison files for the Auth golden tests, not a visual pixel mismatch. Flutter SDK is unavailable in the local Windows environment, so no baselines were generated without a Flutter render or design comparison, and no ignore rule was weakened. The PR #92 Mobile workflow runs `flutter analyze` and full tests; current run is [51118852098](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118852098). The proposal job fails on missing golden files; the base job was still running at the time of this note. This needs Mobile owner review and a reproducible baseline capture under the workflow's pinned Flutter/font/screen environment. Do not commit failure diffs or auto-update goldens in CI.

### Tax/legal and production boundaries

Technical Tax Engine support remains sandbox-only for BA v2 draft policies. The fetched BA source is a secondary summary; the official portal metadata links and effective dates are documented above, but the portal PDFs available in this audit were scanned and their complete clauses/rate tables could not be text-verified. The 2026 amendments, exact sector mappings/rates, threshold crossing, expense eligibility, due dates and official form revisions still need BA/lecturer or legal confirmation. Production Sales refund contract, shared migration numbering, offline timestamp basis, and Auth/Household claim contract need Quang Dũng. Mobile model/retry contract and Golden baselines need Mai Trinh/Gia Bảo. Tấn Tài should review test evidence and PR changes; none of that review is implied by this handoff.

### Remaining acceptance work

1. Obtain and record BA-approved rules and complete official vectors (including TV-07…TV-17), then independently compare applicable full legal texts and current amendments before any official tax mode.
2. Capture and review the missing Mobile Auth Golden baselines in the pinned Flutter environment, add only approved baseline files and run clean-checkout Flutter tests.
3. Verify final GitHub Actions on the exact PR #92 head and get required peer review; PR stays Draft until then.
4. Coordinate production migration sequence/numbering and confirm Sales/Auth/Household contracts. No production migration or deployment was performed.


### Kết quả Actions đã hoàn tất trên PR #92 — HEAD `df3f1eb1c4d3fb3dc9071448b9a1022a6ce25e1c`

- [CI/OpenAPI run 51118851671](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118851671): PASS.
- [Backend Sales and Inventory run 51118851833](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118851833): PASS. Cả test cleanup tham số tax và claim Invoice Outbox từng lỗi đều qua; workflow cũng chạy PostgreSQL fixture, Sales/Invoice/Catalog/Auth, Reports integration và Auth constraints.
- [Backend Ledger and Tax run 51118852116](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118852116): PASS, gồm lint/build, test, PostgreSQL 16, production dependency audit, migration rehearsal, Ledger demo hai lần và benchmark CSV/Ledger scale.
- [Mobile Flutter run 51118852098](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51118852098): Flutter analyze PASS ở cả hai job; full test chưa đạt. Base: **747 pass / 21 fail**; proposal: **761 pass / 21 fail**. 21 lỗi là file golden Auth không tồn tại (`goldens/*.png`), không phải so sánh pixel thất bại. PR #92 vẫn Draft và không đủ điều kiện review-ready đến khi team xử lý baseline.

PR #92 có hai commit sửa test: `d53a9d2f5def5f78c150690e60adb7f3c2aba30a` và `df3f1eb1c4d3fb3dc9071448b9a1022a6ce25e1c`. PR #83 vẫn HEAD `2edbfaa570799532c5cd31dd73bcd8501808f526`, Draft; CI, Backend Ledger/Tax và OpenAPI PASS. Web Demo vẫn nghe ở 4317.

### Tax follow-up — BA v2 source-backed regression (2026-12-22)

- Re-read `origin/ngoc-thai/BA-lead@e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9`: the v2 rules Markdown contains worked examples TV-14 through TV-17 and boundary examples TV-04 through TV-10; its CSV currently contains TV-01 through TV-06 only. TV-11 through TV-13 do not have complete source vectors in either file. Existing DV tests are derived from the stated formula and remain labelled as derived.
- Added a regression that loads the raw repository `tax/tax-params.v1.json` through `adaptBaTaxParameterV2` and runs the Markdown worked examples for multi-sector allocation, FLOOR rounding, and cumulative Q3/Q4 catch-up. This guards both the BA-source adapter and engine output; it does not promote the config or assert official legal correctness.
- The source JSON remains `2026.2-draft` / `DRAFT_UNVERIFIED`; legal basis entries remain `verified: false`, and ADR-019/020/021 remain `PROPOSED`. The Markdown itself says its legal summaries were not checked against full texts and lists unresolved lecturer questions. A BA statement that business rules are settled is recorded as input, but is not sufficient repository evidence to rewrite those explicit approval/legal fields. Sandbox calculate/confirm, draft returns, alerts and reminders remain `official=false` / non-delivered.
- Verification on the PR #92 integration branch: `npm test` passed (unit: 32 suites passed, 9 skipped; 268 passed, 93 skipped; Ledger/Tax against isolated PostgreSQL 16: 132 passed, 0 skipped; Reports unit suite: 4 passed, 1 PostgreSQL case skipped). Separately, `npm run test:reports:postgres` passed against the isolated PostgreSQL 16 `taxbook_sales_test` database, and `npm run test:migrations` passed all 3 rehearsal cases against its `taxbook_tax_test` database. `npm run lint` exited 0 with one existing unused `deviceId` warning in Sales integration test. The 93 unit-test skips are existing suite-level skips; no test was disabled or altered to obtain a pass.
- Existing `tax-engine-v2.test.ts` covers TV-01…TV-06 from the CSV and Markdown-derived TV-07…TV-10, TV-14…TV-17, plus derived cases for all six sectors, boundary transitions, eligibility, refunds/cancellations and rounding. No source values were invented under official TV-11…TV-13 identifiers.

## Current handoff addendum — 22/12/2026

### BA statement and tax status

Lê Hoài Bảo reports that Ngọc Thái confirmed `docs/tax-rules` is complete and correct
for the project's business rules. This is recorded as a user-provided project statement;
it is not a GitHub review, signed approval, or independent legal verification. The source
`tax/tax-params.v1.json` remains schema 2, version `2026.2-draft`,
`DRAFT_UNVERIFIED`; `legal_basis.verified` remains false and ADR-019/020/021 remain
proposed. The code does not activate official tax output.

The BA rules Markdown provides TV-04…TV-10 boundary examples and TV-14…TV-17 worked
examples; the BA CSV provides TV-01…TV-06. TV-11…TV-13 do not have complete published
vectors in the fetched BA files. Tests for these cases must stay named as derived
vectors and cite the source rule/formula; no official vector or expected outcome is
invented. Backend regression adapts the raw JSON and checks sector rates and the
source-backed worked examples. The demo displays six sectors and B0–B3 directly from
the validated backend config while clearly separating those source values from its
sandbox calculation fixture.

### Latest browser evidence

Latest Playwright/Chrome browser run used the isolated demo on port 4318 so the user's
existing 4317 session was not changed. It passed all six industry posting cases,
cash-only/transfer-only/split payment balance, a clean reset, the exact 150,000 VND
grocery transaction with 0 cash and 150,000 QR transfer, PostgreSQL persistence exactly
once, duplicate retry, Dashboard totals, locked-period 409, and second-household
isolation after create/switch. It also exercised the existing Ledger, refunds, CSV,
snapshot, acceptance, tax draft, alerts/reminders, exports, and reports scenarios;
PDF/XLSX/CSV browser downloads succeeded. No unexpected JS or HTTP errors were seen.
The existing 12 acceptance checks each ran in a separate disposable schema. These are
not evidence that every action ran against the user's preexisting session on 4317.
Screenshots `07-tax-scope.png` and `11-sales-150k-transfer.png` contain current
configuration/sale evidence. The user's 4317 server and Chrome tab were not stopped.

### Current PR/CI boundary

PR #92 remains open and Draft; no review or approval is implied. PR #83 remains separate
and Draft. Before the new demo/mobile commits, PR #92 head was
`f17afe40f3043a59beece226d362ebdd08dca441`. The previous CI at that SHA had Backend
Ledger/Tax, Sales/Inventory and OpenAPI success, while both Flutter base/proposal jobs
failed on 21 missing Auth golden assets each; `flutter analyze` passed. Current source
adds explicit demo config coverage and all-six-sector/household browser regression.
Final Actions statuses must be read again after these commits are pushed.

Flutter 3.50.4 is pinned in CI/documentation. No matching PNGs existed in fetched Git
history, so the 21 candidate PNGs were rendered in GitHub Actions under that pinned
runner and committed as **proposed baselines**. They are not visually approved by Gia
Bảo/Mai Trinh. CI does not auto-update them: the base and proposal suites compare against
the same tracked candidate images. Visual changes remain measurable, and the Mobile
owners still need to confirm that these are the intended design states.

### Current files/checkpoints

- `8ed84cd24e111899b92431772f2547044cbb1e33` — source JSON six-sector rate regression.
- `f17afe4f3043a59beece226d362ebdd08dca441` — API-provided BA v2 tax coverage in demo.
- `7d1743f` — browser UI comparison, all-six-sector/payment and household E2E, two
  screenshots.
- `a36260d` — demo README, browser evidence report, BA statement and handoff addendum.
- `0553df4` — pin Flutter 3.50.4 and create a temporary golden-render workflow.
- `ccbaf2f` — add 21 proposed Auth golden images rendered by the pinned GitHub runner.
- Current pending commit: remove auto-update CI and compare both base/proposal against
  the tracked candidate assets. Verify its CI before recording final result.

Remaining release blockers are unchanged: required peer review, official legal/rule
approval and form validation, Flutter golden visual confirmation, and cross-team
Sales refund/offline/Auth-Mobile contracts. No main merge or production action was
performed.

### Commits in this continuation

All seven commits below are on `codex/integration-ledger-tax-reports` / PR #92 and use
the configured Lê Hoài Bảo Git identity:

| Commit | Change |
|---|---|
| [`8ed84cd24e111899b92431772f2547044cbb1e33`](https://github.com/ThaiThanhhh/taxbook-pos/commit/8ed84cd24e111899b92431772f2547044cbb1e33) | Regression asserts all BA v2 rates from source JSON. |
| [`f17afe40f3043a59beece226d362ebdd08dca441`](https://github.com/ThaiThanhhh/taxbook-pos/commit/f17afe40f3043a59beece226d362ebdd08dca441) | Backend exposes validated BA tax coverage in demo state; UI renders it. |
| [`7d1743f4c48d3714bf4523f6676386da00828a9d`](https://github.com/ThaiThanhhh/taxbook-pos/commit/7d1743f4c48d3714bf4523f6676386da00828a9d) | Browser E2E for all six sectors, payment cases, config/UI agreement, and household isolation; screenshot evidence. |
| [`a36260d991dd3138fd7574f1d42a7a86566d386a`](https://github.com/ThaiThanhhh/taxbook-pos/commit/a36260d991dd3138fd7574f1d42a7a86566d386a) | Handoff and demo evidence records. |
| [`0553df413633040bf506a295f51991f3591d3201`](https://github.com/ThaiThanhhh/taxbook-pos/commit/0553df413633040bf506a295f51991f3591d3201) | Pin Flutter 3.50.4 and render temporary baseline candidates. |
| [`ccbaf2febda6f60c29bd6b350f725b3297b5c586`](https://github.com/ThaiThanhhh/taxbook-pos/commit/ccbaf2febda6f60c29bd6b350f725b3297b5c586) | Track 21 candidate Auth goldens generated on pinned CI runner; pending visual owner sign-off. |
| [`48de7ce9bdd4905c4f41eba0065747f2d632af09`](https://github.com/ThaiThanhhh/taxbook-pos/commit/48de7ce9bdd4905c4f41eba0065747f2d632af09) | Stop auto-updating goldens; compare base and proposal against tracked candidates. |

### Exact local verification for this head

`backend/demo-web/RUN-TESTS.ps1 -SkipInstall` created a fresh disposable database in
the demo PostgreSQL cluster, ran checks, and dropped only that new database. Build
passed; lint exited 0 with the pre-existing Sales `deviceId` warning; Jest was 32/32
suites, 268 pass and 93 existing skips; Ledger/Tax PostgreSQL tests were 132 pass,
0 fail, 0 skip; Reports were 4 pass, 0 fail, 1 DB-dependent skip; migration rehearsal
was 3/3, including 12-migration history ordering, gap/reorder/replay/checksum, rollback,
concurrency and legacy schema upgrade; demo rehearsal passed with 150,000 VND revenue,
50,000 VND expense and a stale-snapshot transition; `npm audit --omit=dev` found 0
vulnerabilities. Full `npm audit` reports 20 moderate issues in development dependencies
(glob/minimatch/semver/terser/Jest tooling). The proposed bulk `npm audit fix --dry-run`
would change/downgrade dozens of tooling packages, so no unreviewed dependency change
was made.

Browser evidence was repeated on port 4318 (automated suite) and the user's open Chrome
tab on port 4317 (direct UI). The direct UI reset succeeded, the exact 150,000 VND,
0-cash/150,000-transfer sale returned HTTP 200 and appeared in its API-derived UI rows,
then duplicate retry returned HTTP 200 with `duplicate=true`, unchanged 150,000 VND
revenue and unchanged entry count 1. Web process was restarted from current source; the
PostgreSQL cluster remains running. Chrome is left on the Sales screen for inspection.

Latest GitHub Actions at the time of this addendum are attached to PR #92 HEAD
`48de7ce9bdd4905c4f41eba0065747f2d632af09`: [CI/OpenAPI run
51140677173](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51140677173) and
[Backend Sales run 51140676717](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51140676717)
passed; [Backend Ledger/Tax run
51140676716](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51140676716) and
[Mobile Flutter run
51140676718](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51140676718) were
also passed. Mobile full suites: 768 base tests and 782 proposal tests; both analyze jobs
passed. These counts include the 21 proposed Auth goldens and those PNGs still need
visual review by the Mobile owner.

The completed Mobile run on this head reports **768 tests passed on base** and **782
passed on proposal**, with Flutter analyze successful for both. The full run used the
tracked proposed Auth images, not owner-approved designs.

From Ledger/Tax Actions benchmark run 51140676716 (isolated PostgreSQL, 20 repeats),
Ledger page p50/p95 was 0.99/1.38 ms at 1,000 rows, 4.71/4.82 ms at 10,000,
22.09/28.65 ms at 50,000 and 30.16/30.74 ms at 100,000. Aggregation at 100,000 rows
was 21.08/21.61 ms; snapshot was 26.20/27.39 ms. PostgreSQL EXPLAIN ANALYZE output was
also captured. These are one-runner measurements, not a production SLA.

## Mobile integration continuation (2026-12-23)

Latest `origin/main` (`62d35108534839a1a4a505e38eae6825c6409bc3`) was merged into
the PR #92 work branch without conflicts at `60afd1afb84a808d4a6acd4df52383086b4ac937`.
The Gia Bảo and Mai Trinh Mobile changes inspected for this continuation were already
contained in `main`; no duplicate cherry-picks were made. PR #92 is still open and Draft.

The four Auth golden suites now load the app's BeVietnamPro fonts, the pinned Flutter
Material Icons font and `AppTheme`, with the debug banner disabled to match `Dt13App`.
The 21 regenerated PNGs are tracked as proposals; they are not an approval from Gia Bảo
or another Mobile owner. Flutter 3.50.4 / Dart 3.14.4 full local suite passed **782/782**;
all 23 tests in the four Auth golden files passed again after making the font path use
the `FLUTTER_ROOT` environment set by Flutter. `flutter analyze
--no-fatal-infos --no-fatal-warnings` exited 0 and reported 146 existing info-level
diagnostics (mostly Flutter Material package deprecation notices).

Running the app on the available Pixel 7 emulator exposed an Android build gate:
AGP 9.1.0 was rejected by Flutter 3.50.4, whose minimum is 9.1.1. After updating
`mobile/android/settings.gradle.kts`, the first build passed that gate but stopped on a
generated CMake metadata file lock. Another attempt ran out of disk space. After
pre-caching Android and Windows host artifacts, the debug x86_64 APK built successfully.
The Pixel 7 AVD itself did not start: the emulator required 7,372.8 MB free for its data
partition and reported only 7,217 MB. The APK was saved outside `mobile/build`, but was
not installed or launched. No mobile-to-Backend/PostgreSQL E2E is claimed. Also, the
current `config/env/dev.json` enables Fake Auth and Fake Sync, and no backend is listening
on port 3000. The existing listeners on 4317 and 5432 were left untouched.

The last GitHub Actions result checked before these local-only edits was green on the
merge checkpoint `60afd1a`: backend, Sales/Inventory, OpenAPI/CI, and both Mobile Flutter
base/proposal jobs passed. Actions must be checked again after these commits are pushed.

## Final Mobile CI result for the current PR head

The CI results on current PR #92 HEAD `8e80f1212fe5d67e19729f1f504241a6842c0f7f` are
green: [CI/OpenAPI run 51163953135](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51163953135),
[Sales/Inventory run 51163953147](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51163953147),
[Ledger/Tax run 51163953271](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51163953271),
and [Mobile run 51163953155](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51163953155).
Mobile reports **782/782 proposal tests passed** and **777/777 base tests passed**, with
analyze successful in both jobs. The base job uses the proposed golden test harness,
font asset and images against base application source so it checks the UI revision with
the same test setup; it does not copy proposal application code.

The first cross-platform CI attempt exposed two real test setup issues: the Linux SDK
did not contain the local-only Material Icons path, and Windows-generated screenshots
did not match Linux raster output. A manual Linux candidate workflow (run
51161084757) produced the 21 current Linux PNGs; the Material Icons font is now bundled
with its attribution license so local tests do not depend on a runner-specific SDK
artifact path. These CI-proposed images are visually inspected examples but still need
the Mobile owner's design sign-off.

PR #92 remains Draft, open, mergeable and without recorded review approval. No production
merge was performed. The debug APK build passed, but the Pixel 7 AVD could not reserve
its required data partition, so no app was installed or launched. The local environment
has no backend on port 3000 and `dev.json` intentionally enables fake Auth and Sync, so
no real mobile-to-PostgreSQL E2E is claimed. The existing demo/web and PostgreSQL
listeners were left untouched.

Continuation commits after the merge checkpoint, all authored as Lê Hoài Bảo:

| SHA | Change |
|---|---|
| `ace3ad9` | Render Auth goldens with app theme and fonts. |
| `1e8419c` | Document Flutter pin and candidate status. |
| `c4332b3` | Refresh compatible Flutter lockfile entries. |
| `01f79a7` | Raise Android Gradle Plugin to Flutter's minimum supported patch. |
| `7bc3b61` | Record Mobile integration verification and limitations. |
| `ddc6307` | Correct `.gitignore` explanation for tracked proposals. |
| `5470af9` | Bundle licensed Material Icons for portable rendering. |
| `39c16ee` | Add manual Linux golden candidate workflow. |
| `4b65b3a` | Replace 21 screenshots with Linux-rendered proposals. |
| `fdd3577` | Compare base and proposal with the same Auth test harness. |
| `8e80f12` | Record final Mobile CI and emulator limits. |

## Cập nhật hoàn tất cuối (2026-12-23)

PR #92 is the active integration PR. All four required workflows pass on current PR HEAD `a05300726fb6db6bd3392608b462f95e8186ce11`: CI/OpenAPI, Sales/Inventory, Backend Ledger/Tax and Mobile. Run links and test counts are documented in [FINAL_TEST_REPORT.md](FINAL_TEST_REPORT.md). PR #92 is not merged; no reviewer approval is claimed.

The live browser demo at `http://127.0.0.1:4317/#sales` passed the exact QR-only scenario: Tạp hóa Hoa Mai, 150,000 VND total, cash 0, transfer 150,000. It was created once, survived page reload, and retry was deduplicated without changing ledger totals. Full browser acceptance passed 12/12 against isolated PostgreSQL schemas; see [FINAL_ACCEPTANCE_LE_HOAI_BAO.md](FINAL_ACCEPTANCE_LE_HOAI_BAO.md). Screenshots are stored in `backend/demo-web/screenshots/`.

The Ledger/Tax, migration and sandbox results are technically verified within the cited test scope. Mobile real-device E2E is still blocked by AVD disk allocation and the lack of a backend listener on port 3000; the development config uses fake Auth/Sync. The 21 Auth goldens remain candidate baselines awaiting Mobile owner sign-off. Production dependencies passed the audit command; 20 moderate development/tooling advisories remain. Draft tax settings, reminders and return templates are not presented as legally approved. See [FINAL_MOBILE_QA_LE_HOAI_BAO.md](FINAL_MOBILE_QA_LE_HOAI_BAO.md) for Mobile limits.

Commit `5667537b5dce2020b087652139442d3b4612fe50` refreshed eight demo screenshots, including `11-sales-150k-transfer.png`. Final test/benchmark and exact pass/skip accounting is in [FINAL_TEST_REPORT.md](FINAL_TEST_REPORT.md).

## Auth golden acceptance

Nghiệm thu riêng 21 Auth golden được ghi trong [FINAL_AUTH_GOLDEN_ACCEPTANCE.md](FINAL_AUTH_GOLDEN_ACCEPTANCE.md). Owner xác nhận phone+PIN rồi OTP là đúng nghiệp vụ. Golden tests hiện bao phủ route legacy `/login/phone`, không bao phủ route mới `/auth/login`; hình ảnh khớp code/test legacy nhưng Figma gốc không có để xác nhận pixel. Có mismatch Mobile Auth API thật: Mobile gửi raw OTP/legacy paths, Backend yêu cầu challenge và Firebase ID token; không có Firebase client/config hoặc sandbox proof adapter. Cần xử lý hợp đồng tích hợp với chủ Mobile/backend; không tạo token giả trong production và không nhận approval thay người review.

**Hợp đồng multipart OCR:** Mobile và OpenAPI gửi trường `image`; AI route trước đây chỉ nhận `file`, nên request Mobile thật bị 422 trước khi OCR chạy. Route đã được chỉnh nhận alias `image` theo OpenAPI và test endpoint được cập nhật. Bằng chứng local: `python -m pytest ai/tests -q` — 109 passed, 1 cảnh báo deprecation từ Starlette/httpx. Kết quả này không xác nhận OCR bằng backend production.

## Tích hợp Auth Mobile V4 (2026-12-23)

Đã fetch PR #58 của Quang Dũng. Hai commit mới hơn checkpoint nhánh PR #92 là `b3166d65218f1c15b7562fcdf50265632af3c5d1` (Firebase login, registration, household onboarding, refresh rotation và test) và `5ca0a21dd4da9a136f22f56c0a9b3af0a93edc81` (fixture Auth/secret scanner CI). Cả hai được giữ nguyên tác giả và đưa vào PR #92 bằng merge commit `4aeec2e5b2e544f964b39faf86b50c4a389b36d9`. PR #58 vẫn Draft và chưa merge.

Merge có một conflict tại `mobile/android/settings.gradle.kts`: giữ AGP `9.1.1` của nhánh tích hợp (đã nâng để đáp ứng Flutter) và thêm Google Services plugin `4.4.4` của nhánh Dũng. Lần CI đầu trên merge commit phát hiện `firebase_options.dart` chưa được commit/được tạo, làm `flutter analyze` lỗi. Commit `a21ba1a066622dba5af88f3e122bad483d030864` bổ sung loader qua `FIREBASE_*` dart-defines và chỉ áp dụng Google Services Gradle plugin khi local `google-services.json` tồn tại. Không có Firebase project values hoặc SMS thật được đưa vào repository. Khi `ENABLE_FAKE_AUTH=true`, app không khởi tạo Firebase; khi bật Firebase thật mà thiếu options, app báo rõ các define còn thiếu.

Mobile source có `LoginApi`/`LoginCoordinator` và `RegistrationApi`/`RegistrationCoordinator`: luồng Android dev khi tắt fake auth gọi `/auth/login`, `/auth/register/start`, `/auth/otp/verify` với `challenge_id` + `firebase_id_token`; Household API gọi `/households/me` và `/households/me/onboarding`. `auth_api.dart` còn legacy adapter cho route/test cũ; nó không được dùng bởi nhánh Firebase-enabled của `LoginPage`. Firebase-enabled hiện bị giới hạn Android dev; staging/iOS runtime chưa được nghiệm thu qua Firebase thật.

Kiểm thử workstation sau merge: `npm ci`, lint, build, `npm test` và `npm run test:households` đạt; household test riêng 20/20. `npm test` ghi nhận 93 test Jest và 3 test node bị skip do không có fixture PostgreSQL trong lệnh local, không xóa/skip test mới; PostgreSQL, migration, audit và benchmark được giao cho CI cô lập. Local không có Flutter SDK. Trên SHA `a21ba1a`, CI/OpenAPI, Backend Sales/Auth và CI chung đã PASS; Backend Ledger/Tax và Flutter full suite base/proposal còn đang chạy tại thời điểm cập nhật tài liệu. CI proposal trước đó trên `4aeec2e` lỗi duy nhất do thiếu `firebase_options.dart`; đã sửa và chờ workflow mới xác nhận. `auth-golden-candidates` chỉ chạy khi manual dispatch và bị skip trong pull_request.

Chưa có Firebase project client defines cho sandbox để chạy Flutter→Firebase→Backend→PostgreSQL E2E; Auth unit tests dùng Firebase test double, backend integration dùng verifier test. Cần cung cấp project test Firebase options và cấu hình Android phù hợp (không gửi SMS thật), rồi chạy E2E tích hợp; đây không phải approval nghiệp vụ. 21 golden vẫn là kiểm tra route/widget hiện có, không thay thế golden mới cho `/auth/login` hoặc xác nhận Figma.


## Bổ sung kiểm chứng PR #58 (2026-12-23, HEAD `e0c3238`)

Đã kiểm tra lại hai commit mới của Quang Dũng sau fetch (`b3166d6`, `5ca0a21`) và giữ nguyên chúng trong merge commit `4aeec2e`. PR #92 đang dựa trên `main`, mở ở trạng thái Draft, chưa có review decision; không merge main.

Hai lỗi integration có bằng chứng từ Flutter CI tại `a21ba1a` được xử lý: household contract/migration chỉ nhận năm nhóm dù Mobile và BA dùng sáu, và hai secure storage tests còn giả định token access được ghi tách khỏi refresh session. Commit `1475b01` mở rộng DTO/OpenAPI/DB qua migration forward `015_household_other_sector.sql`, với test household `OTHER`; commit `e0c3238` thay đổi storage tests để lưu phiên nguyên tử và kiểm chứng không thể thay riêng access token.

Local evidence: `npm run test:households` đạt 21/21; `npm run test:ledger` đạt 130, skip 2 PostgreSQL tests; `npm run test:reports` đạt 4, skip 1 PostgreSQL test. `npm run test:migrations` chưa chạy được vì môi trường workstation không có `TEST_DATABASE_URL`; runner từ chối dùng `DATABASE_URL`. OpenAPI lint hợp lệ, có 24 warning existing. CI chung và Backend Sales/Inventory/Backend Ledger & Tax tại `e0c3238` đều PASS; Mobile full suite đang chạy tại thời điểm ghi nhận. Không có Flutter SDK local.

## Cập nhật self-acceptance V3 — xác minh HEAD `dfee97c` (23/12/2026)

**GitHub:** PR #92 mở, Draft, base `main`, mergeable; chưa có review decision. Không merge vào main.

**Auth:** chủ sản phẩm xác nhận quy trình đăng ký bằng điện thoại → OTP xác minh → đặt PIN → đăng nhập bằng PIN; quên PIN/đổi số cần OTP. Đã đối chiếu Mobile `LoginCoordinator`/`RegistrationCoordinator` và Backend Auth challenge/Firebase proof, PIN endpoint, household onboarding và refresh rotation. Tích hợp hai commit của Quang Dũng `b3166d6` và `5ca0a21` bằng merge commit `4aeec2e`, không sửa PR #58 (vẫn Draft). Firebase-enabled client chỉ chạy Android dev; không có Firebase test configuration để xác nhận OTP SMS E2E và không gửi SMS thật. Backend Auth CI dùng verifier test double.

**Mai Trinh:** PR #18 (daily profit), #19 (top products), #21 (Ledger screen) và #25 (Tax screen) đã merge; nhánh của Mai cho reports daily-profit, top-products và tax-calculation là ancestor của nhánh tích hợp. PR #23 OCR cũng đã merge. Không cherry-pick lại. Flutter suite kiểm tra UI/repository contracts; chưa có kết nối Flutter runtime tới backend sandbox chung nên không tuyên bố Mobile→PostgreSQL E2E.

**Sửa mới trên PR #92:** `1475b01` thêm `OTHER` vào household validation/OpenAPI bằng migration forward `015_household_other_sector.sql` và integration/DTO tests; `e0c3238` cập nhật secure-storage regression test cho atomic access/refresh session; `dfee97c` đổi fixture ngành không hợp lệ từ `OTHER` sang `UNKNOWN`. Lần CI `e0c3238` có 950 pass/1 fail vì fixture cũ đó; đã sửa và CI xanh trên `dfee97c`.

**Kết quả CI trên đúng HEAD `dfee97c464670928b933bfc9fbf2ae5c5fb5cc8f`:** [CI 51364634898](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634898), [Backend Sales/Inventory 51364634973](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634973), [Backend Ledger/Tax 51364635048](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364635048), [Mobile Flutter 51364634875](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634875) đều SUCCESS. Flutter base 777/777, proposal 951/951; analyze exit 0 với flags `--no-fatal-infos --no-fatal-warnings` (có diagnostic info/deprecation). Backend Jest 283 passed, 93 skipped; real PostgreSQL workflow, migration rehearsal, demo hai lần, benchmark và production audit đều thành công; production audit ghi 0 vulnerabilities. 93 Jest skip còn lại là các test có điều kiện/fixture ngoài phạm vi lệnh suite; xem log workflow cho danh sách. `auth-golden-candidates` bị skip do chỉ chạy khi dispatch thủ công, không phải test thất bại.

**Workstation:** household integration tests 21/21; Ledger 130 pass/2 skip; Reports 4 pass/1 skip. Migration rehearsal local không chạy vì không cấu hình `TEST_DATABASE_URL`; không có fallback sang `DATABASE_URL`. CI PostgreSQL isolated đã chạy rehearsal thành công.

**Giới hạn:** không có cấu hình Firebase sandbox để chạy OTP client thật; không có Mobile-to-Backend shared sandbox proof. 21 golden là candidate technical baselines, chưa có Figma/source design để ký duyệt pixels. PR #92 vẫn cần review nhóm; không nhận approval thay reviewer.

## OCR ownership handoff to PR #94 (23/12/2026)

Theo thông báo của Thái Văn Thành, PR #94 (`feature/ai-service`, HEAD `a095a2bdbc9368873aea6b885e11e4d02d0ecfc2`) là bản sửa OCR/ErrorEnvelope theo OpenAPI. PR #94 đang OPEN + Draft, chưa merge. Vì vậy hai thay đổi trùng trong PR #92 đã được hoàn tác bằng revert commits `7caacfe` (revert `93f6673`) và `b84e088` (revert `db4d27a`), không rewrite history/force-push. PR #92 hiện nhận lại behavior AI trước hai bản sửa; **OCR OpenAPI chưa được tích hợp cuối và không được tính PASS**. Chỉ xác nhận lại sau khi #94 merge và được đưa vào nhánh tích hợp.

Sau revert: `uv run --isolated --with-requirements ai/requirements.txt -- python -m pytest ai/tests -q` đạt 109 passed, 1 Starlette/httpx deprecation warning; test này xác nhận suite hiện tại, không xác nhận field `image` theo OpenAPI.

Đã thêm [REPORTS_DEMO_GUIDE_THANH.md](REPORTS_DEMO_GUIDE_THANH.md) để hướng dẫn `REPORTS_MODE=DEMO`, chạy NestJS, Base URL, JWT/household scope, mẫu response và luồng trợ lý AI. Tài liệu cũng nêu ba mismatch hiện có giữa AI BackendClient và Reports API (daily-profit query, `qty`/`quantity`, cashflow response mapping); do đây là module AI và đang thuộc nhánh Thành, không sửa các phần đó trong PR #92.

## Trạng thái sau fetch main mới nhất

Tại lần fetch tường minh sau cùng, `origin/main` là `52a8a728b11237c8f77bb52e81ffb21b66991a44` (merge nhánh Gia Bảo); PR #94 vẫn OPEN/Draft ở `a095a2b`. PR #92 head `60c7b592` đang bị GitHub đánh dấu DIRTY so với main. `git merge-tree` xác định bốn xung đột Mobile: `mobile/lib/core/db/app_database.dart`, `mobile/lib/features/sync/data/sync_providers.dart`, `mobile/lib/features/sync/domain/sync_coordinator.dart`, `mobile/test/features/sales/presentation/f17_invoice_test.dart`. Chúng thuộc cập nhật Mobile trên main, không phải xung đột ở hai revert OCR. Theo điều kiện đã giao, chưa merge main vào PR #92 trước khi PR #94 merge; không tự chọn/ghi đè biến thể Mobile.

Sau hai revert, kiểm tra cục bộ: Python AI suite 109 passed/1 deprecation warning; Backend `npm run lint`, `npm run build`, `npm test` đạt (Jest 283 pass/93 skip, Ledger/Tax 130 pass/2 skip, Reports 4 pass/1 skip). `git push` chưa sinh CI mới trên PR #92; GitHub hiện báo no checks for current branch trong khi base đang conflict. Các CI xanh cuối cùng trước revert là HEAD `be5a81a`; không xem đó là CI sau revert.
## Bàn giao hiện hành — Task 5

- Nhánh #92 đã chứa PR #58 của Dũng tại `a7b0e16` qua `95a673f` (Sales Posting v2, hủy, Full Refund sandbox, Inventory/Auth liên quan). OCR #94 đã vào main và là ancestor của #92. QA #100/#104 của Tài đã được cherry-pick với tác giả gốc qua `55ee981` và `ec347d3`; sau đó cập nhật test Auth theo challenge/OTP.
- Các PR #73, #75, #76, #77, #82 và #84–#91 đều là ancestor của #92. #83 đã được tích hợp theo nội dung Web Demo rồi phát triển tiếp. #78 có phần chồng lấn với nền #82 và các thay đổi Ledger/offline sau đó; kiểm tra phần còn lại riêng, tránh áp lại commit loại golden. #97, #101, #102 và #103 vẫn là nhánh riêng.
- Dũng cần xác nhận kế hoạch route `GET /sync/changes` và review ledger/refund. Thành cần xử lý mapper canonical Tax và nhãn tham số draft trên #97. Trinh cần hoàn thiện M-52/M-61 và các màn Tax còn thiếu. Gia Bảo cần ghép #103 với luồng Auth Firebase, rồi phối hợp chạy Android sandbox. Tài review bằng chứng và test mới. Ngọc Thái/BA cần chốt CSV UAT-09 và bảng UAT-10 trước khi ghi nhận nghiệm thu nghiệp vụ.
- Demo từ `backend/demo-web/START-DEMO.ps1`: tạo giao dịch split, thử gửi lại, hủy giao dịch riêng, hoàn đủ phần còn lại của một giao dịch, ghi chi phí tay và xác nhận OCR nháp, nhập CSV và xác nhận/bỏ khớp, kiểm tra snapshot stale, xem báo cáo và tải tờ khai PDF/XLSX/CSV. Web Demo dùng Ledger fixture trong schema thử nghiệm. API Full Refund của Sales được kiểm thử riêng với PostgreSQL và payout sandbox.
