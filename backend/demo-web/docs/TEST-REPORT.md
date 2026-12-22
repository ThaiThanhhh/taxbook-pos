# Kết quả kiểm thử thực tế

## Tích hợp PR #92 và hoàn tiền sandbox — 22/12/2026

Đã fetch và cập nhật PR #92; mã nguồn tích hợp đã push tới HEAD `970b1023d286c7b5b67a11b7598d34cb187decc0`. Kết quả browser và PostgreSQL dưới đây chạy trên nhánh đó tại máy local.

| Kiểm tra | Kết quả |
| --- | --- |
| Web Demo | Chạy tại `http://127.0.0.1:4319`, backend NestJS thật và PostgreSQL 17 sandbox riêng ở loopback `55439`; giữ nguyên các phiên 4317/4318. |
| Browser E2E | PASS, 15 trang, nghiệm thu 12/12, không có lỗi JS/API bất ngờ. Sale 0 VND trả 422 như mong đợi. Refund 40.000 VND trên sale split 40.000 CASH + 60.000 QR tạo dòng điều chỉnh âm theo ngành và CASH; tổng doanh thu ròng giảm 40.000 VND, bút toán gốc còn nguyên. |
| Export browser | PDF, XLSX và CSV tải thành công; cùng kỳ thuế sandbox, không phát thông báo thật. |
| `RUN-TESTS.ps1 -SkipInstall` | PASS: build, lint, unit, Ledger/Tax, migration rehearsal 3/3, demo ledger và `npm audit --omit=dev` (0 vulnerabilities). Jest: 268 pass, 93 skip; Ledger/Tax: 131/131 pass; Reports: 4 pass, 1 skip do runner dùng DB tên ngẫu nhiên. |
| Reports PostgreSQL riêng | PASS 1/1 khi chạy trên `taxbook_sales_test`; kiểm tra daily profit, top products, cashflow và household isolation. |
| Lint | PASS, giữ một warning có sẵn ở `sales-sync-review.repository.integration.spec.ts` về `deviceId` chưa dùng. |
| GitHub Actions PR #92, SHA `970b102` | [CI/OpenAPI PASS · 51051783811](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51051783811); [Backend Ledger & Tax PASS · 51051783892](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51051783892), gồm build, lint, PostgreSQL 16, migration, demo, audit và benchmark; [Sales/Invoice/Catalog FAIL · 51051783875](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51051783875), cleanup xóa tax parameter APPROVED bị trigger chặn và outbox test lấy nhầm ID; [Mobile FAIL · 51051783959](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51051783959), `flutter analyze` PASS nhưng full suite có 21 golden UI mismatch, 761 tests pass. Hai suite fail tồn tại trên HEAD trước các commit demo của lượt này; chưa sửa code Sales/Mobile do thuộc module thành viên khác. |

Ảnh browser: [nghiệm thu 12/12](../screenshots/06-acceptance.png), [hoàn tiền một phần](../screenshots/09-refund.png), [dashboard](../screenshots/01-dashboard.png). PR #92 vẫn Draft và chưa merge.

## Tái kiểm tra PR #83 — 21/12/2026

Nhánh `codex/v10-web-demo`; demo chạy với backend NestJS và PostgreSQL sandbox riêng
(`taxbook_sales_test`, loopback port 55439). Browser dùng Chrome qua Playwright CLI.

| Kiểm tra | Kết quả |
| --- | --- |
| Build / lint | PASS / PASS; còn warning `deviceId` chưa dùng trong test Sales có sẵn. |
| `npm test` | Jest 101 PASS / 25 SKIP; Ledger/Tax node tests 61/61 PASS; Reports unit/property 4 PASS / 1 SKIP khi chạy trên DB tạm không có tên được chấp nhận bởi sandbox guard. |
| Reports PostgreSQL | 1/1 PASS sau khi bootstrap schema Ledger/Tax và tạo Sales/Catalog test fixtures trong cluster demo riêng. |
| Migration rehearsal PostgreSQL | 3/3 PASS, gồm 12 migration, order/replay/checksum, rollback và legacy upgrade. |
| Ledger demo CLI | PASS; 150.000 VND revenue, 50.000 VND expense, 5 entries, revision 8→9. |
| Chrome E2E | PASS, acceptance 11/11; split-payment 40.000 CASH + 60.000 transfer và reversal; Tax/Reports/alerts/reminders; PDF và XLSX downloads hoàn tất. |
| Production dependency audit | 0 vulnerabilities. |
| Full dependency audit | 11 dev/tooling advisories (1 low, 10 moderate). `npm audit fix --dry-run` đề xuất thay đổi rộng và chưa xử lý hết advisories; không apply. |
| `npm ci --no-fund` | PASS; 827 packages installed from existing lockfile; npm reported the same 11 development advisories. |

