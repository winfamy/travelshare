-- TravelShare: main window (folder browser) and minimap button.

local _, ns = ...

local UI = {}
ns.UI = UI

local T = ns.Theme
local C = T.C

local ROW_H = 22
local NUM_ROWS = 16
local PAD = 14
local WIDTH = 900
local SCROLL_W = 10
local INDENT = { [1] = 14, [2] = 30 }

local ICON_PORTAL = "Interface\\Icons\\Spell_Arcane_PortalOrgrimmar"
local ICON_SUMMON = "Interface\\Icons\\Spell_Shadow_Twilight"
local ICON_MINIMAP = "Interface\\Icons\\Spell_Arcane_PortalIronForge"

local GROUP_COLORS = {
    portal = C.accent, raid = C.gold, dungeon = C.summon, wb = C.danger, city = C.accent,
    ek = C.text, kal = C.text, event = C.gold, none = C.muted,
}

local COLUMNS = {
    { key = "seller", label = "Seller",       width = 140 },
    { key = "kind",   label = "Type",         width = 88 },
    { key = nil,      label = "From",         width = 116 },
    { key = nil,      label = "To",           width = 208 },
    { key = "price",  label = "Price",        width = 88 },
    { key = "seen",   label = "Seen",         width = 50 },
    { key = "source", label = "Shared",       width = 162 },
}

local FILTERS = {
    { key = "all",    label = "All" },
    { key = "summon", label = "Summons" },
    { key = "portal", label = "Portals" },
    { key = "mine",   label = "My cache" },
}

local frame, rows, headers, filterButtons, regionButtons, statusText, statusDot, footerText, emptyText
local scrollBar, search, collapseBtn
local tree, offset, query = {}, 0, ""
local overscroll = 0 -- lets a just-toggled folder stay put even past the normal scroll end

-------------------------------------------------------------------------------
-- Formatting helpers
-------------------------------------------------------------------------------

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return C.text[1], C.text[2], C.text[3]
end

-- Price formats for the window (picked in Settings > Display).
local PRICE_FORMATS = {
    { key = "compact", label = "1g10s" },
    { key = "spaced",  label = "1g 10s" },
    { key = "icons",   label = "Coin icons" },
}
UI.PRICE_FORMATS = PRICE_FORMATS

