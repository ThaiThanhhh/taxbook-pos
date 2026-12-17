import pytest


@pytest.fixture(autouse=True)
def _env(monkeypatch):
    """Test chạy với dữ liệu mô phỏng và 'hôm nay' cố định = 13/11/2026 (ngày ví dụ trong Figma)."""
    monkeypatch.setenv("AI_DATA_SOURCE", "mock")
    monkeypatch.setenv("AI_TODAY", "2026-11-13")
    monkeypatch.delenv("TESSERACT_CMD", raising=False)