## Bổ sung export draft BA v2 — 22/12/2026

Sau khi nối UI tới `GET /tax/demo/periods/{period_id}/return-draft?format=pdf|xlsx|csv`, Chrome E2E chạy lại PASS: 11/11 acceptance checks, không có browser exception hoặc lỗi API ngoài HTTP 422 đã dự kiến. Ba file tải về có đúng MIME và phần mở rộng. CSV tải thực tế có UTF-8 BOM, giữ tiếng Việt, `official=false`, nhãn BẢN NHÁP và nguồn `tax/tax-params.v1.json` v2.0 / `2026.2-draft`. Với doanh thu demo 150.000 ₫, file chọn B0, `01/TKN-CNKD`, `S1a-HKD` và `01/BK-STK` theo cấu hình BA.

Backend export tests: 8/8 PASS; demo integration tests: 6/6 PASS (14 tests combined); build PASS; lint PASS với một cảnh báo Sales `deviceId` có sẵn; production dependency audit 0 vulnerability. PGlite integration test xác nhận return data chỉ đọc đúng household, household khác 404 và role OWNER bị chặn (ADMIN-only). Browser E2E dùng PostgreSQL test cô lập. Unit coverage xác nhận lựa chọn B0–B3, phương pháp ratio/income, mẫu 01/BK-STK dùng chung, biểu mẫu draft, dữ liệu rỗng/lớn, tiếng Việt, CSV formula guard và giới hạn số nguyên an toàn. Cấu hình BA vẫn `DRAFT_UNVERIFIED`; không có kết quả nào là tờ khai chính thức. CI PR #83 trên HEAD `609c700` PASS: [CI 51023677289](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023677289), [backend 51023677483](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023677483). CI PR #87 trên HEAD `eb839e8` PASS: [CI/OpenAPI 51023503193](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023503193), [backend 51023503152](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51023503152).

Browser artifacts: [dashboard](../screenshots/01-dashboard.png), [CSV](../screenshots/02-bank.png),
[snapshot fresh](../screenshots/03-snapshot-fresh.png), [snapshot stale](../screenshots/04-snapshot-stale.png),
[acceptance 11/11](../screenshots/06-acceptance.png), [industry/tax scope](../screenshots/07-tax-scope.png),
[split payment/reversal](../screenshots/08-split-payment-reversal.png). Test kỳ vọng đúng một HTTP 422 khi nhập sale 0 VND; browser run không có lỗi ngoài trường hợp dự kiến.

Thay đổi demo trong lượt này chỉ dùng contract/backend sandbox đã có; không thêm luật thuế. Bảng trình bày sáu ngành/B0–B3 ghi rõ backend hiện chỉ hỗ trợ bốn ngành và chưa có ngưỡng configured cho B0–B3. CI của PR #83 hiện có trên SHA cũ `f25b7b2`; kết quả GitHub Actions cho SHA cập nhật phải chờ sau push.

## Tái kiểm tra ngày 13/12/2026 — nhánh demo cá nhân

Nhánh `codex/ledger-tax-mentor-demo`, HEAD `c6a5cd6`. Chạy
`RUN-TESTS.ps1 -SkipInstall` trên PostgreSQL demo riêng tại cổng 56439. Lượt đầu
phát hiện cấu hình script mặc định 55439 không khớp với cổng cluster đang chạy.
Đã bổ sung override `DEMO_PG_PORT` có kiểm tra 1024–65535, sau đó chạy lại toàn bộ
runner thành công. Cập nhật script/hướng dẫn nằm trong `DEMO-ENV.ps1` và
`README-DEMO.md`; không thay đổi service Ledger/Tax.

