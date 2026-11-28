-- Mewren Megaphone - server-authoritative validation, card consumption and broadcast.

if isClient() and not isServer() then return end

require "MewrenMegaphone_Shared"

MewrenMegaphoneServer = MewrenMegaphoneServer or {}
if MewrenMegaphoneServer._loaded then return end
MewrenMegaphoneServer._loaded = true

local DATA_KEY = "MewrenMegaphone_Data_v2"
local LEGACY_DATA_KEY = "OnlineMegaphone_Data_v1"
local function getAutomationBridgeFile()
    local serverName = "default"
    if getServerName ~= nil then
        local ok, value = pcall(getServerName)
        if ok and value ~= nil and tostring(value) ~= "" then
            serverName = tostring(value)
        end
    end
    serverName = string.gsub(serverName, '[\\/:*?"<>|]', "_")
    return "OnlineMegaphone_AutoRestart_" .. serverName .. ".txt"
end

local AUTOMATION_BRIDGE_FILE = getAutomationBridgeFile()
local AUTOMATION_BRIDGE_PREFIX = "OMAR2"
local AUTOMATION_POLL_INTERVAL_MS = 1000
local AUTOMATION_MAX_LINE_BYTES = 32768

local sequence = 0
local fallbackData = nil
local automationNextPollAt = 0
local automationLastId = ""
local automationLastInvalidLine = ""

local function findCardInContainer(container, seen)
    if container == nil or container.getItems == nil then return nil end
    seen = seen or {}
    local marker = tostring(container)
    if seen[marker] then return nil end
    seen[marker] = true

    local items = container:getItems()
    if items == nil or items.size == nil then return nil end
    for index = 0, items:size() - 1 do
        local item = items:get(index)
        if item ~= nil and item.getFullType ~= nil
            and tostring(item:getFullType()) == MewrenMegaphone.ITEM_ID then
            return item
        end
        if item ~= nil and item.getInventory ~= nil then
            local ok, nested = pcall(function() return item:getInventory() end)
            if ok and nested ~= nil then
                local found = findCardInContainer(nested, seen)
                if found ~= nil then return found end
            end
        end
    end
    return nil
end

local function findCard(player)
    if player == nil or player.getInventory == nil then return nil end
    return findCardInContainer(player:getInventory(), {})
end

local function consumeCard(player)
    local item = findCard(player)
    if item == nil then return false end
    if player.removeFromHands ~= nil then player:removeFromHands(item) end
    local container = item.getContainer ~= nil and item:getContainer()
        or player:getInventory()
    if container == nil or container.Remove == nil then return false end
    container:Remove(item)
    if sendRemoveItemFromContainer ~= nil then
        sendRemoveItemFromContainer(container, item)
    end
    return true
end

local function playerName(player)
    local name = "?"
    if player ~= nil and player.getUsername ~= nil then
        local ok, value = pcall(function() return player:getUsername() end)
        if ok and value ~= nil and tostring(value) ~= "" then name = tostring(value) end
    end
    name = MewrenMegaphone.normalizeMessage(name)
    name = MewrenMegaphone.utf8Truncate(name, 64)
    return name
end

local function result(player, ok, reason, limit, length)
    if player == nil then return end
    local onlineID = -1
    if player.getOnlineID ~= nil then onlineID = tonumber(player:getOnlineID()) or -1 end
    sendServerCommand(player, MewrenMegaphone.MODULE, "result", {
        ok = ok == true,
        reason = tostring(reason or ""),
        limit = tonumber(limit) or MewrenMegaphone.DEFAULT_MAX_CHARACTERS,
        length = tonumber(length) or 0,
        onlineID = onlineID,
    })
end

local function announce(sender, message, system, localized, urgent)
    sequence = sequence + 1
    sendServerCommand(MewrenMegaphone.MODULE, "announce", {
        sequence = sequence,
        sender = tostring(sender or ""),
        message = message,
        system = system == true,
        localized = localized,
        urgent = urgent == true,
    })
    return sequence
end

