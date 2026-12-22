#!/usr/bin/env python3
"""Draw QuestRoute's windows to a PNG without the game.

  python3 tools/ui/preview.py OUT.png [--view guide] [--theme modern] [--set fontSize=12] [--scale 2]

--set switch=modern,native changes the theme while the window is open.

Views: guide, hover, mini, options[:section], changelog, commands, nearby, skipped, menu,
questmenu, abandon, tutorial. The addon's own code lays the window out (widgets.lua stands
in for the game's widgets). Blizzard's art and fonts are not in the repository: frames,
buttons and check boxes that use them are drawn as plain look-alikes, and Friz Quadrata and
Arial Narrow are replaced by similar free fonts, so sizes are close but not exact.
"""
import argparse, os, subprocess, sys, tempfile
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
def first(*paths):
    for p in paths:
        if os.path.exists(p): return p
    sys.exit("no font found; tried " + ", ".join(paths))
D = "/usr/share/fonts/"
FACES = {
    "friz": first(D + "truetype/crosextra/Carlito-Bold.ttf", D + "truetype/dejavu/DejaVuSans-Bold.ttf"),
    "narrow": first(D + "truetype/liberation/LiberationSansNarrow-Regular.ttf", D + "truetype/crosextra/Carlito-Regular.ttf", D + "truetype/dejavu/DejaVuSansCondensed.ttf"),
}

def metrics(path):
    out = ["return {"]
    for name, f in FACES.items():
        ft = ImageFont.truetype(f, 200)
        adv = ",".join("[%d]=%.4f" % (c, ft.getlength(chr(c)) / 200) for c in range(32, 127))
        out.append('%s={%s,other=%.4f,line=1.18},' % (name, adv, ft.getlength("•") / 200))
    out.append("}")
    open(path, "w").write("\n".join(out))

def rgba(v, a): return tuple(int(round(max(0, min(1, x)) * 255)) for x in v[:3]) + (int(round(max(0, min(1, v[3] * a)) * 255)),)