-- Coin icons are built here rather than with GetCoinTextureString, which the WoW Forever client
-- doesn't provide in a usable form.
local COIN_ICONS = {
    { size = 10000, tex = "Interface\\MoneyFrame\\UI-GoldIcon" },
    { size = 100,   tex = "Interface\\MoneyFrame\\UI-SilverIcon" },
    { size = 1,     tex = "Interface\\MoneyFrame\\UI-CopperIcon" },
}
local function coinIcons(copper)
    local parts, rest = {}, copper
    for _, c in ipairs(COIN_ICONS) do
        local n = math.floor(rest / c.size)
        rest = rest % c.size
        if n > 0 then parts[#parts + 1] = n .. "|T" .. c.tex .. ":0:0:2:0|t" end
    end
    return table.concat(parts, " ")
end

local function coins(copper, fmt)
    if copper == 0 then return "free" end
    fmt = fmt or (ns.db and ns.db.settings.priceFormat) or "icons"
    if fmt == "icons" then return coinIcons(copper) end
    local text = ns.Parser.FormatCopper(copper)
    if fmt == "compact" then text = text:gsub(" ", "") end
    return text
end

local function priceFormatLabel(key)
    if key == "icons" then return "Coin icons  (" .. coinIcons(11000) .. ")" end
    for _, f in ipairs(PRICE_FORMATS) do if f.key == key then return f.label end end
    return priceFormatLabel("icons")
end

local function priceString(e)
    if e.price == 0 then return T.Hex(C.summon) .. "free|r" end
    if e.price then return coins(e.price) end
    if e.priceText == "tips" then return T.Hex(C.muted) .. "tips|r" end
    return T.Hex(C.dim) .. "-|r"
end

-- Where a portal leaves from. Returns text, heard: heard is true when the mage didn't say and
-- it's the zone they were heard in on a local chat. Summons have no "from": "-".
local function fromString(e)
    if e.kind ~= "portal" then return "-", false end
    if e.from and #e.from > 0 then return ns.Parser.DestNames("portal", e.from, false), false end
    if e.fromZone then return e.fromZone, true end
    return "-", false
end

-- "via Name", with the name in its class colour (the player whose cache it came from).
local function sourceString(e)
    local name = e.source
    local label = name == ns.Me() and "You" or ns.ShortName(name)
    local class = ns.ClassOf(name)
    local hex
    if class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
        local r, g, b = classColor(class)
        hex = T.Hex({ r, g, b })
    else
        hex = T.Hex(C.text)
    end
    return T.Hex(C.dim) .. "via|r " .. hex .. label .. "|r"
end

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------

local function whisper(name)
    if ChatFrameUtil and ChatFrameUtil.SendTell then
        ChatFrameUtil.SendTell(name)
    elseif ChatFrame_SendTell then
        ChatFrame_SendTell(name)
    else
        local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
        if open then open("/w " .. name .. " ") end
    end
end

-- Asks the seller for an invite. Runs inside a menu click, which counts as a hardware event.
local function whisperInv(name)
    ns.SendChat("inv", "WHISPER", nil, name)
end

-------------------------------------------------------------------------------
-- Right-click menu on a listing
-------------------------------------------------------------------------------

local MENU_W, ITEM_H = 224, 22
local menu, openMenu, showCopyBox

-- Right-click on "Share in guild chat" opens these instead.
local SHARE_ITEMS = {
    { label = "Share in party chat",   run = function(e) ns.Comm:ShareListing(e, "PARTY") end,
      enabled = function() return IsInGroup and IsInGroup() and true or false end,
      disabledLabel = "Share in party chat (no party)" },
    { label = "Copy text",             run = function(e) showCopyBox(ns.Comm.ShareText(e)) end },
}

local MENU_ITEMS = {
    { label = "Whisper \"inv\"",       run = function(e) whisperInv(e.seller) end },
    { label = "Open whisper",          run = function(e) whisper(e.seller) end },
    -- Guild chat only ever carries summons, so the item is greyed out on portal listings.
    -- Right-click it for party chat or to copy the text.
    { label = "Share in guild chat",   run = function(e) ns.Comm:ShareListing(e) end,
      enabled = function(e) return e.kind == "summon" end,
      disabledLabel = "Share in guild chat (summons only)",
      rightClick = function(e) openMenu(e, SHARE_ITEMS) end,
      tip = "Right-click to share in party chat or copy the text." },
}

-------------------------------------------------------------------------------
-- Copy box: WoW add-ons can't write to the clipboard, so show the text selected for Ctrl+C.
-------------------------------------------------------------------------------

local copyBox
showCopyBox = function(text)
    if not copyBox then
        local f = T.Window("TravelShareCopyBox", 460, 92, "Copy text", "Ctrl+C to copy, Escape to close")
        f:SetFrameStrata("DIALOG")
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        local eb = CreateFrame("EditBox", nil, f)
        eb:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -44)
        eb:SetPoint("RIGHT", f, "RIGHT", -12, 0)
        eb:SetHeight(28)
        eb:SetAutoFocus(false)
        eb:SetFont(STANDARD_TEXT_FONT, 12, "")
        eb:SetTextColor(C.text[1], C.text[2], C.text[3])
        eb:SetTextInsets(8, 8, 0, 0)
        T.Panel(eb, C.panel, C.accent)
        -- Keep the text as it was if someone types into it; close once it's been copied.
        eb:SetScript("OnTextChanged", function(self, user)
            if user and self.text and self:GetText() ~= self.text then
                self:SetText(self.text); self:HighlightText()
            end
        end)
        eb:SetScript("OnKeyDown", function(self, key)
            if key == "C" and IsControlKeyDown and IsControlKeyDown() then
                C_Timer.After(0, function() f:Hide() end)
                ns.Print("Copied.")
            end
        end)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        eb:SetScript("OnEnterPressed", function() f:Hide() end)
        eb:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
        eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        f:SetScript("OnHide", function() eb:ClearFocus() end)
        f.edit = eb
        copyBox = f
    end
    local eb = copyBox.edit
    eb.text = text or ""
    eb:SetText(eb.text)
    copyBox:Show()
    eb:SetFocus()
    eb:HighlightText()
end
UI.ShowCopyBox = showCopyBox
function UI:CopyBox() return copyBox end

local function closeMenu()
    if menu and menu:IsShown() then menu:Hide() end
end

