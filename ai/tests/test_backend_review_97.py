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
        await asyncio.sleep(10)
        return httpx.Response(200, json={"revenue_vnd": 1, "expense_vnd": 0, "items": []})
    fake_backend(monkeypatch, {path: slow})
    began = time.monotonic()
    res = ask(question)
    assert time.monotonic() - began < 5.0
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
    assert time.monotonic() - began < 2.5       # đọc đủ 20 trang thì mất hơn 3 giây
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
                for _ in range(1500):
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


# Ngân sách 2 giây để máy chậm vẫn kịp gửi request. Server nhỏ giọt hơn 30 giây nên không thể tự hết trong lúc test.
@pytest.mark.parametrize("fail_first, budget", [(False, 2.0), (True, 10.0)])  # hết giờ | một ngày lỗi thì hủy các ngày khác
def test_khong_con_request_con_sau_503(monkeypatch, slow_server, fail_first, budget):
    monkeypatch.setattr(backend_client, "QUERY_BUDGET_S", budget)
    slow_server["fail_first"] = fail_first
    threads = threading.active_count()
    for _ in range(3):
        before = slow_server["started"]
        began = time.monotonic()
        assert ask("Tháng này lãi bao nhiêu?").status_code == 503
        assert time.monotonic() - began < 5.0
        assert slow_server["started"] > before  # có request thật đã chạy
        give_up = time.monotonic() + 2          # server cần một lúc để nhận ra kết nối đã đóng (nếu request còn chạy thì phải hơn 30 giây mới hết)
        while slow_server["running"] and time.monotonic() < give_up:
            time.sleep(0.02)
        assert slow_server["running"] == 0
    give_up = time.monotonic() + 5              # máy chậm: luồng của server giả đóng trễ một chút sau khi running về 0
    while threading.active_count() > threads + 2 and time.monotonic() < give_up:
        time.sleep(0.02)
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


# 10. Tham số thuế: đọc trường theo OpenAPI (TaxSandboxReadParameter), vẫn nhận v1 và v2
SANDBOX_PARAMS = {  # đúng các trường bắt buộc trong api/openapi.yaml, không kèm tên v1/v2
    "id": "0b8f3c52-6a51-4d0e-9a53-3f1d9b1f6a01", "schema_version": 2, "version": "2026.2-draft-uat14",
    "effective_from": "2026-01-01", "status": "DRAFT_UNVERIFIED", "approved_by": None, "official": False,
    "annual_threshold_vnd": 1000000000,
    "sectors": [{"code": "GOODS_DISTRIBUTION", "vat_rate": 0.01, "pit_rate": 0.005},
                {"code": "SERVICE", "vat_rate": None, "pit_rate": 0.02},
                {"code": "OTHER", "vat_rate": 0, "pit_rate": 0.01}]}
V2_FIELDS = {"annual_exemption_threshold_vnd": 1000000000,
             "industry_groups": {"GOODS_DISTRIBUTION": {"vat_rate": 0.01, "pit_ratio": 0.005},
                                 "SERVICE": {"vat_rate": None, "pit_ratio": 0.02},
                                 "OTHER": {"vat_rate": 0, "pit_ratio": 0.01}}}
V1_FIELDS = {"threshold_vnd": 1000000000,
             "rates": {"GOODS_DISTRIBUTION": {"vat": 0.01, "pit_revenue": 0.005},
                       "SERVICE": {"vat": None, "pit_ratio": 0.02}, "OTHER": {"vat": 0, "pit_revenue": 0.01}}}
HEADER = {k: v for k, v in SANDBOX_PARAMS.items() if k not in ("annual_threshold_vnd", "sectors")}
RATES_Q, THRESHOLD_Q = "Thuế suất các ngành là bao nhiêu?", "Doanh thu của tôi gần ngưỡng chưa?"
AMOUNT_Q, WHAT_IF_Q = "Thuế kỳ này bao nhiêu?", "Nếu doanh thu 2 tỷ thì thuế bao nhiêu?"
YTD_PERIOD = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 800, vat=5, pit=6), "ytd_revenue_vnd": 800}


@pytest.mark.parametrize("params", [
    SANDBOX_PARAMS, {**HEADER, **V2_FIELDS}, {**HEADER, **V1_FIELDS}, {**SANDBOX_PARAMS, **V2_FIELDS}],
    ids=["openapi", "v2", "v1", "openapi+v2"])
def test_tham_so_thue_moi_dang_cho_cung_ket_qua(monkeypatch, params):
    fake_backend(monkeypatch, {"/tax/params": params, "/tax/periods": {"items": [YTD_PERIOD], "next_cursor": None}})
    rates = ask(RATES_Q).json()["answer"]
    assert "GTGT 1%, TNCN 0,5%" in rates
    assert "GTGT chưa có, TNCN 2%" in rates  # null là chưa có, không phải 0%
    assert "GTGT 0%, TNCN 1%" in rates       # 0 là giá trị thật
    assert "Doanh thu từ đầu năm 800 ₫, bằng 0% ngưỡng 1.000.000.000 ₫" in ask(THRESHOLD_Q).json()["answer"]


