import cv2
import pytest
import numpy as np
from unittest.mock import patch
from fastapi.testclient import TestClient
from app.main import app
from app.services.ocr_service import OCRService, OcrEngineError

client = TestClient(app)

def test_read_root():
    response = client.get("/")
    assert response.status_code == 200
    assert response.json()["status"] == "active"


def test_health_check():
    response = client.get("/healthcheck")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_upload_invalid_file_type_returns_422():
    files = {"file": ("test.txt", b"dummy content", "text/plain")}
    response = client.post("/ai/expense-ocr", files=files)
    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "VALIDATION_FAILED"
    assert body["error"]["details"][0]["field"] == "image"


def test_upload_empty_file_returns_422():
    files = {"file": ("empty.jpg", b"", "image/jpeg")}
    response = client.post("/ai/expense-ocr", files=files)
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "VALIDATION_FAILED"


def test_upload_too_large_returns_422(monkeypatch):
    monkeypatch.setenv("OCR_MAX_BYTES", "10")
    files = {"file": ("big.jpg", b"x" * 11, "image/jpeg")}
    response = client.post("/ai/expense-ocr", files=files)
    assert response.status_code == 422


def test_upload_corrupted_image_returns_422():
    files = {"file": ("bad.png", b"not_an_image", "image/png")}
    response = client.post("/ai/expense-ocr", files=files)
    assert response.status_code == 422


def test_ocr_engine_failure_returns_provider_unavailable():
    with patch.object(OCRService, "process_invoice", side_effect=OcrEngineError("tesseract missing")):
        files = {"file": ("invoice.jpg", b"fake", "image/jpeg")}
        response = client.post("/ai/expense-ocr", files=files)
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


def _sharp_quality():
    return {"is_sharp": True, "blur_score": 500.0, "warning": None}


def _sharp_image_bytes():
    img = np.full((300, 600, 3), 255, dtype=np.uint8)
    cv2.putText(img, "HOA DON", (20, 150), cv2.FONT_HERSHEY_SIMPLEX, 2, (0, 0, 0), 3)
    return cv2.imencode(".png", img)[1].tobytes()


def test_upload_valid_image_returns_draft_needing_confirmation():
    text = """CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Số hóa đơn: 0004589
    Ngày xuất: 11/11/2026
    Tổng cộng tiền thanh toán: 2.500.000 VNĐ"""
    with patch.object(OCRService, "extract_raw_text", return_value=text):
        files = {"file": ("invoice.png", _sharp_image_bytes(), "image/png")}
        response = client.post("/ai/expense-ocr", files=files)
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "DRAFT"
    assert data["read_status"] == "READ_OK"
    assert data["need_user_confirmation"] is True
    assert data["draft"]["amount_vnd"] == 2500000
    assert data["draft"]["date"] == "2026-11-11"
    assert data["draft"]["vendor"] == "CÔNG TY CỔ PHẦN ZENTECH"
    assert data["draft"]["supplier_tax_code"] == "0312345678"

def test_draft_always_needs_confirmation_even_when_fully_read():
    parsed = OCRService.parse_invoice_data(
        "CÔNG TY A\nMST: 0312345678\nSố hóa đơn: 0001234\nNgày 01/11/2026\nTổng cộng: 100.000")
    result = OCRService.build_expense_draft(parsed, _sharp_quality())
    assert result["need_user_confirmation"] is True


def test_blurry_image_leaves_fields_empty():
    """UC-10: ảnh mờ → để trống các ô, nhắc chụp lại hoặc nhập tay, không điền số đoán."""
    blurry = cv2.imencode(".jpg", np.full((200, 200, 3), 128, dtype=np.uint8))[1].tobytes()
    with patch.object(OCRService, "extract_raw_text", return_value="CÔNG TY ABC\nMST: 0312345678\nTổng cộng: 500.000"):
        result = OCRService.process_invoice(blurry)
    assert result["status"] == "UNREADABLE"
    assert all(v is None for v in result["draft"].values())
    assert result["warnings"][0]["code"] == "IMAGE_UNREADABLE"