-- Server Lua integrations only; deliberately absent from ADMIN_COMMANDS.
-- Reuse the system banner and sequence without consuming a player's card.
function MewrenMegaphoneServer.BroadcastSystem(message, urgent)
    message = MewrenMegaphone.normalizeMessage(message)
    if message == "" then return false end
    announce("", message, true, nil, urgent ~= false)
    return true
end

-- Server integrations can send native translation templates and item lookup IDs.
-- Nested {key, params} templates and {item = fullType} tokens resolve on clients.
function MewrenMegaphoneServer.BroadcastLocalizedSystem(key, params, options)
    if type(key) ~= "string" or key == "" or type(params) ~= "table" then return false end
    -- Legacy callers keep urgent delivery; ordinary localized notices opt out explicitly.
    local urgent = type(options) ~= "table" or options.urgent ~= false
    announce("", "", true, { key = key, params = params }, urgent)
    return true
end

-- Local-only automation bridge. The restart watcher writes a short-lived
-- UTF-8 line into a server-name-specific file under ~/Zomboid/Lua. PZ's
-- getFileReader decodes UTF-8 into a proper Java/Kahlua string, which avoids
-- corrupting Chinese text by reconstructing its bytes with string.char().
-- Clients cannot write this file or invoke this path over the network.
local function automationNowMs()
    if getTimestampMs ~= nil then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then return tonumber(value) end
    end
    return (tonumber(getTimestamp and getTimestamp() or os.time())
        or os.time()) * 1000
end

local function automationNowSeconds()
    if getTimestamp ~= nil then
        local ok, value = pcall(getTimestamp)
        if ok and tonumber(value) ~= nil then return math.floor(tonumber(value)) end
    end
    return math.floor(automationNowMs() / 1000)
end

local function clearAutomationBridge()
    if getFileWriter == nil then return false end
    local opened, writer = pcall(function()
        return getFileWriter(AUTOMATION_BRIDGE_FILE, true, false)
    end)
    if not opened or writer == nil then return false end
    local ok = pcall(function()
        writer:write("")
        writer:close()
    end)
    if not ok then pcall(function() writer:close() end) end
    return ok
end

local function checkAutomationBridge()
    local nowMs = automationNowMs()
    if nowMs < automationNextPollAt then return end
    automationNextPollAt = nowMs + AUTOMATION_POLL_INTERVAL_MS
    if getFileReader == nil then return end

    local opened, reader = pcall(function()
        return getFileReader(AUTOMATION_BRIDGE_FILE, false)
    end)
    if not opened or reader == nil then return end
    local ok, line = pcall(function()
        local value = reader:readLine()
        reader:close()
        return value
    end)
    if not ok then
        pcall(function() reader:close() end)
        return
    end

    line = tostring(line or "")
    if line == "" then return end
    if string.len(line) > AUTOMATION_MAX_LINE_BYTES then
        clearAutomationBridge()
        return
    end

    local requestId, expiresAt, message = string.match(line,
        "^" .. AUTOMATION_BRIDGE_PREFIX .. "|([0-9A-Fa-f]+)|(%d+)|(.*)$")
    expiresAt = tonumber(expiresAt)
    if requestId == nil or expiresAt == nil or message == nil then
        if automationLastInvalidLine ~= line then
            automationLastInvalidLine = line
            print("[MewrenMegaphone] ignored malformed local automation request")
        end
        clearAutomationBridge()
        return
    end

    if requestId == automationLastId then
        clearAutomationBridge()
        return
    end
    automationLastId = requestId
    automationLastInvalidLine = ""

    -- Consume before broadcasting. The short expiry prevents an unconsumed
    -- shutdown notice from appearing after the newly restarted server loads.
    clearAutomationBridge()
    if expiresAt < automationNowSeconds() then
        print("[MewrenMegaphone] discarded expired local automation request")
        return
    end

    message = MewrenMegaphone.normalizeMessage(message)
    if message == "" then return end
    local seq = announce("", message, true, nil, true)
    print(string.format(
        "[MewrenMegaphone] local automation broadcast length=%d sequence=%d",
        MewrenMegaphone.utf8Length(message), seq))
