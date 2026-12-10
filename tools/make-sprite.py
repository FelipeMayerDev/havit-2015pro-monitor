"""High-bit pixel sprite from a studio photo of the H2015 Pro: 96px wide, ~40-colour palette,
neutralised blacks, tinted outline and a top-left rim light. Writes sprite + dark side layer.

Usage: python3 make-sprite.py <photo> <outdir> <width>
The crop box and colour thresholds are tuned for the original HAVIT product photo
(headset on a stand, pink backdrop); adjust them for other photos.
"""
import sys, colorsys
from PIL import Image, ImageFilter
src, outdir, W = sys.argv[1], sys.argv[2], int(sys.argv[3])
im = Image.open(src).convert("RGB").crop((0, 30, 480, 690))
mask = Image.new("L", im.size); px, mp = im.load(), mask.load()
for y in range(im.height):
    for x in range(im.width):
        h, l, s = colorsys.rgb_to_hls(*(c / 255 for c in px[x, y]))
        mp[x, y] = 255 if l < 0.30 or (s > 0.6 and l < 0.58 and (h < 0.035 or h > 0.96)) else 0
mask = mask.filter(ImageFilter.MedianFilter(7))
# Neutralise the pink cast: non-red pixels become cool greys, reds keep a clean crimson hue.
for y in range(im.height):
    for x in range(im.width):
        h, l, s = colorsys.rgb_to_hls(*(c / 255 for c in px[x, y]))
        if s > 0.5 and 0.1 < l < 0.58 and (h < 0.05 or h > 0.94):
            r, g, b = colorsys.hls_to_rgb(0.985, 0.28 + min(l, 0.5) * 0.55, 0.88)
        else:
            v = 0.13 + min(l, 0.32) / 0.32 * 0.47           # lift the blacks so detail survives
            r, g, b = colorsys.hls_to_rgb(0.64, v, 0.14)
        px[x, y] = tuple(int(c * 255) for c in (r, g, b))
im.putalpha(mask); im = im.crop(mask.getbbox())
H = round(im.height * W / im.width)
small = im.resize((W, H), Image.LANCZOS)
a = small.getchannel("A").point(lambda v: 255 if v > 120 else 0)
rgb = small.convert("RGB").quantize(colors=40, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
q, al = rgb.load(), a.load()
# stand pole: 1px-wide vertical slivers in the middle
for y in range(H):
    for x in range(int(W * .38), int(W * .62)):
        if al[x, y] and not al[x - 1, y] and not al[x + 1, y]: al[x, y] = 0
# fill small enclosed holes (stand reflections) with the mean of their neighbours
seen = set()
for y0 in range(H):
    for x0 in range(W):
        if al[x0, y0] or (x0, y0) in seen: continue
        comp, stack, border = [], [(x0, y0)], False
        seen.add((x0, y0))
        while stack:
            x, y = stack.pop(); comp.append((x, y))
            if x in (0, W - 1) or y in (0, H - 1): border = True
            for nx, ny in ((x+1,y),(x-1,y),(x,y+1),(x,y-1)):
                if 0 <= nx < W and 0 <= ny < H and not al[nx, ny] and (nx, ny) not in seen:
                    seen.add((nx, ny)); stack.append((nx, ny))
        if not border and len(comp) < 200:
            ring = [q[x+dx, y+dy] for x, y in comp for dx, dy in ((1,0),(-1,0),(0,1),(0,-1))
                    if 0 <= x+dx < W and 0 <= y+dy < H and al[x+dx, y+dy]]
            c = tuple(sum(v[i] for v in ring) // len(ring) for i in range(3)) if ring else (40, 40, 50)
            for x, y in comp: q[x, y] = c; al[x, y] = 255
# red fringe on the silhouette edge -> grey
ER = a.filter(ImageFilter.MinFilter(5)).load()
for y in range(H):
    for x in range(W):
        r, g, b = q[x, y]
        if al[x, y] and not ER[x, y] and r > g + 60: q[x, y] = (g + 25, g + 25, g + 38)
# rim light: pixels whose up-left neighbour is empty get a highlight
for y in range(H - 1, 0, -1):
    for x in range(W - 1, 0, -1):
        if al[x, y] and (not al[x - 1, y - 1] or not al[x, y - 1]):
            r, g, b = q[x, y]; q[x, y] = (min(255, r + 70), min(255, g + 70), min(255, b + 80))
rgb.putalpha(a)
o = Image.new("RGBA", (W + 2, H + 2)); o.paste(rgb, (1, 1), rgb)
grown = o.getchannel("A").filter(ImageFilter.MaxFilter(3))
edge = Image.new("RGBA", o.size, (10, 10, 18, 255)); edge.putalpha(grown); edge.alpha_composite(o)
side = Image.new("RGBA", edge.size, (14, 14, 22, 255)); side.putalpha(edge.getchannel("A"))
S = 6
edge.resize((edge.width * S, edge.height * S), Image.NEAREST).save(f"{outdir}/headset-pixel.png")
side.resize((side.width * S, side.height * S), Image.NEAREST).save(f"{outdir}/headset-pixel-side.png")
print(edge.size)
