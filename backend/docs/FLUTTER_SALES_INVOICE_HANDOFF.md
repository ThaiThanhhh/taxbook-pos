# 5I.D — Bàn giao Backend Sales & Invoice sandbox cho Flutter

Baseline: `a7b0e169fb6aa70b32c0de4e26d788a5e9b6d102`. [GitHub Actions](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51896342726) đã hoàn tất thành công. [OpenAPI](../../api/openapi.yaml) là schema tham chiếu; bảng dưới phân biệt route đã triển khai và điểm chưa nối. Không dùng tài liệu này để bật production.

## Contract API

Các path dưới có tiền tố `/api/v1`. Gửi Bearer access token; backend lấy household từ JWT, không lấy từ payload. Dùng số nguyên VND an toàn và timestamp ISO 8601 có múi giờ.

| Nghiệp vụ | Endpoint | Request, response và retry |
| --- | --- | --- |
| Auth và session | POST `/auth/register/start`, `/auth/register`, `/auth/login`, `/auth/otp/verify`, `/auth/refresh`, `/auth/logout` | Login phone/PIN trả challenge, không phải phiên đã xác thực. OTP/register hoàn tất theo schema Auth trong OpenAPI. Refresh dùng refresh token, cập nhật token mới đồng bộ; không phát nhiều refresh đồng thời hoặc hồi sinh phiên đã logout. |
| Onboarding | GET `/households/me`; PUT `/households/me/onboarding` | PUT gửi `shop_name, sector_code`, tùy chọn `address, business_phone`; trả household profile. OWNER hoàn tất một lần; retry hợp lệ đọc lại profile, không phải API sửa profile. Chỉ chọn ngành mà DTO cho phép. |
| Catalog | GET `/products?limit=&cursor=&updated_since=`, GET `/products/by-barcode/{code}`; POST `/products`; PUT `/products/{product_id}` | Đồng bộ theo cursor và mốc cập nhật; lưu cả trạng thái inactive. Create gửi stable UUID v7 theo client contract, cùng `Idempotency-Key` và payload khi retry. Update gửi version hiện hành, xử lý 409 bằng đọc lại và đối chiếu, không tự ghi đè. Không dựa vào GET chi tiết theo ID hoặc DELETE để đồng bộ ở baseline này. |
| Inventory | GET `/products/{id}/stock`; POST `/products/{id}/stock-in` | GET trả `product_id, tracked, quantity`; chưa theo dõi là `false/null`, khác hết hàng `true/0`. POST gửi `quantity, reference_id`, trả 201 và movement; retry cùng số lượng trả duplicate, khác số lượng trả 409. Đọc GET sau mutation để biết tồn mới; `balance_after` của replay là số dư lịch sử. |
| Sales + Payment | POST `/sync/sales`; GET `/sales/{sale_id}` | Batch `device_id, sales[]`; mỗi đơn có `client_op_id, local_seq, client_created_at, items[], payments[]`, giảm giá tùy chọn. Giữ nguyên identity/payload khi replay. Tổng CASH/QR_TRANSFER/CARD phải khớp chính xác tổng đơn; `SYNCED` không phải xác nhận tiền từ ngân hàng. Batch 200 trả `results[]` theo từng operation và `server_time`; đọc chi tiết bằng ID server. |
| Ledger / Reports | GET `/ledger`; GET `/reports/daily-profit?date=`, `/reports/cashflow?from=&to=`, `/reports/top-products?from=&to=&limit=` | Dữ liệu đã ghi server; Daily Profit trả doanh thu/chi phí/lợi nhuận, Cashflow trả thu/chi theo ngày, Top Products trả danh sách. Dùng ngày kế toán của hộ, không tự tính lại sổ từ đơn local hoặc tổng dòng thu gộp trừ thiếu reversal. |
| Invoice | GET `/invoices`, `/invoices/{invoice_id}`, `/invoices/by-sale/{sale_id}`; POST `/invoices/{invoice_id}/retry` | Danh sách đã lưu dùng `items/next_cursor` hoặc `page/per_page` → `data/meta` cho Mobile cũ. By-sale trả `issuance_status, invoice_id, attempts, next_retry_at, invoice`; invoice nullable cho đến khi lưu. Retry trả 202 và chỉ đẩy sớm một lần cho lỗi đã xác minh chưa phát hành, không reset attempt. Giữ khóa nếu gửi header; không retry trạng thái không rõ kết quả. |
| FR-08 | POST `/sales/{sale_id}/cancel` | UUID `Idempotency-Key` và `{reason}`; 200 trả đơn `CANCELED`. Chỉ hủy toàn phần đơn đủ điều kiện, đảo đúng ngày/nhóm tiền gốc, trả lượng đã trừ kho. Retry cùng khóa/lý do; kỳ khóa, đã refund hoặc invoice đã claim/gửi → 409. Không được diễn giải là payout thật hoặc hủy hóa đơn đã phát hành. |
| Full Refund sandbox | POST/GET `/sales/{sale_id}/refunds`; GET `/sales/{sale_id}/refunds/{refund_id}` | POST OWNER/ADMIN, UUID `Idempotency-Key`, `{amount_vnd,reason,returned_items?:[{line_no,qty}]}`; 201 trả `refund_id`, ngày, trạng thái, allocation và evidence SANDBOX. ACCOUNTANT chỉ đọc. Backend tính/đối chiếu số dư và payout gốc, không chấp nhận xác nhận từ client; bỏ hàng trả thì không hoàn kho. Cùng khóa/nội dung trả bản ghi cũ; khác payload xung đột. |

