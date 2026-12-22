# Quet bi mat don gian: tim mat khau, token, khoa ro ri trong cac file Git dang theo doi.
# Chay: python tests/security/quet_bi_mat.py   (tu thu muc goc du an)
# Thoat 0 = sach, 1 = co canh bao.
import re
import subprocess
import sys

QUY_TAC = [
    ("Khoa rieng tu (private key)", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("Khoa AWS", re.compile(r"AKIA[0-9A-Z]{16}")),
    ("Token GitHub", re.compile(r"gh[pousr]_[A-Za-z0-9]{30,}")),
    ("Khoa API dang sk-", re.compile(r"sk-[A-Za-z0-9_-]{20,}")),
    ("JWT that", re.compile(r"eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}")),
    ("Mat khau/secret gan cung", re.compile(
        r"(?i)((?<![a-z0-9_-])(?:password|passwd|secret|api[_-]?key|token)|\bPGPASSWORD)\s*[:=]\s*['\"]?([^\s'\"#]{6,})")),
]
# Gia tri mau/demo duoc phep (chi dung local)
CHO_PHEP = ("change_me", "replace-with", "your_", "example", "xxxx", "<", "${", "$(", "test", "demo", "process.env", "ci-only", "fake-", "dev-token", "do-not-display", "abc123")
BO_QUA_DUOI = (".png", ".jpg", ".jpeg", ".gif", ".pdf", ".xlsx", ".lock", ".svg", ".ico", "package-lock.json")


def doc_file(ten):
    try:
        with open(ten, encoding="utf-8") as f:
            return f.read()
    except (UnicodeDecodeError, OSError):
        return ""


def scan_line(dong, filename=""):
    findings = []
    for nhan, mau in QUY_TAC:
        m = mau.search(dong)
        if not m:
            continue
        if filename.endswith(".dart") and m.lastindex and not re.search(r"['\"]", dong[m.end(1):m.start(m.lastindex)]):
            continue  # Dart named argument whose value is a variable
        gia_tri = (m.group(m.lastindex) if m.lastindex else m.group(0)).rstrip(";")
        if m.lastindex and len(gia_tri) < 6:
            continue
        if gia_tri.lower() == "read-savedsecret":
            continue  # PowerShell variable indirection to the DPAPI-protected secret
        if any(c in gia_tri for c in "(/?[=$") and m.lastindex:
            continue  # code expression, not a hardcoded value
        if any(c in dong.lower() for c in CHO_PHEP) or any(c in gia_tri.lower() for c in CHO_PHEP):
            continue
        findings.append(nhan)
    return findings


def main():
    ds = subprocess.run(["git", "ls-files"], capture_output=True, text=True, check=True).stdout.splitlines()
    canh_bao = []
    for ten in ds:
        if ten.endswith(BO_QUA_DUOI):
            continue
        base = ten.split("/")[-1]
        if base == ".env" or (base.startswith(".env.") and base != ".env.example"):
            canh_bao.append((ten, 0, "File .env that dang bi Git theo doi"))
        for so, dong in enumerate(doc_file(ten).splitlines(), 1):
            for nhan in scan_line(dong, ten):
                canh_bao.append((ten, so, nhan))
    for ten, so, nhan in canh_bao:
        print("CANH BAO  %s:%d  %s" % (ten, so, nhan))
    print("Da quet %d file, %d canh bao" % (len(ds), len(canh_bao)))
    return 1 if canh_bao else 0


if __name__ == "__main__":
    sys.exit(main())
