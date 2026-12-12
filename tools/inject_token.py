#!/usr/bin/env python3
"""把口令写进 project.yml 的两个 target 的 info.properties。

为什么不能直接改 Info.plist：
  XcodeGen 的 `info.path + properties` 会在 generate 时**重写**整个 plist，
  所以任何在 generate 之前用 PlistBuddy 塞进去的键都会被抹掉。
  唯一可靠的方式是让口令成为 properties 的一部分。

用法：inject_token.py <token>    （token 从环境变量 MED_TOKEN 读）
"""
import os
import re
import sys

TOKEN = os.environ.get("MED_TOKEN", "").strip()
if not TOKEN:
    print("::error::MED_TOKEN 为空", file=sys.stderr)
    sys.exit(1)

PROJECT = "project.yml"
src = open(PROJECT, encoding="utf-8").read()

# 先清掉上一次可能残留的行
src = re.sub(r"\n\s*MeditationToken:.*", "", src)

# 在每个 CFBundleIconName 之后插入（两个 target 各一处）
inserted = 0
lines = src.split("\n")
out = []
for line in lines:
    out.append(line)
    if "CFBundleIconName: AppIcon" in line:
        indent = line[: len(line) - len(line.lstrip())]
        out.append(f"{indent}MeditationToken: {TOKEN}")
        inserted += 1

if inserted != 2:
    print(f"::error::期望插入 2 处，实际 {inserted}", file=sys.stderr)
    sys.exit(1)

open(PROJECT, "w", encoding="utf-8").write("\n".join(out))
print(f"已写入 project.yml（{inserted} 处，令牌 {len(TOKEN)} 字符）")