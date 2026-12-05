# Turns a dungeon quest table pasted from a WoW Forever dungeon quest guide (each dungeon's "Quest / Level / Side /
# Effort / Share? / Starts" table, copied with its tabs) into facts for the Dungeons page's "Quests to gather":
#   python3 -I curate_dungeon_quests.py pasted.txt
# writes app/public/dungeon-quests-forever.json:
#   { "source", "fetched", "groups": [ { "key": dungeon key, "n": name, "wing"?, "lv"?: { "hard", "medium", "at", "easy"?, "est"?: our estimate },
#       "keys"?: [ { "item", "lp"?: lockpicking skill, "why": our words } ],
#       "quests": [ { "n", "lv", "ids": [quest ids in our quest data], "side"?: "A" | "H", "share"?: "pre" | "drop" | "esc" |
#         "item" | "loot", "cls"?, "prof"?, "inside"?: true, "at"?: where it starts (zone, place, NPC), "way"?: [x, y],
#         "pre"?: { "n"?: quests in the chain, "first": [name, id?] }, "leads"?: [name, id?], "rep"?: true, "tip"?: our words } ] } ] }
# Only facts are kept: which quests belong to a dungeon, their levels, where they start, what opens them, whether they
# can be shared. The paste isn't stored, and the guide's own notes aren't copied: the few tips that matter are in our
# own words (TIPS). Keep the paste outside the repository.
import datetime, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PUB = os.path.join(HERE, '..', '..', 'app', 'public')
OUT = os.path.join(PUB, 'dungeon-quests-forever.json')

# section headings -> (dungeon key, wing)
DUNGEONS = [
    (r"^Ragefire Chasm", "RAGEFIRE_CHASM", None), (r"^The Hall of Thanes", "THE_HALL_OF_THANES", None),
    (r"^Ruins of Lordaeron", "RUINS_OF_LORDAERON", None), (r"^Wailing Caverns", "WAILING_CAVERNS", None),
    (r"^The Deadmines", "THE_DEADMINES", None), (r"^Shadowfang Keep", "SHADOWFANG_KEEP", None),
    (r"^Blackfathom Deeps", "BLACKFATHOM_DEEPS", None), (r"^The Stockades?", "THE_STOCKADE", None),
    (r"^Excavation Site: Wetlands", "EXCAVATION_SITE_WETLANDS", None), (r"^Gnomeregan", "GNOMEREGAN", None),
    (r"^City of Dalaran", "CITY_OF_DALARAN", None), (r"^Razorfen Kraul", "RAZORFEN_KRAUL", None),
    (r"^The Drowned City", "THE_DROWNED_CITY", None), (r"^Scarlet Monastery", "SCARLET_MONASTERY", None),
    (r"^Razorfen Downs", "RAZORFEN_DOWNS", None), (r"^Uldaman", "ULDAMAN", None),
    (r"^Krol'dok Stronghold", "KROL_DOK_STRONGHOLD", None), (r"^Zul'Farrak", "ZUL_FARRAK", None),
    (r"^Maraudon", "MARAUDON", None), (r"^Temple of Atal'Hakkar", "SUNKEN_TEMPLE", None),
    (r"^Alcaz Prison", "ALCAZ_PRISON", None), (r"^Blackrock Depths", "BLACKROCK_DEPTHS", None),
    (r"^Dire Maul East", "DIRE_MAUL", "East"), (r"^Dire Maul West", "DIRE_MAUL", "West"),
    (r"^Dire Maul North", "DIRE_MAUL", "North"), (r"^Dire Maul", "DIRE_MAUL", None),
    (r"^Scholomance", "SCHOLOMANCE", None), (r"^Stratholme", "STRATHOLME", None),
    (r"^Upper Blackrock Spire", "BLACKROCK_SPIRE", "Upper"), (r"^Lower Blackrock Spire", "BLACKROCK_SPIRE", "Lower"),
]
HEAD = re.compile(r"^(.*?)\s+(?:Dungeon Quests|in WoW Forever)\b")
# wings and faction parts inside a dungeon's section
SUBS = {"All Wings": None, "Graveyard": "Graveyard", "Library": "Library", "Armory": "Armory", "Cathedral": "Cathedral",
        "Stratholme Live Side Quests": "Live", "Stratholme Undead Side Quests": "Undead"}
