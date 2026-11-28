-- Mewren Megaphone - constants and UTF-8-safe message helpers.

MewrenMegaphone = MewrenMegaphone or {}

MewrenMegaphone.MODULE = "MewrenMegaphone"
MewrenMegaphone.ITEM_ID = "MewrenMegaphone.MegaphoneCard"
MewrenMegaphone.VERSION = "1.4.3"
MewrenMegaphone.DEFAULT_MAX_CHARACTERS = 80
MewrenMegaphone.MIN_MAX_CHARACTERS = 1
MewrenMegaphone.MAX_MAX_CHARACTERS = 500
MewrenMegaphone.MAX_SCHEDULES = 128
MewrenMegaphone.MAX_SCHEDULE_MESSAGE_BYTES = 8192
MewrenMegaphone.MIN_REPEAT_MINUTES = 5
MewrenMegaphone.MAX_REPEAT_MINUTES = 720
-- A schedule still fires when the server notices it at most this many real
-- minutes late (slow ticks, restarts); beyond that it is skipped for the day.
MewrenMegaphone.SCHEDULE_GRACE_MINUTES = 10

function MewrenMegaphone.clamp(value, minimum, maximum)
    value = tonumber(value) or minimum
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

-- Appearance options control minimum read time; a long scrolling message
-- always receives additional time to finish travelling through the viewport.
function MewrenMegaphone.getBannerSeconds(system)
    local default = system and 12 or 10
    local key = system and "SystemSeconds" or "PlayerSeconds"
    local vars = SandboxVars and SandboxVars.MewrenMegaphone
    return math.floor(MewrenMegaphone.clamp(vars and vars[key] or default, 6, 60))
end

function MewrenMegaphone.getMaxCharacters()
    local value = MewrenMegaphone.DEFAULT_MAX_CHARACTERS
    if SandboxVars ~= nil and SandboxVars.MewrenMegaphone ~= nil then
        value = tonumber(SandboxVars.MewrenMegaphone.MaxCharacters) or value
    end
    return math.floor(MewrenMegaphone.clamp(value,
        MewrenMegaphone.MIN_MAX_CHARACTERS,
        MewrenMegaphone.MAX_MAX_CHARACTERS))
end

-- Counts UTF-8 code points instead of bytes, so one Chinese character counts
-- as one sandbox character. Network strings supplied by the game are UTF-8.
function MewrenMegaphone.utf8Length(value)
    local text = tostring(value or "")
    local count = 0
    for index = 1, string.len(text) do
        local byte = string.byte(text, index)
        if byte < 128 or byte >= 192 then count = count + 1 end
    end
    return count
end

function MewrenMegaphone.utf8Truncate(value, maximum)
    local text = tostring(value or "")
    maximum = math.max(0, math.floor(tonumber(maximum) or 0))
    if MewrenMegaphone.utf8Length(text) <= maximum then return text end
    local count = 0
    local lastByte = 0
    for index = 1, string.len(text) do
        local byte = string.byte(text, index)
        if byte < 128 or byte >= 192 then
            count = count + 1
            if count > maximum then break end
        end
        lastByte = index
    end
    return string.sub(text, 1, lastByte)
end

function MewrenMegaphone.normalizeMessage(value)
    local text = tostring(value or "")
    text = string.gsub(text, "[\r\n\t]", " ")
    text = string.gsub(text, "[%z\1-\31\127]", "")
    text = string.gsub(text, " +", " ")
    text = string.gsub(text, "^ +", "")
    text = string.gsub(text, " +$", "")
    return text
end

local STAFF_ACCESS = {
    admin = true,
    moderator = true,
    overseer = true,
    gm = true,
}

-- B42 staff check; the server always repeats it before accepting an admin
-- command, the client only uses it to decide whether to show the menu.
function MewrenMegaphone.canAdmin(player)
    local client = isClient ~= nil and isClient() or false
    local server = isServer ~= nil and isServer() or false
    if not client and not server then return true end
    if player == nil then return false end

    if player.getRole ~= nil then
        local ok, role = pcall(function() return player:getRole() end)
        if ok and role ~= nil then
            if role.hasAdminPower ~= nil then
                local allowed, result = pcall(function() return role:hasAdminPower() end)
                if allowed and result then return true end
            end
            if role.hasCapability ~= nil and Capability ~= nil
                and Capability.SandboxOptions ~= nil then
                local allowed, result = pcall(function()
                    return role:hasCapability(Capability.SandboxOptions)
                end)
                if allowed and result then return true end
            end
            if role.getName ~= nil then
                local named, name = pcall(function() return role:getName() end)
                if named and STAFF_ACCESS[string.lower(tostring(name or ""))] then
                    return true
                end
            end
        end
    end

    if player.getAccessLevel ~= nil then
        local ok, access = pcall(function() return player:getAccessLevel() end)
        if ok and STAFF_ACCESS[string.lower(tostring(access or ""))] then
            return true
        end
    end
    return false
end

-- Accepts "8:30", "08:30" or the full-width colon typed by Chinese IMEs.
-- Returns hour, minute or nil when the text is not a valid 24h time.
function MewrenMegaphone.parseTime(value)
    local text = tostring(value or "")
    -- Lua character classes work on bytes, so replace the multi-byte
    -- full-width colon before matching.
    text = string.gsub(text, "：", ":")
    local hour, minute = string.match(text, "^%s*(%d%d?)%s*:%s*(%d%d?)%s*$")
    hour = tonumber(hour)
    minute = tonumber(minute)
    if hour == nil or minute == nil or hour > 23 or minute > 59 then return nil end
    return math.floor(hour), math.floor(minute)
end

function MewrenMegaphone.formatTime(hour, minute)
    hour = math.floor(tonumber(hour) or 0)
    minute = math.floor(tonumber(minute) or 0)
    return string.format("%02d:%02d", hour, minute)
end

-- The updater's older Lua integration may still refer to this namespace.
OnlineMegaphone = MewrenMegaphone
