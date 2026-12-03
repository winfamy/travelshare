-- TravelShare: Sell Summons window - players asking for a summon ("WTB summon to Kargath").

local _, ns = ...

local SellUI = {}
ns.SellUI = SellUI

local T = ns.Theme
local C = T.C

local ROW_H = 22
local NUM_ROWS = 12
local PAD = 14
local WIDTH = 840
local SCROLL_W = 10

local COLUMNS = {
    { label = "Player",   width = 150 },
    { label = "Wants",    width = 330 },
    { label = "Offering", width = 100 },
    { label = "Seen",     width = 60 },
    { label = "Heard in", width = 160 },
}

local FILTERS = {
    { key = "all",  label = "All requests" },
    { key = "zone", label = "To this zone" },
}

local frame, rows, list, offset = nil, {}, {}, 0
local statusText, footerText, emptyText, scrollBar, alertCheck, filterButtons

local function U() return ns.UI.Util end

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------

local function destText(r) return ns.Parser.DestNames("summon", r.dests, false) end

-- The offer whisper is your template from Whisper & prices (Offer.lua).
local MENU_ITEMS = {
    { label = "Invite to group",            run = function(r) ns.Offer.Invite(r.buyer) end },
    { label = "Whisper offer + invite",     run = function(r) ns.Offer.WhisperAndInvite(r.buyer) end,
      tip = function() return "Whispers: \"" .. ns.Offer.Text() .. "\"" end },
    { label = "Open whisper",               run = function(r) U().whisper(r.buyer) end },
    { label = "Remove from list",           run = function(r) ns.Requests:Remove(r.buyer) end },
}
SellUI.MENU_ITEMS = MENU_ITEMS

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

