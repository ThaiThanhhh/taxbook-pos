# TC-API-001: mọi lỗi của backend phải theo khuôn ErrorEnvelope trong api/openapi.yaml:
#   {"error": {"code": <một trong 7 mã>, "message": <chuỗi>, "trace_id": <chuỗi>, "details": [...]}}
# Chạy trên backend thật:  python tests/contract/test_error_envelope.py
# Biến môi trường: BACKEND_URL (mặc định http://127.0.0.1:3000/api/v1), BACKEND_TOKEN (token hợp lệ)
import json, os, sys, unittest, urllib.error, urllib.request, uuid

URL = os.environ.get("BACKEND_URL", "http://127.0.0.1:3000/api/v1").rstrip("/")
TOKEN = os.environ.get("BACKEND_TOKEN", "")
MA_HOP_LE = {"UNAUTHENTICATED", "FORBIDDEN", "NOT_FOUND", "CONFLICT", "PERIOD_LOCKED", "VALIDATION_FAILED", "PROVIDER_UNAVAILABLE"}


class BoQua(unittest.SkipTest):
    pass


def goi(method, path, token=None, body=None, raw=None, headers=None):
    h = dict(headers or {})
    if token:
        h["Authorization"] = "Bearer " + token
    data = None
    if raw is not None:
        data = raw
        h.setdefault("Content-Type", "application/json")
    elif body is not None:
        data = json.dumps(body).encode("utf-8")
        h.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(URL + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except urllib.error.URLError as e:
        raise BoQua("Không kết nối được backend ở " + URL + " (" + str(e.reason) + ")")
    try:
        js = json.loads(text)
    except ValueError:
        js = None
    return status, js, text


def can_token():
    if not TOKEN:
        raise BoQua("Chưa đặt BACKEND_TOKEN")
    return TOKEN


def kiem_tra_khuon(status, js, text, status_mong, ma_mong):
    assert status in status_mong, "mã HTTP %s, mong %s. Nội dung: %s" % (status, sorted(status_mong), text[:200])
    assert isinstance(js, dict) and isinstance(js.get("error"), dict), "không có đối tượng 'error' theo ErrorEnvelope. Nội dung: " + text[:200]
    e = js["error"]
    assert e.get("code") in MA_HOP_LE, "code '%s' không thuộc 7 mã của hợp đồng" % e.get("code")
    assert e["code"] == ma_mong, "code là %s, mong %s" % (e["code"], ma_mong)
    assert isinstance(e.get("message"), str) and e["message"].strip(), "thiếu message"
    assert isinstance(e.get("trace_id"), str) and e["trace_id"].strip(), "thiếu trace_id"
    if "details" in e:
        assert isinstance(e["details"], list), "details phải là danh sách"


def test_khong_token_401():
    s, js, t = goi("GET", "/ledger")
    kiem_tra_khuon(s, js, t, {401}, "UNAUTHENTICATED")


def test_sai_token_401():
    s, js, t = goi("GET", "/ledger", token="token.sai.hoan.toan")
    kiem_tra_khuon(s, js, t, {401}, "UNAUTHENTICATED")


def test_thieu_idempotency_key_422():
    s, js, t = goi("POST", "/expenses", token=can_token(), body={})
    kiem_tra_khuon(s, js, t, {422}, "VALIDATION_FAILED")


def test_don_khong_ton_tai_404():
    s, js, t = goi("GET", "/sales/" + str(uuid.uuid4()), token=can_token())
    kiem_tra_khuon(s, js, t, {404}, "NOT_FOUND")


def test_ngay_sai_dinh_dang_422():
    s, js, t = goi("GET", "/ledger?from=khong-phai-ngay", token=can_token())
    kiem_tra_khuon(s, js, t, {422}, "VALIDATION_FAILED")


def test_dong_bo_body_rong_422():
    s, js, t = goi("POST", "/sync/sales", token=can_token(), body={})
    kiem_tra_khuon(s, js, t, {422}, "VALIDATION_FAILED")


def test_json_hong_bi_tu_choi_dung_khuon():
    s, js, t = goi("POST", "/sync/sales", token=can_token(), raw=b'{"sales": [')
    kiem_tra_khuon(s, js, t, {400, 422}, "VALIDATION_FAILED")


def test_duong_dan_khong_ton_tai_404():
    s, js, t = goi("GET", "/khong-co-api-nay", token=can_token())
    kiem_tra_khuon(s, js, t, {404}, "NOT_FOUND")


def chay():
    ds = [(n, f) for n, f in sorted(globals().items()) if n.startswith("test_") and callable(f)]
    ok = bo = loi = 0
    for ten, f in ds:
        try:
            f()
            print("OK   " + ten)
            ok += 1
        except unittest.SkipTest as e:
            print("SKIP " + ten + " - " + str(e))
            bo += 1
        except AssertionError as e:
            print("FAIL " + ten + " - " + str(e))
            loi += 1
        except Exception as e:  # noqa: BLE001
            print("FAIL " + ten + " - lỗi bất ngờ: " + repr(e))
            loi += 1
    print("\n%d OK, %d SKIP, %d FAIL" % (ok, bo, loi))
    return 1 if loi else 0


if __name__ == "__main__":
    sys.exit(chay())
