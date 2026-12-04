// The auction house straight from Blizzard's Game Data API: the hourly snapshot sites like Undermine Exchange use,
// fetched with the hub's own Blizzard keys. Each snapshot goes into the price history (lib/ahhistory.js) and the pooled
// shared/ahprices, beside the add-on's scans: lowest buyout each, how many listed, the cheapest 12 price tiers.
// WoW Forever has no realms: its auctions sit under rulesets (1 PvP, 2 Normal, 3 Roleplay, 15 Roleplay PvP) in the
// dynamic-forever-us namespace (dynamic-forever-eu in Europe), each with auction houses by id (Alliance, Horde, Blackwater):
//   /data/wow/ruleset/index                          the rulesets
//   /data/wow/ruleset/{id}/auctions/index            its houses (the bare /auctions answers 404)
//   /data/wow/ruleset/{id}/auctions/{house}          the house's listings (no auctions array = an empty house)
//   /data/wow/ruleset/{id}/auctions/{house}/commodities   stackables, priced each (or the snapshot's commodities.href)
// Every house id shows under every ruleset, and which one is really yours isn't clear, so the test counts each house's
// listings and the owner picks.
//   test(cfg, ruleset)  the rulesets, and the chosen ruleset's houses with their listing counts
//   pull(...)           one snapshot of the house chosen in Settings (config.blizzard.ah = { on, ruleset, house })
// Listings: regular ones have buyout for the whole stack, commodities unit_price; price each = unit_price, else buyout / quantity.
const { getToken } = require("./blizzard");

const NS = (cfg) => (cfg.ah && cfg.ah.namespace) || "dynamic-forever-us";
const base = (cfg) => cfg.apiBase || "https://us.api.blizzard.com";
const lastMod = {}; // url -> Last-Modified seen, so an unchanged snapshot isn't downloaded twice
let status = { at: 0, ok: null, message: "not run yet" };

// path is an API path, or a link from a response; links are followed only on the API's own host (the token goes with them)
async function get(cfg, path, opts = {}) {
  const t = await getToken(cfg);
  let u;
  try { u = new URL(path, base(cfg)); } catch { return { status: 0, error: "bad link" }; }
  if (u.origin !== new URL(base(cfg)).origin) return { status: 0, error: "link to another host" };
  u.searchParams.delete("namespace"); u.searchParams.set("locale", "en_US");
  const url = u.toString();
  const headers = { Authorization: "Bearer " + t, "Battlenet-Namespace": opts.ns || NS(cfg) }; // fetch asks for gzip itself and unpacks it
  if (opts.since && lastMod[url]) headers["If-Modified-Since"] = lastMod[url];
  const ctl = new AbortController(), timer = setTimeout(() => ctl.abort(), opts.timeout || 60000);
  try {
    const r = await fetch(url, { headers, signal: ctl.signal });
    if (r.status === 304) return { status: 304 };
    if (!r.ok) return { status: r.status };
    const json = await r.json();
    const lm = r.headers.get("last-modified");
    if (lm && opts.since) lastMod[url] = lm;
    return { status: r.status, json, modified: lm ? Date.parse(lm) : 0 };
  } catch (e) { return { status: 0, error: e.name === "AbortError" ? "timed out" : e.message }; }
  finally { clearTimeout(timer); }
}
const nameOf = (n) => (typeof n === "string" ? n : n && (n.en_US || Object.values(n).find((v) => typeof v === "string"))) || "";
// entries of an index answer, whatever the array is called: { id, name, href }
function entries(json, re) {
  if (!json || typeof json !== "object") return [];
  const arr = Object.values(json).find((v) => Array.isArray(v) && v.some((x) => x && typeof x === "object" && (x.id != null || (x.key && x.key.href)))) || [];
  return arr.map((x) => {
    const href = (x.key && x.key.href) || x.href || "";
    const m = re.exec(href);
    return { id: Number(x.id) || (m ? Number(m[1]) : 0), name: nameOf(x.name), href };
  }).filter((x) => x.id > 0);
}
const RULESETS = { 1: "PvP", 2: "Normal", 3: "Roleplay", 15: "Roleplay PvP" };

