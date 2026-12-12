#!/usr/bin/env python3
"""第三轮：在 F 的基础上收敛轮廓，肩平一点、腰不叉开。

K：肩平、腰顺，盘腿展开（最像人）
L：K 的坐姿 + 一道呼吸弧线（右上）
M：K 但头略小、身体更饱满（小图标尺寸更清楚）
N：K 加「盘腿交叉」的一道深色缝，明确是盘着的
"""
import os
from PIL import Image, ImageDraw

OUT = "/var/minis/workspace/icon_versions3"
S = 512
SS = 3
FG = (0xF4, 0xF7, 0xFD)
ACC = (0x6E, 0x88, 0xC4)
SHADE = (0xD9, 0xE2, 0xF5)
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


def smooth(points):
    out = []
    n = len(points)
    for i in range(n - 1):
        p0 = points[i - 1] if i > 0 else points[i]
        p1, p2 = points[i], points[i + 1]
        p3 = points[i + 2] if i + 2 < n else p2
        for j in range(14):
            t = j / 14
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


def body(hr=105, hy=288, shoulder=196, waist=170, legspan=300, legy=712, scale=1000):
    """返回 (im, d, u, c) 已画好头+身体的一体剪影"""
    im, d = canvas()
    u = S * SS / scale
    c = S * SS / 2
    d.ellipse([c - hr * u, hy * u - hr * u, c + hr * u, hy * u + hr * u], fill=FG)
    d.rectangle([c - 36 * u, (hy + hr - 10) * u, c + 36 * u, 452 * u], fill=FG)
    pts = [(c - shoulder * u, 452 * u),
           (c - waist * u, 600 * u),
           (c - legspan * u, legy * u),
           (c, (legy + 52) * u),
           (c + legspan * u, legy * u),
           (c + waist * u, 600 * u),
           (c + shoulder * u, 452 * u)]
    d.polygon(smooth(pts + [pts[0]]), fill=FG)
    return im, d, u, c


def version_k():
    im, d, u, c = body()
    return im.resize((S, S), Image.LANCZOS)


def version_l():
    im, d, u, c = body()
    lw = int(16 * u)
    d.arc([c - 330 * u, 180 * u, c + 330 * u, 840 * u], start=300, end=360, fill=ACC, width=lw)
    return im.resize((S, S), Image.LANCZOS)


def version_m():
    im, d, u, c = body(hr=92, shoulder=210, waist=178, legspan=315)
    return im.resize((S, S), Image.LANCZOS)


def version_n():
    im, d, u, c = body()
    # 盘腿的交叉缝：一道浅色弧
    d.arc([c - 120 * u, 620 * u, c + 120 * u, 782 * u], start=15, end=165,
          fill=SHADE, width=int(18 * u))
    return im.resize((S, S), Image.LANCZOS)


VERSIONS = {"K": version_k, "L": version_l, "M": version_m, "N": version_n}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    keys = list(VERSIONS)
    for k in keys:
        VERSIONS[k]().save(os.path.join(OUT, f"{k}.png"), "PNG")
    sheet = Image.new("RGB", (S * len(keys), S), (10, 12, 20))
    for i, k in enumerate(keys):
        sheet.paste(Image.open(os.path.join(OUT, f"{k}.png")), (i * S, 0))
    sheet.save(os.path.join(OUT, "对比3.png"), "PNG")
    print(os.path.join(OUT, "对比3.png"))