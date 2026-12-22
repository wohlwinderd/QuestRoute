#!/usr/bin/env bash
# tools/sim/judge.sh [maxLevel] [maxHours] [--noflights] [--nohearth] [--nomount]: run the simulator for
# every race and print a markdown table. Run from the addon folder. Needs lua5.1.
set -u
MAXL=${1:-60}; MAXH=${2:-150}; shift $(( $# < 2 ? $# : 2 )); EXTRA=("$@")
echo "| Character | Level | Hours | h@10 | h@20 | h@30 | h@40 | Travel | Flight paths | Rides | Ride h | Hearths/binds | Turn-ins | Empty zone | Zone hops | Abandons | Enemy city | Loops/no-ops | Stuck |"
echo "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"
# One process per CPU core; rows are printed in the order of the list.
export MAXL MAXH
run() { local r=$1 c=$2; shift 2; lua5.1 tools/sim/sim.lua "$r" "$c" "$MAXL" "$MAXH" --line "$@" || echo "| $r $c | error |"; }
export -f run
TMP=$(mktemp -d)
i=0
for rc in "Human WARRIOR" "Dwarf PALADIN" "Gnome MAGE" "NightElf HUNTER" "Orc WARRIOR" "Troll SHAMAN" "Scourge PRIEST" "Tauren DRUID" "HighOrder WARRIOR" "Windshaper WARRIOR"; do
	printf '%s\0' "$TMP/$i" "$rc"; i=$((i + 1))
done | xargs -0 -n 2 -P "${JOBS:-$(nproc)}" bash -c 'out=$1; set -- $2 "${@:3}"; run "$@" > "$out"' _ 2>&1