end

local function submit(player, args)
    local limit = MewrenMegaphone.getMaxCharacters()
    local raw = args and args.message or ""
    -- Bound hostile packets before doing any further string work. At the
    -- configured maximum, valid UTF-8 needs no more than 2,000 bytes.
    if string.len(tostring(raw)) > 2048 then
        result(player, false, "too_long", limit, limit + 1)
        return
    end

    local message = MewrenMegaphone.normalizeMessage(raw)
    local length = MewrenMegaphone.utf8Length(message)
    if length <= 0 then
        result(player, false, "empty", limit, length)
        return
    end
    if length > limit then
        result(player, false, "too_long", limit, length)
        return
    end
    if findCard(player) == nil then
        result(player, false, "no_card", limit, length)
        return
    end
    if not consumeCard(player) then
        result(player, false, "consume_failed", limit, length)
        return
    end

    local sender = playerName(player)
    local seq = announce(sender, message, false)
    result(player, true, "sent", limit, length)
    print(string.format("[MewrenMegaphone] sender=%s length=%d sequence=%d",
        sender, length, seq))
end

-- ------------------------------------------------------------------
-- Admin: system broadcasts and persisted daily schedules (real time).
-- ------------------------------------------------------------------

-- Wall clock of the machine running the server. PZ pins Kahlua's os.date
-- to UTC, so prefer PZCalendar which uses the machine's local timezone.
local function realClock()
    local ok, clock = pcall(function()
        if PZCalendar == nil or PZCalendar.getInstance == nil then return nil end
        local calendar = PZCalendar.getInstance()
        if calendar == nil then return nil end
        -- java.util.Calendar field ids (frozen by the JDK): 1=YEAR,
        -- 2=MONTH (0-based), 5=DAY_OF_MONTH, 11=HOUR_OF_DAY, 12=MINUTE.
        local year = math.floor(tonumber(calendar:get(1)) or 0)
        local month = math.floor(tonumber(calendar:get(2)) or 0) + 1
        local day = math.floor(tonumber(calendar:get(5)) or 0)
        local hour = math.floor(tonumber(calendar:get(11)) or 0)
        local minute = math.floor(tonumber(calendar:get(12)) or 0)
        if year <= 0 then return nil end
        return {
            day = string.format("%04d-%02d-%02d", year, month, day),
            minutes = hour * 60 + minute,
        }
    end)
    if ok and clock ~= nil then return clock end

    -- Last resort: os.date, which reports UTC on PZ's Kahlua.
    local dateOk, value = pcall(function() return os.date("*t") end)
    if not dateOk or type(value) ~= "table" or tonumber(value.hour) == nil then
        return nil
    end
    return {
        day = string.format("%04d-%02d-%02d",
            math.floor(tonumber(value.year) or 0),
            math.floor(tonumber(value.month) or 0),
            math.floor(tonumber(value.day) or 0)),
        minutes = math.floor(tonumber(value.hour) or 0) * 60
            + math.floor(tonumber(value.min) or 0),
    }
end

