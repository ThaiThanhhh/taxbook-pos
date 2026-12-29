# backend/sales – bán hàng, đồng bộ, hóa đơn

**Chủ:** Quang Dũng

## Phạm vi
- Sản phẩm, đơn bán, thanh toán, tồn kho
- Nhận lô đơn từ thiết bị, chống tạo trùng bằng `client_op_id`, xử lý theo `(device_id, local_seq)`
- Phát hành hóa đơn qua mock nhà cung cấp, hàng đợi gửi lại

## API liên quan (xem `api/openapi.yaml`)
- `/products*`, `/sync/*`, `/sales/*`, `/invoices*`

## Hợp đồng Sales và Payment hiện hành

- Tạo và gửi lại đơn qua `POST /sync/sales`. Đọc chi tiết qua `GET /sales/{sale_id}`
  theo hộ trong phiên xác thực. Sales legacy dùng `client_op_id` cùng kiểm tra
  thiết bị và số thứ tự để trả lại đơn đã lưu.
- Backend tính tổng tiền nguyên VND từ số lượng, đơn giá và giảm giá. Tổng
  thanh toán phải bằng đúng tổng đơn. `SYNCED` xác nhận đã ghi đơn và các
  khoản thanh toán khai báo ở POS. Trạng thái này không xác nhận tiền đã đến
  qua ngân hàng. Ledger ghi Cash và Bank một lần cho mỗi đơn.
- Đơn cùng ngày ghi theo thời điểm batch đến server quy đổi sang múi giờ của
  hộ. `client_created_at` lưu riêng để tra cứu. Đơn khác ngày, thời gian
  không hợp lệ hoặc kỳ kế toán đã khóa chuyển sang hàng chờ đối soát.
- Sales, dòng hàng, Payment, Ledger, tồn kho và Invoice Outbox cùng commit
  hoặc rollback cho từng đơn. Outbox được tạo khi tổng đơn lớn hơn 0.

### FR-08: hủy toàn phần

`POST /api/v1/sales/{sale_id}/cancel` nhận `Idempotency-Key` UUID và
`{"reason":"..."}`, trả chi tiết Sales với trạng thái `CANCELED`.
Chỉ đơn `SYNCED` chưa hoàn tiền và chưa gửi phát hành hóa đơn được hủy.
Hủy bao hàm nhận lại toàn bộ hàng đã trừ kho; không hoàn kho cho dòng
không có `SALE_OUT`. Giữ nguyên đơn, payments và Ledger gốc. Ledger đảo
đúng ngày, ngành và sổ CASH/BANK gốc. Nếu kỳ gốc đã khóa, từ chối thay vì
chọn ngày khác. Retry cùng khóa và lý do xác minh đủ bút toán và movement
trước khi trả kết quả; đổi khóa/lý do không tạo sự kiện thứ hai.

Outbox chưa từng gửi chuyển thành `SUPPRESSED`; job đã claim hoặc hóa đơn
đã gửi/phát hành không được sửa bởi FR-08. Reversal là sự kiện kế toán,
không chạy payout ngân hàng và không xác nhận đã điều chỉnh/hủy hóa đơn.
Full Refund production vẫn chưa mở. Ledger port không thay thế xác nhận
payout hoặc quy trình điều chỉnh hóa đơn (xem
[Ledger refund contract](../../../docs/handoff/LEDGER_REFUND_CONTRACT.md)).

### Full Refund sandbox

Chỉ có trên PostgreSQL local `taxbook_sales_test`, khi
`SALES_REFUND_SANDBOX=true`. OWNER/ADMIN được tạo, ACCOUNTANT chỉ đọc.
`POST /sales/{sale_id}/refunds` yêu cầu UUID `Idempotency-Key`,
`amount_vnd`, `reason` và tùy chọn `returned_items: [{line_no, qty}]`.
GET cùng path liệt kê; GET thêm `/{refund_id}` đọc chi tiết.

Chỉ nhận số tiền bằng toàn bộ số đã thu của đơn `SYNCED`, không có khoản
refund ngoài luồng, và Outbox chưa từng claim. Hóa đơn đã phát hành hoặc
đã được gửi đi phải đối soát trước. Ngày ghi sổ sandbox là ngày chấp nhận
trên server theo múi giờ kế toán của hộ; không chuyển sang ngày khác nếu kỳ khóa.

`SALES_REFUND_MOCK_PAYOUT=CONFIRMED` cho phép xác nhận mô phỏng nội bộ, không
gọi ngân hàng hoặc payment provider. Thành công lưu Refund và payment
allocations, gọi Ledger, hoàn đúng dòng hàng thực trả đã trừ kho, chặn
Outbox và chuyển Sales `REFUNDED` trong một transaction. Không khai báo
hàng trả thì không hoàn kho. Retry cùng fingerprint trả bản ghi đã lưu.

### Posting v2 trong sandbox

`NODE_ENV=test` và `SALES_POSTING_V2=true` bật đường ghi v2 để kiểm thử với
`taxbook_sales_test`. Mặc định tắt. Chỉ ba ngành bán hàng đã có phạm vi
hỗ trợ được ghi. Các đơn đang chờ đối soát trước đó giữ nguyên payload và
fingerprint, không tự động được chấp nhận lại.

Backend xác minh revision theo hộ, lưu snapshot và chia giảm giá nguyên VND
trước khi gửi `sector_amounts` vào `Ledger.recordSale()`. Đơn tổng 0 vẫn có
bút toán doanh thu giá trị 0 để xác nhận posting, không tạo bút toán tiền hay
Invoice Outbox. Retry kiểm tra tập bút toán gốc trước khi trả cùng `sale_id`.

Ledger giữ doanh thu theo ngành. Tax Draft Snapshot hiện lưu tổng cộng và
chưa có hợp đồng lưu breakdown theo ngành. Giữ v2 tắt ngoài kiểm thử cho đến
khi chốt và nghiệm thu phần snapshot này.

## Việc làm ngay (tuần 1–2)
- [ ] Tuần 1: migration `product`, `sale`, `sale_item`, `payment`, `device`; API sản phẩm và tra mã vạch
- [ ] Tuần 1–2: `POST /sync/sales` + test trùng lặp
- [ ] Tuần 2: mock nhà cung cấp hóa đơn (cấu hình được trả 503), `invoice`, `invoice_outbox`

Chỉ chủ thư mục được sửa trực tiếp. Người khác cần thay đổi thì mở issue hoặc PR để chủ duyệt.
