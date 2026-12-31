# TC-TAX-010: doc bang doi chieu CSV (docs/test-plan/tax-test-vectors.csv) va so voi ham tinh_thue.
# File CSV do Ngoc Thai (BA) quan ly. Co the thay bang bang cua giang vien.
# DOC THEO TEN COT (khong theo vi tri) nen BA them cot moi (vd "Khung") khong lam lech so lieu.
# Cot can co: ID, Nhom nganh, Doanh thu nam, Chi phi, GTGT, TNCN cach ty le, TNCN theo thu nhap
# Chay: python tests/tax/test_bang_csv.py [duong_dan_csv]
import csv
import os
import re
import sys
import unicodedata

QUA = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, QUA)
from tinh_thue import tinh_thue  # noqa: E402

CSV_MAC_DINH = os.path.join(QUA, "..", "..", "docs", "test-plan", "tax-test-vectors.csv")


def so_nguyen(chuoi):
    chuoi = (chuoi or "").strip().replace(".", "").replace(",", "")
    return int(chuoi) if chuoi != "" else None


def chuan_hoa(ten):
    """Bo dau, chu thuong: 'Nhóm ngành' -> 'nhom nganh'."""
    ten = ten.replace("đ", "d").replace("Đ", "D")
    ten = unicodedata.normalize("NFD", ten)
    ten = "".join(c for c in ten if unicodedata.category(c) != "Mn")
    return ten.strip().lower()


def tim_cot(tieu_de, ten, dieu_kien):
    """Tra ve ten cot dau tien thoa dieu_kien (tren ten da chuan hoa)."""
    for goc in tieu_de:
        if dieu_kien(chuan_hoa(goc)):
            return goc
    raise KeyError("CSV thieu cot '%s'. Cac cot hien co: %s" % (ten, ", ".join(tieu_de)))


def doc_bang(duong_dan):
    with open(duong_dan, "rb") as f:
        tho = f.read()
    try:
        van_ban = tho.decode("utf-8-sig")
    except UnicodeDecodeError:
        # File luu bang bang ma cu (Excel/ANSI): ten cot co dau co the loi, cac cot ASCII van doc duoc
        van_ban = tho.decode("cp1252", errors="replace")
    doc = csv.DictReader(van_ban.splitlines())
    tieu_de = [t for t in (doc.fieldnames or []) if t is not None]
    c_id = tim_cot(tieu_de, "ID", lambda k: k == "id")
    c_nhom = tim_cot(tieu_de, "Nhom nganh", lambda k: "nhom" in k or ("ng" in k and "nh" in k))
    c_dt = tim_cot(tieu_de, "Doanh thu nam", lambda k: k.startswith("doanh thu"))
    c_cp = tim_cot(tieu_de, "Chi phi", lambda k: k.startswith("chi ph"))
    c_gtgt = tim_cot(tieu_de, "GTGT", lambda k: k == "gtgt")
    c_tl = tim_cot(tieu_de, "TNCN cach ty le", lambda k: k in ("tncn cach 1", "tncn cach ty le"))
    c_tn = tim_cot(tieu_de, "TNCN theo thu nhap", lambda k: k in ("tncn theo thu nhap", "tncn loi nhuan", "tncn l?i nhu?n"))
    dong = []
    for hang in doc:
        if not (hang.get(c_id) or "").strip():
            continue
        dong.append({
            "id": hang[c_id].strip(), "nhom": (hang.get(c_nhom) or "").strip(),
            "doanh_thu": so_nguyen(hang.get(c_dt)), "chi_phi": so_nguyen(hang.get(c_cp)),
            "gtgt": so_nguyen(hang.get(c_gtgt)), "cach1": so_nguyen(hang.get(c_tl)),
            "loi_nhuan": so_nguyen(hang.get(c_tn)),
        })
    return dong


def so_sanh(duong_dan):
    ket_qua = []
    for d in doc_bang(duong_dan):
        # Dong nhieu nganh / theo quy (vd TV-14..TV-19) da co test rieng: test_tv14_19.py
        if not re.fullmatch(r"[A-Z_]+", d["nhom"]) or d["doanh_thu"] is None or d["chi_phi"] is None:
            ket_qua.append((d["id"], "SKIP", "Kiem bang test_tv14_19.py"))
            continue
        try:
            kq = tinh_thue(d["nhom"], d["doanh_thu"], d["chi_phi"])
        except KeyError:
            ket_qua.append((d["id"], "FAIL", "nhom nganh %s chua co ty le trong tinh_thue.py" % d["nhom"]))
            continue
        loi = []
        for ten, mong in (("gtgt", d["gtgt"]), ("tncn_cach1", d["cach1"]), ("tncn_loi_nhuan", d["loi_nhuan"])):
            if mong is not None and kq[ten] != mong:
                loi.append("%s ra %s, bang ghi %s" % (ten, kq[ten], mong))
        ket_qua.append((d["id"], "FAIL" if loi else "PASS", "; ".join(loi)))
    return ket_qua


def test_bang_csv():
    if not os.path.exists(CSV_MAC_DINH):
        try:
            import pytest
            pytest.skip("chua co docs/test-plan/tax-test-vectors.csv tren nhanh nay")
        except ImportError:
            return
    loi = [(i, l) for i, trang_thai, l in so_sanh(CSV_MAC_DINH) if trang_thai == "FAIL"]
    assert not loi, "dong sai: %s" % loi


if __name__ == "__main__":
    duong_dan = sys.argv[1] if len(sys.argv) > 1 else CSV_MAC_DINH
    if not os.path.exists(duong_dan):
        print("Khong thay file CSV:", os.path.abspath(duong_dan))
        sys.exit(2)
    dem = {"PASS": 0, "SKIP": 0, "FAIL": 0}
    ket = so_sanh(duong_dan)
    for ma, trang_thai, ghi_chu in ket:
        dem[trang_thai] += 1
        print(trang_thai, ma, "->", ghi_chu) if ghi_chu else print(trang_thai, ma)
    print("Tong: %d PASS, %d SKIP, %d FAIL" % (dem["PASS"], dem["SKIP"], dem["FAIL"]))
    sys.exit(1 if dem["FAIL"] else 0)
