"""Các cách hỏi tự nhiên của chủ hộ từng bị hiểu sai: hạn nộp thuế và tổng chi phí."""
import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.services.assistant_service import detect_intent

client = TestClient(app)


@pytest.mark.parametrize("question", [
    "khi nào tôi phải nộp thuế", "Bao giờ phải nộp thuế?", "khi nào nộp thuế", "khi nao toi phai nop thue",
    "tôi phải nộp thuế khi nào", "nộp thuế ngày nào", "chừng nào quán mình đóng thuế", "bao giờ phải kê khai"])
def test_hoi_han_nop_thue(question):
    assert detect_intent(question) == "TAX_DEADLINE"


@pytest.mark.parametrize("question, intent", [
    ("tháng này tôi nộp bao nhiêu thuế", "TAX_AMOUNT"),
    ("khi nào nộp thuế thì nộp bao nhiêu", "TAX_DEADLINE"),  # giữ như trước khi sửa
    ("khi nào doanh thu vượt ngưỡng phải nộp thuế", "TAX_THRESHOLD"),
    ("nếu doanh thu 2 tỷ thì khi nào phải nộp thuế", "TAX_WHAT_IF")])
def test_cau_hoi_thue_khac_khong_doi(question, intent):
    assert detect_intent(question) == intent


@pytest.mark.parametrize("question", [
    "tháng này chi hết bao nhiêu", "quán mình tháng này chi hết bao nhiêu", "tháng này tốn bao nhiêu",
    "hôm nay tốn hết bao nhiêu tiền", "tháng này tiêu hết bao nhiêu", "thang nay chi het bao nhieu"])
def test_hoi_tong_chi_phi(question):
    assert detect_intent(question) == "REVENUE_EXPENSE"


@pytest.mark.parametrize("question", [
    "còn tồn bao nhiêu", "ton kho bao nhieu", "mục tiêu bao nhiêu", "tiền điện tháng này tốn bao nhiêu", "mua rau tốn bao nhiêu",
    "tháng này tốn bao nhiêu tiền nhập hàng", "tháng này tốn bao nhiêu tiền thuê nhà"])
def test_khong_nham_thanh_tong_chi_phi(question):
    assert detect_intent(question) != "REVENUE_EXPENSE"


@pytest.mark.parametrize("question", ["khi nào tôi nộp tiền thuê nhà", "đóng tiền thuê mặt bằng ngày nào", "tiền thuê nhà tháng này bao nhiêu",
    "khi nao toi nop tien thue nha", "dong tien thue mat bang ngay nao", "khi nao tra thue nha", "han nop tien thue mat bang",
    "tien thue nha thang nay bao nhieu"])
def test_tien_thue_nha_khong_phai_thue(question):
    assert not detect_intent(question).startswith("TAX")


@pytest.mark.parametrize("question, intent", [
    ("khi nào nộp thuế cho thuê nhà", "TAX_DEADLINE"), ("khi nao nop thue cho thue nha", "TAX_DEADLINE"),
    ("dong thue cho thue mat bang ngay nao", "TAX_DEADLINE"), ("khi nao nop thue nha minh", "TAX_DEADLINE"),  # "thuế nhà mình"
    ("khi nao dong thue nha dat", "TAX_DEADLINE"), ("nop tien thue khi nao", "TAX_DEADLINE"),
    ("tien thue cho thue nha bao nhieu", "TAX_AMOUNT"), ("tien thue cua hang thang nay", "TAX_AMOUNT")])
def test_hoi_thue_that_thi_van_la_thue(question, intent):
    assert detect_intent(question) == intent


def test_tra_loi_dung_noi_dung():
    han = client.post("/ai/ask", json={"question": "khi nào tôi phải nộp thuế"}).json()
    assert han["status"] == "ANSWERED" and "Hạn nộp thuế" in han["answer"] and han["sources"]
    chi = client.post("/ai/ask", json={"question": "tháng này chi hết bao nhiêu"}).json()
    assert chi["status"] == "ANSWERED" and "chi phí 16.750.000 ₫" in chi["answer"] and chi["sources"]
