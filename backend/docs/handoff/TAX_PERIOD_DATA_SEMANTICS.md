# Hợp đồng dữ liệu kỳ thuế cho AI

`GET /api/v1/tax/periods` và `GET /api/v1/tax/periods/{period_id}` trả bốn trường tiền theo cùng quy tắc. `revenue_vnd`, `vat_vnd`, `pit_vnd` và `ytd_revenue_vnd` đều là số nguyên VND khi có giá trị. SQL `NULL` và trường không có dữ liệu được bỏ khỏi JSON vì OpenAPI khai báo các trường này là tùy chọn. `0` là giá trị có thực. `DRAFT` chỉ là trạng thái kỳ, chưa đủ để suy ra kỳ đã có hay chưa có kết quả.

`ytd_revenue_vnd` là doanh thu thuần đã ghi sổ của hộ từ ngày 01/01 của năm chứa `end_date` đến hết `end_date`. Backend cộng các bút toán `REVENUE` và khoản đảo doanh thu theo ngày hạch toán. Các kỳ tháng, quý hoặc năm được phép chồng lấn. Chúng đọc trực tiếp cùng Ledger nên không cần cộng các kỳ để suy ra lũy kế. Một khoảng chỉ có chi phí hoặc chưa có bút toán doanh thu sẽ bỏ trường này. Một khoảng có bút toán doanh thu và đảo doanh thu bù nhau trả `0`. Đây là doanh thu đã ghi sổ, chưa đồng nghĩa với căn cứ tính thuế.

Chế độ sandbox chỉ hiển thị số thuế từ kết quả demo nếu snapshot còn đúng phiên bản Ledger, kỳ và bộ tham số đang ghim. Khi snapshot stale, kết quả sandbox bị ẩn. `ytd_revenue_vnd` vẫn có thể xuất hiện vì được đọc trực tiếp từ Ledger. Số thuế sandbox có `official=false` và `param_status=DRAFT_UNVERIFIED`. Nếu VAT hoặc PIT chưa xác định, không cộng thành tổng thuế.

## JSON đối chiếu

Ví dụ list rút gọn từ dữ liệu kiểm thử. Detail trả cùng các trường tiền cho mỗi kỳ.

```json
{
  "items": [
    {
      "id": "example-empty",
      "label": "2025-Q4",
      "start_date": "2025-10-01",
      "end_date": "2025-12-31",
      "status": "DRAFT"
    },
    {
      "id": "example-revenue-only",
      "label": "2026-01",
      "start_date": "2026-01-01",
      "end_date": "2026-01-31",
      "status": "DRAFT",
      "revenue_vnd": 700,
      "ytd_revenue_vnd": 700
    },
    {
      "id": "example-calculated-zero",
      "label": "2026-02",
      "start_date": "2026-02-01",
      "end_date": "2026-02-28",
      "status": "DRAFT",
      "revenue_vnd": 0,
      "vat_vnd": 0,
      "pit_vnd": 0,
      "ytd_revenue_vnd": 0
    }
  ],
  "next_cursor": null
}
```

PR #97 cần giữ nguyên dữ liệu thiếu khi đọc JSON. Khi `ytd_revenue_vnd` vắng mặt, báo chưa có dữ liệu lũy kế. Khi thiếu một trong hai thành phần VAT/PIT, báo chưa đủ số liệu để trả lời số thuế. Đây là việc của client AI, ngoài thay đổi Backend trong PR #92.

## Đề xuất Reports theo khoảng ngày

OpenAPI chỉ định `GET /reports/daily-profit?date=…` theo một ngày. Tài liệu SRS/UI hiện có không chốt hợp đồng khoảng ngày. Đề xuất thống nhất endpoint riêng `GET /reports/profit-summary?from=…&to=…` dùng `LedgerSummaryService.range` để đọc trong một truy vấn thay vì gọi từng ngày. Giữ một định nghĩa doanh thu/chi phí đã ghi sổ, phạm vi hộ từ JWT, khoảng ngày bao hàm hai đầu và giới hạn độ dài do hai bên thống nhất. Trả `revenue_vnd`, `expense_vnd` và `profit_vnd`, với cơ chế phân biệt kỳ rỗng được chốt trong OpenAPI trước khi triển khai. Tiếp tục dùng hợp đồng một ngày cho Mobile.
