#!/usr/bin/env python3
"""Classify an Android raw screencap for the Caro matchmaking flow.

Usage: screen_state.py RAW_FILE
Prints: ok=<0|1> invite=<0|1> board=<0|1> login=<0|1>

- ok=1: green OK button of the "Message" dialog at (539,1352)
- invite=1: green Play+Watch buttons of a match invite at (250,1534)/(540,1534)
- board=1: beige Caro board visible at (540,1000) and (900,800)
- login=1: orange Login button of the login screen at (540,1105)
"""
import struct
import sys


def load_rgb(path):
    try:
        data = open(path, "rb").read()
    except Exception:
        return None
    for hdr in (16, 12):
        if len(data) < hdr + 16:
            continue
        vals = struct.unpack("<%dI" % (hdr // 4), data[:hdr])
        w, h, fmt = vals[0], vals[1], vals[2]
        if not (100 <= w <= 5000 and 100 <= h <= 6000 and 1 <= fmt <= 16):
            continue
        if len(data) < hdr + w * h * 4:
            continue

        def rgb(x, y):
            if not (0 <= x < w and 0 <= y < h):
                return (0, 0, 0)
            off = hdr + (y * w + x) * 4
            return (data[off], data[off + 1], data[off + 2])

        return rgb
    return None


def is_green(c):
    r, g, b = c
    return g > 130 and g > r + 50 and g > b + 50


def is_beige(c):
    r, g, b = c
    return r > 180 and g > 150 and 60 < b < 180 and r >= g - 20 and g >= b + 40


def is_login_orange(c):
    r, g, b = c
    return r > 180 and 50 < g < 150 and b < 110 and r - g > 70


def main():
    if len(sys.argv) != 2:
        print("ok=0 invite=0 board=0 login=0")
        return
    rgb = load_rgb(sys.argv[1])
    if rgb is None:
        print("ok=0 invite=0 board=0 login=0")
        return
    ok = 1 if is_green(rgb(539, 1352)) else 0
    invite = 1 if (is_green(rgb(250, 1534)) and is_green(rgb(540, 1534))) else 0
    board = 1 if (is_beige(rgb(540, 1000)) and is_beige(rgb(900, 800))) else 0
    login = 1 if (is_login_orange(rgb(420, 1145)) and is_login_orange(rgb(540, 1145)) and is_login_orange(rgb(660, 1145))) else 0
    print("ok=%d invite=%d board=%d login=%d" % (ok, invite, board, login))


if __name__ == "__main__":
    main()
