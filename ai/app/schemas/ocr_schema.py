from typing import Literal, Optional

from pydantic import BaseModel, Field


class ExpenseDraft(BaseModel):
    """Bản nháp chi phí để app điền sẵn vào M-53. Ô nào AI không đọc chắc thì để null, không đoán."""
    amount_vnd: Optional[int] = Field(default=None, description="Số tiền nguyên dương, đơn vị đồng")
    expense_date: Optional[str] = Field(default=None, description="YYYY-MM-DD, không ở tương lai")
    supplier_name: Optional[str] = None
    supplier_tax_code: Optional[str] = None
    invoice_number: Optional[str] = None
    payment_method_hint: Optional[Literal["CASH", "BANK_TRANSFER"]] = None
    note: Optional[str] = None


class OcrWarning(BaseModel):
    code: str
    message: str
    field: Optional[str] = None


class ExpenseOcrResponse(BaseModel):
    status: Literal["READ_OK", "PARTIAL", "UNREADABLE"]
    draft: ExpenseDraft
    need_user_confirmation: Literal[True] = True  # Luôn phải có bước người xác nhận (UC-10 bước 3, NT-09)
    confidence_score: float
    warnings: list[OcrWarning] = Field(default_factory=list)
    image_quality: dict
    details: dict = Field(default_factory=dict, description="Các trường đọc thêm (VAT, ký hiệu, mã tra cứu...) để tham khảo")
    raw_text: str = ""
