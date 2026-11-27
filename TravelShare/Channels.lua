-- TravelShare: optional auto-join of the /summon and /summons custom channels.
--
-- Joins are permanent channels, so the game itself rejoins them at every login. Some clients
-- (WoW Forever) only allow channel joins from a hardware event, so joins happen from the settings
-- click; if a login-time attempt didn't take, the next click on any TravelShare control retries.
-- A manual /leave is respected: auto-join stops for that channel until it's re-enabled.

local _, ns = ...

local Channels = {}
ns.Channels = Channels

Channels.NAMES = { "summons", "summon" }
local IS_OURS = { summons = true, summon = true }

local pendingJoin = false
local expectLeave = {} -- channel -> true while we're the ones leaving it

local function lowerName(n) return type(n) == "string" and n:lower() or nil end

function Channels:IsJoined(name)
    if not GetChannelName then return false end
    local id = GetChannelName(name)
    if ns.IsSecret(id) then return false end
    return type(id) == "number" and id > 0
end

function Channels:JoinedList()
    local out = {}
    for _, n in ipairs(self.NAMES) do
        if self:IsJoined(n) then out[#out + 1] = n end
    end
    return out
end

local function chatFrames()
    local frames = {}
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local f = _G["ChatFrame" .. i]
        if type(f) == "table" then frames[#frames + 1] = f end
    end
    return frames
end

local function addToFrame(frame, name)
    if type(frame.AddChannel) == "function" then pcall(frame.AddChannel, frame, name)
    elseif ChatFrame_AddChannel then pcall(ChatFrame_AddChannel, frame, name) end
end

local function removeFromFrame(frame, name)
    if type(frame.RemoveChannel) == "function" then pcall(frame.RemoveChannel, frame, name)
    elseif ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, frame, name) end
end

-- Show or hide the joined summon channels in chat windows, per the setting.
function Channels:ApplyVisibility()
    local s = ns.db.settings
    for _, n in ipairs(self:JoinedList()) do
        if s.showChannelInChat then
            if DEFAULT_CHAT_FRAME then addToFrame(DEFAULT_CHAT_FRAME, n) end
        else
            for _, f in ipairs(chatFrames()) do removeFromFrame(f, n) end
        end
    end
end

-- Join any of our channels that aren't joined (and weren't /left by the player).
-- Returns true if every wanted channel is joined.
function Channels:Join()
    local s = ns.db.settings
    if not s.autoJoin then return true end
    local join = JoinPermanentChannel or JoinChannelByName
    if type(join) ~= "function" then return false end
    local frameID = (s.showChannelInChat and DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.GetID)
        and DEFAULT_CHAT_FRAME:GetID() or nil
    local all = true
    for _, n in ipairs(self.NAMES) do
        if not s.leftManually[n] and not self:IsJoined(n) then
            pcall(join, n, nil, frameID)
            s.joinedByUs[n] = true
            all = false
        end
    end
    pendingJoin = not all
    if not all then
        -- Joins complete asynchronously; check back, and keep retrying on the next click if needed.
        C_Timer.After(2, function()
            local missing = false
            for _, n in ipairs(self.NAMES) do
                if s.autoJoin and not s.leftManually[n] and not self:IsJoined(n) then missing = true end
            end
            pendingJoin = missing
            self:ApplyVisibility()
            ns.Fire("CHANNELS_CHANGED")
        end)
    end
    return all
end

-- Leave only the channels TravelShare joined (never ones the player joined themselves).
function Channels:Leave()
    local s = ns.db.settings
    pendingJoin = false
    if type(LeaveChannelByName) ~= "function" then return end
    for _, n in ipairs(self.NAMES) do
        if s.joinedByUs[n] and self:IsJoined(n) then
            expectLeave[n] = true
            pcall(LeaveChannelByName, n)
        end
        s.joinedByUs[n] = nil
    end
    C_Timer.After(2, function() ns.Fire("CHANNELS_CHANGED") end)
end

function Channels:SetAutoJoin(on)
    local s = ns.db.settings
    s.autoJoin = on and true or false
    if s.autoJoin then
        wipe(s.leftManually) -- re-enabling overrides an earlier /leave
        self:Join()
    else
        self:Leave()
    end
    ns.Fire("CHANNELS_CHANGED")
end

function Channels:SetShowInChat(on)
    ns.db.settings.showChannelInChat = on and true or false
    self:ApplyVisibility()
end

-- Called from TravelShare click handlers: finishes a join the client refused outside a click.
function Channels:OnUserClick()
    if pendingJoin then self:Join() end
end

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE")
f:SetScript("OnEvent", function(_, _, notice, _, _, channelName, _, _, _, _, channelBaseName)
    if not ns.db or ns.IsSecret(notice, channelName, channelBaseName) then return end
    local base = lowerName(channelBaseName)
    if (not base or base == "") and type(channelName) == "string" then
        base = lowerName(channelName:match("^%d+%.%s*(.+)$") or channelName)
    end
    if not base or not IS_OURS[base] then return end
    local s = ns.db.settings
    if notice == "YOU_LEFT" then
        if expectLeave[base] then
            expectLeave[base] = nil
        elseif s.autoJoin then
            -- The player typed /leave: don't drag them back in.
            s.leftManually[base] = true
            s.joinedByUs[base] = nil
        end
    elseif notice == "YOU_JOINED" or notice == "YOU_CHANGED" then
        C_Timer.After(0.5, function() Channels:ApplyVisibility() end)
    end
    ns.Fire("CHANNELS_CHANGED")
end)

ns.On("LOGIN", function()
    -- Permanent channels normally come back on their own; this covers the first login after
    -- enabling on another character, and anything the game dropped.
    C_Timer.After(6, function()
        if ns.db.settings.autoJoin then Channels:Join() end
        Channels:ApplyVisibility()
    end)
end)
