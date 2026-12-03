-- TravelShare: core - saved variables, city detection, chat capture, slash commands.

local ADDON, ns = ...

ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version") or "dev"

local DEFAULTS = {
    ttl = 60 * 60,          -- seconds a listing stays valid after it was last seen; 0 = keep forever
    share = true,           -- broadcast own observations and answer sync requests over guild addon comm
    requireClass = false,   -- portals must come from mages, summons from warlocks
    recordAnywhere = false, -- record outside capital cities too (debug / testing)
    autoReply = false,      -- answer "!summons" in guild chat with a plain-text summary
    notify = false,         -- print a chat line when a guildmate shares a new listing
    channels = { trade = true, say = true, yell = true, summon = true, other = true },
    minimap = { angle = 200, hide = false },
    sortKey = "price",
    priceFormat = "icons",     -- main window prices: "compact" (1g10s) | "spaced" (1g 10s) | "icons"
    sortAsc = true,
    filter = "all",
    region = "all",            -- main window region chip
    collapsed = {},            -- folder keys the player collapsed
    autoJoin = false,          -- keep the player in /summons and /summon
    showChannelInChat = true,  -- show those channels in the default chat window
    joinedByUs = {},           -- channels TravelShare joined (only these are left on disable)
    leftManually = {},         -- channels the player /left while auto-join was on
    requestTtl = 10 * 60,      -- seconds a "WTB summon" request stays in the Sell Summons window
    sellFilter = "all",        -- Sell Summons window: "all" | "zone"
    summonPrices = {},         -- [zone name] = copper: what you charge to summon to that zone
    -- summonPriceDefault = copper for every other zone (unset: no price, {cost} says "tips")
    -- summonWhisper = whisper template with {cost} and {zone} (unset: Offer.DEFAULT_WHISPER)
    alerts = {
        byChar = {},           -- [character] = true/false; unset: on for warlocks, off for everyone else
        allZones = false,      -- ...in every zone, or only in zones listed below
        onlyHere = false,      -- only for requests to the zone you're standing in
        zones = {},            -- [zone name] = true
        sound = true,
        duration = 20,         -- seconds the alert stays up
    },
}

-- Capital city uiMapIDs (Classic Era).
ns.CITY_MAPS = {
    [1453] = "Stormwind",
    [1455] = "Ironforge",
    [1457] = "Darnassus",
    [1454] = "Orgrimmar",
    [1456] = "Thunder Bluff",
    [1458] = "Undercity",
}

-------------------------------------------------------------------------------
-- Utilities
-------------------------------------------------------------------------------

local function copyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            copyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

function ns.Print(...)
    print("|cff8fd3ffTravelShare|r:", ...)
end

function ns.Debug(...)
    if ns.db and ns.db.settings.debug then print("|cff888888TravelShare[dbg]|r:", ...) end
end

-- Names come in two shapes. Standard clients: "Name-Realm". WoW Forever: "First Last", where the
-- surname sits in the realm slot (chat senders arrive as "Panduh Ret", but UnitName("player")
-- is only "Panduh" and GetNormalizedRealmName() is empty).
local function hasQualifier(name) return name:find("[%- ]") ~= nil end

function ns.FullName(name)
    if not name or name == "" then return nil end
    if hasQualifier(name) then return name end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if realm and realm ~= "" then return name .. "-" .. realm end
    return name
end

-- Comparison key that treats "Panduh Ret", "Panduh-Ret" and "panduh ret" as the same player.
function ns.NameKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    return (name:lower():gsub("%-", " "))
end

-- Class file name ("MAGE") for a player we know: guild roster, yourself, or anyone whose class
-- we've seen in chat. Used to class-colour names that only arrive as text (e.g. guild sync).
local knownClass = {}
-- First name -> class, as a fallback when one side only has the first name. Set to false when
-- two known players share a first name with different classes, so we never guess wrong.
local knownFirst = {}
function ns.NoteClass(name, class)
    local key = ns.NameKey(ns.FullName(name))
    if not key or type(class) ~= "string" or class == "" then return end
    knownClass[key] = class
    local first = key:match("^[^ ]+")
    if knownFirst[first] == nil then knownFirst[first] = class
    elseif knownFirst[first] ~= class then knownFirst[first] = false end
