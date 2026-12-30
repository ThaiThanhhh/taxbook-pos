import re
import unicodedata
import cv2
import numpy as np
import pytesseract
from datetime import date
from typing import Dict, Any, Optional

from app.core.config import get_settings, today


def _fold(text: str) -> str:
    """Bỏ dấu từng ký tự, giữ nguyên độ dài để cắt lại được chuỗi gốc."""
    out = []
    for ch in text:
        if ch in "đĐ":
            out.append("d" if ch == "đ" else "D")
            continue
        out.append(unicodedata.normalize("NFD", ch)[0])
    return "".join(out)


class _Match:
    def __init__(self, m: "re.Match", original: str):
        self._m, self._orig = m, original

    def group(self, n: int = 0) -> str:
        a, b = self._m.span(n)
        return self._orig[a:b]


_VOWEL = "[aeiouy6€]?"


def _fuzzy(pattern: str) -> str:
    """Cho nguyên âm trong nhãn khớp lỏng, vì OCR hay đọc sai dấu ("Tổng" → "Téng", "Số" → "S6")."""
    out, i, in_class = [], 0, False
    while i < len(pattern):
        ch = pattern[i]
        if ch == "\\":
            out.append(pattern[i:i + 2]); i += 2; continue
        if in_class:
            in_class = ch != "]"
        elif ch == "[":
            in_class = True
        elif ch in "aeiouy":
            out.append(_VOWEL); i += 1; continue
        out.append(ch); i += 1
    return "".join(out)


def _isearch(pattern: str, text: str, fuzzy: bool = True) -> Optional[_Match]:
    folded = _fold(text)
    m = re.search(_fold(pattern), folded, re.IGNORECASE)
    if m is None and fuzzy:
        m = re.search(_fuzzy(_fold(pattern)), folded, re.IGNORECASE)
    return _Match(m, text) if m else None


# Ngày trên hóa đơn: "5/9/2026", "2026-09-05" hoặc "Ngày 5 tháng 9 năm 2026" (có thể kèm (day)/(month)/(year)).
_NOTE = r"\s*(?:\([a-z]+\))?[\s.:]*"
_DATE = re.compile(rf"ngay{_NOTE}(\d{{1,2}}){_NOTE}thang{_NOTE}(\d{{1,2}}){_NOTE}nam{_NOTE}(\d{{4}})\b"
                   r"|\b(\d{1,2}[/-]\d{1,2}[/-]\d{4}|\d{4}[/-]\d{1,2}[/-]\d{1,2})\b")
_DATE_FUZZY = re.compile(_fuzzy(_DATE.pattern))
# Hạn thanh toán: không bao giờ là ngày hóa đơn
_DUE = (r"(?<!huu )(?<!gioi )han (?:thanh toan|tra|nop|su dung|dung|chot|cuoi)\b|(?:den|dao|het) han\b|\bhsd\b|\bdue\b|expir"
        r"|thanh toan (?:truoc|den|cham nhat)|truoc ngay|cham nhat|muon (?:nhat|hon)"
        r"|\b(?:pay|paid|payment|payable) (?:by|before)\b|\buntil\b")
_DUE_MISREAD = _fuzzy("han thanh toan")  # OCR hay đọc sai dấu: "Hen thanh toén"
# Ngày khác cũng không phải ngày hóa đơn: kỳ cước, hợp đồng, giấy phép, văn bản pháp luật, hóa đơn cũ bị thay thế
_OTHER_DATE = (rf"{_DUE}|{_DUE_MISREAD}|(?<!chung )\btu ngay|den ngay|(?<!chung )\b(?:tu|den)[\s:]*$|ky cuoc|hieu luc|hop dong|nghi dinh|thong tu"
               r"|quyet dinh|giay phep|\bgp\w{0,3}kd\b|dang ky|ngay cap|\bnsx\b|san xuat|(?:thay the|dieu chinh) cho")
