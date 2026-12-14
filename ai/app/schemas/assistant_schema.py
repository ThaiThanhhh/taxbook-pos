from typing import Literal, Optional

from pydantic import BaseModel, Field

PERIOD_PATTERN = r"^(\d{4}-\d{2}-\d{2}|\d{4}-(0[1-9]|1[0-2])|\d{4}-Q[1-4]|\d{4})$"


class AskRequest(BaseModel):
    question: str = Field(..., min_length=2, max_length=500, examples=["Hôm nay lãi bao nhiêu?"])
    # Tùy chọn: app truyền khi người dùng đang xem một ngày/kỳ cụ thể. Nếu bỏ trống, AI đọc từ câu hỏi.
    period: Optional[str] = Field(default=None, pattern=PERIOD_PATTERN, examples=["2026-11", "2026-11-13", "2026-Q4"])


SourceType = Literal["REPORT", "CASHFLOW", "LEDGER", "TAX_PERIOD", "TAX_PARAMS", "REMINDER", "REGULATION"]


class AnswerSource(BaseModel):
    """Nguồn số liệu AI đã dùng. App hiển thị dưới câu trả lời; chạm vào thì mở `screen`."""
    type: SourceType
    label: str
    screen: Optional[str] = Field(default=None, description="Màn hình mở khi chạm nguồn: M-60, M-61, M-50, M-70, M-71, M-74...")
    params: dict = Field(default_factory=dict, description="Tham số để mở đúng chỗ, ví dụ {'from': '2026-11-13', 'to': '2026-11-13'}")


AnswerStatus = Literal["ANSWERED", "NO_DATA", "OUT_OF_SCOPE", "HELP"]


class AskResponse(BaseModel):
    status: AnswerStatus
    intent: str
    answer: str
    sources: list[AnswerSource] = Field(default_factory=list)
    period: Optional[dict] = Field(default=None, description="Khoảng thời gian AI đã hiểu: {from, to, label}")
    tax_unverified: bool = Field(default=False, description="True nếu câu trả lời dùng tham số thuế DRAFT_UNVERIFIED")
    is_mock: bool = False
    disclaimer: Optional[str] = None
    suggested_questions: list[str] = Field(default_factory=list)
