from __future__ import annotations

import asyncio
import json
import ssl
import time
from datetime import date, timedelta
from functools import lru_cache
from pathlib import Path
from typing import Any, Callable, Protocol

import httpx

from app.core.config import get_settings, today
from app.core.errors import AIError, provider_unavailable

MOCK_FILE = Path(__file__).resolve().parent.parent / "data" / "mock_backend.json"

MAX_REPORT_DAYS = 92      # quá số ngày này thì không gọi daily-profit từng ngày (tránh vượt timeout Gateway)
REPORT_WORKERS = 8        # số lần gọi daily-profit chạy song song
QUERY_BUDGET_S = 10.0     # tổng thời gian đọc backend cho một câu hỏi (Gateway chỉ đợi 15 giây)


@lru_cache(maxsize=1)
def _tls() -> ssl.SSLContext:
    """Đọc chứng chỉ TLS một lần rồi dùng lại. Có máy tốn vài trăm ms mỗi lần đọc, trừ thẳng vào QUERY_BUDGET_S."""
    return httpx.create_ssl_context()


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
        """Gọi song song, trả kết quả đúng thứ tự. Khi hàm này kết thúc (kể cả khi lỗi) thì không còn request nào chạy."""
        loop = asyncio.new_event_loop()  # không dùng asyncio.run vì nó đợi cả luồng phân giải tên miền, có thể quá deadline
        try:
            return loop.run_until_complete(self._gather(path, params_list))
        finally:
            loop.run_until_complete(loop.shutdown_asyncgens())
            loop.close()

    async def _gather(self, path: str, params_list: list[dict | None]) -> list[Any | None]:
        slots = asyncio.Semaphore(REPORT_WORKERS)
        async with httpx.AsyncClient(verify=_tls()) as client:
            left = self._remaining()
            tasks = [asyncio.create_task(self._fetch(client, slots, path, p)) for p in params_list]
            try:
                return await asyncio.wait_for(asyncio.gather(*tasks), left)
            except asyncio.TimeoutError:
                raise _too_slow()
            finally:  # hết giờ hoặc một request lỗi → hủy hẳn các request còn lại và đợi chúng đóng kết nối
                for t in tasks:
                    t.cancel()
                await asyncio.gather(*tasks, return_exceptions=True)

    def _remaining(self) -> float:
        left = self._deadline - time.monotonic()
        if left <= 0:
            raise _too_slow()
        return left

    async def _fetch(self, client: httpx.AsyncClient, slots: asyncio.Semaphore, path: str, params: dict | None) -> Any | None:
        try:
            async with slots:
                resp = await client.get(f"{self._base}{path}", params=params, headers=self._headers,
                                        timeout=min(self._timeout, self._remaining()))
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
        return [{"product_name": _text(i, "name"), "quantity": _money(i, "qty"), "revenue_vnd": _money(i, "revenue_vnd")}
                for i in _items(raw)][:limit]

    def cashflow(self, start: date, end: date) -> dict | None:
        raw = self._get("/reports/cashflow", self._range(start, end))
        items = _items(raw)
        cin = sum(_money(i, "inflow_vnd") for i in items)
        cout = sum(_money(i, "outflow_vnd") for i in items)
        if not cin and not cout:
            return None
        out = {"total": {"in_vnd": cin, "out_vnd": cout, "net_vnd": cin - cout}}
        split = {k: (f"{k}_inflow_vnd", f"{k}_outflow_vnd") for k in ("cash", "bank")}
        if any(f in i for i in items for pair in split.values() for f in pair):  # bản backend cũ chỉ có tổng
            for k, (fin, fout) in split.items():
                a, b = sum(_money(i, fin) for i in items), sum(_money(i, fout) for i in items)
                out[k] = {"in_vnd": a, "out_vnd": b, "net_vnd": a - b}
        return out

    def tax_periods(self) -> list[dict]:
        items, cursor, seen = [], None, set()
        for _ in range(20):  # chặn vòng lặp vô hạn
            raw = self._get("/tax/periods", {"cursor": cursor} if cursor else None)
            if raw is None:
                break
            items += _items(raw)
            cursor = _text(raw, "next_cursor", required=False)
            if not cursor or cursor in seen:  # backend trả lại cursor cũ → dừng, không đọc trùng trang
                break
            seen.add(cursor)
        return list({p["id"]: p for p in _map_periods(items)}.values())

    def tax_params(self) -> dict | None:
        return _map_params(self._get("/tax/params", {"as_of": today().isoformat()}))

    def reminders(self) -> list[dict]:
        raw = self._get("/reminders")
        if raw is not None:
            return [{**r, "id": _text(r, "id"), "type": _first(r, ("kind", "type"), dict.get), "title": _text(r, "title"),
                     "due_date": _day(r, "due_date")} for r in _items(raw)]
        # /reminders chưa có ở backend → dùng tạm /tax/demo/reminders
        demo = self._get("/tax/demo/reminders")
        return [
            {"id": _text(r, "id"),
             "type": "TAX_FILING",
             "title": f"Hạn kê khai thuế kỳ {_text(r, 'period_label')}",
             "filing_period": _text(r, "filing_period", required=False),
             "period_label": r["period_label"],
             "due_date": _day(r, "due_on"),
             "status": _text(r, "status", required=False) or "OPEN",
             "official": r.get("official") is True}
            for r in (_items(demo) if demo is not None else [])
        ]


