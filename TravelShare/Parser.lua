-- TravelShare: chat message parser.
-- Pure Lua (5.1 compatible, no WoW API) so it can be unit tested outside the client.

local _, ns = ...
if type(ns) ~= "table" then ns = {} end

local P = {}
ns.Parser = P

local find, lower, gsub, format = string.find, string.lower, string.gsub, string.format

-------------------------------------------------------------------------------
-- Destinations (see Locations.lua)
-------------------------------------------------------------------------------

local function Loc() return ns.Locations end

P.ALL_CITIES_WORDS = {
    "all cities", "all city", "all capitals", "any city", "any cities", "every city", "all major cities",
    "all 3", "all three", "all 3 cities",
}

-------------------------------------------------------------------------------
-- Keyword tables (matched against normalized " word word " strings)
-------------------------------------------------------------------------------

local PORTAL_WORDS = {
    " portals? ", " ports? ", " porting ", " teleports? ", " portal's ", " port's ", " porter ", " portz ",
}
local SUMMON_WORDS = {
    " summons? ", " summoning ", " summonin ", " summonings ", " summon's ", " summonz ",
    " summs? ", " summz ", " summ's ", " summing ", " summin ", " summ'ing ", " summns? ",
    " summies ", " summie ", " summys? ", " summo ", " summos ",
    " sums? ", " sumz ", " sum's ", " suming ", " sumin ", " sumns? ",
    " sumons? ", " sumonz ", " sumoning ", " sumsies ", " sumsie ", " sumies ", " sumie ",
}
-- Words that make it clearly a sell offer.
local STRONG_SELL = {
    " wts ", " selling ", " sell ", " offering ", " lf customers? ", " lf clients? ", " lf buyers? ",
    " looking for customers? ",
}
-- Words that suggest an offer when the class is unknown.
local WEAK_SELL = {
    " tips? ", " free ", " cheap ", " pst ", " w me ", " whisper ", " wisp ", " msg ", " pm me ", " inv ",
    " available ", " avail ", " open ", " anyone need ", " any1 need ", " who needs? ",
    " each ", " ea ", " per ",
}
-- Words that make it clearly a buy request.
local STRONG_BUY = {
    " wtb ", " lf ", " lfm ", " lf1m ", " lf2m ", " looking for ", " buying ", " can someone ", " can anyone ",
    " can any1 ", " any mage ", " any mages ", " any lock ", " any locks ", " any warlock ", " any warlocks ",
    " need a mage ", " need mage ", " need lock ", " need a lock ", " need warlock ", " need a warlock ",
    " will pay ", " paying ", " pls port ", " plz port ", " pls summon ", " plz summon ",
}
-- Asking whether anyone sells: "anyone selling summon to winterspring?", "who's porting?",
-- "any locks online?". These contain sell words but are buyers' questions.
local ASK_SELLER = {
    -- "anyone selling / summoning / porting / doing / offering / got / have"
    " any ?one selling ", " any1 selling ", " anybody selling ", " some ?one selling ", " somebody selling ",
    " any ?one sell ", " any1 sell ", " anybody sell ", " any ?one sells ",
    " any ?one summoning ", " any1 summoning ", " anybody summoning ", " some ?one summoning ",
    " any ?one porting ", " any1 porting ", " anybody porting ", " some ?one porting ",
    " any ?one doing ", " any1 doing ", " anybody doing ",
    " any ?one offering ", " any1 offering ", " anybody offering ",
    " any ?one got ", " any1 got ", " anybody got ", " any ?one have ", " any1 have ", " anybody have ",
    " any ?one has ", " anybody has ",
    -- "any locks selling / online / around", "any mages porting"
    " any w?a?r?locks? selling ", " any w?a?r?locks? summoning ", " any w?a?r?locks? online ",
    " any w?a?r?locks? on ", " any w?a?r?locks? around ", " any w?a?r?locks? up ", " any w?a?r?locks? here ",
    " any mages? selling ", " any mages? porting ", " any mages? online ", " any mages? on ",
    " any mages? around ", " any mages? up ", " any mages? here ",
    -- "who's selling", "is there anyone", "where can i get"
    " who is selling ", " who's selling ", " whos selling ", " who sells ", " who selling ",
    " who is summoning ", " who's summoning ", " whos summoning ", " who is porting ", " who's porting ",
    " whos porting ", " who does summons? ", " who does ports? ", " who does portals? ",
    " is there any ?one ", " is there anybody ", " is there a w?a?r?lock ", " is there a mage ",
    " are there any ", " is any ?one ", " is anybody ", " does any ?one ", " does anybody ", " do any ",
    " u selling ", " you selling ", " are you selling ", " r u selling ", " ru selling ",
    " where can i get ", " where can i buy ", " where do i get ", " how do i get ",
    " how much for ", " how much is ", " how much are ", " how much do ",
}
-- Sellers' phrasing that also contains request words ("anyone need a summon?").
local OFFER_PHRASES = {
    " anyone need ", " any1 need ", " anybody need ", " who needs? ", " need a summon pst ", " need summons? pst ",
    " if you need ", " if anyone needs? ", " u need ", " you need ", " any ?one wants? ", " anybody wants? ",
    " does any ?one need ", " does anybody need ", " is any ?one needing ", " who wants? ",
}
local CLOSE_WORDS = {
    " done ", " closing ", " closed ", " no more ", " logging off ", " logging out ", " out of runes ",
    " oom ", " stopped ", " stopping ", " shop closed ",
}

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

