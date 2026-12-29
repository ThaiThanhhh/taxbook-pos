# TaxBook POS — Báo cáo checkpoint 5A.5

Ngày 2026-12-25. Nhánh feature/QDung-backend-sales-invoice, HEAD b6f5362. Đã đọc snapshot 5A.4 đính kèm. File báo cáo trong repo được tạo mới, snapshot giữ nguyên.

| Hạng mục | Kết quả |
| --- | --- |
| Docker Desktop và PostgreSQL | PASS. Khởi động Docker Desktop và dùng image postgres:16 có sẵn. Hai container mới chỉ bind loopback, không mount hoặc dùng dữ liệu Dev. Đã dừng cả hai sau kiểm thử và giữ lại dữ liệu test. |
| Migration 001–015 | PASS 14 script theo chuỗi CI, gồm các schema Ledger/Tax và SQL guard ở những bước không có file đánh số. Migration rehearsal PostgreSQL PASS 3/3. |
| Backend build và regression | PASS npm test, gồm build, 278 Jest pass và 95 skip khi chưa cấp DB, sau đó 373/373 Jest trên PostgreSQL, 44/44 suite. Bao phủ Sales, Catalog, Inventory, Invoice, Auth và các luồng thanh toán qua Sales. |
| Ledger, Tax và Reports | PASS Ledger/Tax 47/47 trên PostgreSQL. Reports PostgreSQL 1/1, xác minh cách ly household qua API. Reports không DB 4 pass, 1 skip đã được bù bởi lượt PostgreSQL. |
| Auth và logout concurrency | PASS 11/11 script Auth, gồm logout, session refresh và registration concurrency. SQL constraints Auth 16/16, registration/household 33/33. |
| SQLite v3 → v5 | PASS 1/1 với fixture tạm ngoài repo, chạy AppDatabase thật trên SQLite in-memory. Kiểm tra phiên bản lên 5, giữ giá trị tổng tiền và mã hóa đơn của đơn v3, ba cột hủy nullable và bảng bank_match_outbox. Fixture tập trung vào bảng orders và các thay đổi v4/v5. |
| Flutter non-golden | FAIL 991 pass, 7 fail. Chạy lại riêng ba file lỗi cho kết quả 5 pass, 7 fail. Các test Payment không thuộc nhóm lỗi. |
| OpenAPI | PASS Redocly lint, có 24 cảnh báo. |
| Secret scanner | SKIP Gitleaks/TruffleHog do không có binary hoặc image local. Kiểm tra bổ sung theo mẫu trên cây Git tại HEAD không thấy private key, mẫu Firebase API key, GitHub token hoặc AWS access key. Phạm vi không gồm file local untracked hay toàn bộ lịch sử. |
| Git | PASS git diff --check. Giữ hai file mobile đã sửa và ba file Firebase untracked. Báo cáo là file mới duy nhất trong working tree. |

## Chẩn đoán và chạy lại

- Backend lượt đầu dùng cổng ngẫu nhiên. Inventory và một số script Auth từ chối vì fixture yêu cầu cổng 5432. Đồng thời build đang tạo lại dist làm một số script thiếu đầu ra. Chạy lại sau khi build xong trên container riêng bind 127.0.0.1:5432, qua đủ các nhóm.
- App smoke fail 2 ca vì router ra /onboarding trong khi test mong /home. Secure token storage fail 2 ca với SessionStorageFailure khi lưu access token. Tax screen fail 3 ca do timer còn hoạt động sau khi widget đã dispose. Chạy riêng tái hiện cả 7 ca. Chưa xác định thời điểm các lỗi phát sinh.
- Không sửa mã nghiệp vụ, Firebase hoặc dữ liệu Dev. Không stage, commit, push, merge, build APK hay mở emulator. Dừng tại checkpoint 5A.5 để review.

## Checkpoint 5E — Sales Posting v2

- Nhánh `feature/QDung-backend-sales-invoice`, HEAD `5127feb`; giữ nguyên thay đổi chưa commit của 5D và cấu hình local. Đã đối chiếu `d59f1d46`, `150d870f`, `38e91185`; cả ba là tổ tiên của HEAD.
- `POST /sync/sales`, `posting_version: 2`: từng dòng tham chiếu `product_version`. Backend tra revision theo household từ identity và stable product ID, lưu snapshot ngành, phiên bản, giảm giá và doanh thu dòng. Phân bổ VND bằng BigInt, đồng hạng phần dư ưu tiên dòng đứng trước. Không lấy ngành của household thay snapshot.
- Sales chuyển `revenue_by_sector` thành `sector_amounts` của `recordSale()` trên cùng SQL transaction với sale, items, payments, tồn kho và Invoice Outbox. Ledger giữ thanh toán ở cấp đơn; đơn 0 VND có bút toán doanh thu 0 theo ngành nhưng không tạo bút toán thu tiền hay hóa đơn.
- Fingerprint chuẩn hóa thứ tự payments; replay kiểm tra tập bút toán gốc, không ghi lại tồn kho, thanh toán hoặc Outbox. Payload khác, đổi posting version, hoặc tập Ledger không đầy đủ bị từ chối. Đơn review cũ không được tự động xử lý lại.
- Migration `020_sales_v2_posting_date_and_review.sql` bổ sung ngày ghi sổ bất biến cho v2 và hỗ trợ lý do review. Không sửa migration 001–019 và không tái dựng dữ liệu cũ.
- **Chưa bật rollout:** chỉ cho phép opt-in trong test. Tax Snapshot hiện chỉ lưu tổng doanh thu/chi phí/số dòng, không có breakdown theo ngành. Cần contract Tax Snapshot được thống nhất và nghiệm thu trước khi bật ngoài sandbox. Không áp dụng tham số thuế draft, không mở ngành mới và không sửa Partial Refund.

| Hạng mục | Kết quả |
| --- | --- |
| Backend build | PASS `npm run build`. |
| PostgreSQL 16.15 | PASS chuỗi CI tới migration 020 trên database test mới, container chỉ bind `127.0.0.1:5432`. Jest kiểm tra replay migration 017 và 020. |
| Jest PostgreSQL | PASS 430/430, 47/47 suite, gồm baseline 5D. Lượt đầu 428/430 do fixture v2 để lại job Invoice Outbox; đã cô lập cleanup theo household test và chạy lại trên container mới. |
| Node PostgreSQL | PASS 167/167: Ledger, Tax, Reports, Household và migration rehearsal. |
| Auth | PASS 11/11 script, gồm logout, session và registration concurrency. |
| OpenAPI và Git | PASS OpenAPI lint (26 cảnh báo), `git diff --check`; không có file staged. |
| Secret scanner | SKIP Gitleaks/TruffleHog do không có binary; kiểm tra theo mẫu trên dòng thêm trong phạm vi Backend/OpenAPI/CI: 0 kết quả. Không mở hay scan cấu hình local. |
| Tax Snapshot theo ngành | SKIP — chưa có contract lưu breakdown theo ngành. |

Bằng chứng tích hợp: đơn ba dòng giá 100 VND, hai dòng cùng ngành, giảm 1 VND; Ledger ghi 199 + 100 = 299 VND. Cash 99 VND và Bank 200 VND, Cashflow M-61 không đếm trùng sau retry đồng thời. Các test đối chiếu thêm Inventory, Payment và Invoice Outbox, đổi ngành trước lần sync đầu, revision thiếu/sai household/ngành không hỗ trợ, kỳ khóa, replay legacy và rollback khi Ledger/Inventory/Outbox lỗi.

