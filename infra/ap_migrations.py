"""Ap migrations backend + cau hinh ke toan cho DB demo, va kiem tra tung migration.

Dung (chay tu thu muc goc repo, sau `docker compose up -d postgres`):
  python infra/ap_migrations.py                 # ap migrations vao DB demo (bo qua neu da co bang)
  python infra/ap_migrations.py --kiem-tra      # kiem tung migration tren DB SACH va DB CU (DB tam, xoa sau khi xong)
  python infra/ap_migrations.py --kiem-tra --cu-den 015   # chon moc "DB cu" (mac dinh 015)

--kiem-tra khong dong vao DB demo: no bat 1 container postgres RIENG (qa-mig-pg), moi lan tao lai
DB `taxbook_sales_test` trong do (migration chi chap nhan dung ten DB nay), xong thi xoa container.
  1) DB SACH: ap tung file 001..N tu DB rong, moi file bao PASS/FAIL rieng.
  2) DB CU  : ap cac file den moc --cu-den (mo phong ban phat hanh cu), roi ap tiep cac file con lai,
              moi file bao PASS/FAIL rieng.
  3) Chay lai (tren DB SACH da migrate xong): thong tin them file nao KHONG chay lai duoc (khong phai loi).
Chi dung cho DB demo/local, khong dung cho moi truong that.
"""
import glob
import os
import subprocess
import sys
import time

GOC = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB = "taxbook_sales_test"
PSQL = ["docker", "compose", "exec", "-T", "postgres", "psql", "-U", "dt13"]


TAM = "qa-mig-pg"   # container tam cho --kiem-tra
PSQL_TAM = ["docker", "exec", "-i", TAM, "psql", "-h", "127.0.0.1", "-U", "dt13"]
dung_tam = False


def psql(db, du_lieu=None, *them):
    lenh = (PSQL_TAM if dung_tam else PSQL) + ["-d", db] + list(them)
    return subprocess.run(lenh, cwd=GOC, input=du_lieu, capture_output=True)


def bat_container_tam():
    global dung_tam
    subprocess.run(["docker", "rm", "-f", TAM], capture_output=True)
    r = subprocess.run(["docker", "run", "-d", "--name", TAM, "-e", "POSTGRES_USER=dt13",
                        "-e", "POSTGRES_PASSWORD=change_me", "-e", "POSTGRES_DB=postgres",
                        "postgres:16"], capture_output=True)
    if r.returncode != 0:
        print("Khong bat duoc container tam:", r.stderr.decode("utf-8", "replace"))
        return False
    dung_tam = True
    return True


def tat_container_tam():
    subprocess.run(["docker", "rm", "-f", TAM], capture_output=True)


def loi_text(r):
    return r.stderr.decode("utf-8", "replace").strip()


def cho_postgres(toi_da=30):
    for _ in range(toi_da):
        r = psql("postgres", None, "-tAc", "select 1")
        if r.returncode == 0:
            return True
        time.sleep(1)
    return False


def liet_ke_file():
    return sorted(glob.glob(os.path.join(GOC, "backend", "migrations", "0*.sql")))


def ap_mot_file(db, duong_dan):
    with open(duong_dan, "rb") as fh:
        return psql(db, fh.read(), "-v", "ON_ERROR_STOP=1", "-q")


def tao_db_moi():
    """Tao lai DB taxbook_sales_test (trong container tam) cho moi kich ban."""
    psql("postgres", None, "-c", "drop database if exists %s with (force)" % DB)
    return psql("postgres", None, "-v", "ON_ERROR_STOP=1", "-c", "create database %s" % DB)


def ap_danh_sach(db, files, ket_qua, nhan):
    """Ap tung file rieng le; ghi (nhan, ten_file, 'PASS'/'FAIL', loi). Tiep tuc ca khi 1 file loi."""
    for f in files:
        ten = os.path.basename(f)
        r = ap_mot_file(db, f)
        if r.returncode == 0:
            ket_qua.append((nhan, ten, "PASS", ""))
            print("  PASS", ten)
        else:
            ket_qua.append((nhan, ten, "FAIL", loi_text(r)))
            print("  FAIL", ten)
            print("       " + loi_text(r).replace("\n", "\n       "))


