Migration cơ sở dữ liệu do backend quản lý.

Runner PostgreSQL rehearsal test, tracking/checksum, transaction/rollback và upgrade
schema cũ: xem [DEMO_HANDOFF.md](../DEMO_HANDOFF.md). Chạy `npm run test:migrations`
với `TEST_DATABASE_URL`. Runner chỉ dùng schema test riêng, chưa cấp số migration
production và không tự áp dụng vào DB nhóm.
## Kế hoạch đánh số Migration – DT13

Cập nhật: 17/12/2026.

| Migration | Chức năng | Phụ trách |
|---|---|---|
| 001_sales_invoice.sql | Sales, chi tiết đơn, thanh toán và hóa đơn | Quang Dũng |
| 002_sales_household.sql | Phân tách dữ liệu theo hộ kinh doanh | Quang Dũng |
| 003_invoice_outbox.sql | Hàng đợi phát hành hóa đơn | Quang Dũng |
| 004_ledger_schema.sql | Dự kiến dành cho Ledger | Hoài Bảo |
| 005_tax_schema.sql | Dự kiến dành cho Tax | Hoài Bảo |
| 006_sales_accounting_config.sql | Cấu hình kế toán theo hộ | Quang Dũng |
| 007_sales_sync_review.sql | Đối soát đơn bán offline | Quang Dũng |
| 008_catalog_products.sql | Danh mục sản phẩm | Quang Dũng |
| 009_inventory.sql | Quản lý tồn kho | Quang Dũng |
| 010_tax_draft_snapshot.sql | Dự kiến dành cho Tax Snapshot | Hoài Bảo |
| 011_snapshot_list_index.sql | Dự kiến dành cho Snapshot Index | Hoài Bảo |
| 016_catalog_product_revisions.sql | Lưu revision ngành Catalog theo hộ, sản phẩm và version | Quang Dũng |
| 017_sales_versioned_snapshots.sql | Snapshot ngành và contract đồng bộ đơn phiên bản 2 | Quang Dũng |
| 018_catalog_product_history_delete_guard.sql | Chặn xóa sản phẩm đã có lịch sử bán hàng | Quang Dũng |
| 019_ledger_tax_sandbox_compatibility.sql | Bổ sung cấu trúc Ledger và Tax cho sandbox cũ | Tích hợp QDung và Hoài Bảo |
| 020_sales_v2_posting_date_and_review.sql | Ngày ghi sổ bất biến và lý do đối soát cho posting v2 | Quang Dũng |
| 021_sales_cancellation.sql | FR-08: sự kiện hủy theo household và chặn phát hành hóa đơn chưa gửi | Quang Dũng |
| 022_invoice_reconciliation.sql | Trạng thái chờ đối soát kết quả phát hành và khóa retry thủ công | Quang Dũng |
| 023_sales_full_refunds.sql | Full Refund sandbox, confirmation evidence và payment allocation | Quang Dũng |
| 024_sales_payment_layout.sql | Layout bat bien: v2 gop cu va v2 tach theo khoan thanh toan | Quang Dung |
| 025_sales_ba_sector_codes.sql | Đồng bộ sáu mã ngành BA cho Catalog, revision và snapshot trong sandbox | Hoài Bảo |
| 026_sales_accounting_six_sectors.sql | Mở rộng constraint và bổ sung cấu hình kế toán còn thiếu cho hộ đã onboarding trong sandbox | Hoài Bảo |
| 027_tax_declaration_inputs.sql | Bổ sung chứng từ chi phí và audit, kỳ khai lịch sử theo hộ, và chặn bút toán trùng phạm vi kỳ khai nhập tay | Hoài Bảo |

### Nguyên tắc triển khai

- Giữ nguyên nội dung và các điều kiện bảo vệ của migration sandbox.
- Không chạy lại migration khởi tạo trên database đã có dữ liệu.
- Không tự động xóa bảng hoặc dữ liệu hiện có.
- Catalog phải được khởi tạo trước Inventory.
- Thống nhất số migration Ledger và Tax với thành viên phụ trách.
- Kiểm tra migration trên PostgreSQL 16 trong môi trường thử nghiệm trước khi triển khai chung.
- Kiểm soát lịch sử migration, checksum và transaction rollback trước khi triển khai production.

### Trạng thái

Các migration Sales, Invoice, Catalog và Inventory đã được đánh số trên nhánh feature/QDung-backend-sales-invoice.

Các số 004, 005, 010 và 011 đang được đề xuất dành cho Ledger và Tax, chưa được xác nhận chính thức.

Chưa phê duyệt triển khai trên database chung. Các điều kiện bảo vệ sandbox vẫn được duy trì.
