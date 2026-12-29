# Phạm vi bàn giao cá nhân

**Lê Hoài Bảo · 052205001004 · Backend Ledger & Tax**

| Hạng mục | Phạm vi mã nguồn đã tích hợp | Bằng chứng |
| --- | --- | --- |
| Ledger | Port từ Sales, shared transaction, chống trùng, hủy bằng reversal, tra cứu theo household | `ledger.service.ts`, `ledger.test.ts`, Fake Sales terminal fixture |
| Chi phí | Chi phí nhập tay, ghi sổ khi xác nhận OCR nháp, idempotency và guard kỳ khóa | Ledger API và tests expense/OCR |
| Ngân hàng | Nhập CSV, gợi ý và xác nhận đối soát, bảo vệ old/new match khi khóa | `bank.service.ts`, `demo-bank.csv`, tests CSV và locked replacement |
| Tổng hợp | Ngày/tháng/khoảng kỳ, tổng REVENUE/EXPENSE và reversals | `ledger-summary.service.ts`, tests summary/date/overflow |
| Tax nháp | Versioned params loader, arithmetic core cho ví dụ DEMO, đọc kỳ, lưu/đọc/list snapshot và batch freshness | `tax-params.ts`, `tax-period.service.ts`, `draft-snapshot-reader.ts`, `tax.test.ts` |
| PostgreSQL | Rehearsal tracking/checksum/plan prefix/rollback và nâng schema cũ | `migrations.ts`, `migrations.test.ts` |

Các PR [#6](https://github.com/ThaiThanhhh/taxbook-pos/pull/6), [#7](https://github.com/ThaiThanhhh/taxbook-pos/pull/7), [#8](https://github.com/ThaiThanhhh/taxbook-pos/pull/8), [#9](https://github.com/ThaiThanhhh/taxbook-pos/pull/9) được tích hợp vào main qua [merge 8fabca0](https://github.com/ThaiThanhhh/taxbook-pos/commit/8fabca0abf44fbc61dc448b0d3490d7837c490cf). Các SHA gốc và bằng chứng CI của lượt tích hợp nằm trong [báo cáo cá nhân](../../docs/handoff/PERSONAL_REPORT_VI.md) và [CI sau merge](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/42262811801). Tài liệu bàn giao gốc có phần trạng thái trước merge để truy vết lịch sử.

| Pull Request | Đích merge | Merge commit |
| --- | --- | --- |
| #9 | Nhánh #8 | [0b3f8a5](https://github.com/ThaiThanhhh/taxbook-pos/commit/0b3f8a52f2c6ce0c81b87a966e36793509c97e37) |
| #8 | Nhánh #7 | [78635f3](https://github.com/ThaiThanhhh/taxbook-pos/commit/78635f310a9e91295e5d40b4ab17847e8f2af0d1) |
| #7 | Nhánh #6 | [4d5fec1](https://github.com/ThaiThanhhh/taxbook-pos/commit/4d5fec15ae63daf03e9ddcca2298ee13b4f10856) |
| #6 | main | [8fabca0](https://github.com/ThaiThanhhh/taxbook-pos/commit/8fabca0abf44fbc61dc448b0d3490d7837c490cf) |

## Giao diện Web Demo của lượt này

Dashboard, biểu đồ, thao tác fixture, hiển thị request/response và reset cục bộ là công cụ trình bày. Những thao tác này gọi backend demo tách riêng và dữ liệu PostgreSQL test. Kết quả kiểm thử mới và hình chụp cần đối chiếu báo cáo và checklist trong thư mục bàn giao. Nghiệm thu của mentor cần diễn ra trực tiếp.

## Phần còn phụ thuộc

- **Dũng và DBA:** Sales thật, dữ liệu payment/lifecycle, trusted Identity/Auth và household membership, transaction/outbox, numbering/rollback/kế hoạch production migration.
- **BA/Ngọc Thái:** duyệt tham số, cách tính/ngưỡng/làm tròn, chính sách chốt và điều chỉnh kỳ, mẫu tờ khai, báo cáo và nhắc hạn.
- **AI, mobile và QA:** nhận dạng ảnh OCR, quy trình thực tế trên ứng dụng, xác nhận contract và UAT. Đối soát fixture cho thấy gợi ý và xác nhận thủ công. Tỷ lệ tự khớp theo mục tiêu UAT, performance production và các nghiệp vụ ngoài luồng nháp cần bằng chứng riêng.
