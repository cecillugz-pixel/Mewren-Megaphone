-- Mewren Megaphone - inventory action, compose dialog and top-centre banner queue.

if isServer() and not isClient() then return end

require "MewrenMegaphone_Shared"
require "ISUI/ISPanel"
require "MewrenMegaphone_ComposeUI"

MewrenMegaphoneClient = MewrenMegaphoneClient or {}
if MewrenMegaphoneClient._loaded then return end
MewrenMegaphoneClient._loaded = true

MewrenMegaphoneClient.queue = {}
MewrenMegaphoneClient.current = nil
MewrenMegaphoneClient.banner = nil
MewrenMegaphoneClient.composeDialog = nil

local BANNER_HEIGHT = 58
local SCROLL_DELAY = 0.6
local SCROLL_END_HOLD = 0.6
local SCROLL_SPEED = 72
local NOTIFICATION_SOUND = "MewrenMegaphone_Notification"

-- Both banner types use the same local UI cue. An interrupted banner keeps
-- this flag when it returns to the queue, so resuming it does not replay audio.
local function playNotification(entry)
    if entry.notificationPlayed then return end
    entry.notificationPlayed = true
    local ok, err = pcall(function()
        getSoundManager():playUISound(NOTIFICATION_SOUND)
    end)
    if not ok then
        print("[MewrenMegaphone] notification sound failed: " .. tostring(err))
    end
end

local function nowSeconds()
    if getTimestampMs ~= nil then
        local value = tonumber(getTimestampMs())
        if value ~= nil then return value / 1000 end
    end
    return tonumber(getTimestamp and getTimestamp() or os.time()) or os.time()
end

MewrenMegaphoneBanner = ISPanel:derive("MewrenMegaphoneBanner")

function MewrenMegaphoneBanner:new(x, y, width, height)
    local panel = ISPanel.new(self, x, y, width, height)
    panel.background = false
    panel.moveWithMouse = false
    return panel
end

-- Neutral charcoal for players; muted warm yellow for official notices.
local BANNER_THEMES = {
    player = {
        bg={37/255,43/255,44/255}, upper={42/255,48/255,49/255}, lower={34/255,40/255,41/255},
        side={190/255,165/255,120/255}, border={88/255,101/255,104/255},
        corners={173/255,179/255,174/255}, text={216/255,217/255,210/255},
        icon="media/textures/MewrenMegaphone_BannerIcon.png",
    },
    system = {
        bg={190/255,165/255,120/255}, upper={201/255,176/255,128/255}, lower={185/255,160/255,113/255},
        side={126/255,108/255,74/255}, border={128/255,109/255,73/255},
        corners={96/255,83/255,59/255}, text={39/255,40/255,35/255},
        icon="media/textures/MewrenMegaphone_SystemIcon.png",
    },
}
function MewrenMegaphoneBanner:prerender()
    local current=MewrenMegaphoneClient.current
    if current==nil then return end
    local elapsed=math.max(0,nowSeconds()-current.startedAt)
    local remaining=math.max(0,current.duration-elapsed)
    local alpha=math.min(1,elapsed/.22,remaining/.35)
    local width,height=self:getWidth(),self:getHeight()
    local theme=current.system and BANNER_THEMES.system or BANNER_THEMES.player
    local function rect(x,y,w,h,c,a) self:drawRect(x,y,w,h,alpha*(a or 1),c[1],c[2],c[3]) end
    rect(0,0,width,height,theme.bg,.98)
    rect(1,1,width-2,math.floor(height/3),theme.upper,.24)
    rect(1,math.floor(height*2/3),width-2,math.ceil(height/3)-1,theme.lower,.22)
    rect(0,0,3,height,theme.side)
    self:drawRectBorder(0,0,width,height,.9*alpha,theme.border[1],theme.border[2],theme.border[3])
    for _,x in ipairs({7,width-13}) do
        for _,y in ipairs({6,height-7}) do
            rect(x,y,6,1,theme.corners,.8)
            rect(x==7 and x or x+5,y==6 and y or y-5,1,6,theme.corners,.8)
        end
    end
    rect(56,math.floor((height-30)/2),1,30,theme.border,.8)
    local texture=getTexture(theme.icon)
    if texture~=nil then
        self:drawTextureScaled(texture,15,math.floor((height-34)/2),34,34,alpha,
            theme.text[1],theme.text[2],theme.text[3])
    end
    local clipX,clipY,clipWidth,clipHeight=68,6,width-86,height-12
    local textY=math.floor((height-getTextManager():getFontHeight(UIFont.Medium))/2)
    local textX=clipX
    if current.scroll then
        textX=clipX+clipWidth-math.max(0,elapsed-SCROLL_DELAY)*SCROLL_SPEED
    end
    self:setStencilRect(clipX,clipY,clipWidth,clipHeight)
    self:drawText(current.displayText,textX,textY,theme.text[1],theme.text[2],theme.text[3],alpha,UIFont.Medium)
    self:clearStencilRect()
