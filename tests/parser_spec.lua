-- Plain-Lua tests for TravelShare/Parser.lua.
-- Run from the repo root with:  lua tests/parser_spec.lua
-- or, without a Lua install:    pip install lupa && python tests/run.py

local ns = {}
assert(loadfile("TravelShare/Locations.lua"))("TravelShare", ns)
assert(loadfile("TravelShare/Parser.lua"))("TravelShare", ns)
local P = ns.Parser

local pass, fail = 0, 0
local function check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. name .. (detail and (" — " .. detail) or "")) end
end

local function dests(r) return r and r.dests and table.concat(r.dests, ",") or "" end

-- Offers ---------------------------------------------------------------------
local offers = {
    -- text, class, kind, dests, price (copper | false for nil), priceText
    { "WTS portals to SW, IF, Darn 2g each, pst", "MAGE", "portal", "SW,IF,DARN", 20000 },
    { "Porting to Org / UC / TB for tips, /w me", "MAGE", "portal", "ORG,UC,TB", false, "tips" },
    { "Mage LF customers: ports to all cities 1g50s", "MAGE", "portal", "ALL", 15000 },
    { "anyone need a port to stormwind? free", "MAGE", "portal", "SW", 0, "free" },
    { "Summons to BRD and UBRS 5g, inv me", "WARLOCK", "summon", "BRD,UBRS", 50000 },
    { "WTS summons to Molten Core 3 gold", "WARLOCK", "summon", "MC", 30000 },
    { "selling sums to Winterspring / Felwood 2g", "WARLOCK", "summon", "WSPRING,FELWOOD", 20000 },
    { "WTS port to IF 80s", "MAGE", "portal", "IF", 8000 },
    -- unknown class needs sell words
    { "WTS ports Darnassus 1g", nil, "portal", "DARN", 10000 },
}
for _, t in ipairs(offers) do
    local r = P.Parse(t[1], t[2], true)
    check("offer: " .. t[1], r and not r.closed and r.kind == t[3], r and r.kind or "nil")
    if r and not r.closed then
        check("dests: " .. t[1], dests(r) == t[4], dests(r))
        local want = t[5] or nil
        check("price: " .. t[1], r.price == want, tostring(r.price))
        if t[6] then check("priceText: " .. t[1], r.priceText == t[6], tostring(r.priceText)) end
    end
end

-- Spellings of summon --------------------------------------------------------
for _, w in ipairs({ "sum", "sums", "summ", "summs", "summz", "sumz", "summing", "suming", "summin",
    "summo", "summos", "sumon", "sumons", "summns", "sumns", "summie", "summys", "sumsie", "sumies" }) do
    local r = P.Parse("WTS " .. w .. " to BRD 2g", nil, false)
    check("summon spelling: " .. w, r and r.kind == "summon" and dests(r) == "BRD", r and r.kind or "nil")
end
check("non-warlock summon counts with check off", (P.Parse("WTS summs to MC 3g", "PRIEST", false) or {}).kind == "summon")
check("non-warlock summon blocked with check on", P.Parse("WTS summs to MC 3g", "PRIEST", true) == nil)

