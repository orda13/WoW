-- Water breaks: every so often (an hour by default) a reminder to drink some water and /reload,
-- which also saves the ledger so the app gets your progress. Never during a fight.
--   /ledger water          when the next one is
--   /ledger water 45       every 45 minutes (10 to 240)
--   /ledger water off      no reminders (/ledger water on brings them back); also the window's "Turn off"
--                          button, and Options > AddOns > Leveling Ledger (on/off, how often, how long Later waits)
--   /ledger water snooze 10  "Later" waits 10 minutes (1 to 120; 15 by default). The window's 5, 10, 15, 30
--                          and 60 buttons snooze for that long and remember it as the new "Later".
local ADDON, ns = ...
local TAG = "|cffd9aa5aLeveling Ledger|r: "
local SNOOZE = 15            -- "Later" asks again in this many minutes, unless you picked another (B.snooze)
local CHOICES = { 5, 10, 15, 30, 60 }
local AWAY = 10 * 60         -- logged out this long counts as a break already
local B                      -- LevelingLedgerDB.breaks: { every = minutes or 0, snooze = minutes, next, since (this stretch began), shownAt, alive }
local pending = false        -- due, waiting for the fight to end

local function now() return time() end
local function every() return (B and B.every or 60) * 60 end
local function snooze() local m = tonumber(B and B.snooze) or SNOOZE; return math.floor(math.max(1, math.min(120, m))) end
local function due() return B and B.every ~= 0 and B.next and now() >= B.next end
local optRefresh             -- set once the Options page exists: brings it up to date
local function setOn(on)
  if not B then return end
  if on then if B.every == 0 then B.every = 60 end; B.next = now() + every(); print(TAG .. "water breaks every " .. (B.every) .. " minutes.")
  else B.every = 0; print(TAG .. "water break reminders are off. Turn them back on in Options > AddOns > Leveling Ledger, or /ledger water on.") end
  if optRefresh then pcall(optRefresh) end
end
local function mins(s)
  s = math.max(0, math.floor(s / 60 + 0.5))
  local h, m = math.floor(s / 60), s % 60
  local hp = h == 1 and "1 hour" or h .. " hours"
  local mp = m == 1 and "1 minute" or m .. " minutes"
  if h == 0 then return mp elseif m == 0 then return hp else return hp .. " " .. mp end
end

-- Its own small window, not Blizzard's StaticPopup: adding to StaticPopupDialogs taints Blizzard's popups
-- (release spirit, delete item, ...) and gets the add-on blamed for blocked actions.
local win
-- (the window holds a secure button, so it can't hide during a fight: that waits for the fight to end)
local hideAfterFight = false
local function showSnooze()
  if not win then return end
  local cur = snooze()
  win.later:SetText("Later (" .. cur .. " min)")
  for _, b in ipairs(win.picks) do
    local on = b.minutes == cur
    local fs = b.GetFontString and b:GetFontString()
    if fs and fs.SetTextColor then fs:SetTextColor(on and 1 or 0.8, on and 0.82 or 0.8, on and 0 or 0.8) end
    if b.LockHighlight then if on then b:LockHighlight() else b:UnlockHighlight() end end
  end
end
-- minutes: a length picked in the window, which also becomes the new "Later"
local function later(minutes)
  if B and type(minutes) == "number" then B.snooze = minutes end
  if B then B.next = now() + snooze() * 60 end
  if B and type(minutes) == "number" then print(TAG .. "next water break in " .. mins(snooze() * 60) .. ". \"Later\" now waits " .. mins(snooze() * 60) .. ".") end
  if not win then return end
  if InCombatLockdown and InCombatLockdown() then hideAfterFight = true else win:Hide() end
end
local function build()
  if win then return win end
  win = CreateFrame("Frame", "LevelingLedgerWater", UIParent, ns.BACKDROP_TEMPLATE)
  if ns.styleFrame then ns.styleFrame(win, 0.95) end
  win:SetSize(340, 162); win:SetPoint("TOP", UIParent, "TOP", 0, -140)
  win:SetFrameStrata("DIALOG"); win:SetClampedToScreen(true)
  win:EnableMouse(true); win:SetMovable(true); win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
  local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); title:SetPoint("TOP", 0, -14); title:SetText("Water break!")
  win.text = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  win.text:SetPoint("TOPLEFT", 16, -40); win.text:SetPoint("TOPRIGHT", -16, -40); win.text:SetJustifyH("CENTER")
  -- a secure /reload button: the game blocks ReloadUI from add-on code
  local ok = ns.secureReload and ns.secureReload(nil, win, "UIPanelButtonTemplate") or CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  ok:SetSize(120, 22); ok:SetPoint("BOTTOMRIGHT", win, "BOTTOM", -6, 14); ok:SetText("Reload now")
  ok:SetScript("PreClick", function() if B then B.since = now() end end)
  local no = CreateFrame("Button", nil, win, "UIPanelButtonTemplate"); no:SetSize(120, 22); no:SetPoint("BOTTOMLEFT", win, "BOTTOM", 6, 14); no:SetText("Later")
  no:SetScript("OnClick", function() later() end)
  win.ok, win.later = ok, no
  -- turn the reminders off altogether (Options > AddOns > Leveling Ledger or /ledger water on brings them back)
  local off = CreateFrame("Button", nil, win, "UIPanelButtonTemplate"); off:SetSize(74, 18); off:SetPoint("TOPRIGHT", -8, -8); off:SetText("Turn off")
  off:SetScript("OnClick", function()
    setOn(false)
    if InCombatLockdown and InCombatLockdown() then hideAfterFight = true else win:Hide() end
  end)
  win.off = off
  -- how long to snooze: each button snoozes that long and becomes the new "Later"
  local lbl = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); lbl:SetText("Snooze for:")
  win.picks = {}
  local bw, gap = 40, 4
  local total = #CHOICES * bw + (#CHOICES - 1) * gap
  lbl:SetPoint("BOTTOMRIGHT", win, "BOTTOM", -total / 2 + 30, 48)
  for i, m in ipairs(CHOICES) do
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate"); b:SetSize(bw, 20)
    b:SetPoint("BOTTOMLEFT", win, "BOTTOM", -total / 2 + 36 + (i - 1) * (bw + gap), 46)
    b:SetText(m .. "m"); b.minutes = m
    b:SetScript("OnClick", function() later(m) end)
    win.picks[i] = b
  end
  win:Hide()
  return win