Đã dừng container `taxbook-5e-final-b240bac9`; không xóa volume hay truy cập Dev DB/Firebase. Không stage, commit, push hoặc merge. Dừng tại checkpoint 5E để review.

## Checkpoint 5F — FR-08 và Full Refund

- HEAD `5127feb`, nhánh `feature/QDung-backend-sales-invoice`; giữ nguyên toàn bộ thay đổi 5D/5E, cấu hình mobile local và migration 001–020.
- API FR-08: `POST /api/v1/sales/{sale_id}/cancel`; header `Idempotency-Key` UUID, body `{ "reason": "..." }`. Trả `200` cùng chi tiết sale `CANCELED`; `400` input sai, `404` không có đơn trong household hiện tại, `409` kỳ khóa/khác payload/trạng thái không hợp lệ/hóa đơn cần đối soát.
- State transition: `SYNCED → CANCELED`. Chỉ hủy toàn phần và nhận lại hàng đã trừ. Không sửa Sales/Payment/Ledger gốc ngoài trạng thái Sales. Bút toán đảo dùng ngành, CASH/BANK và ngày gốc; `SALE_RETURN` đối ứng `SALE_OUT` hiện có. Retry kiểm tra đầy đủ các bút toán đảo, movement và tình trạng Outbox; không ghi trùng.
- Invoice: `PENDING (attempts=0) → SUPPRESSED`; nếu worker đã claim hoặc có hóa đơn, từ chối và giữ nguyên để đối soát. Hủy đơn không gửi tiền và không đánh dấu hóa đơn đã hủy. Ledger, Inventory, Invoice Outbox và sự kiện hủy cùng SQL transaction. Payment gốc được giữ nguyên; chỉ có Ledger đối ứng.
- Full Refund API/state transition: **chưa mở**. Có `refundSale(household, input, transaction)`, hỗ trợ `refund_id`, ngày điều chỉnh và allocation ngành/payment, nhưng [tài liệu bàn giao](backend/docs/handoff/LEDGER_REFUND_CONTRACT.md) chưa chốt nguồn xác nhận payout, ngày nghiệp vụ/timezone, quyền chấp nhận và xử lý hóa đơn/credit note. Không dùng Ledger posting làm bằng chứng ngân hàng đã hoàn tiền. FR-08 từ chối đơn đã có refund; không tạo endpoint thứ hai mô phỏng hoàn tiền. Không mở Partial Refund.
- File mới: migration 021, controller/service hủy; cập nhật đăng ký Sales module, helper kiểm tra v2, Inventory return, trạng thái Invoice Outbox, test PostgreSQL, OpenAPI và tài liệu/CI. Sales Posting v2 vẫn chỉ opt-in trong sandbox.

### Bằng chứng PostgreSQL 16.15

- Legacy: nhập 100, bán 3 × 45.000 VND, tồn 97, hủy trả tồn về 100 với đúng một movement +3. Doanh thu và CASH lần lượt có một bút toán gốc +135.000 và một bút toán đảo −135.000; cả hai về ròng 0. Hai request đồng thời trả cùng kết quả; key hoặc lý do thay đổi bị từ chối. Outbox `SUPPRESSED`, Payment và tổng đơn gốc không đổi.
- V2 sandbox: doanh thu ngành 199 + 100 VND, Cash 99 và Bank 200 VND. SQL trực tiếp xác nhận từng bút toán đối dấu −199, −100, −99, −200. Cashflow M-61 ghi 299 thu và 299 chi kế toán, ròng 0. Tiêm lỗi lần lượt ở Ledger, Inventory và Outbox; cả ba lần không thay đổi tồn kho hay Cashflow, sau đó retry thành công.
- Tax Snapshot tổng hợp, không áp tham số thuế: trước hủy snapshot 299 VND ở revision 0; sau hủy snapshot cũ stale (`LEDGER_REVISION_CHANGED`) và vẫn giữ 299 VND, snapshot mới 0 VND ở revision 4. Regression Ledger độc lập kiểm tra freshness sau refund.
- Đơn của household khác, kỳ đã khóa, Outbox đã claim và đơn đã có Full Refund qua Ledger port đều bị từ chối. Kiểm thử Ledger refund là dữ liệu sandbox, không phải gọi payment provider hay xác nhận payout thật.

| Hạng mục | Kết quả |
| --- | --- |
| Backend build, toàn chuỗi CI tới migration 021 | PASS |
| Jest tích hợp PostgreSQL | PASS 432/432, 47/47 suite. Các lượt trước phát hiện fixture chưa đăng ký route, phép so sánh UUID/text trong SQL test và cleanup thiếu bảng con; sửa rồi chạy lại trên container mới. |
| Node PostgreSQL và Auth | PASS 167/167 (Ledger, Tax, Reports, Household và migration rehearsal); PASS 11/11 script Auth, gồm logout/session/registration concurrency. |
| OpenAPI, `git diff --check` | PASS; OpenAPI có 26 cảnh báo. |
| Secret scanner | SKIP Gitleaks/TruffleHog (không có binary); kiểm tra mẫu trên dòng thêm trong Backend/OpenAPI/CI: 0 kết quả. |
| Full Refund API, payout/provider, race qua hai API và xử lý hóa đơn đã phát hành | SKIP — thiếu contract; không báo đã hoàn tiền hay điều chỉnh hóa đơn. |
| Snapshot freshness và fault injection | PASS FR-08 end-to-end cho snapshot tổng hợp, PASS stale sau refund ở Ledger. PASS rollback Ledger/Inventory/Outbox. Không tạo thao tác ghi Payment hoặc payout nên không báo PASS fault injection tại provider. |

Container PostgreSQL cuối `taxbook-5f-e2e-f5d76707` chỉ bind loopback và đã dừng. Không xóa dữ liệu nghiệp vụ, không truy cập Dev DB/Firebase, không sửa Flutter/cấu hình local, không stage, commit, push hoặc merge. Dừng tại checkpoint 5F để review.

## Checkpoint 5G — Invoice lifecycle sandbox

