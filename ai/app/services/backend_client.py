from __future__ import annotations
 
import json
import time
from concurrent.futures import FIRST_EXCEPTION, ThreadPoolExecutor, wait
from datetime import date, timedelta
from pathlib import Path
from typing import Any, Protocol
 
import httpx
 
from app.core.config import get_settings, today
from app.core.errors import AIError, provider_unavailable
 
MOCK_FILE = Path(__file__).resolve().parent.parent / "data" / "mock_backend.json"
 
MAX_REPORT_DAYS = 92      # quá số ngày này thì không gọi daily-profit từng ngày (tránh vượt timeout Gateway)
REPORT_WORKERS = 8        # số lần gọi daily-profit chạy song song
QUERY_BUDGET_S = 10.0     # tổng thời gian đọc backend cho một câu hỏi (Gateway chỉ đợi 15 giây)
 
 
class RangeTooLong(Exception):
    """Khoảng ngày dài hơn MAX_REPORT_DAYS; backend chưa có API tổng hợp theo khoảng."""
 
 
class LedgerDataSource(Protocol):
    is_mock: bool
 
    def profit_report(self, start: date, end: date) -> dict | None: ...
    def top_products(self, start: date, end: date, limit: int = 3) -> list[dict]: ...
    def cashflow(self, start: date, end: date) -> dict | None: ...
    def tax_periods(self) -> list[dict]: ...
    def tax_params(self) -> dict | None: ...
    def reminders(self) -> list[dict]: ...
 
 
class BackendClient:
    """Gọi API backend bằng token của người dùng."""
 
    is_mock = False
 
    def __init__(self, authorization: str):
        s = get_settings()
        self._base = s.backend_api_url
        self._timeout = s.backend_timeout_s
        self._headers = {"Accept": "application/json", "Authorization": authorization}
        self._deadline = time.monotonic() + QUERY_BUDGET_S  # mỗi câu hỏi tạo một client → một deadline chung
 
    def _get(self, path: str, params: dict | None = None) -> Any | None:
        return self._get_all(path, [params])[0]
 
    def _get_all(self, path: str, params_list: list[dict | None]) -> list[Any | None]:
        """Gọi song song, trả kết quả đúng thứ tự. Hết deadline hoặc có request lỗi thì báo lỗi ngay,
        không đợi các request còn chạy (chúng tự dừng theo timeout riêng, kết quả bị bỏ)."""
        pool = ThreadPoolExecutor(max_workers=min(REPORT_WORKERS, len(params_list)))
        try:
            futures = [pool.submit(self._fetch, path, p) for p in params_list]
            done, not_done = wait(futures, timeout=self._remaining(), return_when=FIRST_EXCEPTION)
            for f in done:
                f.result()  # ném lại lỗi của request, nếu có
            if not_done:
                raise _too_slow()
            return [f.result() for f in futures]
        finally:
            pool.shutdown(wait=False, cancel_futures=True)
 
    def _remaining(self) -> float:
        left = self._deadline - time.monotonic()
        if left <= 0:
            raise _too_slow()
        return left
 
    def _fetch(self, path: str, params: dict | None) -> Any | None:
        timeout = min(self._timeout, self._remaining())
        try:
            resp = httpx.get(f"{self._base}{path}", params=params, headers=self._headers, timeout=timeout)
        except httpx.HTTPError:
            raise provider_unavailable("Chưa kết nối được máy chủ sổ sách, vui lòng thử lại hoặc xem báo cáo thủ công.")
        if resp.status_code == 401:
            raise AIError(401, "UNAUTHENTICATED", "Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại.")
        if resp.status_code == 403:
            raise AIError(403, "FORBIDDEN", "Tài khoản của bạn không có quyền xem số liệu này.")
        if resp.status_code == 404:
            return None
        if resp.status_code >= 400:
            raise provider_unavailable("Máy chủ sổ sách đang lỗi, vui lòng thử lại sau.")
        try:
            return resp.json()
        except ValueError:
            raise provider_unavailable("Máy chủ sổ sách trả dữ liệu không đọc được.")
 
    @staticmethod
    def _range(start: date, end: date) -> dict:
        return {"from": start.isoformat(), "to": end.isoformat()}
 
    def profit_report(self, start: date, end: date) -> dict | None:
        # Backend chỉ trả lãi theo từng ngày (?date=): gọi song song từng ngày rồi cộng lại.
        days = [start + timedelta(days=i) for i in range((end - start).days + 1)]
        if len(days) > MAX_REPORT_DAYS:
            raise RangeTooLong()
 
        rows = self._get_all("/reports/daily-profit", [{"date": d.isoformat()} for d in days])
        # Thiếu một ngày hoặc một trường thì báo lỗi, không cộng tiếp (tránh trả tổng thiếu)
        rev = sum(_money(r, "revenue_vnd") for r in rows)
        exp = sum(_money(r, "expense_vnd") for r in rows)
        return _map_profit({"revenue_vnd": rev, "expense_vnd": exp})
 
    def top_products(self, start: date, end: date, limit: int = 3) -> list[dict]:
        raw = self._get("/reports/top-products", {**self._range(start, end), "limit": limit})
        return [{"product_name": i.get("name", "?"), "quantity": _money(i, "qty"), "revenue_vnd": _money(i, "revenue_vnd")}
                for i in _items(raw)][:limit]
 
    def cashflow(self, start: date, end: date) -> dict | None:
        raw = self._get("/reports/cashflow", self._range(start, end))
        items = _items(raw)
        cin = sum(_money(i, "inflow_vnd") for i in items)
        cout = sum(_money(i, "outflow_vnd") for i in items)
        if not cin and not cout:
            return None
        # Backend không tách tiền mặt / chuyển khoản, chỉ có tổng
        return {"total": {"in_vnd": cin, "out_vnd": cout, "net_vnd": cin - cout}}
 
    def tax_periods(self) -> list[dict]:
        items, cursor, seen = [], None, set()
        for _ in range(20):  # chặn vòng lặp vô hạn
            raw = self._get("/tax/periods", {"cursor": cursor} if cursor else None) or {}
            items += raw.get("items", [])
            cursor = raw.get("next_cursor")
            if not cursor or cursor in seen:  # backend trả lại cursor cũ → dừng, không đọc trùng trang
                break
            seen.add(cursor)
        unique = list({p.get("id") or f"{p.get('start_date')}:{p.get('end_date')}": p for p in items}.values())
        return _map_periods(unique)
 
    def tax_params(self) -> dict | None:
        return _map_params(self._get("/tax/params", {"as_of": today().isoformat()}))
 
    def reminders(self) -> list[dict]:
        raw = self._get("/reminders")
        if raw is not None:
            items = raw.get("items", []) if isinstance(raw, dict) else raw
            return [{**r, "type": r.get("type") or r.get("kind")} for r in items]  # openapi đặt tên là "kind"
        # /reminders chưa có ở backend → dùng tạm /tax/demo/reminders
        demo = self._get("/tax/demo/reminders") or {}
        return [
            {"id": r.get("id"),
             "type": "TAX_FILING",
             "title": f"Hạn kê khai thuế kỳ {r.get('period_label', '')}".strip(),
             "filing_period": r.get("filing_period"),
             "period_label": r.get("period_label"),
             "due_date": r.get("due_on"),
             "status": r.get("status", "OPEN"),
             "official": bool(r.get("official", False))}
            for r in demo.get("items", [])
        ]
 
 
