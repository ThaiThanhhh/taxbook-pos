import os
from dataclasses import dataclass
from datetime import date, datetime
from zoneinfo import ZoneInfo

VN_TZ = ZoneInfo("Asia/Ho_Chi_Minh")


@dataclass(frozen=True)
class Settings:
    backend_api_url: str
    backend_timeout_s: float
    data_source: str            # "backend" (mặc định) | "mock" (chỉ dùng khi dev/test/demo)
    tesseract_cmd: str | None
    ocr_lang: str
    ocr_max_bytes: int
    ocr_min_sharpness: float
    cash_expense_warn_vnd: int
    fixed_today: date | None    # AI_TODAY=YYYY-MM-DD để cố định "hôm nay" khi test/demo

    @property
    def use_mock(self) -> bool:
        return self.data_source == "mock"


def get_settings() -> Settings:
    today_raw = os.getenv("AI_TODAY", "").strip()
    return Settings(
        backend_api_url=os.getenv("BACKEND_API_URL", "http://localhost:3000/api/v1").rstrip("/"),
        backend_timeout_s=float(os.getenv("BACKEND_TIMEOUT_S", "3")),
        data_source=os.getenv("AI_DATA_SOURCE", "backend").strip().lower(),
        tesseract_cmd=os.getenv("TESSERACT_CMD") or None,
        ocr_lang=os.getenv("OCR_LANG", "vie+eng"),
        ocr_max_bytes=int(os.getenv("OCR_MAX_BYTES", str(5 * 1024 * 1024))),
        ocr_min_sharpness=float(os.getenv("OCR_MIN_SHARPNESS", "60")),
        # Quy tắc phụ trong tax-rules (DRAFT_UNVERIFIED): chi tiền mặt từ 5 triệu có thể không được trừ
        cash_expense_warn_vnd=int(os.getenv("CASH_EXPENSE_WARN_VND", "5000000")),
        fixed_today=date.fromisoformat(today_raw) if today_raw else None,
    )


def today() -> date:
    fixed = get_settings().fixed_today
    return fixed or datetime.now(VN_TZ).date()
