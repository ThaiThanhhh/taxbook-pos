import os
import json
import urllib.request
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field
from app.services.assistant_service import LedgerAssistantService

router = APIRouter(prefix="/assistant", tags=["AI Ledger Assistant"])


class AskRequest(BaseModel):
    question: str = Field(..., min_length=2, json_schema_extra={"example": "Tháng này tôi nộp bao nhiêu thuế?"})
    household_id: str = Field(default="HKD_COMTAM_01", json_schema_extra={"example": "HKD_COMTAM_01"})
    sector: str = "FNB"

@router.post("/ask", summary="Hỏi đáp sổ sách & thuế dẫn nguồn số liệu")
async def ask_ledger_assistant(payload: AskRequest):
    if not payload.question.strip():
        raise HTTPException(status_code=400, detail="Vui lòng nhập nội dung câu hỏi.")
    return LedgerAssistantService.answer_question(
        question=payload.question,
        household_id=payload.household_id,
        sector=payload.sector,
    )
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
@router.post("/refresh-cache", summary="Xóa cache sổ sách để đồng bộ số liệu mới nhất")
def refresh_ledger_cache(household_id: str | None = None):
    cleared = LedgerAssistantService.clear_cache(household_id)
    return {
        "status": "success",
        "cleared_entries": cleared,
        "household_id": household_id or "ALL"
    }