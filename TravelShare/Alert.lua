-- TravelShare: on-screen alert when someone asks for a summon to the zone you're in.
--
-- A small card near the top-centre of the screen: icon, the asker's name and one detail line.
-- It fades in, stays for a while (longer if you hover it), fades out, plays a sound and flashes
-- the taskbar icon. The same player isn't alerted again for a few minutes.
--   Left-click   invite them         Middle-click       whisper your offer + invite
--   Right-click  dismiss             Shift-right-click  no more alerts this session
--   Drag         move it
-- The whisper and your price per zone are set in Sell Summons > Whisper & prices (Offer.lua).

local _, ns = ...

local Alert = {}
ns.Alert = Alert

local T = ns.Theme
local C = T.C

local W, H, ICON, PAD = 320, 70, 46, 9
local GLOW = 3
local FADE = 0.3
local DEFAULT_Y = 260
local AGAIN_AFTER = 300                 -- seconds before the same player can alert again
local REMOTE_FRESH = 120                -- a guildmate's request older than this doesn't alert
local ICON_SUMMON = "Interface\\Icons\\Spell_Shadow_Twilight"
local DOT = "  \194\183  "              -- middle dot

local holder, card
local mutedThisSession = false
local lastAlerted = {}                  -- [buyer] = GetTime()

local function A() return ns.db.settings.alerts end

-------------------------------------------------------------------------------
-- Rules
-------------------------------------------------------------------------------

-- Alerts are allowed where you stand: switched on, not muted for the session, and the zone is
-- allowed (every zone, or one you ticked).
function Alert:AllowedHere()
    local a = A()
    if not ns.AlertsEnabled() or mutedThisSession then return false end
    local zone = ns.Requests.PlayerZone()
    if not zone then return false end
    return a.allZones or a.zones[zone] == true
end

function Alert:Muted() return mutedThisSession end
function Alert:Unmute() mutedThisSession = false end

-- nil when this request would alert now, else a short reason it won't.
function Alert:Why(r)
    local a = A()
    if not r then return "no request" end
    if not ns.AlertsEnabled() then return "alerts are off on this character" end
    if mutedThisSession then return "alerts are paused for this session (shift-right-click)" end
    local zone, sub = ns.Requests.PlayerZone()
    if not zone then return "your zone isn't known yet" end
    if not (a.allZones or a.zones[zone] == true) then return "alerts aren't on in " .. zone end
    if r.source and time() - r.seenAt > REMOTE_FRESH then
        return ns.ShortName(r.source) .. " heard it " .. ns.FormatAge(time() - r.seenAt) .. " ago"
    end
    if a.onlyHere and not ns.Requests.WantsZone(r, zone, sub) then
        return "it isn't to " .. zone .. " (\"Only requests to the zone I'm in\" is on)"
    end
    local last = lastAlerted[r.buyer]
    if last and GetTime() - last < AGAIN_AFTER then
        local ago = GetTime() - last
        return ("alert shown %s ago; next one for this player in %s"):format(
            ns.FormatAge(ago), ns.FormatAge(AGAIN_AFTER - ago))
    end
    return nil
end

local function shouldAlert(r)
    local why = Alert:Why(r)
    if why then ns.Debug("no alert for " .. tostring(r and r.buyer) .. ": " .. why) end
    return why == nil
end

-------------------------------------------------------------------------------
-- Card
-------------------------------------------------------------------------------

local function place()
    local pos = ns.db.settings.alertPos
    holder:ClearAllPoints()
    if pos then
        holder:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        holder:SetPoint("CENTER", UIParent, "CENTER", 0, DEFAULT_Y)
    end
end

local function hide()
    if not card then return end
    card.anim:Stop()
    card:Hide()
    card.req = nil
    GameTooltip:Hide()
end
Alert.Hide = hide

local function play(hold)
    card.anim:Stop()
    card:SetAlpha(1)
    holder:Show()
    holder:Raise()
    card.fadeIn:SetFromAlpha(card:IsShown() and card:GetAlpha() or 0)
    card.fadeOut:SetStartDelay(hold or A().duration or 20)
    card:Show()
    card.anim:Play()
end

local function tooltip(self)
    local r = self.req
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    local cr, cg, cb = ns.UI.Util.classColor(r.class)
    GameTooltip:AddLine(ns.ShortName(r.buyer), cr, cg, cb)
    if r.msg and r.msg ~= "" then GameTooltip:AddLine("\"" .. r.msg .. "\"", 1, 1, 1, true) end
    if r.source then
        GameTooltip:AddLine("Heard by " .. ns.ShortName(r.source), C.muted[1], C.muted[2], C.muted[3])
    end
    GameTooltip:AddLine(" ")
    local a = C.accent
    GameTooltip:AddLine("Left-click: invite", a[1], a[2], a[3])
    GameTooltip:AddLine("Middle-click: whisper + invite", a[1], a[2], a[3])
    GameTooltip:AddLine("\"" .. ns.Offer.Text() .. "\"", C.muted[1], C.muted[2], C.muted[3], true)
    GameTooltip:AddLine("Right-click: dismiss", a[1], a[2], a[3])
    GameTooltip:AddLine("Shift-right-click: no more alerts this session", a[1], a[2], a[3])
    GameTooltip:AddLine("Drag: move", C.muted[1], C.muted[2], C.muted[3])
    GameTooltip:Show()
