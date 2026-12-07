# Demo Gate 2 (phan chay duoc khong can app): quan com mat mang, ban 80 don, bat mang gui len backend THAT.
# Mo phong thiet bi bang script: 80 don co local_seq 1..80, gui thanh 4 lo (moi lo dao nguoc thu tu, lo cuoi gui truoc),
# roi gui lai ca 80 don mot lan nua, roi doi chieu so cai. Khong co backend/token thi SKIP.
#   $env:BACKEND_TOKEN = (npm.cmd run token:demo --silent -- ho-a).Trim()     # chay trong thu muc backend
#   python tests/demo/demo_80_don.py
# GHI CHU: backend hien chua tra so hoa don chinh thuc (invoice_no) trong POST /sync/sales,
# nen buoc "so hoa don lien tuc" chi duoc in ra la CHUA KIEM TRA DUOC, khong gia vo dat.
import json
import os
import random
import sys
import unittest
import urllib.error
import urllib.request
import uuid

URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1").rstrip("/")
TOKEN = os.environ.get("BACKEND_TOKEN", "")
SO_DON = 80
NGAY = "2026-11-19"
TU_NGAY = str(__import__("datetime").date.today() - __import__("datetime").timedelta(days=1))
DEN_NGAY = str(__import__("datetime").date.today() + __import__("datetime").timedelta(days=1))


class BoQua(unittest.SkipTest):
    """SKIP cho ca pytest va che do chay truc tiep."""


def goi(method, path, body=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(URL + path, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    req.add_header("Authorization", "Bearer " + TOKEN)
    try:
        with urllib.request.urlopen(req, timeout=60) as p:
            return p.status, json.loads(p.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as loi:
        try:
            return loi.code, json.loads(loi.read().decode("utf-8") or "{}")
        except ValueError:
            return loi.code, {}
    except OSError:
        raise BoQua("backend chua chay tai " + URL)


def tao_80_don():
    rng = random.Random(2026)
    don = []
    for seq in range(1, SO_DON + 1):
        gia = rng.randrange(30_000, 120_000, 1000)
        giay = (seq - 1) * 90  # moi 90 giay mot don, tong 2 gio
        gio = "%02d:%02d:%02d" % (4 + giay // 3600, giay % 3600 // 60, giay % 60)
        don.append({
            "client_op_id": str(uuid.uuid4()),
            "local_seq": seq,
            "client_created_at": "%sT%sZ" % (NGAY, gio),
            "items": [{"product_id": "com-suon", "qty": 1, "unit_price_vnd": gia}],
            "payments": [{"method": rng.choice(["CASH", "QR_TRANSFER"]), "amount_vnd": gia}],
        })
    return don


def gui(device, ds):
    ma, kq = goi("POST", "/sync/sales", {"device_id": device, "sales": ds})
    if ma == 503:
        raise BoQua("backend chua cau hinh du lieu ke toan cho ho nay (503)")
    assert ma == 200, "POST /sync/sales tra %s" % ma
    return kq["results"]


def doc_so_cai():
    cac_dong, cursor = [], None
    while True:
        q = "/ledger?book=REVENUE&from=%s&to=%s&limit=200" % (TU_NGAY, DEN_NGAY)
        if cursor:
            q += "&cursor=" + cursor
        ma, kq = goi("GET", q)
        assert ma == 200, "GET /ledger tra %s" % ma
        cac_dong += kq["items"]
        cursor = kq.get("next_cursor")
        if not cursor:
            return cac_dong


def test_kich_ban_80_don_mat_mang():
    if not TOKEN:
        raise BoQua("chua dat BACKEND_TOKEN")
    device = "dev-quan-com-" + uuid.uuid4().hex[:6]
    don = tao_80_don()
    tong_tien = {d["client_op_id"]: d["items"][0]["unit_price_vnd"] for d in don}

    # 1. Bat mang: gui 4 lo, lo cuoi gui truoc, moi lo dao nguoc thu tu
    lo = [don[i:i + 20] for i in range(0, SO_DON, 20)]
    ket_qua = {}
    for ds in reversed(lo):
        ds = list(reversed(ds))
        r = gui(device, ds)
        assert len(r) == len(ds), "thieu ket qua trong lo"
        seq_theo_id = {d["client_op_id"]: d["local_seq"] for d in ds}
        thu_tu = [seq_theo_id[k["client_op_id"]] for k in r]
        assert thu_tu == sorted(thu_tu), "ket qua khong theo thu tu local_seq"
        for k in r:
            assert k.get("status") != "REJECTED", "don bi tu choi: %s" % k
            assert k["duplicate"] is False, "don moi ma bao trung"
            ket_qua[k["client_op_id"]] = k["sale_id"]
    assert len(ket_qua) == SO_DON, "chi nhan duoc %d/%d don" % (len(ket_qua), SO_DON)
    assert len(set(ket_qua.values())) == SO_DON, "co don trung sale_id"

    # 2. Gui lai ca 80 don: khong tao them
    r2 = gui(device, don)
    assert len(r2) == SO_DON
    assert all(k["duplicate"] is True for k in r2), "gui lai ma khong bao trung"
    assert {k["client_op_id"]: k["sale_id"] for k in r2} == ket_qua, "gui lai ma doi sale_id"

    # 3. Doi chieu so cai: moi don dung 1 dong doanh thu, tong tien khop
    cai = doc_so_cai()
    theo_sale = {}
    for dong in cai:
        theo_sale.setdefault(dong["ref_id"], []).append(dong)
    so_tien_cai = 0
    for coi, sale_id in ket_qua.items():
        dong = theo_sale.get(sale_id, [])
        assert len(dong) == 1, "don %s co %d dong so cai, can dung 1" % (sale_id, len(dong))
        assert dong[0]["amount_vnd"] == tong_tien[coi], "so tien so cai lech"
        so_tien_cai += dong[0]["amount_vnd"]
    assert so_tien_cai == sum(tong_tien.values())
    print("  %d don, tong %s dong, so cai khop, gui lai khong trung" % (SO_DON, format(so_tien_cai, ",")))
    print("  CHUA KIEM TRA DUOC: so hoa don chinh thuc lien tuc (backend chua tra invoice_no)")


if __name__ == "__main__":
    try:
        test_kich_ban_80_don_mat_mang()
        print("OK    test_kich_ban_80_don_mat_mang")
    except BoQua as ly_do:
        print("SKIP  test_kich_ban_80_don_mat_mang ->", ly_do)
    except AssertionError as loi:
        print("LOI  ", loi)
        sys.exit(1)