# Đọc trên chữ còn dấu: "Hạn TT", "Hạn công nợ" nhưng không nhầm tên người "Hân" hay "hữu hạn"
_OTHER_ACCENTED = r"(?<!hữu )(?<!huu )(?<!giới )(?<!gioi )\bh[ạa]n\b|\bkỳ (?:hóa đơn|thanh toán)[\s:]*$"
# Nhãn ghi rõ là ngày hóa đơn
_INVOICE_DATE = r"ngay (?:hoa don|hd|lap|xuat|phat hanh|ban|mua|chi|chung tu|ct)\b|(?:invoice|issued?) date"
# Ngày phụ: chỉ lấy khi hóa đơn không còn ngày nào khác
_MINOR_DATE = r"\bky\b(?! hieu)|signed|dat hang|don hang|giao hang|nhan hang|ngay (?:gio )?(?:in|giao|dat|nhan)\b"
# "Số hợp đồng: 12  Ngày: 5/9/2026": ngày có nhãn "Ngày:" riêng, không thuộc nhãn đứng trước
_OWN_LABEL = r":\W*\w*\d.*\bngay\s*:\s*$"


_PLAIN, _UNKNOWN, _SKIP = 1, 2, 9
# Chữ mở đầu một nhãn mới, để tách "NSX HSD" thành hai cột nhưng giữ "Ngày cấp giấy phép" là một nhãn
_NEW_COLUMN = r"ngay|han|het han|den han|dao han|hsd|nsx|due|exp|invoice|issue"


def _marks(label: str, accented: str) -> list[tuple[int, int, int]]:
    """Các nhãn đã biết trong đoạn chữ: (đầu, cuối, hạng), theo thứ tự xuất hiện."""
    return sorted((m.start(), m.end(), rank) for rank, pattern, where in (
        (0, _INVOICE_DATE, label), (3, _MINOR_DATE, label), (_SKIP, _OTHER_DATE, label), (_SKIP, _OTHER_ACCENTED, accented))
        for m in re.finditer(pattern, where))


def _date_rank(label: str, accented: str) -> int:
    """0 = nhãn ngày hóa đơn, 1 = chỉ ghi "Ngày"/"Date" hoặc không nhãn, 2 = nhãn lạ, 3 = ngày ký/đặt/giao, 9 = không được lấy.
    Có nhiều nhãn thì tính nhãn đứng gần ngày nhất."""
    marks = _marks(label, accented)
    if marks:
        _, end, rank = max(marks, key=lambda m: m[1:])
        if rank != _SKIP or not re.search(_OWN_LABEL, label[end:]):
            return rank
    return _PLAIN if re.search(r"(?:\bngay|\bdate)\W*$", label) or not re.search(r"[a-z]", label) else _UNKNOWN


def _headers(line: str, accented: str) -> list[int]:
    """Dòng chỉ có nhãn, giá trị nằm ở dòng dưới: trả hạng của từng nhãn. Dòng đã có giá trị ("Hạn thanh toán: 30 ngày") trả []."""
    if re.match(r"\W*(?:cong ty|cty|ho kinh doanh|cua hang)\b", line):
        return []
    if re.fullmatch(r"\W*(?:ngay|date)\W*", line):
        return [_PLAIN]
    colon = line.rstrip().endswith(":")
    if not colon and re.search(r":\s*\w", line):
        return []
    marks = _marks(line, accented)
    if not marks:
        alone = (colon and line.count(":") == 1) or re.fullmatch(r"\W*ngay(?: [a-z]+){1,4}\W*", line)
        return [_UNKNOWN] if alone else []
    columns: list[list[int]] = []
    for start, end, rank in marks:
        joined = columns and (start < columns[-1][1] or (not line[columns[-1][1]:start].strip()
                                                         and not re.match(_NEW_COLUMN, line[start:])
                                                         and (colon or rank == columns[-1][2])))
        if not joined:
            columns.append([start, end, rank])
        elif end > columns[-1][1]:
            columns[-1][1:] = [end, rank]
    before, tail = line[:columns[0][0]], line[columns[-1][1]:]
    if colon:
        alone = ":" not in tail.rstrip()[:-1]
    elif re.fullmatch(r"\W*(?:\([^)]*\)\W*)?", tail) and re.search(f"{_DUE}|{_DUE_MISREAD}", line):
        alone = True
    else:  # "Hạn công nợ", "Ngày giao hàng", "NSX"
        alone = bool(re.fullmatch(r"\W*(?:ngay|thoi)?\s*", before) and re.fullmatch(r"(?:\s+(?!theo|ngay|khi)[a-z]+){0,2}\W*", tail))
    return [c[2] for c in columns] if alone or len(columns) >= 2 else []


