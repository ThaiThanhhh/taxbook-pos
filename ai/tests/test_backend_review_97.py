"""Các lỗi Hoài Bảo nêu khi review PR #97 (dữ liệu đúng dạng backend thật)."""
import asyncio
import inspect
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import httpx
import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.services import backend_client

client = TestClient(app)
AUTH = {"Authorization": "Bearer demo-token"}
NOT_FOUND = {"error": {"code": "NOT_FOUND", "message": "x", "details": [], "trace_id": "t"}}


def fake_backend(monkeypatch, routes, calls=None):
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")

    async def fake_get(self, url, params=None, headers=None, timeout=None):
        if calls is not None:
            calls.append((url, params))
        for path, resp in routes.items():
            if url.endswith(path):
                out = resp(params) if callable(resp) else httpx.Response(200, json=resp)
                return await out if inspect.isawaitable(out) else out
        return httpx.Response(404, json=NOT_FOUND)

    monkeypatch.setattr(httpx.AsyncClient, "get", fake_get)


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


# 2. Doanh thu từ đầu năm (YTD) chỉ lấy từ ytd_revenue_vnd của backend, AI không tự cộng các kỳ
def test_cursor_lap_thi_khong_bao_ytd(monkeypatch):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    calls = []
    page = {"items": [period("TP-12", "Tháng 12/2026", "2026-12-01", "2026-12-31", 800)],
            "next_cursor": "c1"}  # backend lỗi: luôn trả lại cùng cursor
    fake_backend(monkeypatch, {"/tax/periods": page, "/tax/params": PARAMS_V1}, calls)
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert "Chưa có số doanh thu từ đầu năm" in body["answer"]
    assert "800 ₫" not in body["answer"]
    assert sum(1 for u, _ in calls if u.endswith("/tax/periods")) <= 2


def test_thieu_ytd_thi_khong_cong_cac_ky(monkeypatch):
    items = [period("TP-10", "Tháng 10/2026", "2026-10-01", "2026-10-31", 790000000),
             period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 30000000)]
    fake_backend(monkeypatch, {"/tax/periods": {"items": items, "next_cursor": None}, "/tax/params": PARAMS_V1})
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert "Chưa có số doanh thu từ đầu năm" in body["answer"]
    assert "820.000.000" not in body["answer"]
    tax = ask("Thuế kỳ này bao nhiêu?").json()["answer"]
    assert "0 ₫" in tax and "từ đầu năm" not in tax


@pytest.mark.parametrize("ytd, text", [(0, "Doanh thu từ đầu năm 0 ₫"), (820000000, "Doanh thu từ đầu năm 820.000.000 ₫")])
def test_dung_ytd_cua_backend_ke_ca_bang_0(monkeypatch, ytd, text):
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 30000000), "ytd_revenue_vnd": ytd}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": PARAMS_V1})
    assert text in ask("Doanh thu của tôi gần ngưỡng chưa?").json()["answer"]


def test_ytd_cua_ky_cu_khong_bao_nhu_so_den_hom_nay(monkeypatch):
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 100), "ytd_revenue_vnd": 700}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": PARAMS_V1})
    monkeypatch.setenv("AI_TODAY", "2026-12-20")  # chưa có kỳ tháng 12
    assert "Doanh thu từ đầu năm (đến 30/11/2026) 700 ₫" in ask("Doanh thu của tôi gần ngưỡng chưa?").json()["answer"]
    monkeypatch.setenv("AI_TODAY", "2027-01-05")  # kỳ gần nhất thuộc năm trước
    body = ask("Doanh thu của tôi gần ngưỡng chưa?").json()
    assert "Chưa có số doanh thu từ đầu năm" in body["answer"]
    assert "700 ₫" not in body["answer"]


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


# 3b. Backend trả 200 nhưng thiếu trường / null / sai kiểu thì trả 503, số 0 vẫn hợp lệ
@pytest.mark.parametrize("bad", [
    {"revenue_vnd": 800}, {"expense_vnd": 250}, {"revenue_vnd": 800, "expense_vnd": None},
    {"revenue_vnd": None, "expense_vnd": 250}, {"revenue_vnd": "800", "expense_vnd": 250}, {}, []])
@pytest.mark.parametrize("question", ["Hôm nay lãi bao nhiêu?", "Tuần này lãi bao nhiêu?"])
def test_thieu_truong_thi_503(monkeypatch, bad, question):
    def daily(params):
        ok = {"revenue_vnd": 1000, "expense_vnd": 400}
        return httpx.Response(200, json=bad if params["date"] == "2026-11-13" else ok)
    fake_backend(monkeypatch, {"/reports/daily-profit": daily})
    res = ask(question)
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


def test_so_0_van_hop_le(monkeypatch):
    fake_backend(monkeypatch, {"/reports/daily-profit": {"revenue_vnd": 800, "expense_vnd": 0}})
    assert "lãi 800 ₫" in ask("Hôm nay lãi bao nhiêu?").json()["answer"]


