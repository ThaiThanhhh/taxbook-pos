import time
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from app.routers import assistant_router, ocr_router

app = FastAPI(
    title="TaxBook POS - AI Service",
    description="Module dich vu AI ho tro giai dap thue va OCR hoa don"
)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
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
    except Exception as exc:
        return JSONResponse(
            status_code=500,
            content={
                "status": "error",
                "message": "Lỗi nội bộ dịch vụ AI, vui lòng thử lại sau.",
                "detail": str(exc)
            }
        )
# Include router tu thu muc routers
app.include_router(ocr_router.router)
app.include_router(assistant_router.router)

@app.get("/")
def read_root():
    return {"service": "TaxBook AI Service", "status": "active"}

@app.get("/healthcheck")
def health_check():
    return {"status": "ok"}