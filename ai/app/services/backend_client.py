from __future__ import annotations

import json
from datetime import date, timedelta
from pathlib import Path
from typing import Any, Protocol

import httpx

from app.core.config import get_settings, today
from app.core.errors import AIError, provider_unavailable

MOCK_FILE = Path(__file__).resolve().parent.parent / "data" / "mock_backend.json"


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

    def _get(self, path: str, params: dict | None = None) -> Any | None:
        try:
            resp = httpx.get(f"{self._base}{path}", params=params, headers=self._headers, timeout=self._timeout)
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
        # Backend chỉ trả lãi theo từng ngày (?date=), nên gọi từng ngày rồi cộng lại
        rev = exp = 0
        day = start
        while day <= end:
            raw = self._get("/reports/daily-profit", {"date": day.isoformat()}) or {}
            rev += int(raw.get("revenue_vnd", 0))
            exp += int(raw.get("expense_vnd", 0))
            day += timedelta(days=1)
        return _map_profit({"revenue_vnd": rev, "expense_vnd": exp})

    def top_products(self, start: date, end: date, limit: int = 3) -> list[dict]:
        raw = self._get("/reports/top-products", {**self._range(start, end), "limit": limit})
        return _map_top(raw)[:limit]

    def cashflow(self, start: date, end: date) -> dict | None:
        raw = self._get("/reports/cashflow", self._range(start, end))
        items = raw.get("items", []) if isinstance(raw, dict) else []
        cin = sum(int(i.get("inflow_vnd", 0)) for i in items)
        cout = sum(int(i.get("outflow_vnd", 0)) for i in items)
        if not cin and not cout:
            return None
        # Backend không tách tiền mặt / chuyển khoản, chỉ có tổng
        return {"total": {"in_vnd": cin, "out_vnd": cout, "net_vnd": cin - cout}}

    def tax_periods(self) -> list[dict]:
        items, cursor = [], None
        for _ in range(20):  # chặn vòng lặp vô hạn nếu backend trả cursor lỗi
            raw = self._get("/tax/periods", {"cursor": cursor} if cursor else None) or {}
            items += raw.get("items", [])
            cursor = raw.get("next_cursor")
            if not cursor:
                break
        return _map_periods(items)

    def tax_params(self) -> dict | None:
        return _map_params(self._get("/tax/params", {"as_of": today().isoformat()}))

    def reminders(self) -> list[dict]:
        raw = self._get("/reminders")
        if raw is not None:
            return list(raw.get("items", [])) if isinstance(raw, dict) else list(raw)
        # /reminders chưa có ở backend → dùng tạm /tax/demo/reminders
        demo = self._get("/tax/demo/reminders") or {}
        return [
            {"type": "TAX_FILING",
             "title": f"Hạn kê khai thuế kỳ {r.get('period_label', '')}".strip(),
             "due_date": r.get("due_on"),
             "status": r.get("status", "OPEN")}
            for r in demo.get("items", [])
        ]


def _map_periods(items: list[dict]) -> list[dict]:
    """Đổi tên trường cho khớp trợ lý. ytd_revenue_vnd chỉ là CỘNG doanh thu đã có
    của các kỳ cùng năm (không tính thuế, không trái ADR-013)."""
    out = []
    for p in items:
        q = dict(p)
        q.setdefault("pit_method", p.get("method", ""))
        q.setdefault("param_status", "DRAFT_UNVERIFIED")
        if q.get("ytd_revenue_vnd") is None and p.get("end_date"):
            year, end = p["end_date"][:4], p["end_date"]
            q["ytd_revenue_vnd"] = sum(int(x.get("revenue_vnd", 0)) for x in items
                                       if (x.get("end_date") or "")[:4] == year and x["end_date"] <= end)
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
        q["sectors"] = [{"code": code, "vat_rate": r.get("vat", 0), "pit_rate": r.get("pit_revenue", 0)}
                        for code, r in raw["rates"].items()]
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
        "sale_count": int(raw.get("sale_count", 0)),
        "pending_expense_count": int(raw.get("pending_expense_count", 0)),
        "unsynced_sale_count": int(raw.get("unsynced_sale_count", 0)),
    }


def _map_top(raw: Any) -> list[dict]:
    items = raw.get("items", []) if isinstance(raw, dict) else (raw or [])
    return [
        {"product_name": i.get("product_name") or i.get("name", "?"),
         "quantity": int(i.get("quantity", i.get("qty", 0))),
         "revenue_vnd": int(i.get("revenue_vnd", 0))}
        for i in items
    ]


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