@pytest.mark.parametrize("path, item, question", [
    ("/reports/cashflow", {"date": "2026-11-13", "inflow_vnd": 1000}, "Dòng tiền tuần này thế nào?"),
    ("/reports/top-products", {"product_id": "p1", "name": "Trà", "qty": 2}, "Món nào bán chạy nhất tuần này?")])
def test_bao_cao_khac_thieu_truong_cung_503(monkeypatch, path, item, question):
    fake_backend(monkeypatch, {path: {"items": [item]}})
    assert ask(question).status_code == 503


# 3c. Hết ngân sách thời gian thì trả lỗi ngay, không đợi request đang chạy (Gateway chỉ đợi 15 giây)
@pytest.mark.parametrize("path, question", [
    ("/reports/daily-profit", "Hôm nay lãi bao nhiêu?"), ("/reports/daily-profit", "Tháng này lãi bao nhiêu?"),
    ("/tax/periods", "Thuế kỳ này bao nhiêu?")])
def test_qua_thoi_gian_thi_tra_loi_ngay(monkeypatch, path, question):
    monkeypatch.setattr(backend_client, "QUERY_BUDGET_S", 0.3)

    async def slow(params):
        await asyncio.sleep(1.5)
        return httpx.Response(200, json={"revenue_vnd": 1, "expense_vnd": 0, "items": []})
    fake_backend(monkeypatch, {path: slow})
    began = time.monotonic()
    res = ask(question)
    assert time.monotonic() - began < 1.0
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


def test_deadline_chung_cho_nhieu_request_noi_tiep(monkeypatch):
    monkeypatch.setattr(backend_client, "QUERY_BUDGET_S", 0.5)
    timeouts = []

    async def fake_get(self, url, params=None, headers=None, timeout=None):  # mỗi trang nhanh, nhưng 20 trang thì quá lâu
        timeouts.append(timeout)
        await asyncio.sleep(0.15)
        return httpx.Response(200, json={"items": [], "next_cursor": f"c{len(timeouts)}"})
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")
    monkeypatch.setattr(httpx.AsyncClient, "get", fake_get)
    began = time.monotonic()
    assert ask("Thuế kỳ này bao nhiêu?").status_code == 503
    assert time.monotonic() - began < 1.0
    assert all(t <= 0.5 for t in timeouts)          # request con không được chờ quá ngân sách
    assert timeouts == sorted(timeouts, reverse=True)  # càng về sau càng ít thời gian


# 3d. Trả 503 xong thì không còn request con nào chạy, hỏi nhiều lần cũng không tích lũy (HTTP server thật)
@pytest.fixture
def slow_server(monkeypatch):
    """Backend nhỏ giọt từng byte nên không bao giờ chạm read timeout. Ngày 01/11 trả lỗi 500 ngay nếu bật fail_first."""
    state = {"running": 0, "started": 0, "fail_first": False}
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if state["fail_first"] and self.path.endswith("date=2026-11-01"):
                time.sleep(0.1)
                self.send_error(500)
                return
            with lock:
                state["running"] += 1
                state["started"] += 1
            try:
                self.send_response(200)
                self.send_header("Content-Length", "100000")
                self.end_headers()
                for _ in range(200):
                    self.wfile.write(b" ")
                    self.wfile.flush()
                    time.sleep(0.02)
            except OSError:  # phía AI đã đóng kết nối
                pass
            finally:
                with lock:
                    state["running"] -= 1

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    monkeypatch.setenv("AI_DATA_SOURCE", "backend")
    monkeypatch.setenv("BACKEND_API_URL", f"http://127.0.0.1:{server.server_port}")
    monkeypatch.setenv("NO_PROXY", "127.0.0.1")
    monkeypatch.setenv("no_proxy", "127.0.0.1")
    yield state
    server.shutdown()
    server.server_close()


@pytest.mark.parametrize("fail_first, budget", [(False, 0.4), (True, 10.0)])  # hết giờ | một ngày lỗi thì hủy các ngày khác
def test_khong_con_request_con_sau_503(monkeypatch, slow_server, fail_first, budget):
    monkeypatch.setattr(backend_client, "QUERY_BUDGET_S", budget)
    slow_server["fail_first"] = fail_first
    threads = threading.active_count()
    for _ in range(3):
        before = slow_server["started"]
        began = time.monotonic()
        assert ask("Tháng này lãi bao nhiêu?").status_code == 503
        assert time.monotonic() - began < 1.5
        assert slow_server["started"] > before  # có request thật đã chạy
        give_up = time.monotonic() + 2          # server cần một lúc để nhận ra kết nối đã đóng (tự hết thì mất hơn 4 giây)
        while slow_server["running"] and time.monotonic() < give_up:
            time.sleep(0.02)
        assert slow_server["running"] == 0
    assert threading.active_count() <= threads + 2  # không tích lũy luồng qua 3 lần hỏi


# 3e. Khoảng quá dài thì không gọi hàng trăm lần (tránh vượt timeout Gateway)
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


# 7. Bán chạy: thiếu tên hoặc món sai dạng thì 503, không trả 500 và không hiện "?"
TEA = {"product_id": "p1", "name": "Trà", "qty": 2, "revenue_vnd": 10}


