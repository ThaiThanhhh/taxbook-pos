# Nghiệm thu và bằng chứng Ledger & Tax

**Bằng chứng mới nhất của nhánh QA ngày 21/12/2026:** xem
[bổ sung báo cáo V4](PERSONAL_REPORT_VI.md#bổ-sung-v4--21122026) cùng
[QA_CONTINUATION_2026-12-21.md](QA_CONTINUATION_2026-12-21.md). Ghi chú `db46767` và
những trạng thái cũ bên dưới là lịch sử; PR/CI hiện hành phải được đọc trên GitHub.
V4 đã bổ sung benchmark nhiều cỡ, stress concurrency và API handoff.

Chủ phần việc: Lê Hoài Bảo (`052205001004`). Ngày cập nhật V4: 21/12/2026.

## V10 verification addendum — 21/12/2026

PR #77 HEAD `68884d65c22f0e8fce687f80e69d9b8fc2e391fd` adds test-only tax confirmation,
PDF/XLSX return drafts, threshold alerts and reminders. The exact PR HEAD had green
backend, test and OpenAPI checks when checked. Local rerun in the Web Demo worktree:
Jest 27 suites / 126 passed; Ledger/Tax PostgreSQL 61/61; Reports PostgreSQL and unit
tests 5/5; migration rehearsal 3/3; Ledger demo PASS; production audit 0 advisories.
Lint passes with one pre-existing unused `deviceId` warning in a Sales integration test.

The Chrome flow on `http://127.0.0.1:4319/` completed 23 events. Daily Profit showed
100,000 VND; Top Products and Cashflow loaded from sandbox HTTP endpoints. Tax confirm,
PDF/XLSX, alerts and reminders remain DEMO/DRAFT (`official=false`, `delivered=false`).
This local browser verification is not GitHub CI or human approval.

PR #83 now includes a minimal sandbox Reports module so the demo can call these routes
on the PR #77 stack. PR #76 independently contains the Reports proposal based on Sales;
reviewers should reconcile the overlapping module changes before any main integration.
The BA branch currently has only `tax-rules.md` v1.1 and `tax-params.v1-draft.json`
version `2026.1-draft`, `DRAFT_UNVERIFIED`, plus TV-01 through TV-06. No v2.0,
`2026.2-draft`, schema version 2, or TV-07–TV-17 was found in fetched branches.
Official tax calculation remains blocked on that missing approved input.

### V10 cross-branch integration checkpoint — 22/12/2026

Local integration branch `codex/hoai-bao-full-integration` was created from
`main` `d457a2cf15ee5085e2779caa6e982d3d20c42338`, then pushed without force to
[its branch](https://github.com/ThaiThanhhh/taxbook-pos/tree/codex/hoai-bao-full-integration).
Checkpoint HEAD is `c3b1e721f56e297d0f1f8a3f002c9179fa6a37bf` (merge commit, author
Lê Hoài Bảo). This is an integration checkpoint, not a PR or a main merge. It includes
the latest fetched PR heads #58, #73, #75, #76, #77, #78, #82 and #83; it keeps their
commit histories. No merge conflict remains in this branch. GitHub has not run CI for
this branch because no PR was opened.

On this exact integration checkout, `npm ci`, `npm run build`, and `npm run lint`
passed. Lint reports one existing unused `deviceId` warning in a Sales integration
test. Backend tests: unit 259 passed / 93 skipped; Ledger and Tax 68/68; Reports unit
4 passed / 1 skipped; Reports PostgreSQL 1/1; migration rehearsal 3/3; `demo:ledger`
PASS. The test-only ledger benchmark completed at 1k, 10k, 50k and 100k entries.
CSV ground truth runs at 100, 500, 1,000 and 5,000 rows had precision 100%, recall
100% for unambiguous unique matches (85.7% including intentionally ambiguous rows),
zero false suggestions, zero automatic confirmations, and zero extra rows on repeat
imports. At 1,000 rows: first import 689.60 ms (1,450 rows/s), repeat p95 702.14 ms.
At 5,000 rows: first import 3,146.46 ms (1,589 rows/s), repeat p95 3,162.40 ms.
These are synthetic local PostgreSQL measurements, not a production SLA.

Python QA: 18 passed, 19 skipped, 1 xfailed. Secret scanner: 770 files, 0 findings.
OpenAPI lint is valid with 20 warnings. Production-only `npm audit --omit=dev` found
0 vulnerabilities; full dependency audit found 18 moderate advisories, all in dev/test
tooling (0 high, 0 critical). No forced upgrades were applied.

Sales/Auth PostgreSQL tests were not run against the required disposable database:
the repository safety guard requires host port 5432, which is already occupied, and
the tests were skipped with `DATABASE_URL` unset rather than pointing them at a
different port or changing the guard. Flutter was unavailable locally. PR #78's
latest full Flutter base and proposal jobs both fail, while PR #82's backend and
OpenAPI jobs pass. Therefore this integration checkpoint is not yet a verified
cross-branch Mobile/Sales acceptance.

### Tax parameter v2 compatibility checkpoint — 22/12/2026

After fetching all configured remote refs, the newest Ngọc Thái BA branch still has
`tax-rules.md` v1.1 / `2026.1-draft`, and no v2 JSON. `mai-trinh/tax-calculation`
contains Mobile tax engine work but no BA v2 parameter file. The only source found
for the rules remains the BA draft and TV-01–TV-06. The isolated fixture
[`tax-params.2026.2-draft.fixture.json`](../../../config/tax/fixtures/tax-params.2026.2-draft.fixture.json)
is explicitly `DRAFT_UNVERIFIED`, records its source and assumptions, and is not
copied over any BA-owned config. It models six industry groups, B0–B3, configurable
VAT/PIT formulas, filing and settlement fields, effective dates, legal-basis strings,
and provisional rental/insurance/lottery/multilevel-agent activity codes. Exact code
names and special-agent treatment still need BA confirmation.

The schema/parser validates JSON Schema v2 with AJV, required groups and brackets,
integer VND boundaries, duplicate versions, missing configuration and overlapping
approved effective ranges. Legacy v0 and BA v1 payloads are read without rewriting;
`pit_ratio` and `pit_revenue` normalize to one read-only ratio, and conflicting values
are rejected. Existing periods resolve their pinned version rather than selecting a
newer config. A migration proposal and PostgreSQL test guard the period's parameter
ID and used parameter payload in an owned test schema; the proposal has not been run
against production or a shared database.

Implementation commits on this branch: `e1fe442` (schema + separate draft fixture),
`6864e30` (AJV parser/dependency), `375cbec` (bracket and version invariants),
`92436db` (v0/v1 compatibility), `c683221` and `4396a60` (schema approval metadata),
`b753352` (unit regression cases), `5aa1452` and `3b3e977` (database pin and payload
immutability), `0f1c7a9` (real PostgreSQL regression), and `9af1b5e` (fixture metadata
is optional on approved-schema records). `a41562c` records this checkpoint in handoff.
Verification after these changes: build passed; lint passed with the existing unused
Sales `deviceId` warning; complete backend `npm test` passed with environment-gated
PostgreSQL tests skipped when no DB URL was set. With an isolated PostgreSQL test URL,
Ledger/Tax passed 76/76 including the new real PostgreSQL pin test, and migration
rehearsal passed 3/3. Production-only npm audit found 0 vulnerabilities. No official
tax calculation was enabled; all newly represented business rules remain draft data.
Implementation đã đồng bộ/kiểm thử: [4499d5418a0037ab3869448f8b35557a7be9a779](https://github.com/ThaiThanhhh/taxbook-pos/commit/4499d5418a0037ab3869448f8b35557a7be9a779),
hai parent 9ea0d80 và f09690d. Các commit đóng gói tài liệu sau SHA này cần CI riêng.
Bộ tài liệu này bổ sung nghiệm thu, không thay đổi runtime, SQL hoặc quy tắc thuế.

Cập nhật tích hợp 06/11/2026: tác giả PR #6 xác nhận đưa cả nền NestJS của Dũng qua
PR này; PR #6 đã retarget từ nhánh Dũng sang **main**, không đợi #5 merge riêng.
Xác nhận phạm vi này không thay human review/approval. #5 vẫn được giữ nguyên.

Kết luận kỹ thuật: hoàn thành nền tảng Ledger & Tax nháp trong phạm vi demo đã kiểm
chứng, đủ hồ sơ bàn giao mentor; chưa hoàn thành toàn bộ nghiệp vụ Tax trong README/
OpenAPI, chưa có human acceptance hoặc approval. Phân loại từng yêu cầu và khoảng
trống ở [REQUIREMENTS_STATUS.md](REQUIREMENTS_STATUS.md); báo cáo cá nhân ở
[PERSONAL_REPORT_VI.md](PERSONAL_REPORT_VI.md).

## Checklist kỹ thuật

Các dấu x dưới đây ghi nhận kiểm chứng tự động đã PASS trên implementation SHA trên;
không thay chữ ký nghiệm thu hoặc approval của thành viên nhóm.

| Đạt | Hạng mục | Tiêu chí quan sát được | Bằng chứng |
| --- | --- | --- | --- |
| [x] | Fake Sales → Ledger | Sale ACCEPTED và Ledger dùng chung transaction; caller lỗi rollback cả hai | `fake Sales caller commits ledger on shared client and rolls back when caller fails`, demo |
| [x] | Chống ghi trùng | Retry sale trả duplicate, đổi payload bị conflict; expense/import/reversal retry không tạo thêm rows | Ledger integration tests, demo sale/expense/CSV/cancel retries |
| [x] | Chi phí/OCR confirmation | Manual được ghi ngay; OCR chưa xác nhận không vào tổng; confirm hai lần chỉ ghi một lần | `OCR draft stays outside ledger until confirmation; repeated confirmation is safe`, concurrent confirmations |
| [x] | Đối soát CSV | Parser kiểm tra headers/date/money/size; import lại không trùng; suggestion cần CONFIRM; old match kỳ khóa không bị tháo | CSV parser/import/limit tests, `replacement cannot unlink a bank entry in a confirmed period`, demo |
| [x] | Hủy giao dịch | Giữ bút toán gốc, reversal cân bằng, retry không ghi thêm | `sale cancellation creates balancing entries exactly once without deleting originals`, demo |
| [x] | Tổng hợp | Chỉ REVENUE/EXPENSE POSTED và reversals; CASH/BANK không cộng lần hai; overflow bị từ chối | summary/date boundaries/overflow tests, demo totals |
| [x] | Tax Draft Snapshot | Lưu DB, cùng đầu vào trả cùng ID; đóng app/pool rồi đọc từ pool mới; official=false, tax_result=null | snapshot persistence/insertion/confirmed-period tests, demo |
| [x] | Freshness | Sửa Ledger không đổi tổng vẫn stale; rollback không tăng revision; context kỳ/tham số đổi có lý do tương ứng | revision/rollback/bulk-context tests, demo revision 8→9 |
| [x] | Household isolation | Hộ B không đọc/xác nhận expense/match/snapshot hộ A; thay A không làm stale B | household API/snapshot tests, demo hai hộ |
| [x] | Listing/batch | Keyset không mất/trùng với 1.001 rows/microseconds; batch ≤200 một query | `snapshot keyset pages preserve microseconds/tied timestamps and bulk freshness uses one query` |
| [x] | Migration rehearsal | Fresh/replay/checksum/transaction/rollback/fault/concurrency/legacy upgrade; 12 migrations không phụ thuộc SQL order; từ chối public | 3 tests trong rehearsal suite |
| [x] | PostgreSQL integration | Pool thực, hai backend PID, concurrent snapshots/writers không mất cập nhật | `independent PostgreSQL connections create snapshots across households without lost updates`, CI PostgreSQL 16 |
| [x] | Concurrency stress | 10/50/100 retries cho expense, sale, OCR confirmation, CSV import, cancellation và bank-match contention chỉ ghi một kết quả hợp lệ | regression tests trên Ledger branch; snapshot multi-connection được chạy bởi PostgreSQL CI |
| [x] | CSV benchmark | Dataset 100/500/1.000/5.000, collision ngày/số tiền, extra/missing, nhập lại và invalid atomic | [PostgreSQL 16 report ở PR #73, commit `2edc554`](https://github.com/ThaiThanhhh/taxbook-pos/blob/2edc55444370efe8ebc809e0663e2e2e7c39954c/backend/docs/handoff/LEDGER_BENCHMARK.md); file không có trong checkout PR #71 |
| [x] | Performance evidence | Ledger list/summary/snapshot p50/p95/p99 ở 1k/10k/50k/100k và `EXPLAIN ANALYZE` | [Benchmark report ở PR #73](https://github.com/ThaiThanhhh/taxbook-pos/blob/2edc55444370efe8ebc809e0663e2e2e7c39954c/backend/docs/handoff/LEDGER_BENCHMARK.md); chưa tự thêm index |
| [ ] | CSV ≥80% UAT | Chưa thể đánh dấu đạt; BA chưa chốt denominator và cách chấm ambiguous | Cần Ngọc Thái/BA phê duyệt định nghĩa |
| [ ] | Full dev audit | Production audit 0; full audit còn 1 high, 18 moderate, 3 low sau same-major patches | [Security audit ở PR #74](https://github.com/ThaiThanhhh/taxbook-pos/blob/66a57e7653d97427b1b2eb0dc4602c4e6a9d619f/backend/docs/security/DEV_DEPENDENCY_AUDIT_2026-12-21.md); major/tooling review còn thiếu, file không có trong checkout PR #71 |
| [x] | API handoff | Route hiện hành, auth, household scope, idempotency, pagination, errors và cURL | [API_HANDOFF.md](../../API_HANDOFF.md); API Tax/Reports chưa implement được nêu rõ |

Nguồn: [Ledger tests](../../src/modules/ledger/ledger.test.ts),
[Tax tests](../../src/modules/tax/tax.test.ts),
[migration tests](../../src/rehearsal/migrations.test.ts), [demo](../../src/rehearsal/demo.ts).

## Kết quả và cách kiểm tra lại

| Kiểm tra trên implementation 4499d54 | Kết quả đã ghi nhận |
| --- | --- |
| Build / lint | PASS / PASS |
| npm ci sau merge Dũng | PASS; lockfile khớp manifest, range @types/pg ^8.23.1 |
| PostgreSQL 17.10 local | 1 Jest + 40 node:test = **41/41**, không skip |
| Migration rehearsal | **3/3** PASS, gồm 12-migration regression và legacy upgrade |
| Ledger demo | PASS: revenue 150000, expense 50000, 5 relevant entries; revision 8→9 |
| Production audit | **0 vulnerabilities** |
| CI Node 22/PostgreSQL 16 | Push và PR SUCCESS, gồm PGlite, PostgreSQL, rehearsal, demo hai lần |

Từ thư mục `backend`, Node >=22 và PostgreSQL test riêng, đặt TEST_DATABASE_URL.
`npm test` trên PostgreSQL cần database test có public trống; không dùng DB nhóm.
Hai script rehearsal/demo dùng schema riêng và có thể chạy lặp trên cùng DB test.

```powershell
npm ci --no-fund
npm run build
npm run lint
npm test
npm run test:migrations
npm run demo:ledger
npm run demo:ledger
npm audit --omit=dev --audit-level=moderate
```

Chi tiết tạo DB, biến môi trường, PGlite fallback và cleanup:
[DEMO_HANDOFF.md](../../DEMO_HANDOFF.md). Không gọi PGlite là bằng chứng nhiều connection.
Nếu chỉ dùng PGlite thì test independent connections skip; PostgreSQL CI phải không skip.
Full dev audit đã biết có 26 warnings; production audit 0 không đồng nghĩa full audit xanh.

## Bằng chứng GitHub

| PR | Vai trò | Trạng thái lúc kiểm tra | Merge commit |
| --- | --- | --- | --- |
| [#5](https://github.com/ThaiThanhhh/taxbook-pos/pull/5) | NestJS Dũng, dependency | OPEN/Draft, f09690d, chưa checks/reviews | Chưa merge |
| [#6](https://github.com/ThaiThanhhh/taxbook-pos/pull/6) | Integration tổng hợp | OPEN/Ready, implementation HEAD 4499d54 | Chưa merge |
| [#7](https://github.com/ThaiThanhhh/taxbook-pos/pull/7) | Hardening | MERGED vào nhánh #6 | [4d5fec15ae63daf03e9ddcca2298ee13b4f10856](https://github.com/ThaiThanhhh/taxbook-pos/commit/4d5fec15ae63daf03e9ddcca2298ee13b4f10856) |
| [#8](https://github.com/ThaiThanhhh/taxbook-pos/pull/8) | Aggregation | MERGED vào nhánh #7 | [78635f310a9e91295e5d40b4ab17847e8f2af0d1](https://github.com/ThaiThanhhh/taxbook-pos/commit/78635f310a9e91295e5d40b4ab17847e8f2af0d1) |
| [#9](https://github.com/ThaiThanhhh/taxbook-pos/pull/9) | Snapshot/rehearsal/demo | MERGED vào nhánh #8 | [0b3f8a52f2c6ce0c81b87a966e36793509c97e37](https://github.com/ThaiThanhhh/taxbook-pos/commit/0b3f8a52f2c6ce0c81b87a966e36793509c97e37) |

- Implementation CI: [PR SUCCESS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42215866913),
  [push SUCCESS](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42215862263), cùng SHA 4499d54.
- [Merge đồng bộ Dũng](https://github.com/ThaiThanhhh/taxbook-pos/commit/4499d5418a0037ab3869448f8b35557a7be9a779)
  giữ lịch sử, giải quyết ba conflict manifest/lockfile/env; mobile giống base Dũng,
  Ledger/Tax runtime và SQL không bị ghi đè.
- [Checks của HEAD PR #6 hiện hành](https://github.com/ThaiThanhhh/taxbook-pos/pull/6/checks):
  xem lại sau mọi commit tài liệu, source hoặc retarget; không dùng CI của SHA cũ thay cho HEAD mới.
- Commit gốc a895274, 973b49c, cd69727, 5d551a6, 8ae826d, ae9ffb9, e644e61 đều được
  giữ trong lịch sử. Merge dùng hai parents, không squash/rebase/xóa nhánh.

## Sign-off và điều kiện merge

- [ ] Dũng (`NguyenQuangDung0309`) review backend/integration/transaction/SQL trên HEAD cuối.
- [ ] Tấn Tài (`Taiphan05`) review test/CI và quan sát demo; ghi SHA/run đã nghiệm thu.
- [ ] Người nghiệm thu ghi tên, ngày, SHA và feedback; chưa có chữ ký trong bộ tài liệu này.
- [x] Tác giả xác nhận tích hợp chung nền #5 qua #6; #6 đã retarget main, chưa merge.
- [ ] Fetch main mới, kiểm tra diff/conflicts/CI/review trên HEAD/base main hiện hành.
- [ ] Khi #6 merge hợp lệ, xác minh f09690d và Ledger/Tax có trong main; kiểm tra #5 để tránh merge trùng, không tự đóng/xóa nhánh Dũng.
- [ ] Tuân thủ CONTRIBUTING.md và protection/rules hiệu lực tại thời điểm merge; không bypass.

Lúc kiểm tra: #5 chưa merge; #6 đã trỏ main, chưa có review, requested changes hoặc
unresolved threads; reviewers đã được yêu cầu. Giữ base main, chưa merge khi thiếu approval.
Main đang ở aad2661. Quy định CONTRIBUTING.md vẫn áp dụng; kiểm tra lại protection/
rules tại thời điểm merge, không suy ra quyền merge từ MERGEABLE. Không bật auto-merge.

### Phiếu xác nhận dùng trên GitHub hoặc buổi nghiệm thu

Người review tự điền từng ô và gửi bằng chính tài khoản của mình. Bản mẫu chưa ký:

| Người xác nhận | Phạm vi bắt buộc | SHA đã xem/test | Kết quả / link review |
| --- | --- | --- | --- |
| Dũng / NguyenQuangDung0309 | Backend, shared transaction, household lock, SQL, tương thích base f09690d | Chưa điền | Chưa xác nhận |
| Tấn Tài / Taiphan05 | CI, PostgreSQL thật, rehearsal/rollback/upgrade, demo/isolation | Chưa điền | Chưa xác nhận |
| Mentor Chung Zen nếu yêu cầu nghiệm thu | Quan sát demo, phạm vi cá nhân và phần còn chờ nhóm | Chưa điền | Chưa trình bày/ghi nhận |

Mẫu nội dung để reviewer copy vào GitHub, thay thông tin rồi tự submit review:

```text
Người xác nhận / vai trò:
PR #6 và HEAD SHA đã review:
CI/run hoặc lệnh đã quan sát:
Các mục checklist đã kiểm tra:
Kết quả: đạt phần nền tảng nháp / cần thay đổi (ghi rõ file, lỗi, cách tái hiện)
Giới hạn chấp nhận và dependency còn mở:
Ngày xác nhận / link review:
```

Nếu chọn Approve, dùng chức năng GitHub review; comment/phiếu demo không tự trở
thành approval hợp lệ. Mọi feedback lỗi phải có căn cứ; chưa có feedback không chứng
minh không còn lỗi. Review trên HEAD cũ phải được đánh giá lại khi HEAD/base thay đổi.

## Giới hạn nghiệm thu

Chỉ nghiệm thu nền tảng Ledger & Tax **nháp**, không phải Sales thật, OCR extraction,
thuế chính thức/chốt kỳ/tờ khai/báo cáo hoặc triển khai production. Snapshot service
chưa có API snapshot công khai mới; demo gọi service nội bộ. Freshness bảo thủ theo
household và chỉ đúng tại SELECT, không là bằng chứng Ledger bất biến.
Production migration/Household/Auth/Sales còn các đầu vào trong
[DUNG_INTEGRATION.md](DUNG_INTEGRATION.md). Các quyết định thuế thuộc BA/Ngọc Thái.
