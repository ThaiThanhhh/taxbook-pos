from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse


class AIError(Exception):
    def __init__(self, status_code: int, code: str, message: str, details: Any = None):
        super().__init__(message)
        self.status_code = status_code
        self.code = code
        self.message = message
        self.details = details


def validation_failed(message: str, field: str | None = None) -> AIError:
    details = [{"field": field, "message": message}] if field else None
    return AIError(422, "VALIDATION_FAILED", message, details)


def provider_unavailable(message: str = "Dịch vụ AI tạm thời không dùng được, vui lòng thử lại sau.") -> AIError:
    return AIError(503, "PROVIDER_UNAVAILABLE", message)


def _body(code: str, message: str, details: Any = None) -> dict:
    return {"code": code, "message": message, "details": details}


def register_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(AIError)
    async def _ai_error(_: Request, exc: AIError):
        return JSONResponse(status_code=exc.status_code, content=_body(exc.code, exc.message, exc.details))

    @app.exception_handler(RequestValidationError)
    async def _validation(_: Request, exc: RequestValidationError):
        details = [
            {"field": ".".join(str(p) for p in err.get("loc", []) if p != "body"), "message": err.get("msg", "")}
            for err in exc.errors()
        ]
        return JSONResponse(
            status_code=422,
            content=_body("VALIDATION_FAILED", "Dữ liệu gửi lên không hợp lệ.", details),
        )