def _find_invoice_date(text: str) -> Optional[str]:
    """Chọn ngày hóa đơn theo nhãn của từng ngày, không theo cách viết ngày (thứ tự ở _date_rank).
    Nhãn nằm cùng dòng hay ở dòng trên đều theo một quy tắc. Chỉ có hạn thanh toán thì trả None để người dùng tự nhập."""
    rows = []
    for accented in text.lower().splitlines():
        line = _fold(accented)
        if re.search(r"\w", line):
            rows.append((line, accented, list(_DATE.finditer(line)) or list(_DATE_FUZZY.finditer(line))))

    def only_dates(row) -> bool:
        return bool(row[2]) and not re.search(r"[a-z\d]", _DATE.sub(" ", row[0]).replace("ngay", " "))

    found, waiting = [], []  # waiting: nhãn ở các dòng trên đang chờ giá trị
    for n, (line, accented, dates) in enumerate(rows):
        if not dates:
            headers = _headers(line, accented)
            waiting = waiting + headers if headers else waiting[1:]
            continue
        # Số nhãn đang chờ nhiều hơn số ngày thì lấy các nhãn gần nhất
        count = len(dates)
        if only_dates(rows[n]):
            for row in rows[n + 1:]:
                if not only_dates(row):
                    break
                count += len(row[2])
        waiting = waiting[-count:]
        same_columns = len(waiting) == len(dates) >= 2
        end, rank = 0, _SKIP
        for i, m in enumerate(dates):
            label, raw = line[end:m.start()], accented[end:m.start()]
            end = m.end()
            if i == 0 or not re.fullmatch(r"\s*[-–—~]+\s*", label):  # "01/08/2026 - 31/08/2026": cùng loại với ngày đầu
                bare = re.fullmatch(r"\W*(?:ngay\s*)?", label)
                if m.group(1) and ":" not in label:  # ngày viết bằng chữ đã có sẵn chữ "ngày"
                    label, raw = label + "ngay", raw + "ngay"
                rank = _date_rank(label, raw)
                if waiting and (bare or same_columns):
                    above = waiting.pop(0)
                    rank = above if bare or rank == _UNKNOWN else rank
                elif i == 0 and rank == _PLAIN and _SKIP in waiting[-1:]:
                    rank = _UNKNOWN  # "Hạn TT:" bỏ trống rồi "Ngày: ...": chỉ lấy khi không có ngày nào rõ hơn
            if rank != _SKIP:
                found.append((rank, len(found), m.group(4) or "/".join(m.group(1, 2, 3))))
        waiting = _headers(line[end:], accented[end:]) or (waiting if only_dates(rows[n]) else [])
    return min(found)[2] if found else None


class OcrEngineError(Exception):
    """Tesseract không chạy được (chưa cài, thiếu gói ngôn ngữ...)."""


