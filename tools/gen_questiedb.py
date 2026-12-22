#!/usr/bin/env python3
# QuestRoute: tools/gen_questiedb.py (GPL-3.0, development tool, not shipped in the addon zip)
#
# Builds Data/QDB_Quest.lua, QDB_NPC.lua, QDB_Obj.lua and QDB_Item.lua from QuestieDB's
# Forever export. Only the Forever flavor is read.
#
#   1. In a QuestieDB checkout (https://github.com/Questie/QuestieDB, GPL-3.0):
#        ./tools/lua-binary/linux-x64/lua tools/export-forever.lua --include-authored
#   2. python3 tools/gen_questiedb.py /path/to/QuestieDB [/path/to/QuestRoute]
#
# Needs the Python package lupa (a Lua runtime) to read the exported Lua tables.
# Inputs: src/corrections/Forever/combined/forever{Quest,Npc,Object,Item}DB.lua,
# support/Forever/Zones/{areaIdToUiMapId,subZoneToParentZone,dungeons}.lua and
# support/Forever/QuestXP/xpDB-traces.lua.
#
# Spawns are clustered: a spawn joins the nearest area whose centre is within 3% of the
# map, else starts a new one; at most six areas per map (largest first) and three maps
# per target (most spawns first). Coordinates are uiMap 0..1, rounded to 3 decimals.
import os
import re
import subprocess
import sys

from lupa import luajit21 as lupa_mod

QDB = os.path.abspath(sys.argv[1])
OUT = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), '..'))
RADIUS, MAX_AREAS, MAX_MAPS = 3.0, 6, 3

lua = lupa_mod.LuaRuntime(unpack_returned_tuples=True)


def read(path):
    with open(os.path.join(QDB, path), encoding='utf-8') as f:
        return f.read()


def to_py(t):
    """Lua table -> dict (keys as Python ints/strs), recursively."""
    if lupa_mod.lua_type(t) != 'table':
        return t
    return {k: to_py(v) for k, v in t.items()}


def seq(t):
    """dict with 1..n keys (holes allowed) -> list of values in key order."""
    if not isinstance(t, dict):
        return []
    return [t[k] for k in sorted(k for k in t if isinstance(k, int))]


def ids(v):
    # sorted, unique, positive (a negative id in a prerequisite group means "not done": dropped)
    return sorted({int(x) for x in seq(v) if isinstance(x, (int, float)) and x > 0})


def ordered(v):
    # prerequisite lists keep QuestieDB's order; duplicates and negative ids dropped
    out = []
    for x in seq(v):
        if isinstance(x, (int, float)) and x > 0 and int(x) not in out:
            out.append(int(x))
    return out


def export(kind, var):
    # one row per line (var[id]={...}); loaded in chunks (LuaJIT caps constants per chunk)
    rows = [l for l in read('src/corrections/Forever/combined/forever%sDB.lua' % kind).split('\n')
            if l.startswith(var + '[')]
    tbl = lua.eval('{}')
    for i in range(0, len(rows), 1500):
        lua.execute('local %s = ...\n' % var + '\n'.join(rows[i:i + 1500]), tbl)
    return to_py(tbl)


def bracket_table(path, var):
    src = read(path)
    m = re.search(re.escape(var) + r'\s*=\s*\[\[(.*?)\]\]', src, re.S)
    return to_py(lua.execute(m.group(1))) if m else {}


print('loading QuestieDB Forever export from', QDB)
quests = export('Quest', 'quest')
npcs = export('Npc', 'npc')
objs = export('Object', 'object')
items = export('Item', 'item')
area_ui = bracket_table('support/Forever/Zones/areaIdToUiMapId.lua', 'ZoneDB.private.areaIdToUiMapId')
area_ui_over = bracket_table('support/Forever/Zones/areaIdToUiMapId.lua', 'ZoneDB.private.areaIdToUiMapIdOverride')
sub_parent = bracket_table('support/Forever/Zones/subZoneToParentZone.lua', 'ZoneDB.private.subZoneToParentZone')
sub_parent_over = bracket_table('support/Forever/Zones/subZoneToParentZone.lua', 'ZoneDB.private.subZoneToParentZoneOverride')

