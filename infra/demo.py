#!/usr/bin/env python3
# Moi truong demo chung DT13: Postgres + mock (Docker), backend, AI (tuy chon).
# Dung (chay tu thu muc goc repo):
#   python infra/demo.py up [--ai] [--dry-run]
#   python infra/demo.py status
#   python infra/demo.py down [--xoa-du-lieu]
import argparse
import os
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

GOC = Path(__file__).resolve().parents[1]
LA_WIN = os.name == "nt"
DB_NAME = "taxbook_sales_test"
DB_URL = "postgres://dt13:change_me@127.0.0.1:5432/" + DB_NAME
NPM = "npm.cmd" if LA_WIN else "npm"
CONG = [("postgres", 5432), ("mock (Prism)", 4010), ("backend", 3000), ("ai", 8000)]
DRY = False


def in_lenh(cmd):
    print("  > " + " ".join(str(c) for c in cmd))


def chay(cmd, cwd=None, env=None, lay_ket_qua=False):
    in_lenh(cmd)
    if DRY:
        return 0, ""
    try:
        kq = subprocess.run([str(c) for c in cmd], cwd=str(cwd or GOC), env=env, capture_output=lay_ket_qua, text=True)
    except FileNotFoundError:
        print("  ! Khong tim thay lenh: " + str(cmd[0]))
        return 127, ""
    return kq.returncode, (kq.stdout or "").strip() if lay_ket_qua else ""


def cong_mo(port):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=1):
            return True
    except OSError:
        return False


def cho_cong(port, giay):
    if DRY:
        return True
    han = time.time() + giay
    while time.time() < han:
        if cong_mo(port):
            return True
        time.sleep(2)
    return False


def mo_cua_so(cmd, cwd, env):
    in_lenh(cmd)
    if DRY:
        return
    cmd = [str(c) for c in cmd]
    if LA_WIN:
        subprocess.Popen(["cmd", "/k"] + cmd, cwd=str(cwd), env=env, creationflags=subprocess.CREATE_NEW_CONSOLE)
    else:
        log = open(str(GOC / (Path(cmd[-1]).name + ".log")), "w")
        subprocess.Popen(cmd, cwd=str(cwd), env=env, stdout=log, stderr=subprocess.STDOUT)


def bao_loi(msg):
    print("\nLOI: " + msg)
    sys.exit(1)


def bat_database():
    print("\n[1/4] Docker: bat postgres")
    ma, _ = chay(["docker", "info"], lay_ket_qua=True)
    if ma != 0:
        bao_loi("Docker chua chay. Mo Docker Desktop, doi chu 'Engine running' roi chay lai.")
    ma, _ = chay(["docker", "compose", "up", "-d", "postgres"])
    if ma != 0:
        bao_loi("Khong bat duoc postgres (xem thong bao o tren).")
    print("  Bat mock API (Prism), neu loi thi bo qua:")
    ma, _ = chay(["docker", "compose", "up", "-d", "mock"])
    if ma != 0:
        print("  ! Mock chua bat duoc (co the thieu mang de tai image). Backend va test van chay duoc.")
    if not cho_cong(5432, 90):
        bao_loi("Postgres chua mo cong 5432 sau 90 giay.")
    print("  Postgres san sang.")


def chuan_bi_database():
    print("\n[2/4] Database " + DB_NAME)
    psql = ["docker", "compose", "exec", "-T", "postgres", "psql", "-U", "dt13"]
    _, co = chay(psql + ["-d", "dt13", "-tAc", "SELECT 1 FROM pg_database WHERE datname='" + DB_NAME + "'"], lay_ket_qua=True)
    if not DRY and co != "1":
        print("  Chua co database, tao moi.")
        ma, _ = chay(psql + ["-d", "dt13", "-c", "CREATE DATABASE " + DB_NAME])
        if ma != 0:
            bao_loi("Khong tao duoc database " + DB_NAME)
    _, so_bang = chay(psql + ["-d", DB_NAME, "-tAc", "SELECT count(*) FROM information_schema.tables WHERE table_schema='public'"], lay_ket_qua=True)
    _, co_ls = chay(psql + ["-d", DB_NAME, "-tAc", "SELECT to_regclass('public.sales_migration_history') IS NOT NULL"], lay_ket_qua=True)
    da_co_bang = (not DRY) and so_bang.isdigit() and int(so_bang) > 0
    if da_co_bang and co_ls != "t":
        bao_loi("Database " + DB_NAME + " da co " + so_bang + " bang nhung chua co lich su migration (sales_migration_history). "
                "KHONG tu dong xoa hay khoi tao lai. Neu day la DB demo bo duoc: python infra/demo.py down --xoa-du-lieu roi chay up lai. "
                "Neu co du lieu can giu: sao luu, doi chieu schema va thu tren ban sao truoc (xem infra/STAGE2_POSTGRES16.md).")
    backend = GOC / "backend"
    if not (backend / "node_modules").exists():
        print("  Cai thu vien backend (npm ci), lan dau mat vai phut:")
        ma, _ = chay([NPM, "ci"], cwd=backend)
        if ma != 0:
            bao_loi("npm ci that bai.")
    env = dict(os.environ, DATABASE_URL=DB_URL)
    print("  Chay migration chung (npm run db:migrate:sales, co checksum va lich su):")
    ma, _ = chay([NPM, "run", "db:migrate:sales"], cwd=backend, env=env)
    if ma != 0:
        bao_loi("db:migrate:sales that bai (xem thong bao o tren). Khong tu dong sua hay xoa database.")


