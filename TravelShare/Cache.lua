-- TravelShare: listing cache (persisted in TravelShareDB.cache).
--
-- Entry fields:
--   seller, class, kind ("portal"|"summon"), dests {codes}, price (copper|nil), priceText,
--   msg, seenAt (local time()), city, channel ("T"|"S"|"Y"),
--   from      = {codes} portals: where the mage said they port from ("port to Org from UC")
--   fromZone  = portals: zone the mage was heard in on a local chat, when they didn't say
--   source    = full name of the player whose cache observed it in a city (you or a guildmate)
--   relayedBy = full name of the guildmate who sent it to you, when different from source

local _, ns = ...

local Cache = {}
ns.Cache = Cache

local function key(seller, kind) return seller .. "|" .. kind end
Cache.Key = key

local function sameList(a, b)
    if (a and #a or 0) ~= (b and #b or 0) then return false end
    for i = 1, #(a or {}) do if a[i] ~= b[i] then return false end end
    return true
end

-- Listing lifetime in seconds; 0 means listings never expire.
function Cache:TTL() return ns.db.settings.ttl or 0 end
function Cache:Forever() return self:TTL() <= 0 end
-- How long close tombstones are kept: as long as listings live, and a week when they never expire.
local TOMB_FOREVER = 7 * 24 * 3600
function Cache:TombKeep() return self:Forever() and TOMB_FOREVER or self:TTL() end

-- Read a portal ad's destinations and start again with this version's parser. Guildmates on
-- older versions (and listings saved by one) can list the start as a destination:
-- "port to Org from UC" -> Orgrimmar, Undercity.
function Cache.Reparse(e)
    if e.kind ~= "portal" or type(e.msg) ~= "string" or e.msg == "" or not ns.Parser then return end
    local r = ns.Parser.Parse(e.msg, "MAGE", false)
    if not r or r.closed or r.kind ~= "portal" then return end
    if #r.dests == 0 and not r.from then return end
    e.dests = r.dests
    if r.from then e.from, e.fromZone = r.from, nil end
end

-- Older versions on WoW Forever saved first names only ("Panduh", or yours as "Fs"). Complete
-- them from the guildmate who relayed the listing, or from your own full name.
function Cache:RepairNames()
    local me, short = ns.Me(), UnitName and UnitName("player")
    for _, e in pairs(ns.db.cache) do
        Cache.Reparse(e)
        -- 1.1.0 took trade chat as local; it's shared by every capital, so the zone is a guess.
        if e.channel == "T" then e.fromZone = nil end
        if e.source then
            if e.relayedBy then e.source = ns.CompleteName(e.source, e.relayedBy) end
            if me and e.source == short then e.source = me end
            if e.relayedBy == e.source then e.relayedBy = nil end
        end
    end
end

function Cache:IsFresh(e, now)
    if not e then return false end
    if self:Forever() then return true end
    return ((now or time()) - e.seenAt) <= self:TTL()
end

-- Insert or refresh a listing.
--   isLocal:   observed by this client in a city
--   relayedBy: guildmate who sent it (remote only)
-- Returns true if the cache changed.
function Cache:Upsert(entry, isLocal, relayedBy)
    local now = time()
    if not self:IsFresh(entry, now) then return false end
    if entry.seenAt > now + 60 then entry.seenAt = now end -- clamp nonsense from clock skew
    if not isLocal then Cache.Reparse(entry) end

    local k = key(entry.seller, entry.kind)
    if self:IsHidden(entry, k, isLocal) then return false end
    local tomb = ns.db.closed[k]
    if tomb and entry.seenAt <= tomb then return false end

    local cache = ns.db.cache
    local old = cache[k]
    if old then
        -- Remote data must be strictly newer (2s slack for age rounding over the wire).
        if not isLocal and old.seenAt >= entry.seenAt - 2 then return false end
        if isLocal and old.seenAt > entry.seenAt then return false end
        -- A repeat ad that omits details keeps what we already learned.
        if (not entry.dests or #entry.dests == 0) and old.dests and #old.dests > 0 then entry.dests = old.dests end
        if entry.price == nil and entry.priceText == nil then
            entry.price, entry.priceText = old.price, old.priceText
        end
        entry.class = entry.class or old.class
        if not entry.from and not entry.fromZone then entry.from, entry.fromZone = old.from, old.fromZone end
    end

    entry.dests = entry.dests or {}
    if not isLocal and relayedBy and relayedBy ~= entry.source then
        entry.relayedBy = relayedBy
    else
        entry.relayedBy = nil
    end

    local isNew = old == nil
    local detailsChanged = isNew or not sameList(old.dests, entry.dests) or old.price ~= entry.price
        or old.priceText ~= entry.priceText

    entry.lastAnnounced = old and old.lastAnnounced or nil
    cache[k] = entry
    if tomb then ns.db.closed[k] = nil end

    ns.Fire("CACHE_CHANGED")
    if isLocal then
        ns.Fire("LOCAL_OBSERVED", entry, detailsChanged)
    elseif isNew then
        ns.Fire("REMOTE_NEW", entry)
    end
    return true
end

-- Seller announced they're done. kind may be nil to close both portal and summon listings.
function Cache:Close(seller, kind, at, isLocal)
    local kinds = kind and { kind } or { "portal", "summon" }
    local changed = false
    for _, kd in ipairs(kinds) do
        local k = key(seller, kd)
        local e = ns.db.cache[k]
        if e and e.seenAt <= at then
            ns.db.cache[k] = nil
            ns.db.closed[k] = at
            changed = true
            if isLocal then ns.Fire("LOCAL_CLOSED", seller, kd, at) end
        elseif not e and not isLocal then
            -- Remember the close so stale relays don't resurrect it.
            local t = ns.db.closed[k]
            if not t or t < at then ns.db.closed[k] = at end
        end
    end
    if changed then ns.Fire("CACHE_CHANGED") end
    return changed
end

-- Hidden ads (middle-click): ns.db.hidden[seller|kind] = { [ad text] = last time it was blocked }.
-- The same seller posting the exact same text stays hidden, from chat and from guild syncs.
-- A different ad from them shows as usual. An ad text is forgotten a day after it was last seen.
local HIDE_KEEP = 24 * 3600
local WIRE_PREFIX_MIN = 100 -- guild messages can cut long ad text short; match on a long prefix

local function adText(s)
    s = tostring(s or ""):gsub("[\t\r\n%z]", " ")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
Cache.AdText = adText

function Cache:IsHidden(entry, k, isLocal)
    local texts = ns.db.hidden[k or key(entry.seller, entry.kind)]
    if not texts then return false end
    local msg = adText(entry.msg)
    if msg == "" then return false end
    local hit = texts[msg] and msg
    if not hit and not isLocal and #msg >= WIRE_PREFIX_MIN then
        for t in pairs(texts) do
            if #t > #msg and t:sub(1, #msg) == msg then hit = t; break end
        end
    end
    if not hit then return false end
    texts[hit] = math.max(texts[hit], math.min(entry.seenAt or 0, time()))
    return true
end

-- You removed a listing yourself (middle-click). Only your cache changes; nothing is sent to the
-- guild. The seller's ad text is hidden from then on (see above). The tombstone also makes copies
-- of that sighting bounce off; a few seconds of slack cover age rounding over the wire.
local REMOVE_SLACK = 5
function Cache:Remove(seller, kind)
    local k = key(seller, kind)
    local e = ns.db.cache[k]
    if not e then return false end
    ns.db.cache[k] = nil
    local msg = adText(e.msg)
    if msg ~= "" then
        local texts = ns.db.hidden[k] or {}
        ns.db.hidden[k] = texts
        texts[msg] = time()
    end
    local at = time() + REMOVE_SLACK
    local t = ns.db.closed[k]
    if not t or t < at then ns.db.closed[k] = at end
    ns.Fire("CACHE_CHANGED")
    return true
end

function Cache:Prune()
    local now, ttl, forever = time(), self:TTL(), self:Forever()
    local changed = false
    for k, e in pairs(ns.db.cache) do
        if type(e) ~= "table" or not e.seenAt or (not forever and now - e.seenAt > ttl) then
            ns.db.cache[k] = nil
            changed = true
        end
    end
    for k, t in pairs(ns.db.closed) do
        if now - t > self:TombKeep() then ns.db.closed[k] = nil end
    end
    for k, texts in pairs(ns.db.hidden) do
        for msg, t in pairs(texts) do
            if now - t > HIDE_KEEP then texts[msg] = nil end
        end
        if not next(texts) then ns.db.hidden[k] = nil end
    end
    if changed then ns.Fire("CACHE_CHANGED") end
end

function Cache:Get(seller, kind) return ns.db.cache[key(seller, kind)] end

-- Sorting -------------------------------------------------------------------

-- Priced listings first (by price), then "tips", then unknown. Ties: most recent first.
local function priceRank(e)
    if e.price then return 0, e.price end
    if e.priceText == "tips" then return 1, 0 end
    return 2, 0
end

local comparators = {
    price = function(a, b, asc)
        local ra, pa = priceRank(a)
        local rb, pb = priceRank(b)
        if ra ~= rb then return ra < rb end
        if pa ~= pb then if asc then return pa < pb else return pa > pb end end
        return a.seenAt > b.seenAt
    end,
    seen = function(a, b, asc)
        if a.seenAt ~= b.seenAt then if asc then return a.seenAt > b.seenAt else return a.seenAt < b.seenAt end end
        return a.seller < b.seller
    end,
    seller = function(a, b, asc)
        if a.seller ~= b.seller then if asc then return a.seller < b.seller else return a.seller > b.seller end end
        return a.kind < b.kind
    end,
    kind = function(a, b, asc)
        if a.kind ~= b.kind then -- summons before portals when ascending
            if asc then return a.kind == "summon" else return a.kind == "portal" end
        end
        local ra, pa = priceRank(a)
        local rb, pb = priceRank(b)
        if ra ~= rb then return ra < rb end
        return pa < pb
    end,
    source = function(a, b, asc)
        local sa, sb = a.source or "", b.source or ""
        if sa ~= sb then if asc then return sa < sb else return sa > sb end end
        return a.seenAt > b.seenAt
    end,
}
Cache.SORT_KEYS = comparators

-- filter: "all" | "portal" | "summon" | "mine"
function Cache:List(filter, sortKey, asc)
    local now, out = time(), {}
    local me = ns.Me()
    for _, e in pairs(ns.db.cache) do
        if self:IsFresh(e, now) then
            if filter == nil or filter == "all" or e.kind == filter or (filter == "mine" and e.source == me) then
                out[#out + 1] = e
            end
        end
    end
    local cmp = comparators[sortKey or "price"] or comparators.price
    if asc == nil then asc = true end
    table.sort(out, function(a, b) return cmp(a, b, asc) end)
    return out
end

function Cache:Count()
    local n, mine, now, me = 0, 0, time(), ns.Me()
    for _, e in pairs(ns.db.cache) do
        if self:IsFresh(e, now) then
            n = n + 1
            if e.source == me then mine = mine + 1 end
        end
    end
    return n, mine
end
