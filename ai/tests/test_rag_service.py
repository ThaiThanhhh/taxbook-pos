from app.services.rag_service import TaxRAGService


def test_truy_xuat_phuong_phap_tncn():
    ket_qua = TaxRAGService().truy_xuat("Có mấy cách tính thuế TNCN theo lợi nhuận?")
    assert ket_qua and ket_qua[0]["id"] == "PHUONG_PHAP_TNCN"


def test_truy_xuat_hoa_don_dien_tu():
    ids = [m["id"] for m in TaxRAGService().truy_xuat("Khi nào phải xuất hóa đơn điện tử?")]
    assert "HOA_DON_DIEN_TU" in ids


def test_moi_muc_deu_co_nguon_va_trang_thai():
    for muc in TaxRAGService().lay_tat_ca_luat():
        assert muc["source"]
        assert muc["status"] == "DRAFT_UNVERIFIED"


def test_kho_quy_dinh_khong_gan_cung_nguong():
    """Ngưỡng và tỷ lệ là dữ liệu tham số thuế (ADR-007, ADR-013), không viết số vào kho quy định."""
    for muc in TaxRAGService().lay_tat_ca_luat():
        assert "200 triệu" not in muc["content"]
        assert "1 tỷ" not in muc["content"]


def test_tao_ngu_canh_prompt_co_nguon():
    prompt = TaxRAGService().tao_ngu_canh_prompt("Chốt kỳ xong có sửa số liệu được không?")
    assert "tax-rules" in prompt or "SRS" in prompt


def test_cau_hoi_khong_lien_quan_tra_ve_rong():
    assert TaxRAGService().truy_xuat("Hôm nay trời mưa hay nắng?") == []
