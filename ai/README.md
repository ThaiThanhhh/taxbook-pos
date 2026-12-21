# DT13 "bán là có sổ" – Dịch vụ AI

Dịch vụ FastAPI cho hai chức năng AI trong tài liệu UI/UX:

| Use case | Màn hình | Endpoint | Yêu cầu |
|---|---|---|---|
| UC-10 Nhập chi phí bằng chụp chứng từ | M-53 | `POST /ai/expense-ocr` | FR-10, US-12, UAT-08 |
| UC-16 Hỏi đáp trợ lý AI | M-80 | `POST /ai/ask`, `GET /ai/suggestions` | FR-16, US-20, UAT-14, UAT-15 |

## Nguyên tắc (bám tài liệu)

- **AI chỉ đề xuất, người xác nhận mới ghi sổ (NT-09).** `/ai/expense-ocr` chỉ trả bản nháp,
  `need_user_confirmation` luôn `true`. App tự gọi `POST /expenses` rồi `POST /expenses/{id}/confirm`.
- **Không đoán số.** Ảnh mờ hoặc không đọc được thì mọi ô để `null` (`status: UNREADABLE`), nhắc chụp lại
  hoặc nhập tay. Không tự tính bù tổng tiền/tiền thuế. Ngày ở tương lai không được điền.
- **Trả lời đúng số trong sổ, kèm nguồn.** Mỗi câu trả lời có `sources[]` (AnswerSource) với `screen`
  để app mở màn tương ứng (M-60, M-61, M-50, M-70, M-71, M-74, M-90). Không có giao dịch thì trả
  `NO_DATA` ("Chưa có số liệu"), không hiện 0.
- **Một nguồn tính thuế (ADR-013, NT-02).** Trợ lý chỉ đọc kết quả kỳ thuế backend đã tính và bộ
  tham số thuế (`GET /tax/periods`, `GET /tax/params`). Không gán cứng ngưỡng hay tỷ lệ trong code.
  Câu "nếu doanh thu X thì thuế bao nhiêu" không được tự tính, chỉ đưa tham số và trỏ tới M-71.
  Câu trả lời dùng tham số `DRAFT_UNVERIFIED` có `tax_unverified: true` và lời nhắc "tạm tính, chưa xác minh".
- Xác nhận phạm vi thuế: AI không tự tính tiền thuế; `_h_tax_amount` đọc `vat_vnd`/`pit_vnd`
  từ kết quả kỳ backend (`/tax/periods`) và `_h_tax_*` đọc ngưỡng/tỷ lệ từ `/tax/params`.
  Bộ tham số `mock_backend.json` là dữ liệu mô phỏng và không phải nguồn luật/cấu hình chính thức.
- **Chỉ dữ liệu của hộ mình (NFR-04, NT-03).** Không nhận `household_id` từ client. Dịch vụ chuyển
  tiếp nguyên token `Authorization` sang backend; backend tự giới hạn theo hộ và vai trò
  (STAFF bị 403 theo ma trận 1.4.3, AI trả lại 403). Hỏi về hộ khác → từ chối lịch sự.
- **Ngoài phạm vi → từ chối lịch sự** (`status: OUT_OF_SCOPE`).

## Mã lỗi

Thân lỗi luôn là `{"code", "message", "details"}`.

| HTTP | code | Khi nào | App nên làm |
|---|---|---|---|
| 422 | `VALIDATION_FAILED` | Ảnh sai định dạng/rỗng/quá 5MB/hỏng; câu hỏi rỗng; `period` sai | Báo lỗi tại ô (`details[].field`) |
| 401 | `UNAUTHORIZED` | Thiếu/hết hạn token | Đăng nhập lại |
| 403 | `FORBIDDEN` | Vai trò không được xem (backend trả 403) | Ẩn trợ lý với vai trò đó |
| 503 | `PROVIDER_UNAVAILABLE` | OCR lỗi, hoặc không gọi được backend | OCR: chuyển nhập tay, giữ ảnh để thử sau. Trợ lý: gợi ý xem báo cáo thủ công |

Offline: app không gọi dịch vụ AI (hiện "Cần mạng để hỏi trợ lý"; ảnh OCR xếp hàng đợi).

## Ví dụ

`POST /ai/ask` (header `Authorization: Bearer <token>`)

```json
{"question": "Hôm nay lãi bao nhiêu?"}
```

```json
{
  "status": "ANSWERED",
  "intent": "PROFIT",
  "answer": "Hôm nay (13/11/2026) lãi 1.500.000 ₫ (doanh thu 3.000.000 ₫ − chi phí 1.500.000 ₫). Chưa tính 2 chi phí đang Chờ xác nhận.",
  "sources": [
    {"type": "REPORT", "label": "Báo cáo lãi hôm nay (13/11/2026)", "screen": "M-60", "params": {"from": "2026-11-13", "to": "2026-11-13"}},
    {"type": "LEDGER", "label": "Sổ thu chi hôm nay (13/11/2026)", "screen": "M-50", "params": {"from": "2026-11-13", "to": "2026-11-13"}}
  ],
  "period": {"from": "2026-11-13", "to": "2026-11-13", "label": "hôm nay (13/11/2026)"},
  "tax_unverified": false,
  "is_mock": false,
  "disclaimer": null,
  "suggested_questions": ["Hôm nay lãi bao nhiêu?", "Món nào bán chạy nhất tháng này?", "Thuế tạm tính kỳ này là bao nhiêu?"]
}
```

