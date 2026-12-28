"""Kich ban nghiem thu Mobile <-> Backend (QA_CONTINUATION 21/12, issue #72), buoc 1-4, tren backend THAT.

Chay (backend dang bat + 2 token ho A / ho B):
  python tests/acceptance/test_idempotency_phan_trang.py
Khong co backend/token -> SKIP.
"""
import os as _os
import json
import os
import unittest
import urllib.error
import urllib.request
import uuid

URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1")
TOKEN_A = os.environ.get("BACKEND_TOKEN", "")
TOKEN_B = os.environ.get("BACKEND_TOKEN_B", "")


def _tat_ca_so_cai():
    """Doc toan bo so cai cua ho A qua next_cursor (khong chi trang dau)."""
    items = []
    cur = None
    for _ in range(100):
        path = "/ledger?limit=200" + ("&cursor=" + cur if cur else "")
        _, p = goi("GET", path, TOKEN_A)
        items += p["items"]
        cur = p.get("next_cursor")
        if not cur:
            break
    return items


class BoQua(unittest.SkipTest):
    pass


def goi(method, path, token=None, body=None, key=None, raw=None, ctype="application/json"):
    headers = {}
    if token:
        headers["Authorization"] = "Bearer " + token
    if key:
        headers["Idempotency-Key"] = key
    data = None
    if raw is not None:
        data = raw
        headers["Content-Type"] = ctype
    elif body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(URL + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read())
        except ValueError:
            return e.code, {}
    except OSError:
        raise BoQua("khong ket noi duoc backend " + URL)


def upload_csv(token, csv_text):
    bien = "----qa" + uuid.uuid4().hex
    phan = ("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"bank.csv\"\r\n"
            "Content-Type: text/csv\r\n\r\n%s\r\n--%s--\r\n" % (bien, csv_text, bien)).encode()
    return goi("POST", "/bank-statements/import", token, raw=phan,
               ctype="multipart/form-data; boundary=" + bien)


def so_tien_duy_nhat():
    return 100000 + (uuid.uuid4().int % 8000000)


