#!/usr/bin/env python3
"""生成「静坐」App 图标 —— 已选定版本 P（第四轮）。

造型：深蓝渐变底 + 实心坐姿剪影（圆头 / 脖 / 宽肩 / 微收腰 / 盘腿展开）
尺寸：iOS 一套 1024 源图；watchOS 按 point 尺寸逐一出 2x PNG。
全部无 alpha（App Store 会拒带透明的图标）。
"""
import json
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "..", "Resources", "Assets.xcassets")
WATCH_PTS = [24, 27.5, 29, 30, 32, 33, 40, 43, 44, 46, 50, 51,
             54, 60, 64, 66, 68, 70, 86, 92, 98, 102, 108, 117, 129, 136, 176, 196, 216]
FG = (0xF4, 0xF7, 0xFD)
BG_TOP = (0x22, 0x2D, 0x52)
BG_BOT = (0x0E, 0x14, 0x2A)


def smooth(points, seg=16):
    """Catmull-Rom 插值，把折点变成平滑曲线。"""
    out = []
    n = len(points)
    for i in range(n - 1):
        p0 = points[i - 1] if i > 0 else points[i]
        p1, p2 = points[i], points[i + 1]
        p3 = points[i + 2] if i + 2 < n else p2
        for j in range(seg):
            t = j / seg
            t2, t3 = t * t, t * t * t
            x = 0.5 * ((2 * p1[0]) + (-p0[0] + p2[0]) * t
                       + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2
                       + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3)
            y = 0.5 * ((2 * p1[1]) + (-p0[1] + p2[1]) * t
                       + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2
                       + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3)
            out.append((x, y))
    out.append(points[-1])
    return out


def render(px=1024, ss=None):
    """以 1000x1000 为设计坐标系渲染到 px。"""
    if ss is None:
        ss = 4 if px >= 512 else 2
    S = px * ss
    im = Image.new("RGB", (S, S))
    d = ImageDraw.Draw(im)
    for y in range(S):
        t = y / S
        d.line([(0, y), (S, y)],
               fill=tuple(int(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOT)))

    u = S / 1000.0
    c = S / 2
    hr, hy = 104, 286
    sh, waist, span, legy = 190, 176, 302, 706

    # 头
    d.ellipse([c - hr * u, (hy - hr) * u, c + hr * u, (hy + hr) * u], fill=FG)
    # 脖
    d.rectangle([c - 38 * u, (hy + hr - 12) * u, c + 38 * u, 448 * u], fill=FG)
    # 一体躯干（肩 → 微收腰 → 盘腿）
    pts = [(c - sh * u, 448 * u),
           (c - waist * u, 580 * u),
           (c - 236 * u, 648 * u),
           (c - span * u, legy * u),
           (c, (legy + 48) * u),
           (c + span * u, legy * u),
           (c + 236 * u, 648 * u),
           (c + waist * u, 580 * u),
           (c + sh * u, 448 * u)]
    d.polygon(smooth(pts + [pts[0]]), fill=FG)

    return im.resize((px, px), Image.LANCZOS)


def save(img, rel, name):
    p = os.path.join(OUT, rel)
    os.makedirs(p, exist_ok=True)
    img.save(os.path.join(p, name), "PNG")

    # 断言：不能有 alpha
    chk = Image.open(os.path.join(p, name))
    assert chk.mode == "RGB", f"{name} 带了 alpha 通道（{chk.mode}）"


def contents(rel, payload):
    os.makedirs(os.path.join(OUT, rel), exist_ok=True)
    with open(os.path.join(OUT, rel, "Contents.json"), "w") as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)


def main():
    # iOS：单张 1024
    save(render(1024), "AppIcon.appiconset", "icon_1024.png")
    contents("AppIcon.appiconset", {
        "images": [{"filename": "icon_1024.png", "idiom": "universal",
                    "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1}})

    # watchOS：每个 point 尺寸出 2x
    watch = []
    for pt in WATCH_PTS:
        p = int(round(pt * 2))
        fn = f"w{p}.png"
        save(render(p), "AppIconWatchet.appiconset", fn)
        watch.append({"filename": fn, "idiom": "watch", "scale": "2x", "size": f"{pt}x{pt}"})
    contents("AppIconWatchet.appiconset", {
        "images": watch, "info": {"author": "xcode", "version": 1}})

    contents("", {"info": {"author": "xcode", "version": 1}})
    print("icons ok")


if __name__ == "__main__":
    main()