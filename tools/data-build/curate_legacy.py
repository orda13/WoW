# Writes app/public/legacy-forever.json: WoW Forever's Legacy system (account-wide points from challenges, spent per
# character on perks in three trees), for the Character page's Legacy calculator.
#   python3 -I curate_legacy.py
# Facts only (challenge requirements, perk ranks, numbers, gates, rewards), checked against classicwowforever.com/legacy
# (client 1.60.1.70862) and foreverchanges.pro/legacy-perks (1.60.1.71309); every description here is our own wording.
# The sources give no grid positions, so the layout is ours: columns are the gates (open, 5 points, 10 points in the
# tree) and a perk that needs another sits to its right. Icons are our pick of Blizzard icon names.
import json, os, time

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'app', 'public', 'legacy-forever.json')
CLASSES = ['Druid', 'Hunter', 'Mage', 'Paladin', 'Priest', 'Rogue', 'Shaman', 'Warlock', 'Warrior']
CRAFTS = [('Alchemy', 'Alchemist'), ('Blacksmithing', 'Blacksmith'), ('Enchanting', 'Enchanter'), ('Engineering', 'Engineer'),
          ('Leatherworking', 'Leatherworker'), ('Tailoring', 'Tailor')]


def ranks(fmt, values):
    return [fmt.format(v) for v in values]


def perk(pid, name, icon, col, row, gate, maxr, desc, req=None):
    p = {'id': pid, 'name': name, 'icon': icon, 'col': col, 'row': row, 'gate': gate, 'max': maxr, 'desc': desc}
    if req: p['req'] = req
    return p


TREES = [
    {'name': 'Professions', 'icon': 'trade_engineering', 'future': 2, 'nodes': [
        perk('overtime', 'Working Overtime', 'inv_misc_gear_01', 0, 1, 0, 5,
             ranks('{}% better chance of a skill-up when you craft or gather (any profession).', [4, 8, 12, 16, 20])),
        perk('bartering', 'Bartering', 'inv_misc_coin_01', 1, 1, 5, 2,
             ranks('Vendors charge you {}% less.', [5, 10])),
        perk('study', 'Dedicated Study', 'inv_misc_book_09', 2, 1, 10, 1,
             ['A 25-second study, once every 23 hours: +1 skill in your lowest profession. With both primary professions and '
              'all three secondary ones at 300, it gives 2 to 4 random Elemental Essences instead.'], req='bartering'),
        perk('harvest', 'Bountiful Harvest', 'trade_herbalism', 0, 2, 0, 5,
             ranks('{}% more Scarce materials from Mining, Herbalism and Skinning.', [20, 40, 60, 80, 100])),
        perk('bonus', 'Performance Bonus', 'inv_crate_01', 1, 2, 5, 3,
             ranks("{}% chance that a supply crate turn-in gives double Merchant's Favor.", [5, 10, 15]), req='harvest'),
        perk('chef', 'Master Chef', 'inv_misc_food_15', 1, 3, 5, 5,
             ranks('{}% chance that cooking makes one extra.', [10, 20, 30, 40, 50])),
        perk('lure', 'Luremaster', 'trade_fishing', 1, 4, 5, 2,
             ranks('{}% chance of an extra fish while a lure is on.', [25, 50])),
    ]},
    {'name': 'Adventure', 'icon': 'inv_misc_map_01', 'future': 2, 'nodes': [
        perk('rested', 'Well Rested', 'spell_nature_sleep', 0, 1, 0, 5,
             ranks('Rested XP builds {0}% faster and you can bank {0}% more of it.', [4, 8, 12, 16, 20])),
        perk('talented', 'Talented', 'inv_misc_book_11', 1, 1, 5, 5,
             ranks('Your first talent point comes at level {} instead of 10 (still 51 in all).', [9, 8, 7, 6, 5]), req='rested'),
        perk('thrill', 'Thrill of Adventure', 'ability_dualwield', 0, 2, 0, 5,
             ranks('A killing blow on an enemy that gives XP restores {}% of your health and mana over 10 seconds '
                   '(not in dungeons, raids or battlegrounds).', [1, 2, 3, 4, 5])),
        perk('alert', 'High Alert', 'spell_shadow_detectinvisibility', 1, 2, 5, 2,
             ranks('You spot stealthed enemies as if you were {} level(s) higher (not in battlegrounds).', [1, 2])),
        perk('guide', 'Field Guide', 'inv_misc_map_01', 1, 3, 5, 3,
             ranks('Camping cooldowns {}% shorter.', [8, 17, 25])),
        perk('flier', 'Frequent Flier', 'ability_mount_gryphon_01', 2, 3, 10, 1,
             ['Flight paths cost half as much and fly 20% faster.'], req='guide'),
        perk('medicine', 'Field Medicine', 'inv_misc_bandage_15', 1, 4, 5, 2,
             ranks('Recently Bandaged wears off {} seconds sooner (not in dungeons, raids or battlegrounds).', [5, 10])),
    ]},
    {'name': 'Resourcefulness', 'icon': 'inv_misc_bag_10', 'future': 2, 'nodes': [
        perk('gourmand', 'Gourmand', 'inv_misc_food_14', 0, 1, 0, 3,
             ranks('Food buffs last {}% longer.', [33, 67, 100])),
        perk('permanence', 'Permanence', 'spell_holy_wordfortitude', 1, 1, 5, 2,
             ranks('Long class buffs you cast on your party or raid, and resting at a camp, last {}% longer.', [50, 100]), req='gourmand'),
        perk('quickdead', 'The Quick and the Dead', 'spell_holy_resurrection', 0, 2, 0, 2,
             ['5% faster as a ghost; for 1 minute after you come back to life, helpful spells cost nothing (until you fight).',
              '10% faster as a ghost; for 2 minutes after you come back to life, helpful spells cost nothing (until you fight).']),
        perk('reagents', 'Reagent Economy', 'inv_misc_dust_02', 2, 2, 10, 1,
             ['Class spells no longer need reagents bought from vendors, and first-tier camping needs none either.'], req='quickdead'),
        perk('reinforce', 'Reinforce', 'trade_blacksmithing', 0, 3, 0, 5,
             ranks('Dying costs {}% less durability.', [8, 16, 24, 32, 40])),
        perk('honor', 'For Great Honor', 'inv_bannerpvp_02', 1, 3, 5, 5,
             ranks('{}% more Honor.', [2, 4, 6, 8, 10])),
        perk('diplomat', 'Diplomat', 'inv_scroll_03', 1, 4, 5, 5,
             ranks('{}% more reputation.', [2, 4, 6, 8, 10])),
    ]},
]

