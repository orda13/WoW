// What sold at the auction house, estimated from Blizzard's hourly snapshots (lib/blizzardah.js), for everyone on the
// hub like the price history. Blizzard doesn't say what sold, so: a listing in one snapshot that's gone from the next
// while it still had hours to run (LONG: 2-12 h, VERY_LONG: 12-48 h) was almost always bought (or, now and then,
// cancelled); one that had SHORT or MEDIUM left may just have expired, so it isn't counted. A stack that shrank sold
// the difference. Snapshots more than 2.5 hours apart aren't compared (too much could have expired between them).
// Kept in its own file, data/ahsold.json:
//   { v: 1, hours: [[snapshot ms, { [itemID]: sold }], ...] (the last 26 hours), days: { [itemID]: [[day, sold], ...] } (60 days) }
const fs = require("fs");
const path = require("path");
const { dayOf } = require("./ahhistory");

const KEEP_DAYS = 60, KEEP_HOURS = 26, MAX_GAP = 2.5 * 3600 * 1000;
const RUNNING = new Set(["LONG", "VERY_LONG"]);
let file = null, data = { v: 1, hours: [], days: {} }, prev = null;

function init(dataDir) {
  file = path.join(dataDir, "ahsold.json");
  try { const d = JSON.parse(fs.readFileSync(file, "utf8")); if (d && Array.isArray(d.hours) && d.days && typeof d.days === "object") data = d; } catch {}
}
function flush() {
  if (!file) return;
  try { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file + ".tmp", JSON.stringify(data)); fs.renameSync(file + ".tmp", file); } catch {}
}
// a snapshot's listings (regular and commodities together), as auction id -> [item id, quantity, time left]
function index(lists) {
  const m = new Map();
  for (const list of lists) for (const a of list || []) {
    const id = a && a.item && Number(a.item.id);
    if (a && a.id != null && id > 0) m.set(a.id, [id, Math.max(1, Number(a.quantity) || 1), a.time_left]);
  }
  return m;
}
// one new snapshot (taken at `at`, ms) of the chosen house: compared with the one before, the sales added up
function observe(house, at, lists) {
  const cur = index(lists);
  const before = prev && prev.house === house && at > prev.at && at - prev.at <= MAX_GAP ? prev : null;
  prev = { house, at, auctions: cur };
  if (!before) return null;
  const sold = {};
  for (const [aid, [id, q, tl]] of before.auctions) {
    const now = cur.get(aid);
    const n = now ? Math.max(0, q - now[1]) : RUNNING.has(tl) ? q : 0;
    if (n) sold[id] = (sold[id] || 0) + n;
  }
  data.hours = data.hours.filter((h) => h[0] > at - KEEP_HOURS * 3600 * 1000 && h[0] !== at);
  data.hours.push([at, sold]);
  const day = dayOf(at), cut = dayOf(Date.now()) - KEEP_DAYS;
  for (const [id, n] of Object.entries(sold)) {
    const rows = (data.days[id] || []).filter((r) => r[0] >= cut);
    const last = rows[rows.length - 1];
    if (last && last[0] === day) last[1] += n; else rows.push([day, n]);
    data.days[id] = rows;
  }
  for (const [id, rows] of Object.entries(data.days)) if (!rows.length || rows[rows.length - 1][0] < cut) delete data.days[id];
  flush();
  return { items: Object.keys(sold).length, units: Object.values(sold).reduce((a, b) => a + b, 0) };
}
// the last 24 hours, by item, and how many hourly comparisons they cover; with an id, that item's days too
function view(id) {
  const since = Date.now() - 24 * 3600 * 1000, last24 = {};
  const hours = data.hours.filter((h) => h[0] > since);
  for (const [, sold] of hours) for (const [k, n] of Object.entries(sold)) last24[k] = (last24[k] || 0) + n;
  const out = { v: 1, today: dayOf(Date.now()), hours: hours.length, newest: hours.length ? hours[hours.length - 1][0] : 0, last24 };
  if (id && /^\d{1,9}$/.test(id)) out.days = data.days[id] || [];
  return out;
}
module.exports = { init, observe, view, flush };
