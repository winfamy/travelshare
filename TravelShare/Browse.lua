-- TravelShare: turns the cache into a folder tree for the main window.
--
--   Portals            > From <where you are>   (portals leaving from your zone or city, first)
--                      > city                  (every other portal, by destination)
--   Raids / Dungeons   > instance
--   World bosses       > boss
--   Capital cities     > city            (summons to a capital)
--   Eastern Kingdoms   > zone            (towns are filed under their zone)
--   Kalimdor           > zone
--   Events             > event
--   No destination given                 (no sub-folders)
--
-- A listing with several destinations appears in each matching folder.

local _, ns = ...

local B = {}
ns.Browse = B

B.REGIONS = {
    { key = "all",     label = "All" },
    { key = "raid",    label = "Raids" },
    { key = "dungeon", label = "Dungeons" },
    { key = "ek",      label = "E. Kingdoms" },
    { key = "kal",     label = "Kalimdor" },
    { key = "city",    label = "Cities" },
}

local UNSPECIFIED = "Unspecified"

-- Where you are now: the capital you're in, else the zone name. nil when unknown.
function B.Here()
    local _, city = ns.CurrentCity()
    if city then return city end
    local zone = GetRealZoneText and GetRealZoneText()
    if type(zone) ~= "string" or zone == "" or ns.IsSecret(zone) then return nil end
    return zone
end

-- True when a portal listing leaves from `here`: the place the mage named ("from UC"), or the
-- zone they were heard in on a local chat.
function B.LeavesFrom(e, here)
    if e.kind ~= "portal" or not here then return false end
    local h = here:lower()
    if e.from and #e.from > 0 then
        for _, id in ipairs(e.from) do
            local loc = ns.Locations.byId[id]
            if loc and loc.name:lower() == h then return true end
        end
        return false
    end
    return type(e.fromZone) == "string" and e.fromZone:lower() == h
end

function B.HereLabel(here) return "From " .. here .. " (you're here)" end

