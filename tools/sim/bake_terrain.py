#!/usr/bin/env python3
"""Turn Shortest Path Forever's walking maps into a coarse walking grid for the simulator.

Usage:  python3 -I tools/sim/bake_terrain.py PATH/TO/shortest-path-forever

Reads (never runs) the Nav/NavM*.lua data files of a Shortest Path Forever checkout
(https://github.com/cjber/shortest-path-forever, GPL-3.0, Copyright (C) 2026 Cillian
Berragan), and writes tools/sim/terrain/M.bin for Eastern Kingdoms (0) and Kalimdor (1).
The output is a local cache: it is git-ignored and not shipped with QuestRoute.

Only each cell's surface (blocked / ground / water) and its outgoing steps to the eight
neighbours are used; floors, bridges, caves and drops are left out, so tunnels and
multi-level towns are walked as their ground level. Cells are merged FACTOR x FACTOR:
a coarse cell links to its neighbour when any of its fine cells steps across.

M.bin: "QRT1", then little-endian int32 GX, GY, then float64 x0, y0, cs (yards, in
UnitPosition's frame: x north, y west), then GX*GY bytes of step masks (bit d = step
DX[d], DY[d]) and GX*GY bytes of flags (1 walkable, 2 mostly water), coarse cell
(gx, gy) at index gx*GY + gy.
"""
import base64, os, re, struct, sys, zlib
import numpy as np

FACTOR = 4
TILE = 1600.0 / 3
DX = [1, -1, 0, 0, 1, 1, -1, -1]
DY = [0, 0, 1, -1, 1, -1, 1, -1]
ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
B64 = {ord(c): i for i, c in enumerate(ALPHA)}
GRID_RE = re.compile(r'^data\.packed\.grid\[(\d+)\] = \{(.*)\}\s*$')
STR_RE = re.compile(r'"([A-Za-z0-9+/=]*)"')

def header(path):
    text = open(path, encoding="utf-8").read()
    h = {}
    for k in ("cx0", "cy0", "nx", "ny", "cells", "format"):
        m = re.search(r"^\s*%s = (-?\d+)," % k, text, re.M)
        h[k] = int(m.group(1))
    return h

def num(s, i, width):
    v = 0
    for j in range(width):
        v = v * 64 + B64[s[i + j]]
    return v

def decode_directed(s, n_cells):
    """Directed grid (format 4): palette, then cell symbols with run lengths."""
    val = np.zeros(n_cells, np.uint8)
    mask = np.zeros(n_cells, np.uint8)
    count = B64[s[0]]
    palette = [num(s, 1 + e * 2, 2) for e in range(count)]
    i, n, v, m = 1 + count * 2, 0, 0, 0
    while i < len(s) and n < n_cells:
        sym = B64[s[i]]; i += 1
        if sym >= 48:
            r = min(sym - 47, n_cells - n)
            val[n:n + r], mask[n:n + r] = v, m
            n += r
        else:
            if sym == 47:
                code = num(s, i, 2); i += 2
            else:
                code = palette[sym]
            v, m = code // 256, code % 256
            val[n], mask[n] = v, m
            n += 1
    return val, mask

def bake(spf, mapid, outdir):
    navdir = os.path.join(spf, "Nav")
    h = header(os.path.join(navdir, "Nav%d.lua" % mapid))
    assert h["format"] >= 4, "only the directed grid (format 4) is read"
    C, nx, ny = h["cells"], h["nx"], h["ny"]
    GX, GY = nx * C, ny * C
    val = np.zeros((GX, GY), np.uint8)
    mask = np.zeros((GX, GY), np.uint8)
    files = sorted(f for f in os.listdir(navdir) if re.match(r"Nav%d_\d+\.lua$" % mapid, f))
    clusters = 0
    for f in files:
        for line in open(os.path.join(navdir, f), encoding="utf-8"):
            m = GRID_RE.match(line)
            if not m:
                continue
            k = int(m.group(1)) - 1
            raw = b"".join(zlib.decompress(base64.b64decode(b)) for b in STR_RE.findall(m.group(2)))
            v, mk = decode_directed(raw, C * C)
            cx, cy = divmod(k, ny)
            val[cx * C:(cx + 1) * C, cy * C:(cy + 1) * C] = v.reshape(C, C)
            mask[cx * C:(cx + 1) * C, cy * C:(cy + 1) * C] = mk.reshape(C, C)
            clusters += 1
    # coarse grid
    cGX, cGY = -(-GX // FACTOR), -(-GY // FACTOR)
    walk = val != 0
    gx, gy = np.nonzero(walk)
    cflag = np.zeros((cGX, cGY), np.uint8)
    cflag[gx // FACTOR, gy // FACTOR] = 1
    water = np.zeros((cGX, cGY), np.int32); ground = np.zeros((cGX, cGY), np.int32)
    np.add.at(water, (gx // FACTOR, gy // FACTOR), (val[gx, gy] == 2).astype(np.int32))
    np.add.at(ground, (gx // FACTOR, gy // FACTOR), (val[gx, gy] != 2).astype(np.int32))
    cflag[(water > ground) & (cflag == 1)] |= 2
    cmask = np.zeros((cGX, cGY), np.uint8)
    for d in range(8):
        sel = walk & ((mask >> d) & 1).astype(bool)
        sx, sy = np.nonzero(sel)
        tx, ty = sx + DX[d], sy + DY[d]
        ok = (tx >= 0) & (ty >= 0) & (tx < GX) & (ty < GY)
        sx, sy, tx, ty = sx[ok], sy[ok], tx[ok], ty[ok]
        ok = walk[tx, ty]
        sx, sy, tx, ty = sx[ok], sy[ok], tx[ok], ty[ok]
        csx, csy, ctx, cty = sx // FACTOR, sy // FACTOR, tx // FACTOR, ty // FACTOR
        cross = (csx != ctx) | (csy != cty)
        csx, csy, ctx, cty = csx[cross], csy[cross], ctx[cross], cty[cross]
        ddx, ddy = ctx - csx, cty - csy
        for cd in range(8):
            pick = (ddx == DX[cd]) & (ddy == DY[cd])
            cmask[csx[pick], csy[pick]] |= np.uint8(1 << cd)
    cs = TILE / C * FACTOR
    x0, y0 = h["cx0"] * TILE, h["cy0"] * TILE
    os.makedirs(outdir, exist_ok=True)
    out = os.path.join(outdir, "%d.bin" % mapid)
    with open(out, "wb") as fh:
        fh.write(b"QRT1" + struct.pack("<ii", cGX, cGY) + struct.pack("<ddd", x0, y0, cs))
        fh.write(cmask.tobytes(order="C"))
        fh.write(cflag.tobytes(order="C"))
    print("map %d: %d clusters, coarse %dx%d cells of %.1f yd, %d walkable -> %s"
          % (mapid, clusters, cGX, cGY, cs, int((cflag & 1).sum()), out))

def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    spf = sys.argv[1]
    outdir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "terrain")
    for mapid in (0, 1):
        bake(spf, mapid, outdir)

if __name__ == "__main__":
    main()