def kiem_tra(cu_den):
    files = liet_ke_file()
    if not files:
        print("Khong thay backend/migrations/0*.sql")
        return 1
    ket_qua = []
    if not bat_container_tam():
        return 1
    try:
        for _ in range(60):
            if psql("postgres", None, "-tAc", "select 1").returncode == 0:
                break
            time.sleep(1)
        print("=== 1) DB SACH: ap tung migration tu DB rong (%d file) ===" % len(files))
        r = tao_db_moi()
        if r.returncode != 0:
            print("Khong tao duoc DB tam:", loi_text(r))
            return 1
        ap_danh_sach(DB, files, ket_qua, "sach")
        khong_lai = []
        for f in files:
            if ap_mot_file(DB, f).returncode != 0:
                khong_lai.append(os.path.basename(f))

        moc = [f for f in files if os.path.basename(f)[:3] <= cu_den]
        con_lai = [f for f in files if os.path.basename(f)[:3] > cu_den]
        print("\n=== 2) DB CU: ap den moc %s (%d file) roi ap tiep %d file con lai ===" % (cu_den, len(moc), len(con_lai)))
        r = tao_db_moi()
        if r.returncode != 0:
            print("Khong tao duoc DB tam:", loi_text(r))
            return 1
        print(" -- dung DB cu (ban phat hanh cu):")
        ap_danh_sach(DB, moc, ket_qua, "cu-nen")
        print(" -- nang cap len ban moi:")
        ap_danh_sach(DB, con_lai, ket_qua, "cu-nang-cap")

        print("\n=== 3) CHAY LAI tren DB da migrate (chi de biet, khong tinh la loi) ===")
        if khong_lai:
            print("  Khong chay lai duoc (binh thuong voi migration 1 lan):", ", ".join(khong_lai))
        else:
            print("  Tat ca deu chay lai duoc (idempotent).")
    finally:
        tat_container_tam()

    print("\n=== TONG KET ===")
    for nhan, ten_nhan in (("sach", "DB sach"), ("cu-nen", "DB cu (dung nen)"), ("cu-nang-cap", "DB cu (nang cap)")):
        dong = [k for k in ket_qua if k[0] == nhan]
        sai = [k[1] for k in dong if k[2] == "FAIL"]
        print("%-18s %d/%d PASS%s" % (ten_nhan, len(dong) - len(sai), len(dong),
                                      ("   LOI: " + ", ".join(sai)) if sai else ""))
    co_loi = any(k[2] == "FAIL" for k in ket_qua)
    print("KET LUAN:", "CO LOI" if co_loi else "TAT CA PASS")
    return 1 if co_loi else 0


def ap_vao_demo():
    kt = psql(DB, None, "-tAc", "select to_regclass('public.sales_accounting_config') is not null")
    if kt.returncode != 0:
        print("Khong noi duoc postgres (da chay `python infra/demo.py up` chua?):")
        print(loi_text(kt))
        return 1
    if kt.stdout.decode().strip() == "t":
        print("DB da co bang du lieu ban hang, bo qua migrations.")
    else:
        files = liet_ke_file()
        if not files:
            print("Khong thay backend/migrations/0*.sql")
            return 1
        for f in files:
            r = ap_mot_file(DB, f)
            if r.returncode != 0:
                print("LOI migration", os.path.basename(f))
                print(loi_text(r))
                return 1
            print("OK", os.path.basename(f))
    sql = ("insert into public.sales_accounting_config(household_id, sector_code, time_zone, configured_at) "
           "values ('ho-a','GOODS_DISTRIBUTION','Asia/Ho_Chi_Minh', now()),"
           "('ho-b','SERVICE','Asia/Ho_Chi_Minh', now()) on conflict (household_id) do nothing")
    r = psql(DB, None, "-v", "ON_ERROR_STOP=1", "-q", "-c", sql)
    if r.returncode != 0:
        print("LOI tao cau hinh ke toan:")
        print(loi_text(r))
        return 1
    print("Cau hinh ke toan ho-a, ho-b: san sang.")
    return 0


def main():
    if "--kiem-tra" not in sys.argv and not cho_postgres():
        print("Khong noi duoc postgres (chay `docker compose up -d postgres` truoc).")
        return 1
    if "--kiem-tra" in sys.argv:
        cu_den = "015"
        if "--cu-den" in sys.argv:
            cu_den = sys.argv[sys.argv.index("--cu-den") + 1].zfill(3)
        return kiem_tra(cu_den)
    return ap_vao_demo()


if __name__ == "__main__":
    sys.exit(main())