-- Where a listing is filed: list of { group = ..., sub = ... | nil }. here = B.Here() (optional):
-- portals leaving from there go only in the "From <here>" folder.
function B.Placements(e, here)
    local L = ns.Locations
    local out, seen = {}, {}
    local function put(group, sub, loc)
        local k = group .. "|" .. (sub or "")
        local p = seen[k]
        if not p then
            p = { group = group, sub = sub, locs = {} }
            seen[k] = p
            out[#out + 1] = p
        end
        if loc then p.locs[#p.locs + 1] = loc end
    end
    local dests = e.dests or {}
    if e.kind == "portal" and B.LeavesFrom(e, here) then
        put("portal", B.HereLabel(here), L.ByName(here))
        local p = out[1]
        p.here = true
        for _, id in ipairs(dests) do
            local loc = L.byId[id]
            if loc then p.locs[#p.locs + 1] = loc end
        end
    elseif e.kind == "portal" then
        for _, id in ipairs(dests) do
            if id == "ALL" then
                put("portal", "All cities")
            else
                local loc = L.byId[id]
                put("portal", loc and loc.name or id, loc)
            end
        end
        if #out == 0 then put("portal", UNSPECIFIED) end
    else
        for _, id in ipairs(dests) do
            local loc = L.byId[id]
            if not loc then
                -- id from a newer version we don't know yet
                put("none", nil)
            elseif loc.group == "ek" or loc.group == "kal" or loc.group == "isle" then
                put(loc.group, loc.zone, loc)
            else
                put(loc.group, loc.name, loc)
            end
        end
        if #out == 0 then put("none", nil) end
    end
    return out
end

local function regionAllows(region, group)
    if not region or region == "all" then return true end
    if region == "city" then return group == "city" or group == "portal" end
    return group == region
end

local function entryMatches(e, q)
    if q == "" then return true end
    if ns.ShortName(e.seller):lower():find(q, 1, true) then return true end
    if (e.msg or ""):lower():find(q, 1, true) then return true end
    for _, id in ipairs(e.dests or {}) do
        if ns.Locations.QueryMatches(ns.Locations.byId[id], q) then return true end
    end
    return false
end

local function placementMatches(p, q)
    if q == "" then return true end
    local label = ns.Locations.GROUP_LABELS[p.group] or p.group
    if label:lower():find(q, 1, true) or (p.sub and p.sub:lower():find(q, 1, true)) then return true end
    -- The specific places filed here, including their nicknames ("zf", "xr", "lhc").
    for _, loc in ipairs(p.locs or {}) do
        if ns.Locations.QueryMatches(loc, q) then return true end
    end
    return false
end

local function subLess(a, b)
    if (a.here or false) ~= (b.here or false) then return a.here == true end
    if a.label == UNSPECIFIED then return false end
    if b.label == UNSPECIFIED then return true end
    return a.label < b.label
end

-- opts: filter, region, query, sortKey, sortAsc, collapsed (set of keys), here (B.Here())
-- Returns rows, matchedCount. Row kinds:
--   { kind = "group", key, group, label, count, minPrice, collapsed }
--   { kind = "sub",   key, group, label, count, minPrice, collapsed, here }
--   { kind = "entry", entry, level }   level 1 = directly under a group, 2 = under a sub-folder
function B.Build(opts)
    local q = (opts.query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local searching = q ~= ""
    local collapsed = opts.collapsed or {}
    local entries = ns.Cache:List(opts.filter, opts.sortKey, opts.sortAsc)

    local groups = {}   -- group -> { entries = {}, seen = {}, subs = {label -> sub}, minPrice }
    local matched, matchedSeen = 0, {}

    for _, e in ipairs(entries) do
        if entryMatches(e, q) then
            local places = B.Placements(e, opts.here)
            -- If the query names a place, only file the listing under folders that match it,
            -- unless the query matched the seller/message rather than a folder.
            local anyPlace = false
            if searching then
                for _, p in ipairs(places) do if placementMatches(p, q) then anyPlace = true end end
            end
            for _, p in ipairs(places) do
                if regionAllows(opts.region, p.group) and (not anyPlace or placementMatches(p, q)) then
                    local g = groups[p.group]
                    if not g then
                        g = { entries = {}, seen = {}, subs = {}, count = 0 }
                        groups[p.group] = g
                    end
                    if not g.seen[e] then
                        g.seen[e] = true
                        g.count = g.count + 1
                        if e.price and (not g.minPrice or e.price < g.minPrice) then g.minPrice = e.price end
                    end
                    if p.sub then
                        local s = g.subs[p.sub]
                        if not s then
                            s = { label = p.sub, entries = {}, count = 0, here = p.here }
                            g.subs[p.sub] = s
                        end
                        s.entries[#s.entries + 1] = e
                        s.count = s.count + 1
                        if e.price and (not s.minPrice or e.price < s.minPrice) then s.minPrice = e.price end
                    else
                        g.entries[#g.entries + 1] = e
                    end
                    if not matchedSeen[e] then matchedSeen[e] = true; matched = matched + 1 end
                end
            end
        end
    end

    local rows = {}
    for _, gk in ipairs(ns.Locations.GROUP_ORDER) do
        local g = groups[gk]
        if g then
            local key = "g:" .. gk
            local isCollapsed = not searching and collapsed[key] or false
            rows[#rows + 1] = {
                kind = "group", key = key, group = gk, label = ns.Locations.GROUP_LABELS[gk] or gk,
                count = g.count, minPrice = g.minPrice, collapsed = isCollapsed,
            }
            if not isCollapsed then
                for _, e in ipairs(g.entries) do rows[#rows + 1] = { kind = "entry", entry = e, level = 1 } end
                local subs = {}
                for _, s in pairs(g.subs) do subs[#subs + 1] = s end
                table.sort(subs, subLess)
                for _, s in ipairs(subs) do
                    local skey = "s:" .. gk .. "|" .. s.label
                    local subCollapsed = not searching and collapsed[skey] or false
                    rows[#rows + 1] = {
                        kind = "sub", key = skey, group = gk, label = s.label, here = s.here,
                        count = s.count, minPrice = s.minPrice, collapsed = subCollapsed,
                    }
                    if not subCollapsed then
                        for _, e in ipairs(s.entries) do rows[#rows + 1] = { kind = "entry", entry = e, level = 2 } end
                    end
                end
            end
        end
    end
    return rows, matched
end

-- Keys of every folder currently in the tree (for "Collapse all").
function B.FolderKeys(opts)
    local saved = opts.collapsed
    opts.collapsed = {}
    local rows = B.Build(opts)
    opts.collapsed = saved
    local keys = {}
    for _, r in ipairs(rows) do
        if r.kind ~= "entry" then keys[#keys + 1] = r.key end
    end
    return keys
end