- Baseline `5127feb`, nhánh `feature/QDung-backend-sales-invoice`; giữ 5D/5E/5F. Audit: `InvoiceModule` đã được import trong Nest, repository và worker CLI đã có; chưa có InvoiceController/InvoiceService HTTP. Worker CLI có one-shot và watch riêng, HTTP không tự phát hành. OpenAPI có danh sách, chi tiết và retry; chưa có tra cứu qua sale. Thư mục SRS chỉ có README, nên đối chiếu thêm OpenAPI và tài liệu bàn giao Sales/Invoice; không tìm thấy contract điều chỉnh hóa đơn đã phát hành.
- Đơn dương đã ghi Sales/Ledger/Inventory/Payment → một job `PENDING`. Đơn tổng 0 → không enqueue. Worker claim bằng `FOR UPDATE SKIP LOCKED` và lease theo attempt → `PROCESSING`. Chỉ khi nhận kết quả phát hành hợp lệ mới commit invoice `ISSUED`, job `ISSUED` và Sales `INVOICED`. Không ghi lại Payment, Ledger hoặc Inventory.
- Lỗi tạm thời đã xác minh chưa phát hành → `RETRY`; lỗi vĩnh viễn hoặc hết ngân sách retry → `FAILED`; không rõ kết quả → `RECONCILIATION_REQUIRED`, không gửi lại tự động hay thủ công. Lease hết hạn do worker chết hoặc DB lỗi sau khi provider trả thành công chỉ replay với cùng `invoice_id` của Mock sandbox idempotent. Không áp dụng mặc định này cho provider thật.
- FR-08 và Invoice cập nhật theo thứ tự khóa Sales rồi Outbox. Chỉ job `PENDING` chưa từng claim được chuyển `SUPPRESSED`; từ chối hủy khi worker đang xử lý, provider chưa rõ kết quả hoặc invoice đã phát hành. Cần BA/provider duyệt contract đối soát, điều chỉnh/thay thế/hủy chứng từ trước khi hỗ trợ bên ngoài sandbox.
- API: `GET /invoices` (cursor/status, có `page/per_page` → `data/meta` tương thích Mobile hiện tại); `GET /invoices/{invoice_id}`; `GET /invoices/by-sale/{sale_id}` trả trạng thái Outbox, invoice ID và invoice nullable; `POST /invoices/{invoice_id}/retry` chỉ đẩy sớm một retry đã xác minh chưa phát hành, không reset attempt. Cùng khóa không thay đổi lịch lần nữa. Tất cả dùng household từ JWT. Mobile chưa tự gọi path by-sale trong màn chi tiết Sales; không thay Flutter trong checkpoint này.
- Mock trả series `MOCK-DEMO`, API đánh dấu `issuance_mode=SANDBOX`; không có kết nối nhà cung cấp thật hay hóa đơn điện tử thật. Dữ liệu còn lại được đánh dấu `UNVERIFIED`, không suy diễn đã phát hành thật.
- File: Invoice controller, provider interface, worker, repository và đăng ký module; đồng bộ khóa FR-08; tài liệu Invoice, OpenAPI, CI, migration 022 và test E2E. Không sửa migration 001–021.
- Docker Desktop/WSL không khởi động được vì thiếu tài nguyên (`0x800705aa`). Không sửa cấu hình hệ thống, không xóa volume; chuyển sang PostgreSQL native 16.15 portable trong thư mục tạm, bind `127.0.0.1`, tạo hai database test mới. Lượt PostgreSQL đầu phát hiện trạng thái đối soát dài hơn `VARCHAR(20)`; đã mở cột thành `VARCHAR(32)` trong migration 022 và chạy lại.

### Nghiệm thu PostgreSQL

- Tạo sản phẩm cơm 45.000 VND, nhập 100, bán 3 và thu 135.000 VND. Tồn cuối 97; Payment, Ledger và Reports đều ghi 135.000 VND. API theo sale trả `PENDING` và `invoice: null` trước phát hành.
- Provider 503 có xác nhận chưa phát hành → `RETRY`. Retry đúng khóa trả 202, khác khóa không đổi lịch. Sau kết quả Mock thành công, tiêm lỗi ghi PostgreSQL: job vẫn `PROCESSING` không có invoice. Worker mới tiếp nhận lease hết hạn với cùng invoice ID, giữ provider reference gốc, lưu đúng một hóa đơn `MOCK-DEMO`, sale `INVOICED`. Replay Sales không tạo bản ghi tài chính hay hóa đơn mới.
- PASS tra cứu theo sale, chi tiết có dòng bán, cursor sang trang kế tiếp, từ chối cursor/ID thuộc household khác, và shape page cho Mobile. PASS FR-08 suppress trước khi worker claim, từ chối khi worker giữ job và sau khi đã phát hành. Timeout mô phỏng chuyển `RECONCILIATION_REQUIRED`; không retry và không hủy. Lỗi provider vĩnh viễn chuyển `FAILED`.

| Hạng mục | Kết quả |
| --- | --- |
| Backend build và chuỗi CI tới 022 | PASS trên PostgreSQL native 16.15. |
| Jest PostgreSQL | PASS 434/434, 47/47 suite. |
| Ledger, Tax, Reports, Household và migration rehearsal | PASS 167/167 trên PostgreSQL. |
| Auth | PASS 11/11 script, gồm logout/session/registration concurrency. |
| Worker runtime CLI | PASS one-shot trong process Node riêng, chỉ dùng fixture local: Sales `INVOICED`, Outbox `ISSUED`, attempts=1, series `MOCK-DEMO`. |
| OpenAPI, `git diff --check` | PASS; OpenAPI 27 cảnh báo. |
| Secret scanner | SKIP Gitleaks/TruffleHog (không có binary); kiểm tra mẫu trên diff Backend/OpenAPI/CI: 0 kết quả. |
| Hóa đơn điện tử thật, điều chỉnh/hủy hóa đơn đã phát hành, callback/payout thực | SKIP — thiếu contract BA/provider, ngoài sandbox. |

Đã dừng PostgreSQL portable sau kiểm thử, không xóa database/volume. HEAD vẫn là `5127feb`; không stage, commit, push hoặc merge. Không sửa Flutter, Firebase hoặc cấu hình local. Posting v2 vẫn không rollout; Full/Partial Refund API vẫn đóng. Dừng tại 5G để review.

## Checkpoint 5H — Full Refund sandbox

- HEAD `5127feb` trên `feature/QDung-backend-sales-invoice`; giữ 5D–5G. Đã xác minh `d59f1d46`, `150d870f`, `38e91185` là tổ tiên và đọc [Ledger refund contract](backend/docs/handoff/LEDGER_REFUND_CONTRACT.md). Không thay Ledger, Reports hoặc Tax của Bảo.
- API mới: POST/GET `/api/v1/sales/{sale_id}/refunds`, GET `/api/v1/sales/{sale_id}/refunds/{refund_id}`. Chỉ bật với `SALES_REFUND_SANDBOX=true`, DSN loopback và database thực `taxbook_sales_test`. OWNER/ADMIN tạo; ACCOUNTANT chỉ đọc; household từ JWT. POST yêu cầu UUID Idempotency-Key, amount_vnd, reason, returned_items tùy chọn; trả 201 và bản ghi cũ cho retry cùng fingerprint. Validation, quyền truy cập, xung đột, kỳ khóa và payout chưa xác nhận trả ErrorEnvelope.
- State machine: `SYNCED → REFUNDED` khi xác minh đủ toàn bộ Payment/Ledger gốc, ngày chấp nhận theo múi giờ kế toán, payout mô phỏng xác nhận và mọi thao tác PostgreSQL commit. Refunded/Canceled hoặc có refund Ledger ngoài luồng không được hoàn lại; không thực hiện Partial Refund hay tự tính số dư của khoản ngoài luồng chưa đối soát. Không chuyển ngày để vượt kỳ đã khóa.
- Chỉ Outbox chưa từng gửi được `SUPPRESSED`. Job đã claim, hóa đơn đã lưu hoặc kết quả không rõ đều chặn refund. Không gọi payment provider: `SALES_REFUND_MOCK_PAYOUT=CONFIRMED` tạo evidence nội bộ ghi SANDBOX; không có evidence thì 503, không phát sinh hiệu ứng. Client không thể gửi xác nhận hoặc ngày ghi sổ.
- Migration 023 bổ sung Sales status, refund identity/fingerprint, confirmation và payment allocation bền vững; không sửa 001–022. Sử dụng snapshot v2 đã kiểm tra lại với Ledger, hoặc projection Ledger legacy đã đối chiếu với tổng và Payment gốc; không lấy ngành/giá mới của Catalog hay Household. Hoàn kho theo lượng thực trả từng dòng, chỉ cho sản phẩm đã có SALE_OUT, SALE_RETURN dùng refund_id.
- PostgreSQL 16.15 cô lập: CASH 3 × 45.000 VND, tồn 100 → 97 → 100, đúng một SALE_RETURN +3; CASH và doanh thu ròng đều 0. Retry đồng thời cùng ID/evidence; khác payload, key mới, khác household, role sai, kỳ khóa, hóa đơn đã phát hành/đang claim/không rõ, số tiền hoặc qty sai và payout chưa xác nhận đều được kiểm tra. Refund và cancel đồng thời chỉ một bên ghi điều chỉnh.
- Mixed v2: hoàn CASH 70 + BANK 130; Ledger âm 100 VND mỗi ngành gốc, dù Catalog đã đổi ngành. Không trả hàng nên không ghi SALE_RETURN. Reports giảm doanh thu 200 VND, cash outflow tăng 200 VND, snapshot cũ stale và snapshot mới giảm đúng 200 VND. Không triển khai breakdown Tax Snapshot theo ngành.
- Tiêm lỗi tại Payment, Ledger, Inventory, Outbox và cập nhật Sales: mọi hiệu ứng rollback, retry hợp lệ thành công.

