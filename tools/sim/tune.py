#!/usr/bin/env python3
"""Search QuestRoute's routing settings with the simulator (coordinate descent).

Usage (from the addon folder):  python3 tools/sim/tune.py [--hours 150] [--jobs 4] [--needscale 1.0]

For each setting in SPACE, try its other values with every other setting at the best
found so far. A value is kept only if, over all races, the mean hours to 60 drops by at
least MIN_GAIN, at least MIN_WINS of the races get faster, no race is sent into an enemy
capital and no race gets more loops / no-op steps than LOOP_SLACK above the incumbent.
A race that misses 60 within the hour cap scores cap + 5 h per missing level.
Prints a markdown log and the best settings as --set flags.
"""
import argparse, itertools, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

RACES = [("Human", "WARRIOR"), ("Dwarf", "PALADIN"), ("Gnome", "MAGE"), ("NightElf", "HUNTER"),
         ("Orc", "WARRIOR"), ("Troll", "SHAMAN"), ("Scourge", "PRIEST"), ("Tauren", "DRUID")]

# setting -> values to try; the first value is QuestRoute's default
SPACE = {
    "HUB_YD": [120, 90, 160],
    "LEG_RADIUS": [700, 500, 900, 1100],
    "GROUP_YD": [150, 100, 220],
    "ABOVE_DO": [2, 1, 3],
    "ANCHOR_D0": [150, 75, 300],
    "ANCHOR_CAP": [6, 4, 10],
    "TURNIN_W": [1, 2],
    "BIND_FAR_YD": [400, 300, 600],
    "db.routeBand": [2, 1, 3],
    "db.maxOffers": [8, 4, 12],
}
MIN_GAIN = 0.005   # 0.5% of mean hours
MIN_WINS = 5       # of 8 races
LOOP_SLACK = 3

def run_one(race, cls, cfg, hours, extra):
    cmd = ["lua5.1", "tools/sim/sim.lua", race, cls, "60", str(hours), "--line"] + extra
    cmd += ["--set=%s=%s" % (k, v) for k, v in sorted(cfg.items())]
    out = subprocess.run(cmd, capture_output=True, text=True, timeout=1800).stdout.strip()
    cols = [c.strip() for c in out.strip("|").split("|")]
    if len(cols) < 19 or not cols[1].isdigit():
        return {"level": 0, "hours": hours, "enemy": 99, "loops": 99, "raw": out}
    return {"level": int(cols[1]), "hours": float(cols[2]), "enemy": int(cols[16]), "loops": int(cols[17])}

cache = {}
def evaluate(cfg, hours, jobs, extra):
    key = tuple(sorted(cfg.items()))
    if key in cache:
        return cache[key]
    with ThreadPoolExecutor(jobs) as ex:
        res = list(ex.map(lambda rc: run_one(rc[0], rc[1], cfg, hours, extra), RACES))
    for r in res:
        r["score"] = r["hours"] if r["level"] >= 60 else hours + 5 * (60 - r["level"])
    cache[key] = res
    return res

def mean(res): return sum(r["score"] for r in res) / len(res)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--hours", type=int, default=150)
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--needscale", type=float, default=None)
    ap.add_argument("--only", default=None, help="comma-separated settings to search")
    a = ap.parse_args()
    extra = ["--needscale=%s" % a.needscale] if a.needscale else []
    space = {k: v for k, v in SPACE.items() if not a.only or k in a.only.split(",")}
    best = {}
    base = evaluate(best, a.hours, a.jobs, extra)
    print("| Change | Mean h to 60 | vs best | Races faster | Enemy city | Max loops | Kept |")
    print("|---|---|---|---|---|---|---|")
    print("| defaults | %.2f | | | %d | %d | |" % (mean(base), sum(r["enemy"] for r in base), max(r["loops"] for r in base)))
    sys.stdout.flush()
    cur = base
    for k, values in space.items():
        for v in values[1:]:
            cfg = dict(best); cfg[k] = v
            res = evaluate(cfg, a.hours, a.jobs, extra)
            gain = (mean(cur) - mean(res)) / mean(cur)
            wins = sum(1 for r, c in zip(res, cur) if r["score"] < c["score"])
            enemy = sum(r["enemy"] for r in res)
            loopsOK = all(r["loops"] <= c["loops"] + LOOP_SLACK for r, c in zip(res, cur))
            keep = gain >= MIN_GAIN and wins >= MIN_WINS and enemy == 0 and loopsOK
            print("| %s=%s | %.2f | %+.1f%% | %d/8 | %d | %d | %s |" % (k, v, mean(res), -100 * gain, wins, enemy,
                  max(r["loops"] for r in res), "yes" if keep else ""))
            sys.stdout.flush()
            if keep:
                best, cur = cfg, res
    print()
    print("Best: %.2f h mean (defaults %.2f h, %+.1f%%)" % (mean(cur), mean(base), -100 * (mean(base) - mean(cur)) / mean(base)))
    print("Per race: " + ", ".join("%s %.1f->%.1f" % (rc[0], b["score"], c["score"]) for rc, b, c in zip(RACES, base, cur)))
    print("Flags: " + " ".join("--set=%s=%s" % kv for kv in sorted(best.items())))

if __name__ == "__main__":
    main()
