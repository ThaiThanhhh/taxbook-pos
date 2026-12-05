from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)


def test_ask_tax_inquiry():
    res = client.post("/assistant/ask", json={"question": "Tháng này nộp bao nhiêu thuế?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_INQUIRY"
    assert "11.250.000 VNĐ" in data["answer"]
    assert len(data["citations"]) >= 1


def test_ask_profit_inquiry():
    res = client.post("/assistant/ask", json={"question": "Tháng này quán lãi bao nhiêu?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "PROFIT_INQUIRY"
    assert "85.000.000 VNĐ" in data["answer"]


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
    from app.services.assistant_service import LedgerAssistantService
    assert LedgerAssistantService.extract_period("Doanh thu tháng 10/2026 là bao nhiêu?") == "2026-10"
    assert LedgerAssistantService.extract_period("Thuế quý 4/2026 nộp bao nhiêu?") == "2026-Q4"
    assert LedgerAssistantService.extract_period("Tháng này lãi bao nhiêu?") == "2026-11"


def test_ask_tax_policy_inquiry():
    res = client.post("/assistant/ask", json={"question": "Doanh thu dưới 100 triệu có nộp thuế không?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_POLICY_INQUIRY"
    assert "Thông tư 40/2021/TT-BTC" in data["answer"]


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
    assert "HKD_COMTAM_01:2026-11" in LedgerAssistantService._ledger_cache
    second = LedgerAssistantService.fetch_ledger_summary("HKD_COMTAM_01", "2026-11")
    assert first == second
def test_ask_tax_simulation():
    res = client.post("/assistant/ask", json={"question": "Nếu doanh thu 200 triệu thì nộp bao nhiêu thuế?"})
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_SIMULATION"
    assert "9.000.000 VNĐ" in data["answer"]


def test_refresh_cache_endpoint():
    client.post("/assistant/ask", json={"question": "Tháng này lãi bao nhiêu?", "household_id": "HKD_COMTAM_01"})
    res = client.post("/assistant/refresh-cache?household_id=HKD_COMTAM_01")
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "success"
    assert data["cleared_entries"] >= 1
def test_ask_tax_simulation_retail_sector():
    res = client.post(
        "/assistant/ask",
        json={"question": "Nếu doanh thu 200 triệu thì nộp bao nhiêu thuế?", "sector": "RETAIL"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_SIMULATION"
    assert data["sector"] == "RETAIL"
    assert "3.000.000 VNĐ" in data["answer"]


def test_ask_tax_policy_service_sector():
    res = client.post(
        "/assistant/ask",
        json={"question": "Ngành của tôi chịu thuế suất bao nhiêu phần trăm?", "sector": "SERVICE"},
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "TAX_POLICY_INQUIRY"
    assert "5% thuế GTGT và 2% thuế TNCN" in data["answer"]