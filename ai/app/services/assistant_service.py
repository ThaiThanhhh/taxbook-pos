from __future__ import annotations

import calendar
import re
import unicodedata
from dataclasses import dataclass
from datetime import date, timedelta
from typing import Callable, Optional

from app.core.config import today as get_today
from app.services.backend_client import LedgerDataSource, RangeTooLong
from app.services.rag_service import TaxRAGService

SUGGESTED_QUESTIONS = [
    "Hôm nay lãi bao nhiêu?",
    "Món nào bán chạy nhất tháng này?",
    "Thuế tạm tính kỳ này là bao nhiêu?",
    "Doanh thu năm nay đã gần ngưỡng chưa?",
]

TAX_DISCLAIMER = "Số thuế là tạm tính theo tham số chưa xác minh (DRAFT_UNVERIFIED), chỉ để tham khảo, không thay thế tư vấn thuế."
# App chỉ hiện answer, không đọc disclaimer, nên nhãn nháp/sandbox phải nằm ngay trong câu trả lời
DRAFT_NOTE = " Thông tin thuế này theo bản nháp chưa được duyệt (DRAFT_UNVERIFIED), chỉ để tham khảo."
SANDBOX_NOTE = (" Đây là dữ liệu thuế thử nghiệm (sandbox) theo tham số nháp chưa được duyệt (DRAFT_UNVERIFIED), "
                "không phải số chính thức.")
MOCK_DISCLAIMER = "Đang dùng dữ liệu mô phỏng (chế độ thử nghiệm), không phải sổ thật của hộ."

SECTOR_LABELS = {
    "GOODS_DISTRIBUTION": "Hàng hóa (tạp hóa)",
    "SERVICE": "Dịch vụ",
    "PRODUCTION_TRANSPORT": "Ăn uống, sản xuất, vận tải",
    "OTHER": "Khác",
    "RENTAL_AGENT": "Cho thuê, đại lý",
    "DIGITAL_CONTENT": "Nội dung số",
}

