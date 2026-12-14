# Where the WoW Forever data comes from, and how to refresh it

WoW Forever is new, and every source below keeps filling in as people play. To re-check them all at once:

```bash
bash tools/data-build/refresh_sources.sh [<unpacked AtlasLoot Continued folder>]
```

It fetches each source into a scratch folder, rebuilds the files below, and lists what changed in `app/public/`. Review the diff, then commit.

| Source | What we take | Built file | How it's refreshed |
|---|---|---|---|
| [QuestieDB](https://github.com/Questie/QuestieDB) (`data/Forever`, `support/Forever/Zones`; GPL-3.0) | creatures, levels and ranks inside dungeons (and the original quest, NPC and object data); dungeon and raid entrance positions; flight masters | `dungeon-maps-forever.json`, the add-on's `EntranceData.lua` (`build_entrances.py`) and `FlightData.lua` (`build_flightpoints.py`) (others from the older builders) | cloned by the script |
| Blizzard Game Data API (`static-forever-us`) | quest titles, zones, XP and faction; items; every class's talent trees | used by `build_att_forever.py`, `build_talents.py` (`talents-<class>.json`) and the older builders | token from `oauth.battle.net` |
| Wowhead's image server | spell icons (names from its Forever tooltips) and the classic talent tree backgrounds, shown straight from there | `build_talents.py` records icon names and background ids only | nothing to refresh |
| [Forever Dungeon Routes](https://github.com/Checkov23/ForeverDungeonRoutes) (MIT) | standard routes, boss stops, map notes; boss names by encounter | `dungeon-routes-forever.json` | cloned by the script |
| [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) (MIT; `db/Camelot`) | the newest dungeons' bosses and quests; quests the main data lacks (class, profession, new Forever quests) | `dungeons-att-forever.json`, `quests-att-forever.json` | cloned by the script (only `db/Camelot`) |
| Your Library Books list (`tools/data-build/library-books.tsv`) with AllTheThings | book locations, notes and videos (yours); each book's quest and item, the librarians and the 10, 20 and 25-book rewards (AllTheThings) | `collections-forever.json`, `addon/LevelingLedger/CollectionsData.lua` (`build_library_books.py`) | edit the list; the script reruns the join |
| Your quest-chain guides (`tools/data-build/quest-chains.json`), quest ids from AllTheThings | each faction's steps, spots and what to do (Cozy Sleeping Bag) | `collections-forever.json` `chains`, `CollectionsData.lua` (`build_library_books.py`) | edit the file; the script rebuilds |
| The bag guide you shared (`tools/data-build/bags.tsv`), item ids from QuestieDB and AllTheThings | every bag by kind, slots and source; starter-zone bag quests | `bags-forever.json` (`build_bags.py`) | edit the list; the script reruns the lookups |
| WoW Forever secrets (`tools/data-build/secrets.json`): news and guide sites (Icy Veins, Warcraft Tavern, Method, Mobalytics, the WoW Secret Finding Discord's findings), ids and spots from AllTheThings | each secret, how to get it, its spots, and how the game shows it's done | `collections-forever.json` `secrets`, `CollectionsData.lua` (`build_library_books.py`) | edit the file as new secrets are found; the script rebuilds |
| [MSPaintWoW](https://www.mspaintwow.com/wow-forever/dungeons) | pull order, difficulty, drop chances, best-in-slot marks, quest rewards | `dungeon-guides-forever.json` | read from its site (robots.txt allows it) |
| [AtlasLoot Continued](https://www.curseforge.com/wow/addons/atlasloot-continued) (GPL-2.0) | boss loot no other source lists | `dungeons-atlasloot-forever.json` | not on GitHub: download the zip and pass its folder |
| Wowhead's Forever dungeon journal | bosses and drops | `dungeons-curated-forever.json` | paste a dungeon's page into a session; `curate_wowhead.py` (Wowhead's pages can't be fetched automatically) |
| Ask Mr. Robot | your own gear setups | (from the add-on, per character) | nothing to refresh |

Facts only from every source (IDs, levels, coordinates, names, which boss drops what); no code, guide text or map pictures. Credits are in the README.

## Hotfixes
`refresh_blizzard_items.py` re-reads every item the page shows (quest rewards, dungeon loot, what recipes make) from Blizzard's Forever item data and prints each change, so a hotfix post can be checked against it. Blizzard's item data usually has a hotfix within days; its recipe reagents, talent and spell text can lag. Changes from a post that Blizzard hasn't published yet are patched into the JSON by hand (the next rebuild then takes Blizzard's version):
- 2026-11-12 (hotfixes of Nov 5-11): bag recipes' bolts (Green/Red Woolen Bag 5, Green Silk Pack 5, Black Silk Pack 6, Red Mageweave Bag 5) and the bag guide's slot counts (`bags.tsv`); Coarse Grinding Stone grey at 90 (green estimated at 70); Tanning Rack skill 125, skill-ups 15 lower; "Recipe: Elixir of Holy Power"; "Find Bingles" under Loch Modan; talent text for Mental Dexterity, Maelstrom Weapon, Stormstrike, Soul Siphon, Wrack and Nature's Swiftness; Arcane Shot and Summon Hawk at 11% of base Mana.
- 2026-11-20 (hotfixes of Nov 13-19): from Blizzard by `refresh_blizzard_items.py` (Bad Hat, Bronze Mace bind on equip, others) and `build_talents.py` (Blizzard now has the Nov 10 text for Stormstrike, Maelstrom Weapon, Soul Siphon, Wrack and Mental Dexterity, and Vampiric Embrace's 10%; Nature's Swiftness still patched by hand); by hand: The Battle of Alterac and The Battle for Alterac need level 58; the repeatable Water Pouch Bounty (1878) gives no XP; "Agamaggan's Blood" filed under The Barrens (no longer a dungeon quest); the Abilities text for Vampiric Embrace (10%).

## Profession leveling guides (Wowhead, pasted)

- `app/public/profession-guides-forever.json`, from `curate_profession_guide.py <Profession> <pasted file>`.
- Source: the "Leveling Steps" table on Wowhead's WoW Forever profession guides, copied from the page with its links by the owner. Only facts are kept: skill ranges, recipes (spell ids), crafts, materials, and where a recipe comes from (Known, Trainer, Vendor with its pattern and NPC). The paste stays outside the repository; Wowhead's guide text isn't copied, and the page credits Wowhead.
- Refresh: paste the table again into a file and rerun the script for that profession. Tailoring: 2026-12-02. Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Cooking, First Aid: 2026-12-03 (Cooking's and First Aid's pages pasted whole: the materials list, the vendor recipes or the book and manuals, the quest, and the steps).
- Notes on steps (tools to keep, special trainers, Enchanting's disenchant step) are our own short wording in the script's `NOTES`, not the guide's text.

## Dungeon quests (a dungeon quest guide, pasted)

- `app/public/dungeon-quests-forever.json`, from `curate_dungeon_quests.py <pasted file>`.
- Source: a WoW Forever dungeon quest guide's per-dungeon tables (Quest, Level, Side, Effort, Share?, Starts), copied by the owner with their tabs. Only facts are kept: which quests go with each dungeon and wing, levels, where they start, what opens them (the first quest of the chain), drops, objects and escorts, the level ranges and the keys a group needs. Quests are matched to our quest data by title and quest giver. The paste stays outside the repository and the guide's notes aren't copied; tips and what each key opens are our own wording (`TIPS`, `KEYS`).
- The copy loses the icon columns (faction, effort, the share check), so faction comes from our quest data or the guide's Horde/Alliance sections, and Lower Blackrock Spire's heading went missing (the script starts it at The Pack Mistress).
- The guide gives no level ranges for Zul'Farrak and Maraudon; `ESTIMATED` in the script sets them from their bosses' levels (ZF 45-48, Maraudon 47-51), marked `est` and shown on the page as estimated. Drop an entry once a paste carries real ranges.
- Refresh: paste the tables again into a file and rerun the script. 2026-12-05.

## Legacy Points (WoW Forever's Legacy system)

- `app/public/legacy-forever.json`, from `curate_legacy.py` (the facts are typed into the script; nothing is fetched).
- Sources: classicwowforever.com/legacy (client 1.60.1.70862) and foreverchanges.pro/legacy-perks (1.60.1.71309), checked 2026-12-05. Wowhead's Legacy guide wouldn't load for us. Only facts are kept: challenge requirements, perk ranks and numbers, gates, the cap and the rewards' item ids; every description is our own wording.
- Neither source gives grid positions, so the layout is ours (columns by gate, a perk that needs another to its right), and the icons are our pick of Blizzard icon names. Final bosses for the Spelunker dungeons the sources don't name are left blank.
- Refresh: when a patch changes perks or challenges, edit the tables in the script and rerun it.

## Disenchanting (Forever's odds)

- `app/public/disenchant-forever.json` and `addon/LevelingLedger/DisenchantData.lua`, from `build_disenchant.py <PintsDisenchant folder>` (a clone of github.com/Pints-Addons/PintsDisenchant; its Lua is parsed as table literals, never run).
- Source: Pint's Disenchant 1.2.5 (GPL-3.0, updated 2026-11-15): the `FOREVER` table in `DETooltip.lua`, Forever's own disenchant odds that it took from Wowhead's WoW Forever database (chance, material, min and max count by quality, weapon or armor and item level), and `NoDE.lua`, weapons and armor with no disenchant loot (CMaNGOS classic-db, GPL-2.0). Facts only; none of its code is used. Forever's enchanter-made wands that can't be disenchanted (ids as listed by DEValueTooltip, which has no license; ids only) are added by the script.
- The item-level bands match Forever's client table ItemDisenchantLoot (wago.tools, build 1.60.1.71309); the client has no loot contents or skill requirements (those are server-side), so the Enchanting skill is classic's rule by item level.
- Gaps: Forever's odds have no epic band for item level 51-55 (weapons also none for 46-50), so those items would fall into the next band up (a Nexus Crystal). The script fills them with classic's results (`CLASSIC_EPIC`), marked `classic`; drop them once Forever's own are tabled. wowforever.gg's item pages show disenchant results too, but from CMaNGOS classic-db (classic 1.12, which its own pages say isn't confirmed for Forever), so it isn't used.
- Refresh: pull the newest Pint's Disenchant and rerun the script. 2026-12-14.

