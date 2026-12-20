# Ledger & Tax QA continuation — 2026-12-21

Tác giả: Lê Hoài Bảo (`052205001004`). Nhánh: `hoai-bao/ledger-qa-reconciliation`.
Các phần phía dưới ghi lịch sử tại HEAD `d3a6121`, không đại diện cho HEAD hiện tại.
Đọc phần V4 mới dưới đây và kiểm tra [checks PR #71](https://github.com/ThaiThanhhh/taxbook-pos/pull/71/checks)
trước khi dùng trạng thái CI cho bàn giao.

## Cập nhật V4 — HEAD hiện hành

- PR #71 vẫn Ready for review, chưa có review/approval; reviewer được yêu cầu là
  Quang Dũng (`NguyenQuangDung0309`) và Tấn Tài (`Taiphan05`). Không merge.
- Thêm API route handoff, script mentor demo 5–10 phút và cập nhật checklist/report.
  Các thay đổi source/test tại HEAD gồm stress concurrency 10/50/100 cho expense
  idempotency, OCR confirm, sale posting, CSV import, sale cancellation và bank match.
- Ledger/Tax local PGlite suite tại source HEAD gần nhất: 46 pass, 1 skip (test
  independent PostgreSQL connections cần `TEST_DATABASE_URL`). PostgreSQL 16 CI đã
  chạy migration/demo; xem PR Checks để xác nhận lại ở HEAD hiện tại.
- CSV và scale benchmark mới nhất, số p50/p95/p99, `EXPLAIN ANALYZE` và runner
  resource metrics nằm trong [báo cáo ở PR #73, commit `2edc554`](https://github.com/ThaiThanhhh/taxbook-pos/blob/2edc55444370efe8ebc809e0663e2e2e7c39954c/backend/docs/handoff/LEDGER_BENCHMARK.md); báo cáo này không nằm trong checkout PR #71.
- Full dev/tooling audit sau same-major patch: 22 advisory (1 high, 18 moderate,
  3 low); production audit 0. Chi tiết ở
  [báo cáo ở PR #74, commit `66a57e7`](https://github.com/ThaiThanhhh/taxbook-pos/blob/66a57e7653d97427b1b2eb0dc4602c4e6a9d619f/backend/docs/security/DEV_DEPENDENCY_AUDIT_2026-12-21.md); báo cáo này không nằm trong checkout PR #71.
- API route/auth/cURL/error guide ở [API_HANDOFF.md](../../API_HANDOFF.md). OpenAPI
  route Tax/Reports chưa được triển khai vẫn cần BA/owner decision; không xem là API
  đang chạy.
- Phân loại 10 task và danh sách owner chờ được cập nhật trong
  [PERSONAL_REPORT_VI.md](PERSONAL_REPORT_VI.md).

## HEAD và CI

Hai commit đã có trước lượt này được giữ nguyên: `eb565932` (CSV TC-LED-004) và
`379e6150` (khóa ngày sao kê). Tiếp theo:

| SHA | Thay đổi | Bằng chứng |
| --- | --- | --- |
| `ba00b1d7e33e94f9636caf014e4837de03a396d5` | Nâng nested `semver` 7.8.5 lên 7.8.6 cho `jsonwebtoken`; cùng range `^7.5.4`, sửa advisory ReDoS mà không đổi runtime API | `npm ci`, production audit và CI đạt |
| `db467672f55fea030de43de136d83ac688c96959` | Regression split-payment cancellation: giữ originals/date/book/type, tạo reversal đối dấu đúng một lần, retry idempotent, hộ khác không đổi, kỳ đã khóa trả 409 và rollback | PostgreSQL suite và CI đạt |

CI HEAD [`db46767`](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50686033642)
hoàn tất SUCCESS (21-12-2026): `npm ci`, lint, test embedded, test PostgreSQL 16 thật,
production audit, migration rehearsal, demo chạy hai lượt trên schema sạch.

## Kết quả chạy cục bộ

Đã chạy trong backend sau `npm ci`, kết nối PostgreSQL test riêng (runner tạo database
tạm `taxbook_test_<guid>` và DROP sau khi xong):

| Lệnh | Kết quả |
| --- | --- |
| `npm run build` | PASS |
| `npm run lint` | PASS, còn 1 warning unused `deviceId` tại `src/modules/sales/sales-sync-review.repository.integration.spec.ts:27` (file Sales của Dũng, không sửa) |
| `npm test` | Jest 22 suites PASS, 101 passed / 25 skipped; Ledger/Tax node tests 43/43 PASS. Test PostgreSQL thật chạy thành công. |
| `npm run test:migrations` | 3/3 PASS; gồm 12 migration, replay/history/checksum, atomic failure/rollback/concurrency và legacy upgrade |
| `npm run demo:ledger` | PASS; revenue 150000 VND, expense 50000 VND, 5 dòng liên quan; snapshot đọc bằng pool mới; revision 8→9 stale; household thứ hai còn fresh |
| `npm audit --omit=dev --audit-level=moderate` | 0 vulnerabilities |
| `npm audit --audit-level=moderate` | FAIL: 27 advisory trong dev/tooling tree (2 low, 22 moderate, 2 high, 1 critical). Gồm cross-spawn critical, tmp/undici high; remediation hoàn chỉnh cần nâng tooling và có advisory đòi breaking change `@nestjs/mau`. Không chạy `--force`; lockfile không đổi từ bước audit này. |

Demo cleanup xóa schema rehearsal do runner sở hữu; không chạm database production.

## Checklist theo yêu cầu

| Yêu cầu | Trạng thái | Bằng chứng / còn thiếu |
| --- | --- | --- |
| TC-LED-004 CSV | Đạt ở mức backend | `ledger.test.ts`: parser/BOM/quotes/invalid row atomic, import idempotent, gợi ý chỉ match khi xác nhận, confirm/replay/unmatch/rematch. Có kiểm thử HTTP và demo trên PostgreSQL. Chưa có fixture chứng minh độ chính xác auto-match ≥80%; ngưỡng này không được tự suy ra. |
| TC-TAX-008 khóa kỳ | Đạt cho thao tác liên quan | Test xác nhận khóa ngày sao kê chặn confirm/unmatch không đổi match; confirmed period chặn posting/OCR và cancellation. Không tồn tại endpoint chốt tờ khai/thực thi khóa kỳ từ Mobile trong backend. |
| Hủy đơn và integrity | Đạt cho full reversal | Regression commit `db46767` kiểm tra split CASH/QR, originals bất biến, mỗi original có một reversal đúng ngày/đối dấu, retry, household và locked-period rollback. Partial refund chưa được xác nhận/implement. |
| Ngày bán khi offline sync | Có policy/unit và boundary probe, chưa end-to-end | Sales policy test nhận diện SAME_DAY/CROSS_DAY/FUTURE_TIME/INVALID_TIME theo Asia/Ho_Chi_Minh/UTC; manual boundary probe tại 23:59:59.999/00:00:00 cho cùng ngày, qua ngày phía client và qua ngày phía server đều cho trạng thái đúng theo hàm policy; client clock hơn 5 phút trả FUTURE_TIME. Adapter chuyển `context.entryDate` nguyên vẹn sang Ledger. Nguồn `entryDate` từ luồng sync thật và hành động nghiệp vụ khi lệch ngày vẫn cần Dũng/BA duyệt; ngưỡng 5 phút là thử nghiệm chưa duyệt. Không sửa Sales. |
| Idempotency | Đạt backend | Expense, OCR confirmation, CSV import/match, sale retry/concurrent và cancellation có regression. Mobile hiện POST OCR expense, confirm expense, bank match không gửi `Idempotency-Key` dù OpenAPI yêu cầu cho POST có thể retry; backend trả 422. Chuyển lỗi cho chủ Mobile sửa/review. |
| Household isolation | Đạt backend | API/list/filter/snapshot/revision/cancellation tests và demo hai hộ; cùng sale ID ở hộ khác không bị ảnh hưởng bởi cancellation. |
| API/OpenAPI | Ledger cốt lõi tương thích; Tax/Reports còn contract không có implementation | Backend hiện có GET ledger, POST expenses, confirm OCR, CSV import, list/match bank statements, GET tax periods/params. OpenAPI cũng khai báo `/tax/periods/{id}/calculate`, confirm, return-draft và Reports; các route này không có trong `tax.module.ts`/backend controller. OpenAPI cần cập nhật hoặc endpoint được owner bổ sung và review riêng. |
| Security | Runtime audit đạt; dev audit còn nợ | JWT hết hạn/sai signature/issuer/audience/claim, RBAC STAFF, IDOR/household scope, input bounds, CSV size/atomic invalid file và sanitized DB errors có tests. Regression mới thử chuỗi SQL trong `book` filter và expense category: filter chỉ trả 0 dòng, text được lưu literal, hộ kia không đọc dữ liệu và bảng còn nguyên. Production dependency audit 0; dev audit còn advisories như trên. |
| Mobile integration | Chưa đạt end-to-end | Contract issue cụ thể: thiếu idempotency key ở 3 POST; mobile ledger pagination dùng `hasMore` nhưng không lưu/gửi `next_cursor`; fallback offline của bank matching chỉ đổi state local, không tạo durable sync queue. Cần phối hợp owner Mobile; không sửa file Mobile trong lượt này. |
| API tính thuế | Chưa đủ căn cứ để bật | Tax config trong backend có gate `approved`; params chưa approved không xuất hiện như chính thức. PR #55 và #68 merged có Mobile calculate/parity tests nhưng không thay bằng chứng phê duyệt chính sách BA. Chưa có API calculate server tương ứng ở backend hiện hành. Chỉ nối sau khi Ngọc Thái/BA cung cấp BR được duyệt, schema và behavior chốt. |

## Review và bàn giao

`CONTRIBUTING.md` yêu cầu Quang Dũng review backend và Tấn Tài review mọi test/CI.
PR #5 và #6 đã merged theo trạng thái GitHub; nhánh QA hiện chưa có PR. Cần mở PR
review cho nhánh này, gắn Tấn Tài cho test/CI và Dũng cho cancellation/integration,
đồng thời ghi nhận đây là regression bổ sung sau merge, không thay human approval.
Không merge vào `main` trong phần việc này.

Để mentor Chung Zen: trình bày demo script `npm run demo:ledger` (không phải UI),
chỉ tuyên bố các bước PASS ở trên. Nêu rõ CSV/OCR/Fake Sales chạy bằng backend test;
đây chưa phải Sales production, OCR extraction hay tax filing. Tài liệu nền: `ACCEPTANCE.md`,
`MENTOR_DEMO.md`, `DUNG_INTEGRATION.md`.

## Kịch bản nghiệm thu Mobile ↔ Backend

Khi issue #72 được xử lý, kiểm tra trên test backend với hai household và hai token:

1. Tạo OCR expense bằng key `K1`; gửi lại cùng body/key thì cùng một expense ID/response
   và chỉ một expense. Cùng key với amount khác phải conflict; action mới dùng key mới.
2. Confirm expense bằng key `K2`; replay phải giữ nguyên một posting. Thử cùng ID từ
   household B, kỳ đã khóa và token STAFF; xác nhận 404/409/403 theo hợp đồng.
3. Confirm bank match bằng một key ổn định; replay cùng action trả kết quả cũ, đổi
   ledger/action với key cũ bị conflict, dòng bank khác không thể chiếm ledger đã dùng.
4. Tải Ledger page 1, gửi `next_cursor` để lấy trang sau; kiểm tra không mất/trùng
   row, cursor không tái dùng được với household hoặc filter khác.
5. Tắt mạng sau khi enqueue một action, đóng/mở app, nối mạng lại; xác nhận durable
   queue gửi lại đúng body/key và server chỉ ghi một lần. Chỉ gọi đây là offline sync
   sau khi test cho thấy action được lưu bền qua restart.

## Câu hỏi cần BA/Ngọc Thái chốt trước Tax API và ngưỡng CSV

- Với FR-11/UAT-09, “đối soát ≥80%” lấy mẫu số nào: mọi dòng hợp lệ, dòng có candidate,
  hay giao dịch có đáp án duy nhất? Đúng là precision hay recall? Giao dịch trùng
  ngày/số tiền, phí ngân hàng, partial payment và một bank line gộp nhiều Ledger row
  tính là đúng, sai hay loại khỏi mẫu? Mốc 80% là gợi ý hay tự xác nhận? Hiện backend
  chỉ gợi ý candidate duy nhất, `auto_matched=0`, mọi match cần người xác nhận.
- Hãy cung cấp bảng ground truth/version nguồn dùng để chấm mẫu CSV và ký tên/BR.
- API calculate: tax base, ngành, doanh thu bị hủy/hoàn/điều chỉnh, kỳ/năm và hiệu lực
  ngày được lấy ra sao? GTGT/PIT, ngưỡng, phương pháp và làm tròn áp dụng cụ thể thế nào?
- Confirm/return-draft: confirm có đóng băng input và tham số không; có reopen/revise
  không; adjustment sau khóa vào kỳ nào; API trả dữ liệu/nộp tờ khai ở định dạng nào?
- Bộ tham số chính thức: schema version, `effective_from/to`, immutable fields,
  `approved_by`, căn cứ pháp lý và người duyệt được ghi vào BR/SRS nào?
- Reports: “lợi nhuận”, “top products” và “cashflow” tính trên các loại entry nào,
  xử lý reversal/refund/chi phí và timezone ra sao? README giao report UI cho Mobile;
  xin xác nhận ai sở hữu backend contract/query.

Không bật endpoint calculate/confirm/return-draft hoặc đánh dấu UAT-09 đạt cho tới
khi câu trả lời được ghi thành BR đã duyệt và có fixture nghiệm thu được thống nhất.