# dungeons.lua is code: run it with small stand-ins for the loader and client API
dsrc = read('support/Forever/Zones/dungeons.lua')
dungeons = to_py(lua.execute('''
local ZoneDB = { private = {}, zoneIDs = setmetatable({}, { __index = function() return 0 end }) }
local Expansions = setmetatable({}, { __index = function() return 0 end })
local mods = { ZoneDB = ZoneDB, Expansions = Expansions }
local QuestieLoader = { ImportModule = function(_, n) return mods[n] or setmetatable({}, { __index = function() return 0 end }) end }
local function UnitFactionGroup() return "Alliance" end
local f = assert(loadstring(...))
setfenv(f, setmetatable({ QuestieLoader = QuestieLoader, UnitFactionGroup = UnitFactionGroup }, { __index = _G }))
f()
return ZoneDB.private.dungeons
''', dsrc)) or {}

dungeon_areas = set()
for a, e in dungeons.items():
    if isinstance(a, int):
        dungeon_areas.add(a)
        if isinstance(e, dict):
            dungeon_areas.update(ids(e.get(2)))
print('dungeons', len(dungeon_areas))
xp = {}
# Forever traces first, then QuestieDB's Forever classic XP table for quests the traces lack
for m in re.finditer(r'\[(\d+)\]\s*=\s*\{\s*(-?\d+)\s*,\s*(-?\d+)\s*\}', read('support/Forever/QuestXP/xpDB-classic.lua')):
    xp[int(m.group(1))] = int(m.group(3))
for m in re.finditer(r'QuestXP\.db\[(\d+)\]\s*=\s*\{\s*(-?\d+)\s*,\s*(-?\d+)\s*\}', read('support/Forever/QuestXP/xpDB-traces.lua')):
    xp[int(m.group(1))] = int(m.group(3))


def ui_map(area):
    seen = set()
    while area and area not in seen:
        seen.add(area)
        if area in area_ui_over:
            return area_ui_over[area] or None
        if area in area_ui:
            return area_ui[area] or None
        area = sub_parent_over.get(area) or sub_parent.get(area)
    return None


def fmt(v):
    s = ('%.3f' % v).rstrip('0').rstrip('.')
    return s if s not in ('-0', '') else '0'


def cluster(spawns):
    """{areaId: [[x,y],...]} -> flat [map, x, y, ...] list of clustered areas."""
    per_map = {}
    for area in sorted(k for k in spawns if isinstance(k, int)):
        m = ui_map(area)
        if not m:
            continue
        for p in seq(spawns[area]):
            pp = seq(p)
            if len(pp) >= 2 and pp[0] is not None and pp[1] is not None and pp[0] >= 0 and pp[1] >= 0:
                per_map.setdefault(m, []).append((float(pp[0]), float(pp[1])))
    maps = sorted(per_map.items(), key=lambda kv: -len(kv[1]))[:MAX_MAPS]
    out = []
    for m, pts in maps:
        cl = []  # [sumx, sumy, n]
        for x, y in pts:
            best, bd = None, None
            for c in cl:
                d = ((c[0] / c[2] - x) ** 2 + (c[1] / c[2] - y) ** 2) ** 0.5
                if d <= RADIUS and (bd is None or d < bd):
                    best, bd = c, d
            if best:
                best[0] += x; best[1] += y; best[2] += 1
            else:
                cl.append([x, y, 1])
        cl.sort(key=lambda c: -c[2])
        for c in cl[:MAX_AREAS]:
            out += [m, c[0] / c[2] / 100, c[1] / c[2] / 100]
    return out


def flat(points):
    return ','.join(str(v) if i % 3 == 0 else fmt(v) for i, v in enumerate(points))