SIDE = re.compile(r"^(Horde|Alliance|Neutral) .*Quests$")
# the copy lost Lower Blackrock Spire's heading: its table follows Dire Maul North's, starting with this quest
STARTS_LBRS = "The Pack Mistress"
# keys and items a group needs, in our words
KEYS = {
    "Shadowforge Key": "opens the Shadowforge doors to most of the dungeon",
    "Crescent Key": "opens Dire Maul's West and North wings",
    "Skeleton Key": "opens Scholomance's front door",
    "The Scarlet Key": "opens the Scarlet Bastion on the Live side",
    "Key to the City": "opens the side gate straight to the Undead side",
    "Seal of Ascension": "lets the group into Upper Blackrock Spire",
    "Yeh'kinya's Scroll": "summons the Avatar of Hakkar",
}
# tips where it matters how or when a quest can be had (our own words)
TIPS = {
    "Dark Iron Legacy": "Franclorn Forgewright shows only to ghosts: die near the middle of Blackrock Mountain to see him",
    "The Lich, Ras Frostwhisper": "Magistrate Marduke shows only while you wear the Spectral Essence",
    "Kirtonos the Herald": "keep the Spectral Essence it rewards: a later quest needs it",
    "Extinguishing the Idol": "everyone should hand in Scourge of the Downs before taking this one, or they won't get credit",
    "Dead Man's Plea": "Anthion Harmon shows only with the Extra-Dimensional Ghost Revealer",
    "Gahz'rilla": "someone needs the Mallet of Zul'Farrak to summon Gahz'rilla",
    "Pip Quickwit, At Your Service!": "Pip appears once a skinner with 300 skins The Beast",
    "Free Knot!": "on a tribute run, someone must already hold a Gordok Shackle Key",
    "The Gordok Taste Test": "offered after a tribute run",
    "Unfinished Gordok Business": "needs two tribute runs, the second after taking the Gauntlet of Gordok Might from Prince Tortheldrin",
    "Barov Family Fortune": "the quest giver can be dead from the other faction's quest; back in about 30 minutes",
    "The Man in the Iron Chains": "only offered if The Questioner survived",
    "Source of Power": "usually takes more than one run",
    "Starving Arcane": "usually takes more than one run",
    "Compendium of the Fallen": "Undead can't take it",
    "Drakefire Amulet": "Haleh appears when you step on the rune at the back of the cave",
    "Healthy Dragon Scale": "repeatable, for Argent Dawn reputation",
    "Shards of the Felvine": "opens once you've been through all of Dire Maul",
    "Amongst the Ruins": "picking up the Fathom Core summons Baron Aquanis",
    "Scourge of the Downs": "the whole party should finish it before the escort",
}
ESTIMATED = {
    "ZUL_FARRAK": {"hard": 41, "medium": 44, "at": 46, "easy": 50},  # bosses 45-48
    "MARAUDON": {"hard": 43, "medium": 46, "at": 48, "easy": 52},    # bosses 47-51
}
CLASSES = ("Paladin", "Warlock", "Mage", "Shaman", "Priest", "Druid", "Hunter", "Rogue", "Warrior")
PROFS = {"Blacksmiths": "Blacksmithing"}
SHARE = {"Pre": "pre", "Drop": "drop", "Esc": "esc", "Interactable Item": "item", "Looted Item": "loot"}

norm = lambda s: re.sub(r"[^a-z0-9]", "", s.lower().replace("&", "and"))