| Kiểm tra | Kết quả |
| --- | --- |
| Build | PASS |
| Lint | PASS, còn 1 warning `deviceId` chưa dùng trong test Sales |
| Jest | 101 passed; 25 skipped ở 5 suite PostgreSQL Sales/Invoice do thiếu sandbox nhóm |
| Ledger & Tax trên PostgreSQL | 40/40 PASS, không skip |
| Migration rehearsal PostgreSQL | 3/3 PASS; bao gồm 12 migration, replay/order/checksum, rollback và legacy upgrade |
| Ledger demo | PASS; revenue 150.000 VND, expense 50.000 VND, 5 entries, revision 8→9 |
| Production audit | 0 vulnerabilities |
| Dọn DB kiểm thử | PASS; 0 database `taxbook_test_*` còn lại |
| Web Demo đang mở | Vẫn phản hồi tại `http://127.0.0.1:4317`; dữ liệu phiên hiện tại được giữ nguyên |

`npm ci` không chạy ở lượt này vì dùng `-SkipInstall` và dependencies đã có sẵn. Một
lần thử cài sạch trong worktree tạm tại main `722436e` không hoàn tất; do đó kết quả
này xác nhận source ở nhánh demo, không khẳng định test toàn backend trên main mới.
GitHub Actions main `722436e` có CI SUCCESS: [run 49003575250](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/49003575250).

### Thêm hộ kinh doanh trong Web Demo

Ngày 13/12/2026, smoke flow local đã tạo hộ `Hộ kiểm tra thao tác` qua endpoint
same-origin, xác nhận hộ xuất hiện trong danh sách và có 0 bút toán/doanh thu ban đầu;
sau đó reset riêng phiên mới về Hộ A/B và xác nhận tổng bằng 0. Phiên cũ tại cổng
4317 không bị thay đổi. Đây là metadata demo trong schema test, không phải đăng ký
household production; hộ tùy chỉnh chỉ xem sổ, thao tác fixture vẫn giới hạn Hộ A/B.

## Nghiệm thu ngày 07/12/2026

Chạy trên nhánh demo đã fast-forward tới main 761d826. PostgreSQL 17 local riêng, Node 26.7.0, npm 11.19.0.

| Kiểm tra | Kết quả |
| --- | --- |
| npm ci | Exit 0, 623 packages. Audit toàn bộ dependency tree ghi 26 mục, gồm 1 critical. |
| Build và lint | Exit 0. Lint báo một cảnh báo biến deviceId không dùng trong Sales integration test. |
| npm test | Jest 101 pass, 25 skip của 5 suite PostgreSQL Sales/Invoice cần sandbox riêng. Ledger/Tax PostgreSQL 40/40 pass, 0 skip. |
| Migration rehearsal | 3/3 pass, gồm upgrade và rollback PostgreSQL. |
| Demo CLI | PASS, 150.000 ₫ doanh thu, 50.000 ₫ chi phí, 5 bút toán, revision 8 → 9. |
| npm audit --omit=dev | Exit 0, 0 lỗ hổng. |
| RUN-TESTS.ps1 | Hai lần liên tiếp exit 0, lần đầu có npm ci và lần sau SkipInstall. Có CREATE/DROP cho mỗi database riêng. PostgreSQL xác nhận còn 0 database tạm và Web Demo vẫn phản hồi. |
| Chrome qua Playwright | 10 trang, nghiệm thu 11/11. Xác nhận giữ hộ B sau POST và không hiển thị hộ trước khi phản hồi chuyển hộ đến. HTTP 422 với giao dịch 0 ₫ theo kỳ vọng, không có lỗi trình duyệt ngoài trường hợp này. |

Lỗi trước khi sửa tái hiện được bằng GET chọn demo-b rồi POST kiểm tra bảo mật trả demo-a. Database demo cũng đã có 8 bảng trong public, đủ để runner cũ bị test từ chối. Bản sửa dùng database tạm riêng và không dọn database phiên trình bày.

