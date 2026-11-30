-- What to train, laid out like the What's Training? add-on, for every class: a tab of its own in the spellbook (one
-- more of the spellbook's category tabs, from Blizzard's own template, with how many you can train now), whose page
-- covers the spell pages with parchment while it's chosen. Without a spellbook tab to join, /ledger train opens the
-- same list in a window. Groups, each with a count and the total cost:
--   Available now          your level allows it, and you know the rank before it
--   Missing requirements   your level allows it, but you need the rank before it first, or the trainer listed it as
--                          unavailable to you (a quest or other requirement)
--   Coming soon            the next 4 levels that bring spells, with the level each needs
--   Not yet available      later levels (folded)
--   Ignored                spells you right-clicked (folded); right-click again to take one back
--   Already known          (folded)
-- Click a group's heading to fold or unfold it (remembered). Hover a spell for its tooltip; hold Shift to compare it with
-- the rank before it; Shift-click to link it in chat; right-click to ignore it.
-- Spells: ClassSpellsData.lua (generated from Forever's game tables). Known: the game (IsPlayerSpell / IsSpellKnown; a
-- higher rank known counts for the lower ones). Talent spells only once you know a rank. Costs and the trainer's
-- "unavailable" mark: what the add-on read at a trainer of your class (this character, or another of the same class).
-- Only the add-on's own frames are changed: the spellbook's tabs and spell buttons are read, hooked and anchored to.
local ADDON, ns = ...
local TAG = "|cffd9aa5aLeveling Ledger|r: "
local SOON = 4
local ROWS = 24
local ROW_H = 18

local function myClass() local _, c = UnitClass("player"); return c end
local function db() return ns.db and ns.db() end
local function ignored() local d = db(); if not d then return {} end; d.trainIgnore = d.trainIgnore or {}; return d.trainIgnore end
local function folded()
  local d = db(); if not d then return {} end
  d.trainFolded = d.trainFolded or { later = true, ignored = true, known = true }
  return d.trainFolded
end
local function spellKnown(id)
  if IsPlayerSpell then local ok, v = pcall(IsPlayerSpell, id); if ok and v then return true end end
  if IsSpellKnown then local ok, v = pcall(IsSpellKnown, id); if ok and v then return true end end
  if C_SpellBook and C_SpellBook.IsSpellKnown then local ok, v = pcall(C_SpellBook.IsSpellKnown, id); if ok and v then return true end end
  return false
end
local function icon(id)
  local tex = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id))
  return tex and ("|T" .. tex .. ":16:16|t ") or "|TInterface\\Icons\\INV_Misc_QuestionMark:16:16|t "
end
local function coins(c) return ns.coins and ns.coins(c) or (tostring(c) .. "c") end
-- what a trainer of your class told the add-on, by spell name and level: price, and whether it was "unavailable"
local function trainerInfo()
  local out, d, me = {}, db(), ns.char and ns.char()
  local cls = myClass()
  local function take(c, mine)
    for _, t in pairs(c and c.trainer or {}) do
      if t.n and t.lv and not t.sk and not t.line then
        local k = t.n .. "|" .. t.lv
        local o = out[k] or {}
        if o.cost == nil and t.cost then o.cost = t.cost end
        if mine and t.state then o.state = t.state end
        out[k] = o
      end
    end
  end
  take(me, true)
  for _, c in pairs(d and d.chars or {}) do if c ~= me and c.class and tostring(c.class):upper() == cls then take(c, false) end end
  return out
end

