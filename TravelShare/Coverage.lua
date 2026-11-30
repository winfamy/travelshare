-- TravelShare: Trade channel coverage (/ts coverage).
--
-- Every TravelShare user tells the guild which Trade channels they're in, so you can see which
-- layers the guild is listening to and who's covering each one. On WoW Forever the Trade channel
-- is per layer: "Trade - English 42" is layer 42's Trade chat. The window also lists the guild
-- roster with who has TravelShare.
--
-- Wire (same addon prefix and protocol as Comm.lua; older versions ignore these types):
--   H  hello : H, proto, version, trade channels (comma-separated names)
--   P  ping  : P, proto            -> everyone answers with H after a short random delay
-- Any TravelShare message from a guildmate (sync, announce, ...) marks them as having the add-on,
-- so older versions that don't send H still show up, just without their channels.

local _, ns = ...

local Coverage = {}
ns.Coverage = Coverage

local PING_COOLDOWN = 15     -- seconds between our own pings
local ONLINE_WINDOW = 15 * 60 -- without a roster entry, a peer heard this recently counts as online
local PEER_KEEP = 30 * 24 * 3600

local lastPing = 0
Coverage.lastPingAt = nil

-------------------------------------------------------------------------------
-- Your Trade channels
-------------------------------------------------------------------------------

local tradeSeen = {} -- lowercase name -> name, for channels that delivered Trade messages this session

ns.On("TRADE_CHANNEL_SEEN", function(name)
    if type(name) ~= "string" or name == "" then return end
    local l = name:lower()
    if not tradeSeen[l] then
        tradeSeen[l] = name
        Coverage:HelloSoon()
    end
end)

local function tradeWord() return (type(TRADE) == "string" and TRADE ~= "" and TRADE or "Trade"):lower() end