local function stripLinks(text)
    -- Remove color codes, hyperlinks and raid icons; keep link display text.
    text = gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = gsub(text, "|r", "")
    text = gsub(text, "|H.-|h(.-)|h", "%1")
    text = gsub(text, "|T.-|t", " ")
    text = gsub(text, "{.-}", " ")
    return text
end

-- Returns (normalizedLower, normalizedCaseKept). Punctuation becomes spaces,
-- apostrophes are kept, runs of spaces collapse, and the result is padded so
-- " word " patterns work at the edges.
local function normalize(text)
    local n = gsub(text, "[^%w']", " ")
    n = gsub(n, "%s+", " ")
    n = " " .. n .. " "
    return lower(n), n
end
P.normalize = normalize

local function anyPattern(s, list)
    for i = 1, #list do
        if find(s, list[i]) then return list[i] end
    end
end

local function anyPlain(s, list)
    for i = 1, #list do
        if find(s, " " .. list[i] .. " ", 1, true) then return list[i] end
    end
end

-- Arrows between places: "UC <-> Org" / "UC <> Org" (both ways) list both as destinations;
-- "UC -> Org" / "UC > Org" / "UC => Org" read as "UC to Org". "@ Org" reads as "at Org".
local function arrows(text)
    text = gsub(text, "@", " at ")
    text = gsub(text, "<+[%-=]*>+", " and ")
    return (gsub(text, "[%-=]*>+", " to "))
end

-- A buyer's question about who sells (and not a seller's "anyone need one?").
local function asksForSeller(norm)
    return anyPattern(norm, ASK_SELLER) ~= nil and anyPattern(norm, OFFER_PHRASES) == nil
end
function P.AsksForSeller(text)
    if type(text) ~= "string" then return false end
    return asksForSeller((normalize(stripLinks(text))))
end


-------------------------------------------------------------------------------
-- Price parsing
-------------------------------------------------------------------------------

local MAX_COPPER = 1000 * 10000 -- ignore anything over 1000g as noise