local function buildMenu()
    -- Invisible full-screen catcher: any click outside the menu closes it.
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    catcher:SetScript("OnClick", closeMenu)
    catcher:Hide()

    menu = CreateFrame("Frame", "TravelShareRowMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(catcher:GetFrameLevel() + 10)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    T.Panel(menu, C.panel, C.border)
    menu.catcher = catcher

    menu.title = T.Font(menu, 12, C.text)
    menu.title:SetPoint("TOPLEFT", menu, "TOPLEFT", 10, -9)
    menu.title:SetPoint("RIGHT", menu, "RIGHT", -10, 0)
    menu.title:SetJustifyH("LEFT")

    menu.items = {}

    menu:SetScript("OnShow", function() catcher:Show(); T.RefreshHairlines() end)
    menu:SetScript("OnHide", function() catcher:Hide(); menu.seller, menu.entry = nil, nil end)
    menu:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "TravelShareRowMenu") end -- Escape closes it
end

local function menuButton(i)
    local b = menu.items[i]
    if b then return b end
    b = T.Button(menu, "", MENU_W - 12, ITEM_H, "ghost")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        local e, item = menu.entry, self.item
        if button == "RightButton" then
            -- Items with a right-click menu open it in place; others ignore right-clicks.
            if e and item and item.rightClick then closeMenu(); item.rightClick(e) end
            return
        end
        closeMenu()
        if e and item then item.run(e) end
    end)
    b:HookScript("OnEnter", function(self)
        if not (self.item and self.item.tip and self:IsEnabled()) then return end
        local tip = self.item.tip
        if type(tip) == "function" then tip = tip(menu.entry) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(tip, C.muted[1], C.muted[2], C.muted[3], true)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    menu.items[i] = b
    return b
end

-- Open a menu at the cursor for `e`. items: { label, run(e), show(e)?, enabled(e)?, disabledLabel?,
-- rightClick(e)?, tip (string or function(e))? }. `name`/`class` set the title (defaults: e.seller / e.class).
openMenu = function(e, items, name, class)
    if not menu then buildMenu() end
    items = items or MENU_ITEMS
    name = name or e.seller
    menu.seller, menu.entry = name, e
    local n = 0
    for i, item in ipairs(items) do
        local b = menuButton(i)
        b.item = item
        local visible = not item.show or item.show(e)
        b:SetShown(visible)
        local on = not item.enabled or item.enabled(e)
        b:SetEnabled(on)
        b:SetLabel(on and item.label or (item.disabledLabel or item.label))
        if b.Paint then b:Paint() end
        if visible then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -28 - n * (ITEM_H + 2))
            n = n + 1
        end
    end
    for i = #items + 1, #menu.items do menu.items[i]:Hide(); menu.items[i].item = nil end
    menu:SetSize(MENU_W, 30 + n * (ITEM_H + 2) + 6)
    local r, g, b = classColor(class or e.class)
    menu.title:SetTextColor(r, g, b)
    menu.title:SetText(ns.ShortName(name))
    local x, y = GetCursorPosition()
    local scale = menu:GetEffectiveScale()
    if not scale or scale <= 0 then scale = 1 end
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 4, y / scale + 4)
    menu:Hide()
    menu:Show()
    T.Sound("U_CHAT_SCROLL_BUTTON")
end
UI.OpenRowMenu = openMenu -- for tests
function UI:RowMenu() return menu end

-- Shared with the Sell Summons window and the alert.
UI.Util = {
    classColor = classColor, coins = coins, priceFormatLabel = priceFormatLabel, priceString = priceString, sourceString = sourceString, fromString = fromString,
    whisper = whisper, openMenu = openMenu, closeMenu = closeMenu,
}