end
function ns.ClassOf(name)
    local full = ns.FullName(name)
    local key = ns.NameKey(full)
    if not key then return nil end
    if knownClass[key] then return knownClass[key] end
    local first = knownFirst[key:match("^[^ ]+")]
    if first then return first end
    if key == ns.NameKey(ns.Me()) and UnitClass then
        local _, class = UnitClass("player")
        return class
    end
end
local function scanRoster()
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return end
    for i = 1, (GetNumGuildMembers()) or 0 do
        local name, _, _, _, _, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
        if name and not ns.IsSecret(name, classFile) then ns.NoteClass(name, classFile) end
    end
end
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("GUILD_ROSTER_UPDATE")
    f:RegisterEvent("PLAYER_GUILD_UPDATE")
    f:SetScript("OnEvent", function()
        scanRoster()
        if ns.Fire then ns.Fire("CACHE_CHANGED") end
    end)
end
ns.ScanRoster = scanRoster

function ns.ShortName(name)
    if not name then return "?" end
    return Ambiguate and Ambiguate(name, "short") or (name:match("^[^-]+") or name)
end

-- Your name as other players' clients see it: "Name-Realm", or on WoW Forever "First Last"
-- (the surname comes back as the realm). Only cached once the second part is known: early in
-- loading it can be missing, and caching "Name" then would make name checks miss.
function ns.Me()
    if ns.me then return ns.me end
    local n = UnitName("player")
    if not n or ns.IsSecret(n) then return nil end
    local full = ns.FullName(n)
    if full == n then
        local _, surname = nil, nil
        if UnitFullName then _, surname = UnitFullName("player") end
        if (not surname or surname == "") and GetRealmName then surname = GetRealmName() end
        if type(surname) == "string" and surname ~= "" and not ns.IsSecret(surname) then
            full = n .. " " .. surname
        end
    end
    if full and hasQualifier(full) then ns.me = full end
    return full
end

-- Fix a name saved by an older version with only the first part ("Panduh") when we know the
-- full one ("Panduh Ret"): the full name must start with the short one.
function ns.CompleteName(short, full)
    if type(short) ~= "string" or type(full) ~= "string" or hasQualifier(short) then return short end
    local head = full:match("^([^%- ]+)[%- ]")
    if head and head == short then return full end
    return short
end

-- Stable per-character key for settings: the player GUID, else "Name-Realm".
local function charKey()
    local guid = UnitGUID and UnitGUID("player")
    if type(guid) == "string" and guid ~= "" and not ns.IsSecret(guid) then return guid end
    return ns.Me()
end

-- Summon request alerts are per character: on by default for warlocks, off for everyone else,
-- and any character can switch them on or off for itself.
function ns.AlertsEnabled()
    local byChar = ns.db.settings.alerts.byChar
    local key, me = charKey(), ns.Me()
    local v
    if key then v = byChar[key] end
    if v == nil and me then v = byChar[me] end -- saved by 0.4.1 under the name
    if v ~= nil then return v end
    local _, class = UnitClass("player")
    return class == "WARLOCK"
end

function ns.SetAlertsEnabled(v)
    local key = charKey()
    if not key then return end
    local byChar = ns.db.settings.alerts.byChar
    byChar[key] = v and true or false
    local me = ns.Me()
    if me and me ~= key then byChar[me] = nil end
    if v and ns.Alert then ns.Alert:Unmute() end
    ns.Fire("ALERTS_CHANGED")
end

