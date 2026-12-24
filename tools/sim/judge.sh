#!/usr/bin/env bash
# tools/sim/judge.sh [maxLevel] [maxHours] [--noflights] [--nohearth] [--nomount]: run the simulator for
# every race and print a markdown table. Run from the addon folder. Needs lua5.1 or luajit.
set -u
MAXL=${1:-60}; MAXH=${2:-150}; shift $(( $# < 2 ? $# : 2 )); EXTRA=("$@")
echo "| Character | Level | Hours | h@10 | h@20 | h@30 | h@40 | Travel | Flight paths | Rides | Ride h | Hearths/binds | Turn-ins | Empty zone | Zone hops | Abandons | Enemy city | Loops/no-ops | Stuck |"
echo "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"
# One process per CPU core (JOBS=N to change it); rows are printed in the order of the list.
export LUA
LUA=$(command -v luajit || echo lua5.1)
printf '%s\n' "Human WARRIOR" "Dwarf PALADIN" "Gnome MAGE" "NightElf HUNTER" "Orc WARRIOR" "Troll SHAMAN" "Scourge PRIEST" "Tauren DRUID" "HighOrder WARRIOR" "Windshaper WARRIOR" |
	xargs -P "${JOBS:-$(nproc)}" -I{} bash -c 'n=$1; shift; set -- $n "$@"; "$LUA" tools/sim/sim.lua "$@" --line || echo "| $n | error |"' _ {} "$MAXL" "$MAXH" ${EXTRA[@]+"${EXTRA[@]}"} |
	awk -F'|' 'BEGIN { split("Human Dwarf Gnome NightElf Orc Troll Scourge Tauren HighOrder Windshaper", o, " ") }
		{ split($2, a, " "); row[a[1]] = $0 } END { for (i = 1; i <= 10; i++) print row[o[i]] }'