def normalize(text: str) -> str:
    """Chữ thường, bỏ dấu tiếng Việt, giữ chữ số và dấu / - để đọc ngày."""
    text = (text or "").lower().replace("đ", "d")
    text = "".join(c for c in unicodedata.normalize("NFD", text) if unicodedata.category(c) != "Mn")
    text = re.sub(r"[^a-z0-9/\-%\s]", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def vnd(amount: int | float) -> str:
    return f"{int(round(amount)):,}".replace(",", ".") + " ₫"


def pct(rate: float) -> str:
    return f"{rate * 100:.2f}".rstrip("0").rstrip(".").replace(".", ",") + "%"


def dmy(d: date) -> str:
    return d.strftime("%d/%m/%Y")


def has_any(text: str, words: list[str]) -> bool:
    return any(re.search(rf"(?<![a-z0-9]){re.escape(w)}(?![a-z0-9])", text) for w in words)


@dataclass
class Scope:
    start: date
    end: date
    label: str
    explicit: bool

    def as_dict(self) -> dict:
        return {"from": self.start.isoformat(), "to": self.end.isoformat(), "label": self.label}

    def params(self) -> dict:
        return {"from": self.start.isoformat(), "to": self.end.isoformat()}


def _month_scope(y: int, m: int, today: date) -> Scope:
    last = calendar.monthrange(y, m)[1]
    return Scope(date(y, m, 1), date(y, m, last), f"tháng {m:02d}/{y}", True)


def _quarter_scope(y: int, q: int) -> Scope:
    m1 = 3 * (q - 1) + 1
    return Scope(date(y, m1, 1), date(y, m1 + 2, calendar.monthrange(y, m1 + 2)[1]), f"quý {q}/{y}", True)


def parse_period_param(period: str, today: date) -> Scope:
    p = period.strip().upper()
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", p):
        d = date.fromisoformat(p)
        return Scope(d, d, f"ngày {dmy(d)}", True)
    if re.fullmatch(r"\d{4}-Q[1-4]", p):
        return _quarter_scope(int(p[:4]), int(p[-1]))
    if re.fullmatch(r"\d{4}-\d{2}", p):
        return _month_scope(int(p[:4]), int(p[5:]), today)
    y = int(p)
    return Scope(date(y, 1, 1), date(y, 12, 31), f"năm {y}", True)


# Năm viết rời ("kỳ 2025", "quý 4 của năm 2025"); bỏ qua số tiền và số lượng như "2000 đồng", "2024 đơn"
YEAR = r"(?<![\d/-])(20\d{2})(?![\d/-])(?!\s*(?:d|dong|vnd|k|nghin|ngan|tr|trieu|ty|cai|mon|don|ly|kg|chai|hop)\b)"
LAST_YEAR = r"nam ngoai\b|(?<!\d )(?<!hai )(?<!ba )(?<!may )(?<!vai )nam truoc\b|\b(?:thang|quy|q|t) ?\d{1,2} nam truoc\b"
OTHER_PERIOD = "truoc|sau|toi|tiep|kia|mai|dau|cuoi|gieng|chap|mot|hai|ba|bon|tu|nam|bay|tam|chin|muoi"  # "tháng ba", "kỳ tới"
ROMAN = {"i": 1, "ii": 2, "iii": 3, "iv": 4}


def _period_text(question: str) -> str:
    """Đưa các cách nói về thời gian về một kiểu; bỏ vế so sánh ("so với năm ngoái")."""
    q = normalize(question).split("so voi")[0]
    q = re.sub(r"\b(thang|quy|nam|tuan|ky) (?:vua )?(?:roi|qua)\b", r"\1 truoc", q)     # "tháng vừa rồi" → "tháng trước"
    q = re.sub(rf"\b(?:tu dau|trong|ca) (thang|quy|nam|tuan)\b(?! (?:nay|ngoai|\d|(?:{OTHER_PERIOD})\b))", r"\1 nay", q)  # "từ đầu năm"
    return re.sub(r"\bquy (iv|i{1,3})\b", lambda m: f"quy {ROMAN[m.group(1)]}", q)      # "quý IV" → "quý 4"


def parse_scope(question: str, today: date, period: Optional[str] = None) -> Scope:
    if period:
        return parse_period_param(period, today)
    q = _period_text(question)
    years = set(re.findall(YEAR, q))
    last_year = re.search(LAST_YEAR, q)
    year = int(min(years)) if years else today.year - 1 if last_year else today.year  # năm dùng khi tháng/quý không ghi kèm năm

    if "hom qua" in q:
        d = today - timedelta(days=1)
        return Scope(d, d, f"hôm qua ({dmy(d)})", True)
    if "tuan truoc" in q:
        start = today - timedelta(days=today.weekday() + 7)
        return Scope(start, start + timedelta(days=6), f"tuần trước ({dmy(start)}–{dmy(start + timedelta(days=6))})", True)
    if "tuan nay" in q:
        start = today - timedelta(days=today.weekday())
        return Scope(start, start + timedelta(days=6), f"tuần này (từ {dmy(start)})", True)
    if "thang truoc" in q:
        y, m = (today.year, today.month - 1) if today.month > 1 else (today.year - 1, 12)
        return _month_scope(y, m, today)
    if "thang nay" in q:
        return _month_scope(year, today.month, today)

    # Cách ghi như nhãn kỳ thuế của backend: 2026-12-20, 2026-Q4, 2026-12 (nhận cả 2026/12, 2026Q4)
    m = re.search(r"(?<![\d/-])(20\d{2})(?:[/-](\d{2}-\d{2}|0[1-9]|1[0-2])|[/-]?(q[1-4]))(?![\d/-])", q)
    if m:
        try:
            return parse_period_param(f"{m.group(1)}-{m.group(2) or m.group(3)}", today)
        except ValueError:
            pass

    m = re.search(r"(?:ngay\s*)?\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{4}))\b", q) or \
        re.search(r"ngay\s*(\d{1,2})[/-](\d{1,2})\b", q)
    if m:
        try:
            d = date(int(m.group(3)) if m.lastindex and m.lastindex >= 3 and m.group(3) else year,
                     int(m.group(2)), int(m.group(1)))
            return Scope(d, d, f"ngày {dmy(d)}", True)
        except ValueError:
            pass

    m = re.search(r"\bt(?:hang)?\s*(\d{1,2})\b(?:\s*[/-]\s*(\d{4}))?", q)  # "tháng 11", "T11/2026"
    if m and 1 <= int(m.group(1)) <= 12:
        return _month_scope(int(m.group(2) or year), int(m.group(1)), today)

    m = re.search(r"\bq(?:uy)?\s*([1-4])\b(?:\s*[/-]\s*(\d{4}))?", q)  # "quý 4", "Q4/2026"
    if m:
        return _quarter_scope(int(m.group(2) or year), int(m.group(1)))
    this_quarter = (today.month - 1) // 3 + 1
    if "quy nay" in q:
        return _quarter_scope(year, this_quarter)
    if "quy truoc" in q:
        return _quarter_scope(today.year, this_quarter - 1) if this_quarter > 1 else _quarter_scope(today.year - 1, 4)
    m = re.search(r"(?<![\d/-])(0?[1-9]|1[0-2])[/-](20\d{2})(?![\d/-])", q)  # 11/2026
    if m:
        return _month_scope(int(m.group(2)), int(m.group(1)), today)

    if years or last_year or "nam nay" in q:  # "năm 2025", "kỳ 2025", "năm ngoái"
        return Scope(date(year, 1, 1), date(year, 12, 31), f"năm {year}", True)

    if "hom nay" in q:
        return Scope(today, today, f"hôm nay ({dmy(today)})", True)
    return Scope(today, today, f"hôm nay ({dmy(today)})", False)


def unclear_period(question: str, scope: Scope) -> bool:
    """Câu hỏi có nhắc tới thời gian nhưng parse_scope không hiểu hết ("tháng 13", "2 tháng trước", "kỳ 11", "quý 1 và 2").
    Khi đó phải hỏi lại, không được lấy số của hôm nay hay kỳ hiện tại để trả lời."""
    q = _period_text(question)
    one_of_each = (YEAR, r"\bt(?:hang)?\s*(\d{1,2})\b", r"\bq(?:uy)?\s*(\d)\b", r"(?<!\d)(\d{1,2}/\d{1,2})(?!\d)")
    if any(len(set(re.findall(p, q))) > 1 for p in one_of_each):
        return True  # hỏi nhiều kỳ một lúc
    if re.search(r"\b(?:thang|quy|q|t)\s*\d{1,2}\s*(?:den|toi|va|-)\s*\d{1,2}(?![\d/-])|\bngay\s*\d{1,2}\s*(?:den|toi|va)\s*\d", q):
        return True  # "tháng 10 đến 12"
    if re.search(r"(?:(?<!thang )(?<!quy )(?<!\bq )(?<!\bt )\b\d{1,2}|\b(?:hai|ba|bon|may|vai)) (?:ngay|tuan|thang|quy|nam|ky) truoc\b", q):
        return True  # "2 tháng trước" không phải "tháng trước"
    if scope.explicit and (scope.start.month, scope.start.day, scope.end.month, scope.end.day) != (1, 1, 12, 31):
        return False
    # Không nhận ra kỳ nào, hoặc mới chỉ nhận ra năm: phần còn lại không được nhắc tới kỳ khác
    q = re.sub(rf"(?:\bnam )?{YEAR}|{LAST_YEAR}|\bnam nay\b", "_nam_", q)
    unit = r"(?:ngay|tuan|thang|quy|nam|ky)"
    return bool(re.search(rf"\b(?:{unit}|q|t)\s*\d|\d\s*{unit}\b|\d/\d|\b20\d{{2}}[/-]\d"
                          rf"|\b(?:{unit}|hom) (?:{OTHER_PERIOD})\b|\b(?:dau|cuoi|giua) (?:thang|quy|nam|tuan|_nam_)"
                          r"|\b(?:moi|tung|hang|theo) (?:ngay|tuan|thang|nam)\b", q))


def detect_intent(question: str) -> str:
    raw = (question or "").lower()
    q = normalize(question)

    if has_any(q, ["ho khac", "quan khac", "cua hang khac", "doi thu", "quan ben canh", "nha ben canh", "hang xom"]):
        return "OTHER_HOUSEHOLD"
    if has_any(q, ["thue", "nop"]) and re.search(r"(neu|gia su|gia dinh|tinh thu)\b.*\d", q):
        return "TAX_WHAT_IF"
    if re.search(r"\bhan\b", q) or has_any(q, ["khi nao nop", "bao gio nop", "thoi han", "lich nop", "het han"]):
        if has_any(q, ["thue", "khai", "nop", "to khai"]):
            return "TAX_DEADLINE"
    if has_any(q, ["nguong", "1 ty", "mot ty"]):
        return "TAX_THRESHOLD"
    if has_any(q, ["ty le", "thue suat", "phan tram", "bao nhieu %"]) and has_any(q, ["thue", "gtgt", "tncn", "nganh"]):
        return "TAX_RATES"
    if has_any(q, ["cach tinh", "phuong phap", "so sach", "mau so", "chot ky", "quy dinh", "luat", "hoa don dien tu",
                   "may tinh tien", "duoc tru", "khoa so", "to khai"]):
        return "REGULATION"
    if has_any(q, ["thue", "gtgt", "tncn", "nop bao nhieu"]):
        return "TAX_AMOUNT"
    if has_any(q, ["ban chay", "mon nao", "mat hang nao", "san pham nao", "top", "ban nhieu nhat"]):
        return "TOP_PRODUCTS"
    if has_any(q, ["dong tien", "tien mat", "chuyen khoan", "tien vao", "tien ra"]):
        return "CASHFLOW"
    if any(w in raw for w in ["lãi", "lời", "lỗ", "lợi nhuận"]) or has_any(
            q, ["loi nhuan", "lai bao nhieu", "lai duoc", "lai hay lo", "lo bao nhieu", "bi lo", "loi bao nhieu", "tien lai"]):
        return "PROFIT"
    if has_any(q, ["doanh thu", "ban duoc", "thu duoc", "chi phi", "chi bao nhieu", "chi tieu", "tien hang"]):
        return "REVENUE_EXPENSE"
    if has_any(q, ["chao", "xin chao", "hello", "hi", "giup", "lam duoc gi", "huong dan", "tro ly"]):
        return "HELP"
    return "OUT_OF_SCOPE"


def _asks_previous_period(question: str) -> bool:
    q = _period_text(question)
    return bool(re.search(r"(?<!\d )(?<!hai )(?<!ba )(?<!may )(?<!vai )\bky truoc\b(?! (?:nua|do))", q))


class LedgerAssistantService:
    _rag: Optional[TaxRAGService] = None

    @classmethod
    def rag(cls) -> TaxRAGService:
        if cls._rag is None:
            cls._rag = TaxRAGService()
        return cls._rag

    @staticmethod
    def suggestions() -> list[str]:
        return list(SUGGESTED_QUESTIONS)

    @classmethod
    def answer(cls, question: str, ds: Optional[LedgerDataSource] = None, period: Optional[str] = None) -> dict:
        today = get_today()
        intent = detect_intent(question)
        scope = parse_scope(question, today, period)
        handler: Callable = getattr(cls, f"_h_{intent.lower()}")
        previous_tax_period = intent == "TAX_AMOUNT" and _asks_previous_period(question)
        if intent in cls.PERIOD_INTENTS and not period and not previous_tax_period and unclear_period(question, scope):
            handler = cls._ask_period
        result = handler(question=question, ds=ds, scope=scope, today=today)
        result.setdefault("intent", intent)
        result.setdefault("sources", [])
        result.setdefault("tax_unverified", False)
        result["is_mock"] = bool(ds is not None and getattr(ds, "is_mock", False) and result["sources"])
        notes = []
        if result["tax_unverified"]:
            notes.append(TAX_DISCLAIMER)
        if result["is_mock"]:
            notes.append(MOCK_DISCLAIMER)
        result["disclaimer"] = " ".join(notes) or None
        result.setdefault("suggested_questions", cls.suggestions()[:3])
        if result.get("period") is None and result["sources"] and intent in {"PROFIT", "REVENUE_EXPENSE", "TOP_PRODUCTS", "CASHFLOW"}:
            result["period"] = scope.as_dict()
        return cls._to_contract(result)

    # ---- hình dạng theo api/openapi.yaml (AskResponse, AnswerSource) ------ #
    SOURCE_FIELDS = {
        "REPORT": ["revenue_vnd", "expense_vnd", "profit_vnd"],
        "LEDGER": ["amount_vnd"],
        "CASHFLOW": ["inflow_vnd", "outflow_vnd"],
        "TAX_PERIOD": ["vat_vnd", "pit_vnd", "ytd_revenue_vnd", "status"],
        "TAX_PARAMS": ["annual_threshold_vnd", "sectors"],
        "REMINDER": ["title", "due_date"],
        "REGULATION": ["content"],
    }

    @classmethod
    def _to_contract(cls, result: dict) -> dict:
        """Thêm các trường bắt buộc theo hợp đồng: refused, refusal_reason, sources[].id, sources[].fields."""
        if result["intent"] == "TOP_PRODUCTS":
            fields_override = ["name", "qty", "revenue_vnd"]
        else:
            fields_override = None
        for src in result["sources"]:
            p = src.get("params") or {}
            if "id" not in src:
                if p.get("period_id") or p.get("id") or p.get("version"):
                    src["id"] = str(p.get("period_id") or p.get("id") or p.get("version"))
                elif p.get("from"):
                    src["id"] = f"{src['type'].lower()}:{p['from']}:{p.get('to', p['from'])}"
                else:
                    src["id"] = src["type"].lower()
            if "fields" not in src:
                src["fields"] = list(fields_override if fields_override and src["type"] == "REPORT"
                                     else cls.SOURCE_FIELDS.get(src["type"], []))
        refused = result["status"] in ("NO_DATA", "OUT_OF_SCOPE")
        result["refused"] = refused
        result["refusal_reason"] = result["answer"] if refused else None
        return result

    # ---- không hiểu khoảng thời gian được hỏi ---------------------------- #
    PERIOD_INTENTS = {"PROFIT", "REVENUE_EXPENSE", "TOP_PRODUCTS", "CASHFLOW", "TAX_AMOUNT"}

    @staticmethod
    def _ask_period(today: date, **_) -> dict:
        return {"status": "NO_DATA",
                "answer": "Mình chưa hiểu khoảng thời gian bạn hỏi. Bạn hỏi từng kỳ và ghi rõ giúp mình, "
                          f"ví dụ: ngày {dmy(today)}, tháng {today:%m/%Y}, quý {(today.month - 1) // 3 + 1}/{today.year} hoặc năm {today.year}."}

    # ---- khoảng thời gian chưa tới -------------------------------------- #
    @staticmethod
    def _future(scope: Scope, today: date, screen: str = "M-60") -> Optional[dict]:
        if scope.start > today:
            src = {"type": "REPORT", "label": f"Báo cáo {scope.label}", "screen": screen, "params": scope.params()}
            return {"status": "NO_DATA", "answer": f"Chưa tới {scope.label} nên chưa có số liệu.",
                    "sources": [src], "period": scope.as_dict()}
        return None

    @staticmethod
    def _clip(scope: Scope, today: date) -> Scope:
        label = scope.label
        if scope.end > today and scope.start < today:
            label = f"{label} (đến {today:%d/%m})"
        return Scope(scope.start, min(scope.end, today), label, scope.explicit)

    # ---- số liệu bán hàng ------------------------------------------------ #
    @classmethod
    def _profit_like(cls, ds: LedgerDataSource, scope: Scope, today: date, mode: str) -> dict:
        if (fut := cls._future(scope, today, "M-60")):
            return fut
        s = cls._clip(scope, today)
        report_src = {"type": "REPORT", "label": f"Báo cáo lãi {scope.label}", "screen": "M-60", "params": s.params()}
        try:
            r = ds.profit_report(s.start, s.end)
        except RangeTooLong:
            return {"status": "NO_DATA",
                    "answer": f"Khoảng {scope.label} quá dài để cộng từng ngày. Bạn hỏi theo tháng hoặc quý giúp mình nhé.",
                    "sources": [report_src], "period": scope.as_dict()}
        if r is None:
            return {"status": "NO_DATA", "answer": f"Chưa có số liệu bán hàng hay chi phí {scope.label}.",
                    "sources": [report_src], "period": scope.as_dict()}

        label = s.label[0].upper() + s.label[1:]
        if mode == "PROFIT":
            p = r["profit_vnd"]
            head = f"{label} {'lãi' if p >= 0 else 'lỗ'} {vnd(abs(p))}"
            answer = f"{head} (doanh thu {vnd(r['revenue_vnd'])} − chi phí {vnd(r['expense_vnd'])})."
        else:
            orders = f" từ {r['sale_count']} đơn" if r.get("sale_count") is not None else ""
            answer = f"{label}: doanh thu {vnd(r['revenue_vnd'])}{orders}, chi phí {vnd(r['expense_vnd'])}."
        extras = []
        if r.get("pending_expense_count"):
            extras.append(f"Chưa tính {r['pending_expense_count']} chi phí đang Chờ xác nhận.")
        if r.get("unsynced_sale_count"):
            extras.append(f"Chưa gồm {r['unsynced_sale_count']} đơn chưa đồng bộ.")
        sources = [report_src, {"type": "LEDGER", "label": f"Sổ thu chi {scope.label}", "screen": "M-50", "params": s.params()}]
        return {"status": "ANSWERED", "answer": " ".join([answer, *extras]), "sources": sources, "period": scope.as_dict()}

    @classmethod
    def _h_profit(cls, ds, scope, today, **_):
        return cls._profit_like(ds, scope, today, "PROFIT")

    @classmethod
    def _h_revenue_expense(cls, ds, scope, today, **_):
        return cls._profit_like(ds, scope, today, "REVENUE_EXPENSE")

    @classmethod
    def _h_top_products(cls, ds, scope, today, **_):
        if (fut := cls._future(scope, today, "M-60")):
            return fut
        s = cls._clip(scope, today)
        src = {"type": "REPORT", "label": f"Top bán chạy {scope.label}", "screen": "M-60", "params": s.params()}
        items = ds.top_products(s.start, s.end, limit=3)
        if not items:
            return {"status": "NO_DATA", "answer": f"Chưa có đơn bán nào {scope.label}.", "sources": [src]}
        listing = "; ".join(f"{i + 1}. {it['product_name']}: {it['quantity']} đã bán, {vnd(it['revenue_vnd'])}"
                            for i, it in enumerate(items))
        return {"status": "ANSWERED", "answer": f"Bán chạy nhất {scope.label}: {listing}.", "sources": [src]}

    @classmethod
    def _h_cashflow(cls, ds, scope, today, **_):
        if (fut := cls._future(scope, today, "M-61")):
            return fut
        s = cls._clip(scope, today)
        src = {"type": "CASHFLOW", "label": f"Dòng tiền {scope.label}", "screen": "M-61", "params": s.params()}
        cf = ds.cashflow(s.start, s.end)
        if cf is None:
            return {"status": "NO_DATA", "answer": f"Chưa có tiền vào/ra {scope.label}.", "sources": [src]}
        if "total" in cf:  # backend thật: chỉ có tổng, không tách tiền mặt / chuyển khoản
            t = cf["total"]
            answer = (f"Dòng tiền {scope.label}: Tiền vào {vnd(t['in_vnd'])}, ra {vnd(t['out_vnd'])}, "
                      f"chênh lệch {vnd(t['net_vnd'])}.")
            return {"status": "ANSWERED", "answer": answer, "sources": [src]}
        c, b = cf["cash"], cf["bank"]
        answer = (f"Dòng tiền {scope.label}: Tiền mặt vào {vnd(c['in_vnd'])}, ra {vnd(c['out_vnd'])}, "
                  f"dư {vnd(c['net_vnd'])}. Chuyển khoản vào {vnd(b['in_vnd'])}, ra {vnd(b['out_vnd'])}, "
                  f"dư {vnd(b['net_vnd'])}.")
        return {"status": "ANSWERED", "answer": answer, "sources": [src]}

    # ---- thuế ------------------------------------------------------------ #
    @staticmethod
    def _pick_period(periods: list[dict], scope: Scope, today: date) -> Optional[dict]:
        """Các kỳ có thể chồng nhau (năm, quý, tháng).
        - Hỏi đích danh tháng/quý/năm: chỉ lấy kỳ có đúng ngày đầu và ngày cuối đó, không lấy kỳ dài hay ngắn hơn thay thế.
        - Hỏi theo ngày/tuần (không có kỳ thuế như vậy): lấy kỳ ngắn nhất chứa khoảng đó.
        - Hỏi chung chung ("kỳ này"): kỳ chứa hôm nay, ưu tiên kỳ đã có số thuế."""
        def not_calculated(p: dict) -> bool:
            return p.get("vat_vnd") is None or p.get("pit_vnd") is None

        def days(p: dict) -> timedelta:
            return date.fromisoformat(p["end_date"]) - date.fromisoformat(p["start_date"])

        start, end = ((scope.start, scope.end) if scope.explicit else (today, today))
        if end - start >= timedelta(days=27):  # tháng, quý, năm
            same = [p for p in periods if (p["start_date"], p["end_date"]) == (start.isoformat(), end.isoformat())]
            return min(same, key=not_calculated, default=None)
        covering = [p for p in periods if p["start_date"] <= start.isoformat() and end.isoformat() <= p["end_date"]]
        if covering or scope.explicit:
            return min(covering, key=lambda p: (days(p), not_calculated(p)) if scope.explicit else (not_calculated(p), days(p)),
                       default=None)
        return LedgerAssistantService._last_ended(periods, today)

    @staticmethod
    def _last_ended(periods: list[dict], today: date) -> Optional[dict]:
        """Kỳ kết thúc gần nhất trước hôm nay (không lấy kỳ chưa bắt đầu)."""
        ended = [p for p in periods if p["end_date"] < today.isoformat()]
        return max(ended, key=lambda p: (p["end_date"], p["start_date"]), default=None)

    @staticmethod
    def _params_src(params: dict) -> dict:
        return {"type": "TAX_PARAMS",
                "label": f"Bộ tham số thuế {params.get('version', '?')} ({params.get('status', 'chưa rõ trạng thái')})",
                "screen": "M-90", "params": {"version": params.get("version")}}

    @staticmethod
    def _draft_note(params: dict, period: Optional[dict] = None) -> str:
        """Nhãn cho dữ liệu thuế chưa chính thức; rỗng khi tham số đã được duyệt."""
        if params.get("official") is False or (period or {}).get("official") is False:
            return SANDBOX_NOTE
        statuses = [params.get("status"), (period or {}).get("param_status", params.get("status"))]
        return "" if all(s in ("APPROVED", "VERIFIED") for s in statuses) else DRAFT_NOTE

    @staticmethod
    def _no_params(params: Optional[dict] = None, missing: str = "") -> dict:
        if params:  # có bộ tham số nhưng backend để trống mục cần dùng
            return {"status": "NO_DATA", "sources": [LedgerAssistantService._params_src(params)],
                    "answer": f"Bộ tham số thuế {params.get('version')} chưa có {missing} nên chưa trả lời được câu này."}
        return {"status": "NO_DATA", "answer": "Chưa có tham số thuế đang hiệu lực nên chưa trả lời được câu này.",
                "sources": [{"type": "TAX_PARAMS", "label": "Tham số thuế", "screen": "M-90", "params": {}}]}

    @classmethod
    def _h_tax_amount(cls, question, ds, scope, today, **_):
        previous = _asks_previous_period(question) and not scope.explicit
        periods = ds.tax_periods()
        period = cls._last_ended(periods, today) if previous else cls._pick_period(periods, scope, today)
        if period is None:
            return {"status": "NO_DATA",
                    "answer": f"Chưa có kỳ thuế {'cho ' + scope.label if scope.explicit else 'trước' if previous else 'nào'} để xem số thuế.",
                    "sources": [{"type": "TAX_PERIOD", "label": "Thuế tạm tính", "screen": "M-70", "params": {}}]}

        if period.get("vat_vnd") is None or period.get("pit_vnd") is None:  # kỳ chưa được tính, không coi là 0
            lbl = period.get("label") or f"{period.get('start_date')} – {period.get('end_date')}"
            return {"status": "NO_DATA",
                    "answer": f"Kỳ {lbl} chưa được tính thuế nên chưa có số thuế tạm tính.",
                    "sources": [{"type": "TAX_PERIOD", "label": f"Thuế tạm tính kỳ {lbl}", "screen": "M-70",
                                 "params": {"period_id": period.get("id")}}]}
        params = ds.tax_params() or {}
        note = cls._draft_note(params, period)
        if params.get("id") and period.get("param_set_id") and params["id"] != period["param_set_id"]:
            # Kỳ gắn bộ tham số khác: không lấy ngưỡng của bộ hiện tại để giải thích, và chưa chắc bộ kia đã duyệt
            params, note = {}, note or DRAFT_NOTE
        status_vi = {"DRAFT": "đang mở", "CONFIRMED": "đã chốt"}.get(period.get("status", ""), period.get("status", ""))
        label = period.get("label") or f"{period.get('start_date')} – {period.get('end_date')}"
        vat, pit = int(period["vat_vnd"]), int(period["pit_vnd"])
        ytd = period.get("ytd_revenue_vnd")
        threshold = params.get("annual_threshold_vnd")

        if vat + pit == 0 and ytd is not None and threshold and ytd <= threshold:
            answer = (f"Kỳ {label} ({status_vi}): thuế tạm tính 0 ₫ vì doanh thu từ đầu năm {vnd(ytd)} "
                      f"chưa vượt ngưỡng {vnd(threshold)}. Chi tiết theo ngành vẫn xem được ở màn Thuế.")
        else:
            method = {"RATIO_REVENUE": "theo tỷ lệ trên doanh thu", "PROFIT_15": "15% trên lợi nhuận",
                      "RATIO": "theo tỷ lệ trên phần doanh thu vượt ngưỡng", "INCOME": "theo lợi nhuận"}.get(
                period.get("pit_method", ""), "")
            answer = (f"Kỳ {label} ({status_vi}): thuế tạm tính {vnd(vat + pit)}, gồm GTGT {vnd(vat)} và "
                      f"TNCN {vnd(pit)}{' (' + method + ')' if method else ''}.")
        if scope.explicit and (period["start_date"], period["end_date"]) != (scope.start.isoformat(), scope.end.isoformat()):
            answer = f"Thuế tính theo kỳ, không theo từng ngày. {answer}"
        elif not scope.explicit and not previous and period["end_date"] < today.isoformat():
            answer = f"Chưa có kỳ thuế cho hôm nay, đây là kỳ gần nhất đã kết thúc. {answer}"
        if period.get("status") == "DRAFT":
            answer += " Số này còn thay đổi cho tới khi chốt kỳ."
        answer += note

        sources = [
            {"type": "TAX_PERIOD", "label": f"Thuế tạm tính kỳ {label}", "screen": "M-70", "params": {"period_id": period.get("id")}},
            {"type": "TAX_PERIOD", "label": f"Bảng tính thuế theo ngành kỳ {label}", "screen": "M-71", "params": {"period_id": period.get("id")}},
        ]
        if params:
            sources.append(cls._params_src(params))
        return {"status": "ANSWERED", "answer": answer, "sources": sources, "tax_unverified": bool(note),
                "period": {"from": period.get("start_date"), "to": period.get("end_date"), "label": label}}

    @classmethod
    def _h_tax_threshold(cls, ds, scope, today, **_):
        params = ds.tax_params()
        if not params or not params.get("annual_threshold_vnd"):
            return cls._no_params(params, "ngưỡng doanh thu năm")
        if scope.explicit and scope.start.year != today.year:
            return {"status": "NO_DATA", "sources": [cls._params_src(params)],
                    "answer": f"Mình chỉ so được ngưỡng với doanh thu của năm {today.year}, chưa xem được {scope.label}."}
        threshold = int(params["annual_threshold_vnd"])
        note = cls._draft_note(params)
        warn = float(params.get("warn_ratio", 0.8))
        sources = [cls._params_src(params)]
        period = cls._pick_period(ds.tax_periods(), Scope(today, today, "", False), today)
        end = (period or {}).get("end_date") or ""
        # Kỳ gần nhất thuộc năm khác thì lũy kế của kỳ đó không phải doanh thu năm nay
        if not period or period.get("ytd_revenue_vnd") is None or end[:4] != str(today.year):
            return {"status": "ANSWERED", "tax_unverified": bool(note), "sources": sources,
                    "answer": f"Ngưỡng doanh thu năm trong bộ tham số thuế là {vnd(threshold)}. "
                              f"Chưa có số doanh thu từ đầu năm để so sánh.{note}"}
        note = cls._draft_note(params, period)  # doanh thu lũy kế lấy từ kỳ này → kỳ là sandbox/nháp thì câu trả lời cũng vậy
        ytd = int(period["ytd_revenue_vnd"])
        ratio = ytd / threshold
        upto = f" (đến {dmy(date.fromisoformat(end))})" if end < today.isoformat() else ""
        answer = f"Doanh thu từ đầu năm{upto} {vnd(ytd)}, bằng {pct(ratio)} ngưỡng {vnd(threshold)}."
        if ratio >= 1:
            days = params.get("einvoice_register_days")
            answer += (" Hộ đã vượt ngưỡng: hóa đơn điện tử trở thành bắt buộc"
                       + (f", cần đăng ký trong {days} ngày." if days else "."))
        elif ratio >= warn:
            answer += f" Đã gần ngưỡng (từ {pct(warn)}), nên chuẩn bị hóa đơn điện tử. Còn {vnd(threshold - ytd)} nữa là chạm ngưỡng."
        else:
            answer += f" Còn {vnd(threshold - ytd)} nữa là chạm ngưỡng."
        sources.insert(0, {"type": "TAX_PERIOD", "label": "Doanh thu từ đầu năm (Thuế tạm tính)", "screen": "M-70",
                           "params": {"period_id": period.get("id")}})
        return {"status": "ANSWERED", "answer": answer + note, "sources": sources, "tax_unverified": bool(note)}

    @classmethod
    def _rates_text(cls, params: dict) -> str:
        def p(x):
            return pct(x) if x is not None else "chưa có"
        parts = [f"{SECTOR_LABELS.get(s['code'], s.get('name', s['code']))}: GTGT {p(s.get('vat_rate'))}, TNCN {p(s.get('pit_rate'))}"
                 for s in params.get("sectors", [])]
        return "; ".join(parts)

    @classmethod
    def _h_tax_rates(cls, ds, scope, today, **_):
        params = ds.tax_params()
        if not params or not params.get("sectors"):
            return cls._no_params(params, "tỷ lệ thuế theo ngành")
        if scope.explicit and scope.start.year != today.year:
            return {"status": "NO_DATA", "sources": [cls._params_src(params)],
                    "answer": f"Mình chỉ xem được bộ tham số thuế đang áp dụng, chưa xem được tỷ lệ của {scope.label}."}
        answer = (f"Tỷ lệ thuế theo ngành trong bộ tham số {params.get('version')}: {cls._rates_text(params)}. "
                  "Thuế tính theo ngành của từng sản phẩm, không theo ngành chung của hộ.")
        note = cls._draft_note(params)
        return {"status": "ANSWERED", "answer": answer + note, "sources": [cls._params_src(params)],
                "tax_unverified": bool(note)}

    @classmethod
    def _h_tax_what_if(cls, ds, **_):
        params = ds.tax_params()
        base = ("Trợ lý chỉ trả lời theo số liệu thật trong sổ, không tự tính thuế cho số giả định, "
                "vì số thuế chỉ được tính trên máy chủ theo bộ tham số gắn với kỳ.")
        if not params or not params.get("annual_threshold_vnd") or not params.get("sectors"):
            return {"status": "ANSWERED", "answer": base + " Bạn xem màn Thuế tạm tính để biết số của kỳ hiện tại.",
                    "sources": [{"type": "TAX_PERIOD", "label": "Thuế tạm tính", "screen": "M-70", "params": {}}]}
        answer = (f"{base} Để tự ước lượng: ngưỡng doanh thu năm là {vnd(params['annual_threshold_vnd'])}; "
                  f"tỷ lệ theo ngành: {cls._rates_text(params)}. Màn Bảng tính thuế (M-71) có so sánh hai cách tính TNCN.")
        note = cls._draft_note(params)
        return {"status": "ANSWERED", "answer": answer + note, "sources": [cls._params_src(params)],
                "tax_unverified": bool(note)}

    @classmethod
    def _h_tax_deadline(cls, ds, scope, today, **_):
        items = [r for r in ds.reminders()
                 if r.get("type") in ("TAX_FILING", "TAX_PAYMENT") and r.get("status", "OPEN") == "OPEN" and r.get("due_date")]
        if not items:
            return {"status": "NO_DATA", "answer": "Hiện chưa có nhắc hạn kê khai hay nộp thuế nào.",
                    "sources": [{"type": "REMINDER", "label": "Nhắc hạn và thông báo", "screen": "M-74", "params": {}}]}
        deadlines: dict[tuple, dict] = {}  # mỗi mốc báo trước (7, 3, 1 ngày) là một nhắc riêng → cùng một hạn chỉ hiện một lần
        for r in sorted(items, key=lambda r: r["due_date"]):
            deadlines.setdefault((r["type"], r.get("title"), r["due_date"]), r)
        lead = ""
        if scope.explicit:  # hỏi hạn của một kỳ: hạn thuộc kỳ đó hoặc rơi vào khoảng đó, không có thì nói rõ
            def about(r: dict) -> bool:
                p = parse_scope(r.get("period_label") or r.get("title") or "", today)
                return (p.explicit and scope.start <= p.start and p.end <= scope.end) or \
                    scope.start <= date.fromisoformat(r["due_date"]) <= scope.end
            matched = {k: r for k, r in deadlines.items() if about(r)}
            if matched:
                deadlines = matched
            else:
                lead = f"Chưa có nhắc hạn cho {scope.label}. Các hạn khác: "
        overdue = [r for r in deadlines.values() if r["due_date"] < today.isoformat()]
        upcoming = [r for r in deadlines.values() if r["due_date"] >= today.isoformat()]
        # Tối đa 2 hạn: hạn quá gần nhất và hạn sắp tới, để hạn cũ không che hạn sắp tới
        late = overdue[-1:] if upcoming else overdue[-2:]
        shown = (late + upcoming)[:2]
        lines, sources = [], []
        for r in shown:
            d = date.fromisoformat(r["due_date"])
            left = (d - today).days
            when = f"còn {left} ngày" if left > 0 else ("hôm nay" if left == 0 else f"đã quá {-left} ngày")
            title = r.get("title", r["type"])
            lines.append(f"{title}: {dmy(d)} ({when})")
            keys = ("id", "filing_period", "period_label", "due_date", "official")
            sources.append({"type": "REMINDER", "label": title, "screen": "M-74",
                            "params": {k: r[k] for k in keys if r.get(k) is not None}})
        answer = lead + ". ".join(lines) + "."
        if len(overdue) > len(late):
            answer += f" Còn {len(overdue) - len(late)} hạn khác đã quá ngày, bạn xem ở màn Nhắc hạn."
        if any(r.get("official") is False for r in shown):
            answer += " Đây là lịch nhắc thử nghiệm (sandbox), chưa phải lịch chính thức của cơ quan thuế."
        elif not all(r.get("official") is True for r in shown):
            answer += DRAFT_NOTE
        return {"status": "ANSWERED", "answer": answer, "sources": sources,
                "tax_unverified": not all(r.get("official") is True for r in shown)}

    # ---- quy định (RAG) -------------------------------------------------- #
    @classmethod
    def _h_regulation(cls, question, **_):
        docs = cls.rag().truy_xuat(question, so_ket_qua=2)
        if not docs:
            return {"status": "NO_DATA",
                    "answer": "Mình chưa có thông tin chắc chắn cho câu này trong tài liệu quy định của app. "
                              "Bạn nên hỏi kế toán hoặc cơ quan thuế.",
                    "sources": [{"type": "REGULATION", "label": "Kho quy định thuế của app (tax-rules)",
                                 "screen": None, "params": {}}]}
        top = docs[0]
        sources = [{"type": "REGULATION", "label": f"{d['title']} — {d['source']}", "screen": None,
                    "params": {"id": d["id"]}} for d in docs]
        draft = any(d.get("status") == "DRAFT_UNVERIFIED" for d in docs)
        return {"status": "ANSWERED", "answer": top["content"] + (DRAFT_NOTE if draft else ""), "sources": sources,
                "tax_unverified": draft}

    # ---- trợ giúp / ngoài phạm vi ---------------------------------------- #
    @classmethod
    def _h_help(cls, **_):
        return {"status": "HELP",
                "answer": "Mình trả lời được: lãi, doanh thu, chi phí theo ngày/tháng; món bán chạy; dòng tiền; "
                          "thuế tạm tính của kỳ; còn bao xa tới ngưỡng doanh thu; hạn kê khai. Bạn muốn xem gì?",
                "suggested_questions": cls.suggestions()}

    @classmethod
    def _h_out_of_scope(cls, **_):
        return {"status": "OUT_OF_SCOPE",
                "answer": "Xin lỗi, câu này nằm ngoài phạm vi của trợ lý. Mình chỉ trả lời về sổ bán hàng, "
                          "chi phí, báo cáo và thuế tạm tính của hộ bạn.",
                "suggested_questions": cls.suggestions()}

    @classmethod
    def _h_other_household(cls, **_):
        return {"status": "OUT_OF_SCOPE",
                "answer": "Trợ lý chỉ xem được số liệu của hộ bạn, không xem được số liệu của hộ hay cửa hàng khác.",
                "suggested_questions": cls.suggestions()}
