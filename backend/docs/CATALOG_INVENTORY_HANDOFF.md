# CATALOG & INVENTORY – TECHNICAL HANDOFF

**Dự án:** TaxBook POS – DT13
**Phụ trách:** Nguyễn Quang Dũng – Backend Sales & Invoice
**Ngày cập nhật:** 16/12/2026
**Checkpoint:** 25.4.23

## 1. Chức năng đã triển khai

### Catalog

- Tạo và cập nhật sản phẩm.
- Tra cứu sản phẩm theo barcode.
- Chống trùng barcode trong cùng hộ kinh doanh.
- Chống tạo trùng sản phẩm bằng Idempotency-Key.
- Kiểm soát xung đột cập nhật bằng version.
- Phân trang bằng cursor.
- Lọc sản phẩm theo updated_since.
- Hỗ trợ trạng thái ngừng kinh doanh.
- Validation dữ liệu và xác thực JWT.

### Inventory

- Nhập kho và tra cứu tồn kho.
- Lưu lịch sử biến động tồn kho.
- Chống nhập kho và xuất kho trùng.
- Kiểm soát giao dịch đồng thời.
- Ngăn số lượng tồn kho âm.
- Tự động giảm tồn kho khi chấp nhận đơn bán.
- Gộp các dòng hàng có cùng product_id.

## 2. API đã triển khai

Base URL: `/api/v1`

| Method | Endpoint | Chức năng |
|---|---|---|
| POST | /products | Tạo sản phẩm |
| PUT | /products/:product_id | Cập nhật sản phẩm |
| GET | /products | Danh sách sản phẩm |
| GET | /products/by-barcode/:code | Tra cứu barcode |
| GET | /products/:product_id/stock | Tra cứu tồn kho |
| POST | /products/:product_id/stock-in | Nhập kho |

Hai endpoint tồn kho đã được mô tả trong OpenAPI. Stock-in trả HTTP 201.
Cùng household, sản phẩm và `reference_id`, gửi lại cùng số lượng trả movement gốc
với `duplicate=true`. Gửi lại khác số lượng trả HTTP 409. `balance_after` của
movement cũ là số dư lúc ghi movement đó. Dùng GET stock để đọc số dư hiện tại.

Chưa có bản ghi tồn nghĩa là `tracked=false`, `quantity=null`. Nhập lần đầu
bắt đầu theo dõi tồn. Bán hết vẫn trả `tracked=true`, `quantity=0`. Sản phẩm
chưa theo dõi tồn vẫn có thể bán và không sinh movement xuất kho.

Dừng kinh doanh qua PUT với `is_active=false` và version hiện tại. Catalog
vẫn trả trạng thái inactive để client đồng bộ và ẩn khỏi luồng chọn hàng.
Không có API DELETE và không có API liệt kê lịch sử movement ở checkpoint này.

## 3. Database

Môi trường kiểm thử:

- PostgreSQL 16.
- Database: taxbook_sales_test.
- Tổng cộng 18 bảng sau khi áp dụng migration.

Các bảng mới:

- products
- product_idempotency
- inventory_balances
- inventory_movements

Migration đề xuất:

- migrations/008_catalog_products.sql
- migrations/009_inventory.sql
- migrations/016_catalog_product_revisions.sql
- migrations/018_catalog_product_history_delete_guard.sql

Áp dụng migration Catalog trước Inventory.
Migration 018 giữ sản phẩm đã xuất hiện trong dòng bán của hộ, kể cả khi
chưa theo dõi tồn. Khóa ngoại Inventory tiếp tục bảo vệ sản phẩm đã có tồn.

Chưa áp dụng trên database chung của nhóm.

## 4. Tích hợp Sales – Inventory – Ledger – Invoice

Khi một đơn bán được chấp nhận:

1. Lưu Sales, Sale Items và Payments.
2. Ghi nhận doanh thu vào Ledger.
3. Giảm tồn kho đối với sản phẩm được theo dõi tồn kho.
4. Tạo Invoice Outbox đối với đơn có tổng tiền lớn hơn 0.
5. Commit transaction.

Nếu bất kỳ bước nào thất bại, toàn bộ transaction phải rollback.

Đơn gửi lại không được ghi nhận doanh thu, giảm tồn kho hoặc tạo yêu cầu hóa đơn lần thứ hai.

Đơn PENDING_REVIEW chưa được ghi nhận doanh thu hoặc giảm tồn kho.

## 5. Bảo mật

- Sử dụng LedgerAuthGuard hiện tại.
- Lấy household_id từ JWT.
- Không cho phép client tự truyền household_id để truy cập dữ liệu hộ khác.
- OWNER và ADMIN được quản lý sản phẩm và nhập kho.
- ACCOUNTANT được tra cứu nhưng không được nhập kho.
- Sử dụng parameterized SQL.

Chính sách phân quyền cần được nhóm xác nhận trước khi triển khai chính thức.

## 6. Kết quả kiểm thử

| Hạng mục | Kết quả |
|---|---|
| Regression Test Suites | 35/35 PASS |
| Regression Tests | 244/244 PASS |
| Catalog và Inventory Tests | 82/82 PASS |
| Kiểm
