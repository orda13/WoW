-- Your auction sales, from the auction house's mail: each "Auction successful" (with its invoice: what it sold for,
-- the auction house's cut, the deposit returned) and each "Auction expired", noted once when you open your mailbox.
-- Kept per character in chars[...].sales = { { k = "s" (sold) or "x" (expired), n = item name, q = how many,
-- p = sale price, cut = the auction house's cut, dep = deposit, at = when it arrived, key = to note it only once } }.
-- The page's Market section totals them: what sold, what keeps coming back, what you really made.
local ADDON, ns = ...
local MAX = 1500

-- the game's own mail subjects ("Auction successful: %s"), as patterns
local function pattern(fmt, fallback)
  fmt = type(fmt) == "string" and fmt or fallback
  return "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
end
local SOLD = pattern(rawget(_G, "AUCTION_SOLD_MAIL_SUBJECT"), "Auction successful: %s")
local EXPIRED = pattern(rawget(_G, "AUCTION_EXPIRED_MAIL_SUBJECT"), "Auction expired: %s")

local function readInbox()
  if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
  local c = ns.char and ns.char(); if not c then return end
  c.sales = c.sales or {}
  local known = {}
  for _, e in ipairs(c.sales) do if e.key then known[e.key] = true end end
  local now, added = time(), 0
  for i = 1, (select(1, GetInboxNumItems()) or 0) do
    local ok, _, _, sender, subject, money, _, daysLeft = pcall(GetInboxHeaderInfo, i)
    if ok and type(subject) == "string" then
      local soldItem, gone = subject:match(SOLD), subject:match(EXPIRED)
      if soldItem or gone then
        -- when it arrived: auction mail keeps 30 days; to the 10 minutes, so the same letter is noted once
        local at = math.floor((now - (30 - (tonumber(daysLeft) or 30)) * 86400) / 600) * 600
        local key = (soldItem and "s" or "x") .. "|" .. (soldItem or gone) .. "|" .. (tonumber(money) or 0) .. "|" .. at
        local near = known[key] or known[key:gsub("|%d+$", "|" .. (at - 600))] or known[key:gsub("|%d+$", "|" .. (at + 600))]
        if not near then
          local e = { k = soldItem and "s" or "x", n = soldItem or gone, at = at, key = key }
          if soldItem and GetInboxInvoiceInfo then
            local ok2, kind, itemName, _, bid, buyout, deposit, cut, _, _, count = pcall(GetInboxInvoiceInfo, i)
            if ok2 and kind == "seller" then
              e.n = itemName or e.n
              e.p = tonumber(buyout) and tonumber(buyout) > 0 and tonumber(buyout) or tonumber(bid) or 0
              e.dep, e.cut, e.q = tonumber(deposit) or 0, tonumber(cut) or 0, tonumber(count) or nil
            end
            if not e.p then e.p = (tonumber(money) or 0) end
          elseif gone and GetInboxItem then
            local ok2, _, _, _, count = pcall(GetInboxItem, i, 1)
            if ok2 then e.q = tonumber(count) end
          end
          c.sales[#c.sales + 1] = e; known[key] = true; added = added + 1
        end
      end
    end
  end
  while #c.sales > MAX do table.remove(c.sales, 1) end
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "MAIL_INBOX_UPDATE", "MAIL_SHOW" }) do
  if ns.listen then ns.listen(f, e) else pcall(f.RegisterEvent, f, e) end
end
f:SetScript("OnEvent", function() if ns.safe then ns.safe(readInbox) else pcall(readInbox) end end)
ns.readSalesMail = readInbox
