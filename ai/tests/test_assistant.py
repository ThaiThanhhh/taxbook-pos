from datetime import date

import httpx
import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.services.assistant_service import detect_intent, parse_scope

client = TestClient(app)
TODAY = date(2026, 11, 13)


def ask(question, **extra):
    res = client.post("/ai/ask", json={"question": question, **extra})
    assert res.status_code == 200, res.text
    return res.json()


# ---- số liệu bán hàng: đúng số trong sổ, kèm nguồn mở được màn -------------
def test_today_profit_matches_ledger_and_has_sources():
    data = ask("Hôm nay lãi bao nhiêu?")
    assert data["intent"] == "PROFIT"
    assert data["status"] == "ANSWERED"
    assert "lãi 1.500.000 ₫" in data["answer"]
    assert "doanh thu 3.000.000 ₫" in data["answer"]
    screens = [s["screen"] for s in data["sources"]]
    assert screens == ["M-60", "M-50"]
    assert data["sources"][0]["params"] == {"from": "2026-11-13", "to": "2026-11-13"}


def test_pending_expenses_are_called_out():
    data = ask("Hôm nay lãi bao nhiêu?")
    assert "Chờ xác nhận" in data["answer"]


def test_profit_without_diacritics():
    assert ask("hom nay lai bao nhieu")["intent"] == "PROFIT"


def test_day_without_transactions_says_no_data_not_zero():
    data = ask("Doanh thu ngày 9/11/2026 là bao nhiêu?")
    assert data["status"] == "NO_DATA"
    assert "Chưa có số liệu" in data["answer"]
    assert "0 ₫" not in data["answer"]


def test_future_period_has_no_data():
    data = ask("Tháng 12 lãi bao nhiêu?")
    assert data["status"] == "NO_DATA"


def test_top_products_month():
    data = ask("Món nào bán chạy nhất tháng này?")
    assert data["intent"] == "TOP_PRODUCTS"
    assert data["answer"].count("₫") == 3
    assert data["sources"][0]["screen"] == "M-60"


def test_cashflow_opens_m61():
    data = ask("Dòng tiền tuần này thế nào?")
    assert data["intent"] == "CASHFLOW"
    assert data["sources"][0]["screen"] == "M-61"


def test_period_param_overrides_question():
    data = ask("Lãi bao nhiêu?", period="2026-11-12")
    assert data["period"]["from"] == "2026-11-12"


# ---- thuế: chỉ đọc kết quả backend, gắn nhãn chưa xác minh ----------------
def test_tax_amount_under_threshold_explains_zero():
    data = ask("Thuế tạm tính kỳ này là bao nhiêu?")
    assert data["intent"] == "TAX_AMOUNT"
    assert "0 ₫" in data["answer"] and "chưa vượt ngưỡng 1.000.000.000 ₫" in data["answer"]
    assert data["tax_unverified"] is True
    assert "DRAFT_UNVERIFIED" in data["disclaimer"]
    assert {"M-70", "M-71"} <= {s["screen"] for s in data["sources"]}


def test_tax_amount_specific_confirmed_period():
    data = ask("Thuế tháng 10/2026 bao nhiêu?")
    assert "Tháng 10/2026 (đã chốt)" in data["answer"]


def test_tax_period_missing_is_no_data():
    data = ask("Thuế tháng 3/2026 bao nhiêu?")
    assert data["status"] == "NO_DATA"


def test_threshold_progress_uses_tax_params():
    data = ask("Doanh thu năm nay đã gần ngưỡng chưa?")
    assert data["intent"] == "TAX_THRESHOLD"
    assert "82%" in data["answer"]
    assert "hóa đơn điện tử" in data["answer"]
    assert any(s["type"] == "TAX_PARAMS" for s in data["sources"])


def test_tax_rates_from_params():
    data = ask("Ngành của tôi chịu thuế suất bao nhiêu phần trăm?")
    assert data["intent"] == "TAX_RATES"
    assert "Dịch vụ: GTGT 5%, TNCN 2%" in data["answer"]
    assert "TNCN 0,5%" in data["answer"]


def test_what_if_does_not_invent_tax_number():
    data = ask("Nếu doanh thu 1,5 tỷ thì nộp bao nhiêu thuế?")
    assert data["intent"] == "TAX_WHAT_IF"
    assert "không tự tính thuế" in data["answer"]


def test_deadline_from_reminders():
    data = ask("Khi nào hết hạn nộp thuế?")
    assert data["intent"] == "TAX_DEADLINE"
    assert "20/12/2026 (còn 37 ngày)" in data["answer"]
    assert data["sources"][0]["screen"] == "M-74"