-- Origins ("from UC") are not destinations ---------------------------------
local origins = {
    { "WTS port to Org from UC", "ORG" },
    { "WTS port from UC to Org", "ORG" },
    { "WTS port UC to Org 1g", "ORG" },
    { "WTS ports UC -> Org", "ORG" },
    { "WTS port UC>Org", "ORG" },
    { "WTS ports from UC or TB to Org", "ORG" },
    { "WTS ports UC / TB to Org", "ORG" },
    { "WTS ports to Org and TB, leaving UC", "ORG,TB" },
    { "WTS port to SW, IF, Darn", "SW,IF,DARN" },
    { "WTS port from UC", "" },
    -- A place that is both a start and a destination ("UC to Org, Org to UC") is listed as a destination.
    { "WTS ports UC to Org, Org to UC", "ORG,UC" },
    { "WTS ports UC to Org / Org to UC 1g", "ORG,UC" },
    { "WTS port Org to UC and UC to Org", "UC,ORG" },
    { "WTS ports UC 2 Org, Org 2 UC", "ORG,UC" },
    { "WTS ports UC <-> Org", "UC,ORG" },
    { "WTS ports UC <> Org", "UC,ORG" },
    { "WTS port to Org, UC to TB", "ORG,TB" },
    { "WTS ports in Org to UC, TB", "UC,TB" },
    { "WTS ports to UC and TB, in Org", "UC,TB" },
    { "WTS portals in org", "" },
    { "WTS ports to TB @ UC 1g", "TB" },
    { "WTS ports at Org bank to UC", "UC" },
    { "WTS port into Org", "ORG" },
    { "selling port to org from uc", "ORG" },
}
for _, t in ipairs(origins) do
    local r = P.Parse(t[1], "MAGE", true)
    check("origin: " .. t[1], r and r.kind == "portal" and dests(r) == t[2], r and dests(r) or "nil")
end
local fromTests = {
    { "WTS port to Org from UC", "UC" },
    { "WTS port UC to Org 1g", "UC" },
    { "WTS ports from UC or TB to Org", "UC,TB" },
    { "WTS ports to Org and TB, leaving UC", "UC" },
    { "WTS port to SW, IF, Darn", "" },
    { "WTS ports UC to Org, Org to UC", "UC,ORG" },
    { "WTS port to Org, UC to TB", "UC" },
    { "WTS ports UC <-> Org", "" },
    { "WTS ports in Org to UC, TB", "ORG" },
    { "WTS ports to UC and TB, in Org", "ORG" },
    { "WTS portals in org", "ORG" },
    { "WTS ports to TB @ UC 1g", "UC" },
}
for _, t in ipairs(fromTests) do
    local r = P.Parse(t[1], "MAGE", true)
    local got = r and table.concat(r.from or {}, ",") or "nil"
    check("from: " .. t[1], got == t[2], got)
end

-- Destinations: towns, zones, dungeons, raids (summons from warlocks) -----
local places = {
    { "WTS Kargath Summons 1g PST", "KARGATH", 10000 },
    { "WTS summons to karg 1g", "KARGATH", 10000 },
    { "Summons to Booty Bay 50s", "BOOTYBAY", 5000 },
    { "summons to BRD, LBRS and UBRS 2g", "BRD,LBRS,UBRS", 20000 },
    { "WTS summons Blackrock Depths 2g", "BRD", 20000 },          -- not also "Blackrock Mountain"
    { "WTS summs to Everlook / Winterspring 3g", "EVERLOOK,WSPRING", 30000 },
    { "summons to Gadgetzan for ZF 1g", "GADGETZAN,ZF", 10000 },
    { "WTS summons LHC / Naxx 5g", "LHC,NAXX", 50000 },
    { "summons to Light's Hope Chapel", "LHC", nil },
    { "WTS summons Cenarion Hold AQ40 3g", "CENARION,AQ40", 30000 },
    { "Selling summons to Tarren Mill and Southshore 1g", "TARRENMILL,SOUTHSHORE", 10000 },
    { "summons to un'goro crater 2g", "UNGORO", 20000 },
    { "WTS summons Grom'gol 1g", "GROMGOL", 10000 },
    { "summons Crossroads / XR 80s", "XROADS", 8000 },
    { "WTS summons to Azuregos 3g", "AZUREGOS", 30000 },
    { "summons to Dire Maul north 2g", "DM", 20000 },
    { "WTS summons to Org 1g", "ORG", 10000 },
    { "WTS summons to the Hinterlands, Aerie Peak or Revantusk 1g", "HINTER,AERIE,REVANTUSK", 10000 },
    { "WTS summons ST 1g", "ST", 10000 },
    { "wts summons to the st alley 1g", "", 10000 },             -- lowercase "st" isn't Sunken Temple
    { "WTS summons, Thorium Point / Searing Gorge, 1g", "THORIUM,SG", 10000 },
}
for _, t in ipairs(places) do
    local r = P.Parse(t[1], "WARLOCK", true)
    check("place offer: " .. t[1], r and not r.closed and r.kind == "summon", r and r.kind)
    if r and not r.closed then
        check("place dests: " .. t[1], dests(r) == t[2], dests(r))
        check("place price: " .. t[1], r.price == t[3], tostring(r.price))
    end
