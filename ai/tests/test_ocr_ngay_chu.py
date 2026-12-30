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


HAN_CHU, HAN_SO = "Ngày 30 tháng 9 năm 2026", "30/9/2026"


@pytest.mark.parametrize("lines", [
    f"Ngày: 5/9/2026\nHạn thanh toán: {HAN_CHU}",  # ca Bảo nêu ở PR #114
    f"Hạn thanh toán: {HAN_CHU}\nNgày: 5/9/2026",
    f"Ngày 5 tháng 9 năm 2026\nHạn thanh toán: {HAN_SO}",
    f"Hạn thanh toán: {HAN_SO}\nNgày 5 tháng 9 năm 2026",
    f"Hạn thanh toán: {HAN_SO}   Ngày lập: 5/9/2026",
    f"Hạn thanh toán:\n{HAN_CHU}\nNgày: 5/9/2026",
    "Hạn thanh toán  Ngày hóa đơn\n30/09/2026  05/09/2026",
    f"Hen thanh toén: {HAN_CHU}\nNgày 5/9/2026",  # OCR đọc sai dấu
    "Due date: 30/09/2026\nInvoice date: 05/09/2026",
    f"Ngày 5/9/2026\nVui lòng thanh toán trước {HAN_SO}",
    "Hạn thanh toán: 30 ngày\nNgày 5 tháng 9 năm 2026",
])
def test_co_ca_ngay_hoa_don_va_han_thanh_toan(lines):
    assert OCRService.parse_invoice_data(f"CÔNG TY A\n{lines}\nTổng cộng: 100.000")["invoice_date_iso"] == "2026-09-05"


@pytest.mark.parametrize("line", [
    "Kỳ cước: từ 01/08/2026 đến 31/08/2026",
    "Theo Nghị định 123/2020/NĐ-CP ngày 19/10/2020",
    "Hợp đồng số 12 ngày 01/03/2026",
    "Hóa đơn thay thế cho hóa đơn số 12 ngày 1/8/2026",
    "Đơn hàng ngày 1/9/2026",
])
def test_ngay_khac_dung_truoc_khong_bi_lay_nham(line):
    assert OCRService.parse_invoice_data(f"{line}\nNgày 5/9/2026\nTổng cộng: 100.000")["invoice_date_iso"] == "2026-09-05"


@pytest.mark.parametrize("line", ["Đà Nẵng, ngày 5 tháng 9 năm 2026", "HÓA ĐƠN THAY THẾ\nNgày 5 tháng 9 năm 2026"])
def test_chu_dung_truoc_khong_lam_mat_ngay_hoa_don(line):
    assert OCRService.parse_invoice_data(f"{line}\nTổng cộng: 100.000")["invoice_date_iso"] == "2026-09-05"


@pytest.mark.parametrize("han", [HAN_CHU, HAN_SO])
def test_chi_co_han_thanh_toan_thi_de_trong_va_nhac_nhap(han):
    parsed = OCRService.parse_invoice_data(f"CÔNG TY A\nHạn thanh toán: {han}\nTổng cộng: 100.000")
    result = OCRService.build_expense_draft(parsed, _sharp_quality())
    assert result["draft"]["expense_date"] is None
    assert "expense_date" in {w["field"] for w in result["warnings"]}
