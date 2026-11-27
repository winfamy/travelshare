-- TravelShare: flat UI toolkit (original). Dark panels, 1px borders, an arcane-violet accent.
-- Uses only the game's own fonts and textures.

local _, ns = ...

local T = {}
ns.Theme = T

local WHITE = "Interface\\Buttons\\WHITE8x8"
T.WHITE = WHITE

local C = {
    bg      = { 0.051, 0.055, 0.071, 0.96 },
    panel   = { 0.082, 0.087, 0.112, 1 },
    raised  = { 0.118, 0.124, 0.157, 1 },
    hover   = { 0.160, 0.166, 0.208, 1 },
    border  = { 0.196, 0.204, 0.259, 1 },
    accent  = { 0.659, 0.455, 1.000, 1 }, -- portal violet
    summon  = { 0.380, 0.878, 0.588, 1 }, -- fel green
    gold    = { 1.000, 0.820, 0.300, 1 },
    text    = { 0.925, 0.933, 0.957, 1 },
    muted   = { 0.584, 0.600, 0.678, 1 },
    dim     = { 0.400, 0.416, 0.478, 1 },
    danger  = { 1.000, 0.420, 0.420, 1 },
}
T.C = C

function T.Hex(c)
    return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function sound(kit)
    if PlaySound and SOUNDKIT and SOUNDKIT[kit] then pcall(PlaySound, SOUNDKIT[kit]) end
end
T.Sound = sound

-------------------------------------------------------------------------------
-- Primitives
-------------------------------------------------------------------------------

function T.Fill(frame, color, layer, sub)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or -8)
    t:SetAllPoints()
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return t
end

-------------------------------------------------------------------------------
-- Pixel-exact hairlines
--
-- A 1-unit line is narrower than one screen pixel whenever the effective UI scale is
-- below 1, and the client's pixel snapping then rounds some edges down to nothing (the
-- "missing left pixel"). Hairlines are therefore sized in physical pixels, and resized
-- when the UI scale or resolution changes.
-------------------------------------------------------------------------------

local hairlines = setmetatable({}, { __mode = "k" }) -- texture -> { axis = "H"|"W", px = n }

local function onePixel(region)
    local scale = region:GetEffectiveScale()
    if not scale or scale <= 0 then scale = 1 end
    if PixelUtil and PixelUtil.GetNearestPixelSize then
        return PixelUtil.GetNearestPixelSize(1, scale, 1)
    end
    if GetPhysicalScreenSize then
        local _, physH = GetPhysicalScreenSize() -- (not `a and a()`: that drops the 2nd return)
        if physH and physH > 0 then return (768 / physH) / scale end
    end
    return 1
end
T.OnePixel = onePixel

local function applyHairline(t, spec)
    local size = onePixel(t) * spec.px
    if spec.axis == "H" then t:SetHeight(size) else t:SetWidth(size) end
end

-- Make texture `t` exactly `px` screen pixels thick along `axis` ("H" = height, "W" = width).
function T.Hairline(t, axis, px)
    local spec = { axis = axis, px = px or 1 }
    hairlines[t] = spec
    applyHairline(t, spec)
    return t
end

function T.RefreshHairlines()
    for t, spec in pairs(hairlines) do applyHairline(t, spec) end
end

do
    local f = CreateFrame("Frame")
    f:RegisterEvent("UI_SCALE_CHANGED")
    f:RegisterEvent("DISPLAY_SIZE_CHANGED")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function() T.RefreshHairlines() end)
end