-- Listing lifetime for display: "forever", "45 min", "2h", "1h 30m".
ns.MAX_TTL = 24 * 60 * 60
function ns.FormatTTL(seconds)
    if not seconds or seconds <= 0 then return "forever" end
    local m = math.floor(seconds / 60 + 0.5)
    if m < 60 then return m .. " min" end
    local h, rest = math.floor(m / 60), m % 60
    if rest == 0 then return h .. "h" end
    return h .. "h " .. rest .. "m"
end

function ns.FormatAge(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds < 60 then return seconds .. "s" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "m" end
    return math.floor(seconds / 3600) .. "h"
end

-- Modern engines (incl. WoW Forever) can hand addons "secret" values in chat events;
-- touching them (comparing, string ops) errors, so callers skip any event that has one.
function ns.IsSecret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

-- C_ChatInfo.SendChatMessage on modern clients, the global on older ones.
function ns.SendChat(msg, chatType, language, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    send(msg, chatType, language, target)
end

-- Tiny callback system so modules don't need to know about each other.
local callbacks = {}
function ns.On(event, fn)
    callbacks[event] = callbacks[event] or {}
    table.insert(callbacks[event], fn)
end
function ns.Fire(event, ...)
    local list = callbacks[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then geterrorhandler()(err) end
    end
end

-------------------------------------------------------------------------------
-- City detection
-------------------------------------------------------------------------------

local CITY_BY_NAME = {}
for id, name in pairs(ns.CITY_MAPS) do CITY_BY_NAME[name:lower()] = id end

-- Returns mapID, cityName when the player is in a capital. Checks the map, its parents
-- (a city's own sub-maps), and finally the zone name in case the client uses other map ids.
function ns.CurrentCity()
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local id = mapID
    for _ = 1, 4 do
        if not id then break end
        if ns.CITY_MAPS[id] then return id, ns.CITY_MAPS[id] end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        if not info then break end
        if info.name and CITY_BY_NAME[info.name:lower()] then
            local cid = CITY_BY_NAME[info.name:lower()]
            return cid, ns.CITY_MAPS[cid]
        end
        id = info.parentMapID
    end
    local zone = GetRealZoneText and GetRealZoneText()
    if type(zone) == "string" and not ns.IsSecret(zone) and CITY_BY_NAME[zone:lower()] then
        local cid = CITY_BY_NAME[zone:lower()]
        return cid, ns.CITY_MAPS[cid]
    end
    return nil
end

-- Name of a joined /summon or /summons channel, or nil.
function ns.JoinedSummonChannel()
    if not GetChannelName then return nil end
    for _, name in ipairs({ "summons", "summon" }) do
        local id = GetChannelName(name)
        if id and id > 0 then return name end
    end
end

function ns.IsRecording()
    if ns.db.settings.recordAnywhere then return true end
    return ns.CurrentCity() ~= nil
end

-------------------------------------------------------------------------------
-- Chat capture
-------------------------------------------------------------------------------

local CHANNEL_CODES = { trade = "T", say = "S", yell = "Y", summon = "C", other = "O" }
ns.CHANNEL_NAMES = { T = "Trade", S = "Say", Y = "Yell", C = "/summon channel", O = "General / LFG channel" }

-- Custom channels (/join summon, /join summons) recorded from anywhere in the world.
local SUMMON_CHANNELS = { summon = true, summons = true }
local GLOBAL_SOURCES = { summon = true }
-- Trade only exists inside capitals, so a Trade message proves we're in one.
local CITY_PROOF_SOURCES = { trade = true }
-- Chats only heard near the speaker (or, for Trade, inside the same city).
-- Chats you only hear from people near you. Not trade: it's shared by every capital of your
-- faction, so a mage in Org is heard in UC too.
local LOCAL_SOURCES = { say = true, yell = true }

-- Cheap pre-check so debug output only covers messages that could be offers.
local function looksRelevant(text)
    local l = text:lower()
    return l:find("port", 1, true) or l:find("sum", 1, true) or l:find("tele", 1, true)
end

local function senderClass(guid)
    if not guid or guid == "" then return nil end
    local _, englishClass = GetPlayerInfoByGUID(guid)
    return englishClass
end

-- "WTB summon to Kargath": recorded for the Sell Summons window, from any source, anywhere.
local function handleRequest(source, text, sender, class, dbg, label)
    local req = ns.Parser.ParseRequest(text, class)
    if not req then return false end
    local buyer = ns.FullName(sender)
    if not buyer then return true end
    if req.done then
        local removed = ns.Requests:Done(buyer, time())
        if removed and dbg then ns.Debug("request done:", buyer) end
        return removed
    end
    local zone = ns.Requests.PlayerZone()
    ns.Requests:Upsert({
        buyer     = buyer,
        class     = class,
        dests     = req.dests,
        price     = req.price,
        priceText = req.priceText,
        msg       = text,
        seenAt    = time(),
        zone      = zone,
        channel   = CHANNEL_CODES[source],
    })
    if dbg then ns.Debug("summon request", table.concat(req.dests, ","), "from", label) end
    return true
end

local function handleChat(source, text, sender, guid, channelLabel)
    if ns.IsSecret(text, sender, guid) then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    local dbg = ns.db.settings.debug and looksRelevant(text)
    local label = source .. (channelLabel and (" (" .. channelLabel .. ")") or "")
    if not ns.db.settings.channels[source] then
        if dbg then ns.Debug("skipped, source off:", label, text) end
        return
    end
    local global = GLOBAL_SOURCES[source]

    local class = senderClass(guid)
    if class and not ns.IsSecret(class) then ns.NoteClass(sender, class) end
    local result = ns.Parser.Parse(text, class, ns.db.settings.requireClass)
    if not result then
        if handleRequest(source, text, sender, class, dbg, label) then return end
        if dbg then ns.Debug("not an offer (class " .. tostring(class) .. "):", label, text) end
        return
    end
    -- Summons (and "done" notices) count from any channel, anywhere. Portal offers only count
    -- inside capitals (or from the summon channels), since that's where mages sell them.
    if result.kind == "portal" and not result.closed and not global
        and not CITY_PROOF_SOURCES[source] and not ns.IsRecording() then
        if dbg then
            local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
            ns.Debug("portal skipped, not in a capital (map " .. tostring(mapID) .. "):", label, text)
        end
        return
    end
    if dbg then
        ns.Debug("recorded", result.closed and "close" or result.kind,
            result.dests and table.concat(result.dests, ",") or "", "from", label)
    end

    local seller = ns.FullName(sender)
    if not seller then return end

    if result.closed then
        ns.Cache:Close(seller, result.kind, time(), true)
        return
    end

    local mapID, cityName = ns.CurrentCity()
    local where
    if global then
        where = nil -- the seller could be anywhere; the channel name says enough
    else
        local zone = GetRealZoneText and GetRealZoneText()
        if ns.IsSecret(zone) then zone = nil end
        where = cityName or zone or "?"
    end
    -- Where a portal leaves from: what the mage said ("from UC"), else the zone we heard them
    -- in when they used a local chat (say, yell, trade), since they must be standing there.
    local from, fromZone
    if result.kind == "portal" then
        if result.from and #result.from > 0 then
            from = result.from
        elseif LOCAL_SOURCES[source] and where and where ~= "?" then
            fromZone = where
        end
    end
    ns.Cache:Upsert({
        seller    = seller,
        class     = class,
        kind      = result.kind,
        dests     = result.dests,
        from      = from,
        fromZone  = fromZone,
        price     = result.price,
        priceText = result.priceText,
        msg       = text,
        seenAt    = time(),
        city      = where,
        channel   = CHANNEL_CODES[source],
        source    = ns.Me(),
    }, true)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
ns.frame = frame

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:RegisterEvent("CHAT_MSG_CHANNEL")
frame:RegisterEvent("CHAT_MSG_SAY")
frame:RegisterEvent("CHAT_MSG_YELL")

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        local name = ...
        if name ~= ADDON then return end
        TravelShareDB = TravelShareDB or {}
        local db = TravelShareDB
        db.settings = db.settings or {}
        db.migrations = db.migrations or {}
        if not db.migrations.classCheckOff then
            -- 0.3.1: the mage/warlock check became opt-in; saved copies of the old default go too.
            db.migrations.classCheckOff = true
            db.settings.requireClass = nil
        end
        if not db.migrations.ttl60 then
            -- 1.0.2: listings are kept 60 minutes by default; saved copies of the old 15-minute
            -- default move up too.
            db.migrations.ttl60 = true
            if db.settings.ttl == 15 * 60 then db.settings.ttl = nil end
        end
        if not db.migrations.alertsPerChar then
            -- 0.4.1: alerts are switched on/off per character (default: warlocks only).
            db.migrations.alertsPerChar = true
            if db.settings.alerts then db.settings.alerts.enabled = nil end
        end
        copyDefaults(db.settings, DEFAULTS)
        db.cache = db.cache or {}
        db.closed = db.closed or {}
        db.hidden = db.hidden or {}
        db.peers = db.peers or {}
        db.requests = db.requests or {}
        ns.db = db
        ns.Fire("DB_READY")
    elseif event == "PLAYER_LOGIN" then
        ns.Me()
        -- Ask the server for the roster so guildmates' names can be class-coloured.
        if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster)
        elseif GuildRoster then pcall(GuildRoster) end
        scanRoster()
        ns.Cache:RepairNames()
        ns.Cache:Prune()
        ns.Fire("LOGIN")
    elseif event == "PLAYER_LOGOUT" then
        ns.Cache:Prune()
    elseif event == "CHAT_MSG_CHANNEL" then
        local text, sender, _, channelName, _, _, zoneChannelID, _, channelBaseName, _, _, guid = ...
        if ns.IsSecret(zoneChannelID, channelBaseName, channelName) then return end
        if (not channelBaseName or channelBaseName == "") and type(channelName) == "string" then
            channelBaseName = channelName:match("^%d+%.%s*(.+)$") or channelName -- "5. Summons"
        end
        local isTrade = zoneChannelID == 2
            or (channelBaseName and TRADE and channelBaseName:find(TRADE, 1, true) == 1)
        local label = type(channelBaseName) == "string" and channelBaseName or nil
        if isTrade then
            if label then ns.Fire("TRADE_CHANNEL_SEEN", label) end
            handleChat("trade", text, sender, guid, label)
        elseif label and SUMMON_CHANNELS[label:lower()] then
            handleChat("summon", text, sender, guid, label)
        else
            -- General, LookingForGroup, Services, custom world channels: capitals only.
            handleChat("other", text, sender, guid, label)
        end
    elseif event == "CHAT_MSG_SAY" then
        local text, sender, _, _, _, _, _, _, _, _, _, guid = ...
        handleChat("say", text, sender, guid)
    elseif event == "CHAT_MSG_YELL" then
        local text, sender, _, _, _, _, _, _, _, _, _, guid = ...
        handleChat("yell", text, sender, guid)
    end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

local function onOff(v, current)
    if v == "on" or v == "1" or v == "true" then return true end
    if v == "off" or v == "0" or v == "false" then return false end
    return not current
end

local function stateText(v) return v and "|cff00ff00on|r" or "|cffff4040off|r" end

local HELP = {
    "/ts - toggle the TravelShare window",
    "/ts config - open settings",
    "/ts sync - ask guildmates for their caches",
    "/ts post - post cached summons to guild chat",
    "/ts ttl <minutes> - how long listings stay valid, 0 = forever, up to 1440 (now %s)",
    "/ts share on|off - share over guild addon channel (%s)",
    "/ts autoreply on|off - answer !summons in guild chat (%s)",
    "/ts notify on|off - chat alert for listings from guildmates (%s)",
    "/ts strict on|off - require mage/warlock class for offers (%s)",
    "/ts channel trade|say|yell|summon|other - toggle a chat source",
    "/ts anywhere on|off - record portals outside capitals (%s)",
    "/ts minimap - toggle the minimap button",
    "/ts test <message> - show how a message would be parsed",
    "/ts clear - wipe your local cache",
    "/ts sell - open the Sell Summons window (players asking for a summon)",
    "/ts coverage - which Trade channels guildmates with TravelShare cover, and who has it",
    "/ts alerts on|off|here|test|reset - summon request alerts (%s); here = allow this zone, reset = move the card back",
    "/ts price <gold>|clear - your summon price in this zone (now %s); /ts price default <gold>|clear for other zones",
    "/ts offer - set the whisper sent from the alert and your prices per zone",
}

local function printHelp()
    local s = ns.db.settings
    ns.Print("v" .. ns.VERSION .. " commands:")
    print(HELP[1]); print(HELP[2]); print(HELP[3]); print(HELP[4])
    print(HELP[5]:format(ns.FormatTTL(s.ttl)))
    print(HELP[6]:format(stateText(s.share)))
    print(HELP[7]:format(stateText(s.autoReply)))
    print(HELP[8]:format(stateText(s.notify)))
    print(HELP[9]:format(stateText(s.requireClass)))
    print(HELP[10])
    print(HELP[11]:format(stateText(s.recordAnywhere)))
    print(HELP[12]); print(HELP[13]); print(HELP[14]); print(HELP[15])
    print(HELP[16])
    print(HELP[17]:format(stateText(ns.AlertsEnabled())))
    print(HELP[18]:format(ns.Offer.CostText(ns.Requests.PlayerZone())))
    print(HELP[19])
end

-- "/ts price 5", "/ts price default 2g50s", "/ts price clear", "/ts price" (show).
local function priceCommand(rest)
    local O = ns.Offer
    local zone = ns.Requests.PlayerZone()
    local arg = rest:lower()
    local which = zone
    local def = arg:match("^default%s*(.-)$") or arg:match("^other%s*(.-)$")
    if def then which, arg = nil, def end
    local label = def and "every other zone" or (zone or "this zone")
    if arg == "" then
        local p, from = O.PriceFor(which)
        ns.Print(("Summon price for %s: %s%s"):format(label, p and O.FormatGold(p) or "not set",
            from == "default" and " (your price for other zones)" or ""))
        return
    end
    if not which and not def then ns.Print("Your zone isn't known yet."); return end
    if arg == "clear" or arg == "none" or arg == "off" then
        O.SetPrice(which, nil)
        ns.Print("Summon price for " .. label .. " cleared.")
        return
    end
    local ok, copper = O.ParseGold(arg)
    if not ok then ns.Print("Usage: /ts price <gold>|clear  (e.g. 5, 2g50s, free), or /ts price default <gold>|clear"); return end
    O.SetPrice(which, copper)
    ns.Print("Summon price for " .. label .. ": " .. (copper and O.FormatGold(copper) or "not set"))
end

SLASH_TRAVELSHARE1 = "/ts"
SLASH_TRAVELSHARE2 = "/travelshare"
SlashCmdList.TRAVELSHARE = function(msg)
    msg = msg or ""
    local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    local s = ns.db.settings

    if cmd == "" or cmd == "show" then
        ns.UI:Toggle()
    elseif cmd == "help" or cmd == "?" then
        printHelp()
    elseif cmd == "config" or cmd == "settings" or cmd == "options" then
        ns.Settings:Toggle()
    elseif cmd == "sync" then
        ns.Comm:RequestSync(true)
    elseif cmd == "post" then
        ns.Comm:PostToGuild(rest ~= "" and rest:lower() or nil)
    elseif cmd == "ttl" then
        local m = tonumber(rest)
        if m and m >= 0 and m <= ns.MAX_TTL / 60 then
            s.ttl = math.floor(m * 60)
            ns.Cache:Prune()
            ns.Fire("CACHE_CHANGED")
            if s.ttl == 0 then ns.Print("Listings are now kept until the seller says they're done.")
            else ns.Print("Listings now expire after " .. ns.FormatTTL(s.ttl) .. ".") end
        else
            ns.Print("Usage: /ts ttl <minutes>  (0 = keep forever, up to 1440 = 24 hours)")
        end
    elseif cmd == "share" then
        s.share = onOff(rest, s.share); ns.Print("Guild sharing " .. stateText(s.share))
    elseif cmd == "autoreply" then
        s.autoReply = onOff(rest, s.autoReply); ns.Print("Guild chat auto-reply " .. stateText(s.autoReply))
    elseif cmd == "notify" then
        s.notify = onOff(rest, s.notify); ns.Print("Notifications " .. stateText(s.notify))
    elseif cmd == "strict" then
        s.requireClass = onOff(rest, s.requireClass); ns.Print("Class check " .. stateText(s.requireClass))
    elseif cmd == "anywhere" then
        s.recordAnywhere = onOff(rest, s.recordAnywhere); ns.Print("Record outside cities " .. stateText(s.recordAnywhere))
    elseif cmd == "channel" then
        local c = rest:lower()
        if s.channels[c] ~= nil then
            s.channels[c] = not s.channels[c]
            ns.Print("Recording from " .. c .. " " .. stateText(s.channels[c]))
        else
            ns.Print("Usage: /ts channel trade|say|yell|summon|other")
        end
    elseif cmd == "minimap" then
        s.minimap.hide = not s.minimap.hide
        ns.UI:UpdateMinimapButton()
    elseif cmd == "test" then
        local _, class = UnitClass("player")
        local r = ns.Parser.Parse(rest, class, false)
        if not r then
            ns.Print("Not an offer.")
        elseif r.closed then
            ns.Print("Closing message (" .. tostring(r.kind) .. ").")
        else
            ns.Print(("kind=%s from=%s to=%s price=%s"):format(r.kind,
                r.from and ns.Parser.DestNames(r.kind, r.from, true) or "-",
                ns.Parser.DestNames(r.kind, r.dests, true), r.priceText or "unknown"))
        end
    elseif cmd == "clear" then
        wipe(ns.db.cache); wipe(ns.db.closed); wipe(ns.db.hidden)
        ns.Fire("CACHE_CHANGED")
        ns.Print("Cache cleared.")
    elseif cmd == "sell" or cmd == "requests" then
        ns.SellUI:Toggle()
    elseif cmd == "coverage" or cmd == "cov" then
        ns.Coverage:Toggle()
    elseif cmd == "alerts" or cmd == "alert" then
        local a = rest:lower()
        if a == "test" then
            ns.Alert:Test()
        elseif a == "reset" then
            ns.Alert:ResetPosition()
            ns.Alert:Test()
            ns.Print("Alert moved back to the top centre of the screen.")
        elseif a == "here" then
            local zone = ns.Requests.PlayerZone()
            if zone then
                s.alerts.zones[zone] = not s.alerts.zones[zone] or nil
                ns.Print("Alerts in " .. zone .. " " .. stateText(s.alerts.zones[zone]))
                ns.Fire("ALERTS_CHANGED")
            end
        else
            ns.SetAlertsEnabled(onOff(rest, ns.AlertsEnabled()))
            ns.Print("Summon request alerts " .. stateText(ns.AlertsEnabled()) .. " on this character")
        end
    elseif cmd == "price" or cmd == "prices" then
        priceCommand(rest)
    elseif cmd == "offer" or cmd == "whisper" then
        ns.OfferUI:Toggle()
    elseif cmd == "debug" then
        s.debug = not s.debug; ns.Print("Debug " .. stateText(s.debug))
    else
        printHelp()
    end
end