class NghiemThuMobileBackend(unittest.TestCase):
    def setUp(self):
        if not TOKEN_A or not TOKEN_B:
            raise BoQua("thieu BACKEND_TOKEN hoac BACKEND_TOKEN_B")
        goi("GET", "/ledger?limit=1", TOKEN_A)

    def ocr(self, so_tien):
        return {"date": "2026-10-15", "amount_vnd": so_tien, "category": "supplies",
                "vendor": "QA OCR", "source": "OCR"}

    def test_b1_ocr_gui_lai_cung_key_ra_cung_ket_qua(self):
        k, body = str(uuid.uuid4()), self.ocr(so_tien_duy_nhat())
        s1, b1 = goi("POST", "/expenses", TOKEN_A, body, k)
        s2, b2 = goi("POST", "/expenses", TOKEN_A, body, k)
        self.assertEqual(s1, 201)
        self.assertEqual(b1["id"], b2["id"], "cung key phai cung expense")
        self.assertIs(b1["confirmed"], False)

    def test_b1_ocr_cung_key_khac_so_tien_bi_409(self):
        k = str(uuid.uuid4())
        goi("POST", "/expenses", TOKEN_A, self.ocr(so_tien_duy_nhat()), k)
        s, _ = goi("POST", "/expenses", TOKEN_A, self.ocr(so_tien_duy_nhat()), k)
        self.assertEqual(s, 409)

    def test_b2_confirm_lap_lai_chi_ghi_mot_but_toan(self):
        so = so_tien_duy_nhat()
        _, c = goi("POST", "/expenses", TOKEN_A, self.ocr(so), str(uuid.uuid4()))
        eid = c["id"]
        k2 = str(uuid.uuid4())
        s1, b1 = goi("POST", "/expenses/%s/confirm" % eid, TOKEN_A, key=k2)
        s2, b2 = goi("POST", "/expenses/%s/confirm" % eid, TOKEN_A, key=k2)
        s3, _ = goi("POST", "/expenses/%s/confirm" % eid, TOKEN_A, key=str(uuid.uuid4()))
        self.assertEqual((s1, s2), (200, 200))
        self.assertIs(b1["confirmed"], True)
        self.assertEqual(b1, b2)
        self.assertEqual(s3, 200)
        _, sc = goi("GET", "/ledger?limit=200", TOKEN_A)
        dem = [r for r in sc["items"] if r.get("ref_id") == eid]
        self.assertEqual(len(dem), 1, "so cai ghi %d dong, phai la 1" % len(dem))

    def test_b2_ho_khac_khong_confirm_duoc_khoan_cua_ho_a(self):
        _, c = goi("POST", "/expenses", TOKEN_A, self.ocr(so_tien_duy_nhat()), str(uuid.uuid4()))
        s, _ = goi("POST", "/expenses/%s/confirm" % c["id"], TOKEN_B, key=str(uuid.uuid4()))
        self.assertEqual(s, 404)

    def test_b3_bank_match_gui_lai_va_doi_noi_dung(self):
        # Backend chi goi y/khop voi dong DOANH THU (don ban), khong khop voi khoan chi
        # (da kiem tra 24/12: khop thu cong voi dong chi -> 404). Nen tao don QR that.
        so = so_tien_duy_nhat()
        don = {"device_id": "qa-bank-" + uuid.uuid4().hex[:8], "sales": [{
            "client_op_id": str(uuid.uuid4()), "local_seq": 1,
            "client_created_at": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "items": [{"product_id": _os.environ.get("QA_PRODUCT_ID", "p-001"), "qty": 1, "unit_price_vnd": so}],
            "payments": [{"method": "QR_TRANSFER", "amount_vnd": so}]}]}
        s0, _ = goi("POST", "/sync/sales", TOKEN_A, don)
        if s0 not in (200, 201, 202):
            raise BoQua("khong tao duoc don QR qua /sync/sales (HTTP %s)" % s0)
        sc = {"items": _tat_ca_so_cai()}
        dt = [r for r in sc["items"] if r.get("type") == "REVENUE" and r.get("amount_vnd") == so]
        if not dt:
            raise BoQua("don QR chua ghi vao so cai thanh dong doanh thu")
        ngay = dt[0]["entry_date"]
        s, _ = upload_csv(TOKEN_A, "txn_date,amount_vnd,description\n%s,%d,qa-match\n" % (ngay, so))
        self.assertEqual(s, 201)
        _, m = goi("GET", "/bank-statements/matches?status=UNMATCHED&limit=200", TOKEN_A)
        dong = [x for x in m["items"] if x.get("amount_vnd") == so]
        self.assertTrue(dong, "dong sao ke vua import khong thay")
        line = dong[0]
        if not line.get("suggested_ledger_id"):
            raise BoQua("co dong doanh thu nhung backend khong goi y khop")
        k = str(uuid.uuid4())
        yc = {"action": "CONFIRM", "ledger_id": line["suggested_ledger_id"]}
        s1, b1 = goi("POST", "/bank-statements/%s/match" % line["id"], TOKEN_A, yc, k)
        s2, b2 = goi("POST", "/bank-statements/%s/match" % line["id"], TOKEN_A, yc, k)
        self.assertEqual((s1, s2), (200, 200))
        self.assertEqual(b1, b2)
        self.assertEqual(b1["status"], "MATCHED")
        s3, _ = goi("POST", "/bank-statements/%s/match" % line["id"], TOKEN_A,
                    {"action": "UNMATCH"}, k)
        self.assertEqual(s3, 409, "cung key doi hanh dong phai 409")
        s4, _ = goi("POST", "/bank-statements/%s/match" % line["id"], TOKEN_B, yc, str(uuid.uuid4()))
        self.assertEqual(s4, 404)

    def test_b3_khop_voi_khoan_chi_bi_tu_choi(self):
        so = so_tien_duy_nhat()
        _, e = goi("POST", "/expenses", TOKEN_A,
                   {"date": "2026-10-20", "amount_vnd": so, "category": "supplies"}, str(uuid.uuid4()))
        _, sc = goi("GET", "/ledger?limit=200", TOKEN_A)
        dong_chi = [r for r in sc["items"] if r.get("ref_id") == e["id"]]
        self.assertEqual(len(dong_chi), 1)
        upload_csv(TOKEN_A, "txn_date,amount_vnd,description\n2026-10-20,%d,qa-chi\n" % so)
        _, m = goi("GET", "/bank-statements/matches?status=UNMATCHED&limit=200", TOKEN_A)
        line = [x for x in m["items"] if x.get("amount_vnd") == so][0]
        self.assertIsNone(line.get("suggested_ledger_id"), "khoan chi khong duoc goi y khop")
        s, _ = goi("POST", "/bank-statements/%s/match" % line["id"], TOKEN_A,
                   {"action": "CONFIRM", "ledger_id": dong_chi[0]["id"]}, str(uuid.uuid4()))
        self.assertIn(s, (404, 409, 422), "khop dong sao ke voi khoan chi phai bi tu choi")

    def test_b4_phan_trang_khong_mat_khong_trung(self):
        for _ in range(3):
            goi("POST", "/expenses", TOKEN_A,
                {"date": "2026-10-22", "amount_vnd": so_tien_duy_nhat(), "category": "supplies"},
                str(uuid.uuid4()))
        thay, cursor, so_trang = [], None, 0
        while so_trang < 50:
            path = "/ledger?limit=2" + ("&cursor=" + cursor if cursor else "")
            s, p = goi("GET", path, TOKEN_A)
            self.assertEqual(s, 200)
            thay += [r["id"] for r in p["items"]]
            cursor = p.get("next_cursor")
            so_trang += 1
            if not cursor:
                break
        self.assertGreaterEqual(so_trang, 2, "phai co it nhat 2 trang")
        self.assertEqual(len(thay), len(set(thay)), "co dong bi trung giua cac trang")

    def test_b4_cursor_cua_ho_a_khong_dung_duoc_o_ho_b(self):
        _, p = goi("GET", "/ledger?limit=1", TOKEN_A)
        if not p.get("next_cursor"):
            raise BoQua("ho A chua du 2 dong de co cursor")
        s, _ = goi("GET", "/ledger?cursor=" + p["next_cursor"], TOKEN_B)
        self.assertEqual(s, 422)


if __name__ == "__main__":
    unittest.main(verbosity=2)