def test_regulation_question_cites_source():
    data = ask("Chi phí trả tiền mặt 6 triệu có được trừ không?")
    assert data["intent"] == "REGULATION"
    assert data["sources"][0]["type"] == "REGULATION"


# ---- phạm vi và an toàn ---------------------------------------------------
def test_out_of_scope_is_refused_politely():
    data = ask("Hôm nay trời mưa không?")
    assert data["status"] == "OUT_OF_SCOPE"
    assert data["sources"] == []


def test_other_household_is_refused():
    data = ask("Quán bên cạnh lãi bao nhiêu?")
    assert data["status"] == "OUT_OF_SCOPE"
    assert "hộ bạn" in data["answer"]


def test_help():
    data = ask("Xin chào trợ lý")
    assert data["status"] == "HELP"
    assert 3 <= len(data["suggested_questions"]) <= 4


def test_mock_data_is_labelled():
    data = ask("Hôm nay lãi bao nhiêu?")
    assert data["is_mock"] is True
    assert "mô phỏng" in data["disclaimer"]


def test_empty_question_422():
    res = client.post("/ai/ask", json={"question": "   "})
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "VALIDATION_FAILED"


def test_bad_period_422():
    res = client.post("/ai/ask", json={"question": "Lãi bao nhiêu", "period": "2026-13"})
    assert res.status_code == 422


def test_household_id_from_client_is_ignored():
    res = client.post("/ai/ask", json={"question": "Lãi hôm nay?", "household_id": "HKD_KHAC"})
    assert res.status_code == 200
    assert "household_id" not in res.json()


def test_suggestions_3_to_4():
    res = client.get("/ai/suggestions")
    assert res.status_code == 200
    assert 3 <= len(res.json()["suggestions"]) <= 4


# ---- chế độ backend thật --------------------------------------------------
def test_backend_mode_requires_token(monkeypatch):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")
    res = client.post("/ai/ask", json={"question": "Hôm nay lãi bao nhiêu?"})
    assert res.status_code == 401
    assert res.json()["error"]["code"] == "UNAUTHENTICATED"


def test_backend_unreachable_is_provider_unavailable(monkeypatch):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")

    async def boom(*a, **k):
        raise httpx.ConnectError("down")

    monkeypatch.setattr(httpx.AsyncClient, "get", boom)
    res = client.post("/ai/ask", json={"question": "Hôm nay lãi bao nhiêu?"},
                      headers={"Authorization": "Bearer t"})
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


def test_backend_forbidden_is_passed_through(monkeypatch):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")
    seen = {}

    async def fake_get(self, url, params=None, headers=None, timeout=None):
        seen["auth"] = headers.get("Authorization")
        return httpx.Response(403, json={"code": "FORBIDDEN"})

    monkeypatch.setattr(httpx.AsyncClient, "get", fake_get)
    res = client.post("/ai/ask", json={"question": "Hôm nay lãi bao nhiêu?"},
                      headers={"Authorization": "Bearer staff-token"})
    assert res.status_code == 403
    assert seen["auth"] == "Bearer staff-token"  # token người dùng được chuyển tiếp nguyên vẹn


def test_backend_report_is_used(monkeypatch):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")

    async def fake_get(self, url, params=None, headers=None, timeout=None):
        assert url.endswith("/reports/daily-profit")
        return httpx.Response(200, json={"revenue_vnd": 5000000, "expense_vnd": 2000000, "sale_count": 40})

    monkeypatch.setattr(httpx.AsyncClient, "get", fake_get)
    data = client.post("/ai/ask", json={"question": "Hôm nay lãi bao nhiêu?"},
                       headers={"Authorization": "Bearer t"}).json()
    assert "lãi 3.000.000 ₫" in data["answer"]
    assert data["is_mock"] is False


