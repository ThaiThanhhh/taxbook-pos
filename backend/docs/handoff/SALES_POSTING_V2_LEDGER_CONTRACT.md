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

## Điều kiện nối và bật

Đầu nhánh Dũng đã đối chiếu là [`e57ab35`](https://github.com/ThaiThanhhh/taxbook-pos/commit/e57ab353d290c7543600efb937d6d5315270c565), trùng HEAD PR #58. Source này chưa có Product Revision, snapshot mã ngành trên `sale_items`, request fingerprint lúc retry và route hủy Sales nối Ledger. Context đa ngành hiện tại trên PR #92 đọc catalog tại lúc tiếp nhận, trước khi lưu đơn. Dũng cần cung cấp SHA có các thành phần mới và ghép adapter với snapshot trước khi nghiệm thu v2. Chỉ bật trong môi trường test sau khi xác nhận migration và luồng retry/hủy với Dũng.

| Hạng mục | Trạng thái |
| --- | --- |
| Ledger đa ngành, split-payment, khóa theo hộ và reversal | Có regression trong `ledger.test.ts` |
| API Sales đi qua adapter, báo cáo và rollback | PASS 9/9 trong `sales-sync.controller.integration.spec.ts` với PostgreSQL localhost `taxbook_sales_test`, fixture tách theo hộ ngẫu nhiên |
| Product Revision, fingerprint request và đổi flag trong Sales | PARTIAL. Cần SHA chứa implementation của Dũng |
| Hủy từ API Sales và Top Products sau khi hủy | PARTIAL. Ledger đảo được, Sales route/state đang chờ |

Kiểm thử ghép PR #58 trong worktree riêng. Xung đột `mobile/lib/app.dart` được giữ theo PR #92 trong worktree chỉ để chạy Backend. [PR #92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92) · [Bút toán thanh toán và reversal](https://github.com/ThaiThanhhh/taxbook-pos/commit/8de458b) · [Regression tích hợp](https://github.com/ThaiThanhhh/taxbook-pos/commit/e998040)
