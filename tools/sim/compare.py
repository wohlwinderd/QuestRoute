#!/usr/bin/env python3
"""Compare routing variants over all races and several seeds.

  python3 tools/sim/compare.py base "--set=db.trips=false" new "" --seeds 1,2,3

Each variant is a name and its sim.lua flags (quoted, may be empty). The first is the
reference. Runs are paired (same race, same seed); "+-" is the standard error of the mean
difference, so a change smaller than about twice that is noise. Uses luajit when installed.
"""
import argparse, os, shlex, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
RACES = ["Human WARRIOR", "Orc WARRIOR", "NightElf HUNTER", "Tauren DRUID", "HighOrder WARRIOR", "Windshaper WARRIOR",
         "Dwarf PALADIN", "Scourge PRIEST", "Gnome MAGE", "Troll SHAMAN"]
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--seeds", default="1"); ap.add_argument("--races", type=int, default=10)
    ap.add_argument("--level", default="60"); ap.add_argument("--hours", default="170")
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    a, rest = ap.parse_known_args()
    # flags may start with "--": take the variants as (name, flags) pairs in order
    if len(rest) % 2: sys.exit("give NAME FLAGS pairs")
    variants = [(rest[i], shlex.split(rest[i + 1])) for i in range(0, len(rest), 2)]
    lua = shutil.which("luajit") or "lua5.1"
    keys = [(r, s) for s in a.seeds.split(",") for r in RACES[:a.races]]
    def run(j):
        (name, fl), (race, seed) = j
        p = subprocess.run([lua, "tools/sim/sim.lua", *race.split(), a.level, a.hours, "--line", "--seed=" + seed, *fl], capture_output=True, text=True)
        c = [x.strip() for x in p.stdout.strip().split("|")]
        if len(c) < 20: sys.exit(f"{name} {race} seed {seed}: {p.stderr[-500:] or p.stdout[-500:]}")
        return name, (race, seed), c
    got = {v[0]: {} for v in variants}
    with ThreadPoolExecutor(a.jobs) as ex:
        for name, k, c in ex.map(run, [(v, k) for v in variants for k in keys]): got[name][k] = c
    ref = got[variants[0][0]]
    print("| Variant | Mean hours | Change | +- | Faster | Worst | h@20 | h@40 | Travel | Turn-ins | Abandons | Enemy city | Loops | Stuck | Reached |")
    print("|" + "---|" * 15)
    for name, _ in variants:
        g = got[name]; n = len(keys)
        d = [float(g[k][3]) - float(ref[k][3]) for k in keys]
        m = sum(d) / n; se = (sum((x - m) ** 2 for x in d) / max(1, n - 1) / n) ** .5
        num = lambda i: sum(float(g[k][i].rstrip("%")) if g[k][i] != "-" else float(a.hours) for k in keys) / n
        base = sum(float(ref[k][3]) for k in keys) / n
        print(f"| {name} | {num(3):.1f} | {100*m/base:+.1f}% | {100*se/base:.1f}% | {sum(x < 0 for x in d)}/{n} | {max(float(g[k][3]) for k in keys):.0f} | {num(5):.1f} | {num(7):.1f} | {num(8):.0f}% | {num(13):.0f} | {num(16):.0f} | {num(17):.1f} | {num(18):.1f} | {num(19):.1f} | {sum(g[k][2] == a.level for k in keys)}/{n} |")
if __name__ == "__main__":
    main()
