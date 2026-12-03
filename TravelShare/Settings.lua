-- TravelShare: settings window (also listed under Game Menu > Options > AddOns).

local _, ns = ...

local Settings_ = {}
ns.Settings = Settings_

local T = ns.Theme
local C = T.C

local WIDTH, HEIGHT = 990, 650
local COL_W = 290
local PAD = 20

local frame
local widgets = {}
local channelStatus, zonesText

local function S() return ns.db.settings end

local function addCheck(stack, label, desc, get, set)
    local c = T.Check(frame, label, desc, get, set, COL_W)
    widgets[#widgets + 1] = c
    return stack:Add(c, desc and 12 or 8)
end

local function refreshAll()
    if not frame or not frame:IsShown() then return end
    for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end

    local joined = ns.Channels:JoinedList()
    local parts = {}
    for _, n in ipairs(joined) do parts[#parts + 1] = "/" .. n end
    local left = {}
    for n in pairs(S().leftManually) do left[#left + 1] = "/" .. n end
    local text
    if #parts > 0 then
        text = T.Hex(C.summon) .. "Joined:|r " .. table.concat(parts, ", ")
    else
        text = T.Hex(C.dim) .. "Not in a summon channel|r"
    end
    if #left > 0 then
        text = text .. "\n" .. T.Hex(C.gold) .. "You left " .. table.concat(left, ", ") ..
            " yourself, so it won't be rejoined. Untick and tick auto-join to rejoin.|r"
    end
    channelStatus:SetText(text)

    local a = S().alerts
    local zones = {}
    for z in pairs(a.zones) do zones[#zones + 1] = z end
    table.sort(zones)
    if a.allZones then
        zonesText:SetText(T.Hex(C.summon) .. "Alerting in every zone.|r")
    elseif #zones == 0 then
        zonesText:SetText(T.Hex(C.dim) .. "No zones picked yet. Tick \"Alert me in <zone>\" in the Sell Summons window, or type /ts alerts here.|r")
    else
        zonesText:SetText(T.Hex(C.muted) .. "Alert zones:|r " .. table.concat(zones, ", "))
    end
end
Settings_.Refresh = refreshAll

local function build()
    frame = T.Window("TravelShareSettingsFrame", WIDTH, HEIGHT, "Settings", "TravelShare")
    frame:SetPoint("CENTER")

    local top = 32 + 18
    local left = T.Stack(frame, PAD, top, COL_W)
    local right = T.Stack(frame, PAD + COL_W + 40, top, COL_W)

    ---------------------------------------------------------------- left column
    left:Add(T.Header(frame, "Guild sharing", COL_W), 10)
    addCheck(left, "Share with guild",
        "Send what you see to guildmates running TravelShare and answer their sync requests.",
        function() return S().share end, function(v) S().share = v end)
    addCheck(left, "Auto-reply to !summons",
        "Answer !summons (or !travel) in guild chat with the cheapest summon offers. Portals aren't posted. Only one TravelShare user replies.",
        function() return S().autoReply end, function(v) S().autoReply = v end)
    addCheck(left, "Notify me about new listings",
        "Print a chat line when a guildmate shares a listing you didn't have.",
        function() return S().notify end, function(v) S().notify = v end)

    left:Space(6)
    left:Add(T.Header(frame, "Filtering", COL_W), 10)
    addCheck(left, "Require mage / warlock",
        "Only count portal offers from mages and summon offers from warlocks.",
        function() return S().requireClass end, function(v) S().requireClass = v end)
    addCheck(left, "Record portals outside capitals",
        "Summons are recorded everywhere. This also records portal offers outside capitals. Mostly useful for testing.",
        function() return S().recordAnywhere end, function(v) S().recordAnywhere = v; ns.Fire("CACHE_CHANGED") end)

    left:Space(6)
    left:Add(T.Header(frame, "Display", COL_W), 10)
    addCheck(left, "Show minimap button", nil,
        function() return not S().minimap.hide end,
        function(v) S().minimap.hide = not v; ns.UI:UpdateMinimapButton() end)
    -- Price format dropdown: 1g10s / 1g 10s / coin icons.
    local priceBox = CreateFrame("Frame", nil, frame)
    priceBox:SetSize(COL_W, 46)
    local priceLabel = T.Font(priceBox, 12, C.text)
    priceLabel:SetPoint("TOPLEFT", priceBox, "TOPLEFT", 0, 0)
    priceLabel:SetText("Price format")
    local priceBtn = T.Button(priceBox, "", 190, 24)
    priceBtn:SetPoint("TOPLEFT", priceBox, "TOPLEFT", 0, -18)
    priceBtn.label:ClearAllPoints()
    priceBtn.label:SetPoint("LEFT", priceBtn, "LEFT", 8, 0)
    priceBtn.label:SetPoint("RIGHT", priceBtn, "RIGHT", -20, 0)
    priceBtn.label:SetJustifyH("LEFT")
    local arrow = T.Font(priceBtn, 11, C.muted)
    arrow:SetPoint("RIGHT", priceBtn, "RIGHT", -8, 0)
    arrow:SetText("v")
    priceBtn:SetScript("OnMouseDown", nil) -- keep the label left-aligned (no press nudge)
    priceBtn:SetScript("OnMouseUp", nil)
    local util = ns.UI.Util
    local priceItems = {}
    for _, f in ipairs(ns.UI.PRICE_FORMATS) do
        priceItems[#priceItems + 1] = {
            key = f.key, label = "",
            run = function()
                S().priceFormat = f.key
                priceBox:Refresh()
                ns.UI:Refresh()
            end,
        }
    end
    priceBtn:SetScript("OnClick", function()
        T.Sound("U_CHAT_SCROLL_BUTTON")
        local cur = S().priceFormat
        for _, item in ipairs(priceItems) do
            local text = util.priceFormatLabel(item.key)
            item.label = item.key == cur and (T.Hex(C.accent) .. "> |r" .. text) or ("   " .. text)
        end
        util.openMenu({}, priceItems, "Price format")
    end)
    T.Tooltip(priceBtn, "Price format", "How prices are shown in the TravelShare window: 1g10s, 1g 10s, or gold and silver coin icons.")
    function priceBox:Refresh() priceBtn:SetLabel(util.priceFormatLabel(S().priceFormat)) end
    priceBox:Refresh()
    priceBox.button = priceBtn
    Settings_.priceFormat = priceBox
    widgets[#widgets + 1] = priceBox
    left:Add(priceBox, 8)

    -- Slider positions -> minutes (0 = keep forever), finer steps where they matter.
    local TTL_STEPS = { 0, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 360, 480, 720, 960, 1200, 1440 }
    Settings_.TTL_STEPS = TTL_STEPS
    local function ttlStep(minutes)
        local best, bestD = 1, math.huge
        for i, m in ipairs(TTL_STEPS) do
            local d = math.abs(m - minutes)
            if d < bestD then best, bestD = i, d end
        end
        return best
    end
    local ttl = T.Slider(frame, "Keep listings for", 1, #TTL_STEPS, 1,
        function() return ttlStep(math.floor(S().ttl / 60 + 0.5)) end,
        function(v)
            v = math.max(1, math.min(#TTL_STEPS, v))
            S().ttl = TTL_STEPS[v] * 60; ns.Cache:Prune(); ns.Fire("CACHE_CHANGED")
        end,
        function(v) return ns.FormatTTL(TTL_STEPS[math.max(1, math.min(#TTL_STEPS, v))] * 60) end, COL_W)
    T.Tooltip(ttl.slider, "Keep listings for",
        "How long a listing stays after the seller's last ad, from forever (far left) to 24 hours. A seller saying they're done always removes it.")
    widgets[#widgets + 1] = ttl
    left:Add(ttl, 8)

    --------------------------------------------------------------- right column
    right:Add(T.Header(frame, "Chat sources", COL_W), 10)
    local srcNote = T.Font(frame, 11, C.muted)
    srcNote:SetWidth(COL_W)
    srcNote:SetJustifyH("LEFT")
    srcNote:SetText("Summons are recorded from these anywhere. Portals only in capitals.")
    srcNote:SetHeight(14)
    right:Add(srcNote, 8)
    local sources = {
        { "trade", "Trade", "" },
        { "say", "Say", "" },
        { "yell", "Yell", "" },
        { "summon", "/summon and /summons channels", "" },
        { "other", "Other channels", "General, LFG, Services..." },
    }
    for _, src in ipairs(sources) do
        local key = src[1]
        addCheck(right, src[2] .. "  " .. T.Hex(C.dim) .. src[3] .. "|r", nil,
            function() return S().channels[key] end,
            function(v) S().channels[key] = v; ns.Fire("CACHE_CHANGED") end)
    end

    right:Space(6)
    right:Add(T.Header(frame, "Summon channels", COL_W), 10)
    addCheck(right, "Join /summons and /summon for me",
        "Joins both channels now and keeps you in them on every character, so offers are recorded wherever you are. Unticking leaves only the channels TravelShare joined.",
        function() return S().autoJoin end,
        function(v) ns.Channels:SetAutoJoin(v); C_Timer.After(2.5, refreshAll) end)
    addCheck(right, "Show their messages in chat",
        "Off keeps the channels out of your chat windows. TravelShare still reads them.",
        function() return S().showChannelInChat end,
        function(v) ns.Channels:SetShowInChat(v) end)

    channelStatus = T.Font(frame, 11, C.muted)
    channelStatus:SetWidth(COL_W)
    channelStatus:SetWordWrap(true)
    channelStatus:SetHeight(30)
    channelStatus:SetJustifyV("TOP")
    right:Add(channelStatus, 14)

    right:Space(4)
    right:Add(T.Header(frame, "Cache", COL_W), 10)
    local clear = T.Button(frame, "Clear my cache", 130, 24)
    right:Add(clear, 8)
    local armed
    clear:SetScript("OnClick", function(self)
        if not armed then
            armed = true
            self:SetLabel(T.Hex(C.danger) .. "Click to confirm|r")
            C_Timer.After(3, function() armed = false; self:SetLabel("Clear my cache") end)
            return
        end
        armed = false
        self:SetLabel("Clear my cache")
        wipe(ns.db.cache); wipe(ns.db.closed)
        ns.Fire("CACHE_CHANGED")
        ns.Print("Cache cleared.")
    end)

    -------------------------------------------------------- third column: selling
    local third = T.Stack(frame, PAD + 2 * (COL_W + 40), top, COL_W)
    third:Add(T.Header(frame, "Summon request alerts", COL_W), 10)
    addCheck(third, "Alert me about summon requests",
        "Pops up a card when someone asks for a summon (\"WTB summon to Kargath\") while you're in a zone where alerts are on. Set per character: on for warlocks, off for other classes until you tick it.",
        function() return ns.AlertsEnabled() end,
        function(v) ns.SetAlertsEnabled(v) end)
    addCheck(third, "Alert in every zone",
        "Off: only in the zones you've allowed (Sell Summons window > Alert me in <zone>).",
        function() return S().alerts.allZones end,
        function(v) S().alerts.allZones = v; ns.Fire("ALERTS_CHANGED") end)
    addCheck(third, "Only requests to the zone I'm in",
        "Skip requests for other places, e.g. stay quiet about BRD requests while you're in Orgrimmar.",
        function() return S().alerts.onlyHere end,
        function(v) S().alerts.onlyHere = v; ns.Fire("ALERTS_CHANGED") end)
    addCheck(third, "Play a sound", nil,
        function() return S().alerts.sound end, function(v) S().alerts.sound = v end)
    local dur = T.Slider(frame, "Alert stays for", 5, 60, 1,
        function() return S().alerts.duration or 20 end,
        function(v) S().alerts.duration = v end,
        function(v) return v .. " s" end, COL_W)
    widgets[#widgets + 1] = dur
    third:Add(dur, 8)

    zonesText = T.Font(frame, 11, C.muted)
    zonesText:SetWidth(COL_W)
    zonesText:SetWordWrap(true)
    zonesText:SetJustifyH("LEFT")
    zonesText:SetJustifyV("TOP")
    zonesText:SetHeight(30)
    third:Add(zonesText, 10)

    local clearZones = T.Button(frame, "Clear alert zones", 130, 24)
    third:Add(clearZones, 6)
    clearZones:SetScript("OnClick", function()
        wipe(S().alerts.zones)
        ns.Fire("ALERTS_CHANGED")
    end)
    local testAlert = T.Button(frame, "Test alert", 90, 24, "ghost")
    testAlert:SetPoint("LEFT", clearZones, "RIGHT", 8, 0)
    testAlert:SetScript("OnClick", function() ns.Alert:Test() end)

    local how = T.Font(frame, 11, C.dim)
    how:SetWidth(COL_W)
    how:SetWordWrap(true)
    how:SetJustifyH("LEFT")
    how:SetText("On the alert: left-click to invite, middle-click to whisper your offer and invite, right-click to dismiss, shift-right-click to stop alerts until you log in again. Drag it to move it.")
    how:SetHeight(56)
    third:Add(how, 12)

    third:Space(6)
    third:Add(T.Header(frame, "Sell Summons window", COL_W), 10)
    local reqTtl = T.Slider(frame, "Keep requests for", 2, 30, 1,
        function() return math.floor((S().requestTtl or 600) / 60) end,
        function(v) S().requestTtl = v * 60; ns.Requests:Prune(); ns.Fire("REQUESTS_CHANGED") end,
        function(v) return v .. " min" end, COL_W)
    widgets[#widgets + 1] = reqTtl
    third:Add(reqTtl, 8)
    local openSell = T.Button(frame, "Open Sell Summons", 150, 24, "primary")
    third:Add(openSell, 8)
    openSell:SetScript("OnClick", function() ns.SellUI:Toggle() end)

    local version = T.Font(frame, 10, C.dim)
    version:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, 14)
    version:SetJustifyH("RIGHT")
    version:SetText("TravelShare v" .. ns.VERSION .. "   /ts config")

    frame:SetScript("OnShow", function() T.RefreshHairlines(); T.Sound("IG_MAINMENU_OPEN"); refreshAll() end)
end

local function anchorNextToMain()
    local main = ns.UI:Frame()
    frame:ClearAllPoints()
    if main and main:IsShown() then
        frame:SetPoint("TOPLEFT", main, "TOPRIGHT", 8, 0)
    else
        frame:SetPoint("CENTER")
    end
end

function Settings_:Toggle()
    ns.Channels:OnUserClick()
    if not frame then build() end
    if frame:IsShown() then
        frame:Hide()
    else
        anchorNextToMain()
        frame:Show()
    end
end

ns.On("CHANNELS_CHANGED", refreshAll)
ns.On("ALERTS_CHANGED", refreshAll)

-------------------------------------------------------------------------------
-- Entry in the game's Options > AddOns list
-------------------------------------------------------------------------------

ns.On("LOGIN", function()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local canvas = CreateFrame("Frame")
    canvas:SetScript("OnShow", function() T.RefreshHairlines() end) -- reparented into the Options panel
    local title = T.Font(canvas, 18, C.text)
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("TravelShare")
    local desc = T.Font(canvas, 12, C.muted)
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    desc:SetWidth(520)
    desc:SetWordWrap(true)
    desc:SetText("Caches portal and summon offers from capitals and summon channels, and shares them with your guild.")
    local open = T.Button(canvas, "Open TravelShare settings", 200, 26, "primary")
    open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
        if not frame or not frame:IsShown() then Settings_:Toggle() end
    end)
    pcall(function()
        local category = Settings.RegisterCanvasLayoutCategory(canvas, "TravelShare")
        Settings.RegisterAddOnCategory(category)
    end)
end)