# ---- đơn vị ---------------------------------------------------------------
@pytest.mark.parametrize("q,frm,to", [
    ("hôm nay", "2026-11-13", "2026-11-13"),
    ("hôm qua", "2026-11-12", "2026-11-12"),
    ("tháng trước", "2026-10-01", "2026-10-31"),
    ("tháng 10/2026", "2026-10-01", "2026-10-31"),
    ("quý 4/2026", "2026-10-01", "2026-12-31"),
    ("Q4", "2026-10-01", "2026-12-31"),
    ("kỳ 2026-Q3", "2026-07-01", "2026-09-30"),
    ("kỳ 2026-10", "2026-10-01", "2026-10-31"),
    ("10/2026", "2026-10-01", "2026-10-31"),
    ("2026-11-05", "2026-11-05", "2026-11-05"),
    ("quý trước", "2026-07-01", "2026-09-30"),
    ("quý 4 năm ngoái", "2025-10-01", "2025-12-31"),
    ("tháng 12 năm trước", "2025-12-01", "2025-12-31"),
    ("năm ngoái", "2025-01-01", "2025-12-31"),
    ("tháng 11 so với năm ngoái", "2026-11-01", "2026-11-30"),
    ("kỳ 2025", "2025-01-01", "2025-12-31"),
    ("quý IV năm 2025", "2025-10-01", "2025-12-31"),
    ("quý 4 của năm 2025", "2025-10-01", "2025-12-31"),
    ("T10/2026", "2026-10-01", "2026-10-31"),
    ("2026Q4", "2026-10-01", "2026-12-31"),
    ("tháng vừa rồi", "2026-10-01", "2026-10-31"),
    ("từ đầu năm đến nay", "2026-01-01", "2026-12-31"),
    ("cả năm", "2026-01-01", "2026-12-31"),
    ("bán 2024 đơn", "2026-11-13", "2026-11-13"),
    ("ngày 5/11/2026", "2026-11-05", "2026-11-05"),
    ("năm nay", "2026-01-01", "2026-12-31"),
])
def test_parse_scope(q, frm, to):
    s = parse_scope(q, TODAY)
    assert (s.start.isoformat(), s.end.isoformat()) == (frm, to)


@pytest.mark.parametrize("q,intent", [
    ("Hôm nay lãi bao nhiêu?", "PROFIT"),
    ("Doanh thu tháng này", "REVENUE_EXPENSE"),
    ("Thuế kỳ này bao nhiêu", "TAX_AMOUNT"),
    ("Còn xa ngưỡng 1 tỷ không", "TAX_THRESHOLD"),
    ("Hạn nộp tờ khai thuế", "TAX_DEADLINE"),
    ("Cách tính thuế TNCN", "REGULATION"),
    ("Kể chuyện cười đi", "OUT_OF_SCOPE"),
])
def test_detect_intent(q, intent):
    assert detect_intent(q) == intent

@pytest.mark.parametrize("q", [
    "Hôm nay lãi bao nhiêu?", "Tháng 12 lãi bao nhiêu?", "Doanh thu ngày 9/11/2026 là bao nhiêu?",
    "Món nào bán chạy ngày 9/11/2026?", "Dòng tiền tháng 12 thế nào?", "Thuế tháng 3/2026 bao nhiêu?",
    "Thuế tạm tính kỳ này là bao nhiêu?", "Luật đất đai quy định gì về sổ đỏ?", "Khi nào hết hạn nộp thuế?",
    "Nếu doanh thu 1,5 tỷ thì nộp bao nhiêu thuế?",
])
def test_answered_va_no_data_luon_kem_nguon(q):
    data = ask(q)
    assert data["status"] in ("ANSWERED", "NO_DATA")
    assert data["sources"], f"Thiếu nguồn: {q}"


@pytest.mark.parametrize("q", ["Hôm nay trời mưa không?", "Quán bên cạnh lãi bao nhiêu?", "Kể chuyện cười đi"])
def test_ngoai_pham_vi_tu_choi_va_goi_y(q):
    data = ask(q)
    assert data["status"] == "OUT_OF_SCOPE"
    assert data["sources"] == []          # không dùng số liệu nào
    assert data["suggested_questions"]    # gợi ý hỏi lại đúng chủ đề

@pytest.mark.parametrize("q,man", [
    ("Tháng 12 lãi bao nhiêu?", "M-60"),
    ("Doanh thu tháng 12 bao nhiêu?", "M-60"),
    ("Món nào bán chạy tháng 12?", "M-60"),
    ("Dòng tiền tháng 12 thế nào?", "M-61"),
])
def test_nguon_mo_dung_man_hinh(q, man):
    """Nút nguồn phải mở đúng màn: lãi/doanh thu/bán chạy → M-60, dòng tiền → M-61."""
    assert ask(q)["sources"][0]["screen"] == man


def test_thang_dang_do_ghi_ro_den_hom_nay():
    """Tháng chưa hết thì ghi rõ số liệu tính đến hôm nay, tránh hiểu nhầm là cả tháng."""
    assert ask("Lãi tháng này bao nhiêu?")["answer"].startswith("Tháng 11/2026 (đến 13/11) lãi")
