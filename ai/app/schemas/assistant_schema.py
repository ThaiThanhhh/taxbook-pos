from typing import Literal, Optional

from pydantic import BaseModel, Field

PERIOD_PATTERN = r"^(\d{4}-\d{2}-\d{2}|\d{4}-(0[1-9]|1[0-2])|\d{4}-Q[1-4]|\d{4})$"


class AskRequest(BaseModel):
    question: str = Field(..., min_length=2, max_length=1000, examples=["Hôm nay lãi bao nhiêu?"])
    # Trường phụ: app truyền khi người dùng đang xem một ngày/kỳ cụ thể.
    period: Optional[str] = Field(default=None, pattern=PERIOD_PATTERN, examples=["2026-11", "2026-11-13", "2026-Q4"])


SourceType = Literal["REPORT", "CASHFLOW", "LEDGER", "TAX_PERIOD", "TAX_PARAMS", "REMINDER", "REGULATION"]


class AnswerSource(BaseModel):
    # --- theo hợp đồng ---
    type: SourceType
    id: str
    fields: list[str] = Field(default_factory=list)
    # --- trường phụ ---
    label: str
    screen: Optional[str] = Field(default=None, description="Màn mở khi chạm nguồn: M-60, M-61, M-50, M-70, M-71, M-74...")
    params: dict = Field(default_factory=dict)


AnswerStatus = Literal["ANSWERED", "NO_DATA", "OUT_OF_SCOPE", "HELP"]


class AskResponse(BaseModel):
    # --- theo hợp đồng ---
    answer: Optional[str]
    sources: list[AnswerSource] = Field(default_factory=list)
    refused: bool = Field(description="true khi thiếu dữ liệu hoặc câu hỏi ngoài phạm vi")
    refusal_reason: Optional[str] = None
    # --- trường phụ ---
    status: AnswerStatus
    intent: str
    period: Optional[dict] = None
    tax_unverified: bool = False
    is_mock: bool = False
    disclaimer: Optional[str] = None
    suggested_questions: list[str] = Field(default_factory=list)