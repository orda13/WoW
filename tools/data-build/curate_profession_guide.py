# Turns a profession leveling table pasted from Wowhead's Forever guides (copy the "Leveling Steps" table from the page,
# with its links) into facts for the profession guide's "Wowhead's steps" option:
#   python3 -I curate_profession_guide.py Tailoring pasted.txt
# writes/updates app/public/profession-guides-forever.json:
#   { "Tailoring": { "source": "Wowhead", "steps": [ { "from", "to", "spell", "n", "crafts", "mats": [[itemId, qty, name]],
#     "learn": "Known" | "Trainer" | "Vendor" | ..., "recipe": [itemId, name]?, "npcs": [[npcId, name, faction?]]?,
#     "tool": true?, "note": "..."? } ] } }
# Only the table's facts are kept (skill ranges, recipes, crafts, materials, where a recipe comes from); the paste
# itself isn't stored, and Wowhead's guide text isn't copied: the few notes that matter are in our own words (NOTES).
# Columns may be split by tabs or spaces (copying sometimes loses the tabs). Keep the paste outside the repository.
# Guides laid out like Cooking's (a "Materials List", a "Vendor Recipes Required" table and "Skill / Item / Quantity /
# Materials" rows naming materials without links) go through parse_listed: materials get their ids from the list,
# recipes from the vendor table, and what opens the next range (a book to buy, a quest) becomes the step's "unlock":
#   { "kind": "book" | "quest", "id", "n", "npcs"?, "items"?: [[itemId, qty, name]], "level"? }
import difflib, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '..', 'app', 'public', 'profession-guides-forever.json')
WH = r'https?://(?:www\.)?wowhead\.com/forever/'
LINK = re.compile(r'(?:(\d+)\s+)?\[([^\]]+)\]\(' + WH + r'(spell|item|npc)=(\d+)[^)]*\)')
ROW = re.compile(r'^\s*(\d+)\s*[–-]\s*(\d+)\s')
LEARN = ('Known', 'Trainer', 'Vendor', 'Drop', 'Quest', 'Reputation', 'World Drop', 'Discovery')
DISENCHANT = 13262
# our own short notes for steps where where or how matters (by recipe name); the guide's wording isn't kept
NOTES = {
    "Philosopher's Stone": ("a tool for transmutes: keep it", True),
    "Major Discolored Healing Potion": ("taught by a special trainer after a short questline: Westfall (Alliance), the Sepulcher in Silverpine Forest (Horde)", False),
    "Runed Copper Rod": ("a tool: keep it (enchants up to 155 need it)", True),
    "Runed Silver Rod": ("a tool: keep it (enchants up to 155 need it)", True),
    "Runed Golden Rod": ("a tool: keep it (enchants up to 200 need it)", True),
    "Runed Truesilver Rod": ("a tool: keep it (enchants up to 290 need it)", True),
    "Runed Arcanite Rod": ("a tool: keep it (the last enchants need it)", True),
    "Arclight Spanner": ("a tool: keep it (most later recipes need it)", True),
    "Gyromatic Micro-Adjustor": ("a tool: keep it (goggles and scopes need it)", True),
    "Rough Blasting Powder": ("make extra: later recipes use it", False),
    "Handful of Copper Bolts": ("make extra: later recipes use them", False),
}