end

local function onClick(self, button)
    local r = self.req
    if button == "RightButton" then
        if IsShiftKeyDown and IsShiftKeyDown() then
            mutedThisSession = true
            hide()
            ns.Print("Summon request alerts are off until you log in again or /reload. " ..
                "Type /ts alerts on to turn them back on at any time.")
            ns.Fire("ALERTS_CHANGED")
        else
            hide()
        end
    elseif r then
        local whisper = button == "MiddleButton"
        if r.example then
            -- The sample card: show what would happen instead of inviting a made-up player.
            ns.Print(whisper and ("Example: would whisper \"" .. ns.Offer.Text() .. "\" and invite.")
                or "Example: would invite the player.")
        elseif whisper then
            ns.Offer.WhisperAndInvite(r.buyer)
        else
            ns.Offer.Invite(r.buyer)
        end
        hide()
    end
end

local function build()
    holder = CreateFrame("Frame", "TravelShareAlertHolder", UIParent)
    holder:SetSize(W, H)
    -- Above every window (TravelShare's own windows are HIGH and come to the front when clicked,
    -- which used to bury the card), below full-screen dialogs.
    holder:SetFrameStrata("DIALOG")
    holder:SetToplevel(true)
    holder:SetMovable(true)
    holder:SetClampedToScreen(true)
    place()

    card = CreateFrame("Button", "TravelShareAlert", holder)
    card:SetSize(W, H)
    card:SetPoint("CENTER")
    card:RegisterForClicks("LeftButtonUp", "MiddleButtonUp", "RightButtonUp")
    card:RegisterForDrag("LeftButton")

    -- Soft glow in the summon colour, just outside the card.
    local glow = CreateFrame("Frame", nil, card)
    glow:SetPoint("TOPLEFT", -GLOW, GLOW)
    glow:SetPoint("BOTTOMRIGHT", GLOW, -GLOW)
    glow:SetFrameLevel(math.max(0, card:GetFrameLevel() - 1))
    local g = C.summon
    local function side(p1, p2, horizontal)
        local t = glow:CreateTexture(nil, "BACKGROUND")
        t:SetColorTexture(g[1], g[2], g[3], 0.35)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if horizontal then t:SetHeight(GLOW) else t:SetWidth(GLOW) end
        return t
    end
    side("TOPLEFT", "TOPRIGHT", true)
    side("BOTTOMLEFT", "BOTTOMRIGHT", true)
    local l = side("TOPLEFT", "BOTTOMLEFT", false)
    l:SetPoint("TOPLEFT", 0, -GLOW); l:SetPoint("BOTTOMLEFT", 0, GLOW)
    local r = side("TOPRIGHT", "BOTTOMRIGHT", false)
    r:SetPoint("TOPRIGHT", 0, -GLOW); r:SetPoint("BOTTOMRIGHT", 0, GLOW)

    T.Panel(card, { C.bg[1], C.bg[2], C.bg[3], 0.92 }, C.border)

    -- Icon on a black tile.
    local tile = CreateFrame("Frame", nil, card)
    tile:SetSize(ICON, ICON)
    tile:SetPoint("LEFT", PAD, 0)
    T.Panel(tile, { 0, 0, 0, 1 }, { 0, 0, 0, 1 })
    card.icon = tile:CreateTexture(nil, "ARTWORK")
    card.icon:SetPoint("TOPLEFT", 1, -1)
    card.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.icon:SetTexture(ICON_SUMMON)

    card.tag = T.Font(card, 10, C.summon)
    card.tag:SetPoint("TOPRIGHT", card, "TOPRIGHT", -PAD, -PAD)
    card.tag:SetText("SUMMON REQUEST")

    card.name = T.Font(card, 13, C.text)
    card.name:SetPoint("TOPLEFT", tile, "TOPRIGHT", PAD, -2)
    card.name:SetPoint("RIGHT", card.tag, "LEFT", -6, 0)
    card.name:SetJustifyH("LEFT")
    card.name:SetWordWrap(false)

    -- Where they want to go: its own large line, in the summon colour.
    card.dest = T.Font(card, 15, C.summon)
    card.dest:SetPoint("LEFT", tile, "RIGHT", PAD, -1)
    card.dest:SetPoint("RIGHT", card, "RIGHT", -PAD, 0)
    card.dest:SetJustifyH("LEFT")
    card.dest:SetWordWrap(false)

    card.detail = T.Font(card, 11, C.muted)
    card.detail:SetPoint("BOTTOMLEFT", tile, "BOTTOMRIGHT", PAD, 2)
    card.detail:SetPoint("RIGHT", card, "RIGHT", -PAD, 0)
    card.detail:SetJustifyH("LEFT")
    card.detail:SetWordWrap(false)

    -- Fade in, hold, fade out, then hide.
    card.anim = card:CreateAnimationGroup()
    card.fadeIn = card.anim:CreateAnimation("Alpha")
    card.fadeIn:SetFromAlpha(0); card.fadeIn:SetToAlpha(1)
    if card.fadeIn.SetToFinalAlpha then card.fadeIn:SetToFinalAlpha(true) end -- stay visible while holding
    card.fadeIn:SetDuration(FADE); card.fadeIn:SetOrder(1)
    card.fadeOut = card.anim:CreateAnimation("Alpha")
    card.fadeOut:SetFromAlpha(1); card.fadeOut:SetToAlpha(0)
    card.fadeOut:SetDuration(FADE); card.fadeOut:SetOrder(2)
    card.anim:SetScript("OnFinished", hide)

    card:SetScript("OnClick", onClick)
    card:SetScript("OnEnter", function(self)
        -- Hold still while the mouse is on it.
        self.anim:Stop()
        self:SetAlpha(1)
        tooltip(self)
    end)
    card:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.req then play(5) end
    end)
    card:SetScript("OnDragStart", function() holder:StartMoving() end)
    card:SetScript("OnDragStop", function()
        holder:StopMovingOrSizing()
        local point, _, relPoint, x, y = holder:GetPoint()
        ns.db.settings.alertPos = { point, relPoint, x, y }
    end)
    card:Hide()