def bat_backend():
    print("\n[3/4] Backend (cong 3000)")
    if cong_mo(3000) and not DRY:
        print("  Backend da chay san, bo qua.")
        return
    env = dict(os.environ, DATABASE_URL=DB_URL, INVOICE_MOCK_MODE="SUCCESS")
    mo_cua_so([NPM, "start"], GOC / "backend", env)
    print("  Dang doi backend len (toi da 150 giay, lan dau co the lau vi phai bien dich)...")
    if not cho_cong(3000, 150):
        print("  ! Backend chua mo cong 3000. Xem cua so backend vua hien ra de biet loi.")
    else:
        print("  Backend san sang.")


def co_fastapi(py):
    if py is None or not Path(str(py)).exists():
        return False
    ma = subprocess.run([str(py), "-c", "import fastapi, uvicorn"], capture_output=True).returncode
    return ma == 0


def python_venv_ai():
    for rel in ("Scripts/python.exe", "bin/python3", "bin/python", "bin/python.exe"):
        p = GOC / "ai" / ".venv" / rel
        if p.exists():
            return p
    return None


def bat_ai():
    print("\n[4/4] AI (cong 8000)")
    if cong_mo(8000) and not DRY:
        print("  AI da chay san, bo qua.")
        return
    ai = GOC / "ai"
    if not (ai / ".env").exists() and (ai / ".env.example").exists() and not DRY:
        shutil.copyfile(str(ai / ".env.example"), str(ai / ".env"))
        print("  Da tao ai/.env tu .env.example (khong commit file nay).")
    py = None
    if not DRY:
        for ung_vien in (python_venv_ai(), Path(sys.executable)):
            if co_fastapi(ung_vien):
                py = ung_vien
                break
        if py is None:
            print("  Chua co moi truong AI. Thu tao ai/.venv va cai thu vien (mat vai phut):")
            goc_py = ["py", "-3"] if shutil.which("py") else [sys.executable]
            chay(goc_py + ["-m", "venv", ai / ".venv"])
            moi = python_venv_ai()
            if moi is not None:
                chay([moi, "-m", "pip", "install", "-r", ai / "requirements.txt"])
                if co_fastapi(moi):
                    py = moi
        if py is None:
            print("  ! Khong dung duoc AI tren may nay (Python hien tai khong cai duoc fastapi/uvicorn).")
            print("    Cach xu ly: cai Python ban chinh thuc tu python.org roi chay lai, hoac bo qua AI.")
            return
    else:
        py = "<python-co-fastapi>"
    env = dict(os.environ, AI_DATA_SOURCE="mock", AI_TODAY="2026-11-13")
    mo_cua_so([py, "-m", "uvicorn", "app.main:app", "--port", "8000"], ai, env)
    if cho_cong(8000, 60):
        print("  AI san sang (du lieu mock). Doc hoa don (OCR) can cai them Tesseract, xem ai/README.md.")
    else:
        print("  ! AI chua mo cong 8000. Xem cua so AI vua hien ra.")


def tom_tat():
    print("\n=== TRANG THAI ===")
    for ten, port in CONG:
        print("  %-14s cong %-5d %s" % (ten, port, "DANG CHAY" if cong_mo(port) else "chua chay"))


def cmd_up(args):
    bat_database()
    chuan_bi_database()
    bat_backend()
    if args.ai:
        bat_ai()
    else:
        print("\n[4/4] AI: bo qua (them --ai neu can).")
    tom_tat()
    print("\nLay token demo (song 15 phut), dan dong nay vao PowerShell o thu muc goc repo:")
    print("  cd backend; $env:BACKEND_TOKEN = (npm.cmd run token:demo --silent -- ho-a); "
          "$env:BACKEND_TOKEN_B = (npm.cmd run token:demo --silent -- ho-b); cd ..")
    print("Tat het khi xong: python infra/demo.py down")


def dung_cong(port):
    if not LA_WIN:
        print("  (chi tu dong tat cua so tren Windows; hay tu dong cua so cong %d)" % port)
        return
    out = subprocess.run(["netstat", "-ano", "-p", "tcp"], capture_output=True, text=True).stdout
    pids = set()
    for dong in out.splitlines():
        p = dong.split()
        if len(p) >= 5 and p[3] == "LISTENING" and p[1].endswith(":%d" % port):
            pids.add(p[4])
    for pid in pids:
        print("  Tat tien trinh %s dang nghe cong %d" % (pid, port))
        subprocess.run(["taskkill", "/PID", pid, "/T", "/F"], capture_output=True)


def cmd_down(args):
    print("Tat backend va AI:")
    for port in (3000, 8000):
        dung_cong(port)
    lenh = ["docker", "compose", "down"] + (["-v"] if args.xoa_du_lieu else [])
    chay(lenh)
    tom_tat()


def main():
    global DRY
    ap = argparse.ArgumentParser(description="Moi truong demo chung DT13")
    sub = ap.add_subparsers(dest="lenh", required=True)
    up = sub.add_parser("up", help="bat moi truong")
    up.add_argument("--ai", action="store_true", help="bat them dich vu AI")
    up.add_argument("--dry-run", action="store_true", help="chi in cac lenh, khong chay")
    sub.add_parser("status", help="xem cong nao dang chay")
    dn = sub.add_parser("down", help="tat moi truong")
    dn.add_argument("--xoa-du-lieu", action="store_true", help="xoa luon du lieu database")
    args = ap.parse_args()
    if getattr(args, "dry_run", False):
        DRY = True
    if args.lenh == "up":
        cmd_up(args)
    elif args.lenh == "status":
        tom_tat()
    else:
        cmd_down(args)


if __name__ == "__main__":
    main()