| Hạng mục | Kết quả |
| --- | --- |
| Backend build, CI đến migration 023 và chạy lại 023 | PASS |
| Jest PostgreSQL | PASS 438/438, 47/47 suite |
| Ledger/Tax/Reports/Household/migration rehearsal | PASS 167/167 |
| Auth, gồm logout/session/registration concurrency | PASS 11/11 |
| OpenAPI và git diff --check | PASS; OpenAPI 27 cảnh báo |
| Secret scanner | SKIP công cụ chuyên dụng không có; kiểm tra mẫu trên diff phạm vi Backend/OpenAPI/CI: 0 kết quả |
| Refund production, payout/đối soát thật và xử lý hóa đơn đã phát hành | SKIP — BA/provider cần chốt nghiệp vụ; phía Bảo còn contract Tax Snapshot breakdown theo ngành nếu cần rollout |

File mới chính: refund DTO, controller/guard, service, repository, sandbox payout, helper xác minh projection gốc và migration 023. Cập nhật Sales module, FR-08 dùng lại helper, Inventory return, test tích hợp, CI/OpenAPI và tài liệu. PostgreSQL test đã dừng, không sửa cấu hình local, không truy cập Dev/Firebase, không stage, commit, push hoặc merge. Dừng tại 5H để review.

## Checkpoint 5I.A — Backend handoff

