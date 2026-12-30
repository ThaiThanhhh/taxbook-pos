"""Oracle QA đối chiếu bộ TV-14 đến TV-19 của BA (docs/test-plan/tax-test-vectors.csv,
nhánh ngoc-thai/BA-lead, bản v2.2-draft, bộ tham số 2026.3-draft).

Đây là kiểm oracle độc lập với số kỳ vọng của BA. Việc kiểm trên backend qua
POST /tax/demo/periods/{period_id}/calculate làm riêng khi backend có 2026.3-draft.
Chạy: python tests\\tax\\test_tv14_19.py
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tinh_thue as t  # noqa: E402

GOODS = "GOODS_DISTRIBUTION"
SERVICE = "SERVICE"


class Tv14Den19(unittest.TestCase):
    def test_tv14_nhieu_nganh_tru_1_ty_vao_nganh_ty_le_cao(self):
        dt = {SERVICE: 900_000_000, GOODS: 600_000_000}
        self.assertEqual(t.gtgt_nhieu_nganh(dt), 51_000_000)
        self.assertEqual(t.tncn_ty_le_nhieu_nganh(dt), 2_500_000)
        # CSV chỉ nêu tổng chi phí 1,1 tỷ; chia theo ngành không đổi kết quả vì bù lãi lỗ cả hộ.
        chi_phi = {SERVICE: 700_000_000, GOODS: 400_000_000}
        self.assertEqual(t.tncn_thu_nhap_nhieu_nganh(dt, chi_phi), 60_000_000)

    def test_tv15_lam_tron_mot_lan_moi_sac_thue(self):
        kq = t.tinh_thue(GOODS, 1_000_000_333, 0)
        self.assertEqual(kq["gtgt"], 10_000_003)
        self.assertEqual(kq["tncn_cach1"], 1)
        self.assertEqual(kq["tncn_loi_nhuan"], 150_000_049)

    def test_tv16_vuot_nguong_q3(self):
        luy_ke = {GOODS: 900_000_000, SERVICE: 300_000_000}
        quy = {GOODS: 300_000_000, SERVICE: 100_000_000}
        kq = t.tinh_quy(luy_ke, quy, da_khai_tncn=0)
        self.assertEqual(kq["gtgt"], 8_000_000)
        self.assertEqual(kq["tncn"], 1_000_000)

    def test_tv17_vuot_nguong_q4_tru_so_da_khai(self):
        luy_ke = {GOODS: 1_200_000_000, SERVICE: 400_000_000}
        quy = {GOODS: 300_000_000, SERVICE: 100_000_000}
        kq = t.tinh_quy(luy_ke, quy, da_khai_tncn=1_000_000)
        self.assertEqual(kq["gtgt"], 8_000_000)
        self.assertEqual(kq["tncn"], 2_000_000)
        # BA ghi VAT lũy kế sau Q4 là 16 triệu (8 triệu Q3 và 8 triệu Q4).
        self.assertEqual(8_000_000 + kq["gtgt"], 16_000_000)

    def test_tv18_bu_lai_lo_giua_cac_nganh(self):
        dt = {SERVICE: 900_000_000, GOODS: 600_000_000}
        chi_phi = {SERVICE: 1_000_000_000, GOODS: 400_000_000}
        self.assertEqual(t.tncn_thu_nhap_nhieu_nganh(dt, chi_phi), 15_000_000)

    def test_tv19_ca_ho_lo_khong_chuyen_lo(self):
        dt = {SERVICE: 900_000_000, GOODS: 600_000_000}
        chi_phi = {SERVICE: 1_100_000_000, GOODS: 500_000_000}
        self.assertEqual(t.tncn_thu_nhap_nhieu_nganh(dt, chi_phi), 0)
        # GTGT và TNCN tỷ lệ của TV-19 vẫn như TV-14.
        self.assertEqual(t.gtgt_nhieu_nganh(dt), 51_000_000)
        self.assertEqual(t.tncn_ty_le_nhieu_nganh(dt), 2_500_000)


if __name__ == "__main__":
    unittest.main(verbosity=1)
