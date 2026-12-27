"""Ap migrations backend va tao cau hinh ke toan cho DB demo (chay sau `demo.py up`).

Dung: python infra/ap_migrations.py
An toan khi chay lai: neu DB da co bang sales_accounting_config thi bo qua migrations.
Chi dung cho DB demo/local, khong dung cho moi truong that.
"""
import glob
import os
import subprocess
import sys

GOC = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB = "taxbook_sales_test"
PSQL = ["docker", "compose", "exec", "-T", "postgres", "psql", "-U", "dt13", "-d", DB]


def psql(du_lieu=None, *them):
    return subprocess.run(PSQL + list(them), cwd=GOC, input=du_lieu,
                          capture_output=True)


def main():
    kt = psql(None, "-tAc", "select to_regclass('public.sales_accounting_config') is not null")
    if kt.returncode != 0:
        print("Khong noi duoc postgres (da chay `python infra/demo.py up` chua?):")
        print(kt.stderr.decode("utf-8", "replace"))
        return 1
    if kt.stdout.decode().strip() == "t":
        print("DB da co bang du lieu ban hang, bo qua migrations.")
    else:
        files = sorted(glob.glob(os.path.join(GOC, "backend", "migrations", "0*.sql")))
        if not files:
            print("Khong thay backend/migrations/0*.sql")
            return 1
        for f in files:
            with open(f, "rb") as fh:
                r = psql(fh.read(), "-v", "ON_ERROR_STOP=1", "-q")
            if r.returncode != 0:
                print("LOI migration", os.path.basename(f))
                print(r.stderr.decode("utf-8", "replace"))
                return 1
            print("OK", os.path.basename(f))
    sql = ("insert into public.sales_accounting_config(household_id, sector_code, time_zone, configured_at) "
           "values ('ho-a','GOODS_DISTRIBUTION','Asia/Ho_Chi_Minh', now()),"
           "('ho-b','SERVICE','Asia/Ho_Chi_Minh', now()) on conflict (household_id) do nothing")
    r = psql(None, "-v", "ON_ERROR_STOP=1", "-q", "-c", sql)
    if r.returncode != 0:
        print("LOI tao cau hinh ke toan:")
        print(r.stderr.decode("utf-8", "replace"))
        return 1
    print("Cau hinh ke toan ho-a, ho-b: san sang.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
