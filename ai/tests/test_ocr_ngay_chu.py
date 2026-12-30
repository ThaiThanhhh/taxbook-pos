"""Hóa đơn GTGT ghi ngày bằng chữ: "Ngày 11 tháng 11 năm 2026"."""
import pytest

from app.services.ocr_service import OCRService
from tests.test_ocr import _sharp_quality


@pytest.mark.parametrize("line, iso", [
    ("Ngày 11 tháng 11 năm 2026", "2026-11-11"),
    ("Ngày 5 tháng 9 năm 2026", "2026-09-05"),
    ("NGÀY 05 THÁNG 09 NĂM 2026", "2026-09-05"),
    ("Ngay 11 thang 11 nam 2026", "2026-11-11"),
    ("Ngày (day) 11 tháng (month) 10 năm (year) 2026", "2026-10-11"),
    ("Ngày: 5/9/2026", "2026-09-05"),
    ("2026-11-03", "2026-11-03"),
])
def test_doc_ngay_tren_hoa_don(line, iso):
    assert OCRService.parse_invoice_data(f"CÔNG TY A\n{line}\nTổng cộng: 100.000")["invoice_date_iso"] == iso


def test_uu_tien_ngay_hoa_don_hon_ngay_ky():
    text = "Ngày 11 tháng 11 năm 2026\nTổng cộng: 100.000\nKý ngày: 12/11/2026"
    assert OCRService.parse_invoice_data(text)["invoice_date_iso"] == "2026-11-11"


@pytest.mark.parametrize("line", ["Ngày ... tháng ... năm 2026", "Ngày tháng năm", "Hạn dùng 12 tháng"])
def test_ngay_de_trong_thi_khong_doan(line):
    assert OCRService.parse_invoice_data(f"CÔNG TY A\n{line}\nTổng cộng: 100.000")["invoice_date_iso"] is None


def test_ngay_khong_ton_tai_khong_dien():
    parsed = OCRService.parse_invoice_data("CÔNG TY A\nNgày 31 tháng 2 năm 2026\nTổng cộng: 100.000")
    draft = OCRService.build_expense_draft(parsed, _sharp_quality())["draft"]
    assert draft["amount_vnd"] == 100000
    assert draft["expense_date"] is None