### Lỗi và offline

- Đọc `error.code/message/details/trace_id` từ ErrorEnvelope, không phân nhánh theo text. `401 UNAUTHENTICATED` khôi phục phiên một lần; `403 FORBIDDEN` là quyền; `404 NOT_FOUND` không phân biệt thiếu dữ liệu và khác household; `422 VALIDATION_FAILED` sửa dữ liệu; `409 CONFLICT` đối chiếu version, stock, key hoặc trạng thái. Xử lý `PERIOD_LOCKED` và `REFUND_PAYOUT_UNCONFIRMED` nếu trả code cụ thể. `503 PROVIDER_UNAVAILABLE` không phải xác nhận thành công.
- Với Sales kiểm tra **từng result** ngay cả khi HTTP 200; `REJECTED` có lỗi riêng, `PENDING_REVIEW` giữ `review_id/reason` và không đánh dấu đã bán. Lý do gồm `CROSS_DAY`, `FUTURE_TIME`, `INVALID_TIME`, `CLOSED_PERIOD`, `SECTOR_POSTING_UNSUPPORTED` và `SECTOR_SNAPSHOT_UNVERIFIED`. Không đổi ngày hoặc mã ngành để ép replay.
- Queue tự tách theo household và lưu stable device ID, UUID operation, local sequence, giá, số lượng, giảm giá và Payment nguyên bản. V2 còn cần `product_version` trên từng dòng; không thay revision cũ bằng version Catalog mới. Giữ local/server sale-ID mapping qua restart và refresh token; gửi lại chỉ khi lỗi vận chuyển/chưa rõ ack, dùng cùng identity. Phân biệt `SYNCED`, `INVOICED`, `CANCELED`, `REFUNDED` với trạng thái local.
- `GET /sync/changes` được mô tả trong OpenAPI nhưng không có controller tương ứng ở baseline này. 6A dùng `GET /products?updated_since=` với cursor cho Catalog; không giả định có generic pull, endpoint duyệt review hoặc hàng đợi offline cho hủy/refund.

## Runtime và quy tắc refresh

