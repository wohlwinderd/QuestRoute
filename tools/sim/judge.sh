#!/usr/bin/env bash
# tools/sim/judge.sh [maxLevel] [maxHours] [--noflights] [--nohearth] [--nomount]: run the simulator for
# every race and print a markdown table. Run from the addon folder. Needs lua5.1.
set -u
MAXL=${1:-60}; MAXH=${2:-150}; shift $(( $# < 2 ? $# : 2 )); EXTRA=("$@")
echo "| Character | Level | Hours | h@10 | h@20 | h@30 | h@40 | Travel | Flight paths | Rides | Ride h | Hearths/binds | Turn-ins | Empty zone | Zone hops | Abandons | Enemy city | Loops/no-ops | Stuck |"
echo "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"
for rc in "Human WARRIOR" "Dwarf PALADIN" "Gnome MAGE" "NightElf HUNTER" "Orc WARRIOR" "Troll SHAMAN" "Scourge PRIEST" "Tauren DRUID" "HighOrder WARRIOR" "Windshaper WARRIOR"; do
	set -- $rc
	lua5.1 tools/sim/sim.lua "$1" "$2" "$MAXL" "$MAXH" --line "${EXTRA[@]}" || echo "| $1 $2 | error |"
done
