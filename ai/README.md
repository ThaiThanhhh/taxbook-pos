# DT13 "bán là có sổ" – Dịch vụ AI

Dịch vụ FastAPI cho hai chức năng AI trong tài liệu UI/UX:

| Use case | Màn hình | Endpoint | Yêu cầu |
|---|---|---|---|
| UC-10 Nhập chi phí bằng chụp chứng từ | M-53 | `POST /ai/expense-ocr` | FR-10, US-12, UAT-08 |
| UC-16 Hỏi đáp trợ lý AI | M-80 | `POST /ai/ask`, `GET /ai/suggestions` | FR-16, US-20, UAT-14, UAT-15 |

## Nguyên tắc (bám tài liệu)

- **AI chỉ đề xuất, người xác nhận mới ghi sổ (NT-09).** `/ai/expense-ocr` chỉ trả bản nháp,
  `need_user_confirmation` luôn `true`. App tự gọi `POST /expenses` rồi `POST /expenses/{id}/confirm`.
- **Không đoán số.** Ảnh mờ hoặc không đọc được thì không trả bản nháp (`status: LOW_QUALITY`), nhắc chụp lại
  hoặc nhập tay. Không tự tính bù tổng tiền/tiền thuế. Ngày ở tương lai không được điền.
- **Trả lời đúng số trong sổ, kèm nguồn.** Mỗi câu trả lời có `sources[]` (AnswerSource) với `screen`
  để app mở màn tương ứng (M-60, M-61, M-50, M-70, M-71, M-74, M-90). Không có giao dịch thì trả
  `NO_DATA` ("Chưa có số liệu"), không hiện 0.
- **Một nguồn tính thuế (ADR-013, NT-02).** Trợ lý chỉ đọc kết quả kỳ thuế backend đã tính và bộ
  tham số thuế (`GET /tax/periods`, `GET /tax/params`). Không gán cứng ngưỡng hay tỷ lệ trong code.
  Câu "nếu doanh thu X thì thuế bao nhiêu" không được tự tính, chỉ đưa tham số và trỏ tới M-71.
  Câu trả lời dùng tham số `DRAFT_UNVERIFIED` có `tax_unverified: true` và nhãn nháp (hoặc sandbox) nằm ngay
  trong `answer`, vì app chỉ hiện `answer`.
- Xác nhận phạm vi thuế: AI không tự tính tiền thuế; `_h_tax_amount` đọc `vat_vnd`/`pit_vnd`
  từ kết quả kỳ backend (`/tax/periods`) và `_h_tax_*` đọc ngưỡng/tỷ lệ từ `/tax/params`.
  Bộ tham số `mock_backend.json` là dữ liệu mô phỏng và không phải nguồn luật/cấu hình chính thức.
- **Chỉ dữ liệu của hộ mình (NFR-04, NT-03).** Không nhận `household_id` từ client. Dịch vụ chuyển
  tiếp nguyên token `Authorization` sang backend; backend tự giới hạn theo hộ và vai trò
  (STAFF bị 403 theo ma trận 1.4.3, AI trả lại 403). Hỏi về hộ khác → từ chối lịch sự.
- **Ngoài phạm vi → từ chối lịch sự** (`status: OUT_OF_SCOPE`).

## Mã lỗi

Thân lỗi luôn là `{"error": {"code", "message", "details", "trace_id"}}`.

| HTTP | code | Khi nào | App nên làm |
|---|---|---|---|
| 422 | `VALIDATION_FAILED` | Ảnh sai định dạng/rỗng/quá 5MB/hỏng; câu hỏi rỗng; `period` sai | Báo lỗi tại ô (`details[].field`) |
| 401 | `UNAUTHENTICATED` | Thiếu/hết hạn token | Đăng nhập lại |
| 403 | `FORBIDDEN` | Vai trò không được xem (backend trả 403) | Ẩn trợ lý với vai trò đó |
| 503 | `PROVIDER_UNAVAILABLE` | OCR lỗi; không gọi được backend, backend trả lời quá lâu (hơn 10 giây cho một câu hỏi) hoặc trả thiếu/sai số liệu | OCR: chuyển nhập tay, giữ ảnh để thử sau. Trợ lý: gợi ý xem báo cáo thủ công |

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

`POST /ai/expense-ocr` (multipart, trường `image`) trả:

```json
{
  "status": "DRAFT",
  "draft": {"date": "2026-11-11", "amount_vnd": 6500000, "category": "", "vendor": "CÔNG TY TNHH AN PHÚ", "source": "OCR",
            "supplier_tax_code": "0312345678", "invoice_number": "0004589", "payment_method_hint": "CASH",
            "note": "Chứng từ CÔNG TY TNHH AN PHÚ số 0004589"},
  "confidence": 1.0,
  "read_status": "READ_OK",
  "need_user_confirmation": true,
  "warnings": [{"code": "CASH_OVER_LIMIT", "field": "payment_method_hint", "message": "Chi phí từ 5 triệu đồng trả tiền mặt có thể không được trừ khi tính thuế (quy tắc DRAFT_UNVERIFIED)."}],
  "image_quality": {"is_sharp": true, "blur_score": 1378.7, "warning": null},
  "details": {"vat_rate": null, "items": []},
  "raw_text": "..."
}
```

