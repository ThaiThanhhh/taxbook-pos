# Test dong bo goi THANG backend that: POST /api/v1/sync/sales (nhanh sales-invoice cua Dung).
# Tu bo qua (SKIP) neu backend chua chay hoac chua co token, nen CI van xanh.
#
# Cach chay:
#   1. Bat backend (xem backend/README.md), tao token demo: npm run token:demo --silent -- demo-household
#   2. $env:BACKEND_URL = "http://127.0.0.1:3000/api/v1"     (mac dinh, co the bo qua)
#      $env:BACKEND_TOKEN = "<token vua tao>"
#   3. python tests/sync/test_dong_bo_http.py
import os as _os
import json
import os
import sys
import urllib.error
import urllib.request
import uuid

BACKEND_URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1").rstrip("/")
BACKEND_TOKEN = os.environ.get("BACKEND_TOKEN", "")


class BoQua(Exception):
    pass


def goi(thanh_phan, token, body):
    du_lieu = json.dumps(body).encode("utf-8")
    yeu_cau = urllib.request.Request(BACKEND_URL + thanh_phan, data=du_lieu, method="POST")
    yeu_cau.add_header("Content-Type", "application/json")
    if token:
        yeu_cau.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(yeu_cau, timeout=10) as p:
            return p.status, json.loads(p.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as loi:
        try:
            noi_dung = json.loads(loi.read().decode("utf-8") or "{}")
        except ValueError:
            noi_dung = {}
        return loi.code, noi_dung
    except (urllib.error.URLError, OSError):
        raise BoQua("backend chua chay tai " + BACKEND_URL)


def can_token():
    if not BACKEND_TOKEN:
        raise BoQua("chua dat BACKEND_TOKEN (tao bang npm run token:demo)")


def tao_don(so_luong, bat_dau=1):
    ds = []
    for seq in range(bat_dau, bat_dau + so_luong):
        ds.append({
            "client_op_id": str(uuid.uuid4()),
            "local_seq": seq,
            "client_created_at": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "items": [{"product_id": _os.environ.get("QA_PRODUCT_ID", "p-001"), "qty": 2, "unit_price_vnd": 45000}],
            "payments": [{"method": "CASH", "amount_vnd": 90000}],
        })
    return ds


def gui_lo(device_id, don):
    ma, nd = goi("/sync/sales", BACKEND_TOKEN, {"device_id": device_id, "sales": don})
    if ma == 503:
        raise BoQua("backend chua cau hinh du lieu ke toan (503)")
    return ma, nd


def test_http_thieu_token():
    ma, _ = goi("/sync/sales", "", {"device_id": "dev-http", "sales": tao_don(1)})
    assert ma == 401, "thieu token ma tra %s" % ma


def test_http_sai_token():
    ma, _ = goi("/sync/sales", "token-sai", {"device_id": "dev-http", "sales": tao_don(1)})
    assert ma in (401, 403), "sai token ma tra %s" % ma


def test_http_client_op_id_khong_phai_uuid():
    can_token()
    don = tao_don(1)
    don[0]["client_op_id"] = "dev-01-0001"
    ma, _ = goi("/sync/sales", BACKEND_TOKEN, {"device_id": "dev-http", "sales": don})
    assert ma == 422, "client_op_id khong phai UUID ma tra %s" % ma


def test_http_gui_lo_moi_roi_gui_lai_khong_trung():
    can_token()
    device = "dev-http-" + uuid.uuid4().hex[:8]
    don = tao_don(5)
    ma, lan1 = gui_lo(device, don)
    assert ma == 200, "gui lo moi tra %s" % ma
    kq1 = lan1["results"]
    assert len(kq1) == 5
    assert all(k["duplicate"] is False for k in kq1), "don moi ma bao trung"
    assert all(k.get("status") != "REJECTED" for k in kq1), "co don bi tu choi: %s" % kq1

    ma, lan2 = gui_lo(device, don)
    assert ma == 200
    kq2 = lan2["results"]
    assert all(k["duplicate"] is True for k in kq2), "gui lai ma khong bao trung"
    assert [k["sale_id"] for k in kq1] == [k["sale_id"] for k in kq2], "gui lai ma doi sale_id"


def test_http_gui_lon_xon_van_du_don():
    can_token()
    device = "dev-http-" + uuid.uuid4().hex[:8]
    don = tao_don(10)
    don.reverse()
    ma, kq = gui_lo(device, don)
    assert ma == 200
    assert len(kq["results"]) == 10
    thu_tu = [k["client_op_id"] for k in kq["results"]]
    mong_doi = [d["client_op_id"] for d in sorted(don, key=lambda d: d["local_seq"])]
    assert thu_tu == mong_doi, "ket qua khong theo thu tu local_seq"


def test_http_qua_200_don_bi_tu_choi():
    can_token()
    ma, _ = goi("/sync/sales", BACKEND_TOKEN, {"device_id": "dev-http", "sales": tao_don(201)})
    assert ma == 422, "201 don ma tra %s" % ma


TAT_CA = [
    test_http_thieu_token,
    test_http_sai_token,
    test_http_client_op_id_khong_phai_uuid,
    test_http_gui_lo_moi_roi_gui_lai_khong_trung,
    test_http_gui_lon_xon_van_du_don,
    test_http_qua_200_don_bi_tu_choi,
]

try:
    import pytest
except ImportError:
    pytest = None


def _boc(ham):
    # Cho pytest: doi BoQua thanh skip
    def chay():
        try:
            ham()
        except BoQua as ly_do:
            if pytest is not None:
                pytest.skip(str(ly_do))
    chay.__name__ = ham.__name__
    return chay


for _ham in TAT_CA:
    globals()[_ham.__name__] = _boc(_ham)


if __name__ == "__main__":
    dung = sai = bo_qua = 0
    for ham in TAT_CA:
        try:
            ham()
            dung += 1
            print("OK   ", ham.__name__)
        except BoQua as ly_do:
            bo_qua += 1
            print("SKIP ", ham.__name__, "->", ly_do)
        except AssertionError as loi:
            sai += 1
            print("LOI  ", ham.__name__, "->", loi)
    print("Tong: %d dung, %d sai, %d bo qua" % (dung, sai, bo_qua))
    sys.exit(1 if sai else 0)
