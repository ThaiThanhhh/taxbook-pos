# Nghiệm thu kỹ thuật Ledger & Tax — Lê Hoài Bảo

## Đối chiếu sau khi #107 vào main tại `1e149e1`

TC-TAX-010 đọc cột theo tên, giữ nguyên bộ BA `2026.3-draft` đủ 19 vector.
Chạy `python tests/tax/test_bang_csv.py` cho 14 PASS, 5 SKIP, 0 FAIL.
TV-14 và TV-16 đến TV-19 được kiểm riêng bằng `test_tv14_19.py` theo kỳ vọng BA cố định.
TV-15 xuất hiện trong cả hai cách kiểm, chỉ tính một lần. Chi tiết trong [báo cáo](FINAL_TEST_REPORT.md).
Xác nhận này chỉ áp dụng cho sandbox với `DRAFT_UNVERIFIED` và `official=false`.

## Nghiệm thu tại main `9e05443`

### Kết quả thuế dùng để nghiệm thu

Bộ BA `2026.3-draft` gồm đủ TV-01 đến TV-19. Nguồn là BA `40f3f69`;
[bộ CSV trong test plan](../../../docs/test-plan/tax-test-vectors.csv)
khớp byte với fixture Backend `ba-tax-test-vectors.2026.3-draft.csv`.
CSV 6 dòng tại main `9e05443` là bản lịch sử của đường dẫn test plan.

| Ca BA | Kỳ | GTGT của kỳ | TNCN của kỳ |
|---|---|---:|---:|
| TV-16 | Q3/2026 | 8.000.000 VND | 1.000.000 VND |
| TV-17 | Q4/2026 | 8.000.000 VND | 2.000.000 VND |

