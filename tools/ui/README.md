# Window preview

Draws QuestRoute's windows to a PNG without the game. The addon's own code lays them out;
`widgets.lua` stands in for the game's frames, text and textures.

```
python3 tools/ui/preview.py out.png --view guide --theme class
python3 tools/ui/preview.py out.png --view options:quests --set fontSize=12
python3 tools/ui/preview.py out.png --view guide --set switch=class,native
```

Needs `lua5.1`, Python 3 and Pillow. Blizzard's fonts and art are not in the repository, so
frames, red buttons and check boxes are plain look-alikes and text widths are approximate.
Use it to compare layouts and to check that a change leaves the other themes alone; the
game itself is still the final check.

## Pressing everything (`poke.lua`)

```bash
luajit tools/ui/poke.lua
```

Runs every slash command, clicks every visible button with each mouse button and modifier key,
sends every event the addon listens to, and tries awkward situations (dead, in combat, empty or
full log, unknown map or quest, damaged settings). Errors the addon catches with pcall are
reported too. It exits with 1 if anything is found. It cannot see protected-action errors, which
only the game raises.
