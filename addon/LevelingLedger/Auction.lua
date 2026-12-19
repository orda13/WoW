-- Auction prices: whatever you browse or search at the auction house, the lowest buyout per item (per single item),
-- kept for the whole account in LevelingLedgerDB.ah = { [itemID] = { p = copper each, n = how many listed, at = time } }.
-- The app shows them on material and recipe cards. Both the classic auction API and the newer C_AuctionHouse are
-- read, whichever this client has; every call is guarded, and events the client doesn't have are skipped.
local ADDON, ns = ...
-- the hub keeps every price (and the history): the add-on keeps only the newest, so its saved file stays small and
-- the game loads it quickly after a reload
local MAX, MAX_INFO, LADDER_DAYS = 3000, 4000, 3

local function now() return time() end
local seen = {}   -- this scan: itemID -> { p, n, t } (lowest price, total listed, price tiers: copper each -> how many)
-- Random-suffix gear ("Fortified Leggings of the Monkey"): the same item id sells for very different prices by suffix,
-- so those listings are also kept by item and suffix in LevelingLedgerDB.ahs = { ["itemID:suffixID"] = { p, n, at,
-- nm = "of the Monkey" } }, with what the item is in LevelingLedgerDB.ahinfo = { [itemID] = { n = name, q = quality,
-- rl = required level, k = "Armor"/"Weapon", t = "Mail"/"One-Handed Swords", loc = "INVTYPE_LEGS", sell = vendor
-- price } }, for the page's "what sells best" by armor and weapon type.
local seenS = {}  -- this scan: "itemID:suffixID" -> { p, n, nm }
local function suffixOf(link)
  if type(link) ~= "string" then return nil end
  local id, rest = link:match("item:(%d+):(.-)|h")
  if not id then return nil end
  local f = {}
  for v in (rest .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
  local suf = tonumber(f[6] or "") -- enchant, 4 gems, then the random suffix
  if not suf or suf == 0 then return nil end
  return tonumber(id), suf, link:match("%[(.-)%]")
end
local function itemInfo(id)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local ok, name, _, q, il, rl, kind, sub, _, loc, _, sell, classID = pcall(get, id)
  if not ok or not name then return nil end
  return { n = name, q = q, il = il, rl = rl, k = kind, t = sub, loc = loc, sell = sell, c = classID }
end
-- what an item is, kept once per item (LevelingLedgerDB.ahinfo), for green or better armor and weapons: the page's
-- upgrade finder, green gear and disenchant values use it
local function keepInfo(id, held)
  local db = ns.db and ns.db(); if not db or not id then return nil end
  db.ahinfo = db.ahinfo or {}
  local have = db.ahinfo[id]
  -- gear you hold stays among the newest, so the page can value what's in your bags (soulbound epics included)
  if have and have.il then if held then have.at = time() end return have end
  local info = itemInfo(id)
  if not info or (info.c ~= 2 and info.c ~= 4) or (info.q or 0) < 2 then return have end
  db.ahinfo[id] = { n = info.n, q = info.q, il = info.il, rl = info.rl, k = info.k, t = info.t, loc = info.loc, sell = info.sell, at = time() }
  return db.ahinfo[id]
end
-- the gear in your bags and bank (armor and weapons, green or better; the game may not have every item's details
-- yet, and those are noted on a later bag change)
function ns.noteHeld(items)
  if type(items) ~= "table" then return end
  for id in pairs(items) do local n = tonumber(id); if n then keepInfo(n, true) end end
end
-- an item's stats (+5 Agility, armor), by item or item and suffix (LevelingLedgerDB.ahstats["id"] / ["id:suffix"])
local function keepStats(key, link)
  local db = ns.db and ns.db(); if not db or not link then return end
  db.ahstats = db.ahstats or {}
  if db.ahstats[key] then return end
  local get = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")
  if not get then return end
  local ok, st = pcall(get, link)
  if not ok or type(st) ~= "table" then return end
  local out, any = {}, false
  for k, v in pairs(st) do
    local short = tostring(k):gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_NAME$", "")
    if tonumber(v) and tonumber(v) ~= 0 then out[short] = tonumber(v); any = true end
  end
  if any then out.at = time(); db.ahstats[key] = out end
end
local function noteSuffix(link, each, n)
  local id, suf, full = suffixOf(link)
  each, n = tonumber(each), tonumber(n) or 1
  if not id or not each or each <= 0 then return end
  local key = id .. ":" .. suf
  local s = seenS[key]
  if not s then
    local info = keepInfo(id)
    keepStats(key, link)
    -- the suffix's name: the listing's name past the item's own ("of the Monkey"), else from its last " of "
    local nm
    if full and info and info.n and full:sub(1, #info.n) == info.n then nm = full:sub(#info.n + 2) end
    if (not nm or nm == "") and full then nm = full:match(".* (of .+)$") end
    s = { p = each, n = 0, nm = nm }; seenS[key] = s
  end
  if each < s.p then s.p = each end
  s.n = s.n + n
end
-- summary: a browse row (lowest price and total listed only), which isn't a price tier of its own
local function note(id, each, n, summary)
  id, each, n = tonumber(id), tonumber(each), tonumber(n) or 1
  if not id or not each or each <= 0 then return end
  local s = seen[id]
  if not s then s = { p = each, n = 0 }; seen[id] = s end
  if each < s.p then s.p = each end
  if summary then s.n = math.max(s.n, n) else
    s.n = s.n + n
    s.t = s.t or {}
    local k = math.floor(each)
    s.t[k] = (s.t[k] or 0) + n
  end
end
-- the cheapest price tiers, as the auction house sells them: { { copper each, how many }, ... } (at most 12)
local function ladder(t)
  if not t then return nil end
  local l = {}
  for p, n in pairs(t) do l[#l + 1] = { p, n } end
  table.sort(l, function(a, b) return a[1] < b[1] end)
  for i = #l, 13, -1 do l[i] = nil end
  return #l > 0 and l or nil
end
local targets -- your target prices (below)
-- ---------- the price line on reagent tooltips ----------
-- the newest price for an item: this account's own scans (LevelingLedgerDB.ah) or every device's, from the app
-- (Shared.lua ah = { [id] = { copper each, listed, seen at } })
function ns.ahPrice(id)
  id = tonumber(id); if not id then return nil end
  local db = ns.db and ns.db()
  local mine = db and db.ah and db.ah[id]
  local sh = rawget(_G, "LevelingLedgerShared"); sh = type(sh) == "table" and type(sh.ah) == "table" and sh.ah[id] or nil
  local best = mine and { p = mine.p, n = mine.n, at = mine.at } or nil
  if type(sh) == "table" and tonumber(sh[1]) and (not best or (tonumber(sh[3]) or 0) > (best.at or 0)) then best = { p = tonumber(sh[1]), n = tonumber(sh[2]), at = tonumber(sh[3]) } end
  -- the usual price: the median of the item's daily lows over the last 14 days the hub saw it (its price history)
  if best and type(sh) == "table" and tonumber(sh[4]) and tonumber(sh[4]) > 0 then best.usual = tonumber(sh[4]) end
  return best
end
local function isReagent(id)
  local info = { (C_Item and C_Item.GetItemInfo or GetItemInfo)(id) }
  if info[17] then return true end              -- the game's own "Crafting Reagent" flag
  if info[12] == 7 then return true end          -- Trade Goods
  return C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(id)) == 7 or false
end
local function ago(t)
  if not t or t <= 0 then return "" end
  local d = (now() - t) / 86400
  if d < 1 / 24 then return "just now" elseif d < 1 then return math.floor(d * 24) .. " h ago" elseif d < 2 then return "yesterday" end
  return math.floor(d) .. " days ago"
end
-- adds the line and returns true when there is one: crafting reagents, and any item the price history knows (so
-- you can tell a cheap listing to buy, or a good time to sell)
function ns.addPriceLine(tt, id)
  if not tt or not id then return false end
  -- random-suffix gear: the suffix's own price when this account has seen it listed
  local link
  if tt.GetItem then local ok, _, l = pcall(tt.GetItem, tt); if ok then link = l end end
  local sid, suf = suffixOf(link)
  local db = ns.db and ns.db()
  local sp = sid == id and db and db.ahs and db.ahs[sid .. ":" .. suf]
  if sp and sp.p and sp.p > 0 then
    tt:AddLine(" ")
    tt:AddDoubleLine("|cffd9aa5aAuction house|r |cff9d9d9d(" .. (sp.nm or "this suffix") .. ", " .. (sp.n or 0) .. " listed, " .. ago(sp.at) .. ")|r", (ns.coins and ns.coins(sp.p) or (sp.p .. "c")), 1, 1, 1, 1, 1, 1)
    return true
  end
  local pr = ns.ahPrice(id)
  if not pr or not pr.p or pr.p <= 0 then return false end
  local ok, reagent = pcall(isReagent, id)
  if not (ok and reagent) and not pr.usual then return false end
  local each = ns.coins and ns.coins(pr.p) or (pr.p .. "c")
  local info = { (C_Item and C_Item.GetItemInfo or GetItemInfo)(id) }
  local stack = tonumber(info[8]) or 1
  local right = each .. " each"
  if stack >= 5 then right = right .. ", " .. (ns.coins and ns.coins(pr.p * stack) or (pr.p * stack)) .. " for " .. stack end
  -- what the ones you have sell for: this character's bags, bank and reagent bank
  local have = 0
  if C_Item and C_Item.GetItemCount then local ok, c = pcall(C_Item.GetItemCount, id, true, false, true); if ok then have = tonumber(c) or 0 end
  elseif GetItemCount then local ok, c = pcall(GetItemCount, id, true, false, true); if ok then have = tonumber(c) or 0 end end
  tt:AddLine(" ")
  tt:AddDoubleLine("|cffd9aa5aAuction house|r" .. ((pr.n or 0) > 0 and (" |cff9d9d9d(" .. pr.n .. " listed, " .. ago(pr.at) .. ")|r") or (" |cff9d9d9d(" .. ago(pr.at) .. ")|r")), right, 1, 1, 1, 1, 1, 1)
  local want = tonumber(targets()[id])
  if want then tt:AddDoubleLine("  Your target " .. (ns.coins and ns.coins(want) or want), pr.p <= want and "|cff40ff40under it now|r" or "|cff9d9d9dnot yet|r", 0.8, 0.8, 0.8, 1, 1, 1) end
  if have > 1 then
    local after = math.floor(pr.p * have * 0.95)
    tt:AddDoubleLine("  Your " .. have, (ns.coins and ns.coins(pr.p * have) or (pr.p * have)) .. " |cff9d9d9d(" .. (ns.coins and ns.coins(after) or after) .. " after the cut)|r", 0.8, 0.8, 0.8, 1, 1, 1)
  end
  if pr.usual then
    local r = pr.p / pr.usual
    local mark = r <= 0.8 and ("|cff40ff40" .. math.floor((1 - r) * 100 + 0.5) .. "% below usual: cheap|r") or r >= 1.2 and ("|cffff8040" .. math.floor((r - 1) * 100 + 0.5) .. "% above usual: a good time to sell|r") or "|cff9d9d9dabout usual|r"
    tt:AddDoubleLine("  Usually " .. (ns.coins and ns.coins(pr.usual) or (pr.usual .. "c")), mark, 0.8, 0.8, 0.8, 1, 1, 1)
  end
  return true
end

-- your target prices, set on the Leveling Ledger page (Shared.lua targets = { [itemID] = copper each })
targets = function() local sh = rawget(_G, "LevelingLedgerShared"); return type(sh) == "table" and type(sh.targets) == "table" and sh.targets or {} end
local alerted = {}
local function alertTargets()
  local t, hits = targets(), {}
  for id, s in pairs(seen) do
    local want = tonumber(t[id])
    if want and s.p <= want and not (alerted[id] and alerted[id] <= s.p) then alerted[id] = s.p; hits[#hits + 1] = { id = id, p = s.p, want = want, n = s.n } end
  end
  if #hits == 0 then return end
  table.sort(hits, function(a, b) return (a.want - a.p) / a.want > (b.want - b.p) / b.want end)
  print("|cffd9aa5aLeveling Ledger|r: |cff40ff40under your target price|r:")
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  for i, h in ipairs(hits) do
    if i > 8 then print("  ...and " .. (#hits - 8) .. " more (the Market section on the page lists them)") break end
    local ok, name, link = pcall(get, h.id)
    print("  " .. ((ok and (link or name)) or ("item " .. h.id)) .. ": " .. (ns.coins and ns.coins(h.p) or h.p) .. " (target " .. (ns.coins and ns.coins(h.want) or h.want) .. ", " .. (h.n or 0) .. " listed)")
  end
end
-- ---------- disenchanting: what a green, blue or purple armor or weapon breaks into, valued at auction prices ----------
-- Forever's own odds (DisenchantData.lua, ns.deData: from Wowhead's WoW Forever database, by quality, weapon or armor
-- and item level), each result's chance and how many; items that can't be disenchanted are left out.
-- what you'd get selling a material: its newest price, less the 5% cut (a scan in progress counts first: its prices are the newest)
local function matSell(id) local s = seen[id]; if s and s.p and s.p > 0 then return s.p * 0.95 end local pr = ns.ahPrice(id); return pr and pr.p and pr.p > 0 and pr.p * 0.95 or nil end
-- the Enchanting skill to disenchant an item, by item level
local function deSkill(il, q)
  if il <= 20 then return 1 end
  if il <= 60 then return math.min(200, 25 * math.ceil((il - 20) / 5)) end
  return (q == 4 and il >= 80) and 300 or 225
end
-- what an item disenchants into: { { chance %, material, min, max }, ... }, the Enchanting skill it needs
function ns.deResults(id)
  id = tonumber(id); local D = ns.deData; if not id or not D or D.no[id] then return nil end
  local info = itemInfo(id)
  local db = ns.db and ns.db()
  local saved = db and db.ahinfo and db.ahinfo[id]
  local q, il, gear, weapon
  if info then q, il, gear, weapon = info.q, info.il, info.c == 2 or info.c == 4, info.c == 2
  elseif saved then q, il, gear, weapon = saved.q, saved.il, saved.k == "Armor" or saved.k == "Weapon", saved.k == "Weapon" end
  if not gear or not il or il < 5 or not D.bands[q or 0] then return nil end
  if info and (info.loc == "INVTYPE_BODY" or info.loc == "INVTYPE_TABARD" or info.loc == "" or info.loc == "INVTYPE_NON_EQUIP") then return nil end
  for _, r in ipairs(D.bands[q][weapon and 1 or 2]) do
    if il <= r[1] then local out = {}; for i = 2, #r do out[#out + 1] = r[i] end; return out, deSkill(il, q), r.classic end
  end
  return nil
end
-- the value of disenchanting an item, on the safe side: each result at its chance and its LOWEST count (the odds of
-- each count within "1-3" aren't known), so v is what a disenchant fetches at worst on average; hi is the same at the
-- highest counts. { v = copper, hi = copper, skill = Enchanting needed, partial = some materials unpriced } or nil
function ns.deValue(id)
  local res, skill, classic = ns.deResults(id); if not res then return nil end
  local v, hi, priced, missing = 0, 0, 0, 0
  for _, r in ipairs(res) do
    local each = matSell(r[2])
    if each then v = v + r[1] / 100 * r[3] * each; hi = hi + r[1] / 100 * r[4] * each; priced = priced + r[1] else missing = missing + r[1] end
  end
  -- most of the odds unpriced: no value to go on
  if priced < 50 then return nil end
  return { v = math.floor(v), hi = math.floor(hi), skill = skill, partial = missing > 0, res = res, classic = classic }
end
-- "1g 20s" or, when the counts vary, "1g 20s-2g 40s"
local function deRange(lo, hi)
  local coins = ns.coins or function(c) return c .. "c" end
  return hi > lo and (coins(lo) .. "-" .. coins(hi)) or coins(lo)
end
local function enchanting()
  local c = ns.char and ns.char(); local sk = c and c.skills and c.skills.Enchanting
  return sk and tonumber(sk.rank) or 0
end
-- the tooltip line on green, blue and purple gear: what it disenchants into, and whether the cheapest listing is under that
function ns.addDeLine(tt, id, spaced)
  if not tt or not id then return false end
  local de = ns.deValue(id); if not de or de.v <= 0 then return false end
  if not spaced then tt:AddLine(" ") end
  local coins = ns.coins or function(c) return c .. "c" end
  local pr = ns.ahPrice(id)
  local right = deRange(de.v, de.hi)
  if pr and pr.p and pr.p > 0 and pr.p < de.v then right = right .. " |cff40ff40(listed for " .. coins(pr.p) .. ": +" .. deRange(de.v - pr.p, de.hi - pr.p) .. ")|r" end
  local need = enchanting() >= de.skill and "" or (" |cff9d9d9d(Enchanting " .. de.skill .. ")|r")
  if de.classic then need = need .. " |cff9d9d9d(classic's odds)|r" end
  tt:AddDoubleLine("|cffa335eeDisenchants into|r" .. need, right .. (de.partial and " |cff9d9d9d*|r" or ""), 1, 1, 1, 1, 1, 1)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  for _, r in ipairs(de.res) do
    local ok, name = pcall(get, r[2])
    local n = r[3] == r[4] and (r[3] > 1 and (" x" .. r[3]) or "") or (" x" .. r[3] .. "-" .. r[4])
    tt:AddLine("  |cff9d9d9d" .. r[1] .. "%|r " .. ((ok and name) or (ns.deData.names[r[2]]) or ("item " .. r[2])) .. n, 0.85, 0.85, 0.85)
  end
  return true
end
-- after a scan: green, blue and purple gear listed for less than its disenchanted materials fetch (at least 5 silver and
-- 10% under), in chat; the page's Market lists them too
local function alertDisenchant()
  local hits = {}
  for id, s in pairs(seen) do
    local de = ns.deValue(id)
    if de and s.p and de.v - s.p >= math.max(500, s.p * 0.1) then hits[#hits + 1] = { id = id, p = s.p, v = de.v, hi = de.hi, n = s.n, skill = de.skill } end
  end
  if #hits == 0 then return end
  table.sort(hits, function(a, b) return a.v - a.p > b.v - b.p end)
  local mine = enchanting()
  print("|cffd9aa5aLeveling Ledger|r: |cffa335eecheaper than its disenchanted materials|r (fewest to most of each, after the 5% cut):")
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  for i, h in ipairs(hits) do
    if i > 10 then print("  ...and " .. (#hits - 10) .. " more (Market, Buy and sell, on the page)") break end
    local ok, name, link = pcall(get, h.id)
    print("  " .. ((ok and (link or name)) or ("item " .. h.id)) .. ": " .. ns.coins(h.p) .. ", materials " .. deRange(h.v, h.hi) .. " (+" .. deRange(h.v - h.p, h.hi - h.p) .. ")"
      .. ((h.n or 0) > 1 and (", " .. h.n .. " listed") or "") .. (mine < h.skill and (" |cff9d9d9d(Enchanting " .. h.skill .. ")|r") or ""))
  end
end
local function flush()
  local db = ns.db and ns.db(); if not db or not next(seen) then return end
  pcall(alertTargets)
  if ns.coins then pcall(alertDisenchant) end
  db.ah = db.ah or {}
  local t, count = now(), 0
  for id, s in pairs(seen) do db.ah[id] = { p = math.floor(s.p), n = s.n, at = t, l = ladder(s.t) } end
  seen = {}
  if next(seenS) then
    db.ahs = db.ahs or {}
    for key, s in pairs(seenS) do db.ahs[key] = { p = math.floor(s.p), n = s.n, at = t, nm = s.nm } end
    seenS = {}
    local cnt, list = 0, {}
    for key, v in pairs(db.ahs) do cnt = cnt + 1; list[#list + 1] = { k = key, at = v.at or 0 } end
    if cnt > MAX then table.sort(list, function(a, b) return a.at < b.at end); for i = 1, cnt - MAX do db.ahs[list[i].k] = nil end end
  end
  -- the price tiers are for the hub's profession guide; once a few days old they've been sent, so they go
  for _, v in pairs(db.ah) do if v.l and (v.at or 0) < t - LADDER_DAYS * 86400 then v.l = nil end end
  -- item details and stats: the newest MAX_INFO
  for _, name in ipairs({ "ahinfo", "ahstats" }) do
    local tbl, cnt, list = db[name], 0, {}
    if type(tbl) == "table" then
      for k, v in pairs(tbl) do cnt = cnt + 1; list[#list + 1] = { k = k, at = type(v) == "table" and v.at or 0 } end
      if cnt > MAX_INFO then table.sort(list, function(a, b) return a.at < b.at end); for i = 1, cnt - MAX_INFO do tbl[list[i].k] = nil end end
    end
  end
  -- keep the newest MAX items
  for _ in pairs(db.ah) do count = count + 1 end
  if count > MAX then
    local list = {}
    for id, v in pairs(db.ah) do list[#list + 1] = { id = id, at = v.at or 0 } end
    table.sort(list, function(a, b) return a.at < b.at end)
    for i = 1, count - MAX do db.ah[list[i].id] = nil end
  end
end
local function call(fn, ...) if type(fn) ~= "function" then return nil end local ok, a, b, c = pcall(fn, ...) if ok then return a, b, c end end

-- classic: the current page of results
local function classicList()
  if not GetNumAuctionItems or not GetAuctionItemInfo then return end
  local n = call(GetNumAuctionItems, "list") or 0
  for i = 1, n do
    local r = { pcall(GetAuctionItemInfo, "list", i) }
    if r[1] then
      local count, buyout, itemID, quality = r[4], r[11], r[18], r[5]
      if buyout and buyout > 0 and (count or 0) > 0 then
        note(itemID, buyout / count, count)
        if (quality or 0) >= 2 and GetAuctionItemLink then
        local link = call(GetAuctionItemLink, "list", i)
        noteSuffix(link, buyout / count, count)
        if link and not suffixOf(link) and keepInfo(itemID) then keepStats(tostring(itemID), link) end
      end
      end
    end
  end
  flush()
end

-- newer API: browse results carry the lowest price per item
local AH = rawget(_G, "C_AuctionHouse")
local function browse()
  if not AH then return end
  for _, r in ipairs(call(AH.GetBrowseResults) or {}) do
    if r and r.itemKey and r.minPrice then note(r.itemKey.itemID, r.minPrice, r.totalQuantity, true) end
  end
  flush()
end
local function commodity(itemID)
  if not AH or not itemID then return end
  for i = 1, call(AH.GetNumCommoditySearchResults, itemID) or 0 do
    local r = call(AH.GetCommoditySearchResultInfo, itemID, i)
    if r and r.unitPrice then note(itemID, r.unitPrice, r.quantity) end
  end
  flush()
end
-- how many of an item fit in one stack (nil while the game hasn't loaded the item)
local function maxStack(itemID)
  local CI = rawget(_G, "C_Item")
  local n = CI and call(CI.GetItemMaxStackSizeByID, itemID)
  if not n and type(GetItemInfo) == "function" then
    local r = { pcall(GetItemInfo, itemID) }
    if r[1] then n = r[9] end -- GetItemInfo's 8th value, itemStackCount
  end
  return tonumber(n)
end
local function items(itemKey)
  if not AH or type(itemKey) ~= "table" then return end
  -- a row's buyoutAmount is the price the row shows; for an item that can't stack (gear, recipes) its quantity is how
  -- many identical listings the row groups ("445g 50s  3" = three at 445g 50s each), so it isn't divided
  local stack = maxStack(itemKey.itemID)
  for i = 1, call(AH.GetNumItemSearchResults, itemKey) or 0 do
    local r = call(AH.GetItemSearchResultInfo, itemKey, i)
    if r and r.buyoutAmount and r.buyoutAmount > 0 then
      local each = (stack and stack > 1) and r.buyoutAmount / math.max(1, r.quantity or 1) or r.buyoutAmount
      note(itemKey.itemID, each, r.quantity)
      if r.itemLink then noteSuffix(r.itemLink, each, r.quantity) end
    end
  end
  flush()
end

-- ---------- full scan: the "Scan all prices" button on the auction house window ----------
-- Newer clients: C_AuctionHouse.ReplicateItems (every listing, read by index from 0). Classic: QueryAuctionItems with
-- getAll. The game allows one about every 15 minutes, started by a click. Results are read a chunk at a time.
local COOLDOWN, CHUNK = 15 * 60, 1500
local scanning, btn, status
local function setStatus(t) if status then status:SetText(t or "") end end
local function canScanIn()
  local db = ns.db and ns.db(); local last = db and db.ahScanAt or 0
  return math.max(0, COOLDOWN - (now() - last))
end
-- read n results with get(i) -> itemID, buyout, count, a chunk per frame, then save
local reader = CreateFrame("Frame")
local function readAll(n, first, get)
  local i, last = first, first + n - 1
  setStatus("Reading 0 / " .. n .. "...")
  reader:SetScript("OnUpdate", function(self)
    local stop = math.min(last, i + CHUNK - 1)
    for k = i, stop do
      local id, buyout, count, link = get(k)
      if id and buyout and buyout > 0 and (count or 0) > 0 then
        note(id, buyout / count, count)
        if link then
          noteSuffix(link, buyout / count, count)
          if not suffixOf(link) and keepInfo(id) then keepStats(tostring(id), link) end
        end
      end
    end
    i = stop + 1
    setStatus("Reading " .. (i - first) .. " / " .. n .. "...")
    if i > last then
      self:SetScript("OnUpdate", nil)
      local items = 0; for _ in pairs(seen) do items = items + 1 end
      flush(); scanning = nil
      setStatus("Done: prices for " .. items .. " items. Press Save (or /reload) to send them to the ledger.")
      print("|cffd9aa5aLeveling Ledger|r: auction scan done, prices for " .. items .. " items. Press Save (or /reload) to send them to the ledger.")
    end
  end)
end
local function startScan()
  if scanning then return end
  local wait = canScanIn()
  if wait > 0 then setStatus("The game allows a full scan again in " .. math.ceil(wait / 60) .. " min."); return end
  local db = ns.db and ns.db()
  if AH and type(AH.ReplicateItems) == "function" then
    scanning = "replicate"
  elseif QueryAuctionItems and CanSendAuctionQuery and select(2, call(CanSendAuctionQuery)) then
    scanning = "classic"
  else
    setStatus(QueryAuctionItems and "The auction house isn't ready for a full scan yet; try again in a moment." or "This client has no full-scan request; prices still come from what you browse.")
    return
  end
  if db then db.ahScanAt = now() end
  seen = {}
  setStatus("Asking the auction house for every listing...")
  local ok
  if scanning == "replicate" then ok = pcall(AH.ReplicateItems)
  else ok = pcall(QueryAuctionItems, "", nil, nil, 0, false, nil, true) end
  if not ok then scanning = nil; setStatus("The game didn't accept the scan request."); return end
  -- no results within 90 seconds: give up, so the button works again
  local mode = scanning
  if C_Timer and C_Timer.After then C_Timer.After(90, function()
    if scanning == mode then scanning = nil; setStatus("The auction house didn't send the full list. Prices still come from what you browse.") end
  end) end
end
local function onReplicate()
  if scanning ~= "replicate" then return end
  scanning = "reading"
  local n = call(AH.GetNumReplicateItems) or 0
  readAll(n, 0, function(k)
    local r = { pcall(AH.GetReplicateItemInfo, k) }
    -- itemID, buyout, count; and for green or better, the link (its random suffix)
    if r[1] then return r[18], r[11], r[4], (r[5] or 0) >= 2 and call(AH.GetReplicateItemLink, k) or nil end
  end)
end
local function onClassicAll()
  scanning = "reading"
  local n = call(GetNumAuctionItems, "list") or 0
  readAll(n, 1, function(k)
    local r = { pcall(GetAuctionItemInfo, "list", k) }
    if r[1] then return r[18], r[11], r[4], (r[5] or 0) >= 2 and GetAuctionItemLink and call(GetAuctionItemLink, "list", k) or nil end
  end)
end
-- The button, on whichever auction window this client has (created once, when it first opens)
local function ahWindow() return rawget(_G, "AuctionHouseFrame") or rawget(_G, "AuctionFrame") end
local function makeButton()
  if btn then return true end
  local parent = ahWindow()
  if not parent then return false end
  btn = CreateFrame("Button", "LevelingLedgerScanButton", parent, "UIPanelButtonTemplate")
  -- just outside the window's top right corner: inside it, the window's own title bar and tabs cover it on some clients
  btn:SetSize(130, 22); btn:SetPoint("TOPLEFT", parent, "TOPRIGHT", 4, -28); btn:SetText("Scan all prices")
  if btn.SetFrameStrata then btn:SetFrameStrata("HIGH") end
  if btn.SetFrameLevel and parent.GetFrameLevel then btn:SetFrameLevel((parent:GetFrameLevel() or 0) + 50) end
  if btn.SetClampedToScreen then btn:SetClampedToScreen(true) end
  btn:SetScript("OnClick", function() ns.safe(startScan) end)
  btn:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText("Leveling Ledger: scan all prices")
    local w = canScanIn()
    GameTooltip:AddLine(w > 0 and ("Next scan allowed in " .. math.ceil(w / 60) .. " min.") or "Reads every listing (allowed about every 15 minutes).", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  status = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  status:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2); status:SetWidth(220); status:SetJustifyH("LEFT")
  return true
end
-- The game loads the auction window the first time it opens, sometimes after this add-on hears that it opened:
-- try again for a moment, and when the window's own add-on finishes loading.
local told = false
local function tell()
  if told or not btn then return end
  told = true
  print("|cffd9aa5aLeveling Ledger|r: \"Scan all prices\" is just right of the auction window (or type /ledger scan).")
end
local function makeButtonSoon()
  if makeButton() then tell() return end
  if not (C_Timer and C_Timer.After) then return end
  if C_Timer and C_Timer.After then C_Timer.After(3.5, function() pcall(tell) end) end
  for _, d in ipairs({ 0.1, 0.5, 1.5, 3 }) do C_Timer.After(d, function() pcall(makeButton) end) end
end
ns.ahScan = startScan
-- /ledger scan: the same as the button, while the auction house is open
function ns.ahScanCommand()
  local w = ahWindow()
  if not (w and w.IsShown and w:IsShown()) then print("|cffd9aa5aLeveling Ledger|r: open the auction house first, then /ledger scan."); return end
  pcall(makeButton)
  local wait = canScanIn()
  if wait > 0 then print("|cffd9aa5aLeveling Ledger|r: the game allows a full scan again in " .. math.ceil(wait / 60) .. " min. Prices still come from what you browse."); return end
  print("|cffd9aa5aLeveling Ledger|r: scanning every auction listing; this takes a few seconds.")
  ns.safe(startScan)
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "AUCTION_HOUSE_SHOW", "REPLICATE_ITEM_LIST_UPDATE", "AUCTION_ITEM_LIST_UPDATE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
  if ns.listen then ns.listen(f, e) else pcall(f.RegisterEvent, f, e) end
end
f:SetScript("OnEvent", function(_, event, a1)
  local safe = ns.safe or pcall
  if event == "ADDON_LOADED" then if a1 == "Blizzard_AuctionHouseUI" or a1 == "Blizzard_AuctionUI" then safe(makeButton) end
  elseif event == "AUCTION_HOUSE_SHOW" then safe(makeButtonSoon)
  elseif event == "REPLICATE_ITEM_LIST_UPDATE" then safe(onReplicate)
  elseif event == "AUCTION_ITEM_LIST_UPDATE" then if scanning == "classic" then safe(onClassicAll) elseif not scanning then safe(classicList) end
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then safe(browse)
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then safe(commodity, a1)
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then safe(items, a1) end
end)