def test_missing_fields_are_null_with_warnings():
    parsed = OCRService.parse_invoice_data("CÔNG TY A\nMST: 0312345678")
    result = OCRService.build_expense_draft(parsed, _sharp_quality())
    assert result["status"] == "PARTIAL"
    assert result["draft"]["amount_vnd"] is None
    assert {w["field"] for w in result["warnings"] if w["code"] == "FIELD_NOT_READ"} == {"amount_vnd", "expense_date"}


def test_future_date_not_filled():
    parsed = OCRService.parse_invoice_data("CÔNG TY A\nNgày 20/12/2026\nTổng cộng: 100.000")
    result = OCRService.build_expense_draft(parsed, _sharp_quality())
    assert result["draft"]["expense_date"] is None
    assert any(w["code"] == "DATE_IN_FUTURE" for w in result["warnings"])


def test_cash_expense_over_5m_warns():
    parsed = OCRService.parse_invoice_data(
        "CÔNG TY A\nNgày 10/11/2026\nHình thức thanh toán: Tiền mặt\nTổng cộng: 6.000.000")
    result = OCRService.build_expense_draft(parsed, _sharp_quality())
    assert result["draft"]["payment_method_hint"] == "CASH"
    assert any(w["code"] == "CASH_OVER_LIMIT" for w in result["warnings"])


def test_vat_mismatch_flags_amount_check():
    parsed = OCRService.parse_invoice_data(
        "CÔNG TY A\nNgày 10/11/2026\nThuế suất GTGT: 10%\nTiền thuế GTGT: 500.000\nTổng cộng tiền thanh toán: 2.500.000")
    result = OCRService.build_expense_draft(parsed, _sharp_quality())
    assert result["status"] == "PARTIAL"
    assert any(w["code"] == "AMOUNT_CHECK" for w in result["warnings"])


def test_parse_without_diacritics():
    """OCR hay mất dấu: vẫn đọc được các trường chính."""
    text = "CONG TY TNHH AN PHU\nSo hoa don: 0004589\nNgay 11/11/2026\nTong cong tien thanh toan: 6.500.000 VND"
    result = OCRService.parse_invoice_data(text)
    assert result["vendor_name"] == "CONG TY TNHH AN PHU"
    assert result["invoice_number"] == "0004589"
    assert result["total_amount"] == 6500000.0


def test_total_does_not_read_column_header_as_amount():
    text = """
    CÔNG TY TNHH AN PHÚ
    Thành tiền
    1
    VND
    Tổng cộng tiền thanh toán: 2.500.000 VND
    """
    result = OCRService.parse_invoice_data(text)
    assert result["total_amount"] == 2500000.0


def test_fuzzy_labels_match_tesseract_diacritic_errors():
    text = """
    CONG TY TNHH AN PHU
    S6 hoa don: 0004589
    Teng ceng tien thanh toan: 6.500.000 VND
    """
    result = OCRService.parse_invoice_data(text)
    assert result["invoice_number"] == "0004589"
    assert result["total_amount"] == 6500000.0


def test_tnhh_not_read_as_bank_name():
    text = """
    CÔNG TY TNHH AN PHÚ
    MST: 0312345678
    Ngày 11/11/2026
    Tổng cộng: 1.000.000
    """
    result = OCRService.parse_invoice_data(text)
    assert result["bank_name"] is None


def test_parse_invoice_data_success():
    """Unit test kiểm tra bóc tách Regex thành công đủ thông tin"""
    mock_text = """
    HÓA ĐƠN GIÁ TRỊ GIA TĂNG
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Số hóa đơn: 0004589
    Ngày xuất: 11/11/2026
    Thuế suất GTGT: 10%
    Tiền thuế GTGT: 227.272 VNĐ
    Tổng cộng tiền thanh toán: 2.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["vendor_name"] == "CÔNG TY CỔ PHẦN ZENTECH"
    assert result["tax_code"] == "0312345678"
    assert result["invoice_number"] == "0004589"
    assert result["invoice_date"] == "11/11/2026"
    assert result["vat_rate"] == 10
    assert result["vat_amount"] == 227272.0
    assert result["total_amount"] == 2500000.0
    assert result["need_user_confirmation"] is False

def test_parse_invoice_data_with_branch_tax_code():
    """Unit test kiểm tra bóc tách Mã số thuế chi nhánh (13 số)"""
    mock_text = """
    CÔNG TY TNHH SOFTWARE ZEN
    MST: 0109876543-123
    Ngày xuất: 07/11/2026
    Tổng tiền thanh toán: 2.200.000
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["tax_code"] == "0109876543-123"
    assert result["invoice_date"] == "07/11/2026"
    assert result["total_amount"] == 2200000.0
    assert result["need_user_confirmation"] is False