def join(v):
    return ','.join(str(x) for x in v)


# PvP quests: sorted under a battleground (Alterac Valley 2597, Warsong Gulch 3277, Arathi Basin 3358)
# or under Forever's Darkspear Islands PvP zone (areas mapped to uiMap 2524); or a Field of Honor week
PVP_AREAS = {2597, 3277, 3358}
QUEST_KEYS = ['l', 'm', 'r', 'c', 'xp', 'p', 'g', 'x', 'd', 'pv', 'z', 'sn', 'so', 'en', 'eo', 'on', 'oo', 'oi', 'te']
used_npc, used_obj, used_item, starter_npc, named_npc = set(), set(), set(), set(), set()
q_out, givers = {}, {}
for qid in sorted(k for k in quests if isinstance(k, int)):
    q = quests[qid]
    name = q.get(1)
    if not isinstance(name, str):
        continue
    f = {}
    if isinstance(q.get(5), int) and q[5] > 0: f['l'] = q[5]
    if isinstance(q.get(4), int) and q[4] > 0: f['m'] = q[4]
    if isinstance(q.get(6), int) and q[6] != 0: f['r'] = q[6]
    if isinstance(q.get(7), int) and q[7] != 0: f['c'] = q[7]
    if qid in xp and xp[qid] > 0: f['xp'] = xp[qid]
    for key, col in (('p', 13), ('g', 12), ('x', 16)):
        v = ordered(q.get(col))
        if v: f[key] = join(v)
    zone = q.get(17)
    if isinstance(zone, int) and (zone in PVP_AREAS or (zone > 0 and ui_map(zone) == 2524)) or name.startswith('Field of Honor'):
        f['pv'] = 1
    if isinstance(zone, int) and zone > 0:
        zm = ui_map(zone)
        if zone in dungeon_areas:
            f['d'] = 1
        if zm: f['z'] = zm
    sb, fb = q.get(2) or {}, q.get(3) or {}
    sn, so, en, eo = ids(sb.get(1)), ids(sb.get(2)), ids(fb.get(1)), ids(fb.get(2))
    if sn: f['sn'] = join(sn)
    if so: f['so'] = join(so)
    if en: f['en'] = join(en)
    if eo: f['eo'] = join(eo)
    ob = q.get(10) or {}
    on = [int(seq(o)[0]) for o in seq(ob.get(1)) if seq(o)]
    for kc in seq(ob.get(5)):
        kk = seq(kc)
        if kk:
            on += ids(kk[0])
    oo = [int(seq(o)[0]) for o in seq(ob.get(2)) if seq(o)]
    oi = [int(seq(o)[0]) for o in seq(ob.get(3)) if seq(o)]
    on, oo, oi = sorted(set(on)), sorted(set(oo)), sorted(set(oi))
    if on: f['on'] = join(on)
    if oo: f['oo'] = join(oo)
    if oi: f['oi'] = join(oi)
    te = q.get(9)
    if isinstance(te, dict) and isinstance(te.get(2), dict):
        pts = cluster(te[2])
        if pts: f['te'] = flat(pts)
    used_npc.update(sn, en, on); used_obj.update(so, eo, oo); used_item.update(oi)
    named_npc.update(on)
    starter_npc.update(sn)
    q_out[qid] = name + ''.join('\t%s=%s' % (k, f[k]) for k in QUEST_KEYS if k in f)
    gm = set()
    for sid in sn:
        sp = (npcs.get(sid) or {}).get(7)
        if isinstance(sp, dict):
            for a in sp:
                m = ui_map(a)
                if m: gm.add(m)
    for sid in so:
        sp = (objs.get(sid) or {}).get(4)
        if isinstance(sp, dict):
            for a in sp:
                m = ui_map(a)
                if m: gm.add(m)
    for m in gm:
        givers.setdefault(m, []).append(qid)