local function ensureData()
    local data = nil
    if ModData and ModData.getOrCreate then
        local ok, value = pcall(function() return ModData.getOrCreate(DATA_KEY) end)
        if ok then data = value end
    end
    if data == nil then
        fallbackData = fallbackData or {}
        data = fallbackData
    end

    -- Migration is performed once, without destroying old saved records.
    if data.migrated ~= true and ModData and ModData.getOrCreate then
        local ok, legacy = pcall(function() return ModData.getOrCreate(LEGACY_DATA_KEY) end)
        if ok and type(legacy) == "table" and type(legacy.schedules) == "table"
            and (type(data.schedules) ~= "table" or next(data.schedules) == nil) then
            data.schedules = legacy.schedules
            data.nextId = legacy.nextId
        end
        data.migrated = true
    end

    data.schedules = type(data.schedules) == "table" and data.schedules or {}
    data.nextId = math.max(1, math.floor(tonumber(data.nextId) or 1))
    local highest = 0
    for key, record in pairs(data.schedules) do
        if type(record) ~= "table" then
            data.schedules[key] = nil
        else
            record.id = tostring(record.id or key)
            record.kind = record.kind == "interval" and "interval" or "daily"
            record.hour = math.min(23, math.max(0, math.floor(tonumber(record.hour) or 0)))
            record.minute = math.min(59, math.max(0, math.floor(tonumber(record.minute) or 0)))
            record.startMinute = math.min(1439, math.max(0,
                math.floor(tonumber(record.startMinute) or 0)))
            record.endMinute = math.min(1439, math.max(0,
                math.floor(tonumber(record.endMinute) or 1439)))
            record.intervalMinutes = math.floor(MewrenMegaphone.clamp(
                record.intervalMinutes or 30,
                MewrenMegaphone.MIN_REPEAT_MINUTES,
                MewrenMegaphone.MAX_REPEAT_MINUTES))
            record.message = MewrenMegaphone.normalizeMessage(record.message)
            record.enabled = record.enabled ~= false
            record.lastFiredSlot = tostring(record.lastFiredSlot or "")
            -- Convert the former once-per-day marker into the equivalent slot.
            if record.lastFiredSlot == "" and record.lastFiredDay
                and record.lastFiredDay ~= "" and record.kind == "daily" then
                record.lastFiredSlot = tostring(record.lastFiredDay) .. ":"
                    .. tostring(record.hour * 60 + record.minute)
            end
            record.lastFiredDay = nil
            if record.message == "" or string.len(record.message)
                > MewrenMegaphone.MAX_SCHEDULE_MESSAGE_BYTES then
                data.schedules[key] = nil
            else
                highest = math.max(highest, tonumber(record.id) or 0)
            end
        end
    end
    data.nextId = math.max(data.nextId, highest + 1)
    return data
end

local function scheduleCount(data)
    local count = 0
    for _, _ in pairs(data.schedules) do count = count + 1 end
    return count
end

local function scheduleList(data)
    local list = {}
    for _, record in pairs(data.schedules) do
        list[#list + 1] = {
            id = record.id, kind = record.kind,
            hour = record.hour, minute = record.minute,
            startMinute = record.startMinute, endMinute = record.endMinute,
            intervalMinutes = record.intervalMinutes,
            time = MewrenMegaphone.formatTime(record.hour, record.minute),
            startTime = MewrenMegaphone.formatTime(
                math.floor(record.startMinute / 60), record.startMinute % 60),
            endTime = MewrenMegaphone.formatTime(
                math.floor(record.endMinute / 60), record.endMinute % 60),
            message = record.message, enabled = record.enabled == true,
        }
    end
    table.sort(list, function(a, b)
        local am = a.kind == "interval" and a.startMinute or a.hour * 60 + a.minute
        local bm = b.kind == "interval" and b.startMinute or b.hour * 60 + b.minute
        if am == bm then return (tonumber(a.id) or 0) < (tonumber(b.id) or 0) end
        return am < bm
    end)
    return list
end

local function sendAdminState(player)
    if player == nil then return end
    local data = ensureData()
    local clock = realClock()
    sendServerCommand(player, MewrenMegaphone.MODULE, "adminState", {
        schedules = scheduleList(data),
        serverTime = clock ~= nil
            and MewrenMegaphone.formatTime(
                math.floor(clock.minutes / 60), clock.minutes % 60)
            or "",
        maxSchedules = MewrenMegaphone.MAX_SCHEDULES,
    })
end

local function sendAdminClock(player)
    if player == nil then return end
    local clock = realClock()
    sendServerCommand(player, MewrenMegaphone.MODULE, "adminClock", {
        serverTime = clock ~= nil and MewrenMegaphone.formatTime(
            math.floor(clock.minutes / 60), clock.minutes % 60) or "",
    })
end

local function adminResult(player, ok, code)
    if player == nil then return end
    sendServerCommand(player, MewrenMegaphone.MODULE, "adminResult", {
        ok = ok == true,
        code = tostring(code or ""),
    })
end

