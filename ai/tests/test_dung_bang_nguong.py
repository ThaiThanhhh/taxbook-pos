"""Ngưỡng 1 tỷ: từ 1 tỷ trở xuống là chưa vượt, không phải nộp GTGT và TNCN (giống backend, revenue_max_inclusive)."""
import pytest

from tests.test_backend_review_97 import Q4, SANDBOX_PARAMS, ask, fake_backend

TY = 1_000_000_000
QUY_TAC = "Hộ có doanh thu năm từ 1.000.000.000 ₫ trở xuống không phải nộp thuế GTGT và TNCN."


def hoi(monkeypatch, ytd, question):
    monkeypatch.setenv("AI_TODAY", "2026-12-31")
    fake_backend(monkeypatch, {"/tax/periods": {"items": [{**Q4, "ytd_revenue_vnd": ytd}], "next_cursor": None},
                               "/tax/params": SANDBOX_PARAMS})
    return ask(question).json()["answer"]


@pytest.mark.parametrize("ytd, co, khong", [
    (0, "Chưa vượt ngưỡng nên hộ hiện không phải nộp thuế", "đã vượt"),
    (TY - 1, "Chưa vượt ngưỡng nên hộ hiện không phải nộp thuế", "đã vượt"),
    (TY, "vừa bằng ngưỡng, chưa vượt nên hộ hiện không phải nộp thuế", "đã vượt"),
    (TY + 1, "đã vượt ngưỡng nên phải tính thuế GTGT và TNCN", "không phải nộp"),
])
def test_quanh_nguong_mot_ty(monkeypatch, ytd, co, khong):
    answer = hoi(monkeypatch, ytd, "Ngưỡng 1 tỷ của tôi tới đâu rồi?")
    assert co in answer and khong not in answer and "DRAFT_UNVERIFIED" in answer


@pytest.mark.parametrize("question", ["Doanh thu dưới 1 tỷ đóng thuế gì?", "doanh thu duoi 1 ty dong thue gi",
                                      "Doanh thu từ 1 tỷ trở xuống có phải nộp thuế không?"])
@pytest.mark.parametrize("ytd", [None, 0, TY, TY + 1])
def test_hoi_duoi_mot_ty_thi_tra_loi_thang(monkeypatch, question, ytd):
    assert hoi(monkeypatch, ytd, question).startswith(QUY_TAC)