def undouble(s):
    """'Slaying the Beast Slaying the Beast' (an icon's alt text and the link) -> 'Slaying the Beast'"""
    s = s.strip()
    w = s.split()
    if len(w) % 2 == 0 and w[:len(w) // 2] == w[len(w) // 2:]: return " ".join(w[:len(w) // 2])
    return s

def linked(text):
    """the names linked in a note: each appears twice in a row ('Hidden Enemies Hidden Enemies')"""
    # the copy glues a link to the word before it ("starting withHidden Enemies")
    text = re.sub(r"(with|to|for|Complete|Requires|through|until|crumb|completing|quest|from|From)([A-Z])", r"\1 \2", text)
    out, w = [], text.replace(",", " , ").split()
    i = 0
    while i < len(w):
        hit = None
        for n in range(min(8, (len(w) - i) // 2), 0, -1):
            a, b = w[i:i + n], w[i + n:i + 2 * n]
            if a == b and a[0][:1].isupper(): hit = n; break
        if hit: out.append(" ".join(w[i:i + hit])); i += 2 * hit
        else: i += 1
    return [re.sub(r"^(with|to|for|first|Complete|Requires|starting|through|until|from|Breadcrumb|withThe)", "", x).strip().replace(" , ", ", ") for x in out]

def load_quests():
    idx = {}
    for f in ("quests-forever.json", "quests-att-forever.json"):
        for z in json.load(open(os.path.join(PUB, f)))["zones"]:
            for q in z["q"]:
                idx.setdefault(norm(q["t"]), []).append({**q, "_z": z["z"]})
    return idx

def match(idx, name, npc=None, zone=None, side=None, lv=None):
    cands = idx.get(norm(name), [])
    if not cands: return []
    if side: cands = [q for q in cands if q.get("f") in (None, side)] or cands
    if npc:
        by = [q for q in cands if any(s[0] == "npc" and norm(s[2]) == norm(npc) for s in q.get("qs") or [])]
        if by: return sorted({q["i"] for q in by})
    if zone:
        by = [q for q in cands if any(s[0] == "npc" and len(s) > 3 and norm(s[3]) == norm(zone) for s in q.get("qs") or [])]
        if by: return sorted({q["i"] for q in by})
    if lv:
        by = [q for q in cands if q.get("rl") and abs(q["rl"] - lv) <= 4 or q.get("lv") and abs(q["lv"] - lv) <= 6]
        if by: cands = by
    return sorted({q["i"] for q in cands})

def parse_start(s, dungeon_names):
    out = {}
    m = re.match(r"^(\w+) Only\s*-?\s*", s)
    if m:
        if m.group(1) in CLASSES: out["cls"] = m.group(1)
        elif m.group(1) in PROFS: out["prof"] = PROFS[m.group(1)]
        s = s[m.end():]
    w = re.search(r"/(?:way\s*)?(\d+(?:\.\d+)?),?\s+(\d+(?:\.\d+)?)", s)
    if w: out["way"] = [float(w.group(1)), float(w.group(2))]; s = s[:w.start()]
    s = re.split(r"\.\s+[A-Z]|\. Must |\. Don't |\. Generally", s)[0]
    s = re.sub(r"\s+", " ", s).strip(" .,-")
    zone = re.split(r"\s*,\s*|\s+-\s+", s)[0].strip()
    npc = s.rsplit(" - ", 1)[1].strip() if " - " in s else (s.split(",")[-1].strip() if "," in s else None)
    if npc and re.search(r"\b(drops?|dropped|loot|Located|Multiple|Escort|needs|patrols?)\b", npc, re.I): npc = None
    if npc: npc = re.sub(r"\s*\(.*\)$|,.*$| inside .*$| on entry$| after .*$", "", npc).strip()
    if any(norm(zone).startswith(norm(d)) or norm(d) in norm(zone) for d in dungeon_names) or re.match(r"Inside Dungeon", s): out["inside"] = True
    out["at"] = undouble_all(s)[:110]
    out["_npc"], out["_zone"] = npc, zone
    return out

def undouble_all(s):
    for n in linked(s): s = s.replace(n + " " + n, n)
    return s

def main(path):
    idx = load_quests()
    lines = open(path, encoding="utf-8").read().replace("\r", "").split("\n")
    # join rows the copy broke over lines: "(leads to ...)", "Repeatable", and a "Pre" share cell followed by "Drop"
    rows = []
    for ln in lines:
        s = ln.rstrip()
        if rows and (s.startswith("(leads to") or s.startswith("Repeatable")) and "\t" not in rows[-1]:
            rows[-1] += " " + s; continue
        if rows and s.startswith("Drop\t") and rows[-1].rstrip().endswith("Pre"):
            rows[-1] = rows[-1].rstrip() + " Drop\t" + s.split("\t", 1)[1]; continue
        rows.append(s)
    groups, g, side, last = [], None, None, None
    def new_group(key, wing, name):
        nonlocal g
        g = {"key": key, "n": name, **({"wing": wing} if wing else {}), "quests": []}
        groups.append(g)
    for s in rows:
        t = s.strip()
        if not t or t.startswith(("Report Ad", "Remove All Ads", "Quest\tLevel", "* ")): continue
        hm = HEAD.match(t)
        if hm and "\t" not in t:
            head = hm.group(1)
            for rx, key, wing in DUNGEONS:
                if re.match(rx, head): new_group(key, wing, head); side = None; last = None; break
            else: print("unknown dungeon heading:", t, file=sys.stderr)
            continue
        if t in SUBS:
            if g and g["quests"] and SUBS[t] != g.get("wing"): new_group(g["key"], SUBS[t], g["n"])
            elif g and SUBS[t]: g["wing"] = SUBS[t]
            continue
        sm = SIDE.match(t)
        if sm: side = {"Horde": "H", "Alliance": "A"}.get(sm.group(1)); continue
        lm = re.search(r"Hard: Level (\d+)\s*\|\s*Medium: Level (\d+)\s*\|\s*At Level: Level (\d+)(?:\s*\|\s*Easy: Level (\d+))?", t)
        if lm and g:
            g["lv"] = {"hard": int(lm.group(1)), "medium": int(lm.group(2)), "at": int(lm.group(3)), **({"easy": int(lm.group(4))} if lm.group(4) else {})}
            continue
        km = re.match(r"At least one player must have (.+)", t)
        if km and g:
            for item in KEYS:
                if item + " " + item in t:
                    lp = re.search(r"Lockpicking (\d+)", t)
                    g.setdefault("keys", []).append({"item": item, **({"lp": int(lp.group(1))} if lp else {}), "why": KEYS[item]})
            continue
        cells = s.split("\t")
        if len(cells) >= 2 and re.fullmatch(r"\d{1,2}", cells[1].strip()):
            cells += [""] * (6 - len(cells))
            name_f, lv, sd, _effort, share, starts = [c.strip() for c in cells[:6]]
            if undouble(re.sub(r"^NEW ", "", name_f)) == STARTS_LBRS and g and g["key"] == "DIRE_MAUL":
                new_group("BLACKROCK_SPIRE", "Lower", "Lower Blackrock Spire"); side = None
            leads = None
            lm2 = re.search(r"\(leads to (.+?)\)", name_f)
            if lm2: leads = undouble(lm2.group(1)); name_f = name_f[:lm2.start()].strip()
            rep = "Repeatable" in name_f; name_f = name_f.replace("Repeatable", "").strip()
            name_f = re.sub(r"^(NEW|Secret Quest:)\s+", "", name_f)
            names = [undouble(x) for x in name_f.split("/")] if "/" in name_f else [undouble(name_f)]
            st = parse_start(starts, [g["n"], g["n"].replace("The ", "")] if g else [])
            npc, zone = st.pop("_npc"), st.pop("_zone")
            # "Follow-up from X" / "Starts with X" in the start column: X opens it
            fm = re.search(r"(?:Follow[- ]?[Uu]p [Ff]rom|Starts with|Must pick up|Complete)\s*(.+)", starts)
            start_pre = next((n for n in linked(fm.group(1)) if norm(n) in idx), None) if fm else None
            for n in dict.fromkeys(names):
                q = {"n": n, "lv": int(lv)}
                q_side = side
                ids = match(idx, n, npc, zone, q_side, int(lv))
                q["ids"] = ids
                if q_side: q["side"] = q_side
                sh = [SHARE[k] for k in SHARE if k in share]
                if sh: q["share"] = sh[0] if len(sh) == 1 else sh
                if leads: q["leads"] = [leads, (match(idx, leads) or [None])[0]]
                if rep: q["rep"] = True
                if start_pre and norm(start_pre) != norm(n): q["pre"] = {"first": [start_pre, (match(idx, start_pre, side=q_side) or [None])[0]]}
                q.update({k: v for k, v in st.items() if v})
                if n in TIPS: q["tip"] = TIPS[n]
                g["quests"].append(q)
                last = q
            continue
        # a note under a quest: only what it says opens or follows the quest is kept (names of linked quests)
        if last is not None and g:
            names = [n for n in linked(t) if n]
            qnames = [n for n in names if norm(n) in idx]
            cnt = re.search(r"Complete (\d+) quests?|(\d+) prerequisite quests|Complete (\d+) quests first", t)
            if re.search(r"Prerequisite (?:to|for)|Leads to|eligible for", t, re.I) and qnames and not re.search(r"Prerequisite: Complete", t):
                if "leads" not in last: last["leads"] = [qnames[0], (match(idx, qnames[0]) or [None])[0]]
            elif re.search(r"Complete|Requires|Starts? with|starting with|Opens after|first|Same prerequisites", t) and qnames:
                if "pre" not in last:
                    last["pre"] = {"first": [qnames[0], (match(idx, qnames[0], side=last.get("side")) or [None])[0]]}
                    n = next((int(x) for x in (cnt.groups() if cnt else ()) if x), None)
                    if n: last["pre"]["n"] = n
            elif re.search(r"Same prerequisites as", t):
                pass
            elif re.match(r"Breadcrumb|Can pick up breadcrumb|Pick up non-required breadcrumb", t) and names:
                last["crumb"] = names[0]
    # "Same prerequisites as X": copy X's
    for gr in groups:
        by = {q["n"]: q for q in gr["quests"]}
        for q in gr["quests"]:
            if "pre" not in q and q.get("share") == "pre":
                pass
    # dungeons the guide gives no level ranges for: our estimate from their bosses' levels, the way the guide's ranges sit
    # against the bosses elsewhere (hard about 4 under the lowest boss, at level 1-2 over, easy 4-5 above that)
    for gr in groups:
        if "lv" not in gr and gr["key"] in ESTIMATED: gr["lv"] = {**ESTIMATED[gr["key"]], "est": True}
    out = {"source": "a WoW Forever dungeon quest guide pasted by the owner: facts only (quests, levels, starts, prerequisites)",
           "fetched": datetime.date.today().isoformat(), "groups": groups}
    with open(OUT, "w", encoding="utf-8") as f: json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    n = sum(len(g["quests"]) for g in groups); m = sum(1 for g in groups for q in g["quests"] if q["ids"])
    print(f"{len(groups)} groups, {n} quests, {m} matched to quest ids")
    for g in groups:
        for q in g["quests"]:
            if not q["ids"]: print("  no id:", g["key"], g.get("wing") or "", "|", q["n"])

if __name__ == "__main__":
    main(sys.argv[1])