local function adminAudit(player, action, detail)
    print(string.format("[MewrenMegaphone] admin=%s action=%s %s",
        playerName(player), tostring(action), tostring(detail or "")))
end

local function adminBroadcast(player, args)
    local message = MewrenMegaphone.normalizeMessage(args and args.message or "")
    if message == "" then
        adminResult(player, false, "empty")
        return
    end
    -- Deliberately no length limit: staff identity was already verified.
    local seq = announce("", message, true)
    adminResult(player, true, "broadcast_sent")
    adminAudit(player, "broadcast", string.format("length=%d sequence=%d",
        MewrenMegaphone.utf8Length(message), seq))
end

-- Validate both schedule types on the server; never trust client UI values.
local function parseSchedule(args)
    args = type(args) == "table" and args or {}
    local kind = tostring(args.kind or "daily")
    if kind ~= "daily" and kind ~= "interval" then return nil, "invalid_rule" end
    local message = MewrenMegaphone.normalizeMessage(args.message)
    if message == "" then return nil, "empty" end
    if string.len(message) > MewrenMegaphone.MAX_SCHEDULE_MESSAGE_BYTES then
        return nil, "too_long"
    end
    local record = {kind = kind, message = message, enabled = true,
        hour = 0, minute = 0, startMinute = 0, endMinute = 1439,
        intervalMinutes = 30, lastFiredSlot = ""}
    if kind == "daily" then
        record.hour, record.minute = MewrenMegaphone.parseTime(args.time)
        if record.hour == nil then return nil, "invalid_time" end
    else
        local sh, sm = MewrenMegaphone.parseTime(args.startTime)
        local eh, em = MewrenMegaphone.parseTime(args.endTime)
        if sh == nil or eh == nil then return nil, "invalid_time" end
        record.startMinute, record.endMinute = sh * 60 + sm, eh * 60 + em
        if record.startMinute > record.endMinute then return nil, "invalid_range" end
        local interval = tonumber(args.intervalMinutes)
        if interval == nil or interval ~= math.floor(interval)
            or interval < MewrenMegaphone.MIN_REPEAT_MINUTES
            or interval > MewrenMegaphone.MAX_REPEAT_MINUTES then
            return nil, "invalid_interval"
        end
        record.intervalMinutes = interval
    end
    return record
end

-- Mark the elapsed slot as consumed when creating, editing, or re-enabling.
-- This prevents a stale catch-up broadcast immediately after an edit.
local function dueMinute(record, nowMinute)
    if record.kind ~= "interval" then
        local at = record.hour * 60 + record.minute
        if at <= nowMinute then return at end
        return nil
    end
    if nowMinute < record.startMinute then return nil end
    local available = math.min(nowMinute, record.endMinute)
    return record.startMinute + math.floor(
        (available - record.startMinute) / record.intervalMinutes)
        * record.intervalMinutes
end

local function markCurrentSlot(record)
    local clock = realClock()
    if clock == nil then return false end
    local slot = dueMinute(record, clock.minutes)
    if slot == nil then return false end
    record.lastFiredSlot = clock.day .. ":" .. tostring(slot)
    return true
end

local function adminAddSchedule(player, args)
    local record, errorCode = parseSchedule(args)
    if record == nil then adminResult(player, false, errorCode); return end
    local data = ensureData()
    if scheduleCount(data) >= MewrenMegaphone.MAX_SCHEDULES then
        adminResult(player, false, "limit"); return
    end
    record.id = tostring(data.nextId)
    data.nextId = data.nextId + 1
    local alreadyElapsed = markCurrentSlot(record)
    data.schedules[record.id] = record
    adminResult(player, true, (alreadyElapsed and record.kind == "daily")
        and "schedule_added_tomorrow" or "schedule_added")
    sendAdminState(player)
    adminAudit(player, "add_schedule", "id=" .. record.id .. " kind=" .. record.kind)
end

