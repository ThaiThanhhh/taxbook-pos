from tinh_thue import tinh_thue

# Test mốc biên 1 tỷ / 3 tỷ / 50 tỷ và quy tắc làm tròn theo quyết định mục 3 (phân công 06/12).
#   Mốc biên (ADR-018): cận trên thuộc khung dưới. <= 1 tỷ miễn; > 1-3 tỷ; > 3-50 tỷ; > 50 tỷ.
#   Làm tròn (ADR-017): cắt phần lẻ xuống đồng, MỘT lần cho mỗi sắc thuế/nhóm ngành/kỳ, không làm tròn từng dòng hàng.
# Giá trị kỳ vọng tính tay (không lấy từ hàm), để hàm tinh_thue đóng vai bên được kiểm tra.
# Cùng bộ số này sẽ chạy trên API thật khi POST /tax/periods/{id}/calculate có (Hoài Bảo, hạn 10/12).
TY = 1_000_000_000
G = "GOODS_DISTRIBUTION"  # GTGT 1%, TNCN theo doanh thu 0,5%

# (mã, mô tả, nhóm, doanh thu, chi phí, GTGT, TNCN cách 1, TNCN theo lợi nhuận)
BIEN = [
    ("TC-TAX-011", "đúng 1 tỷ: miễn", G, 1 * TY, 0, 0, 0, 0),
    ("TC-TAX-012", "1 tỷ + 1đ: vào khung 1-3 tỷ (lẻ cắt xuống)", G, 1 * TY + 1, 0, 10_000_000, 0, 150_000_000),
    ("TC-TAX-013", "đúng 3 tỷ: còn khung 1-3 tỷ, có TNCN cách 1, lợi nhuận 15%", G, 3 * TY, 2 * TY, 30_000_000, 10_000_000, 150_000_000),
    ("TC-TAX-014", "3 tỷ + 1đ: sang khung 3-50 tỷ, hết TNCN cách 1, lợi nhuận 17%", G, 3 * TY + 1, 2 * TY, 30_000_000, None, 170_000_000),
    ("TC-TAX-015", "đúng 50 tỷ: còn khung 3-50 tỷ, lợi nhuận 17%", G, 50 * TY, 40 * TY, 500_000_000, None, 1_700_000_000),
    ("TC-TAX-016", "50 tỷ + 1đ: sang khung trên 50 tỷ, lợi nhuận 20%", G, 50 * TY + 1, 40 * TY, 500_000_000, None, 2_000_000_000),
    ("TC-TAX-017", "chi phí lớn hơn doanh thu: lợi nhuận không âm", G, 2 * TY, 3 * TY, 20_000_000, 5_000_000, 0),
]


def kiem_tra_mot_ca(ca):
    ma, mo_ta, nhom, doanh_thu, chi_phi, gtgt, cach1, loi_nhuan = ca
    kq = tinh_thue(nhom, doanh_thu, chi_phi)
    assert kq["gtgt"] == gtgt, "GTGT ra %s, cần %s" % (kq["gtgt"], gtgt)
    assert kq["tncn_cach1"] == cach1, "TNCN cách 1 ra %s, cần %s" % (kq["tncn_cach1"], cach1)
    assert kq["tncn_loi_nhuan"] == loi_nhuan, "TNCN lợi nhuận ra %s, cần %s" % (kq["tncn_loi_nhuan"], loi_nhuan)


def test_moc_bien():
    for ca in BIEN:
        kiem_tra_mot_ca(ca)


def test_lam_tron_cat_xuong_dong():
    # SERVICE GTGT 5%: 1.000.000.019 x 5% = 50.000.000,95 -> cắt xuống 50.000.000
    kq = tinh_thue("SERVICE", 1 * TY + 19, 0)
    assert kq["gtgt"] == 50_000_000, kq["gtgt"]


def test_lam_tron_mot_lan_khong_theo_tung_dong():
    # Hai dòng hàng 1.000.000.050 và 99. Tổng 1.000.000.149 x 1% = 10.000.001,49 -> 10.000.001.
    # Nếu làm tròn từng dòng: 10.000.000 + 0 = 10.000.000, sai so với quy tắc.
    tong = 1_000_000_050 + 99
    kq = tinh_thue(G, tong, 0)
    assert kq["gtgt"] == 10_000_001, kq["gtgt"]
    theo_tung_dong = 1_000_000_050 // 100 + 99 // 100
    assert kq["gtgt"] != theo_tung_dong


# Chạy trực tiếp: python tests/tax/test_bien_lam_tron.py
if __name__ == "__main__":
    so_loi = 0
    for ca in BIEN:
        try:
            kiem_tra_mot_ca(ca)
            print("OK   ", ca[0], ca[1])
        except AssertionError as loi:
            so_loi += 1
            print("LOI  ", ca[0], ca[1], "->", loi)
    for ten in ("test_lam_tron_cat_xuong_dong", "test_lam_tron_mot_lan_khong_theo_tung_dong"):
        try:
            globals()[ten]()
            print("OK   ", ten)
        except AssertionError as loi:
            so_loi += 1
            print("LOI  ", ten, "->", loi)
    print("Tong: %d loi" % so_loi)