def parse(text):
    blocks, cur = [], None
    for line in text.splitlines():
        if ROW.match(line):
            cur = [line]; blocks.append(cur)
        elif cur is not None and line.strip():
            cur.append(line)
    steps = []
    for b in blocks:
        m = ROW.match(b[0])
        lo, hi = int(m.group(1)), int(m.group(2))
        body = '\n'.join(b)
        st = {'from': lo, 'to': hi, 'mats': []}
        # the recipe: the first spell link, then (past any note) the number of crafts, just before the first material
        sp = re.search(r'\[([^\]]+)\]\(' + WH + r'spell=(\d+)[^)]*\)(.*?)\s(\d+)\s+(?=\d+\s*\[)', body, re.S)
        if not sp:
            # a step without a recipe: disenchanting green items
            if re.search(r'disenchant', body, re.I):
                steps.append({'from': lo, 'to': hi, 'n': 'Disenchant green (or better) items', 'spell': DISENCHANT, 'crafts': hi - lo, 'mats': [], 'learn': 'Known',
                              'note': 'each green you disenchant is a point here; keep the dust and essences for the next steps'})
            continue
        st['n'], st['spell'], st['crafts'] = sp.group(1), int(sp.group(2)), int(sp.group(4))
        rest = body[sp.end():]
        # where it's learned: one of the known words ending a line, after the materials
        lm = re.search(r'\s(' + '|'.join(LEARN) + r')[ \t]*(?:\n|$)', rest)
        mats_part, learn_part = (rest[:lm.start()], rest[lm.end():]) if lm else (rest, '')
        st['learn'] = lm.group(1) if lm else ''
        for q, name, kind, i in LINK.findall(mats_part):
            if kind == 'item' and q: st['mats'].append([int(i), int(q), name])
        for line in learn_part.splitlines():
            for q, name, kind, i in LINK.findall(line):
                if kind == 'item' and 'recipe' not in st: st['recipe'] = [int(i), name]
                elif kind == 'npc':
                    fac = re.match(r'\s*(Alliance|Horde)\s+\[', line)
                    st.setdefault('npcs', []).append([int(i), name] + ([fac.group(1)] if fac else []))
        if st['n'] in NOTES:
            note, tool = NOTES[st['n']]
            st['note'] = note
            if tool: st['tool'] = True
        steps.append(st)
    return steps

ALLIANCE = ('Stormwind', 'Goldshire', 'Elwynn', 'Ironforge', 'Darnassus', 'Exodar', 'Ashenvale', 'Teldrassil', 'Dun Morogh')
HORDE = ('Thunder Bluff', 'Orgrimmar', 'Undercity', 'Silvermoon', 'Desolace', 'Durotar', 'Mulgore')
ANY = r'\[([^\]]+)\]\(' + WH + r'(spell|item|npc|quest)=(\d+)[^)]*\)'

def clean(name):
    # Wowhead's copied links repeat their text for the icon ("Raw Smallfish Raw Smallfish")
    w = name.split(' ')
    h = len(w) // 2
    return ' '.join(w[:h]) if len(w) % 2 == 0 and w[:h] == w[h:] else name