function T.Border(frame, color)
    local edges = {}
    local function edge(p1, p2, horizontal)
        local t = frame:CreateTexture(nil, "BORDER", nil, 7)
        t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
        t:SetPoint(p1)
        t:SetPoint(p2)
        T.Hairline(t, horizontal and "H" or "W", 1)
        edges[#edges + 1] = t
    end
    edge("TOPLEFT", "TOPRIGHT", true)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    edge("TOPLEFT", "BOTTOMLEFT", false)
    edge("TOPRIGHT", "BOTTOMRIGHT", false)
    frame._tsBorder = edges
    return edges
end

function T.SetBorderColor(frame, color)
    for _, t in ipairs(frame._tsBorder or {}) do t:SetColorTexture(color[1], color[2], color[3], color[4] or 1) end
end

function T.Panel(frame, bg, border)
    frame._tsBg = T.Fill(frame, bg or C.panel)
    T.Border(frame, border or C.border)
    return frame
end

function T.Font(parent, size, color, layer, flags)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(STANDARD_TEXT_FONT, size or 12, flags or "")
    color = color or C.text
    fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.7)
    fs:SetJustifyH("LEFT")
    return fs
end

local function setTooltip(frame, title, body)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 1, 1)
        if body then GameTooltip:AddLine(body, C.muted[1], C.muted[2], C.muted[3], true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end
T.Tooltip = setTooltip

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

function T.Window(name, width, height, title, subtitle)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    T.Panel(f, C.bg, C.border)

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(32)
    T.Fill(bar, C.panel)
    local stripe = bar:CreateTexture(nil, "ARTWORK")
    stripe:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    stripe:SetPoint("TOPLEFT")
    stripe:SetPoint("BOTTOMLEFT")
    stripe:SetWidth(3)
    local glow = f:CreateTexture(nil, "ARTWORK")
    glow:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.35)
    T.Hairline(glow, "H", 1)
    glow:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
    glow:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT")

    f.title = T.Font(bar, 14, C.text)
    f.title:SetPoint("LEFT", bar, "LEFT", 14, 0)
    f.title:SetText(title or "")
    f.subtitle = T.Font(bar, 11, C.muted)
    f.subtitle:SetPoint("LEFT", f.title, "RIGHT", 8, -1)
    f.subtitle:SetText(subtitle or "")

    local close = CreateFrame("Button", nil, bar)
    close:SetSize(32, 32)
    close:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    close.label = T.Font(close, 15, C.muted)
    close.label:SetPoint("CENTER", 0, 1)
    close.label:SetText("x")
    close:SetScript("OnEnter", function(self) self.label:SetTextColor(C.danger[1], C.danger[2], C.danger[3]) end)
    close:SetScript("OnLeave", function(self) self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end)
    close:SetScript("OnClick", function() f:Hide(); sound("IG_MAINMENU_CLOSE") end)
    f.close = close

    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if f.OnMoved then f:OnMoved() end
    end)
    f.bar = bar

    if name then tinsert(UISpecialFrames, name) end
    f:Hide()
    return f
end

-------------------------------------------------------------------------------
-- Button
-------------------------------------------------------------------------------

-- kind: nil (default), "primary" (accent), "ghost" (no fill until hover)
function T.Button(parent, text, width, height, kind)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 90, height or 24)
    local base
    if kind == "primary" then
        base = { C.accent[1] * 0.42, C.accent[2] * 0.42, C.accent[3] * 0.48, 1 }
    elseif kind == "ghost" then
        base = { C.bg[1], C.bg[2], C.bg[3], 0 }
    else
        base = C.raised
    end
    b._base = base
    b._bg = T.Fill(b, base)
    T.Border(b, kind == "primary" and { C.accent[1], C.accent[2], C.accent[3], 0.7 } or C.border)
    b.label = T.Font(b, 12, C.text)
    b.label:SetPoint("CENTER")
    b.label:SetJustifyH("CENTER")
    b.label:SetText(text or "")

    local function paint(self)
        local c
        if self._active then
            c = { C.accent[1] * 0.30, C.accent[2] * 0.30, C.accent[3] * 0.36, 1 }
        elseif self._hover then
            c = kind == "primary" and { C.accent[1] * 0.55, C.accent[2] * 0.55, C.accent[3] * 0.62, 1 } or C.hover
        else
            c = self._base
        end
        self._bg:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
        T.SetBorderColor(self, (self._hover or self._active) and C.accent or
            (kind == "primary" and { C.accent[1], C.accent[2], C.accent[3], 0.7 } or C.border))
        local tc = (self._active or self._hover) and C.text or (kind == "ghost" and C.muted or C.text)
        if not self:IsEnabled() then tc = C.dim end
        self.label:SetTextColor(tc[1], tc[2], tc[3])
    end
    b.Paint = paint
    b:SetScript("OnEnter", function(self) self._hover = true; paint(self) end)
    b:SetScript("OnLeave", function(self) self._hover = false; paint(self) end)
    b:SetScript("OnMouseDown", function(self) self.label:SetPoint("CENTER", 1, -1) end)
    -- (Sound lives here, not in OnClick: callers SetScript("OnClick"), which would drop a hook.)
    b:SetScript("OnMouseUp", function(self)
        self.label:SetPoint("CENTER", 0, 0)
        if self:IsEnabled() then sound("U_CHAT_SCROLL_BUTTON") end
    end)
    function b:SetLabel(t) self.label:SetText(t) end
    function b:SetActive(on) self._active = on and true or false; paint(self) end
    paint(b)
    return b