GTGT lũy kế sau Q4 là 16.000.000 VND. Các số trong bảng là kết quả
từng kỳ thuộc phạm vi đồ án. Xem [báo cáo kiểm thử](FINAL_TEST_REPORT.md#bằng-chứng-qa-và-backend-khi-review-110)
để đối chiếu người chạy, SHA và phạm vi kiểm tra.

[Bộ tái hiện TV-14 đến TV-19](QA_BA_TAX_VECTORS_2026_3.md) kiểm cả
19 vector ở engine và sáu vector TV-14 đến TV-19 qua Tax HTTP/PostgreSQL.
TV-14 TNCN tỷ lệ là 2.500.000 VND. TV-18/19 TNCN thu nhập là 15.000.000
và 0 VND. #92 đã merge tại `7fdf0d3`. Review hiện tại của Tài là #110.

### Trạng thái tích hợp

| Hạng mục | Trạng thái | Bằng chứng |
|---|---|---|
| Ledger, Tax, Reports, Gateway | PASS sandbox | PostgreSQL 16: 186 Node và 16 Jest. Tax Engine giữ 19/19 vector BA, khóa thuế chính thức. |
| AI/UAT-14 | PASS sandbox sau merge | #97 đã merge, 475 ca AI đạt. Smoke với Gateway, AI thật và PostgreSQL 16 xác minh Tax/Reports/OCR, 401 và cách ly hộ. |
| Cashflow M-61 | PASS review và merge | #102 vào main tại `3cc565b`. |
| Thuế/chứng từ Mobile | REQUEST_CHANGES | #108 `15a2f01` sai dữ liệu lũy kế khi mở lại kỳ sandbox đã xác nhận. |
| Cashflow theo kênh/CSV Mobile | PROJECT_INTEGRATION_PENDING | #109 `11f0ec9` chờ #108 và xử lý thay đổi byte CSV ảnh hưởng import idempotency. |
| Android/Firebase và triển khai | PROJECT_INTEGRATION_PENDING | Quang Dũng phụ trách Firebase, thiết bị và tích hợp runner Stage2 đã được Tài hoàn thành. Tài review #110. Compose, dữ liệu nâng cấp và TLS còn chờ nghiệm thu. |

Chưa có lỗi Backend thuộc Lê Hoài Bảo cần sửa sau merge. Các kết quả
sandbox giữ `DRAFT_UNVERIFIED`, `official=false` và phạm vi đồ án.

## Cập nhật Final Integration tại main `1fe11a0`

- #101 đã vào main. #102 `90921b6` đã ghép main, đạt 31/31 Reports
  local và CI Flutter proposal 1.102 đạt, 1 skip. Đủ bằng chứng kỹ
  thuật để Bảo xác nhận Approve. #108/#109 còn đồng bộ sau #102.
- #97 `aec84a4` ghép sạch với main có #101, đạt 475/475 AI test và smoke
  Tax/Reports/OCR qua Gateway/PostgreSQL 16. Đủ bằng chứng kỹ thuật để
  Bảo xác nhận Approve. Triển khai AI trên main chờ #97 merge sau
  khi Thành đồng bộ và chạy lại CI.
- Toàn bộ Firebase, Firebase Android, OTP/PIN, tài khoản test và
  Android Firebase E2E do Quang Dũng phụ trách. Bằng chứng Android
  trên bản tích hợp cuối vẫn chờ Dũng. Phần Bảo đã xác minh là
  Backend sandbox và Gateway.
- Backend demo đã kiểm chứng qua loopback, giữ dữ liệu giả lập, guard
  sandbox, `DRAFT_UNVERIFIED` và `official=false`. Xem
  [cách Trinh chạy local](FINAL_HANDOFF_LE_HOAI_BAO.md#backend-demo-cho-trinh).

## Ma trận sau khi #92 vào main (checkpoint lịch sử)

Đối chiếu `main` tại `7fdf0d358` với PR #92 `e1a5206`. Backend, OpenAPI
và các file cấu hình thuế khớp giữa hai SHA. Nguồn phân công và tiêu chí là
[backlog BA](https://github.com/ThaiThanhhh/taxbook-pos/blob/40f3f69/docs/srs/backlog.csv),
[SRS](https://github.com/ThaiThanhhh/taxbook-pos/blob/40f3f69/docs/srs/srs-v1.md),
[ADR](https://github.com/ThaiThanhhh/taxbook-pos/blob/40f3f69/docs/architecture/adr.md)
và [UAT](https://github.com/ThaiThanhhh/taxbook-pos/blob/40f3f69/docs/test-plan/uat.md).
Bảng lưu trạng thái ở checkpoint `7fdf0d358`. Kết quả sau tích hợp nằm ở đầu tài liệu.

| Tiêu chí | Trạng thái | Bằng chứng hoặc phần việc còn lại |
|---|---|---|
| FR-08/09, UAT-05/06, US-09/10 | PASS Backend sandbox | Sales Sync ghi Ledger đúng ngày, replay giữ idempotency, FR-08 và Full Refund có reversal và rollback qua PostgreSQL 16. |
| FR-10, UAT-07/08 | PASS Backend sandbox, PARTIAL Mobile | Chi phí tay, xác nhận OCR và tác động lên Cashflow/Profit đã có test. Trinh đồng bộ #101 và phần OCR/chứng từ trong #108/#109. |
| FR-11, UAT-09, US-13 | PASS theo BA | Bằng chứng benchmark đã lưu: 7.919/8.314 đề xuất đúng (95,25%), 0 sai, 0 tự chốt. Lượt post-merge chạy regression và giữ kết quả benchmark lịch sử. |
| FR-12/13/17/18, UAT-10/11/12, US-14/16/17 | PASS sandbox trong phạm vi đồ án | 19/19 vector BA 2026.3, gồm TV-11 tại engine, TV-16/17 qua HTTP, version pin, snapshot, kỳ khóa, export nháp và audit thuế. ADR-019/020/022 áp dụng trong phạm vi đồ án. Luồng chính thức vẫn trả 409 TAX_POLICY_UNAPPROVED. Audit tổng quát thuộc phạm vi toàn nhóm. |
| FR-14/15, UAT-13, US-15/18 | PASS Backend sandbox, PARTIAL Mobile | Regression Cashflow, Profit, Top Products, ngưỡng và nhắc hạn đạt. CI Mobile trên các nhánh riêng có bằng chứng. Cần nghiệm thu UI trên bản ghép. |
| FR-16, UAT-14 | PASS Gateway, PROJECT_INTEGRATION_PENDING AI | Gateway trên main qua JWT, forwarding và lỗi provider. AI main còn sai contract Reports và trạng thái sandbox. #97 `da75ac2` ghép sạch với main, 475/475 ca đạt. Thành đồng bộ và chạy CI trước khi merge. |
| FR-01/04–07, UAT-01–04/15/16, NFR-01–04 | PASS API sandbox, PARTIAL Android | Auth HTTP 27/27 với verifier fixture, Sales và Invoice Outbox qua PostgreSQL 16. Dũng có bằng chứng thiết bị trên checkpoint riêng. Còn chạy Firebase/PIN, cách ly hộ, offline 20 đơn/độ trễ thiết bị và toàn luồng trên bản ghép cuối. |
| NFR-05/07 | PASS Backend CI, PARTIAL triển khai | OpenAPI và Backend CI main xanh. PostgreSQL 16 sạch áp dụng 29 bước, rehearsal quản lý checksum/upgrade 3/3. Compose hiện có PostgreSQL và Prism. Canonical manifest phát hành, mạng container, cấu hình sandbox và TLS môi trường triển khai còn chờ nhóm. |

**Phạm vi cá nhân** hoàn thành về chức năng Backend sandbox đã giao tại
checkpoint này. **Nghiệm thu toàn nhóm** còn các hạng mục AI, Mobile,
Android/Firebase và triển khai. Chấp thuận của BA cho bộ 19 vector dùng
đánh giá đồ án được ghi theo tin nhắn, giữ `DRAFT_UNVERIFIED`,
`official=false` và `COURSE_EVALUATION_ONLY`.

## Xác nhận BA ngày 28/12/2026

Ngọc Thái đã duyệt phần BA qua tin nhắn tại checkpoint `277b97b`, gồm
OpenAPI, cấu hình thuế `2026.3-draft`, 19/19 vector nguồn `40f3f69` và
số thuế Q3/Q4.
Xác nhận áp dụng cho phạm vi đồ án `COURSE_EVALUATION_ONLY`. Tham số vẫn
là `DRAFT_UNVERIFIED`, kết quả demo có `official=false` và luồng chính
thức trả HTTP 409 `TAX_POLICY_UNAPPROVED`.

TV-11 đạt ở Tax Engine với hoạt động `PROPERTY_RENTAL` được xác định rõ.
Ledger chỉ có mã `RENTAL_AGENT` trả HTTP 422 và nằm ngoài phạm vi demo
đã thống nhất. TV-11 vì vậy có bằng chứng cấp engine. Nghiệm thu Android
E2E vẫn là hạng mục tích hợp riêng. Trạng thái review xem trên PR #92.

Thứ tự merge đã chốt là #92 vào `main` trước, sau đó tích hợp
`ngoc-thai/BA-lead` (`40f3f69`). Khi xử lý xung đột, giữ nguyên
`api/openapi.yaml` và `tax/tax-params.v1.json` ở #92, gồm mã ngành
`OTHER`, năm mã lỗi Tax và response 422 của route xác nhận sandbox.
Lấy `docs/test-plan/tax-test-vectors.csv` từ BA `40f3f69` (blob Git
`658ab632b414d962f827c78a19c2a32141f0e231`). Đây là đúng bản 19 vector
đã nghiệm thu, trùng byte với fixture 2026.3 của Backend.

## Nghiệm thu Sales–Mobile 6A

- PASS — Product API, Catalog/Inventory, Posting v2, FR-08 và Full Refund qua HTTP/PostgreSQL, Pull Sync, Reports và 19/19 vector BA.
- PASS — Flutter Dio/SQLite tới Backend thật, mất ACK, mở lại database, retry cùng identity và một hóa đơn sandbox.
- BLOCKED — Android/Firebase E2E trên bản ghép, cần cấu hình test được cấp cho máy hiện tại. Dũng đã có bằng chứng Android 6A.5.5 trên checkpoint riêng.
- READY_FOR_REVIEW — đối chiếu phạm vi Backend và UI/Auth ghép. Hoàn tiền thật và phê duyệt thuế chính thức ngoài sandbox.

Xem [bàn giao 6A](FINAL_HANDOFF_LE_HOAI_BAO.md#tích-hợp-salesmobile-6a) và [QA Mobile](FINAL_MOBILE_QA_LE_HOAI_BAO.md).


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


## Gate 3 — BA 40f3f69

BA ghi nhận giảng viên chấp nhận TV-01…TV-19 của nhóm làm bộ đối chiếu đồ án
tại mục 10. Backend giữ nguyên `2026.2-draft` để tái hiện checkpoint cũ và
bổ sung `2026.3-draft` cho sandbox. TV-14 cho GTGT 51 triệu, TNCN tỷ lệ
2,5 triệu và TNCN thu nhập 60 triệu. TV-16 (Q3) cho GTGT 8 triệu, TNCN
1 triệu. TV-17 (Q4) cho GTGT 8 triệu, TNCN 2 triệu. TV-18/19 cho TNCN
thu nhập 15 triệu và 0 đồng. TV-11 dùng activity cho thuê bất động sản
thuần trong phạm vi BA, Ledger chỉ có mã chung cần nói rõ loại hoạt động
trước khi tính. Hướng dẫn cấu hình nằm trong [Tax demo API](../../src/modules/tax/DEMO_API.md).

Kết quả Gate 3 thuộc phạm vi đồ án. Cấu hình giữ `DRAFT_UNVERIFIED`,
kết quả sandbox có `official=false` và luồng chính thức vẫn trả
`TAX_POLICY_UNAPPROVED` khi thiếu chính sách được duyệt.

Các số liệu 17 vector ở các mục sau thuộc checkpoint `2026.2-draft`.


## Chốt phạm vi sau checkpoint `0557b2a` (lịch sử)

| Trạng thái | Kết luận |
| --- | --- |
| PERSONAL_SCOPE_COMPLETE | Backend Ledger, Tax sandbox, Reports, AI Gateway, Pull Sync, Sales Posting v2/Full Refund và hợp đồng BA vòng 2 có bằng chứng kiểm thử. Chưa thấy lỗi Backend cần sửa từ QA #105–#107. |
| READY_FOR_REVIEW | #92 đã mở review. #105 chạy 15/15 trên NestJS/PostgreSQL, gồm 100 đơn trong 1,233 giây. Migrations #92 có đường dựng sạch, nâng tiến và rehearsal. |
| WAITING_EXTERNAL | Tấn Tài review #92 và sửa runner #106. Ngọc Thái xác nhận BA vòng 2, quy tắc chuyển phương pháp giữa năm khi vượt 3 tỷ và trường hợp RENTAL_AGENT tương ứng. Giảng viên cung cấp bảng Gate 3. Luồng chính thức vẫn khóa. |
| PROJECT_INTEGRATION_PENDING | #97 `772fe6d` và #101 `0ac59e7` đã approve. #102 `7819341` chờ #101 merge và đổi base. #103 `e0e2491` còn năm xung đột Auth khi ghép #92 và đường xóa sản phẩm cục bộ cần đồng bộ với `is_active=false`. Chưa thấy mã Flutter 6A.1–6A.4 mới của Dũng. APK đã build và cài trên emulator. Đăng nhập Android vẫn cần Firebase test và hai hộ. |

- #58 `a7b0e16` đã nằm trong lịch sử #92. UAT-09 đã đạt theo cách chấm BA. UAT-10 đạt tạm theo 17 vector BA.
- Bản lịch sử của #107 kiểm tỷ lệ sáu ngành, không bao phủ nhiều ngành hoặc khấu trừ số đã khai. TV-14, TV-16, TV-17 dựa trên bộ BA `b56116e`. Chênh lệch phạm vi trên 3 tỷ giữa quyết toán năm và chuyển phương pháp giữa năm cần BA xác nhận trước khi đổi logic.
- Các mục cũ phía dưới lưu bằng chứng theo checkpoint. Dùng bảng này để quyết định bàn giao hiện tại.

## BA vòng 2 (lịch sử tại Backend `c05f5d0`, BA `b56116e`, `2026.2-draft`)

- UAT-09 đạt trên bộ QA theo cách chấm BA. Đề xuất đúng trước bước xác nhận chia toàn bộ dòng, kể cả nhiễu. Kết quả 7.919/8.314 (95,25%), 0 sai, 395 xử lý thủ công. Bộ QA gốc trùng ngày bán. Ca lệch một ngày được kiểm riêng.
- UAT-10 và FR-11 được ghi nhận tạm theo phạm vi BA xác nhận. UAT-10 dùng 17 vector BA với tham số `DRAFT_UNVERIFIED`. Còn bảng Gate 3 của giảng viên và phê duyệt pháp lý.
- Kết quả lịch sử, dùng để tái hiện cấu hình cũ. TV-17 kiểm từ Sales API đến Ledger và Tax trên PostgreSQL. Q3 GTGT 24.000.000 VND, TNCN 1.750.000 VND. Chốt Q3 trong sandbox, phát sinh thêm doanh thu Q4 và đọc lại Q3 giữ nguyên. Q4 GTGT 8.000.000 VND, TNCN 3.500.000 VND.

Ngày cập nhật lần cuối: 2026-12-27

Repository: [ThaiThanhhh/taxbook-pos](https://github.com/ThaiThanhhh/taxbook-pos)  
PR tích hợp: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)  
Nhánh: `codex/integration-ledger-tax-reports`

## Cập nhật review BA ngày 27/12/2026

- **UAT-09 PASS** theo xác nhận của Ngọc Thái. Chấm số đề xuất đúng trước xác nhận trên toàn bộ dòng, kể cả dòng nhiễu. 7.919/8.314 (95,25%), 0 đề xuất sai, 395 dòng thủ công và 0 tự chốt. [Benchmark](LEDGER_BENCHMARK.md).
- **UAT-10 PASS cho 17 vector BA** tại `b56116e` ở phạm vi engine VAT/PIT, khung và kỳ dự thảo. Kiểm tra PDF/XLSX/CSV trên fixture sandbox riêng. Bảng Gate 3 của giảng viên và phê duyệt pháp lý còn mở.
- **Tax chính thức còn chặn.** Runtime trả `TAX_POLICY_UNAPPROVED` cho tính/chốt chính thức. OWNER/ACCOUNTANT tính nháp từ Ledger và kỳ nhập lịch sử. Phiếu INCOME thiếu chứng từ xuất hiện trong `expense_review`. Kỳ trước đã vượt ngưỡng mà thiếu dữ liệu khai trả `TAX_INPUT_UNAVAILABLE`.

## Quyết định bàn giao sau checkpoint `5f92e6f` (lịch sử)

| Trạng thái | Phạm vi |
| --- | --- |
| PERSONAL_SCOPE_COMPLETE | Backend Ledger, Tax sandbox, Reports, Gateway, pull Sync, hợp đồng M-52/M-61 và onboarding đủ sáu ngành đã có bằng chứng kỹ thuật. M-52 chỉ ghi dòng tiền khi có phương thức thanh toán. Migration 026 bổ sung cấu hình còn thiếu và giữ cấu hình đã có. |
| READY_FOR_REVIEW | Đề nghị đưa #92 ra review kỹ thuật khi các check của HEAD bàn giao hoàn tất. Chủ PR quyết định trạng thái Draft. UAT nghiệp vụ và tích hợp toàn dự án được theo dõi riêng. |
| WAITING_EXTERNAL | TC-LED-004 đạt 95,25% đề xuất đúng trên toàn bộ dữ liệu QA. BA UC-11 yêu cầu người dùng chốt hoặc bỏ khớp; cần BA xác nhận cách chấm 80% theo bước đề xuất. UAT-10 cần bảng đối chiếu Gate 3 của giảng viên có phiên bản, đầu vào và kết quả mong đợi. |
| PROJECT_INTEGRATION_PENDING | #97 còn ba lỗi Tax đã ghi trong review. #101 còn ca retry làm mất key lần gửi ban đầu. #102 đạt kiểm thử M-61 và đang đặt base là #101. #103 xung đột với Auth tích hợp. Chưa tìm thấy commit 6A.1–6A.4 mới của Dũng trên remote đã fetch. Android/Firebase trên thiết bị và duyệt golden còn mở. |

Các PR đã có trong lịch sử #92 gồm #73, #75, #76, #77, #82 và #84–#91. #58 và #94 đã có trong tích hợp. #100/#104 được cherry-pick với tác giả QA. Nội dung Web Demo #83 đã có; #78 chồng lấn với #82. Đối chiếu patch/diff trước khi xử lý các PR cũ để tránh tích hợp lại.

Thứ tự đề xuất tại checkpoint lịch sử này là review #92 theo hợp đồng Backend và CI lúc đó, rồi cho các nhánh đồng đội cập nhật trên nền Backend đã được nhóm chấp thuận. Xử lý quan hệ #101/#102 trước khi merge vì #102 đang chứa commit #101. Kiểm tra lại #97 với contract Tax và #103 với Auth sau khi cập nhật base. Nghiệm thu thiết bị ở nhánh tích hợp sau khi các PR phụ thuộc đã sẵn sàng.

## Ma trận bàn giao Task 5

Đối chiếu `CONTRIBUTING.md`, `api/openapi.yaml`, SRS, ADR, backlog, phân công tuần 3–4 và UAT trên nhánh BA `ngoc-thai/BA-lead` tại `e9ca2dc`. Các dòng dưới đây là trạng thái hiện hành. Các mục tiếp theo lưu bằng chứng theo từng checkpoint trước đó.

| Truy vết | Trạng thái | Source, API và bằng chứng |
|---|---|---|
| FR-03/05/08–09, BR-01/02/08, UAT-02/05/06 · Sales Posting v2, trả hàng và Ledger | PASS | `modules/sales`, `modules/ledger`, `POST /sync/sales`, Sales cancellation/full-refund, migrations `016`–`025`. PostgreSQL kiểm tra sector snapshot, discount, ngày nghiệp vụ, split payment, retry, rollback, reversal và full refund. Browser thao tác trên Ledger fixture; HTTP suite kiểm tra API Sales và Inventory. |
| FR-10, UAT-07/08 · Chi phí và OCR | PASS Backend / #101 APPROVED | `POST /expenses`, `POST /expenses/{id}/confirm`, `POST /ai/expense-ocr`. Flutter với PostgreSQL xác minh CASH/BANK_TRANSFER, giữ nháp và replay cùng key. Các trường BA vòng 2 và nghiệm thu Android nằm ở bước tích hợp Mobile. |
| FR-11, UAT-09 · CSV và đối soát | PASS theo BA | TC-LED-004 dùng `sao_ke.csv`. Cả bộ gốc và bộ dời ngày đạt 7.919/8.314 đề xuất đúng (95,25%), 0 sai, 395 thủ công, 0 tự chốt. Bộ stress riêng giữ tỷ lệ 60%. |
| FR-12/13/17–18, BR-03–08, UAT-10/11/12 · Engine thuế, kỳ, xuất nháp và audit | PASS sandbox / UAT-10 đạt tạm | `/tax/periods`, `/tax/demo/*`, snapshot, audit và migration 027. Sáu ngành, bốn khung, YTD, null/0, stale, khóa kỳ và PDF/XLSX/CSV có bằng chứng. Gate 3 và phê duyệt tham số vẫn mở. |
| FR-14, BR-09, UAT-13 · Cảnh báo và nhắc hạn | PASS sandbox | API `/tax/demo/threshold-alerts` và `/tax/demo/reminders`; Browser xác nhận nhắc 7/3/1, có nguồn, `official=false` và `delivered=false`. Cảnh báo trên thiết bị còn ở phần Mobile QA. |
| FR-15 · Daily Profit, Top Products, Cashflow | PASS Backend / M-61 chờ tích hợp | `modules/reports`, `/reports/daily-profit`, `/reports/top-products`, `/reports/cashflow`. PostgreSQL và Browser Web đối soát tổng. #102 đã qua kiểm thử ngày 0/0, CSV, retry và giới hạn số nguyên an toàn. |
| FR-16, UAT-14 · AI Gateway | PASS Backend / #97 APPROVED | `/ai/ask`, `/ai/expense-ocr`, `/ai/suggestions`. JWT, forwarding, 5 MiB, timeout và lỗi đã kiểm. AI `772fe6d` qua 467 test, hai lỗi reminder đã qua kiểm tra Gateway/PostgreSQL. [Review #97](https://github.com/ThaiThanhhh/taxbook-pos/pull/97#pullrequestreview-6527169313) |
| FR-01, NFR-03/04, UAT-15 · Auth, household và Mobile | PARTIAL | `/auth/login`, `/auth/otp/verify`, `/auth/refresh`, `/households/me`, migrations Auth và Household. Hai hộ dùng verifier test, nhận JWT và cách ly Ledger. Flutter CI cùng API client qua sandbox đã đạt; Android/Firebase E2E và review golden còn mở. |
| FR-04–07, NFR-01/02, UAT-01/03/04/16 · POS, Sync và hóa đơn | PASS Backend / PARTIAL tích hợp | #105 đạt Sync HTTP 6/6, 100 đơn trong 1,233 giây và idempotency 8/8 trên PostgreSQL. Pull Sync đã kiểm mốc đồng bộ, thay đổi đồng thời, ngừng kinh doanh bằng `is_active=false` và cách ly hộ. Android chưa nghiệm thu các luồng nghiệp vụ. |
| NFR-05/07 · Hợp đồng, CI, migration và dependency | PASS kỹ thuật | OpenAPI CI, các workflow Backend, QA và Flutter; PostgreSQL chạy schema sạch và nâng cấp Ledger/Tax cũ. Audit production không có advisory tại lần chạy. |
| Partial Refund production, luật/biểu mẫu chính thức, nhà cung cấp hóa đơn và payout thật | OUT_OF_SCOPE | Demo giới hạn ở sandbox. Không dùng cổng thật, không nộp hồ sơ và không xác nhận pháp lý. |

## Phạm vi và cách đọc trạng thái trước Task 5

Đây là tự nghiệm thu kỹ thuật dựa trên test và thao tác sandbox có bằng chứng. `PASS` chỉ áp dụng cho phạm vi được ghi; không đồng nghĩa với production readiness, pháp lý đã xác minh, hay approval của thành viên khác. `PARTIAL` nghĩa là một phần có test nhưng còn thiếu kiểm chứng tích hợp/UI/nghiệp vụ.

| Hạng mục | Trạng thái | Bằng chứng / giới hạn |
|---|---|---|
| Sales demo → Ledger | PASS (sandbox) | Browser acceptance tạo giao dịch 150.000 VND, 0 tiền mặt, 150.000 chuyển khoản; API/PostgreSQL và giao diện khớp. |
| Idempotency / retry | PASS (sandbox) | Retry cùng yêu cầu trả `duplicate=true`; doanh thu và entry count không đổi. |
| Thanh toán tiền mặt, chuyển khoản, split | PASS (test/demo) | Browser suite chạy ba kiểu và xác minh payload. Không khẳng định mọi cổng thanh toán thật. |
| Hủy và reversal | PASS (sandbox) | Kịch bản demo xác minh reversal và dữ liệu hiển thị sau thao tác. |
| Hoàn tiền một phần | PASS (sandbox fixture) | Browser suite đi qua refund và kiểm tra số liệu. Chưa xác minh tích hợp mọi trạng thái từ Sales production. |
| Chi phí / OCR confirmation | PARTIAL | Có backend và test; nghiệm thu OCR phụ thuộc payload/độ tin cậy từ module OCR thực tế. |
| Import CSV | PASS (backend benchmark/test) | Import dữ liệu 100, 500, 1.000, 5.000 dòng; import không tự xác nhận match. |
| Bank reconciliation | PASS (sandbox) | Gợi ý khớp, ambiguity abstain, household-scoped data; xác nhận do người dùng quyết định. |
| Ledger filter / pagination | PASS (test/benchmark) | Regression và benchmark PostgreSQL 100.000 entries; p50/p95 nằm trong test report. |
| Aggregation / snapshot freshness | PASS (sandbox/test) | Browser suite kiểm tra fresh và stale snapshots. |
| Household isolation | PASS (sandbox) | Browser suite kiểm tra chéo hộ bị chặn trên PostgreSQL test schemas. |
| PostgreSQL transaction / migration | PASS (CI) | Migration rehearsal 3/3; PostgreSQL ledger test stage 2: 132 pass, 0 skip. |
| Tax engine six sectors / four bands | PASS (sandbox) | Browser suite exercise six sector codes và bốn bands theo fixture config; không phải xác nhận quy tắc pháp lý. |
| Tax calculation / period close | PASS (sandbox only) | Chốt kỳ thử nghiệm; không phát hành kết quả chính thức với tham số draft. |
| Draft returns and exports | PASS (sandbox) | Browser verifies PDF, XLSX, CSV downloads. Forms remain draft where legal format is unverified. |
| Alerts / reminders | PASS (sandbox) | Browser suite exercises list/state behavior; no real notifications are sent. |
| Reports | PASS (sandbox/test) | Dashboard, profit, top-products/cashflow paths exercised by browser and backend tests; only fixture state. |
| API/OpenAPI | PASS (CI) | CI/OpenAPI workflow successful on prior code HEAD `75386abe`; rerun for evidence commit is pending. |
| Backend build and lint | PASS (CI) | Backend Ledger/Tax workflow successful on `75386abe`; rerun for evidence commit is pending. |
| Production dependency audit | PASS for prod deps | `npm audit --omit=dev --audit-level=moderate` passed. Full dependency tree still reports 20 moderate dev/tooling advisories. |
| Flutter unit/widget/golden suite | PASS (CI) | 777 base and 782 proposal tests on code HEAD `75386abe`; proposal goldens await Mobile owner visual approval. |
| Real Mobile E2E against backend/PostgreSQL | BLOCKED | AVD cannot allocate userdata; no backend listener on port 3000 and dev config has fake Auth/Sync enabled. Do not infer this from Flutter tests. |
| Tax legal approval | WAITING_TEAM_APPROVAL | Draft configuration and educational/demo policy are not legal confirmation. |
| Mobile golden visual sign-off | WAITING_TEAM_APPROVAL | 21 tracked images are candidates, not owner-approved baselines. |

## Demo evidence

Browser E2E was run with isolated PostgreSQL test schemas. It reported acceptance `12/12`, no unexpected errors/issues, revisions `8 -> 9`, and exercised 17 routes. The exact-sale scenario was also performed in the live demo UI at `http://127.0.0.1:4317/#sales`: Tạp hóa Hoa Mai, `GOODS_DISTRIBUTION`, 150.000 VND total, 0 VND cash, 150.000 VND transfer. Response was HTTP 200 with `duplicate=false`; after reload the same sale remained persisted. A deliberate retry returned duplicate and left totals unchanged. Browser evidence images are in `backend/demo-web/screenshots/`.

The 12 checks use isolated schemas and test/demo configuration. They are not 12 production environments and do not establish production tax compliance.

## Reviewers / approvals

PR #92 remains Draft in the latest state checked before the evidence-only commit. No review approval is claimed. Gia Bảo/Mobile owner should visually approve or request changes to the 21 Auth golden proposals. Tấn Tài should review acceptance evidence. Real Mobile E2E requires a bootable emulator/device and a backend test instance with fake Auth/Sync disabled.

## Cập nhật self-acceptance V3 — xác minh HEAD `dfee97c` (23/12/2026)

**GitHub:** PR #92 mở, Draft, base `main`, mergeable; chưa có review decision. Không merge vào main.

**Auth:** chủ sản phẩm xác nhận quy trình đăng ký bằng điện thoại → OTP xác minh → đặt PIN → đăng nhập bằng PIN; quên PIN/đổi số cần OTP. Đã đối chiếu Mobile `LoginCoordinator`/`RegistrationCoordinator` và Backend Auth challenge/Firebase proof, PIN endpoint, household onboarding và refresh rotation. Tích hợp hai commit của Quang Dũng `b3166d6` và `5ca0a21` bằng merge commit `4aeec2e`, không sửa PR #58 (vẫn Draft). Firebase-enabled client chỉ chạy Android dev; không có Firebase test configuration để xác nhận OTP SMS E2E và không gửi SMS thật. Backend Auth CI dùng verifier test double.

**Mai Trinh:** PR #18 (daily profit), #19 (top products), #21 (Ledger screen) và #25 (Tax screen) đã merge; nhánh của Mai cho reports daily-profit, top-products và tax-calculation là ancestor của nhánh tích hợp. PR #23 OCR cũng đã merge. Không cherry-pick lại. Flutter suite kiểm tra UI/repository contracts; chưa có kết nối Flutter runtime tới backend sandbox chung nên không tuyên bố Mobile→PostgreSQL E2E.

**Sửa mới trên PR #92:** `1475b01` thêm `OTHER` vào household validation/OpenAPI bằng migration forward `015_household_other_sector.sql` và integration/DTO tests; `e0c3238` cập nhật secure-storage regression test cho atomic access/refresh session; `dfee97c` đổi fixture ngành không hợp lệ từ `OTHER` sang `UNKNOWN`. Lần CI `e0c3238` có 950 pass/1 fail vì fixture cũ đó; đã sửa và CI xanh trên `dfee97c`.

**Kết quả CI trên đúng HEAD `dfee97c464670928b933bfc9fbf2ae5c5fb5cc8f`:** [CI 51364634898](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634898), [Backend Sales/Inventory 51364634973](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634973), [Backend Ledger/Tax 51364635048](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364635048), [Mobile Flutter 51364634875](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634875) đều SUCCESS. Flutter base 777/777, proposal 951/951; analyze exit 0 với flags `--no-fatal-infos --no-fatal-warnings` (có diagnostic info/deprecation). Backend Jest 283 passed, 93 skipped; real PostgreSQL workflow, migration rehearsal, demo hai lần, benchmark và production audit đều thành công; production audit ghi 0 vulnerabilities. 93 Jest skip còn lại là các test có điều kiện/fixture ngoài phạm vi lệnh suite; xem log workflow cho danh sách. `auth-golden-candidates` bị skip do chỉ chạy khi dispatch thủ công, không phải test thất bại.

**Workstation:** household integration tests 21/21; Ledger 130 pass/2 skip; Reports 4 pass/1 skip. Migration rehearsal local không chạy vì không cấu hình `TEST_DATABASE_URL`; không có fallback sang `DATABASE_URL`. CI PostgreSQL isolated đã chạy rehearsal thành công.

**Giới hạn:** không có cấu hình Firebase sandbox để chạy OTP client thật; không có Mobile-to-Backend shared sandbox proof. 21 golden là candidate technical baselines, chưa có Figma/source design để ký duyệt pixels. PR #92 vẫn cần review nhóm; không nhận approval thay reviewer.
