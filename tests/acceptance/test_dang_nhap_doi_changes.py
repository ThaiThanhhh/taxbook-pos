"""Test san cho UAT-15 (dang nhap that, tach du lieu ho) va /sync/changes (hop dong api/openapi.yaml).

Chay voi BACKEND_URL cua sandbox va cac bien QA_PHONE, QA_PIN,
QA_FIREBASE_ID_TOKEN cho ho A. Them hau to _B cho ho B.
Proof phai duoc sandbox chap nhan va con moi luc xac minh OTP. Co the dung
verifier trong test process de chay lap lai ma khong gui SMS.
Moi ho xac minh OTP mot lan; cac test dung lai phien da cap cua ho do.
Khong ghi thong tin test vao file hay dua len repo.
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
PROOF_A = os.environ.get("QA_FIREBASE_ID_TOKEN", "")
PROOF_B = os.environ.get("QA_FIREBASE_ID_TOKEN_B", "")
PHIEN_DA_XAC_MINH = {}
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


def xac_minh_dang_nhap(test, phone, pin, proof):
    if not (phone and pin and proof):
        raise BoQua("thieu tai khoan sandbox hoac Firebase proof")
    if phone in PHIEN_DA_XAC_MINH:
        return PHIEN_DA_XAC_MINH[phone]
    status, challenge, _ = dang_nhap(phone, pin)
    test.assertEqual(status, 200)
    test.assertIs(challenge.get("otp_required"), True)
    test.assertTrue(challenge.get("challenge_id"))
    test.assertNotIn("access_token", challenge)
    test.assertNotIn("refresh_token", challenge)
    status, session, raw = goi("POST", "/auth/otp/verify", body={
        "challenge_id": challenge["challenge_id"], "firebase_id_token": proof,
    })
    test.assertEqual(status, 200)
    PHIEN_DA_XAC_MINH[phone] = (session, raw)
    return session, raw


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
        js, raw = xac_minh_dang_nhap(self, PHONE_A, PIN_A, PROOF_A)
        for k in ("access_token", "refresh_token", "expires_in", "role", "household_id"):
            self.assertIn(k, js, "thieu truong " + k)
        self.assertNotIn(PIN_A, raw.replace(js["access_token"], "").replace(js["refresh_token"], ""),
                         "phan hoi khong duoc chua PIN")
        s2, _, _ = goi("GET", "/ledger?limit=1", js["access_token"])
        self.assertEqual(s2, 200, "token vua cap phai dung duoc")

    def test_refresh_hop_le_va_sai(self):
        js, _ = xac_minh_dang_nhap(self, PHONE_A, PIN_A, PROOF_A)
        s, moi, _ = goi("POST", "/auth/refresh", body={"refresh_token": js["refresh_token"]})
        self.assertEqual(s, 200)
        self.assertIn("access_token", moi)
        s2, _, _ = goi("POST", "/auth/refresh", body={"refresh_token": "khong-phai-token-that"})
        self.assertEqual(s2, 401)

    def test_uat15_ho_b_khong_thay_so_cai_ho_a(self):
        a, _ = xac_minh_dang_nhap(self, PHONE_A, PIN_A, PROOF_A)
        b, _ = xac_minh_dang_nhap(self, PHONE_B, PIN_B, PROOF_B)
        self.assertNotEqual(a["household_id"], b["household_id"])
        s, e, _ = goi("POST", "/expenses", a["access_token"],
                      {"date": "2026-10-15", "amount_vnd": 123457, "category": "supplies"},
                      str(uuid.uuid4()))
        self.assertEqual(s, 201)
        s, sc, _ = goi("GET", "/ledger?limit=200", b["access_token"])
        self.assertEqual(s, 200)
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
        a, _ = xac_minh_dang_nhap(self, PHONE_A, PIN_A, PROOF_A)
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