- Push thường vào feature/QDung-backend-sales-invoice từ e57ab35. Local HEAD và remote HEAD đã đối chiếu: 08afdebbfd9ef4acbf873ca5f4ed4a8cc7a0ce0e.
- Migration 016–023 đầy đủ, xác nhận baseline PostgreSQL Jest 438/438 (47 suite) từ kết quả 5H; không chạy lại ở bước lưu checkpoint. git diff --cached --check PASS. Quét mẫu credential trên phạm vi commit và các commit sắp push không tìm thấy kết quả; không có scanner chuyên dụng.
- [PR #58](https://github.com/ThaiThanhhh/taxbook-pos/pull/58). Fetch xác nhận nhánh Bảo ở 848ef7e, không merge PR #92. Giữ báo cáo này và 3 file cấu hình Firebase local ngoài commit.

### Danh sách 41 file trong commit

- .github/workflows/backend-sales.yml
- api/openapi.yaml
- backend/migrations/020_sales_v2_posting_date_and_review.sql
- backend/migrations/021_sales_cancellation.sql
- backend/migrations/022_invoice_reconciliation.sql
- backend/migrations/023_sales_full_refunds.sql
- backend/migrations/README.md
- backend/src/modules/catalog/inventory.repository.ts
- backend/src/modules/invoice/README.md
- backend/src/modules/invoice/invoice-outbox-worker.service.ts
- backend/src/modules/invoice/invoice-outbox.repository.ts
- backend/src/modules/invoice/invoice-provider.ts
- backend/src/modules/invoice/invoice.controller.ts
- backend/src/modules/invoice/invoice.module.ts
- backend/src/modules/invoice/invoice.repository.ts
- backend/src/modules/invoice/mock-invoice.provider.ts
- backend/src/modules/sales/README.md
- backend/src/modules/sales/dto/full-refund.dto.ts
- backend/src/modules/sales/dto/sync-sales.dto.ts
- backend/src/modules/sales/sales-accounting-context.service.spec.ts
- backend/src/modules/sales/sales-accounting-context.service.ts
- backend/src/modules/sales/sales-amounts.spec.ts
- backend/src/modules/sales/sales-cancellation.controller.ts
- backend/src/modules/sales/sales-cancellation.service.ts
- backend/src/modules/sales/sales-ledger-v2.contract.ts
- backend/src/modules/sales/sales-ledger.adapter.spec.ts
- backend/src/modules/sales/sales-ledger.adapter.ts
- backend/src/modules/sales/sales-offline-routing.service.ts
- backend/src/modules/sales/sales-original-posting.ts
- backend/src/modules/sales/sales-posting.service.ts
- backend/src/modules/sales/sales-refund.controller.ts
- backend/src/modules/sales/sales-refund.repository.ts
- backend/src/modules/sales/sales-refund.service.ts
- backend/src/modules/sales/sales-sync-review.repository.ts
- backend/src/modules/sales/sales-sync.controller.integration.spec.ts
- backend/src/modules/sales/sales-sync.controller.ts
- backend/src/modules/sales/sales-versioned-contract.ts
- backend/src/modules/sales/sales-versioned-replay.ts
- backend/src/modules/sales/sales.module.ts
- backend/src/modules/sales/sales.repository.ts
- backend/src/modules/sales/sandbox-refund-payout.ts

## Checkpoint 5I.B — tích hợp Ledger của Bảo, chờ review

- Fetch xác nhận QDung `08afdebbfd9ef4acbf873ca5f4ed4a8cc7a0ce0e`, Bảo `848ef7ee08297ec302567a44e9fb3b808c84e08c`. Backup `backup/QDung-before-bao-5ib-20261226` ở baseline. Merge thử trong worktree `$env:TEMP/taxbook-5ib-integration`, nhánh `integration/QDung-bao-5ib`; chưa tạo merge commit.
- Một conflict trong test Sales sync; giữ test 5D–5H, đưa case split-payment của Bảo vào luồng v2 snapshot, thay vì chạy case cũ dựa vào Catalog hiện tại. Không sửa Ledger ngoài thay đổi đã fetch của Bảo. Migration 016–023 không bị sửa.
- Payment legacy vẫn gộp theo CASH/BANK. V2 cũ kiểm tra chính xác layout gộp; v2 mới lưu marker bất biến bằng migration 024 và kiểm tra đúng amounts, book, ngày, fingerprint và từng ref `SALE_PAYMENT`, `SALE_PAYMENT:2`, `SALE_PAYMENT:3`, … theo thứ tự canonical trên từng book. Không có fallback từ v2 mới sang layout gộp, không backfill bút toán.
- Ca sandbox giảm 1 VND: doanh thu 199 + 100 = 299; CASH 99, BANK 20 + 50 + 130. Đổi flag không đổi replay. FR-08 đảo đủ từng ref và hoàn kho; Full Refund hỗn hợp dùng CASH/QR/CARD gốc và ghi Ledger âm theo snapshot. Reports và Tax Snapshot tổng hợp qua regression; không mở breakdown theo ngành, production refund hoặc rollout v2.
- AI gateway: dòng 63 gán `JWT_SECRET` từ literal fixture ở dòng 9, dùng ký JWT cho integration test với upstream loopback. Không hiển thị giá trị, không sửa module AI hay scanner. Gitleaks không có sẵn; tải official binary không thành công vì Schannel không kiểm tra được thu hồi chứng thư, không bypass TLS. Quét mẫu credential trên phạm vi diff: 0. CI scanner gốc chưa được xác minh lại; chuyển chủ module AI xử lý fixture nếu CI vẫn báo.
- Build, migration CI 001–024 (gồm replay 024), Jest PostgreSQL **439/439**, OpenAPI (27 cảnh báo) và `git diff --check`/cached check: PASS. Sandbox dùng PostgreSQL 16.15 portable bind loopback; không dùng Dev/Firebase.
- Node PostgreSQL **167/167**; Auth **11/11**, gồm logout, session và registration concurrency. PostgreSQL test đã dừng. Không còn entry unmerged, đã stage 11 file tích hợp trong worktree; HEAD vẫn là QDung và MERGE_HEAD vẫn là Bảo. Nhánh feature và toàn bộ file local gốc giữ nguyên; không push.

## Checkpoint 5I.C — tích hợp và push

- Merge commit: 91b117a30b0f6f08ae94d9ae143ec4c13383f3a0, đúng hai parents 08afdeb và 848ef7e. Không còn conflict; migration 024 giữ layout cũ, không backfill hoặc dựa vào flag.
- Commit riêng AI Gateway: a7b0e169fb6aa70b32c0de4e26d788a5e9b6d102. JWT ký bằng khóa sinh runtime, không thay scanner/allowlist. Scanner CI chạy tại root worktree: 923 file, 0 cảnh báo; AI Gateway 4/4.
- Backend build, migration 001–024 và replay 024, Jest PostgreSQL 439/439, Node PostgreSQL 167/167, Auth 11/11, OpenAPI (27 cảnh báo) và git diff --check: PASS. PostgreSQL test đã dừng.
- Đã fast-forward feature/QDung-backend-sales-invoice và push thường; remote HEAD trùng local HEAD a7b0e169fb6aa70b32c0de4e26d788a5e9b6d102. Hash của ba file cấu hình Firebase local không đổi; báo cáo vẫn ngoài commit.
- [GitHub Actions – Backend Sales and Inventory](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51896342726): queued ở lần kiểm tra đầu sau push, chưa có kết luận. Không sửa main, không bật rollout hoặc Refund production, không truy cập Dev/Firebase.
- Kiểm tra lại CI: workflow đã chuyển sang in_progress; chưa có kết luận tại thời điểm dừng 5I.C.

## Checkpoint 5I.D — nghiệm thu Backend sandbox

- HEAD local và remote feature đều là `a7b0e169fb6aa70b32c0de4e26d788a5e9b6d102`. [GitHub Actions](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51896342726): **completed / success**. Không có diff nghiệp vụ/schema/CI so với baseline. Migration 001–024, Flutter và cấu hình local giữ nguyên; chỉ bổ sung tài liệu local, không commit/push.
- Tổng hợp kết quả 5I.C: build, migration CI đến 024 và replay 024, Jest PostgreSQL **439/439**, Node PostgreSQL **167/167**, Auth **11/11**, AI Gateway **4/4**, scanner CI **923 file/0 cảnh báo**, OpenAPI và diff check đều PASS. Không chạy lại PostgreSQL khi nghiệm thu tài liệu.
- Nghiệm thu sandbox: onboarding và household isolation, Product Revision/stock-in, Sales/Payment/Ledger, Invoice Worker và recovery, Reports, FR-08, Full Refund sandbox, offline replay/review, Posting v2 layout cũ/mới và đổi flag. Đây không phải nghiệm thu Flutter hay production.
- Bàn giao [contract và kế hoạch 6A](backend/docs/FLUTTER_SALES_INVOICE_HANDOFF.md): endpoint, payload/response, retry và lỗi, queue offline, runtime, Invoice Worker và refresh Home/Reports/Invoice. Lưu ý `/sync/changes` chưa có controller; dùng Catalog incremental hiện hành.
- Blocker production: Tax Snapshot đa ngành, ADR-021, migration sandbox guard, Invoice Provider thật, Refund payout thật và điều chỉnh hóa đơn đã phát hành. Không mở nghiệp vụ hoặc rollout; không truy cập Dev/Firebase hoặc merge main. Dừng tại 5I.D.

## Checkpoint 6A.1 — Mobile Backend integration foundation

- Baseline `a7b0e169fb6aa70b32c0de4e26d788a5e9b6d102`. Fetch PR để audit, không merge: [#102](https://github.com/ThaiThanhhh/taxbook-pos/pull/102) `dc6a55b` chạm onboarding, router, Home/Reports; [#103](https://github.com/ThaiThanhhh/taxbook-pos/pull/103) `e0e2491` chạm Auth, product repository/form, stock local, cart và Sales UI; [#104](https://github.com/ThaiThanhhh/taxbook-pos/pull/104) `da477eb` chỉ có acceptance test login/đổi dữ liệu, không sửa Mobile runtime. Không ghi đè các file Auth, repo sản phẩm đang overlap, widget hoặc router.
- Kết nối luồng đọc Catalog hiện hữu với `ProductApi.list`, Dio và auth interceptor. Opt-in compile-time `ENABLE_BACKEND_CATALOG_READ=true`, chỉ flavor dev, fake Auth/Sync đều tắt. Với thiết bị nối reverse dùng `API_BASE_URL=http://127.0.0.1:3000/api/v1`, `FLAVOR=dev`, `ENABLE_FAKE_AUTH=false`, `ENABLE_FAKE_SYNC=false`, `PAUSE_OFFLINE_REPLAY=true` để không chạy Sales write của client cũ. Không sửa file env/Firebase. ADB CLI truy cập được nhưng không có thiết bị, chưa thực hiện reverse.
- Cache đọc riêng trong SQLite per-account, thêm scope URL/account/household; không sửa các bảng Products/Orders/Outbox hiện hữu, không nâng schema v5, không mất đơn chờ. Catalog đi hết cursor với cùng `updated_since`, chỉ lưu sau khi hoàn tất cả lượt; chồng 1 ms để không bỏ bản ghi có timestamp trùng. Giữ ID server, không xóa dòng inactive, chỉ lọc khỏi danh mục đang bán; lỗi mạng dùng cache của scope hiện tại. Product local/pending được giữ trong kho local cũ, không tự ghép với dữ liệu remote; nối luồng chỉnh sửa và đối soát ở 6A.2.
- Auth và session giữ nguyên Firebase flow. Audit refresh rotation, restore shop profile và logout bằng provider hiện hữu; không gửi SMS. Cơ chế test Backend dùng verifier fixture, không phải chứng nhận login Firebase Android thật. Chưa có thiết bị/Firebase sandbox đã xác minh cho E2E Android.
- PostgreSQL loopback sandbox: HTTP Catalog authenticated PASS (401 khi không token, cursor hai trang, pull tăng dần, inactive và household isolation); Auth HTTP fixture PASS 14/14 (login/challenge, refresh, logout), Invoice Worker CLI khởi động PASS (queue EMPTY ở lượt này). PostgreSQL test đã dừng. Không ghi database Dev, không gọi provider thật.
- Scanner hiện hành chạy tại root: cảnh báo trên file Firebase local đã sửa ngoài phạm vi, không in giá trị hoặc sửa file đó. Worktree sạch ở baseline scan PASS 923 file/0 cảnh báo. Không thay scanner/allowlist.
- Flutter analyze theo cờ CI: PASS, 0 lỗi (171 mục không fatal với SDK local). Flutter non-golden: PASS 1010, SKIP 1; gồm session restore/refresh, household/profile, DTO Product, hai test mới Catalog pagination/incremental/isolation và SQLite v3→v5 giữ lại invoice/đơn chờ. Git diff --check PASS. Backend fixtures: registration HTTP 13/13, session concurrency 5/5, logout concurrency 8/8.
- 6A.2: phối hợp thay đổi product repository/form từ PR #103; nối POST Product bằng stable UUID v7 và Idempotency-Key, PUT bằng version và đối chiếu 409, sau đó nối Stock-in bằng reference_id ổn định và đọc lại stock. Chưa thay Sales write, không merge/stage/commit/push ở 6A.1.

## Checkpoint 6A.2 — Flutter Product write và Stock-in sandbox

- Giữ baseline `a7b0e169` và toàn bộ 6A.1. Đối chiếu ProductController, ProductDTO, InventoryController, OpenAPI và contract 5I.D. PR #103 (`e0e2491`) overlap ProductFormPage và lớp lưu form/local catalog; chỉ bổ sung wiring sandbox vào màn hình, giữ nguyên ProductRepository, DayStockStore, Auth, DB schema và UI mặc định. Không merge PR.
- Mặc định tắt. Chế độ thử cần `ENABLE_BACKEND_CATALOG_READ=true`, `ENABLE_BACKEND_CATALOG_WRITE=true`, flavor dev, API HTTP loopback, fake Auth/Sync tắt và `PAUSE_OFFLINE_REPLAY=true`. Product create gửi UUID v7 từ form; journal ghi riêng ID, key và payload trước mạng theo backend/account/household. Reopen form đọc pending và retry nguyên bản, không tự upload dữ liệu local. Chỉ báo ACK sau server trả đúng ID.
- PUT gửi version đã đọc từ Catalog và đầy đủ dữ liệu (giữ SKU/ngành server với sản phẩm cũ). Khi 409 hoặc kết quả không rõ, không gửi lại PUT: bỏ version cũ, đọc lại và hiển thị state server trước lần chỉnh tiếp. Hủy kinh doanh dùng `is_active=false`; không xóa sản phẩm hay lịch sử. Create dùng ngành onboarding đã xác nhận và được Catalog hỗ trợ; không tự ép mã ngành ngoài phạm vi.
- Stock sandbox dùng POST stock-in với `reference_id` và quantity đã ghi journal; số nhập là **phần tăng thêm**, không dùng số dư đầu ngày local. Sau ACK đọc GET stock, chỉ khi GET thành công mới kết thúc pending. Duplicate không cộng lại local, số dư server là chính thức. Tồn chưa theo dõi và 0 hiển thị khác nhau. Nếu nhiều khoản, khoản thành công xóa ô nhập; khoản còn pending giữ tham chiếu. Không tự gửi lại sau restart/đổi session.
- Flutter Dio → PostgreSQL 16.15 loopback PASS: mô phỏng mất ACK sau create/stock-in thật, đóng và mở lại SQLite fixture; retry giữ cùng identity. SQL xác nhận 1 Product đúng UUID v7, 3 revisions (create/update/inactive), balance **100** và 1 STOCK_IN. GET theo scope, 409 stale version, OWNER/ADMIN/ACCOUNTANT và cross-household đạt; Auth HTTP fixture 14/14, không SMS. Đây là restart lớp SQLite trong test, không chạy APK/thiết bị thật. PostgreSQL đã dừng.
- File mới: journal/service sandbox, provider, adapter ProductFormStore, test durable retry + HTTP opt-in; wiring trong ProductFormPage và MorningStockScreen. Không đổi Backend, không gọi /sync/changes, không đặt dữ liệu mới lên Dev/Firebase. Sales write vẫn tắt; 6A.3 cần map ID remote vào queue Sales legacy, giữ local_seq/operation ID và xử lý trạng thái từng đơn, không dùng tồn đầu ngày làm authoritative stock.
- Regression: Flutter analyze PASS theo cờ CI, không có error (177 mục không fatal); Flutter non-golden **1011 PASS, 1 SKIP** gồm hai ca Catalog/SQLite v3→v5 của 6A.1 và unit durable pending mới. Lượt opt-in Dio/PostgreSQL **2/2** gồm unit và E2E. Git diff --check PASS.
- Secret scanner: root **1 cảnh báo có sẵn** ở `mobile/lib/firebase_options.dart:56`; chỉ kiểm tra thống kê diff, không in credential. Snapshot tracked sạch gồm wiring mới **923 file, 0 cảnh báo**, và cùng quy tắc trên 6 file Mobile mới chưa track **0 cảnh báo**. File Firebase local và scanner/allowlist không thay đổi; không stage, commit, push hay merge. Dừng tại 6A.2.

## Checkpoint 6A.3 — Flutter Sales Sync legacy sandbox

- Baseline Backend `a7b0e169`; giữ 6A.1/6A.2. Audit SyncSales DTO/controller, contract 5I.D, SaveOrder/CartLine, order/queue SQLite, worker và lifecycle. Không sửa Backend, migration, Firebase local hay merge PR.
- Opt-in `ENABLE_BACKEND_SALES_SYNC=true`, cần Catalog read/write sandbox, flavor dev, HTTP loopback, fake Auth/Sync tắt và `PAUSE_OFFLINE_REPLAY=true`. Flag pause vẫn chặn worker cũ; lifecycle sandbox chỉ chạy Sales worker theo scope, không chạy bank matching hoặc worker legacy/fake.
- SaveOrder ghi order, items, outbox và cấp `local_seq` theo device ổn định trong cùng transaction SQLite. Payload `/sync/sales` giữ `device_id`, `client_op_id`, `local_seq`, thời điểm tạo, SKU ID server, qty, giá, giảm giá và Payment. Không đọc lại Cart để dựng payload khi retry. Scope marker chỉ ở local, không gửi backend. Outbox lịch sử/fake-ack không được ghi đè hoặc tự requeue. History, detail và queue sandbox đọc riêng scope; SQLite schema v5 giữ nguyên.
- Chỉ lưu đơn sandbox cho sản phẩm đã có trong cache Catalog đã xác nhận thuộc household. Nếu Stock-in hoặc Product create còn chờ ACK, worker chưa POST Sales; sau xác nhận stock-in, phát lại trigger. Flutter không chuyển tồn đầu ngày local thành tồn server và không ghi trừ tồn lần hai. Sau ACK Sales đọc GET stock; thất bại refresh không làm mất ACK.
- Hỗ trợ CASH và QR_TRANSFER theo UI hiện có; kiểm tra tổng bằng số nguyên (BigInt kiểm tra biên). QR chỉ là khai báo, không xác minh tiền về. CARD/mixed chưa có UI, không thêm ở checkpoint này.
- Outbox `pending → sending → done` chỉ khi result đúng `client_op_id` xác nhận có `sale_id`; SQLite lưu receipt và server ID. Duplicate dùng cùng ID. `PENDING_REVIEW` giữ review ID + reason và chưa ghi doanh thu; `REJECTED` giữ mã lỗi; cả hai dừng retry tự động và không xóa đơn. Timeout/mất mạng/malformed response giữ retry với backoff. Worker F11 gửi một đơn trong mỗi batch, parser đối chiếu kết quả theo identity, không coi HTTP 200 là ACK mọi đơn.
- Dio/PostgreSQL loopback PASS: tạo cơm 45.000, nhập 100, bán 3 CASH 135.000; mô phỏng mất ACK sau commit, đóng/mở lại SQLite, retry (có cả concurrent replay). SQL xác nhận đúng một Sale, một Payment, một SALE_OUT, một Invoice Outbox, tồn 97, Ledger/Reports 135.000. HTTP batch trộn accepted duplicate, sai tổng, khác ngày review và không đủ tồn; inactive và cách ly household qua API cũng đạt. Không chạy Invoice provider; PostgreSQL test cô lập đã dừng.
- Chưa nối Invoice by-sale/Reports refresh ở giao diện, chưa nối FR-08 Flutter với server sale ID. Bước tiếp theo dùng receipt `sale_id` đã lưu để nối Invoice; invalidate/refresh Home/Reports sau ACK theo ngày kế toán, bỏ qua add doanh thu trùng khi duplicate. Không mở v2 hoặc Refund production.
- Regression: Flutter analyze PASS theo cờ CI (0 error, 190 mục không fatal); non-golden **1013 PASS / 1 SKIP**, gồm SyncCoordinator/outbox và SQLite migration v3→v5 của 6A.1. Lượt Dio sandbox **3/3**, kiểm tra mixed result mapping và queue isolation. `git diff --check` PASS. Backend full suite không chạy lại do không đổi code; CI baseline trước đó đã PASS.
- Scanner CI root vẫn có một cảnh báo sẵn có tại `mobile/lib/firebase_options.dart:56`; snapshot tracked sạch chứa wiring 6A.3 **923 file/0 cảnh báo**, kiểm tra cùng rule trên 10 file Mobile mới chưa track **0 cảnh báo**. Không sửa scanner/allowlist và không in credential. PostgreSQL test đã dừng. Không stage, commit, push, merge hay thay đổi Dev DB/Firebase. Dừng tại 6A.3.

## Checkpoint 6A.4 — Invoice, Home và Reports sandbox

- Giữ baseline Backend `a7b0e169` và 6A.1–6A.3. Flutter lấy `sale_id` từ receipt SQLite bằng local order ID và scope hiện tại; chỉ gọi GET `/invoices/by-sale/{sale_id}` cho đơn đã có ACK trong luồng sandbox. Bind request theo login; không dùng ID local làm ID server.
- Chi tiết đơn đọc trạng thái Invoice, poll backoff khi PENDING/PROCESSING/RETRY khi màn hình còn mở, dừng ở trạng thái cuối; lỗi đọc cho phép thử lại. Chỉ hiển thị số và tổng khi response khớp sale/invoice ID và xác nhận ISSUED + MOCK-DEMO/SANDBOX. Khi ISSUED, làm mới danh sách Invoice; danh sách phân biệt code MOCK-DEMO, giữ thao tác refresh hiện hữu. Không suy ra hóa đơn từ Sales SYNCED hoặc tạo hóa đơn local.
- Callback sau ACK hợp lệ invalidate Daily Profit/Top Products/Ledger Page và Invoice list. Home/Reports đọc số liệu Backend thay vì cộng từ queue; duplicate có thể đọc lại nhưng không tăng số liệu. Mặc định ngày báo cáo của fixture sandbox theo Asia/Ho_Chi_Minh.
- PostgreSQL 16.15 loopback + Flutter Dio, fixture auth không SMS: tạo sản phẩm 45.000, nhập 100, bán 3 CASH; mất ACK → reopen SQLite → retry/concurrent retry. Sau khi Flutter quan sát PENDING, chạy Invoice Worker CLI one-shot bằng provider mock trong process riêng. Flutter đọc ISSUED qua by-sale, cùng invoice ID trong danh sách và Daily Profit 135.000 VND. SQL sau phát hành xác nhận 1 Sale, 1 Payment, 1 SALE_OUT, 1 Invoice Outbox, 1 Invoice MOCK-DEMO, tồn 97, Ledger 135.000. E2E 4/4; không chạy APK trên điện thoại. PostgreSQL cô lập đã dừng.
- Không sửa Backend/migration/Firebase, không phát hành hóa đơn thật, không bật v2 hoặc production refund, không stage/commit/push/merge.
- Final regression: Flutter analyze PASS theo cờ CI (0 lỗi; 193 mục không fatal), non-golden **1014 PASS / 1 SKIP**, Dio/PostgreSQL **4/4**, `git diff --check` PASS. Home/Reports sandbox dùng Backend chạy `REPORTS_MODE=DEMO`. Hash ba file Firebase local khớp 5I.C; không xóa dữ liệu. Dừng tại 6A.4.

## Checkpoint 6A.5.5 — Android Offline Sales E2E (PASS, 28/12/2026)

- Worktree tích hợp cố định: `D:/HKDN/taxbook-final`, detached HEAD `6ddd66a` cùng các bản sửa chưa commit. Android debug APK build bằng JDK 21, Gradle heap 1536 MB, một worker; cập nhật bằng `adb install -r` với application ID và chứng chỉ ký không đổi. Fake Auth/Sync tắt.
- Vincent Store đăng nhập online, sau đó emulator không truy cập được Backend. Bán offline 2 × Mat hang 6A53 × 25.000 VND, CASH. Đơn `A1-261228-0001` hiện **Chờ gửi**; SQLite outbox `pending`, mã thao tác `01a2bc29-efbd-784b-9bc8-2ce41a2203d3`. Force-stop/reopen vẫn offline, mở khóa PIN cục bộ thành công; cùng đơn và mã thao tác còn nguyên.
- Khi kết nối lại, UI hiện **Đã đồng bộ**, SQLite outbox `done`, receipt `SYNCED` và server sale ID `30768c29-cf65-4136-b9f4-2a2be8a778eb`. PostgreSQL xác nhận hai đơn `INVOICED` (`A1-261227-0001`, `A1-261228-0001`) và hai hóa đơn `MOCK-DEMO` đã phát hành.
- Sổ doanh thu: 27/12 **75.000 VND**, 28/12 **50.000 VND**, tháng 12 **125.000 VND**; tồn Mat hang 6A53 **97 → 95**. Retry đúng payload SQLite qua Sales Posting trong transaction chỉ đọc trả `duplicate=true` và cùng sale ID; số Sales, Payment, Invoice, Invoice Outbox, Ledger và SALE_OUT không đổi. Riêng đơn mới có 1 Payment, 1 Invoice, 1 Invoice Outbox, 2 bút toán và 1 SALE_OUT.
- **77 regression trọng điểm PASS** (PIN/router, refresh, Catalog và SQLite outbox). Đã nghiệm thu sandbox Android, không suy ra nghiệm thu production. Giữ nguyên cả hai đơn và toàn bộ dữ liệu Vincent Store; không reset, xóa dữ liệu, tạo database, stage, commit hoặc push.
- Bước kế tiếp theo [kế hoạch 6A](backend/docs/FLUTTER_SALES_INVOICE_HANDOFF.md#kế-hoạch-6a--tích-hợp-flutter-với-sandbox): xác nhận phạm vi nghiệm thu FR-08/Full Refund trong fixture đủ điều kiện. Roadmap hiện chưa gán tên riêng `6A.5.6`; chưa bắt đầu hoặc tác động vào hai đơn baseline.

## Checkpoint 6A.5.6D — FR-08 Cancel Android E2E (PASS, 29/12/2026)

- Người dùng xác nhận ba đơn thử nghiệm Vincent Store ngày 29/12 đều do mình tạo và hủy thủ công: `A1-261229-0001` (50.000 VND), `A1-261229-0002` (50.000 VND), `A1-261229-0003` (25.000 VND). Hai đơn gốc 27–28/12 vẫn `INVOICED` (75.000 và 50.000 VND), không bị hủy/hoàn tiền.
- Đối soát PostgreSQL `taxbook_sales_test` trong transaction chỉ đọc: cả ba sale `CANCELED`, mỗi sale có một Payment CASH gốc, một cancellation riêng, invoice job `SUPPRESSED` với `attempts=0` và không có lease; không có `sales_full_refunds` hoặc `sales_refund_payments` cho Vincent Store.
- Ledger ngày 29/12 có ba cặp doanh thu/CASH gốc (+50.000, +50.000, +25.000 VND) và ba cặp reversal tương ứng (-50.000, -50.000, -25.000 VND): tổng REVENUE = 0, CASH = 0. Stock `Mat hang 6A53` về 95 sau SALE_OUT/SALE_RETURN theo từng đơn. Thay đổi 94 → 95 là SALE_RETURN +1 của đơn thứ ba, không phải ghi trùng.
- Kết luận FR-08 Cancel E2E sandbox: **PASS**. Chưa suy ra hỗ trợ hủy hóa đơn đã phát hành hoặc production. Full Refund chưa nghiệm thu tại thời điểm chốt 6A.5.6D; xem kết quả 6A.5.6E bên dưới.

## Checkpoint 6A.5.6E — Full Refund sandbox (PASS, 29/12/2026)

- API-only chạy từ launcher trên PostgreSQL loopback `127.0.0.1:55434/taxbook_sales_test`, `SALES_REFUND_SANDBOX=true`, Firebase Dev `taxbook-pos-dev`. OWNER đăng nhập hợp lệ qua Backend PIN challenge và Firebase Phone OTP trên trang local tạm thời; không lấy token từ app/VM debugger, không giả lập Auth, không lưu PIN/OTP/token vào repository hoặc log. API `/households/me` xác nhận Vincent Store, household `a3900318-b3c3-4ebe-b7d2-dfbddf48eda0`.
- Trước fixture: 5 sale hiện có (2 `INVOICED`, 3 `CANCELED`), doanh thu gốc 125.000 VND, 2 invoice `ISSUED`, 3 job `SUPPRESSED`, tồn `Mat hang 6A53` = 95. Không có job `PENDING`/`PROCESSING` của household khác; Invoice Worker dừng trong API-only.
- Qua Product API tạo SKU `QA-FULL-REFUND` (`75fb0e68-d9e3-471f-bd65-b1aceb46ce52`, 25.000 VND), Stock-in API +10. Lần Sales Sync đầu dùng `product_version` với posting v1 bị `REJECTED` ở validation, không tạo sale hoặc trừ tồn; gửi lại đúng contract v1 tạo sale `624e0f18-3f85-4ddd-88b9-f1504edecab4`, 3 × 25.000 VND CASH, `SYNCED`, 1 Payment 75.000, 2 ledger entry 29/12, `SALE_OUT -3`, tồn 7, invoice job `PENDING` attempts=0, lease rỗng.
- OWNER gọi `POST /sales/{sale_id}/refunds` với UUID `Idempotency-Key`, toàn bộ 75.000 VND, `returned_items=[{line_no:1,qty:1}]`. Refund `2b4935f5-5833-407c-9eed-2b2bb8b7e22f` tạo thành công: sale `REFUNDED`; 1 refund, 1 refund payment CASH 75.000, 1 `ledger_sale_refund`, bút toán CASH -75.000 và REVENUE -75.000 ngày 29/12, `SALE_RETURN +1`, tồn 8. Invoice job `SUPPRESSED`, attempts=0, lease rỗng; không payout thật (mock xác nhận sandbox).
- Retry cùng key và payload trả HTTP 201 cùng `refund_id`. Sau retry vẫn chỉ 1 Refund, 1 Refund Payment, 2 bút toán đảo, 1 `SALE_RETURN`, tồn 8. Năm sale cũ vẫn 2 `INVOICED`, 3 `CANCELED`, doanh thu gốc 125.000 VND và tồn SKU cũ 95.
- Khôi phục launcher `-BackendOnly`: API HTTP 200 và Invoice Worker chạy. Sau worker, invoice job mới vẫn `SUPPRESSED` attempts=0; toàn DB 2 `ISSUED`, 4 `SUPPRESSED`, không phát hành thêm. Backend regression Sales/Sync unit 15/15 PASS (3 suite). Integration PostgreSQL tự động không chạy trên database hiện tại vì không có fixture cách ly; E2E live sandbox và đối soát read-only ở trên PASS. Không commit/push/merge.

## PostgreSQL integration regression — bàn giao 6A.5.6D/E (PASS, 29/12/2026)

- Source `7aff4c3172ac7f837094ea2dc06185e11110f303`. Chỉ dùng container `taxbook-sales-integration`, volume riêng và cổng `127.0.0.1:55432`; không trỏ test tới `55434` của Vincent Store. Public schema test ban đầu trống; áp dụng **27/27** SQL theo thứ tự manifest CI của source, gồm migration 026. Không có `backend/.env`; DSN test đặt tường minh trong tiến trình chạy test, không in credentials.
- Sales/Invoice/Catalog/Auth/Sync Jest **431/431 PASS**, 45 suite; Reports **7/7 PASS**, gồm ba ca PostgreSQL trước đây SKIP; hai ca Ledger/Tax PostgreSQL trước đây SKIP **2/2 PASS**; migration rehearsal **3/3 PASS**. Tổng các nhóm **443/443 PASS, 0 FAIL, 0 SKIP**. Hai ca Ledger/Tax cần public schema trống nên dùng thêm database `taxbook_ledger_test_7aff4c3` trong chính container test, không phải container Vincent.
- Sau test, truy vấn read-only Vincent Store vẫn có 2 `INVOICED`, 3 `CANCELED`, 1 `REFUNDED`; doanh thu tháng 12 **125.000 VND**, tồn `Mat hang 6A53` **95**, invoice job 2 `ISSUED` và 4 `SUPPRESSED`. Database test không có household tên Vincent Store.
- Volume test tăng khoảng **47,83 → 77,81 MB**; container sử dụng khoảng **44 MiB RAM** lúc đo. Đã dừng graceful riêng container test; volume test và Vincent được giữ nguyên. Không sửa source nghiệp vụ, không tạo đơn Vincent Store, không merge PR #92/#103.