end

local function paint(r)
    local cr, cg, cb = ns.UI.Util.classColor(r.class)
    card.name:SetText(ns.ShortName(r.buyer))
    card.name:SetTextColor(cr, cg, cb)
    local dest = ns.Parser.DestNames("summon", r.dests, false)
    if dest == "?" then
        card.dest:SetText(T.Hex(C.muted) .. "Destination not said|r")
    else
        card.dest:SetText(dest)
    end
    local parts = {}
    if r.price or r.priceText then parts[#parts + 1] = "Offering " .. ns.UI.Util.priceString(r) end
    if r.channel and ns.CHANNEL_NAMES[r.channel] then parts[#parts + 1] = ns.CHANNEL_NAMES[r.channel] end
    if r.zone then parts[#parts + 1] = r.zone end
    if r.source then parts[#parts + 1] = "via " .. ns.ShortName(r.source) end
    card.detail:SetText(#parts > 0 and table.concat(parts, DOT) or "Wants a summon")
end

local function sound()
    if not A().sound then return end
    local kit = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959
    if PlaySound then pcall(PlaySound, kit, "Master") end
    if FlashClientIcon then FlashClientIcon() end
end

-- Show the card for a request (quiet: no sound, no repeat bookkeeping). Returns true if the
-- card is on screen. The sound only plays when it is, so you never hear an alert you can't see.
function Alert:Show(r, quiet)
    if not quiet and not shouldAlert(r) then return false end -- re-check right before showing
    if not card then build() end
    card.req = r
    paint(r)
    place()
    play()
    local visible = card:IsVisible() and true or false
    if not visible then
        ns.Debug("alert card for " .. tostring(r.buyer) .. " couldn't be shown (is the UI hidden?)")
        return false
    end
    if not quiet then
        lastAlerted[r.buyer] = GetTime()
        sound()
    end
    return true
end

function Alert:Shown() return card ~= nil and card:IsShown() end

-- Put the card back at its default spot (top centre).
function Alert:ResetPosition()
    ns.db.settings.alertPos = nil
    if holder then place() end
end
function Alert:Card() return card end

function Alert:Test()
    local zone = ns.Requests.PlayerZone() or "Badlands"
    local id
    for _, loc in ipairs(ns.Locations.list or {}) do
        if loc.name == zone or loc.zone == zone then id = loc.id; break end
    end
    self:Show({ buyer = "Example-" .. (GetNormalizedRealmName and GetNormalizedRealmName() or "Realm"),
        class = "PRIEST", dests = { id or "KARGATH" }, price = 10000, priceText = "1g",
        msg = "WTB summon to " .. zone .. " 1g", channel = "T", seenAt = time(), example = true }, true)
end

-- A request heard in chat (repeats are held back by the per-player cooldown).
ns.On("REQUEST_HEARD", function(r) Alert:Show(r) end)

-- The asker no longer needs one: take their card down.
ns.On("REQUESTS_CHANGED", function()
    local r = card and card:IsShown() and card.req
    if r and not r.example and not ns.Requests:Get(r.buyer) then hide() end
end)

-- For tests.
function Alert:_Reset() mutedThisSession = false; wipe(lastAlerted) end
