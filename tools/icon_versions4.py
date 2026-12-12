#!/usr/bin/env python3
"""第四轮：把腰部那个凹陷修掉。

问题：K~N 肩和腿都往外张，腰收得太多 → 看着像穿了裙子。
修法：肩线和腿线之间的腰只微微内收（比例从 1.0 收到 0.92），
     这样轮廓是「宽肩 → 微收 → 盘腿」的一条连续曲线，不再有缺口。
"""
import os
from PIL import Image, ImageDraw

OUT = "/var/minis/workspace/icon_versions4"
S = 512
SS = 4
FG = (0xF4, 0xF7, 0xFD)
ACC = (0x6E, 0x88, 0xC4)
BG_TOP = (0x22, 0x2D, 0x52)
BG_BOT = (0x0E, 0x14, 0x2A)


def canvas():
    im = Image.new("RGB", (S * SS, S * SS))
    d = ImageDraw.Draw(im)
    for y in range(S * SS):
        t = y / (S * SS)
        d.line([(0, y), (S * SS, y)],
               fill=tuple(int(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOT)))
    return im, d


def smooth(points, seg=16):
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


def seated(hr=104, hy=286, sh=190, waist=176, span=302, legy=706, headgap=0):
    im, d = canvas()
    u = S * SS / 1000.0
    c = S * SS / 2
    # 头
    d.ellipse([c - hr * u, hy * u - hr * u, c + hr * u, hy * u + hr * u], fill=FG)
    # 脖子
    d.rectangle([c - 38 * u, (hy + hr - 12) * u, c + 38 * u, 448 * u], fill=FG)
    # 一体躯干：肩 190 → 腰 176 → 盘腿 302，只微收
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
    return im, d, u, c


def version_p():
    im, d, u, c = seated()
    return im.resize((S, S), Image.LANCZOS)


def version_q():
    # 加一点「呼吸」弧，放在右上，不压人物
    im, d, u, c = seated()
    d.arc([c - 300 * u, 150 * u, c + 300 * u, 760 * u], start=305, end=358,
          fill=ACC, width=int(14 * u))
    return im.resize((S, S), Image.LANCZOS)


def version_r():
    # 更扁更宽的盘腿，更「坐得住」
    im, d, u, c = seated(hr=100, span=330, legy=700)
    return im.resize((S, S), Image.LANCZOS)


def version_s():
    # 稍微小一点的人 + 呼吸环（整体更像 App 图标）
    im, d, u, c = seated(hr=96, hy=300, sh=178, waist=166, span=282, legy=700)
    d.ellipse([c - 372 * u, 92 * u, c + 372 * u, 836 * u], outline=ACC, width=int(10 * u))
    return im.resize((S, S), Image.LANCZOS)


VERSIONS = {"P": version_p, "Q": version_q, "R": version_r, "S": version_s}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    keys = list(VERSIONS)
    for k in keys:
        VERSIONS[k]().save(os.path.join(OUT, f"{k}.png"), "PNG")
    sheet = Image.new("RGB", (S * len(keys), S), (10, 12, 20))
    for i, k in enumerate(keys):
        sheet.paste(Image.open(os.path.join(OUT, f"{k}.png")), (i * S, 0))
    sheet.save(os.path.join(OUT, "对比4.png"), "PNG")
    print(os.path.join(OUT, "对比4.png"))