def test_parse_invoice_data_missing_fields():
    """Unit test kiểm tra trường hợp thiếu thông tin hóa đơn"""
    mock_text = "Hóa đơn không rõ nội dung"
    result = OCRService.parse_invoice_data(mock_text)
    assert result["tax_code"] is None
    assert result["total_amount"] is None
    assert result["need_user_confirmation"] is True

def test_preprocess_image_upscaling():
    """Unit test kiểm tra hàm tiền xử lý ảnh tự động upscale ảnh nhỏ lên >= 1000px"""
    # Tạo ảnh trắng kích thước nhỏ 400x200
    dummy_img = np.ones((200, 400, 3), dtype=np.uint8) * 255
    _, encoded_img = cv2.imencode('.jpg', dummy_img)
    
    processed = OCRService.preprocess_image(encoded_img.tobytes())
    assert processed.shape[1] == 1000
    assert len(processed.shape) == 2  # Đã chuyển sang ảnh nhị phân 2 chiều

def test_preprocess_corrupted_image():
    """Unit test kiểm tra ném lỗi ValueError khi file ảnh bị hỏng"""
    with pytest.raises(ValueError, match="Không thể đọc định dạng ảnh đầu vào"):
        OCRService.preprocess_image(b"not_an_image_content")

def test_parse_invoice_vat_mismatch():
    """Unit test kiểm tra cảnh báo khi tiền thuế VAT không khớp với tổng thanh toán"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Ngày xuất: 15/11/2026
    Thuế suất GTGT: 10%
    Tiền thuế GTGT: 500.000 VNĐ
    Tổng cộng tiền thanh toán: 2.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["is_vat_valid"] is False
    assert result["need_user_confirmation"] is True

def test_parse_invoice_does_not_guess_totals():
    """AI chỉ điền số đọc được: không tự tính tổng tiền/tiền thuế từ tiền trước thuế."""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Ngày xuất: 18/11/2026
    Cộng tiền hàng: 2.000.000 VNĐ
    Thuế suất GTGT: 8%
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["subtotal_amount"] == 2000000.0
    assert result["vat_amount"] is None
    assert result["total_amount"] is None
    assert result["need_user_confirmation"] is True

def test_parse_invoice_date_iso_normalization():
    """Unit test kiểm tra chuẩn hóa ngày hóa đơn sang định dạng ISO YYYY-MM-DD"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Ngày xuất: 5/9/2026
    Tổng cộng tiền thanh toán: 1.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["invoice_date"] == "5/9/2026"
    assert result["invoice_date_iso"] == "2026-09-05"

def test_parse_invoice_serial_extraction():
    """Unit test kiểm tra bóc tách ký hiệu hóa đơn điện tử"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Ký hiệu: 1C26TAA
    Số hóa đơn: 0009999
    Ngày xuất: 20/11/2026
    Tổng cộng tiền thanh toán: 3.300.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["invoice_serial"] == "1C26TAA"
    assert result["invoice_number"] == "0009999"

def test_parse_invoice_lookup_info():
    """Unit test kiểm tra bóc tách mã tra cứu và đường dẫn tra cứu hóa đơn điện tử"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Ký hiệu: 1C26TAA
    Số hóa đơn: 0009999
    Ngày xuất: 21/11/2026
    Tra cứu hóa đơn tại: https://vinvoice.viettel.vn/utilities/invoice-search
    Mã tra cứu: ZT2026VN8899
    Tổng cộng tiền thanh toán: 3.300.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["lookup_code"] == "ZT2026VN8899"
    assert result["lookup_url"] == "https://vinvoice.viettel.vn/utilities/invoice-search"

