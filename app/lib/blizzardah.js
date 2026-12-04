// The auction house straight from Blizzard's Game Data API: the same hourly snapshot sites like Undermine Exchange use,
// fetched with the hub's own Blizzard keys. Each snapshot goes into the price history (lib/ahhistory.js) and the pooled
// shared/ahprices, beside the add-on's scans: lowest buyout each, how many listed, the cheapest 12 price tiers.
//   test(cfg)   which connected realms (WoW Forever's rulesets) and auction houses the namespace has, and in which shape
//   pull(...)   one snapshot for the realm and house chosen in Settings (config.blizzard.ah = { on, realm, house })
// Blizzard serves two shapes: the classic one (/connected-realm/{id}/auctions/index lists houses: Alliance, Horde,
// Blackwater; buyout is for the whole stack) and the retail one (/connected-realm/{id}/auctions, plus region-wide
// commodities with unit_price). Both are read the same way: price each = unit_price, else buyout / quantity.
const { getToken } = require("./blizzard");

const NS = (cfg) => (cfg.ah && cfg.ah.namespace) || "dynamic-forever-us";
const base = (cfg) => cfg.apiBase || "https://us.api.blizzard.com";
const lastMod = {}; // url -> Last-Modified seen, so an unchanged snapshot isn't downloaded twice
let status = { at: 0, ok: null, message: "not run yet" };

