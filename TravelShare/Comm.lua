-- TravelShare: guild sharing.
--
-- Two transports:
--   1. Hidden addon messages on the GUILD channel (prefix "TravelShare") between addon users.
--   2. Plain guild chat: "/ts post" and optional auto-replies to "!summons" (summons only),
--      so guildmates without the addon can still use your cache.
--
-- Wire format: tab-separated fields, first field is the message type, second the protocol version.
--   A  announce  : A, proto, seller, class, kind(p|s), dests(csv), age, price, priceText, city, chan, source, msg,
--                  from(csv), fromZone
--   (from/fromZone come after msg so older clients, which read msg as field 13, still work.)
--   R  close     : R, proto, seller, kind(p|s|*), age
--   Q  sync req  : Q, proto
--   B  request   : B, proto, buyer, class, dests(csv), age, price, priceText, zone, chan, msg
--   D  req done  : D, proto, buyer, age
--   (B/D: summon requests for Sell Summons; older clients ignore message types they don't know.)
--   H, P          : Trade channel coverage (Coverage.lua)
-- Times are sent as "seconds ago" so clock differences between players don't matter.

local _, ns = ...

local Comm = {}
ns.Comm = Comm

local PREFIX = "TravelShare"
local PROTO = 1
Comm.PROTO = PROTO
Comm.handlers = {} -- extra message types: typ -> function(fields, sender)
local SEP = "\t"
local MAX_LEN = 255

local REANNOUNCE_AFTER = 120 -- seconds before re-broadcasting a seller we keep seeing
local HEARD_WINDOW = 30      -- treat a guildmate's sighting within this many seconds of ours as the same one
local SYNC_COOLDOWN = 15     -- min seconds between our own sync requests
local RESPOND_COOLDOWN = 20  -- min seconds between answering sync requests
local MAX_SYNC_ENTRIES = 25
local MAX_SYNC_REQUESTS = 15
local POST_COOLDOWN = 30
local AUTOREPLY_COOLDOWN = 45
local CHAT_TAG = "[TravelShare]"

local KIND_TO_CODE = { portal = "p", summon = "s" }
local CODE_TO_KIND = { p = "portal", s = "summon" }

-- key -> { seenAt = latest seenAt broadcast on the guild channel, at = GetTime() when heard }
local heard = {}

local function noteHeard(k, seenAt)
    local h = heard[k]
    if not h or h.seenAt <= seenAt then heard[k] = { seenAt = seenAt, at = GetTime() } end
end

-- True if this sighting (or a newer one) went over the wire in the last HEARD_WINDOW seconds.
local function recentlyHeard(k, seenAt)
    local h = heard[k]
    return h and h.seenAt >= seenAt - 2 and (GetTime() - h.at) < 30
end
local lastSyncRequest, lastSyncResponse, lastPost, lastAutoReply = 0, 0, 0, 0
local pendingAutoReply
Comm.lastSyncAt = nil

-------------------------------------------------------------------------------
-- Send queue with a token bucket (Blizzard throttles addon messages per prefix).
-------------------------------------------------------------------------------

local queue = {}      -- array of items { key = string|nil, force = bool, build = function(item) -> string|nil }
local queuedKeys = {} -- key -> queued item
local tokens, MAX_TOKENS, REGEN = 6, 6, 0.8
local lastTick = GetTime and GetTime() or 0
local ticker

local function sendRaw(msg)
    if not IsInGuild() then return true end
    local r = C_ChatInfo.SendAddonMessage(PREFIX, msg, "GUILD")
    -- Older clients return a boolean, newer ones an Enum.SendAddonMessageResult (0 = success).
    if r == nil or r == true or r == 0 then return true end
    return false
end

local function processQueue()
    local now = GetTime()
    tokens = math.min(MAX_TOKENS, tokens + (now - lastTick) * REGEN)
    lastTick = now
    while tokens >= 1 and #queue > 0 do
        local item = table.remove(queue, 1)
        if item.key then queuedKeys[item.key] = nil end
        local msg = item.build(item)
        if msg then
            if sendRaw(msg) then
                tokens = tokens - 1
            else
                -- Throttled by the client: put it back and wait.
                table.insert(queue, 1, item)
                if item.key then queuedKeys[item.key] = item end
                tokens = 0
                break
            end
        end
    end
    if #queue == 0 and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function enqueue(item, front)
    local existing = item.key and queuedKeys[item.key]
    if existing then
        existing.force = existing.force or item.force
        return
    end
    if item.key then queuedKeys[item.key] = item end
    if front then table.insert(queue, 1, item) else queue[#queue + 1] = item end
    if not ticker then
        lastTick = GetTime()
        ticker = C_Timer.NewTicker(0.25, processQueue)
    end
end

-------------------------------------------------------------------------------
-- Serialization
-------------------------------------------------------------------------------

local function clean(s)
    s = tostring(s or "")
    return (s:gsub("[\t\r\n%z]", " "))
end

-- Truncate to at most n bytes without splitting a UTF-8 sequence.
local function utf8Truncate(s, n)
    if #s <= n then return s end
    if n <= 0 then return "" end
    local cut = n
    -- back up while the next byte is a continuation byte (10xxxxxx)
    while cut > 0 do
        local b = s:byte(cut + 1)
        if not b or b < 0x80 or b >= 0xC0 then break end
        cut = cut - 1
    end
    return s:sub(1, cut)
end

local function encodeAnnounce(e)
    local age = math.max(0, time() - e.seenAt)
    local head = table.concat({
        "A", PROTO, clean(e.seller), clean(e.class or ""), KIND_TO_CODE[e.kind] or "p",
        table.concat(e.dests or {}, ","), age, e.price and tostring(e.price) or "", clean(e.priceText or ""),
        clean(e.city or ""), clean(e.channel or ""), clean(e.source or ns.Me()),
    }, SEP) .. SEP
    local tail = ""
    if e.from or e.fromZone then
        tail = SEP .. clean(table.concat(e.from or {}, ",")) .. SEP .. clean(e.fromZone or "")
    end
    return head .. utf8Truncate(clean(e.msg or ""), MAX_LEN - #head - #tail) .. tail
end

local function split(s)
    local out, i = {}, 1
    while true do
        local j = s:find(SEP, i, true)
        if not j then out[#out + 1] = s:sub(i); break end
        out[#out + 1] = s:sub(i, j - 1)
        i = j + 1
    end
    return out
end

local function csvList(s)
    if not s or s == "" then return nil end
    local out = {}
    for code in s:gmatch("[^,]+") do out[#out + 1] = code end
    return #out > 0 and out or nil
end

local function decodeAnnounce(f, sender)
    local seller = f[3]
    local kind = CODE_TO_KIND[f[5]]
    local age = tonumber(f[7])
    if not seller or seller == "" or not kind or not age then return nil end
    local dests = {}
    for code in (f[6] or ""):gmatch("[^,]+") do dests[#dests + 1] = code end
    return {
        seller    = seller,
        class     = f[4] ~= "" and f[4] or nil,
        kind      = kind,
        dests     = dests,
        price     = tonumber(f[8]),
        priceText = f[9] ~= "" and f[9] or nil,
        city      = f[10] ~= "" and f[10] or nil,
        channel   = f[11] ~= "" and f[11] or nil,
        -- Older versions on WoW Forever sent only the first name ("Panduh"); the sender has it all.
        source    = (f[12] and f[12] ~= "") and ns.CompleteName(f[12], sender) or sender,
        msg       = f[13] or "",
        from      = csvList(f[14]),
        -- 1.1.0 also filled this in for trade chat, which every capital shares; ignore that.
        fromZone  = (f[15] and f[15] ~= "" and f[11] ~= "T") and f[15] or nil,
        seenAt    = time() - age,
    }
end

local function encodeRequest(r)
    local age = math.max(0, time() - r.seenAt)
    local head = table.concat({
        "B", PROTO, clean(r.buyer), clean(r.class or ""), table.concat(r.dests or {}, ","), age,
        r.price and tostring(r.price) or "", clean(r.priceText or ""), clean(r.zone or ""), clean(r.channel or ""),
    }, SEP) .. SEP
    return head .. utf8Truncate(clean(r.msg or ""), MAX_LEN - #head)
end

local function decodeRequest(f, sender)
    local buyer, age = f[3], tonumber(f[6])
    if not buyer or buyer == "" or not age or age < 0 then return nil end
    local dests = {}
    local byId = ns.Locations.byId
    for code in (f[5] or ""):gmatch("[^,]+") do
        if byId[code] then dests[#dests + 1] = code end
    end
    return {
        buyer     = buyer,
        class     = f[4] ~= "" and f[4] or nil,
        dests     = dests,
        price     = tonumber(f[7]),
        priceText = f[8] ~= "" and f[8] or nil,
        zone      = f[9] ~= "" and f[9] or nil,
        channel   = f[10] ~= "" and f[10] or nil,
        msg       = f[11] or "",
        seenAt    = time() - age,
        source    = sender,
    }
end

-------------------------------------------------------------------------------
-- Outgoing
-------------------------------------------------------------------------------

local function canShare() return ns.db.settings.share and IsInGuild() end

-- Queue an announce for a cache entry; the message is built at send time from the
-- current cache, and skipped if a guildmate just broadcast the same sighting
-- (unless `force`, used when the listing's details changed).
local function queueAnnounce(k, front, force)
    enqueue({
        key = "A:" .. k,
        force = force,
        build = function(item)
            local e = ns.db.cache[k]
            if not e or not ns.Cache:IsFresh(e) then return nil end
            if not item.force and recentlyHeard(k, e.seenAt) then return nil end
            e.lastAnnounced = time()
            noteHeard(k, e.seenAt)
            return encodeAnnounce(e)
        end,
    }, front)
end

ns.On("LOCAL_OBSERVED", function(e, changed)
    if not canShare() then return end
    local now = time()
    if changed or not e.lastAnnounced or now - e.lastAnnounced >= REANNOUNCE_AFTER then
        -- Small random delay so two guildmates in the same city don't both broadcast.
        local k = ns.Cache.Key(e.seller, e.kind)
        C_Timer.After(math.random() * 2, function() queueAnnounce(k, true, changed) end)
    end
end)

ns.On("LOCAL_CLOSED", function(seller, kind, at)
    if not canShare() then return end
    enqueue({
        build = function()
            return table.concat({ "R", PROTO, seller, KIND_TO_CODE[kind] or "*", math.max(0, time() - at) }, SEP)
        end,
    }, true)
end)

-- Summon requests: same queue and duplicate check as offers, keyed by buyer.
local function requestKey(buyer) return "B:" .. buyer end

local function queueRequest(buyer, front)
    local k = requestKey(buyer)
    enqueue({
        key = k,
        build = function()
            local r = ns.Requests:Get(buyer)
            if not r or not ns.Requests:IsFresh(r) then return nil end
            if recentlyHeard(k, r.seenAt) then return nil end -- a guildmate just sent it
            r.lastAnnounced = time()
            noteHeard(k, r.seenAt)
            return encodeRequest(r)
        end,
    }, front)
end

ns.On("LOCAL_REQUEST", function(r, changed)
    if not canShare() then return end
    if changed or not r.lastAnnounced or time() - r.lastAnnounced >= REANNOUNCE_AFTER then
        local buyer = r.buyer
        C_Timer.After(math.random() * 2, function() queueRequest(buyer, true) end)
    end
end)

ns.On("LOCAL_REQUEST_DONE", function(buyer, at)
    if not canShare() then return end
    enqueue({
        build = function()
            return table.concat({ "D", PROTO, clean(buyer), math.max(0, time() - at) }, SEP)
        end,
    }, true)
end)

function Comm:RequestSync(manual)
    if not IsInGuild() then
        if manual then ns.Print("You're not in a guild.") end
        return
    end
    local now = GetTime()
    if now - lastSyncRequest < SYNC_COOLDOWN then
        if manual then ns.Print("Sync already requested a moment ago.") end
        return
    end
    lastSyncRequest = now
    Comm.lastSyncAt = time()
    enqueue({ build = function() return "Q" .. SEP .. PROTO end }, true)
    if manual then ns.Print("Asked guildmates for their portal/summon caches.") end
    ns.Fire("SYNC_REQUESTED")
end

local function respondToSync()
    if not canShare() then return end
    local now = GetTime()
    if now - lastSyncResponse < RESPOND_COOLDOWN then return end
    lastSyncResponse = now

    -- Own sightings first (most authoritative), then newest relayed ones.
    local me = ns.Me()
    local list = ns.Cache:List("all", "seen", true)
    table.sort(list, function(a, b)
        local am, bm = a.source == me, b.source == me
        if am ~= bm then return am end
        return a.seenAt > b.seenAt
    end)
    for i = 1, math.min(#list, MAX_SYNC_ENTRIES) do
        queueAnnounce(ns.Cache.Key(list[i].seller, list[i].kind))
    end

    -- Summon requests: first-hand ones first, then newest.
    local reqs = ns.Requests:List("all")
    table.sort(reqs, function(a, b)
        if (a.source == nil) ~= (b.source == nil) then return a.source == nil end
        return a.seenAt > b.seenAt
    end)
    for i = 1, math.min(#reqs, MAX_SYNC_REQUESTS) do queueRequest(reqs[i].buyer) end
end

-------------------------------------------------------------------------------
-- Incoming
-------------------------------------------------------------------------------

local function onAddonMessage(text, sender)
    local f = split(text)
    local typ, proto = f[1], tonumber(f[2])
    ns.Fire("PEER_MESSAGE", sender) -- they run TravelShare (any version)
    if not proto or proto ~= PROTO then return end -- different protocol version
    if Comm.handlers[typ] then return Comm.handlers[typ](f, sender) end

    if typ == "A" then
        local e = decodeAnnounce(f, sender)
        if not e then return end
        local k = ns.Cache.Key(e.seller, e.kind)
        noteHeard(k, e.seenAt)
        -- If we already have (roughly) this sighting, treat it as announced.
        local mine = ns.db.cache[k]
        if mine and math.abs(mine.seenAt - e.seenAt) <= HEARD_WINDOW then mine.lastAnnounced = time() end
        ns.Cache:Upsert(e, false, sender)
    elseif typ == "R" then
        local seller, code, age = f[3], f[4], tonumber(f[5])
        if not seller or not age then return end
        ns.Cache:Close(seller, CODE_TO_KIND[code], time() - age, false)
    elseif typ == "B" then
        local r = decodeRequest(f, sender)
        if not r then return end
        local k = requestKey(r.buyer)
        noteHeard(k, r.seenAt)
        local mine = ns.Requests:Get(r.buyer)
        if mine and math.abs(mine.seenAt - r.seenAt) <= HEARD_WINDOW then mine.lastAnnounced = time() end
        ns.Requests:UpsertRemote(r)
    elseif typ == "D" then
        local buyer, age = f[3], tonumber(f[4])
        if not buyer or buyer == "" or not age then return end
        ns.Requests:Done(buyer, time() - age, true)
    elseif typ == "Q" then
        -- Random delay; whoever answers first suppresses duplicate entries for the rest.
        C_Timer.After(1 + math.random() * 3, respondToSync)
    end
end

-------------------------------------------------------------------------------
-- Plain guild chat
-------------------------------------------------------------------------------

local function entrySummary(e)
    local dest = ns.Parser.DestNames(e.kind, e.dests, true)
    local s = ns.ShortName(e.seller) .. " (" .. dest .. ")"
    if e.priceText then s = s .. " " .. e.priceText end
    return s
end

-- Build up to `maxLines` chat lines (<=255 bytes each) summarising the cached summons.
-- Portals are never posted to guild chat.
local function buildChatLines(maxLines)
    local list = ns.Cache:List("summon", "price", true)
    if #list == 0 then return nil end
    local items = {}
    for i = 1, #list do items[i] = entrySummary(list[i]) end
    local sections = { { label = "Summons", items = items } }

    local lines, line = {}, CHAT_TAG
    local function flush()
        if line ~= CHAT_TAG then lines[#lines + 1] = line end
        line = CHAT_TAG
    end
    for _, sec in ipairs(sections) do
        local piece = " " .. sec.label .. ":"
        if #line + #piece > 250 then flush() end
        line = line .. piece
        for i, item in ipairs(sec.items) do
            local add = (i == 1 and " " or ", ") .. item
            if #line + #add > 250 then
                flush()
                add = " " .. item
            end
            line = line .. add
        end
        line = line .. "."
    end
    flush()
    if #lines > maxLines then
        for i = #lines, maxLines + 1, -1 do lines[i] = nil end
        lines[maxLines] = utf8Truncate(lines[maxLines], 245) .. " (more)"
    end
    return lines
end

function Comm:PostToGuild(kindArg)
    if not IsInGuild() then ns.Print("You're not in a guild."); return end
    if kindArg and kindArg:find("^port") then
        ns.Print("Only summons are posted to guild chat. Guildmates with TravelShare still get portals through Sync.")
        return
    end
    local now = GetTime()
    if now - lastPost < POST_COOLDOWN then
        ns.Print(("Please wait %ds before posting again."):format(POST_COOLDOWN - (now - lastPost)))
        return
    end
    local lines = buildChatLines(3)
    if not lines then ns.Print("No summon offers in the cache to post."); return end
    lastPost = now
    for _, l in ipairs(lines) do ns.SendChat(l, "GUILD") end
end

-- All triggers answer with summons; portals aren't posted to guild chat.
-- Share one listing in guild chat (row menu), or in party chat ("PARTY"). Summons only, like
-- every guild chat post.
local SHARE_COOLDOWN = 5
local SHARE_WHERE = { GUILD = "guild chat", PARTY = "party chat" }
local lastShare, lastShareKey = 0, nil
function Comm:ShareListing(e, chatType)
    chatType = chatType or "GUILD"
    if not e or e.kind ~= "summon" then
        ns.Print("Only summons are posted to " .. (SHARE_WHERE[chatType] or "chat") .. ".")
        return false
    end
    if chatType == "GUILD" and not IsInGuild() then ns.Print("You're not in a guild."); return false end
    if chatType == "PARTY" and not (IsInGroup and IsInGroup()) then ns.Print("You're not in a party."); return false end
    local now, k = GetTime(), chatType .. "|" .. ns.Cache.Key(e.seller, e.kind)
    if now - lastShare < SHARE_COOLDOWN or (k == lastShareKey and now - lastShare < POST_COOLDOWN) then
        ns.Print("You just shared that. Please wait a moment.")
        return false
    end
    local line = Comm.ShareText(e)
    lastShare, lastShareKey = now, k
    ns.SendChat(line, chatType)
    return true
end

-- Guild chat wording for one shared summon (add more entries here to rotate wording at random).
-- Kept short and dense rather than full sentences.
-- {who} = seller, {where} = " <places>" or "", {price} = " <price>" or "", {seen} = "seen 45s ago".
-- Every line starts with CHAT_TAG so other TravelShare users know it's been answered.
local SHARE_TEMPLATES = {
    "Summons{where}{price} - /w {who} - {seen}",
}
Comm.SHARE_TEMPLATES = SHARE_TEMPLATES

local function stripCodes(s)
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
        :gsub("|T.-|t", ""):gsub("|", ""))
end

-- pick: optional template index (tests); otherwise random.
function Comm.ShareText(e, pick)
    local tpl = SHARE_TEMPLATES[pick or math.random(#SHARE_TEMPLATES)]
    local dest = ns.Parser.DestNames(e.kind, e.dests, true)
    local where = (dest and dest ~= "?" and dest ~= "") and (" " .. stripCodes(dest)) or ""
    local price = e.priceText and e.priceText ~= "" and (" " .. stripCodes(e.priceText)) or ""
    local who = ns.ShortName(e.seller)
    local seen = "seen " .. ns.FormatAge(time() - (e.seenAt or time())) .. " ago"
    local vals = { who = who, where = where, price = price, seen = seen }
    local text = tpl:gsub("{(%a+)}", vals)
    local line = CHAT_TAG .. " " .. text
    if #line > 250 then line = utf8Truncate(line, 247) .. "..." end
    return line
end

local TRIGGERS = {
    "^!summons?%f[%A]", "^!summs?%f[%A]", "^!sums?%f[%A]", "^!lock%f[%A]", "^!travel%f[%A]", "^!ts%f[%A]",
}

local function onGuildChat(text, sender)
    if text:sub(1, #CHAT_TAG) == CHAT_TAG then
        -- Someone (maybe another TravelShare user) already answered.
        if pendingAutoReply then pendingAutoReply.cancelled = true; pendingAutoReply = nil end
        return
    end
    if not ns.db.settings.autoReply then return end
    if ns.FullName(sender) == ns.Me() then return end
    local lowerText = text:lower() .. " "
    local asked
    for _, t in ipairs(TRIGGERS) do
        if lowerText:find(t) then asked = true; break end
    end
    if not asked then return end
    if GetTime() - lastAutoReply < AUTOREPLY_COOLDOWN then return end
    if not buildChatLines(2) then return end
    if pendingAutoReply then return end

    -- Players currently in a city (fresh first-hand info) answer sooner.
    local delay = 0.5 + math.random() * 2.5
    if not ns.CurrentCity() then delay = delay + 2 end
    local token = {}
    pendingAutoReply = token
    C_Timer.After(delay, function()
        if token.cancelled or pendingAutoReply ~= token then return end
        pendingAutoReply = nil
        local lines = buildChatLines(2)
        if not lines then return end
        lastAutoReply = GetTime()
        for _, l in ipairs(lines) do ns.SendChat(l, "GUILD") end
    end)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("CHAT_MSG_GUILD")
f:SetScript("OnEvent", function(_, event, ...)
    if not ns.db then return end
    if event == "CHAT_MSG_ADDON" then
        local prefix, text, channel, sender = ...
        if ns.IsSecret(prefix, text, channel, sender) then return end
        if prefix ~= PREFIX or channel ~= "GUILD" then return end
        sender = ns.FullName(sender)
        if not sender or sender == ns.Me() then return end
        onAddonMessage(text, sender)
    elseif event == "CHAT_MSG_GUILD" then
        local text, sender = ...
        if ns.IsSecret(text, sender) or type(text) ~= "string" then return end
        onGuildChat(text, sender)
    end
end)

ns.On("LOGIN", function()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    -- Give the guild roster a moment to load, then pull guildmates' caches.
    C_Timer.After(10, function() Comm:RequestSync(false) end)
    -- Housekeeping.
    C_Timer.NewTicker(30, function() ns.Cache:Prune() end)
end)

ns.On("REMOTE_NEW", function(e)
    if not ns.db.settings.notify then return end
    ns.Print(("%s is offering %s: %s %s (via %s)"):format(
        ns.ShortName(e.seller), e.kind == "portal" and "portals" or "summons",
        ns.Parser.DestNames(e.kind, e.dests, true), e.priceText or "", ns.ShortName(e.source)))
end)

-- Exposed for the UI
Comm.BuildChatLines = buildChatLines

-- Queue a guild addon message. key dedupes (one queued message per key); build() makes the text
-- at send time.
function Comm.Send(key, build)
    if not IsInGuild() then return end
    enqueue({ key = key, build = function() return build() end })
end
