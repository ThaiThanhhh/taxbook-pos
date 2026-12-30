"""Kiểm oracle tests/tax/tinh_thue.py đúng với số BA (Thái) chốt ngày 28/12/2026.

Đây là chuẩn nội bộ TẠM, còn chờ bảng đối chiếu của giảng viên.
Chưa kiểm: TV-14, TV-16, TV-17 và RENTAL_AGENT trên 3 tỷ (BA đang xem lại).
Chạy: python tests\\tax\\test_chuan_noi_bo.py
"""
import os
import sys
import unittest
from fractions import Fraction

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tinh_thue as t  # noqa: E402


def tl(nhom, loai):
    tu, mau = t.TY_LE[nhom][loai]
    return Fraction(tu, mau)


class ChuanNoiBoThai(unittest.TestCase):
    def test_bang_ty_le_6_nhom(self):
        mong_doi = {
            "GOODS_DISTRIBUTION": (Fraction(1, 100), Fraction(5, 1000)),
            "SERVICE": (Fraction(5, 100), Fraction(2, 100)),
            "PRODUCTION_TRANSPORT": (Fraction(3, 100), Fraction(15, 1000)),
            "RENTAL_AGENT": (Fraction(5, 100), Fraction(5, 100)),
            "DIGITAL_CONTENT": (Fraction(5, 100), Fraction(5, 100)),
            "OTHER": (Fraction(2, 100), Fraction(1, 100)),
            "DAI_LY_XO_SO_BH_DA_CAP": (Fraction(0), Fraction(5, 100)),
        }
        for nhom, (gtgt, tncn) in mong_doi.items():
            self.assertEqual(tl(nhom, "gtgt"), gtgt, nhom + " GTGT")
            self.assertEqual(tl(nhom, "tncn"), tncn, nhom + " TNCN")

    def test_mau_rental_agent_1_2_ty(self):
        kq = t.tinh_thue("RENTAL_AGENT", 1_200_000_000, 0)
        self.assertEqual(kq["gtgt"], 60_000_000)
        self.assertEqual(kq["tncn_cach1"], 10_000_000)

    def test_mau_digital_content_1_2_ty(self):
        kq = t.tinh_thue("DIGITAL_CONTENT", 1_200_000_000, 0)
        self.assertEqual(kq["gtgt"], 60_000_000)
        self.assertEqual(kq["tncn_cach1"], 10_000_000)

    def test_mau_dai_ly_xo_so_1_2_ty(self):
        kq = t.tinh_thue("DAI_LY_XO_SO_BH_DA_CAP", 1_200_000_000, 0)
        self.assertEqual(kq["gtgt"], 0)
        self.assertEqual(kq["tncn_cach1"], 10_000_000)

    def test_other_1_2_ty_suy_ra_tu_bang(self):
        # Không phải số mẫu của BA: tự tính từ bảng (2% và 1%) để oracle có đủ 6 nhóm.
        kq = t.tinh_thue("OTHER", 1_200_000_000, 0)
        self.assertEqual(kq["gtgt"], 24_000_000)
        self.assertEqual(kq["tncn_cach1"], 2_000_000)

    def test_dung_moc_1_ty_khong_nop(self):
        for nhom in t.TY_LE:
            kq = t.tinh_thue(nhom, 1_000_000_000, 0)
            self.assertEqual(kq, {"gtgt": 0, "tncn_cach1": 0, "tncn_loi_nhuan": 0}, nhom)

    def test_vuot_1_ty_gtgt_tinh_tren_toan_bo(self):
        # Đã vượt 1 tỷ thì GTGT tính trên toàn bộ doanh thu (không chỉ phần vượt).
        kq = t.tinh_thue("SERVICE", 1_200_000_000, 0)
        self.assertEqual(kq["gtgt"], 60_000_000)


if __name__ == "__main__":
    unittest.main(verbosity=1)