`POST /ai/expense-ocr` (multipart, trường `file`) trả:

```json
{
  "status": "READ_OK",
  "draft": {"amount_vnd": 6500000, "expense_date": "2026-11-11", "supplier_name": "CÔNG TY TNHH AN PHÚ",
            "supplier_tax_code": "0312345678", "invoice_number": "0004589", "payment_method_hint": "CASH",
            "note": "Chứng từ CÔNG TY TNHH AN PHÚ số 0004589"},
  "need_user_confirmation": true,
  "confidence_score": 1.0,
  "warnings": [{"code": "CASH_OVER_LIMIT", "field": "payment_method_hint", "message": "Chi phí từ 5 triệu đồng trả tiền mặt có thể không được trừ khi tính thuế (quy tắc DRAFT_UNVERIFIED)."}],
  "image_quality": {"is_sharp": true, "blur_score": 1378.7, "warning": null},
  "details": {"vat_rate": null, "items": []},
  "raw_text": "..."
}
```

`status`: `READ_OK` (đọc đủ số tiền, ngày, nhà cung cấp) · `PARTIAL` (thiếu ô hoặc số không khớp) · `UNREADABLE`.
Mã cảnh báo: `IMAGE_UNREADABLE`, `FIELD_NOT_READ`, `DATE_IN_FUTURE`, `AMOUNT_CHECK`, `CASH_OVER_LIMIT`, `CURRENCY_NOT_VND`.

## Ý định trợ lý hiểu được

`PROFIT`, `REVENUE_EXPENSE`, `TOP_PRODUCTS`, `CASHFLOW`, `TAX_AMOUNT`, `TAX_THRESHOLD`, `TAX_RATES`,
`TAX_WHAT_IF`, `TAX_DEADLINE`, `REGULATION`, `HELP`, `OUT_OF_SCOPE`, `OTHER_HOUSEHOLD`.
Khoảng thời gian đọc từ câu hỏi (có dấu hoặc không dấu): hôm nay, hôm qua, tuần này/trước, tháng này/trước,
tháng N[/YYYY], quý N[/YYYY], ngày d/m/yyyy, năm nay, năm YYYY. Mặc định: hôm nay. App có thể gửi `period`
(`YYYY-MM-DD`, `YYYY-MM`, `YYYY-Qn`, `YYYY`) khi người dùng đang xem một ngày/kỳ cụ thể.

## Backend cần cung cấp (chỉ đọc)

Các endpoint và tên trường đang giả định theo tài liệu; nếu openapi 0.2.1 khác, chỉ sửa các hàm `_map_*`
trong `app/services/backend_client.py`.

| Endpoint | Trường dùng |
|---|---|
| `GET /reports/daily-profit?from&to` | `revenue_vnd`, `expense_vnd`, `profit_vnd`, `sale_count`, `pending_expense_count`, `unsynced_sale_count` |
| `GET /reports/top-products?from&to&limit` | `items[].product_name`, `quantity`, `revenue_vnd` |
| `GET /reports/cashflow?from&to` | `cash.in_vnd/out_vnd/net_vnd`, `bank.*` |
| `GET /tax/periods` | `id`, `label`, `start_date`, `end_date`, `status`, `ytd_revenue_vnd`, `vat_vnd`, `pit_vnd`, `pit_method`, `param_status` |
| `GET /tax/params` | `version`, `status`, `annual_threshold_vnd`, `warn_ratio`, `einvoice_register_days`, `sectors[].code/vat_rate/pit_rate` |
| `GET /reminders` | `type` (TAX_FILING, TAX_PAYMENT…), `title`, `due_date`, `status` |

## Chạy

```bash
pip install -r requirements.txt
# Cài Tesseract + gói tiếng Việt (vie). Windows: đặt TESSERACT_CMD trong .env
cp .env.example .env
uvicorn app.main:app --reload --port 8000

# Demo không cần backend (dữ liệu mô phỏng, câu trả lời gắn nhãn "mô phỏng"):
AI_DATA_SOURCE=mock AI_TODAY=2026-11-13 uvicorn app.main:app --reload
```

Swagger: `http://localhost:8000/docs`. Test: `pytest -q`.

## Cấu trúc

```text
ai/
├── app/
│   ├── main.py                    # FastAPI, CORS, lỗi chuẩn, header X-Process-Time-Ms
│   ├── core/config.py             # biến môi trường
│   ├── core/errors.py             # AIError + mã lỗi
│   ├── routers/ai_router.py       # /ai/expense-ocr, /ai/ask, /ai/suggestions, /ai/health
│   ├── schemas/                   # ocr_schema.py, assistant_schema.py
│   ├── services/
│   │   ├── ocr_service.py         # OpenCV + Tesseract + bóc tách + bản nháp
│   │   ├── assistant_service.py   # ý định, khoảng thời gian, câu trả lời kèm nguồn
│   │   ├── backend_client.py      # API chỉ đọc của backend / dữ liệu mô phỏng
│   │   └── rag_service.py         # tra cứu kho quy định
│   └── data/
│       ├── tax_laws_2026.json     # kho quy định (DRAFT_UNVERIFIED, không chứa số ngưỡng/tỷ lệ)
│       └── mock_backend.json      # dữ liệu mô phỏng cho dev/test/demo
└── tests/                         # conftest.py, test_ocr.py, test_assistant.py, test_rag_service.py
```
