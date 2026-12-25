"""Test san cho UAT-15 (dang nhap that, tach du lieu ho) va /sync/changes (hop dong api/openapi.yaml).

TU DONG BO QUA (SKIP) cho den khi backend co route /auth/login. Khong lam do CI.
Chay khi co dang nhap that:
  $env:QA_PHONE="09xxxxxxxx"; $env:QA_PIN="123456"          (tai khoan ho A)
  $env:QA_PHONE_B="09xxxxxxxx"; $env:QA_PIN_B="654321"      (tai khoan ho B, tuy chon)
  python tests/acceptance/test_dang_nhap_doi_changes.py
Tai khoan thu chi dung tren may local; KHONG ghi vao file hay dua len repo.
"""
import json
import os
import unittest
import urllib.error
import urllib.request
import uuid

URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1")
PHONE_A, PIN_A = os.environ.get("QA_PHONE", ""), os.environ.get("QA_PIN", "")
PHONE_B, PIN_B = os.environ.get("QA_PHONE_B", ""), os.environ.get("QA_PIN_B", "")
MA_LOI = {"UNAUTHENTICATED", "FORBIDDEN", "NOT_FOUND", "CONFLICT", "PERIOD_LOCKED",
          "VALIDATION_FAILED", "PROVIDER_UNAVAILABLE"}


class BoQua(unittest.SkipTest):
    pass


def goi(method, path, token=None, body=None, key=None):
    h = {}
    if token:
        h["Authorization"] = "Bearer " + token
    if key:
        h["Idempotency-Key"] = key
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(URL + path, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {}), raw.decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw), raw.decode("utf-8", "replace")
        except ValueError:
            return e.code, {}, raw.decode("utf-8", "replace")
    except OSError:
        raise BoQua("khong ket noi duoc backend " + URL)


def dang_nhap(phone, pin):
    return goi("POST", "/auth/login", body={"phone": phone, "pin": pin})


class DangNhap(unittest.TestCase):
    def setUp(self):
        s, _, _ = goi("POST", "/auth/login", body={})
        if s == 404:
            raise BoQua("backend chua co /auth/login (cho Dung)")

    def test_pin_sai_bi_401_dung_khuon_loi(self):
        if not PHONE_A:
            raise BoQua("thieu QA_PHONE")
        s, js, _ = dang_nhap(PHONE_A, "000000" if PIN_A != "000000" else "111111")
        self.assertEqual(s, 401)
        self.assertIn(js.get("error", {}).get("code"), MA_LOI)

    def test_dinh_dang_sai_bi_422(self):
        for body in ({"phone": "123", "pin": "123456"}, {"phone": "0912345678", "pin": "12"},
                     {"phone": "0912345678", "pin": "abcdef"}, {"pin": "123456"}):
            s, _, _ = goi("POST", "/auth/login", body=body)
            self.assertEqual(s, 422, str(body))

    def test_dang_nhap_dung_tra_dung_hop_dong_va_khong_lo_pin(self):
        if not (PHONE_A and PIN_A):
            raise BoQua("thieu QA_PHONE / QA_PIN")
        s, js, raw = dang_nhap(PHONE_A, PIN_A)
        self.assertEqual(s, 200)
        for k in ("access_token", "refresh_token", "expires_in", "role", "household_id"):
            self.assertIn(k, js, "thieu truong " + k)
        self.assertNotIn(PIN_A, raw.replace(js["access_token"], "").replace(js["refresh_token"], ""),
                         "phan hoi khong duoc chua PIN")
        s2, _, _ = goi("GET", "/ledger?limit=1", js["access_token"])
        self.assertEqual(s2, 200, "token vua cap phai dung duoc")

    def test_refresh_hop_le_va_sai(self):
        if not (PHONE_A and PIN_A):
            raise BoQua("thieu QA_PHONE / QA_PIN")
        _, js, _ = dang_nhap(PHONE_A, PIN_A)
        s, moi, _ = goi("POST", "/auth/refresh", body={"refresh_token": js["refresh_token"]})
        self.assertEqual(s, 200)
        self.assertIn("access_token", moi)
        s2, _, _ = goi("POST", "/auth/refresh", body={"refresh_token": "khong-phai-token-that"})
        self.assertEqual(s2, 401)

    def test_uat15_ho_b_khong_thay_so_cai_ho_a(self):
        if not (PHONE_A and PIN_A and PHONE_B and PIN_B):
            raise BoQua("thieu tai khoan 2 ho (QA_PHONE_B / QA_PIN_B)")
        _, a, _ = dang_nhap(PHONE_A, PIN_A)
        _, b, _ = dang_nhap(PHONE_B, PIN_B)
        self.assertNotEqual(a["household_id"], b["household_id"])
        s, e, _ = goi("POST", "/expenses", a["access_token"],
                      {"date": "2026-10-15", "amount_vnd": 123457, "category": "supplies"},
                      str(uuid.uuid4()))
        self.assertEqual(s, 201)
        _, sc, _ = goi("GET", "/ledger?limit=200", b["access_token"])
        self.assertFalse([r for r in sc["items"] if r.get("ref_id") == e["id"]],
                         "ho B nhin thay khoan chi cua ho A")


class SyncChanges(unittest.TestCase):
    def setUp(self):
        s, _, _ = goi("GET", "/sync/changes?since=2026-01-01T00:00:00Z")
        if s == 404:
            raise BoQua("backend chua co /sync/changes (cho Dung)")

    def test_khong_token_bi_401(self):
        s, _, _ = goi("GET", "/sync/changes?since=2026-01-01T00:00:00Z")
        self.assertEqual(s, 401)

    def test_thieu_since_bi_422_va_co_token_tra_dung_hop_dong(self):
        if not (PHONE_A and PIN_A):
            raise BoQua("thieu QA_PHONE / QA_PIN (hoac chua co /auth/login)")
        s0, a, _ = dang_nhap(PHONE_A, PIN_A)
        if s0 != 200:
            raise BoQua("khong dang nhap duoc")
        s, _, _ = goi("GET", "/sync/changes", a["access_token"])
        self.assertEqual(s, 422)
        s, js, _ = goi("GET", "/sync/changes?since=2026-01-01T00:00:00Z", a["access_token"])
        self.assertEqual(s, 200)
        for k in ("products", "tax_param_set", "server_time"):
            self.assertIn(k, js, "thieu truong " + k)

    # TODO(UAT-03): so hoa don chinh thuc tra qua /sync/changes. Hop dong openapi hien chua
    # mo ta truong nay; bo sung test khi Dung chot khuon (nho hoi Dung/Thai).


if __name__ == "__main__":
    unittest.main(verbosity=2)
