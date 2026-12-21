# config/tax/ – chủ: Ngọc Thái (viết), Hoài Bảo (đọc)

Bảng tham số thuế dạng JSON có phiên bản. Mã backend đọc file này, không viết cứng ngưỡng hay tỷ lệ.

| File | Trạng thái |
|---|---|
| tax-params.v0.json | Cũ, chỉ để tham khảo (4 nhóm ngành, chưa có khung theo doanh thu) |
| tax-params.v1-draft.json | **Dùng để dev.** Phiên bản `2026.2-draft`, `schema_version` 2, `DRAFT_UNVERIFIED`. Có 6 nhóm ngành, khung B0–B3, lịch khai và nộp, làm tròn, nhiều ngành, vượt ngưỡng giữa năm, mẫu tờ khai, căn cứ pháp lý |

Mọi giá trị chưa xác minh phải mang `DRAFT_UNVERIFIED` và không dùng để khẳng định nghĩa vụ thuế thực tế. Diễn giải, ví dụ và điểm chưa chốt nằm ở `docs/tax-rules/tax-rules.md`. Test vector nằm ở `docs/test-plan/tax-test-vectors.csv`.

## Hướng dẫn cho backend (Hoài Bảo)

- **Ngành:** đọc `sectors{}` (đủ 6 nhóm và `vat_exempt_activities`). `rates{}` vẫn giữ nguyên khóa cũ (`vat`, `pit_ratio`) để loader hiện tại không vỡ.
- **Khung:** đọc `brackets[]` theo `revenue_from_exclusive` < DT ≤ `revenue_to_inclusive` (ADR-018).
- **Công thức và làm tròn:** đọc `vat`, `pit_methods{}` và `rounding` (FLOOR theo sắc thuế, ngành, kỳ; ADR-017).
- **Tên phương pháp:** `RATIO_REVENUE` cũ là bí danh của `RATIO_OVER_THRESHOLD` (`pit_method_aliases`).
- **Kỳ khai, hạn nộp, nhắc hạn:** đọc `filing_calendar`. Ngày nghỉ lễ lấy từ cấu hình riêng.
- **Vượt ngưỡng giữa năm:** đọc `mid_year_crossing` (tính lũy kế, trừ số đã khai).
- **Phiên bản tham số:** kỳ đã tạo giữ nguyên version tham số tại thời điểm tạo (BR-04).
- **Thay đổi enum:** bản này thêm lại `OTHER` (ADR-021, đề xuất). Nếu nhóm đồng ý, cần cập nhật enum `SectorCode` trong `api/openapi.yaml`, backend và mobile.
