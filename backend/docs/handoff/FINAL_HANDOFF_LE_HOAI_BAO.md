# Bàn giao cuối — Lê Hoài Bảo · Ledger & Tax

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

## Cập nhật xác minh — 22/12/2026

### BA Tax v2 và PR #85

Đã nhập nguyên trạng nguồn BA mới nhất `ngoc-thai/BA-lead` tại commit `e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9` vào đúng đường dẫn `tax/tax-params.v1.json` (SHA-256 `404049E6535FDAE8BBB944C2051DDD69B2538900E004B77629E67C28CA7C63BD`). Bộ test vector được lấy từ `docs/test-plan/tax-test-vectors.csv` (SHA-256 `975E3FDF3A337596F9DE10F883049C10A1E540D288B9C608F34028EFFB142EB6`). CSV nguồn có TV-01 đến TV-06; TV-07 đến TV-17 không có trong file này, nên không được báo là vector BA đã xác minh. Những ca còn lại mang nhãn DV và là ca dẫn xuất.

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