def test_truong_openapi_duoc_uu_tien(monkeypatch):
    params = {**SANDBOX_PARAMS, "annual_exemption_threshold_vnd": 5, "threshold_vnd": 7,
              "industry_groups": {"SERVICE": {"vat_rate": 0.99, "pit_ratio": 0.99}}}
    fake_backend(monkeypatch, {"/tax/params": params})
    assert "1.000.000.000 ₫" in ask(THRESHOLD_Q).json()["answer"]
    assert "99%" not in ask(RATES_Q).json()["answer"]


@pytest.mark.parametrize("change", [
    {"sectors": {}}, {"sectors": [None]}, {"sectors": [{"vat_rate": 0.01, "pit_rate": 0.01}]},
    {"sectors": [{"code": "SERVICE", "vat_rate": "5%", "pit_rate": 0.02}]}, {"annual_threshold_vnd": "1 tỷ"},
    {"official": "false"}])
def test_tham_so_openapi_sai_dang_thi_503(monkeypatch, change):
    fake_backend(monkeypatch, {"/tax/params": {**SANDBOX_PARAMS, **change}})
    assert ask(RATES_Q).status_code == 503


# 11. App chỉ hiện answer, nên nhãn nháp/sandbox phải nằm trong answer của mọi câu về thuế
@pytest.mark.parametrize("question", [RATES_Q, THRESHOLD_Q, AMOUNT_Q, WHAT_IF_Q])
@pytest.mark.parametrize("params, label", [
    (SANDBOX_PARAMS, "(sandbox)"), ({**HEADER, **V2_FIELDS}, "(sandbox)"),
    ({"version": "v1", "status": "DRAFT_UNVERIFIED", **V1_FIELDS}, "bản nháp"), ({"version": "v1", **V1_FIELDS}, "bản nháp"),
    ({"version": "v1", "status": "APPROVED", "approved_by": "ke-toan", **V1_FIELDS}, None)],
    ids=["openapi", "v2-sandbox", "v1-nhap", "thieu-status", "da-duyet"])
def test_nhan_nhap_trong_cau_tra_loi_thue(monkeypatch, question, params, label):
    fake_backend(monkeypatch, {"/tax/params": params, "/tax/periods": {"items": [YTD_PERIOD], "next_cursor": None}})
    body = ask(question).json()
    assert body["refused"] is False
    assert body["tax_unverified"] is (label is not None)
    if label:
        assert label in body["answer"] and "DRAFT_UNVERIFIED" in body["answer"]
        assert body["answer"].count("DRAFT_UNVERIFIED") == 1
    else:
        assert "DRAFT_UNVERIFIED" not in body["answer"] and "sandbox" not in body["answer"]


def test_ky_thue_sandbox_van_co_nhan_khi_tham_so_da_duyet(monkeypatch):
    p = {**YTD_PERIOD, "param_status": "DRAFT_UNVERIFIED", "official": False, "pit_method": "RATIO"}
    fake_backend(monkeypatch, {"/tax/params": {"version": "v1", "status": "APPROVED", **V1_FIELDS},
                               "/tax/periods": {"items": [p], "next_cursor": None}})
    body = ask(AMOUNT_Q).json()
    assert "11 ₫" in body["answer"] and "(sandbox)" in body["answer"]
    assert body["tax_unverified"] is True


def test_chua_co_ytd_van_co_nhan(monkeypatch):
    fake_backend(monkeypatch, {"/tax/params": SANDBOX_PARAMS, "/tax/periods": {"items": [], "next_cursor": None}})
    answer = ask(THRESHOLD_Q).json()["answer"]
    assert "Chưa có số doanh thu từ đầu năm" in answer and "(sandbox)" in answer


# 12. Kỳ thuế chồng nhau (backend cho tạo cả kỳ năm, quý, tháng): lấy đúng kỳ được hỏi
YEAR = period("Y", "2026", "2026-01-01", "2026-12-31", 0, vat=None, pit=None)
JAN = period("M1", "2026-01", "2026-01-01", "2026-01-31", 0, vat=101, pit=0)
Q4 = period("Q4", "2026-Q4", "2026-10-01", "2026-12-31", 0, vat=404, pit=0)
DEC = period("M12", "2026-12", "2026-12-01", "2026-12-31", 0, vat=1212, pit=0)
DEC_EMPTY = {**DEC, "vat_vnd": None, "pit_vnd": None}
NEXT_Q1 = period("N1", "2027-Q1", "2027-01-01", "2027-03-31", 0, vat=2027, pit=0)


