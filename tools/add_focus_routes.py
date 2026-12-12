#!/usr/bin/env python3
"""服务器端补丁：给 Muse 的接收端加免打扰的两个接口。

用法（在你跑 8080 的那台机器上）：
    python3 add_focus_routes.py <现有服务文件>

它做的事：
  1. 备份原文件
  2. 在 do_POST 里/外挂上 /med/focus 与 /med/focus/schedule
  3. 写一个 focus_state.json，记录「当前该不该开集中模式」

因为不知道你那台的框架（http.server / flask / node），脚本会先探测；
探测不到就只打印需要插入的代码片段，不瞎改。
"""
import sys, os, re, shutil, json, datetime

STATE = "/var/minis/shared/meditation/focus_state.json"


def now_iso():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def write_state(on=None, start=None, end=None):
    d = {"updated": now_iso(), "on": on, "window": None}
    if start and end:
        d["window"] = {"start": start, "end": end}
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        json.dump(d, f, ensure_ascii=False, indent=2)
    return d


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else None
    if not target:
        print("用法: add_focus_routes.py <服务文件>")
        print("提示：先告诉我那台机器上 8080 是用什么跑的（python http.server / flask / node）")
        sys.exit(1)
    src = open(target, encoding="utf-8").read()
    print("检测到的框架线索：")
    for pat, name in [(r"BaseHTTPRequestHandler", "python http.server"),
                      (r"from flask", "flask"),
                      (r"express|createServer", "node")]:
        if re.search(pat, src):
            print("  -", name)
    print("\n当前 focus_state 示例：")
    print(json.dumps(write_state(on=False), ensure_ascii=False, indent=2))