@pytest.mark.parametrize("items", [
    [{k: v for k, v in TEA.items() if k != "name"}], [{**TEA, "name": None}], [{**TEA, "name": "  "}], [{**TEA, "name": 5}],
    [{k: v for k, v in TEA.items() if k != "qty"}], [{**TEA, "revenue_vnd": None}],
    [TEA, None], ["x"], [TEA, {}], None, {}])
def test_ban_chay_payload_thieu_thi_503(monkeypatch, items):
    fake_backend(monkeypatch, {"/reports/top-products": {"items": items}})
    res = ask("Món nào bán chạy nhất tuần này?")
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


def test_ban_chay_hop_le_va_rong(monkeypatch):
    fake_backend(monkeypatch, {"/reports/top-products": {"items": [{**TEA, "revenue_vnd": 0}]}})
    assert "1. Trà: 2 đã bán, 0 ₫" in ask("Món nào bán chạy nhất tuần này?").json()["answer"]
    fake_backend(monkeypatch, {"/reports/top-products": {"items": []}})
    assert ask("Món nào bán chạy nhất tuần này?").json()["refused"] is True


# 8. Kỳ thuế, tham số thuế, nhắc hạn sai dạng cũng là lỗi nguồn 503, không phải 500 hay 422
GOOD_PERIOD = period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 100)


@pytest.mark.parametrize("path, payload, question", [
    ("/tax/periods", {"items": [None]}, "Thuế kỳ này bao nhiêu?"),
    ("/tax/periods", {"items": [{**GOOD_PERIOD, "end_date": None}]}, "Thuế kỳ này bao nhiêu?"),
    ("/tax/periods", {"items": [{**GOOD_PERIOD, "vat_vnd": "abc"}]}, "Thuế kỳ này bao nhiêu?"),
    ("/tax/params", {**PARAMS_V1, "rates": {"SERVICE": None}}, "Thuế suất các ngành là bao nhiêu?"),
    ("/tax/params", {**PARAMS_V1, "threshold_vnd": "abc"}, "Doanh thu của tôi gần ngưỡng chưa?"),
    ("/tax/demo/reminders", {"items": [{"id": "r1", "period_label": "2026", "due_on": "abc"}]}, "Khi nào hết hạn nộp thuế?"),
    ("/tax/demo/reminders", {"items": [{"id": "r1", "due_on": "2027-02-01"}]}, "Khi nào hết hạn nộp thuế?")])
def test_du_lieu_thue_sai_dang_thi_503(monkeypatch, path, payload, question):
    fake_backend(monkeypatch, {path: payload})
    res = ask(question)
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "PROVIDER_UNAVAILABLE"


def test_thieu_nguong_thi_khong_bao_nguong_0(monkeypatch):
    fake_backend(monkeypatch, {"/tax/params": {k: v for k, v in PARAMS_V1.items() if k != "threshold_vnd"}})
    res = ask("Nếu doanh thu 2 tỷ thì thuế bao nhiêu?")
    assert res.status_code == 200
    assert "0 ₫" not in res.json()["answer"]


# 9. Mỗi nhắc hạn được hiển thị có nguồn riêng, giữ ID và thông tin kỳ
def test_nhac_han_giu_id_va_ky(monkeypatch):
    def demo(rid, label, due):
        return {"id": rid, "filing_period": "MONTH", "period_label": label, "due_on": due, "remind_on": due,
                "days_before": 7, "status": "OPEN", "official": False, "delivered": False}
    fake_backend(monkeypatch, {"/tax/demo/reminders": {"items": [
        demo("r-12", "2026-12", "2027-01-20"), demo("r-11", "2026-11", "2026-12-21"), demo("r-01", "2027-01", "2027-02-22")]}})
    body = ask("Khi nào hết hạn nộp thuế?").json()
    assert [s["id"] for s in body["sources"]] == ["r-11", "r-12"]  # đúng 2 nhắc hạn đang hiển thị, hạn gần trước
    assert body["sources"][0]["params"] == {"id": "r-11", "filing_period": "MONTH", "period_label": "2026-11",
                                            "due_date": "2026-12-21", "official": False}
    assert "2026-11" in body["sources"][0]["label"]
    assert all(s["type"] == "REMINDER" and s["screen"] == "M-74" for s in body["sources"])


def test_nhac_han_chinh_thuc_theo_hop_dong(monkeypatch):  # /reminders dùng "kind", không có "type"
    fake_backend(monkeypatch, {"/reminders": {"items": [
        {"id": "x1", "title": "Hạn nộp thuế tháng 11", "due_date": "2026-12-21", "kind": "TAX_PAYMENT"},
        {"id": "x2", "title": "Hóa đơn lỗi", "due_date": "2026-11-20", "kind": "INVOICE_ERROR"}]}})
    body = ask("Khi nào hết hạn nộp thuế?").json()
    assert "21/12/2026" in body["answer"] and "Hóa đơn lỗi" not in body["answer"]
    assert "thử nghiệm" not in body["answer"]
    assert [s["id"] for s in body["sources"]] == ["x1"]
