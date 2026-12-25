#!/usr/bin/env python3
"""Do toa do UI tu screenshot that (1080x2340), thay vi hardcode.

Dung: ui_find.py <cmd> <png>
  login    -> "user_x user_y pass_x pass_y login_x login_y"
  typed    -> "user_has_text pass_has_text"  (0/1)
  caro     -> "x y"  tile Caro trong lobby
"""
import sys
from PIL import Image


def orange(p):
    r, g, b = p
    return r > 170 and 50 < g < 160 and b < 120 and r - g > 60


def gold(p):
    r, g, b = p
    return r > 190 and 150 < g < 235 and b < 165 and r - b > 70


def groups(rows, gap=4):
    segs, cur = [], []
    for y in rows:
        if cur and y - cur[-1] > gap:
            segs.append((cur[0], cur[-1]))
            cur = []
        cur.append(y)
    if cur:
        segs.append((cur[0], cur[-1]))
    return segs


def find_login(im):
    W, H = im.size
    orows = [y for y in range(800, 1700)
             if sum(1 for x in range(150, 950, 4) if orange(im.getpixel((x, y)))) > 100]
    obands = groups(orows)
    if not obands:
        return None
    btn = obands[0]
    btn_y = (btn[0] + btn[1]) // 2
    grows = [y for y in range(500, btn[0] - 10)
             if sum(1 for x in range(200, 900, 4) if gold(im.getpixel((x, y)))) > 60]
    gsegs = [s for s in groups(grows, 6) if s[1] - s[0] <= 8]
    if len(gsegs) >= 4:
        f1 = (gsegs[0][0], gsegs[1][1])
        f2 = (gsegs[2][0], gsegs[3][1])
    elif len(gsegs) >= 2:
        f1 = (gsegs[0][0], gsegs[1][1])
        f2 = (f1[0] + 243, f1[1] + 243)
    else:
        return None
    return [(540, (f1[0] + f1[1]) // 2), (540, (f2[0] + f2[1]) // 2), (540, btn_y)]


def has_text(im, box):
    x0, y0, x1, y1 = box
    tot = 0
    for y in range(y0, y1, 2):
        for x in range(x0, x1, 2):
            r, g, b = im.getpixel((x, y))
            if r > 150 and g > 150 and b > 130:   # chu vang nhat
                tot += 1
    return 1 if tot > 30 else 0


def find_caro(im):
    W, H = im.size
    rows = [y for y in range(400, 2300)
            if sum(1 for x in range(60, 1020, 3)
                   if all(c > 200 for c in im.getpixel((x, y)))) > 8]
    bands = [b for b in groups(rows, 12) if b[1] - b[0] <= 45]  # chi lay dai ten game
    if len(bands) < 3:
        return None
    lab = bands[2]  # hang thu 3 (Caro nam o cot giua)
    return (540, (lab[0] + lab[1]) // 2 + 20)


def find_zone_create(im):
    """Nhan 'Create table' o cot trai zone -> tra toa do icon phia tren nhan."""
    def white(p):
        return p[0] > 190 and p[1] > 190 and p[2] > 190
    rows = []
    for y in range(500, 1000):
        xs = [x for x in range(80, 420, 2) if white(im.getpixel((x, y)))]
        if len(xs) > 6:
            rows.append((y, sum(xs) // len(xs)))
    if not rows:
        return None
    seg, cur = [], []
    for y, xc in rows:
        if cur and y - cur[-1][0] > 6:
            seg.append(cur)
            cur = []
        cur.append((y, xc))
    if cur:
        seg.append(cur)
    band = seg[0]
    ys = [r[0] for r in band]
    xs = [r[1] for r in band]
    return (sum(xs) // len(xs), min(ys) - 90)


def find_reconnect(im):
    """Tim dialog mat ket noi: nut xanh la (Reconnect) RONG, ngay tren nut xanh duong (Login).

    Chi bao khi co CA HAI nut -> tranh nham quan co do/xanh tren ban co.
    """
    def green(p):
        r, g, b = p
        return g > 140 and g - r > 55 and g - b > 40

    def blue(p):
        r, g, b = p
        return b > 140 and b - r > 60 and b - g > 40

    def wide_band(pred, y_from, y_to, x_from, x_to, min_run=120):
        best = None
        for y in range(y_from, y_to, 4):
            run = 0
            run_start = 0
            for x in range(x_from, x_to, 2):
                if pred(im.getpixel((x, y))):
                    if run == 0:
                        run_start = x
                    run += 1
                    if run * 2 >= min_run:
                        best = (run_start, x, y)
                        break
                else:
                    run = 0
            if best:
                return best
        return None

    g = wide_band(green, 900, 1450, 300, 800, 130)
    if not g:
        return None
    gx0, gx1, gy = g
    # nut Login xanh duong phai nam ngay duoi nut Reconnect (trong ~250px)
    b = wide_band(blue, gy + 20, min(gy + 260, 1900), 300, 800, 110)
    if not b:
        return None
    return ((gx0 + gx1) // 2, gy)


def main():
    if len(sys.argv) < 3:
        print("usage: ui_find.py <login|typed|caro> <png>")
        return 1
    cmd, path = sys.argv[1], sys.argv[2]
    im = Image.open(path).convert("RGB")
    if cmd == "login":
        r = find_login(im)
        if not r:
            print("ERR")
            return 1
        print(" ".join("%d %d" % xy for xy in r))
        return 0
    if cmd == "typed":
        r = find_login(im)
        if not r:
            print("ERR")
            return 1
        (ux, uy), (px, py), _ = r
        print("%d %d" % (has_text(im, (ux - 300, uy - 40, ux + 300, uy + 40)),
                         has_text(im, (px - 300, py - 40, px + 300, py + 40))))
        return 0
    if cmd == "zone_create":
        r = find_zone_create(im)
        if not r:
            print("ERR")
            return 1
        print("%d %d" % r)
        return 0
    if cmd == "caro":
        r = find_caro(im)
        if not r:
            print("ERR")
            return 1
        print("%d %d" % r)
        return 0
    if cmd == "reconnect":
        r = find_reconnect(im)
        if not r:
            print("ERR")
            return 1
        print("%d %d" % r)
        return 0
    print("unknown cmd")
    return 1


if __name__ == "__main__":
    sys.exit(main())