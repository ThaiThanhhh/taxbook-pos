"""Manifest phat hanh co thu tu, checksum va lich su ap dung cho DB backend.

Chay tu thu muc goc repo (can Docker, postgres dang chay: `docker compose up -d postgres`).

  python infra/release_manifest.py generate     # tao infra/release-manifest.json (thu tu + SHA-256 tung buoc)
  python infra/release_manifest.py verify       # file that khop manifest? (khong dung DB)
  python infra/release_manifest.py apply        # ap tung buoc theo manifest vao DB demo, ghi lich su
  python infra/release_manifest.py status       # buoc nao da ap dung, khi nao, checksum gi
  python infra/release_manifest.py self-test    # tu kiem tra tren container postgres TAM (khong dong vao DB demo)

Quy tac:
  - Buoc = 001..027 trong backend/migrations, cong schema Ledger (004) va Tax (005) o backend/src/modules/*/schema.sql.
    KHONG gom backend/migrations/proposals va backend/test/sql.
  - Checksum = SHA-256 cua noi dung da doi CRLF thanh LF (tren Windows git co the doi xuong dong, khong duoc lam doi checksum).
  - Lich su: bang public.release_apply_history(seq, step_id, sha256, applied_at).
  - Ap dung dung thu tu; dung ngay khi 1 buoc loi. Buoc da ap dung dung checksum -> bo qua.
    Buoc da ap dung nhung file nay doi checksum -> TU CHOI (khong ap tiep).
Chi dung cho DB demo/local.
"""
import glob
import hashlib
import json
import os
import subprocess
import sys
import time

GOC = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(GOC, "infra", "release-manifest.json")
DB = "taxbook_sales_test"
TAM = "qa-rel-pg"
SCHEMA_NGOAI = (("004", "004_ledger_schema", "backend/src/modules/ledger/schema.sql"),
                ("005", "005_tax_schema", "backend/src/modules/tax/schema.sql"))
BANG_DA_CO = {"004_ledger_schema": "public.ledger_household_lock", "005_tax_schema": "public.tax_param_set"}
BANG_LICH_SU = """create table if not exists public.release_apply_history (
  seq integer primary key, step_id text not null, sha256 text not null,
  applied_at timestamptz not null default now())"""

che_do = {"kieu": "compose"}   # compose | tam | local


def lenh_psql(db):
    k = che_do["kieu"]
    if k == "tam":
        return ["docker", "exec", "-i", TAM, "psql", "-h", "127.0.0.1", "-U", "dt13", "-d", db]
    if k == "local":
        return os.environ["RELEASE_PSQL"].split() + ["-d", db]
    return ["docker", "compose", "exec", "-T", "postgres", "psql", "-U", "dt13", "-d", db]


def psql(db, du_lieu=None, *them):
    return subprocess.run(lenh_psql(db) + list(them), cwd=GOC, input=du_lieu, capture_output=True)


def loi(r):
    return r.stderr.decode("utf-8", "replace").strip()


def sha256_file(duong_dan):
    with open(duong_dan, "rb") as f:
        nd = f.read().replace(b"\r\n", b"\n")
    return hashlib.sha256(nd).hexdigest()


def tim_buoc():
    """Danh sach buoc theo thu tu, tu file that tren dia."""
    buoc = []
    for p in glob.glob(os.path.join(GOC, "backend", "migrations", "0*.sql")):
        ten = os.path.basename(p)[:-4]
        buoc.append((ten[:3], 1, ten, os.path.relpath(p, GOC).replace(os.sep, "/")))
    for ma, ten, rel in SCHEMA_NGOAI:
        if os.path.exists(os.path.join(GOC, *rel.split("/"))):
            buoc.append((ma, 0, ten, rel))
    buoc.sort()
    return [{"seq": i + 1, "id": b[2], "path": b[3]} for i, b in enumerate(buoc)]


def tao_manifest():
    ds = tim_buoc()
    for b in ds:
        b["sha256"] = sha256_file(os.path.join(GOC, *b["path"].split("/")))
    return {"version": 1, "database": DB, "newline": "LF", "steps": ds}


def doc_manifest(duong_dan=None):
    with open(duong_dan or MANIFEST, encoding="utf-8") as f:
        return json.load(f)


def kiem_tra_file(m):
    """Tra ve danh sach van de (rong = khop)."""
    van_de = []
    trong_manifest = set()
    for b in m["steps"]:
        trong_manifest.add(b["path"])
        p = os.path.join(GOC, *b["path"].split("/"))
        if not os.path.exists(p):
            van_de.append("THIEU FILE  %s" % b["path"])
        elif sha256_file(p) != b["sha256"]:
            van_de.append("SAI CHECKSUM %s" % b["path"])
    for b in tim_buoc():
        if b["path"] not in trong_manifest:
            van_de.append("CHUA GHI VAO MANIFEST %s" % b["path"])
    seqs = [b["seq"] for b in m["steps"]]
    if seqs != list(range(1, len(seqs) + 1)):
        van_de.append("SO THU TU BUOC KHONG LIEN TUC")
    return van_de


