-- Smoke test: build the main and settings windows against a permissive fake frame API and
-- exercise refreshes, sorting, filters, scrolling and every settings control.
-- Catches nil references and bad arithmetic in UI code; it does not check visuals.

local pass, fail = 0, 0
local function check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. name .. (detail and (" - " .. tostring(detail)) or "")) end
end

-------------------------------------------------------------------------------
-- Permissive widget stub
-------------------------------------------------------------------------------
local allFrames = {}
local widget
local NUMERIC = { GetHeight = 1, GetWidth = 1, GetStringHeight = 1, GetStringWidth = 1, GetValue = 1,
    GetEffectiveScale = 1, GetScale = 1, GetID = 1, GetFrameLevel = 1 }

widget = function(kind)
    local w = { scripts = {}, shown = true, kind = kind, events = {}, value = 0, h = 0 }
    allFrames[#allFrames + 1] = w
    return setmetatable(w, { __index = function(_, k)
        -- Only method-style names (Capitalised) are API; data fields stay nil like on real frames.
        if type(k) ~= "string" or not k:match("^%u") then return nil end
        if k == "SetScript" then return function(self, n, f) self.scripts[n] = f end end
        if k == "GetScript" then return function(self, n) return self.scripts[n] end end
        if k == "HookScript" then return function(self, n, f)
            local old = self.scripts[n]
            self.scripts[n] = old and function(...) old(...); f(...) end or f
        end end
        if k == "RegisterEvent" then return function(self, e) self.events[e] = true end end
        if k == "Show" then return function(self)
            local was = self.shown
            self.shown = true
            if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
        end end
        if k == "Hide" then return function(self) self.shown = false end end
        if k == "IsShown" or k == "IsVisible" then return function(self) return self.shown end end
        if k == "SetShown" then return function(self, v) if v then self:Show() else self:Hide() end end end
        if k == "IsEnabled" then return function(self) return rawget(self, "_enabled") ~= false end end
        if k == "SetEnabled" then return function(self, v) rawset(self, "_enabled", v and true or false) end end
        if k == "SetHeight" then return function(self, v) self.h = v end end
        if k == "SetSize" then return function(self, _, hh) self.h = hh end end
        if k == "GetHeight" then return function(self) return self.h or 0 end end
        if k == "SetValue" then return function(self, v)
            self.value = v
            if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end
        end end
        if k == "GetValue" then return function(self) return self.value end end
        if k == "GetThumbTexture" then return function(self) self._thumb = self._thumb or widget("Texture"); return self._thumb end end
        if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
        if k == "GetCenter" then return function() return 0, 0 end end
        if k:match("^Create") then return function(_, ...) return widget(k) end end
        if NUMERIC[k] then return function() return 0 end end
        return function() end
    end })
end

local function fire(event, ...)
    for _, f in ipairs(allFrames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

-------------------------------------------------------------------------------
-- WoW API stubs
-------------------------------------------------------------------------------
local clock = 2000000
function time() return math.floor(clock) end
function GetTime() return clock end
function CreateFrame(kind) return widget(kind) end
UIParent, Minimap = widget(), widget()
C_Timer = { After = function(_, fn) fn() end, NewTicker = function() return { Cancel = function() end } end }
C_ChatInfo = { RegisterAddonMessagePrefix = function() end, SendAddonMessage = function() return 0 end }
C_AddOns = { GetAddOnMetadata = function() return "test" end }
C_Map = { GetBestMapForUnit = function() return 1454 end }
function GetNormalizedRealmName() return "Realm" end
function UnitName() return "Me" end
function UnitClass() return "Mage", "MAGE" end
function Ambiguate(n) return (n:match("^[^-]+")) end
function GetPlayerInfoByGUID(g) return g, g end
function GetRealZoneText() return "Orgrimmar" end
function IsInGuild() return true end
function GetChannelName() return 0 end
function GetCoinTextureString(c) return c .. "c" end
function GetCursorPosition() return 0, 0 end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function geterrorhandler() return function(e) error(e) end end
function tinsert(t, v) table.insert(t, v) end
function SendChatMessage() end
GameTooltip = widget()
GameTooltip_Hide = function() end
RAID_CLASS_COLORS = { MAGE = { r = 0.4, g = 0.8, b = 1 }, WARLOCK = { r = 0.6, g = 0.5, b = 0.9 } }
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
UISpecialFrames = {}
SlashCmdList = {}
TRADE = "Trade"
Settings = {
    RegisterCanvasLayoutCategory = function() return { GetID = function() return 1 end } end,
    RegisterAddOnCategory = function() end,
}

-------------------------------------------------------------------------------
-- Load everything listed in the TOC
-------------------------------------------------------------------------------
local ns = {}
local files = {}
for line in io.lines("TravelShare/TravelShare.toc") do
    if line:match("%.lua%s*$") then files[#files + 1] = line:match("^%s*(.-)%s*$") end
end
check("toc lists files", #files >= 8, #files)
for _, file in ipairs(files) do
    local chunk, err = loadfile("TravelShare/" .. file)
    check("load " .. file, chunk ~= nil, err)
    if chunk then chunk("TravelShare", ns) end
end

local ok, err = pcall(function()
    fire("ADDON_LOADED", "TravelShare")
    fire("PLAYER_LOGIN")
end)
check("login", ok, err)

-- Some listings
local function trade(text, sender, class)
    fire("CHAT_MSG_CHANNEL", text, sender, "", "2. Trade", "", "", 2, 2, "Trade", 0, 1, class)
end
for i = 1, 20 do trade(("WTS ports to SW %dg"):format(i), "Mage" .. string.char(64 + i), "MAGE") end
trade("Summons to BRD tips", "Lockie", "WARLOCK")
trade("Summons to MC", "Lockless", "WARLOCK")
trade("WTS Kargath Summons 1g PST", "Badlock", "WARLOCK")
trade("WTS summons Gadgetzan / ZF 2g", "Sandlock", "WARLOCK")
trade("WTS summons, whisper me where", "Vaguelock", "WARLOCK")

-------------------------------------------------------------------------------
-- Folder tree (Browse)
-------------------------------------------------------------------------------
local function build(o)
    o = o or {}
    return ns.Browse.Build({ filter = o.filter or "all", region = o.region or "all", query = o.query or "",
        sortKey = "price", sortAsc = true, collapsed = o.collapsed or {}, here = o.here })
end
local function find(rowsList, kind, label, group)
    for i, r in ipairs(rowsList) do
        if r.kind == kind and r.label == label and (not group or r.group == group) then return i, r end
    end
end
local function entriesAfter(rowsList, i)
    local out = {}
    for j = i + 1, #rowsList do
        if rowsList[j].kind ~= "entry" then break end
        out[#out + 1] = ns.ShortName(rowsList[j].entry.seller)
    end
    return out
end

do
    local t = build()
    local gi = find(t, "group", "Eastern Kingdoms")
    local si = find(t, "sub", "Badlands", "ek")
    check("Kargath filed under Eastern Kingdoms > Badlands", gi and si and si > gi)
    check("Kargath seller in Badlands folder", si and entriesAfter(t, si)[1] == "Badlock", si and table.concat(entriesAfter(t, si), ","))
    local _, ports = find(t, "group", "Portals")
    check("portals folder counts sellers", ports and ports.count == 20, ports and ports.count)
    local _, sw = find(t, "sub", "Stormwind", "portal")
    check("cheapest price on folder", sw and sw.minPrice == 10000, sw and sw.minPrice)
    local zi = find(t, "sub", "Zul'Farrak", "dungeon")
    local tz = find(t, "sub", "Tanaris", "kal")
    check("multi-destination listing in both folders", zi and tz)
    check("no-destination folder", find(t, "group", "No destination given") ~= nil)
    -- Group order: summon folders first (Raids, Dungeons, ..., No destination), Portals last
    local order = {}
    for _, r in ipairs(t) do if r.kind == "group" then order[#order + 1] = r.group end end
    check("group order", table.concat(order, ",") == "raid,dungeon,ek,kal,none,portal", table.concat(order, ","))

    -- Search by town, zone, nickname, seller
    local s1 = build({ query = "kargath" })
    check("search town", find(s1, "sub", "Badlands") and not find(s1, "group", "Portals"))
    local s2 = build({ query = "badlands" })
    check("search zone", find(s2, "sub", "Badlands") ~= nil)
    local s3 = build({ query = "zf" })
    check("search nickname shows only matching folder", find(s3, "sub", "Zul'Farrak") and not find(s3, "sub", "Tanaris"))
    local s4 = build({ query = "sandlock" })
    check("search seller shows all their folders", find(s4, "sub", "Zul'Farrak") and find(s4, "sub", "Tanaris"))
    local s5 = build({ query = "nowhere-at-all" })
    check("search no match", #s5 == 0)

    -- Region chips
    local r1 = build({ region = "dungeon" })
    local groups = {}
    for _, r in ipairs(r1) do if r.kind == "group" then groups[#groups + 1] = r.group end end
    check("region filter", table.concat(groups, ",") == "dungeon", table.concat(groups, ","))
    local r2 = build({ region = "city" })
    check("cities region includes portals", find(r2, "group", "Portals") ~= nil)

    -- Type filter
    local f1 = build({ filter = "summon" })
    check("summon filter hides portals", not find(f1, "group", "Portals"))

    -- Collapsing
    local c1 = build({ collapsed = { ["g:ek"] = true } })
    local ci, crow = find(c1, "group", "Eastern Kingdoms")
    check("collapsed group hides children", crow and crow.collapsed and c1[ci + 1].kind == "group")
    local c2 = build({ collapsed = { ["s:ek|Badlands"] = true } })
    local bi = find(c2, "sub", "Badlands")
    check("collapsed sub hides entries", bi and (not c2[bi + 1] or c2[bi + 1].kind ~= "entry"))
    local c3 = build({ query = "kargath", collapsed = { ["g:ek"] = true } })
    check("search opens collapsed folders", #entriesAfter(c3, (find(c3, "sub", "Badlands"))) == 1)
end

-- Portals leaving from where you are get their own folder, first under Portals.
ok, err = pcall(function()
    local now, added = time(), {}
    local function put(seller, t)
        t.seller, t.kind, t.seenAt, t.class, t.msg = seller, "portal", now, "MAGE", "test"
        local k = ns.Cache.Key(seller, "portal")
        ns.db.cache[k] = t
        added[#added + 1] = k
    end
    put("Hereone", { from = { "UC" }, dests = { "ORG" }, price = 100 })     -- said "from UC"
    put("Heretwo", { fromZone = "Undercity", dests = { "TB" }, price = 200 }) -- heard in UC
    put("Elsewhere", { fromZone = "Stormwind City", dests = { "IF" } })
    put("Saidorg", { from = { "ORG" }, fromZone = nil, dests = { "UC" } })   -- named origin wins

    local B = ns.Browse
    assert(B.LeavesFrom(ns.db.cache[added[1]], "Undercity"), "from code")
    assert(B.LeavesFrom(ns.db.cache[added[2]], "undercity"), "fromZone, any case")
    assert(not B.LeavesFrom(ns.db.cache[added[3]], "Undercity"), "other zone")
    assert(not B.LeavesFrom(ns.db.cache[added[4]], "Undercity"), "other named origin")
    assert(not B.LeavesFrom({ kind = "summon", fromZone = "Undercity" }, "Undercity"), "summons never")
    assert(not B.LeavesFrom(ns.db.cache[added[1]], nil), "unknown location")

    local t = build({ here = "Undercity" })
    local gi = find(t, "group", "Portals")
    local hi, hrow = find(t, "sub", "From Undercity (you're here)", "portal")
    assert(gi and hi == gi + 1, "here folder is first under Portals: " .. tostring(hi) .. " vs " .. tostring(gi))
    assert(hrow.here and hrow.count == 2, "here folder count " .. tostring(hrow and hrow.count))
    local names = entriesAfter(t, hi)
    table.sort(names)
    assert(table.concat(names, ",") == "Hereone,Heretwo", table.concat(names, ","))
    -- Those listings aren't repeated in the destination folders below.
    for _, r in ipairs(t) do
        if r.kind == "entry" and r.level == 2 and r ~= t[hi + 1] and r ~= t[hi + 2] then
            local n = ns.ShortName(r.entry.seller)
            assert(n ~= "Hereone" and n ~= "Heretwo", n .. " listed twice")
        end
    end
    local _, ifr = find(t, "sub", "Ironforge", "portal")
    assert(ifr, "other portals still filed by destination")
    -- Search for the destination still finds a listing in the here folder.
    local s1 = build({ here = "Undercity", query = "thunder" })
    local si = find(s1, "sub", "From Undercity (you're here)", "portal")
    assert(si and entriesAfter(s1, si)[1] == "Heretwo", "search by destination")
    -- Collapsing it works like any folder.
    local c = build({ here = "Undercity", collapsed = { ["s:portal|From Undercity (you're here)"] = true } })
    local ci = find(c, "sub", "From Undercity (you're here)", "portal")
    assert(ci and (not c[ci + 1] or c[ci + 1].kind ~= "entry"), "collapsible")
    -- Without a location there's no here folder.
    assert(not find(build(), "sub", "From Undercity (you're here)"), "no here without location")
    -- B.Here: capital name, else the zone.
    assert(B.Here() == "Orgrimmar", tostring(B.Here()))
    local realMap, realZone = C_Map.GetBestMapForUnit, GetRealZoneText
    C_Map.GetBestMapForUnit = function() return 99999 end
    GetRealZoneText = function() return "Tanaris" end
    assert(B.Here() == "Tanaris", tostring(B.Here()))
    C_Map.GetBestMapForUnit, GetRealZoneText = realMap, realZone

    for _, k in ipairs(added) do ns.db.cache[k] = nil end
end)
check("portals from where you are", ok, err)

-------------------------------------------------------------------------------
-- Main window
-------------------------------------------------------------------------------
ok, err = pcall(function() ns.UI:Toggle() end)
check("open main window", ok, err)
local main = ns.UI:Frame()
check("main window shown", main and main:IsShown())
ok, err = pcall(function()
    main.scripts.OnMouseUp(main, "LeftButton")
    assert(main:IsShown(), "left click keeps it open")
    main.scripts.OnMouseUp(main, "RightButton")
    assert(not main:IsShown(), "right click on window closes")
    ns.UI:Toggle()
    main.bar.scripts.OnMouseUp(main.bar, "RightButton")
    assert(not main:IsShown(), "right click on title bar closes")
    ns.UI:Toggle()
    assert(main:IsShown(), "reopened")
end)
check("right-click closes main window", ok, err)

ok, err = pcall(function()
    for _, key in ipairs({ "price", "seen", "seller", "kind", "source" }) do
        ns.db.settings.sortKey = key
        ns.db.settings.sortAsc = not ns.db.settings.sortAsc
        ns.UI:Refresh()
    end
    for _, f in ipairs({ "all", "portal", "summon", "mine" }) do
        ns.db.settings.filter = f
        ns.UI:Refresh()
    end
    ns.db.settings.filter = "all"
    for _, rg in ipairs(ns.Browse.REGIONS) do
        ns.db.settings.region = rg.key
        ns.UI:Refresh()
    end
    ns.db.settings.region = "all"
    ns.UI:SetSearch("kargath")
    ns.UI:SetSearch("zzz no match")
    ns.UI:SetSearch("")
    -- Tick the OnUpdate (age refresh)
    main.scripts.OnUpdate(main, 1.5)
end)
check("sort / filter / tick", ok, err)

-- Exercise every scripted widget handler (clicks, hovers, wheel) we created.
ok, err = pcall(function()
    for _, f in ipairs(allFrames) do
        for _, name in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp", "OnMouseWheel" }) do
            local fn = f.scripts[name]
            if fn then fn(f, name == "OnMouseWheel" and -1 or nil) end
        end
    end
end)
check("hover / wheel handlers", ok, err)

ok, err = pcall(function()
    -- Left-click opens a whisper; right-click opens the menu and never invites.
    ChatFrameUtil = { SendTell = function() end }
    local tells, invites, sent = 0, 0, {}
    ChatFrameUtil.SendTell = function() tells = tells + 1 end
    C_PartyInfo = { InviteUnit = function() invites = invites + 1 end }
    InviteUnit = C_PartyInfo.InviteUnit
    C_ChatInfo.SendChatMessage = function(msg, chatType, _, target) sent[#sent + 1] = { msg, chatType, target } end
    local entryRow
    for _, f in ipairs(allFrames) do
        local node = rawget(f, "node")
        if f.scripts.OnClick and node and node.kind == "entry" and node.entry.kind == "summon" then
            entryRow = entryRow or f
        end
    end
    assert(entryRow, "no summon row")
    local seller = rawget(entryRow, "node").entry.seller
    entryRow.scripts.OnClick(entryRow, "LeftButton")
    assert(tells == 1, "left-click whispers")
    entryRow.scripts.OnClick(entryRow, "RightButton")
    local menu = ns.UI:RowMenu()
    assert(menu and menu:IsShown(), "right-click opens the menu")
    assert(invites == 0 and tells == 1 and #sent == 0, "right-click alone does nothing else")
    assert(rawget(menu, "seller") == seller, "menu remembers the seller")
    -- Item 1: whisper "inv"
    local items = rawget(menu, "items")
    assert(#items == 3, "three menu items")
    assert(items[3]:IsShown(), "share item shown for a summon")
    items[1].scripts.OnClick(items[1])
    assert(#sent == 1 and sent[1][1] == "inv" and sent[1][2] == "WHISPER" and sent[1][3] == seller,
        "whisper inv sent to seller")
    assert(not menu:IsShown(), "menu closes after a choice")
    -- Item 2: open whisper
    entryRow.scripts.OnClick(entryRow, "RightButton")
    items[2].scripts.OnClick(items[2])
    assert(tells == 2 and #sent == 1, "open whisper")
    -- Clicking outside closes it
    entryRow.scripts.OnClick(entryRow, "RightButton")
    rawget(menu, "catcher").scripts.OnClick()
    assert(not menu:IsShown(), "outside click closes")
    -- Item 3: share this summon in guild chat
    entryRow.scripts.OnClick(entryRow, "RightButton")
    items[3].scripts.OnClick(items[3])
    local last = sent[#sent]
    assert(#sent == 2 and last[2] == "GUILD" and last[1]:find("^%[TravelShare%] ")
        and last[1]:find(ns.ShortName(seller), 1, true) and #last[1] <= 255, "share in guild chat: " .. tostring(last and last[1]))
    -- Portal listings don't offer it
    local portalEntry
    for _, e in ipairs(ns.Cache:List("portal")) do portalEntry = portalEntry or e end
    assert(portalEntry, "no portal listing")
    ns.UI.OpenRowMenu(portalEntry)
    assert(items[3]:IsShown() and rawget(items[3], "_enabled") == false, "share greyed out for portals")
    assert(not ns.Comm:ShareListing(portalEntry) and #sent == 2, "portals never posted")
    -- Right-click the share item: party chat or copy the text.
    local summonEntry = rawget(entryRow, "node").entry
    ns.UI.OpenRowMenu(summonEntry)
    items[3].scripts.OnClick(items[3], "RightButton")
    assert(menu:IsShown() and #sent == 2, "right-click on share opens its menu without posting")
    assert(rawget(items[1], "item").label:find("party") and items[2]:IsShown() and not items[3]:IsShown(),
        "share menu: party + copy only")
    IsInGroup = function() return false end
    ns.UI.OpenRowMenu(summonEntry); items[3].scripts.OnClick(items[3], "RightButton")
    assert(rawget(items[1], "_enabled") == false, "party greyed out outside a group")
    IsInGroup = function() return true end
    ns.UI.OpenRowMenu(summonEntry); items[3].scripts.OnClick(items[3], "RightButton")
    clock = clock + 10
    items[1].scripts.OnClick(items[1], "LeftButton")
    last = sent[#sent]
    assert(#sent == 3 and last[2] == "PARTY" and last[1]:find("^%[TravelShare%] "), "shared in party chat")
    -- Copy text: shows the exact line, selected, without sending anything.
    ns.UI.OpenRowMenu(summonEntry); items[3].scripts.OnClick(items[3], "RightButton")
    items[2].scripts.OnClick(items[2], "LeftButton")
    local box = ns.UI:CopyBox()
    assert(box and box:IsShown() and #sent == 3, "copy box shown, nothing sent")
    assert(rawget(rawget(box, "edit"), "text") == ns.Comm.ShareText(summonEntry), "copy box holds the share line")
    -- Right-clicking an item without its own menu does nothing.
    ns.UI.OpenRowMenu(summonEntry)
    items[1].scripts.OnClick(items[1], "RightButton")
    assert(menu:IsShown() and #sent == 3, "plain items ignore right-click")
    menu:Hide(); box:Hide()
    IsInGroup = nil
    assert(invites == 0, "never invites")
    C_ChatInfo.SendChatMessage = nil
end)
check("row clicks and menu", ok, err)

ok, err = pcall(function()
    local src = ns.UI.Util.sourceString
    -- Guildmate known from chat: "via Name" in their class colour, nothing else.
    ns.NoteClass("Locky-Realm", "WARLOCK")
    local s = src({ source = "Locky-Realm", relayedBy = "Ann-Realm" })
    assert(s:find("via|r |cff9980e6Locky|r", 1, true), s)
    assert(not s:find("Ann", 1, true), "relayer not shown: " .. s)
    -- Yourself: "via You" in your class colour (MAGE stub).
    local me = src({ source = ns.Me() })
    assert(me:find("|cff66ccffYou|r", 1, true), me)
    -- Unknown class falls back to plain text colour.
    local u = src({ source = "Stranger-Realm" })
    assert(u:find("Stranger|r", 1, true) and u:find("via", 1, true), u)
    -- Guild roster scan feeds the lookup.
    local realIn, realNum, realInfo = IsInGuild, GetNumGuildMembers, GetGuildRosterInfo
    GetNumGuildMembers = function() return 1 end
    GetGuildRosterInfo = function() return "Rostered-Realm", "", 0, 60, "Mage", "", "", "", true, 0, "MAGE" end
    ns.ScanRoster()
    assert(ns.ClassOf("Rostered-Realm") == "MAGE", "roster class")
    IsInGuild, GetNumGuildMembers, GetGuildRosterInfo = realIn, realNum, realInfo
end)
check("via Name, class coloured", ok, err)

-- WoW Forever names: "First Last" with the surname in the realm slot.
ok, err = pcall(function()
    local realNorm, realMe, realUN = GetNormalizedRealmName, ns.me, UnitName
    GetNormalizedRealmName = function() return nil end
    GetRealmName = function() return "Shi" end
    UnitName = function() return "Fs" end
    ns.me = nil
    assert(ns.Me() == "Fs Shi" and ns.me == "Fs Shi", "own full name: " .. tostring(ns.Me()))
    assert(ns.FullName("Panduh Ret") == "Panduh Ret", "space name kept")
    assert(ns.CompleteName("Panduh", "Panduh Ret") == "Panduh Ret", "complete short name")
    assert(ns.CompleteName("Pan", "Panduh Ret") == "Pan", "only whole first names")
    assert(ns.CompleteName("Panduh Ret", "Other Guy") == "Panduh Ret", "full names untouched")
    -- Roster names in either shape match the synced name.
    ns.NoteClass("Panduh-Ret", "WARLOCK")
    assert(ns.ClassOf("Panduh Ret") == "WARLOCK", "roster hyphen vs space")
    -- Saved listings from older versions get repaired.
    local saved = ns.db.cache
    ns.db.cache = {
        a = { seller = "X Y", kind = "summon", source = "Panduh", relayedBy = "Panduh Ret", seenAt = time() },
        b = { seller = "Z W", kind = "summon", source = "Fs", seenAt = time() },
    }
    ns.Cache:RepairNames()
    assert(ns.db.cache.a.source == "Panduh Ret" and ns.db.cache.a.relayedBy == nil, "relayed repaired")
    assert(ns.db.cache.b.source == "Fs Shi", "own repaired: " .. tostring(ns.db.cache.b.source))
    local s = ns.UI.Util.sourceString(ns.db.cache.a)
    assert(s:find("Panduh Ret|r", 1, true) and not s:find("|cffffffffPanduh", 1, true), s)
    ns.db.cache = saved
    GetNormalizedRealmName, ns.me, UnitName, GetRealmName = realNorm, realMe, realUN, nil
end)
check("Forever First Last names", ok, err)

ok, err = pcall(function()
    local fs = ns.UI.Util.fromString
    local t, heard = fs({ kind = "portal", from = { "UC" }, dests = { "ORG" } })
    assert(t == "Undercity" and not heard, t)
    t, heard = fs({ kind = "portal", fromZone = "Orgrimmar", dests = { "UC" } })
    assert(t == "Orgrimmar" and heard, t)
    assert(fs({ kind = "portal", dests = { "UC" } }) == "-")
    assert(fs({ kind = "summon", from = { "UC" }, dests = { "BRD" } }) == "-")
end)
check("portal From column", ok, err)

ok, err = pcall(function()
    ns.UI:Refresh()
    local frame = ns.UI:Frame()
    if not frame:IsShown() then ns.UI:Toggle() end
    -- Find a listing row on screen.
    local row
    for _, f in ipairs(allFrames) do
        local node = rawget(f, "node")
        if not row and f.scripts.OnClick and node and node.kind == "entry" then row = f end
    end
    assert(row, "no entry row")
    local e = rawget(row, "node").entry
    assert(ns.Cache:Get(e.seller, e.kind), "listing in cache")
    row.scripts.OnClick(row, "MiddleButton")
    assert(ns.Cache:Get(e.seller, e.kind) == nil, "middle-click removed it")
    assert((ns.db.closed[ns.Cache.Key(e.seller, e.kind)] or 0) >= time(), "tombstone set")
    local texts = ns.db.hidden[ns.Cache.Key(e.seller, e.kind)]
    assert(texts and texts[ns.Cache.AdText(e.msg)], "ad text hidden")
end)
check("middle-click removes a listing", ok, err)

-- Clicking a folder row collapses it; clicking again opens it.
ok, err = pcall(function()
    ns.db.settings.collapsed["g:portal"] = true -- 20 portal listings would push EK off-screen
    ns.UI:Refresh()
    local folderRow
    for _, f in ipairs(allFrames) do
        local node = rawget(f, "node")
        if node and node.kind == "group" and node.group == "ek" then folderRow = f end
    end
    assert(folderRow, "no Eastern Kingdoms folder row rendered")
    folderRow.scripts.OnClick(folderRow, "LeftButton")
    assert(ns.db.settings.collapsed["g:ek"], "folder not collapsed")
    folderRow.scripts.OnClick(folderRow, "LeftButton")
    assert(not ns.db.settings.collapsed["g:ek"], "folder not reopened")
end)
check("folder click toggles", ok, err)

-------------------------------------------------------------------------------
-- Settings window: click every checkbox twice (on/off) and move the slider
-------------------------------------------------------------------------------
local before = #allFrames
ok, err = pcall(function() ns.Settings:Toggle() end)
check("open settings", ok, err)

local snapshot = {}
for k, v in pairs(ns.db.settings) do snapshot[k] = v end
ok, err = pcall(function()
    for i = before + 1, #allFrames do
        local f = allFrames[i]
        if f.kind == "Button" and f.scripts.OnClick and rawget(f, "Refresh") then
            f.scripts.OnClick(f, "LeftButton")
            f.scripts.OnClick(f, "LeftButton")
        end
        if f.kind == "Slider" and f.scripts.OnValueChanged then
            f:SetValue(30)
        end
    end
end)
check("toggle every setting", ok, err)
check("ttl slider applied (past the end = 24 hours)", ns.db.settings.ttl == 24 * 3600, ns.db.settings.ttl)
ok, err = pcall(function()
    assert(ns.Settings.TTL_STEPS[1] == 0 and ns.Settings.TTL_STEPS[#ns.Settings.TTL_STEPS] == 1440, "range")
    assert(ns.FormatTTL(0) == "forever" and ns.FormatTTL(3600) == "1h" and ns.FormatTTL(5400) == "1h 30m"
        and ns.FormatTTL(45 * 60) == "45 min", ns.FormatTTL(5400))
    -- 0 keeps listings forever: an old listing stays fresh and isn't pruned.
    local old = { seller = "Ancient-Realm", kind = "summon", dests = {}, seenAt = time() - 3 * 86400, msg = "x" }
    ns.db.settings.ttl = 0
    ns.db.cache["Ancient-Realm|summon"] = old
    assert(ns.Cache:IsFresh(old), "forever is fresh")
    ns.Cache:Prune()
    assert(ns.db.cache["Ancient-Realm|summon"] == old, "not pruned")
    ns.UI:Refresh()
    SlashCmdList.TRAVELSHARE("ttl 1440")
    assert(ns.db.settings.ttl == 86400, "/ts ttl 1440")
    ns.Cache:Prune()
    assert(ns.db.cache["Ancient-Realm|summon"] == nil, "pruned at 24h")
    SlashCmdList.TRAVELSHARE("ttl 0")
    assert(ns.db.settings.ttl == 0, "/ts ttl 0")
    SlashCmdList.TRAVELSHARE("ttl 1441")
    assert(ns.db.settings.ttl == 0, "out of range rejected")
    ns.db.settings.ttl = 3600
end)
check("keep time: forever to 24 hours", ok, err)

-- Price format (Settings > Display): 1g10s / 1g 10s / coin icons.
ok, err = pcall(function()
    local coins = ns.UI.Util.coins
    assert(coins(11000, "compact") == "1g10s", coins(11000, "compact"))
    assert(coins(11000, "spaced") == "1g 10s", coins(11000, "spaced"))
    assert(coins(11005, "compact") == "1g10s5c", coins(11005, "compact"))
    assert(coins(500, "spaced") == "5s", coins(500, "spaced"))
    local icons = coins(15000, "icons")
    assert(icons == "1|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t 50|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t", icons)
    assert(not coins(15000, "icons"):find("g ", 1, true), "icons, not letters")
    assert(coins(0, "icons") == "free", "free")
    assert(ns.db.settings.priceFormat == "icons", "icons by default")
    assert(coins(15000) == icons, "default uses icons")
    assert(ns.UI.priceButton == nil, "not on the main window")
    local box = ns.Settings.priceFormat
    assert(box, "price format in settings")
    local btn = box.button
    local shown = ""
    rawset(rawget(btn, "label"), "SetText", function(_, t) shown = t end)
    box:Refresh()
    assert(shown:find("UI-GoldIcon", 1, true), "shows the current format: " .. shown)
    btn.scripts.OnClick(btn)
    local menu = ns.UI:RowMenu()
    assert(menu:IsShown(), "dropdown opens")
    local items = rawget(menu, "items")
    assert(items[1]:IsShown() and items[2]:IsShown() and items[3]:IsShown(), "three formats")
    items[1].scripts.OnClick(items[1])
    assert(ns.db.settings.priceFormat == "compact", "picked 1g10s")
    assert(not menu:IsShown(), "dropdown closes")
    assert(shown == "1g10s", "button updated: " .. shown)
    assert(coins(11000) == "1g10s", "window uses the setting: " .. coins(11000))
    btn.scripts.OnClick(btn)
    items[2].scripts.OnClick(items[2])
    assert(coins(11000) == "1g 10s", "spaced")
    btn.scripts.OnClick(btn)
    items[3].scripts.OnClick(items[3])
    assert(ns.db.settings.priceFormat == "icons" and coins(15000) == icons, "back to icons")
    rawset(rawget(btn, "label"), "SetText", nil)
end)
check("price format setting", ok, err)
check("checkboxes restored after double toggle", ns.db.settings.share == snapshot.share
    and ns.db.settings.autoReply == snapshot.autoReply and ns.db.settings.requireClass == snapshot.requireClass)

ok, err = pcall(function() ns.Settings:Toggle(); ns.Settings:Toggle() end)
check("settings toggle", ok, err)

-- Slash commands
ok, err = pcall(function()
    for _, c in ipairs({ "help", "config", "sync", "test WTS ports to SW 1g", "minimap", "minimap", "" }) do
        SlashCmdList.TRAVELSHARE(c)
    end
end)
check("slash commands", ok, err)

-------------------------------------------------------------------------------
-- Hairlines are one physical pixel at any UI scale
-------------------------------------------------------------------------------
do
    local T = ns.Theme
    local function fakeTex(scale)
        local t = { size = nil }
        function t:GetEffectiveScale() return scale end
        function t:SetWidth(v) self.size = v end
        function t:SetHeight(v) self.size = v end
        return t
    end
    -- Without PixelUtil: physical pixel = 768 / screenHeight / scale.
    PixelUtil = nil
    GetPhysicalScreenSize = function() return 2560, 1440 end
    local t = fakeTex(0.64)
    T.Hairline(t, "W", 1)
    local want = (768 / 1440) / 0.64
    check("hairline uses physical pixel size", math.abs(t.size - want) < 1e-9, t.size)
    -- Scale change is picked up on refresh.
    t.GetEffectiveScale = function() return 1.0 end
    T.RefreshHairlines()
    check("hairline resized on scale change", math.abs(t.size - 768 / 1440) < 1e-9, t.size)
    -- With PixelUtil, defer to it and never go below one pixel.
    PixelUtil = { GetNearestPixelSize = function(size, scale, min) return math.max(size, min) / scale end }
    local t2 = fakeTex(0.5)
    T.Hairline(t2, "H", 2)
    check("hairline via PixelUtil", math.abs(t2.size - 4) < 1e-9, t2.size)
    PixelUtil, GetPhysicalScreenSize = nil, nil
end

-------------------------------------------------------------------------------
-- Sell Summons window + summon request alerts
-------------------------------------------------------------------------------
do
    local zone, shift = "Badlands", false
    local realZone = GetRealZoneText
    GetRealZoneText = function() return zone end
    GetSubZoneText = function() return "" end
    IsShiftKeyDown = function() return shift end
    local sounds, flashes = 0, 0
    SOUNDKIT = SOUNDKIT or {}
    SOUNDKIT.RAID_WARNING = 8959
    PlaySound = function(kit) if kit == 8959 then sounds = sounds + 1 end end
    FlashClientIcon = function() flashes = flashes + 1 end
    local A = ns.Alert
    local alerts = ns.db.settings.alerts

    local function yell(text, sender, class)
        fire("CHAT_MSG_YELL", text, sender, "", "", "", "", 0, 0, "", 0, 1, class)
    end

    -- Requests are listed (newest first) and never become offers.
    clock = clock + 1
    yell("WTB summon to Kargath 1g", "Asker-Realm", "PRIEST")
    clock = clock + 1
    trade("LF lock for a summon to BRD", "Brdguy-Realm", "ROGUE")
    check("requests recorded", ns.Requests:Count() == 2, ns.Requests:Count())
    check("request isn't an offer", ns.Cache:Get("Asker-Realm", "summon") == nil)
    local l = ns.Requests:List("all")
    check("newest first", l[1] and l[1].buyer == "Brdguy-Realm", l[1] and l[1].buyer)
    local z = ns.Requests:List("zone")
    check("zone filter", #z == 1 and z[1].buyer == "Asker-Realm", #z)
    check("not alerted when the zone isn't allowed", not A:Shown())

    -- Window builds, rows fill, clicks work.
    local ok, err = pcall(function()
        ns.SellUI:Toggle()
        assert(ns.SellUI:Frame():IsShown(), "sell window shown")
        assert(#ns.SellUI:List() == 2, "two rows")
        ns.db.settings.sellFilter = "zone"; ns.SellUI:Refresh()
        assert(#ns.SellUI:List() == 1, "zone filter row")
        ns.db.settings.sellFilter = "all"; ns.SellUI:Refresh()
        local tells, invites, sent = 0, 0, {}
        ChatFrameUtil = { SendTell = function() tells = tells + 1 end }
        C_PartyInfo = { InviteUnit = function(n) invites = invites + 1; assert(n == "Brdguy-Realm") end }
        C_ChatInfo.SendChatMessage = function(msg, chatType, _, target) sent[#sent + 1] = { msg, chatType, target } end
        local row = ns.SellUI:Rows()[1]
        row.scripts.OnEnter(row); row.scripts.OnLeave(row)
        row.scripts.OnClick(row, "LeftButton")
        assert(tells == 1, "left-click whispers the asker")
        row.scripts.OnClick(row, "RightButton")
        local menu = ns.UI:RowMenu()
        local items = rawget(menu, "items")
        assert(menu:IsShown() and items[4]:IsShown() and rawget(menu, "seller") == "Brdguy-Realm", "sell menu")
        items[1].scripts.OnClick(items[1])
        assert(invites == 1, "invite")
        row.scripts.OnClick(row, "RightButton")
        items[2].scripts.OnEnter(items[2]); items[2].scripts.OnLeave(items[2]) -- tooltip from a function
        items[2].scripts.OnClick(items[2])
        assert(#sent == 1 and sent[1][2] == "WHISPER" and sent[1][3] == "Brdguy-Realm"
            and sent[1][1] == "Hi! I can summon you to Badlands for tips. Sending you an invite now.",
            "offer whisper: " .. tostring(sent[1] and sent[1][1]))
        assert(invites == 2, "whisper offer also invites")
        row.scripts.OnClick(row, "RightButton")
        items[4].scripts.OnClick(items[4])
        assert(ns.Requests:Get("Brdguy-Realm") == nil, "remove from list")
        C_ChatInfo.SendChatMessage = nil
    end)
    check("sell window", ok, err)

    -- Per character: off by default on a non-warlock (this test character is a mage).
    wipe(alerts.byChar) -- the settings smoke test above clicked the checkbox
    alerts.zones[zone] = true
    check("alerts default off for a non-warlock", ns.AlertsEnabled() == false)
    yell("need a summon to Kargath pls", "Early-Realm", "MAGE")
    check("no alert while off", not A:Shown())
    check("why: off on this character", (A:Why(ns.Requests:Get("Early-Realm")) or ""):find("off on this character", 1, true) ~= nil)
    local realUnitClass = UnitClass
    UnitClass = function() return "Warlock", "WARLOCK" end
    check("alerts default on for a warlock", ns.AlertsEnabled() == true)
    UnitClass = realUnitClass
    -- A non-warlock can turn them on (and it sticks for this character only).
    ns.SetAlertsEnabled(true)
    check("non-warlock can turn alerts on", ns.AlertsEnabled() == true and alerts.byChar["Me-Realm"] == true)

    -- Allow alerts here; a request to this zone pops the card with a sound.
    clock = clock + 1
    yell("need a summon to Kargath pls", "Second-Realm", "MAGE")
    check("alert shown for a request to this zone", A:Shown())
    check("alert plays a sound and flashes", sounds == 1 and flashes == 1, sounds .. "/" .. flashes)
    local card = A:Card()
    card.scripts.OnEnter(card); card.scripts.OnLeave(card)
    card.scripts.OnClick(card, "RightButton")
    check("right-click dismisses", not A:Shown())

    -- Same player again right away: no repeat.
    clock = clock + 1
    yell("need a summon to Kargath pls, 2g", "Second-Realm", "MAGE")
    check("no repeat alert for the same player", not A:Shown())

    -- Requests elsewhere alert too, unless "only requests to the zone I'm in" is on.
    alerts.onlyHere = true
    yell("WTB summon to Everlook", "Faraway-Realm", "MAGE")
    check("onlyHere: no alert for another zone", not A:Shown())
    check("why: other zone", (A:Why(ns.Requests:Get("Faraway-Realm")) or ""):find("isn't to Badlands", 1, true) ~= nil,
        A:Why(ns.Requests:Get("Faraway-Realm")))
    alerts.onlyHere = false
    yell("WTB summon to Everlook", "Faraway2-Realm", "MAGE")
    check("alert for a request to another zone", A:Shown())
    A.Hide()
    -- Your own request alerts too (handy for testing).
    yell("WTB summon to Everlook", "Me-Realm", "MAGE")
    check("own request alerts", A:Shown())
    A.Hide()
    -- The same player posting the same ad again: held back by the cooldown, with a reason.
    yell("WTB summon to Everlook", "Me-Realm", "MAGE")
    check("repeat held back", not A:Shown())
    check("why: cooldown", (A:Why(ns.Requests:Get("Me-Realm")) or ""):find("next one for this player", 1, true) ~= nil)

    -- Not allowed in this zone: no alert.
    alerts.zones[zone] = nil
    yell("WTB summon to Badlands", "Third-Realm", "MAGE")
    check("no alert when the zone isn't allowed", not A:Shown())
    check("why: zone not allowed", (A:Why(ns.Requests:Get("Third-Realm")) or ""):find("aren't on in Badlands", 1, true) ~= nil)

    -- Every zone.
    alerts.allZones = true
    yell("WTB summon to Badlands 1g", "Fourth-Realm", "MAGE")
    check("every-zone alert", A:Shown())

    -- Shift-right-click: off for the session.
    shift = true
    card.scripts.OnClick(card, "RightButton")
    shift = false
    check("shift-right-click dismisses", not A:Shown())
    check("muted for the session", A:Muted() and not A:AllowedHere())
    yell("WTB summon to Badlands", "Fifth-Realm", "MAGE")
    check("no alerts while muted", not A:Shown())
    SlashCmdList.TRAVELSHARE("alerts on")
    check("/ts alerts on unmutes", not A:Muted() and A:AllowedHere())
    yell("WTB summon to Badlands", "Sixth-Realm", "MAGE")
    check("alerts again after unmute", A:Shown())

    -- Left-click invites and closes; no whisper.
    do
        local tells, invited, whispers = 0, {}, {}
        ChatFrameUtil = { SendTell = function() tells = tells + 1 end }
        C_PartyInfo = { InviteUnit = function(n) invited[#invited + 1] = n end }
        C_ChatInfo.SendChatMessage = function(msg, chatType, _, target) whispers[#whispers + 1] = { msg, chatType, target } end
        card.scripts.OnClick(card, "LeftButton")
        check("left-click invites the asker", #invited == 1 and invited[1] == "Sixth-Realm" and #whispers == 0
            and tells == 0 and not A:Shown())

        -- Middle-click whispers the offer (price for this zone) and invites.
        ns.Offer.SetPrice("Badlands", 50000)
        clock = clock + 1
        yell("WTB summon to Badlands", "Middle-Realm", "MAGE")
        check("card up for middle-click", A:Shown())
        card.scripts.OnEnter(card); card.scripts.OnLeave(card)
        card.scripts.OnClick(card, "MiddleButton")
        check("middle-click whispers", #whispers == 1 and whispers[1][2] == "WHISPER" and whispers[1][3] == "Middle-Realm"
            and whispers[1][1] == "Hi! I can summon you to Badlands for 5g. Sending you an invite now.",
            whispers[1] and whispers[1][1])
        check("middle-click invites", #invited == 2 and invited[2] == "Middle-Realm" and not A:Shown())

        -- Custom template with {cost}/{zone}, any case.
        ns.Offer.SetTemplate("summon to {ZONE}, {cost} please. {other} stays")
        yell("WTB summon to Badlands", "Middle2-Realm", "MAGE")
        card.scripts.OnClick(card, "MiddleButton")
        check("custom template", whispers[2] and whispers[2][1] == "summon to Badlands, 5g please. {other} stays",
            whispers[2] and whispers[2][1])
        ns.Offer.SetTemplate("")

        -- The sample card never invites or whispers anyone.
        A:Test()
        card.scripts.OnClick(card, "MiddleButton")
        A:Test()
        card.scripts.OnClick(card, "LeftButton")
        check("example card: no invite/whisper", #invited == 3 and #whispers == 2 and not A:Shown(), #invited .. "/" .. #whispers .. "/" .. tostring(A:Shown()))
        ns.Offer.SetPrice("Badlands", nil)
        C_ChatInfo.SendChatMessage = nil
        C_PartyInfo = nil
    end

    -- "nvm got one" takes the request (and its card) away.
    yell("WTB summon to Badlands", "Seventh-Realm", "MAGE")
    check("card up", A:Shown())
    yell("nvm got one", "Seventh-Realm", "MAGE")
    check("done removes the request", ns.Requests:Get("Seventh-Realm") == nil)
    check("done hides its card", not A:Shown())

    -- Requests expire.
    clock = clock + ns.db.settings.requestTtl + 1
    ns.Requests:Prune()
    check("requests expire", ns.Requests:Count() == 0, ns.Requests:Count())

    -- No sound unless the card is actually shown.
    A.Hide()
    local before = sounds
    ns.SetAlertsEnabled(false)
    yell("WTB summon to Badlands 3g", "Quiet1-Realm", "MAGE")
    check("alerts off: no card", not A:Shown())
    check("alerts off: no sound", sounds == before, sounds - before)
    ns.SetAlertsEnabled(true)
    local c = A:Card()
    rawset(c, "IsVisible", function() return false end) -- e.g. UI hidden with Alt-Z
    yell("WTB summon to Badlands 3g", "Quiet2-Realm", "MAGE")
    check("card not visible: no sound", sounds == before, sounds - before)
    check("card not visible: no cooldown started", A:Why(ns.Requests:Get("Quiet2-Realm")) == nil,
        A:Why(ns.Requests:Get("Quiet2-Realm")))
    rawset(c, "IsVisible", nil)
    yell("WTB summon to Badlands 3g", "Quiet2-Realm", "MAGE")
    check("visible again: card and sound", A:Shown() and sounds == before + 1, sounds - before)
    A.Hide()

    -- The card shows the requested destination on its own line.
    do
        local c2 = A:Card()
        local destText
        rawset(rawget(c2, "dest"), "SetText", function(_, t) destText = t end)
        yell("WTB summon to Kargath 2g", "Destshow-Realm", "MAGE")
        check("card shows destination", A:Shown() and destText == "Kargath", destText)
        A.Hide()
        yell("need a summon pls", "Destnone-Realm", "MAGE")
        check("card says when no destination", destText and destText:find("not said", 1, true) ~= nil, destText)
        A.Hide()
        rawset(rawget(c2, "dest"), "SetText", nil)
    end

    -- The on/off choice is keyed by the character GUID, so a name read before the realm
    -- loaded ("Me" instead of "Me-Realm") can't lose it.
    UnitGUID = function() return "Player-1-0000AAAA" end
    ns.SetAlertsEnabled(false)
    local realRealm, realMe = GetNormalizedRealmName, ns.me
    GetNormalizedRealmName = function() return nil end
    ns.me = nil
    check("realm not loaded: name not cached", ns.Me() == "Me" and ns.me == nil)
    check("choice survives a missing realm", ns.AlertsEnabled() == false)
    GetNormalizedRealmName, ns.me = realRealm, realMe
    ns.SetAlertsEnabled(true)
    check("stored under the GUID", alerts.byChar["Player-1-0000AAAA"] == true and alerts.byChar["Me-Realm"] == nil)
    UnitGUID = nil

    -- Test alert and slash commands don't error.
    ok, err = pcall(function()
        A:Test(); A.Hide()
        SlashCmdList.TRAVELSHARE("alerts here")
        assert(alerts.zones[zone] == true, "/ts alerts here")
        SlashCmdList.TRAVELSHARE("sell")
        ns.Settings:Toggle(); ns.Settings:Toggle()
    end)
    check("alert test + slash", ok, err)

    -- Prices and the whisper template.
    do
        local O = ns.Offer
        local function parsed(t) local okP, c = O.ParseGold(t); return okP and (c or "nil") or "bad" end
        check("gold: bare number", parsed("5") == 50000 and parsed(" 2.5 ") == 25000, parsed("2.5"))
        check("gold: g/s and free", parsed("1g50s") == 15000 and parsed("50s") == 5000 and parsed("free") == 0)
        check("gold: blank is none", parsed("") == "nil" and parsed("   ") == "nil")
        check("gold: junk rejected", parsed("lots") == "bad" and parsed("-3") == "bad" and parsed("5000") == "bad")
        check("gold format", O.FormatGold(15000) == "1g50s" and O.FormatGold(50000) == "5g" and O.FormatGold(0) == "free")
        check("no price: tips", O.PriceFor("Badlands") == nil and O.CostText("Badlands") == "tips")
        O.SetPrice(nil, 20000)
        check("default price applies", O.CostText("Badlands") == "2g" and select(2, O.PriceFor("Badlands")) == "default")
        O.SetPrice("Badlands", 0)
        check("zone price beats default (free)", O.CostText("Badlands") == "free" and O.CostText("Tanaris") == "2g")
        check("unknown zone in template", O.Fill("to {zone}", nil) == "to my location")
        O.SetTemplate("a|cffff0000b" .. string.char(10) .. "c")
        check("template cleaned", O.Template() == "acffff0000b c", O.Template())
        O.SetTemplate(O.DEFAULT_WHISPER)
        check("default template not stored", ns.db.settings.summonWhisper == nil)
        O.SetPrice("Badlands", nil); O.SetPrice(nil, nil)

        -- /ts price
        SlashCmdList.TRAVELSHARE("price 3g")
        check("/ts price sets this zone", ns.db.settings.summonPrices.Badlands == 30000)
        SlashCmdList.TRAVELSHARE("price default 1.5")
        check("/ts price default", ns.db.settings.summonPriceDefault == 15000)
        SlashCmdList.TRAVELSHARE("price nonsense")
        check("/ts price rejects junk", ns.db.settings.summonPrices.Badlands == 30000)
        SlashCmdList.TRAVELSHARE("price")
        SlashCmdList.TRAVELSHARE("price clear")
        SlashCmdList.TRAVELSHARE("price default clear")
        check("/ts price clear", ns.db.settings.summonPrices.Badlands == nil and ns.db.settings.summonPriceDefault == nil)
    end

    -- Whisper & prices window.
    ok, err = pcall(function()
        local sell = ns.SellUI:Frame()
        if not sell:IsShown() then ns.SellUI:Toggle() end
        ns.SellUI.offerButton.scripts.OnClick(ns.SellUI.offerButton)
        local f = ns.OfferUI:Frame()
        assert(f and f:IsShown(), "offer window opens from Sell Summons")
        local wbox, here, other = ns.OfferUI:Boxes()
        local function typeInto(box, text)
            if box.scripts.OnEditFocusGained then box.scripts.OnEditFocusGained(box) end
            rawset(box, "GetText", function() return text end)
            if box.scripts.OnTextChanged then box.scripts.OnTextChanged(box, true) end
            box.scripts.OnEditFocusLost(box)
            rawset(box, "GetText", nil)
        end
        typeInto(wbox, "{zone} summon {cost}")
        assert(ns.Offer.Template() == "{zone} summon {cost}", "template saved")
        typeInto(here, "4")
        assert(ns.db.settings.summonPrices.Badlands == 40000, "zone price saved")
        assert(ns.Offer.Text() == "Badlands summon 4g", ns.Offer.Text())
        typeInto(other, "2g50s")
        assert(ns.db.settings.summonPriceDefault == 25000, "other price saved")
        typeInto(other, "not a price")
        assert(ns.db.settings.summonPriceDefault == 25000, "bad price ignored")
        -- A price typed while you change zone goes to the zone you started in.
        here.scripts.OnEditFocusGained(here)
        zone = "Tanaris"
        rawset(here, "GetText", function() return "7" end)
        here.scripts.OnEditFocusLost(here)
        rawset(here, "GetText", nil)
        assert(ns.db.settings.summonPrices.Badlands == 70000 and ns.db.settings.summonPrices.Tanaris == nil,
            "price kept with the zone it was typed in")
        zone = "Badlands"
        -- Escape puts the saved value back without saving.
        here.scripts.OnEditFocusGained(here)
        here.scripts.OnEscapePressed(here)
        here.scripts.OnEditFocusLost(here)
        assert(ns.db.settings.summonPrices.Badlands == 70000, "escape doesn't save")
        -- Zone list with remove buttons.
        ns.Offer.SetPrice("Tanaris", 10000)
        local rows = ns.OfferUI:ZoneRows()
        assert(rows[1]:IsShown() and rawget(rows[1], "zoneName") == "Badlands" and rows[2]:IsShown()
            and not rows[3]:IsShown(), "zone rows")
        local rm = rawget(rows[2], "remove")
        rawset(rm, "GetParent", function() return rows[2] end)
        rm.scripts.OnClick(rm)
        assert(ns.db.settings.summonPrices.Tanaris == nil and not rows[2]:IsShown(), "remove zone price")
        ns.SellUI:Refresh()
        SlashCmdList.TRAVELSHARE("offer")
        assert(not f:IsShown(), "/ts offer toggles")
        ns.Offer.SetTemplate(nil); ns.Offer.SetPrice("Badlands", nil); ns.Offer.SetPrice(nil, nil)
    end)
    check("offer window", ok, err)

    -- Requests shared by a guildmate: listed with who heard them; recent ones alert, stale ones don't.
    do
        A.Hide()
        alerts.allZones = true; ns.SetAlertsEnabled(true)
        clock = clock + 400
        ns.Requests:UpsertRemote({ buyer = "Remote-Realm", dests = { "KARGATH" }, msg = "WTB summon kargath",
            seenAt = time() - 5, zone = "Orgrimmar", channel = "T", source = "Mate-Realm" })
        check("remote request listed", ns.Requests:Get("Remote-Realm") ~= nil)
        check("remote request alerts", A:Shown() and rawget(A:Card(), "req").buyer == "Remote-Realm")
        A.Hide()
        ns.Requests:UpsertRemote({ buyer = "Stale-Realm", dests = { "KARGATH" }, msg = "WTB summon kargath",
            seenAt = time() - 300, source = "Mate-Realm" })
        check("stale remote request: no alert", ns.Requests:Get("Stale-Realm") ~= nil and not A:Shown())
        check("why: heard by a guildmate", (A:Why(ns.Requests:Get("Stale-Realm")) or ""):find("Mate heard it", 1, true) ~= nil,
            A:Why(ns.Requests:Get("Stale-Realm")))
        local okRow, errRow = pcall(function()
            ns.SellUI:Refresh()
            for _, row in ipairs(ns.SellUI:Rows()) do
                if rawget(row, "req") then row.scripts.OnEnter(row); row.scripts.OnLeave(row) end
            end
        end)
        check("remote rows render", okRow, errRow)
        alerts.allZones = false
    end

    alerts.allZones = false
    GetRealZoneText = realZone
end

-------------------------------------------------------------------------------
-- Trade channel coverage (/ts coverage)
-------------------------------------------------------------------------------
ok, err = pcall(function()
    local Cv = ns.Coverage
    local realList, realNum, realInfo = GetChannelList, GetNumGuildMembers, GetGuildRosterInfo
    GetChannelList = function()
        return 1, "General", false, 2, "Trade - English 42", false, 3, "LocalDefense", false, 4, "summons", false
    end
    local mine = Cv.MyTradeChannels()
    assert(#mine == 1 and mine[1] == "Trade - English 42", table.concat(mine, ","))
    assert(not Cv.IsTradeName("TradeSkills") and not Cv.IsTradeName("General"), "not trade")
    -- A channel that delivered Trade messages counts, whatever it's called.
    fire("CHAT_MSG_CHANNEL", "hello", "Someone-Realm", "", "5. English 46", "", "", 2, 5, "English 46", 0, 1, "")
    assert(Cv.IsTradeName("English 46"), "seen as trade")
    local hello = Cv.BuildHello()
    assert(hello == "H\t1\t" .. ns.VERSION .. "\tTrade - English 42", hello)

    -- Guildmates: Ann (new version, two channels), Bob (older version: only sync traffic),
    -- Cal (online, no add-on), Dan (offline, had it), Me.
    local roster = {
        { "Ann-Realm", 60, "Orgrimmar", true, "MAGE" },
        { "Bob-Realm", 58, "Undercity", true, "WARLOCK" },
        { "Cal-Realm", 40, "Barrens", true, "WARRIOR" },
        { "Dan-Realm", 60, "", false, "PRIEST" },
        { "Me-Realm", 60, "Orgrimmar", true, "MAGE" },
    }
    GetNumGuildMembers = function() return #roster end
    GetGuildRosterInfo = function(i)
        local r = roster[i]
        return r[1], "", 0, r[2], "", r[3], "", "", r[4], 0, r[5]
    end
    ns.db.peers = {}
    fire("CHAT_MSG_ADDON", "TravelShare", "H\t1\t1.0.2\tTrade - English 42,Trade - English 46", "GUILD", "Ann-Realm")
    fire("CHAT_MSG_ADDON", "TravelShare", "H\t1\t1.0.2\tTrade - English 7", "GUILD", "Cal-Realm")
    fire("CHAT_MSG_ADDON", "TravelShare", "Q\t1", "GUILD", "Bob-Realm")
    ns.db.peers["dan realm"] = { name = "Dan-Realm", version = "1.0.1", at = time() - 3 * 86400 }
    -- A guildmate's ping is answered (and doesn't error).
    fire("CHAT_MSG_ADDON", "TravelShare", "P\t1", "GUILD", "Ann-Realm")

    local bd = Cv.Breakdown()
    local by = {}
    for _, c in ipairs(bd.channels) do by[c.name] = table.concat(c.users, ",") end
    assert(by["Trade - English 42"] == "Ann-Realm," .. ns.Me(), tostring(by["Trade - English 42"]))
    assert(by["Trade - English 46"] == "Ann-Realm", tostring(by["Trade - English 46"]))
    assert(#bd.unknown == 1 and bd.unknown[1] == "Bob-Realm", table.concat(bd.unknown, ","))
    local st = {}
    for _, m in ipairs(bd.members) do st[ns.ShortName(m.name)] = tostring(m.addon) end
    -- Layers: parsed from the channel name and sorted by number (7 before 42).
    local n, lang = Cv.ParseLayer("Trade - English 42")
    assert(n == 42 and lang == "English", tostring(n) .. "/" .. tostring(lang))
    assert(Cv.ParseLayer("Trade - City") == nil, "no layer")
    assert(bd.channels[1].layer == 7 and bd.channels[2].layer == 42 and bd.channels[3].layer == 46,
        bd.channels[1].name .. "," .. bd.channels[2].name)
    ns.db.peers["cal realm"] = nil
    bd = Cv.Breakdown()
    st = {}
    for _, m in ipairs(bd.members) do st[ns.ShortName(m.name)] = tostring(m.addon) end
    assert(st.Ann == "yes" and st.Bob == "old" and st.Cal == "nil" and st.Dan == "had" and st.Me == "you",
        ("%s %s %s %s %s"):format(st.Ann, st.Bob, st.Cal, st.Dan, st.Me))
    assert(bd.counts.online == 4 and bd.counts.addonOnline == 3 and bd.counts.total == 5,
        bd.counts.online .. "/" .. bd.counts.addonOnline)
    assert(ns.ShortName(bd.members[#bd.members].name) == "Dan", "offline last")
    assert(ns.ShortName(bd.members[#bd.members - 1].name) == "Cal", "online without add-on after users")
    -- Offline guildmates don't count as coverage.
    roster[1][4] = false
    bd = Cv.Breakdown()
    for _, c in ipairs(bd.channels) do assert(c.name ~= "Trade - English 46", "offline Ann still covering 46") end
    roster[1][4] = true

    -- Window via /ts coverage.
    SlashCmdList.TRAVELSHARE("coverage")
    local fr = Cv:Frame()
    assert(fr and fr:IsShown(), "window open")
    local text = {}
    for _, l in ipairs(Cv.Lines(Cv.Breakdown())) do text[#text + 1] = (l.a or "") .. "|" .. (l.b or "") .. "|" .. (l.c or "") end
    text = table.concat(text, "\n")
    assert(text:find("Layer 46", 1, true) and text:find("2 covered: 42, 46", 1, true) and text:find("GUILD ROSTER", 1, true)
        and text:find("older version", 1, true) and text:find("v1.0.2", 1, true), text)
    fr.refresh.scripts.OnClick(fr.refresh)
    SlashCmdList.TRAVELSHARE("coverage")
    assert(not fr:IsShown(), "toggles closed")

    -- The channel list can give only the base name ("Trade"); the full name comes from chat.
    GetChannelList = function() return 1, "General", false, 3, "Trade", false end
    local realGCN = GetChannelName
    GetChannelName = function(id) if id == 3 then return 3, "Trade" end return 0 end
    fire("CHAT_MSG_CHANNEL", "WTS stuff", "Someone-Realm", "", "3. Trade - English 17", "", "", 2, 3, "Trade", 0, 1, "")
    mine = Cv.MyTradeChannels()
    assert(#mine == 1 and mine[1] == "Trade - English 17", table.concat(mine, ","))
    -- Changing layer renames the channel.
    fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "3. Trade - English 23", "", "", 2, 3, "Trade")
    mine = Cv.MyTradeChannels()
    assert(mine[1] == "Trade - English 23", tostring(mine[1]))
    assert(Cv.BuildHello():find("Trade - English 23", 1, true), Cv.BuildHello())
    GetChannelName = realGCN

    GetChannelList, GetNumGuildMembers, GetGuildRosterInfo = realList, realNum, realInfo
    ns.db.peers = {}
end)
check("trade coverage", ok, err)

print(("%d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