# dungeons for the Spelunker challenges: the final boss to kill, any character; "or" = either one counts
DUNGEONS = {
    'novice': [('Ragefire Chasm or Hall of Thanes', ''), ('Ruins of Lordaeron', "Rath'mael"), ('Wailing Caverns', 'Mutanus the Devourer'),
               ('The Deadmines', 'Edwin VanCleef'), ('Shadowfang Keep', 'Archmage Arugal'), ('Excavation Site (Wetlands)', 'Relic Guardian')],
    'experienced': [('City of Dalaran', 'Shade of the Archmage'), ('Blackfathom Deeps', "Aku'mai"), ('Gnomeregan', 'Mekgineer Thermaplugg'),
                    ('The Drowned City', "Min'loth the Serpent"), ('Scarlet Monastery: Graveyard', 'Bloodmage Thalnos'),
                    ('Scarlet Monastery: Library', 'Arcanist Doan'), ('Scarlet Monastery: Armory', 'Herod'),
                    ('Scarlet Monastery: Cathedral', 'Scarlet Commander Mograine'), ('Razorfen Kraul', 'Charlga Razorflank'),
                    ("Krol'dok Stronghold", 'Overlord Mugg')],
    'master': [('Razorfen Downs', 'Amnennar the Coldbringer'), ('Uldaman', 'Archaedas'), ("Zul'Farrak", 'Chief Ukorz Sandscalp'),
               ('Maraudon', 'Princess Theradras'), ('Alcaz Prison', ''), ('Sunken Temple', 'Shade of Eranikus'),
               ('Blackrock Depths', 'Emperor Dagran Thaurissan'), ('Blackmaw Hold', ''), ('Lower Blackrock Spire', 'Overlord Wyrmthalak'),
               ('Upper Blackrock Spire', 'General Drakkisath'), ('Scholomance', 'Darkmaster Gandling'), ('Stratholme: Live', 'Balnazzar'),
               ('Stratholme: Undead', 'Baron Rivendare'), ('Dire Maul: East', 'Alzzin the Wildshaper'), ('Dire Maul: North', 'King Gordok'),
               ('Dire Maul: West', "Immol'thar"), ("The Shaper's Terrace", '')],
}
NOTES = {
    'The Drowned City': "Players report it may not count after a full clear: the non-elite Min'loth (npc 260274) seems to be the kill that counts.",
}