Một lần chạy Chrome chồng với bước Nest build bị lỗi tại kiểm tra migration do build xóa và tạo lại dist. Chạy Chrome sau khi build hoàn tất đạt 11/11. Các suite Sales/Invoice dùng sandbox của nhóm được ghi nhận là skip.

[Ảnh nghiệm thu 11/11](../screenshots/06-acceptance.png)

## Kết quả trước đó

**26/11/2026 · Lê Hoài Bảo · Windows, Node.js 26.7.0, npm 11.19.0, PostgreSQL 17.10.**

Source backend từ `main` tại [7a2ef6d](https://github.com/ThaiThanhhh/taxbook-pos/commit/7a2ef6d361213f7a9209055490b65de9c7343166). Workflow Backend Ledger and Tax gần nhất đã đạt tại merge `8fabca0`. Các commit sau đó đến `7a2ef6d` chỉ thay đổi AI nên không kích hoạt workflow backend. Bộ Web Demo được kiểm thử cục bộ trên nhánh `codex/ledger-tax-mentor-demo`. [GitHub Actions Backend](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42262811801)

| Lệnh hoặc luồng | Kết quả đã quan sát |
| --- | --- |
| `npm ci --no-fund` | Exit 0, cài 623 packages. Audit toàn bộ cây dependency báo 24 mục, gồm 2 high. |
| `npm run build`, `npm run lint` | Exit 0. |
| `npm test` | 1/1 Jest + 40/40 Node test, không skip. Các bài Ledger được chạy với `TEST_DATABASE_URL` trên PostgreSQL thật. |
| `npm run test:migrations` | 3/3. Kiểm tra URL/schema, prefix/checksum với 12 migration, fresh/replay, rollback khi DDL lỗi, rollback thử, concurrent runner và nâng từ schema cũ. |
| `npm run demo:ledger` | PASS. Bốn migration đã áp dụng. Đóng app/pool rồi đọc lại từ kết nối mới. PostgreSQL xác nhận 150.000 ₫, 50.000 ₫, 5 bút toán thu chi và revision 8 → 9. |
| `npm audit --omit=dev` | Exit 0, 0 vulnerabilities. |
| Web Demo REST | `POST /action/run` trả `verified: true`. Kịch bản dùng schema sạch và chạy 18 bước nghiệp vụ/kiểm thử. |
| Playwright với Chrome | Mở 10 trang, 22 lần nhấn nút nghiệp vụ và 1 lần lọc ngày. Không có console error, page error, request failed hoặc HTTP ≥400 ở lớp Web trong luồng kiểm tra thành công. API nội bộ trả 401, 403, 404 và 409 đúng nghiệp vụ trong các bài âm. |

## Vấn đề phát hiện và sửa trong phạm vi demo

- Bút toán reversal tham chiếu ID bút toán gốc. Adapter đã tra hai chiều để trả bằng chứng gồm cả gốc và đảo.
- Fixture kỳ `CONFIRMED` ban đầu bị PostgreSQL từ chối mã `23514`. Adapter thêm bộ tham số fixture rỗng và giá trị giả lập theo constraint, trong household thử riêng. Playwright kiểm tra lại `PERIOD_LOCKED` và backend xác nhận liên kết đã khớp được giữ.
- Bài kiểm tra trình duyệt ban đầu đếm 17 bước. Sau khi thêm nút migration, số bước nghiệm thu được cập nhật thành 18 và đã chạy lại.

## Ảnh chụp từ lần chạy kiểm thử

- [Tổng quan desktop](../screenshots/01-dashboard.png) · [Điện thoại 390 × 844](../screenshots/05-mobile.png)
- [Đối soát ngân hàng](../screenshots/02-bank.png) · [Snapshot fresh](../screenshots/03-snapshot-fresh.png) · [Snapshot stale](../screenshots/04-snapshot-stale.png)

[Bài kiểm tra trình duyệt có thể chạy lại](../browser-check.js) · [Checklist theo chức năng](ACCEPTANCE-CHECKLIST.md).


## Phối hợp triển khai

| Phụ trách | Đầu vào và đầu ra | Điều kiện đã kiểm tra |
| --- | --- | --- |
| Điều phối, backend và QA | Đọc PR/CI và lấy source main, dựng instance test, ghép adapter, chạy suite và Chrome. | Số liệu fixture, revision, security và rollback được đối chiếu bằng assertion. |
| Agent frontend | Contract adapter và dữ liệu trạng thái → 10 trang tiếng Việt, responsive, request/response; kiểm tra bố cục độc lập. | Chromium desktop/mobile đọc HTTP 200 và số liệu PostgreSQL thật. |
| Agent trình bày | PR, service, test, tên thao tác UI → kịch bản 3/5/10 phút, 28 câu hỏi và báo cáo phạm vi. | Lời thoại phân biệt tính năng đã merge, fixture demo và phần phụ thuộc nhóm. |

Phiên này sử dụng sub-agent của Codex cho frontend và trình bày. Việc kiểm thử tích hợp và chốt nghiệm thu kỹ thuật do agent chính thực hiện.


## Nghiệm thu 11 chức năng trên giao diện

Chrome qua Playwright đã chạy từng thao tác trên 10 trang, nhập giao dịch và chi phí, lọc sổ qua GET /ledger, tải CSV từ file, xác nhận và bỏ đối soát, chuyển hộ A/B và bấm từng nút nghiệm thu. Bảng đạt **11/11** trên PostgreSQL test. Giao dịch 0 ₫ trả HTTP 422 như kỳ vọng. Kiểm tra chéo hộ trả 404, snapshot A stale và B fresh. Không ghi nhận lỗi trình duyệt hoặc request ngoài trường hợp từ chối đã dự kiến.

Cả Web Demo và npm run demo:ledger trả 150.000 ₫ doanh thu, 50.000 ₫ chi phí, 5 bút toán thu chi và revision 8 → 9. Bảng nghiệm thu bắt đầu lại từ 0/11 khi mở trang mới hoặc reset, vì mỗi phiên trình duyệt tự ghi nhận lần kiểm tra đã chạy.

[Ảnh bảng 11/11](../screenshots/06-acceptance.png)

## V10 Tax Demo UI verification — 21/12/2026

On the V10 integration worktree, Web Demo session startup installed the proposal only
inside an owned PostgreSQL rehearsal schema and used the unchanged tax sandbox database
guard. The Web Demo `/action/run` HTTP route completed the full 23-event flow:
`DEMO_CONFIRMED`, three
threshold alert levels, one monthly reminder, and `official=false` / `delivered=false`.
The real backend PDF endpoint returned HTTP 200 (`application/pdf`, 1,981 bytes); XLSX
returned HTTP 200 (`spreadsheetml`, 2,014 bytes). Both downloads were observed from the
Chrome UI. No production database or official parameter was used.

The initial browser run exposed a missing `id` in the parameter API response. It was
fixed in backend commit `68884d65c22f0e8fce687f80e69d9b8fc2e391fd` with a regression
assertion; the follow-up full demo passed. See PR #77 CI and commit links in the handoff.

The recorded browser run was against `http://127.0.0.1:4318/#tax` and the isolated
PostgreSQL test cluster on port 55433. The UI source and its browser assertions are in
the Web Demo work branch. Daily Profit, Top Products and Cashflow are not shown in this
demo: their backend lives in draft PR #76, based on the Sales branch, and was not
integrated here because the merge also imports unrelated Sales/Auth files. PR #77 is
still Draft; its latest backend, test and OpenAPI checks passed at `68884d6`.

The Web Demo also calls the Reports sandbox endpoints. Daily Profit and Cashflow read
rehearsal Ledger rows; Top Products reads explicitly labeled Sales/Catalog fixture rows
inside the same disposable schema. This is not approved accounting policy.

## Sales button regression — 23/12/2026

Chrome reproduced the report using the exact visible payload: `grocery`,
`GOODS_DISTRIBUTION`, 150,000 VND, cash 0, QR transfer 150,000. PostgreSQL had a
`DEMO_CONFIRMED` tax period for the sale date. `guard_demo_confirmed_period_ledger_write()`
rejected the later insert with SQLSTATE `23514` and message `Demo-confirmed period is
locked`. The former Web Demo handler did not map this business conflict, so the UI showed
HTTP 500 and the generic message. No insert was committed by the rejected request.

The handler now returns HTTP 409 / `PERIOD_LOCKED` with an actionable Vietnamese message.
Sales has an explicit **Khôi phục dữ liệu demo** action which opens a clean disposable
schema; it never resets data automatically. On that clean session, the same browser form
created one PostgreSQL sale, one revenue row and one bank row; Dashboard and Sales both
showed 150,000 VND. Replaying the sale kept the totals and entry count unchanged. After
confirming the period, retrying the same form returned 409 and PostgreSQL totals stayed
unchanged.

The 12 acceptance buttons each create a separate clean PostgreSQL schema. The UI now
states this scope next to the count and reports it per row; their PASS result does not
claim that the currently open demo session is writable. Browser E2E on the live sandbox
completed **PASS**: exact QR-only sale, duplicate retry, locked-period conflict with no
write, explicit reset, Dashboard/ledger values, the existing 12 isolated checks,
PDF/XLSX/CSV downloads, and the rest of the scripted Ledger/Tax/Reports flow. Only the
intentionally rejected invalid amount (422) and confirmed-period write (409) were
observed as non-2xx responses; there were no other browser exceptions or HTTP errors.

Verification for this change: build PASS; lint PASS with the pre-existing Sales
`deviceId` unused-variable warning; Jest 268 passed / 93 skipped; Ledger & Tax 132/132
passed; Reports PostgreSQL 1/1 passed when run against the dedicated local
`taxbook_sales_test`; migration rehearsal 3/3 passed; Ledger demo rehearsal PASS;
production dependency audit 0 vulnerabilities. The browser run reports **12/12 isolated
schema checks** separately from the live UI scenario above.

GitHub Actions for PR #92 at `1c9e512a4110989f085b1f8d86ccd6caf1f80a17`: [Backend
Ledger & Tax PASS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51133761283),
[Backend Sales/Inventory PASS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51133761356),
and [CI/OpenAPI PASS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51133761336).
[Mobile Flutter](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51133761421)
failed in both its base and proposal full-suite jobs: 747 passed / 21 failed because the
M-10c through M-10f golden PNG files are absent from the repository; `flutter analyze`
passed in both jobs. This change did not touch Mobile files.

