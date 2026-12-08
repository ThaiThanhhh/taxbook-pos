# Nhật ký thay đổi API
## 0.2.2 (tuần 4, 05/12)
- SectorCode bỏ `OTHER` (còn 5 nhóm), theo ADR-012 sửa đổi. Backend (`sectors` trong tax-params.ts, ledger.service.ts, sales-*) và mobile phải bỏ `OTHER` theo.
## 0.2.1 (tuần 3)
- LoginRequest.pin: đúng 6 chữ số (ADR-011).
- Ví dụ mã phiếu tạm đổi sang dạng `A1-261113-0003` (ADR-010). Không đổi đường dẫn.
## 0.2.0 (tuần 2)
- SectorCode thêm RENTAL_AGENT, DIGITAL_CONTENT.
- TaxRate.vat cho phép null (nhóm chưa có tỷ lệ GTGT trong văn bản).
- PitMethod thêm RATIO_OVER_THRESHOLD, PROFIT_15/17/20 (giữ RATIO_REVENUE để tương thích).
- TaxParamSetInput thêm `status` (DRAFT_UNVERIFIED/VERIFIED) và `brackets[]` (schema TaxBracket).
- Không đổi đường dẫn; mobile không phải sửa nếu chưa dùng các trường mới.
## 0.1.0 (tuần 1)
- Bản đầu: 30 đường dẫn, 49 schema.