async function rulesets(cfg) {
  const r = await get(cfg, "/data/wow/ruleset/index");
  return { status: r.status || r.error, list: entries(r.json, /ruleset\/(\d+)/).map((x) => ({ ...x, name: x.name || RULESETS[x.id] || "Ruleset " + x.id })) };
}
async function houses(cfg, ruleset) {
  const r = await get(cfg, `/data/wow/ruleset/${ruleset}/auctions/index`);
  return { status: r.status || r.error, list: entries(r.json, /auctions\/(\d+)/).map((x) => ({ id: x.id, name: x.name || "House " + x.id })) };
}

// What Blizzard offers: the rulesets, and for one of them (the saved one, else Normal) its houses, each with how many
// listings it has right now and whether it has commodities. Nothing is stored.
async function test(cfg, want) {
  const out = { namespace: NS(cfg), rulesets: [], ruleset: null, houses: [], notes: [] };
  const rs = await rulesets(cfg);
  out.rulesets = rs.list;
  if (!rs.list.length) out.notes.push(`The ruleset list answered ${rs.status}; trying the usual rulesets.`);
  const ids = rs.list.length ? rs.list.map((x) => x.id) : [1, 2, 3, 15];
  if (!rs.list.length) out.rulesets = ids.map((id) => ({ id, name: RULESETS[id] }));
  const r0 = Number(want) || Number(cfg.ah && (cfg.ah.ruleset || cfg.ah.realm)) || 0;
  out.ruleset = ids.includes(r0) ? r0 : ids.includes(2) ? 2 : ids[0];
  const hs = await houses(cfg, out.ruleset);
  if (!hs.list.length) {
    out.ok = false;
    out.message = hs.status === 401 || hs.status === 403 || rs.status === 401 || rs.status === 403 ? "Blizzard refused the keys (check them above)."
      : `Blizzard listed no auction houses for ruleset ${out.ruleset} in ${out.namespace} (it answered ${hs.status}).`;
    return out;
  }
  // count each house's listings, three at a time (each snapshot can be a few megabytes)
  const queue = [...hs.list];
  const work = async () => {
    for (let h; (h = queue.shift()); ) {
      const a = await get(cfg, `/data/wow/ruleset/${out.ruleset}/auctions/${h.id}`, { timeout: 120000 });
      const row = { ...h, listings: null, commodities: false };
      if (a.json) { row.listings = Array.isArray(a.json.auctions) ? a.json.auctions.length : 0; row.commodities = !!(a.json.commodities && a.json.commodities.href); }
      else row.why = String(a.status || a.error);
      out.houses.push(row);
    }
  };
  await Promise.all([work(), work(), work()]);
  out.houses.sort((a, b) => a.id - b.id);
  out.ok = out.houses.some((h) => h.listings > 0);
  out.message = out.ok ? `Ruleset ${out.ruleset}: ${out.houses.filter((h) => h.listings > 0).length} of ${out.houses.length} auction houses have listings.`
    : `Ruleset ${out.ruleset}'s auction houses answered but none has listings right now.`;
  return out;
}

// One listing's price each, in copper (0 when it has no buyout: bid-only listings don't set a price)
function unitPrice(a) {
  const q = Math.max(1, Number(a.quantity) || 1);
  if (a.unit_price > 0) return Math.round(a.unit_price);
  if (a.buyout > 0) return Math.round(a.buyout / q);
  return 0;
}
// a snapshot's listings, by item (and by item and random suffix, "15212:1018", like the add-on's keys)
function aggregate(auctions) {
  const by = new Map();
  const add = (key, p, q) => {
    let e = by.get(key);
    if (!e) by.set(key, (e = { p, n: 0, tiers: new Map() }));
    e.p = Math.min(e.p, p); e.n += q; e.tiers.set(p, (e.tiers.get(p) || 0) + q);
  };
  for (const a of auctions || []) {
    const id = a && a.item && Number(a.item.id), p = unitPrice(a), q = Math.max(1, Number(a.quantity) || 1);
    if (!(id > 0) || !(p > 0)) continue;
    add(String(id), p, q);
    const rand = Number(a.item.rand) || 0;
    if (rand) add(`${id}:${rand}`, p, q);
  }
  return by;
}