def challenges():
    out = []
    for c in CLASSES:
        for lv, word in ((25, 'Novice'), (45, 'Experienced'), (60, 'Master')):
            out.append({'id': f'class-{c.lower()}-{lv}', 'cat': 'Class', 'name': f'{word} {c}', 'need': f'A {c} reaches level {lv}.',
                        'auto': {'cls': c, 'level': lv}})
    for prof, who in CRAFTS:
        for sk, word in ((150, 'Journeyman'), (225, 'Expert'), (300, 'Artisan')):
            out.append({'id': f'craft-{prof.lower()}-{sk}', 'cat': 'Crafting', 'name': f'{word} {who}', 'need': f'{prof} at {sk}.',
                        'auto': {'prof': prof, 'skill': sk}})
    for key, word in (('novice', 'Novice'), ('experienced', 'Experienced'), ('master', 'Master')):
        ds = DUNGEONS[key]
        out.append({'id': f'dungeon-{key}', 'cat': 'Dungeons', 'name': f'{word} Spelunker',
                    'need': f'Kill the last boss of all {len(ds)} of these dungeons, on any of your characters.',
                    'parts': [dict({'id': f'dg-{key}-{i}', 'n': n, 'boss': b}, **({'note': NOTES[n]} if n in NOTES else {})) for i, (n, b) in enumerate(ds)]})
    out += [
        {'id': 'raid-onyxia', 'cat': 'Raids', 'name': 'Conqueror of the Lair', 'need': 'Defeat Onyxia.', 'auto': {'boss': ['Onyxia']}},
        {'id': 'raid-barrow', 'cat': 'Raids', 'name': 'Conqueror of the Deeps', 'need': 'Defeat all 8 bosses of the Barrow Deeps.',
         'parts': [{'id': f'rb-{i}', 'n': n, 'boss': n} for i, n in enumerate(['Chillhowl', 'Elder Tangleclaw', 'Khalith the Dreadspinner',
                   'Well of Sorrow', 'Amethrax', "Del'lynar Songwood", 'Ravus and Darlissa', 'Sonya Darkhallow'])]},
        {'id': 'raid-hyjal', 'cat': 'Raids', 'name': 'Conqueror of the Wilds', 'need': 'Defeat all 13 bosses of Hyjal Summit.',
         'parts': [{'id': f'rh-{i}', 'n': n, 'boss': n} for i, n in enumerate(['Bandalar', 'Ancient of Decay', 'Time-Lost Battalion',
                   'Sylvestris Dusksong', 'Old Gloomlurker', 'Gharalis the Abyssal', 'Kathris the Haunted', 'Anara Chillwind', 'Elder Minderel',
                   'Tracker Stillwind', 'Council of Thorns', 'Nythus the Dreambound', 'The Wild King'])]},
    ]
    for r, a, h in ((3, 'Sergeant', 'Sergeant'), (7, 'Knight-Lieutenant', 'Blood Guard'), (10, 'Lieutenant Commander', 'Champion'),
                    (13, 'Field Marshal', 'Warlord'), (14, 'Grand Marshal', 'High Warlord')):
        out.append({'id': f'pvp-rank-{r}', 'cat': 'PvP', 'name': f'Rank {r}', 'need': f'Reach PvP rank {r} ({a if a == h else a + " / " + h}).'})
    for bg, a, h in (('Alterac Valley', 'Stormpike Guard', 'Frostwolf Clan'), ('Arathi Basin', 'The League of Arathor', 'The Defilers'),
                     ('Warsong Gulch', 'Silverwing Sentinels', 'Warsong Outriders'),
                     ('Darkspear Islands', 'Theramore Expeditionary Force', 'Darkspear Raiders')):
        out.append({'id': 'pvp-rep-' + bg.lower().replace(' ', '-'), 'cat': 'PvP', 'name': f'Master of {bg}',
                    'need': f'Exalted with {a} or {h}.', 'auto': {'rep': [a, h, a.replace('The ', ''), h.replace('The ', '')]}})
    for w in (4, 7, 10):
        out.append({'id': f'pvp-honor-{w}', 'cat': 'PvP', 'name': f'Field of Honor: Week {w}', 'need': f"Reach week {w} of the season's Field of Honor journey."})
    out += [
        {'id': 'world-valthalak', 'cat': 'World', 'name': 'Lord Valthalak Laid to Rest',
         'need': 'Finish the Lord Valthalak quest line, from An Earnest Proposition to Saving the Best for Last.'},
        {'id': 'world-explorer', 'cat': 'World', 'name': 'Explorer', 'need': 'Explore the whole world map on one character (Explore Azeroth).'},
    ]
    return out


data = {
    'source': 'WoW Forever Legacy system, facts checked against classicwowforever.com/legacy and foreverchanges.pro/legacy-perks; descriptions in our own words',
    'checked': time.strftime('%Y-%m-%d'),
    'cap': 16,
    'gates': [0, 5, 10],
    'rewards': [
        {'at': 15, 'n': 'Holstered Replica Ironforge Air Rifle', 'item': 276236, 'kind': 'Toy'},
        {'at': 25, 'n': 'Spectral Bear Cub', 'item': 277714, 'kind': 'Pet'},
        {'at': 40, 'n': 'Spectral Bear Tabard', 'item': 277717, 'kind': 'Tabard'},
        {'at': 55, 'n': 'Reins of the Spectral Bear', 'item': 277718, 'kind': 'Mount (level 60, Journeyman Riding)'},
    ],
    'trees': TREES,
    'challenges': challenges(),
}
assert len(data['challenges']) == 65, len(data['challenges'])
with open(OUT, 'w') as f:
    json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
print(len(data['challenges']), 'challenges,', sum(len(t['nodes']) for t in TREES), 'perks ->', os.path.relpath(OUT))
