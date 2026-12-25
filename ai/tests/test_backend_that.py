import httpx
from fastapi.testclient import TestClient
 
from app.main import app
 
client = TestClient(app)
AUTH = {"Authorization": "Bearer demo-token"}
 
# Dữ liệu giả theo đúng hình dạng backend trả về
PERIODS = {"items": [
    {"id": "TP-10", "label": "Tháng 10/2026", "start_date": "2026-10-01", "end_date": "2026-10-31",
     "revenue_vnd": 790000000, "vat_vnd": 0, "pit_vnd": 0, "method": "RATIO_REVENUE",
     "param_set_id": "v1", "status": "CONFIRMED"},
    {"id": "TP-11", "label": "Tháng 11/2026", "start_date": "2026-11-01", "end_date": "2026-11-30",
     "revenue_vnd": 30000000, "vat_vnd": 300000, "pit_vnd": 150000, "method": "RATIO_REVENUE",
     "param_set_id": "v1", "status": "DRAFT"},
], "next_cursor": None}
PARAMS = {"id": "v1", "version": "v1", "approved_by": "ke-toan", "effective_from": "2026-01-01",
          "threshold_vnd": 1000000000, "vat_base": "REVENUE", "pit_methods": ["RATIO_REVENUE", "PROFIT_15"],
          "rates": {"GOODS_DISTRIBUTION": {"vat": 0.01, "pit_revenue": 0.005}},
          "filing_period": "MONTHLY", "legal_basis": []}
 
 
def fake_backend(monkeypatch, routes, calls=None):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")
 
    def fake_get(url, params=None, headers=None, timeout=None):
        if calls is not None:
            calls.append((url, params))
        for path, resp in routes.items():
            if url.endswith(path):
                return resp(params) if callable(resp) else httpx.Response(200, json=resp)
        return httpx.Response(404, json={"error": {"code": "NOT_FOUND", "message": "x", "details": [], "trace_id": "t"}})
 
    monkeypatch.setattr(httpx, "get", fake_get)
 
 
def ask(q):
    return client.post("/ai/ask", json={"question": q}, headers=AUTH)
 
 
def test_lai_hom_nay_goi_daily_profit_theo_ngay(monkeypatch):
    calls = []
    fake_backend(monkeypatch, {"/reports/daily-profit": {"date": "2026-11-13", "revenue_vnd": 5000000,
                                                          "expense_vnd": 3500000, "profit_vnd": 1500000}}, calls)
    res = ask("Hôm nay lãi bao nhiêu?")
    assert res.status_code == 200
    assert "1.500.000" in res.json()["answer"]
    assert calls[0][1] == {"date": "2026-11-13"}
 
 
def test_lai_tuan_nay_cong_tung_ngay(monkeypatch):
    calls = []
    fake_backend(monkeypatch, {"/reports/daily-profit": {"revenue_vnd": 1000000, "expense_vnd": 400000}}, calls)
    res = ask("Tuần này lãi bao nhiêu?")
    assert res.status_code == 200
    days = len(calls)
    assert days >= 1
    assert f"{600000 * days:,}".replace(",", ".") in res.json()["answer"]
 
 
def test_khong_co_giao_dich_thi_bao_chua_co_so_lieu(monkeypatch):
    fake_backend(monkeypatch, {"/reports/daily-profit": {"revenue_vnd": 0, "expense_vnd": 0, "profit_vnd": 0}})
    body = ask("Hôm nay lãi bao nhiêu?").json()
    assert body["refused"] is True
    assert body["sources"]
 
 
def test_ban_chay_doc_name_qty(monkeypatch):
    fake_backend(monkeypatch, {"/reports/top-products": {"items": [
        {"product_id": "p1", "name": "Trà sữa", "qty": 42, "revenue_vnd": 1260000}]}})
    body = ask("Món nào bán chạy nhất tuần này?").json()
    assert "Trà sữa" in body["answer"]
    assert "42" in body["answer"]
 
 
def test_dong_tien_cong_inflow_outflow(monkeypatch):
    fake_backend(monkeypatch, {"/reports/cashflow": {"items": [
        {"date": "2026-11-01", "inflow_vnd": 2000000, "outflow_vnd": 500000},
        {"date": "2026-11-02", "inflow_vnd": 1000000, "outflow_vnd": 500000}]}})
    body = ask("Dòng tiền tháng này thế nào?").json()
    assert "3.000.000" in body["answer"]
    assert "2.000.000" in body["answer"]
 
 
def test_thue_ky_nay_doc_tu_backend(monkeypatch):
    fake_backend(monkeypatch, {"/tax/periods": PERIODS, "/tax/params": PARAMS})
    body = ask("Thuế kỳ này bao nhiêu?").json()
    assert body["refused"] is False
    assert "300.000" in body["answer"]
    assert "150.000" in body["answer"]
 
 
def test_gan_nguong_dung_threshold_vnd_va_ytd_cua_backend(monkeypatch):
    items = [{**PERIODS["items"][0], "ytd_revenue_vnd": 890000000}, {**PERIODS["items"][1], "ytd_revenue_vnd": 920000000}]
    fake_backend(monkeypatch, {"/tax/periods": {"items": items, "next_cursor": None}, "/tax/params": PARAMS})
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert "920.000.000" in body["answer"]  # số backend trả, không phải 790tr + 30tr tự cộng
    assert "1.000.000.000" in body["answer"]
 
 
def test_ky_thue_nhieu_trang(monkeypatch):
    page2 = {"items": [PERIODS["items"][1]], "next_cursor": None}
    page1 = {"items": [PERIODS["items"][0]], "next_cursor": "c2"}
    fake_backend(monkeypatch, {
        "/tax/periods": lambda p: httpx.Response(200, json=page2 if p and p.get("cursor") == "c2" else page1),
        "/tax/params": PARAMS})
    assert "300.000" in ask("Thuế kỳ này bao nhiêu?").json()["answer"]
 
 
def test_chua_co_tham_so_thue_thi_tu_choi(monkeypatch):
    fake_backend(monkeypatch, {"/tax/periods": PERIODS})  # /tax/params → 404
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert body["refused"] is True
    assert body["sources"]
 
 
def test_nhac_han_du_phong_demo_reminders(monkeypatch):
    calls = []
    fake_backend(monkeypatch, {"/tax/demo/reminders": {"items": [
        {"id": "r1", "filing_period": "MONTHLY", "period_label": "Tháng 11/2026", "due_on": "2026-12-20",
         "remind_on": "2026-12-15", "days_before": 5, "status": "OPEN", "official": False, "delivered": False}]}}, calls)
    body = ask("Khi nào hết hạn nộp thuế?").json()
    assert "20/12" in body["answer"]
    assert any(u.endswith("/reminders") and not u.endswith("/demo/reminders") for u, _ in calls)
 
 
def test_staff_bi_403(monkeypatch):
    fake_backend(monkeypatch, {"/reports/daily-profit": lambda p: httpx.Response(
        403, json={"error": {"code": "FORBIDDEN", "message": "x", "details": [], "trace_id": "t"}})})
    res = ask("Hôm nay lãi bao nhiêu?")
    assert res.status_code == 403
    assert res.json()["error"]["code"] == "FORBIDDEN"
 