def parse_listed(text):
    lines = text.splitlines()
    # materials: "52 [Raw Brilliant Smallfish ...](item=6291)" under "Materials List"
    mats = {}
    for q, name, kind, i in LINK.findall(text.split('Vendor Recipes', 1)[0]):
        if kind == 'item': mats[clean(name)] = int(i)
    # vendor recipes: each "[Recipe: X](item=…) <skill> <vendors> <locations>" up to the next recipe or the steps
    vend, npcIds = [], {}
    for name, kind, i in re.findall(ANY, text):
        if kind == 'npc': npcIds.setdefault(clean(name), int(i))
    vt = text.split('Vendor Recipes', 1)[1] if 'Vendor Recipes' in text else ''
    vt = re.split(r'\n\s*Skill\s+Item', vt)[0]
    for chunk in re.split(r'(?=\[(?:Recipe|Pattern|Formula|Schematic|Plans|Manual): )', vt)[1:]:
        m = re.match(ANY + r'\s+(\d+)', chunk)
        if not m or m.group(2) != 'item': continue
        rest = chunk[m.end():]
        names = []
        for line in rest.splitlines():
            for cell in line.split('\t'):
                c = cell.strip()
                for nm, kind, i in re.findall(ANY, c):
                    if kind == 'npc': names.append((nm, int(i), '(Neutral)' in c))
                if c in npcIds: names.append((c, npcIds[c], False))
        places = [w for w in re.findall(r'(?:^|\t)([A-Z][^\t\n/]*?)(?=\t|\n|$)', rest, re.M) if w.strip() and w.strip() not in npcIds and not w.startswith('/way')]
        npcs = []
        for k, (nm, i, neutral) in enumerate(names):
            pl = places[k] if k < len(places) else ''
            fac = None if neutral else 'Alliance' if any(a in pl for a in ALLIANCE) else 'Horde' if any(h in pl for h in HORDE) else ('Alliance', 'Horde')[k] if len(names) == 2 else None
            npcs.append([i, nm] + ([fac] if fac else []))
        rn = clean(m.group(1))
        vend.append({'item': int(m.group(3)), 'name': rn, 'dish': re.sub(r'^\w+: ', '', rn), 'skill': int(m.group(4)), 'npcs': npcs})
    # steps: "1 - 50 [Dish](spell=…)" then the crafts, then "52 Raw …"; prose between tables can open the next range
    steps, unlock, last, teachers = [], None, None, None
    i = 0
    while i < len(lines):
        line = lines[i]
        bm = re.search(r'from (\d+) to (\d+), you will need ' + ANY, line)
        if bm and bm.group(4) == 'item':
            npcs = []
            for l2 in lines[i + 1:i + 8]:
                fm = re.match(r'\s*(Alliance|Horde)\b.*?' + ANY, l2)
                if fm and fm.group(3) == 'npc': npcs.append([int(fm.group(4)), clean(fm.group(2)), fm.group(1)])
            unlock = {'kind': 'book', 'id': int(bm.group(5)), 'n': clean(bm.group(3)), 'at': int(bm.group(1))}
            if npcs: unlock['npcs'] = npcs
        bm2 = re.search(r'beyond (\d+), you need to acquire and use ' + ANY, line)
        if bm2 and bm2.group(3) == 'item':
            npcs = []
            for l2 in lines[i + 1:i + 8]:
                fm = re.match(r'\s*(Alliance|Horde)\b.*?' + ANY, l2)
                if fm and fm.group(3) == 'npc': npcs.append([int(fm.group(4)), clean(fm.group(2)), fm.group(1)])
            unlock = {'kind': 'book', 'id': int(bm2.group(4)), 'n': clean(bm2.group(2)), 'at': int(bm2.group(1))}
            if npcs: unlock['npcs'] = npcs
            # the recipe books sold beside it ("sold, along with [Manual: …] and [Manual: …]")
            for nm, kind, iid in re.findall(ANY, line[bm2.end():]):
                nm = clean(nm)
                if kind == 'item' and re.match(r'(Recipe|Pattern|Formula|Schematic|Plans|Manual): ', nm):
                    vend.append({'item': int(iid), 'name': nm, 'dish': re.sub(r'^\w+: ', '', nm), 'skill': int(bm2.group(1)), 'npcs': npcs})
        pm = re.search(r'(?:past|beyond) (\d+)\b.*\bquest\b', line)
        if pm:
            quests, npcs = [], []
            for l2 in lines[i + 1:i + 8]:
                fq = re.match(r'\s*(Alliance|Horde)\b.*?' + ANY + r'.*?' + ANY, l2)
                if fq and fq.group(3) == 'quest' and fq.group(6) == 'npc':
                    quests.append([int(fq.group(4)), fq.group(1), clean(fq.group(2))]); npcs.append([int(fq.group(7)), clean(fq.group(5)), fq.group(1)])
            if quests:
                unlock = {'kind': 'quest', 'id': quests[0][0], 'n': quests[0][2],
                          'at': int(pm.group(1)), 'npcs': npcs, 'byFaction': {f: q for q, f, _ in quests}}
                # questgivers who also teach the later recipes
                if any(re.search(r'teach you the next', l2) for l2 in lines[i + 1:i + 12]): teachers = npcs
        qm = re.search(r'(?:character )?level (\d+) and \w+ level (\d+), ' + ANY + r'.*?' + ANY, line)
        if qm and qm.group(4) == 'npc' and qm.group(7) == 'quest':
            items = []
            for l2 in lines[i + 1:i + 10]:
                im = re.match(r'\s*(\d+)x\s*' + ANY, l2)
                if im and im.group(3) == 'item': items.append([int(im.group(4)), int(im.group(1)), clean(im.group(2))])
            unlock = {'kind': 'quest', 'id': int(qm.group(8)), 'n': clean(qm.group(6)), 'level': int(qm.group(1)), 'at': int(qm.group(2)),
                      'npcs': [[int(qm.group(5)), clean(qm.group(3))]], 'items': items}
        rm = re.match(r'^\s*(\d+)\s*[–-]\s*(\d+)\s+' + ANY, line)
        if rm and rm.group(4) == 'spell':
            lo, hi, dish, spell = int(rm.group(1)), int(rm.group(2)), clean(rm.group(3)), int(rm.group(5))
            j, crafts, mlist = i + 1, None, []
            while j < len(lines) and not re.match(r'^\s*\d+\s*[–-]\s*\d+\s', lines[j]) and not re.search(r'\[|[.,:]\s|\.$', lines[j]):
                t = lines[j].strip()
                if re.fullmatch(r'x?\d+', t) and crafts is None: crafts = int(t.lstrip('x'))
                else:
                    for q, nm in re.findall(r'(\d+)\s+([A-Z][^\t\d]*?)(?=\s+\d+\s|\t|$)', t):
                        nm = nm.strip()
                        if nm in mats: mlist.append([mats[nm], int(q), nm])
                j += 1
            st = {'from': lo, 'to': hi, 'n': dish, 'spell': spell, 'crafts': crafts or hi - lo, 'mats': mlist}
            v = max(vend, key=lambda x: difflib.SequenceMatcher(None, x['dish'].lower(), dish.lower()).ratio(), default=None)
            if v and difflib.SequenceMatcher(None, v['dish'].lower(), dish.lower()).ratio() >= 0.9 and v['skill'] <= lo:
                st['learn'] = 'Known' if last == dish else 'Vendor'
                if last != dish: st['recipe'], st['npcs'] = [v['item'], v['name']], v['npcs']
            elif last == dish: st['learn'] = 'Known'
            elif teachers and any(s0.get('unlock', {}).get('kind') == 'quest' for s0 in steps):
                st['learn'], st['npcs'] = 'NPC', teachers
            else:
                st['learn'] = 'Trainer'
            if unlock and unlock['at'] == lo:
                st['unlock'] = {k: x for k, x in unlock.items() if k != 'at'}; unlock = None
            steps.append(st); last = dish
            i = j; continue
        i += 1
    return steps

def main():
    if len(sys.argv) != 3: sys.exit('usage: curate_profession_guide.py <Profession> <pasted table file>')
    prof, path = sys.argv[1], sys.argv[2]
    text = open(path, encoding='utf-8').read()
    steps = parse_listed(text) if re.search(r'^\s*Skill\s+Item\b', text, re.M) else parse(text)
    if not steps: sys.exit('No steps found: paste the table with its links (the "Skill / Recipe / Crafts / Materials / Learned From" rows, or the Cooking guide\'s "Skill / Item / Quantity / Materials").')
    data = json.load(open(OUT, encoding='utf-8')) if os.path.exists(OUT) else {}
    data[prof] = {'source': 'Wowhead', 'steps': steps}
    json.dump(data, open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    gaps = [f"{a['to']}-{b['from']}" for a, b in zip(steps, steps[1:]) if a['to'] != b['from']]
    noLearn = [s['n'] for s in steps if not s.get('learn')]
    print(f'{prof}: {len(steps)} steps, {steps[0]["from"]}-{steps[-1]["to"]}' + (f'; gaps at {", ".join(gaps)}' if gaps else '') + (f'; no "learned from" for {noLearn}' if noLearn else ''))

if __name__ == '__main__':
    main()