local function adminUpdateSchedule(player, args)
    local data = ensureData()
    local id = tostring(args and args.id or "")
    local old = data.schedules[id]
    if old == nil then adminResult(player, false, "not_found"); sendAdminState(player); return end
    local record, errorCode = parseSchedule(args)
    if record == nil then adminResult(player, false, errorCode); return end
    record.id, record.enabled = id, old.enabled
    markCurrentSlot(record)
    data.schedules[id] = record
    adminResult(player, true, "schedule_updated")
    sendAdminState(player)
    adminAudit(player, "update_schedule", "id=" .. id .. " kind=" .. record.kind)
end

local function adminRemoveSchedule(player, args)
    local data = ensureData()
    local id = tostring(args and args.id or "")
    if data.schedules[id] == nil then
        adminResult(player, false, "not_found")
        sendAdminState(player)
        return
    end
    data.schedules[id] = nil
    adminResult(player, true, "schedule_removed")
    sendAdminState(player)
    adminAudit(player, "remove_schedule", "id=" .. id)
end

local function adminToggleSchedule(player, args)
    local data = ensureData()
    local id = tostring(args and args.id or "")
    local record = data.schedules[id]
    if record == nil then
        adminResult(player, false, "not_found")
        sendAdminState(player)
        return
    end
    record.enabled = not record.enabled
    if record.enabled then markCurrentSlot(record) end
    adminResult(player, true,
        record.enabled and "schedule_enabled" or "schedule_disabled")
    sendAdminState(player)
    adminAudit(player, "toggle_schedule",
        string.format("id=%s enabled=%s", id, tostring(record.enabled)))
end

local ADMIN_COMMANDS = {
    adminRequest = sendAdminState,
    adminClockRequest = sendAdminClock,
    adminBroadcast = adminBroadcast,
    adminAddSchedule = adminAddSchedule,
    adminUpdateSchedule = adminUpdateSchedule,
    adminRemoveSchedule = adminRemoveSchedule,
    adminToggleSchedule = adminToggleSchedule,
}

local function handleAdminCommand(player, command, args)
    if not MewrenMegaphone.canAdmin(player) then
        adminResult(player, false, "forbidden")
        return
    end
    ADMIN_COMMANDS[command](player, args)
end

local function checkSchedules()
    local clock = realClock()
    if clock == nil then return end
    local data = ensureData()
    for _, record in pairs(data.schedules) do
        if record.enabled then
            local slot = dueMinute(record, clock.minutes)
            if slot ~= nil then
                local marker = clock.day .. ":" .. tostring(slot)
                if record.lastFiredSlot ~= marker then
                    -- Record before dispatch. Skipping late slots instead of
                    -- flooding the queue is intentional, including on restart.
                    record.lastFiredSlot = marker
                    if clock.minutes - slot <= MewrenMegaphone.SCHEDULE_GRACE_MINUTES then
                        local seq = announce("", record.message, true)
                        print(string.format("[MewrenMegaphone] scheduled id=%s kind=%s slot=%s sequence=%d",
                            record.id, record.kind, marker, seq))
                    else
                        print(string.format("[MewrenMegaphone] skipped late schedule id=%s slot=%s",
                            record.id, marker))
                    end
                end
            end
        end
    end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= MewrenMegaphone.MODULE then return end
    if command == "submit" then
        submit(player, args)
    elseif ADMIN_COMMANDS[command] ~= nil then
        handleAdminCommand(player, command, args)
    end
end)

-- Uses real wall time rather than accelerating with in-game day length.
local nextSchedulePollMs = 0
Events.OnTick.Add(function()
    local now = automationNowMs()
    if now >= nextSchedulePollMs then
        nextSchedulePollMs = now + 5000
        checkSchedules()
    end
end)
Events.OnTick.Add(checkAutomationBridge)
if Events.OnInitGlobalModData ~= nil then
    Events.OnInitGlobalModData.Add(function() ensureData() end)
end

-- Compatible entrypoint for an updater built against the original integration.
OnlineMegaphoneServer = MewrenMegaphoneServer

print("[MewrenMegaphone] server B42.20 v" .. MewrenMegaphone.VERSION
    .. " loaded; local automation bridge=" .. AUTOMATION_BRIDGE_FILE)