def _too_slow() -> AIError:
    return provider_unavailable("Máy chủ sổ sách trả lời quá lâu, vui lòng thử lại hoặc hỏi khoảng ngắn hơn.")
 
 
def _items(raw: Any) -> list[dict]:
    if not isinstance(raw, dict) or not isinstance(raw.get("items"), list):
        raise provider_unavailable("Máy chủ sổ sách trả thiếu số liệu, vui lòng thử lại sau.")
    return raw["items"]
 
 
def _money(row: Any, field: str) -> int:
    """Đọc số nguyên bắt buộc. Số 0 hợp lệ; thiếu trường, null hoặc sai kiểu là lỗi nguồn, không coi là 0."""
    value = row.get(field) if isinstance(row, dict) else None
    if type(value) is not int:
        raise provider_unavailable("Máy chủ sổ sách trả thiếu số liệu, vui lòng thử lại sau.")
    return value
 
 
def _map_periods(items: list[dict]) -> list[dict]:
    """Đổi tên trường cho khớp trợ lý. ytd_revenue_vnd giữ nguyên của backend (kể cả 0);
    thiếu thì để thiếu, không tự cộng các kỳ vì không chắc đã đủ từ đầu năm."""
    out = []
    for p in items:
        q = dict(p)
        q.setdefault("pit_method", p.get("method", ""))
        q.setdefault("param_status", "DRAFT_UNVERIFIED")
        out.append(q)
    return out
 
 
