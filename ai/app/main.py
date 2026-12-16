import logging
import os
import time

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.core.errors import register_error_handlers
from app.routers import ai_router

logger = logging.getLogger("dt13.ai")

app = FastAPI(
    title="DT13 \"bán là có sổ\" – Dịch vụ AI",
    version="1.1.0",
    description="OCR chứng từ chi phí (UC-10) và trợ lý hỏi đáp số liệu (UC-16). "
                "AI chỉ đề xuất; người dùng xác nhận mới ghi sổ.",
)

raw_origins = os.getenv("ALLOWED_ORIGINS", "*").strip()
allowed_origins = ["*"] if raw_origins == "*" else [o.strip() for o in raw_origins.split(",") if o.strip()]

app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=(allowed_origins != ["*"]),
    allow_methods=["*"],
    allow_headers=["*"],
)

register_error_handlers(app)


@app.middleware("http")
async def add_process_time_header(request: Request, call_next):
    start_time = time.perf_counter()
    try:
        response = await call_next(request)
    except Exception:
        logger.exception("Unhandled error in AI service")
        return JSONResponse(
            status_code=500,
            content={"code": "INTERNAL_ERROR", "message": "Lỗi nội bộ dịch vụ AI, vui lòng thử lại sau.", "details": None},
        )
    response.headers["X-Process-Time-Ms"] = str(round((time.perf_counter() - start_time) * 1000, 2))
    return response


@app.get("/")
def read_root():
    return {"service": "DT13 AI Service", "status": "active"}


@app.get("/healthcheck")
def healthcheck():
    return {"status": "ok"}


app.include_router(ai_router.router)