-- the groups, in order
local GROUPS = {
  { key = "now", title = "Available now", color = "40ff40" },
  { key = "missing", title = "Missing requirements", color = "ff8040" },
  { key = "soon", title = "Coming soon", color = "6fb4ff" },
  { key = "later", title = "Not yet available", color = "9d9d9d" },
  { key = "ignored", title = "Ignored", color = "9d9d9d" },
  { key = "known", title = "Already known", color = "9d9d9d" },
}
local function lists()
  local spells = ns.classSpells and ns.classSpells[myClass()] or {}
  local lv = UnitLevel and UnitLevel("player") or 1
  local ign, info = ignored(), trainerInfo()
  local best, byRank = {}, {}
  for _, s in ipairs(spells) do
    if spellKnown(s[1]) and (best[s[2]] or -1) < s[3] then best[s[2]] = s[3] end
    byRank[s[2] .. "#" .. s[3]] = s[1]
  end
  local g = {}
  for _, gr in ipairs(GROUPS) do g[gr.key] = { rows = {}, total = 0, unpriced = 0 } end
  local soonLevels, seenLv = {}, {}
  for _, s in ipairs(spells) do if not (best[s[2]] and best[s[2]] >= s[3]) and s[4] > lv and s[4] <= 60 and not seenLv[s[4]] and not ign[s[1]] and (not s[5] or best[s[2]]) then seenLv[s[4]] = true; soonLevels[#soonLevels + 1] = s[4] end end
  table.sort(soonLevels)
  local soonCut = soonLevels[SOON] or 61
  for _, s in ipairs(spells) do
    local id, name, rank, slv, talent = s[1], s[2], s[3], s[4], s[5]
    local known = best[name] ~= nil and best[name] >= rank
    if talent and best[name] == nil then -- a talent you haven't taken: not trainable
    else
      local ti = info[name .. "|" .. slv] or {}
      local row = { id = id, n = name, r = rank, lv = slv, cost = ti.cost, prev = rank > 1 and byRank[name .. "#" .. (rank - 1)] or nil }
      local key
      if known then key = "known"
      elseif ign[id] then key = "ignored"
      elseif slv <= lv then
        local needsPrev = rank > 1 and byRank[name .. "#" .. (rank - 1)] and not (best[name] and best[name] >= rank - 1)
        if needsPrev then row.why = "learn rank " .. (rank - 1) .. " first" end
        if ti.state == "unavailable" then row.why = row.why or "the trainer won't teach it yet" end
        key = row.why and "missing" or "now"
      elseif slv <= soonCut then key = "soon"
      elseif slv <= 60 then key = "later" end
      if key then
        local grp = g[key]; grp.rows[#grp.rows + 1] = row
        if row.cost then grp.total = grp.total + row.cost else grp.unpriced = grp.unpriced + 1 end
      end
    end
  end
  table.sort(g.known.rows, function(a, b) return a.lv > b.lv end) -- the newest first
  g.lv = lv
  return g
end

-- ---------- the list: drawn in the spellbook's own tab (parchment, Blizzard's fonts) or in a window of its own ----------
-- style "book": dark ink on the spellbook's parchment, coloured group bands; style "window": light text on dark
local views, data = {}, nil
local STYLE = {
  book = { ink = "2b1d0e", dim = "6b5a44", rankInk = "4a3a26", note = "5a4a36" },
  window = { ink = "ffffff", dim = "9d9d9d", rankInk = "bbbbbb", note = "9d9d9d" },
}
local BAND = { now = { 0.30, 0.55, 0.25 }, missing = { 0.62, 0.36, 0.16 }, soon = { 0.25, 0.42, 0.62 }, later = { 0.42, 0.38, 0.32 }, ignored = { 0.42, 0.38, 0.32 }, known = { 0.42, 0.38, 0.32 } }
local function groupTitle(gr, grp, st)
  local f = folded()[gr.key]
  local total = grp.total > 0 and ("   " .. coins(grp.total)) or ""
  return (f and "+ " or "- ") .. gr.title .. "  \226\128\162  " .. #grp.rows .. total
end
local fillBook -- the spellbook page, drawn like the spellbook's own (below)
local function fillView(v)
  if not v or not v.frame or not data then return end
  if v.style == "book" then return fillBook(v) end
  local st = STYLE[v.style]
  local items = {}
  for _, gr in ipairs(GROUPS) do
    local grp = data[gr.key]
    if #grp.rows > 0 or gr.key == "now" then
      items[#items + 1] = { head = gr, grp = grp }
      if not folded()[gr.key] then
        for _, r in ipairs(grp.rows) do r.group = gr.key; items[#items + 1] = r end
        if gr.key == "now" and #grp.rows == 0 then items[#items + 1] = { note = "Nothing to train right now." } end
      end
    end
  end
  local fw, fh = v.frame:GetWidth() or 0, v.frame:GetHeight() or 0
  local shown = #v.rows
  if v.style == "book" and fh > 150 then shown = math.max(5, math.min(#v.rows, math.floor((fh - 84) / ROW_H))) end
  v.offset = math.max(0, math.min(v.offset or 0, #items - shown))
  for i, b in ipairs(v.rows) do
    if v.style == "book" and fw > 200 then b:SetWidth(fw - 28); b.name:SetWidth((fw - 28) * 0.58); b.rank:ClearAllPoints(); b.rank:SetPoint("LEFT", (fw - 28) * 0.6, 0) end
    local it = i <= shown and items[i + v.offset] or nil
    b.item = it
    if not it then b:Hide()
    else
      b:Show(); b.name:SetText(""); b.rank:SetText(""); b.right:SetText("")
      if it.head then
        local c = BAND[it.head.key]
        b.band:SetColorTexture(c[1], c[2], c[3], v.style == "book" and 0.55 or 0.35); b.band:Show()
        b.name:SetText("|cffffffff" .. groupTitle(it.head, it.grp, st) .. "|r")
      elseif it.note then b.band:Hide(); b.name:SetText("|cff" .. st.note .. it.note .. "|r")
      else
        b.band:Hide()
        local dim = it.group == "known" or it.group == "ignored" or it.group == "later"
        b.name:SetText(icon(it.id) .. "|cff" .. (dim and st.dim or st.ink) .. it.n .. "|r")
        b.rank:SetText(it.r > 0 and ("|cff" .. st.rankInk .. "Rank " .. it.r .. "|r") or "")
        if it.group == "now" then b.right:SetText(it.cost and coins(it.cost) or ("|cff" .. st.dim .. "?|r"))
        elseif it.group == "missing" then b.right:SetText("|cff" .. (v.style == "book" and "9a3c10" or "ff8040") .. (it.why or "") .. "|r")
        elseif it.group == "known" then b.right:SetText("")
        else b.right:SetText("|cff" .. st.rankInk .. "Level " .. it.lv .. "|r") end
      end
    end
  end
  local now = data.now
  v.total:SetText("|cff" .. st.ink .. "Available total: |r" .. coins(now.total) .. (now.unpriced > 0 and ("  |cff" .. st.dim .. "(+" .. now.unpriced .. " not priced)|r") or ""))
end
local function fillAll() for _, v in pairs(views) do if v.frame:IsShown() then fillView(v) end end end

-- the spell's tooltip; with Shift, the rank before it beside it
local function showTip(self)
  local it = self.item
  if not (it and it.id) or not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  pcall(GameTooltip.SetSpellByID, GameTooltip, it.id)
  if it.lv and data and it.lv > data.lv then GameTooltip:AddLine("Trainable at level " .. it.lv, 1, 0.82, 0) end
  if it.why then GameTooltip:AddLine("Missing: " .. it.why, 1, 0.5, 0.25) end
  if it.cost then GameTooltip:AddLine("Training cost: " .. coins(it.cost), 1, 1, 1) end
  GameTooltip:Show()
  local cmp = rawget(_G, "ShoppingTooltip1")
  if IsShiftKeyDown and IsShiftKeyDown() and it.prev and cmp and cmp.SetSpellByID then
    cmp:SetOwner(GameTooltip, "ANCHOR_NONE"); cmp:ClearAllPoints(); cmp:SetPoint("TOPLEFT", GameTooltip, "TOPRIGHT", 4, 0)
    pcall(cmp.SetSpellByID, cmp, it.prev); cmp:AddLine("The rank before it", 0.6, 0.6, 0.6); cmp:Show()
  end
end
local function hideTip() if GameTooltip then GameTooltip:Hide() end local cmp = rawget(_G, "ShoppingTooltip1"); if cmp then cmp:Hide() end end
local function linkSpell(id)
  local link = (C_Spell and C_Spell.GetSpellLink and C_Spell.GetSpellLink(id)) or (GetSpellLink and GetSpellLink(id))
  if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
end
local updateBadges
local function onRowClick(self, button)
  local it = self.item; if not it then return end
  if it.head then local f = folded(); f[it.head.key] = not f[it.head.key] or nil; fillAll() return end
  if not it.id then return end
  if IsShiftKeyDown and IsShiftKeyDown() and button ~= "RightButton" then linkSpell(it.id) return end
  if button == "RightButton" then
    local ign = ignored()
    if ign[it.id] then ign[it.id] = nil; print(TAG .. it.n .. (it.r > 0 and (" rank " .. it.r) or "") .. " is back on the list.")
    else ign[it.id] = true; print(TAG .. it.n .. (it.r > 0 and (" rank " .. it.r) or "") .. " ignored (in the Ignored group; right-click it there to take it back).") end
    data = lists(); fillAll(); if updateBadges then updateBadges() end
  end
end
-- the list's rows, title, total and hint on a frame, in a style
local function buildView(key, frame, style, rowsN, width)
  local st = STYLE[style]
  local v = { frame = frame, style = style, rows = {}, offset = 0 }
  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  if style == "book" and rawget(_G, "QuestTitleFont") then pcall(title.SetFontObject, title, QuestTitleFont) end
  title:SetPoint("TOPLEFT", 14, -12); title:SetText(style == "book" and "|cff" .. st.ink .. "What's Training?|r" or "What's Training?")
  v.total = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  v.total:SetPoint("TOPRIGHT", style == "book" and -14 or -34, -18)
  for i = 1, rowsN do
    local b = CreateFrame("Button", nil, frame)
    b:SetSize(width, ROW_H); b:SetPoint("TOPLEFT", 14, -44 - (i - 1) * ROW_H)
    b.band = b:CreateTexture(nil, "BACKGROUND"); b.band:SetAllPoints(); b.band:Hide()
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, style == "book" and 0.12 or 0.06)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.name:SetPoint("LEFT", 4, 0); b.name:SetWidth(width * 0.58); b.name:SetJustifyH("LEFT")
    b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.rank:SetPoint("LEFT", width * 0.6, 0)
    b.right = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.right:SetPoint("RIGHT", -4, 0)
    b:RegisterForClicks("AnyUp")
    b:SetScript("OnEnter", showTip); b:SetScript("OnLeave", hideTip); b:SetScript("OnClick", onRowClick)
    v.rows[i] = b
  end
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta) v.offset = (v.offset or 0) - delta * 3; fillView(v) end)
  local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 12); hint:SetWidth(width); hint:SetJustifyH("LEFT")
  hint:SetText((style == "book" and "|cff" .. st.dim or "") .. "Hover a spell for details; <Shift>Hover to compare; <Shift>Click to link; Right-click to ignore; click a heading to fold it" .. (style == "book" and "|r" or ""))
  views[key] = v
  return v
end

-- ---------- a window of its own (when there's no spellbook tab to use, and for /ledger train) ----------
local win
local function buildWindow()
  if win then return end
  win = CreateFrame("Frame", "LevelingLedgerTraining", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  win:SetSize(380, 92 + ROWS * ROW_H)
  if win.SetBackdrop then
    win:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", tile = true, tileSize = 16, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    win:SetBackdropColor(0.16, 0.12, 0.07, 0.96)
  end
  win:SetFrameStrata("HIGH"); win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
  win:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -2, -2); close:SetScript("OnClick", function() win:Hide() end)
  buildView("window", win, "window", ROWS, 348)
  win:Hide()
end
local function toggleWindow()
  buildWindow()
  if win:IsShown() then win:Hide() return end
  views.window.offset = 0; data = lists(); win:Show(); fillView(views.window)
end

-- ---------- the spellbook tab ----------
-- The spellbook's own category tabs are found when it opens (SpellBookSkillLineTab1, 2, ...); ours is one more of
-- them, built from the same template, placed after the last one in the direction they run. Its page covers the
-- spellbook's spell pages with parchment while it's chosen; any other tab, or closing the book, puts the spells back.
local tab, page, tabOn = nil, nil, false
-- the spellbook: WoW Forever's is the modern one, PlayerSpellsFrame.SpellBookFrame (beside the talents in one window);
-- classic's is SpellBookFrame
local function book()
  local psf = rawget(_G, "PlayerSpellsFrame")
  local sbf = psf and type(psf) == "table" and rawget(psf, "SpellBookFrame")
  if type(sbf) == "table" then return sbf end
  return rawget(_G, "SpellBookFrame") or psf
end
-- the modern spellbook's category tabs (its CategoryTabSystem) and page (PagedSpellsFrame)
local function tabSystem(b) local ts = rawget(b, "CategoryTabSystem"); return type(ts) == "table" and ts or nil end
-- positions on screen (frames can have their own scale), so sizes compare whatever the UI scale or resolution
local function sc(f) return (f.GetEffectiveScale and f:GetEffectiveScale()) or 1 end
local function box(f)
  local l, t = f:GetLeft(), f:GetTop()
  if not (l and t) then return nil end
  local k = sc(f)
  local w, h = (f:GetWidth() or 0) * k, (f:GetHeight() or 0) * k
  return { l = l * k, t = t * k, w = w, h = h, r = l * k + w, b = t * k - h }
end
local function visible(f) return f and f.IsShown and f:IsShown() and f.GetLeft and box(f) end
local function kids(f, depth, out)
  out = out or {}
  if depth <= 0 or not (f and f.GetChildren) or #out > 4000 then return out end
  for _, c in ipairs({ f:GetChildren() }) do if c ~= tab and c ~= page then out[#out + 1] = c; kids(c, depth - 1, out) end end
  return out
end
-- the whole spellbook window: the book's outermost frame below UIParent (the tabs can sit on it rather than the book)
local function rootOf(b)
  local r, n = b, 0
  while r.GetParent and n < 6 do
    local p = r:GetParent()
    if not p or p == UIParent or p == rawget(_G, "UIParent") or not visible(p) then break end
    r, n = p, n + 1
  end
  return r
end
-- the spellbook's category tabs: classic names (SpellBookSkillLineTab1, 2, ...); otherwise, as WoW Forever's spellbook
-- has them, the row of square buttons near the window's top, under the title bar, in its left part (so not the close
-- and maximise buttons). Sizes are relative to the window: a 4K screen at a small UI scale makes everything smaller.
local function tabCandidates(b)
  local root = rootOf(b)
  local R = box(root)
  local out = {}
  if not R then return out, root end
  for _, c in ipairs(kids(root, 7)) do
    local B = visible(c) and box(c)
    if B and c.IsObjectType and (c:IsObjectType("Button") or (c.IsMouseEnabled and c:IsMouseEnabled())) then
      local below = R.t - B.t
      if B.w >= R.w * 0.025 and B.w <= R.w * 0.14 and math.abs(B.w - B.h) <= B.w * 0.2
        and below >= R.h * 0.015 and below <= R.h * 0.3 and B.l < R.l + R.w * 0.6 then out[#out + 1] = { f = c, B = B } end
    end
  end
  table.sort(out, function(x, y) if math.abs(x.B.t - y.B.t) > x.B.h * 0.3 then return x.B.t > y.B.t end return x.B.l < y.B.l end)
  return out, root
end
local function skillTabs(b)
  local list = {}
  for i = 1, 12 do local t = rawget(_G, "SpellBookSkillLineTab" .. i); if t and t.IsShown and t:IsShown() then list[#list + 1] = t end end
  if #list > 0 or not visible(b) then return list, "classic" end
  local ts = tabSystem(b)
  if ts then
    local src = rawget(ts, "tabs")
    if type(src) ~= "table" then src = { ts:GetChildren() } end
    for _, t in ipairs(src) do if type(t) == "table" and t ~= tab and visible(t) and t.IsObjectType and t:IsObjectType("Button") then list[#list + 1] = t end end
    table.sort(list, function(x, y) return box(x).l < box(y).l end)
    if #list > 0 then return list, "tabsystem" end
  end
  local found = tabCandidates(b)
  -- the row: the top row of at least two square buttons the same size, side by side
  local best = {}
  for _, first in ipairs(found) do
    local row = {}
    for _, c in ipairs(found) do
      if math.abs(c.B.t - first.B.t) <= first.B.h * 0.3 and math.abs(c.B.w - first.B.w) <= first.B.w * 0.2 then row[#row + 1] = c end
    end
    if #row >= 2 and #row > #best then best = row end
    if #best >= 2 then break end
  end
  table.sort(best, function(x, y) return x.B.l < y.B.l end)
  for i, c in ipairs(best) do list[i] = c.f end
  return list, "found"
end
-- the spellbook's page area: the window's biggest panel under the tabs
local function contentArea(b, tabs)
  if not visible(b) then return nil end
  local paged = rawget(b, "PagedSpellsFrame")
  if type(paged) == "table" and visible(paged) then return paged end
  local root = rootOf(b)
  local R = box(root)
  local floor = tabs[1] and box(tabs[1]) and box(tabs[1]).b or (R.t - R.h * 0.12)
  local best, area = nil, 0
  for _, c in ipairs(kids(root, 4)) do
    local B = visible(c) and box(c)
    if B and not (c.IsObjectType and c:IsObjectType("Button")) then
      if B.t <= floor + R.h * 0.04 and B.w * B.h > area and B.w > R.w * 0.5 and B.h > R.h * 0.4 then best, area = c, B.w * B.h end
    end
  end
  return best
end
-- /ledger train debug: what the search sees, to fix it for a spellbook laid out differently
local function debugBook()
  local b = book()
  if not b then print(TAG .. "No spellbook frame (SpellBookFrame or PlayerSpellsFrame) found. Open the spellbook first.") return end
  if not visible(b) then print(TAG .. "Open the spellbook, then type /ledger train debug again.") return end
  local root = rootOf(b)
  local R = box(root)
  local function nm(f) return (f.GetName and f:GetName()) or (f.GetDebugName and f:GetDebugName()) or "?" end
  print(TAG .. "book " .. nm(b) .. ", window " .. nm(root) .. string.format(" %.0fx%.0f", R.w, R.h))
  local tabs, how = skillTabs(b)
  print(TAG .. "tabs found (" .. how .. "): " .. #tabs .. (tabs[1] and (", first " .. nm(tabs[1])) or ""))
  local area = contentArea(b, tabs)
  print(TAG .. "page area: " .. (area and nm(area) or "none"))
  local n = 0
  for _, c in ipairs(kids(root, 7)) do
    local B = visible(c) and box(c)
    if B and B.w <= R.w * 0.2 and B.h <= R.h * 0.2 and R.t - B.t <= R.h * 0.35 and B.w > 4 then
      n = n + 1
      if n <= 25 then print(string.format("  %s %s %.0fx%.0f at +%.0f,-%.0f%s", c.GetObjectType and c:GetObjectType() or "?", nm(c), B.w, B.h, B.l - R.l, R.t - B.t, (c.IsMouseEnabled and c:IsMouseEnabled()) and " mouse" or "")) end
    end
  end
  if n > 25 then print("  ...and " .. (n - 25) .. " more") end
  local function regs(label, f)
    if not (f and f.GetRegions) then return end
    print(TAG .. label .. ":")
    for _, r in ipairs({ f:GetRegions() }) do
      local ot = r.GetObjectType and r:GetObjectType() or "?"
      if ot ~= "FontString" then
        local layer = r.GetDrawLayer and r:GetDrawLayer() or ""
        local what = (r.GetAtlas and r:GetAtlas()) or (r.GetTexture and tostring(r:GetTexture())) or ""
        print(string.format("  %s %s %s %.0fx%.0f%s", ot, tostring(layer), what, r:GetWidth() or 0, r:GetHeight() or 0, r:IsShown() and "" or " hidden"))
      end
    end
  end
  regs("last spellbook tab", tabs[#tabs])
  regs("our tab", tab)
end
-- the look of one of the spellbook's buttons on ours (a tab, or a spell's icon): every texture but its icon, same file or
-- atlas, colour, size and place; its masks (the round or bevelled corners of the icon) go on our icon. Theirs are only read.
local function rtype(r) return r and r.GetObjectType and r:GetObjectType() end
local function copyLook(src, dst, iconTex)
  if not (src and src.GetRegions) then return nil, 0 end
  dst:SetSize(src:GetWidth() or 36, src:GetHeight() or 36)
  local icon
  for _, c in ipairs({ rawget(src, "Icon"), rawget(src, "icon"), rawget(src, "IconTexture"), src.GetNormalTexture and src:GetNormalTexture() or nil }) do if type(c) == "table" and rtype(c) == "Texture" then icon = c; break end end
  -- else the icon is the texture that's a spell icon (a file id or an Interface\Icons path, no atlas)
  if not icon then
    for _, r in ipairs({ src:GetRegions() }) do
      if rtype(r) == "Texture" and not (r.GetAtlas and r:GetAtlas()) then
        local tex = r:GetTexture()
        if type(tex) == "number" or (type(tex) == "string" and tex:lower():find("icons", 1, true)) then icon = r; break end
      end
    end
  end
  local function offset(r)
    return (r:GetLeft() or 0) + (r:GetWidth() or 0) / 2 - ((src:GetLeft() or 0) + (src:GetWidth() or 0) / 2), (r:GetTop() or 0) - (r:GetHeight() or 0) / 2 - ((src:GetTop() or 0) - (src:GetHeight() or 0) / 2)
  end
  local copied, masks = 0, {}
  for _, r in ipairs({ src:GetRegions() }) do
    local ot = rtype(r)
    if r ~= icon and (ot == "Texture" or ot == "MaskTexture") and r:IsShown() then
      local atlas = r.GetAtlas and r:GetAtlas()
      local tex = not atlas and r.GetTexture and r:GetTexture() or nil
      if atlas or tex then
        local t
        if ot == "MaskTexture" then
          t = dst.CreateMaskTexture and dst:CreateMaskTexture()
          if t then if atlas then t:SetAtlas(atlas) else t:SetTexture(tex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") end; masks[#masks + 1] = t end
        else
          local layer, sub = r:GetDrawLayer()
          t = dst:CreateTexture(nil, layer or "OVERLAY", nil, sub)
          if atlas then t:SetAtlas(atlas) else t:SetTexture(tex); if r.GetTexCoord then t:SetTexCoord(r:GetTexCoord()) end end
          if r.GetVertexColor then local cr, cg, cb, ca = r:GetVertexColor(); if cr then t:SetVertexColor(cr, cg, cb, ca or 1) end end
          if r.GetBlendMode and r:GetBlendMode() then t:SetBlendMode(r:GetBlendMode()) end
          if r.GetAlpha and r:GetAlpha() then t:SetAlpha(r:GetAlpha()) end
          copied = copied + 1
        end
        if t then t:SetSize(r:GetWidth() or 0, r:GetHeight() or 0); t:SetPoint("CENTER", dst, "CENTER", offset(r)) end
      end
    end
  end
  -- the icon, where theirs is
  local ic = rawget(dst, "icon") or dst:CreateTexture(nil, "ARTWORK")
  ic:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark"); ic:ClearAllPoints()
  if icon and (icon:GetWidth() or 0) > 0 then
    ic:SetSize(icon:GetWidth(), icon:GetHeight()); ic:SetPoint("CENTER", dst, "CENTER", offset(icon))
    if icon.GetTexCoord then ic:SetTexCoord(icon:GetTexCoord()) end
    if icon.GetDrawLayer then local l, sl = icon:GetDrawLayer(); if l then ic:SetDrawLayer(l, sl) end end
  else ic:SetPoint("TOPLEFT", 3, -3); ic:SetPoint("BOTTOMRIGHT", -3, 3); ic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  for _, m in ipairs(masks) do if ic.AddMaskTexture then pcall(ic.AddMaskTexture, ic, m) end end
  dst.icon = ic
  return ic, copied
end
local function copyTabLook(src, dst) local _, n = copyLook(src, dst); return n > 0 end

-- ---------- the page, drawn like the spellbook's own ----------
-- Read from the spellbook's page as it is when ours opens: the category heading's font ("General") and the line under
-- it, a spell's icon frame and its name and subtext fonts, the columns and row spacing, the "Page 1/1" font and its
-- arrows. The groups are headings like "General", the spells two to a row like the spellbook's, in pages.
local INK = { head = { 0.22, 0.15, 0.08 }, name = { 0.18, 0.12, 0.06 }, sub = { 0.42, 0.33, 0.2 }, red = { 0.6, 0.18, 0.05 } }
local function fontOf(r)
  if not (r and r.GetFont) then return nil end
  local file, size, flags = r:GetFont()
  if not (file and size) then return nil end
  local f = { file = file, size = size, flags = flags }
  if r.GetTextColor then local cr, cg, cb, ca = r:GetTextColor(); if cr then f.color = { cr, cg, cb, ca or 1 } end end
  if r.GetShadowColor then local cr, cg, cb, ca = r:GetShadowColor(); if cr then f.shadow = { cr, cg, cb, ca or 0 } end end
  if r.GetShadowOffset then f.sx, f.sy = r:GetShadowOffset() end
  return f
end
local function useFont(fs, f, fallback, color)
  local ok = f and pcall(fs.SetFont, fs, f.file, f.size, f.flags or "")
  if not ok then for _, n in ipairs(fallback) do local o = rawget(_G, n); if type(o) == "table" and pcall(fs.SetFontObject, fs, o) then break end end end
  local c = (f and f.color) or color
  if c then fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
  if f and f.shadow then fs:SetShadowColor(f.shadow[1], f.shadow[2], f.shadow[3], f.shadow[4]); fs:SetShadowOffset(f.sx or 0, f.sy or 0)
  elseif not f then fs:SetShadowOffset(0, 0) end
end
local function sampleStyle(area)
  local S = {}
  if not (area and visible(area)) then return S end
  local A, k = box(area), sc(area)
  local frames = kids(area, 6); table.insert(frames, 1, area)
  local fonts, texs, btns = {}, {}, {}
  for _, f in ipairs(frames) do
    if visible(f) and f.GetRegions then
      for _, r in ipairs({ f:GetRegions() }) do
        local ot = rtype(r)
        if ot == "FontString" and r:IsShown() then local F = fontOf(r); if F and box(r) then F.r, F.owner, F.text, F.B = r, f, r:GetText() or "", box(r); fonts[#fonts + 1] = F end
        elseif ot == "Texture" and r:IsShown() and box(r) then texs[#texs + 1] = r end
      end
      local B = box(f)
      if f ~= area and f.IsObjectType and f:IsObjectType("Button") and B.w >= A.w * 0.04 and B.w <= A.w * 0.2 and math.abs(B.w - B.h) <= B.w * 0.2 and B.t < A.t - A.h * 0.08 and B.b > A.b + A.h * 0.1 then btns[#btns + 1] = { f = f, B = B } end
    end
  end
  -- the category heading: the biggest text on the page
  table.sort(fonts, function(x, y) return x.size > y.size end)
  local head = fonts[1]
  if head then S.head = head; S.headX, S.headY = (head.B.l - A.l) / k, (A.t - head.B.t) / k end
  -- the line under it: a wide, thin texture below the heading
  for _, r in ipairs(texs) do
    local B = box(r)
    if B.w > A.w * 0.4 and B.h < A.h * 0.05 and (not head or B.t <= head.B.t) then
      if not S.div or B.t > box(S.div).t then S.div = r end
    end
  end
  if S.div then local B = box(S.div); S.divY, S.divX, S.divW, S.divH = (A.t - B.t) / k, (B.l - A.l) / k, B.w / k, B.h / k end
  -- the spells: their buttons give the columns and the row spacing; the first one's frame is copied for ours
  table.sort(btns, function(x, y) if math.abs(x.B.t - y.B.t) > 2 then return x.B.t > y.B.t end return x.B.l < y.B.l end)
  if btns[1] then
    S.btn = btns[1].f
    local lefts, tops = {}, {}
    for _, e in ipairs(btns) do
      local l, t = math.floor((e.B.l - A.l) / k + 0.5), math.floor((A.t - e.B.t) / k + 0.5)
      local seenL, seenT = false, false
      for _, x in ipairs(lefts) do if math.abs(x - l) < 6 then seenL = true end end
      for _, x in ipairs(tops) do if math.abs(x - t) < 6 then seenT = true end end
      if not seenL then lefts[#lefts + 1] = l end
      if not seenT then tops[#tops + 1] = t end
    end
    table.sort(lefts); table.sort(tops)
    S.cols = lefts
    S.firstY = tops[1]
    if tops[2] then S.step = tops[2] - tops[1] end
    -- its name and subtext: the texts beside it, the upper one the name
    local entry = S.btn.GetParent and S.btn:GetParent()
    local near = {}
    local SB = btns[1].B
    for _, F in ipairs(fonts) do
      if F ~= head and F.B.l >= SB.r - 2 and F.B.l <= SB.r + A.w * 0.15 and F.B.t <= SB.t + SB.h * 0.6 and F.B.b >= SB.b - SB.h * 0.6 then near[#near + 1] = F end
    end
    table.sort(near, function(x, y) return x.B.t > y.B.t end)
    S.name, S.sub = near[1], near[2]
    if S.name then S.nameDX, S.nameDY = (S.name.B.l - SB.r) / k, (SB.t - S.name.B.t) / k end
    if S.sub then S.subDY = (S.name.B.b - S.sub.B.t) / k end
    S.entry = entry
  end
  -- "Page 1/1" and the arrows beside it
  for _, F in ipairs(fonts) do if F.text:find("%d+%s*/%s*%d+") then S.pageText = F; S.pageTextR, S.pageTextB = (A.r - F.B.r) / k, (F.B.b - A.b) / k end end
  local arrows = {}
  for _, f in ipairs(frames) do
    local B = f ~= area and visible(f) and box(f)
    if B and f.IsObjectType and f:IsObjectType("Button") and B.w <= A.w * 0.12 and B.b <= A.b + A.h * 0.12 and B.l > A.l + A.w * 0.5 then arrows[#arrows + 1] = { f = f, B = B } end
  end
  table.sort(arrows, function(x, y) return x.B.l < y.B.l end)
  if #arrows >= 2 then S.prev, S.next = arrows[#arrows - 1].f, arrows[#arrows].f end
  return S
end
-- a button's textures (normal, pushed, disabled, highlight) on ours
local function copyButtonTextures(src, dst)
  dst:SetSize(src:GetWidth() or 24, src:GetHeight() or 24)
  for _, kind in ipairs({ "Normal", "Pushed", "Disabled", "Highlight" }) do
    local get, set = src["Get" .. kind .. "Texture"], dst["Set" .. kind .. "Texture"]
    local t = get and get(src)
    if type(t) == "table" and set then
      local atlas = t.GetAtlas and t:GetAtlas()
      if atlas then local nt = dst:CreateTexture(nil, kind == "Highlight" and "HIGHLIGHT" or "ARTWORK"); nt:SetAtlas(atlas); set(dst, nt)
      elseif t.GetTexture and t:GetTexture() then set(dst, t:GetTexture()); local mine = dst["Get" .. kind .. "Texture"](dst); if mine and t.GetTexCoord then mine:SetTexCoord(t:GetTexCoord()) end end
    end
  end
end
local function spellTex(id) return (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id)) or "Interface\\Icons\\INV_Misc_QuestionMark" end
-- the page's own pieces (a note, "Page 1/2" and its arrows) in the spellbook's look; again when that's read anew
local function styleBook(v)
  local S, p = v.S, v.frame
  useFont(v.note, S.sub, { "GameFontBlackSmall", "GameFontNormalSmall" }, INK.sub)
  useFont(v.pageText, S.pageText, { "GameFontBlack", "GameFontNormal" }, INK.head)
  if S.prev and S.next then copyButtonTextures(S.prev, v.prev); copyButtonTextures(S.next, v.next)
  elseif not v.arrowsSet then
    v.prev:SetSize(24, 24); v.next:SetSize(24, 24)
    v.prev:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up"); v.prev:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down"); v.prev:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Disabled")
    v.next:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"); v.next:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down"); v.next:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    v.prev:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD"); v.next:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    v.arrowsSet = true
  end
  v.next:ClearAllPoints()
  v.next:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -(S.pageTextR and math.max(8, S.pageTextR - 64) or 18), S.pageTextB and math.max(6, S.pageTextB - 4) or 14)
end
local function buildBook(v, S)
  local p = v.frame
  v.S = S
  v.heads, v.cells = {}, {}
  v.note = p:CreateFontString(nil, "OVERLAY")
  -- paging, like the spellbook's: "Page 1/2" and its two arrows
  v.pageText = p:CreateFontString(nil, "OVERLAY")
  v.prev = CreateFrame("Button", nil, p); v.next = CreateFrame("Button", nil, p)
  styleBook(v)
  v.prev:SetPoint("RIGHT", v.next, "LEFT", -6, 0)
  v.pageText:SetPoint("RIGHT", v.prev, "LEFT", -8, 0)
  v.prev:SetScript("OnClick", function() v.pageNo = (v.pageNo or 1) - 1; fillBook(v) end)
  v.next:SetScript("OnClick", function() v.pageNo = (v.pageNo or 1) + 1; fillBook(v) end)
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta) v.pageNo = (v.pageNo or 1) - delta; fillBook(v) end)
end
local function bookHead(v, i)
  if v.heads[i] then return v.heads[i] end
  local p, S = v.frame, v.S
  local h = CreateFrame("Button", nil, p)
  h.name = h:CreateFontString(nil, "OVERLAY"); useFont(h.name, S.head, { "Fancy24Font", "QuestFont_Huge", "QuestTitleFont", "GameFontNormalHuge" }, INK.head)
  h.name:SetPoint("TOPLEFT", 0, 0); h.name:SetJustifyH("LEFT")
  h.rank = h:CreateFontString(nil, "OVERLAY") -- (kept empty: rows share their fields)
  h.right = h:CreateFontString(nil, "OVERLAY"); useFont(h.right, S.sub, { "GameFontBlackSmall", "GameFontNormalSmall" }, INK.sub)
  h.right:SetPoint("BOTTOMRIGHT", h.name, "BOTTOMRIGHT", 0, 0)
  h.div = h:CreateTexture(nil, "ARTWORK")
  local d = S.div
  local atlas = d and d.GetAtlas and d:GetAtlas()
  if atlas then h.div:SetAtlas(atlas) elseif d and d:GetTexture() then h.div:SetTexture(d:GetTexture()); if d.GetTexCoord then h.div:SetTexCoord(d:GetTexCoord()) end
  else h.div:SetColorTexture(INK.sub[1], INK.sub[2], INK.sub[3], 0.5) end
  if d and d.GetVertexColor then local cr, cg, cb, ca = d:GetVertexColor(); if cr then h.div:SetVertexColor(cr, cg, cb, ca or 1) end end
  h:RegisterForClicks("AnyUp"); h:SetScript("OnClick", onRowClick)
  h:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(self.item and self.item.head and self.item.head.title or "")
    GameTooltip:AddLine(folded()[self.item.head.key] and "Click to show these spells" or "Click to fold these spells away", 1, 1, 1); GameTooltip:Show()
  end)
  h:SetScript("OnLeave", hideTip)
  v.heads[i] = h
  return h
end
local function bookCell(v, i)
  if v.cells[i] then return v.cells[i] end
  local p, S = v.frame, v.S
  local c = CreateFrame("Button", nil, p)
  c.holder = CreateFrame("Frame", nil, c)
  if S.btn then copyLook(S.btn, c.holder, "Interface\\Icons\\INV_Misc_QuestionMark")
  else
    c.holder:SetSize(30, 30)
    local ic = c.holder:CreateTexture(nil, "ARTWORK"); ic:SetAllPoints(); ic:SetTexCoord(0.08, 0.92, 0.08, 0.92); c.holder.icon = ic
    local ring = c.holder:CreateTexture(nil, "OVERLAY"); ring:SetTexture("Interface\\Buttons\\UI-Quickslot2"); ring:SetPoint("TOPLEFT", -12, 12); ring:SetPoint("BOTTOMRIGHT", 12, -12)
  end
  c.holder:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
  local hl = c:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(c.holder); hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square"); hl:SetBlendMode("ADD")
  c.name = c:CreateFontString(nil, "OVERLAY"); useFont(c.name, S.name, { "GameFontBlackMedium", "GameFontBlack", "GameFontNormal" }, INK.name)
  c.name:SetPoint("TOPLEFT", c.holder, "TOPRIGHT", S.nameDX or 6, -(S.nameDY or 2)); c.name:SetJustifyH("LEFT")
  c.rank = c:CreateFontString(nil, "OVERLAY"); useFont(c.rank, S.sub, { "GameFontBlackSmall", "GameFontNormalSmall" }, INK.sub)
  c.rank:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -(S.subDY or 1)); c.rank:SetJustifyH("LEFT")
  c.right = c:CreateFontString(nil, "OVERLAY") -- (kept empty: rows share their fields)
  c.nameColor = (S.name and S.name.color) or INK.name
  c:RegisterForClicks("AnyUp")
  c:SetScript("OnEnter", showTip); c:SetScript("OnLeave", hideTip); c:SetScript("OnClick", onRowClick)
  v.cells[i] = c
  return c
end
fillBook = function(v)
  local p = v.frame
  -- the spellbook's look, read when ours first opens; again while its page shows no spells yet
  if not v.S then buildBook(v, sampleStyle(v.area)); v.samples = 1
  elseif not v.S.btn then
    v.samples = (v.samples or 0) + 1
    local S2 = sampleStyle(v.area)
    if S2.btn then
      for _, h in ipairs(v.heads) do h:Hide() end
      for _, c in ipairs(v.cells) do c:Hide() end
      v.heads, v.cells, v.S = {}, {}, S2
      styleBook(v)
    end
  end
  local S = v.S
  local W, H = p:GetWidth() or 0, p:GetHeight() or 0
  if W < 100 then W = 340 end
  if H < 100 then H = 420 end
  -- the lines: a heading per group, then its spells two to a row
  local lines = {}
  for _, gr in ipairs(GROUPS) do
    local grp = data[gr.key]
    if #grp.rows > 0 or gr.key == "now" then
      lines[#lines + 1] = { head = gr, grp = grp }
      if not folded()[gr.key] then
        if gr.key == "now" and #grp.rows == 0 then lines[#lines + 1] = { note = "Nothing to train right now." } end
        for i = 1, #grp.rows, 2 do
          local a, b = grp.rows[i], grp.rows[i + 1]
          a.group = gr.key; if b then b.group = gr.key end
          lines[#lines + 1] = { a, b }
        end
      end
    end
  end
  -- the spellbook's measures: where the heading sits, how far below it the spells start, the row spacing, the columns
  local x0 = S.headX or W * 0.09
  local y0 = S.headY or H * 0.05
  local headH = (S.firstY and S.headY and S.firstY > S.headY) and (S.firstY - S.headY) or 52
  local step = S.step or 44
  local cols = S.cols or { x0, W * 0.52 }
  if #cols < 2 then cols = { cols[1], cols[1] + W * 0.42 } end
  local bottom = (S.pageTextB or 14) + 28
  local avail = H - y0 - bottom
  -- in pages; a heading never ends a page
  local pages = { {} }
  local used = 0
  for _, ln in ipairs(lines) do
    local hgt = ln.head and headH or (ln.note and 24 or step)
    local cur = pages[#pages]
    if used + hgt > avail and #cur > 0 then
      local carry = cur[#cur] and cur[#cur].head and table.remove(cur) or nil
      pages[#pages + 1] = {}; used = 0
      if carry then table.insert(pages[#pages], carry); used = headH end
    end
    table.insert(pages[#pages], ln); used = used + hgt
  end
  v.pageNo = math.max(1, math.min(v.pageNo or 1, #pages))
  for _, h in ipairs(v.heads) do h:Hide(); h.item = nil end
  for _, c in ipairs(v.cells) do c:Hide(); c.item = nil end
  v.note:Hide()
  local y, nh, nc = y0, 0, 0
  for _, ln in ipairs(pages[v.pageNo]) do
    if ln.head then
      nh = nh + 1
      local h = bookHead(v, nh)
      h.item = ln
      h:ClearAllPoints(); h:SetPoint("TOPLEFT", p, "TOPLEFT", x0, -y); h:SetSize(W - x0 * 2, headH - 8)
      local f = folded()[ln.head.key]
      h.name:SetText(ln.head.title)
      local grp = ln.grp
      local bits = { tostring(#grp.rows) }
      if grp.total > 0 and (ln.head.key == "now" or ln.head.key == "missing" or ln.head.key == "soon") then bits[#bits + 1] = coins(grp.total) end
      if f then bits[#bits + 1] = "folded" end
      h.right:SetText(table.concat(bits, "  \194\183  "))
      h.div:ClearAllPoints()
      local dy = (S.divY and S.headY) and (S.divY - S.headY) or ((h.name:GetStringHeight() or 20) + 6)
      h.div:SetPoint("TOPLEFT", h, "TOPLEFT", (S.divX and (S.divX - x0)) or -4, -dy)
      h.div:SetSize(S.divW or (W - x0 * 2), S.divH or 2)
      h:Show()
      y = y + headH
    elseif ln.note then
      v.note:ClearAllPoints(); v.note:SetPoint("TOPLEFT", p, "TOPLEFT", x0 + 4, -y); v.note:SetText(ln.note); v.note:Show()
      y = y + 24
    else
      for col = 1, 2 do
        local it = ln[col]
        if it then
          nc = nc + 1
          local c = bookCell(v, nc)
          c.item = it
          c:ClearAllPoints(); c:SetPoint("TOPLEFT", p, "TOPLEFT", cols[col], -y); c:SetSize((cols[2] - cols[1]) - 6, step - 4)
          c.holder.icon:SetTexture(spellTex(it.id))
          local dim = it.group == "known" or it.group == "ignored" or it.group == "later"
          if c.holder.icon.SetDesaturated then c.holder.icon:SetDesaturated(dim) end
          c.holder:SetAlpha(dim and 0.75 or 1)
          c.name:SetWidth((cols[2] - cols[1]) - (c.holder:GetWidth() or 30) - 12)
          c.name:SetText(it.n)
          c.name:SetAlpha(dim and 0.7 or 1)
          local sub = it.r > 0 and ("Rank " .. it.r) or ""
          local extra
          if it.group == "now" then extra = it.cost and coins(it.cost) or nil
          elseif it.group == "missing" then extra = it.why and ("|cff9a3c10" .. it.why .. "|r") or nil
          elseif it.group ~= "known" then extra = "Level " .. it.lv end
          if extra then sub = sub ~= "" and (sub .. "  \194\183  " .. extra) or extra end
          c.rank:SetText(sub)
          c.right:SetText("")
          c:Show()
        end
      end
      y = y + step
    end
  end
  v.pageText:SetText("Page " .. v.pageNo .. "/" .. #pages)
  if v.prev.SetEnabled then v.prev:SetEnabled(v.pageNo > 1); v.next:SetEnabled(v.pageNo < #pages) end
end
local function setTab(on)
  tabOn = on and true or false
  if tab and tab.SetChecked then tab:SetChecked(tabOn) end
  if tab and tab.glow then if tabOn then tab.glow:Show() else tab.glow:Hide() end end
  if not page then return end
  if tabOn then data = lists(); page:Show(); views.book.pageNo = 1; fillView(views.book) else page:Hide() end
end
local hookedTabs, tabStyled = {}, false
local function placePage(b, tabs)
  page:ClearAllPoints()
  local area = contentArea(b, tabs)
  views.book.area = area
  local icons = rawget(_G, "SpellBookSpellIconsFrame")
  if area then page:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0); page:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)
  elseif icons then page:SetPoint("TOPLEFT", icons, "TOPLEFT", 0, 0); page:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -14, 14)
  else page:SetPoint("TOPLEFT", b, "TOPLEFT", 16, -86); page:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -16, 16) end
  -- the spellbook's own parchment, where it lies: the smallest texture of the window that covers the whole page area,
  -- drawn in place and clipped to our page, so ours matches what's around it to the pixel
  if area and not page.bgCopied then
    local A = box(area)
    local root = rootOf(b)
    local frames = kids(root, 3); table.insert(frames, 1, root)
    local best, bestSize, big, bigSize = nil, math.huge, nil, 0
    for _, f in ipairs(frames) do
      if f.GetRegions and visible(f) then
        for _, r in ipairs({ f:GetRegions() }) do
          local B = rtype(r) == "Texture" and r:IsShown() and box(r)
          if B and ((r.GetAtlas and r:GetAtlas()) or r:GetTexture()) then
            local size = B.w * B.h
            if B.l <= A.l + 2 and B.r >= A.r - 2 and B.t >= A.t - 2 and B.b <= A.b + 2 and size < bestSize then best, bestSize = r, size end
            if size > bigSize and B.w <= A.w * 1.5 then big, bigSize = r, size end
          end
        end
      end
    end
    local src = best or big
    if src then
      local function paint(t)
        local atlas = src.GetAtlas and src:GetAtlas()
        if atlas then t:SetAtlas(atlas) else t:SetTexture(src:GetTexture()); if src.GetTexCoord then t:SetTexCoord(src:GetTexCoord()) end end
        if src.GetVertexColor then local cr, cg, cb, ca = src:GetVertexColor(); if cr then t:SetVertexColor(cr, cg, cb, ca or 1) end end
      end
      if best and page.SetClipsChildren then
        page:SetClipsChildren(true)
        local holder = CreateFrame("Frame", nil, page)
        holder:SetFrameLevel(page:GetFrameLevel())
        holder:SetPoint("TOPLEFT", best, "TOPLEFT", 0, 0); holder:SetPoint("BOTTOMRIGHT", best, "BOTTOMRIGHT", 0, 0)
        local t = holder:CreateTexture(nil, "BACKGROUND"); t:SetAllPoints(); paint(t)
        page.bg:SetColorTexture(0, 0, 0, 0)
      else
        paint(page.bg)
      end
      page.bgCopied = true
    end
  end
end
local function buildTab()
  local b = book(); if not b then return false end
  local tabs, how = skillTabs(b)
  if not tab then
    local t
    if how == "classic" then local ok, x = pcall(CreateFrame, "CheckButton", "LevelingLedgerTrainingTab", b, "SpellBookSkillLineTabTemplate"); if ok then t = x end end
    if not t then t = CreateFrame("CheckButton", "LevelingLedgerTrainingTab", b) end
    tab = t
    if how == "classic" and tab.GetNormalTexture and tab:GetNormalTexture() then
      tab:SetNormalTexture("Interface\\Icons\\INV_Misc_QuestionMark"); tabStyled = true
    else
      tab:SetSize(36, 36)
      local ic = tab:CreateTexture(nil, "ARTWORK"); ic:SetAllPoints(); ic:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark"); tab.icon = ic
    end
    -- chosen: a gold glow like the spellbook's chosen tab; hover: the usual square highlight
    tab.glow = tab:CreateTexture(nil, "OVERLAY")
    tab.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight"); tab.glow:SetBlendMode("ADD"); tab.glow:SetAllPoints(); tab.glow:Hide()
    tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    tab.count = tab:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    tab.count:SetPoint("BOTTOMRIGHT", -3, 3)
    tab:SetScript("OnClick", function() setTab(not tabOn) end)
    tab:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("What's Training?")
      local n = data and #data.now.rows or 0
      GameTooltip:AddLine(n > 0 and (n .. " to train now" .. (data.now.total > 0 and (", " .. coins(data.now.total)) or "")) or "Nothing to train right now", 1, 1, 1)
      GameTooltip:AddLine("Hover a spell for details, with Shift to compare ranks. Shift-click links it; right-click ignores it. Click a heading to fold it.", 0.6, 0.6, 0.6, true)
      GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    -- the page: parchment over the spellbook's page area
    page = CreateFrame("Frame", "LevelingLedgerTrainingPage", b)
    page:SetFrameLevel((b:GetFrameLevel() or 1) + 20)
    page:EnableMouse(true)
    page.bg = page:CreateTexture(nil, "BACKGROUND")
    page.bg:SetAllPoints()
    if not (page.bg.SetAtlas and pcall(page.bg.SetAtlas, page.bg, "QuestBG-Parchment") and page.bg:GetAtlas()) then
      page.bg:SetTexture("Interface\\QuestFrame\\QuestBG"); if not page.bg:GetTexture() then page.bg:SetColorTexture(0.84, 0.76, 0.6, 1) end
    end
    views.book = { frame = page, style = "book", pageNo = 1 }
    page:Hide()
  end
  -- dressed like the spellbook's own tabs once they're found (WoW may lay them out a moment after the book shows)
  if not tabStyled and how ~= "classic" and tabs[#tabs] then tabStyled = copyTabLook(tabs[#tabs], tab) end
  placePage(b, tabs)
  -- after the spellbook's last tab, the way they run (along the top in WoW Forever, down the side in classic)
  tab:ClearAllPoints()
  local last, prev = tabs[#tabs], tabs[#tabs - 1]
  if last then
    local horizontal = how ~= "classic"
    if not horizontal and prev and last.GetLeft and prev.GetLeft and last:GetLeft() and prev:GetLeft() then horizontal = math.abs(last:GetLeft() - prev:GetLeft()) > math.abs((last:GetTop() or 0) - (prev:GetTop() or 0)) end
    local gap = 8
    if prev and last.GetLeft and prev.GetRight and last:GetLeft() and prev:GetRight() then gap = math.max(2, math.floor(last:GetLeft() - prev:GetRight() + 0.5)) end
    if horizontal then tab:SetPoint("LEFT", last, "RIGHT", gap, 0) else tab:SetPoint("TOP", last, "BOTTOM", 0, -17) end
  else
    tab:SetPoint("TOPLEFT", b, "TOPRIGHT", -2, -60)
  end
  tab:Show()
  -- any of the spellbook's own tabs takes our page away
  for _, t in ipairs(tabs) do if not hookedTabs[t] and t.HookScript then hookedTabs[t] = true; t:HookScript("OnClick", function() setTab(false) end) end end
  return true
end
updateBadges = function()
  local n = data and #data.now.rows or 0
  if tab and tab.count then tab.count:SetText(n > 0 and tostring(n) or "") end
end
local function onBookShow()
  data = lists()
  local function go()
    if not buildTab() then return end
    setTab(tabOn) -- reopen on our tab if it was the one chosen
    updateBadges()
  end
  go()
  -- WoW lays the spellbook out after it shows: look again a moment later, once its tabs have their places
  if C_Timer and C_Timer.After then C_Timer.After(0.05, function() if ns.safe then ns.safe(go) else pcall(go) end end) end
end
local hookedBook = false
local function hookBook()
  if hookedBook then return end
  local b = book()
  if not (b and b.HookScript) then return end
  hookedBook = true
  b:HookScript("OnShow", function() if ns.safe then ns.safe(onBookShow) else pcall(onBookShow) end end)
  b:HookScript("OnHide", function() if page then page:Hide() end end)
end
local function refresh()
  data = lists(); updateBadges()
  fillAll()
end
ns.toggleTraining = toggleWindow

function ns.trainCommand(arg)
  arg = (arg or ""):match("^%s*(.-)%s*$")
  if arg == "reset" then local d = db(); if d then d.trainIgnore = {} end; print(TAG .. "Ignored spells are back on the training list."); refresh() return end
  if arg == "debug" then debugBook() return end
  if arg == "list" then
    local l = lists()
    print(TAG .. #l.now.rows .. " to train now" .. (l.now.total > 0 and (", " .. coins(l.now.total)) or "") .. (l.now.unpriced > 0 and (" (+" .. l.now.unpriced .. " not priced yet)") or "") .. ":")
    for i, r in ipairs(l.now.rows) do if i > 12 then print("  ...and " .. (#l.now.rows - 12) .. " more") break end; print("  " .. r.n .. (r.r > 0 and (" rank " .. r.r) or "")) end
    if #l.missing.rows > 0 then print(TAG .. #l.missing.rows .. " more your level allows, once you meet their requirement.") end
    return
  end
  toggleWindow()
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ADDON_LOADED", "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_TAB", "SPELLS_CHANGED", "TRAINER_UPDATE", "TRAINER_CLOSED", "MODIFIER_STATE_CHANGED" }) do
  if ns.listen then ns.listen(f, e) else pcall(f.RegisterEvent, f, e) end
end
f:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" or event == "ADDON_LOADED" then if ns.safe then ns.safe(hookBook) else pcall(hookBook) end return end
  if event == "MODIFIER_STATE_CHANGED" then
    local owner = GameTooltip and GameTooltip.IsShown and GameTooltip:IsShown() and GameTooltip.GetOwner and GameTooltip:GetOwner()
    if owner and type(owner.item) == "table" and owner.item.id then hideTip(); showTip(owner) end
    return
  end
  if ns.safe then ns.safe(refresh) else pcall(refresh) end
end)