-- Toggle a folder and keep it under the cursor: collapsing near the bottom would otherwise
-- clamp the scroll offset and slide a different row under the mouse.
local function toggleFolder(key, rowIndex)
    local c = ns.db.settings.collapsed
    c[key] = not c[key] or nil
    UI:Refresh()
    if rowIndex then
        for i, node in ipairs(tree) do
            if node.key == key then
                local want = math.max(0, math.min(i - rowIndex, #tree - 1))
                if want ~= offset then
                    offset = want
                    overscroll = want
                    UI:Refresh()
                end
                break
            end
        end
    end
end

local function browseOpts()
    local s = ns.db.settings
    return {
        filter = s.filter, region = s.region, query = query,
        sortKey = s.sortKey, sortAsc = s.sortAsc, collapsed = s.collapsed,
        here = ns.Browse.Here(),
    }
end

-------------------------------------------------------------------------------
-- Rows (one pool; each row renders as a folder or a listing)
-------------------------------------------------------------------------------

local function entryTooltip(self, e)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local r, g, b = classColor(e.class)
    GameTooltip:AddLine(ns.ShortName(e.seller), r, g, b)
    GameTooltip:AddLine(e.kind == "portal" and "Portals" or "Summons", C.muted[1], C.muted[2], C.muted[3])
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("\"" .. (e.msg or "") .. "\"", 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    local m = C.muted
    if e.kind == "portal" then
        local fromText, fromHeard = fromString(e)
        if fromText ~= "-" then
            GameTooltip:AddDoubleLine("From", fromText .. (fromHeard and " (where they were heard)" or ""),
                m[1], m[2], m[3], 1, 1, 1)
        end
        GameTooltip:AddDoubleLine("To", ns.Parser.DestNames(e.kind, e.dests, false), m[1], m[2], m[3], 1, 1, 1)
    else
        GameTooltip:AddDoubleLine("Destinations", ns.Parser.DestNames(e.kind, e.dests, false), m[1], m[2], m[3], 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Price", priceString(e), m[1], m[2], m[3], 1, 1, 1)
    local chan = ns.CHANNEL_NAMES[e.channel] or "?"
    local where = e.city and (" in " .. e.city .. " (" .. chan .. ")") or (" in " .. chan)
    GameTooltip:AddDoubleLine("Seen", ns.FormatAge(time() - e.seenAt) .. " ago" .. where, m[1], m[2], m[3], 1, 1, 1)
    GameTooltip:AddDoubleLine("Shared", sourceString(e), m[1], m[2], m[3], 1, 1, 1)
    if ns.Cache:Forever() then
        GameTooltip:AddDoubleLine("Expires", "when the seller says they're done", m[1], m[2], m[3], 1, 1, 1)
    else
        local left = ns.db.settings.ttl - (time() - e.seenAt)
        GameTooltip:AddDoubleLine("Expires in", ns.FormatAge(left), m[1], m[2], m[3], 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: whisper   Right-click: menu", C.accent[1], C.accent[2], C.accent[3])
    GameTooltip:AddLine("Middle-click: hide this ad", C.muted[1], C.muted[2], C.muted[3])
    GameTooltip:Show()
end

local function rowOnEnter(self)
    local node = self.node
    if not node then return end
    if node.kind == "entry" then
        self.hoverBar:Show()
        entryTooltip(self, node.entry)
    end
end

local function rowOnLeave(self)
    self.hoverBar:Hide()
    GameTooltip:Hide()
end

local function rowOnClick(self, button)
    local node = self.node
    if not node then return end
    ns.Channels:OnUserClick()
    if node.kind == "entry" then
        GameTooltip:Hide()
        if button == "RightButton" then
            openMenu(node.entry)
        elseif button == "MiddleButton" then
            -- Remove from your cache only, and hide that seller's exact ad text from now on.
            closeMenu()
            local e = node.entry
            if ns.Cache:Remove(e.seller, e.kind) then
                T.Sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
                ns.Print(("Hid %s's %s ad. The same message from them stays hidden; a different ad still shows."):format(
                    ns.ShortName(e.seller), e.kind == "portal" and "portal" or "summon"))
            end
        else
            closeMenu(); whisper(node.entry.seller)
        end
    else
        T.Sound("U_CHAT_SCROLL_BUTTON")
        toggleFolder(node.key, self.index)
    end
end

local function createRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row.index = i
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.10)
    row.hoverBar = row:CreateTexture(nil, "OVERLAY")
    row.hoverBar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    row.hoverBar:SetPoint("TOPLEFT")
    row.hoverBar:SetPoint("BOTTOMLEFT")
    T.Hairline(row.hoverBar, "W", 2)
    row.hoverBar:Hide()

    -- Folder elements
    row.arrow = T.Font(row, 13, C.accent)
    row.arrow:SetWidth(14)
    row.arrow:SetJustifyH("CENTER")
    row.folder = T.Font(row, 12, C.text)
    row.folder:SetWordWrap(false)
    row.count = T.Font(row, 11, C.muted)
    row.from = T.Font(row, 11, C.muted)
    row.from:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.from:SetJustifyH("RIGHT")
    row.line = row:CreateTexture(nil, "ARTWORK")
    T.Hairline(row.line, "H", 1)
    row.line:SetPoint("BOTTOMLEFT", 0, 0)
    row.line:SetPoint("BOTTOMRIGHT", 0, 0)
    row.line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

    -- Listing cells
    row.cells = {}
    local x = 8
    for c, col in ipairs(COLUMNS) do
        local fs = T.Font(row, 12, C.text)
        fs:SetWordWrap(false)
        if c == 2 then
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(16, 16)
            icon:SetPoint("LEFT", row, "LEFT", x, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon = icon
            fs:SetPoint("LEFT", row, "LEFT", x + 22, 0)
            fs:SetWidth(col.width - 26)
        elseif c ~= 1 then
            fs:SetPoint("LEFT", row, "LEFT", x, 0)
            fs:SetWidth(col.width - 8)
        end
        row.cells[c] = fs
        x = x + col.width
    end

    row:SetScript("OnEnter", rowOnEnter)
    row:SetScript("OnLeave", rowOnLeave)
    row:SetScript("OnClick", rowOnClick)
    return row
end

local function showFolderParts(row, on)
    row.arrow:SetShown(on); row.folder:SetShown(on); row.count:SetShown(on); row.from:SetShown(on); row.line:SetShown(on)
    for _, fs in ipairs(row.cells) do fs:SetShown(not on) end
    row.icon:SetShown(not on)
end

local function fillFolder(row, node)
    showFolderParts(row, true)
    local isGroup = node.kind == "group"
    local indent = isGroup and 6 or 22
    row.arrow:ClearAllPoints()
    row.arrow:SetPoint("LEFT", row, "LEFT", indent, 0)
    row.arrow:SetText(node.collapsed and "+" or "-")
    row.folder:ClearAllPoints()
    row.folder:SetPoint("LEFT", row.arrow, "RIGHT", 4, 0)
    row.count:ClearAllPoints()
    row.count:SetPoint("LEFT", row.folder, "RIGHT", 8, 0)

    if isGroup then
        local gc = GROUP_COLORS[node.group] or C.text
        row.bg:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 1)
        row.folder:SetFont(STANDARD_TEXT_FONT, 11, "")
        row.folder:SetTextColor(gc[1], gc[2], gc[3])
        row.folder:SetText(node.label:upper())
        row.line:Show()
    else
        row.bg:SetColorTexture(1, 1, 1, 0.03)
        row.folder:SetFont(STANDARD_TEXT_FONT, 12, "")
        local tc = node.here and C.accent or C.text
        row.folder:SetTextColor(tc[1], tc[2], tc[3])
        row.folder:SetText(node.label)
        row.line:Hide()
    end
    row.count:SetText(node.count .. (node.count == 1 and " listing" or " listings"))
    row.from:SetText(node.minPrice and ("from " .. (node.minPrice == 0 and "free" or coins(node.minPrice))) or "")
    row:Show()
end

local function fillEntry(row, node, now, stripe)
    showFolderParts(row, false)
    local e = node.entry
    row.bg:SetColorTexture(1, 1, 1, stripe and 0.025 or 0)

    local indent = INDENT[node.level] or 8
    local seller = row.cells[1]
    seller:ClearAllPoints()
    seller:SetPoint("LEFT", row, "LEFT", 8 + indent, 0)
    seller:SetWidth(COLUMNS[1].width - 8 - indent)
    local r, g, b = classColor(e.class)
    seller:SetText(ns.ShortName(e.seller))
    seller:SetTextColor(r, g, b)

    row.icon:SetTexture(e.kind == "portal" and ICON_PORTAL or ICON_SUMMON)
    local kc = e.kind == "portal" and C.accent or C.summon
    row.cells[2]:SetText(e.kind == "portal" and "Portal" or "Summon")
    row.cells[2]:SetTextColor(kc[1], kc[2], kc[3])
    local fromText, fromHeard = fromString(e)
    row.cells[3]:SetText(fromText)
    local fc = fromText == "-" and C.dim or (fromHeard and C.muted or C.text)
    row.cells[3]:SetTextColor(fc[1], fc[2], fc[3])
    row.cells[4]:SetText(ns.Parser.DestNames(e.kind, e.dests, false))
    row.cells[5]:SetText(priceString(e))
    local age = now - e.seenAt
    row.cells[6]:SetText(ns.FormatAge(age))
    local fade = math.min(1, age / (ns.Cache:Forever() and 3600 or ns.db.settings.ttl))
    row.cells[6]:SetTextColor(
        C.text[1] + (C.dim[1] - C.text[1]) * fade,
        C.text[2] + (C.dim[2] - C.text[2]) * fade,
        C.text[3] + (C.dim[3] - C.text[3]) * fade)
    row.cells[7]:SetText(sourceString(e))
    row:Show()
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------

local function anyCollapsed()
    for _ in pairs(ns.db.settings.collapsed) do return true end
    return false
end

function UI:Refresh()
    if not frame or not frame:IsShown() then return end
    local s = ns.db.settings
    local matched
    tree, matched = ns.Browse.Build(browseOpts())
    local now = time()

    local maxOffset = math.max(0, #tree - NUM_ROWS)
    local limit = math.max(maxOffset, math.min(overscroll, math.max(0, #tree - 1)))
    if offset > limit then offset = limit end
    scrollBar:SetRange(math.max(maxOffset, offset), offset)
    local stripe = false
    for i = 1, NUM_ROWS do
        local node = tree[i + offset]
        local row = rows[i]
        row.node = node
        if not node then
            row:Hide()
        elseif node.kind == "entry" then
            stripe = not stripe
            fillEntry(row, node, now, stripe)
        else
            stripe = false
            fillFolder(row, node)
        end
    end

    if #tree == 0 then
        if query ~= "" then
            emptyText:SetText("Nothing matches \"" .. query .. "\".\n\n" .. T.Hex(C.dim) ..
                "Try a zone, town, dungeon or seller name - e.g. Badlands, Kargath, BRD.|r")
        elseif s.region ~= "all" or s.filter ~= "all" then
            emptyText:SetText("No listings in this view.\n\n" .. T.Hex(C.dim) .. "Switch the filters back to All to see everything.|r")
        else
            emptyText:SetText("No summon or portal offers cached yet.\n\n" .. T.Hex(C.dim) ..
                "Visit a capital city, join the /summons channel, or click Sync to pull your guild's caches.|r")
        end
    end
    emptyText:SetShown(#tree == 0)

    for c, col in ipairs(COLUMNS) do
        local h = headers[c]
        local active = col.key and col.key == s.sortKey
        local tc = active and C.accent or C.muted
        h.text:SetTextColor(tc[1], tc[2], tc[3])
        h.text:SetText(col.label:upper() .. (active and (s.sortAsc and "  ^" or "  v") or ""))
    end
    for _, b in ipairs(filterButtons) do b:SetActive(b.filterKey == s.filter) end
    for _, b in ipairs(regionButtons) do b:SetActive(b.regionKey == s.region) end
    collapseBtn:SetLabel(anyCollapsed() and "Expand all" or "Collapse all")

    local _, city = ns.CurrentCity()
    local dot
    if city then
        dot = C.summon
        statusText:SetText("In " .. city .. "  -  recording summons and portals from chat")
    elseif s.recordAnywhere then
        dot = C.gold
        statusText:SetText("Recording summons and portals everywhere (testing mode)")
    else
        dot = C.summon
        statusText:SetText("Recording summons from chat  -  portals are recorded in capitals")
    end
    statusDot:SetColorTexture(dot[1], dot[2], dot[3], 1)

    local total, mine = ns.Cache:Count()
    local showing = (matched ~= total) and (T.Hex(C.text) .. "showing " .. matched .. "|r   ") or ""
    local sync = ns.Comm.lastSyncAt and ("synced " .. ns.FormatAge(now - ns.Comm.lastSyncAt) .. " ago") or "not synced yet"
    local keep = ns.Cache:Forever() and "kept until closed" or ("expire after " .. ns.FormatTTL(s.ttl))
    footerText:SetText(("%s%d listing%s   %s%d from your cache|r   %s%s   %s|r"):format(
        showing, total, total == 1 and "" or "s", T.Hex(C.accent), mine, T.Hex(C.muted), keep, sync))
end

local function scrollBy(delta)
    overscroll = 0
    local maxOffset = math.max(0, #tree - NUM_ROWS)
    offset = math.max(0, math.min(maxOffset, offset - delta * 3))
    UI:Refresh()
end

-------------------------------------------------------------------------------
-- Window construction
-------------------------------------------------------------------------------

local function build()
    local row1 = 32 + 40          -- type filters + actions
    local row2 = row1 + 32        -- search + region chips
    local listTop = row2 + 36
    local height = listTop + 26 + NUM_ROWS * ROW_H + 44
    frame = T.Window("TravelShareFrame", WIDTH, height, "TravelShare", "Summons & Portals")
    frame.OnMoved = function(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.pos = { point, relPoint, x, y }
    end
    local pos = ns.db.settings.pos
    if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER") end
    -- Right-click on the window (title bar or any empty space) closes it. Rows keep their
    -- own right-click menu, since buttons take the click before it reaches the window.
    local function rightClose(_, button)
        if button == "RightButton" then frame.close:GetScript("OnClick")(frame.close) end
    end
    frame:SetScript("OnMouseUp", rightClose)
    frame.bar:SetScript("OnMouseUp", rightClose)

    -- Status line
    statusDot = frame:CreateTexture(nil, "ARTWORK")
    statusDot:SetSize(7, 7)
    statusDot:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 1, -(32 + 16))
    statusText = T.Font(frame, 12, C.muted)
    statusText:SetPoint("LEFT", statusDot, "RIGHT", 8, 0)

    -- Row 1: type filters (segmented) + actions
    filterButtons = {}
    local prev
    for i, flt in ipairs(FILTERS) do
        local b = T.Button(frame, flt.label, 82, 26)
        b.filterKey = flt.key
        if prev then b:SetPoint("LEFT", prev, "RIGHT", -1, 0) else b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -row1) end
        b:SetScript("OnClick", function()
            ns.Channels:OnUserClick()
            ns.db.settings.filter = flt.key
            offset, overscroll = 0, 0
            UI:Refresh()
        end)
        filterButtons[i] = b
        prev = b
    end

    local settings = T.Button(frame, "Settings", 80, 26, "ghost")
    settings:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -row1)
    settings:SetScript("OnClick", function() ns.Channels:OnUserClick(); ns.Settings:Toggle() end)

    local post = T.Button(frame, "Post to Guild", 108, 26, "primary")
    post:SetPoint("RIGHT", settings, "LEFT", -6, 0)
    post:SetScript("OnClick", function()
        ns.Channels:OnUserClick()
        ns.Comm:PostToGuild()
    end)
    T.Tooltip(post, "Post to guild chat",
        "Sends a short plain-text list of summon offers to guild chat, cheapest first, for guildmates without the addon. Portals aren't posted.")

    local sync = T.Button(frame, "Sync", 64, 26)
    sync:SetPoint("RIGHT", post, "LEFT", -6, 0)
    sync:SetScript("OnClick", function() ns.Channels:OnUserClick(); ns.Comm:RequestSync(true) end)
    T.Tooltip(sync, "Sync with guild", "Ask guildmates running TravelShare to send their cached listings.")

    local sell = T.Button(frame, "Sell Summons", 110, 26)
    sell:SetPoint("RIGHT", sync, "LEFT", -6, 0)
    sell:SetScript("OnClick", function() ns.Channels:OnUserClick(); ns.SellUI:Toggle() end)
    T.Tooltip(sell, "Sell Summons",
        "Opens a list of players asking for a summon (\"WTB summon to Kargath\"), and the alerts for requests to the zone you're in.")
    UI.sellButton = sell

    -- Row 2: search, region chips, expand/collapse
    search = T.SearchBox(frame, 180, "Search zone, town, seller...", function(text)
        query = text or ""
        offset, overscroll = 0, 0
        UI:Refresh()
    end)
    search:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -row2)
    T.Tooltip(search, "Search",
        "Matches zones, towns, dungeons and raids (including nicknames like BRD, XR, LHC), seller names and the ad text. Matching folders open automatically.")

    regionButtons = {}
    prev = nil
    for i, rg in ipairs(ns.Browse.REGIONS) do
        local w = math.max(44, math.floor(#rg.label * 7 + 18))
        local b = T.Button(frame, rg.label, w, 26)
        b.regionKey = rg.key
        if prev then b:SetPoint("LEFT", prev, "RIGHT", -1, 0) else b:SetPoint("LEFT", search, "RIGHT", 8, 0) end
        b:SetScript("OnClick", function()
            ns.Channels:OnUserClick()
            ns.db.settings.region = rg.key
            offset, overscroll = 0, 0
            UI:Refresh()
        end)
        regionButtons[i] = b
        prev = b
    end

    collapseBtn = T.Button(frame, "Collapse all", 92, 26, "ghost")
    collapseBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -row2)

    collapseBtn:SetScript("OnClick", function()
        local c = ns.db.settings.collapsed
        if anyCollapsed() then
            wipe(c)
        else
            for _, key in ipairs(ns.Browse.FolderKeys(browseOpts())) do c[key] = true end
        end
        offset, overscroll = 0, 0
        UI:Refresh()
    end)

    -- List panel
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -listTop)
    panel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -listTop)
    panel:SetHeight(24 + NUM_ROWS * ROW_H + 2)
    T.Panel(panel, C.panel, C.border)

    headers = {}
    local x = 1
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Button", nil, panel)
        h:SetSize(col.width, 24)
        h:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -1)
        h.text = T.Font(h, 10, C.muted)
        h.text:SetPoint("LEFT", h, "LEFT", 8, 0)
        if col.key then
            local hl = h:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.04)
            h:SetScript("OnClick", function()
                local s = ns.db.settings
                if s.sortKey == col.key then s.sortAsc = not s.sortAsc else s.sortKey, s.sortAsc = col.key, true end
                T.Sound("U_CHAT_SCROLL_BUTTON")
                UI:Refresh()
            end)
            T.Tooltip(h, "Sort by " .. col.label:lower(), "Sorts listings inside each folder. Click again to reverse.")
        end
        headers[c] = h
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

    scrollBar = T.ScrollBar(panel, function(v) overscroll = 0; offset = v; UI:Refresh() end)
    scrollBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -3, -29)
    scrollBar:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -3, 4)

    rows = {}
    for i = 1, NUM_ROWS do rows[i] = createRow(content, i) end

    emptyText = T.Font(content, 13, C.muted)
    emptyText:SetPoint("CENTER", content, "CENTER", 0, 10)
    emptyText:SetWidth(WIDTH - 160)
    emptyText:SetJustifyH("CENTER")

    -- Footer
    -- The hint keeps its natural width on the right; the stats line takes what's left and is
    -- clipped (never overlapped) if the window is ever too narrow for both.
    local hint = T.Font(frame, 11, C.dim)
    hint:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 2, 16)
    hint:SetJustifyH("RIGHT")
    hint:SetWordWrap(false)
    hint:SetText("Click a folder to open/close  /  Left-click: whisper  /  Right-click: menu")
    footerText = T.Font(frame, 11, C.text)
    footerText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD + 2, 16)
    footerText:SetPoint("RIGHT", hint, "LEFT", -16, 0)
    footerText:SetJustifyH("LEFT")
    footerText:SetWordWrap(false)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then elapsed = 0; UI:Refresh() end
    end)
    frame:SetScript("OnShow", function()
        T.RefreshHairlines()
        T.Sound("IG_MAINMENU_OPEN")
        UI:Refresh()
        if not ns.Comm.lastSyncAt or time() - ns.Comm.lastSyncAt > 180 then ns.Comm:RequestSync(false) end
    end)
    frame:SetScript("OnHide", closeMenu)
