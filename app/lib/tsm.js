// TradeSkillMaster's accounting, read from its own saved file (TradeSkillMaster.lua, next to LevelingLedger.lua):
// what you sold, bought, had expire and cancelled, as TSM recorded it. TSM keeps these as CSV text in its saved
// variables ("...@internalData@csvSales" and so on); only those strings are read, by pattern, so the rest of a file
// that can run to tens of megabytes is never parsed. Read-only: TSM's code isn't used or copied, only its saved data.
//   extractTsm(text) -> { sales, buys, expired, cancelled }, each [{ id, q, p, who, other, at, src }] (newest last)
// The hub reads this PC's file; relays send just this extract (POST /api/relay/tsm). Kept per person in shared/tsmacct.
const KINDS = { csvSales: "sales", csvBuys: "buys", csvExpired: "expired", csvCancelled: "cancelled" };
const KEEP_DAYS = 180, MAX_ROWS = 4000;

// a Lua string literal's body, unescaped (\n, \", \\, \ddd)
function unlua(s) {
  return s.replace(/\\(\d{1,3}|.)/gs, (_, c) => {
    if (/^\d+$/.test(c)) return String.fromCharCode(Number(c));
    return { n: "\n", t: "\t", r: "\r", "\\": "\\", '"': '"', "'": "'", "\n": "\n" }[c] ?? c;
  });
}
function parseCsv(body) {
  const lines = body.split(/\r?\n/).filter((l) => l.trim());
  if (!lines.length) return [];
  const head = lines[0].split(",").map((h) => h.trim());
  const col = (n) => head.indexOf(n);
  const ci = { item: col("itemString"), q: col("quantity"), stack: col("stackSize"), p: col("price"), other: col("otherPlayer"), who: col("player"), at: col("time"), src: col("source") };
  if (ci.item < 0 || ci.at < 0) return [];
  const cut = Date.now() / 1000 - KEEP_DAYS * 86400, out = [];
  for (const line of lines.slice(1)) {
    const f = line.split(",");
    const m = /^i:(\d{1,9})/.exec(f[ci.item] || ""); if (!m) continue;
    const at = Number(f[ci.at]); if (!(at > cut)) continue;
    const row = { id: Number(m[1]), q: Math.max(1, Number(f[ci.q >= 0 ? ci.q : ci.stack]) || 1), at: Math.round(at) };
    if (ci.p >= 0 && Number(f[ci.p]) > 0) row.p = Math.round(Number(f[ci.p]));
    if (ci.who >= 0 && f[ci.who]) row.who = String(f[ci.who]).slice(0, 40);
    if (ci.other >= 0 && f[ci.other]) row.other = String(f[ci.other]).slice(0, 40);
    if (ci.src >= 0 && f[ci.src]) row.src = String(f[ci.src]).slice(0, 20);
    out.push(row);
  }
  return out.sort((a, b) => a.at - b.at).slice(-MAX_ROWS);
}
function extractTsm(text) {
  const out = { sales: [], buys: [], expired: [], cancelled: [] };
  const re = /\["([^"\n]{0,200}@(csvSales|csvBuys|csvExpired|csvCancelled))"\]\s*=\s*"((?:[^"\\]|\\.)*)"/gs;
  let m;
  while ((m = re.exec(String(text || "")))) out[KINDS[m[2]]].push(...parseCsv(unlua(m[3])));
  for (const k of Object.keys(out)) out[k] = out[k].sort((a, b) => a.at - b.at).slice(-MAX_ROWS);
  return out;
}
// a relay's upload, checked: the same shape, numbers only where numbers belong, capped
function cleanTsm(d) {
  const out = { sales: [], buys: [], expired: [], cancelled: [] };
  for (const k of Object.keys(out)) for (const r of Array.isArray(d && d[k]) ? d[k].slice(-MAX_ROWS) : []) {
    if (!r || !(r.id > 0) || !(r.at > 0)) continue;
    const row = { id: Math.round(r.id), q: Math.max(1, Math.round(Number(r.q) || 1)), at: Math.round(r.at) };
    if (r.p > 0) row.p = Math.round(r.p);
    for (const f of ["who", "other", "src"]) if (typeof r[f] === "string") row[f] = r[f].slice(0, 40);
    out[k].push(row);
  }
  return out;
}
// one source's records into shared/tsmacct (per person): { sources: { "This PC/<account>" or "<device>/<account>": {...} } }
function storeTsm(store, key, data) {
  const doc = store.get("shared/tsmacct") || {}; const sources = { ...(doc.sources || {}) };
  const next = { ...cleanTsm(data), at: Date.now() };
  const prev = sources[key];
  if (prev && ["sales", "buys", "expired", "cancelled"].every((k) => JSON.stringify(prev[k]) === JSON.stringify(next[k]))) return false;
  sources[key] = next;
  store.set("shared/tsmacct", { sources, updatedAt: Date.now() });
  return true;
}

module.exports = { extractTsm, cleanTsm, storeTsm, unlua };