### 2026-12-22 — BA v2 coverage and additional live browser cases

The repository user (Lê Hoài Bảo) reports that Ngọc Thái confirmed the rules in
`docs/tax-rules` are complete and correct for the project. This is recorded as a
user-reported project confirmation, not a review event or legal opinion. The parameter
JSON is still `2026.2-draft` / `DRAFT_UNVERIFIED`, its legal basis is unverified, and the
proposed ADRs retain their current status.

The demo `/state` endpoint now exposes a whitelisted view of the actual schema-v2 BA
configuration after the backend adapter validates it. Browser E2E compares all six
sector labels and VAT/PIT rates and all four configured bracket boundaries against the
rendered tables. The visible calculation remains a separate sandbox fixture and
`official=false`; the page no longer says thresholds or two sectors are unsupported.

On the disposable PostgreSQL-backed browser demo at port 4318, the latest scripted run
passed. It posted each of the six sector codes, exercised cash-only, transfer-only and
split payment payloads, reset the test session, then created the reported 150,000 VND
grocery sale with 0 cash and 150,000 QR transfer. It verified one persisted sale,
balanced Ledger rows, duplicate retry, and Dashboard values. It also created a second
household, verified it began empty, and switched between households without leaking the
demo sale. Locked-period writes returned the expected 409; invalid amount returned the
expected 422. Browser recorded no unexpected console/API errors. The script separately
reported 12/12 checks on isolated PostgreSQL schemas; those are not represented as
checks against the user's existing 4317 session.

The current run downloaded PDF, XLSX and CSV in Chrome. Screenshots `07-tax-scope.png`
and `11-sales-150k-transfer.png` are the new tax configuration and exact transfer-sale
evidence. The user-facing server on port 4317 was left untouched during this test.

Flutter baseline discovery remains unresolved in the local environment: no historical
golden PNGs were found, and Flutter is not installed on this Windows host. A candidate
capture under pinned Flutter 3.50.4 is being prepared in GitHub Actions. Any generated
baseline is a proposal requiring visual owner confirmation; it must not be described as
an approved design baseline.