# items that objectives need: where they drop
item_out, item_names = {}, {}
for iid in sorted(used_item):
    it = items.get(iid)
    if not it:
        continue
    n, o = ordered(it.get(2))[:10], ordered(it.get(3))[:10]  # QuestieDB's order, at most ten sources each
    parts = []
    if n: parts.append('n=' + join(n))
    if o: parts.append('o=' + join(o))
    used_npc.update(n); used_obj.update(o); named_npc.update(n)
    if parts:
        item_out[iid] = '\t'.join(parts)
        if isinstance(it.get(1), str):
            item_names[iid] = it[1]  # tooltip names: objective items that have drop sources

npc_out, npc_names, npc_fac = {}, {}, {}
for nid in sorted(used_npc):
    n = npcs.get(nid)
    if not n:
        continue
    if nid in starter_npc and n.get(13) in ('A', 'H'):
        npc_fac[nid] = n[13]
    sp = n.get(7)
    pts = cluster(sp) if isinstance(sp, dict) else []
    if pts:
        npc_out[nid] = flat(pts)
    if nid in named_npc and isinstance(n.get(1), str):
        npc_names[nid] = n[1]  # tooltip names: objective mobs and item droppers
obj_out = {}
for oid in sorted(used_obj):
    o = objs.get(oid)
    if not o:
        continue
    sp = o.get(4)
    pts = cluster(sp) if isinstance(sp, dict) else []
    if pts:
        obj_out[oid] = flat(pts)

try:
    commit = subprocess.run(['git', '-C', QDB, 'rev-parse', 'HEAD'], capture_output=True, text=True).stdout.strip()
except OSError:
    commit = ''
toc = read('QuestieDB.toc')
version = (re.search(r'^## Version:\s*(\S+)', toc, re.M) or [None, '?'])[1]

HEAD = '''-- GENERATED by tools/gen_questiedb.py. Do not edit by hand.
-- Source: QuestieDB %s (Forever flavor only), commit %s,
--   https://github.com/Questie/QuestieDB. GPL-3.0. Data by the QuestieDB / Questie contributors
--   (Logonz, Muehe, TheCrux (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else).
--   Quest, NPC, object and item names are Blizzard Entertainment's.
-- Coordinates are uiMap 0..1 positions from QuestieDB's Forever data and Forever support map
-- tables; objective spawns are clustered. No Era/Classic inputs. See THIRD_PARTY.md.
local ADDON, ns = ...
''' % (version, commit)


def lstr(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', ' ') + '"'


def block(var, d):
    return var + ' = {\n' + ''.join('[%d]=%s,\n' % (k, lstr(d[k])) for k in sorted(d)) + '}\n'


def write(name, body):
    with open(os.path.join(OUT, 'Data', name), 'w', encoding='utf-8', newline='\n') as f:
        f.write(HEAD + body)


write('QDB_Quest.lua', 'ns.QDB_VERSION, ns.QDB_COMMIT = "%s", "%s"\n' % (version, commit)
      + block('ns.QDBQuest', q_out)
      + block('ns.QDBGivers', {m: join(sorted(v)) for m, v in givers.items()}))
write('QDB_NPC.lua', block('ns.QDBNPC', npc_out)
      + 'ns.QDBNPCFaction = {' + ','.join('[%d]="%s"' % (k, npc_fac[k]) for k in sorted(npc_fac)) + '}\n')
write('QDB_Obj.lua', block('ns.QDBObj', obj_out))
write('QDB_Item.lua', block('ns.QDBItem', item_out)
      + 'ns.QDBName = { n = {\n' + ''.join('[%d]=%s,\n' % (k, lstr(npc_names[k])) for k in sorted(npc_names))
      + '}, i = {\n' + ''.join('[%d]=%s,\n' % (k, lstr(item_names[k])) for k in sorted(item_names)) + '} }\n')
print('quests %d, npcs %d, objects %d, items %d, giver maps %d' % (len(q_out), len(npc_out), len(obj_out), len(item_out), len(givers)))
