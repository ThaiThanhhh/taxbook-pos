from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)


def test_ask_tax_inquiry():
    res = client.post("/assistant/ask", json={"question": "Tháng này nộp bao nhiêu thuế?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_INQUIRY"
    assert "VNĐ" in data["answer"]
    assert data["total_tax_payable"] if "total_tax_payable" in data else "thuế GTGT" in data["answer"]


def test_ask_profit_inquiry():
    res = client.post("/assistant/ask", json={"question": "Tháng này quán lãi bao nhiêu?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "PROFIT_INQUIRY"
    assert "lợi nhuận ròng (lãi) là" in data["answer"]


def test_ask_top_items():
    res = client.post("/assistant/ask", json={"question": "Món nào bán chạy nhất?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TOP_ITEMS_INQUIRY"
    assert "Cơm sườn bì chả" in data["answer"]


def test_ask_general_help():
    res = client.post("/assistant/ask", json={"question": "Xin chào trợ lý"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "GENERAL_HELP"
    assert len(data["suggested_questions"]) == 3

def test_extract_period_from_question():
    from datetime import datetime
    from app.services.assistant_service import LedgerAssistantService
    current_ym = datetime.now().strftime("%Y-%m")
    assert LedgerAssistantService.extract_period("Doanh thu tháng 10/2026 là bao nhiêu?") == "2026-10"
    assert LedgerAssistantService.extract_period("Thuế quý 4/2026 nộp bao nhiêu?") == "2026-Q4"
    assert LedgerAssistantService.extract_period("Tháng này lãi bao nhiêu?") == current_ym

def test_ask_tax_policy_inquiry():
    res = client.post("/assistant/ask", json={"question": "Doanh thu dưới 100 triệu có nộp thuế không?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_POLICY_INQUIRY"
    assert "3% thuế GTGT và 1.5% thuế TNCN" in data["answer"]


def test_ask_invoice_stats_inquiry():
    res = client.post("/assistant/ask", json={"question": "Tháng này có bao nhiêu hóa đơn và biên lợi nhuận thế nào?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "INVOICE_STATS_INQUIRY"
    assert "3420 hóa đơn bán ra" in data["answer"]

def test_get_assistant_suggestions():
    res = client.get("/assistant/suggestions")
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "success"
    assert len(data["suggestions"]) >= 3


def test_ask_empty_whitespace_question_returns_400():
    res = client.post("/assistant/ask", json={"question": "   "})
    assert res.status_code == 400

def test_response_includes_process_time_header():
    res = client.get("/healthcheck")
    assert res.status_code == 200
    assert "X-Process-Time-Ms" in res.headers
    assert float(res.headers["X-Process-Time-Ms"]) >= 0


def test_ledger_summary_caching():
    from app.services.assistant_service import LedgerAssistantService
    LedgerAssistantService._ledger_cache.clear()
    first = LedgerAssistantService.fetch_ledger_summary("HKD_COMTAM_01", "2026-11")
    assert "HKD_COMTAM_01:2026-11:FNB" in LedgerAssistantService._ledger_cache
    second = LedgerAssistantService.fetch_ledger_summary("HKD_COMTAM_01", "2026-11")
    assert first == second

def test_refresh_cache_endpoint():
    client.post("/assistant/ask", json={"question": "Tháng này lãi bao nhiêu?", "household_id": "HKD_COMTAM_01"})
    res = client.post("/assistant/refresh-cache?household_id=HKD_COMTAM_01")
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "success"
    assert data["cleared_entries"] >= 1

def test_ask_tax_simulation():
    res = client.post("/assistant/ask", json={"question": "Nếu doanh thu 200 triệu thì nộp bao nhiêu thuế?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_SIMULATION"
    assert "0 VNĐ" in data["answer"]
    assert "miễn thuế" in data["answer"].lower()


def test_ask_tax_simulation_retail_sector():
    res = client.post(
        "/assistant/ask",
        json={"question": "Nếu doanh thu 200 triệu thì nộp bao nhiêu thuế?", "sector": "RETAIL"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_SIMULATION"
    assert data["sector"] == "RETAIL"
    assert "0 VNĐ" in data["answer"]

def test_ask_tax_policy_service_sector():
    res = client.post(
        "/assistant/ask",
        json={"question": "Ngành của tôi chịu thuế suất bao nhiêu phần trăm?", "sector": "SERVICE"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_POLICY_INQUIRY"
    assert "5% thuế GTGT và 2% thuế TNCN" in data["answer"]

def test_ask_threshold_question_is_policy_not_simulation():
    res = client.post("/assistant/ask", json={"question": "Doanh thu dưới 100 triệu có nộp thuế không?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_POLICY_INQUIRY"


def test_ask_specific_period_returns_matching_month():
    res = client.post("/assistant/ask", json={"question": "Doanh thu tháng 10/2026 là bao nhiêu?"})
    assert res.status_code == 200
    data = res.json()
    assert data["period"] == "2026-10"
    assert "Tháng 10/2026" in data["answer"]


def test_ask_unknown_household_returns_not_found():
    res = client.post("/assistant/ask", json={"question": "Tháng này lãi bao nhiêu?", "household_id": "HKD_KHONG_TON_TAI"})
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "not_found"
    assert data["intent"] == "HOUSEHOLD_NOT_FOUND"


def test_mock_fallback_sets_is_mock_flag():
    res = client.post("/assistant/ask", json={"question": "Tháng này lãi bao nhiêu?", "household_id": "HKD_COMTAM_01"})
    assert res.status_code == 200
    data = res.json()
    assert data["is_mock"] is True
    assert "mô phỏng" in data["disclaimer"].lower()

def test_ask_tax_simulation_under_200m_exempt_2026():
    res = client.post(
        "/assistant/ask",
        json={"question": "Tính thử nếu doanh thu 180 triệu thì nộp bao nhiêu thuế?", "sector": "FNB"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_SIMULATION"
    assert "0 VNĐ" in data["answer"]
    assert "miễn thuế" in data["answer"].lower()

def test_ask_tax_simulation_over_200m_taxable():
    res = client.post(
        "/assistant/ask",
        json={"question": "Nếu doanh thu 300 triệu thì nộp bao nhiêu thuế?", "sector": "RETAIL"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_SIMULATION"
    assert "4.500.000 VNĐ" in data["answer"]

def test_ask_tax_deadline_inquiry():
    res = client.post("/assistant/ask", json={"question": "Bao giờ hết hạn nộp thuế quý 4/2026?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_DEADLINE_INQUIRY"
    assert "Ngày cuối cùng của tháng đầu quý sau" in data["answer"]


def test_tax_threshold_warning_near_and_over_limit():
    from app.services.assistant_service import LedgerAssistantService

    assert LedgerAssistantService._evaluate_tax_threshold_warning(100_000_000) is None
    near_warning = LedgerAssistantService._evaluate_tax_threshold_warning(180_000_000)
    assert near_warning is not None and "90.0%" in near_warning
    over_warning = LedgerAssistantService._evaluate_tax_threshold_warning(250_000_000)
    assert over_warning is not None and "vượt ngưỡng" in over_warning

def test_ask_includes_tax_warning_field():
    res = client.post("/assistant/ask", json={"question": "Doanh thu tháng 11/2026 là bao nhiêu?"})
    assert res.status_code == 200
    data = res.json()
    assert "tax_warning" in data
    assert data["tax_warning"] is not None

def test_ask_periodic_tax_summary_intent():
    res = client.post(
        "/assistant/ask",
        json={"question": "Tóm tắt nghĩa vụ thuế tháng 11/2026 giúp tôi", "household_id": "HKD_COMTAM_01"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_PERIOD_SUMMARY"
    assert "Tóm tắt nghĩa vụ thuế" in data["answer"]
    assert "tax_warning" in data

def test_get_tax_summary_endpoint_success():
    res = client.get("/assistant/tax-summary", params={"household_id": "HKD_COMTAM_01", "period": "2026-11"})
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "success"
    assert data["revenue_summary"]["tax_free_threshold_2026"] == 200_000_000
    assert "tax_breakdown" in data
    assert "filing_deadline" in data

def test_get_tax_summary_unknown_household():
    res = client.get("/assistant/tax-summary", params={"household_id": "HKD_KHONG_TON_TAI"})
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "not_found"

def test_ask_invalid_period_format_returns_400():
    res = client.post(
        "/assistant/ask",
        json={"question": "Doanh thu tháng này bao nhiêu?", "period": "thang-11-2026"},
    )
    assert res.status_code == 400
    assert "không hợp lệ" in res.json()["detail"]

def test_get_tax_summary_invalid_period_returns_400():
    res = client.get("/assistant/tax-summary", params={"period": "2026-13"})
    assert res.status_code == 400
    assert "không hợp lệ" in res.json()["detail"]

def test_ask_unknown_sector_falls_back_safely_to_fnb():
    res = client.post(
        "/assistant/ask",
        json={"question": "Doanh thu tháng 11/2026 bao nhiêu?", "sector": "NGANH_LA_XYZ"},
    )
    assert res.status_code == 200
    assert res.json()["sector"] == "FNB"

def test_ask_zero_revenue_period_returns_clean_response(monkeypatch):
    from app.services.assistant_service import LedgerAssistantService

    monkeypatch.setattr(
        LedgerAssistantService,
        "_fetch_ledger_from_backend",
        classmethod(
            lambda cls, household_id, period, sector: {
                "status": "success",
                "household_id": household_id,
                "household_name": "Quán Mới Mở",
                "period": "tháng 12/2026",
                "total_revenue": 0,
                "total_expense": 5_000_000,
                "net_profit": -5_000_000,
                "invoice_count": 0,
                "vat_payable": 0,
                "pit_payable": 0,
                "total_tax_payable": 0,
                "tax_deadline": "Ngày 20/01/2027",
                "top_items": [],
            }
        ),
    )
    res = client.post("/assistant/ask", json={"question": "Tháng này quán nộp bao nhiêu thuế?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "ZERO_REVENUE_PERIOD"
    assert data["tax_warning"] is None
    assert "0 VNĐ" in data["answer"]