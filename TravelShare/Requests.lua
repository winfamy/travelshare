-- TravelShare: players asking for a summon ("WTB summon to Kargath"), for the Sell Summons window
-- and the in-zone alert. Kept locally; not shared with the guild.
--
-- Request: buyer, class, dests {codes}, price, priceText, msg, seenAt, zone (where we heard it), channel

local _, ns = ...

local Requests = {}
ns.Requests = Requests

local function db() return ns.db.requests end
local function ttl() return ns.db.settings.requestTtl or 600 end

function Requests:IsFresh(r, now)
    return r and (now or time()) - r.seenAt < ttl()
end

-- Store or refresh a request. Fires REQUEST_HEARD every time it's posted (the alert has its
-- own per-player cooldown) and REQUEST_NEW for a new ask or a changed one.
function Requests:Upsert(r)
    local old = db()[r.buyer]
    local changed = not old or not self:IsFresh(old) or old.msg ~= r.msg
    db()[r.buyer] = r
    ns.Fire("REQUESTS_CHANGED")
    ns.Fire("REQUEST_HEARD", r)
    if changed then ns.Fire("REQUEST_NEW", r) end
    return changed
end

function Requests:Remove(buyer)
    if db()[buyer] then
        db()[buyer] = nil
        ns.Fire("REQUESTS_CHANGED")
        return true
    end
    return false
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
