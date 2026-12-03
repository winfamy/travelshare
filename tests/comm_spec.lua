-- Simulated end-to-end test of Core + Cache + Comm against a stubbed WoW API.
-- Run from the repo root: lua tests/comm_spec.lua  (or python tests/run.py)

local pass, fail = 0, 0
local function check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. name .. (detail and (" - " .. tostring(detail)) or "")) end
end

-------------------------------------------------------------------------------
-- WoW API stubs
-------------------------------------------------------------------------------
local clock = 1000000
function time() return math.floor(clock) end
function GetTime() return clock end

local frames = {}
local frameMT = { __index = function() return function() end end }
function CreateFrame()
    local f = { scripts = {}, events = {} }
    f.SetScript = function(self, k, fn) self.scripts[k] = fn end
    f.RegisterEvent = function(self, e) self.events[e] = true end
    setmetatable(f, frameMT)
    frames[#frames + 1] = f
    return f
end
local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

local timers, tickers = {}, {}
C_Timer = {
    After = function(_, fn) timers[#timers + 1] = fn end,
    NewTicker = function(interval, fn)
        local t = { fn = fn, interval = interval }
        t.Cancel = function() t.cancelled = true end
        tickers[#tickers + 1] = t
        return t
    end,
}
-- Runs pending timers and the (fast) send-queue ticker until idle; long housekeeping
-- tickers are ignored. Each step advances the clock one second.
local function runTimers()
    for _ = 1, 50 do
        local pending = timers; timers = {}
        for _, fn in ipairs(pending) do fn() end
        local busy = false
        for _, t in ipairs(tickers) do
            if not t.cancelled and t.interval < 5 then busy = true end
        end
        if not busy and #timers == 0 then break end
        clock = clock + 1
        for _, t in ipairs(tickers) do if not t.cancelled and t.interval < 5 then t.fn() end end
    end
end

local sentAddon, sentChat = {}, {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, msg, chan)
        assert(#msg <= 255, "addon message too long: " .. #msg)
        sentAddon[#sentAddon + 1] = { prefix = prefix, msg = msg, chan = chan }
        return 0
    end,
}
function SendChatMessage(msg, chan)
    assert(#msg <= 255, "chat message too long")
    sentChat[#sentChat + 1] = { msg = msg, chan = chan }
end
C_AddOns = { GetAddOnMetadata = function() return "test" end }
C_Map = { GetBestMapForUnit = function() return 1454 end } -- Orgrimmar
function GetNormalizedRealmName() return "Realm" end
function UnitName() return "Me" end
function UnitClass() return "Mage", "MAGE" end
function Ambiguate(n) return (n:match("^[^-]+")) end
function GetPlayerInfoByGUID(guid) return guid, guid end -- tests pass the class token as the GUID
function GetRealZoneText() return "Orgrimmar" end
function IsInGuild() return true end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function geterrorhandler() return function(e) error(e) end end
SlashCmdList = {}
TRADE = "Trade"
print = print

-------------------------------------------------------------------------------
-- Load the addon
-------------------------------------------------------------------------------
local ns = {}
-- Channel stubs
local joinedChannels, nextChannelId, chatFrameChannels = {}, 5, {}
function GetChannelName(name) return joinedChannels[name:lower()] or 0 end
local function notice(kind, name)
    fire("CHAT_MSG_CHANNEL_NOTICE", kind, "", "", "5. " .. name, "", "", 0, 5, name)
end
function JoinPermanentChannel(name)
    if not joinedChannels[name] then
        joinedChannels[name] = nextChannelId; nextChannelId = nextChannelId + 1
        notice("YOU_JOINED", name)
    end
end
function GetChannelList()
    local out = {}
    for name, id in pairs(joinedChannels) do out[#out + 1] = { id, name } end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    local flat = {}
    for _, c in ipairs(out) do flat[#flat + 1] = c[1]; flat[#flat + 1] = c[2]; flat[#flat + 1] = false end
    return unpack(flat)
end
function LeaveChannelByName(name)
    if joinedChannels[name] then joinedChannels[name] = nil; notice("YOU_LEFT", name) end
end
DEFAULT_CHAT_FRAME = {
    GetID = function() return 1 end,
    AddChannel = function(_, n) chatFrameChannels[n] = true end,
    RemoveChannel = function(_, n) chatFrameChannels[n] = nil end,
}
ChatFrame1 = DEFAULT_CHAT_FRAME
NUM_CHAT_WINDOWS = 1

for _, file in ipairs({ "Locations.lua", "Parser.lua", "Core.lua", "Cache.lua", "Requests.lua", "Comm.lua", "Channels.lua" }) do
    assert(loadfile("TravelShare/" .. file))("TravelShare", ns)
end
ns.UI = { Toggle = function() end, UpdateMinimapButton = function() end }

TravelShareDB = { settings = { requireClass = true, ttl = 900 } } -- saved by 0.3.0 (old 15-minute default)
fire("ADDON_LOADED", "TravelShare")
check("class check migrated off", TravelShareDB.settings.requireClass == false and TravelShareDB.migrations.classCheckOff)
check("old 15-minute default moved to 60", TravelShareDB.settings.ttl == 3600, TravelShareDB.settings.ttl)
TravelShareDB.settings.requireClass = true -- the rest of this spec runs with the check on
fire("PLAYER_LOGIN")
runTimers()
sentAddon = {} -- drop the login sync request

local function trade(text, sender, class)
    fire("CHAT_MSG_CHANNEL", text, sender, "", "2. Trade - City", "", "", 2, 2, "Trade", 0, 1, class)
end
local function addonFrom(sender, msg) fire("CHAT_MSG_ADDON", "TravelShare", msg, "GUILD", sender) end

-------------------------------------------------------------------------------
-- 1. Local sighting is cached and broadcast
-------------------------------------------------------------------------------
trade("WTS portals to SW, IF and Darn 2g each, pst", "Bobmage", "MAGE")
local e = ns.Cache:Get("Bobmage-Realm", "portal")
check("cached local sighting", e ~= nil)
check("source is me", e and e.source == "Me-Realm", e and e.source)
check("price", e and e.price == 20000, e and e.price)
check("city", e and e.city == "Orgrimmar", e and e.city)
runTimers()
check("broadcast once", #sentAddon == 1, #sentAddon)
local announce = sentAddon[1] and sentAddon[1].msg
check("announce type", announce and announce:sub(1, 2) == "A\t", announce)
check("guild channel", sentAddon[1] and sentAddon[1].chan == "GUILD")

-- Repeat ad within the re-announce window: no new broadcast.
clock = clock + 20
trade("WTS portals to SW, IF and Darn 2g each, pst", "Bobmage", "MAGE")
runTimers()
check("no re-broadcast within window", #sentAddon == 1, #sentAddon)

-- Changed price: broadcast immediately.
clock = clock + 5
trade("WTS portals to SW, IF and Darn 1g each, pst", "Bobmage", "MAGE")
runTimers()
check("re-broadcast on change", #sentAddon == 2, #sentAddon)

-- Buyers / wrong class are ignored.
trade("LF port to UC", "Grunt", "WARRIOR")
trade("WTS summons BRD", "Notalock", "MAGE")
check("buyer ignored", ns.Cache:Get("Grunt-Realm", "portal") == nil)
check("class mismatch ignored", ns.Cache:Get("Notalock-Realm", "summon") == nil)

-------------------------------------------------------------------------------
-- 2. Remote announce: decoded with attribution
-------------------------------------------------------------------------------
local wire = sentAddon[2].msg
wipe(ns.db.cache)
clock = clock + 3
addonFrom("Ann-Realm", wire)
local r = ns.Cache:Get("Bobmage-Realm", "portal")
check("remote cached", r ~= nil)
check("remote dests", r and table.concat(r.dests, ",") == "SW,IF,DARN", r and table.concat(r.dests, ","))
check("remote price", r and r.price == 10000, r and r.price)
check("remote source kept", r and r.source == "Me-Realm", r and r.source)
check("relayedBy recorded", r and r.relayedBy == "Ann-Realm", r and r.relayedBy)
local wireAge = tonumber(wire:match("^A\t1\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t(%d+)"))
check("age preserved", r and wireAge and (time() - r.seenAt) == wireAge, r and (time() - r.seenAt))
check("msg preserved", r and r.msg:find("1g each", 1, true) ~= nil, r and r.msg)
do
    -- WoW Forever: an older client sends its first name only ("Panduh") as the source,
    -- while the sender arrives as "Panduh Ret". The full name wins and isn't a relay.
    local f = {}
    for v in (wire .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
    f[3] = "Seller Two"; f[12] = "Panduh"
    clock = clock + 3
    addonFrom("Panduh Ret", table.concat(f, "\t"))
    local p = ns.Cache:Get("Seller Two", "portal")
    check("short source completed from sender", p and p.source == "Panduh Ret" and p.relayedBy == nil,
        p and (tostring(p.source) .. " / " .. tostring(p.relayedBy)))
    ns.db.cache[ns.Cache.Key("Seller Two", "portal")] = nil
    clock = clock - 3
end

-- Older duplicate is ignored.
check("stale relay rejected", ns.Cache:Upsert({ seller = "Bobmage-Realm", kind = "portal", dests = {}, seenAt = r.seenAt - 100, source = "X-Realm" }, false, "X-Realm") == false)

-- Our own echo is ignored.
local before = #sentAddon
addonFrom("Me-Realm", "Q\t1")
runTimers()
check("own messages ignored", #sentAddon == before)

-------------------------------------------------------------------------------
-- 3. Sync request -> response
-------------------------------------------------------------------------------
trade("Summons to BRD 5g, inv me", "Lockgirl", "WARLOCK")
runTimers()
sentAddon = {}
clock = clock + 60 -- past the heard window
addonFrom("Newguy-Realm", "Q\t1")
runTimers()
local kinds = {}
for _, m in ipairs(sentAddon) do kinds[#kinds + 1] = m.msg:sub(1, 1) end
check("sync answered with entries", #sentAddon == 2, table.concat(kinds, ","))

-- A second request right away is rate limited.
sentAddon = {}
addonFrom("Other-Realm", "Q\t1")
runTimers()
check("sync response cooldown", #sentAddon == 0, #sentAddon)

-- Entries another responder just sent are not re-sent.
clock = clock + 30
local lock = ns.Cache:Get("Lockgirl-Realm", "summon")
addonFrom("Fast-Realm", ("A\t1\tLockgirl-Realm\tWARLOCK\ts\tBRD\t%d\t50000\t5g\tOrgrimmar\tT\tFast-Realm\tSummons to BRD 5g"):format(time() - lock.seenAt))
addonFrom("Asker-Realm", "Q\t1")
runTimers()
local resent = false
for _, m in ipairs(sentAddon) do if m.msg:find("Lockgirl", 1, true) then resent = true end end
check("suppressed duplicate in sync response", not resent)

-------------------------------------------------------------------------------
-- 4. Closing
-------------------------------------------------------------------------------
sentAddon = {}
clock = clock + 5
trade("done porting for tonight, thanks all!", "Bobmage", "MAGE")
check("closed locally", ns.Cache:Get("Bobmage-Realm", "portal") == nil)
runTimers()
check("close broadcast", sentAddon[1] and sentAddon[1].msg:sub(1, 2) == "R\t", sentAddon[1] and sentAddon[1].msg)
-- Old relay can't resurrect it.
addonFrom("Ann-Realm", wire)
check("tombstone blocks stale relay", ns.Cache:Get("Bobmage-Realm", "portal") == nil)

-------------------------------------------------------------------------------
-- 5. Guild chat post + auto-reply election
-------------------------------------------------------------------------------
for i = 1, 30 do
    trade(("WTS ports to UC %dg"):format(i), "Mage" .. string.char(64 + i), "MAGE")
end
local function chatText() local t = {} for _, c in ipairs(sentChat) do t[#t + 1] = c.msg end return table.concat(t, " || ") end
sentChat = {}
for i = 1, 30 do
    trade(("WTS summons to ZG %dg"):format(i), "Lock" .. string.char(64 + i), "WARLOCK")
end
clock = clock + 100
ns.Comm:PostToGuild(nil)
check("posted to guild", #sentChat >= 1 and #sentChat <= 3, #sentChat)
check("post tagged", sentChat[1] and sentChat[1].msg:sub(1, 13) == "[TravelShare]", sentChat[1] and sentChat[1].msg)
check("cheapest first", sentChat[1] and sentChat[1].msg:find("Summons: LockA %(ZG%) 1g") ~= nil, sentChat[1] and sentChat[1].msg)
check("no portals in guild post", not chatText():find("Mage") and not chatText():find("Portal"), chatText())
sentChat = {}
clock = clock + 100
ns.Comm:PostToGuild("portal")
check("/ts post portal refused", #sentChat == 0, chatText())

sentChat = {}
ns.db.settings.autoReply = true
clock = clock + 100
fire("CHAT_MSG_GUILD", "!ports", "Asker-Realm")
runTimers()
check("!ports gets no reply", #sentChat == 0, chatText())
fire("CHAT_MSG_GUILD", "!summons", "Asker-Realm")
fire("CHAT_MSG_GUILD", "[TravelShare] Summons: someone else answered", "Fast-Realm")
runTimers()
check("auto-reply suppressed when someone else answered", #sentChat == 0, #sentChat)
fire("CHAT_MSG_GUILD", "!travel", "Asker-Realm")
runTimers()
check("auto-reply sent", #sentChat >= 1, #sentChat)
do
    local saved = sentChat
    sentChat = {}
    clock = clock + 100
    local e = { seller = "Linklock-Realm", kind = "summon", dests = { "BRD" }, price = 20000, priceText = "2g",
        seenAt = time() - 60, msg = "WTS summons to BRD 2g |cff0070dd|Hitem:1234::::|h[Shiny Rock]|h|r pst" }
    check("share listing", ns.Comm:ShareListing(e) and #sentChat == 1, chatText())
    local m = sentChat[1] and sentChat[1].msg or ""
    check("share text", m:find('^%[TravelShare%] ') and m:find("Linklock", 1, true) and m:find(" BRD", 1, true)
        and m:find(" 2g", 1, true) and not m:find("|", 1, true) and m:find("seen 1m ago", 1, true), m)
    for i = 1, #ns.Comm.SHARE_TEMPLATES do
        local t = ns.Comm.ShareText(e, i)
        check("template " .. i, t:find("^%[TravelShare%] ") and t:find("Linklock", 1, true) and t:find(" BRD 2g", 1, true) and t:find("seen 1m ago", 1, true)
            and not t:find("{", 1, true) and #t <= 255, t)
        local bare = ns.Comm.ShareText({ seller = "Linklock-Realm", kind = "summon", dests = {}, seenAt = time() }, i)
        check("template " .. i .. " without dest/price", not bare:find("?", 1, true)
            and not bare:find("{", 1, true) and not bare:find("  ", 1, true), bare)
    end
    check("share repeat blocked", not ns.Comm:ShareListing(e) and #sentChat == 1)
    clock = clock + 31
    check("share again later", ns.Comm:ShareListing(e) and #sentChat == 2)
    check("share portal refused", not ns.Comm:ShareListing({ seller = "M-Realm", kind = "portal", dests = { "UC" }, seenAt = time() }))
    sentChat = saved
end
check("auto-reply has summons only",chatText():find("Summons:") and not chatText():find("Mage"), chatText())

-------------------------------------------------------------------------------
-- 5b. /join summon(s) channels are monitored anywhere
-------------------------------------------------------------------------------
do
    local realMap = C_Map.GetBestMapForUnit
    C_Map.GetBestMapForUnit = function() return 1448 end -- Felwood, not a capital
    local realZone = GetRealZoneText
    GetRealZoneText = function() return "Felwood" end
    local function custom(text, sender, class, baseName, displayName)
        fire("CHAT_MSG_CHANNEL", text, sender, "", displayName or "5. Summons", "", "", 0, 5, baseName, 0, 1, class)
    end
    check("not in a capital", ns.CurrentCity() == nil)
    fire("CHAT_MSG_YELL", "WTS ports to SW 1g", "Outsidemage-Realm", "", "", "", "", 0, 0, "", 0, 1, "MAGE")
    check("portals ignored outside capitals", ns.Cache:Get("Outsidemage-Realm", "portal") == nil)
    fire("CHAT_MSG_YELL", "WTS summons to Felwood 1g", "Yelllock-Realm", "", "", "", "", 0, 0, "", 0, 1, "WARLOCK")
    local y = ns.Cache:Get("Yelllock-Realm", "summon")
    check("summons from yell recorded anywhere", y ~= nil and y.city == "Felwood", y and y.city)
    trade("WTS ports to SW 1g", "Trademage", "MAGE")
    check("trade counts as a capital", ns.Cache:Get("Trademage-Realm", "portal") ~= nil)

    custom("WTS summons to BRD 3g pst", "Fieldlock", "WARLOCK", "Summons")
    local s = ns.Cache:Get("Fieldlock-Realm", "summon")
    check("summons channel recorded outside city", s ~= nil)
    check("summons channel code", s and s.channel == "C", s and s.channel)
    check("no city for global channel", s and s.city == nil, s and s.city)

    custom("summons to MC 5g, inv", "Otherlock", "WARLOCK", "summon")
    check("summon channel recorded", ns.Cache:Get("Otherlock-Realm", "summon") ~= nil)

    custom("WTS summons to ZG 2g", "Namelesslock", "WARLOCK", "", "7. Summon")
    check("display-name fallback", ns.Cache:Get("Namelesslock-Realm", "summon") ~= nil)

    custom("WTS summons to ZG 2g", "Randomlock", "WARLOCK", "LookingForGroup")
    local o = ns.Cache:Get("Randomlock-Realm", "summon")
    check("summons from any channel recorded", o ~= nil and o.channel == "O", o and o.channel)
    custom("WTS port to Org from any inn pst", "Lfgmage", "MAGE", "LookingForGroup")
    check("portals from other channels need a capital", ns.Cache:Get("Lfgmage-Realm", "portal") == nil)
    ns.db.settings.channels.other = false
    custom("WTS summons to ZG 2g", "Offother", "WARLOCK", "General")
    check("other channels can be toggled off", ns.Cache:Get("Offother-Realm", "summon") == nil)
    ns.db.settings.channels.other = true

    ns.db.settings.channels.summon = false
    custom("WTS summons to AQ 2g", "Offlock", "WARLOCK", "summons")
    check("summon channel can be toggled off", ns.Cache:Get("Offlock-Realm", "summon") == nil)
    ns.db.settings.channels.summon = true
    C_Map.GetBestMapForUnit = realMap
    GetRealZoneText = realZone
    -- An unfamiliar map id still counts as a capital when the zone name matches.
    C_Map.GetBestMapForUnit = function() return 99999 end
    local _, cityName = ns.CurrentCity()
    check("city from zone name", cityName == "Orgrimmar", cityName)
    C_Map.GetBestMapForUnit = realMap
end

-------------------------------------------------------------------------------
-- 5c. Auto-join summon channels
-------------------------------------------------------------------------------
do
    local CH = ns.Channels
    check("auto-join off by default", ns.db.settings.autoJoin == false)
    -- A channel the player joined themselves.
    JoinPermanentChannel("summon")
    CH:SetAutoJoin(true)
    runTimers()
    check("joined summons", GetChannelName("summons") > 0)
    check("summon still joined", GetChannelName("summon") > 0)
    check("only summons marked ours", ns.db.settings.joinedByUs.summons and not ns.db.settings.joinedByUs.summon)
    check("shown in chat", chatFrameChannels.summons == true)

    CH:SetShowInChat(false)
    check("hidden from chat", chatFrameChannels.summons == nil and chatFrameChannels.summon == nil)
    CH:SetShowInChat(true)

    -- Player types /leave summons: respected, not rejoined.
    LeaveChannelByName("summons")
    check("manual leave remembered", ns.db.settings.leftManually.summons == true)
    CH:Join()
    runTimers()
    check("manual leave not undone", GetChannelName("summons") == 0)

    -- Re-enabling clears it and rejoins.
    CH:SetAutoJoin(false)
    CH:SetAutoJoin(true)
    runTimers()
    check("re-enable rejoins", GetChannelName("summons") > 0 and not ns.db.settings.leftManually.summons)

    -- Disabling leaves only what we joined.
    CH:SetAutoJoin(false)
    runTimers()
    check("left our channel", GetChannelName("summons") == 0)
    check("kept player's own channel", GetChannelName("summon") > 0)
    check("our leave not treated as manual", not ns.db.settings.leftManually.summons)

    -- A join the client refused outside a click is retried on the next TravelShare click.
    LeaveChannelByName("summon")
    local realJoin = JoinPermanentChannel
    JoinPermanentChannel = function() end -- refused (no hardware event)
    ns.db.settings.leftManually = {}
    ns.db.settings.autoJoin = true
    CH:Join()
    runTimers()
    check("refused join leaves channels unjoined", GetChannelName("summons") == 0)
    JoinPermanentChannel = realJoin
    CH:OnUserClick()
    runTimers()
    check("retried on click", GetChannelName("summons") > 0 and GetChannelName("summon") > 0)
    CH:SetAutoJoin(false)
    runTimers()

    -- Login: wait for the game's own channels, so General, Trade, ... keep their usual numbers.
    joinedChannels, nextChannelId = {}, 1
    ns.db.settings.autoJoin, ns.db.settings.leftManually, ns.db.settings.joinedByUs = true, {}, {}
    local joinedAt = {}
    local realJoin2 = JoinPermanentChannel
    JoinPermanentChannel = function(name, ...)
        joinedAt[name] = clock
        return realJoin2(name, ...)
    end
    local function later(n, fn)
        if n <= 0 then return fn() end
        C_Timer.After(1, function() later(n - 1, fn) end)
    end
    local start = clock
    CH:WaitThenJoin()
    later(2, function() realJoin2("general") end)
    later(4, function() realJoin2("trade") end)
    later(7, function() realJoin2("lookingforgroup") end)
    runTimers()
    check("login join waits for the game's channels",
        joinedAt.summons and joinedAt.summons - start >= 7 + 3, joinedAt.summons and (joinedAt.summons - start))
    check("game's channels keep their numbers", GetChannelName("general") == 1 and GetChannelName("trade") == 2
        and GetChannelName("lookingforgroup") == 3, GetChannelName("general"))
    check("summon channels after them", GetChannelName("summons") > 3 and GetChannelName("summon") > 3)

    -- A summon channel we joined that the game restored ahead of General moves behind it.
    joinedChannels, nextChannelId = {}, 1
    realJoin2("summons")                 -- restored first (number 1)
    realJoin2("general"); realJoin2("trade")
    realJoin2("summon")
    ns.db.settings.joinedByUs = { summons = true, summon = true }
    local out = CH:OutOfOrder()
    check("out of order detected", #out == 1 and out[1] == "summons", table.concat(out, ","))
    CH:WaitThenJoin()
    runTimers()
    -- Leaving is protected on WoW Forever outside a click: nothing moves until you click.
    check("not moved at login", GetChannelName("summons") == 1, GetChannelName("summons"))
    CH:OnUserClick()
    runTimers()
    check("moved behind the game's channels on the next click", GetChannelName("summons") > GetChannelName("trade"),
        GetChannelName("summons"))
    check("move isn't a manual leave", not ns.db.settings.leftManually.summons)
    -- A channel the player joined themselves is never moved.
    joinedChannels, nextChannelId = {}, 1
    realJoin2("summons"); realJoin2("general")
    ns.db.settings.joinedByUs = {}
    check("player's own channel left alone", #CH:OutOfOrder() == 0)
    JoinPermanentChannel = realJoin2
    CH:SetAutoJoin(false)
    runTimers()
    joinedChannels, nextChannelId = {}, 5
end

-------------------------------------------------------------------------------
-- 6. Secret values (modern engines) are skipped without erroring
-------------------------------------------------------------------------------
do
    local SECRET = setmetatable({}, { __index = function() error("touched a secret value") end })
    issecretvalue = function(v) return v == SECRET end
    local ok, err = pcall(function()
        trade(SECRET, "Hidden", "MAGE")
        fire("CHAT_MSG_ADDON", "TravelShare", SECRET, "GUILD", "Ann-Realm")
        fire("CHAT_MSG_GUILD", SECRET, "Ann-Realm")
    end)
    check("secret chat values ignored", ok, err)
    issecretvalue = nil
end

-------------------------------------------------------------------------------
-- 6b. Portal "from": said in the ad, else the zone heard in on a local chat
-------------------------------------------------------------------------------
do
    local function say(text, sender, class) fire("CHAT_MSG_SAY", text, sender, "", "", "", "", 0, 0, "", 0, 1, class) end
    local function general(text, sender, class)
        fire("CHAT_MSG_CHANNEL", text, sender, "", "1. General - Orgrimmar", "", "", 1, 1, "General", 0, 1, class)
    end
    sentAddon = {}
    say("WTS port to UC 1g", "Saymage", "MAGE")
    local e = ns.Cache:Get("Saymage-Realm", "portal")
    check("say: from = zone heard in", e and e.from == nil and e.fromZone == "Orgrimmar", e and tostring(e.fromZone))
    trade("WTS port to UC 1g", "Trademage", "MAGE")
    e = ns.Cache:Get("Trademage-Realm", "portal")
    check("trade is shared by every capital: no from", e and e.from == nil and e.fromZone == nil, e and tostring(e.fromZone))
    trade("WTS ports in UC to TB 1g", "Inmage", "MAGE")
    e = ns.Cache:Get("Inmage-Realm", "portal")
    check("trade: 'in UC' is the from", e and table.concat(e.from or {}, ",") == "UC" and e.fromZone == nil
        and table.concat(e.dests, ",") == "TB", e and (table.concat(e.from or {}, ",") .. "/" .. tostring(e.fromZone)))
    trade("WTS port to TB from UC 1g", "Trademage", "MAGE")
    e = ns.Cache:Get("Trademage-Realm", "portal")
    check("said from wins", e and table.concat(e.from or {}, ",") == "UC" and e.fromZone == nil and table.concat(e.dests, ",") == "TB",
        e and (table.concat(e.from or {}, ",") .. "/" .. tostring(e.fromZone)))
    general("WTS port to UC 1g", "Genmage", "MAGE")
    e = ns.Cache:Get("Genmage-Realm", "portal")
    check("non-local channel: no from", e and e.from == nil and e.fromZone == nil, e and tostring(e.fromZone))
    runTimers()
    -- Round trip over the guild channel, and the old 13-field format still decodes.
    local wireFrom
    for _, m in ipairs(sentAddon) do if m.msg:find("Trademage", 1, true) then wireFrom = m.msg end end
    local wireZone
    for _, m in ipairs(sentAddon) do if m.msg:find("Saymage", 1, true) then wireZone = m.msg end end
    check("from sent", wireFrom ~= nil and wireZone ~= nil and #wireFrom <= 255, #sentAddon)
    if wireFrom and wireZone then
        wipe(ns.db.cache)
        clock = clock + 3
        addonFrom("Ann-Realm", wireFrom)
        addonFrom("Ann-Realm", wireZone)
        local a = ns.Cache:Get("Trademage-Realm", "portal")
        local b = ns.Cache:Get("Saymage-Realm", "portal")
        check("from synced", a and table.concat(a.from or {}, ",") == "UC" and a.msg:find("from UC", 1, true),
            a and table.concat(a.from or {}, ","))
        check("fromZone synced", b and b.fromZone == "Orgrimmar" and b.msg == "WTS port to UC 1g", b and tostring(b.fromZone))
        local f = {}
        for v in (wireFrom .. "	"):gmatch("([^	]*)	") do f[#f + 1] = v end
        check("msg is still field 13", f[13] == "WTS port to TB from UC 1g", f[13])
        -- An older guildmate's parse listed the start as a destination: read the ad again.
        local o = {}
        for v in (wireFrom .. "	"):gmatch("([^	]*)	") do o[#o + 1] = v end
        o[3] = "Oldparse-Realm"; o[6] = "ORG,UC"; o[13] = "selling port to org from uc"; o[14] = ""; o[15] = ""
        clock = clock + 1
        addonFrom("Ann-Realm", table.concat(o, "	", 1, 13))
        local op = ns.Cache:Get("Oldparse-Realm", "portal")
        check("old parse re-read on receive", op and table.concat(op.dests, ",") == "ORG"
            and table.concat(op.from or {}, ",") == "UC", op and (table.concat(op.dests, ",") .. "/" .. table.concat(op.from or {}, ",")))
        op.dests, op.from = { "ORG", "UC" }, nil
        ns.Cache:RepairNames()
        check("saved listing re-read on login", table.concat(op.dests, ",") == "ORG" and table.concat(op.from or {}, ",") == "UC")
        -- A 1.1.0 guildmate tagging a trade ad with their zone: ignored.
        local g = {}
        for v in (wireZone .. "	"):gmatch("([^	]*)	") do g[#g + 1] = v end
        g[3] = "Oldtrade-Realm"; g[11] = "T"
        addonFrom("Ann-Realm", table.concat(g, "	"))
        local o = ns.Cache:Get("Oldtrade-Realm", "portal")
        check("old trade fromZone ignored", o and o.fromZone == nil, o and tostring(o.fromZone))
        -- And ones already in the cache are cleaned up on login.
        b.channel = "T"
        ns.Cache:RepairNames()
        check("cached trade fromZone cleared", b.fromZone == nil)
    end
end

-------------------------------------------------------------------------------
-- 6c. Removing a listing yourself sticks through guild re-syncs
-------------------------------------------------------------------------------
do
    sentAddon = {}
    clock = clock + 5
    trade("WTS summons to BRD 3g", "Stalelock", "WARLOCK")
    runTimers()
    local wire
    for _, m in ipairs(sentAddon) do if m.msg:find("Stalelock", 1, true) then wire = m.msg end end
    check("removable listing announced", wire ~= nil)
    sentAddon = {}
    check("remove", ns.Cache:Remove("Stalelock-Realm", "summon") and ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    runTimers()
    local closes = 0
    for _, m in ipairs(sentAddon) do if m.msg:sub(1, 2) == "R	" then closes = closes + 1 end end
    check("removal is not broadcast", closes == 0, #sentAddon)
    -- A guildmate re-announces / answers a sync with the same sighting, a bit later.
    clock = clock + 2
    if wire then addonFrom("Ann-Realm", wire) end
    check("resync doesn't bring it back", ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    -- Same sighting with its age rounded a couple of seconds young.
    if wire then
        local f = {}
        for v in (wire .. "	"):gmatch("([^	]*)	") do f[#f + 1] = v end
        f[7] = tostring(math.max(0, tonumber(f[7]) - 3))
        addonFrom("Bob-Realm", table.concat(f, "	"))
    end
    check("age rounding doesn't bring it back", ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    -- Seeing the same ad text again in chat, right away, is still the removed one.
    trade("WTS summons to BRD 3g", "Stalelock", "WARLOCK")
    check("immediate re-read stays removed", ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    -- The same ad text posted again later stays hidden, from chat and from guildmates.
    clock = clock + 30
    trade("WTS summons to BRD 3g", "Stalelock", "WARLOCK")
    check("same text posted later stays hidden", ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    trade("  WTS summons to BRD 3g ", "Stalelock", "WARLOCK")
    check("surrounding spaces don't matter", ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    if wire then
        local f = {}
        for v in (wire .. "	"):gmatch("([^	]*)	") do f[#f + 1] = v end
        f[7] = "0"
        addonFrom("Ann-Realm", table.concat(f, "	"))
    end
    check("guildmate's fresh sighting of the same text stays hidden", ns.Cache:Get("Stalelock-Realm", "summon") == nil)
    -- The same text from someone else isn't hidden.
    trade("WTS summons to BRD 3g", "Otherlock", "WARLOCK")
    check("other sellers unaffected", ns.Cache:Get("Otherlock-Realm", "summon") ~= nil)
    -- A different ad from the same seller shows.
    trade("WTS summons to BRD 2g", "Stalelock", "WARLOCK")
    check("different text shows", ns.Cache:Get("Stalelock-Realm", "summon") ~= nil)
    -- Long ads cut short on the wire still match the hidden text.
    local long = "WTS summons to BRD " .. string.rep("cheap fast safe ", 12) .. "whisper me"
    trade(long, "Longlock", "WARLOCK")
    check("long ad hidden", ns.Cache:Remove("Longlock-Realm", "summon"))
    clock = clock + 30
    ns.Cache:Upsert({ seller = "Longlock-Realm", kind = "summon", dests = { "BRD" }, seenAt = clock,
        msg = long:sub(1, 120), source = "Ann-Realm" }, false, "Ann-Realm")
    check("truncated relay of hidden ad stays hidden", ns.Cache:Get("Longlock-Realm", "summon") == nil)
    -- Hidden texts are forgotten a day after they were last seen.
    clock = clock + 24 * 3600 + 1
    ns.Cache:Prune()
    check("hidden ads forgotten after a day", ns.db.hidden["Stalelock-Realm|summon"] == nil
        and ns.db.hidden["Longlock-Realm|summon"] == nil)
    trade("WTS summons to BRD 3g", "Stalelock", "WARLOCK")
    check("shows again once forgotten", ns.Cache:Get("Stalelock-Realm", "summon") ~= nil)
    check("remove missing listing is a no-op", ns.Cache:Remove("Nobody-Realm", "summon") == false)
end

-------------------------------------------------------------------------------
-- 6d. Summon requests are shared with the guild
-------------------------------------------------------------------------------
do
    local function sentOf(typ)
        local out = {}
        for _, m in ipairs(sentAddon) do if m.msg:sub(1, #typ + 1) == typ .. "	" then out[#out + 1] = m.msg end end
        return out
    end
    clock = clock + 60
    sentAddon = {}
    trade("WTB summon to Kargath 1g", "Wantsum", "PRIEST")
    runTimers()
    local b = sentOf("B")
    check("local request broadcast", #b == 1 and b[1]:find("^B	1	Wantsum%-Realm	PRIEST	KARGATH	") ~= nil, b[1])
    check("request msg on the wire", b[1] and b[1]:find("WTB summon to Kargath 1g$") ~= nil, b[1])

    -- The same ask again soon: not re-sent.
    clock = clock + 20
    trade("WTB summon to Kargath 1g", "Wantsum", "PRIEST")
    runTimers()
    check("repeat request not re-sent", #sentOf("B") == 1, #sentOf("B"))

    -- A guildmate's request: listed with who heard it, not re-broadcast.
    sentAddon = {}
    addonFrom("Ann-Realm", "B	1	Faraway-Realm	ROGUE	BRD,NOPE	30	20000	2g	Ironforge	T	LF summon to BRD 2g")
    local r = ns.Requests:Get("Faraway-Realm")
    check("remote request stored", r ~= nil and r.source == "Ann-Realm" and r.zone == "Ironforge" and r.price == 20000)
    check("remote request: unknown codes dropped", r and #r.dests == 1 and r.dests[1] == "BRD")
    check("remote request age", r and r.seenAt == time() - 30, r and (time() - r.seenAt))
    runTimers()
    check("remote request not relayed", #sentOf("B") == 0, #sentOf("B"))

    -- A copy of an ask we heard ourselves doesn't replace ours.
    addonFrom("Ann-Realm", "B	1	Wantsum-Realm	PRIEST	KARGATH	10	10000	1g	Orgrimmar	T	WTB summon to Kargath 1g")
    check("own copy kept", ns.Requests:Get("Wantsum-Realm").source == nil)

    -- A guildmate sent the ask a moment before us: we don't send it again.
    sentAddon = {}
    addonFrom("Ann-Realm", "B	1	Racer-Realm	PRIEST	KARGATH	0			Orgrimmar	T	WTB summon to Kargath")
    trade("WTB summon to Kargath", "Racer", "PRIEST")
    runTimers()
    check("duplicate broadcast suppressed", #sentOf("B") == 0, #sentOf("B"))

    -- "nvm got one": dropped here and sent as done; guildmates' older copies stay out.
    sentAddon = {}
    clock = clock + 5
    trade("nvm got one", "Wantsum", "PRIEST")
    runTimers()
    check("done removes request", ns.Requests:Get("Wantsum-Realm") == nil)
    local d = sentOf("D")
    check("done broadcast", #d == 1 and d[1]:find("^D	1	Wantsum%-Realm	%d+$") ~= nil, d[1])
    addonFrom("Ann-Realm", "B	1	Wantsum-Realm	PRIEST	KARGATH	20				T	WTB summon to Kargath 1g")
    check("older copy after done ignored", ns.Requests:Get("Wantsum-Realm") == nil)

    -- A guildmate says it's done.
    addonFrom("Ann-Realm", "D	1	Faraway-Realm	0")
    check("remote done removes", ns.Requests:Get("Faraway-Realm") == nil)
    -- ...but not an ask posted after their done.
    addonFrom("Ann-Realm", "B	1	Later-Realm			0				T	summon pls")
    addonFrom("Ann-Realm", "D	1	Later-Realm	60")
    check("done older than the ask ignored", ns.Requests:Get("Later-Realm") ~= nil)

    -- Removing from the list keeps synced copies out too.
    ns.Requests:Remove("Later-Realm")
    addonFrom("Bob-Realm", "B	1	Later-Realm			1				T	summon pls")
    check("removed request stays removed", ns.Requests:Get("Later-Realm") == nil)

    -- Sync requests are answered with requests too.
    clock = clock + 60
    trade("WTB summon to Kargath 3g", "Syncme", "PRIEST")
    runTimers()
    sentAddon = {}
    clock = clock + 30
    addonFrom("Newguy2-Realm", "Q	1")
    runTimers()
    local found
    for _, m in ipairs(sentOf("B")) do if m:find("Syncme-Realm", 1, true) then found = true end end
    check("sync answer includes requests", found)

    -- Sharing off: nothing sent.
    ns.db.settings.share = false
    sentAddon = {}
    clock = clock + 200
    trade("WTB summon to Everlook", "Private", "PRIEST")
    runTimers()
    check("no request broadcast with sharing off", #sentOf("B") == 0)
    ns.db.settings.share = true

    -- Malformed messages are ignored.
    addonFrom("Ann-Realm", "B	1				x")
    addonFrom("Ann-Realm", "D	1")
    check("malformed ignored", true)
    ns.Requests:_Reset()
end

-------------------------------------------------------------------------------
-- 7. Expiry
-------------------------------------------------------------------------------
clock = clock + ns.db.settings.ttl + 1
ns.Cache:Prune()
check("expired entries pruned", next(ns.db.cache) == nil)

print(("%d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
