import os
import json
import urllib.request
from typing import Optional
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field
from app.services.assistant_service import LedgerAssistantService

router = APIRouter(prefix="/assistant", tags=["AI Ledger Assistant"])


class AskRequest(BaseModel):
    question: str = Field(..., min_length=2, json_schema_extra={"example": "Tháng này tôi nộp bao nhiêu thuế?"})
    household_id: str = Field(default="HKD_COMTAM_01", json_schema_extra={"example": "HKD_COMTAM_01"})
    sector: str = Field(default="FNB", json_schema_extra={"example": "FNB"})
    period: Optional[str] = Field(default=None, json_schema_extra={"example": "2026-11"})

@router.post("/ask", summary="Hỏi đáp sổ sách & thuế dẫn nguồn số liệu")
async def ask_ledger_assistant(payload: AskRequest):
    if not payload.question or not payload.question.strip():
        raise HTTPException(status_code=400, detail="Vui lòng nhập nội dung câu hỏi.")
    try:
        return LedgerAssistantService.answer_question(
            question=payload.question,
            household_id=payload.household_id,
            sector=payload.sector,
            period=payload.period,
        )
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    
@router.get("/suggestions", summary="Lấy danh sách câu hỏi gợi ý nhanh cho màn hình chat")
def get_suggested_questions():
    return {
        "status": "success",
        "suggestions": [
            "Tháng này quán nộp bao nhiêu thuế?",
            "Lợi nhuận ròng tháng này là bao nhiêu?",
            "Món nào đang bán chạy nhất?",
            "Doanh thu dưới 100 triệu có phải nộp thuế không?",
            "Tháng này có bao nhiêu hóa đơn và biên lợi nhuận thế nào?"
        ]
    }

@router.post("/refresh-cache")
def refresh_ledger_cache(household_id: Optional[str] = None):
    """Xóa bộ nhớ đệm số liệu sổ sách của hộ kinh doanh."""
    cleared = LedgerAssistantService.clear_cache(household_id=household_id)
    return {
        "status": "success",
        "household_id": household_id or "ALL",
        "cleared_entries": cleared,
    }

@router.get("/regulations")
def get_tax_regulations(keyword: Optional[str] = None):
    """Tra cứu danh mục quy định thuế hộ kinh doanh 2026 (có hỗ trợ lọc theo từ khóa)."""
    return LedgerAssistantService.get_tax_regulations(keyword=keyword)

@router.get("/tax-summary")
def get_tax_summary(
    household_id: str = "HKD_COMTAM_01",
    period: Optional[str] = None,
    sector: Optional[str] = None,
):
    """Xuất báo cáo tóm tắt nghĩa vụ thuế định kỳ của hộ kinh doanh (áp dụng quy định 2026)."""
    try:
        return LedgerAssistantService.get_periodic_tax_summary(
            household_id=household_id,
            period=period,
            sector=sector,
        )
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))