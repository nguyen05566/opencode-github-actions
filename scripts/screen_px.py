#!/usr/bin/env python3
"""Check whether the pixel at (x, y) in an Android raw screencap is bright green.

Usage: screen_px.py RAW_FILE X Y
Prints "1" if the pixel is green (dialog OK / invite Play buttons), else "0".

Raw screencap format (Android 9+): header of 4 uint32 (width, height, format,
colorspace) followed by width*height*4 bytes (RGBA_8888). Older versions use a
3 uint32 header; both are tried.
"""
import struct
import sys


def main():
    if len(sys.argv) != 4:
        print("0")
        return
    path = sys.argv[1]
    try:
        x = int(sys.argv[2])
        y = int(sys.argv[3])
        data = open(path, "rb").read()
    except Exception:
        print("0")
        return
    for hdr in (16, 12):
        if len(data) < hdr + 16:
            continue
        vals = struct.unpack("<%dI" % (hdr // 4), data[:hdr])
        w, h, fmt = vals[0], vals[1], vals[2]
        if not (100 <= w <= 5000 and 100 <= h <= 6000 and 1 <= fmt <= 16):
            continue
        if len(data) < hdr + w * h * 4:
            continue
        if not (0 <= x < w and 0 <= y < h):
            continue
        off = hdr + (y * w + x) * 4
        r, g, b = data[off], data[off + 1], data[off + 2]
        # Works for both RGBA and BGRA: green is always channel 1.
        ok = g > 130 and g > r + 50 and g > b + 50
        print("1" if ok else "0")
        return
    print("0")


if __name__ == "__main__":
    main()