- Backend local: build và chạy `npm run start:prod` trong thư mục backend với `DATABASE_URL` trỏ PostgreSQL cô lập loopback `taxbook_sales_test`, `JWT_SECRET` ít nhất 32 ký tự, issuer/audience đồng bộ với Auth và `HOST/PORT` phù hợp môi trường. Dùng biến môi trường sandbox rõ ràng, không tái sử dụng cấu hình Dev/Firebase. Reports cần `REPORTS_MODE=DEMO` và NODE_ENV khác `production` dù tên npm script là start:prod.
- Invoice chạy ở tiến trình CLI riêng: sau build, dùng cùng DSN sandbox và `INVOICE_MOCK_MODE=SUCCESS`, chạy `npm run invoice:worker` (watch). One-shot: `node dist/modules/invoice/invoice-worker.cli.js` với env sandbox. API không tự khởi động worker. `MOCK-DEMO/SANDBOX` không phải hóa đơn điện tử thật.
- Giữ `SALES_POSTING_V2` tắt trong tích hợp 6A mặc định; chỉ opt-in test cô lập (`NODE_ENV=test`). Full Refund mặc định đóng; smoke sandbox cần `SALES_REFUND_SANDBOX=true` và `SALES_REFUND_MOCK_PAYOUT=CONFIRMED`. Hai flag không thay thế xác nhận payout thật.
- Sau onboarding đọc lại household và đổi cache scope; sau stock-in invalidate tồn của product. Sau Sales commit, FR-08 hoặc Refund thành công, refresh chi tiết đơn, tồn liên quan, Home và các Reports theo ngày/khoảng bị tác động. Không cộng lại doanh thu khi nhận `duplicate=true`; dùng kết quả server để đối chiếu. Pending review chỉ cập nhật trạng thái queue.
- Khi mở chi tiết đơn hoặc quay lại foreground, đọc Invoice by-sale; có thể poll có backoff khi PENDING/PROCESSING/RETRY trong màn hình đang mở. Dừng poll khi ISSUED/FAILED/SUPPRESSED/RECONCILIATION_REQUIRED; refresh danh sách và chi tiết Invoice khi ISSUED. Không tạo invoice giả hoặc suy ra `ISSUED` từ `SYNCED`.

## Phạm vi nghiệm thu và blocker production

Kết quả checkpoint 5I.C trên PostgreSQL cô lập: Jest **439/439**, Node **167/167**, Auth **11/11**, AI Gateway **4/4**; build, migration CI đến 024 và replay 024, scanner CI **923 file/0 cảnh báo**, OpenAPI và diff check đều đạt. Nghiệm thu dựa trên bằng chứng đã chạy, không phải test Flutter hay vận hành Dev: onboarding/household isolation; stable Product Revision và stock-in retry; đơn 135.000 VND tồn 100→97; Ledger/Payment/Reports; Invoice worker và khôi phục lease; FR-08 và trả kho 97→100; Full Refund sandbox và rollback; offline review/replay; Posting v2 đổi flag, layout cũ gộp và layout mới tách.

1. **Tax Snapshot đa ngành:** số tổng và freshness đạt; chưa có contract breakdown theo ngành.
2. **ADR-021:** không nới danh mục ngành hoặc áp dụng tham số thuế draft trước phê duyệt BA.
3. **Migration sandbox guard:** phải có lộ trình migration production được review; không bỏ guard để chạy chuỗi hiện tại trên Dev/production.
4. **Invoice Provider thật:** cần connector, xác nhận phát hành, idempotency và cơ chế tra cứu/đối soát timeout.
5. **Refund payout thật:** cần xác nhận payout từ nguồn tin cậy và quy trình quyết toán/reconciliation; Ledger âm không phải bằng chứng ngân hàng chi tiền.
6. **Điều chỉnh hóa đơn đã phát hành:** cần quy trình BA/provider cho điều chỉnh, thay thế hoặc hủy chứng từ; hiện từ chối thay vì giả lập.

## Kế hoạch 6A — tích hợp Flutter với sandbox