function Coverage.IsTradeName(name)
    if type(name) ~= "string" or name == "" then return false end
    local l = name:lower()
    if tradeSeen[l] then return true end
    local w = tradeWord()
    return l:sub(1, #w) == w and l:sub(#w + 1, #w + 6) ~= "skills"
end

-- Full channel names by number, as chat shows them ("Trade - English 42"). The channel list can
-- give just the base name ("Trade"), so the name from chat messages and notices wins.
local fullById, tradeIds = {}, {}

local function hasLayer(name) return type(name) == "string" and name:match("%d+%s*$") ~= nil end

-- "2. Trade - English 42" -> 2, "Trade - English 42"
local function splitChannelName(channelName, index)
    if type(channelName) ~= "string" or channelName == "" then return nil end
    local num, rest = channelName:match("^(%d+)%.%s*(.+)$")
    num = tonumber(num) or (type(index) == "number" and index > 0 and index or nil)
    return num, rest or channelName
end

function Coverage.NoteChannel(channelName, index, isTrade)
    local num, full = splitChannelName(channelName, index)
    if not num or not full then return end
    -- Keep a name that has the layer number over one that doesn't.
    if hasLayer(full) or not hasLayer(fullById[num]) then fullById[num] = full end
    if isTrade and not tradeIds[num] then
        tradeIds[num] = true
        Coverage:HelloSoon()
    end
end

-- Joined channels in number order: { { id = 1, name = "General" }, ... }
function Coverage.JoinedChannels()
    local out = {}
    if type(GetChannelList) ~= "function" then return out end
    local list = { GetChannelList() }
    for i = 1, #list - 1 do
        local id, name = list[i], list[i + 1]
        if type(id) == "number" and type(name) == "string" and not ns.IsSecret(id, name) then
            local best = name
            if GetChannelName then
                local _, full = GetChannelName(id)
                if type(full) == "string" and not ns.IsSecret(full) and full ~= ""
                    and (hasLayer(full) or not hasLayer(best)) then best = full end
            end
            local seen = fullById[id]
            if seen and (hasLayer(seen) or not hasLayer(best)) then best = seen end
            local trade = tradeIds[id] or Coverage.IsTradeName(best) or Coverage.IsTradeName(name)
            out[#out + 1] = { id = id, name = best, trade = trade and true or false }
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- "Trade - English 42" -> 42, "English". nil when the name has no layer number.
function Coverage.ParseLayer(name)
    if type(name) ~= "string" then return nil end
    local num = tonumber(name:match("(%d+)%s*$"))
    if not num then return nil end
    local lang = name:match("%-%s*(.-)%s+%d+%s*$") or name:match("^(%a+)%s+%d+%s*$")
    if lang == "" then lang = nil end
    return num, lang
end

-- Short label for a Trade channel: "Layer 42", else the channel name.
function Coverage.LayerLabel(name)
    local num = Coverage.ParseLayer(name)
    return num and ("Layer " .. num) or name
end

function Coverage.MyTradeChannels()
    local out = {}
    for _, c in ipairs(Coverage.JoinedChannels()) do
        if c.trade then out[#out + 1] = c.name end
    end
    return out
end

-------------------------------------------------------------------------------
-- Guildmates with TravelShare (ns.db.peers, by NameKey)
--   { name, version = "1.0.2"|nil (older versions don't say), channels = {names}|nil, at = time() }
-------------------------------------------------------------------------------

local function peers()
    ns.db.peers = ns.db.peers or {}
    return ns.db.peers
end

function Coverage.NotePeer(sender, version, channels)
    local key = ns.NameKey(sender)
    if not key or key == ns.NameKey(ns.Me()) then return end
    local p = peers()[key] or {}
    peers()[key] = p
    p.name, p.at = sender, time()
    if version then p.version = version end
    if channels then p.channels = channels end
    ns.Fire("PEERS_CHANGED")
end

function Coverage.Peer(name)
    local key = ns.NameKey(name)
    return key and peers()[key]
end

function Coverage.Prune()
    local now = time()
    for k, p in pairs(peers()) do
        if type(p) ~= "table" or not p.at or now - p.at > PEER_KEEP then peers()[k] = nil end
    end
end

-------------------------------------------------------------------------------
-- Messages
-------------------------------------------------------------------------------

local function cleanName(s) return (tostring(s):gsub("[\t,]", " ")) end

function Coverage.BuildHello()
    local names = {}
    for _, n in ipairs(Coverage.MyTradeChannels()) do names[#names + 1] = cleanName(n) end
    local msg = table.concat({ "H", ns.Comm.PROTO, cleanName(ns.VERSION), table.concat(names, ",") }, "\t")
    return msg:sub(1, 255)
end

function Coverage:SendHello()
    if not (IsInGuild and IsInGuild()) then return end
    ns.Comm.Send("coverage:hello", Coverage.BuildHello)
end

-- Debounced hello after channel changes (joins come in bursts).
local helloPending = false
function Coverage:HelloSoon(delay)
    if helloPending or not ns.db then return end
    helloPending = true
    C_Timer.After(delay or 3, function()
        helloPending = false
        Coverage:SendHello()
    end)
end

function Coverage:Ping(force)
    local now = GetTime()
    if not force and now - lastPing < PING_COOLDOWN then return false end
    lastPing = now
    Coverage.lastPingAt = time()
    if IsInGuild and IsInGuild() then
        ns.Comm.Send("coverage:ping", function() return "P\t" .. ns.Comm.PROTO end)
    end
    return true
end

ns.Comm.handlers.H = function(f, sender)
    local list = {}
    for n in (f[4] or ""):gmatch("[^,]+") do list[#list + 1] = n end
    Coverage.NotePeer(sender, (f[3] and f[3] ~= "") and f[3] or nil, list)
end
ns.Comm.handlers.P = function()
    C_Timer.After(1 + math.random() * 3, function() Coverage:SendHello() end)
end

ns.On("PEER_MESSAGE", function(sender) Coverage.NotePeer(sender) end)

-------------------------------------------------------------------------------
-- Breakdown
-------------------------------------------------------------------------------

-- Guild roster: { { name, level, class, zone, online }, ... } (empty outside a guild)
function Coverage.Roster()
    local out = {}
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return out end
    for i = 1, (GetNumGuildMembers()) or 0 do
        local name, _, _, level, _, zone, _, _, online, _, class = GetGuildRosterInfo(i)
        if type(name) == "string" and not ns.IsSecret(name, level, zone, online, class) then
            out[#out + 1] = { name = name, level = level, class = class, zone = zone, online = online and true or false }
        end
    end
    return out
end

local function rosterIndex(roster)
    local idx = {}
    for _, m in ipairs(roster) do
        local k = ns.NameKey(m.name)
        if k then idx[k] = m end
    end
    return idx
end

local function peerOnline(p, idx, now)
    local m = idx[ns.NameKey(p.name)]
    if m then return m.online end
    return now - (p.at or 0) <= ONLINE_WINDOW
end

-- Returns:
--   channels = { { name, users = { names } } } sorted by name; "You" is your own name
--   unknown  = { names } online TravelShare users whose channels we don't know (older versions)
--   members  = roster with .addon ("you"|"yes"|"old"|"had"|nil), .version, .seenAt; sorted
--   counts   = { online, addonOnline, total }
function Coverage.Breakdown()
    local now, me = time(), ns.Me()
    local roster = Coverage.Roster()
    local idx = rosterIndex(roster)
    local byChannel, order = {}, {}
    local function add(channel, who)
        local k = channel:lower()
        local c = byChannel[k]
        if not c then
            local layer, lang = Coverage.ParseLayer(channel)
            c = { name = channel, layer = layer, language = lang, users = {} }
            byChannel[k] = c
            order[#order + 1] = c
        end
        c.users[#c.users + 1] = who
    end
    for _, n in ipairs(Coverage.MyTradeChannels()) do add(n, me) end
    local unknown = {}
    for _, p in pairs(peers()) do
        if type(p) == "table" and p.name and peerOnline(p, idx, now) then
            if p.channels then
                for _, n in ipairs(p.channels) do add(n, p.name) end
            else
                unknown[#unknown + 1] = p.name
            end
        end
    end
    -- By layer number; channels without one after them, by name.
    table.sort(order, function(a, b)
        if a.layer and b.layer and a.layer ~= b.layer then return a.layer < b.layer end
        if (a.layer ~= nil) ~= (b.layer ~= nil) then return a.layer ~= nil end
        return a.name:lower() < b.name:lower()
    end)
    for _, c in ipairs(order) do table.sort(c.users) end
    table.sort(unknown)

    local meKey = ns.NameKey(me)
    local online, addonOnline = 0, 0
    for _, m in ipairs(roster) do
        local k = ns.NameKey(m.name)
        local p = peers()[k]
        if k == meKey then
            m.addon, m.version, m.online = "you", ns.VERSION, true
            m.channels = Coverage.MyTradeChannels()
        elseif p then
            m.version, m.seenAt, m.channels = p.version, p.at, p.channels
            if m.online then m.addon = p.version and "yes" or "old" else m.addon = "had" end
        end
        if m.online then online = online + 1 end
        if m.online and m.addon then addonOnline = addonOnline + 1 end
    end
    table.sort(roster, function(a, b)
        if a.online ~= b.online then return a.online end
        local aa, ba = a.addon ~= nil, b.addon ~= nil
        if aa ~= ba then return aa end
        return a.name:lower() < b.name:lower()
    end)
    return { channels = order, unknown = unknown, members = roster,
        counts = { online = online, addonOnline = addonOnline, total = #roster } }
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

do
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE")
    f:RegisterEvent("CHAT_MSG_CHANNEL")
    f:SetScript("OnEvent", function(_, event, a1, _, _, channelName, _, _, zoneChannelID, index, channelBaseName)
        if not ns.db or ns.IsSecret(a1, channelName, channelBaseName, zoneChannelID, index) then return end
        local base = channelBaseName
        if (type(base) ~= "string" or base == "") and type(channelName) == "string" then
            base = channelName:match("^%d+%.%s*(.+)$") or channelName
        end
        local _, full = splitChannelName(channelName, index)
        local isTrade = zoneChannelID == 2 or Coverage.IsTradeName(base) or Coverage.IsTradeName(full)
        Coverage.NoteChannel(channelName, index, isTrade)
        if event == "CHAT_MSG_CHANNEL_NOTICE" and isTrade then
            -- Joined, left or changed layer ("Trade - English 42" -> "... 43").
            if a1 == "YOU_CHANGED" or a1 == "YOU_JOINED" then
                local num = splitChannelName(channelName, index)
                if num and full then fullById[num] = full end
            end
            Coverage:HelloSoon()
            ns.Fire("PEERS_CHANGED")
        end
    end)
end

ns.On("LOGIN", function()
    Coverage.Prune()
    -- Once the game has joined its channels, tell the guild where we listen.
    C_Timer.After(12, function() Coverage:SendHello() end)
end)

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

local WIDTH, HEIGHT = 680, 560
local PAD = 14
local ROW_H = 18
local NUM_ROWS = 24
local frame, rows, scrollBar, statusText
local offset, lines = 0, {}

local function hexClass(class)
    local r, g, b = ns.UI.Util.classColor(class)
    return ("|cff%02x%02x%02x"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

local function agoText(t)
    local d = math.max(0, time() - (t or 0))
    if d < 3600 then return math.max(1, math.floor(d / 60)) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

-- Turn the breakdown into display lines: { kind = "header"|"row"|"note", a, b, c }
function Coverage.Lines(bd)
    local T = ns.Theme
    local C = T.C
    local out = {}
    local me = ns.Me()
    local function nameList(names)
        local parts = {}
        for _, n in ipairs(names) do
            if n == me then parts[#parts + 1] = T.Hex(C.accent) .. "You|r"
            else parts[#parts + 1] = hexClass(ns.ClassOf(n)) .. ns.ShortName(n) .. "|r" end
        end
        return table.concat(parts, ", ")
    end

    local layers = {}
    for _, ch in ipairs(bd.channels) do if ch.layer then layers[#layers + 1] = tostring(ch.layer) end end
    out[#out + 1] = { kind = "header",
        a = #layers > 0 and ("TRADE LAYERS  -  %d covered: %s"):format(#layers, table.concat(layers, ", ")) or "TRADE LAYERS",
        b = "USERS", c = "COVERED BY" }
    if #bd.channels == 0 then
        out[#out + 1] = { kind = "note", a = T.Hex(C.muted) ..
            "No Trade channels found yet. Join Trade in a capital, then Refresh.|r" }
    end
    for _, ch in ipairs(bd.channels) do
        local n = #ch.users
        local col = n > 1 and C.summon or C.gold
        local label = ch.layer and ("Layer " .. ch.layer .. (ch.language and (T.Hex(C.dim) .. "  " .. ch.language .. "|r") or ""))
            or ch.name
        out[#out + 1] = { kind = "row", a = label, b = T.Hex(col) .. n .. "|r", c = nameList(ch.users) }
    end
    if #bd.unknown > 0 then
        out[#out + 1] = { kind = "row", a = T.Hex(C.muted) .. "Channels unknown|r", b = T.Hex(C.muted) .. #bd.unknown .. "|r",
            c = nameList(bd.unknown) .. T.Hex(C.dim) .. "  (older TravelShare)|r" }
    end
    local mine = {}
    for _, c in ipairs(Coverage.JoinedChannels()) do
        local label = c.id .. ". " .. c.name
        mine[#mine + 1] = c.trade and (T.Hex(C.accent) .. label .. "|r") or label
    end
    out[#out + 1] = { kind = "note", a = T.Hex(C.muted) .. "Your channels: |r" ..
        (#mine > 0 and table.concat(mine, "   ") or T.Hex(C.dim) .. "none|r") }

    out[#out + 1] = { kind = "spacer" }
    out[#out + 1] = { kind = "header",
        a = ("GUILD ROSTER  -  %d online, %d with TravelShare"):format(bd.counts.online, bd.counts.addonOnline),
        b = "LEVEL", c = "TRAVELSHARE" }
    if #bd.members == 0 then
        out[#out + 1] = { kind = "note", a = T.Hex(C.muted) .. "No guild roster (not in a guild, or still loading).|r" }
    end
    for _, m in ipairs(bd.members) do
        local name = hexClass(m.class) .. ns.ShortName(m.name) .. "|r"
        if not m.online then name = T.Hex(C.dim) .. ns.ShortName(m.name) .. "|r" end
        local status
        if m.addon == "you" then status = T.Hex(C.summon) .. "Yes  v" .. tostring(m.version) .. "|r" .. T.Hex(C.dim) .. "  (you)|r"
        elseif m.addon == "yes" then status = T.Hex(C.summon) .. "Yes  v" .. tostring(m.version) .. "|r"
        elseif m.addon == "old" then status = T.Hex(C.summon) .. "Yes|r" .. T.Hex(C.muted) .. "  (older version)|r"
        elseif m.addon == "had" then
            status = T.Hex(C.muted) .. "Yes" .. (m.version and ("  v" .. m.version) or "") .. "  (seen " .. agoText(m.seenAt) .. ")|r"
        elseif m.online then status = T.Hex(C.dim) .. "No|r"
        else status = T.Hex(C.dim) .. "-|r" end
        if m.addon and m.addon ~= "had" and m.channels and #m.channels > 0 then
            local ls = {}
            for _, n in ipairs(m.channels) do ls[#ls + 1] = Coverage.LayerLabel(n) end
            status = status .. T.Hex(C.accent) .. "  " .. table.concat(ls, ", ") .. "|r"
        end
        local zone = m.online and m.zone and (T.Hex(C.dim) .. "   " .. m.zone .. "|r") or (m.online and "" or T.Hex(C.dim) .. "   offline|r")
        out[#out + 1] = { kind = "row", a = name, b = T.Hex(C.muted) .. tostring(m.level or "") .. "|r", c = status .. zone }
    end
    return out
end

local function render()
    if not frame or not frame:IsShown() then return end
    local T = ns.Theme
    local C = T.C
    local maxOffset = math.max(0, #lines - NUM_ROWS)
    if offset > maxOffset then offset = maxOffset end
    scrollBar:SetRange(maxOffset, offset)
    for i = 1, NUM_ROWS do
        local row, line = rows[i], lines[i + offset]
        if not line or line.kind == "spacer" then
            row.a:SetText(""); row.b:SetText(""); row.c:SetText(""); row.bg:Hide()
        else
            local header = line.kind == "header"
            row.bg:SetShown(header)
            local col = header and C.muted or C.text
            for _, fs in ipairs({ row.a, row.b, row.c }) do
                fs:SetFont(STANDARD_TEXT_FONT, header and 10 or 12, "")
                fs:SetTextColor(col[1], col[2], col[3])
            end
            row.a:SetWidth(line.kind == "note" and (WIDTH - 2 * PAD - 30) or 220)
            row.a:SetText(line.a or "")
            row.b:SetText(line.b or "")
            row.c:SetText(line.c or "")
        end
    end
end

function Coverage:Refresh()
    if not frame or not frame:IsShown() then return end
    lines = Coverage.Lines(Coverage.Breakdown())
    if Coverage.lastPingAt then
        statusText:SetText(("Asked the guild %s. TravelShare users answer within a few seconds."):format(
            time() - Coverage.lastPingAt < 60 and ((time() - Coverage.lastPingAt) .. "s ago") or agoText(Coverage.lastPingAt)))
    else
        statusText:SetText("")
    end
    render()
end

local function build()
    local T = ns.Theme
    local C = T.C
    frame = T.Window("TravelShareCoverageFrame", WIDTH, HEIGHT, "Trade coverage", "TravelShare")
    frame:SetPoint("CENTER")
    frame:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then frame:Hide() end end)

    local refresh = T.Button(frame, "Refresh", 80, 24, "primary")
    refresh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -44)
    refresh:SetScript("OnClick", function()
        ns.Channels:OnUserClick()
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
        Coverage:Ping(true)
        Coverage:SendHello()
        Coverage:Refresh()
    end)
    T.Tooltip(refresh, "Refresh", "Ask guildmates running TravelShare which Trade channels they're in, and reload the guild roster.")
    frame.refresh = refresh

    statusText = T.Font(frame, 11, C.muted)
    statusText:SetPoint("LEFT", frame, "TOPLEFT", PAD, -56)
    statusText:SetPoint("RIGHT", refresh, "LEFT", -10, 0)
    statusText:SetJustifyH("LEFT")

    local panel = CreateFrame("Frame", nil, frame)
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -78)
    panel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -78)
    panel:SetHeight(NUM_ROWS * ROW_H + 8)
    T.Panel(panel, C.panel, C.border)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, offset - delta * 3)
        render()
    end)

    rows = {}
    for i = 1, NUM_ROWS do
        local r = CreateFrame("Frame", nil, panel)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -4 - (i - 1) * ROW_H)
        r:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        r.bg:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 1)
        r.a = T.Font(r, 12, C.text)
        r.a:SetPoint("LEFT", r, "LEFT", 8, 0)
        r.a:SetWidth(220)
        r.b = T.Font(r, 12, C.text)
        r.b:SetPoint("LEFT", r, "LEFT", 236, 0)
        r.b:SetWidth(60)
        r.c = T.Font(r, 12, C.text)
        r.c:SetPoint("LEFT", r, "LEFT", 300, 0)
        r.c:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        for _, fs in ipairs({ r.a, r.b, r.c }) do fs:SetJustifyH("LEFT"); fs:SetWordWrap(false) end
        rows[i] = r
    end
    scrollBar = T.ScrollBar(panel, function(v) offset = v; render() end)
    scrollBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -3, -4)
    scrollBar:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -3, 4)

    local hint = T.Font(frame, 10, C.dim)
    hint:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 12)
    hint:SetText("Only guildmates running TravelShare can report their channels. Older versions show up without them.")

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 2 then elapsed = 0; Coverage:Refresh() end
    end)
    frame:SetScript("OnShow", function()
        T.RefreshHairlines()
        T.Sound("IG_MAINMENU_OPEN")
        offset = 0
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
        Coverage:Ping()
        Coverage:Refresh()
    end)
end

function Coverage:Toggle()
    if not frame then build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function Coverage:Frame() return frame end

ns.On("PEERS_CHANGED", function() Coverage:Refresh() end)
ns.On("CACHE_CHANGED", function() Coverage:Refresh() end) -- also fires on guild roster updates