end

local function bannerLayout()
    local screenWidth = getCore():getScreenWidth()
    local screenHeight = getCore():getScreenHeight()
    local width = math.min(1000, math.max(280, screenWidth - 20),
        math.max(420, math.floor(screenWidth * 0.72)))
    return math.floor((screenWidth - width) / 2),
        math.max(24, math.floor(screenHeight * 0.035)), width
end

local function ensureBanner()
    local x, y, width = bannerLayout()
    local banner = MewrenMegaphoneClient.banner
    local height=math.max(BANNER_HEIGHT,getTextManager():getFontHeight(UIFont.Medium)+24)
    if banner == nil then
        banner = MewrenMegaphoneBanner:new(x, y, width, height)
        banner:initialise()
        banner:addToUIManager()
        banner:setAlwaysOnTop(true)
        banner:setVisible(false)
        MewrenMegaphoneClient.banner = banner
    else
        banner:setX(x)
        banner:setY(y)
        banner:setWidth(width)
        banner:setHeight(height)
    end
    return banner
end

local function showNext()
    if MewrenMegaphoneClient.current ~= nil
        or #MewrenMegaphoneClient.queue <= 0 then return end

    local entry = table.remove(MewrenMegaphoneClient.queue, 1)
    local banner = ensureBanner()
    if entry.system then
        entry.displayText = getText("IGUI_MewrenMegaphone_SystemBannerText",
            entry.message)
    else
        entry.displayText = getText("IGUI_MewrenMegaphone_BannerText",
            entry.sender, entry.message)
    end
    entry.textWidth = getTextManager():MeasureStringX(
        UIFont.Medium, entry.displayText)
    local clipWidth = banner:getWidth() - 86
    entry.scroll = entry.textWidth > clipWidth
    if entry.scroll then
        entry.duration = math.max(MewrenMegaphone.getBannerSeconds(entry.system),
            SCROLL_DELAY + (entry.textWidth + clipWidth) / SCROLL_SPEED
            + SCROLL_END_HOLD)
    else
        entry.duration = MewrenMegaphone.getBannerSeconds(entry.system)
    end
    entry.startedAt = nowSeconds()
    MewrenMegaphoneClient.current = entry
    banner:setVisible(true)
    playNotification(entry)
end

