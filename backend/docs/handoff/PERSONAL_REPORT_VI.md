# Báo cáo cá nhân gửi mentor Chung Zen

**Sinh viên:** Lê Hoài Bảo — GitHub 052205001004.
**Vai trò:** Backend Developer phụ trách Ledger & Tax, dự án TaxBook POS.
**Ngày chốt hồ sơ:** 06/11/2026. Đây là báo cáo đã chuẩn bị, chưa tự gửi mentor.

## Bổ sung V4 — 21/12/2026

Phần dưới đây cập nhật các thông tin cũ trong báo cáo này; những con số/PR ngày
06/11/2026 bên dưới chỉ là lịch sử.

- PR [#71 QA reconciliation](https://github.com/ThaiThanhhh/taxbook-pos/pull/71),
  [#73 CSV/scale benchmark](https://github.com/ThaiThanhhh/taxbook-pos/pull/73) và
  [#74 dev dependency security](https://github.com/ThaiThanhhh/taxbook-pos/pull/74)
  đang mở và Ready for review. Đã yêu cầu Quang Dũng và Tấn Tài; chưa có review,
  approval hoặc unresolved thread từ con người. Không PR nào được merge.
- Các nhánh giữ nguyên lịch sử đã có. Tính từ checkpoint `98f24ce`, lượt V3/V4 tạo
  27 commit nhỏ, không commit rỗng: 17 commit QA/handoff, 7 commit benchmark và 3
  commit security (bao gồm tài liệu V6 này). Git author là
  `Lê Hoài Bảo <lehoaibao.090105@gmail.com>`.
- Audit V6 theo source branch, SHA, test PostgreSQL và dependency blockers được ghi
  ở [V6 cross-branch audit](V6_CROSS_BRANCH_AUDIT_2026-12-21.md). V6 chưa thêm API
  Reports/Tax vì hợp đồng nghiệp vụ hoặc quyền/migration còn thiếu.
- Stress regression 10/50/100 request đã pass cục bộ trên PGlite cho expense
  idempotency, OCR confirm, sale posting, CSV import, cancellation và bank-match
  contention. Snapshot được mở rộng lên 10/50/100 trên hai PostgreSQL connections;
  test này cần CI/`TEST_DATABASE_URL`, không được tính là local PostgreSQL pass.
- Benchmark PostgreSQL 16 CI chạy CSV 100/500/1.000/5.000 rows và Ledger 1k/10k/50k/
  100k. CSV cho precision 100%, recall 100% trên match duy nhất và 85,71% nếu tính
  ambiguous; false suggestion và auto-confirm đều bằng 0. Chưa kết luận tiêu chí
  BA ≥80% vì mẫu số và cách tính ambiguous chưa được duyệt. Page query chuyển sang
  parallel sequential scan/sort ở 50k/100k; chưa thêm index vì cần đánh giá write
  cost/production query riêng. Báo cáo benchmark nằm trong PR #73 tại [commit `2edc554`](https://github.com/ThaiThanhhh/taxbook-pos/blob/2edc55444370efe8ebc809e0663e2e2e7c39954c/backend/docs/handoff/LEDGER_BENCHMARK.md), ngoài checkout PR #71.
- Sau cùng-major patch `undici` 6.29.1 và Nest CLI `minimatch` 11.0.19, production
  audit vẫn 0. Full dev/tooling audit hiện còn 22 advisory: 1 high, 18 moderate,
  3 low; high `tmp@0.0.33` và phần lớn moderate không có bản vá tương thích trong
  range hiện tại. Không dùng force hoặc nâng major. Xem
  [security audit trong PR #74](https://github.com/ThaiThanhhh/taxbook-pos/blob/66a57e7653d97427b1b2eb0dc4602c4e6a9d619f/backend/docs/security/DEV_DEPENDENCY_AUDIT_2026-12-21.md), ngoài checkout PR #71.
- Bộ hướng dẫn API hiện hành là [API_HANDOFF.md](../../API_HANDOFF.md), phân biệt
  route đang chạy với API Tax/Reports chỉ có trong OpenAPI. Demo 5–10 phút được
  cập nhật tại [MENTOR_DEMO.md](MENTOR_DEMO.md).

### Tình trạng 10 nhiệm vụ V4

| # | Trạng thái | Kết luận |
| ---: | --- | --- |
| 1 | Một phần | Benchmark nhiều cỡ và metric đã chạy; ngưỡng ≥80% còn chờ BA định nghĩa mẫu số. |
| 2 | Một phần | Vá cùng major; còn 1 high/18 moderate/3 low, không ép breaking change. |
| 3 | Hoàn thành trong phạm vi API hiện có | JWT/RBAC/IDOR/household/input/SQL/CSV/idempotency/error sanitization đã có test; không tuyên bố kiểm thử Auth production. |
| 4 | Một phần | Đo p50/p95/p99, throughput CSV và EXPLAIN xong; chưa có tối ưu trước/sau đủ bằng chứng để đưa code/index vào PR. |
| 5 | Hoàn thành ở mức regression test | 10/50/100 cho các write/retry chính; snapshot multi-connection và PostgreSQL evidence do CI xác nhận, không có benchmark deadlock riêng. |
| 6 | Một phần | Invalid money/date/cursor/household/tied timestamps đã test; chưa có property-based suite và offline timezone contract E2E. |
| 7 | Hoàn thành phần chuẩn bị | Test arithmetic/version/approval guard có; calculate/confirm/return-draft chính thức vẫn tắt vì chưa có BR duyệt. |
| 8 | Chờ hợp đồng/dữ liệu | Reports endpoints thiếu định nghĩa profit, product/return mapping và cashflow; không triển khai dựa trên giả định. |
| 9 | Hoàn thành | API handoff ghi auth, scope, idempotency, pagination, lỗi, cURL, PostgreSQL và ranh giới OpenAPI. |
| 10 | Hoàn thành | Báo cáo cá nhân và kịch bản demo 5–10 phút đã chuẩn bị; chưa tự nhận review/sign-off. |

### Việc chờ từng người

- **Ngọc Thái/BA:** BR đã duyệt cho tax base, threshold, sector, method, rounding,
  kỳ/hiệu lực, calculate/confirm/return-draft; định nghĩa ≥80% CSV; report semantics.
- **Quang Dũng:** review backend; Sales/Auth/Household/Offline-sync contracts; data
  mapping cho sale lines/returns và ngày nghiệp vụ; migration numbering/production
  rollout. Không có thay đổi Sales trong các commit này.
- **Mai Trinh và Gia Bảo:** xử lý [issue #72](https://github.com/ThaiThanhhh/taxbook-pos/issues/72):
  idempotency headers, cursor pagination và bằng chứng durable offline retry. Không
  có file Mobile nào bị thay đổi.
- **Tấn Tài:** review CI/test/benchmark trên HEAD và ghi kết quả nghiệm thu.
- **Văn Thành:** chưa có việc cụ thể; chỉ cần tham gia nếu đổi nguồn/dữ liệu AI, điều
  không xảy ra trong phạm vi này.

Các PR Checks được cập nhật theo HEAD và có thể kiểm tra trực tiếp qua GitHub; CI của
commit cũ không thay thế kết quả của HEAD mới nhất. Tài liệu này chưa được gửi mentor.

## 1. Nhiệm vụ và mức độ hoàn thành

Theo README, em phụ trách sổ doanh thu/chi phí, đối soát và mô-đun tính thuế theo bộ
tham số có phiên bản; Tax README còn bao gồm tính/chốt kỳ, tờ khai, nhắc hạn và báo cáo.

Em đã hoàn thành phần nền tảng Ledger và Tax nháp có thể kiểm thử/demo độc lập, tích
hợp trên NestJS của Quang Dũng, gom đủ lịch sử PR #7–#9 vào PR #6 và đồng bộ nền Dũng
f09690d bằng merge commit 4499d54. Em chưa tuyên bố hoàn thành nghiệp vụ thuế chính
thức hoặc toàn bộ API Tax/Reports của dự án; các phần phụ thuộc còn mở được liệt kê
trong [ma trận yêu cầu](REQUIREMENTS_STATUS.md). Em đã đối chiếu cả SRS v1/backlog/UAT
dự thảo trên nhánh BA 0119d73, dù các file này chưa nằm trong nhánh tích hợp.

Kết luận đề nghị nghiệm thu: phần kỹ thuật nháp đã đủ hồ sơ bàn giao và trình bày
mentor; cần Dũng/Tấn Tài xác nhận bằng tài khoản thật, chưa có approval thay người review.

## 2. Chức năng đã phát triển

- Ghi Ledger từ sale accepted qua SalesLedgerPort, dùng chung transaction caller;
  chống ghi trùng, giữ ngày bán gốc và rollback cùng caller khi lỗi.
- Chi phí manual/OCR draft; chỉ confirm OCR mới ghi sổ; idempotency, household scope
  và khóa kỳ đã được kiểm thử.
- Hủy sale bằng bút toán đảo, giữ bản gốc và retry an toàn; nhập CSV, validate và
  chống import trùng; gợi ý khớp và xác nhận/bỏ khớp, bảo vệ liên kết thuộc kỳ khóa.
- Tổng hợp POSTED revenue/expense theo range/ngày/tháng, không đếm CASH/BANK hai lần;
  xử lý tiền integer VND, kiểm tra overflow và phân trang.
- Bộ nạp tham số có version/ngày hiệu lực, kiểm tra APPROVED, core số học chính xác
  cho ví dụ DEMO; API đọc params/kỳ. Không suy ra taxable bases hoặc luật thuế chưa duyệt.
- Persist Tax Draft Snapshot PostgreSQL, dedup, đọc bằng pool mới, revision trigger
  transactional, stale reasons, keyset microsecond và batch freshness một SELECT.
- Migration rehearsal có history/checksum/lock/transaction/rollback, legacy upgrade,
  test prefix 12 migration; demo end-to-end chạy lại bằng schema test riêng.

## 3. Công nghệ và bằng chứng kiểm thử

Node.js >=22, TypeScript, NestJS 12; PostgreSQL/pg Pool, SQL constraints/trigger và
transaction; class-validator/class-transformer, JWT/jsonwebtoken, csv-parse;
Jest + node:test, PGlite cho chế độ embedded, GitHub Actions/PostgreSQL 16, oxlint.
Core số học dùng BigInt; không nhân trực tiếp số tiền bằng float để tính rounding.

Implementation đã kiểm thử: [4499d5418a0037ab3869448f8b35557a7be9a779](https://github.com/ThaiThanhhh/taxbook-pos/commit/4499d5418a0037ab3869448f8b35557a7be9a779).
Các commit tài liệu đóng gói sau đó không đổi runtime; xem [Checks HEAD hiện hành](https://github.com/ThaiThanhhh/taxbook-pos/pull/6/checks).

| Kiểm tra | Kết quả trên implementation 4499d54 |
| --- | --- |
| npm ci, build, lint | PASS |
| PostgreSQL local 17.10 | 41/41 (1 Jest + 40 node:test), không skip |
| Migration rehearsal | 3/3 PASS, gồm legacy upgrade/rollback và 12 migration |
| Ledger demo | PASS; trên CI chạy hai lần |
| Production audit | 0 vulnerabilities; full dev audit còn 26 cảnh báo đã ghi nhận |
| CI Node 22/PostgreSQL 16 | [PR SUCCESS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42215866913), [push SUCCESS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42215862263) |

Demo cho household A: revenue 150000 VND, expense 50000 VND, 5 relevant entries.
Đóng app/pool rồi đọc snapshot từ PostgreSQL vẫn giữ tổng tiền; sửa note không đổi
tiền làm revision 8→9 và stale. Household B vẫn fresh; các thao tác chéo hộ bị chặn.
Đây là terminal demo có assertions, không phải demo UI mobile hoặc OCR extraction.

## 4. Commit và Pull Request minh chứng

| Commit/PR | Công việc |
| --- | --- |
| a895274 / [#6](https://github.com/ThaiThanhhh/taxbook-pos/pull/6) | NestJS integration Ledger & Tax |
| 973b49c / [#7](https://github.com/ThaiThanhhh/taxbook-pos/pull/7) | Hardening old-match/validation/rollback và regression |
| cd69727 / [#8](https://github.com/ThaiThanhhh/taxbook-pos/pull/8) | Aggregation và đầu vào kỳ |
| 5d551a6, 8ae826d / [#9](https://github.com/ThaiThanhhh/taxbook-pos/pull/9) | Persistence/revision/listing/batch freshness |
| ae9ffb9, e644e61 | Rehearsal/demo và fix history ordering với 12 migration |
| 0b3f8a5 → 78635f3 → 4d5fec1 | Merge #9→#8→#7→#6, giữ đủ parents/đóng góp |
| 9ea0d80 | Bộ nghiệm thu, mentor demo và integration requirements |
| 4499d54 | Merge nền Dũng f09690d, xử lý package/lockfile/env conflicts |

PR #6 hiện Ready, chưa merge; requests tới NguyenQuangDung0309/Taiphan05, reviews
chưa có. #5 của Dũng vẫn Draft/OPEN, chưa có CI và chưa merge. Em không sửa #5/main,
không tạo PR mới hoặc force-push. Mobile sau đồng bộ giống nhánh Dũng.

## 5. Khó khăn và cách xử lý

- Hai nền backend có package/bootstrap/config khác nhau: giữ NestJS skeleton của Dũng,
  thống nhất module/transaction, giữ Jest gốc và sửa tương thích TS6/Nest12 ở PR tích hợp.
- Sai lệch khóa đối soát khi đổi liên kết: bảo vệ cả old/new ledger dates và thêm regression.
- Aggregate digest không phát hiện sửa giữ nguyên tổng tiền: thêm revision trigger cùng
  transaction, read freshness nhất quán và test rollback/equal-total edits.
- SQL history ORDER BY id đặt migration 10 trước 2: kiểm tra tập ID tạo prefix của
  plan và bổ sung regression 12 migration, replay, gaps và checksum mismatch.
- Nền Dũng cập nhật driver/env và nhận main: merge giữ lịch sử; hòa giải ba file
  package/lockfile/env, giữ Ledger scripts và DB_*; không chỉnh mobile hoặc Sales.
- Chưa có BR thuế đã duyệt và Sales thật: dùng Fake Sales/DEMO và ghi rõ phần thiếu,
  không viết luật thuế hoặc nhận dữ liệu nháp là nghĩa vụ chính thức.
- SRS/backlog BA còn yêu cầu tự đối soát ≥80%, cảnh báo ngưỡng và nhiều API Tax/Reports
  chưa có; em không đánh dấu hoàn tất các UAT đó. JSON v1-draft khác schema loader
  hiện tại (ngày hiệu lực, pit_methods, pit_ratio); đã tái hiện bị từ chối và ghi là
  dependency cần thống nhất, chưa tự đổi loader hoặc áp dụng brackets/luật mới.

## 6. Công việc còn chờ nhóm và đề nghị xác nhận

**Dũng:** review backend/SQL/transaction; cung cấp Sales/Auth/Household contracts và
chọn shared client hoặc outbox; chuẩn hóa migration production; CI/review/merge hợp lệ #5.
**Tấn Tài:** review CI/tests, chạy/quan sát demo lặp và ghi run/SHA vào phiếu nghiệm thu.
**BA/Ngọc Thái:** SRS/BR, approved params và quy tắc bases/ngưỡng/làm tròn/phân bổ,
PROFIT_15, chốt/điều chỉnh kỳ, mẫu sổ/tờ khai, report semantics và lịch nhắc hạn.
**Nhóm mobile/AI:** tích hợp UI/OCR thật theo contract của từng thành viên; em chưa
nghiệm thu thay các phần này.

Em đề nghị mentor xem [demo 3 phút](MENTOR_DEMO.md), [checklist/sign-off](ACCEPTANCE.md)
và [đầu vào tích hợp](DUNG_INTEGRATION.md). Hồ sơ có thể bàn giao ngay; full Tax business
scope và việc merge main vẫn chưa hoàn tất. Theo xác nhận tích hợp chung của tác giả,
#6 đã retarget main và bao gồm nền #5; còn kiểm tra diff/conflicts/CI và human approval/
protection trước merge. Sau merge cần xác minh code và trạng thái #5, tránh merge trùng.