@pytest.mark.parametrize("periods, question, expected", [
    ([YEAR, JAN, Q4, DEC], "Thuế tạm tính kỳ này là bao nhiêu?", "Kỳ 2026-12 (đang mở): thuế tạm tính 1.212 ₫"),
    ([YEAR, JAN, Q4, DEC], "Thuế tháng 12 bao nhiêu?", "Kỳ 2026-12 (đang mở): thuế tạm tính 1.212 ₫"),
    ([YEAR, JAN, Q4, DEC], "Thuế quý 4 bao nhiêu?", "Kỳ 2026-Q4 (đang mở): thuế tạm tính 404 ₫"),
    ([YEAR, JAN, Q4, DEC], "Thuế năm nay bao nhiêu?", "Kỳ 2026 chưa được tính thuế"),
    ([JAN, Q4, DEC], "Thuế năm nay bao nhiêu?", "Chưa có kỳ thuế cho năm 2026"),       # không lấy tháng 1 thay cho cả năm
    ([JAN, DEC], "Thuế quý 4 bao nhiêu?", "Chưa có kỳ thuế cho quý 4/2026"),            # không lấy một tháng thay cho cả quý
    ([YEAR, Q4, DEC_EMPTY], "Thuế tạm tính kỳ này là bao nhiêu?", "Kỳ 2026-Q4 (đang mở): thuế tạm tính 404 ₫"),
    ([YEAR, Q4, DEC_EMPTY], "Thuế tháng 12 bao nhiêu?", "Kỳ 2026-12 chưa được tính thuế"),
    ([JAN, NEXT_Q1], "Thuế tạm tính kỳ này là bao nhiêu?",  # kỳ chưa bắt đầu thì bỏ qua
     "Chưa có kỳ thuế cho hôm nay, đây là kỳ gần nhất đã kết thúc. Kỳ 2026-01 (đang mở): thuế tạm tính 101 ₫"),
    ([NEXT_Q1], "Thuế tạm tính kỳ này là bao nhiêu?", "Chưa có kỳ thuế nào")])
@pytest.mark.parametrize("order", [1, -1])  # không phụ thuộc thứ tự backend trả về
def test_ky_thue_chong_nhau(monkeypatch, periods, question, expected, order):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/tax/periods": {"items": periods[::order], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    assert ask(question).json()["answer"].startswith(expected)


def test_ky_gan_bo_tham_so_khac_thi_khong_dung_nguong_hien_tai(monkeypatch):
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 0), "ytd_revenue_vnd": 700, "param_set_id": "bo-cu"}
    params = {**SANDBOX_PARAMS, "official": True, "status": "APPROVED"}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": params})
    body = ask("Thuế kỳ này bao nhiêu?").json()
    assert "ngưỡng" not in body["answer"] and "DRAFT_UNVERIFIED" in body["answer"]
    assert {s["type"] for s in body["sources"]} == {"TAX_PERIOD"}
    p["param_set_id"] = params["id"]
    body = ask("Thuế kỳ này bao nhiêu?").json()
    assert "chưa vượt ngưỡng 1.000.000.000 ₫" in body["answer"] and "DRAFT_UNVERIFIED" not in body["answer"]
    assert next(s for s in body["sources"] if s["type"] == "TAX_PARAMS")["fields"] == ["annual_threshold_vnd", "sectors"]


@pytest.mark.parametrize("method, text", [("RATIO", "(theo tỷ lệ trên phần doanh thu vượt ngưỡng)"), ("INCOME", "(theo lợi nhuận)")])
def test_cach_tinh_tncn_theo_openapi(monkeypatch, method, text):
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 0, vat=5, pit=6), "pit_method": method}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    assert text in ask("Thuế kỳ này bao nhiêu?").json()["answer"]


# 13. Backend tạo một nhắc hạn cho mỗi mốc báo trước: cùng một hạn chỉ hiện một lần, hạn cũ không che hạn sắp tới
def demo_deadline(label, due):
    return [{"id": f"{label}-{days}", "filing_period": "QUARTER", "period_label": label, "due_on": due, "remind_on": due,
             "days_before": days, "status": "OPEN", "official": False, "delivered": False} for days in (7, 3, 1)]


Q2_DUE, Q3_DUE = demo_deadline("2026-Q2", "2026-07-31"), demo_deadline("2026-Q3", "2026-11-02")
Q4_DUE, NEXT_Q1_DUE = demo_deadline("2026-Q4", "2027-02-01"), demo_deadline("2027-Q1", "2027-05-04")


@pytest.mark.parametrize("items, ids, more", [
    (Q3_DUE + Q4_DUE, ["2026-Q3-7", "2026-Q4-7"], None),
    (Q2_DUE + Q3_DUE + Q4_DUE, ["2026-Q3-7", "2026-Q4-7"], "Còn 1 hạn khác đã quá ngày"),
    (Q4_DUE + NEXT_Q1_DUE, ["2026-Q4-7", "2027-Q1-7"], None),
    (Q2_DUE + Q3_DUE, ["2026-Q2-7", "2026-Q3-7"], None)])