def test_parse_invoice_payment_and_bank_info():
    """Unit test kiểm tra bóc tách hình thức thanh toán và số tài khoản ngân hàng"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Số tài khoản: 19036888999012
    Hình thức thanh toán: TM/CK
    Ngày xuất: 22/11/2026
    Tổng cộng tiền thanh toán: 4.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["payment_method"] == "TM/CK"
    assert result["bank_account"] == "19036888999012"

def test_parse_invoice_bank_name_extraction():
    """Unit test kiểm tra bóc tách tên ngân hàng thụ hưởng trên hóa đơn"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Số tài khoản: 19036888999012
    Ngân hàng: Ngân hàng TMCP Kỹ Thương Việt Nam (Techcombank)
    Ngày xuất: 23/11/2026
    Tổng cộng tiền thanh toán: 5.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["bank_account"] == "19036888999012"
    assert result["bank_name"] == "Ngân hàng TMCP Kỹ Thương Việt Nam (Techcombank)"

def test_parse_invoice_vendor_contact_info():
    """Unit test kiểm tra bóc tách địa chỉ và số điện thoại nhà cung cấp"""
    mock_text = """
    CÔNG TY CỔ PHẦN GIẢI PHÁP CÔNG NGHỆ ZEN
    Mã số thuế: 0312345678
    Địa chỉ: Quận 12, Thành phố Hồ Chí Minh
    Điện thoại: 028.3899.7788
    Ngày xuất: 24/11/2026
    Tổng cộng tiền thanh toán: 6.600.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["vendor_address"] == "Quận 12, Thành phố Hồ Chí Minh"
    assert result["vendor_phone"] == "02838997788"

def test_parse_invoice_buyer_info():
    """Unit test kiểm tra bóc tách tên và mã số thuế đơn vị mua hàng"""
    mock_text = """
    CÔNG TY CỔ PHẦN GIẢI PHÁP CÔNG NGHỆ ZEN
    Mã số thuế: 0312345678
    Đơn vị mua hàng: CÔNG TY TNHH THƯƠNG MẠI DỊCH VỤ ABC
    MST người mua: 0319998888
    Ngày xuất: 25/11/2026
    Tổng cộng tiền thanh toán: 7.700.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["tax_code"] == "0312345678"
    assert result["buyer_name"] == "CÔNG TY TNHH THƯƠNG MẠI DỊCH VỤ ABC"
    assert result["buyer_tax_code"] == "0319998888"

def test_parse_invoice_currency_and_amount_in_words():
    """Unit test kiểm tra bóc tách đơn vị tiền tệ và số tiền viết bằng chữ"""
    mock_text = """
    CÔNG TY CỔ PHẦN GIẢI PHÁP CÔNG NGHỆ ZEN
    Mã số thuế: 0312345678
    Ngày xuất: 26/11/2026
    Tổng cộng tiền thanh toán: 8.800.000 VNĐ
    Số tiền viết bằng chữ: Tám triệu tám trăm nghìn đồng chẵn./.
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["currency"] == "VND"
    assert result["amount_in_words"] == "Tám triệu tám trăm nghìn đồng chẵn./."

def test_parse_invoice_tax_authority_code():
    """Unit test kiểm tra bóc tách mã của cơ quan thuế (34 ký tự)"""
    mock_text = """
    CÔNG TY CỔ PHẦN GIẢI PHÁP CÔNG NGHỆ ZEN
    Mã số thuế: 0312345678
    Mã của cơ quan thuế: 001B8F9A2C4E6D80123456789ABCDEF012
    Ngày xuất: 27/11/2026
    Tổng cộng tiền thanh toán: 9.900.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["tax_authority_code"] == "001B8F9A2C4E6D80123456789ABCDEF012"

