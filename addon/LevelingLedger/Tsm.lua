-- TradeSkillMaster's prices, through its public API (TSM_API.GetCustomPriceValue), for the items that matter here:
-- what this character carries and banks, your target prices, and the newest auction prices this account saw.
-- Kept in LevelingLedgerDB.tsm = { at = time, items = { [itemID] = { m = DBMarket, mb = DBMinBuyout, h = DBHistorical,
-- rm = DBRegionMarketAvg, rs = DBRegionSaleAvg, sr = DBRegionSaleRate, spd = DBRegionSoldPerDay, as = AvgSell,
-- ab = AvgBuy, at = time } } }; the hub shows them on the page next to its own prices. Without TSM nothing happens.
-- The market values need TSM's Desktop App; without it TSM still answers AvgSell and AvgBuy (from its accounting).
-- Read a few items per frame, well after a reload, so it never weighs on the game. TSM's code isn't used or copied:
-- only its documented API is called.
local ADDON, ns = ...
local SOURCES = { m = "DBMarket", mb = "DBMinBuyout", h = "DBHistorical", rm = "DBRegionMarketAvg", rs = "DBRegionSaleAvg",
  sr = "DBRegionSaleRate", spd = "DBRegionSoldPerDay", as = "AvgSell", ab = "AvgBuy" }
local MAX, PER_FRAME, AGAIN = 3000, 25, 15 * 60

local function api() local a = rawget(_G, "TSM_API"); return type(a) == "table" and type(a.GetCustomPriceValue) == "function" and a or nil end
local function value(a, src, id)
  local ok, v = pcall(a.GetCustomPriceValue, src, "i:" .. id)
  return ok and tonumber(v) or nil
end
-- the items to ask about: bags and bank, targets, then the newest auction prices seen
local function wanted()
  local list, seen = {}, {}
  local function add(id) id = tonumber(id); if id and not seen[id] then seen[id] = true; list[#list + 1] = id end end
  local c = ns.char and ns.char()
  for _, t in ipairs({ c and c.bags or {}, c and c.bank or {} }) do for id in pairs(t) do add(id) end end
  local sh = rawget(_G, "LevelingLedgerShared")
  for id in pairs(type(sh) == "table" and type(sh.targets) == "table" and sh.targets or {}) do add(id) end
  local db = ns.db and ns.db()
  local recent = {}
  for id, v in pairs(db and db.ah or {}) do recent[#recent + 1] = { id = id, at = type(v) == "table" and v.at or 0 } end
  table.sort(recent, function(x, y) return x.at > y.at end)
  for i = 1, math.min(#recent, 600) do add(recent[i].id) end
  return list
end

local reader, busy, lastRun = CreateFrame("Frame"), false, 0
local function run()
  local a = api(); if not a or busy then return end
  local db = ns.db and ns.db(); if not db then return end
  busy, lastRun = true, time()
  db.tsm = db.tsm or { items = {} }
  db.tsm.items = db.tsm.items or {}
  local list, i, now, found = wanted(), 1, time(), 0
  local function step(self)
    for _ = 1, PER_FRAME do
      local id = list[i]; i = i + 1
      if not id then break end
      local row, any = { at = now }, false
      for k, src in pairs(SOURCES) do local v = value(a, src, id); if v and v > 0 then row[k] = v; any = true end end
      if any then db.tsm.items[id] = row; found = found + 1 end
    end
    if i > #list then
      self:SetScript("OnUpdate", nil); busy = false
      db.tsm.at = now
      -- the newest MAX
      local all, n = {}, 0
      for id, v in pairs(db.tsm.items) do n = n + 1; all[#all + 1] = { id = id, at = v.at or 0 } end
      if n > MAX then table.sort(all, function(x, y) return x.at < y.at end); for k = 1, n - MAX do db.tsm.items[all[k].id] = nil end end
    end
  end
  reader:SetScript("OnUpdate", function(self) if ns.timed then ns.timed("TradeSkillMaster prices", step, self) else pcall(step, self) end end)
end
ns.readTsmPrices = run

local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_CLOSED" }) do
  if ns.listen then ns.listen(f, e) else pcall(f.RegisterEvent, f, e) end
end
f:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    -- well after a reload's busy first seconds (the map pins finish by about 10 s)
    if C_Timer and C_Timer.After then C_Timer.After(20, function() if ns.safe then ns.safe(run) else pcall(run) end end) end
  elseif time() - lastRun > AGAIN or event == "AUCTION_HOUSE_CLOSED" then
    if ns.safe then ns.safe(run) else pcall(run) end
  end
end)
