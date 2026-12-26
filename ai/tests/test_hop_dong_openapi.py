from pathlib import Path

import numpy as np
import cv2
import pytest
from unittest.mock import patch
from fastapi.testclient import TestClient

from app.main import app
from app.services.ocr_service import OCRService

yaml = pytest.importorskip("yaml", reason="Cần cài pyyaml: pip install pyyaml")

OPENAPI = Path(__file__).resolve().parents[2] / "api" / "openapi.yaml"
pytestmark = pytest.mark.skipif(not OPENAPI.exists(), reason="Không thấy api/openapi.yaml ở gốc repo")

client = TestClient(app)


@pytest.fixture(scope="module")
def spec():
    return yaml.safe_load(OPENAPI.read_text(encoding="utf-8"))


def _resolve(spec, schema):
    while "$ref" in schema:
        node = spec
        for part in schema["$ref"].lstrip("#/").split("/"):
            node = node[part]
        schema = node
    return schema


def kiem_tra(spec, value, schema, path="$"):
    """Kiểm tra value theo schema OpenAPI (đủ dùng: $ref, allOf, type, required, enum, items, nullable)."""
    schema = _resolve(spec, schema)
    if "allOf" in schema:
        for sub in schema["allOf"]:
            kiem_tra(spec, value, sub, path)
        return
    if value is None:
        assert schema.get("nullable"), f"{path}: không được null"
        return
    t = schema.get("type")
    kieu = {"object": dict, "array": list, "string": str, "boolean": bool, "integer": int, "number": (int, float)}
    if t:
        assert isinstance(value, kieu[t]) and not (t in ("integer", "number") and isinstance(value, bool)), \
            f"{path}: phải là {t}, đang là {type(value).__name__}"
    if "enum" in schema:
        assert value in schema["enum"], f"{path}: {value!r} không thuộc {schema['enum']}"
    if t == "object":
        for key in schema.get("required", []):
            assert key in value, f"{path}: thiếu trường bắt buộc '{key}'"
        for key, sub in schema.get("properties", {}).items():
            if key in value:
                kiem_tra(spec, value[key], sub, f"{path}.{key}")
    if t == "array":
        for i, item in enumerate(value):
            kiem_tra(spec, item, schema.get("items", {}), f"{path}[{i}]")


def schema_200(spec, path):
    return spec["paths"][path]["post"]["responses"]["200"]["content"]["application/json"]["schema"]


def _anh_net():
    img = np.full((300, 600, 3), 255, dtype=np.uint8)
    cv2.putText(img, "HOA DON", (20, 150), cv2.FONT_HERSHEY_SIMPLEX, 2, (0, 0, 0), 3)
    return cv2.imencode(".png", img)[1].tobytes()


HOA_DON_DU = ("CÔNG TY CỔ PHẦN ZENTECH\nMã số thuế: 0312345678\nSố hóa đơn: 0004589\n"
              "Ngày 11/11/2026\nTổng cộng tiền thanh toán: 2.500.000 VNĐ")


# ---------------- /ai/expense-ocr ----------------
def test_ocr_nhan_truong_image_theo_hop_dong(spec):
    body = spec["paths"]["/ai/expense-ocr"]["post"]["requestBody"]["content"]["multipart/form-data"]["schema"]
    assert body["required"] == ["image"]
    with patch.object(OCRService, "extract_raw_text", return_value=HOA_DON_DU):
        res = client.post("/ai/expense-ocr", files={"image": ("hd.png", _anh_net(), "image/png")})
    assert res.status_code == 200, res.text
    kiem_tra(spec, res.json(), schema_200(spec, "/ai/expense-ocr"))
    assert res.json()["status"] == "DRAFT"
    assert res.json()["draft"]["date"] == "2026-11-11"


def test_ocr_anh_mo_la_low_quality(spec):
    mo = cv2.imencode(".jpg", np.full((200, 200, 3), 128, dtype=np.uint8))[1].tobytes()
    res = client.post("/ai/expense-ocr", files={"image": ("mo.jpg", mo, "image/jpeg")})
    kiem_tra(spec, res.json(), schema_200(spec, "/ai/expense-ocr"))
    assert res.json()["status"] == "LOW_QUALITY"
    assert "draft" not in res.json()


def test_ocr_van_nhan_ten_cu_file():
    with patch.object(OCRService, "extract_raw_text", return_value=HOA_DON_DU):
        res = client.post("/ai/expense-ocr", files={"file": ("hd.png", _anh_net(), "image/png")})
    assert res.status_code == 200


def test_ocr_thieu_anh_tra_loi_theo_hop_dong(spec):
    res = client.post("/ai/expense-ocr")
    assert res.status_code == 422
    kiem_tra(spec, res.json(), {"$ref": "#/components/schemas/ErrorEnvelope"})
    assert res.json()["error"]["details"][0]["field"] == "image"


# ---------------- /ai/ask ----------------
@pytest.mark.parametrize("q", [
    "Hôm nay lãi bao nhiêu?", "Món nào bán chạy nhất tháng này?", "Dòng tiền tuần này thế nào?",
    "Thuế tạm tính kỳ này là bao nhiêu?", "Doanh thu năm nay đã gần ngưỡng chưa?",
    "Ngành của tôi chịu thuế suất bao nhiêu phần trăm?", "Khi nào hết hạn nộp thuế?",
    "Chi phí trả tiền mặt 6 triệu có được trừ không?", "Tháng 12 lãi bao nhiêu?",
    "Hôm nay trời mưa không?", "Quán bên cạnh lãi bao nhiêu?", "Xin chào",
])
def test_ask_dung_hop_dong(spec, q):
    res = client.post("/ai/ask", json={"question": q})
    assert res.status_code == 200
    kiem_tra(spec, res.json(), schema_200(spec, "/ai/ask"))


@pytest.mark.parametrize("q,refused", [
    ("Hôm nay lãi bao nhiêu?", False), ("Tháng 12 lãi bao nhiêu?", True),
    ("Hôm nay trời mưa không?", True), ("Quán bên cạnh lãi bao nhiêu?", True), ("Xin chào", False),
])
def test_ask_refused(q, refused):
    data = client.post("/ai/ask", json={"question": q}).json()
    assert data["refused"] is refused
    assert (data["refusal_reason"] is not None) is refused


def test_ask_cau_hoi_1000_ky_tu_van_nhan():
    assert client.post("/ai/ask", json={"question": "Hôm nay lãi bao nhiêu? " + "a" * 970}).status_code == 200


def test_loi_dung_hop_dong(spec):
    res = client.post("/ai/ask", json={"question": "   "})
    assert res.status_code == 422
    kiem_tra(spec, res.json(), {"$ref": "#/components/schemas/ErrorEnvelope"})