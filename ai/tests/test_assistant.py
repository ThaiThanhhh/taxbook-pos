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