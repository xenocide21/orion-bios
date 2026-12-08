#!/usr/bin/env python3
"""Put screenshots side by side in one image (a contact sheet), for comparing
runs at a glance.

  sheet.py OUT.png IMG [IMG ...] [--cols 4] [--width 320]

Images are scaled to --width pixels wide (height 7/10 of that, the Mega Drive
320x224 shape) and laid out left to right, --cols per row. Needs Pillow.
"""
import argparse
from PIL import Image


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('out')
    ap.add_argument('images', nargs='+')
    ap.add_argument('--cols', type=int, default=4)
    ap.add_argument('--width', type=int, default=320)
    a = ap.parse_args()
    w = a.width
    h = w * 7 // 10
    rows = (len(a.images) + a.cols - 1) // a.cols
    sheet = Image.new('RGB', (w * min(a.cols, len(a.images)), h * rows))
    for i, path in enumerate(a.images):
        im = Image.open(path).convert('RGB').resize((w, h))
        sheet.paste(im, ((i % a.cols) * w, (i // a.cols) * h))
    sheet.save(a.out)
    print('wrote', a.out)


if __name__ == '__main__':
    main()
