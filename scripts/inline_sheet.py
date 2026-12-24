#!/usr/bin/env python3
"""Lays the pictures of scripts/inline_check.sh out on one sheet, a field a row: typing, resting, just written, after."""
import glob, os, sys
from PIL import Image, ImageDraw, ImageFont
folder, out, *only = sys.argv[1:]
names = sorted({os.path.basename(p)[:-6] for p in glob.glob(folder + '/*-1.png')})
names = [n for n in names if not only or any(o in n for o in only)]
font = ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc', 22)
rows = []
for n in names:
    ims = [Image.open(f'{folder}/{n}-{k}.png').convert('RGBA') for k in (1, 2, 3, 4)]
    w, h = ims[3].size
    row = Image.new('RGB', (4 * (w + 8), h + 30), (255, 0, 200))
    for k, i in enumerate(ims):
        # (A picture is as large as all its windows together: line them up by their lower left corner.)
        row.paste(Image.new('RGB', i.size, (120, 120, 120)), (k * (w + 8), 30 + h - i.height)); row.paste(i, (k * (w + 8), 30 + h - i.height), i)
    ImageDraw.Draw(row).text((6, 3), n, fill='white', font=font)
    rows.append(row)
sheet = Image.new('RGB', (max(r.width for r in rows), sum(r.height for r in rows)), (255, 0, 200)); y = 0
for r in rows: sheet.paste(r, (0, y)); y += r.height
sheet.save(out); print(sheet.size, len(rows))
