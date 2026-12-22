# Nghiệm thu kỹ thuật Ledger & Tax — Lê Hoài Bảo

Ngày cập nhật: 2026-12-23  
Repository: [ThaiThanhhh/taxbook-pos](https://github.com/ThaiThanhhh/taxbook-pos)  
PR tích hợp: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)  
Nhánh: `codex/integration-ledger-tax-reports`

## Phạm vi và cách đọc trạng thái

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
