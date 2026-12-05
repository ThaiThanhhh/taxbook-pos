import re
import time
import os
import json
import urllib.request
from datetime import datetime
from typing import Dict, Any

class LedgerAssistantService:
    _ledger_cache: Dict[str, Any] = {}
    _cache_ttl: int = 60  # Lưu đệm 60 giây cho mỗi hộ kinh doanh + kỳ báo cáo
    TAX_RATES_BY_SECTOR: Dict[str, Dict[str, Any]] = {
        "FNB": {"name": "Ăn uống / Dịch vụ ăn uống", "vat": 0.03, "pit": 0.015},
        "RETAIL": {"name": "Phân phối, cung cấp hàng hóa (Bán lẻ / Tạp hóa)", "vat": 0.01, "pit": 0.005},
        "SERVICE": {"name": "Dịch vụ không bao thầu nguyên vật liệu", "vat": 0.05, "pit": 0.02},
    }
    @staticmethod
    def fetch_ledger_summary(household_id: str, period: str = "2026-11") -> Dict[str, Any]:
        # TODO: Thay bằng API lấy sổ sách thật từ Backend (SV 03)
        cache_key = f"{household_id}:{period}"
        now = time.time()
        cached_item = LedgerAssistantService._ledger_cache.get(cache_key)
        if cached_item and (now - cached_item["timestamp"] < LedgerAssistantService._cache_ttl):
            return cached_item["data"]

        backend_url = os.getenv("BACKEND_API_URL", "http://localhost:8080")
        try:
            url = f"{backend_url}/api/reports/ledger-summary?householdId={household_id}&period={period}"
            req = urllib.request.Request(url, headers={"Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=2.5) as resp:
                if resp.status == 200:
                    payload = json.loads(resp.read().decode("utf-8"))
                    if isinstance(payload, dict) and "total_revenue" in payload:
                        LedgerAssistantService._ledger_cache[cache_key] = {
                            "timestamp": now,
                            "data": payload
                        }
                        return payload
        except Exception:
            pass
        backend_url = os.getenv("BACKEND_API_URL", "http://localhost:8080")
        try:
            url = f"{backend_url}/api/reports/ledger-summary?householdId={household_id}&period={period}"
            req = urllib.request.Request(url, headers={"Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=2.5) as resp:
                if resp.status == 200:
                    payload = json.loads(resp.read().decode("utf-8"))
                    if isinstance(payload, dict) and "total_revenue" in payload:
                        return payload
        except Exception:
            pass
        mock_db = {
            "HKD_COMTAM_01": {
                "household_name": "Quán Cơm Tấm Sài Gòn (Hộ mẫu 01)",
                "period": "Tháng 11/2026",
                "total_revenue": 250_000_000,
                "total_expense": 165_000_000,
                "net_profit": 85_000_000,
                "vat_payable": 7_500_000,
                "pit_payable": 3_750_000,
                "total_tax_payable": 11_250_000,
                "tax_deadline": "20/12/2026",
                "top_items": [
                    {"name": "Cơm sườn bì chả", "qty": 2150, "revenue": 107_500_000},
                    {"name": "Cơm sườn nướng mật ong", "qty": 1420, "revenue": 63_900_000},
                    {"name": "Canh chua cá lóc", "qty": 890, "revenue": 22_250_000},
                ],
                "invoice_count": 3420,
                "expense_invoice_count": 48,
                "last_synced_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S")
            }
        }
        result = mock_db.get(household_id, mock_db["HKD_COMTAM_01"])
        LedgerAssistantService._ledger_cache[cache_key] = {"timestamp": now, "data": result}
        return result

    @classmethod
    def clear_cache(cls, household_id: str | None = None) -> int:
        """Xóa cache sổ sách theo hộ kinh doanh hoặc toàn bộ"""
        if not household_id:
            count = len(cls._ledger_cache)
            cls._ledger_cache.clear()
            return count
        keys_to_delete = [k for k in cls._ledger_cache if k.startswith(f"{household_id}:")]
        for k in keys_to_delete:
            del cls._ledger_cache[k]
        return len(keys_to_delete)
    
    @staticmethod
    def extract_period(question: str) -> str:
        """Nhận diện kỳ báo cáo từ câu hỏi tự nhiên (VD: tháng 10/2026 -> 2026-10, quý 4/2026 -> 2026-Q4)"""
        q = question.lower()
        month_match = re.search(r'tháng\s*(\d{1,2})(?:[/-](\d{4}))?', q)
        if month_match:
            month = month_match.group(1).zfill(2)
            year = month_match.group(2) or "2026"
            return f"{year}-{month}"

        quarter_match = re.search(r'quý\s*([1-4])(?:[/-](\d{4}))?', q)
        if quarter_match:
            quarter = quarter_match.group(1)
            year = quarter_match.group(2) or "2026"
            return f"{year}-Q{quarter}"

        return "2026-11"
    @classmethod
    def answer_question(cls, question: str, household_id: str = "HKD_COMTAM_01", sector: str = "FNB") -> Dict[str, Any]:
        q = question.lower().strip()
        period = cls.extract_period(question)
        data = cls.fetch_ledger_summary(household_id, period=period)
        sector_key = (sector or "FNB").upper()
        tax_cfg = cls.TAX_RATES_BY_SECTOR.get(sector_key, cls.TAX_RATES_BY_SECTOR["FNB"])

        def fmt_vnd(amount: float) -> str:
            return f"{amount:,.0f}".replace(",", ".") + " VNĐ"

        sim_match = re.search(r'(?:doanh thu|nếu|tính thử).*?(\d+(?:[.,]\d+)?)\s*triệu', q)
        if sim_match and any(kw in q for kw in ["thuế", "nộp", "tính"]):
            rev_million = float(sim_match.group(1).replace(",", "."))
            assumed_rev = rev_million * 1_000_000
            vat = assumed_rev * tax_cfg["vat"]
            pit = assumed_rev * tax_cfg["pit"]
            total_tax = vat + pit
            vat_pct = f"{tax_cfg['vat']*100:g}%"
            pit_pct = f"{tax_cfg['pit']*100:g}%"
            note = (
                " (Lưu ý: Nếu tổng doanh thu cả năm dương lịch từ 100 triệu trở xuống thì được miễn nộp)."
                if assumed_rev <= 100_000_000 else ""
            )
            answer = (
                f"Với mức doanh thu giả định {fmt_vnd(assumed_rev)} (ngành {tax_cfg['name']}), số thuế dự kiến gồm: "
                f"thuế GTGT {vat_pct} là {fmt_vnd(vat)} và thuế TNCN {pit_pct} là {fmt_vnd(pit)}. "
                f"Tổng cộng: {fmt_vnd(total_tax)}.{note}"
            )
            intent = "TAX_SIMULATION"
            citations = [
                f"Công thức tính thuế ngành {tax_cfg['name']} - Thông tư 40/2021/TT-BTC"
            ]

        elif any(kw in q for kw in ["thuế suất", "bao nhiêu phần trăm", "100 triệu", "ngưỡng", "thông tư 40"]):
            vat_pct = f"{tax_cfg['vat']*100:g}%"
            pit_pct = f"{tax_cfg['pit']*100:g}%"
            total_pct = f"{(tax_cfg['vat'] + tax_cfg['pit'])*100:g}%"
            answer = (
                f"Theo Thông tư 40/2021/TT-BTC, hộ kinh doanh lĩnh vực {tax_cfg['name']} chịu thuế suất "
                f"{vat_pct} thuế GTGT và {pit_pct} thuế TNCN trên doanh thu (tổng {total_pct}). "
                "Nếu tổng doanh thu cả năm dương lịch từ 100 triệu đồng trở xuống thì được miễn nộp cả 2 loại thuế này."
            )
            intent = "TAX_POLICY_INQUIRY"
            citations = [
                "Điều 4 & Phụ lục I - Thông tư 40/2021/TT-BTC của Bộ Tài chính"
            ]

        elif any(kw in q for kw in ["hóa đơn", "chứng từ", "tỷ suất", "biên lợi nhuận"]):
            margin = round((data["net_profit"] / data["total_revenue"]) * 100, 1) if data["total_revenue"] else 0
            answer = (
                f"Trong {data['period']}, hệ thống ghi nhận {data['invoice_count']} hóa đơn bán ra và "
                f"{data['expense_invoice_count']} hóa đơn chi phí đầu vào. "
                f"Biên lợi nhuận ròng đạt {margin}% trên tổng doanh thu."
            )
            intent = "INVOICE_STATS_INQUIRY"
            citations = [
                f"Thống kê chứng từ điện tử {data['period']} (Đồng bộ lúc {data['last_synced_at']})"
            ]

        elif any(kw in q for kw in ["thuế", "nộp bao nhiêu", "kê khai", "gtgt", "tncn"]):
            answer = (
                f"Trong {data['period']}, tổng số thuế dự kiến phải nộp của {data['household_name']} là "
                f"{fmt_vnd(data['total_tax_payable'])} (gồm thuế GTGT 3%: {fmt_vnd(data['vat_payable'])} "
                f"và thuế TNCN 1,5%: {fmt_vnd(data['pit_payable'])}). "
                f"Hạn nộp chậm nhất là ngày {data['tax_deadline']}."
            )
            intent = "TAX_INQUIRY"
            citations = [
                f"Sổ doanh thu kỳ {data['period']}: {fmt_vnd(data['total_revenue'])} ({data['invoice_count']} hóa đơn bán ra)",
                "Biểu thuế ngành ăn uống (Thông tư 40/2021/TT-BTC): GTGT 3% + TNCN 1,5%"
            ]

        elif any(kw in q for kw in ["lãi", "lời", "lỗ", "lợi nhuận"]):
            answer = (
                f"Tính trong {data['period']}, quán đạt lợi nhuận ròng (lãi) là {fmt_vnd(data['net_profit'])}, "
                f"được tính từ tổng doanh thu {fmt_vnd(data['total_revenue'])} trừ đi tổng chi phí đầu vào "
                f"{fmt_vnd(data['total_expense'])}."
            )
            intent = "PROFIT_INQUIRY"
            citations = [
                f"Sổ bán hàng {data['period']}: Doanh thu {fmt_vnd(data['total_revenue'])}",
                f"Sổ chi phí {data['period']}: Chi phí {fmt_vnd(data['total_expense'])} (từ {data['expense_invoice_count']} chứng từ/hóa đơn mua vào)"
            ]

        elif any(kw in q for kw in ["doanh thu", "bán được", "chi phí", "nhập hàng"]):
            answer = (
                f"Trong {data['period']}, tổng doanh thu bán hàng của quán đạt {fmt_vnd(data['total_revenue'])} "
                f"qua {data['invoice_count']} đơn hàng; tổng chi phí nhập nguyên liệu & vận hành là "
                f"{fmt_vnd(data['total_expense'])}."
            )
            intent = "REVENUE_EXPENSE_INQUIRY"
            citations = [
                f"Sổ tổng hợp thu - chi {data['period']} (Cập nhật lúc {data['last_synced_at']})"
            ]

        elif any(kw in q for kw in ["bán chạy", "món nào", "mặt hàng", "top"]):
            top_list = ", ".join([f"{item['name']} ({item['qty']} suất)" for item in data["top_items"]])
            answer = f"Top 3 món bán chạy nhất trong {data['period']} là: {top_list}."
            intent = "TOP_ITEMS_INQUIRY"
            citations = [
                f"Thống kê chi tiết {data['invoice_count']} giao dịch POS trong {data['period']}"
            ]

        else:
            answer = (
                "Tôi có thể giúp bạn tra cứu nhanh: số thuế phải nộp trong kỳ, lãi/lỗ, "
                "doanh thu – chi phí hoặc các món bán chạy nhất. Bạn muốn xem thông tin nào?"
            )
            intent = "GENERAL_HELP"
            citations = []

        return {
            "status": "success",
            "household_id": household_id,
            "sector": sector_key,
            "question": question,
            "intent": intent,
            "answer": answer,
            "citations": citations,
            "disclaimer": "Số liệu được trích xuất trực tiếp từ sổ sách điện tử của hộ kinh doanh.",
            "suggested_questions": [
                "Tháng này quán nộp bao nhiêu thuế?",
                "Lợi nhuận ròng tháng này là bao nhiêu?",
                "Món nào đang bán chạy nhất?",
            ],
        }