end
check("names", P.DestNames("summon", { "KARGATH", "BRD" }, false) == "Kargath, Blackrock Depths",
    P.DestNames("summon", { "KARGATH", "BRD" }, false))
check("unknown id shown raw", P.DestNames("summon", { "NEWPLACE" }, true) == "NEWPLACE")

-- Every location id is unique and every alias is normalized (lowercase, no punctuation but ').
do
    local seen, bad = {}, {}
    for _, loc in ipairs(ns.Locations.list) do
        if seen[loc.id] then bad[#bad + 1] = "dup " .. loc.id end
        seen[loc.id] = true
        for _, w in ipairs(loc.words) do
            if w ~= w:lower() or w:find("[^%w' ]") or w:find("  ") then bad[#bad + 1] = loc.id .. ":" .. w end
        end
    end
    check("location table clean", #bad == 0, table.concat(bad, ", "))
    -- ids from v0.1/v0.2 must still resolve (guildmates on older versions send them)
    for _, id in ipairs({ "SW","IF","DARN","ORG","TB","UC","BRM","BRD","LBRS","UBRS","MC","BWL","ONY","ZG","AQ20",
        "AQ40","NAXX","STRAT","SCHOLO","DM","MARA","ZF","ST","SM","ULDA","RFD","SFK","WC","BFD","GNOMER","WSPRING",
        "FELWOOD","SILITHUS","UNGORO","TANARIS","SG","BS","EPL","WPL","AZSHARA","FERALAS","BLASTED","HINTER",
        "BADLANDS","STV","WB" }) do
        if not ns.Locations.byId[id] then bad[#bad + 1] = "missing legacy " .. id end
    end
    check("legacy ids kept", #bad == 0, table.concat(bad, ", "))
end

-- Not offers -----------------------------------------------------------------
local notOffers = {
    { "WTB port to Darn", "WARRIOR" },
    { "LF mage port to SW will pay 1g", "ROGUE" },
    { "need port to UC", "PRIEST" },
    { "LF summon to BRD", "HUNTER" },
    { "any warlocks for a summon to MC?", "PALADIN" },
    { "WTS summons to BRD", "MAGE" },         -- class mismatch
    { "WTS portals SW", "WARLOCK" },          -- class mismatch
    { "port to darn?", nil },                 -- unknown class, no sell words
    { "LF1M BRD tank", "WARRIOR" },
    { "if anyone wants to group for strat", "MAGE" },
}
for _, t in ipairs(notOffers) do
    local r = P.Parse(t[1], t[2], true)
    check("not offer: " .. t[1], r == nil or r.closed, r and (r.kind .. " " .. dests(r)) or nil)
end

-- "IF" must be uppercase to count as Ironforge
do
    local r = P.Parse("ports to SW if you need one", "MAGE", true)
    check("lowercase 'if' ignored", r and dests(r) == "SW", dests(r))
end

-- Closing --------------------------------------------------------------------
do
    local r = P.Parse("done porting for tonight, thanks all", "MAGE", true)
    check("closed", r and r.closed and r.kind == "portal", r and tostring(r.closed))
end

-- Price parser ---------------------------------------------------------------
local prices = {
    { "1g50s", 15000 }, { "5 gold", 50000 }, { "50s each", 5000 }, { "1.5g", 15000 },
    { "2g or 1g for guildies", 10000 }, { "aq40 summons", nil }, { "lvl 60 mage", nil },
}
for _, t in ipairs(prices) do
    local c = P.ParsePrice(t[1])
    check("price " .. t[1], c == t[2], tostring(c))
end

check("format", P.FormatCopper(15000) == "1g 50s", P.FormatCopper(15000))

-- Summon requests ("WTB summon") ------------------------------------------------
local function req(t, c)
    local r = P.ParseRequest(t, c)
    if not r then return "nil" end
    if r.done then return "done" end
    return table.concat(r.dests, ",") .. "|" .. tostring(r.price)
end
local requests = {
    { "WTB summon to Kargath 1g", nil, "KARGATH|10000" },
    { "LF lock for a summon to BRD", nil, "BRD|nil" },
    { "need a summon to Booty Bay pls", nil, "BOOTYBAY|nil" },
    { "can someone summon me to ZF", nil, "ZF|nil" },
    { "WTB summons BRD 5g", "PRIEST", "BRD|50000" },
    { "summon to BRD?", nil, "BRD|nil" },
    { "any lock around for a summon to Tanaris, will tip", nil, "TANARIS|nil" },
    { "need summon", nil, "|nil" },
    -- not requests
    { "WTS summons to BRD 5g", nil, "nil" },
    { "anyone need a summon? 2g", nil, "nil" },
    { "Summons to BRD 5g, inv me", "WARLOCK", "nil" },
    { "WTB summon to BRD", "WARLOCK", "nil" },
    { "LF 2 clickers for summon to MC", "PRIEST", "nil" },
    { "WTB port to IF", nil, "nil" },
    { "LFM BRD need tank", nil, "nil" },
    { "selling sums to ZG", nil, "nil" },
    -- sorted out
    { "nvm got one", nil, "done" },
    { "got summoned, thanks", nil, "done" },
}
for _, t in ipairs(requests) do
    local got = req(t[1], t[2])
    check("request: " .. t[1], got == t[3], got)
end
check("a request is not an offer", P.Parse("WTB summon to Kargath 1g", nil, false) == nil)

-- Buyers asking who sells ("anyone selling summon to winterspring?") -----------
local askingSeller = {
    { "anyone selling summon to winterspring", "WSPRING" },
    { "anyone selling summons to BRD?", "BRD" },
    { "any1 selling sums to ZF", "ZF" },
    { "anybody selling a summon to Tanaris? 2g", "TANARIS" },
    { "is anyone selling summons", "" },
    { "who's selling summons to MC", "MC" },
    { "whos summoning to brd", "BRD" },
    { "anyone summoning to ZG?", "ZG" },
    { "any locks selling summons? need one to Felwood", "FELWOOD" },
    { "any warlocks online for a summon to UBRS", "UBRS" },
    { "is there a lock selling summons to Winterspring", "WSPRING" },
    { "does anyone sell summons to Kargath", "KARGATH" },
    { "where can i get a summon to Hyjal", "HYJAL" },
    { "how much for a summon to BRD", "BRD" },
    { "anyone got summons to ZF up?", "ZF" },
    { "u selling summons to BRD?", "BRD" },
}
for _, t in ipairs(askingSeller) do
    for _, class in ipairs({ "PRIEST", false }) do
        local c = class or nil
        local r = P.Parse(t[1], c, false)
        check("question is not an offer: " .. t[1], r == nil, r and (r.kind .. " " .. dests(r)))
        check("question is not an offer (strict): " .. t[1], P.Parse(t[1], c, true) == nil)
        local q = P.ParseRequest(t[1], c)
        check("question is a request: " .. t[1], q and not q.done and table.concat(q.dests, ",") == t[2],
            q and table.concat(q.dests or {}, ","))
    end
end
local portalQuestions = {
    "anyone selling ports to SW?", "any mages porting to Org", "who's porting to UC", "any mage online for a port to TB",
    "anyone doing portals to Darn?", "is there a mage selling ports",
}
for _, t in ipairs(portalQuestions) do
    check("portal question is not an offer: " .. t, P.Parse(t, nil, false) == nil and P.Parse(t, "PRIEST", false) == nil)
end
-- Sellers using similar words are still offers.
local stillOffers = {
    { "anyone need a summon? selling to BRD 2g", "WARLOCK", "BRD" },
    { "does anyone need summons to ZF? 3g pst", nil, "ZF" },
    { "selling summons to winterspring 5g, anyone want one?", nil, "WSPRING" },
    { "WTS ports SW IF Darn, who wants one?", "MAGE", "SW,IF,DARN" },
}
for _, t in ipairs(stillOffers) do
    local r = P.Parse(t[1], t[2], false)
    check("still an offer: " .. t[1], r and not r.closed and dests(r) == t[3], r and dests(r))
end

-- WoW Forever places and spelling variants, the same for requests and offers ------
local forever = {
    { "hyjal", "HYJAL" }, { "Mt. Hyjal", "HYJAL" }, { "mount hyjal", "HYJAL" }, { "hijal", "HYJAL" },
    { "hyjal summit", "HYJALSUMMIT" }, { "barrow deeps", "BARROWDEEPS" }, { "Nordrassil", "NORDRASSIL" },
    { "Krol'dok", "KROLDOK" }, { "Powderfuse Port", "POWDERFUSE" }, { "riverglades", "RIVERGLADES" },
    { "Valanaar", "VALANAAR" }, { "Shen'dralas", "SHENDRALAS" }, { "Zephras Isle", "ZEPHRAS" },
    { "darkspear islands", "DARKSPEAR" }, { "Alcaz Prison", "ALCAZ" }, { "Blackmaw", "BLACKMAW" },
    { "dalaran", "DALARAN" }, { "drowned city", "DROWNED" }, { "shapers terrace", "SHAPERS" },
    { "kara crypts", "KARACRYPTS" }, { "the Hall of Thanes", "THANES" }, { "ruins of lordaeron", "LORDAERON" },
    { "excavation site", "EXCAVATION" }, { "demon fall canyon", "DEMONFALL" }, { "scarlet enclave", "ENCLAVE" },
    { "DWM", "DUSTWALLOW" }, { "deso", "DESOLACE" }, { "1000 needles", "NEEDLES" }, { "nstv", "STV" },
    { "lower spire", "LBRS" }, { "tirisfall", "TIRISFAL" }, { "silitus", "SILITHUS" },
    -- from LFG Bulletin Board's dictionary
    { "aqr", "AQ20" }, { "kc", "KARACRYPTS" }, { "dmnorth", "DM" }, { "gnomregan", "GNOMER" }, { "stratlive", "STRAT" },
    { "mauradon", "MARA" }, { "smcath", "SM" }, { "urbs", "UBRS" }, { "zulf", "ZF" }, { "thunderan", "CRYSTALVALE" }, { "nmg", "DRAGONS" },
}
for _, t in ipairs(forever) do
    local r = P.ParseRequest("need a summon to " .. t[1] .. " pls", nil)
    check("request place: " .. t[1], r and table.concat(r.dests, ",") == t[2], r and table.concat(r.dests, ","))
    local o = P.Parse("WTS summons to " .. t[1] .. " 2g", "WARLOCK", true)
    check("offer place: " .. t[1], o and table.concat(o.dests, ",") == t[2], o and table.concat(o.dests, ","))
end
check("'in stock' is not a place", #ns.Locations.Match(" summons in stock ", " summons in stock ", false) == 0)
check("hyjal folder zone", ns.Locations.byId.HYJAL.zone == "Mount Hyjal" and ns.Locations.byId.HYJALSUMMIT.group == "raid")

print(("%d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
