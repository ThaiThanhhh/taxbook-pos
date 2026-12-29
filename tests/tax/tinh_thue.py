# Hàm tính thuế độc lập, dùng để đối chiếu với backend (oracle).
# Dùng số nguyên VND, không dùng số thực để khỏi lệch đồng.
# Tỷ lệ theo bộ dữ liệu giả định của nhóm do BA (Thái) chốt; giảng viên đã đồng ý
# dùng bộ TV-01 đến TV-19 này để đánh giá (Gate 3).
from fractions import Fraction

NGUONG_1_TY = 1_000_000_000
NGUONG_3_TY = 3_000_000_000
NGUONG_50_TY = 50_000_000_000

# Tỷ lệ viết dạng (tử, mẫu). Ví dụ 1% = (1, 100)
TY_LE = {
    "GOODS_DISTRIBUTION": {"gtgt": (1, 100), "tncn": (5, 1000)},
    "SERVICE": {"gtgt": (5, 100), "tncn": (2, 100)},
    "PRODUCTION_TRANSPORT": {"gtgt": (3, 100), "tncn": (15, 1000)},
    "RENTAL_AGENT": {"gtgt": (5, 100), "tncn": (5, 100)},
    "DIGITAL_CONTENT": {"gtgt": (5, 100), "tncn": (5, 100)},
    "OTHER": {"gtgt": (2, 100), "tncn": (1, 100)},
    # Đại lý xổ số, bảo hiểm, đa cấp: GTGT tạm 0%, TNCN 5%.
    # Đây là khóa riêng của oracle, KHÔNG phải sector_code của backend.
    "DAI_LY_XO_SO_BH_DA_CAP": {"gtgt": (0, 100), "tncn": (5, 100)},
}


def nhan_ty_le(so_tien, ty_le):
    tu, mau = ty_le
    # Dùng // để làm tròn xuống (theo TV-05 và ADR-017: cắt xuống đồng).
    return so_tien * tu // mau


def thue_suat_loi_nhuan(doanh_thu):
    if doanh_thu <= NGUONG_3_TY:
        return 15
    if doanh_thu <= NGUONG_50_TY:
        return 17
    return 20


def tinh_thue(nhom, doanh_thu, chi_phi):
    # Doanh thu từ 1 tỷ trở xuống: không chịu GTGT và TNCN (BR-06)
    if doanh_thu <= NGUONG_1_TY:
        return {"gtgt": 0, "tncn_cach1": 0, "tncn_loi_nhuan": 0}

    ty_le = TY_LE[nhom]
    gtgt = nhan_ty_le(doanh_thu, ty_le["gtgt"])

    # Cách 1 (theo tỷ lệ phần vượt 1 tỷ) chỉ áp dụng khi doanh thu từ 1 đến 3 tỷ
    if doanh_thu <= NGUONG_3_TY:
        tncn_cach1 = nhan_ty_le(doanh_thu - NGUONG_1_TY, ty_le["tncn"])
    else:
        tncn_cach1 = None

    # Cách lợi nhuận: (doanh thu - chi phí) nhân thuế suất 15/17/20%
    loi_nhuan = max(0, doanh_thu - chi_phi)
    tncn_loi_nhuan = loi_nhuan * thue_suat_loi_nhuan(doanh_thu) // 100

    return {"gtgt": gtgt, "tncn_cach1": tncn_cach1, "tncn_loi_nhuan": tncn_loi_nhuan}


# ---------------------------------------------------------------------------
# Nhiều ngành, bù lãi lỗ, tính theo quý (TV-14 đến TV-19, bộ tham số 2026.3-draft)
# dt = {tên ngành: doanh thu}. Làm tròn xuống một lần cho mỗi sắc thuế và mỗi ngành.
# ---------------------------------------------------------------------------

def gtgt_nhieu_nganh(dt):
    """GTGT tính trên toàn bộ doanh thu đã nêu, từng ngành một rồi cộng lại."""
    return sum(nhan_ty_le(v, TY_LE[n]["gtgt"]) for n, v in dt.items())


def tncn_ty_le_nhieu_nganh(dt):
    """TNCN cách tỷ lệ: trừ 1 tỷ vào ngành có tỷ lệ TNCN cao nhất trước (ADR-019)."""
    if sum(dt.values()) <= NGUONG_1_TY:
        return 0
    con_lai = NGUONG_1_TY
    tong = 0
    thu_tu = sorted(dt, key=lambda n: Fraction(*TY_LE[n]["tncn"]), reverse=True)
    for n in thu_tu:
        tru = min(con_lai, dt[n])
        con_lai -= tru
        tong += nhan_ty_le(dt[n] - tru, TY_LE[n]["tncn"])
    return tong


def tncn_thu_nhap_nhieu_nganh(dt, chi_phi):
    """TNCN cách thu nhập tính trên cả hộ: ngành lãi bù ngành lỗ, tổng âm thì bằng 0 (ADR-022)."""
    tong_dt = sum(dt.values())
    if tong_dt <= NGUONG_1_TY:
        return 0
    loi_nhuan = sum(v - chi_phi.get(n, 0) for n, v in dt.items())
    if loi_nhuan <= 0:
        return 0
    return loi_nhuan * thue_suat_loi_nhuan(tong_dt) // 100


def tinh_quy(luy_ke, doanh_thu_quy, da_khai_tncn=0):
    """Quý vượt ngưỡng giữa năm (TV-16, TV-17, ADR-020 bản 28/12).

    GTGT chỉ tính trên doanh thu của quý; không tính bù các quý trước.
    TNCN tỷ lệ = lũy kế (trừ 1 tỷ theo ADR-019) trừ phần đã khai các quý trước.
    """
    if sum(luy_ke.values()) <= NGUONG_1_TY:
        return {"gtgt": 0, "tncn": 0}
    return {
        "gtgt": gtgt_nhieu_nganh(doanh_thu_quy),
        "tncn": tncn_ty_le_nhieu_nganh(luy_ke) - da_khai_tncn,
    }
