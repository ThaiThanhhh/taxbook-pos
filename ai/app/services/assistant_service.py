from __future__ import annotations

import calendar
import json
import re
import unicodedata
from dataclasses import dataclass
from datetime import date, timedelta
from pathlib import Path
from typing import Callable, Optional

from app.core.config import today as get_today
from app.core.errors import AIError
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
NEXT_YEAR = r"\bnam ketiep\b"
OTHER_PERIOD = "truoc|ketiep|sau|toi|tiep|kia|mai|dau|cuoi|gieng|chap|mot|hai|ba|bon|tu|nam|bay|tam|chin|muoi"  # "tháng ba", "kỳ tới"
ROMAN = {"i": 1, "ii": 2, "iii": 3, "iv": 4}
UNIT = r"(?:ngay|tuan|thang|quy|nam|ky)"
# "2 tháng trước" không phải "tháng trước"
MANY_AGO = rf"(?:(?<!thang )(?<!quy )(?<!\bq )(?<!\bt )\b\d{{1,2}}|\b(?:hai|ba|bon|may|vai)) {UNIT} (?:truoc|ketiep)\b"
# "7 ngày qua", "30 ngày gần đây": tính cả hôm nay, giống bộ lọc "7 ngày qua" của app
LAST_DAYS = r"(?<![\d/-])\b(\d{1,2}|bay|ba muoi) ngay (?:vua )?(?:qua|gan day|gan nhat|vua roi)\b"
# Từng khoảng thời gian (trừ năm) được nhắc trong câu
MENTION = (r"(?<![\d/-])(?:20\d{2}[/-]\d{2}-\d{2}|20\d{2}[/-]?q[1-4]|20\d{2}[/-](?:0[1-9]|1[0-2])"
           r"|\d{1,2}[/-]\d{1,2}(?:[/-]20\d{2})?|(?:0?[1-9]|1[0-2])[/-]20\d{2})(?![\d/-])"
           r"|\b(?:t(?:hang)?|q(?:uy)?) ?\d{1,2}\b(?: ?[/-] ?20\d{2})?"
           r"|\b(?:thang|quy|tuan) (?:nay|truoc|ketiep)\b|\bhom (?:nay|qua)\b")
# Chỉ hỏi một buổi hoặc một thứ trong tuần: đọc trên câu còn dấu vì "tối nay" và "tôi hôm nay" bỏ dấu là giống nhau
DAY_PART = (r"\b(?:sáng|trưa|chiều|tối|đêm) (?:nay|qua|hôm|mai)\b|\bbuổi (?:sáng|trưa|chiều|tối)\b|\b(?:trua|chieu) nay\b"
            r"|(?<!chạy )(?<!nhiều )(?<!đứng )\bthứ (?:[2-7]|hai|ba|tư|năm|sáu|bảy)\b|\bchủ nhật\b|\bchu nhat\b")


def _period_text(question: str) -> str:
    """Đưa các cách nói về thời gian về một kiểu; bỏ vế so sánh ("so với năm ngoái")."""
    raw = unicodedata.normalize("NFC", question or "").lower()
    # Làm trước khi bỏ dấu, vì khi đó "tháng sau" giống "tháng sáu", "tới" giống "tôi"
    raw = re.sub(r"\b(tuần|tháng|quý|năm|kỳ) (?:sắp )?(?:tới|sau|tiếp theo|kế tiếp|tiếp)\b(?! (?:khi|đó|nay))", r"\1 ketiep", raw)
    raw = re.sub(r"\b(?:tính )?(?:đến|tới|den) (?:hôm nay|hom nay|nay|bây giờ|giờ|hiện tại)\b", " ", raw)  # "từ đầu năm đến nay"
    q = normalize(re.sub(r"\btới\b", "đến", raw)).split("so voi")[0]
    q = re.sub(r"\b(?:ngay|mung) (\d{1,2}) thang (\d{1,2})\b(?: nam (20\d{2})\b)?",          # "ngày 20 tháng 12" → "ngày 20/12"
               lambda m: f"ngay {m.group(1)}/{m.group(2)}" + (f"/{m.group(3)}" if m.group(3) else ""), q)
    q = re.sub(r"\b(thang|quy|nam|tuan|ky) (?:vua )?(?:roi|qua)\b", r"\1 truoc", q)     # "tháng vừa rồi" → "tháng trước"
    q = re.sub(rf"\b(?:tu dau|trong|ca) (thang|quy|nam|tuan)\b(?! (?:nay|ngoai|\d|(?:{OTHER_PERIOD})\b))", r"\1 nay", q)  # "từ đầu năm"
    return re.sub(r"\bquy (iv|i{1,3})\b", lambda m: f"quy {ROMAN[m.group(1)]}", q)      # "quý IV" → "quý 4"


