"""Các câu tự nhiên trước đây AI trả lời lệch: quy định theo mức doanh thu, khái niệm thuế, "7 ngày qua", cách ghi chi phí."""
import json
from pathlib import Path

import pytest

from app.services.assistant_service import LedgerAssistantService, _levels, detect_intent
from tests.test_backend_review_97 import Q4, SANDBOX_PARAMS, ask, fake_backend

TY = 1_000_000_000
MIEN = "Hộ có doanh thu năm từ 1.000.000.000 ₫ trở xuống không phải nộp thuế GTGT và TNCN."
NOP = "Hộ có doanh thu năm trên 1.000.000.000 ₫ phải nộp thuế GTGT và TNCN."
B1, B2, B3 = "15% lợi nhuận", "17% lợi nhuận", "20% lợi nhuận"


def hoi(monkeypatch, question, ytd=1_200_000_000, params=SANDBOX_PARAMS):
    monkeypatch.setenv("AI_TODAY", "2026-12-31")
    fake_backend(monkeypatch, {"/tax/periods": {"items": [{**Q4, "ytd_revenue_vnd": ytd}], "next_cursor": None},
                               "/tax/params": params, "/reports/daily-profit": {"revenue_vnd": 500000, "expense_vnd": 350000}})
    return ask(question).json()


@pytest.mark.parametrize("question, co, khong", [
    ("Doanh thu trên 1 tỷ đóng thuế gì?", (NOP, B1, B2, B3), (MIEN,)),
    ("doanh thu tren 1 ty dong thue gi", (NOP, B1, B2, B3), (MIEN,)),
    ("Vượt 1 tỷ thì sao", (NOP, B1, B2, B3), (MIEN,)),
    ("Vượt ngưỡng thì phải đóng thuế gì?", (NOP, B1, B2, B3), (MIEN,)),
    ("Doanh thu từ 1 đến 3 tỷ đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1-3 tỷ thì nộp thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1,5 tỷ nộp thuế thế nào?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 3 tỷ đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1 tỷ 2 đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1 tỷ 200 đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1 tỷ 200 triệu đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1 tỷ 50 triệu đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 3 tỷ 5 đóng thuế gì?", (NOP, B2), (MIEN, B1, B3)),
    ("Doanh thu 1.200.000.000 đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 3.500.000.000 đồng đóng thuế gì?", (NOP, B2), (MIEN, B1, B3)),
    ("Doanh thu 1 tỷ 200 triệu năm nay đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1 tỷ 2 năm nay đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu 1 tỷ 2 năm 2026 đóng thuế gì?", (NOP, B1), (MIEN, B2, B3)),
    ("Doanh thu trên 3 tỷ đóng thuế gì?", (NOP, B2, B3), (MIEN, B1)),
    ("Doanh thu trên 50 tỷ đóng thuế gì?", (NOP, B3), (MIEN, B1, B2)),
    ("Doanh thu dưới 3 tỷ đóng thuế gì?", (MIEN, NOP, B1), (B2, B3)),
    ("Doanh thu 1 tỷ có phải đóng thuế không?", (MIEN,), (NOP, B1)),
    ("Doanh thu dưới 500 triệu đóng thuế gì?", (MIEN,), (NOP, B1)),
    ("Doanh thu bao nhiêu thì phải nộp thuế?", (MIEN, NOP, B1, B2, B3), ()),
    ("Tôi có được miễn thuế không?", (MIEN, NOP), ()),
    ("Hộ nhỏ có phải nộp thuế không?", (MIEN, NOP), ()),
])
def test_quy_tac_theo_muc_doanh_thu(monkeypatch, question, co, khong):
    body = hoi(monkeypatch, question)
    answer = body["answer"]
    assert body["intent"] == "TAX_THRESHOLD" and "DRAFT_UNVERIFIED" in answer
    assert all(x in answer for x in co) and not any(x in answer for x in khong)
    assert "Hộ của bạn: doanh thu từ đầu năm 1.200.000.000 ₫" in answer and "404" not in answer


def test_cau_gia_dinh_neu_quy_tac_nhung_khong_tinh_so(monkeypatch):
    body = hoi(monkeypatch, "Nếu doanh thu 2 tỷ thì nộp bao nhiêu thuế?")
    assert body["intent"] == "TAX_WHAT_IF" and NOP in body["answer"] and B1 in body["answer"]
    assert "không tự tính thuế cho số giả định" in body["answer"]


