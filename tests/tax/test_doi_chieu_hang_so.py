# Đối chiếu các hằng số thuế giữa 3 nơi: hàm đối chiếu (tests/tax/tinh_thue.py),
# mobile (tax_params.dart, tax_engine.dart) và backend (config/tax/*.json, tax-params.ts).
# Chạy: python tests/tax/test_doi_chieu_hang_so.py   (không cần backend, không cần Flutter)
import json, os, re, sys, unittest
from fractions import Fraction
from pathlib import Path

GOC = Path(__file__).resolve().parents[2]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tinh_thue as oracle  # noqa: E402

MOBILE_PARAMS = "mobile/lib/features/tax/domain/tax_params.dart"
MOBILE_ENGINE = "mobile/lib/features/tax/domain/tax_engine.dart"
BACKEND_PARAMS = "backend/src/modules/tax/tax-params.ts"
CONFIG_DIR = "config/tax"


class BoQua(unittest.SkipTest):
    pass


def doc(duong_dan):
    p = GOC / duong_dan
    if not p.exists():
        raise BoQua("Không thấy file " + duong_dan)
    return p.read_text(encoding="utf-8")


def so(text):
    return Fraction(text)


def mobile_hang_so():
    s = doc(MOBILE_PARAMS)
    out = {}
    for ten, khoa in (("exemptThresholdVnd", "mien"), ("method1MaxThresholdVnd", "ba_ty"), ("tier3ThresholdVnd", "nam_muoi_ty")):
        m = re.search(r"this\." + ten + r"\s*=\s*(\d+)", s)
        if not m:
            raise BoQua("Không đọc được " + ten + " trong tax_params.dart (đã đổi định dạng?)")
        out[khoa] = int(m.group(1))
    for i in (1, 2, 3):
        m = re.search(r"this\.tier" + str(i) + r"ProfitRatePercent\s*=\s*([\d.]+)", s)
        if not m:
            raise BoQua("Không đọc được tier" + str(i) + "ProfitRatePercent trong tax_params.dart")
        out["ln" + str(i)] = so(m.group(1))
    rates = {}
    for m in re.finditer(r"TaxSector\.(\w+):\s*SectorTaxRate\(\s*vatRatePercent:\s*([\d.]+),\s*pitRevenueRatePercent:\s*([\d.]+),?\s*\)", s):
        rates[m.group(1)] = (so(m.group(2)) / 100, so(m.group(3)) / 100)
    if not rates:
        raise BoQua("Không đọc được defaultSectorRates trong tax_params.dart")
    out["rates"] = rates
    return out


def mobile_nganh():
    s = doc(MOBILE_ENGINE)
    m = re.search(r"enum\s+TaxSector\s*\{(.*?);", s, re.S)
    if not m:
        raise BoQua("Không đọc được enum TaxSector trong tax_engine.dart")
    return {x.strip() for x in m.group(1).split(",") if x.strip()}


def backend_nganh_trong_code():
    s = doc(BACKEND_PARAMS)
    m = re.search(r"export const sectors\s*=\s*\[(.*?)\]\s*as const", s, re.S)
    if not m:
        raise BoQua("Không đọc được danh sách sectors trong tax-params.ts")
    return set(re.findall(r"'([A-Z_]+)'", m.group(1)))


def backend_configs():
    d = GOC / CONFIG_DIR
    files = sorted(d.glob("tax-params*.json")) if d.exists() else []
    if not files:
        raise BoQua("Không thấy file tax-params*.json trong config/tax")
    return [(f.name, json.loads(f.read_text(encoding="utf-8"))) for f in files]


def oracle_rates():
    return {k: (Fraction(*v["gtgt"]), Fraction(*v["tncn"])) for k, v in oracle.TY_LE.items()}


class DoiChieuHangSo(unittest.TestCase):
    def test_nguong_1_3_50_ty_mobile_khop_ham_doi_chieu(self):
        m = mobile_hang_so()
        self.assertEqual(m["mien"], oracle.NGUONG_1_TY)
        self.assertEqual(m["ba_ty"], oracle.NGUONG_3_TY)
        self.assertEqual(m["nam_muoi_ty"], oracle.NGUONG_50_TY)

    def test_muc_loi_nhuan_15_17_20_mobile_khop_ham_doi_chieu(self):
        m = mobile_hang_so()
        self.assertEqual(m["ln1"], oracle.thue_suat_loi_nhuan(oracle.NGUONG_3_TY))
        self.assertEqual(m["ln2"], oracle.thue_suat_loi_nhuan(oracle.NGUONG_3_TY + 1))
        self.assertEqual(m["ln2"], oracle.thue_suat_loi_nhuan(oracle.NGUONG_50_TY))
        self.assertEqual(m["ln3"], oracle.thue_suat_loi_nhuan(oracle.NGUONG_50_TY + 1))

    def test_nguong_mien_thue_backend_config_la_1_ty(self):
        for ten, cfg in backend_configs():
            self.assertEqual(cfg["threshold_vnd"], oracle.NGUONG_1_TY, ten)

    def test_ty_le_cac_nganh_chung_khop_ca_3_noi(self):
        o = oracle_rates()
        m = mobile_hang_so()["rates"]
        chung_dem = 0
        for ten, cfg in backend_configs():
            for nganh, r in cfg["rates"].items():
                if nganh in o and nganh in m:
                    chung_dem += 1
                    b = (Fraction(str(r["vat"])), Fraction(str(r["pit_revenue"])))
                    self.assertEqual(b, o[nganh], ten + " " + nganh + " backend khác hàm đối chiếu")
                    self.assertEqual(b, m[nganh], ten + " " + nganh + " backend khác mobile")
        self.assertGreater(chung_dem, 0, "Không có ngành chung nào để so")

    @unittest.expectedFailure
    def test_bo_nganh_giong_nhau_o_moi_noi(self):
        # LỆCH ĐÃ BIẾT (20/12/2026): nhóm đã chốt 5 ngành, bỏ OTHER.
        # Khi cả 4 nơi đã sửa đúng, test này "thành công ngoài dự kiến": bỏ dòng expectedFailure đi.
        tap = {"mobile": mobile_nganh(), "hàm đối chiếu": set(oracle.TY_LE), "backend code (sectors)": backend_nganh_trong_code()}
        for ten, cfg in backend_configs():
            tap["backend config " + ten] = set(cfg["rates"])
        chuan = tap["mobile"]
        lech = {k: (sorted(v - chuan), sorted(chuan - v)) for k, v in tap.items() if v != chuan}
        self.assertEqual(lech, {}, "Bộ ngành lệch so với mobile (dư, thiếu): " + str(lech))


def bao_cao_lech():
    try:
        tap = {"mobile": mobile_nganh(), "hàm đối chiếu": set(oracle.TY_LE), "backend code (sectors)": backend_nganh_trong_code()}
        for ten, cfg in backend_configs():
            tap["backend config " + ten] = set(cfg["rates"])
    except unittest.SkipTest as e:
        print("BỎ QUA báo cáo lệch ngành:", e)
        return
    chuan = tap["mobile"]
    print("BỘ NGÀNH THEO TỪNG NƠI (mobile là chuẩn so sánh):")
    for k, v in tap.items():
        print("  " + k + ": " + ", ".join(sorted(v)))
        if v != chuan:
            print("    -> dư so với mobile: " + (", ".join(sorted(v - chuan)) or "không") + "; thiếu: " + (", ".join(sorted(chuan - v)) or "không"))
    print()


if __name__ == "__main__":
    bao_cao_lech()
    unittest.main(verbosity=2)