def parse_scope(question: str, today: date, period: Optional[str] = None) -> Scope:
    if period:
        return parse_period_param(period, today)
    q = _period_text(question)
    years = set(re.findall(YEAR, q))
    last_year = re.search(LAST_YEAR, q)
    next_year = re.search(NEXT_YEAR, q)
    # năm dùng khi tháng/quý không ghi kèm năm
    year = int(min(years)) if years else today.year - 1 if last_year else today.year + 1 if next_year else today.year

    m = re.search(LAST_DAYS, q)
    if m and (n := int({"bay": 7, "ba muoi": 30}.get(m.group(1), m.group(1)))) > 0:
        start = today - timedelta(days=n - 1)
        return Scope(start, today, f"{n} ngày qua ({dmy(start)}–{dmy(today)})", True)
    if "hom qua" in q:
        d = today - timedelta(days=1)
        return Scope(d, d, f"hôm qua ({dmy(d)})", True)
    if "tuan truoc" in q:
        start = today - timedelta(days=today.weekday() + 7)
        return Scope(start, start + timedelta(days=6), f"tuần trước ({dmy(start)}–{dmy(start + timedelta(days=6))})", True)
    if "tuan nay" in q:
        start = today - timedelta(days=today.weekday())
        return Scope(start, start + timedelta(days=6), f"tuần này (từ {dmy(start)})", True)
    if "tuan ketiep" in q:
        start = today - timedelta(days=today.weekday() - 7)
        return Scope(start, start + timedelta(days=6), f"tuần sau ({dmy(start)}–{dmy(start + timedelta(days=6))})", True)
    if "thang truoc" in q:
        y, m = (today.year, today.month - 1) if today.month > 1 else (today.year - 1, 12)
        return _month_scope(y, m, today)
    if "thang nay" in q:
        return _month_scope(year, today.month, today)
    if "thang ketiep" in q:
        return _month_scope(today.year + today.month // 12, today.month % 12 + 1, today)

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
    if "quy ketiep" in q:
        return _quarter_scope(today.year + this_quarter // 4, this_quarter % 4 + 1)
    m = re.search(r"(?<![\d/-])(0?[1-9]|1[0-2])[/-](20\d{2})(?![\d/-])", q)  # 11/2026
    if m:
        return _month_scope(int(m.group(2)), int(m.group(1)), today)

    if years or last_year or next_year or "nam nay" in q:  # "năm 2025", "kỳ 2025", "năm ngoái"
        return Scope(date(year, 1, 1), date(year, 12, 31), f"năm {year}", True)

    if "hom nay" in q:
        return Scope(today, today, f"hôm nay ({dmy(today)})", True)
    return Scope(today, today, f"hôm nay ({dmy(today)})", False)


def _several_or_partial(question: str, scope: Scope, today: date) -> bool:
    """Câu hỏi nhắc nhiều khoảng thời gian, hoặc chỉ một phần của khoảng mà parse_scope hiểu ("đầu tháng 12", "từ tháng 10 đến nay")."""
    q = _period_text(question)
    if re.search(DAY_PART, unicodedata.normalize("NFC", question).lower()):
        return True
    if re.search(r"(?<!dau )\btu (?:dau )?(?:(?:ngay|tuan|thang|quy|nam|ky|hom)\b|q ?\d|t ?\d|\d{1,2}[/-]\d)", q):
        if scope.end < today:
            return True  # "từ tháng 10 đến nay" không phải chỉ tháng 10; "từ đầu tháng này" thì đúng là tháng này
        q = re.sub(r"\btu dau\b", " ", q)
    if re.search(MANY_AGO, q):
        return True
    if re.search(LAST_DAYS, q) and (re.search(MENTION, rest := re.sub(LAST_DAYS, " ", q)) or re.search(YEAR, rest)
                                    or re.search(r"\bnam (?:nay|truoc|ngoai)\b", rest)):
        return True  # "7 ngày qua và tháng trước"
    one_of_each = (YEAR, r"\bt(?:hang)?\s*(\d{1,2})\b", r"\bq(?:uy)?\s*(\d)\b", r"(?<!\d)(\d{1,2}/\d{1,2})(?!\d)")
    if any(len(set(re.findall(p, q))) > 1 for p in one_of_each):
        return True  # "quý 1 và quý 2"
    scopes = [parse_scope(f"ngày {m}" if re.fullmatch(r"\d{1,2}[/-]\d{1,2}", m) else m, today) for m in re.findall(MENTION, q)]
    if len({(s.start, s.end) for s in scopes}) > 1:
        return True  # "tháng 11 và quý 4", "hôm qua và hôm nay"
    years = {int(y) for y in re.findall(YEAR, q)}
    years |= {today.year + d for p, d in ((r"\bnam nay\b", 0), (LAST_YEAR, -1), (NEXT_YEAR, 1)) if re.search(p, q)}
    if len(years) > 1 or (scopes and re.search(r"\b(?:va|hoac|hay|cung) (?:ca )?(?:nam\b|20\d{2}\b)", q)):
        return True  # "năm nay và năm ngoái", "tháng 12 và năm 2025"
    if re.search(r"\bky (?:truoc|ketiep)\b", q) and (scope.explicit or re.search(r"\bky (?:nay|hien tai)\b", q)):
        return True  # "kỳ này và kỳ trước"
    return bool(re.search(
        r"\b(?:thang|quy|q|t)\s*\d{1,2}\s*(?:den|va|-)\s*\d{1,2}(?![\d/-])|\bngay\s*\d{1,2}\s*(?:den|va)\s*\d"  # "tháng 10 đến 12"
        r"|(?<!dan )(?<!dung )\b(?:dau|cuoi|giua) (?:thang|quy|nam|tuan)\b|\btuan \d"                              # "đầu tháng 12", "tuần 2 tháng 12"
        r"|(?<!quy )(?<!thang )(?<!top )\b\d{1,2} thang \d"                                                        # "20 tháng 12"
        rf"|(?<!thang )(?<!quy )(?<!nam )(?<!tuan )(?<!ky )\b(?:truoc|sau|den) (?:het )?(?:{UNIT} ?(?:\d|nay\b|truoc\b|ketiep\b)|[qt]\d|\d{{1,2}}/|hom\b)", q)
        or (scope.explicit and re.search(r"\bngay \d{1,2}(?![\d/-])", q)))                                           # "ngày 5 tháng này"


def unclear_period(question: str, scope: Scope, today: Optional[date] = None, known_ky: tuple[str, ...] = ()) -> bool:
    """Câu hỏi có nhắc tới thời gian nhưng parse_scope không hiểu hết ("tháng 13", "2 tháng trước", "kỳ 11", "quý 1 và 2").
    Khi đó phải hỏi lại, không được lấy số của khoảng khác để trả lời.
    known_ky: các cách nói "kỳ ..." mà nơi trả lời tự hiểu được ("truoc", "ketiep")."""
    if _several_or_partial(question, scope, today or get_today()):
        return True
    q = _period_text(question)
    if scope.explicit and (scope.start.month, scope.start.day, scope.end.month, scope.end.day) != (1, 1, 12, 31):
        return False
    # Không nhận ra kỳ nào, hoặc mới chỉ nhận ra năm: phần còn lại không được nhắc tới kỳ khác
    q = re.sub(rf"(?:\bnam )?{YEAR}|{LAST_YEAR}|{NEXT_YEAR}|\bnam nay\b", "_nam_", re.sub(r"\btu dau\b", " ", q))
    for ky in known_ky:
        q = re.sub(rf"\bky {ky}\b(?! (?:nua|do))", "_ky_", q)
    return bool(re.search(rf"\b(?:{UNIT}|q|t)\s*\d|\d\s*{UNIT}\b|\d/\d|\b20\d{{2}}[/-]\d"
                          rf"|\b(?:{UNIT}|hom) (?:{OTHER_PERIOD})\b|\b(?:dau|cuoi|giua) (?:thang|quy|nam|tuan|_nam_)"
                          r"|\b(?:moi|tung|hang|theo) (?:ngay|tuan|thang|nam)\b", q))


WHEN = r"\b(?:khi nao|bao gio|luc nao|chung nao|(?:ngay|hom|thang) nao)\b"
PAY_TAX = r"\b(?:(?:nop|dong|khai)(?: \w+){0,2} thue|ke khai)\b"
# Hỏi một khoản riêng ("tiền điện tốn bao nhiêu"): sổ chỉ trả tổng chi phí nên không nhận là câu hỏi tổng chi
ONE_EXPENSE = r"\bmua\b|\bnhap hang\b|\btien (?:dien|nuoc|nha|muon|mat bang|luong|gas?|mang|rac|xe|xang|rau|thit|gao)\b"


def _asks_tax_deadline(q: str) -> bool:
    """"Khi nào tôi phải nộp thuế", "nộp thuế ngày nào". Hỏi doanh thu tới đâu mới phải nộp hoặc hỏi số tiền thì không phải."""
    return bool(re.search(WHEN, q) and re.search(PAY_TAX, q)) and not has_any(q, ["doanh thu", "bao nhieu", "nguong", "vuot", "mien"])


def _asks_total_expense(raw: str, q: str) -> bool:
    """"Chi hết bao nhiêu", "tiêu hết bao nhiêu", "tốn bao nhiêu". "Tốn" đọc trên câu còn dấu để không nhầm với "tồn kho"."""
    if re.search(ONE_EXPENSE, q):
        return False
    return bool(re.search(r"\bchi (?:tieu )?(?:het|mat|ra) (?:tong cong |tat ca )?bao nhieu\b|(?<!muc )\btieu (?:het |mat )?bao nhieu\b", q)
                or re.search(r"\btốn (?:hết |mất )?bao nhiêu\b", raw))


# Tiền thuê gõ không dấu. "thue nha minh", "thue nha dat", "tien thue cua hang" có thể là "thuế" nên giữ nguyên.
_PLACE = r"(?:mat bang|nha(?! (?:dat|minh|toi|em|ta|nuoc|chung)\b)|phong|van phong|kho|kiot|ki ot|sap|nhan vien)\b"
RENT = re.compile(rf"\b(?:(?:tien|tra|phi|gia) thue(?= {_PLACE})|cho thue(?= {_PLACE})|thue(?= mat bang\b))")


def _rent_is_not_tax(raw: str, q: str) -> str:
    """"Thuê" bỏ dấu thì trùng chữ với "thuế": đổi chữ thuê thành "muon". Câu hỏi thuế cho thuê nhà vẫn còn chữ thuế."""
    if "thuế" in raw:
        return q
    q = re.sub(r"\bthue\b", "muon", q) if "thuê" in raw else RENT.sub(lambda m: m.group().replace("thue", "muon"), q)
    return re.sub(r"\b(?:dong|nop) (?:tien )?muon\b", "tra tien muon", q)  # tránh nhầm "dòng tiền" và "hạn nộp" thuế


# Mức doanh thu nhắc trong câu: "1 tỷ", "một tỷ rưỡi", "1,5 tỷ", "500 triệu"
_NUM = {"mot": 1, "hai": 2, "ba": 3, "bon": 4, "nam": 5, "sau": 6, "bay": 7, "tam": 8, "chin": 9, "muoi": 10}
_MONEY = rf"(\d+(?: \d+)*|{'|'.join(_NUM)}) ?(ty|ti|trieu|tr)\b(?! le)( ruoi)?"
_LEVEL_WORD = r"\b(?:tren|duoi|hon|vuot|qua|tu|den|toi|muc|doanh thu|thu nhap|ban duoc|tro len|tro xuong)\b"
_BELOW = r"\bduoi\b|\btro xuong\b|\bkhong (?:qua|vuot)\b|\bchua (?:den|toi|vuot)\b|\bit hon\b"
_ABOVE = r"\btren\b|\bhon\b|\bvuot\b|\bqua\b|\btro len\b"


# Viết đủ số: "1.200.000.000", "1,200,000,000", "1200000000". Số bắt đầu bằng 0 là số điện thoại, không lấy.
_FULL_NUMBER = re.compile(r"(?<![\d.,/])([1-9]\d{0,2}(?:([., ])\d{3})(?:\2\d{3})+|[1-9]\d{6,12})(?![\d/]|[.,]\d)")
# Phần lẻ đọc sau chữ tỷ: "1 tỷ 2", "1 tỷ 200", "1 tỷ 50 triệu". Bỏ qua "1 tỷ 3 tỷ", "1 tỷ 2 tháng nay", "1 tỷ năm 2026".
_AFTER_TY = re.compile(rf"\b(\d+|{'|'.join(_NUM)}) (?:ty|ti) (\d{{1,3}}|hai|ba|bon)\b"
                       r"(?:( (?:trieu|tr)\b)|(?! (?:ty|ti|trieu|tr|ngay|tuan|thang|quy|nam|ky|lan|loai|cach|khoan|nganh|nguoi|quan|ho)\b))")
# "năm nay", "quý này", "năm 2026" chỉ là thời gian, bỏ ra để không bị tính là đơn vị của số đứng trước ("1 tỷ 2 năm nay").
# Đọc trên câu còn dấu vì "tháng này" bỏ dấu thì trùng với "2 tháng nay".
_TIME_WORDS = re.compile(r"\b(?:(?:năm|nam) nay|(?:năm|nam) (?:ngoái|ngoai)|(?:tháng|quý|tuần|kỳ) này|(?:quy|ky) nay"
                         r"|(?:năm|nam|tháng|thang|quý|quy) \d{1,4})\b", re.IGNORECASE)


def _in_millions(m: "re.Match") -> str:
    number = int(re.sub(r"\D", "", m[1]))
    return f" {number // 10**6},{number % 10**6:06d} triệu "


def _as_decimal(m: "re.Match") -> str:
    """"1 tỷ 2" → 1,2 tỷ; "1 tỷ 200" → 1,200 tỷ; "1 tỷ 50 triệu" → 1,050 tỷ."""
    part = str(_NUM.get(m[2], m[2]))
    return f"{_NUM.get(m[1], m[1])} {part.zfill(3) if m[3] else part} ty"


def _levels(question: str) -> list[int]:
    """Các mức tiền trong câu, tính ra đồng. Số chỉ dùng để chọn mức quy định, không dùng để tính thuế."""
    q = _TIME_WORDS.sub(" thoigian ", unicodedata.normalize("NFC", question or ""))
    q = _FULL_NUMBER.sub(_in_millions, q)
    q = normalize(re.sub(r"(?<=\d)[.](?=\d{3}(?:\D|$))", "", q))  # "1.500 triệu" → "1500 triệu"
    q = re.sub(r"(\d)(ty|ti|trieu|tr)(?![a-z])", r"\1 \2 ", q.replace("-", " - "))  # "1tỷ2"
    q = re.sub(rf"\b(\d|{'|'.join(_NUM)}) tram\b", lambda m: f"{_NUM.get(m[1], m[1])}00", re.sub(r" {2,}", " ", q))
    q = _AFTER_TY.sub(_as_decimal, q)
    # "1 đến 3 tỷ" → "1 tỷ đến 3 tỷ"; "1 5" là 1,5 vì dấu phẩy đã thành khoảng trắng
    q = re.sub(r"\b(\d+(?: \d+)?) (?:den|-) (\d+(?: \d+)?) (ty|trieu)\b", r"\1 \3 den \2 \3", q)
    out = []
    for num, unit, half in re.findall(_MONEY, q):
        whole, *frac = num.split()
        value = float(_NUM.get(whole) or f"{whole}.{''.join(frac) or 0}") + (0.5 if half else 0)
        out.append(round(value * (10**9 if unit in ("ty", "ti") else 10**6)))
    return out


def _asks_tax_level(question: str, q: str) -> bool:
    """Hỏi quy định theo mức doanh thu ("trên 3 tỷ đóng thuế gì", "bao nhiêu thì phải nộp thuế", "được miễn thuế không"),
    không phải hỏi số thuế của một kỳ."""
    if not has_any(q, ["thue", "gtgt", "tncn"]) or has_any(q, ["chi phi", "tien mat", "duoc tru", "hoa don", "khoan chi"]):
        return False
    asks_period = re.search(r"\b(?:thang|quy|ky|nam|tuan|hom) (?:nay|truoc|qua|ngoai)\b|\b(?:thang|quy) \d|\b20\d\d\b", q)
    if _levels(question) and re.search(_LEVEL_WORD, q):
        # "Thuế quý này có trên 5 triệu không" là hỏi số thuế của kỳ, không phải hỏi mức doanh thu
        return bool(has_any(q, ["doanh thu", "thu nhap", "ban duoc", "ban", "ty", "ti"])
                    or not asks_period)
    if not asks_period and re.search(r"\b(?:phai|can) (?:nop|dong|chiu) (?:\w+ )?thue (?:\w+ ){0,2}(?:khong|ko|k)\b", q):
        return True  # "hộ nhỏ có phải nộp thuế không"; có nhắc kỳ thì trả số thuế của kỳ đó
    return bool(re.search(r"\bbao nhieu (?:tien )?(?:thi|moi|la) (?:\w+ ){0,3}(?:nop|dong|chiu|khai|tinh)\b", q)
                or re.search(r"\b(?:duoc|co) (?:\w+ )?mien\b|\bmien thue\b", q))


def _asks_how_to_scan(q: str) -> bool:
    """Hỏi cách ghi khoản chi hoặc quét hóa đơn, không phải hỏi số tiền."""
    if has_any(q, ["ocr", "chup hoa don", "chup chung tu", "quet hoa don", "quet chung tu", "scan hoa don"]):
        return True
    return bool(re.search(r"\b(?:nhap|ghi|them|tao) (?:\w+ )?(?:chi phi|khoan chi)\b", q)
                and re.search(r"\bcach\b|\blam sao\b|\bthe nao\b|\bhuong dan\b|\bo dau\b|\blam gi\b", q))


# Câu hỏi khái niệm, quy định → mục trong kho quy định cần lấy
_WHAT_IS = r"(?: (?:la|nghia la|co nghia la) (?:thue )?(?:gi|sao)| (?:viet tat|nghia) )"
DOC_FOR = ((rf"(?<!suat )(?<!ty le )\b(?:gtgt|gia tri gia tang|vat){_WHAT_IS}", "GTGT_LA_GI"),
           (rf"(?<!suat )(?<!ty le )\b(?:tncn|thu nhap ca nhan){_WHAT_IS}", "TNCN_LA_GI"),
           (rf"\bthue tam tinh{_WHAT_IS}", "THUE_TAM_TINH"),
           (r"\bty le (?:hay|hoac)(?: la)?(?: \w+){0,2} (?:loi nhuan|thu nhap|lai)\b|\b(?:loi nhuan|thu nhap) (?:hay|hoac)(?: la)?(?: \w+){0,2} ty le\b"
            r"|\bchon (?:cach|phuong phap)\b", "PHUONG_PHAP_TNCN"))


# Xét sau câu hỏi theo mức doanh thu ("doanh thu trên 1 tỷ nộp thuế thế nào" là hỏi mức, không phải hỏi cách kê khai)
LATER_DOC_FOR = ((r"\bmon bai\b|\bthue khoan\b", "BO_THUE_KHOAN"),
                 (rf"\b(?:ke khai|khai thue)(?: thue)?{_WHAT_IS}|\b(?:ke khai|khai|nop|dong) (?:tien )?thue (?:\w+ ){{0,2}}(?:lam sao|the nao|o dau|cach nao|kieu gi)\b"
                  r"|\bcach (?:ke khai|khai|nop|dong)(?: tien)? thue\b|\bke khai (?:\w+ ){0,2}(?:the nao|o dau|lam sao)\b", "KE_KHAI"))


def _docs_for(q: str, table: tuple = DOC_FOR + LATER_DOC_FOR) -> list[str]:
    q = re.sub(rf"\b(gtgt|tncn) (?:va|voi|hay) (?:thue )?(gtgt|tncn)(?={_WHAT_IS})", r"\1 la gi \2", q + " ")  # "GTGT và TNCN là gì"
    return [doc for pattern, doc in table if re.search(pattern, q)]


def _asks_worst_seller(raw: str) -> bool:
    """Đọc trên câu còn dấu vì "bán ế" bỏ dấu dễ nhầm. "Bán chậm", "bán ít nhất" cũng là hỏi món bán kém."""
    return bool(re.search(r"\bbán ế\b|\bế (?:nhất|ẩm)\b|\bban e\b|\bbán (?:chậm|kém)\b|\b(?:bán|ban) (?:được |duoc )?(?:ít|it) (?:nhất|nhat)\b", raw))


def _asks_late_tax(raw: str, q: str) -> bool:
    """"Quên nộp thuế thì sao", "nộp trễ có bị phạt không". "Muộn" đọc trên câu còn dấu để không nhầm với "muốn"."""
    if not has_any(q, ["thue", "to khai", "ke khai", "nop"]):
        return False
    return bool(re.search(r"\b(?:bi|tien|muc) phat\b|\bphat (?:bao nhieu|the nao|gi)\b|\bquen (?:nop|dong|khai|ke khai)\b"
                          r"|\b(?:nop|dong|khai)(?: thue| to khai)? (?:tre|cham)\b(?! nhat)|\b(?:tre|cham) (?:nop|dong|khai)\b|\btron thue\b", q)
                or re.search(r"(?:nộp|đóng|khai)(?: thuế| tờ khai)? muộn\b", raw))


def detect_intent(question: str) -> str:
    raw = unicodedata.normalize("NFC", question or "").lower()
    q = normalize(question)
    q = _rent_is_not_tax(raw, q)

    if has_any(q, ["ho khac", "quan khac", "cua hang khac", "doi thu", "quan ben canh", "nha ben canh", "hang xom"]):
        return "OTHER_HOUSEHOLD"
    if _asks_late_tax(raw, q):
        return "REGULATION"
    if has_any(q, ["thue", "nop"]) and re.search(r"(neu|gia su|gia dinh|tinh thu)\b.*\d", q):
        return "TAX_WHAT_IF"
    if re.search(r"\bhan\b", q) or has_any(q, ["khi nao nop", "bao gio nop", "thoi han", "lich nop", "het han"]):
        if has_any(q, ["thue", "khai", "nop", "to khai"]):
            return "TAX_DEADLINE"
    if _asks_tax_deadline(q):
        return "TAX_DEADLINE"
    if _docs_for(q, DOC_FOR):
        return "REGULATION"
    if has_any(q, ["nguong", "1 ty", "mot ty"]) or _asks_tax_level(question, q):
        return "TAX_THRESHOLD"
    if _docs_for(q, LATER_DOC_FOR):
        return "REGULATION"
    if _asks_how_to_scan(q):
        return "HELP"
    if has_any(q, ["da nganh", "nhieu nganh"]) and has_any(q, ["thue"]):
        return "TAX_RATES"
    if has_any(q, ["ty le", "thue suat", "phan tram", "bao nhieu %"]) and has_any(q, ["thue", "gtgt", "tncn", "nganh"]):
        return "TAX_RATES"
    if has_any(q, ["cach tinh", "phuong phap", "so sach", "mau so", "chot ky", "quy dinh", "luat", "hoa don dien tu",
                   "may tinh tien", "duoc tru", "khoa so", "to khai"]):
        return "REGULATION"
    if has_any(q, ["thue", "gtgt", "tncn", "nop bao nhieu"]):
        return "TAX_AMOUNT"
    if _asks_worst_seller(raw):
        return "TOP_PRODUCTS"
    if has_any(q, ["ban chay", "mon nao", "mat hang nao", "san pham nao", "top", "ban nhieu nhat"]):
        return "TOP_PRODUCTS"
    if has_any(q, ["dong tien", "tien mat", "chuyen khoan", "tien vao", "tien ra"]):
        return "CASHFLOW"
    if any(w in raw for w in ["lãi", "lời", "lỗ", "lợi nhuận"]) or has_any(
            q, ["loi nhuan", "lai bao nhieu", "lai duoc", "lai hay lo", "lo bao nhieu", "bi lo", "loi bao nhieu", "tien lai"]):
        return "PROFIT"
    if has_any(q, ["doanh thu", "ban duoc", "thu duoc", "chi phi", "chi bao nhieu", "chi tieu", "tien hang"]) or _asks_total_expense(raw, q):
        return "REVENUE_EXPENSE"
    if has_any(q, ["chao", "xin chao", "hello", "hi", "giup", "lam duoc gi", "huong dan", "tro ly", "ban la ai", "cam on", "thank", "thanks"]):
        return "HELP"
    return "OUT_OF_SCOPE"


def _asks_previous_period(question: str) -> bool:
    q = _period_text(question)
    return bool(re.search(r"(?<!\d )(?<!hai )(?<!ba )(?<!may )(?<!vai )\bky truoc\b(?! (?:nua|do))", q))


class LedgerAssistantService:
    _rag: Optional[TaxRAGService] = None
    _brackets: Optional[dict] = None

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
        if not period and (
                (intent in cls.PERIOD_INTENTS and unclear_period(question, scope, today, cls.PERIOD_INTENTS[intent]))
                or (intent in ("TAX_THRESHOLD", "TAX_RATES") and re.search(MANY_AGO, _period_text(question)))):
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
    # Câu trả lời phụ thuộc khoảng thời gian → các cách nói "kỳ ..." mà nơi trả lời tự hiểu
    PERIOD_INTENTS = {"PROFIT": (), "REVENUE_EXPENSE": (), "TOP_PRODUCTS": (), "CASHFLOW": (),
                      "TAX_AMOUNT": ("truoc",), "TAX_DEADLINE": ("truoc", "ketiep")}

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
    def _ytd_revenue(cls, ds: LedgerDataSource, today: date) -> Optional[dict]:
        """"Doanh thu năm nay": lấy lũy kế có sẵn ở kỳ thuế. Không lấy được thì trả None để hỏi lại theo tháng, quý."""
        try:
            period = cls._pick_period(ds.tax_periods(), Scope(today, today, "", False), today)
        except AIError:
            return None
        end = (period or {}).get("end_date") or ""
        if not period or period.get("ytd_revenue_vnd") is None or end[:4] != str(today.year):
            return None
        note = cls._draft_note({"status": period.get("param_status")}, period)
        upto = f" (đến {dmy(date.fromisoformat(end))})" if end < today.isoformat() else ""
        return {"status": "ANSWERED", "tax_unverified": bool(note), "period": Scope(date(today.year, 1, 1), today, "năm nay", True).as_dict(),
                "answer": f"Doanh thu từ đầu năm{upto} là {vnd(period['ytd_revenue_vnd'])}, lấy từ màn Thuế tạm tính. "
                          f"Chi phí của cả năm thì bạn hỏi theo từng tháng hoặc quý giúp mình.{note}",
                "sources": [{"type": "TAX_PERIOD", "label": "Doanh thu từ đầu năm (Thuế tạm tính)", "screen": "M-70",
                             "params": {"period_id": period.get("id")}}]}

    @classmethod
    def _h_revenue_expense(cls, ds, scope, today, question="", **_):
        this_year = (scope.start, scope.end) == (date(today.year, 1, 1), date(today.year, 12, 31))
        if this_year and has_any(normalize(question), ["doanh thu", "ban duoc"]) and (ytd := cls._ytd_revenue(ds, today)):
            return ytd
        return cls._profit_like(ds, scope, today, "REVENUE_EXPENSE")

    @classmethod
    def _h_top_products(cls, ds, scope, today, question="", **_):
        if _asks_worst_seller(unicodedata.normalize("NFC", question).lower()):
            return {"status": "NO_DATA", "sources": [],
                    "answer": "Báo cáo của app chỉ có món bán chạy, chưa có món bán ế, nên mình không trả lời được câu này. "
                              "Bạn hỏi món bán chạy nhất thì mình xem được."}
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
    def _h_cashflow(cls, question, ds, scope, today, **_):
        if (fut := cls._future(scope, today, "M-61")):
            return fut
        s = cls._clip(scope, today)
        src = {"type": "CASHFLOW", "label": f"Dòng tiền {scope.label}", "screen": "M-61", "params": s.params()}
        cf = ds.cashflow(s.start, s.end)
        if cf is None:
            return {"status": "NO_DATA", "answer": f"Chưa có tiền vào/ra {scope.label}.", "sources": [src]}
        if "total" in cf:  # backend thật: tổng gồm cả thẻ và khoản chưa phân loại
            t = cf["total"]
            answer = (f"Dòng tiền {scope.label}: Tiền vào {vnd(t['in_vnd'])}, ra {vnd(t['out_vnd'])}, "
                      f"chênh lệch {vnd(t['net_vnd'])}.")
            if "cash" in cf:
                for name, k in (("Tiền mặt", "cash"), ("Chuyển khoản", "bank")):
                    answer += f" {name}: vào {vnd(cf[k]['in_vnd'])}, ra {vnd(cf[k]['out_vnd'])}."
                if any(t[f] != cf["cash"][f] + cf["bank"][f] for f in ("in_vnd", "out_vnd")):
                    answer += " Phần còn lại là thẻ hoặc khoản chưa rõ cách thanh toán."
            elif has_any(normalize(question), ["tien mat", "chuyen khoan"]):
                answer += " Đây là tổng, sổ chưa tách riêng tiền mặt và chuyển khoản."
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

    @classmethod
    def _quarter_of_month(cls, periods: list[dict], scope: Scope, today: date) -> Optional[tuple[dict, Scope]]:
        """Hỏi một tháng mà không có kỳ tháng: kỳ quý chứa tháng đó, chỉ khi đúng biên quý và đã có số thuế.
        Nơi gọi phải ghi rõ đây là số của cả quý. Không áp dụng cho câu hỏi theo quý, năm, tuần hay ngày."""
        if not scope.explicit or not 27 <= (scope.end - scope.start).days <= 30:
            return None
        quarter = _quarter_scope(scope.start.year, (scope.start.month - 1) // 3 + 1)
        p = cls._pick_period(periods, quarter, today)
        return None if p is None or p.get("vat_vnd") is None or p.get("pit_vnd") is None else (p, quarter)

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
        quarter = None
        if period is None and (found := cls._quarter_of_month(periods, scope, today)):
            period, quarter = found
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
        # Kỳ đã xác nhận trong sandbox vẫn có status DRAFT vì chưa chốt chính thức, nhưng số không còn thay đổi
        demo_confirmed = period.get("status") == "DRAFT" and period.get("confirmation_status") == "DEMO_CONFIRMED"
        status_vi = "đã xác nhận trong sandbox" if demo_confirmed else {"DRAFT": "đang mở", "CONFIRMED": "đã chốt"}.get(period.get("status", ""), period.get("status", ""))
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
        if quarter:
            answer = (f"Chưa có kỳ thuế cho {scope.label}. Đây là số của cả {quarter.label}, "
                      f"không phải riêng {scope.label}. {answer}")
        elif scope.explicit and (period["start_date"], period["end_date"]) != (scope.start.isoformat(), scope.end.isoformat()):
            answer = f"Thuế tính theo kỳ, không theo từng ngày. {answer}"
        elif not scope.explicit and not previous and period["end_date"] < today.isoformat():
            answer = f"Chưa có kỳ thuế cho hôm nay, đây là kỳ gần nhất đã kết thúc. {answer}"
        if period.get("status") == "DRAFT" and not demo_confirmed:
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
    def brackets(cls) -> dict:
        """Cách tính theo từng mức doanh thu, chép từ bộ tham số nháp của nhóm (test đối chiếu với file gốc).
        API tham số thuế thử nghiệm của backend không trả phần này."""
        if cls._brackets is None:
            path = Path(__file__).resolve().parent.parent / "data" / "tax_brackets_2026.json"
            cls._brackets = json.loads(path.read_text(encoding="utf-8"))
        return cls._brackets

    @classmethod
    def _level_rule(cls, question: str, threshold: int) -> str:
        """Quy tắc ứng với mức doanh thu được hỏi. Chỉ nói cách tính, không tính ra số tiền. Câu không hỏi quy tắc thì trả ""."""
        q, levels = normalize(question), _levels(question)
        below = bool(re.search(_BELOW, q))
        above = not below and bool(re.search(_ABOVE, q))
        asks_rule = _asks_tax_level(question, q) or bool(re.search(r"\bthi sao\b|\bthe nao\b|\bthue gi\b|\bphai (?:nop|dong)\b", q))
        if not below and not asks_rule:
            return ""
        if len(levels) > 1:
            low, high = min(levels), max(levels)
        elif levels:
            low, high = (0, levels[0]) if below else (levels[0], None) if above else (levels[0], levels[0])
        else:
            low, high = (0, threshold) if below else (threshold, None) if above else (0, None)
        text = ""
        # Mức hỏi nằm trọn từ ngưỡng trở lên ("trên 1 tỷ", "1 đến 3 tỷ") thì không cần nhắc phần được miễn
        if low < threshold or low == high == threshold:
            text = f"Hộ có doanh thu năm từ {vnd(threshold)} trở xuống không phải nộp thuế GTGT và TNCN. "
        if high is not None and high <= threshold:
            return text
        text += f"Hộ có doanh thu năm trên {vnd(threshold)} phải nộp thuế GTGT và TNCN. "
        table = cls.brackets()
        if table["threshold_vnd"] != threshold:  # ngưỡng đã đổi thì bảng mức này không còn khớp, không nói theo
            return text
        point = low == high
        rows = [b for b in table["brackets"]
                if (b["up_to_vnd"] is None or (low <= b["up_to_vnd"] if point else low < b["up_to_vnd"]))
                and (high is None or high > b["above_vnd"])]
        return text + table["vat"] + " TNCN: " + "; ".join(f"{b['label']} thì {b['pit']}" for b in rows) + ". "

    @classmethod
    def _h_tax_threshold(cls, ds, scope, today, question="", **_):
        params = ds.tax_params()
        if not params or not params.get("annual_threshold_vnd"):
            return cls._no_params(params, "ngưỡng doanh thu năm")
        if scope.explicit and scope.start.year != today.year:
            return {"status": "NO_DATA", "sources": [cls._params_src(params)],
                    "answer": f"Mình chỉ so được ngưỡng với doanh thu của năm {today.year}, chưa xem được {scope.label}."}
        threshold = int(params["annual_threshold_vnd"])
        note = cls._draft_note(params)
        # "Doanh thu dưới/trên 1 tỷ đóng thuế gì?": trả lời thẳng quy tắc trước, rồi mới tới số của hộ
        rule = cls._level_rule(question, threshold)
        warn = float(params.get("warn_ratio", 0.8))
        sources = [cls._params_src(params)]
        period = cls._pick_period(ds.tax_periods(), Scope(today, today, "", False), today)
        end = (period or {}).get("end_date") or ""
        # Kỳ gần nhất thuộc năm khác thì lũy kế của kỳ đó không phải doanh thu năm nay
        if not period or period.get("ytd_revenue_vnd") is None or end[:4] != str(today.year):
            return {"status": "ANSWERED", "tax_unverified": bool(note), "sources": sources,
                    "answer": f"{rule}Ngưỡng doanh thu năm trong bộ tham số thuế là {vnd(threshold)}. "
                              f"Chưa có số doanh thu từ đầu năm để so sánh.{note}"}
        note = cls._draft_note(params, period)  # doanh thu lũy kế lấy từ kỳ này → kỳ là sandbox/nháp thì câu trả lời cũng vậy
        ytd = int(period["ytd_revenue_vnd"])
        ratio = ytd / threshold
        upto = f" (đến {dmy(date.fromisoformat(end))})" if end < today.isoformat() else ""
        answer = f"{rule}{'Hộ của bạn: doanh' if rule else 'Doanh'} thu từ đầu năm{upto} {vnd(ytd)}, bằng {pct(ratio)} ngưỡng {vnd(threshold)}."
        exempt = "nên hộ hiện không phải nộp thuế GTGT và TNCN."
        if ytd > threshold:
            days = params.get("einvoice_register_days")
            answer += (" Hộ đã vượt ngưỡng nên phải tính thuế GTGT và TNCN, hóa đơn điện tử trở thành bắt buộc"
                       + (f", cần đăng ký trong {days} ngày." if days else "."))
        elif ytd == threshold:  # đúng bằng ngưỡng vẫn là chưa vượt, giống backend
            answer += f" Doanh thu vừa bằng ngưỡng, chưa vượt {exempt} Bán thêm là vượt ngưỡng, nên chuẩn bị hóa đơn điện tử ngay."
        elif ratio >= warn:
            answer += (f" Chưa vượt ngưỡng {exempt} Đã gần ngưỡng (từ {pct(warn)}), nên chuẩn bị hóa đơn điện tử. "
                       f"Còn {vnd(threshold - ytd)} nữa là chạm ngưỡng.")
        else:
            answer += f" Chưa vượt ngưỡng {exempt} Còn {vnd(threshold - ytd)} nữa là chạm ngưỡng."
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
    def _h_tax_what_if(cls, ds, question="", **_):
        params = ds.tax_params()
        base = ("Trợ lý chỉ trả lời theo số liệu thật trong sổ, không tự tính thuế cho số giả định, "
                "vì số thuế chỉ được tính trên máy chủ theo bộ tham số gắn với kỳ.")
        if not params or not params.get("annual_threshold_vnd") or not params.get("sectors"):
            return {"status": "ANSWERED", "answer": base + " Bạn xem màn Thuế tạm tính để biết số của kỳ hiện tại.",
                    "sources": [{"type": "TAX_PERIOD", "label": "Thuế tạm tính", "screen": "M-70", "params": {}}]}
        rule = cls._level_rule(question, int(params["annual_threshold_vnd"])) if _asks_tax_level(question, normalize(question)) else ""
        answer = (f"{rule}{base} Để tự ước lượng: ngưỡng doanh thu năm là {vnd(params['annual_threshold_vnd'])}; "
                  f"tỷ lệ theo ngành: {cls._rates_text(params)}. Màn Bảng tính thuế (M-71) có so sánh hai cách tính TNCN.")
        note = cls._draft_note(params)
        return {"status": "ANSWERED", "answer": answer + note, "sources": [cls._params_src(params)],
                "tax_unverified": bool(note)}

    @staticmethod
    def _filing_scope(r: dict, today: date) -> Optional[Scope]:
        """Kỳ kê khai của một nhắc hạn theo period_label, không có thì đọc từ tiêu đề. None khi không chắc là kỳ nào."""
        text = r.get("period_label") or r.get("title") or ""
        p = parse_scope(text, today)
        if not p.explicit or not re.search(r"20\d{2}", text) or _several_or_partial(text, p, today):
            return None
        days = (p.end - p.start).days + 1
        kind = "YEAR" if days > 92 else "QUARTER" if days > 31 else "MONTH" if days > 27 else None
        return p if kind and r.get("filing_period") in (None, kind) else None

    @staticmethod
    def _asks_due_in_range(question: str, scope: Scope) -> bool:
        """Hỏi các hạn rơi vào một khoảng ("tháng này có hạn nào") chứ không phải hạn của kỳ đó ("hạn nộp thuế quý 4").
        Ngày và tuần không phải kỳ kê khai nên luôn là hỏi theo ngày đến hạn."""
        if (scope.end - scope.start).days < 27:
            return True
        q, when = _period_text(question), r"(?:(?:thang|quy|nam|tuan)\b(?! (?:may|nao))|q\d|t\d|\d)"
        if re.search(r"\broi vao\b", q):
            return True
        if re.search(rf"\b(?:ky|cua) (?:thue |ke khai |khai )?{when}", q):
            return False
        return bool(re.search(rf"\b(?:trong|vao|den han|toi han) {when}|\b(?:co|nhung|cac) (?:nhung |cac )?han\b.*\bnao\b"
                              r"|\bhan (?:nop |ke khai |khai )?(?:thue )?nao\b", normalize(question)))

    @classmethod
    def _h_tax_deadline(cls, question, ds, scope, today, **_):
        items = [r for r in ds.reminders()
                 if r.get("type") in ("TAX_FILING", "TAX_PAYMENT") and r.get("status", "OPEN") == "OPEN" and r.get("due_date")]
        if not items:
            return {"status": "NO_DATA", "answer": "Hiện chưa có nhắc hạn kê khai hay nộp thuế nào.",
                    "sources": [{"type": "REMINDER", "label": "Nhắc hạn và thông báo", "screen": "M-74", "params": {}}]}
        # Mỗi mốc báo trước (7, 3, 1 ngày) là một nhắc riêng → cùng một hạn của cùng một kỳ chỉ hiện một lần
        unique: dict[tuple, dict] = {}
        for r in sorted(items, key=lambda r: r["due_date"]):
            unique.setdefault((r["type"], r.get("title"), r["due_date"], r.get("filing_period"), r.get("period_label")), r)
        every = list(unique.values())
        filing = [(r, cls._filing_scope(r, today)) for r in every]

        q = _period_text(question)
        matched, lead, missing = every, "", ""
        if scope.explicit and cls._asks_due_in_range(question, scope):
            matched = [r for r in every if scope.start <= date.fromisoformat(r["due_date"]) <= scope.end]
            lead, missing = f"Hạn rơi vào {scope.label}: ", f"Không có nhắc hạn nào rơi vào {scope.label}."
        elif scope.explicit:  # hạn của đúng kỳ được hỏi, không lấy hạn của kỳ khác dù ngày đến hạn nằm trong kỳ này
            matched = [r for r, p in filing if p and (p.start, p.end) == (scope.start, scope.end)]
            missing = f"Chưa có nhắc hạn đang mở cho kỳ {scope.label}."
        elif re.search(r"\bky ketiep\b", q):
            matched = [r for r in every if r["due_date"] >= today.isoformat()]
            lead, missing = "Hạn sắp tới: ", "Chưa có nhắc hạn sắp tới."
        elif _asks_previous_period(question):
            last = max(((p.end, p.start) for _, p in filing if p and p.end < today), default=None)
            matched = [r for r, p in filing if p and (p.end, p.start) == last]
            missing = "Chưa có nhắc hạn đang mở cho kỳ trước."
        elif re.search(r"\bky (?:nay|hien tai)\b", q):
            matched = [r for r, p in filing if p and p.start <= today <= p.end]
            missing = "Chưa có nhắc hạn đang mở cho kỳ này."

        if not matched:  # không đưa ngày hay nguồn của kỳ khác vào câu trả lời
            return {"status": "NO_DATA", "answer": f"{missing} Bạn xem các hạn khác ở màn Nhắc hạn.", "sources": []}
        shown, hidden_late, hidden_next = cls._nearest(matched, today, 2 if matched is every else 4)
        lines, sources = [], []
        for r in shown:
            d = date.fromisoformat(r["due_date"])
            left = (d - today).days
            when = f"còn {left} ngày" if left > 0 else ("hôm nay" if left == 0 else f"đã quá {-left} ngày")
            title = r.get("title", r["type"])
            if r.get("period_label") and r["period_label"] not in title:
                title += f" (kỳ {r['period_label']})"
            lines.append(f"{title}: {dmy(d)} ({when})")
            keys = ("id", "filing_period", "period_label", "due_date", "official")
            sources.append({"type": "REMINDER", "label": title, "screen": "M-74",
                            "params": {k: r[k] for k in keys if r.get(k) is not None}})
        answer = lead + ". ".join(lines) + "."
        if hidden_late:
            answer += f" Còn {hidden_late} hạn khác đã quá ngày, bạn xem ở màn Nhắc hạn."
        if hidden_next:
            answer += f" Còn {hidden_next} hạn sắp tới nữa, bạn xem ở màn Nhắc hạn."
        if any(r.get("official") is False for r in shown):
            answer += " Đây là lịch nhắc thử nghiệm (sandbox), chưa phải lịch chính thức của cơ quan thuế."
        elif not all(r.get("official") is True for r in shown):
            answer += DRAFT_NOTE
        return {"status": "ANSWERED", "answer": answer, "sources": sources,
                "tax_unverified": not all(r.get("official") is True for r in shown)}

    @staticmethod
    def _nearest(deadlines: list[dict], today: date, limit: int) -> tuple[list[dict], int, int]:
        """Tối đa `limit` hạn quanh hôm nay, để hạn cũ không che hạn sắp tới; kèm số hạn đã quá và số hạn sắp tới bị bớt."""
        late = [r for r in deadlines if r["due_date"] < today.isoformat()]
        upcoming = [r for r in deadlines if r["due_date"] >= today.isoformat()]
        next_shown = upcoming[:limit - 1] if late else upcoming[:limit]
        late_shown = late[-(limit - len(next_shown)):]
        return late_shown + next_shown, len(late) - len(late_shown), len(upcoming) - len(next_shown)

    # ---- quy định (RAG) -------------------------------------------------- #
    @classmethod
    def _h_regulation(cls, question, **_):
        raw, q = unicodedata.normalize("NFC", question).lower(), normalize(question)
        if _asks_late_tax(raw, q):
            return {"status": "NO_DATA", "sources": [],
                    "answer": "Mình chưa có quy định về nộp trễ hay mức phạt, nên không đoán. Bạn nên nộp sớm nhất có thể "
                              "và hỏi cơ quan thuế quản lý hộ của bạn. Muốn xem hạn đang có, bạn hỏi \"Hạn nộp thuế khi nào?\"."}
        ids = _docs_for(q)
        if ids:
            docs = [d for d in cls.rag().lay_tat_ca_luat() if d["id"] in ids]
        else:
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
        return {"status": "ANSWERED", "answer": (" ".join(d["content"] for d in docs) if ids else top["content"]) + (DRAFT_NOTE if draft else ""), "sources": sources,
                "tax_unverified": draft}

    # ---- trợ giúp / ngoài phạm vi ---------------------------------------- #
    @classmethod
    def _h_help(cls, question="", **_):
        q = normalize(question)
        if _asks_how_to_scan(q):
            return {"status": "HELP",
                    "answer": "Để ghi chi phí từ hóa đơn: bạn chụp hoặc chọn ảnh hóa đơn, app đọc và điền bản nháp. "
                              "Bạn kiểm tra ngày, số tiền, nhà cung cấp rồi bấm xác nhận thì khoản chi mới vào sổ. "
                              "Ảnh mờ thì chụp lại hoặc nhập tay.",
                    "suggested_questions": cls.suggestions()}
        hello = ("Không có gì, bạn cần thì cứ hỏi tiếp. " if has_any(q, ["cam on", "thank", "thanks"])
                 else "Mình là trợ lý sổ sách của app. " if "ban la ai" in q else "")
        return {"status": "HELP",
                "answer": f"{hello}Mình trả lời được: lãi, doanh thu, chi phí theo ngày/tháng; món bán chạy; dòng tiền; "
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
