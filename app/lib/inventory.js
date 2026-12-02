// Every character the add-on knows, across all WoW accounts, with gold, bags and bank:
// kept in shared/inventories (not per character, so every ledger sees all of them) and item names in shared/items.
const history = require("./ahhistory");
const path = require("path");
const { arr } = require("./lua");

const toCounts = (o) => {
  const out = {};
  for (const [id, n] of Object.entries(o || {})) if (/^\d+$/.test(id) && n > 0) out[id] = n;
  return out;
};

// file: ...\WTF\Account\<account>\SavedVariables\LevelingLedger.lua
const accountOf = (file) => path.basename(path.dirname(path.dirname(file || ""))) || "";

// A row is a full name when it has a surname ("Talwyn Orda"); a first name alone ("Talwyn") is a WoW Forever
// character recorded by an add-on before 1.0.46, so once any full-name row shares that first name the old row is
// stale. And a character shows once: the newest row for each name, whatever file or account it came from.
const nameOf = (x) => String((x && x.name) || "").trim();
const isFull = (x) => /\s/.test(nameOf(x));
function tidy(chars) {
  const fullFirsts = new Set(Object.values(chars).filter(isFull).map((x) => nameOf(x).split(/\s+/)[0].toLowerCase()));
  const out = {}, newest = new Map(); let changed = false;
  for (const [id, x] of Object.entries(chars)) {
    if (!x || !nameOf(x)) { changed = true; continue; }
    if (!isFull(x) && fullFirsts.has(nameOf(x).toLowerCase())) { changed = true; continue; }
    const k = nameOf(x).toLowerCase(), o = newest.get(k);
    if (o) { changed = true; if ((out[o].at || 0) >= (x.at || 0)) continue; delete out[o]; }
    newest.set(k, id); out[id] = x;
  }
  return { chars: out, changed };
}
// at startup: clear what earlier versions left behind
function tidyInventories(store) {
  const cur = store.get("shared/inventories"); if (!cur || !cur.chars) return 0;
  const t = tidy(cur.chars);
  if (t.changed) store.set("shared/inventories", { ...cur, chars: t.chars, updatedAt: Date.now() });
  return Object.keys(cur.chars).length - Object.keys(t.chars).length;
}

