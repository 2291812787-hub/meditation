#!/usr/bin/env python3
"""生成 watchOS App 图标集（AppIconWatch）。

关键：watchOS 的 asset catalog 只需要**一个** universal 的 1024x1024 图，
Xcode（actool）会自动裁切成所有尺寸（24/27.5/29/40/.../234，含 @2x/@3x）。
之前我手写了 24 个 role/subtype 项，actool 报 "13 unassigned children"，
而且仍然判定「缺 24x24@2x」——因为手写项和它的期望表对不上。

正确做法（Xcode 15+ / watchOS 10+ 模板）：
    AppIcon.appiconset/Contents.json =
      { "images": [ { "filename": "icon_1024.png", "idiom": "universal",
                      "platform": "watchos", "size": "1024x1024" } ],
        "info": { "author": "xcode", "version": 1 } }
actool 会生成 AppIcon24x24@2x.png 等派生文件并写进 Info.plist。
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Resources", "Assets.xcassets")


def write_set(folder, icon_path, name="icon_1024.png", platform=None):
    d = os.path.join(OUT, folder)
    os.makedirs(d, exist_ok=True)
    # 只保留一张图 + 清单
    for f in os.listdir(d):
        os.remove(os.path.join(d, f))
    with open(icon_path, "rb") as f:
        data = f.read()
    with open(os.path.join(d, name), "wb") as f:
        f.write(data)

    entry = {"filename": name, "idiom": "universal", "size": "1024x1024"}
    if platform:
        entry["platform"] = platform
    contents = {"images": [entry], "info": {"author": "xcode", "version": 1}}
    with open(os.path.join(d, "Contents.json"), "w") as f:
        json.dump(contents, f, ensure_ascii=False, indent=2)
    print(folder, "->", len(contents["images"]), "项")


if __name__ == "__main__":
    src = os.path.join(OUT, "AppIcon.appiconset", "icon_1024.png")
    write_set("AppIconWatchet.appiconset", src, platform="watchos")