class OCRService:
    @staticmethod
    def check_image_quality(image_bytes: bytes) -> Dict[str, Any]:
        nparr = np.frombuffer(image_bytes, np.uint8)
        img = cv2.imdecode(nparr, cv2.IMREAD_GRAYSCALE)
        if img is None:
            raise ValueError("Không thể đọc định dạng ảnh đầu vào")

        # Độ nét = phương sai Laplacian; dưới OCR_MIN_SHARPNESS (mặc định 60) là ảnh mờ
        blur_score = float(cv2.Laplacian(img, cv2.CV_64F).var())
        is_sharp = blur_score >= get_settings().ocr_min_sharpness
        return {
            "is_sharp": is_sharp,
            "blur_score": round(blur_score, 2),
            "warning": None if is_sharp else "Ảnh chụp hơi mờ hoặc thiếu sáng, vui lòng kiểm tra lại số liệu.",
        }

    @staticmethod
    def preprocess_image(image_bytes: bytes) -> np.ndarray:
        """Phóng to ảnh nhỏ, chuyển xám, khử nhiễu, phân ngưỡng Otsu."""
        nparr = np.frombuffer(image_bytes, np.uint8)
        img = cv2.imdecode(nparr, cv2.IMREAD_COLOR)
        if img is None:
            raise ValueError("Không thể đọc định dạng ảnh đầu vào")

        height, width = img.shape[:2]
        if width < 1000:
            scale_factor = 1000 / width
            img = cv2.resize(img, None, fx=scale_factor, fy=scale_factor, interpolation=cv2.INTER_CUBIC)

        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        denoised = cv2.fastNlMeansDenoising(gray, h=10)
        _, thresh = cv2.threshold(denoised, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
        return thresh

    @staticmethod
    def extract_raw_text(processed_img: np.ndarray) -> str:
        """Chạy Tesseract; lỗi bộ máy OCR → OcrEngineError (API trả 503)."""
        settings = get_settings()
        if settings.tesseract_cmd:
            pytesseract.pytesseract.tesseract_cmd = settings.tesseract_cmd
        custom_config = r'--oem 3 --psm 6'
        try:
            raw_text = pytesseract.image_to_string(processed_img, lang=settings.ocr_lang, config=custom_config)
        except (pytesseract.TesseractNotFoundError, pytesseract.TesseractError, OSError) as exc:
            raise OcrEngineError(str(exc)) from exc
        return raw_text.strip()

    @staticmethod
    def parse_invoice_data(text: str) -> Dict[str, Any]:
        """Bóc tách các trường trên chứng từ bằng regex."""
        vendor_pattern = r'(?:CÔNG\s+TY|DOANH\s+NGHIỆP|HỘ\s+KINH\s+DOANH|CHI\s+NHÁNH)[^\n]+'
        vendor_match = _isearch(vendor_pattern, text)
        vendor_name = vendor_match.group(0).strip() if vendor_match else None

        address_pattern = r'(?:địa\s*chỉ|đ/c|address)[\s.:]*([^\n]+)'
        address_match = _isearch(address_pattern, text)
        vendor_address = address_match.group(1).strip() if address_match else None

        phone_pattern = r'(?:điện\s*thoại|sđt|tel|phone|hotline)[\s.:]*([0-9+().\s-]{9,18})'
        phone_match = _isearch(phone_pattern, text)
        vendor_phone = re.sub(r'[^\d+]', '', phone_match.group(1)) if phone_match else None

        buyer_pattern = r'(?:đơn\s*vị\s*mua\s*hàng|tên\s*đơn\s*vị\s*mua|khách\s*hàng|buyer)[\s.:]*([^\n]+)'
        buyer_match = _isearch(buyer_pattern, text)
        buyer_name = buyer_match.group(1).strip() if buyer_match else None

        # MST thứ hai trên chứng từ là của người mua
        all_mst = re.findall(r'\b\d{10}(?:-\d{3})?\b', text)
        buyer_tax_code = all_mst[1] if len(all_mst) >= 2 else None

        serial_pattern = r'(?:ký\s*hiệu|serial|kí\s*hiệu)[\s.:]*([A-Z0-9/-]{5,10})\b'
        serial_match = _isearch(serial_pattern, text)
        invoice_serial = serial_match.group(1).upper() if serial_match else None

        inv_num_pattern = r'(?<![a-z])(?:số\s*hóa\s*đơn|số|invoice\s*no|no)[\s.:]*(\d{5,8})\b'
        inv_num_match = _isearch(inv_num_pattern, text)
        invoice_number = inv_num_match.group(1) if inv_num_match else None

        lookup_code_pattern = r'(?:mã\s*tra\s*cứu|mã\s*nhận\s*hóa\s*đơn|lookup\s*code)[\s.:]*([A-Z0-9]{8,20})\b'
        lookup_code_match = _isearch(lookup_code_pattern, text)
        lookup_code = lookup_code_match.group(1).upper() if lookup_code_match else None

        url_pattern = r'(https?://[^\s<>"]+|www\.[^\s<>"]+)'
        url_match = _isearch(url_pattern, text)
        lookup_url = url_match.group(0).rstrip('.,;)') if url_match else None

        cqt_pattern = r'(?:mã\s*(?:của\s*)?cơ\s*quan\s*thuế|mã\s*cqt)[\s.:]*([A-Z0-9]{30,36})\b'
        cqt_match = _isearch(cqt_pattern, text)
        tax_authority_code = cqt_match.group(1).upper() if cqt_match else None

        payment_pattern = r'(?:h\w{0,3}nh\s*th\w{0,4}\s*thanh\s*toán|httt|payment\s*method)[ \t.:]*([^\n]+)'
        payment_match = _isearch(payment_pattern, text)
        payment_method = payment_match.group(1).strip() if payment_match else None

        bank_acc_pattern = r'(?:số\s*tài\s*khoản|stk|account\s*no)[\s.:]*(\d{8,16})\b'
        bank_acc_match = _isearch(bank_acc_pattern, text)
        bank_account = bank_acc_match.group(1) if bank_acc_match else None

        # Chỉ đọc tên ngân hàng sau nhãn rõ ràng. Không dùng "tại NH" vì có thể
        # bắt nhầm "TNHH" trong tên công ty.
        bank_name_pattern = r'(?<![a-z])(?:ngân\s*hàng|bank)\b[\s.:]*([^\n]+)'
        bank_name_match = _isearch(bank_name_pattern, text, fuzzy=False)
        bank_name = bank_name_match.group(1).strip() if bank_name_match else None

        mst_pattern = r'\b\d{10}(?:-\d{3})?\b'
        mst_match = re.search(mst_pattern, text)
        mst = mst_match.group(0) if mst_match else None

        date = _find_invoice_date(text)

        invoice_date_iso = None
        if date:
            parts = re.split(r'[/-]', date)
            if len(parts[0]) == 4:
                invoice_date_iso = f"{parts[0]}-{parts[1].zfill(2)}-{parts[2].zfill(2)}"
            else:
                invoice_date_iso = f"{parts[2]}-{parts[1].zfill(2)}-{parts[0].zfill(2)}"

        subtotal_pattern = r'(?:cộng\s*tiền\s*hàng|tiền\s*trước\s*thuế|subtotal)[ \t:]*(\d[\d.,]*)'
        subtotal_match = _isearch(subtotal_pattern, text)
        subtotal_amount = None
        if subtotal_match:
            clean_sub = re.sub(r'[^\d]', '', subtotal_match.group(1))
            if clean_sub:
                subtotal_amount = int(clean_sub)

        vat_rate_pattern = r'(?:thuế\s*suất(?:\s*gtgt)?|vat)[\s:]*(\d{1,2})\s*%'
        vat_rate_match = _isearch(vat_rate_pattern, text)
        vat_rate = int(vat_rate_match.group(1)) if vat_rate_match else None

        vat_amt_pattern = r'(?:tiền\s*thuế\s*gtgt|tiền\s*thuế|vat\s*amount)[ \t:]*(\d[\d.,]*)'
        vat_amt_match = _isearch(vat_amt_pattern, text)
        vat_amount = None
        if vat_amt_match:
            clean_vat = re.sub(r'[^\d]', '', vat_amt_match.group(1))
            if clean_vat:
                 vat_amount = int(clean_vat)

        # Ưu tiên nhãn theo thứ tự; không lấy "Thành tiền" vì đây có thể là
        # tiêu đề cột và OCR có thể đọc cùng dòng với ký hiệu "1 VND".
        total_amount = None
        for label in (r'tổng\s+cộng\s+tiền\s+thanh\s+toán', r'tổng\s+tiền\s+thanh\s+toán', r'tổng\s+thanh\s+toán',
                      r'tổng\s+cộng', r'tổng\s+tiền', r'total\s+amount',
                      r'khách\s+phải\s+trả', r'cần\s+thanh\s+toán', r'thanh\s+toán\s*:', r'tổng\s*:', r'cộng\s*:'):
            amount_match = _isearch(label + r'[ \t:]*(\d[\d.,]*)', text)
            if amount_match:
                clean_digits = re.sub(r'[^\d]', '', amount_match.group(1))
                if clean_digits:
                    total_amount = int(clean_digits)
                    break

        currency_pattern = r'\b(VND|VNĐ|USD|EUR)\b'
        currency_match = _isearch(currency_pattern, text)
        currency = "VND"
        if currency_match:
            raw_curr = currency_match.group(1).upper()
            currency = "VND" if raw_curr in ("VND", "VNĐ") else raw_curr

        words_pattern = r'(?:số\s*tiền\s*(?:viết\s*)?bằng\s*ch\w{0,3}|bằng\s*ch\w{0,3}|in\s*words)[\s.:]*([^\n]+)'
        words_match = _isearch(words_pattern, text)
        amount_in_words = words_match.group(1).strip() if words_match else None

        items = []
        item_pattern = r'^\s*\d+\s+(.+?)\s+(\d+(?:[.,]\d+)?)\s+([\d.,]+)\s+([\d.,]+)\s*$'
        for line in text.splitlines():
            item_match = re.match(item_pattern, line)
            if item_match:
                name = item_match.group(1).strip()
                qty = float(item_match.group(2).replace(',', '.'))
                qty = int(qty) if qty.is_integer() else qty
                unit_price = int(re.sub(r'[.,]', '', item_match.group(3)))
                line_total = int(re.sub(r'[.,]', '', item_match.group(4)))
                items.append({
                    "name": name,
                    "quantity": qty,
                    "unit_price": unit_price,
                    "line_total": line_total,
                })

        # Đối chiếu tiền thuế với tổng tiền, cho sai số 10 đ do làm tròn
        is_vat_valid = True
        if vat_amount is not None and total_amount is not None and vat_rate is not None:
            expected_subtotal = total_amount / (1 + vat_rate / 100)
            expected_vat = total_amount - expected_subtotal
            if abs(expected_vat - vat_amount) > 10:
                is_vat_valid = False

        need_confirmation = True if (not mst or not total_amount or not date or not is_vat_valid) else False
        core_fields = [vendor_name, mst, invoice_number, date, total_amount]
        confidence_score = round(sum(1 for f in core_fields if f is not None) / len(core_fields), 2)
        return {
            "vendor_name": vendor_name,
            "vendor_address": vendor_address,
            "vendor_phone": vendor_phone,
            "buyer_name": buyer_name,
            "buyer_tax_code": buyer_tax_code,
            "tax_code": mst,
            "invoice_number": invoice_number,
            "lookup_code": lookup_code,
            "lookup_url": lookup_url,
            "tax_authority_code": tax_authority_code,
            "payment_method": payment_method,
            "bank_account": bank_account,
            "bank_name": bank_name,
            "invoice_serial": invoice_serial,
            "invoice_date": date,
            "invoice_date_iso": invoice_date_iso,
            "subtotal_amount": subtotal_amount,
            "vat_rate": vat_rate,
            "vat_amount": vat_amount,
            "is_vat_valid": is_vat_valid,
            "total_amount": total_amount,
            "currency": currency,
            "amount_in_words": amount_in_words,
            "raw_text": text,
            "need_user_confirmation": need_confirmation,
            "confidence_score": confidence_score,
            "items": items,
        }

    @classmethod
    def process_invoice(cls, image_bytes: bytes) -> Dict[str, Any]:
        """Kiểm tra độ nét → tiền xử lý → OCR → bóc tách → bản nháp chi phí."""
        quality = cls.check_image_quality(image_bytes)
        processed_img = cls.preprocess_image(image_bytes)
        raw_text = cls.extract_raw_text(processed_img)
        parsed = cls.parse_invoice_data(raw_text)
        return cls.build_expense_draft(parsed, quality)

    @staticmethod
    def _payment_hint(text: Optional[str]) -> Optional[str]:
        if not text:
            return None
        t = _fold(text).lower()
        cash = "tien mat" in t or re.search(r"\btm\b", t) is not None
        bank = "chuyen khoan" in t or re.search(r"\bck\b", t) is not None
        if cash and not bank:
            return "CASH"
        if bank and not cash:
            return "BANK_TRANSFER"
        return None  # "TM/CK" hoặc không rõ → để người dùng chọn

    @classmethod
    def build_expense_draft(cls, parsed: Dict[str, Any], quality: Dict[str, Any]) -> Dict[str, Any]:
        settings = get_settings()
        warnings: list[dict] = []
        raw_text = parsed.get("raw_text") or ""
        details_keys = [
            "vendor_address", "vendor_phone", "buyer_name", "buyer_tax_code", "invoice_serial",
            "lookup_code", "lookup_url", "tax_authority_code", "subtotal_amount", "vat_rate",
            "vat_amount", "is_vat_valid", "currency", "amount_in_words", "items", "payment_method",
            "bank_name", "bank_account",
        ]
        details = {k: parsed.get(k) for k in details_keys}
        empty_draft = {
            "amount_vnd": None, "expense_date": None, "supplier_name": None, "supplier_tax_code": None,
            "invoice_number": None, "payment_method_hint": None, "note": None,
        }

        # Ảnh mờ hoặc không có chữ: để trống mọi ô, không đoán số (UC-10)
        if not quality.get("is_sharp", False) or not raw_text.strip():
            warnings.append({
                "code": "IMAGE_UNREADABLE",
                "message": "Ảnh mờ hoặc không đọc được. Vui lòng chụp lại rõ hơn hoặc nhập tay.",
                "field": None,
            })
            return {
                "status": "UNREADABLE", "draft": empty_draft, "need_user_confirmation": True,
                "confidence_score": 0.0, "warnings": warnings, "image_quality": quality,
                "details": {}, "raw_text": raw_text,
            }

        draft = dict(empty_draft)

        amount = parsed.get("total_amount")
        if amount is not None and float(amount) > 0 and float(amount).is_integer():
            draft["amount_vnd"] = int(amount)
        if details.get("currency") not in (None, "VND"):
            draft["amount_vnd"] = None
            warnings.append({"code": "CURRENCY_NOT_VND", "field": "amount_vnd",
                             "message": f"Chứng từ ghi tiền {details['currency']}, vui lòng nhập số tiền quy đổi sang đồng."})

        iso = parsed.get("invoice_date_iso")
        if iso:
            try:
                d = date.fromisoformat(iso)
                if d > today():
                    warnings.append({"code": "DATE_IN_FUTURE", "field": "expense_date",
                                     "message": "Ngày đọc được nằm ở tương lai, vui lòng kiểm tra lại."})
                else:
                    draft["expense_date"] = d.isoformat()
            except ValueError:
                pass

        draft["supplier_name"] = parsed.get("vendor_name")
        draft["supplier_tax_code"] = parsed.get("tax_code")
        draft["invoice_number"] = parsed.get("invoice_number")
        draft["payment_method_hint"] = cls._payment_hint(parsed.get("payment_method"))
        if draft["supplier_name"]:
            draft["note"] = f"Chứng từ {draft['supplier_name']}" + (
                f" số {draft['invoice_number']}" if draft["invoice_number"] else "")

        labels = {"amount_vnd": "số tiền", "expense_date": "ngày chi", "supplier_name": "nhà cung cấp"}
        for field, label in labels.items():
            if draft[field] is None and not any(w["field"] == field for w in warnings):
                warnings.append({"code": "FIELD_NOT_READ", "field": field,
                                 "message": f"Chưa đọc được {label}, vui lòng nhập."})

        if parsed.get("is_vat_valid") is False:
            warnings.append({"code": "AMOUNT_CHECK", "field": "amount_vnd",
                             "message": "Tiền thuế và tổng tiền trên chứng từ không khớp nhau, vui lòng đối chiếu ảnh gốc."})

        if (draft["payment_method_hint"] == "CASH" and draft["amount_vnd"]
                and draft["amount_vnd"] >= settings.cash_expense_warn_vnd):
            warnings.append({"code": "CASH_OVER_LIMIT", "field": "payment_method_hint",
                             "message": "Chi phí từ 5 triệu đồng trả tiền mặt có thể không được trừ khi tính thuế "
                                        "(quy tắc DRAFT_UNVERIFIED)."})

        core_read = sum(1 for f in labels if draft[f] is not None)
        if core_read == 0:
            status = "UNREADABLE"
        elif core_read == len(labels) and not any(w["code"] == "AMOUNT_CHECK" for w in warnings):
            status = "READ_OK"
        else:
            status = "PARTIAL"

        return {
            "status": status,
            "draft": draft,
            "need_user_confirmation": True,
            "confidence_score": parsed.get("confidence_score", 0.0),
            "warnings": warnings,
            "image_quality": quality,
            "details": details,
            "raw_text": raw_text,
        }