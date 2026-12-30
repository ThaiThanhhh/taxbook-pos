# Bo kiem runner migration chung (backend/scripts/sales-migrations.cjs), K0..K9.
# Chay tren Postgres 16 TAM (container qa-mig-pg, khong volume, khong cong ra ngoai). KHONG dung vao DB/volume that cua nhom.
# Cach dung: python infra/test_migration_runner.py <thu-muc-repo>
import json
import os
import re
import subprocess
import sys
import time

REPO = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.getcwd())
BACKEND = os.path.join(REPO, "backend")
PG, ND = "qa-mig-pg", "qa-mig-node"
URL = "postgresql://dt13:ci-only-password@127.0.0.1:5432/taxbook_sales_test"
KET = []


def sh(args, timeout=300):
    r = subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
    return r.returncode, (r.stdout or "") + (r.stderr or "")


def chay_runner(*tham_so, co_db=True):
    a = ["docker", "exec", "-w", "/work"]
    if co_db:
        a += ["-e", "DATABASE_URL=" + URL]
    return sh(a + [ND, "node", "scripts/sales-migrations.cjs"] + list(tham_so))


def sql(q):
    rc, out = sh(["docker", "exec", PG, "psql", "-U", "dt13", "-d", "taxbook_sales_test", "-At", "-c", q])
    return out.strip()


def lam_lai_db():
    rc, out = sh(["docker", "exec", PG, "psql", "-U", "dt13", "-d", "postgres", "-v", "ON_ERROR_STOP=1",
                  "-c", "DROP DATABASE IF EXISTS taxbook_sales_test WITH (FORCE)", "-c", "CREATE DATABASE taxbook_sales_test"])
    if rc != 0:
        raise SystemExit("Khong tao lai duoc DB: " + out)


def lam_lai_work():
    cmd = ("rm -rf /work/scripts /work/migrations /work/src && mkdir -p /work/src/modules && "
           "cp -r /src/scripts /src/migrations /src/package.json /work/ && "
           "cp -r /src/src/modules/ledger /src/src/modules/tax /work/src/modules/")
    rc, out = sh(["docker", "exec", ND, "sh", "-c", cmd])
    if rc != 0:
        raise SystemExit("Khong chep ma nguon vao /work: " + out)


def doi_crlf(duong_dan):
    js = ("const fs=require('fs');for(const f of process.argv.slice(1)){const p='/work/'+f;"
          "const t=fs.readFileSync(p,'utf8').replace(/\\r\\n/g,'\\n');fs.writeFileSync(p,t.replace(/\\n/g,'\\r\\n'));}")
    return sh(["docker", "exec", ND, "node", "-e", js] + list(duong_dan))


def kiem(ten, dieu_kien, chi_tiet=""):
    KET.append((ten, bool(dieu_kien)))
    print(("PASS  " if dieu_kien else "FAIL  ") + ten + ((" -> " + chi_tiet) if (chi_tiet and not dieu_kien) else ""))


def dem(mau, out):
    return len(re.findall(mau, out, re.M))