-- Returns copper (number or nil), priceText (string or nil).
-- "free" -> 0, "tips" -> nil,"tips". Multiple prices -> the lowest ("from" price).
function P.ParsePrice(text)
    local l = lower(text)
    local prices = {}
    local pendingGold, lastEnd
    local pos = 1
    while true do
        local s, e, num, unit = find(l, "(%d+%.?%d*)%s?(%a+)", pos)
        if not s then break end
        local prev = s > 1 and l:sub(s - 1, s - 1) or " "
        local n = tonumber(num)
        local glued = pendingGold and lastEnd == s - 1 -- "1g50s": silver directly after gold
        if (prev:find("[%a%d]") and not glued) or not n then
            -- part of a word like "aq40" or "lf1m": ignore
        elseif unit == "g" or unit == "gold" or unit == "gp" or unit == "gs" then
            if pendingGold then prices[#prices + 1] = pendingGold end
            pendingGold = n * 10000
        elseif unit == "s" or unit == "silver" or unit == "sil" or unit == "silv" then
            if pendingGold and lastEnd and s - lastEnd <= 2 then
                prices[#prices + 1] = pendingGold + n * 100
            else
                if pendingGold then prices[#prices + 1] = pendingGold end
                prices[#prices + 1] = n * 100
            end
            pendingGold = nil
        elseif unit == "c" or unit == "copper" then
            if pendingGold then prices[#prices + 1] = pendingGold end
            pendingGold = nil
            prices[#prices + 1] = n
        else
            if pendingGold then prices[#prices + 1] = pendingGold end
            pendingGold = nil
        end
        lastEnd = e
        pos = e + 1
    end
    if pendingGold then prices[#prices + 1] = pendingGold end

    local best
    for _, c in ipairs(prices) do
        c = math.floor(c + 0.5)
        if c >= 0 and c <= MAX_COPPER and (not best or c < best) then best = c end
    end
    if best then return best, P.FormatCopper(best) end

    local norm = normalize(l)
    if find(norm, " free ", 1, true) then return 0, "free" end
    if find(norm, " tips? ") or find(norm, " tip's ") or find(norm, " donations? ") then return nil, "tips" end
    return nil, nil
end

function P.FormatCopper(c)
    if not c then return "" end
    if c == 0 then return "free" end
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local cp = c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if cp > 0 then parts[#parts + 1] = cp .. "c" end
    return table.concat(parts, " ")
end

-------------------------------------------------------------------------------
-- Main entry point
-------------------------------------------------------------------------------

-- Parse a chat line.
--   text:  raw chat message
--   class: english class token of the sender ("MAGE", "WARLOCK", ...) or nil if unknown
--   requireClass: if true and class is known, portals must come from mages and summons from warlocks
-- Returns nil if the message isn't a portal/summon offer, otherwise a table:
--   { kind = "portal"|"summon", dests = {codes}, from = {codes}|nil (portals: "from UC"),
--     price = copper|nil, priceText = string|nil }
-- or { closed = true, kind = "portal"|"summon"|nil } when the seller announces they're done.
function P.Parse(text, class, requireClass)
    if type(text) ~= "string" or text == "" then return nil end
    local clean = stripLinks(text)
    local norm, normCase = normalize(arrows(clean)) -- "UC -> Org", "UC <-> Org"

    local hasPortal = anyPattern(norm, PORTAL_WORDS) ~= nil
    local hasSummon = anyPattern(norm, SUMMON_WORDS) ~= nil
    if not hasPortal and not hasSummon then return nil end

    -- Pick the kind.
    local kind
    if hasPortal and hasSummon then
        if class == "MAGE" then kind = "portal"
        elseif class == "WARLOCK" then kind = "summon"
        else
            local ids, origins = Loc().Match(norm, normCase, true)
            kind = (#ids + #origins > 0) and "portal" or "summon"
        end
    else
        kind = hasPortal and "portal" or "summon"
    end

    -- Class gate.
    if requireClass and class then
        if kind == "portal" and class ~= "MAGE" then return nil end
        if kind == "summon" and class ~= "WARLOCK" then return nil end
    end

    local strongSell = anyPattern(norm, STRONG_SELL) ~= nil
    local weakSell = anyPattern(norm, WEAK_SELL) ~= nil
    local strongBuy = anyPattern(norm, STRONG_BUY) ~= nil
    local closing = anyPattern(norm, CLOSE_WORDS) ~= nil

    local dests, from
    if kind == "portal" then
        local ids, origins = Loc().Match(norm, normCase, true)
        -- "port to Org from UC": the mage says where they're porting from.
        if origins and #origins > 0 then from = origins end
        if anyPlain(norm, P.ALL_CITIES_WORDS) then
            dests = { "ALL" }
        else
            dests = ids
        end
    else
        dests = Loc().Match(norm, normCase, false)
    end

    -- "Done porting for tonight" / "closing shop": only when it doesn't also read like an offer.
    if closing and not strongSell and not weakSell and #dests == 0 then
        return { closed = true, kind = kind }
    end

    if strongBuy and not strongSell then return nil end
    -- "anyone selling summon to winterspring?": a buyer asking, despite the sell word.
    if asksForSeller(norm) then return nil end

    local classMatches = (kind == "portal" and class == "MAGE") or (kind == "summon" and class == "WARLOCK")
    if not classMatches and not strongSell and not weakSell then
        -- Unknown class (or class gating off) and nothing that reads like an offer.
        return nil
    end

    local price, priceText = P.ParsePrice(clean)

    return { kind = kind, dests = dests, from = from, price = price, priceText = priceText }
end

-------------------------------------------------------------------------------
-- Summon requests ("WTB summon to BRD", "LF lock for a summon to Kargath")
-------------------------------------------------------------------------------

-- Asking for a warlock rather than for "a summon".
local LOCK_WORDS = { " locks? ", " warlocks? ", " summoners? " }
-- Ways people ask, on top of STRONG_BUY.
local REQUEST_WORDS = {
    " need ", " needs ", " needing ", " pls ", " plz ", " please ", " anyone ", " any1 ", " anybody ",
    " who can ", " can i get ", " can i have ", " could someone ", " could anyone ", " looking ",
}
-- A warlock recruiting helpers for a summon is not a request for one.
local HELPER_WORDS = { " clickers? ", " click ", " clicking ", " help summon ", " help with summons? ", " 2 clicks? " }
-- The asker got sorted out.
local DONE_WORDS = {
    " nvm ", " nevermind ", " never mind ", " got one ", " got a summon ", " got summon ", " got summoned ",
    " got it ", " found one ", " found a lock ", " no longer need ", " dont need ", " don't need ", " all good ",
}

-- Parse a request for a summon. Returns nil, or { dests = {codes}, price, priceText },
-- or { done = true } when someone says they no longer need one.
--   text:  raw chat message
--   class: english class token of the sender, or nil if unknown
function P.ParseRequest(text, class)
    if type(text) ~= "string" or text == "" then return nil end
    local clean = stripLinks(text)
    local norm, normCase = normalize(arrows(clean))

    local hasSummon = anyPattern(norm, SUMMON_WORDS) ~= nil
    local hasLock = anyPattern(norm, LOCK_WORDS) ~= nil
    if anyPattern(norm, DONE_WORDS) and not anyPattern(norm, STRONG_BUY) then
        return { done = true }
    end
    if not hasSummon and not hasLock then return nil end
    if class == "WARLOCK" then return nil end -- warlocks sell summons; they don't ask for them
    local askingSeller = asksForSeller(norm)
    if not askingSeller and (anyPattern(norm, STRONG_SELL) or anyPattern(norm, OFFER_PHRASES)) then
        return nil
    end
    if anyPattern(norm, HELPER_WORDS) then return nil end
    local asks = askingSeller or anyPattern(norm, STRONG_BUY) or anyPattern(norm, REQUEST_WORDS)
        or find(clean, "?", 1, true)
    if not asks then return nil end

    local dests = Loc().Match(norm, normCase, false)
    local price, priceText = P.ParsePrice(clean)
    return { dests = dests, price = price, priceText = priceText }
end

-- Human readable destination list. Unknown ids (e.g. from a newer guildmate) show as-is.
function P.DestNames(kind, dests, short)
    if not dests or #dests == 0 then return "?" end
    local out = {}
    for i, code in ipairs(dests) do
        if code == "ALL" then
            out[i] = short and "all cities" or "All cities"
        else
            local loc = Loc().byId[code]
            out[i] = loc and (short and loc.short or loc.name) or code
        end
    end
    return table.concat(out, ", ")
end

return P