end

function UI:Toggle()
    ns.Channels:OnUserClick()
    if not frame then build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function UI:Frame() return frame end

-- For tests / other modules: set the search text programmatically.
function UI:SetSearch(text)
    if not frame then build() end
    search:SetText(text or "")
    query = text or ""
    UI:Refresh()
end

function UI:Rows() return tree end

ns.On("CACHE_CHANGED", function() UI:Refresh() end)
ns.On("SYNC_REQUESTED", function() UI:Refresh() end)
ns.On("CHANNELS_CHANGED", function() UI:Refresh() end)

-------------------------------------------------------------------------------
-- Minimap button
-------------------------------------------------------------------------------

local mm

local function updateMinimapPosition()
    local angle = math.rad(ns.db.settings.minimap.angle or 200)
    local r = (Minimap:GetWidth() / 2) + 10
    mm:ClearAllPoints()
    mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function buildMinimapButton()
    mm = CreateFrame("Button", "TravelShareMinimapButton", Minimap)
    mm:SetSize(31, 31)
    mm:SetFrameStrata("MEDIUM")
    mm:SetFrameLevel(8)
    mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mm:RegisterForDrag("LeftButton")
    mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = mm:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture(ICON_MINIMAP)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = mm:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    mm:SetScript("OnClick", function(_, button)
        ns.Channels:OnUserClick()
        if button == "RightButton" then ns.Settings:Toggle() else UI:Toggle() end
    end)
    mm:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            ns.db.settings.minimap.angle = math.deg(math.atan2(cy - my, cx - mx))
            updateMinimapPosition()
        end)
    end)
    mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mm:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("TravelShare")
        local total, mine = ns.Cache:Count()
        GameTooltip:AddLine(("%d listings (%d from your cache)"):format(total, mine), 1, 1, 1)
        GameTooltip:AddLine("Left-click: open   Right-click: settings   Drag: move",
            C.accent[1], C.accent[2], C.accent[3])
        GameTooltip:Show()
    end)
    mm:SetScript("OnLeave", GameTooltip_Hide)
    updateMinimapPosition()
end

function UI:UpdateMinimapButton()
    if not mm then buildMinimapButton() end
    if ns.db.settings.minimap.hide then mm:Hide() else mm:Show() end
end

ns.On("LOGIN", function() UI:UpdateMinimapButton() end)
