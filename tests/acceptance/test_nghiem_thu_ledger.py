"""TC-UAT-LEDGER: nghiem thu API Ledger/Tax THAT (khong phai may chu gia).

Chay (can backend dang bat + 2 token cua 2 ho khac nhau):
  $env:BACKEND_TOKEN   = token ho A  (npm.cmd run token:demo --silent -- ho-a)
  $env:BACKEND_TOKEN_B = token ho B  (npm.cmd run token:demo --silent -- ho-b)
  python tests/acceptance/test_nghiem_thu_ledger.py
Khong co backend/token -> SKIP (khong lam CI do).
"""
import json
import os
import sys
import unittest
import uuid
import urllib.error
import urllib.request

URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1")
TOKEN_A = os.environ.get("BACKEND_TOKEN", "")
TOKEN_B = os.environ.get("BACKEND_TOKEN_B", "")


class BoQua(unittest.SkipTest):
    """Danh dau SKIP cho ca pytest (CI) va che do chay truc tiep."""


def goi(method, path, token=None, body=None, key=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    if key:
        headers["Idempotency-Key"] = key
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(URL + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, {}
    except OSError:
        raise BoQua("khong ket noi duoc backend " + URL)


def chuan_bi():
    if not TOKEN_A:
        raise BoQua("thieu BACKEND_TOKEN")
    goi("GET", "/ledger", TOKEN_A)  # neu backend tat -> BoQua


def chi_phi(so_tien=125000):
    return {"date": "2026-10-15", "amount_vnd": so_tien,
            "category": "Nhap hang", "vendor": "UAT test"}


def test_uat07_chi_phi_gui_lai_khong_trung():
    chuan_bi()
    key = str(uuid.uuid4())
    s1, b1 = goi("POST", "/expenses", TOKEN_A, chi_phi(), key)
    assert s1 == 201, s1
    s2, b2 = goi("POST", "/expenses", TOKEN_A, chi_phi(), key)
    assert b2 == b1, "gui lai cung key phai ra cung ket qua"
    _, sc = goi("GET", "/ledger?limit=200", TOKEN_A)
    dem = [r for r in sc["items"] if r.get("ref_id") == b1["id"]]
    assert len(dem) == 1, "so cai ghi %d dong, phai la 1" % len(dem)


def test_uat07_cung_key_khac_noi_dung_bi_tu_choi():
    chuan_bi()
    key = str(uuid.uuid4())
    goi("POST", "/expenses", TOKEN_A, chi_phi(100), key)
    s, _ = goi("POST", "/expenses", TOKEN_A, chi_phi(999), key)
    assert s == 409, s


def test_uat_thieu_idempotency_key_bi_422():
    chuan_bi()
    s, _ = goi("POST", "/expenses", TOKEN_A, chi_phi())
    assert s == 422, s


def test_uat_tien_khong_phai_so_nguyen_bi_422():
    chuan_bi()
    for sai in (-1, 1.5, 0):
        s, _ = goi("POST", "/expenses", TOKEN_A, chi_phi(sai), str(uuid.uuid4()))
        assert s == 422, "amount_vnd=%s ra %s" % (sai, s)


def test_uat_khong_token_bi_401():
    chuan_bi()
    s, _ = goi("GET", "/ledger")
    assert s == 401, s


def test_uat15_ho_khac_khong_thay_so_cai_cua_nhau():
    chuan_bi()
    if not TOKEN_B:
        raise BoQua("thieu BACKEND_TOKEN_B")
    s, b = goi("POST", "/expenses", TOKEN_A, chi_phi(777000), str(uuid.uuid4()))
    assert s == 201, s
    _, sb = goi("GET", "/ledger?limit=200", TOKEN_B)
    assert all(r.get("ref_id") != b["id"] for r in sb["items"]), "ho B thay du lieu ho A"


def test_uat15_ho_khac_khong_xac_nhan_duoc_khoan_cua_ho_a():
    chuan_bi()
    if not TOKEN_B:
        raise BoQua("thieu BACKEND_TOKEN_B")
    body = dict(chi_phi(), source="OCR")
    s, b = goi("POST", "/expenses", TOKEN_A, body, str(uuid.uuid4()))
    assert s == 201 and b["confirmed"] is False
    s2, _ = goi("POST", "/expenses/%s/confirm" % b["id"], TOKEN_B, None, str(uuid.uuid4()))
    assert s2 == 404, s2


def test_tax_params_chua_duyet_tra_404_hoac_bang_thue():
    chuan_bi()
    s, b = goi("GET", "/tax/params", TOKEN_A)
    assert s in (200, 404), s  # 503 = thieu cau hinh


if __name__ == "__main__":
    ok = skip = fail = 0
    for ten, ham in sorted(globals().items()):
        if not ten.startswith("test_"):
            continue
        try:
            ham()
            print("OK  ", ten); ok += 1
        except BoQua as e:
            print("SKIP", ten, "-", e); skip += 1
        except AssertionError as e:
            print("FAIL", ten, "-", e); fail += 1
    print("\n%d OK, %d SKIP, %d FAIL" % (ok, skip, fail))
    sys.exit(1 if fail else 0)
