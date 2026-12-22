# Báo cáo cá nhân gửi mentor Chung Zen

**Sinh viên:** Lê Hoài Bảo — GitHub 052205001004.
**Vai trò:** Backend Developer phụ trách Ledger & Tax, dự án TaxBook POS.
**Cập nhật trạng thái:** 13/12/2026, đối chiếu GitHub và source mới nhất. Đây là hồ sơ bàn giao, chưa tự gửi mentor.

## 1. Nhiệm vụ và mức độ hoàn thành

Theo README, em phụ trách sổ doanh thu/chi phí, đối soát và mô-đun tính thuế theo bộ
tham số có phiên bản; Tax README còn bao gồm tính/chốt kỳ, tờ khai, nhắc hạn và báo cáo.

Em đã hoàn thành phần nền tảng Ledger và Tax nháp có thể kiểm thử/demo độc lập, tích
hợp trên NestJS của Quang Dũng, gom đủ lịch sử PR #7–#9 vào PR #6 và đồng bộ nền Dũng
f09690d bằng merge commit 4499d54. Em chưa tuyên bố hoàn thành nghiệp vụ thuế chính
thức hoặc toàn bộ API Tax/Reports của dự án; các phần phụ thuộc còn mở được liệt kê
trong [ma trận yêu cầu](REQUIREMENTS_STATUS.md). Em đã đối chiếu cả SRS v1/backlog/UAT
dự thảo trên nhánh BA 0119d73, dù các file này chưa nằm trong nhánh tích hợp.

Kết luận kỹ thuật: phần Ledger & Tax nháp, migration rehearsal và Web Demo cá nhân đã
có code/test/bằng chứng trình bày. PR #6 cùng #7–#9 đã merge vào main; main hiện tại
`722436eaf2507d9799cfe1ba61623de9854c1d40` có CI xanh. Tuy nhiên PR #4 cũ của Bảo
vẫn OPEN, đang CONFLICTING và có comment “Hoài bảo chỉnh lại nha”; đây là việc GitHub
cá nhân cần dọn theo xác nhận của nhóm, không phải code Ledger mới còn thiếu. Chưa có
human sign-off từ mentor/Dũng/Tấn Tài thay cho kết quả test tự động.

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
| npm ci, build, lint | PASS trên implementation 4499d54 |
| PostgreSQL local 17.10 | 41/41 (1 Jest + 40 node:test), không skip |
| Migration rehearsal | 3/3 PASS, gồm legacy upgrade/rollback và 12 migration |
| Ledger demo | PASS; trên CI chạy hai lần |
| Production audit | 0 vulnerabilities; full dev audit còn 26 cảnh báo đã ghi nhận |
| CI Node 22/PostgreSQL 16 | [PR SUCCESS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42215866913), [push SUCCESS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42215862263) |

Main CI mới nhất được xác minh riêng: [run 49003575250](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/49003575250),
SUCCESS tại SHA `722436eaf2507d9799cfe1ba61623de9854c1d40`. 41 PostgreSQL tests,
3 rehearsal tests, audit và Web Demo 11/11 ở trên là kết quả đã ghi nhận tại
[TEST-REPORT](../../demo-web/docs/TEST-REPORT.md) trên nhánh demo, không phải lần chạy
lại trên main SHA mới. Lần tái chạy `npm ci` trong worktree main ngày 13/12 không hoàn
tất: npm dừng sau khi đọc registry/advisory, không có exit 0; vì vậy chưa xác nhận lại
toàn bộ test cục bộ trên SHA mới.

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

Trạng thái GitHub ngày 13/12: PR #6 [đã MERGED](https://github.com/ThaiThanhhh/taxbook-pos/pull/6)
vào main ngày 06/11; #7, #8, #9 cũng đã merged vào chuỗi tích hợp. PR #4
[vẫn OPEN](https://github.com/ThaiThanhhh/taxbook-pos/pull/4), HEAD
`eae1efa571c999139691483067481c343fb6263f`, base main, `CONFLICTING`, không có review;
check xanh cuối cùng từ 31/10 đã cũ. Main hiện có backend Sales của Dũng; PR #58 của
Dũng vẫn Draft. PR #55 của Mobile đang OPEN trên `integration/mobile`, đã APPROVED,
chưa merge. PR #4 là commit nền cũ, không phải tổ tiên của main; không merge bản cũ
đè lên chuỗi #6–#9. Cần chủ PR/nhóm trưởng quyết định đóng PR #4 hoặc nêu phần code cụ
thể cần giữ; không tạo PR mới hay nhận quyết định review thay nhóm.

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

**Bảo + nhóm trưởng:** xử lý PR #4 cũ theo comment của maintainer (đóng PR đã bị thay
thế, hoặc yêu cầu cụ thể nếu còn code cần giữ); hiện chưa có lỗi source mới được chứng
minh trong PR này.
**Dũng:** chốt hợp đồng Sales/Auth/Household, transaction/outbox và migration production;
PR #58 Sales còn Draft. Sales HTTP sync trên main đã gọi Ledger nhưng chưa thay thế nghiệm
thu đầy đủ lifecycle/offline/cancel.
**Tấn Tài/QA:** ghi nhận UAT trên main hiện tại, chạy test tích hợp PostgreSQL và review CI.
**BA/Ngọc Thái:** SRS/BR, approved params và quy tắc bases/ngưỡng/làm tròn/phân bổ,
PROFIT_15, chốt/điều chỉnh kỳ, mẫu sổ/tờ khai, report semantics và lịch nhắc hạn.
**Mobile (PR #55) / AI:** hoàn tất và nghiệm thu luồng UI/API, OCR extraction riêng;
demo cá nhân là Web Demo kỹ thuật, không phải UI sản phẩm chung.

Em đề nghị mentor xem [demo 3 phút](MENTOR_DEMO.md), [checklist/sign-off](ACCEPTANCE.md)
và [đầu vào tích hợp](DUNG_INTEGRATION.md). Có thể bàn giao ngay phần kỹ thuật đã hoàn
thành và demo được. Chưa thể kết luận toàn bộ phạm vi Tax/production đã xong: còn PR #4
cần dọn, human sign-off, một lần kiểm thử cục bộ đầy đủ trên main mới nhất, tích hợp
UI/AI/Sales thật và quyết định nghiệp vụ thuế của BA.
