// Auction price history, for everyone on the hub (like shared/ahprices): every price the add-ons report, kept as one
// row per item per day, so the page can tell a usual price from today's and show when prices run low or high.
// It lives in its own file (data/ahhistory.json), not the document store: it grows to a few megabytes, and the
// store's live updates send whole documents to every open page.
//   { v: 1, items: { [itemID]: [[day, lowest, highest, most listed], ...] } }   day = days since 1970 in the hub's time zone
// Rows older than KEEP_DAYS go; at most MAX_ITEMS items (the ones seen longest ago go first).
const fs = require("fs");
const path = require("path");

const KEEP_DAYS = 120, MAX_ITEMS = 30000;
// an item id, or an item id and its random suffix ("15212:1018": Fortified Leggings of the Monkey)
const KEY_RE = /^\d{1,9}(:-?\d{1,6})?$/;
let file = null, data = { v: 1, items: {} }, timer = null, medCache = null;

// the hub's local calendar day of a time (ms)
function dayOf(ms) { const d = new Date(ms); return Math.floor((ms - d.getTimezoneOffset() * 60000) / 86400000); }
const readFile = (f) => { const d = JSON.parse(fs.readFileSync(f, "utf8")); if (!d || !d.items || typeof d.items !== "object" || Array.isArray(d.items)) throw new Error("not a price history"); return d; };
// backupDir: where the daily backups keep their copies (ahhistory-YYYY-MM-DD.json); a history file that won't read
// comes back from the newest of them
function init(dataDir, backupDir) {
  file = path.join(dataDir, "ahhistory.json");
  data = { v: 1, items: {} };
  if (!fs.existsSync(file)) return;
  try { data = readFile(file); }
  catch {
    try { fs.copyFileSync(file, file + ".broken"); } catch {}
    const copies = backupDir && fs.existsSync(backupDir) ? fs.readdirSync(backupDir).filter((n) => /^ahhistory-\d{4}-\d{2}-\d{2}\.json$/.test(n)).sort().reverse() : [];
    for (const n of copies) { try { data = readFile(path.join(backupDir, n)); break; } catch {} }
  }
}
// rows a backup has that the history doesn't (days lost to a broken file or a restore), added back; returns how many
function mergeFrom(f) {
  const d = readFile(f);
  let n = 0;
  const cut = dayOf(Date.now()) - KEEP_DAYS;
  for (const [id, rows] of Object.entries(d.items)) {
    if (!KEY_RE.test(id) || !Array.isArray(rows)) continue;
    const cur = data.items[id] || [];
    const have = new Set(cur.map((r) => r[0]));
    for (const r of rows) if (Array.isArray(r) && r.length >= 4 && r[0] >= cut && !have.has(r[0]) && r[1] > 0) { cur.push(r.slice(0, 4).map(Number)); n++; }
    if (cur.length) { cur.sort((a, b) => a[0] - b[0]); data.items[id] = cur; }
  }
  if (n) { medCache = null; prune(); flush(); }
  return n;
}
const filePath = () => file;
function flush() {
  if (!file) return;
  clearTimeout(timer); timer = null;
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    const tmp = file + ".tmp";
    fs.writeFileSync(tmp, JSON.stringify(data));
    fs.renameSync(tmp, file);
  } catch {}
}
function prune() {
  const cut = dayOf(Date.now()) - KEEP_DAYS;
  for (const [id, rows] of Object.entries(data.items)) {
    const keep = rows.filter((r) => r[0] >= cut);
    if (keep.length) data.items[id] = keep; else delete data.items[id];
  }
  const ids = Object.keys(data.items);
  if (ids.length > MAX_ITEMS) {
    ids.sort((a, b) => data.items[a][data.items[a].length - 1][0] - data.items[b][data.items[b].length - 1][0]);
    for (const id of ids.slice(0, ids.length - MAX_ITEMS)) delete data.items[id];
  }
}
// one price seen: item, copper each (lowest buyout), how many were listed, when (ms)
function record(id, p, n, at) {
  if (!file) return; // only on the hub (relays load this file too, and keep nothing)
  id = String(id); p = Math.round(Number(p)); n = Math.max(0, Math.round(Number(n) || 0));
  if (!KEY_RE.test(id) || !(p > 0) || !(at > 0) || at > Date.now() + 86400000) return;
  const day = dayOf(at);
  if (day < dayOf(Date.now()) - KEEP_DAYS) return;
  const rows = data.items[id] || (data.items[id] = []);
  let r = rows.find((x) => x[0] === day);
  if (!r) { r = [day, p, p, n]; rows.push(r); rows.sort((a, b) => a[0] - b[0]); }
  else { r[1] = Math.min(r[1], p); r[2] = Math.max(r[2], p); r[3] = Math.max(r[3], n); }
  medCache = null;
  if (!timer) timer = setTimeout(() => { prune(); flush(); }, 2000);
}
function view() { return { v: 1, today: dayOf(Date.now()), items: data.items }; }
// each item's usual price: the median of its daily lows over the 14 days it was seen in before the newest one (so a
// dip or a spike today shows against it), once seen on 3 days or more. The page works it out the same way.
function medians() {
  if (medCache) return medCache;
  const out = {};
  for (const [id, rows] of Object.entries(data.items)) {
    if (rows.length < 3) continue;
    const lows = rows.slice(0, -1).slice(-14).map((r) => r[1]).sort((a, b) => a - b);
    const m = lows.length % 2 ? lows[(lows.length - 1) / 2] : Math.round((lows[lows.length / 2 - 1] + lows[lows.length / 2]) / 2);
    out[id] = { med: m, days: rows.length };
  }
  return (medCache = out);
}

module.exports = { init, record, view, medians, flush, mergeFrom, filePath, dayOf, KEEP_DAYS, KEY_RE };
