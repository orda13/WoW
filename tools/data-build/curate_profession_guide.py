# Turns a profession leveling table pasted from Wowhead's Forever guides (copy the "Leveling Steps" table from the page,
# with its links) into facts for the profession guide's "Wowhead's steps" option:
#   python3 -I curate_profession_guide.py Tailoring pasted.txt
# writes/updates app/public/profession-guides-forever.json:
#   { "Tailoring": { "source": "Wowhead", "steps": [ { "from", "to", "spell", "n", "crafts", "mats": [[itemId, qty, name]],
#     "learn": "Known" | "Trainer" | "Vendor" | ..., "recipe": [itemId, name]?, "npc": [npcId, name, faction?]? } ] } }
# Only the table's facts are kept (skill ranges, recipes, crafts, materials, where a recipe comes from); the paste
# itself isn't stored, and Wowhead's guide text isn't copied. Keep the paste outside the repository.
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '..', 'app', 'public', 'profession-guides-forever.json')
LINK = re.compile(r'(?:(\d+)\s+)?\[([^\]]+)\]\(https?://(?:www\.)?wowhead\.com/forever/(spell|item|npc)=(\d+)[^)]*\)')
ROW = re.compile(r'^\s*(\d+)\s*[–-]\s*(\d+)\s*\t')
LEARN = ('Known', 'Trainer', 'Vendor', 'Drop', 'Quest', 'Reputation', 'World Drop', 'Discovery')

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
        # the recipe: the first spell link; the number of crafts right after it
        sp = re.search(r'\[([^\]]+)\]\(https?://(?:www\.)?wowhead\.com/forever/spell=(\d+)[^)]*\)\s*\t\s*(\d+)', body)
        if not sp: continue
        st['n'], st['spell'], st['crafts'] = sp.group(1), int(sp.group(2)), int(sp.group(3))
        rest = body[sp.end():]
        # where it's learned: the first of the known words after the materials
        lm = re.search(r'\t\s*(' + '|'.join(LEARN) + r')\b', rest)
        mats_part, learn_part = (rest[:lm.start()], rest[lm.end():]) if lm else (rest, '')
        st['learn'] = lm.group(1) if lm else ''
        for q, name, kind, i in LINK.findall(mats_part):
            if kind == 'item' and q: st['mats'].append([int(i), int(q), name])
        for line in learn_part.splitlines():
            for q, name, kind, i in LINK.findall(line):
                if kind == 'item' and 'recipe' not in st: st['recipe'] = [int(i), name]
                elif kind == 'npc' and 'npc' not in st:
                    fac = re.match(r'\s*(Alliance|Horde)\s+\[', line)
                    st['npc'] = [int(i), name] + ([fac.group(1)] if fac else [])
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
    print(f'{prof}: {len(steps)} steps, {steps[0]["from"]}-{steps[-1]["to"]}' + (f'; gaps at {", ".join(gaps)}' if gaps else ''))

if __name__ == '__main__':
    main()
