// Everyone's gathering spots on this hub, pooled for the Gathering maps (shared/gatherpool, like the auction prices):
// the owner's and each person's characters' gathers (state/gathers: herbs, ore, skinned beasts) and fishing spots
// (state/fishing spots), as positions only. No names, no times, nothing about characters, bags or money: an object or
// creature id, the zone and where. Spots closer than half a map percent are counted once.
//   { g: [[id, zone, x, y, skinned?]], f: [[zone, x, y, gotAway?]], people, updatedAt }
const MAX_G = 40000, MAX_F = 15000;
const r05 = (v) => Math.round(Number(v) * 2) / 2;

// sources: [{ get(path) }] — every tracked character's store, of every person
function buildPool(stores, people) {
  const gk = new Map(), fk = new Map();
  for (const st of stores) {
    for (const g of (st.get("state/gathers") || {}).list || []) {
      if (!g || !g.o || !g.z || !(g.x > 0) || !(g.y > 0) || g.x > 100 || g.y > 100) continue;
      const row = [Number(g.o), String(g.z).slice(0, 60), r05(g.x), r05(g.y)];
      if (g.s) row.push(1);
      const k = row.join("|"); if (!gk.has(k)) gk.set(k, row);
    }
    for (const p of (st.get("state/fishing") || {}).spots || []) {
      if (!p || !p.z || !(p.x > 0) || !(p.y > 0) || p.x > 100 || p.y > 100) continue;
      const row = [String(p.z).slice(0, 60), r05(p.x), r05(p.y)];
      if (p.g) row.push(1);
      const k = row.join("|"); if (!fk.has(k)) fk.set(k, row);
    }
  }
  return { g: [...gk.values()].slice(-MAX_G), f: [...fk.values()].slice(-MAX_F), people, updatedAt: Date.now() };
}
function updatePool(store, stores, people) {
  const doc = buildPool(stores, people);
  const prev = store.get("shared/gatherpool") || {};
  if (prev.people === doc.people && JSON.stringify(prev.g) === JSON.stringify(doc.g) && JSON.stringify(prev.f) === JSON.stringify(doc.f)) return false;
  store.set("shared/gatherpool", doc);
  return true;
}

module.exports = { buildPool, updatePool };
