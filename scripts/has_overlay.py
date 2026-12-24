#!/usr/bin/env python3
"""Exit 0 neu man hinh co overlay he thong "Viewing full screen" (khung xanh tim nua tren)."""
import sys
from PIL import Image

im = Image.open(sys.argv[1]).convert("RGB")
w, h = im.size
cnt = 0
for y in range(0, int(h * 0.35), 20):
    for x in range(0, w, 40):
        r, g, b = im.getpixel((x, y))
        if b > 120 and b - r > 25 and b - g > 15:
            cnt += 1
sys.exit(0 if cnt > 120 else 1)