def da_ap_dung(db):
    r = psql(db, None, "-tAF", "|", "-c", "select seq, step_id, sha256 from public.release_apply_history order by seq")
    if r.returncode != 0:
        return None, loi(r)
    kq = {}
    for dong in r.stdout.decode().splitlines():
        if dong.strip():
            seq, sid, sha = dong.split("|")
            kq[int(seq)] = (sid, sha)
    return kq, ""


def ap_dung(m, db=DB, den=None, in_ra=True):
    """Ap dung theo manifest. Tra ve (ok, ket_qua[(seq,id,trang_thai,ghi_chu)])."""
    ket = []

    def ghi(seq, sid, tt, gc=""):
        ket.append((seq, sid, tt, gc))
        if in_ra:
            print("  %-8s %03d %s %s" % (tt, seq, sid, gc))
    r = psql(db, None, "-v", "ON_ERROR_STOP=1", "-q", "-c", BANG_LICH_SU)
    if r.returncode != 0:
        print("Khong tao duoc bang lich su:", loi(r))
        return False, ket
    lich_su, e = da_ap_dung(db)
    if lich_su is None:
        print("Khong doc duoc lich su:", e)
        return False, ket
    for b in m["steps"]:
        if den is not None and b["id"][:3] > den:
            break
        seq, sid, sha = b["seq"], b["id"], b["sha256"]
        p = os.path.join(GOC, *b["path"].split("/"))
        if seq in lich_su:
            if lich_su[seq][1] != sha:
                ghi(seq, sid, "TU CHOI", "checksum da doi sau khi ap dung (DB: %s..., manifest: %s...)" % (lich_su[seq][1][:8], sha[:8]))
                return False, ket
            ghi(seq, sid, "BO QUA", "da ap dung")
            continue
        if not os.path.exists(p):
            ghi(seq, sid, "LOI", "thieu file " + b["path"])
            return False, ket
        if sha256_file(p) != sha:
            ghi(seq, sid, "TU CHOI", "file khong khop checksum trong manifest")
            return False, ket
        dau = BANG_DA_CO.get(sid)
        co_san = False
        if dau:
            kt = psql(db, None, "-tAc", "select to_regclass('%s') is not null" % dau)
            co_san = kt.returncode == 0 and kt.stdout.decode().strip() == "t"
        if co_san:
            ghi_chu_them = "(bang da co tu db:bootstrap, chi ghi lich su)"
        else:
            ghi_chu_them = ""
            with open(p, "rb") as fh:
                nd = fh.read()
            r = psql(db, nd, "-v", "ON_ERROR_STOP=1", "-q")
            if r.returncode != 0:
                ghi(seq, sid, "LOI", loi(r).replace("\n", " | "))
                return False, ket
        r = psql(db, None, "-v", "ON_ERROR_STOP=1", "-q", "-c",
                 "insert into public.release_apply_history(seq, step_id, sha256) values (%d, '%s', '%s')" % (seq, sid, sha))
        if r.returncode != 0:
            ghi(seq, sid, "LOI", "khong ghi duoc lich su: " + loi(r))
            return False, ket
        ghi(seq, sid, "DA AP", ghi_chu_them)
    return True, ket


def cho_postgres():
    for _ in range(60):
        if psql("postgres", None, "-tAc", "select 1").returncode == 0:
            return True
        time.sleep(1)
    return False


def tao_db_moi():
    psql("postgres", None, "-c", "drop database if exists %s with (force)" % DB)
    return psql("postgres", None, "-v", "ON_ERROR_STOP=1", "-c", "create database %s" % DB).returncode == 0