end

-------------------------------------------------------------------------------
-- Checkbox (label + optional description)
-------------------------------------------------------------------------------

function T.Check(parent, label, desc, get, set, width)
    width = width or 280
    local c = CreateFrame("Button", nil, parent)
    c:SetWidth(width)

    local box = CreateFrame("Frame", nil, c)
    box:SetSize(14, 14)
    box:SetPoint("TOPLEFT", 0, -2)
    T.Panel(box, C.panel, C.border)
    local mark = box:CreateTexture(nil, "OVERLAY")
    mark:SetPoint("TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", -3, 3)
    mark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)

    c.text = T.Font(c, 12, C.text)
    c.text:SetPoint("TOPLEFT", box, "TOPRIGHT", 8, 0)
    c.text:SetWidth(width - 22)
    c.text:SetText(label)

    local h = 18
    if desc then
        c.desc = T.Font(c, 11, C.muted)
        c.desc:SetPoint("TOPLEFT", c.text, "BOTTOMLEFT", 0, -3)
        c.desc:SetWidth(width - 22)
        c.desc:SetWordWrap(true)
        c.desc:SetText(desc)
        h = h + 3 + math.ceil(c.desc:GetStringHeight())
    end
    c:SetHeight(h)

    function c:Refresh()
        local on = get() and true or false
        mark:SetShown(on)
        local enabled = self:IsEnabled()
        local tc = enabled and C.text or C.dim
        self.text:SetTextColor(tc[1], tc[2], tc[3])
    end
    c:SetScript("OnClick", function(self)
        local v = not get()
        set(v)
        sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
        self:Refresh()
    end)
    c:SetScript("OnEnter", function() T.SetBorderColor(box, C.accent) end)
    c:SetScript("OnLeave", function() T.SetBorderColor(box, C.border) end)
    c:SetScript("OnShow", c.Refresh)
    return c
end

-------------------------------------------------------------------------------
-- Slider
-------------------------------------------------------------------------------

local function styleSliderThumb(s, w, h)
    s:SetThumbTexture(WHITE)
    local th = s:GetThumbTexture()
    th:SetSize(w, h)
    th:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
    return th
end

function T.Slider(parent, label, minV, maxV, step, get, set, fmt, width)
    width = width or 280
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 40)
    holder.text = T.Font(holder, 12, C.text)
    holder.text:SetPoint("TOPLEFT", 0, 0)
    holder.text:SetText(label)
    holder.value = T.Font(holder, 12, C.accent)
    holder.value:SetPoint("TOPRIGHT", 0, 0)
    holder.value:SetJustifyH("RIGHT")

    local s = CreateFrame("Slider", nil, holder)
    s:SetOrientation("HORIZONTAL")
    s:SetPoint("TOPLEFT", 0, -20)
    s:SetPoint("TOPRIGHT", 0, -20)
    s:SetHeight(14)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:EnableMouseWheel(true)

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 1)
    T.Hairline(track, "H", 4)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    local th = styleSliderThumb(s, 8, 14)
    local fill = s:CreateTexture(nil, "ARTWORK")
    fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.45)
    T.Hairline(fill, "H", 4)
    fill:SetPoint("LEFT", track, "LEFT")
    fill:SetPoint("RIGHT", th, "CENTER")

    fmt = fmt or tostring
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        holder.value:SetText(fmt(v))
        if not holder.updating then set(v) end
    end)
    s:SetScript("OnMouseWheel", function(self, delta) self:SetValue(self:GetValue() + delta * step) end)

    function holder:Refresh()
        self.updating = true
        s:SetValue(get())
        holder.value:SetText(fmt(get()))
        self.updating = false
    end
    holder:SetScript("OnShow", holder.Refresh)
    holder.slider = s
    return holder
