import logging
import os
import time
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from app.routers import assistant_router, ocr_router

logger = logging.getLogger("taxbook.ai")

app = FastAPI(title="TaxBook AI Service", version="1.0.0")

raw_origins = os.getenv("ALLOWED_ORIGINS", "*").strip()
allowed_origins = ["*"] if raw_origins == "*" else [o.strip() for o in raw_origins.split(",") if o.strip()]

app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=(allowed_origins != ["*"]),
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.middleware("http")
async def add_process_time_header(request: Request, call_next):
    start_time = time.perf_counter()
    try:
        response = await call_next(request)
        process_time_ms = round((time.perf_counter() - start_time) * 1000, 2)
        response.headers["X-Process-Time-Ms"] = str(process_time_ms)
        return response
    except Exception:
        logger.exception("Unhandled error in AI service")
        return JSONResponse(
            status_code=500,
            content={
                "status": "error",
                "message": "Lỗi nội bộ dịch vụ AI, vui lòng thử lại sau."
            }
        )


@app.get("/")
def read_root():
    return {"service": "TaxBook AI Service", "status": "active"}

@app.get("/healthcheck")
def healthcheck():
    return {"status": "ok"}

app.include_router(ocr_router.router)
app.include_router(assistant_router.router)