def test_nhac_han_khong_lap_va_khong_che_han_sap_toi(monkeypatch, items, ids, more):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/tax/demo/reminders": {"items": items}})
    body = ask("Hạn nộp thuế là khi nào?").json()
    assert [s["id"] for s in body["sources"]] == ids
    assert body["answer"].count("Hạn kê khai thuế kỳ") == 2
    assert (more in body["answer"]) if more else ("hạn khác" not in body["answer"])


def test_nhac_han_chua_ro_chinh_thuc_thi_co_nhan_nhap(monkeypatch):  # app không đọc tax_unverified, chỉ hiện answer
    item = {"id": "x1", "title": "Hạn nộp thuế tháng 11", "due_date": "2026-12-21", "kind": "TAX_PAYMENT"}
    fake_backend(monkeypatch, {"/reminders": {"items": [item]}})
    body = ask("Hạn nộp thuế là khi nào?").json()
    assert body["tax_unverified"] is True and "DRAFT_UNVERIFIED" in body["answer"]


# 14. Hỏi đích danh tháng/quý/năm thì kỳ trả lời phải có đúng ngày đầu và ngày cuối đó
NOV = period("M11", "2026-11", "2026-11-01", "2026-11-30", 0, vat=1111, pit=0)
Q3 = period("Q3", "2026-Q3", "2026-07-01", "2026-09-30", 0, vat=303, pit=0)
YEAR_DONE = {**YEAR, "vat_vnd": 2026, "pit_vnd": 0}
ALL_PERIODS = [YEAR_DONE, Q3, Q4, NOV, DEC]


@pytest.mark.parametrize("periods, question, param, expected", [
    ([Q3], "Thuế tháng 11 bao nhiêu?", None, "Chưa có kỳ thuế cho tháng 11/2026"),  # có quý 4: xem test_thue_thang_khi_chi_co_ky_quy.py
    ([YEAR_DONE], "Thuế quý 4 bao nhiêu?", None, "Chưa có kỳ thuế cho quý 4/2026"),
    ([YEAR_DONE, DEC], "Thuế quý này bao nhiêu?", None, "Chưa có kỳ thuế cho quý 4/2026"),
    ([{**Q4, "start_date": "2026-10-02"}], "Thuế quý 4 bao nhiêu?", None, "Chưa có kỳ thuế cho quý 4/2026"),
    ([YEAR_DONE], "Thuế bao nhiêu?", "2026-Q4", "Chưa có kỳ thuế cho quý 4/2026"),
    (ALL_PERIODS, "Thuế bao nhiêu?", "2026-11", "Kỳ 2026-11 (đang mở): thuế tạm tính 1.111 ₫"),
    (ALL_PERIODS, "Thuế bao nhiêu?", "2026", "Kỳ 2026 (đang mở): thuế tạm tính 2.026 ₫"),
    (ALL_PERIODS, "Thuế kỳ 2026-Q4 bao nhiêu?", None, "Kỳ 2026-Q4 (đang mở)"),
    (ALL_PERIODS, "Thuế kỳ 2026-11 bao nhiêu?", None, "Kỳ 2026-11 (đang mở)"),
    (ALL_PERIODS, "Thuế Q3 bao nhiêu?", None, "Kỳ 2026-Q3 (đang mở)"),
    (ALL_PERIODS, "Thuế quý trước bao nhiêu?", None, "Kỳ 2026-Q3 (đang mở)"),
    (ALL_PERIODS, "Thuế kỳ trước bao nhiêu?", None, "Kỳ 2026-11 (đang mở)"),
    ([DEC], "Thuế kỳ trước bao nhiêu?", None, "Chưa có kỳ thuế trước"),
    (ALL_PERIODS, "Thuế quý 4 năm ngoái bao nhiêu?", None, "Chưa có kỳ thuế cho quý 4/2025"),
    (ALL_PERIODS, "Thuế năm ngoái bao nhiêu?", None, "Chưa có kỳ thuế cho năm 2025"),
    (ALL_PERIODS, "Thuế hôm nay bao nhiêu?", None, "Thuế tính theo kỳ, không theo từng ngày. Kỳ 2026-12 (đang mở)")])
def test_ky_tra_loi_dung_bien_ky_duoc_hoi(monkeypatch, periods, question, param, expected):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/tax/periods": {"items": periods, "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    body = client.post("/ai/ask", json={"question": question, "period": param}, headers=AUTH).json()
    assert body["answer"].startswith(expected)
    assert body["refused"] is expected.startswith("Chưa có")


# 15. Nhãn của câu trả lời ngưỡng theo cả tham số lẫn kỳ cung cấp ytd_revenue_vnd
@pytest.mark.parametrize("extra, label", [
    ({"official": False, "param_status": "DRAFT_UNVERIFIED"}, "(sandbox)"), ({"official": False}, "(sandbox)"),
    ({"param_status": "DRAFT_UNVERIFIED"}, "bản nháp"), ({"param_status": None}, "bản nháp"), ({}, None)])
