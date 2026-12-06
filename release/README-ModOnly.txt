FFR Randomizer (mod only)
=========================

A seeded randomizer for Final Fantasy Resonance on PC. This download is the
mod on its own: Lua scripts and text files, no programs. It runs in memory
through UE4SS; no game files are changed, and deleting the mod folder undoes
it.

The full download, with Setup and the FFR Randomizer app (presets, a settings
code to share, one-click spoiler log), is on GitHub:
https://github.com/LordMikoda/FFR-Randomizer/releases
You don't need it: everything the app sets, you can set in one text file.

Requirements
------------
- Final Fantasy Resonance on Steam (PC).
- UE4SS, a build that supports Unreal Engine 5.6. Tested with 4.0.0-rc1:
  https://github.com/UE4SS-RE/RE-UE4SS/releases

Install
-------
1. Install UE4SS into the game if you haven't already.
2. Extract this zip into the game folder, the one that holds FFRS
   (Steam: right-click the game > Manage > Browse local files). The mod lands
   in FFRS\Binaries\Win64\ue4ss\Mods\FFRRandomizer.
3. Pick your settings (below), then start the game and begin a New Game.

Updating: extract the new zip over the old one. Your Randomizer.txt and
spoiler logs aren't in the zip, so they stay.

Settings
--------
Your settings live in Randomizer.txt in the FFRRandomizer mod folder.
- Easiest: start the game once. The mod writes Randomizer.txt with a new
  random seed and the default options (items, shops and Visions shuffled).
- Or use a preset: copy one of the files in the Presets folder into the
  FFRRandomizer folder and rename it Randomizer.txt. Its seed line is empty,
  so the mod picks a seed the first time the game starts and saves it there.
    WoL Mode          items, Visions and enemies. A gentle first run.
    Dark Knight Mode  every shuffle that keeps the game's rules.
    True Chaos Mode   everything at its wildest. Can be unwinnable.
- Then edit it as you like: each line says what it takes (on or off, normal,
  half or double, and so on). To share a run, send someone your
  Randomizer.txt.

Open World (beta): set open_world=on, then start a New Game. You begin on the
airship with everyone, and find hidden Crystal Shards to open the Crystal
Tower. Don't play an ordinary save while it's on; that can break the save's
story. Ctrl+F8 brings the airship to you on the world map. The lines under
open_world set how many shards are hidden and needed, the starting level and
the signpost hints.

Keep the same Randomizer.txt for the whole playthrough. To change the seed or
options, edit the file, restart the game and start a New Game.

Spoiler log
-----------
The mod writes Spoiler_<seed>.txt into the FFRRandomizer folder the first
time the game starts with a seed. It lists every change: items, shops,
Visions, enemies, bosses, abilities, gear and music. UE4SS.log (in the ue4ss
folder) shows what the mod applied and any errors.

Uninstall
---------
Delete the FFRRandomizer folder from FFRS\Binaries\Win64\ue4ss\Mods.
