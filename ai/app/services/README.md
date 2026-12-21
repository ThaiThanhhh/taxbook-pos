# Services

- `ocr_service.py`: kiểm tra độ nét, tiền xử lý OpenCV, Tesseract, bóc tách trường (không phân biệt dấu), dựng bản nháp chi phí
- `assistant_service.py`: nhận diện ý định + khoảng thời gian, trả lời chỉ từ số backend trả về, kèm nguồn
- `backend_client.py`: đọc số liệu qua API chỉ đọc của backend (chuyển tiếp token), hoặc dữ liệu mô phỏng khi `AI_DATA_SOURCE=mock`
- `rag_service.py`: tra cứu kho quy định `data/tax_laws_2026.json` (TF-IDF đơn giản, không cần vector store)