def draw(lines, S, bg):
    head = lines[0].split("\t"); L, B, R, T = map(float, head[1:5])
    P = 24
    W, H = int((R - L + 2 * P) * S), int((T - B + 2 * P) * S)
    img = Image.new("RGBA", (W, H))
    # a stand-in for terrain: a soft gradient, so transparency shows
    px = ImageDraw.Draw(img)
    for y in range(H):
        k = y / H; px.line([(0, y), (W, y)], fill=tuple(int(a + (b - a) * k) for a, b in zip(*bg)) + (255,))
    X = lambda x: (x - L + P) * S
    Y = lambda y: (T - y + P) * S
    fonts = {}
    def layer(box, cs, paint):
        nonlocal img
        x0, y0, x1, y1 = [int(round(v)) for v in box]
        cx0, cy0, cx1, cy1 = [int(round(v)) for v in (X(cs[0]), Y(cs[3]), X(cs[2]), Y(cs[1]))]
        x0c, y0c, x1c, y1c = max(x0, cx0, 0), max(y0, cy0, 0), min(x1, cx1, W), min(y1, cy1, H)
        if x1c <= x0c or y1c <= y0c: return
        t = Image.new("RGBA", (x1 - x0, y1 - y0)); paint(t, ImageDraw.Draw(t))
        img.alpha_composite(t.crop((x0c - x0, y0c - y0, x1c - x0, y1c - y0)), (x0c, y0c))
    for ln in lines[1:]:
        f = ln.split("\t")
        l, b, r, t = map(float, f[1:5]); cs = list(map(float, f[5:9]))
        if cs[0] == -1: cs = [L - P, B - P, R + P, T + P]
        box = (X(l), Y(t), X(r), Y(b))
        if f[0] == "BD":
            edge, es = f[9], float(f[10]); bgc = list(map(float, f[11:15])); bd = list(map(float, f[15:19])); a = float(f[19])
            def p(im, d):
                w, h = im.size
                if "WHITE8" in edge.upper():
                    e = max(1, round(es * S))
                    d.rectangle([0, 0, w, h], fill=rgba(bd, a)); d.rectangle([e, e, w - 1 - e, h - 1 - e], fill=rgba(bgc, a))
                else:
                    d.rounded_rectangle([0, 0, w - 1, h - 1], 5 * S, fill=rgba(bgc, a), outline=rgba([x * .62 for x in bd[:3]] + [bd[3]], a), width=int(2 * S))
            layer(box, cs, p)
        elif f[0] == "TX":
            tex = f[9]; c = list(map(float, f[10:14])); a = float(f[14]); add = f[15] == "ADD"
            u = tex.upper()
            if u.startswith("INTERFACE/ADDONS/QUESTROUTE/"):
                def p(im, d):
                    src = Image.open(os.path.join(ROOT, tex.split("/", 3)[3] + ".tga")).convert("RGBA").resize(im.size, Image.LANCZOS)
                    ch = src.split(); m = [ch[i].point(lambda v, k=c[i]: int(v * k)) for i in range(3)] + [ch[3].point(lambda v: int(v * c[3] * a))]
                    im.paste(Image.merge("RGBA", m))
            elif u == "SIM:REDBUTTON": p = lambda im, d: d.rounded_rectangle([0, 0, im.size[0] - 1, im.size[1] - 1], 3 * S, fill=(110, 14, 10, int(255 * a)), outline=(150, 120, 70, int(255 * a)), width=S)
            elif u == "SIM:CHECKBOX": p = lambda im, d: d.rounded_rectangle([im.size[0] * .16, im.size[1] * .16, im.size[0] * .84, im.size[1] * .84], 2 * S, fill=(20, 20, 20, int(255 * a)), outline=(140, 130, 110, int(255 * a)), width=S)
            elif u in ("SIM:CHECKMARK",) or "READYCHECK-READY" in u or "UI-CHECKBOX-CHECK" in u:
                k = (255, 209, 0) if "READY" not in u else (60, 220, 60)
                if c[:3] != [1, 1, 1]: k = tuple(int(x * 255) for x in c[:3])
                p = lambda im, d: d.line([(im.size[0] * .27, im.size[1] * .5), (im.size[0] * .44, im.size[1] * .68), (im.size[0] * .74, im.size[1] * .3)], fill=k + (int(255 * a),), width=max(2, int(im.size[0] * .1)), joint="curve")
            elif u == "SIM:CLOSE": p = lambda im, d: (d.rounded_rectangle([im.size[0] * .2, im.size[1] * .2, im.size[0] * .8, im.size[1] * .8], 3 * S, fill=(110, 14, 10, int(255 * a))), d.line([(im.size[0] * .37, im.size[1] * .37), (im.size[0] * .63, im.size[1] * .63)], fill=(255, 209, 0, int(255 * a)), width=2 * S), d.line([(im.size[0] * .63, im.size[1] * .37), (im.size[0] * .37, im.size[1] * .63)], fill=(255, 209, 0, int(255 * a)), width=2 * S))
            elif "RESIZEGRIP" in u: p = lambda im, d: [d.line([(im.size[0] - 1 - k * 4 * S, im.size[1] - 2), (im.size[0] - 2, im.size[1] - 1 - k * 4 * S)], fill=(170, 170, 170, int(200 * a)), width=S) for k in (1, 2, 3)]
            elif "UI-PANEL-" in u: p = lambda im, d: d.rounded_rectangle([1, 1, im.size[0] - 2, im.size[1] - 2], 2 * S, fill=(110, 14, 10, int(255 * a)))
            else: p = lambda im, d: d.rectangle([0, 0, *im.size], fill=rgba([*c[:3], c[3] * (.6 if add else 1)], a))
            if box[2] - box[0] < 1: box = (box[0], box[1], box[0] + 1, box[3])
            if box[3] - box[1] < 1: box = (box[0], box[1], box[2], box[1] + 1)
            layer(box, cs, p)
        elif f[0] == "FS":
            face, size = f[9], float(f[10]); col = list(map(float, f[11:15])); a = float(f[15]); jh, text, cut = f[16], f[17], f[18] == "1"
            ft = fonts.setdefault((face, size), ImageFont.truetype(FACES[face], size * S))
            runs, cur, i = [], None, 0
            buf = ""
            while i < len(text):
                if text[i:i + 2] == "||": buf += "|"; i += 2
                elif text[i:i + 2] == "|c" and all(ch in "0123456789abcdefABCDEF" for ch in text[i + 2:i + 10]) and len(text) >= i + 10: runs.append((cur, buf)); buf = ""; cur = text[i + 4:i + 10]; i += 10
                elif text[i:i + 2] == "|r": runs.append((cur, buf)); buf = ""; cur = None; i += 2
                else: buf += text[i]; i += 1
            runs.append((cur, buf))
            runs = [(c, s) for c, s in runs if s]
            width = sum(ft.getlength(s) for _, s in runs)
            avail = box[2] - box[0]
            if cut and width > avail + 1:
                room = avail - ft.getlength("..."); out = []
                for c, s in runs:
                    while s and ft.getlength(s) > room: s = s[:-1]
                    if s: out.append((c, s)); room -= ft.getlength(s)
                    if room <= ft.getlength("i"): break
                runs = out + [(None, "...")]; width = avail
            x0 = {"LEFT": 0, "RIGHT": avail - width}.get(jh, (avail - width) / 2)
            def p(im, d):
                for off, shadow in ((S, True), (0, False)):
                    x = x0 + 4 + off
                    for c, s in runs:
                        k = [int(c[j:j + 2], 16) / 255 for j in (0, 2, 4)] + [col[3]] if c else col
                        d.text((x, off + im.size[1] / 2), s, font=ft, fill=(0, 0, 0, int(200 * a)) if shadow else rgba(k, a), anchor="lm")
                        x += ft.getlength(s)
            layer((box[0] - 4, box[1], box[2] + 6, box[3]), cs, p)
    return img

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out"); ap.add_argument("--view", default="guide"); ap.add_argument("--theme", default="native")
    ap.add_argument("--set", action="append", default=[]); ap.add_argument("--scale", type=int, default=2)
    ap.add_argument("--bright", action="store_true", help="bright backdrop, to check readability")
    a = ap.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        fm, dl = os.path.join(tmp, "f.lua"), os.path.join(tmp, "d.txt")
        metrics(fm)
        r = subprocess.run(["lua5.1", "tools/ui/preview.lua", fm, dl, a.view, a.theme] + a.set, cwd=ROOT)
        if r.returncode: sys.exit(r.returncode)
        lines = open(dl, encoding="utf-8", errors="replace").read().splitlines()
    bg = ((226, 214, 170), (190, 200, 150)) if a.bright else ((74, 84, 62), (92, 78, 54))
    draw(lines, a.scale, bg).convert("RGB").save(a.out)

if __name__ == "__main__":
    main()
