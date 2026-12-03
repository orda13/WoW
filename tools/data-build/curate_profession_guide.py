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
import json, os, re, sys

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

def main():
    if len(sys.argv) != 3: sys.exit('usage: curate_profession_guide.py <Profession> <pasted table file>')
    prof, path = sys.argv[1], sys.argv[2]
    steps = parse(open(path, encoding='utf-8').read())
    if not steps: sys.exit('No steps found: paste the table with its links (the "Skill / Recipe / Crafts / Materials / Learned From" rows).')
    data = json.load(open(OUT, encoding='utf-8')) if os.path.exists(OUT) else {}
    data[prof] = {'source': 'Wowhead', 'steps': steps}
    json.dump(data, open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    gaps = [f"{a['to']}-{b['from']}" for a, b in zip(steps, steps[1:]) if a['to'] != b['from']]
    noLearn = [s['n'] for s in steps if not s.get('learn')]
    print(f'{prof}: {len(steps)} steps, {steps[0]["from"]}-{steps[-1]["to"]}' + (f'; gaps at {", ".join(gaps)}' if gaps else '') + (f'; no "learned from" for {noLearn}' if noLearn else ''))

if __name__ == '__main__':
    main()
