from __future__ import annotations

import json
from datetime import date
from pathlib import Path
from typing import Any, Protocol

import httpx

from app.core.config import get_settings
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
        return _map_profit(self._get("/reports/daily-profit", self._range(start, end)))

    def top_products(self, start: date, end: date, limit: int = 3) -> list[dict]:
        raw = self._get("/reports/top-products", {**self._range(start, end), "limit": limit})
        return _map_top(raw)[:limit]

    def cashflow(self, start: date, end: date) -> dict | None:
        return _map_cashflow(self._get("/reports/cashflow", self._range(start, end)))

    def tax_periods(self) -> list[dict]:
        raw = self._get("/tax/periods")
        items = raw.get("items", raw) if isinstance(raw, dict) else raw
        return list(items or [])

    def tax_params(self) -> dict | None:
        return self._get("/tax/params")

    def reminders(self) -> list[dict]:
        raw = self._get("/reminders")
        items = raw.get("items", raw) if isinstance(raw, dict) else raw
        return list(items or [])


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
         "quantity": int(i.get("quantity", 0)),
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