def test_nhan_cua_ky_cung_cap_ytd(monkeypatch, extra, label):
    params = {**SANDBOX_PARAMS, "status": "APPROVED", "official": True}
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 0), "ytd_revenue_vnd": 900000000, **extra}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": params})
    body = ask(THRESHOLD_Q).json()
    assert "900.000.000 ₫" in body["answer"] and body["tax_unverified"] is (label is not None)
    assert (label in body["answer"] and "DRAFT_UNVERIFIED" in body["answer"]) if label else "DRAFT" not in body["answer"]


def test_hoi_nguong_nam_khac_thi_khong_lay_so_nam_nay(monkeypatch):
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 0), "ytd_revenue_vnd": 900000000}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    body = ask("Doanh thu năm ngoái có vượt ngưỡng không?").json()
    assert body["refused"] is True and "900.000.000" not in body["answer"]


# 16. Trường theo OpenAPI có mặt mà null nghĩa là chưa có số, không lấy tên cũ (v1/v2) thay thế
OLD_NAMES = {"annual_exemption_threshold_vnd": 5000000000, "threshold_vnd": 7000000000,
             "industry_groups": {"SERVICE": {"vat_rate": 0.99, "pit_ratio": 0.99}},
             "rates": {"SERVICE": {"vat": 0.99, "pit_revenue": 0.99}}}


@pytest.mark.parametrize("change, question, expected", [
    ({"annual_threshold_vnd": None}, THRESHOLD_Q, "chưa có ngưỡng doanh thu năm"),
    ({"sectors": None}, RATES_Q, "chưa có tỷ lệ thuế theo ngành"), ({"sectors": []}, RATES_Q, "chưa có tỷ lệ thuế theo ngành"),
    ({"sectors": [{"code": "SERVICE", "vat_rate": None, "vat": 0.99, "pit_rate": None, "pit_ratio": 0.99, "pit_revenue": 0.99}]},
     RATES_Q, "Dịch vụ: GTGT chưa có, TNCN chưa có")])
def test_canonical_null_khong_bi_ten_cu_ghi_de(monkeypatch, change, question, expected):
    fake_backend(monkeypatch, {"/tax/params": {**SANDBOX_PARAMS, **OLD_NAMES, **change}})
    body = ask(question).json()
    assert expected in body["answer"]
    assert "99%" not in body["answer"] and "000.000.000 ₫" not in body["answer"]


def test_v2_null_khong_bi_v1_ghi_de(monkeypatch):
    params = {**HEADER, **OLD_NAMES, "annual_exemption_threshold_vnd": None, "industry_groups": None}
    fake_backend(monkeypatch, {"/tax/params": params})
    assert "7.000.000.000" not in ask(THRESHOLD_Q).json()["answer"]
    assert "99%" not in ask(RATES_Q).json()["answer"]


def test_pit_method_va_kind_null_khong_bi_ten_cu_ghi_de(monkeypatch):
    p = {**period("TP-11", "Tháng 11/2026", "2026-11-01", "2026-11-30", 0, vat=5, pit=6), "pit_method": None, "method": "PROFIT_15"}
    r = {"id": "x", "title": "Việc khác", "due_date": "2026-12-21", "kind": None, "type": "TAX_FILING"}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS,
                               "/reminders": {"items": [r]}})
    assert "15%" not in ask("Thuế kỳ này bao nhiêu?").json()["answer"]
    assert ask("Hạn nộp thuế là khi nào?").json()["refused"] is True


# 17. "Thuế kỳ 2025" là hỏi đích danh kỳ năm; cách nói không hiểu được thì hỏi lại, không trả số của kỳ hiện tại
Y2025 = period("Y25", "2025", "2025-01-01", "2025-12-31", 0, vat=111, pit=0)
DEC_222 = period("M12", "2026-12", "2026-12-01", "2026-12-31", 0, vat=222, pit=0)


@pytest.mark.parametrize("question", ["Thuế kỳ 2025 bao nhiêu?", "Thuế năm 2025 bao nhiêu?", "Thuế kỳ thuế 2025 là bao nhiêu?",
                                      "Thuế 2025 bao nhiêu?", "Thuế kỳ năm 2025?", "Thuế năm ngoái bao nhiêu?"])
def test_nhan_ky_nam(monkeypatch, question):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/tax/periods": {"items": [Y2025, DEC_222], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    body = ask(question).json()
    assert "111 ₫" in body["answer"] and "222 ₫" not in body["answer"]
    assert {s["id"] for s in body["sources"] if s["type"] == "TAX_PERIOD"} == {"Y25"}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [DEC_222], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    body = ask(question).json()
    assert body["refused"] is True and body["answer"].startswith("Chưa có kỳ thuế cho năm 2025")


