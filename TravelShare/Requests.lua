-- TravelShare: players asking for a summon ("WTB summon to Kargath"), for the Sell Summons window
-- and the in-zone alert. Requests heard first-hand are shared with guildmates running
-- TravelShare (Comm.lua), so a warlock out in the world hears about asks in Trade.
--
-- Request: buyer, class, dests {codes}, price, priceText, msg, seenAt, zone (where it was heard),
--          channel, source (the guildmate who heard it; nil when we heard it ourselves),
--          lastAnnounced (when we last sent it to the guild)

local _, ns = ...

local Requests = {}
ns.Requests = Requests

local SAME_SIGHTING = 30   -- a guildmate's copy within this many seconds of ours is the same ask

local removedAt = {}       -- [buyer] = time(): removed or done; older copies from the guild stay out

local function db() return ns.db.requests end
local function ttl() return ns.db.settings.requestTtl or 600 end

function Requests:IsFresh(r, now)
    return r and (now or time()) - r.seenAt < ttl()
end

-- Store or refresh a request. Fires REQUEST_HEARD every time it's posted (the alert has its
-- own per-player cooldown) and REQUEST_NEW for a new ask or a changed one. Requests we heard
-- ourselves also fire LOCAL_REQUEST, which shares them with the guild.
function Requests:Upsert(r)
    local old = db()[r.buyer]
    local changed = not old or not self:IsFresh(old) or old.msg ~= r.msg
    if old and not changed then r.lastAnnounced = r.lastAnnounced or old.lastAnnounced end
    db()[r.buyer] = r
    ns.Fire("REQUESTS_CHANGED")
    ns.Fire("REQUEST_HEARD", r)
    if changed then ns.Fire("REQUEST_NEW", r) end
    if not r.source then ns.Fire("LOCAL_REQUEST", r, changed) end
    return changed
end

-- A request a guildmate heard. Skipped when it's stale, when we already have this ask (or a
-- newer one), or when the player said they were done (or we removed it) after it was posted.
function Requests:UpsertRemote(r)
    if not r or not r.buyer or not self:IsFresh(r) then return false end
    local gone = removedAt[r.buyer]
    if gone and r.seenAt <= gone then return false end
    local old = db()[r.buyer]
    if old and self:IsFresh(old) and old.seenAt >= r.seenAt - SAME_SIGHTING then return false end
    self:Upsert(r)
    return true
end

-- Remove a request (menu, or the player said they're done). Guildmates' older copies of it
-- won't bring it back.
function Requests:Remove(buyer, at)
    removedAt[buyer] = math.max(removedAt[buyer] or 0, at or time())
    if db()[buyer] then
        db()[buyer] = nil
        ns.Fire("REQUESTS_CHANGED")
        return true
    end
    return false
end

-- The player said they're done ("nvm got one") at `at`. Only removes asks posted before then.
-- Heard ourselves (not remote): fires LOCAL_REQUEST_DONE so guildmates drop it too.
function Requests:Done(buyer, at, remote)
    at = at or time()
    local r = db()[buyer]
    if r and r.seenAt > at then return false end
    local removed = self:Remove(buyer, at)
    if removed and not remote then ns.Fire("LOCAL_REQUEST_DONE", buyer, at) end
    return removed
end

function Requests:Get(buyer) return db()[buyer] end

function Requests:Prune()
    local now, any = time(), false
    for k, r in pairs(db()) do
        if not self:IsFresh(r, now) then db()[k] = nil; any = true end
    end
    if any then ns.Fire("REQUESTS_CHANGED") end
end

-- The zone (and sub-zone) the player is standing in, or nil.
function Requests.PlayerZone()
    local zone = GetRealZoneText and GetRealZoneText()
    local sub = GetSubZoneText and GetSubZoneText()
    if ns.IsSecret(zone) or type(zone) ~= "string" or zone == "" then zone = nil end
    if ns.IsSecret(sub) or type(sub) ~= "string" or sub == "" then sub = nil end
    return zone, sub
end

-- Does this request want to go somewhere in `zone`? A destination counts when it is the zone
-- itself, a town or dungeon inside it, or the sub-zone you're standing in.
function Requests.WantsZone(r, zone, sub)
    if not r or not r.dests or not zone then return false end
    local byId = ns.Locations.byId
    for _, id in ipairs(r.dests) do
        local loc = byId[id]
        if loc and (loc.name == zone or loc.zone == zone or (sub and loc.name == sub)) then return true end
    end
    return false
end

-- filter: "all" | "zone" (wants the zone you're in). Newest first.
function Requests:List(filter)
    local now, out = time(), {}
    local zone, sub = Requests.PlayerZone()
    for _, r in pairs(db()) do
        if self:IsFresh(r, now) and (filter ~= "zone" or Requests.WantsZone(r, zone, sub)) then
            out[#out + 1] = r
        end
    end
    table.sort(out, function(a, b)
        if a.seenAt ~= b.seenAt then return a.seenAt > b.seenAt end
        return a.buyer < b.buyer
    end)
    return out
end

function Requests:Count()
    local n, now = 0, time()
    for _, r in pairs(db()) do if self:IsFresh(r, now) then n = n + 1 end end
    return n
end

ns.On("LOGIN", function()
    Requests:Prune()
    C_Timer.NewTicker(30, function() Requests:Prune() end)
end)

-- For tests.
function Requests:_Reset() wipe(removedAt) end
