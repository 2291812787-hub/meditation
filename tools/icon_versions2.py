#!/usr/bin/env python3
"""第二轮：更好理解的打坐剪影候选（F~J）。

上一轮的教训：
  - 用「头 + 单独的腿椭圆」拼 → 像棋子/蘑菇
  - 中空描边 → 像圆环机器
所以这一轮全部用**实心一体剪影**：头与身体之间留一点缝（脖子），
身体自然过渡到盘腿的三角轮廓，腰侧收进去，让人一眼看出是「坐着」。

先看 512 对比图，选定后再出全尺寸。
"""
import json
import math
import os
from PIL import Image, ImageDraw

OUT = "/var/minis/workspace/icon_versions2"
S = 512
SS = 3
FG = (0xF4, 0xF7, 0xFD)
ACC = (0x6E, 0x88, 0xC4)
BG_TOP = (0x20, 0x2A, 0x4E)
BG_BOT = (0x10, 0x17, 0x30)


def canvas():
    im = Image.new("RGB", (S * SS, S * SS))
    d = ImageDraw.Draw(im)
    for y in range(S * SS):
        t = y / (S * SS)
        d.line([(0, y), (S * SS, y)],
               fill=tuple(int(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOT)))
    return im, d


def finish(im):
    return im.resize((S, S), Image.LANCZOS)


def smooth(points):
    """简易 Catmull-Rom → 密集折线，让轮廓不那么方。"""
    out = []
    n = len(points)
    for i in range(n - 1):
        p0 = points[i - 1] if i > 0 else points[i]
        p1, p2 = points[i], points[i + 1]
        p3 = points[i + 2] if i + 2 < n else p2
        for j in range(12):
            t = j / 12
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


# ---------- F：一体坐姿（肩→腰收→盘腿展开） ----------
def version_f():
    im, d = canvas()
    u = S * SS / 1000.0
    c = S * SS / 2
    hr = 100 * u
    hy = 290 * u
    # 头
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)
    # 一体躯干：肩宽 300，腰收 210，底部盘腿展开到 520
    pts = [(c - 150 * u, 430 * u), (c - 105 * u, 610 * u), (c - 260 * u, 690 * u),
           (c, 748 * u), (c + 260 * u, 690 * u), (c + 105 * u, 610 * u), (c + 150 * u, 430 * u)]
    d.polygon(smooth(pts + [pts[0]]), fill=FG)
    # 脖子
    d.rectangle([c - 34 * u, hy + hr - 6 * u, c + 34 * u, 448 * u], fill=FG)
    return finish(im)


# ---------- G：F 的手改放在膝上（两条弧） ----------
def version_g():
    im = version_f()
    d = ImageDraw.Draw(im)
    return im  # 占位，稍后覆盖


# ---------- H：带「垫子」的 F ----------
def version_h():
    base = version_f()
    im, d = canvas()
    u = S * SS / 1000.0
    c = S * SS / 2
    d.ellipse([c - 330 * u, 726 * u, c + 330 * u, 792 * u], fill=ACC)
    im.paste(base.resize((S * SS, S * SS), Image.LANCZOS), (0, 0))
    return finish(im)


# ---------- I：只做一个大大的坐姿剪影，不带底 ----------
def version_i():
    im, d = canvas()
    u = S * SS / 1000.0
    c = S * SS / 2
    hr = 118 * u
    hy = 300 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)
    d.rectangle([c - 40 * u, hy + hr - 8 * u, c + 40 * u, 470 * u], fill=FG)
    pts = [(c - 175 * u, 448 * u), (c - 120 * u, 628 * u), (c - 300 * u, 706 * u),
           (c, 772 * u), (c + 300 * u, 706 * u), (c + 120 * u, 628 * u), (c + 175 * u, 448 * u)]
    d.polygon(smooth(pts + [pts[0]]), fill=FG)
    return finish(im)


# ---------- J：极简，只用「头 + 肩背大弧」，靠间距读出人形 ----------
def version_j():
    im, d = canvas()
    u = S * SS / 1000.0
    c = S * SS / 2
    hr = 96 * u
    hy = 285 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)
    lw = int(72 * u)
    # 肩背：从左上到右上，下凹算肩
    d.line([(c - 200 * u, 480 * u), (c - 60 * u, 432 * u)], fill=FG, width=lw)
    d.line([(c - 60 * u, 432 * u), (c + 60 * u, 432 * u)], fill=FG, width=lw)
    d.line([(c + 60 * u, 432 * u), (c + 200 * u, 480 * u)], fill=FG, width=lw)
    # 两侧手臂下落到盘腿
    for s in (-1, 1):
        d.line([(c + s * 200 * u, 480 * u), (c + s * 232 * u, 640 * u)], fill=FG, width=lw)
    # 盘腿：扁弧
    d.line([(c - 232 * u, 640 * u), (c, 726 * u), (c + 232 * u, 640 * u)], fill=FG, width=lw, joint="curve")
    return finish(im)


VERSIONS = {"F": version_f, "H": version_h, "I": version_i, "J": version_j}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    keys = list(VERSIONS)
    for k in keys:
        VERSIONS[k]().save(os.path.join(OUT, f"{k}.png"), "PNG")
    sheet = Image.new("RGB", (S * len(keys), S), (10, 12, 20))
    for i, k in enumerate(keys):
        sheet.paste(Image.open(os.path.join(OUT, f"{k}.png")), (i * S, 0))
    sheet.save(os.path.join(OUT, "对比2.png"), "PNG")
    print(os.path.join(OUT, "对比2.png"))