function mergeInventories(store, data, file) {
  if (!data || !data.chars) return false;
  const account = accountOf(file);
  const cur = store.get("shared/inventories") || { chars: {} };
  const chars = { ...cur.chars };
  let changed = false;
  // auction sales from each character's mail (the add-on's chars[...].sales: sold with the invoice, expired), for every
  // character of this person, merged across devices by each letter's key: shared/sales { list: [{ c, k, n, q, p, cut, dep, at }] }
  {
    const prev = store.get("shared/sales") || {}; const list = (prev.list || []).slice(); const seen = new Set(list.map((e) => e.key));
    let added = 0;
    for (const [key, c] of Object.entries(data.chars)) {
      if (!c || !c.sales || typeof c.sales !== "object") continue;
      const who = c.surname ? `${c.name} ${c.surname}` : String(c.name || key).split("-")[0];
      for (const e of arr(c.sales)) {
        if (!e || !e.key || (e.k !== "s" && e.k !== "x")) continue;
        const k = `${who}|${e.key}`; if (seen.has(k)) continue;
        list.push({ c: String(who).slice(0, 60), k: e.k, n: String(e.n || "").slice(0, 80), q: Number(e.q) || 1, p: Number(e.p) || 0, cut: Number(e.cut) || 0, dep: Number(e.dep) || 0, at: (Number(e.at) || 0) * 1000, key: k.slice(0, 200) });
        seen.add(k); added++;
      }
    }
    if (added) { list.sort((a, b) => a.at - b.at); store.set("shared/sales", { list: list.slice(-5000), updatedAt: Date.now() }); }
  }
  // first names that have a full-name row (add-on 1.0.46+): an entry under that first name alone isn't added
  const fullFirsts = new Set([...Object.values(chars).filter(isFull).map((x) => nameOf(x).split(/\s+/)[0].toLowerCase()),
    ...Object.values(data.chars).filter((c) => c && c.surname && c.name).map((c) => String(c.name).trim().toLowerCase())]);
  for (const [key, c] of Object.entries(data.chars)) {
    if (!c || !c.name) continue;
    if (!c.surname && fullFirsts.has(String(c.name).trim().toLowerCase())) continue;
    const id = `${account}/${key}`;
    const prev = chars[id];
    const at = (c.stateAt || c.bagsAt || 0) * 1000;
    if (prev && prev.at >= at && !(c.bankAt && c.bankAt * 1000 > (prev.bankAt || 0))) continue;
    chars[id] = {
      // the full name (WoW Forever: first name and surname), so two characters with one first name stay apart
      name: [c.name, c.surname].filter(Boolean).join(" "), first: c.name, key, account, level: c.level || null, cls: c.class || "", faction: c.faction || "",
      money: c.money != null ? c.money : (prev && prev.money) ?? null,
      rested: c.rested || 0, zone: c.zone || "", subzone: c.subzone || "", at,
      // for the rested estimate: resting (inn or city) when last seen, and the size of this level's XP bar
      resting: !!c.resting, xp: c.lastXP ?? null, xpMax: (c.xpMax && c.level && c.xpMax[c.level]) || null,
      bags: c.bags ? toCounts(c.bags) : (prev && prev.bags) || {}, bagsAt: (c.bagsAt || 0) * 1000 || (prev && prev.bagsAt) || 0,
      bank: c.bank ? toCounts(c.bank) : (prev && prev.bank) || {}, bankAt: (c.bankAt || 0) * 1000 || (prev && prev.bankAt) || 0,
      // how many of those are soulbound (add-on 1.0.69+): left out of what could sell at the auction house
      bagsBound: c.bags ? toCounts(c.bagsBound || {}) : (prev && prev.bagsBound) || {}, bankBound: c.bank ? toCounts(c.bankBound || {}) : (prev && prev.bankBound) || {},
      // the bags themselves: in the bag slots (and reagent slot), and in the bank's bag slots
      bagItems: Array.isArray(c.bagItems) ? c.bagItems.map(Number).filter((n) => n > 0) : c.bagItems && typeof c.bagItems === "object" ? Object.values(c.bagItems).map(Number).filter((n) => n > 0) : (prev && prev.bagItems) || [],
      bankBagItems: Array.isArray(c.bankBagItems) ? c.bankBagItems.map(Number).filter((n) => n > 0) : c.bankBagItems && typeof c.bankBagItems === "object" ? Object.values(c.bankBagItems).map(Number).filter((n) => n > 0) : (prev && prev.bankBagItems) || [],
      professions: Object.fromEntries(Object.entries(c.skills || {}).map(([n, v]) => [n, v.rank || 0])),
    };
    if (JSON.stringify(prev) !== JSON.stringify(chars[id])) changed = true;
  }
  // add-ons before 1.0.46 filed WoW Forever characters by first name and realm ("Talwyn-Normal"), one entry for every
  // character with that first name; once the full names arrive from that account, the old entry goes
  const t = tidy(chars);
  if (t.changed) changed = true;
  if (changed) store.set("shared/inventories", { chars: t.chars, updatedAt: Date.now() });
  if (changed) recordWealth(store, t.chars);
  // auction prices (whole account): the newest price seen per item wins, across every account and device
  if (data.ah && typeof data.ah === "object") {
    const cur = store.get("shared/ahprices") || {}; const items = { ...(cur.items || {}) }; let n = 0;
    for (const [id, v] of Object.entries(data.ah)) {
      if (!/^\d{1,9}$/.test(id) || !v || !(v.p > 0)) continue;
      const at = (v.at || 0) * 1000;
      history.record(id, v.p, v.n, at); // the day's row in the price history (lib/ahhistory.js; only on the hub)
      if (items[id] && items[id].at >= at) continue;
      // the price tiers the scan saw ({ {copper each, how many}, ... }, cheapest first), for costs at real quantities
      const tiers = (Array.isArray(v.l) ? v.l : v.l && typeof v.l === "object" ? Object.values(v.l) : [])
        .map((t) => (Array.isArray(t) ? t : t && typeof t === "object" ? Object.values(t) : [])).map(([tp, tn]) => [Math.round(Number(tp)), Math.round(Number(tn))])
        .filter(([tp, tn]) => tp > 0 && tn > 0).sort((a, b) => a[0] - b[0]).slice(0, 12);
      items[id] = { p: Math.round(v.p), n: v.n || 0, at, ...(tiers.length ? { l: tiers } : {}) }; n++;
    }
    if (n) store.set("shared/ahprices", { items, updatedAt: Date.now() });
  }
  // random-suffix gear: prices by item and suffix go into the price history ("15212:1018"); what each item is (type,
  // slot, item and required level, vendor price), its stats, and each suffix's name into shared/ahmeta, pooled like the
  // prices: green gear, the upgrade finder and disenchant values use them
  if ((data.ahs && typeof data.ahs === "object") || (data.ahinfo && typeof data.ahinfo === "object")) {
    const meta = store.get("shared/ahmeta") || {};
    const items = { ...(meta.items || {}) }, suffixes = { ...(meta.suffixes || {}) }, stats = { ...(meta.stats || {}) };
    let changed2 = false;
    for (const [key, v] of Object.entries(data.ahs || {})) {
      const m = /^(\d{1,9}):(-?\d{1,6})$/.exec(key);
      if (!m || !v || !(v.p > 0)) continue;
      history.record(key, v.p, v.n, (v.at || 0) * 1000);
      const nm = typeof v.nm === "string" ? v.nm.slice(0, 60) : "";
      if (nm && suffixes[m[2]] !== nm) { suffixes[m[2]] = nm; changed2 = true; }
    }
    for (const [id, it] of Object.entries(data.ahinfo || {})) {
      if (!/^\d{1,9}$/.test(id) || !it || typeof it !== "object") continue;
      const row = { n: String(it.n || "").slice(0, 80), q: Number(it.q) || 0, il: Number(it.il) || 0, rl: Number(it.rl) || 0, k: String(it.k || "").slice(0, 30), t: String(it.t || "").slice(0, 40), loc: String(it.loc || "").slice(0, 30), sell: Number(it.sell) || 0 };
      if (JSON.stringify(items[id]) !== JSON.stringify(row)) { items[id] = row; changed2 = true; }
    }
    for (const [key, st] of Object.entries(data.ahstats || {})) {
      if (!/^\d{1,9}(:-?\d{1,6})?$/.test(key) || !st || typeof st !== "object") continue;
      const row = Object.fromEntries(Object.entries(st).filter(([k, v]) => /^[A-Z0-9_]{1,40}$/.test(k) && Number.isFinite(Number(v))).slice(0, 16).map(([k, v]) => [k, Number(v)]));
      if (Object.keys(row).length && JSON.stringify(stats[key]) !== JSON.stringify(row)) { stats[key] = row; changed2 = true; }
    }
    if (changed2) store.set("shared/ahmeta", { items, suffixes, stats, updatedAt: Date.now() });
  }
  // TradeSkillMaster's prices, read in game through its API (Tsm.lua), per person: the newest per item wins
  if (data.tsm && data.tsm.items && typeof data.tsm.items === "object") {
    const cur = store.get("shared/tsm") || {}; const items = { ...(cur.items || {}) }; let n = 0;
    for (const [id, v] of Object.entries(data.tsm.items)) {
      if (!/^\d{1,9}$/.test(id) || !v || typeof v !== "object") continue;
      const at = (Number(v.at) || 0) * 1000;
      if (items[id] && (items[id].at || 0) >= at) continue;
      const row = { at };
      for (const k of ["m", "mb", "h", "rm", "rs", "sr", "spd", "as", "ab"]) if (Number.isFinite(Number(v[k])) && Number(v[k]) > 0) row[k] = Number(v[k]);
      items[id] = row; n++;
    }
    if (n) store.set("shared/tsm", { items, updatedAt: Date.now() });
  }
  // item names and qualities the add-on has seen
  if (data.items) {
    const items = { ...((store.get("shared/items") || {}).items || {}) };
    let n = 0;
    for (const [id, it] of Object.entries(data.items)) if (it && it.n && !items[id]) { items[id] = [it.n, it.q ?? 1]; n++; }
    if (n) store.set("shared/items", { items, updatedAt: Date.now() });
  }
  return changed;
}

