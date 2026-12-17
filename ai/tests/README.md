# Tests

Chạy: `pytest -q` (từ thư mục `ai/`). `conftest.py` đặt `AI_DATA_SOURCE=mock` và `AI_TODAY=2026-11-13`
nên kết quả ổn định. Test OCR không cần cài Tesseract (đã giả lập bước đọc chữ).
