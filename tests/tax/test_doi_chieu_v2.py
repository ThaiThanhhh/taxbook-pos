# Doi chieu bo chuan QA (tests/tax/tinh_thue.py) voi cac vector cua BA ma backend (engine v2) dang dung.
# Nguon vector: backend/src/modules/tax/tax-engine-v2.test.ts (nhanh codex/tax-api-completion-pr77),
# TV-01..TV-06 chep tu docs/test-plan/tax-test-vectors.csv v1.1 (Ngoc Thai, ban nhap), DV-09, DV-11 do Hoai Bao viet.
# Khong can backend. Chay: python tests/tax/test_doi_chieu_v2.py
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tinh_thue as oracle  # noqa: E402

# (id, nhom, doanh_thu, chi_phi, cach_tncn, gtgt_mong_doi, tncn_mong_doi)
TV = [
    ("TV-01", "GOODS_DISTRIBUTION", 2_400_000_000, 2_200_000_000, "RATIO", 24_000_000, 7_000_000),
    ("TV-02", "PRODUCTION_TRANSPORT", 1_800_000_000, 1_500_000_000, "RATIO", 54_000_000, 12_000_000),
    ("TV-03", "SERVICE", 1_200_000_000, 900_000_000, "RATIO", 60_000_000, 4_000_000),
    ("TV-04", "SERVICE", 1_000_000_000, 0, "RATIO", 0, 0),
    ("TV-05", "SERVICE", 1_000_000_001, 900_000_000, "INCOME", 50_000_000, 15_000_000),
    ("TV-06", "GOODS_DISTRIBUTION", 4_000_000_000, 3_500_000_000, "INCOME", 40_000_000, 85_000_000),
]


class DoiChieuV2(unittest.TestCase):
    def test_tv01_den_tv06_khop_bo_chuan_qa(self):
        for ma, nhom, dt, cp, cach, gtgt, tncn in TV:
            kq = oracle.tinh_thue(nhom, dt, cp)
            tn = kq["tncn_cach1"] if cach == "RATIO" else kq["tncn_loi_nhuan"]
            self.assertEqual(kq["gtgt"], gtgt, ma + " GTGT")
            self.assertEqual(tn, tncn, ma + " TNCN")

    def test_dv09_vuot_nguong_1_ty_tru_thue_da_khai(self):
        # luy ke 990 trieu + 20 trieu = 1,01 ty (GOODS); da khai GTGT 10 trieu, TNCN 20.000
        kq = oracle.tinh_thue("GOODS_DISTRIBUTION", 1_010_000_000, 0)
        self.assertEqual(kq["gtgt"] - 10_000_000, 100_000)
        self.assertEqual(kq["tncn_cach1"] - 20_000, 30_000)

    def test_dv11_chi_phi_hop_le_9_999_999_thue_loi_nhuan_15_phan_tram(self):
        kq = oracle.tinh_thue("SERVICE", 1_500_000_000, 9_999_999)
        self.assertEqual(kq["tncn_loi_nhuan"], 223_500_000)

    def test_v2_khong_co_ca_bien_3_ty_va_50_ty(self):
        # Ghi nhan khoang trong: bo vector cua BA khong co ca doanh thu = 3 ty / 3 ty + 1
        # hay 50 ty / 50 ty + 1. Bo chuan QA co (tests/tax/test_bien_lam_tron.py).
        co_bien = {dt for _, _, dt, *_ in TV}
        for moc in (3_000_000_000, 3_000_000_001, 50_000_000_000, 50_000_000_001):
            self.assertNotIn(moc, co_bien)


if __name__ == "__main__":
    unittest.main(verbosity=2)
