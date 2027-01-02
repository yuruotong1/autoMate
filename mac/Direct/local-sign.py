"""Sign this Mac's development build with one non-exportable Keychain identity."""
import os
import re
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

NAME = "Tongmu SkyCUA Local Development"
SUPPORT = Path.home() / "Library/Application Support/SkyCUA"
PIN = SUPPORT / "tongmu-signing-id"
BUNDLE = "local.tongmu.skycua.direct"
os.umask(0o077)


def identities():
    listing = subprocess.check_output(["/usr/bin/security", "find-identity", "-p", "codesigning"], text=True)
    return set(re.findall(r'([A-Fa-f0-9]{40}) "' + re.escape(NAME) + r'"', listing))


def create():
    if identities() or PIN.exists():
        raise SystemExit("已有桐木签名，请勿重复创建")
    SUPPORT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=SUPPORT) as temp:
        folder = Path(temp)
        conf, key, cert, p12 = [str(folder / n) for n in ("config.cnf","key.pem","cert.pem","import.p12")]
        Path(conf).write_text(f"""[req]
distinguished_name=dn
prompt=no
x509_extensions=purpose
[dn]
CN={NAME}
[purpose]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
subjectKeyIdentifier=hash
""")
        password = secrets.token_hex(32)
        subprocess.run(["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:3072", "-sha256",
                        "-days", "3650", "-nodes", "-config", conf, "-keyout", key, "-out", cert],
                       check=True, stderr=subprocess.DEVNULL)
        subprocess.run(["/usr/bin/openssl","pkcs12","-export","-inkey",key,"-in",cert,
                        "-out",p12,"-passout","env:TONGMU_P12"],
                       env={"TONGMU_P12": password}, check=True)
        login = subprocess.check_output(["/usr/bin/security", "default-keychain", "-d", "user"],
                                        text=True).strip().strip('"')
        if not login or not Path(login).is_file():
            raise SystemExit("找不到本机登录钥匙串")
        # Import only the new identity. Do not modify trust settings or existing keys.
        if subprocess.call(["/usr/bin/security", "import", p12, "-P", password, "-x",
                            "-T", "/usr/bin/codesign", "-k", login]):
            raise SystemExit("无法导入本机开发签名")
    ids = identities()
    if len(ids) != 1:
        raise SystemExit("找不到唯一的桐木本机开发签名")
    with PIN.open("x") as dest:
        dest.write(ids.pop() + "\n")


def sign(app):
    if not PIN.is_file():
        raise SystemExit("需先准备本机开发签名。首次构建请运行 python3 mac/Direct/local-sign.py --create")
    fingerprint = PIN.read_text().strip()
    if fingerprint not in identities():
        raise SystemExit("原桐木签名不可用，已中止打包以免丢失授权")
    subprocess.run(["/usr/bin/codesign", "--force", "--timestamp=none", "-s", fingerprint, app], check=True)
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "-R",
                    f'=identifier "{BUNDLE}" and certificate leaf = H"{fingerprint}"', app], check=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--create"]:
        create()
    elif len(sys.argv) == 2:
        sign(sys.argv[1])
    else:
        raise SystemExit("usage: local-sign.py --create | App.app")
