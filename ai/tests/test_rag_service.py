from app.services.rag_service import TaxRAGService
from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)

def test_truy_xuat_nguong_mien_thue_2026():
    service = TaxRAGService()
    ket_qua = service.truy_xuat("Doanh thu năm 2026 bao nhiêu thì được miễn thuế hộ kinh doanh?")
    assert len(ket_qua) >= 1
    assert ket_qua[0]["id"] == "NGUONG_MIEN_THUE_2026"
    assert "200 triệu" in ket_qua[0]["content"]

def test_truy_xuat_hoa_don_may_tinh_tien():
    service = TaxRAGService()
    ket_qua = service.truy_xuat("Cửa hàng bán lẻ dùng máy tính tiền POS xuất hóa đơn điện tử thế nào?")
    assert len(ket_qua) >= 1
    ids = [muc["id"] for muc in ket_qua]
    assert "HOA_DON_DIEN_TU_MTT_2026" in ids

def test_tao_ngu_canh_prompt_co_can_cu():
    service = TaxRAGService()
    prompt = service.tao_ngu_canh_prompt("Hạn nộp tờ khai thuế theo quý là ngày nào?")
    assert "CĂN CỨ PHÁP LÝ THUẾ HỘ KINH DOANH 2026" in prompt
    assert "Nghị định 126/2020/NĐ-CP" in prompt


def test_cau_hoi_khong_lien_quan_tra_ve_rong():
    service = TaxRAGService()
    assert service.truy_xuat("Hôm nay trời mưa hay nắng?") == []
    assert service.tao_ngu_canh_prompt("") == ""

def test_truy_xuat_co_diem_tin_cay():
    service = TaxRAGService()
    ket_qua = service.truy_xuat("Ngưỡng doanh thu miễn thuế năm 2026 là bao nhiêu?")
    assert len(ket_qua) >= 1
    assert "relevance_score" in ket_qua[0]
    assert 0.5 <= ket_qua[0]["relevance_score"] <= 0.99

def test_api_lay_danh_sach_quy_dinh_thue_2026():
    res = client.get("/assistant/regulations")
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "success"
    assert data["total"] >= 5
    assert len(data["regulations"]) == data["total"]

def test_api_loc_quy_dinh_thue_theo_tu_khoa():
    res = client.get("/assistant/regulations", params={"keyword": "máy tính tiền"})
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "success"
    assert data["total"] >= 1
    assert any(item["id"] == "HOA_DON_DIEN_TU_MTT_2026" for item in data["regulations"])