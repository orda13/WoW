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
  v.offset = math.max(0, math.min(v.offset or 0, #items - #v.rows))
  for i, b in ipairs(v.rows) do
    local it = items[i + v.offset]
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
local function book() return rawget(_G, "SpellBookFrame") or rawget(_G, "PlayerSpellsFrame") end
local function skillTabs()
  local list = {}
  for i = 1, 12 do local t = rawget(_G, "SpellBookSkillLineTab" .. i); if t and t.IsShown and t:IsShown() then list[#list + 1] = t end end
  return list
end
local function setTab(on)
  tabOn = on and true or false
  if tab and tab.SetChecked then tab:SetChecked(tabOn) end
  if not page then return end
  if tabOn then data = lists(); page:Show(); views.book.offset = 0; fillView(views.book) else page:Hide() end
end
local hookedTabs = {}
local function buildTab()
  local b = book(); if not b then return false end
  local tabs = skillTabs()
  if not tab then
    local ok, t = pcall(CreateFrame, "CheckButton", "LevelingLedgerTrainingTab", b, "SpellBookSkillLineTabTemplate")
    if not ok or not t then t = CreateFrame("CheckButton", "LevelingLedgerTrainingTab", b) end
    tab = t
    if not (tab.GetNormalTexture and tab:GetNormalTexture()) then
      tab:SetSize(32, 32)
      tab:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
      tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    end
    tab:SetNormalTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    tab.count = tab:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    tab.count:SetPoint("BOTTOMRIGHT", -2, 2)
    tab:SetScript("OnClick", function() setTab(not tabOn) end)
    tab:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("What's Training?")
      local n = data and #data.now.rows or 0
      GameTooltip:AddLine(n > 0 and (n .. " to train now" .. (data.now.total > 0 and (", " .. coins(data.now.total)) or "")) or "Nothing to train right now", 1, 1, 1)
      GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    -- the page: parchment over the spell pages
    page = CreateFrame("Frame", "LevelingLedgerTrainingPage", b)
    page:SetFrameLevel((b:GetFrameLevel() or 1) + 20)
    page:EnableMouse(true)
    local icons = rawget(_G, "SpellBookSpellIconsFrame")
    if icons then page:SetPoint("TOPLEFT", icons, "TOPLEFT", 0, 0); page:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -14, 14)
    else page:SetPoint("TOPLEFT", b, "TOPLEFT", 16, -76); page:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -16, 16) end
    local bg = page:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if not (bg.SetAtlas and pcall(bg.SetAtlas, bg, "QuestBG-Parchment") and bg:GetAtlas()) then
      bg:SetTexture("Interface\\QuestFrame\\QuestBG"); if not bg:GetTexture() then bg:SetColorTexture(0.84, 0.76, 0.6, 1) end
    end
    -- the page may not have its size yet: the spellbook's usual page area otherwise
    local pw, ph = page:GetWidth() or 0, page:GetHeight() or 0
    if pw < 200 then pw = 320 end
    if ph < 200 then ph = 440 end
    local w, rowsN = math.floor(pw - 28), math.max(10, math.floor((ph - 84) / ROW_H))
    buildView("book", page, "book", rowsN, w)
    page:Hide()
    page:SetScript("OnSizeChanged", function() end)
  end
  -- after the spellbook's last tab, the way they run (down the side or along the top)
  tab:ClearAllPoints()
  local last, prev = tabs[#tabs], tabs[#tabs - 1]
  if last then
    local horizontal = false
    if prev and last.GetLeft and prev.GetLeft and last:GetLeft() and prev:GetLeft() then horizontal = math.abs(last:GetLeft() - prev:GetLeft()) > math.abs((last:GetTop() or 0) - (prev:GetTop() or 0)) end
    if horizontal then tab:SetPoint("LEFT", last, "RIGHT", 8, 0) else tab:SetPoint("TOP", last, "BOTTOM", 0, -17) end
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
  if not buildTab() then return end
  setTab(tabOn) -- reopen on our tab if it was the one chosen
  updateBadges()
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
