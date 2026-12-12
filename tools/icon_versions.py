#!/usr/bin/env python3
"""生成「静坐」图标的几个候选版，供挑选。

输出：/var/minis/workspace/icon_versions/A.png ... 
每版都是 512x512，方便在聊天里直接并排看。
选定后再跑 make_icons.py --pick <字母> 生成全尺寸并入库。
"""
import os
from PIL import Image, ImageDraw

OUT = "/var/minis/workspace/icon_versions"
S = 512
SS = 3          # 超采样
FG = (0xF3, 0xF6, 0xFC)
ACC = (0x9C, 0xB4, 0xE6)
BG_TOP = (0x1E, 0x27, 0x49)
BG_BOT = (0x0F, 0x16, 0x2D)


def canvas():
    im = Image.new("RGB", (S * SS, S * SS))
    d = ImageDraw.Draw(im)
    for y in range(S * SS):
        t = y / (S * SS)
        d.line([(0, y), (S * SS, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOT)))
    return im, d


def finish(im):
    return im.resize((S, S), Image.LANCZOS)


def u_of(ss=SS):
    return S * ss / 1000.0


# ---------- A：实心人形（头 + 肩线 + 盘腿），最直白 ----------
def version_a():
    im, d = canvas()
    u, c = u_of(), S * SS / 2
    hr, hy = 95 * u, 300 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)                   # 实心头
    # 肩线（圆头笔画），从肩到腰
    lw = int(64 * u)
    d.line([(c - 148 * u, hy + hr + 34 * u), (c - 96 * u, 640 * u)], fill=FG, width=lw, joint="curve")
    d.line([(c + 148 * u, hy + hr + 34 * u), (c + 96 * u, 640 * u)], fill=FG, width=lw, joint="curve")
    d.line([(c, hy + hr + 4 * u), (c, 640 * u)], fill=FG, width=int(lw * 0.9))
    # 盘腿
    rx, ry, cy = 262 * u, 92 * u, 742 * u
    d.ellipse([c - rx, cy - ry, c + rx, cy + ry], fill=FG)
    return finish(im)


# ---------- B：一体剪影（人坐在垫子上，垫子单独一条） ----------
def version_b():
    im, d = canvas()
    u, c = u_of(), S * SS / 2
    # 垫子
    d.ellipse([c - 300 * u, 742 * u, c + 300 * u, 810 * u], fill=ACC)
    # 头
    hr, hy = 92 * u, 286 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)
    # 躯干：肩宽 → 腰，再往下接双腿
    d.polygon([(c - 138 * u, 396 * u), (c + 138 * u, 396 * u),
               (c + 196 * u, 700 * u), (c - 196 * u, 700 * u)], fill=FG)
    d.ellipse([c - 196 * u, 640 * u, c + 196 * u, 760 * u], fill=FG)
    # 手臂（贴身体两侧）
    lw = int(46 * u)
    for s in (-1, 1):
        d.line([(c + s * 140 * u, 410 * u), (c + s * 182 * u, 640 * u)], fill=FG, width=lw)
    return finish(im)


# ---------- C：线条简笔（只描边，里头空） ----------
def version_c():
    im, d = canvas()
    u, c = u_of(), S * SS / 2
    lw = int(38 * u)
    hr, hy = 92 * u, 296 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], outline=FG, width=lw)
    d.line([(c, hy + hr), (c, 620 * u)], fill=FG, width=lw)
    # 肩到手臂再到腿，一条折线
    for s in (-1, 1):
        d.line([(c, hy + hr + 34 * u),
                (c + s * 132 * u, 470 * u),
                (c + s * 178 * u, 640 * u),
                (c + s * 96 * u, 726 * u)], fill=FG, width=lw, joint="curve")
    d.line([(c - 96 * u, 726 * u), (c + 96 * u, 726 * u)], fill=FG, width=lw)
    return finish(im)


# ---------- D：人物 + 底部一道「呼吸」横线 ----------
def version_d():
    im, d = canvas()
    u, c = u_of(), S * SS / 2
    hr, hy = 98 * u, 296 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)
    d.polygon([(c - 66 * u, hy + hr + 10 * u), (c + 66 * u, hy + hr + 10 * u),
               (c + 158 * u, 690 * u), (c - 158 * u, 690 * u)], fill=FG)
    d.ellipse([c - 258 * u, 640 * u, c + 258 * u, 748 * u], fill=FG)
    # 呼吸线
    d.line([(c - 300 * u, 838 * u), (c + 300 * u, 838 * u)], fill=ACC, width=int(22 * u))
    return finish(im)


# ---------- E：极简 —— 只有一个圆 + 两条弧（像坐着时的肩背） ----------
def version_e():
    im, d = canvas()
    u, c = u_of(), S * SS / 2
    lw = int(58 * u)
    # 头
    hr, hy = 84 * u, 330 * u
    d.ellipse([c - hr, hy - hr, c + hr, hy + hr], fill=FG)
    # 肩背一道大弧
    d.arc([c - 250 * u, 430 * u, c + 250 * u, 780 * u], start=200, end=340, fill=FG, width=lw)
    # 盘腿
    d.arc([c - 250 * u, 640 * u, c + 250 * u, 800 * u], start=20, end=160, fill=FG, width=lw)
    return finish(im)


VERSIONS = {"A": version_a, "B": version_b, "C": version_c, "D": version_d, "E": version_e}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for k, f in VERSIONS.items():
        p = os.path.join(OUT, f"{k}.png")
        f().save(p, "PNG")
        print(p)
    # 拼一张对比图
    keys = list(VERSIONS)
    sheet = Image.new("RGB", (S * len(keys), S), (10, 12, 20))
    for i, k in enumerate(keys):
        sheet.paste(Image.open(os.path.join(OUT, f"{k}.png")), (i * S, 0))
    sheet.save(os.path.join(OUT, "对比.png"), "PNG")
    print(os.path.join(OUT, "对比.png"))