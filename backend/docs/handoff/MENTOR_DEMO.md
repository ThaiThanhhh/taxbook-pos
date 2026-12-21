# Demo Ledger & Tax trước mentor Chung Zen — 5–10 phút

Kịch bản này dùng backend demo trên PostgreSQL test, không phải UI hay Sales production.
Trạng thái PR/CI hiện hành và giới hạn còn lại nằm trong
[báo cáo cá nhân](PERSONAL_REPORT_VI.md), [QA continuation](QA_CONTINUATION_2026-12-21.md)
và [benchmark ở commit PR #73 `2edc554`](https://github.com/ThaiThanhhh/taxbook-pos/blob/2edc55444370efe8ebc809e0663e2e2e7c39954c/backend/docs/handoff/LEDGER_BENCHMARK.md). Báo cáo security ở [PR #74, commit `66a57e7`](https://github.com/ThaiThanhhh/taxbook-pos/blob/66a57e7653d97427b1b2eb0dc4602c4e6a9d619f/backend/docs/security/DEV_DEPENDENCY_AUDIT_2026-12-21.md). Các bằng chứng này thuộc PR riêng, không nằm trong checkout PR #71. Production dependency audit sạch không đồng nghĩa
full dev/tooling audit sạch.

## V10 demo status — 21/12/2026

The local Web Demo branch at `http://127.0.0.1:4319/` includes a Reports page and
completed the 23-event flow against disposable PostgreSQL. Navigate to “Báo cáo hoạt
động” to show Daily Profit, Top Products and Cashflow, then “Snapshot kỳ thuế” to show
the sandbox parameter, demo confirmation, alerts, reminder and draft downloads. The
fixture is unapproved; do not present it as a real tax result. PR #83 HEAD
`f25b7b2c35ccd2a5eaf5884dfe3460d4de4ed5e6` is under CI; check its live checks before
the mentor presentation. PR #77 is still Draft.

The current BA ref exposes only tax rule v1.1 / `2026.1-draft` and TV-01–TV-06. Keep
official calculation out of the walkthrough until Ngọc Thái supplies an approved
parameter version and the remaining vectors.

Latest local cross-branch checkpoint (22/12/2026): branch
[`codex/hoai-bao-full-integration`](https://github.com/ThaiThanhhh/taxbook-pos/tree/codex/hoai-bao-full-integration),
HEAD `c3b1e721f56e297d0f1f8a3f002c9179fa6a37bf`, based on main
`d457a2cf15ee5085e2779caa6e982d3d20c42338`. Build/lint passed; Ledger/Tax 68/68,
Reports 4/4 unit plus 1/1 PostgreSQL, migrations 3/3, Ledger demo PASS, Python QA
18 passed / 19 skipped / 1 xfailed, secret scanner 0 findings. This branch has no
GitHub CI because it is a review checkpoint, not a PR. Sales/Auth PostgreSQL checks
remain skipped because port 5432 is occupied and the repository guard requires that
port; Flutter suite could not be run locally, and PR #78's latest full Flutter CI
fails on both base and proposal. Full benchmark and exact test details are in the
[acceptance addendum](ACCEPTANCE.md#v10-cross-branch-integration-checkpoint--22122026).

Tax parameter v2 implementation is now on the same review checkpoint as a separate
`DRAFT_UNVERIFIED` fixture. It demonstrates six groups, B0–B3, formulas, filing and
settlement metadata, legacy ratio normalization and period version pinning. The
fetched BA branch still lacks a v2 document/JSON, so present parser/validation and
PostgreSQL pin evidence only. Do not present fixture rates, boundaries or agent code
mapping as approved policy or as an official calculation. Test evidence is recorded
in the [tax parameter acceptance section](ACCEPTANCE.md#tax-parameter-v2-compatibility-checkpoint--22122026).

Baseline implementation `4499d54` và CI cũ được giữ làm bằng chứng lịch sử. Với demo
này, dùng checks theo HEAD hiện hành của [PR #71](https://github.com/ThaiThanhhh/taxbook-pos/pull/71),
[PR #73](https://github.com/ThaiThanhhh/taxbook-pos/pull/73) và
[PR #74](https://github.com/ThaiThanhhh/taxbook-pos/pull/74), không thay bằng CI của SHA cũ.

## Chuẩn bị trước buổi trình bày

Checkout HEAD mới nhất của PR #71. Trong `backend`, dùng Node >=22 và PostgreSQL test.
Tạo database test theo [hướng dẫn setup](../../DEMO_HANDOFF.md); không dùng DB nhóm.
Ví dụ dưới đây dùng container local đã chuẩn bị theo hướng dẫn đó:

```powershell
$env:TEST_DATABASE_URL='postgresql://dt13:local-test-only@127.0.0.1:55432/ledger_test'
npm ci --no-fund
npm run test:migrations
npm run demo:ledger
```

Chạy thử trước buổi demo, chỉ trình bày khi exit 0 và JSON `result: PASS`.
Không cần JWT hoặc API server riêng: script tự tạo JWT test, bind HTTP loopback/port
ngẫu nhiên, tạo schema test và đóng app/pools/cleanup. Không in credentials ra màn hình.

## Kịch bản nói và chỉ vào kết quả

| Thời gian | Lời trình bày gợi ý | Chỉ vào bằng chứng |
| --- | --- | --- |
| 0:00–1:00 | Giới thiệu vai trò Ledger & Tax, phạm vi demo và các giới hạn nghiệp vụ. | PR #71/#73/#74 và [checklist](ACCEPTANCE.md) |
| 1:00–2:00 | Fake Sales ghi doanh thu qua Ledger; retry chống trùng, transaction rollback và hủy giữ nguyên bút toán gốc rồi tạo reversal. | `demo:ledger` steps; regression stress 10/50/100 request |
| 2:00–3:00 | Tạo chi phí tay và OCR draft; chỉ confirm mới ghi sổ. Nêu rõ demo OCR xác nhận dữ liệu nháp, không chứng minh extraction AI. | Expense/OCR assertions; stress confirm 10/50/100 |
| 3:00–4:00 | Import CSV, xem gợi ý chính xác và xác nhận thủ công; import lặp không thêm dòng, file lỗi rollback nguyên tử. | `demo:ledger`; CSV benchmark từ 100 đến 5.000 dòng |
| 4:00–5:00 | Đọc tổng doanh thu/chi phí, tạo Tax Draft Snapshot trong PostgreSQL và đọc lại qua connection/service mới. | `totals`, snapshot persistence and new-pool assertion |
| 5:00–6:00 | Sửa Ledger để snapshot stale; kiểm tra household khác độc lập và cursor pagination không lẫn hộ. | Revision/stale assertions và isolation tests |
| 6:00–7:00 | Trình bày đo p50/p95/p99 trên 1k/10k/50k/100k dòng, plan tuần tự ở 50k/100k; phân biệt runner CPU/RSS với PostgreSQL chưa đo được. | [benchmark report ở PR #73](https://github.com/ThaiThanhhh/taxbook-pos/blob/2edc55444370efe8ebc809e0663e2e2e7c39954c/backend/docs/handoff/LEDGER_BENCHMARK.md) |
| 7:00–8:00 | Chốt build/lint/tests, PostgreSQL 16, migration rehearsal, production audit 0; nêu 1 high/18 moderate/3 low còn trong dev/tooling audit. | PR checks và [security audit ở PR #74](https://github.com/ThaiThanhhh/taxbook-pos/blob/66a57e7653d97427b1b2eb0dc4602c4e6a9d619f/backend/docs/security/DEV_DEPENDENCY_AUDIT_2026-12-21.md) |
| 8:00–9:00 | Nêu dependency Mobile #72, Sales/Auth/Household/migration cần Quang Dũng, quy tắc/API thuế và Reports cần Ngọc Thái/BA. | [QA continuation](QA_CONTINUATION_2026-12-21.md), [issue #72](https://github.com/ThaiThanhhh/taxbook-pos/issues/72) |
| 9:00–10:00 | Đưa checklist cho Tấn Tài và Dũng ký review; không gọi demo là UI production, không tuyên bố thuế đã được duyệt. | Review requests và trạng thái PR trên GitHub |

Các kiểm tra nằm trong assertions của script, không phải màn hình UI tương tác. Chỉ
khẳng định các bước script đã PASS; CSV match/expense dùng HTTP thật, Fake Sales và
snapshot dùng service nội bộ. OCR ở đây là xác nhận dữ liệu nháp, chưa chứng minh AI OCR.

Nếu mentor yêu cầu chạy lại: `npm run demo:ledger`; mỗi run dùng schema sạch mới.
Snapshot ID trong log không còn truy vấn được sau cleanup. Nếu exit khác 0, dừng trình
bày kết quả thành công và dùng error/assertion để xử lý; không chuyển sang DB nhóm.

## Chốt phần chưa hoàn thành

Snapshot luôn DRAFT, official=false, tax_result=null; không trình bày tổng Ledger là
nghĩa vụ thuế, lợi nhuận kế toán hoặc cashflow. Sales thật/Household/Auth và production
migration chờ Dũng; luật thuế/chốt kỳ/tờ khai/báo cáo chờ BA. #6 đã retarget main theo
xác nhận tích hợp chung nền #5, vẫn chờ review trước merge. Đã chuẩn bị nội dung báo
cáo này, chưa tự gửi cho mentor.
