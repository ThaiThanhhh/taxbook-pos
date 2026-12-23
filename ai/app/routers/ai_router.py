from typing import Optional

from fastapi import APIRouter, File, Header, UploadFile
from fastapi.concurrency import run_in_threadpool

from app.core.config import get_settings
from app.core.errors import AIError, provider_unavailable, validation_failed
from app.schemas.assistant_schema import AskRequest, AskResponse
from app.schemas.ocr_schema import ExpenseOcrResult, to_contract
from app.services.assistant_service import LedgerAssistantService
from app.services.backend_client import get_data_source
from app.services.ocr_service import OCRService, OcrEngineError

router = APIRouter(prefix="/ai", tags=["AI"])

ALLOWED_IMAGE_TYPES = {"image/jpeg", "image/jpg", "image/png", "image/webp"}

ERR = {"model": dict}


@router.post(
    "/expense-ocr",
    response_model=ExpenseOcrResult,
    response_model_exclude_unset=True,
    summary="UC-10: đọc ảnh chứng từ thành bản nháp chi phí (chưa ghi sổ)",
    responses={422: ERR, 503: ERR},
)
async def expense_ocr(
    image: Optional[UploadFile] = File(default=None, description="Ảnh chứng từ (theo openapi.yaml)"),
    file: Optional[UploadFile] = File(default=None, description="Tên cũ, giữ để tương thích"),
):
    """Trả bản nháp để app hiện ở M-53 cạnh ảnh gốc. Không ghi sổ: app phải gọi
    POST /expenses rồi POST /expenses/{id}/confirm sau khi người dùng kiểm tra.

    - 422 VALIDATION_FAILED: thiếu ảnh, sai định dạng, tệp rỗng, quá dung lượng, ảnh hỏng.
    - 503 PROVIDER_UNAVAILABLE: bộ máy OCR lỗi → app chuyển sang nhập tay, giữ ảnh để thử sau.
    """
    upload = image or file
    if upload is None:
        raise validation_failed("Thiếu ảnh chứng từ (trường image).", "image")
    settings = get_settings()
    if upload.content_type not in ALLOWED_IMAGE_TYPES:
        raise validation_failed("Định dạng ảnh không hợp lệ. Chỉ nhận JPG, PNG, WEBP.", "image")
    contents = await upload.read()
    if not contents:
        raise validation_failed("Tệp ảnh rỗng.", "image")
    if len(contents) > settings.ocr_max_bytes:
        raise validation_failed(f"Ảnh vượt quá {settings.ocr_max_bytes // (1024 * 1024)}MB.", "image")
    try:
        result = await run_in_threadpool(OCRService.process_invoice, contents)
    except ValueError as exc:  # ảnh không giải mã được
        raise validation_failed(str(exc), "image")
    except OcrEngineError:
        raise provider_unavailable("Chưa đọc được chứng từ lúc này. Bạn nhập tay trước, ảnh đã được giữ để thử lại sau.")
    return to_contract(result)


@router.post(
    "/ask",
    response_model=AskResponse,
    summary="UC-16: hỏi đáp số liệu của hộ, câu trả lời kèm nguồn",
    responses={401: ERR, 403: ERR, 422: ERR, 503: ERR},
)
async def ask(payload: AskRequest, authorization: Optional[str] = Header(default=None)):
    """Hộ được xác định bằng token người dùng (chuyển tiếp sang backend), không nhận household_id từ client.

    - 422 VALIDATION_FAILED: câu hỏi rỗng/quá dài, `period` sai định dạng.
    - 503 PROVIDER_UNAVAILABLE: không đọc được máy chủ sổ sách → app gợi ý xem báo cáo thủ công.
    """
    if not payload.question.strip():
        raise validation_failed("Vui lòng nhập câu hỏi.", "question")
    ds = get_data_source(authorization)
    try:
        return await run_in_threadpool(LedgerAssistantService.answer, payload.question.strip(), ds, payload.period)
    except AIError:
        raise
    except ValueError as exc:
        raise validation_failed(str(exc), "period")


@router.get("/suggestions", summary="3–4 câu hỏi gợi ý cho M-80")
def suggestions():
    return {"suggestions": LedgerAssistantService.suggestions()}


@router.get("/health", summary="Trạng thái dịch vụ AI")
def health():
    s = get_settings()
    return {"status": "ok", "data_source": s.data_source, "ocr_lang": s.ocr_lang}