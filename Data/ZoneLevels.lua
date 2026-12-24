-- QuestRoute: Data/ZoneLevels.lua
-- WoW: Forever 1-60 questing zone level ranges, ordered by min, then max, then name.
-- Research date: 1 December 2026. min/max since 1.20.0: the Mobalytics WoW: Forever zone map
-- (guides/zone-map-level-ranges, Dec 2026) where it gives a range; clientMin/clientMax keep the
-- in-game group finder range it replaced. Zephras Isle, the Riverglades, Shen'dralas, Burning
-- Steppes and Mount Hyjal (the map shows only "60") keep their earlier ranges. Sources and discrepancies: /workspace/questroute-research/zone-levels-notes.md
-- (a copy of the notes is not shipped in the zip).
--
-- confidence: confirmed (official Blizzard/Wowhead Forever, or client group finder 1.60.1.70938),
--   player-reported, or unverified. Classic Era / SoD / Retail numbers are never used as fact.
-- source: official, client, player, or older-client.
-- faction: Alliance, Horde, Contested, or Both — relevance for suggestions, not exclusivity
-- (Forever continents are open to both factions).
local ADDON, ns = ...

ns.ZoneLevels = {
	{ name="Zephras Isle", min=1, max=12, faction="Both", continent="Skywall", mapID=2521, confidence="confirmed", source="official", note="Official / Wowhead Forever (Serenal, 21 Nov 2026) is 1-12. Group finder / WarcraftMaps client lists 1-14." },
	{ name="Dun Morogh", min=1, max=10, clientMin=1, clientMax=14, faction="Alliance", continent="EK", mapID=1426, confidence="confirmed", source="client" },
	{ name="Durotar", min=1, max=10, clientMin=1, clientMax=14, faction="Horde", continent="Kalimdor", mapID=1411, confidence="confirmed", source="client", note="CMaNGOS Classic 1.12 Horde quest levels in QuestRoute also span 1-14." },
	{ name="Elwynn Forest", min=1, max=10, clientMin=1, clientMax=14, faction="Alliance", continent="EK", mapID=1429, confidence="confirmed", source="client" },
	{ name="Mulgore", min=1, max=10, clientMin=1, clientMax=14, faction="Horde", continent="Kalimdor", mapID=1412, confidence="confirmed", source="client" },
	{ name="Teldrassil", min=1, max=10, clientMin=1, clientMax=14, faction="Alliance", continent="Kalimdor", mapID=1438, confidence="confirmed", source="client" },
	{ name="Tirisfal Glades", min=1, max=10, clientMin=1, clientMax=14, faction="Horde", continent="EK", mapID=1420, confidence="confirmed", source="client" },
	{ name="Darkshore", min=10, max=20, clientMin=8, clientMax=24, faction="Alliance", continent="Kalimdor", mapID=1439, confidence="confirmed", source="client" },
	{ name="Loch Modan", min=10, max=20, clientMin=8, clientMax=24, faction="Alliance", continent="EK", mapID=1432, confidence="confirmed", source="client" },
	{ name="Silverpine Forest", min=10, max=20, clientMin=8, clientMax=24, faction="Horde", continent="EK", mapID=1421, confidence="confirmed", source="client" },
	{ name="Westfall", min=10, max=20, clientMin=8, clientMax=24, faction="Alliance", continent="EK", mapID=1436, confidence="confirmed", source="client" },
	{ name="The Barrens", min=10, max=25, clientMin=8, clientMax=30, faction="Horde", continent="Kalimdor", mapID=1413, confidence="confirmed", source="client", note="CMaNGOS Classic 1.12 Horde data in QuestRoute spans quest levels 10-33; Forever group finder is wider at the bottom (8) and slightly tighter at the top (30)." },
	{ name="Redridge Mountains", min=15, max=25, clientMin=13, clientMax=30, faction="Alliance", continent="EK", mapID=1433, confidence="confirmed", source="client", note="ForeverHelper lists this as Alliance. Historically contested; both factions can travel there in Forever." },
	{ name="Stonetalon Mountains", min=15, max=27, clientMin=13, clientMax=32, faction="Contested", continent="Kalimdor", mapID=1442, confidence="confirmed", source="client", note="CMaNGOS Classic 1.12 Horde data in QuestRoute spans 17-29; Forever is wider (13-32)." },
	{ name="Ashenvale", min=18, max=30, clientMin=18, clientMax=34, faction="Contested", continent="Kalimdor", mapID=1440, confidence="confirmed", source="client", note="CMaNGOS Classic 1.12 Horde data in QuestRoute spans 19-30; Forever is wider (18-34)." },
	{ name="Duskwood", min=18, max=30, clientMin=18, clientMax=34, faction="Alliance", continent="EK", mapID=1431, confidence="confirmed", source="client", note="Alliance-leaning for faction relevance; both factions can travel there in Forever." },
	{ name="Hillsbrad Foothills", min=20, max=30, clientMin=18, clientMax=34, faction="Contested", continent="EK", mapID=1424, confidence="confirmed", source="client", note="CMaNGOS Classic 1.12 Horde data in QuestRoute spans 20-33; Forever is wider (18-34)." },
	{ name="Wetlands", min=20, max=30, clientMin=18, clientMax=34, faction="Alliance", continent="EK", mapID=1437, confidence="confirmed", source="client", note="Alliance-leaning for faction relevance." },
	{ name="Thousand Needles", min=25, max=35, clientMin=23, clientMax=40, faction="Contested", continent="Kalimdor", mapID=1441, confidence="confirmed", source="client", note="CMaNGOS Classic 1.12 Horde data in QuestRoute spans 25-33; Forever is wider (23-40)." },
	{ name="Alterac Mountains", min=30, max=40, clientMin=28, clientMax=44, faction="Contested", continent="EK", mapID=1416, confidence="confirmed", source="client" },
	{ name="Arathi Highlands", min=30, max=40, clientMin=28, clientMax=44, faction="Contested", continent="EK", mapID=1417, confidence="confirmed", source="client" },
	{ name="Desolace", min=30, max=40, clientMin=28, clientMax=44, faction="Contested", continent="Kalimdor", mapID=1443, confidence="confirmed", source="client" },
	{ name="Stranglethorn Vale", min=30, max=45, clientMin=28, clientMax=50, faction="Contested", continent="EK", mapID=1434, confidence="confirmed", source="client" },
	{ name="Badlands", min=35, max=45, clientMin=33, clientMax=50, faction="Contested", continent="EK", mapID=1418, confidence="confirmed", source="client" },
	{ name="Dustwallow Marsh", min=35, max=45, clientMin=33, clientMax=50, faction="Contested", continent="Kalimdor", mapID=1445, confidence="confirmed", source="client" },
	{ name="Swamp of Sorrows", min=35, max=45, clientMin=33, clientMax=50, faction="Contested", continent="EK", mapID=1435, confidence="confirmed", source="client" },
	{ name="The Riverglades", min=35, max=45, faction="Contested", continent="EK", mapID=2548, confidence="confirmed", source="official", note="Official / Wowhead Forever (Serenal, 21 Nov 2026) is 35-45. WarcraftMaps client lists 33-54; older games.gg dump lists 36-44." },
	{ name="Shen'dralas", min=38, max=45, faction="Contested", continent="Kalimdor", mapID=2652, confidence="player-reported", source="player", note="No official published range. bytetavern quest list (c. 15 Nov 2026) covers 38-45 with pick-ups from 35. ForeverHelper lists 40-45 unofficially. Blizzard beta notes 8 Oct 2026 set Valley of Bones entry to min 35." },
	{ name="Feralas", min=40, max=50, clientMin=38, clientMax=54, faction="Contested", continent="Kalimdor", mapID=1444, confidence="confirmed", source="client", note="Older games.gg dump listed 41-60." },
	{ name="The Hinterlands", min=40, max=50, clientMin=38, clientMax=54, faction="Contested", continent="EK", mapID=1425, confidence="confirmed", source="client" },
	{ name="Tanaris", min=40, max=50, clientMin=38, clientMax=54, faction="Contested", continent="Kalimdor", mapID=1446, confidence="confirmed", source="client" },
	{ name="Azshara", min=45, max=55, clientMin=43, clientMax=60, faction="Contested", continent="Kalimdor", mapID=1447, confidence="confirmed", source="client" },
	{ name="Blasted Lands", min=45, max=55, clientMin=43, clientMax=60, faction="Contested", continent="EK", mapID=1419, confidence="confirmed", source="client" },
	{ name="Searing Gorge", min=43, max=50, clientMin=43, clientMax=60, faction="Contested", continent="EK", mapID=1427, confidence="confirmed", source="client", note="Older games.gg dump listed 43-48." },
	{ name="Un'Goro Crater", min=48, max=55, clientMin=45, clientMax=60, faction="Contested", continent="Kalimdor", mapID=1449, confidence="confirmed", source="client" },
	{ name="Felwood", min=48, max=55, clientMin=46, clientMax=60, faction="Contested", continent="Kalimdor", mapID=1448, confidence="confirmed", source="client" },
	{ name="Burning Steppes", min=48, max=60, faction="Contested", continent="EK", mapID=1428, confidence="confirmed", source="client" },
	{ name="Western Plaguelands", min=51, max=58, clientMin=48, clientMax=60, faction="Contested", continent="EK", mapID=1422, confidence="confirmed", source="client" },
	{ name="Deadwind Pass", min=55, max=60, clientMin=50, clientMax=60, faction="Contested", continent="EK", mapID=1430, confidence="unverified", source="older-client", note="Only in the older games.gg dump. Missing from the group-finder 41-zone list. Not suggested unless no confirmed or player-reported zone fits." },
	{ name="Eastern Plaguelands", min=53, max=60, clientMin=53, clientMax=60, faction="Contested", continent="EK", mapID=1423, confidence="confirmed", source="client", note="WarcraftMaps also listed 53-63. Forever's cap is 60, so 53-60 is used." },
	{ name="Silithus", min=55, max=60, clientMin=53, clientMax=60, faction="Contested", continent="Kalimdor", mapID=1451, confidence="confirmed", source="client" },
	{ name="Winterspring", min=55, max=60, clientMin=53, clientMax=60, faction="Contested", continent="Kalimdor", mapID=1452, confidence="confirmed", source="client", note="WarcraftMaps also listed 53-63. Forever's cap is 60, so 53-60 is used." },
	{ name="Mount Hyjal", min=55, max=60, faction="Contested", continent="Kalimdor", mapID=2482, confidence="confirmed", source="official", note="Official / Wowhead Forever (Serenal, 21 Nov 2026) is 55-60. Older games.gg dump said level 60 only." },
}