end

local function remind()
  pending = false
  local played = mins(now() - (B.since or now()))
  B.shownAt = now(); B.next = now() + every()  -- "Later" moves this up to the snooze length from now
  if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
  print(TAG .. "|cff66ccffwater break!|r Drink some water, then type /reload to save your ledger.")
  local w = build()
  w.text:SetText("You've been playing for " .. played .. ".\nDrink a glass of water, stretch a bit,\nand reload to save your Leveling Ledger.")
  showSnooze()
  w:Show()
end

local function check()
  if not B then return end
  B.alive = now()
  if not due() or pending then return end
  if InCombatLockdown and InCombatLockdown() or UnitAffectingCombat and UnitAffectingCombat("player") then pending = true return end
  remind()
end

local f = CreateFrame("Frame")
if ns.listen then ns.listen(f, "PLAYER_LOGIN") else pcall(f.RegisterEvent, f, "PLAYER_LOGIN") end
if ns.listen then ns.listen(f, "PLAYER_REGEN_ENABLED") else pcall(f.RegisterEvent, f, "PLAYER_REGEN_ENABLED") end
f:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    LevelingLedgerDB = LevelingLedgerDB or {}
    LevelingLedgerDB.breaks = LevelingLedgerDB.breaks or { every = 60 }
    B = LevelingLedgerDB.breaks
    -- a /reload keeps the clock running; coming back after time away, or reloading right after a reminder, starts it fresh
    if not B.alive or now() - B.alive > AWAY or not B.next then B.since = now(); B.next = now() + every()
    elseif B.shownAt and now() - B.shownAt < 5 * 60 then B.since = now(); B.next = now() + every(); B.shownAt = nil end
    B.alive = now()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if hideAfterFight and win then hideAfterFight = false; win:Hide() end
    if pending then pending = false; check() end
  end
end)
local acc = 0
f:SetScript("OnUpdate", function(_, dt) acc = acc + (dt or 0); if acc >= 15 then acc = 0; check() end end)

-- /ledger water ...
function ns.waterCommand(arg)
  if not B then print(TAG .. "not ready yet.") return end
  arg = (arg or ""):match("^%s*(.-)%s*$")
  local n = tonumber(arg)
  if arg == "off" then setOn(false)
  elseif arg == "on" then setOn(true)
  elseif arg == "now" then remind()
  elseif arg:match("^snooze") then
    local m = tonumber(arg:match("^snooze%s+(%d+)"))
    if m then B.snooze = math.floor(math.max(1, math.min(120, m))); showSnooze(); if optRefresh then pcall(optRefresh) end end
    print(TAG .. "\"Later\" waits " .. mins(snooze() * 60) .. "." .. (m and "" or " /ledger water snooze 10 changes it (1 to 120 minutes)."))
  elseif n then
    n = math.floor(math.max(10, math.min(240, n))); B.every = n; B.next = now() + every(); if optRefresh then pcall(optRefresh) end
    print(TAG .. "water breaks every " .. mins(every()) .. ".")
  elseif B.every == 0 then print(TAG .. "water break reminders are off. /ledger water on turns them back on.")
  else print(TAG .. "next water break in " .. mins((B.next or now()) - now()) .. " (every " .. mins(every()) .. "). /ledger water 45 changes it, /ledger water off stops them, /ledger water snooze 10 sets how long \"Later\" waits (now " .. mins(snooze() * 60) .. ").") end
