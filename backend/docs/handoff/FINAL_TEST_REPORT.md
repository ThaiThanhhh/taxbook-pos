# Báo cáo kiểm thử cuối — Ledger & Tax

## Bằng chứng QA và Backend khi review #110

| Người chạy | Checkpoint | Phạm vi và kết quả đã ghi |
|---|---|---|
| Lê Hoài Bảo | #110 `dc66380` sau khi đồng bộ main `1e149e1` | `python -m pytest tests/tax -q -rx` đạt 26 PASS, 0 FAIL, 1 XFAIL ở `test_bo_nganh_giong_nhau_o_moi_noi` do danh sách ngành giữa các nguồn chưa đồng nhất. Trong đó oracle đạt 7/7 và TV-14 đến TV-19 đạt 6/6. |
| Phan Tấn Tài | [QA độc lập tại d4b9dc2](https://github.com/ThaiThanhhh/taxbook-pos/pull/110#issuecomment-8227776159), PostgreSQL 16 | UAT-10 đạt 20/20 test cho 19 vector. TV-14/15/18/19 qua Tax HTTP, TV-16/17 qua Sales HTTP đạt. TV-14 lệch snapshot trả 409, khớp trả 200. 11 test Jest ngoài bộ lọc được bỏ qua. |
| Phan Tấn Tài | Backend `4b71f0e`, PostgreSQL local | Sync HTTP 6/6, Error Envelope 8/8, Ledger và pagination 8/8, idempotency 7 đạt và 1 skip. Đồng bộ 100 đơn trong 10,994 giây. Đối chiếu QA gồm bốn ca biên và TV-01 đến TV-06, DV-09, DV-11. |
| Phan Tấn Tài | [PR #113 tại `d66fe1c`](https://github.com/ThaiThanhhh/taxbook-pos/pull/113) | Tài báo runner đạt 8/8 trên PostgreSQL tạm và áp dụng 25/25 bước trên Docker sạch theo manifest #113. |
| Phan Tấn Tài | #92 `e1a5206` và main `9e05443`, PostgreSQL 16 trên Docker | Tài báo DB sạch: Sync HTTP 6/6, idempotency/pagination 8/8 (0 skip), Error Envelope 8/8, Ledger 8/8. Đồng bộ 100 đơn trong 3,957 giây (#92) và 6,199 giây (main), dưới 30 giây. Oracle thuế Python 7/7 và TV-14 đến TV-19 6/6 đối chiếu số BA chốt bằng oracle, ngoài phạm vi HTTP. |
| Phan Tấn Tài | `tan-tai/migration-runner-chung` `337bb3d` trên #112 `5fea957` | Tài báo runner chung 29 bước, checksum chuẩn hóa LF, K0–K9 15/15 trên PostgreSQL 16 tạm. Kiểm chứng Compose và nâng cấp bản sao database có dữ liệu vẫn thuộc Quang Dũng. |
| Lê Hoài Bảo | Backend `c05f5d0`, bộ BA `b56116e` / `2026.2-draft` | [Tái hiện QA lịch sử](QA_HANDOFF_PHAN_TAN_TAI.md), gồm #104 7/7 bằng verifier test và dữ liệu thuế của cấu hình cũ. |
| Lê Hoài Bảo | Main `9e05443`, PostgreSQL 16 sandbox | Backend build, 186 ca Node Ledger/Tax/Reports và 16 ca Jest Tax HTTP/Gateway đã đạt. Bằng chứng BA hiện hành gồm TV-01 đến TV-19 của `40f3f69` / `2026.3-draft`. |

Theo bộ BA hiện hành dùng cho đồ án, TV-16 (Q3) có GTGT
8.000.000 VND, TNCN 1.000.000 VND. TV-17 (Q4) có GTGT 8.000.000 VND,
TNCN 2.000.000 VND. Việc đối chiếu tài liệu #110 xác minh nguồn CSV và
danh sách SQL. Bằng chứng test trong bảng là từ các lượt chạy đã ghi.
Android/Firebase E2E trên bản tích hợp và TLS môi trường triển khai vẫn
chờ bằng chứng nghiệm thu.

**Checkpoint lịch sử trước khi merge #107:** TC-TAX-010 từng đọc CSV theo vị trí cột và báo lỗi khi gặp cột Khung. Lỗi này đã được xử lý trong PR #107, merge commit 1e149e1. Phiên bản hiện tại đọc CSV theo tên cột.

CSV Gate 3 giữ đủ 19 vector BA. Backend đối chiếu đủ 19 ca trong `tax-engine-v2.test.ts`.
Kết quả QA CSV là 14 PASS, 5 SKIP, 0 FAIL. Bộ kiểm thử riêng TV-14 đến TV-19 đạt 6/6.

Xem [đối chiếu manifest với Sales CI](FINAL_HANDOFF_LE_HOAI_BAO.md#đối-chiếu-migration-khi-review-110).

## Tái hiện TV-14 đến TV-19 trên PostgreSQL 16

Lê Hoài Bảo chạy [script QA và hướng dẫn tái hiện](QA_BA_TAX_VECTORS_2026_3.md)
với Backend `9e05443`, nguồn BA `40f3f69`, tham số `2026.3-draft` và
PostgreSQL 16 riêng sau 29 SQL của Sales CI. Engine đạt 19/19. Test Sales
HTTP TV-16/17 xác nhận Q3 và tính nháp Q4. Bốn ca TV-14/15/18/19 ghi
doanh thu qua LedgerService, tính và xác nhận bằng Tax HTTP. TV-14 thử
ADMIN với doanh thu sai trả 409 `SNAPSHOT_INPUT_MISMATCH`, doanh thu khớp
snapshot trả 200. TV-18/19 TNCN thu nhập lần lượt 15.000.000 và 0 VND.

Theo thống nhất Stage2 sandbox, dùng runner chung 29 bước tại
`337bb3d` với `backend/migrations/sales-migration-manifest.json`.
Bảo đã kiểm chứng manifest khớp 29 bước và xác minh các SHA. Kết quả
15/15 trên Docker thuộc lượt chạy do Tài báo. #106 FAIL là bằng chứng
lịch sử của runner cũ. Phương án 25 bước #113 đã được thay thế và Tài
dự kiến đóng PR. Quang Dũng phụ trách tích hợp runner vào #112 và
nghiệm thu Compose cùng bản sao database có dữ liệu.

## Kiểm tra điều chỉnh BA ngày 28/12/2026

OpenAPI hợp lệ qua Redocly, 25 cảnh báo hiện có. Regression HTTP qua
NestJS/PostgreSQL 17 đạt 12/12 ca. HTTP 409 trả đúng `ErrorEnvelope` cho
`PARAMETER_MISMATCH`, `TAX_INPUT_UNAVAILABLE`, `SNAPSHOT_STALE`,
`TAX_PERIOD_OVERLAP` và `TAX_EXPENSE_REVIEW_REQUIRED`. Ledger
`RENTAL_AGENT` thiếu loại hoạt động trả HTTP 422 `VALIDATION_FAILED`.
Luồng chính thức trả HTTP 409 `TAX_POLICY_UNAPPROVED`.

Suite Tax Engine đạt 67/67 ca, gồm đủ 19 vector `2026.3-draft` từ BA
`40f3f69`. Qua HTTP, TV-16 (Q3) giữ GTGT 8.000.000 VND và TNCN
1.000.000 VND. TV-17 (Q4) giữ GTGT 8.000.000 VND và TNCN 2.000.000 VND.
TV-11 dùng `PROPERTY_RENTAL` tại engine. Phạm vi Ledger `RENTAL_AGENT`
chỉ nghiệm thu phản hồi từ chối đầu vào mơ hồ.

## Bằng chứng Sales–Mobile 6A

Flutter analyze đạt theo cờ CI. Bộ non-golden trên bản ghép #92 + 6A +
#103 đạt **1.040 PASS, 0 FAIL, 1 SKIP**.

PostgreSQL sạch chạy 646/646 ca Backend, migration rehearsal 3/3, Reports
PostgreSQL 3/3 và Gateway 4/4. Kết quả 19/19 vector BA giữ đúng checksum.
FR-08 và Full Refund dùng Sales HTTP thật. Regression bao phủ nhiều ngành,
CASH/QR_TRANSFER/CARD, khóa kỳ, household isolation, retry, đồng thời,
rollback và freshness Tax Snapshot. Xem [bàn giao 6A](FINAL_HANDOFF_LE_HOAI_BAO.md#tích-hợp-salesmobile-6a).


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


## Chốt QA #105–#107 trên Backend `0557b2a` (lịch sử)

| Kiểm tra | Kết quả |
| --- | --- |
| #105 `342d7b2` với NestJS và PostgreSQL 17 thật | 15 PASS, 0 FAIL, 0 SKIP. Sync HTTP 6/6, idempotency 8/8. Tải 100 đơn trong 1,233 giây trên máy QA, ngưỡng dưới 30 giây. |
| #106 `29dd735` trên database sạch và chỉ bootstrap Ledger/Tax | FAIL lịch sử của runner #106. Snapshot của PR chỉ có migration 001. Runner dừng khi seed bảng kế toán chưa tồn tại. |
| #106 trên schema `4b71f0e` | FAIL lịch sử của runner #106. Hai lần chạy trả 0 nhưng bỏ toàn bộ migration vì đã có `sales_accounting_config`. `tax_prior_declaration` vẫn vắng mặt. |
| Đường migration của #92 | Áp dụng kế hoạch Sales CI trên PostgreSQL sạch. Nâng schema `4b71f0e` theo thứ tự 026, đề xuất chốt sandbox, 027. Rehearsal kiểm nâng cấp, replay, checksum, rollback và concurrency. |
| #107 `84e4714` | Bộ chuẩn nội bộ 7/7, so bảng sáu ngành 6/6 và 23 phép đối chiếu số học với Tax Engine. Các kết quả giữ `official: false`. |
| TV-14, TV-16 và TV-17 (lịch sử `2026.2-draft`, BA `b56116e`) | Bộ BA lịch sử 17/17. TV-14 GTGT 51 triệu, PIT tỷ lệ 7 triệu, PIT thu nhập 60 triệu. TV-16 GTGT 24 triệu, PIT 1,75 triệu. TV-17 GTGT 8 triệu, PIT 3,5 triệu. Cặp TV-16/17 kiểm thực tế trên HTTP và PostgreSQL. |

Ca đối chiếu cuối năm RENTAL_AGENT cho thuê tài sản với doanh thu 3,2 tỷ và chi phí hợp lệ 600 triệu cho VAT 160 triệu và PIT thu nhập 442 triệu. Đây là ca suy ra từ khung B2 của cấu hình dự thảo. BA cần xác nhận cách giữ/chuyển phương pháp trong năm vượt 3 tỷ, đầu vào lũy kế và đã khai, cách áp với cho thuê tài sản và đại lý bán đúng giá, cùng số kỳ vọng tại thời điểm quyết toán. Chờ bảng Gate 3 và xác nhận BA vòng 2.

- AI #97 `772fe6d` có 467 PASS, 0 FAIL, 0 SKIP với Tesseract eng/vie. Gateway và PostgreSQL xác minh Q4 thiếu trả nguồn rỗng, giữ riêng hai kỳ cùng tiêu đề/ngày đến hạn và từ chối Q0/Q5.
- Android đã boot emulator, build APK debug x64, cài và khởi chạy bản `0557b2a`. Ứng dụng dừng ở bước Firebase vì thiếu build defines của project test. E2E đăng nhập và các luồng nghiệp vụ vẫn chờ.

## Kiểm thử BA vòng 2

`ba-review.integration.spec.ts` kiểm TV-17 qua HTTP và PostgreSQL, 409 nêu kỳ còn thiếu, khai lịch sử, số thuế âm, cách ly hộ, role OWNER/ACCOUNTANT, chốt đồng thời, rollback, snapshot stale, PDF/XLSX và chi phí nhập tay/OCR. Bộ Ledger/Tax tiếp tục chạy đủ vector BA và migration rehearsal. Sales regression bao phủ đơn legacy thanh toán CASH/QR/CARD. Xem trạng thái workflow trên HEAD mới nhất của PR #92.

## Phản hồi BA ngày 27/12/2026

- UAT-09 PASS trên `sao_ke.csv`. Thử thêm 1.663 dòng dời một ngày trước/sau trên PostgreSQL, từ 76,26% lên 95,25%, 0 đề xuất sai. [Số liệu](LEDGER_BENCHMARK.md).
- CSV BA tại `b56116e` được lưu nguyên văn trong `backend/tests/fixtures/ba-tax-test-vectors.csv`. 17/17 kết quả VAT/PIT, khung và kỳ đúng theo bộ BA. TV-14 PIT INCOME giảm từ 90 triệu về 60 triệu do bù trừ giữa hai ngành. PDF/XLSX/CSV được kiểm riêng bằng fixture sandbox.
- PostgreSQL Ledger/Tax 157 PASS. Lượt kiểm riêng engine/export, Reports, migration rehearsal 60 PASS. Hai ca SQL sandbox có HTTP cho preview OWNER và reminders PASS. Các số có giao nhau.
- AI #97 `63fb2f4` ghép thử với code Backend sau review BA, 371 test PASS với Tesseract eng/vie. Không suy ra approval #97 từ kiểm tra tương thích này.

## Kiểm tra bàn giao kỹ thuật trên `5f92e6f`

| Kiểm tra | Kết quả |
| --- | --- |
| PostgreSQL 17 sandbox | Áp dụng 28 script theo thứ tự Sales CI trên database sạch. Rehearsal 3 PASS, 0 FAIL, 0 SKIP, gồm nâng schema cũ, replay, rollback và checksum. |
| Onboarding và Gateway | 7 PASS, 0 FAIL, 0 SKIP qua hai suite Jest. Onboarding sáu ngành, Sales Posting v2, migration 026 và rollback được kiểm tra cùng các ca Gateway. |
| M-52/M-61 qua Flutter và NestJS | Trên #101 `8681b31` / #102 `451f65e`, JWT test chạy qua PostgreSQL, CASH 100 ₫, BANK_TRANSFER 200 ₫, Cashflow CSV `2026-12-20,0,300,-300`. Replay cùng key, cách ly hộ và HTTP 401 đạt. Ca widget mới #101 tái hiện hai key cho cùng payload CASH khi xen lần thử BANK_TRANSFER. PostgreSQL ghi hai khoản riêng khi nhận hai key. |
| UAT-09 | Giữ kết quả TC-LED-004 trước đó vì matcher và runner không đổi. `sao_ke.csv`: 7.919/8.314 đề xuất đúng (95,25%), 0 đề xuất sai, 395 dòng xử lý thủ công, 0 tự chốt. Xem [bằng chứng QA](LEDGER_BENCHMARK.md). |
| UAT-10 | BLOCKED. [BA Tax Rules v2, Q7](https://github.com/ThaiThanhhh/taxbook-pos/blob/e9ca2dc/docs/tax-rules/tax-rules.md#10-điểm-còn-mở-gửi-giảng-viên) ghi chưa có bảng Gate 3. Sáu vector BA hiện có là fixture dự thảo. Giữ bằng chứng engine, kỳ và xuất tờ khai sandbox trước đó. |
| Web Demo và Pull Sync | Giữ bằng chứng Chrome 12/12 và QA #104 7/7 ở các checkpoint tương ứng. Source Web Demo, Gateway, Tax và OpenAPI không đổi từ `4b71f0e`. |
| Dependency audit | 0 advisory production; 20 moderate trên toàn cây dev/tooling. Không đổi lockfile. |

CI code HEAD `5f92e6f`: [Ledger/Tax](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/52111748624), [Sales/Inventory](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/52111748647), [Flutter](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/52111748636), [CI/OpenAPI](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/52111748630). Kiểm tra trạng thái commit bàn giao tại [Checks của PR #92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92/checks). Job tạo Auth golden chỉ chạy thủ công.

## Xác minh bàn giao sau `2297aa7`

- Bộ HTTP integration với PostgreSQL sandbox đạt 137/137, gồm Auth, Gateway và test mới cho pull Sync chồng thời gian với tám thao tác tạo sản phẩm. Hai lần pull liên tiếp thu đủ ID của hộ, mỗi ID xuất hiện một lần, loại dữ liệu hộ khác và nhận thay đổi ngừng hoạt động ở lần pull tiếp theo. Kết quả #104 trước đó là 7/7 với verifier test.
- Flutter API client chạy với source Mobile giống HEAD #92. `LoginApi` gửi PIN, nhận challenge và gửi Firebase proof qua verifier trong NestJS sandbox. JWT do Backend cấp được dùng đọc Ledger, tạo chi phí chuyển khoản và xác minh Cashflow ghi đúng 200 VND thực chi. Ca live đạt 1/1. Android/Firebase trên thiết bị vẫn chưa được kiểm tra, không có SMS thật.
- Ledger/Tax PostgreSQL 138/138 và Reports PostgreSQL 3/3 từ thay đổi M-52. Gateway integration kiểm tra Authorization, 5 MiB, timeout và mã lỗi. Bằng chứng UAT-14 và OCR thật ở Task 3 vẫn gắn với worktree dùng AI #97. #97 và #102 giữ nguyên HEAD và review hiện hành.
- Audit production hiện có 0 advisory. Audit dev/tooling hiện có 20 moderate. Thử `npm audit fix --package-lock-only --ignore-scripts` trên bản sao còn 10 moderate và làm thay đổi hơn 11.000 dòng lockfile. Không đưa thay đổi diện rộng đó vào #92.

## Cập nhật pull Sync

`GET /sync/changes` đạt 2/2 ca Sync của #104 trên PostgreSQL sandbox. Toàn bộ script #104 đạt 7 PASS, 0 FAIL, 0 SKIP với hai hộ và verifier Firebase trong test process. Regression HTTP của Backend kiểm tra cách ly hộ, xác thực, kiểm tra `since`, sản phẩm ngừng hoạt động và dùng lại `server_time` có độ chính xác microsecond. `tax_param_set` dùng quy tắc công bố của `/tax/params`. Với sandbox, cấu hình `TAX_DEMO_ENABLED=true`, `TAX_DEMO_READ_VERSION` và seed đúng phiên bản để thử với dữ liệu `DRAFT_UNVERIFIED`. Route trả 503 nếu chưa có bộ tham số được phép đọc. UAT-09 tiếp tục chờ CSV và đáp án BA.

## Task 5 — nghiệm thu kỹ thuật cuối

| Phạm vi | Kết quả thực tế |
|---|---|
| Backend Jest với PostgreSQL đã migrate | 47 suite, 443 PASS, 0 FAIL, 0 SKIP. Lệnh `npm run test:e2e` đã được nối lại với các suite HTTP/integration hiện có và chạy riêng 134 PASS. Hai tập test có giao nhau. |
| Ledger/Tax/Reports Node tests | 139 PASS và hai ca Reports thiếu schema Sales trong lượt đầu. Hai ca này chạy lại trên DB Sales sạch, 2 PASS. |
| Migration | 3/3 trên PostgreSQL 17. Schema sạch, chạy lại, kiểm tra checksum/rollback và nâng schema Ledger/Tax cũ giữ nguyên dữ liệu. Chuỗi migration Sales cũng dựng thành công trên DB sạch cho HTTP test. |
| QA Auth và Sync | 5 PASS với hai hộ và verifier Firebase test. Hai ca `GET /sync/changes` SKIP do route 404. Fixture lần đầu có lỗi 401 ở những lần submit proof liên tiếp; chạy lại mỗi hộ một challenge đã xác minh với verifier sandbox, hoàn tất 5 ca. |
| Browser Web Demo | Chrome thực hiện 17 màn, bảng checklist 12/12, có tạo/gửi lại/hủy, hoàn toàn phần 130.000 VND với 50.000 tiền mặt và 80.000 chuyển khoản, chi phí/OCR, đối soát CSV, báo cáo và tải PDF/XLSX/CSV. Hai HTTP 422 và 409 là ca từ chối dự kiến. Hoàn tiền trên UI chạy qua Ledger fixture; API Full Refund của Sales được kiểm tra ở suite HTTP. |
| AI | 137 PASS trên AI đã có trong #92, 1 cảnh báo deprecation. Bằng chứng Task 3 của AI #97 là 204 PASS trên HEAD riêng `f59d97f`. |
| Dependency audit | Production 0 advisory. Toàn bộ tree còn 20 moderate ở dev/tooling. Lockfile giữ nguyên. |

CI Task 5 chạy lại sau push. Bảng Task 4 phía dưới ghi số liệu benchmark 100.000 bút toán và điều kiện UAT-09 còn mở.

## Task 4 — Tax, Ledger và QA tích hợp

- Đối chiếu nhánh BA `ngoc-thai/BA-lead` tại `e9ca2dc`. Bộ máy đọc `tax/tax-params.v1.json` và fixture chuẩn hóa `2026.2-draft` của Backend có sáu ngành, bốn khung và cận trên thuộc khung dưới. CSV nguồn có TV-01 đến TV-06. Tài liệu quy tắc mô tả thêm các ca, trong đó có bốn giá trị tại 3 tỷ, 3 tỷ + 1, 50 tỷ và 50 tỷ + 1. Regression HTTP mới dùng bốn ca dẫn xuất qua Ledger và snapshot, kiểm tra cả khung, phương pháp và số VAT/PIT. Giữ nguyên provenance, `DRAFT_UNVERIFIED` và `official=false`.
- Suite Ledger/Tax/Reports đầu tiên đạt 139 PASS, 0 FAIL, 2 SKIP. Hai ca Reports PostgreSQL cần database Sales đã migrate. Cả hai được chạy lại và đạt trên sandbox Sales sạch. Suite Sales, Invoice, Catalog và Auth đạt 428/428 trên sandbox đó. Ledger/Tax kiểm tra YTD, null/0, khóa kỳ, snapshot stale, các định dạng PDF/XLSX/CSV, nhắc hạn và cảnh báo thử nghiệm.
- PR #100 của Tấn Tài được cherry-pick với tác giả gốc. `pytest tests/tax` đạt 13 PASS và 1 XFAIL. Ca XFAIL so sánh tập ngành của Mobile, oracle QA cũ và Backend legacy v0. Oracle độc lập hiện có ba ngành. Fixture và engine v2 được kiểm tra riêng trên sáu ngành.
- PR #104 của Tấn Tài được cherry-pick với tác giả gốc. Năm test Auth đạt với hai hộ thử nghiệm, verifier Firebase trong test process và JWT do Backend ký. Hai test Sync SKIP vì `GET /sync/changes` trả 404. `POST /sync/sales` là route riêng và được kiểm tra trong suite Sales. QA Sync sẽ cần chạy lại khi route đọc thay đổi được triển khai.
- US-13 ghi “Tự khớp ≥80% dòng mẫu”. Với cách đọc trực tiếp, mẫu số là toàn bộ dòng hợp lệ trong bộ mẫu UAT, tử số là các dòng được hệ thống ghép đúng. Benchmark ghi riêng tỷ lệ đề xuất trên mọi dòng, precision, recall trên cặp duy nhất, recall tính cả ambiguous và tỷ lệ bỏ qua ambiguous. Cần BA chốt bộ CSV chính thức và việc tính đề xuất đúng trước khi người dùng xác nhận. Các chỉ số kỹ thuật trên dữ liệu tổng hợp chưa xác nhận UAT-09.
- Benchmark PostgreSQL 17 chạy lại với CSV 100, 500, 1.000 và 5.000 dòng. Tất cả đạt precision 100%, recall cặp duy nhất 100%, recall tính cả ambiguous 85,71%, coverage toàn bộ dòng 60%, bỏ qua ambiguous 100% và không có đề xuất sai. Ở 100.000 bút toán, p50/p95 của phân trang là 94,94/102,32 ms, tổng hợp 110,64/153,77 ms và snapshot 102,67/298 ms trên máy Windows sandbox.

## Bằng chứng trước Task 4

Ngày: 2026-12-23
PR: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)
Code HEAD có CI dưới đây: `75386abe2e9754daf438d9e48208f64f2a14d05e`

## GitHub Actions

| Workflow | Run | Kết quả |
|---|---|---|
| [CI / OpenAPI](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183595985) | 51183595985 | SUCCESS |
| [Sales / Inventory](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183595872) | 51183595872 | SUCCESS |
| [Backend Ledger / Tax](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183596030) | 51183596030 | SUCCESS |
| [Mobile Flutter](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183595982) | 51183595982 | SUCCESS; base 777/777, proposal 782/782; analyze passed |

These initial runs are attached to `75386abe`. After the evidence and handoff commits were pushed, all four workflows also passed on HEAD `a05300726fb6db6bd3392608b462f95e8186ce11`: [CI/OpenAPI 51187104138](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104138), [Sales/Inventory 51187104130](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104130), [Backend Ledger/Tax 51187104288](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104288), [Mobile Flutter 51187104293](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104293). Mobile again passed 777 base and 782 proposal tests. The manual candidate-generation job was skipped by its workflow_dispatch-only condition; the full Flutter base/proposal suites ran. Do not count the conditional candidate job as a skipped test suite. These latest runs are on `a053007`, the current report commit's parent; the next documentation-only commit should receive normal PR CI.

## Backend, database and browser

- `npm ci`: pass; install reports 20 moderate advisories in development/tooling dependencies.
- lint and build: pass in Backend Ledger/Tax workflow.
- Jest ledger: stage 1: 130 passed, 0 failed, 2 skipped; PostgreSQL stage 2: 132 passed, 0 failed, 0 skipped.
- General backend Jest summary: 32 suites passed, 9 skipped; 268 tests passed, 93 skipped of 361. The skipped suites require `DATABASE_URL`; separate workflow with PostgreSQL ran Sales/Inventory 40 suites / 360 tests, all passed, with no pending tests. Do not add these aggregate counts together because suites overlap.
- Reports test: 4 passed, 1 skipped; database-backed Reports demo integration ran in the successful Sales/Inventory workflow.
- Migration rehearsal: 3 passed, 0 failed, 0 skipped.
- `demo:ledger`: two runs against clean isolated schemas; both reported `skipped: 0`.
- Production dependency audit: `npm audit --omit=dev --audit-level=moderate` passed. Dev/tooling moderate findings remain and were not force-upgraded.
- Browser acceptance: PASS 12/12 on isolated PostgreSQL schemas, 17 routes, no unexpected errors/issues. Exact 150.000 VND QR-only sale persisted once; same payload retry was deduplicated; UI, API state and PostgreSQL-backed demo state agreed after reload. Browser run also exercised six sector codes, cash/transfer/split payment, household isolation, locked period rejection, fresh/stale snapshot, tax draft confirm flow, reminders/alerts and PDF/XLSX/CSV downloads.
- Expected HTTP 422 input validation and 409 locked-period responses were part of negative cases and treated as expected; this is not a claim that there were no raw expected error events.

## PostgreSQL benchmark

`benchmark:ledger` used isolated PostgreSQL up to 100,000 ledger entries and captured `EXPLAIN ANALYZE`. Single-runner latency (ms):

| Rows | Ledger list p50/p95 | Aggregation p50/p95 | Snapshot p50/p95 |
|---:|---:|---:|---:|
| 1,000 | 0.99 / 1.09 | 0.51 / 0.59 | 2.37 / 2.54 |
| 10,000 | 4.76 / 5.15 | 2.73 / 3.39 | 4.35 / 4.70 |
| 50,000 | 22.29 / 23.36 | 19.32 / 19.83 | 21.08 / 22.67 |
| 100,000 | 30.26 / 31.62 | 21.14 / 21.55 | 26.44 / 27.16 |

CSV benchmark sizes: 100, 500, 1,000, 5,000 rows. For each size, precision 1.0, recall among unique unambiguous matches 1.0, recall including intentionally ambiguous candidates 0.857142857..., false suggestions 0, and ambiguous abstention 100%. CSV import does not auto-confirm a reconciliation (`auto_matched=0`); ambiguous records require user review. This benchmark does not claim the BA ≥80% metric without the agreed denominator definition.

## Mobile and skip limitations

Flutter CI passed 777 base / 782 proposal tests and analyze. The 21 Auth golden PNGs are proposal baselines pending Mobile owner review. The Android debug APK builds, but the Pixel AVD failed to boot because it needed 7,372.8 MB data partition with only about 7,220.52 MB available. No actual Flutter app-to-Backend/PostgreSQL E2E was run. `mobile/config/env/dev.json` enables fake Auth and fake Sync, and no service listens on port 3000. Browser demo E2E is separate from Mobile E2E.

The 9 backend suites / 93 tests shown as skipped in the embedded test invocation are database-gated, not asserted successful; Sales/Inventory CI separately covers its PostgreSQL suite. Reports showed one skipped test in its default test invocation, while the successful workflow executes the database demo. Remaining skips should be evaluated by owners if they want those suites moved into the common job rather than treated as inapplicable.

## Evidence files

- [Acceptance matrix](FINAL_ACCEPTANCE_LE_HOAI_BAO.md)
- [Mobile QA](FINAL_MOBILE_QA_LE_HOAI_BAO.md)
- [Final handoff](FINAL_HANDOFF_LE_HOAI_BAO.md)
- Screenshots: `backend/demo-web/screenshots/`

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
