"""Các lỗi Hoài Bảo nêu khi review PR #97 (dữ liệu đúng dạng backend thật)."""
import httpx
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)
AUTH = {"Authorization": "Bearer demo-token"}
NOT_FOUND = {"error": {"code": "NOT_FOUND", "message": "x", "details": [], "trace_id": "t"}}


def fake_backend(monkeypatch, routes, calls=None):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")

    def fake_get(url, params=None, headers=None, timeout=None):
        if calls is not None:
            calls.append((url, params))
        for path, resp in routes.items():
            if url.endswith(path):
                return resp(params) if callable(resp) else httpx.Response(200, json=resp)
        return httpx.Response(404, json=NOT_FOUND)

    monkeypatch.setattr(httpx, "get", fake_get)


def ask(q):
    return client.post("/ai/ask", json={"question": q}, headers=AUTH)


def period(pid, label, start, end, revenue, vat=0, pit=0, status="DRAFT"):
    return {"id": pid, "label": label, "start_date": start, "end_date": end, "revenue_vnd": revenue,
            "vat_vnd": vat, "pit_vnd": pit, "method": "RATIO_REVENUE", "param_set_id": "v1", "status": status}


PARAMS_V1 = {"version": "v1", "threshold_vnd": 1000000000,
             "rates": {"GOODS_DISTRIBUTION": {"vat": 0.01, "pit_revenue": 0.005}}}


# 1. Kỳ thuế chưa tính thì không được báo 0 ₫
def test_ky_chua_tinh_thue_khong_bao_0(monkeypatch):
    p = period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 30000000, vat=None, pit=None)
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": PARAMS_V1})
    body = ask("Thuế kỳ này bao nhiêu?").json()
    assert body["refused"] is True
    assert "chưa được tính thuế" in body["answer"]
    assert "0 ₫" not in body["answer"]
    assert body["sources"]


# 2a. Cursor lặp không làm đọc trùng và cộng trùng doanh thu
def test_cursor_lap_khong_cong_trung(monkeypatch):
    calls = []
    page = {"items": [period("TP-10", "Tháng 10/2026", "2026-10-01", "2026-10-31", 790000000),
                      period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 30000000)],
            "next_cursor": "c1"}  # backend lỗi: luôn trả lại cùng cursor
    fake_backend(monkeypatch, {"/tax/periods": page, "/tax/params": PARAMS_V1}, calls)
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert "820.000.000" in body["answer"]
    assert sum(1 for u, _ in calls if u.endswith("/tax/periods")) <= 2


# 2b. Có cả kỳ tháng và kỳ quý chồng nhau thì chỉ cộng một lần
def test_ky_thang_va_quy_khong_cong_trung(monkeypatch):
    monkeypatch.setenv("AI_TODAY", "2026-12-15")  # hôm nay nằm trong cả kỳ tháng 12 lẫn quý 4
    items = [period("TP-10", "Tháng 10/2026", "2026-10-01", "2026-10-31", 100),
             period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 200),
             period("TP-12", "Tháng 12/2026", "2026-12-01", "2026-12-31", 0),
             period("Q4", "Quý 4/2026", "2026-10-01", "2026-12-31", 300)]
    fake_backend(monkeypatch, {"/tax/periods": {"items": items, "next_cursor": None}, "/tax/params": PARAMS_V1})
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert "Doanh thu từ đầu năm 300 ₫" in body["answer"]  # 100 + 200 + 0, không cộng thêm Quý 4


# 3a. Một ngày lỗi thì không trả tổng thiếu
def test_mot_ngay_thieu_thi_khong_tra_tong_thieu(monkeypatch):
    def daily(params):
        if params["date"].endswith("-11"):
            return httpx.Response(404, json=NOT_FOUND)
        return httpx.Response(200, json={"revenue_vnd": 1000, "expense_vnd": 400})
    fake_backend(monkeypatch, {"/reports/daily-profit": daily})
    res = ask("Tuần này lãi bao nhiêu?")
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


# 3b. Khoảng quá dài thì không gọi hàng trăm lần (tránh vượt timeout Gateway)
def test_khoang_qua_dai_khong_goi_tung_ngay(monkeypatch):
    calls = []
    fake_backend(monkeypatch, {"/reports/daily-profit": {"revenue_vnd": 1, "expense_vnd": 0}}, calls)
    body = ask("Năm nay lãi bao nhiêu?").json()
    assert body["refused"] is True
    assert "tháng hoặc quý" in body["answer"]
    assert calls == []


# 4. Tham số thuế v2: annual_exemption_threshold_vnd, industry_groups{vat_rate, pit_ratio}
def test_tham_so_thue_v2(monkeypatch):
    v2 = {"schema_version": 2, "version": "v2-demo", "status": "DRAFT_UNVERIFIED",
          "annual_exemption_threshold_vnd": 1000000000,
          "industry_groups": {"GOODS_DISTRIBUTION": {"vat_rate": 0.01, "pit_ratio": 0.005},
                              "SERVICE": {"vat_rate": None, "pit_ratio": 0.02}}}
    fake_backend(monkeypatch, {"/tax/params": v2})
    body = ask("Thuế suất các ngành là bao nhiêu?").json()
    assert body["refused"] is False
    assert "GTGT 1%" in body["answer"] and "TNCN 0,5%" in body["answer"]
    assert "GTGT chưa có" in body["answer"]  # vat_rate null không làm lỗi 500


# 5. Backend không có sale_count thì không hiện "0 đơn"
def test_khong_hien_so_don_khi_backend_khong_co(monkeypatch):
    fake_backend(monkeypatch, {"/reports/daily-profit": {"revenue_vnd": 800, "expense_vnd": 250}})
    body = ask("Doanh thu hôm nay bao nhiêu?").json()
    assert "800 ₫" in body["answer"]
    assert "đơn" not in body["answer"]


# 6. Nhắc hạn từ /tax/demo/reminders có nhãn sandbox
def test_nhac_han_demo_co_nhan_sandbox(monkeypatch):
    fake_backend(monkeypatch, {"/tax/demo/reminders": {"items": [
        {"id": "r1", "period_label": "2026", "due_on": "2027-02-01", "status": "OPEN",
         "official": False, "delivered": False}]}})
    body = ask("Khi nào hết hạn nộp thuế?").json()
    assert "01/02/2027" in body["answer"]
    assert "thử nghiệm" in body["answer"]