UNCLEAR = ["kỳ 11", "kỳ 3 năm 2025", "tháng 13", "quý 5", "2 tháng trước", "hai năm trước", "200 ngày qua", "7 ngày qua và tháng trước", "kỳ tới", "tháng ba",
           "tháng 10 đến 12", "quý 1 và quý 2", "năm 2025 và 2026", "cuối năm 2025", "5/11", "ngày 31/2/2026", "mỗi tháng",
           # nhiều khoảng một lúc, hoặc chỉ một phần của khoảng
           "tháng 11 và quý 4", "tháng này và tháng trước", "hôm qua và hôm nay", "kỳ này và kỳ trước", "tháng 12 và năm 2025",
           "năm nay và năm ngoái", "từ tháng 10 đến nay", "từ quý 3 đến nay", "từ đầu tháng 11", "đầu tháng 12", "tuần 2 tháng 12",
           "nửa đầu tháng 12", "trước tháng 11", "ngày 5 tháng này", "thứ 7", "sáng nay", "kỳ trước năm 2025"]


@pytest.mark.parametrize("when", UNCLEAR)
@pytest.mark.parametrize("question", ["Thuế {} bao nhiêu?", "Doanh thu {} bao nhiêu?", "Món nào bán chạy nhất {}?"])
def test_khong_hieu_thoi_gian_thi_hoi_lai(monkeypatch, when, question):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    calls = []
    fake_backend(monkeypatch, {"/tax/periods": {"items": [Y2025, DEC_222], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS,
                               "/reports/daily-profit": {"revenue_vnd": 222, "expense_vnd": 0},
                               "/reports/top-products": {"items": [TEA]}}, calls)
    body = ask(question.format(when)).json()
    assert body["refused"] is True and "chưa hiểu khoảng thời gian" in body["answer"]
    assert calls == []


def test_hoi_ty_le_nam_khac_thi_khong_lay_bo_hien_tai(monkeypatch):
    fake_backend(monkeypatch, {"/tax/params": SANDBOX_PARAMS})
    body = ask("Tỷ lệ thuế theo ngành năm 2025 là bao nhiêu?").json()
    assert body["refused"] is True and "%" not in body["answer"]


# Các cách nói thường gặp không được hỏi lại oan
@pytest.mark.parametrize("question, start, end", [
    ("Lãi từ đầu năm 2026 đến nay bao nhiêu?", "2026-01-01", "2026-12-31"), ("Lãi từ đầu tháng đến nay?", "2026-12-01", "2026-12-31"),
    ("Tính đến hôm nay, tháng này lãi bao nhiêu?", "2026-12-01", "2026-12-31"), ("Lãi hôm nay 20/12 bao nhiêu?", "2026-12-20", "2026-12-20"),
    ("Lãi ngày 5 tháng 11 bao nhiêu?", "2026-11-05", "2026-11-05"), ("Lãi của tôi hôm nay bao nhiêu?", "2026-12-20", "2026-12-20"),
    ("Lãi tháng này so với tháng trước?", "2026-12-01", "2026-12-31"), ("Lãi tháng 12 năm nay?", "2026-12-01", "2026-12-31")])
def test_cach_noi_thuong_gap_van_tra_loi(monkeypatch, question, start, end):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/reports/daily-profit": {"revenue_vnd": 10, "expense_vnd": 4}})
    period_used = ask(question).json()["period"]
    assert (period_used["from"], period_used["to"]) == (start, end)


def test_nguong_cua_nhieu_nam_truoc_thi_hoi_lai(monkeypatch):
    fake_backend(monkeypatch, {"/tax/params": SANDBOX_PARAMS})
    body = ask("Doanh thu 2 năm trước có vượt ngưỡng không?").json()
    assert body["refused"] is True and "chưa hiểu khoảng thời gian" in body["answer"]


# 18. Nhắc hạn: hỏi hạn của một kỳ thì chọn theo kỳ kê khai, chỉ lọc theo ngày đến hạn khi hỏi hạn rơi vào một khoảng
def reminder(label, kind, due, **extra):  # GET /reminders theo OpenAPI
    return {"id": label, "title": "Nhắc kê khai thuế", "kind": "TAX_FILING", "filing_period": kind, "period_label": label,
            "due_date": due, "status": "OPEN", "official": False, "delivered": False, **extra}


R_Q2, R_Q3 = reminder("2026-Q2", "QUARTER", "2026-07-31"), reminder("2026-Q3", "QUARTER", "2026-11-02")
R_Q4, R_M12 = reminder("2026-Q4", "QUARTER", "2027-02-01"), reminder("2026-12", "MONTH", "2027-01-20")
R_Y26 = reminder("2026", "YEAR", "2027-01-31")
R_ALL = [R_Q2, R_Q3, R_Q4, R_M12, R_Y26]


def ask_reminders(monkeypatch, items, question, period_param=None):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/reminders": {"items": items}})
    return client.post("/ai/ask", json={"question": question, "period": period_param}, headers=AUTH).json()


@pytest.mark.parametrize("question, param, ids", [
    ("Hạn nộp thuế cho kỳ 2026-Q4 là khi nào?", None, ["2026-Q4"]), ("Hạn nộp thuế quý 4 là khi nào?", None, ["2026-Q4"]),
    ("Khi nào nộp thuế quý IV?", None, ["2026-Q4"]), ("Hạn nộp thuế quý 4 vào tháng mấy?", None, ["2026-Q4"]),
    ("Hạn nộp thuế là khi nào?", "2026-Q4", ["2026-Q4"]), ("Hạn nộp thuế kỳ 2026-Q3 là khi nào?", None, ["2026-Q3"]),
    ("Hạn nộp thuế tháng 12 là khi nào?", None, ["2026-12"]), ("Hạn nộp thuế năm nay là khi nào?", None, ["2026"]),
    ("Hạn nộp thuế kỳ trước là khi nào?", None, ["2026-Q3"]), ("Hạn nộp thuế kỳ này là khi nào?", None, ["2026-12", "2026", "2026-Q4"]),
    ("Hạn nộp thuế kỳ tới là khi nào?", None, ["2026-12", "2026", "2026-Q4"])])
def test_han_cua_ky_chon_theo_ky_ke_khai(monkeypatch, question, param, ids):
    body = ask_reminders(monkeypatch, R_ALL, question, param)
    assert body["refused"] is False and [s["id"] for s in body["sources"]] == ids
    assert all(f"(kỳ {i})" in body["answer"] for i in ids)


@pytest.mark.parametrize("question, items", [
    ("Hạn nộp thuế cho kỳ 2026-Q4 là khi nào?", [R_Q3]), ("Hạn nộp thuế cho kỳ 2026-Q4 là khi nào?", [R_Q3, R_M12, R_Y26]),
    ("Hạn nộp thuế quý 4 là khi nào?", [R_Q3, {**R_Q4, "status": "COMPLETED"}]),
    ("Hạn nộp thuế quý 4 là khi nào?", [R_Q3, {**R_Q4, "filing_period": "MONTH"}]),     # nhãn và loại kỳ không khớp nhau
    ("Hạn nộp thuế quý 4 là khi nào?", [reminder("Quý 4", "QUARTER", "2026-11-02")]),   # nhãn không ghi năm
    ("Hạn nộp thuế kỳ 2025 là khi nào?", [R_Q3, R_Q4]), ("Hạn nộp thuế kỳ này là khi nào?", [R_Q3])])
def test_khong_co_han_cua_ky_thi_bao_thieu(monkeypatch, question, items):
    body = ask_reminders(monkeypatch, items, question)
    assert body["status"] == "NO_DATA" and body["refused"] is True and body["sources"] == []
    assert body["answer"].startswith("Chưa có nhắc hạn đang mở cho kỳ")
    assert not any(t in body["answer"] for t in ("02/11", "20/01", "31/01", "2026-Q3"))  # không lộ hạn của kỳ khác


@pytest.mark.parametrize("question, ids", [
    ("Quý 4 có hạn nộp thuế nào không?", ["2026-Q3"]), ("Các hạn nộp thuế rơi vào quý 4/2026", ["2026-Q3"]),
    ("Hạn nộp thuế nào đến hạn trong tháng 11?", ["2026-Q3"]), ("Tháng sau có hạn nộp thuế nào không?", ["2026-12", "2026"]),
    ("Hạn nộp thuế ngày 01/02/2027 là của kỳ nào?", ["2026-Q4"])])
def test_hoi_han_roi_vao_mot_khoang_thi_loc_theo_ngay(monkeypatch, question, ids):
    body = ask_reminders(monkeypatch, R_ALL, question)
    assert body["answer"].startswith("Hạn rơi vào ") and [s["id"] for s in body["sources"]] == ids


def test_khong_co_han_trong_khoang_thi_noi_ro(monkeypatch):
    body = ask_reminders(monkeypatch, R_ALL, "Tháng này có hạn nộp thuế nào không?")
    assert body["answer"].startswith("Không có nhắc hạn nào rơi vào tháng 12/2026.")
    assert body["status"] == "NO_DATA" and body["sources"] == []


# Hai kỳ trùng tiêu đề và ngày đến hạn vẫn là hai hạn khác nhau; các mốc báo trước của cùng một kỳ thì gộp lại
@pytest.mark.parametrize("order", [1, -1])
def test_hai_ky_trung_ngay_den_han_khong_bi_gop(monkeypatch, order):
    items = [reminder(label, "QUARTER", "2027-02-01", id=f"{label}-{days}") for label in ("2026-Q3", "2026-Q4") for days in (7, 3, 1)]
    for label in ("2026-Q3", "2026-Q4"):
        body = ask_reminders(monkeypatch, items[::order], f"Hạn nộp thuế kỳ {label} là khi nào?")
        assert [s["params"]["period_label"] for s in body["sources"]] == [label] and "01/02/2027" in body["answer"]
    both = ask_reminders(monkeypatch, items[::order], "Hạn nộp thuế nào rơi vào tháng 2/2027?")
    assert sorted(s["params"]["period_label"] for s in both["sources"]) == ["2026-Q3", "2026-Q4"]


def test_danh_sach_chung_bao_con_han_sap_toi(monkeypatch):
    body = ask_reminders(monkeypatch, R_ALL, "Hạn nộp thuế là khi nào?")
    assert [s["id"] for s in body["sources"]] == ["2026-Q3", "2026-12"] and "Còn 2 hạn sắp tới nữa" in body["answer"]


@pytest.mark.parametrize("when", ["quý 5", "tháng 13", "kỳ 2026-Q5", "kỳ 2026-13", "quý 3 và quý 4", "2 kỳ trước", "tháng 11 và quý 4"])
def test_han_cua_ky_khong_hop_le_thi_hoi_lai(monkeypatch, when):
    body = ask_reminders(monkeypatch, R_ALL, f"Hạn nộp thuế {when} là khi nào?")
    assert body["refused"] is True and "chưa hiểu khoảng thời gian" in body["answer"] and body["sources"] == []


# 19. Dòng tiền: backend có tách CASH/BANK thì trả đủ, chỉ có tổng thì nói rõ là tổng
FLOW = {"date": "2026-12-20", "inflow_vnd": 1000, "outflow_vnd": 200}
SPLIT = {"cash_inflow_vnd": 600, "cash_outflow_vnd": 200, "bank_inflow_vnd": 300, "bank_outflow_vnd": 0}


@pytest.mark.parametrize("item, present, absent", [
    ({**FLOW, **SPLIT}, ["Tiền vào 1.000 ₫, ra 200 ₫", "Tiền mặt: vào 600 ₫, ra 200 ₫.", "Chuyển khoản: vào 300 ₫, ra 0 ₫.", "Phần còn lại"], ["Đây là tổng"]),
    ({**FLOW, **SPLIT, "bank_inflow_vnd": 400}, ["Chuyển khoản: vào 400 ₫, ra 0 ₫."], ["Phần còn lại"]),
    (FLOW, ["Tiền vào 1.000 ₫", "sổ chưa tách riêng tiền mặt"], ["Tiền mặt:"])])
def test_tien_mat_va_chuyen_khoan(monkeypatch, item, present, absent):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/reports/cashflow": {"items": [item]}})
    answer = ask("Tiền mặt hôm nay bao nhiêu?").json()["answer"]
    assert all(t in answer for t in present) and not any(t in answer for t in absent)


@pytest.mark.parametrize("bad", [{"cash_inflow_vnd": None}, {"bank_outflow_vnd": "0"}])
def test_tach_dong_tien_sai_dang_thi_503(monkeypatch, bad):
    fake_backend(monkeypatch, {"/reports/cashflow": {"items": [{**FLOW, **SPLIT, **bad}]}})
    assert ask("Dòng tiền tuần này thế nào?").status_code == 503


# 20. Câu gợi ý sẵn trên màn trợ lý của app phải có câu trả lời đúng ý
def test_cau_goi_y_cua_app(monkeypatch):
    fake_backend(monkeypatch, {"/tax/params": SANDBOX_PARAMS})
    ocr = ask("Cách ghi sổ hóa đơn OCR").json()
    assert ocr["refused"] is False and "bấm xác nhận" in ocr["answer"]
    multi = ask("Hộ kinh doanh đa ngành tính thuế thế nào?").json()
    assert multi["intent"] == "TAX_RATES" and "theo ngành của từng sản phẩm" in multi["answer"]


# 21. Kỳ đã xác nhận trong sandbox: không ghi "đang mở" hay "còn thay đổi", vẫn giữ nhãn sandbox
@pytest.mark.parametrize("extra, text, changing", [
    ({"confirmation_status": "DEMO_CONFIRMED"}, "(đã xác nhận trong sandbox)", False),
    ({"confirmation_status": "DEMO_CONFIRMED", "status": "CONFIRMED"}, "(đã chốt)", False),
    ({"confirmation_status": None}, "(đang mở)", True), ({}, "(đang mở)", True)])
@pytest.mark.parametrize("vat, ytd", [(8000000, 1200000000), (0, 800)])  # có thuế | chưa vượt ngưỡng
def test_trang_thai_xac_nhan_trong_sandbox(monkeypatch, extra, text, changing, vat, ytd):
    p = {**period("Q3", "2026-Q3", "2026-07-01", "2026-09-30", 0, vat=vat, pit=0), "ytd_revenue_vnd": ytd, "official": False, **extra}
    fake_backend(monkeypatch, {"/tax/periods": {"items": [p], "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    answer = ask("Thuế quý 3 bao nhiêu?").json()["answer"]
    assert text in answer and ("còn thay đổi" in answer) is changing
    assert "thử nghiệm (sandbox)" in answer and "DRAFT_UNVERIFIED" in answer
