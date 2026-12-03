-- TravelShare: "Whisper & prices" window (Sell Summons > Whisper & prices, or /ts offer).
-- Edits the whisper sent when you middle-click an alert and your summon price per zone.

local _, ns = ...

local OfferUI = {}
ns.OfferUI = OfferUI

local T = ns.Theme
local C = T.C

local W = 500
local PAD = 16
local INNER = W - 2 * PAD
local MAX_ZONE_ROWS = 8
local ZONE_ROW_H = 22

local frame, whisperBox, preview, hereLabel, hereBox, otherBox, zoneRows, moreText, emptyZones

local function O() return ns.Offer end

-------------------------------------------------------------------------------
-- Widgets
-------------------------------------------------------------------------------

-- Single-line text box. commit(text) runs on Enter or when focus leaves; Escape puts back the
-- saved value (revert() returns it).
local function input(parent, width, maxLetters, commit, revert)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetSize(width, 26)
    eb:SetAutoFocus(false)
    eb:SetFont(STANDARD_TEXT_FONT, 12, "")
    eb:SetTextColor(C.text[1], C.text[2], C.text[3])
    eb:SetTextInsets(8, 8, 0, 0)
    eb:SetMaxLetters(maxLetters)
    T.Panel(eb, C.panel, C.border)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self)
        self.reverting = true
        self:SetText(revert() or "")
        self:ClearFocus()
    end)
    eb:SetScript("OnEditFocusGained", function(self) T.SetBorderColor(self, C.accent); self:HighlightText() end)
    eb:SetScript("OnEditFocusLost", function(self)
        T.SetBorderColor(self, C.border)
        self:HighlightText(0, 0)
        if self.reverting then self.reverting = nil; return end
        commit(self:GetText() or "")
    end)
    return eb
end

local function label(parent, text, size, color)
    local fs = T.Font(parent, size or 12, color or C.text)
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    return fs
end

-------------------------------------------------------------------------------
-- Prices
-------------------------------------------------------------------------------

local function priceText(copper) return copper and O().FormatGold(copper) or "" end

-- The saved price for `zone` (nil = every other zone), as typed text.
local function savedPrice(zone)
    local s = ns.db.settings
    if zone then return priceText(s.summonPrices[zone]) end
    return priceText(s.summonPriceDefault)
end

-- Save a typed price for `zone` (nil = every other zone). Bad input is reported and undone.
local function commitPrice(zone, text, box)
    local ok, copper = O().ParseGold(text)
    if not ok then
        ns.Print("\"" .. text .. "\" isn't a price. Type gold like 5, 2.5, 2g50s or free; leave it empty for none.")
        box:SetText(savedPrice(zone))
        return
    end
    O().SetPrice(zone, copper)
end

local function zoneRow(i)
    local row = zoneRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, frame)
    row:SetSize(INNER, ZONE_ROW_H)
    row.zone = label(row, "", 12, C.text)
    row.zone:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.zone:SetWidth(INNER - 140)
    row.zone:SetWordWrap(false)
    row.price = label(row, "", 12, C.gold)
    row.price:SetPoint("RIGHT", row, "RIGHT", -40, 0)
    row.price:SetJustifyH("RIGHT")
    row.remove = T.Button(row, "x", 22, 20, "ghost")
    row.remove:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.remove:SetScript("OnClick", function(self)
        local zone = self:GetParent().zoneName
        if zone then O().SetPrice(zone, nil) end
    end)
    T.Tooltip(row.remove, "Remove", "Forget the price for this zone. Your price for other zones applies there again.")
    zoneRows[i] = row
    return row
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------

