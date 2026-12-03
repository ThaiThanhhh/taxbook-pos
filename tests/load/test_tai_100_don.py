# TC-LOAD-001: 100 don dong bo xong duoi 30 giay (UAT-16, NFR-02)
# Hien chay tren may chu gia (tests/sync/may_chu_gia.py). Khi backend that san sang,
# thay phan goi may.dong_bo bang goi HTTP toi BASE_URL de do thoi gian that.
# Chay: python tests/load/test_tai_100_don.py
import os
import sys
import time
import uuid

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sync"))
from may_chu_gia import MayChuGia, TOKEN_DUNG  # noqa: E402

SO_DON = 100
GIOI_HAN_GIAY = 30


def tao_don(device_id, so_luong):
    ds = []
    for seq in range(1, so_luong + 1):
        ds.append({
            "client_op_id": str(uuid.uuid5(uuid.NAMESPACE_URL, "%s-%04d" % (device_id, seq))),
            "device_id": device_id,
            "local_seq": seq,
            "total_vnd": 45_000 + seq,
        })
    return ds


def test_100_don_duoi_30_giay():
    may = MayChuGia()
    don = tao_don("dev-tai", SO_DON)
    bat_dau = time.perf_counter()
    ma, kq = may.dong_bo(TOKEN_DUNG, "dev-tai", don)
    giay = time.perf_counter() - bat_dau
    print("  %d don mat %.4f giay (gioi han %d giay)" % (SO_DON, giay, GIOI_HAN_GIAY))
    assert ma == 200
    assert len(kq["results"]) == SO_DON, "thieu don"
    assert all(k["status"] == "CREATED" for k in kq["results"])
    assert giay < GIOI_HAN_GIAY, "dong bo cham: %.2f giay" % giay


if __name__ == "__main__":
    try:
        test_100_don_duoi_30_giay()
        print("OK    test_100_don_duoi_30_giay")
    except AssertionError as loi:
        print("LOI  ", loi)
        sys.exit(1)