local function tooltip(self, r)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local cr, cg, cb = U().classColor(r.class)
    GameTooltip:AddLine(ns.ShortName(r.buyer), cr, cg, cb)
    GameTooltip:AddLine("Asking for a summon", C.muted[1], C.muted[2], C.muted[3])
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("\"" .. (r.msg or "") .. "\"", 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    local m = C.muted
    GameTooltip:AddDoubleLine("Wants", destText(r), m[1], m[2], m[3], 1, 1, 1)
    GameTooltip:AddDoubleLine("Offering", U().priceString(r), m[1], m[2], m[3], 1, 1, 1)
    local chan = ns.CHANNEL_NAMES[r.channel] or "?"
    GameTooltip:AddDoubleLine("Heard", ns.FormatAge(time() - r.seenAt) .. " ago in " .. chan ..
        (r.zone and (", " .. r.zone) or ""), m[1], m[2], m[3], 1, 1, 1)
    if r.source then
        GameTooltip:AddDoubleLine("Shared by", ns.ShortName(r.source), m[1], m[2], m[3], 1, 1, 1)
    end
    local why = ns.Alert:Why(r)
    if why then
        GameTooltip:AddDoubleLine("Alert", "none: " .. why, m[1], m[2], m[3], C.gold[1], C.gold[2], C.gold[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: whisper   Right-click: menu", C.accent[1], C.accent[2], C.accent[3])
    GameTooltip:Show()
end

local function createRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(C.summon[1], C.summon[2], C.summon[3], 0.08)
    row.bar = row:CreateTexture(nil, "OVERLAY")
    row.bar:SetColorTexture(C.summon[1], C.summon[2], C.summon[3], 1)
    row.bar:SetPoint("TOPLEFT")
    row.bar:SetPoint("BOTTOMLEFT")
    T.Hairline(row.bar, "W", 2)
    row.bar:Hide()

    row.cells = {}
    local x = 8
    for c, col in ipairs(COLUMNS) do
        local fs = T.Font(row, 12, C.text)
        fs:SetWordWrap(false)
        fs:SetJustifyH("LEFT")
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        fs:SetWidth(col.width - 8)
        row.cells[c] = fs
        x = x + col.width
    end

    row:SetScript("OnEnter", function(self)
        if not self.req then return end
        self.bar:Show()
        tooltip(self, self.req)
    end)
    row:SetScript("OnLeave", function(self) self.bar:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self, button)
        local r = self.req
        if not r then return end
        ns.Channels:OnUserClick()
        GameTooltip:Hide()
        if button == "RightButton" then
            U().openMenu(r, MENU_ITEMS, r.buyer, r.class)
        else
            U().closeMenu()
            U().whisper(r.buyer)
        end
    end)
    return row
end

local function fillRow(row, r, now, stripe, zone, sub)
    row.req = r
    row.bg:SetColorTexture(1, 1, 1, stripe and 0.025 or 0)
    local cr, cg, cb = U().classColor(r.class)
    row.cells[1]:SetText(ns.ShortName(r.buyer))
    row.cells[1]:SetTextColor(cr, cg, cb)
    local here = ns.Requests.WantsZone(r, zone, sub)
    local dests = destText(r)
    if dests == "?" then dests = T.Hex(C.dim) .. "not said|r" end
    row.cells[2]:SetText(dests .. (here and (T.Hex(C.summon) .. "  (here)|r") or ""))
    row.cells[3]:SetText(U().priceString(r))
    local age = now - r.seenAt
    row.cells[4]:SetText(ns.FormatAge(age))
    local fade = math.min(1, age / (ns.db.settings.requestTtl or 600))
    row.cells[4]:SetTextColor(
        C.text[1] + (C.dim[1] - C.text[1]) * fade,
        C.text[2] + (C.dim[2] - C.text[2]) * fade,
        C.text[3] + (C.dim[3] - C.text[3]) * fade)
    local chan = ns.CHANNEL_NAMES[r.channel] or "?"
    if r.source then
        row.cells[5]:SetText(chan .. "  " .. U().sourceString(r))
    else
        row.cells[5]:SetText(chan .. (r.zone and (T.Hex(C.dim) .. "  " .. r.zone .. "|r") or ""))
    end
    row:Show()
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------

function SellUI:Refresh()
    if not frame or not frame:IsShown() then return end
    local s = ns.db.settings
    list = ns.Requests:List(s.sellFilter)
    local now = time()
    local zone, sub = ns.Requests.PlayerZone()

    local maxOffset = math.max(0, #list - NUM_ROWS)
    if offset > maxOffset then offset = maxOffset end
    scrollBar:SetRange(maxOffset, offset)
    for i = 1, NUM_ROWS do
        local r = list[i + offset]
        if r then fillRow(rows[i], r, now, i % 2 == 0, zone, sub) else rows[i].req = nil; rows[i]:Hide() end
    end

    if #list == 0 then
        if s.sellFilter == "zone" then
            emptyText:SetText("Nobody is asking for a summon to " .. (zone or "this zone") .. " right now.\n\n" ..
                T.Hex(C.dim) .. "Switch to All requests to see every ask.|r")
        else
            emptyText:SetText("No summon requests heard yet.\n\n" .. T.Hex(C.dim) ..
                "Requests like \"WTB summon to Kargath\" or \"LF lock for a summon to BRD\" show up here.|r")
        end
    end
    emptyText:SetShown(#list == 0)

    for _, b in ipairs(filterButtons) do b:SetActive(b.filterKey == s.sellFilter) end
    filterButtons[2]:SetLabel(zone and ("To " .. zone) or "To this zone")

    local a = s.alerts
    local alertState
    if not ns.AlertsEnabled() then
        alertState = T.Hex(C.dim) .. "alerts off|r"
    elseif ns.Alert:Muted() then
        alertState = T.Hex(C.gold) .. "alerts paused this session|r"
    elseif ns.Alert:AllowedHere() then
        alertState = T.Hex(C.summon) .. (a.onlyHere and "alerting for requests to this zone|r" or "alerting for every request|r")
    else
        alertState = T.Hex(C.dim) .. "no alerts in this zone|r"
    end
    local price = ns.Offer.PriceFor(zone)
    statusText:SetText("You're in " .. T.Hex(C.text) .. (zone or "?") .. "|r" ..
        (sub and sub ~= zone and (T.Hex(C.dim) .. " (" .. sub .. ")|r") or "") ..
        "   " .. T.Hex(C.muted) .. "your price|r " .. T.Hex(C.text) ..
        (price and ns.Offer.FormatGold(price) or (T.Hex(C.dim) .. "not set")) .. "|r   " .. alertState)
    alertCheck.text:SetText("Alert me in " .. (zone or "this zone"))
    alertCheck:Refresh()

    local total = ns.Requests:Count()
    footerText:SetText(("%d request%s   %sshowing %d   expire after %dm|r"):format(
        total, total == 1 and "" or "s", T.Hex(C.muted), #list, math.floor((s.requestTtl or 600) / 60)))
end

local function scrollBy(delta)
    local maxOffset = math.max(0, #list - NUM_ROWS)
    offset = math.max(0, math.min(maxOffset, offset - delta * 3))
    SellUI:Refresh()
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

local function build()
    local row1 = 32 + 40
    local listTop = row1 + 36
    local height = listTop + 26 + NUM_ROWS * ROW_H + 44
    frame = T.Window("TravelShareSellFrame", WIDTH, height, "Sell Summons", "Players asking for a summon")
    frame.OnMoved = function(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.sellPos = { point, relPoint, x, y }
    end
    local pos = ns.db.settings.sellPos
    if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER", 0, -40) end

    local dot = frame:CreateTexture(nil, "ARTWORK")
    dot:SetSize(7, 7)
    dot:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 1, -(32 + 16))
    dot:SetColorTexture(C.summon[1], C.summon[2], C.summon[3], 1)
    statusText = T.Font(frame, 12, C.muted)
    statusText:SetPoint("LEFT", dot, "RIGHT", 8, 0)

    filterButtons = {}
    local prev
    for i, flt in ipairs(FILTERS) do
        local b = T.Button(frame, flt.label, i == 1 and 110 or 170, 26)
        b.filterKey = flt.key
        if prev then b:SetPoint("LEFT", prev, "RIGHT", -1, 0) else b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -row1) end
        b:SetScript("OnClick", function()
            ns.Channels:OnUserClick()
            ns.db.settings.sellFilter = flt.key
            offset = 0
            SellUI:Refresh()
        end)
        filterButtons[i] = b
        prev = b
    end

    local settings = T.Button(frame, "Settings", 80, 26, "ghost")
    settings:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -row1)
    settings:SetScript("OnClick", function() ns.Channels:OnUserClick(); ns.Settings:Toggle() end)

    local offer = T.Button(frame, "Whisper & prices", 124, 26, "ghost")
    offer:SetPoint("RIGHT", settings, "LEFT", -6, 0)
    offer:SetScript("OnClick", function() ns.Channels:OnUserClick(); ns.OfferUI:Toggle() end)
    T.Tooltip(offer, "Whisper & prices",
        "Set the whisper sent when you middle-click an alert, and what you charge in each zone.")
    SellUI.offerButton = offer

    local test = T.Button(frame, "Test alert", 86, 26, "ghost")
    test:SetPoint("RIGHT", offer, "LEFT", -6, 0)
    test:SetScript("OnClick", function() ns.Alert:Test() end)
    T.Tooltip(test, "Test alert", "Shows a sample alert so you can see it and drag it where you want it.")

    alertCheck = T.Check(frame, "Alert me in this zone", nil,
        function()
            local zone = ns.Requests.PlayerZone()
            return zone and ns.db.settings.alerts.zones[zone] == true or ns.db.settings.alerts.allZones
        end,
        function(v)
            local a = ns.db.settings.alerts
            local zone = ns.Requests.PlayerZone()
            if not zone then return end
            if a.allZones and not v then
                ns.Print("Alerts are set to every zone. Untick \"Alert in every zone\" in Settings to pick zones.")
                return
            end
            a.zones[zone] = v or nil
            if v and not ns.AlertsEnabled() then ns.SetAlertsEnabled(true) end
            ns.Fire("ALERTS_CHANGED")
        end, 210)
    alertCheck:SetPoint("RIGHT", test, "LEFT", -12, -2)
    T.Tooltip(alertCheck, "Alerts in this zone",
        "Pop up an alert when someone asks for a summon to the zone you're standing in. Each zone is remembered; tick it once per zone you sell summons from.")

    local panel = CreateFrame("Frame", nil, frame)
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -listTop)
    panel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -listTop)
    panel:SetHeight(24 + NUM_ROWS * ROW_H + 2)
    T.Panel(panel, C.panel, C.border)

    local x = 1
    for _, col in ipairs(COLUMNS) do
        local h = T.Font(panel, 10, C.muted)
        h:SetPoint("TOPLEFT", panel, "TOPLEFT", x + 8, -8)
        h:SetText(col.label:upper())
        x = x + col.width
    end
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
    T.Hairline(line, "H", 1)
    line:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -25)
    line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -25)

    local content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -26)
    content:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(SCROLL_W + 2), -26)
    content:SetHeight(NUM_ROWS * ROW_H)
    content:EnableMouseWheel(true)
    content:SetScript("OnMouseWheel", function(_, delta) scrollBy(delta) end)

    scrollBar = T.ScrollBar(panel, function(v) offset = v; SellUI:Refresh() end)
    scrollBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -3, -29)
    scrollBar:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -3, 4)

    for i = 1, NUM_ROWS do rows[i] = createRow(content, i) end

    emptyText = T.Font(content, 13, C.muted)
    emptyText:SetPoint("CENTER", content, "CENTER", 0, 10)
    emptyText:SetWidth(WIDTH - 160)
    emptyText:SetJustifyH("CENTER")

    local hint = T.Font(frame, 11, C.dim)
    hint:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 2, 16)
    hint:SetJustifyH("RIGHT")
    hint:SetWordWrap(false)
    hint:SetText("Left-click: whisper  /  Right-click: invite, offer, remove")
    footerText = T.Font(frame, 11, C.text)
    footerText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD + 2, 16)
    footerText:SetPoint("RIGHT", hint, "LEFT", -16, 0)
    footerText:SetJustifyH("LEFT")
    footerText:SetWordWrap(false)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then elapsed = 0; SellUI:Refresh() end
    end)
    frame:SetScript("OnShow", function()
        T.RefreshHairlines()
        T.Sound("IG_MAINMENU_OPEN")
        SellUI:Refresh()
    end)
    frame:SetScript("OnHide", function() U().closeMenu() end)
end

function SellUI:Toggle()
    ns.Channels:OnUserClick()
    if not frame then build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function SellUI:Frame() return frame end
function SellUI:List() return list end
function SellUI:Rows() return rows end

ns.On("REQUESTS_CHANGED", function() SellUI:Refresh() end)
ns.On("ALERTS_CHANGED", function() SellUI:Refresh() end)
ns.On("OFFER_CHANGED", function() SellUI:Refresh() end)