// One snapshot into the price history and the pooled shared/ahprices (only where it's newer than what's there)
async function pull(store, cfg, history, log) {
  const ah = cfg.ah || {}, rs = ah.ruleset || ah.realm;
  if (!rs || !ah.house) return (status = { at: Date.now(), ok: false, message: "Pick a ruleset and auction house in Settings first." });
  const main = `/data/wow/ruleset/${rs}/auctions/${ah.house}`;
  let listings = 0, items = 0, fresh = false, at = 0;
  const failed = [], all = new Map();
  const take = (r) => {
    fresh = true; at = Math.max(at, r.modified || Date.now());
    const list = Array.isArray(r.json.auctions) ? r.json.auctions : Array.isArray(r.json.commodities) ? r.json.commodities : [];
    listings += list.length;
    for (const [k, v] of aggregate(list)) {
      const e = all.get(k);
      if (!e) all.set(k, v);
      else { e.p = Math.min(e.p, v.p); e.n += v.n; for (const [tp, tn] of v.tiers) e.tiers.set(tp, (e.tiers.get(tp) || 0) + tn); }
    }
  };
  const r = await get(cfg, main, { since: true, timeout: 120000 });
  if (r.json) take(r); else if (r.status !== 304) failed.push(`auction house: ${r.status || r.error}`);
  // commodities: the snapshot's own link when it gives one, else the usual path; a 404 just means the house has none
  const link = r.json && r.json.commodities && typeof r.json.commodities.href === "string" ? r.json.commodities.href : main + "/commodities";
  const c = await get(cfg, link, { since: true, timeout: 120000 });
  if (c.json) take(c); else if (c.status !== 304 && c.status !== 404) failed.push(`commodities: ${c.status || c.error}`);
  if (!fresh && failed.length && r.status !== 304) return (status = { at: Date.now(), ok: false, message: `Blizzard answered ${failed.join(", ")}.` });
  if (!fresh) return (status = { ...status, at: Date.now(), ok: true, message: "No new snapshot since the last one (Blizzard updates about once an hour)." });
  const cur = store.get("shared/ahprices") || {}; const prices = { ...(cur.items || {}) };
  for (const [k, v] of all) {
    history.record(k, v.p, v.n, at);
    if (k.includes(":")) continue;
    items++;
    if (prices[k] && prices[k].at >= at) continue; // a scan in game since the snapshot is newer
    const tiers = [...v.tiers].sort((a, b) => a[0] - b[0]).slice(0, 12);
    prices[k] = { p: v.p, n: v.n, at, l: tiers, src: "blizzard" };
  }
  if (items) store.set("shared/ahprices", { items: prices, updatedAt: Date.now() });
  status = { at: Date.now(), ok: true, snapshot: at, listings, items, message: listings ? `${listings} listings, ${items} items${failed.length ? ` (${failed.join(", ")})` : ""}` : "The auction house is empty right now." };
  if (log) log(`Auction house from Blizzard: ${status.message} (snapshot ${new Date(at).toISOString()})`);
  return status;
}

let timer = null;
// every hour while it's on (Blizzard refreshes about hourly; an unchanged snapshot costs one small request)
function schedule(store, getCfg, history, log) {
  clearInterval(timer); clearTimeout(timer);
  const run = () => { const cfg = getCfg(); if (cfg.ah && cfg.ah.on && cfg.clientId) pull(store, cfg, history, log).catch((e) => { status = { at: Date.now(), ok: false, message: e.message }; }); };
  timer = setTimeout(() => { run(); timer = setInterval(run, 60 * 60 * 1000); }, 60 * 1000);
}
const getStatus = () => status;

module.exports = { test, pull, schedule, getStatus, aggregate, unitPrice, RULESETS };