async function get(cfg, path, opts = {}) {
  const t = await getToken(cfg);
  const url = base(cfg) + path + (path.includes("?") ? "&" : "?") + "locale=en_US";
  const headers = { Authorization: "Bearer " + t, "Battlenet-Namespace": opts.ns || NS(cfg) };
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
const idFromHref = (h) => { const m = /connected-realm\/(\d+)/.exec(h || ""); return m ? Number(m[1]) : null; };

// Where the character's own realm lives: its profile links to the realm with the exact namespace and id
// ("…/data/wow/realm/5001?namespace=dynamic-forever-us"), and the realm links to its connected realm.
async function fromProfile(cfg) {
  if (!cfg.character) return null;
  const pr = await get(cfg, "/profile/wow/character/" + cfg.character, { ns: cfg.namespace || "profile-forever-us" });
  const rk = pr.json && pr.json.realm;
  const href = rk && rk.key && rk.key.href;
  if (!href) {
    // no realm (WoW Forever has none): say what the profile does have, and every namespace its links name
    const nss = new Set(), seen = (o, d = 0) => {
      if (!o || typeof o !== "object" || d > 6) return;
      for (const [k, v] of Object.entries(o)) {
        if (k === "href" && typeof v === "string") { try { const n = new URL(v).searchParams.get("namespace"); if (n) nss.add(n); } catch {} }
        else seen(v, d + 1);
      }
    };
    seen(pr.json);
    return { note: `The character's profile didn't link to a realm (${pr.status || pr.error}). Its fields: ${pr.json ? Object.keys(pr.json).join(", ") : "none"}. Namespaces its links name: ${[...nss].join(", ") || "none"}.`, namespaces: [...nss] };
  }
  const u = new URL(href), ns = u.searchParams.get("namespace");
  const out = { namespace: ns, realmId: rk.id, realmName: (typeof rk.name === "string" ? rk.name : rk.name && rk.name.en_US) || rk.slug || "", href: u.pathname };
  const r = await get(cfg, u.pathname, { ns });
  const ch = r.json && r.json.connected_realm && r.json.connected_realm.href;
  out.connectedId = idFromHref(ch);
  if (!out.connectedId) out.note = `The realm didn't link to a connected realm (${r.status || r.error}).`;
  return out;
}
// one connected realm: its realm names, and its auctions in either shape
async function probeRealm(cfg, id, ns) {
  const realm = { id, names: [], houses: null, style: null, auctions: null };
  const cr = await get(cfg, `/data/wow/connected-realm/${id}`, { ns });
  if (cr.json) realm.names = (cr.json.realms || []).map((r) => (typeof r.name === "string" ? r.name : r.name && r.name.en_US) || r.slug).filter(Boolean);
  const hi = await get(cfg, `/data/wow/connected-realm/${id}/auctions/index`, { ns });
  if (hi.json && Array.isArray(hi.json.auctions)) {
    realm.style = "classic";
    realm.houses = hi.json.auctions.map((h) => ({ id: h.id, name: (typeof h.name === "string" ? h.name : h.name && h.name.en_US) || "House " + h.id }));
  } else {
    const a = await get(cfg, `/data/wow/connected-realm/${id}/auctions`, { ns, timeout: 90000 });
    if (a.json && Array.isArray(a.json.auctions)) { realm.style = "retail"; realm.auctions = a.json.auctions.length; }
    else realm.why = `auctions answered ${hi.status || hi.error} and ${a.status || a.error}`;
  }
  return realm;
}

// What the namespace offers: each connected realm with its realm names, its auction houses (classic shape) or a count of
// its auctions (retail shape), and whether region-wide commodities answer. Nothing is stored.
async function test(cfg) {
  const out = { namespace: NS(cfg), realms: [], commodities: null, notes: [] };
  // first follow the character's own profile: it names the namespace and realm Blizzard really uses
  const pf = await fromProfile(cfg).catch((e) => ({ note: e.message }));
  if (pf && pf.namespace) {
    out.namespace = pf.namespace;
    out.notes.push(`Your character's realm: ${pf.realmName || pf.realmId} (realm ${pf.realmId}${pf.connectedId ? ", connected realm " + pf.connectedId : ""}) in ${pf.namespace}`);
  }
  if (pf && pf.note) out.notes.push(pf.note);
  // nothing to follow: try the namespaces the profile's links name, then the likely ones, and say what each answers
  // (only reported here; one that answers with WoW Forever's rulesets can then be set with blizzard.ah.namespace)
  if (!(pf && pf.namespace)) {
    const cands = [...new Set([...((pf && pf.namespaces) || []).filter((n) => /^dynamic-/.test(n)), ...((pf && pf.namespaces) || []).map((n) => n.replace(/^(profile|static)-/, "dynamic-")),
      NS(cfg), "dynamic-forever-us", "dynamic-classic-us", "dynamic-classic1x-us", "dynamic-classicann-us", "dynamic-us"])].slice(0, 10);
    out.tried = [];
    for (const ns of cands) {
      const idx = await get(cfg, "/data/wow/connected-realm/index", { ns });
      const ids = idx.json ? (idx.json.connected_realms || []).map((x) => idFromHref(x.href)).filter(Boolean) : [];
      const names = [];
      for (const id of ids.slice(0, 4)) {
        const cr = await get(cfg, `/data/wow/connected-realm/${id}`, { ns });
        if (cr.json) names.push(...(cr.json.realms || []).map((r) => (typeof r.name === "string" ? r.name : r.name && r.name.en_US) || r.slug).filter(Boolean).map((n) => `${n} (${id})`));
      }
      out.tried.push({ ns, status: idx.status || idx.error, realms: ids.length, names });
      out.notes.push(`${ns}: ${idx.json ? `${ids.length} connected realms${names.length ? ", e.g. " + names.slice(0, 5).join(", ") : ""}` : "answered " + (idx.status || idx.error)}`);
    }
  }
  const ns = out.namespace;
  const idx = await get(cfg, "/data/wow/connected-realm/index", { ns });
  if (!idx.json && pf && pf.connectedId) {
    // no index in this namespace, but the character's connected realm itself may answer
    out.notes.push(`The connected realm list answered ${idx.status || idx.error}; trying your character's connected realm directly.`);
    const realm = await probeRealm(cfg, pf.connectedId, ns);
    realm.mine = true;
    out.realms.push(realm);
    if (!realm.style) out.notes.push(`Connected realm ${pf.connectedId}: ${realm.why}`);
    const c = await get(cfg, "/data/wow/auctions/commodities", { ns, timeout: 90000 });
    out.commodities = c.json && Array.isArray(c.json.auctions) ? c.json.auctions.length : null;
    if (out.commodities == null) out.notes.push(`Region-wide commodities answered ${c.status || c.error}`);
    out.ok = !!realm.style || out.commodities != null;
    out.message = out.ok ? "Found auctions for your character's realm." : `Blizzard knows your realm in ${ns} but serves no auctions for it.`;
    return out;
  }
  if (!idx.json) {
    out.ok = false;
    out.message = idx.status === 404 ? `Blizzard has no connected realms in ${ns}: it may not serve WoW Forever auctions (yet).`
      : idx.status === 401 || idx.status === 403 ? "Blizzard refused the keys (check them above)." : `Blizzard answered ${idx.status || idx.error}.`;
    return out;
  }
  const ids = (idx.json.connected_realms || []).map((x) => idFromHref(x.href)).filter(Boolean).slice(0, 30);
  if (pf && pf.connectedId && !ids.includes(pf.connectedId)) ids.unshift(pf.connectedId);
  for (const id of ids) {
    const realm = await probeRealm(cfg, id, ns);
    if (pf && id === pf.connectedId) realm.mine = true;
    if (!realm.style) out.notes.push(`Realm ${id}: no auctions (${realm.why})`);
    out.realms.push(realm);
  }
  if (out.realms.some((r) => r.style === "retail")) {
    const c = await get(cfg, "/data/wow/auctions/commodities", { ns, timeout: 90000 });
    out.commodities = c.json && Array.isArray(c.json.auctions) ? c.json.auctions.length : null;
  }
  out.ok = out.realms.some((r) => r.style);
  out.message = out.ok ? `Found ${out.realms.filter((r) => r.style).length} connected realm(s) with auctions.` : "Blizzard lists realms here but none of them answered with auctions.";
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
  const ah = cfg.ah || {};
  if (!ah.realm) return (status = { at: Date.now(), ok: false, message: "Pick a realm and house in Settings first." });
  const paths = ah.house ? [`/data/wow/connected-realm/${ah.realm}/auctions/${ah.house}`]
    : [`/data/wow/connected-realm/${ah.realm}/auctions`, "/data/wow/auctions/commodities"];
  let listings = 0, items = 0, fresh = false, at = 0;
  const failed = [];
  const all = new Map();
  for (const path of paths) {
    const r = await get(cfg, path, { since: true, timeout: 120000 });
    if (r.status === 304) continue;
    if (!r.json) { failed.push(`${path.endsWith("/commodities") ? "commodities" : "auction house"}: ${r.status || r.error}`); continue; }
    fresh = true; at = Math.max(at, r.modified || Date.now());
    listings += (r.json.auctions || []).length;
    for (const [k, v] of aggregate(r.json.auctions)) {
      const e = all.get(k);
      if (!e) all.set(k, v);
      else { e.p = Math.min(e.p, v.p); e.n += v.n; for (const [tp, tn] of v.tiers) e.tiers.set(tp, (e.tiers.get(tp) || 0) + tn); }
    }
  }
  if (!fresh && failed.length === paths.length) return (status = { at: Date.now(), ok: false, message: `Blizzard answered ${failed.join(", ")}.` });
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
  store.set("shared/ahprices", { items: prices, updatedAt: Date.now() });
  status = { at: Date.now(), ok: true, snapshot: at, listings, items, message: `${listings} listings, ${items} items` };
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

module.exports = { test, pull, schedule, getStatus, aggregate, unitPrice };
