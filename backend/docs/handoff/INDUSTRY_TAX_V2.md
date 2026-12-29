# Phân loại ngành và tính thuế theo ngành — sandbox

## Nguồn và trạng thái

- Nguồn BA: `origin/ngoc-thai/BA-lead@e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9:tax/tax-params.v1.json`.
- Bản quy tắc: `docs/tax-rules/tax-rules.md` v2.0.
- Tham số: schema 2, version `2026.2-draft`, status `DRAFT_UNVERIFIED`.
- `config/tax/fixtures/tax-params.2026.2-draft.fixture.json` là adapter fixture cho schema Tax Engine; không phải bản tham số được duyệt và không phát hành kết quả chính thức.

## Hành vi đã triển khai

- Backend DTO, Sales context và Ledger nhận đủ `GOODS_DISTRIBUTION`, `SERVICE`, `PRODUCTION_TRANSPORT`, `RENTAL_AGENT`, `DIGITAL_CONTENT`, `OTHER`.
- Sales tra ngành từng sản phẩm theo `household_id`, cộng doanh thu theo ngành, và Ledger ghi các dòng ngành trong cùng giao dịch với Sales. Mã ngành household vẫn là mặc định tương thích cũ.
- Tax Engine v2 tính từng ngành bằng tham số cấu hình. Các activity `AGENT_LOTTERY`, `AGENT_INSURANCE`, `AGENT_MULTI_LEVEL` dùng VAT override 0 theo BA draft, vẫn thuộc nhóm `RENTAL_AGENT` để áp dụng PIT theo ngành.
- Tính toán và output giữ nguyên `official: false`; không thể dùng cấu hình draft cho kết quả chính thức.
- Mobile parse được `industry_groups` v2, nhận `OTHER` đúng mã và giữ trạng thái draft.

## Giả định và điểm cần phối hợp

- Chiết khấu đơn hàng ở Sales sandbox được phân bổ theo tỷ trọng doanh thu ngành; phần dư đồng phân bổ theo mã ngành tăng dần. BA cần xác nhận policy này trước khi dùng ngoài sandbox.
- Catalog hiện chưa có trường `activity_code`; vì vậy các ngoại lệ đại lý có thể kiểm thử trực tiếp với Tax Engine nhưng chưa đi xuyên được từ sản phẩm Catalog qua Sales tới Ledger.
- Các migration hiện hành còn CHECK constraint cũ. `migrations/proposals/industry-tax-v2.sql` chỉ là proposal; chưa được đăng ký/chạy. Quang Dũng cần cấp số migration và xác nhận contract để thêm `activity_code` vào Catalog/Ledger.
- Chưa sửa migration cũ và không chạy migration production.

## Bằng chứng kiểm thử cục bộ

- Backend Ledger + Tax: `npm run test:ledger` — 111 pass, 0 fail, 2 skip (test cần PostgreSQL thật).
- Catalog/Sales DTO, adapter, context và posting unit tests: 40 pass.
- Lint pass với một warning `deviceId` không dùng ở test Sales có sẵn.
- OpenAPI hợp lệ; Redocly còn 22 warning có sẵn.
- Flutter SDK không có trong PATH trên máy chạy tác vụ; cần CI Mobile để xác minh thay đổi Dart.
