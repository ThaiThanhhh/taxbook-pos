import json
import math
import re
import unicodedata
from pathlib import Path
from typing import Any


def bo_dau_tieng_viet(van_ban: str) -> str:
    """Chuyển chuỗi tiếng Việt có dấu thành không dấu, chữ thường để dễ so khớp."""
    if not van_ban:
        return ""
    van_ban = van_ban.replace("đ", "d").replace("Đ", "D")
    chuan_hoa = unicodedata.normalize("NFD", van_ban)
    khong_dau = "".join(ky_tu for ky_tu in chuan_hoa if unicodedata.category(ky_tu) != "Mn")
    return re.sub(r"[^a-z0-9\s]", " ", khong_dau.lower()).strip()


def tach_tu(van_ban: str) -> list[str]:
    """Tách văn bản thành danh sách các từ đơn giản."""
    sach = bo_dau_tieng_viet(van_ban)
    return [tu for tu in sach.split() if len(tu) > 1]


class TaxRAGService:
    """Dịch vụ tìm kiếm và tra cứu điều khoản luật thuế hộ kinh doanh 2026."""

    def __init__(self, duong_dan_du_lieu: str | Path | None = None) -> None:
        if duong_dan_du_lieu is None:
            duong_dan_du_lieu = Path(__file__).resolve().parent.parent / "data" / "tax_laws_2026.json"
        self.duong_dan_du_lieu = Path(duong_dan_du_lieu)
        self.danh_sach_luat: list[dict[str, Any]] = self._tai_du_lieu()
        self.idf_map: dict[str, float] = self._tinh_idf()

    def _tai_du_lieu(self) -> list[dict[str, Any]]:
        if not self.duong_dan_du_lieu.exists():
            return []
        with open(self.duong_dan_du_lieu, "r", encoding="utf-8") as f:
            return json.load(f)

    def _tinh_idf(self) -> dict[str, float]:
        """Tính trọng số độ hiếm của từng từ trong toàn bộ kho văn bản luật."""
        tong_so_tai_lieu = len(self.danh_sach_luat)
        if tong_so_tai_lieu == 0:
            return {}

        tan_suat_xuat_hien: dict[str, int] = {}
        for muc in self.danh_sach_luat:
            noi_dung_gop = f"{muc.get('title', '')} {' '.join(muc.get('keywords', []))} {muc.get('content', '')}"
            tap_tu = set(tach_tu(noi_dung_gop))
            for tu in tap_tu:
                tan_suat_xuat_hien[tu] = tan_suat_xuat_hien.get(tu, 0) + 1

        return {
            tu: math.log((tong_so_tai_lieu + 1) / (so_lan + 1)) + 1.0
            for tu, so_lan in tan_suat_xuat_hien.items()
        }

    def lay_tat_ca_luat(self, tu_khoa: str | None = None) -> list[dict[str, Any]]:
        """Lấy toàn bộ danh mục quy định thuế 2026 hoặc lọc nhanh theo từ khóa."""
        if not tu_khoa or not tu_khoa.strip():
            return list(self.danh_sach_luat)
        return self.truy_xuat(tu_khoa, so_ket_qua=len(self.danh_sach_luat))

    def truy_xuat(self, cau_hoi: str, so_ket_qua: int = 2) -> list[dict[str, Any]]:
        """Tìm ra top điều khoản luật thuế sát với câu hỏi kèm điểm tin cậy (0.0 - 1.0)."""
        if not cau_hoi or not self.danh_sach_luat:
            return []

        cau_hoi_khong_dau = bo_dau_tieng_viet(cau_hoi)
        tu_cau_hoi = tach_tu(cau_hoi)
        if not tu_cau_hoi:
            return []

        ket_qua_cham_diem: list[tuple[float, dict[str, Any]]] = []

        for muc in self.danh_sach_luat:
            diem = 0.0
            tieu_de_khong_dau = bo_dau_tieng_viet(muc.get("title", ""))
            noi_dung_khong_dau = bo_dau_tieng_viet(muc.get("content", ""))
            tap_tu_tieu_de = set(tach_tu(tieu_de_khong_dau))
            tap_tu_noi_dung = set(tach_tu(noi_dung_khong_dau))

            for tu_khoa in muc.get("keywords", []):
                tk_sach = bo_dau_tieng_viet(tu_khoa)
                if tk_sach and tk_sach in cau_hoi_khong_dau:
                    diem += 4.0

            for tu in tu_cau_hoi:
                trong_so = self.idf_map.get(tu, 1.0)
                if tu in tap_tu_tieu_de:
                    diem += 1.5 * trong_so
                elif tu in tap_tu_noi_dung:
                    diem += 0.8 * trong_so

            if diem >= 3.0:
                ban_sao = dict(muc)
                do_tin_cay = min(0.99, round(0.5 + (diem / 20.0), 2))
                ban_sao["relevance_score"] = do_tin_cay
                ket_qua_cham_diem.append((diem, ban_sao))

        ket_qua_cham_diem.sort(key=lambda x: x[0], reverse=True)
        return [muc for _, muc in ket_qua_cham_diem[:so_ket_qua]]

    def tao_ngu_canh_prompt(self, cau_hoi: str, so_ket_qua: int = 2) -> str:
        """Định dạng các điều khoản tìm được thành đoạn ngữ cảnh chèn vào prompt cho AI."""
        cac_muc = self.truy_xuat(cau_hoi, so_ket_qua=so_ket_qua)
        if not cac_muc:
            return ""

        cac_dong = ["[CĂN CỨ PHÁP LÝ THUẾ HỘ KINH DOANH 2026 LIÊN QUAN]"]
        for i, muc in enumerate(cac_muc, start=1):
            cac_dong.append(
                f"{i}. {muc['title']} ({muc['source']}): {muc['content']}"
            )
        return "\n".join(cac_dong)