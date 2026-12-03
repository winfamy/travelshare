-- TravelShare: what a summoner charges and whispers when answering a summon request.
--
-- Prices are set per zone (the zone you're standing in when you summon), with an optional
-- price for every other zone. The whisper is a template: {cost} is your price for the zone
-- you're in, {zone} that zone's name.

local _, ns = ...

local Offer = {}
ns.Offer = Offer

Offer.DEFAULT_WHISPER = "Hi! I can summon you to {zone} for {cost}. Sending you an invite now."
Offer.MAX_WHISPER = 200
Offer.NO_PRICE = "tips"        -- {cost} when no price is set for the zone
Offer.UNKNOWN_ZONE = "my location"
local MAX_GOLD = 1000

local function S() return ns.db.settings end

-------------------------------------------------------------------------------
-- Gold amounts
-------------------------------------------------------------------------------

-- Parse what a player typed as a price. Returns ok, copper: ok is false for text that isn't a
-- price; copper is nil for blank (no price). A bare number is gold ("5", "2.5"); "1g50s",
-- "50s" and "free" work too.
function Offer.ParseGold(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$"):lower()
    if text == "" then return true, nil end
    if text == "free" then return true, 0 end
    local n = tonumber(text)
    if n then
        if n < 0 or n > MAX_GOLD or n ~= n then return false end
        return true, math.floor(n * 10000 + 0.5)
    end
    local copper = ns.Parser.ParsePrice(text)
    if copper then return true, copper end
    return false
end

-- 50000 -> "5g", 15000 -> "1g50s", 0 -> "free".
function Offer.FormatGold(copper)
    if not copper then return "" end
    return (ns.Parser.FormatCopper(copper):gsub(" ", ""))
end

-------------------------------------------------------------------------------
-- Prices per zone
-------------------------------------------------------------------------------

-- Your price in `zone` (copper or nil) and where it came from: "zone", "default" or nil.
function Offer.PriceFor(zone)
    local s = S()
    local p = zone and s.summonPrices[zone]
    if p then return p, "zone" end
    if s.summonPriceDefault then return s.summonPriceDefault, "default" end
    return nil, nil
end

-- Set (copper) or clear (nil) the price for `zone`; zone nil = every other zone.
function Offer.SetPrice(zone, copper)
    local s = S()
    if zone then s.summonPrices[zone] = copper else s.summonPriceDefault = copper end
    ns.Fire("OFFER_CHANGED")
end

-- Zones with their own price, sorted by name: { { zone, copper }, ... }
function Offer.ZonePrices()
    local out = {}
    for zone, copper in pairs(S().summonPrices) do out[#out + 1] = { zone = zone, copper = copper } end
    table.sort(out, function(a, b) return a.zone < b.zone end)
    return out
end

function Offer.CostText(zone)
    local p = Offer.PriceFor(zone)
    if p then return Offer.FormatGold(p) end
    return Offer.NO_PRICE
end

-------------------------------------------------------------------------------
-- Whisper
-------------------------------------------------------------------------------

-- Chat rejects stray "|" (escape codes) and line breaks; keep the template sendable.
function Offer.CleanTemplate(text)
    text = tostring(text or ""):gsub("[\r\n\t]", " "):gsub("|", ""):match("^%s*(.-)%s*$")
    if #text > Offer.MAX_WHISPER then text = text:sub(1, Offer.MAX_WHISPER) end
    return text
end

function Offer.Template()
    local t = S().summonWhisper
    if type(t) ~= "string" or t == "" then return Offer.DEFAULT_WHISPER end
    return t
end

-- Save a new template; blank (or the default text) goes back to the default.
function Offer.SetTemplate(text)
    text = Offer.CleanTemplate(text)
    S().summonWhisper = (text ~= "" and text ~= Offer.DEFAULT_WHISPER) and text or nil
    ns.Fire("OFFER_CHANGED")
end

-- Fill in {cost} and {zone} (any case). Other {words} are left as typed.
function Offer.Fill(template, zone)
    local vals = { cost = Offer.CostText(zone), zone = zone or Offer.UNKNOWN_ZONE }
    local text = template:gsub("{(%a+)}", function(k)
        return vals[k:lower()]
    end)
    if #text > 255 then text = text:sub(1, 255) end
    return text
end

-- The whisper for the zone you're standing in.
function Offer.Text()
    local zone = ns.Requests.PlayerZone()
    return Offer.Fill(Offer.Template(), zone)
end

-------------------------------------------------------------------------------
-- Actions (run from clicks, which count as hardware events)
-------------------------------------------------------------------------------

function Offer.Invite(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then
        InviteUnit(name)
    end
end

function Offer.Whisper(name)
    ns.SendChat(Offer.Text(), "WHISPER", nil, name)
end

function Offer.WhisperAndInvite(name)
    Offer.Whisper(name)
    Offer.Invite(name)
end