def main():
    sh(["docker", "rm", "-f", PG, ND])
    manifest = json.load(open(os.path.join(BACKEND, "migrations", "sales-migration-manifest.json"), encoding="utf-8"))
    buoc = manifest["steps"]
    n = len(buoc)
    print("Dung Postgres 16 tam (khong dung DB that)...")
    rc, out = sh(["docker", "run", "-d", "--name", PG, "-e", "POSTGRES_USER=dt13", "-e", "POSTGRES_PASSWORD=ci-only-password",
                  "-e", "POSTGRES_DB=taxbook_sales_test", "postgres:16"])
    if rc != 0:
        raise SystemExit("Khong chay duoc postgres: " + out)
    for _ in range(60):
        if sh(["docker", "exec", PG, "pg_isready", "-U", "dt13", "-d", "taxbook_sales_test"])[0] == 0:
            break
        time.sleep(2)
    time.sleep(3)
    rc, out = sh(["docker", "run", "-d", "--name", ND, "--network", "container:" + PG, "-v", BACKEND + ":/src:ro", "node:24-slim", "sleep", "3600"])
    if rc != 0:
        raise SystemExit("Khong chay duoc node: " + out)
    rc, out = sh(["docker", "exec", ND, "sh", "-c", "mkdir -p /work /tmp/r && cd /tmp/r && npm init -y >/dev/null && npm i pg --silent && ln -sfn /tmp/r/node_modules /work/node_modules"], timeout=600)
    if rc != 0:
        raise SystemExit("Khong cai duoc pg trong container: " + out)

    lam_lai_work()
    rc, out = chay_runner("--verify-manifest", co_db=False)
    kiem("K0 manifest khop file (khong can DB)", rc == 0 and ("Manifest OK: %d" % n) in out, out[-200:])

    lam_lai_db()
    rc, out = chay_runner()
    kiem("K1 DB sach: ap dung du %d buoc" % n, rc == 0 and dem(r"^Applied \d+/%d " % n, out) == n, out[-300:])
    ls = [l.split("|") for l in sql("select path, sha256 from public.sales_migration_history order by step").splitlines()]
    kiem("K1 lich su DB khop manifest tung buoc", len(ls) == n and all(ls[i][0] == buoc[i]["path"] and ls[i][1].strip() == buoc[i]["sha256"] for i in range(len(ls))))
    print("  info: so bang public = %s ; bang thue = %s" % (sql("select count(*) from pg_tables where schemaname='public'"),
          sql("select string_agg(tablename, ',' order by tablename) from pg_tables where schemaname='public' and tablename like 'tax%'")))

    rc, out = chay_runner()
    kiem("K2 chay lai: khong ap dung lai, kiem du %d buoc" % n, rc == 0 and "Applied" not in out and dem(r"^Verified ", out) == n, out[-300:])

    duong = buoc[9]["path"]
    lam_lai_work()
    sh(["docker", "exec", ND, "sh", "-c", "echo '-- tamper' >> '/work/%s'" % duong])
    rc, out = chay_runner()
    kiem("K3a sua file da ap dung: bi chan o manifest", rc != 0 and "Manifest checksum mismatch" in out, out[-200:])
    chay_runner("--write-manifest", co_db=False)
    rc, out = chay_runner()
    kiem("K3b sua file + sinh lai manifest: van bi chan o lich su DB", rc != 0 and "Checksum mismatch" in out and "Manifest checksum mismatch" not in out, out[-200:])

    lam_lai_work()
    doi_crlf([b["path"] for b in buoc])
    rc, out = chay_runner()
    kiem("K4 file CRLF tren DB da tao bang LF: van khop", rc == 0 and "Applied" not in out and dem(r"^Verified ", out) == n, out[-300:])
    lam_lai_db()
    rc, out = chay_runner()
    kiem("K4b file CRLF tren DB sach: ap dung du %d buoc" % n, rc == 0 and dem(r"^Applied ", out) == n, out[-300:])

    lam_lai_work()
    lam_lai_db()
    rc, out = chay_runner("--through", str(n - 1))
    kiem("K5a nang cap: dung o buoc %d" % (n - 1), rc == 0 and sql("select count(*) from public.sales_migration_history") == str(n - 1), out[-200:])
    rc, out = chay_runner()
    kiem("K5b nang cap len %d: chi ap dung buoc cuoi" % n, rc == 0 and dem(r"^Applied ", out) == 1 and ("Applied %d/%d" % (n, n)) in out and dem(r"^Verified ", out) == n - 1, out[-300:])

    lam_lai_db()
    chay_runner()
    lam_lai_work()
    doi_crlf([b["path"] for b in buoc])
    p3 = buoc[2]["path"]
    rc, h = sh(["docker", "exec", "-w", "/work", ND, "node", "-e",
                "console.log(require('crypto').createHash('sha256').update(require('fs').readFileSync(process.argv[1],'utf8')).digest('hex'))", p3])
    h = h.strip()
    sql("update public.sales_migration_history set sha256='%s' where step=3" % h)
    rc, out = chay_runner()
    kiem("K6 lich su cu ghi checksum goc (CRLF): van chap nhan", rc == 0 and dem(r"^Verified ", out) == n, out[-200:])
    sql("update public.sales_migration_history set sha256=repeat('0',64) where step=3")
    rc, out = chay_runner()
    kiem("K7 checksum lich su sai: bi chan, khong bo qua", rc != 0 and "Checksum mismatch" in out, out[-200:])

    lam_lai_db()
    chay_runner()
    lam_lai_work()
    js = ("const fs=require('fs'),c=require('crypto');for(const f of process.argv.slice(1)){"
          "const t=fs.readFileSync(f,'utf8').replace(/\\r\\n/g,'\\n').replace(/\\n/g,'\\r\\n');"
          "console.log(f+'|'+c.createHash('sha256').update(t).digest('hex'));}")
    rc, h = sh(["docker", "exec", "-w", "/work", ND, "node", "-e", js] + [b["path"] for b in buoc])
    cap = [l.split("|") for l in h.strip().splitlines() if "|" in l]
    for i, (_, hh) in enumerate(cap):
        sql("update public.sales_migration_history set sha256='%s' where step=%d" % (hh.strip(), i + 1))
    rc, out = chay_runner()
    kiem("K8 lich su cu ghi checksum ban CRLF, file nay la LF (Linux): van chap nhan", len(cap) == n and rc == 0 and dem(r"^Verified ", out) == n, out[-200:])
    sql("update public.sales_migration_history set sha256=repeat('f',64) where step=5")
    rc, out = chay_runner()
    kiem("K8b checksum la o buoc 5 van bi chan", rc != 0 and "Checksum mismatch" in out, out[-200:])

    lam_lai_work()
    js9 = ("const r=require('/work/scripts/sales-migrations.cjs'),fs=require('fs');"
           "const src=fs.readFileSync('/work/'+process.argv[1],'utf8');const c=r.acceptedChecksums(src);r.verifyManifest();"
           "console.log('K9='+JSON.stringify([r.isCompatibleChecksum(c.normalized,src),r.isCompatibleChecksum(c.raw,src),"
           "r.isCompatibleChecksum(c.crlf,src),r.isCompatibleChecksum('0'.repeat(64),src)]))")
    rc, out = sh(["docker", "exec", ND, "node", "-e", js9, buoc[0]["path"]])
    kiem("K9 runner export verifyManifest + isCompatibleChecksum cho seed dung lai (chap nhan 3 dang, chan checksum la)",
         rc == 0 and "K9=[true,true,true,false]" in out, out[-300:])

    sh(["docker", "rm", "-f", PG, ND])
    sai = [k for k in KET if not k[1]]
    print("TONG: %d dat, %d sai" % (len(KET) - len(sai), len(sai)))
    return 1 if sai else 0


if __name__ == "__main__":
    sys.exit(main())