function OfferUI:Refresh()
    if not frame or not frame:IsShown() then return end
    local zone = ns.Requests.PlayerZone()
    if not whisperBox:HasFocus() then whisperBox:SetText(O().Template()) end
    preview:SetText(T.Hex(C.dim) .. "Sends:|r " .. O().Fill(O().Template(), zone))

    hereLabel:SetText("In " .. (zone or "this zone"))
    if not hereBox:HasFocus() then hereBox:SetText(zone and savedPrice(zone) or "") end
    hereBox:SetEnabled(zone ~= nil)
    if not otherBox:HasFocus() then otherBox:SetText(savedPrice(nil)) end

    local list = O().ZonePrices()
    for i = 1, MAX_ZONE_ROWS do
        local p = list[i]
        local row = zoneRow(i)
        if p then
            row.zoneName = p.zone
            local here = p.zone == zone
            row.zone:SetText(p.zone .. (here and (T.Hex(C.summon) .. "  (here)|r") or ""))
            row.price:SetText(O().FormatGold(p.copper))
            row:Show()
        else
            row.zoneName = nil
            row:Hide()
        end
    end
    emptyZones:SetShown(#list == 0)
    local more = #list - MAX_ZONE_ROWS
    moreText:SetText(more > 0 and ("+" .. more .. " more  (/ts price in that zone to change it)") or "")
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

local function build()
    zoneRows = {}
    frame = T.Window("TravelShareOfferFrame", W, 400, "Whisper & prices", "What you send and charge")
    frame.OnMoved = function(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.offerPos = { point, relPoint, x, y }
    end
    local pos = ns.db.settings.offerPos
    if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER", 0, 40) end
    frame:SetFrameStrata("DIALOG")

    local st = T.Stack(frame, PAD, 32 + 16, INNER)

    -- Whisper
    st:Add(T.Header(frame, "Whisper (middle-click an alert)", INNER), 10)
    whisperBox = input(frame, INNER, O().MAX_WHISPER,
        function(text) O().SetTemplate(text) end,
        function() return O().Template() end)
    whisperBox:SetScript("OnTextChanged", function(self, user)
        if not user then return end
        local text = O().CleanTemplate(self:GetText() or "")
        if text == "" then text = O().DEFAULT_WHISPER end
        preview:SetText(T.Hex(C.dim) .. "Sends:|r " .. O().Fill(text, ns.Requests.PlayerZone()))
    end)
    st:Add(whisperBox, 8)
    local hint = label(frame, T.Hex(C.accent) .. "{cost}|r your price in the zone you're in   " ..
        T.Hex(C.accent) .. "{zone}|r the zone's name", 11, C.muted)
    hint:SetHeight(16)
    st:Add(hint, 4)
    preview = label(frame, "", 11, C.text)
    preview:SetWidth(INNER)
    preview:SetHeight(30)
    preview:SetWordWrap(true)
    preview:SetJustifyV("TOP")
    st:Add(preview, 8)
    local reset = T.Button(frame, "Reset to default", 130, 24, "ghost")
    reset:SetScript("OnClick", function()
        whisperBox:ClearFocus()
        O().SetTemplate(nil)
    end)
    T.Tooltip(reset, "Reset to default", "\"" .. O().DEFAULT_WHISPER .. "\"")
    st:Add(reset, 18)

    -- Prices
    st:Add(T.Header(frame, "Summon price", INNER), 10)
    local LABEL_W = 200
    hereLabel = label(frame, "In this zone", 12, C.text)
    hereLabel:SetWidth(LABEL_W)
    hereLabel:SetWordWrap(false)
    hereLabel:SetHeight(26)
    st:Add(hereLabel, 8)
    -- The price being typed belongs to the zone you were in when you started typing.
    hereBox = input(frame, 100, 12,
        function(text) if hereBox.zone then commitPrice(hereBox.zone, text, hereBox) end end,
        function() return hereBox.zone and savedPrice(hereBox.zone) or "" end)
    hereBox:HookScript("OnEditFocusGained", function(self) self.zone = ns.Requests.PlayerZone() end)
    hereBox:SetPoint("LEFT", hereLabel, "LEFT", LABEL_W, 0)
    T.Tooltip(hereBox, "Price in this zone", "Gold, e.g. 5, 2.5, 2g50s or free. Leave it empty to use your price for other zones.")

    local otherLabel = label(frame, "Every other zone", 12, C.text)
    otherLabel:SetWidth(LABEL_W)
    otherLabel:SetHeight(26)
    st:Add(otherLabel, 14)
    otherBox = input(frame, 100, 12,
        function(text) commitPrice(nil, text, otherBox) end,
        function() return savedPrice(nil) end)
    otherBox:SetPoint("LEFT", otherLabel, "LEFT", LABEL_W, 0)
    T.Tooltip(otherBox, "Price in other zones", "Used in zones without their own price. Leave it empty and {cost} says \"" .. O().NO_PRICE .. "\".")
    local fmt = label(frame, "gold: 5, 2.5, 2g50s, free", 11, C.dim)
    fmt:SetPoint("LEFT", hereBox, "RIGHT", 10, 0)

    local listHead = label(frame, "ZONES WITH THEIR OWN PRICE", 10, C.muted)
    listHead:SetHeight(16)
    st:Add(listHead, 8)
    local listTop = st.y
    for i = 1, MAX_ZONE_ROWS do
        local row = zoneRow(i)
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(listTop + (i - 1) * ZONE_ROW_H))
        row:Hide()
    end
    emptyZones = label(frame, "None yet. Stand in a zone and set a price above.", 11, C.dim)
    emptyZones:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 8, -(listTop + 4))
    moreText = label(frame, "", 11, C.dim)
    moreText:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 8, -(listTop + MAX_ZONE_ROWS * ZONE_ROW_H + 2))
    frame:SetHeight(listTop + MAX_ZONE_ROWS * ZONE_ROW_H + 18 + 16)

    frame:SetScript("OnShow", function()
        T.RefreshHairlines()
        T.Sound("IG_MAINMENU_OPEN")
        OfferUI:Refresh()
    end)
    frame:SetScript("OnHide", function()
        -- Save whatever is being typed.
        for _, eb in ipairs({ whisperBox, hereBox, otherBox }) do
            if eb:HasFocus() then eb:ClearFocus() end
        end
    end)
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:SetScript("OnEvent", function()
        -- Save a price being typed (to the zone it was started in) before the labels move on.
        if hereBox:HasFocus() then hereBox:ClearFocus() end
        OfferUI:Refresh()
    end)
end

function OfferUI:Toggle()
    if not frame then build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function OfferUI:Frame() return frame end
function OfferUI:Boxes() return whisperBox, hereBox, otherBox end
function OfferUI:ZoneRows() return zoneRows end

ns.On("OFFER_CHANGED", function() OfferUI:Refresh() end)