end
ns.water = function() return B end

-- Options > AddOns > Leveling Ledger: water breaks on or off, how often, and how long "Later" waits. The add-on's own
-- frame, registered through the game's documented Settings API where the client has it (older clients:
-- InterfaceOptions_AddCategory); nothing of Blizzard's is changed.
local function numberBox(parent, label, x, y, lo, hi, get, set)
  local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); t:SetPoint("TOPLEFT", x, y); t:SetText(label)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate"); e:SetSize(44, 20); e:SetPoint("LEFT", t, "RIGHT", 10, 0)
  e:SetAutoFocus(false); e:SetNumeric(true); e:SetMaxLetters(3)
  local u = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable"); u:SetPoint("LEFT", e, "RIGHT", 6, 0); u:SetText("minutes (" .. lo .. " to " .. hi .. ")")
  local function apply()
    local n = tonumber(e:GetText())
    if n and B then set(math.floor(math.max(lo, math.min(hi, n)))) end
    e:SetText(tostring(get())); e:ClearFocus()
    if optRefresh then pcall(optRefresh) end
  end
  e:SetScript("OnEnterPressed", apply); e:SetScript("OnEditFocusLost", apply)
  e:SetScript("OnEscapePressed", function() e:SetText(tostring(get())); e:ClearFocus() end)
  return e
end
local function buildOptions()
  local p = CreateFrame("Frame"); p.name = "Leveling Ledger"
  local h = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); h:SetPoint("TOPLEFT", 16, -16); h:SetText("Leveling Ledger")
  local sub = p:CreateFontString(nil, "OVERLAY", "GameFontNormal"); sub:SetPoint("TOPLEFT", 16, -48); sub:SetText("Water breaks")
  local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate"); cb:SetPoint("TOPLEFT", 14, -68)
  -- the template's own label where the client has one (cb.Text), else ours beside it
  local cbt = rawget(cb, "Text") or rawget(cb, "text")
  if type(cbt) ~= "table" or not cbt.SetText then cbt = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); cbt:SetPoint("LEFT", cb, "RIGHT", 2, 0) end
  cbt:SetText("Remind me to drink some water and /reload (never during a fight)")
  cb:SetScript("OnClick", function(self) setOn(self:GetChecked() and true or false) end)
  local ev = numberBox(p, "Every", 20, -104, 10, 240, function() return (B and B.every ~= 0 and B.every) or 60 end,
    function(n) B.every = n; B.next = now() + every() end)
  local sn = numberBox(p, "\"Later\" waits", 20, -134, 1, 120, snooze,
    function(n) B.snooze = n; showSnooze() end)
  local note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); note:SetPoint("TOPLEFT", 20, -166); note:SetWidth(520); note:SetJustifyH("LEFT")
  note:SetText("The reminder window's 5m to 60m buttons also set how long \"Later\" waits. Chat: /ledger water on, off, 45, snooze 10.")
  optRefresh = function()
    local on = B and B.every ~= 0
    cb:SetChecked(on and true or false)
    ev:SetText(tostring((B and B.every ~= 0 and B.every) or 60)); sn:SetText(tostring(snooze()))
    for _, e in ipairs({ ev, sn }) do if e.SetEnabled then e:SetEnabled(on and true or false) end end
  end
  p:SetScript("OnShow", function() pcall(optRefresh) end)
  local S = rawget(_G, "Settings")
  if S and S.RegisterCanvasLayoutCategory and S.RegisterAddOnCategory then
    local cat = S.RegisterCanvasLayoutCategory(p, "Leveling Ledger")
    S.RegisterAddOnCategory(cat)
  elseif rawget(_G, "InterfaceOptions_AddCategory") then
    InterfaceOptions_AddCategory(p)
  end
end
local of = CreateFrame("Frame")
if ns.listen then ns.listen(of, "PLAYER_LOGIN") else pcall(of.RegisterEvent, of, "PLAYER_LOGIN") end
of:SetScript("OnEvent", function() of:UnregisterAllEvents(); local ok, err = pcall(buildOptions); if not ok and ns.debug then pcall(ns.debug, "options: " .. tostring(err)) end; if optRefresh then pcall(optRefresh) end end)
