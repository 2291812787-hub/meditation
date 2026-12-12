#!/usr/bin/env python3
"""给 GitHub 仓库配 Actions secrets（libsodium sealed box）。

用法: set_secrets.py <owner/repo> <KEY=valuefile> ...
本机 secrets 只在这里读，不打印内容。
"""
import sys, json, base64, os
from urllib.request import Request, urlopen
from nacl import encoding, public

TOKEN = open("/var/minis/shared/keys/gh_token").read().strip()
API = "https://api.github.com"


def get(url):
    r = Request(url, headers={"Authorization": f"Bearer {TOKEN}",
                              "Accept": "application/vnd.github+json"})
    with urlopen(r, timeout=30) as resp:
        return json.loads(resp.read())


def put(url, payload):
    r = Request(url, data=json.dumps(payload).encode(), method="PUT",
                headers={"Authorization": f"Bearer {TOKEN}",
                         "Accept": "application/vnd.github+json",
                         "Content-Type": "application/json"})
    with urlopen(r, timeout=30) as resp:
        return resp.status


def encrypt(pub_key_b64: str, value: bytes) -> str:
    pk = public.PublicKey(pub_key_b64.encode(), encoding.Base64Encoder())
    box = public.SealedBox(pk)
    return base64.b64encode(box.encrypt(value)).decode()


if __name__ == "__main__":
    repo = sys.argv[1]
    pk = get(f"{API}/repos/{repo}/actions/secrets/public-key")
    for arg in sys.argv[2:]:
        name, path = arg.split("=", 1)
        raw = open(path, "rb").read()
        if path.endswith(".b64") or path.endswith(".b64.txt"):
            # 这两类已经是 base64 文本，不再二次编码
            pass
        enc = encrypt(pk["key"], raw)
        st = put(f"{API}/repos/{repo}/actions/secrets/{name}",
                 {"encrypted_value": enc, "key_id": pk["key_id"]})
        print(f"{name}: HTTP {st} ({len(raw)} bytes)")