Invoice module — Quang Dũng; provider giả lập, hàng đợi và trạng thái hóa đơn.

## Runtime sandbox

HTTP NestJS đăng ký `InvoiceModule` để đọc hóa đơn/trạng thái và yêu cầu lên lịch lại; không tự gọi provider từ request HTTP. Chạy tiến trình worker riêng bằng `npm run invoice:worker` sau build nếu muốn xử lý hàng đợi tự động. CLI chỉ cho phép PostgreSQL local `taxbook_sales_test` và yêu cầu `INVOICE_MOCK_MODE=SUCCESS` cho chế độ watch. Không có connector nhà cung cấp thật.

- Sales đã ghi sổ, tổng dương → `PENDING`; tổng 0 không tạo job. Worker claim bằng `FOR UPDATE SKIP LOCKED`, lưu lease và fencing theo số lần thử → `PROCESSING`.
- Chỉ khi Mock trả kết quả hợp lệ mới ghi `invoices`, chuyển job sang `ISSUED` và sale sang `INVOICED` cùng một transaction. Không ghi lại Payment, Ledger hay Inventory. `issuance_mode=SANDBOX`, series `MOCK-DEMO`: không phải hóa đơn điện tử pháp lý; dữ liệu khác không được khẳng định là thật (`UNVERIFIED`).
- Xác nhận chưa phát hành và lỗi tạm thời → `RETRY` với backoff, giới hạn 5 lần claim khi lỗi tạm thời tiếp diễn. Lỗi vĩnh viễn → `FAILED`. Timeout hoặc phản hồi không xác định → `RECONCILIATION_REQUIRED`, không gửi lại tự động/thủ công. Lease hết hạn do worker chết hoặc DB lỗi sau kết quả thành công được khôi phục với cùng `invoice_id` của provider sandbox idempotent. Không được dùng cơ chế lease replay này cho provider thật nếu chưa có bảo đảm idempotency và tra cứu kết quả.
- FR-08 chỉ chặn job chưa từng claim → `SUPPRESSED`. Nếu worker đang chạy, kết quả chưa rõ hoặc hóa đơn đã phát hành thì từ chối hủy. Cần BA/provider thống nhất chứng từ điều chỉnh/thay thế, xác nhận trạng thái phát hành và xử lý callback/timeout trước khi hỗ trợ hóa đơn thật.

## API

- `GET /api/v1/invoices`: danh sách hóa đơn đã lưu, lọc status và phân trang `limit/cursor`; hỗ trợ shape `data/meta` cho Mobile hiện tại khi gửi `page/per_page`. Pending của hàng đợi xem theo sale, không tạo hóa đơn giả trong danh sách.
- `GET /api/v1/invoices/{invoice_id}`: hóa đơn và dòng bán đã lưu, không tự lấy tên hiện tại của Catalog làm tên lịch sử.
- `GET /api/v1/invoices/by-sale/{sale_id}`: `issuance_status`, attempts, retry time, invoice ID ổn định và `invoice` nullable. Đơn không yêu cầu phát hành trả `NOT_REQUESTED`; đơn không thuộc household trả 404.
- `POST /api/v1/invoices/{invoice_id}/retry`: chỉ đẩy sớm một lần retry đã được xác minh chưa phát hành. Trả 202 theo trạng thái Outbox, không reset attempts; cùng khóa không thay đổi lịch lần nữa. Client cũ không gửi header vẫn có khóa mặc định theo request invoice. Không mở lại FAILED, SUPPRESSED hoặc RECONCILIATION_REQUIRED.
