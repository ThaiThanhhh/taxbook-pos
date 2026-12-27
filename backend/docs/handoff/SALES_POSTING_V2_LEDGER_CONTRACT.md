# Bàn giao Sales Posting v2 và Ledger

## Interface cho Sales

Adapter nhận `sectorAmounts` từ Sales rồi đổi tên trường. Nếu nội bộ Sales dùng `revenue_by_sector`, thực hiện mapping tại adapter thành `sector_amounts` trước khi gọi Ledger. [`SalesLedgerPort`](../../src/modules/ledger/sales-ledger.contract.ts) · [`SalesLedgerAdapter.recordAcceptedSale`](../../src/modules/sales/sales-ledger.adapter.ts)

```ts
interface SalePosting {
  sale_id: string;
  entry_date: string;
  amount_vnd: number;
  sector_code: string;
  sector_amounts?: { sector_code: string; amount_vnd: number }[];
  payments: { method: 'CASH' | 'QR_TRANSFER' | 'CARD'; amount_vnd: number }[];
}

recordSale(household: string, input: SalePosting, transaction?: SqlClient): Promise<{ duplicate: boolean }>;
reverseSale(household: string, saleId: string, reason: string, transaction?: SqlClient): Promise<{ duplicate: boolean }>;
```

`household` lấy từ Sales ownership đã xác thực. `sale_id` là ID đã lưu của Sales. `entry_date` là ngày kế toán gốc `YYYY-MM-DD`. Mỗi ngành xuất hiện tối đa một lần và tổng số VND nguyên an toàn phải bằng `amount_vnd` sau giảm giá. Sales gửi ngành và số tiền từ snapshot của giao dịch. Ledger kiểm tổng và dùng nguyên allocation Sales đã chấp nhận. `sector_code` là mã dự phòng tương thích với hợp đồng cũ. Ví dụ đơn 75.000 ₫ giảm 1 ₫:

```json
{
  "sale_id": "sale-example-1",
  "entry_date": "2026-12-20",
  "amount_vnd": 74999,
  "sector_code": "GOODS_DISTRIBUTION",
  "sector_amounts": [
    { "sector_code": "GOODS_DISTRIBUTION", "amount_vnd": 45000 },
    { "sector_code": "SERVICE", "amount_vnd": 29999 }
  ],
  "payments": [
    { "method": "CASH", "amount_vnd": 25000 },
    { "method": "QR_TRANSFER", "amount_vnd": 25000 },
    { "method": "CARD", "amount_vnd": 24999 }
  ]
}
```

Ledger ghi hai dòng doanh thu, một `CASH` và hai `BANK`. Posting có `sector_amounts` giữ từng khoản thanh toán dương. Khoản đầu của mỗi sổ giữ `SALE_PAYMENT`, khoản tiếp theo dùng `SALE_PAYMENT:2`, `SALE_PAYMENT:3`, … cùng `ref_id=sale_id`. Posting legacy vẫn gộp theo sổ. Thay đổi dùng unique key hiện hành và đọc được các bút toán cũ.

## Transaction, retry và hủy

- Sales mở transaction và truyền chính `SqlClient` đó khi lưu Sales, Ledger, inventory và outbox. Caller phải truyền tiếp lỗi để rollback. Ledger chỉ mở transaction riêng khi không nhận client.
- Ledger khóa theo hộ trước khi tra identity `(household, sale_id)`, kiểm cả `SALE` và `SALE_SECTOR:*`. Cùng projection và cùng thứ tự các mảng trả `duplicate: true`. Cùng ID với projection khác trả `409`. Nếu đổi chế độ sau khi Sales đã lưu đơn, trả kết quả Sales đã lưu và không chiếu lại đơn theo chế độ mới.
- Fingerprint Ledger kiểm projection kế toán. Fingerprint request Sales phải được lưu/kiểm ở Sales trước khi dựng lại projection, kể cả retry sau mất kết nối. Giữ thứ tự `sector_amounts` và `payments` ổn định khi gọi lại Ledger.
- Hủy gọi `reverseSale` với cùng transaction Sales. Ledger đọc các dòng gốc, giữ ngày, ngành và sổ, thêm bút toán âm tham chiếu ID từng dòng gốc. Retry hủy không thêm dòng. Kỳ đã chốt trả `PERIOD_LOCKED`. Sales cần cập nhật trạng thái hủy trong transaction để Top Products loại đơn đã hủy.
- API partial refund không nằm trong lần bàn giao này. Các bút toán sandbox cũ vẫn được tính khi Ledger đảo số dư.