end

-- Slim vertical scrollbar. onScroll(offset) is called with whole-number offsets.
function T.ScrollBar(parent, onScroll)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("VERTICAL")
    s:SetWidth(6)
    s:SetValueStep(1)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
    track:SetAllPoints()
    styleSliderThumb(s, 6, 40)
    s:GetThumbTexture():SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.7)
    s:SetScript("OnValueChanged", function(_, v)
        if not s.updating then onScroll(math.floor(v + 0.5)) end
    end)
    function s:SetRange(maxOffset, offset)
        self.updating = true
        self:SetMinMaxValues(0, math.max(0, maxOffset))
        self:SetValue(offset)
        self.updating = false
        self:SetShown(maxOffset > 0)
    end
    return s
end

-------------------------------------------------------------------------------
-- Search box
-------------------------------------------------------------------------------

function T.SearchBox(parent, width, placeholder, onChange)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetSize(width, 26)
    eb:SetAutoFocus(false)
    eb:SetFont(STANDARD_TEXT_FONT, 12, "")
    eb:SetTextColor(C.text[1], C.text[2], C.text[3])
    eb:SetTextInsets(26, 24, 0, 0)
    eb:SetMaxLetters(40)
    T.Panel(eb, C.panel, C.border)

    local icon = eb:CreateTexture(nil, "OVERLAY")
    icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", eb, "LEFT", 8, -1)
    icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3])

    local ph = T.Font(eb, 12, C.dim)
    ph:SetPoint("LEFT", eb, "LEFT", 26, 0)
    ph:SetText(placeholder or "Search")

    local clear = CreateFrame("Button", nil, eb)
    clear:SetSize(22, 22)
    clear:SetPoint("RIGHT", eb, "RIGHT", -2, 0)
    clear.label = T.Font(clear, 13, C.muted)
    clear.label:SetPoint("CENTER", 0, 1)
    clear.label:SetText("x")
    clear:SetScript("OnEnter", function(self) self.label:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
    clear:SetScript("OnLeave", function(self) self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end)
    clear:SetScript("OnClick", function() eb:SetText(""); eb:ClearFocus() end)
    clear:Hide()

    eb:SetScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        ph:SetShown(t == "")
        clear:SetShown(t ~= "")
        onChange(t)
    end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function(self) T.SetBorderColor(self, C.accent) end)
    eb:SetScript("OnEditFocusLost", function(self) T.SetBorderColor(self, C.border) end)
    return eb
end

-------------------------------------------------------------------------------
-- Section header: ACCENT LABEL ─────────
-------------------------------------------------------------------------------

function T.Header(parent, text, width)
    local h = CreateFrame("Frame", nil, parent)
    h:SetSize(width or 280, 16)
    h.text = T.Font(h, 10, C.accent)
    h.text:SetPoint("LEFT", 0, 0)
    h.text:SetText(text:upper())
    local line = h:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
    T.Hairline(line, "H", 1)
    line:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    return h
end

-------------------------------------------------------------------------------
-- Vertical stack layout helper
-------------------------------------------------------------------------------

function T.Stack(parent, x, y, width)
    local st = { parent = parent, x = x, y = y, width = width }
    function st:Add(widget, gap)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x, -self.y)
        self.y = self.y + widget:GetHeight() + (gap or 10)
        return widget
    end
    function st:Space(n) self.y = self.y + n end
    return st
end