def tu_kiem_tra():
    m = doc_manifest() if os.path.exists(MANIFEST) else tao_manifest()
    tong = len(m["steps"])
    ket = []   # (ten, dung, ghi_chu)

    def chk(ten, dung, gc=""):
        ket.append((ten, dung, gc))
        print(("PASS " if dung else "FAIL ") + ten + ("  -> " + gc if gc and not dung else ""))
    if che_do["kieu"] == "tam":
        subprocess.run(["docker", "rm", "-f", TAM], capture_output=True)
        r = subprocess.run(["docker", "run", "-d", "--name", TAM, "-e", "POSTGRES_USER=dt13", "-e",
                            "POSTGRES_PASSWORD=change_me", "-e", "POSTGRES_DB=postgres", "postgres:16"], capture_output=True)
        if r.returncode != 0:
            print("Khong bat duoc container tam:", r.stderr.decode("utf-8", "replace"))
            return 1
    try:
        if not cho_postgres():
            print("Postgres tam khong len.")
            return 1
        chk("manifest khop file tren dia", not kiem_tra_file(m), "; ".join(kiem_tra_file(m)[:3]))

        print("\n--- K1: DB sach, ap tat ca %d buoc ---" % tong)
        tao_db_moi()
        ok, kq = ap_dung(m, in_ra=False)
        da_ap = [k for k in kq if k[2] == "DA AP"]
        chk("K1 DB sach: ap du %d/%d buoc" % (len(da_ap), tong), ok and len(da_ap) == tong,
            "; ".join("%03d %s %s" % (k[0], k[1], k[3]) for k in kq if k[2] in ("LOI", "TU CHOI"))[:300])
        ls, _ = da_ap_dung(DB)
        chk("K1 lich su ghi du %d dong, dung checksum" % tong,
            ls is not None and len(ls) == tong and all(ls[b["seq"]][1] == b["sha256"] for b in m["steps"] if b["seq"] in ls))

        print("\n--- K2: chay lai lan 2 ---")
        ok, kq = ap_dung(m, in_ra=False)
        chk("K2 chay lai: bo qua het, khong ap lai", ok and all(k[2] == "BO QUA" for k in kq) and len(kq) == tong,
            "%d buoc khong phai BO QUA" % len([k for k in kq if k[2] != "BO QUA"]))

        print("\n--- K3: manifest bi sua checksum 1 buoc da ap dung ---")
        m2 = json.loads(json.dumps(m))
        muc = m2["steps"][min(9, tong - 1)]
        muc["sha256"] = "0" * 64
        ok, kq = ap_dung(m2, in_ra=False)
        chk("K3 phat hien checksum doi, TU CHOI (buoc %03d)" % muc["seq"], (not ok) and any(k[2] == "TU CHOI" for k in kq))

        print("\n--- K4: DB cu (ban phat hanh cu den buoc 015), nang cap len ban moi ---")
        tao_db_moi()
        ok, kq = ap_dung(m, den="015", in_ra=False)
        so_cu = len([k for k in kq if k[2] == "DA AP"])
        chk("K4 dung DB cu den 015 (%d buoc)" % so_cu, ok and so_cu > 0, "")
        ok, kq = ap_dung(m, in_ra=False)
        bo_qua = len([k for k in kq if k[2] == "BO QUA"])
        da_moi = len([k for k in kq if k[2] == "DA AP"])
        chk("K4 nang cap: bo qua %d buoc cu, ap them %d buoc moi" % (bo_qua, da_moi),
            ok and bo_qua == so_cu and bo_qua + da_moi == tong)

        print("\n--- K5: file thuc te bi sua so voi manifest (truoc khi ap) ---")
        tao_db_moi()
        m3 = json.loads(json.dumps(m))
        m3["steps"][2]["sha256"] = "f" * 64
        ok, kq = ap_dung(m3, in_ra=False)
        chk("K5 file khong khop manifest -> dung tai buoc %03d, khong ap tiep" % m3["steps"][2]["seq"],
            (not ok) and kq and kq[-1][2] == "TU CHOI" and kq[-1][0] == m3["steps"][2]["seq"])
    finally:
        if che_do["kieu"] == "tam":
            subprocess.run(["docker", "rm", "-f", TAM], capture_output=True)
    sai = [k for k in ket if not k[1]]
    print("\nTONG KET: %d/%d PASS" % (len(ket) - len(sai), len(ket)))
    return 1 if sai else 0


def main():
    lenh = sys.argv[1] if len(sys.argv) > 1 else ""
    if os.environ.get("RELEASE_PSQL"):
        che_do["kieu"] = "local"
    if lenh == "generate":
        m = tao_manifest()
        with open(MANIFEST, "w", encoding="utf-8", newline="\n") as f:
            json.dump(m, f, ensure_ascii=False, indent=2)
            f.write("\n")
        print("Da ghi %s: %d buoc" % (os.path.relpath(MANIFEST, GOC), len(m["steps"])))
        return 0
    if lenh == "verify":
        if not os.path.exists(MANIFEST):
            print("Chua co infra/release-manifest.json (chay generate truoc).")
            return 1
        m = doc_manifest()
        vd = kiem_tra_file(m)
        for v in vd:
            print("  " + v)
        print("Manifest %d buoc: %s" % (len(m["steps"]), "KHOP" if not vd else "%d VAN DE" % len(vd)))
        return 1 if vd else 0
    if lenh == "apply":
        m = doc_manifest()
        if not cho_postgres():
            print("Khong noi duoc postgres (docker compose up -d postgres).")
            return 1
        ok, _ = ap_dung(m)
        print("KET QUA:", "THANH CONG" if ok else "DUNG VI LOI")
        return 0 if ok else 1
    if lenh == "status":
        ls, e = da_ap_dung(DB)
        if ls is None:
            print("Chua co lich su (hoac khong noi duoc DB):", e)
            return 1
        for seq in sorted(ls):
            print("  %03d %s %s..." % (seq, ls[seq][0], ls[seq][1][:12]))
        print("%d buoc da ap dung" % len(ls))
        return 0
    if lenh == "self-test":
        if not os.environ.get("RELEASE_PSQL"):
            che_do["kieu"] = "tam"
        return tu_kiem_tra()
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