def _too_slow() -> AIError:
    return provider_unavailable("Máy chủ sổ sách trả lời quá lâu, vui lòng thử lại hoặc hỏi khoảng ngắn hơn.")


def _bad_data() -> AIError:
    return provider_unavailable("Máy chủ sổ sách trả thiếu số liệu, vui lòng thử lại sau.")


# Đọc trường bắt buộc: thiếu, null hoặc sai kiểu là lỗi nguồn (503), không đoán và không để lỗi 500.
def _items(raw: Any) -> list[dict]:
    items = raw.get("items") if isinstance(raw, dict) else None
    if not isinstance(items, list) or not all(isinstance(i, dict) for i in items):
        raise _bad_data()
    return items


def _read(row: Any, field: str, valid: Callable[[Any], bool], required: bool) -> Any:
    value = row.get(field) if isinstance(row, dict) else None
    if value is None and not required:
        return None
    if not valid(value):
        raise _bad_data()
    return value


def _money(row: Any, field: str, required: bool = True) -> int | None:
    return _read(row, field, lambda v: type(v) is int, required)  # số 0 vẫn hợp lệ


def _text(row: Any, field: str, required: bool = True) -> str | None:
    return _read(row, field, lambda v: isinstance(v, str) and v.strip() != "", required)


def _rate(row: Any, field: str) -> float | None:
    return _read(row, field, lambda v: type(v) in (int, float), required=False)


def _flag(row: Any, field: str) -> bool | None:
    return _read(row, field, lambda v: isinstance(v, bool), required=False)


def _day(row: Any, field: str) -> str:
    value = _text(row, field)
    try:
        return date.fromisoformat(value).isoformat()
    except ValueError:
        raise _bad_data()


def _map_periods(items: list[dict]) -> list[dict]:
    """Đổi tên trường cho khớp trợ lý. Số tiền giữ nguyên của backend (kể cả 0), thiếu thì để None.
    Không tự cộng doanh thu các kỳ thành ytd_revenue_vnd vì không chắc đã đủ từ đầu năm."""
    return [{"id": _text(p, "id"),
             "label": _text(p, "label"),
             "start_date": _day(p, "start_date"),
             "end_date": _day(p, "end_date"),
             "status": _text(p, "status"),
             "confirmation_status": _text(p, "confirmation_status", required=False),
             "vat_vnd": _money(p, "vat_vnd", required=False),
             "pit_vnd": _money(p, "pit_vnd", required=False),
             "ytd_revenue_vnd": _money(p, "ytd_revenue_vnd", required=False),
             "pit_method": _first(p, ("pit_method", "method"), lambda r, f: _text(r, f, required=False)) or "",
             "param_set_id": _text(p, "param_set_id", required=False),
             **({"param_status": _text(p, "param_status", required=False)} if "param_status" in p else {}),
             "official": _flag(p, "official")}
            for p in items]


def _first(row: dict, fields: tuple[str, ...], read: Callable[..., Any]) -> Any:
    """Đọc trường đầu tiên có mặt theo thứ tự ưu tiên. Trường ưu tiên có mặt mà null nghĩa là backend chưa có số:
    trả None, không lấy tên cũ thay thế và không đổi thành 0."""
    return next((read(row, f) for f in fields if f in row), None)


def _map_params(raw: Any) -> dict | None:
    """Backend trả tham số thuế theo 3 dạng, trường theo OpenAPI được ưu tiên:
    - TaxSandboxReadParameter: annual_threshold_vnd, sectors[{code, vat_rate, pit_rate}], official=false
    - v2: annual_exemption_threshold_vnd, industry_groups{vat_rate, pit_ratio}
    - v1: threshold_vnd, rates{vat, pit_revenue} (bản cũ ghi pit_ratio)"""
    if raw is None:
        return None
    out = {"id": _text(raw, "id", required=False),
           "version": _text(raw, "version"),
           "status": _text(raw, "status", required=False) or "DRAFT_UNVERIFIED",
           "official": _flag(raw, "official"),
           "annual_threshold_vnd": _first(raw, ("annual_threshold_vnd", "annual_exemption_threshold_vnd", "threshold_vnd"),
                                          lambda r, f: _money(r, f, required=False)),
           "sectors": _map_sectors(raw)}
    for field in ("warn_ratio", "einvoice_register_days"):  # tùy chọn, có thì dùng
        if (value := _rate(raw, field)) is not None:
            out[field] = value
    return out


def _map_sectors(raw: dict) -> list[dict]:
    if "sectors" in raw:  # có mặt mà null/rỗng → chưa có tỷ lệ, không lấy industry_groups/rates thay thế
        rows = _items({"items": raw["sectors"]}) if raw["sectors"] is not None else []
    else:
        by_code = _first(raw, ("industry_groups", "rates"), lambda r, f: _read(
            r, f, lambda v: isinstance(v, dict) and all(isinstance(g, dict) for g in v.values()), required=False))
        rows = [{**g, "code": code} for code, g in (by_code or {}).items()]
    return [{"code": _text(r, "code"),
             "vat_rate": _first(r, ("vat_rate", "vat"), _rate),
             "pit_rate": _first(r, ("pit_rate", "pit_ratio", "pit_revenue"), _rate)} for r in rows]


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