// Gold over time (shared/wealth, per person): each day, each character's gold and what its bags and bank would fetch
// at the auction house's newest prices (soulbound items left out). { days: { [day]: { [character]: [gold, worth] } } }, a year kept.
function recordWealth(store, chars) {
  const prices = (store.get("shared/ahprices") || {}).items || {};
  const day = String(history.dayOf(Date.now()));
  const doc = store.get("shared/wealth") || {}; const days = { ...(doc.days || {}) };
  const today = { ...(days[day] || {}) };
  for (const c of Object.values(chars || {})) {
    if (!c || c.money == null) continue;
    let worth = 0;
    for (const [src, bnd] of [[c.bags || {}, c.bagsBound || {}], [c.bank || {}, c.bankBound || {}]]) for (const [id, q] of Object.entries(src)) {
      const pr = prices[id], n = Math.max(0, (Number(q) || 0) - (Number(bnd[id]) || 0)); // soulbound ones can't be sold there
      if (pr && pr.p > 0) worth += pr.p * n;
    }
    today[c.name || c.key || "?"] = [Math.round(Number(c.money) || 0), Math.round(worth)];
  }
  days[day] = today;
  const keep = Object.keys(days).map(Number).sort((a, b) => b - a).slice(0, 365);
  store.set("shared/wealth", { days: Object.fromEntries(keep.map((d) => [d, days[d]])), updatedAt: Date.now() });
}

module.exports = { mergeInventories, tidyInventories, accountOf, recordWealth };
