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
local function fillView(v)
  if not v or not v.frame or not data then return end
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
end
-- the look of one of the spellbook's tabs on ours: every texture but its icon, same file or atlas, size and place
local function copyTabLook(src, dst)
  if not (src and src.GetRegions) then return false end
  dst:SetSize(src:GetWidth() or 36, src:GetHeight() or 36)
  local icon
  for _, c in ipairs({ rawget(src, "Icon"), rawget(src, "icon"), src.GetNormalTexture and src:GetNormalTexture() or nil }) do if type(c) == "table" then icon = c; break end end
  -- else the icon is the texture that's a spell icon (a file id or an Interface\Icons path, no atlas)
  if not icon then
    for _, r in ipairs({ src:GetRegions() }) do
      if r.IsObjectType and r:IsObjectType("Texture") and not (r.GetAtlas and r:GetAtlas()) then
        local tex = r:GetTexture()
        if type(tex) == "number" or (type(tex) == "string" and tex:lower():find("icons", 1, true)) then icon = r; break end
      end
    end
  end
  local function offset(r)
    return (r:GetLeft() or 0) + (r:GetWidth() or 0) / 2 - ((src:GetLeft() or 0) + (src:GetWidth() or 0) / 2), (r:GetTop() or 0) - (r:GetHeight() or 0) / 2 - ((src:GetTop() or 0) - (src:GetHeight() or 0) / 2)
  end
  local copied = 0
  for _, r in ipairs({ src:GetRegions() }) do
    if r ~= icon and r.IsObjectType and r:IsObjectType("Texture") and r:IsShown() then
      local layer, sub = r:GetDrawLayer()
      local t = dst:CreateTexture(nil, layer or "OVERLAY", nil, sub)
      local atlas = r.GetAtlas and r:GetAtlas()
      if atlas then t:SetAtlas(atlas) else local tex = r:GetTexture(); if tex then t:SetTexture(tex); t:SetTexCoord(r:GetTexCoord()) end end
      t:SetSize(r:GetWidth() or 0, r:GetHeight() or 0)
      local cx, cy = offset(r)
      t:SetPoint("CENTER", dst, "CENTER", cx, cy)
      if r.GetBlendMode then t:SetBlendMode(r:GetBlendMode()) end
      copied = copied + 1
    end
  end
  -- the icon, inset as theirs is
  local ic = rawget(dst, "icon") or dst:CreateTexture(nil, "ARTWORK")
  ic:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark"); ic:ClearAllPoints()
  if icon and (icon:GetWidth() or 0) > 0 then
    ic:SetSize(icon:GetWidth(), icon:GetHeight()); ic:SetPoint("CENTER", dst, "CENTER", offset(icon))
    if icon.GetTexCoord then ic:SetTexCoord(icon:GetTexCoord()) end
    if icon.GetDrawLayer then local l, sl = icon:GetDrawLayer(); if l then ic:SetDrawLayer(l, sl) end end
  else ic:SetPoint("TOPLEFT", 3, -3); ic:SetPoint("BOTTOMRIGHT", -3, 3) end
  dst.icon = ic
  return copied > 0
end
local function setTab(on)
  tabOn = on and true or false
  if tab and tab.SetChecked then tab:SetChecked(tabOn) end
  if tab and tab.glow then if tabOn then tab.glow:Show() else tab.glow:Hide() end end
  if not page then return end
  if tabOn then data = lists(); page:Show(); views.book.offset = 0; fillView(views.book) else page:Hide() end
end
local hookedTabs, tabStyled = {}, false
local function placePage(b, tabs)
  page:ClearAllPoints()
  local area = contentArea(b, tabs)
  local icons = rawget(_G, "SpellBookSpellIconsFrame")
  if area then page:SetPoint("TOPLEFT", area, "TOPLEFT", 6, -6); page:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -6, 6)
  elseif icons then page:SetPoint("TOPLEFT", icons, "TOPLEFT", 0, 0); page:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -14, 14)
  else page:SetPoint("TOPLEFT", b, "TOPLEFT", 16, -86); page:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -16, 16) end
  -- the spellbook's own parchment, when its page area has one
  if area and area.GetRegions and not page.bgCopied then
    local big, size = nil, 0
    local regs = { area:GetRegions() }
    if area ~= b and b.GetRegions then for _, r in ipairs({ b:GetRegions() }) do regs[#regs + 1] = r end end
    for _, r in ipairs(regs) do
      if r.IsObjectType and r:IsObjectType("Texture") and r:IsShown() then local a2 = (r:GetWidth() or 0) * (r:GetHeight() or 0); if a2 > size then big, size = r, a2 end end
    end
    if big then
      local atlas = big.GetAtlas and big:GetAtlas()
      if atlas then page.bg:SetAtlas(atlas); page.bgCopied = true
      elseif big:GetTexture() then page.bg:SetTexture(big:GetTexture()); page.bg:SetTexCoord(big:GetTexCoord()); page.bgCopied = true end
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
    buildView("book", page, "book", 30, 320)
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
