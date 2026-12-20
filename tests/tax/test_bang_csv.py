# TC-TAX-010: doc bang doi chieu CSV (docs/test-plan/tax-test-vectors.csv) va so voi ham tinh_thue.
# File CSV do Ngoc Thai (BA) quan ly. Co the thay bang bang cua giang vien (cung cot).
# Cot: ID, Ho, Nhom nganh, Doanh thu nam, Chi phi, GTGT, TNCN cach 1, TNCN loi nhuan, Ghi chu
# Chay: python tests/tax/test_bang_csv.py [duong_dan_csv]
import csv
import os
import sys

QUA = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, QUA)
from tinh_thue import tinh_thue  # noqa: E402

CSV_MAC_DINH = os.path.join(QUA, "..", "..", "docs", "test-plan", "tax-test-vectors.csv")


def so_nguyen(chuoi):
    chuoi = chuoi.strip().replace(".", "").replace(",", "")
    return int(chuoi) if chuoi != "" else None


def doc_bang(duong_dan):
    with open(duong_dan, "rb") as f:
        tho = f.read()
    try:
        van_ban = tho.decode("utf-8-sig")
    except UnicodeDecodeError:
        # File luu bang bang ma cu (Excel/ANSI): chi can doc dung cac cot so
        van_ban = tho.decode("cp1252", errors="replace")
    doc = csv.reader(van_ban.splitlines())
    next(doc)  # bo dong tieu de
    dong = []
    for cot in doc:
        if not cot or not cot[0].strip():
            continue
        dong.append({
            "id": cot[0].strip(), "nhom": cot[2].strip(),
            "doanh_thu": so_nguyen(cot[3]), "chi_phi": so_nguyen(cot[4]),
            "gtgt": so_nguyen(cot[5]), "cach1": so_nguyen(cot[6]),
            "loi_nhuan": so_nguyen(cot[7]),
        })
    return dong


def so_sanh(duong_dan):
    ket_qua = []
    for d in doc_bang(duong_dan):
        try:
            kq = tinh_thue(d["nhom"], d["doanh_thu"], d["chi_phi"])
        except KeyError:
            ket_qua.append((d["id"], "nhom nganh %s chua co ty le trong tinh_thue.py" % d["nhom"]))
            continue
        loi = []
        for ten, mong in (("gtgt", d["gtgt"]), ("tncn_cach1", d["cach1"]), ("tncn_loi_nhuan", d["loi_nhuan"])):
            if kq[ten] != mong:
                loi.append("%s ra %s, bang ghi %s" % (ten, kq[ten], mong))
        ket_qua.append((d["id"], "; ".join(loi) if loi else None))
    return ket_qua


def test_bang_csv():
    if not os.path.exists(CSV_MAC_DINH):
        try:
            import pytest
            pytest.skip("chua co docs/test-plan/tax-test-vectors.csv tren nhanh nay")
        except ImportError:
            return
    loi = [(i, l) for i, l in so_sanh(CSV_MAC_DINH) if l]
    assert not loi, "dong sai: %s" % loi


if __name__ == "__main__":
    duong_dan = sys.argv[1] if len(sys.argv) > 1 else CSV_MAC_DINH
    if not os.path.exists(duong_dan):
        print("Khong thay file CSV:", os.path.abspath(duong_dan))
        sys.exit(2)
    sai = 0
    ket = so_sanh(duong_dan)
    for ma, loi in ket:
        if loi:
            sai += 1
            print("LOI  ", ma, "->", loi)
        else:
            print("OK   ", ma)
    print("Tong: %d dung, %d sai" % (len(ket) - sai, sai))
    sys.exit(1 if sai else 0)