def test_nguong_khac_thi_khong_noi_theo_bang_muc_cu(monkeypatch):
    answer = hoi(monkeypatch, "Doanh thu trên 1 tỷ đóng thuế gì?", params={**SANDBOX_PARAMS, "annual_threshold_vnd": 500_000_000})["answer"]
    assert "trên 500.000.000 ₫ phải nộp" in answer and "lợi nhuận" not in answer


def test_hoi_so_thue_cua_ky_van_tra_so_thue(monkeypatch):
    for question in ("Thuế quý này có trên 5 triệu không?", "Quý này tôi có phải nộp thuế không?", "Quý này tôi nộp bao nhiêu thuế?"):
        assert hoi(monkeypatch, question)["intent"] == "TAX_AMOUNT", question
    assert NOP not in hoi(monkeypatch, "Tôi đã vượt ngưỡng chưa?")["answer"]


@pytest.mark.parametrize("question, levels", [
    ("trên 1 tỷ", [TY]), ("1 tỷ rưỡi", [TY * 3 // 2]), ("1,5 tỷ", [TY * 3 // 2]), ("1.500 triệu", [TY * 3 // 2]),
    ("từ 1 đến 3 tỷ", [TY, 3 * TY]), ("500 triệu", [TY // 2]), ("ba tỷ", [3 * TY]),
    ("1 tỷ 2", [1_200_000_000]), ("1 tỷ 200", [1_200_000_000]), ("1 tỷ 200 triệu", [1_200_000_000]), ("1 tỷ 50 triệu", [1_050_000_000]),
    ("3 tỷ 5", [3_500_000_000]), ("1tỷ2", [1_200_000_000]), ("1 tỷ hai trăm triệu", [1_200_000_000]), ("một tỷ hai", [1_200_000_000]),
    ("từ 1 tỷ 2 đến 3 tỷ 5", [1_200_000_000, 3_500_000_000]), ("từ 1 đến 3 tỷ 5", [TY, 3_500_000_000]),
    ("1.200.000.000", [1_200_000_000]), ("1,200,000,000 đ", [1_200_000_000]), ("1200000000", [1_200_000_000]), ("1.000.000.001", [TY + 1]),
    ("1 tỷ 2 tháng nay", [TY]), ("1 tỷ năm nay", [TY]), ("1 tỷ 3 tỷ", [TY, 3 * TY]), ("1 tỷ quý 4", [TY]), ("0912345678", []),
    ("1 tỷ 200 triệu năm nay", [1_200_000_000]), ("1 tỷ 2 năm nay", [1_200_000_000]), ("1 ty 2 nam 2026", [1_200_000_000]),
    ("1 tỷ 2 tháng này", [1_200_000_000]), ("1 tỷ 50 triệu quý 4", [1_050_000_000]), ("1 tỷ năm nay 200 khách", [TY]), ("năm 2026", []),
    ("tỷ lệ 5 %", []), ("5 tỷ lệ", [])])
def test_doc_muc_tien(question, levels):
    assert _levels(question) == levels


def test_bang_muc_khop_bo_tham_so_cua_nhom():
    """Bảng mức của AI là bản chép. File gốc đổi thì test này báo để sửa theo."""
    root = Path(__file__).resolve().parents[2] / "config/tax/fixtures/tax-params.2026.3-draft.fixture.json"
    if not root.exists():
        pytest.skip("chạy ngoài repo, không có file gốc")
    goc, bang = json.loads(root.read_text(encoding="utf-8")), LedgerAssistantService.brackets()
    assert (bang["version"], bang["status"], bang["threshold_vnd"]) == (goc["version"], goc["status"], goc["annual_exemption_threshold_vnd"])
    phai_nop = [b for b in goc["brackets"] if b["pit_formula"]["method"] != "NONE"]
    assert [(b["code"], b["above_vnd"], b["up_to_vnd"]) for b in bang["brackets"]] == \
           [(b["code"], b["revenue_min_vnd"], b["revenue_max_vnd"]) for b in phai_nop]
    for ban, b in zip(bang["brackets"], phai_nop):
        rate = b["pit_formula"].get("rate") or b["pit_formula"]["profit_rate"]
        assert f"{rate * 100:g}% lợi nhuận" in ban["pit"]
    assert [b["filing_period"] for b in goc["brackets"]] == ["YEARLY_BY_31_JAN", "QUARTERLY", "QUARTERLY", "MONTHLY_BY_20TH"]


@pytest.mark.parametrize("question, dau", [
    ("Thuế GTGT là gì?", "GTGT là viết tắt của giá trị gia tăng"), ("tncn la gi", "TNCN là viết tắt của thu nhập cá nhân"),
    ("Thuế tạm tính là gì?", "Thuế tạm tính là"), ("Kê khai thuế thế nào?", "Kê khai thuế là"), ("Thuế môn bài là gì?", "Từ ngày 01/01/2026"),
    ("Nên chọn tính theo tỷ lệ hay theo thu nhập?", "Với mức doanh thu từ ngưỡng đến 3 tỷ"),
    ("Hóa đơn điện tử có bắt buộc không?", "Khi doanh thu năm đạt 80% ngưỡng"),
])
def test_cau_hoi_khai_niem(monkeypatch, question, dau):
    body = hoi(monkeypatch, question)
    assert body["intent"] == "REGULATION" and body["answer"].startswith(dau) and "DRAFT_UNVERIFIED" in body["answer"]


def test_hoi_ca_gtgt_va_tncn(monkeypatch):
    answer = hoi(monkeypatch, "GTGT và TNCN là gì?")["answer"]
    assert "giá trị gia tăng" in answer and "thu nhập cá nhân" in answer


def test_quen_nop_thue_thi_khong_doan_muc_phat(monkeypatch):
    for question in ("Tôi quên nộp thuế thì sao?", "Nộp thuế muộn có bị phạt không?"):
        assert "không đoán" in hoi(monkeypatch, question)["answer"], question
    assert detect_intent("Nộp thuế chậm nhất ngày nào?") == "TAX_DEADLINE"
    assert detect_intent("Tôi muốn nộp thuế quý này bao nhiêu?") == "TAX_AMOUNT"
    assert detect_intent("Thuế suất GTGT là gì?") == "TAX_RATES"


@pytest.mark.parametrize("question, label, amount", [
    ("Doanh thu 7 ngày qua", "7 ngày qua (25/12/2026–31/12/2026)", "3.500.000 ₫"),
    ("Lãi 7 ngày gần đây", "7 ngày qua (25/12/2026–31/12/2026)", "1.050.000 ₫"),
    ("doanh thu 30 ngay qua", "30 ngày qua (02/12/2026–31/12/2026)", "15.000.000 ₫"),
])
def test_n_ngay_qua(monkeypatch, question, label, amount):
    answer = hoi(monkeypatch, question)["answer"]
    assert answer.startswith(label) and amount in answer


def test_doanh_thu_nam_nay_lay_tu_ky_thue(monkeypatch):
    answer = hoi(monkeypatch, "Doanh thu năm nay bao nhiêu?")["answer"]
    assert "1.200.000.000 ₫" in answer and "DRAFT_UNVERIFIED" in answer
    assert "quá dài" in hoi(monkeypatch, "Doanh thu năm nay bao nhiêu?", ytd=None)["answer"]
    assert "quá dài" in hoi(monkeypatch, "Chi phí năm nay bao nhiêu?")["answer"]


def test_mon_ban_e_khong_tra_mon_ban_chay(monkeypatch):
    for question in ("Món nào bán ế nhất?", "Món nào bán ít nhất?"):
        assert "chưa có món bán ế" in hoi(monkeypatch, question)["answer"], question
    assert detect_intent("Hôm nay ế quá, lãi bao nhiêu?") == "PROFIT"
    assert detect_intent("Hôm nay không bán được gì, doanh thu bao nhiêu?") == "REVENUE_EXPENSE"


@pytest.mark.parametrize("question, dau", [
    ("Cách quét hóa đơn", "Để ghi chi phí từ hóa đơn"), ("Cách nhập chi phí", "Để ghi chi phí từ hóa đơn"),
    ("cảm ơn", "Không có gì"), ("bạn là ai", "Mình là trợ lý")])
def test_tro_giup(monkeypatch, question, dau):
    body = hoi(monkeypatch, question)
    assert body["intent"] == "HELP" and body["answer"].startswith(dau)
