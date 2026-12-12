import json
import os
import re
import time
import urllib.request
from datetime import datetime
from typing import Any, Dict, Optional
from app.services.rag_service import TaxRAGService

SECTOR_TAX_RATES: Dict[str, Dict[str, Any]] = {
    "FNB": {"name": "Ăn uống / Dịch vụ ăn uống", "vat": 0.03, "pit": 0.015},
    "RETAIL": {"name": "Phân phối, cung cấp hàng hóa (Bán lẻ / Tạp hóa)", "vat": 0.01, "pit": 0.005},
    "SERVICE": {"name": "Dịch vụ không bao thầu nguyên vật liệu", "vat": 0.05, "pit": 0.02},
}

class LedgerAssistantService:
    _ledger_cache: Dict[str, Any] = {}
    _cache_ttl: int = 60
    _rag_service: Optional[TaxRAGService] = None

    @classmethod
    def _get_rag_service(cls) -> TaxRAGService:
        if cls._rag_service is None:
            cls._rag_service = TaxRAGService()
        return cls._rag_service

    TAX_RATES_BY_SECTOR: Dict[str, Dict[str, Any]] = SECTOR_TAX_RATES

    KNOWN_MOCK_HOUSEHOLDS: Dict[str, str] = {
        "HKD_COMTAM_01": "Quán Cơm Tấm Sài Gòn (Hộ mẫu 01)",
    }

    @staticmethod
    def _current_period() -> str:
        return datetime.now().strftime("%Y-%m")

    @staticmethod
    def _format_period_label(period: str) -> str:
        if "-Q" in period:
            year, quarter = period.split("-Q")
            return f"Quý {quarter}/{year}"
        if "-" in period:
            year, month = period.split("-")
            return f"Tháng {int(month):02d}/{year}"
        return period

    @staticmethod
    def _evaluate_tax_threshold_warning(revenue: float) -> Optional[str]:
        threshold = 200_000_000
        if revenue <= 0:
            return None
        ratio = revenue / threshold
        if ratio > 1.0:
            return (
                f"Doanh thu kỳ này ({revenue:,.0f} VNĐ) đã vượt ngưỡng miễn thuế 200.000.000 VNĐ/năm. "
                "Hộ kinh doanh thuộc diện phải kê khai và nộp thuế GTGT, TNCN theo quy định."
            ).replace(",", ".")
        if ratio >= 0.85:
            pct = round(ratio * 100, 1)
            return (
                f"Cảnh báo: Doanh thu đã đạt {pct}% ngưỡng miễn thuế 200.000.000 VNĐ/năm. "
                "Nếu vượt mốc 200 triệu đồng, hộ sẽ phát sinh nghĩa vụ nộp thuế GTGT và TNCN."
            ).replace(",", ".")
        return None

    @staticmethod
    def _validate_and_normalize_inputs(
        household_id: Optional[str],
        period: Optional[str],
        sector: Optional[str],
    ) -> tuple[str, Optional[str], str]:
        clean_household = (household_id or "").strip() or "HKD_COMTAM_01"
        clean_sector = (sector or "FNB").strip().upper() or "FNB"
        if clean_sector not in SECTOR_TAX_RATES:
            clean_sector = "FNB"

        clean_period: Optional[str] = None
        if period is not None and period.strip():
            raw_p = period.strip().upper()
            import re

            if not re.match(r"^(\d{4}|\d{4}-(0[1-9]|1[0-2])|\d{4}-Q[1-4])$", raw_p):
                raise ValueError(
                    f"Định dạng kỳ báo cáo '{period}' không hợp lệ. "
                    "Vui lòng dùng YYYY-MM (vd: 2026-11), YYYY-Qn (vd: 2026-Q4) hoặc YYYY."
                )
            clean_period = raw_p

        return clean_household, clean_period, clean_sector

    @classmethod
    def _build_mock_ledger(cls, household_id: str, period: str, sector_key: str) -> Optional[Dict[str, Any]]:
        if household_id not in cls.KNOWN_MOCK_HOUSEHOLDS:
            return None

        tax_cfg = cls.TAX_RATES_BY_SECTOR.get(sector_key, cls.TAX_RATES_BY_SECTOR["FNB"])
        is_quarter = "-Q" in period
        multiplier = 3.0 if is_quarter else 1.0

        month_seed = 0
        if not is_quarter and "-" in period:
            try:
                month_seed = int(period.split("-")[1])
            except ValueError:
                month_seed = 0

        base_revenue = (250_000_000 + (month_seed - 11) * 12_000_000) * multiplier
        base_expense = (165_000_000 + (month_seed - 11) * 7_500_000) * multiplier
        net_profit = base_revenue - base_expense
        vat_payable = round(base_revenue * tax_cfg["vat"])
        pit_payable = round(base_revenue * tax_cfg["pit"])

        return {
            "household_id": household_id,
            "household_name": cls.KNOWN_MOCK_HOUSEHOLDS[household_id],
            "period_code": period,
            "period": cls._format_period_label(period),
            "total_revenue": base_revenue,
            "total_expense": base_expense,
            "net_profit": net_profit,
            "vat_payable": vat_payable,
            "pit_payable": pit_payable,
            "total_tax_payable": vat_payable + pit_payable,
            "tax_deadline": "20 của tháng tiếp theo" if not is_quarter else "Ngày cuối cùng của tháng đầu quý sau",
            "top_items": [
                {"name": "Cơm sườn bì chả", "qty": int(2150 * multiplier), "revenue": int(107_500_000 * multiplier)},
                {"name": "Cơm sườn nướng mật ong", "qty": int(1420 * multiplier), "revenue": int(63_900_000 * multiplier)},
                {"name": "Canh chua cá lóc", "qty": int(890 * multiplier), "revenue": int(22_250_000 * multiplier)},
            ],
            "invoice_count": int(3420 * multiplier),
            "expense_invoice_count": int(48 * multiplier),
            "last_synced_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "is_mock": True,
        }

    @classmethod
    def fetch_ledger_summary(
        cls,
        household_id: str,
        period: Optional[str] = None,
        sector: str = "FNB",
    ) -> Optional[Dict[str, Any]]:
        target_period = period or cls._current_period()
        sector_key = (sector or "FNB").upper()
        cache_key = f"{household_id}:{target_period}:{sector_key}"
        now = time.time()

        cached_item = cls._ledger_cache.get(cache_key)
        backend_method = cls.__dict__.get("_fetch_ledger_from_backend")
        default_backend_method = cls.__dict__.get("_default_fetch_ledger_from_backend")
        backend_is_overridden = backend_method is not default_backend_method
        if (
            cached_item
            and (now - cached_item["timestamp"] < cls._cache_ttl)
            and (
                not bool(cached_item["data"].get("is_mock", False))
                or not backend_is_overridden
            )
        ):
            return cached_item["data"]

        payload = cls._fetch_ledger_from_backend(household_id, target_period, sector_key)
        if payload is not None:
            payload.setdefault("is_mock", False)
            cls._ledger_cache[cache_key] = {"timestamp": now, "data": payload}
            return payload

        mock_data = cls._build_mock_ledger(household_id, target_period, sector_key)
        if mock_data is not None:
            cls._ledger_cache[cache_key] = {"timestamp": now, "data": mock_data}
        return mock_data

    @classmethod
    def _fetch_ledger_from_backend(
        cls,
        household_id: str,
        period: str,
        sector: str,
    ) -> Optional[Dict[str, Any]]:
        backend_url = os.getenv("BACKEND_API_URL", "http://localhost:8080").rstrip("/")
        try:
            url = f"{backend_url}/api/reports/ledger-summary?householdId={household_id}&period={period}"
            req = urllib.request.Request(url, headers={"Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=2.0) as resp:
                if resp.status == 200:
                    payload = json.loads(resp.read().decode("utf-8"))
                    if isinstance(payload, dict) and "total_revenue" in payload:
                        payload.setdefault("is_mock", False)
                        return payload
        except Exception:
            pass
        return None

    _default_fetch_ledger_from_backend = _fetch_ledger_from_backend

    @classmethod
    def clear_cache(cls, household_id: Optional[str] = None) -> int:
        if not household_id:
            count = len(cls._ledger_cache)
            cls._ledger_cache.clear()
            return count
        keys_to_delete = [k for k in cls._ledger_cache if k.startswith(f"{household_id}:")]
        for k in keys_to_delete:
            del cls._ledger_cache[k]
        return len(keys_to_delete)

    @classmethod
    def extract_period(cls, question: str) -> str:
        q = question.lower()
        now = datetime.now()
        default_year = str(now.year)

        if "tháng trước" in q:
            prev_month = now.month - 1 or 12
            prev_year = now.year if now.month > 1 else now.year - 1
            return f"{prev_year}-{str(prev_month).zfill(2)}"

        month_match = re.search(r"tháng\s*(\d{1,2})(?:[/-](\d{4}))?", q)
        if month_match:
            month = month_match.group(1).zfill(2)
            year = month_match.group(2) or default_year
            return f"{year}-{month}"

        quarter_match = re.search(r"quý\s*([1-4])(?:[/-](\d{4}))?", q)
        if quarter_match:
            quarter = quarter_match.group(1)
            year = quarter_match.group(2) or default_year
            return f"{year}-Q{quarter}"

        return cls._current_period()

    @classmethod
    def answer_question(
        cls,
        question: str,
        household_id: str = "HKD_COMTAM_01",
        sector: str = "FNB",
        period: Optional[str] = None,
    ) -> Dict[str, Any]:
        if not question or not question.strip():
            raise ValueError("Câu hỏi không được để trống.")

        q = question.lower().strip()
        household_id, validated_period, sector_key = cls._validate_and_normalize_inputs(
            household_id=household_id,
            period=period,
            sector=sector,
        )
        tax_cfg = cls.TAX_RATES_BY_SECTOR.get(sector_key, cls.TAX_RATES_BY_SECTOR["FNB"])
        period = validated_period or cls.extract_period(question)

        def fmt_vnd(amount: float) -> str:
            return f"{amount:,.0f}".replace(",", ".") + " VNĐ"

        is_policy_question = any(
            kw in q for kw in [
                "thuế suất", "bao nhiêu phần trăm", "ngưỡng", "miễn thuế",
                "dưới ", "trở xuống", "thông tư", "nghị định",
                "máy tính tiền", "sổ sách", "luật"
            ]
        )

        sim_match = re.search(
            r"(?:nếu\s+doanh\s+thu|doanh\s+thu\s+giả\s+định|tính\s+thử|giả\s+sử).*?(\d+(?:[.,]\d+)?)\s*(triệu|tỷ)",
            q,
        )
        if sim_match and not is_policy_question and any(kw in q for kw in ["thuế", "nộp", "tính"]):
            val = float(sim_match.group(1).replace(",", "."))
            unit = sim_match.group(2)
            assumed_rev = val * (1_000_000_000 if unit == "tỷ" else 1_000_000)
            vat_pct = f"{tax_cfg['vat'] * 100:g}%"
            pit_pct = f"{tax_cfg['pit'] * 100:g}%"

            if assumed_rev <= 200_000_000:
                answer = (
                    f"Với mức doanh thu giả định {fmt_vnd(assumed_rev)} (từ 200 triệu đồng/năm trở xuống), "
                    f"hộ kinh doanh thuộc diện miễn thuế GTGT và thuế TNCN theo quy định áp dụng từ năm 2026. "
                    f"Tổng số thuế dự kiến phải nộp: 0 VNĐ."
                )
                citations = [
                    "Ngưỡng doanh thu miễn thuế hộ kinh doanh từ năm 2026 (200 triệu đồng/năm)",
                    f"Biểu thuế ngành {tax_cfg['name']}",
                ]
            else:
                vat = assumed_rev * tax_cfg["vat"]
                pit = assumed_rev * tax_cfg["pit"]
                total_tax = vat + pit
                answer = (
                    f"Với mức doanh thu giả định {fmt_vnd(assumed_rev)} (ngành {tax_cfg['name']}), số thuế dự kiến gồm: "
                    f"thuế GTGT {vat_pct} là {fmt_vnd(vat)} và thuế TNCN {pit_pct} là {fmt_vnd(pit)}. "
                    f"Tổng cộng: {fmt_vnd(total_tax)}."
                )
                citations = [f"Biểu thuế ngành {tax_cfg['name']}"]

            return {
                "status": "success",
                "household_id": household_id,
                "sector": sector_key,
                "period": period,
                "is_mock": False,
                "question": question,
                "intent": "TAX_SIMULATION",
                "answer": answer,
                "citations": citations,
                "disclaimer": "Kết quả ước tính dựa trên doanh thu giả định và quy định thuế 2026.",
                "suggested_questions": [
                    "Tháng này quán nộp bao nhiêu thuế?",
                    "Lợi nhuận ròng tháng này là bao nhiêu?",
                    "Món nào đang bán chạy nhất?",
                ],
            }
        
        if is_policy_question:
            rag_docs = cls._get_rag_service().truy_xuat(question, so_ket_qua=2)
            vat_pct = f"{tax_cfg['vat'] * 100:g}%"
            pit_pct = f"{tax_cfg['pit'] * 100:g}%"
            total_pct = f"{(tax_cfg['vat'] + tax_cfg['pit']) * 100:g}%"

            base_rate_text = (
                f"Đối với hộ kinh doanh lĩnh vực {tax_cfg['name']}, tỷ lệ tính thuế trên doanh thu là "
                f"{vat_pct} thuế GTGT và {pit_pct} thuế TNCN (tổng {total_pct})."
            )

            if rag_docs:
                top_doc = rag_docs[0]
                answer = f"{base_rate_text} {top_doc['content']}"
                citations = [f"{doc['title']} — {doc['source']}" for doc in rag_docs]
            else:
                answer = base_rate_text
                citations = [f"Biểu thuế áp dụng cho ngành {tax_cfg['name']}"]

            return {
                "status": "success",
                "household_id": household_id,
                "sector": sector_key,
                "period": period,
                "is_mock": False,
                "question": question,
                "intent": "TAX_POLICY_INQUIRY",
                "answer": answer,
                "citations": citations,
                "disclaimer": "Thông tin tham khảo quy định thuế hộ kinh doanh cập nhật năm 2026.",
                "suggested_questions": [
                    "Ngưỡng doanh thu miễn thuế năm 2026 là bao nhiêu?",
                    "Quy định hóa đơn điện tử máy tính tiền thế nào?",
                    "Tháng này quán nộp bao nhiêu thuế?",
                ],
            }

        data = cls.fetch_ledger_summary(household_id, period=period, sector=sector_key)
        if data is None:
            return {
                "status": "not_found",
                "household_id": household_id,
                "sector": sector_key,
                "period": period,
                "is_mock": True,
                "question": question,
                "intent": "HOUSEHOLD_NOT_FOUND",
                "answer": f"Không tìm thấy dữ liệu sổ sách cho mã hộ kinh doanh '{household_id}' trong kỳ {cls._format_period_label(period)}.",
                "citations": [],
                "disclaimer": "Vui lòng kiểm tra lại mã hộ kinh doanh hoặc kết nối Backend.",
                "suggested_questions": [],
            }

        is_mock = bool(data.get("is_mock", False))
        disclaimer = (
            "Lưu ý: Hệ thống đang dùng dữ liệu mô phỏng (offline) do chưa kết nối được máy chủ sổ sách Backend."
            if is_mock
            else "Số liệu được trích xuất trực tiếp từ sổ sách điện tử của hộ kinh doanh."
        )

        if any(kw in q for kw in ["hóa đơn", "chứng từ", "tỷ suất", "biên lợi nhuận"]):
            margin = round((data["net_profit"] / data["total_revenue"]) * 100, 1) if data["total_revenue"] else 0
            answer = (
                f"Trong {data['period']}, hệ thống ghi nhận {data['invoice_count']} hóa đơn bán ra và "
                f"{data['expense_invoice_count']} hóa đơn chi phí đầu vào. "
                f"Biên lợi nhuận ròng đạt {margin}% trên tổng doanh thu."
            )
            intent = "INVOICE_STATS_INQUIRY"
            citations = [f"Thống kê chứng từ {data['period']} (Cập nhật lúc {data['last_synced_at']})"]

        elif any(kw in q for kw in ["tóm tắt", "tổng hợp", "báo cáo thuế", "nghĩa vụ thuế"]):
            is_exempt = data["total_revenue"] <= 200_000_000
            vat_pct = f"{tax_cfg['vat'] * 100:g}%"
            pit_pct = f"{tax_cfg['pit'] * 100:g}%"
            if is_exempt:
                answer = (
                    f"Tóm tắt nghĩa vụ thuế {data['period']} của {data['household_name']} (ngành {tax_cfg['name']}): "
                    f"Doanh thu đạt {fmt_vnd(data['total_revenue'])} (dưới ngưỡng miễn thuế 200 triệu đồng/năm), "
                    f"thuế GTGT và TNCN phải nộp là 0 VNĐ. Hạn nộp tờ khai chậm nhất: {data['tax_deadline']}."
                )
            else:
                answer = (
                    f"Tóm tắt nghĩa vụ thuế {data['period']} của {data['household_name']} (ngành {tax_cfg['name']}): "
                    f"Doanh thu {fmt_vnd(data['total_revenue'])}, tổng thuế phải nộp {fmt_vnd(data['total_tax_payable'])} "
                    f"(GTGT {vat_pct}: {fmt_vnd(data['vat_payable'])}, TNCN {pit_pct}: {fmt_vnd(data['pit_payable'])}). "
                    f"Hạn nộp chậm nhất: {data['tax_deadline']}."
                )
            intent = "TAX_PERIOD_SUMMARY"
            citations = [
                f"Sổ doanh thu {data['period']}: {fmt_vnd(data['total_revenue'])} ({data['invoice_count']} hóa đơn)",
                f"Ngưỡng miễn thuế 2026 (200 triệu đồng/năm) & Biểu thuế ngành {tax_cfg['name']}",
            ]

        elif any(kw in q for kw in ["hạn", "bao giờ", "khi nào", "lịch nộp", "thời hạn"]):
                    answer = (
                        f"Đối với kỳ {data['period']}, thời hạn nộp hồ sơ khai thuế và nộp thuế chậm nhất của "
                        f"{data['household_name']} là ngày {data['tax_deadline']}."
                    )
                    intent = "TAX_DEADLINE_INQUIRY"
                    citations = [
                        f"Lịch kê khai thuế kỳ {data['period']}: Hạn chót {data['tax_deadline']}",
                        "Luật Quản lý thuế & quy định kê khai hộ kinh doanh 2026",
                    ]

        elif any(kw in q for kw in ["thuế", "nộp bao nhiêu", "kê khai", "gtgt", "tncn"]):
            if float(data.get("total_revenue", 0)) == 0:
                answer = (
                    f"Trong {data['period']}, doanh thu của {data['household_name']} là 0 VNĐ. "
                    "Kỳ này không phát sinh nghĩa vụ thuế GTGT và thuế TNCN, tổng số thuế tạm tính là 0 VNĐ."
                )
                intent = "ZERO_REVENUE_PERIOD"
                citations = [
                    f"Sổ doanh thu {data['period']}: 0 VNĐ ({data.get('invoice_count', 0)} hóa đơn bán ra)",
                ]
            else:
                vat_pct = f"{tax_cfg['vat'] * 100:g}%"
                pit_pct = f"{tax_cfg['pit'] * 100:g}%"
                if data["total_revenue"] <= 200_000_000:
                    answer = (
                        f"Trong {data['period']}, doanh thu của {data['household_name']} là {fmt_vnd(data['total_revenue'])} "
                        f"(chưa vượt ngưỡng 200 triệu đồng/năm áp dụng từ 2026), nên số thuế GTGT và TNCN tạm tính là 0 VNĐ. "
                        f"Hạn nộp tờ khai (nếu thuộc diện kê khai) chậm nhất là {data['tax_deadline']}."
                    )
                    citations = [
                        f"Sổ doanh thu {data['period']}: {fmt_vnd(data['total_revenue'])} ({data['invoice_count']} hóa đơn bán ra)",
                        "Ngưỡng doanh thu miễn thuế hộ kinh doanh từ năm 2026 (200 triệu đồng/năm)",
                    ]
                else:
                    answer = (
                        f"Trong {data['period']}, tổng số thuế dự kiến phải nộp của {data['household_name']} là "
                        f"{fmt_vnd(data['total_tax_payable'])} (gồm thuế GTGT {vat_pct}: {fmt_vnd(data['vat_payable'])} "
                        f"và thuế TNCN {pit_pct}: {fmt_vnd(data['pit_payable'])}). "
                        f"Hạn nộp chậm nhất là {data['tax_deadline']}."
                    )
                    citations = [
                        f"Sổ doanh thu {data['period']}: {fmt_vnd(data['total_revenue'])} ({data['invoice_count']} hóa đơn bán ra)",
                        f"Biểu thuế ngành {tax_cfg['name']}: GTGT {vat_pct} + TNCN {pit_pct}",
                    ]
                intent = "TAX_INQUIRY"

        elif any(kw in q for kw in ["lãi", "lời", "lỗ", "lợi nhuận"]):
            answer = (
                f"Tính trong {data['period']}, quán đạt lợi nhuận ròng (lãi) là {fmt_vnd(data['net_profit'])}, "
                f"được tính từ tổng doanh thu {fmt_vnd(data['total_revenue'])} trừ đi tổng chi phí đầu vào "
                f"{fmt_vnd(data['total_expense'])}."
            )
            intent = "PROFIT_INQUIRY"
            citations = [
                f"Sổ bán hàng {data['period']}: Doanh thu {fmt_vnd(data['total_revenue'])}",
                f"Sổ chi phí {data['period']}: Chi phí {fmt_vnd(data['total_expense'])} ({data['expense_invoice_count']} chứng từ mua vào)",
            ]

        elif any(kw in q for kw in ["doanh thu", "bán được", "chi phí", "nhập hàng"]):
            answer = (
                f"Trong {data['period']}, tổng doanh thu bán hàng của quán đạt {fmt_vnd(data['total_revenue'])} "
                f"qua {data['invoice_count']} đơn hàng; tổng chi phí nhập nguyên liệu & vận hành là "
                f"{fmt_vnd(data['total_expense'])}."
            )
            intent = "REVENUE_EXPENSE_INQUIRY"
            citations = [f"Sổ tổng hợp thu - chi {data['period']} (Cập nhật lúc {data['last_synced_at']})"]

        elif any(kw in q for kw in ["bán chạy", "món nào", "mặt hàng", "top"]):
            top_list = ", ".join([f"{item['name']} ({item['qty']} suất)" for item in data["top_items"]])
            answer = f"Top 3 món bán chạy nhất trong {data['period']} là: {top_list}."
            intent = "TOP_ITEMS_INQUIRY"
            citations = [f"Thống kê {data['invoice_count']} giao dịch POS trong {data['period']}"]


        else:
            answer = (
                "Tôi có thể giúp bạn tra cứu nhanh: số thuế phải nộp trong kỳ, lãi/lỗ, "
                "doanh thu – chi phí, hạn nộp thuế hoặc các món bán chạy nhất. Bạn muốn xem thông tin nào?"
            )
            intent = "GENERAL_HELP"
            citations = []

        tax_warning = cls._evaluate_tax_threshold_warning(float(data.get("total_revenue", 0)))

        return {
            "status": "success",
            "household_id": household_id,
            "sector": sector_key,
            "period": period,
            "is_mock": is_mock,
            "question": question,
            "intent": intent,
            "answer": answer,
            "tax_warning": tax_warning,
            "citations": citations,
            "disclaimer": disclaimer,
            "suggested_questions": [
                "Tháng này quán nộp bao nhiêu thuế?",
                "Lợi nhuận ròng tháng này là bao nhiêu?",
                "Món nào đang bán chạy nhất?",
            ],
        }
    @classmethod
    def get_periodic_tax_summary(
        cls,
        household_id: str = "HKD_COMTAM_01",
        period: Optional[str] = None,
        sector: Optional[str] = None,
    ) -> dict[str, Any]:
        """Tổng hợp báo cáo nghĩa vụ thuế định kỳ theo ngưỡng miễn thuế 200 triệu đồng/năm (2026)."""
        _, validated_period, sector_key = cls._validate_and_normalize_inputs(
            household_id=household_id,
            period=period,
            sector=sector,
        )
        target_period = validated_period or cls._current_period()
        tax_cfg = cls.TAX_RATES_BY_SECTOR.get(
            sector_key,
            cls.TAX_RATES_BY_SECTOR["FNB"],
        )

        ledger = cls.fetch_ledger_summary(
            household_id,
            period=target_period,
            sector=sector_key,
        )

        if ledger is None or ledger.get("status") == "not_found":
            return {
                "status": "not_found",
                "household_id": household_id,
                "period": target_period,
                "message": f"Không tìm thấy dữ liệu sổ sách của hộ kinh doanh '{household_id}'.",
            }

        is_mock = bool(ledger.get("is_mock", False))
        revenue = float(ledger.get("total_revenue", 0))
        threshold = 200_000_000
        is_exempt = revenue <= threshold
        vat_payable = 0.0 if is_exempt else float(ledger.get("vat_payable", round(revenue * tax_cfg["vat"])))
        pit_payable = 0.0 if is_exempt else float(ledger.get("pit_payable", round(revenue * tax_cfg["pit"])))
        total_tax_payable = vat_payable + pit_payable
        tax_warning = cls._evaluate_tax_threshold_warning(revenue)

        return {
            "status": "success",
            "household_id": household_id,
            "household_name": ledger.get("household_name", household_id),
            "sector": sector_key,
            "sector_name": tax_cfg["name"],
            "period": ledger.get("period", cls._format_period_label(target_period)),
            "is_mock": is_mock,
            "revenue_summary": {
                "total_revenue": revenue,
                "tax_free_threshold_2026": threshold,
                "is_tax_exempt": is_exempt,
                "threshold_usage_percent": round((revenue / threshold) * 100, 1) if threshold > 0 else 0.0,
            },
            "tax_breakdown": {
                "vat_rate": tax_cfg["vat"],
                "pit_rate": tax_cfg["pit"],
                "vat_payable": vat_payable,
                "pit_payable": pit_payable,
                "total_tax_payable": total_tax_payable,
            },
            "filing_deadline": ledger.get(  "tax_deadline", "Ngày 20 tháng kế tiếp"),
            "tax_warning": tax_warning,
            "disclaimer": "Báo cáo tổng hợp tự động từ dữ liệu sổ sách POS theo quy định thuế hộ kinh doanh 2026.",
        }

    @classmethod
    def get_tax_regulations(cls, keyword: Optional[str] = None) -> Dict[str, Any]:
        rag = cls._get_rag_service()
        items = rag.lay_tat_ca_luat(tu_khoa=keyword)
        return {
            "status": "success",
            "keyword": keyword or "",
            "total": len(items),
            "regulations": items,
        }
    