`status`: `DRAFT` (có bản nháp để người dùng kiểm tra) · `LOW_QUALITY` (ảnh mờ, không có `draft`, cần chụp lại hoặc nhập tay).
`read_status`: `READ_OK` (đọc đủ số tiền, ngày, nhà cung cấp) · `PARTIAL` (thiếu ô hoặc số không khớp) · `UNREADABLE`.

Ngày hóa đơn chọn theo nhãn đứng trước từng ngày. Hạn thanh toán, kỳ cước, ngày hợp đồng không bao giờ được điền; chỉ có các ngày đó thì để `date` là null.
Mã cảnh báo: `IMAGE_UNREADABLE`, `FIELD_NOT_READ`, `DATE_IN_FUTURE`, `AMOUNT_CHECK`, `CASH_OVER_LIMIT`, `CURRENCY_NOT_VND`.

## Ý định trợ lý hiểu được

`PROFIT`, `REVENUE_EXPENSE`, `TOP_PRODUCTS`, `CASHFLOW`, `TAX_AMOUNT`, `TAX_THRESHOLD`, `TAX_RATES`,
`TAX_WHAT_IF`, `TAX_DEADLINE`, `REGULATION`, `HELP`, `OUT_OF_SCOPE`, `OTHER_HOUSEHOLD`.
Khoảng thời gian đọc từ câu hỏi (có dấu hoặc không dấu): hôm nay, hôm qua, tuần này/trước, tháng này/trước,
tháng N[/YYYY], quý N[/YYYY], quý này/trước, ngày d/m/yyyy, năm nay/ngoái, năm YYYY, nhãn kỳ như `2026-Q4`, `2026-11`.
Mặc định: hôm nay. App có thể gửi `period` (`YYYY-MM-DD`, `YYYY-MM`, `YYYY-Qn`, `YYYY`) khi người dùng đang xem một ngày/kỳ cụ thể.
Hỏi thuế của một tháng/quý/năm thì chỉ trả lời khi có kỳ thuế đúng ngày đầu và ngày cuối đó, không lấy kỳ khác thay thế.
Ngoại lệ duy nhất: hỏi thuế của một tháng mà chỉ có kỳ quý thì nói rõ chưa có kỳ tháng, đưa số của cả quý chứa tháng đó và ghi rõ không phải số của tháng.
Câu hỏi có nhắc thời gian mà không hiểu được (`tháng 13`, `2 tháng trước`, `quý 1 và 2`), hoặc chỉ hỏi
một phần của kỳ (`đầu tháng 12`, `từ tháng 10 đến nay`) thì trợ lý hỏi lại.
Hỏi hạn của một kỳ (`hạn nộp thuế quý 4`) thì chọn theo kỳ kê khai; hỏi hạn rơi vào một khoảng (`tháng 11 có hạn nào`) thì lọc theo ngày đến hạn.

## Backend cần cung cấp (chỉ đọc)

Tên trường theo `api/openapi.yaml`. Trường bắt buộc bị thiếu hoặc sai kiểu thì trả 503, không coi là 0.
Đổi tên trường ở các hàm `_map_*` trong `app/services/backend_client.py`.

| Endpoint | Trường dùng |
|---|---|
| `GET /reports/daily-profit?date` | `revenue_vnd`, `expense_vnd`. Gọi từng ngày rồi cộng lại, tối đa 92 ngày một câu hỏi |
| `GET /reports/top-products?from&to&limit` | `items[].name`, `qty`, `revenue_vnd` |
| `GET /reports/cashflow?from&to` | `items[].inflow_vnd`, `outflow_vnd`; có thì dùng: `cash_inflow_vnd`, `cash_outflow_vnd`, `bank_inflow_vnd`, `bank_outflow_vnd` |
| `GET /tax/periods?cursor` | `id`, `label`, `start_date`, `end_date`, `status`; có thì dùng: `vat_vnd`, `pit_vnd`, `ytd_revenue_vnd`, `pit_method` (hoặc `method`), `param_set_id`, `param_status`, `official`, `confirmation_status` (`DEMO_CONFIRMED`: đã xác nhận trong sandbox) |
| `GET /tax/params?as_of` | `id`, `version`, `status`, `official`, `annual_threshold_vnd`, `sectors[].code/vat_rate/pit_rate`. Không có các trường này thì đọc dạng v2 (`annual_exemption_threshold_vnd`, `industry_groups`) hoặc v1 (`threshold_vnd`, `rates`). Trường có mặt mà `null` là chưa có số, không lấy tên cũ thay thế |
| `GET /reminders` | `id`, `title`, `due_date`, `kind` (TAX_FILING, TAX_PAYMENT…); có thì dùng: `status`, `filing_period`, `period_label`, `official` |
| `GET /tax/demo/reminders` | Chỉ dùng khi `/reminders` trả 404: `id`, `filing_period`, `period_label`, `due_on`, `status`, `official` |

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
└── tests/                         # conftest.py, test_ocr.py, test_assistant.py, test_rag_service.py, test_backend_*.py
```