def _map_params(raw: Any) -> dict | None:
    if not isinstance(raw, dict):
        return None
    q = dict(raw)
    q.setdefault("status", "DRAFT_UNVERIFIED")
    if "annual_threshold_vnd" not in q and raw.get("threshold_vnd") is not None:
        q["annual_threshold_vnd"] = int(raw["threshold_vnd"])
    if "sectors" not in q and isinstance(raw.get("rates"), dict):
        q["sectors"] = [{"code": code, "vat_rate": r.get("vat"), "pit_rate": r.get("pit_revenue")}
                        for code, r in raw["rates"].items()]
    # Tham số v2 (tax-parameter.schema.v2.ts)
    if "annual_threshold_vnd" not in q and raw.get("annual_exemption_threshold_vnd") is not None:
        q["annual_threshold_vnd"] = int(raw["annual_exemption_threshold_vnd"])
    if "sectors" not in q and isinstance(raw.get("industry_groups"), dict):
        q["sectors"] = [{"code": code, "vat_rate": g.get("vat_rate"), "pit_rate": g.get("pit_ratio")}
                        for code, g in raw["industry_groups"].items()]
    return q
 
 
def _map_profit(raw: Any) -> dict | None:
    """Chuẩn hóa về: revenue_vnd, expense_vnd, profit_vnd, sale_count, pending_expense_count, unsynced_sale_count."""
    if not isinstance(raw, dict):
        return None
    if not raw.get("sale_count") and not raw.get("revenue_vnd") and not raw.get("expense_vnd"):
        return None  # không có giao dịch → "Chưa có số liệu", không trả 0 (UC-13)
    rev = int(raw.get("revenue_vnd", 0))
    exp = int(raw.get("expense_vnd", 0))
    return {
        "revenue_vnd": rev,
        "expense_vnd": exp,
        "profit_vnd": int(raw.get("profit_vnd", rev - exp)),
        "sale_count": int(raw["sale_count"]) if raw.get("sale_count") is not None else None,
        "pending_expense_count": int(raw.get("pending_expense_count", 0)),
        "unsynced_sale_count": int(raw.get("unsynced_sale_count", 0)),
    }
 
 
def _map_cashflow(raw: Any) -> dict | None:
    if not isinstance(raw, dict):
        return None
    out = {}
    for key in ("cash", "bank"):
        g = raw.get(key) or {}
        cin, cout = int(g.get("in_vnd", 0)), int(g.get("out_vnd", 0))
        out[key] = {"in_vnd": cin, "out_vnd": cout, "net_vnd": int(g.get("net_vnd", cin - cout))}
    if not any(v["in_vnd"] or v["out_vnd"] for v in out.values()):
        return None
    return out
 
 
class MockBackendClient:
    is_mock = True
 
    def __init__(self, path: Path = MOCK_FILE):
        with open(path, encoding="utf-8") as f:
            self._d = json.load(f)
 
    def _days(self, start: date, end: date) -> list[dict]:
        return [x for x in self._d["daily"] if start.isoformat() <= x["date"] <= end.isoformat()]
 
    def profit_report(self, start: date, end: date) -> dict | None:
        days = self._days(start, end)
        if not days:
            return None
        rev = sum(x["revenue_vnd"] for x in days)
        exp = sum(x["expense_vnd"] for x in days)
        return _map_profit({
            "revenue_vnd": rev, "expense_vnd": exp, "sale_count": sum(x["sale_count"] for x in days),
            "pending_expense_count": self._d.get("pending_expense_count", 0),
            "unsynced_sale_count": self._d.get("unsynced_sale_count", 0),
        })
 
    def top_products(self, start: date, end: date, limit: int = 3) -> list[dict]:
        agg: dict[str, dict] = {}
        for day in self._days(start, end):
            for it in day["items"]:
                a = agg.setdefault(it["product_name"], {"product_name": it["product_name"], "quantity": 0, "revenue_vnd": 0})
                a["quantity"] += it["quantity"]
                a["revenue_vnd"] += it["revenue_vnd"]
        return sorted(agg.values(), key=lambda x: (-x["quantity"], -x["revenue_vnd"]))[:limit]
 
    def cashflow(self, start: date, end: date) -> dict | None:
        days = self._days(start, end)
        return _map_cashflow({
            "cash": {"in_vnd": sum(x["cash_in_vnd"] for x in days), "out_vnd": sum(x["cash_out_vnd"] for x in days)},
            "bank": {"in_vnd": sum(x["bank_in_vnd"] for x in days), "out_vnd": sum(x["bank_out_vnd"] for x in days)},
        })
 
    def tax_periods(self) -> list[dict]:
        return list(self._d.get("tax_periods", []))
 
    def tax_params(self) -> dict | None:
        return self._d.get("tax_params")
 
    def reminders(self) -> list[dict]:
        return list(self._d.get("reminders", []))
 
 
def get_data_source(authorization: str | None) -> LedgerDataSource:
    if get_settings().use_mock:
        return MockBackendClient()
    if not authorization or not authorization.lower().startswith("bearer "):
        raise AIError(401, "UNAUTHENTICATED", "Thiếu token đăng nhập.")
    return BackendClient(authorization)
 