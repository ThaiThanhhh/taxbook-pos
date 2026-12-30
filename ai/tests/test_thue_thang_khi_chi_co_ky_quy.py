"""Câu mẫu của đề "tháng này tôi nộp bao nhiêu thuế" khi backend chỉ có kỳ quý:
nói rõ chưa có kỳ tháng rồi đưa số của quý chứa tháng đó, không bao giờ gọi đó là thuế của tháng."""
import pytest

from tests.test_backend_review_97 import (DEC, DEC_EMPTY, JAN, NEXT_Q1, Q3, Q4, SANDBOX_PARAMS, YEAR_DONE, ask, fake_backend)

Q = "tháng này tôi nộp bao nhiêu thuế"


def hoi(monkeypatch, periods, question=Q):
    monkeypatch.setenv("AI_TODAY", "2026-12-20")
    fake_backend(monkeypatch, {"/tax/periods": {"items": periods, "next_cursor": None}, "/tax/params": SANDBOX_PARAMS})
    return ask(question).json()


@pytest.mark.parametrize("question, thang", [(Q, "tháng 12/2026"), ("Thuế tháng 11 bao nhiêu?", "tháng 11/2026")])
@pytest.mark.parametrize("periods", [[Q4], [YEAR_DONE, Q3, Q4, NEXT_Q1]])
def test_dua_so_ca_quy_va_ghi_ro(monkeypatch, periods, question, thang):
    body = hoi(monkeypatch, periods, question)
    assert body["status"] == "ANSWERED" and body["refused"] is False
    assert body["answer"].startswith(f"Chưa có kỳ thuế cho {thang}")
    assert "số của cả quý 4/2026, không phải riêng " + thang in body["answer"]
    assert "404 ₫" in body["answer"] and "DRAFT_UNVERIFIED" in body["answer"]
    assert {s["id"] for s in body["sources"] if s["type"] == "TAX_PERIOD"} == {"Q4"}
    assert (body["period"]["from"], body["period"]["to"]) == ("2026-10-01", "2026-12-31")


def test_co_ky_thang_thi_dung_ky_thang(monkeypatch):
    body = hoi(monkeypatch, [Q4, DEC])
    assert body["answer"].startswith("Kỳ 2026-12") and "1.212 ₫" in body["answer"] and "404" not in body["answer"]


@pytest.mark.parametrize("periods, expected", [
    ([Q3], "Chưa có kỳ thuế cho tháng 12/2026"),            # quý không chứa tháng được hỏi
    ([YEAR_DONE, JAN], "Chưa có kỳ thuế cho tháng 12/2026"),  # không lấy kỳ năm thay
    ([{**Q4, "start_date": "2026-10-02"}], "Chưa có kỳ thuế cho tháng 12/2026"),
    ([{**Q4, "vat_vnd": None}], "Chưa có kỳ thuế cho tháng 12/2026"),
    ([Q4, DEC_EMPTY], "Kỳ 2026-12 chưa được tính thuế")])
def test_khong_co_quy_phu_hop_thi_van_tu_choi(monkeypatch, periods, expected):
    body = hoi(monkeypatch, periods)
    assert body["refused"] is True and body["answer"].startswith(expected) and " ₫" not in body["answer"]