local function localizedText(value, depth)
    if type(value) ~= "table" then return tostring(value or "") end
    if depth > 3 then return nil end
    if type(value.item) == "string" and value.item ~= "" then
        if Translator and Translator.getItemNameFromFullType then
            return Translator.getItemNameFromFullType(value.item)
        end
        if getItemNameFromFullType then return getItemNameFromFullType(value.item) end
        local definition = ScriptManager and ScriptManager.instance:getItem(value.item)
        return definition and definition:getDisplayName() or value.item
    end
    if type(value.key) ~= "string" or type(value.params) ~= "table" then return nil end
    local params = {}
    for index = 1, math.min(#value.params, 4) do
        local param = localizedText(value.params[index], depth + 1)
        if param == nil then return nil end
        params[index] = param
    end
    local text = getText(value.key, unpack(params))
    if text == value.key or text == "" then return nil end
    return text
end

-- Print announcements through the existing vanilla chat display entrypoint.
-- MMORPGChat already intercepts ISChat.addLineInChat; no chat-mod changes,
-- extra network packets or new chat UI are required.
local chatSequences, chatSequenceOrder = {}, {}
local function printInChat(entry)
    if not ISChat or type(ISChat.addLineInChat) ~= "function" or not ISChat.instance then
        -- The banner still works if chat has not finished initializing.
        return false
    end
    local seq = tonumber(entry.sequence) or 0
    if seq > 0 and chatSequences[seq] then return true end

    local body = entry.message
    if not entry.system then
        body = getText("IGUI_MewrenMegaphone_BannerText", entry.sender, entry.message)
    end
    -- The vanilla chat and MMORPGChat both render rich text. Treat banner
    -- input as plain text, not as untrusted rich-text control sequences.
    body = tostring(body):gsub("<", "&lt;"):gsub(">", "&gt;")
    local serverChat = {getType=function() return "server" end}
    local message = {
        getChat=function() return serverChat end,
        getAuthor=function() return "" end,
        getText=function(self) return self.body end,
        getTextWithReplacedParentheses=function(self) return self.body end,
        getTextWithPrefix=function(self)
            return getText("IGUI_MewrenMegaphone_SystemBannerText",self.body)
        end,
        setText=function(self, value) self.body=tostring(value or "") end,
        isServerAuthor=function() return true end,
        isServerAlert=function() return false end,
        isShowInChat=function() return true end,
        isLocal=function() return true end,
        body=body,
    }
    local ui = ISChat.instance
    local tab = ui.defaultTab and ui.defaultTab.tabID or 0
    local ok,err=pcall(ISChat.addLineInChat, message, tab)
    if not ok then
        print("[MewrenMegaphone] chat display failed: "..tostring(err))
        return false
    end
    if seq > 0 then
        chatSequences[seq]=true
        chatSequenceOrder[#chatSequenceOrder+1]=seq
        if #chatSequenceOrder>128 then
            chatSequences[table.remove(chatSequenceOrder,1)]=nil
        end
    end
    return true
end

local function enqueue(args)
    local message = args and args.message or ""
    if args and args.system == true and type(args.localized) == "table" then
        local ok, translated = pcall(localizedText, args.localized, 1)
        if not ok or translated == nil then return end
        message = translated
    end
    message = MewrenMegaphone.normalizeMessage(message)
    if message == "" then return end
    local entry = {
        sequence = math.floor(tonumber(args and args.sequence) or 0),
        sender = MewrenMegaphone.normalizeMessage(args and args.sender or "?"),
        message = message,
        system = args ~= nil and args.system == true,
        urgent = args ~= nil and args.urgent == true,
    }
    -- Log at reception time, not after the scrolling banner finishes.
    printInChat(entry)
    local queue = MewrenMegaphoneClient.queue
    local current = MewrenMegaphoneClient.current
    if entry.urgent then
        -- The newest maintenance notice wins. A late ten-second warning
        -- must never appear behind an obsolete sixty-second warning.
        if current ~= nil then
            if not current.urgent then
                current.startedAt = nil
                table.insert(queue, 1, current)
            end
            MewrenMegaphoneClient.current = nil
        end
        for i = #queue, 1, -1 do
            if queue[i].urgent then table.remove(queue, i) end
        end
        table.insert(queue, 1, entry)
    elseif entry.system then
        local index = #queue + 1
        for i, queued in ipairs(queue) do
            if not queued.system then index = i; break end
        end
        table.insert(queue, index, entry)
    else
        queue[#queue + 1] = entry
    end
    -- Bound memory if an external bridge is flooded; discard older player
    -- announcements before system maintenance notices.
    while #queue > 100 do
        local index = #queue
        for i = #queue, 1, -1 do
            if not queue[i].system then index = i; break end
        end
        table.remove(queue, index)
    end
    showNext()
end

local function findLocalPlayer(onlineID)
    onlineID = tonumber(onlineID) or -1
    for playerIndex = 0, 3 do
        local player = getSpecificPlayer(playerIndex)
        if player ~= nil then
            if onlineID < 0 or player.getOnlineID == nil
                or tonumber(player:getOnlineID()) == onlineID then return player end
        end
    end
    return getSpecificPlayer(0)
end

local function showResult(args)
    local player = findLocalPlayer(args and args.onlineID)
    local ok = args ~= nil and args.ok == true
    local reason = tostring(args and args.reason or "invalid")
    local key = ok and "IGUI_MewrenMegaphone_Result_sent"
        or "IGUI_MewrenMegaphone_Result_" .. reason
    local text
    if reason == "too_long" then
        text = getText(key, tostring(args and args.length or 0),
            tostring(args and args.limit or MewrenMegaphone.getMaxCharacters()))
    else
        text = getText(key)
    end
    if player ~= nil and HaloTextHelper ~= nil then
        if ok then HaloTextHelper.addGoodText(player, text)
        else HaloTextHelper.addBadText(player, text) end
    else
        print("[MewrenMegaphone] " .. text)
    end
end

local function openCompose(playerIndex)
    MewrenMegaphoneComposeUI.open(playerIndex)
end

local function inspectItem(item, state, player)
    if item == nil or item.getFullType == nil
        or tostring(item:getFullType()) ~= MewrenMegaphone.ITEM_ID then return end
    state.found = true
    local container = item.getContainer ~= nil and item:getContainer() or nil
    if container ~= nil and container.isInCharacterInventory ~= nil
        and container:isInCharacterInventory(player) then state.carried = true end
end

local function fillInventoryContextMenu(playerIndex, context, items)
    local player = getSpecificPlayer(playerIndex)
    if player == nil then return end
    local state = { found = false, carried = false }
    for _, entry in ipairs(items or {}) do
        if instanceof(entry, "InventoryItem") then
            inspectItem(entry, state, player)
        elseif entry ~= nil and entry.items ~= nil then
            for _, item in ipairs(entry.items) do inspectItem(item, state, player) end
        end
    end
    if not state.found then return end
    local option = context:addOption(
        getText("ContextMenu_MewrenMegaphone_Use"), playerIndex, openCompose)
    if not state.carried then option.notAvailable = true end
end

Events.OnFillInventoryObjectContextMenu.Add(fillInventoryContextMenu)

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= MewrenMegaphone.MODULE then return end
    if command == "announce" then enqueue(args)
    elseif command == "result" then showResult(args)
    elseif command == "adminState" or command == "adminResult"
        or command == "adminClock" then
        if MewrenMegaphoneAdminUI ~= nil and MewrenMegaphoneAdminUI.receive ~= nil then
            MewrenMegaphoneAdminUI.receive(command, args)
        end
    end
end)

Events.OnTick.Add(function()
    local current = MewrenMegaphoneClient.current
    if current ~= nil and nowSeconds() - current.startedAt >= current.duration then
        MewrenMegaphoneClient.current = nil
        if MewrenMegaphoneClient.banner ~= nil then
            MewrenMegaphoneClient.banner:setVisible(false)
        end
    end
    showNext()
end)

local function resetClient()
    chatSequences,chatSequenceOrder={},{}
    MewrenMegaphoneClient.queue = {}
    MewrenMegaphoneClient.current = nil
    if MewrenMegaphoneClient.banner ~= nil then
        MewrenMegaphoneClient.banner:setVisible(false)
    end
    ensureBanner()
end

Events.OnGameStart.Add(function()
    resetClient()
    print("[MewrenMegaphone] client B42.20 v" .. MewrenMegaphone.VERSION .. " started")
end)

if Events.OnResolutionChange ~= nil then
    Events.OnResolutionChange.Add(function() ensureBanner() end)
end
