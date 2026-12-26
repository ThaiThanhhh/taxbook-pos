from typing import Literal, Optional

from pydantic import BaseModel, Field


class ExpenseDraft(BaseModel):
    # --- theo hợp đồng (ExpenseInput) ---
    date: Optional[str] = Field(default=None, description="YYYY-MM-DD; null nếu không đọc được")
    amount_vnd: Optional[int] = Field(default=None, description="Số nguyên VND; null nếu không đọc được")
    category: str = Field(default="", description="AI không đoán loại chi phí: để chuỗi rỗng, người dùng chọn")
    vendor: Optional[str] = None
    source: Literal["OCR"] = "OCR"
    # --- trường phụ ---
    supplier_tax_code: Optional[str] = None
    invoice_number: Optional[str] = None
    payment_method_hint: Optional[Literal["CASH", "BANK_TRANSFER"]] = None
    note: Optional[str] = None


class OcrWarning(BaseModel):
    code: str
    message: str
    field: Optional[str] = None


class ExpenseOcrResult(BaseModel):
    # --- theo hợp đồng ---
    status: Literal["DRAFT", "LOW_QUALITY"] = Field(description="LOW_QUALITY: ảnh mờ, cần chụp lại hoặc nhập tay")
    draft: Optional[ExpenseDraft] = Field(default=None, description="Không có khi LOW_QUALITY")
    confidence: float = Field(ge=0, le=1)
    # --- trường phụ ---
    read_status: Literal["READ_OK", "PARTIAL", "UNREADABLE"]
    need_user_confirmation: Literal[True] = True
    warnings: list[OcrWarning] = Field(default_factory=list)
    image_quality: dict = Field(default_factory=dict)
    details: dict = Field(default_factory=dict)
    raw_text: str = ""


def to_contract(result: dict) -> dict:
    """Đổi kết quả nội bộ của OCRService.build_expense_draft sang hình dạng hợp đồng."""
    d = result["draft"]
    low_quality = result["status"] == "UNREADABLE"
    draft = None if low_quality else {
        "date": d.get("expense_date"),
        "amount_vnd": d.get("amount_vnd"),
        "category": "",
        "vendor": d.get("supplier_name"),
        "source": "OCR",
        "supplier_tax_code": d.get("supplier_tax_code"),
        "invoice_number": d.get("invoice_number"),
        "payment_method_hint": d.get("payment_method_hint"),
        "note": d.get("note"),
    }
    out = {
        "status": "LOW_QUALITY" if low_quality else "DRAFT",
        "confidence": float(result.get("confidence_score") or 0.0),
        "read_status": result["status"],
        "need_user_confirmation": True,
        "warnings": result.get("warnings", []),
        "image_quality": result.get("image_quality", {}),
        "details": result.get("details", {}),
        "raw_text": result.get("raw_text", ""),
    }
    if draft is not None:  # hợp đồng: ảnh mờ thì không có "draft" (không phải draft: null)
        out["draft"] = draft
    return out