## Tích hợp PR #58 và điều kiện bật

Backend Sales, Catalog và Invoice của Dũng được ghép từ [PR #58 tại a7b0e16](https://github.com/ThaiThanhhh/taxbook-pos/commit/a7b0e169fb6aa70b32c0de4e26d788a5e9b6d102). Bản ghép giữ Mobile của PR #92. Migration 023 tạo storage Full Refund và migration 024 đánh dấu layout thanh toán v2. Migration 025 mở rộng các ràng buộc Catalog, Product Revision và snapshot dòng bán cho sáu ngành BA, gồm OTHER. Các migration Sales mới vẫn dùng database sandbox riêng.

Sau migration 025, áp dụng `026_sales_accounting_six_sectors.sql` trên `taxbook_sales_test` trước khi dùng Backend mới. Migration mở rộng `sales_accounting_config` lên sáu mã ngành và bổ sung các hộ đã hoàn tất onboarding còn thiếu cấu hình. Bản ghi tồn tại giữ nguyên mã ngành, múi giờ và ngày cấu hình. Hộ mới ghi cấu hình trong cùng transaction với onboarding và dùng `Asia/Ho_Chi_Minh` theo mặc định.

Khi ngừng kinh doanh, dùng `PUT /api/v1/products/{product_id}` với dữ liệu sản phẩm hiện tại, `version` hiện hành và `is_active: false`. Pull Sync trả phiên bản mới đã vô hiệu hóa. Snapshot mã ngành của đơn cũ, Product Revision trước đó và tham chiếu hóa đơn được giữ. API Catalog không có route DELETE và trigger của migration 018 chặn xóa cứng sản phẩm có lịch sử bán.

- Sales v2 chỉ chạy với `NODE_ENV=test`, `SALES_POSTING_V2=true` và cấu hình Sales sandbox. Payload gửi `posting_version: 2` cùng `product_version` trên từng dòng. Sales lưu fingerprint và snapshot trước khi ghi Ledger qua adapter.
- Full Refund dùng API do Sales sở hữu. Thử trên `taxbook_sales_test` với `SALES_REFUND_SANDBOX=true` và `SALES_REFUND_MOCK_PAYOUT=CONFIRMED`. Xác nhận payout là fixture, không chuyển tiền thật.
- Sales gọi `refundSale(household, posting: SaleRefundPosting, transaction?: SqlClient): Promise<{ duplicate: boolean }>` bằng ID refund ổn định, tổng tiền hoàn, từng ngành và từng phương thức gốc. Ledger giữ bút toán âm theo ngành và gộp payout vào sổ CASH/BANK. Sales lưu breakdown từng phương thức, cập nhật trạng thái và tồn kho trong cùng transaction.
- Full Refund loại đơn khỏi Top Products. Daily Profit và Cashflow phản ánh bút toán âm vào ngày hoàn. Tax Snapshot đọc Ledger và phát hiện revision thay đổi. Không cấp approval thuế hoặc mở API partial refund.
- Ledger offline giữ payload và idempotency key trong `ledger_bank_match_outbox`, đọc lại sau khi mở database và phân biệt retry với conflict. Queue Sync của Mobile tiếp tục dùng `bank_match_outbox`.

[PR #92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)