def test_parse_invoice_line_items_extraction():
    """Unit test kiểm tra bóc tách danh sách chi tiết hàng hóa/dịch vụ"""
    mock_text = """
    CÔNG TY CỔ PHẦN GIẢI PHÁP CÔNG NGHỆ ZEN
    Mã số thuế: 0312345678
    Ngày xuất: 28/11/2026
    1 Phần mềm kế toán TaxBook POS 2 1.500.000 3.000.000
    2 Dịch vụ triển khai hệ thống 1 500.000 500.000
    Tổng cộng tiền thanh toán: 3.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert len(result["items"]) == 2
    assert result["items"][0] == {
        "name": "Phần mềm kế toán TaxBook POS",
        "quantity": 2.0,
        "unit_price": 1500000.0,
        "line_total": 3000000.0,
    }
    assert result["items"][1]["name"] == "Dịch vụ triển khai hệ thống"
    assert result["items"][1]["line_total"] == 500000.0

def test_check_image_quality_blurry():
    """Unit test kiểm tra cảnh báo khi ảnh đầu vào bị mờ (blur_score < 60)"""
    blurry_img = np.full((200, 200), 128, dtype=np.uint8)
    _, encoded_img = cv2.imencode('.jpg', blurry_img)

    quality = OCRService.check_image_quality(encoded_img.tobytes())
    assert quality["is_sharp"] is False
    assert quality["blur_score"] < 60.0
    assert quality["warning"] is not None

def test_parse_invoice_confidence_score():
    """Unit test kiểm tra tính điểm tin cậy confidence_score dựa trên 5 trường cốt lõi"""
    mock_text = """
    CÔNG TY CỔ PHẦN ZENTECH
    Mã số thuế: 0312345678
    Số hóa đơn: 0004589
    Ngày xuất: 29/11/2026
    Tổng cộng tiền thanh toán: 1.500.000 VNĐ
    """
    result = OCRService.parse_invoice_data(mock_text)
    assert result["confidence_score"] == 1.0
    
MAU_HOA_DON = [
    ("hoa_don_gtgt_8", "CÔNG TY TNHH A\nCộng tiền hàng: 6.000.000\nTiền thuế GTGT: 480.000\n"
                       "Tổng cộng tiền thanh toán: 6.480.000 VNĐ", 6480000),
    ("ban_le_may_tinh_tien", "HỘ KINH DOANH TẠP HÓA B\nTổng số lượng: 17\nTỔNG: 125.000\n"
                             "Khách đưa: 200.000\nTiền thối: 75.000", 125000),
    ("gtgt_10_chuyen_khoan", "CÔNG TY CỔ PHẦN C\nCộng tiền hàng: 2.000.000\nTiền thuế GTGT: 200.000\n"
                             "Tổng cộng tiền thanh toán: 2.200.000", 2200000),
    ("tm_ck_khong_vat", "CÔNG TY TNHH D\nHình thức thanh toán: TM/CK\nTổng tiền thanh toán: 1.350.000", 1350000),
    ("phieu_quan_an", "HỘ KINH DOANH E\nTạm tính: 360.000\nGiảm giá: 15.000\nKhách phải trả: 345.000", 345000),
]


@pytest.mark.parametrize("ten,text,tong", MAU_HOA_DON, ids=[m[0] for m in MAU_HOA_DON])
def test_doc_dung_tong_tien_5_mau(ten, text, tong):
    assert OCRService.parse_invoice_data(text)["total_amount"] == tong


@pytest.mark.parametrize("ten,text,tong", MAU_HOA_DON, ids=[m[0] for m in MAU_HOA_DON])
def test_doc_dung_tong_tien_khi_mat_dau(ten, text, tong):
    """Tesseract hay đọc mất dấu: kết quả vẫn phải đúng."""
    from app.services.ocr_service import _fold
    assert OCRService.parse_invoice_data(_fold(text))["total_amount"] == tong


def test_so_tien_la_so_nguyen():
    r = OCRService.parse_invoice_data(
        "CÔNG TY A\n1 Gạo 2 3.000 6.000\nCộng tiền hàng: 6.000\nTiền thuế GTGT: 480\nTổng cộng: 6.480")
    for k in ("total_amount", "subtotal_amount", "vat_amount"):
        assert type(r[k]) is int, k
    item = r["items"][0]
    assert type(item["unit_price"]) is int and type(item["line_total"]) is int
    assert type(item["quantity"]) is int