1. Đối chiếu route, model và ErrorEnvelope client; nối Auth/session/onboarding và xác minh đổi household không trộn cache.
2. Nối Catalog cursor/incremental, stable IDs, Stock-in và đọc lại tồn; chuẩn hóa queue Sales legacy và mapping ID.
3. Smoke trên sandbox riêng: tạo hàng 45.000 VND, nhập 100, bán 3, kiểm tra Payment 135.000 VND, tồn 97, replay sau mất mạng, Reports và worker phát hành Invoice sandbox.
4. Nối Invoice by-sale và refresh Home/Reports/Invoice; kiểm thử tách pending/review/reconciliation khỏi trạng thái thành công, chạy FR-08 và Full Refund chỉ trong fixture có đủ điều kiện.
5. Chạy Flutter analyze, focused/non-golden regression và SQLite v3→v5; báo lỗi theo phạm vi, không dùng dữ liệu Dev. Giữ Posting v2 tắt trừ test được opt-in riêng, không mở Refund production.

### Tiến độ 6A.5.5 — Android offline (PASS, 28/12/2026)

Đã nghiệm thu trên emulator với Auth thật và Sales Sync thật: đơn CASH 50.000 VND của Vincent Store được lưu SQLite khi offline, còn nguyên sau force-stop/reopen và mở khóa PIN offline, rồi đồng bộ và nhận hóa đơn sandbox sau khi có mạng. Đối soát: doanh thu 27/12 là 75.000 VND, 28/12 là 50.000 VND, tháng 12 là 125.000 VND, tồn 95, hai đơn `INVOICED` và hai hóa đơn `MOCK-DEMO`. Retry đúng payload trả `duplicate=true`, không ghi thêm hoặc trừ kho lần nữa. Xem [bằng chứng checkpoint](../../OVERNIGHT_REPORT.md#checkpoint-6a55--android-offline-sales-e2e-pass-28122026).

**Ghi chú tại thời điểm 6A.5.5:** Mục 4 nêu nghiệm thu FR-08 và Full Refund sandbox với fixture đủ điều kiện; lúc đó chưa gán mã `6A.5.6` cho hạng mục cụ thể và chưa tạo fixture hoàn tiền.

### Nghiệm thu 6A.5.6D/E — sandbox (PASS, 29/12/2026)

- **6A.5.6D FR-08:** ba đơn thử nghiệm mới do người dùng tạo đã hủy qua Android; PostgreSQL xác nhận `CANCELED`, đảo Ledger, hoàn kho và job hóa đơn `SUPPRESSED`. Hai đơn gốc ngày 27–28/12 không bị hủy/hoàn tiền.
- **6A.5.6E Full Refund API:** OWNER đăng nhập theo luồng Backend PIN challenge và Firebase Phone OTP; tạo SKU riêng qua Product/Stock-in API, bán 3 × 25.000 VND CASH rồi hoàn toàn bộ 75.000 VND, khai báo trả lại một sản phẩm. Đơn `REFUNDED`, tồn SKU thử nghiệm 10→7→8, Payment/Refund/Ledger và job `SUPPRESSED` đúng; retry cùng khóa không ghi trùng. Khôi phục Invoice Worker và xác nhận job không phát hành. Không có payout thật; chưa triển khai hoặc nghiệm thu Flutter Full Refund UI.
- Sau nghiệm thu: doanh thu ròng ngày 27/12 là 75.000 VND, 28/12 là 50.000 VND, 29/12 là 0 VND; tháng 12 là 125.000 VND, tồn sản phẩm gốc 95. Chi tiết định danh fixture và kết quả đối soát tại [báo cáo checkpoint](../../OVERNIGHT_REPORT.md#checkpoint-6a56e--full-refund-sandbox-pass-29122026).
- PostgreSQL integration đã chạy trên container test và volume riêng (`127.0.0.1:55432`): **443/443 PASS, 0 FAIL, 0 SKIP** qua Sales/Invoice/Catalog/Auth/Sync, Reports, hai ca Ledger/Tax PostgreSQL và migration rehearsal. Không dùng database Vincent Store; xem [bằng chứng và tài nguyên](../../OVERNIGHT_REPORT.md).
- Còn thiếu: xác nhận phạm vi/đầu mối phụ trách Flutter Full Refund UI trước khi triển khai; Invoice Provider và payout production cùng xử lý hóa đơn đã phát hành vẫn ngoài phạm vi sandbox.
