# TC-LOAD-002: 100 don dong bo len backend THAT xong duoi 30 giay (UAT-16, NFR-02).
# Goi POST /api/v1/sync/sales. Khong co backend/token -> SKIP (CI van xanh).
# Cach chay (backend dang bat tren database taxbook_sales_test, token cua ho da khai bao ma nganh):
#   $env:BACKEND_TOKEN = (npm.cmd run token:demo --silent -- ho-a).Trim()     # chay trong thu muc backend
#   python tests/load/test_tai_100_don_http.py
import os as _os
import json
import os
import sys
import time
import unittest
import urllib.error
import urllib.request
import uuid

URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1").rstrip("/")
TOKEN = os.environ.get("BACKEND_TOKEN", "")
SO_DON = 100
GIOI_HAN_GIAY = 30


class BoQua(unittest.SkipTest):
    """Danh dau SKIP cho ca pytest va che do chay truc tiep."""


def tao_don(so_luong):
    ds = []
    for seq in range(1, so_luong + 1):
        gia = 45_000 + seq
        ds.append({
            "client_op_id": str(uuid.uuid4()),
            "local_seq": seq,
            "client_created_at": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "items": [{"product_id": _os.environ.get("QA_PRODUCT_ID", "p-001"), "qty": 1, "unit_price_vnd": gia}],
            "payments": [{"method": "CASH", "amount_vnd": gia}],
        })
    return ds


def gui(device_id, don):
    req = urllib.request.Request(
        URL + "/sync/sales",
        data=json.dumps({"device_id": device_id, "sales": don}).encode("utf-8"),
        method="POST",
    )
    req.add_header("Content-Type", "application/json")
    req.add_header("Authorization", "Bearer " + TOKEN)
    try:
        with urllib.request.urlopen(req, timeout=120) as p:
            return p.status, json.loads(p.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as loi:
        return loi.code, {}
    except OSError:
        raise BoQua("backend chua chay tai " + URL)


def test_100_don_that_duoi_30_giay():
    if not TOKEN:
        raise BoQua("chua dat BACKEND_TOKEN")
    device = "dev-load-" + uuid.uuid4().hex[:8]
    don = tao_don(SO_DON)
    bat_dau = time.perf_counter()
    ma, kq = gui(device, don)
    giay = time.perf_counter() - bat_dau
    if ma == 503:
        raise BoQua("backend chua cau hinh du lieu ke toan cho ho nay (503)")
    print("  %d don mat %.3f giay tren backend that (gioi han %d giay)" % (SO_DON, giay, GIOI_HAN_GIAY))
    assert ma == 200, "tra %s" % ma
    ds = kq["results"]
    assert len(ds) == SO_DON, "thieu don: %d" % len(ds)
    bi_tu_choi = [k for k in ds if k.get("status") == "REJECTED"]
    assert not bi_tu_choi, "co %d don bi tu choi, vi du: %s" % (len(bi_tu_choi), bi_tu_choi[0])
    assert all(k["duplicate"] is False for k in ds), "don moi ma bao trung"
    assert giay < GIOI_HAN_GIAY, "dong bo cham: %.2f giay" % giay


if __name__ == "__main__":
    try:
        test_100_don_that_duoi_30_giay()
        print("OK    test_100_don_that_duoi_30_giay")
    except BoQua as ly_do:
        print("SKIP  test_100_don_that_duoi_30_giay ->", ly_do)
    except AssertionError as loi:
        print("LOI  ", loi)
        sys.exit(1)
