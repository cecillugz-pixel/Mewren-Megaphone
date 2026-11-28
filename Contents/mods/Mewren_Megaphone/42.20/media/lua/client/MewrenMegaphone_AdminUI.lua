-- Winter Home megaphone control center: fixed-size controls and flexible body.
if isServer() and not isClient() then return end
require "MewrenMegaphone_Shared"
require "MewrenMegaphone_Theme"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"

MewrenMegaphoneAdminUI = MewrenMegaphoneAdminUI or {}
local API = MewrenMegaphoneAdminUI
if API._loaded then return end
API._loaded = true
local T = MewrenMegaphoneTheme
local PAD = 18
local WIDTH, HEIGHT = 880, 660
local FONT = UIFont.Small
local MEDIUM = UIFont.Medium

local function tr(key, fallback, ...)
    local ok, value = pcall(getText, key, ...)
    if ok and value and value ~= key and tostring(value) ~= "" then return tostring(value) end
    local result = tostring(fallback or key)
    local args = {...}
    for i=1,#args do
        local str=tostring(args[i]):gsub("%%","%%%%")
        result = result:gsub("%%" .. tostring(i), str)
    end
    return result
end
local function textWidth(value,font)
    return getTextManager():MeasureStringX(font or FONT,tostring(value or ""))
end
local function truncate(value, maxWidth)
    value=tostring(value or "")
    if textWidth(value) <= maxWidth then return value end
    local chars = {}
    for char in string.gmatch(value, "[%z\1-\127\194-\244][\128-\191]*") do
        chars[#chars+1]=char
    end
    local result=""
    for _, char in ipairs(chars) do
        if textWidth(result .. char .. "…") > maxWidth then break end
        result=result .. char
    end
    return result .. "…"
end
local RESULTS={
    broadcast_sent="broadcast_sent", schedule_added="schedule_added",
    schedule_added_tomorrow="schedule_added_tomorrow", schedule_updated="schedule_updated",
    schedule_removed="schedule_removed", schedule_enabled="schedule_enabled",
    schedule_disabled="schedule_disabled", forbidden="forbidden",
    invalid_time="invalid_time", invalid_range="invalid_range",
    invalid_interval="invalid_interval", invalid_rule="invalid_rule",
    too_long="too_long", empty="empty", limit="limit", not_found="not_found",
}
local FALLBACK={
    broadcast_sent="系统广播已发送", schedule_added="已添加广播任务",
    schedule_added_tomorrow="已添加任务，将从明天开始执行", schedule_updated="已保存任务修改",
    schedule_removed="已删除任务",schedule_enabled="任务已启用",schedule_disabled="任务已停用",
    forbidden="没有操作权限",invalid_time="时间格式错误，需为 HH:MM",
    invalid_range="结束时间不能早于开始时间",invalid_interval="周期必须为 5–720 分钟整数",
    invalid_rule="不支持的任务类型",too_long="公告内容过长",
    empty="公告内容不能为空",limit="任务数量达到上限",not_found="任务不存在，列表已刷新",
}
local function resultText(code, ok)
    if RESULTS[code] then
        return tr("IGUI_MewrenMegaphone_AdminResult_"..code,FALLBACK[code])
    end
    return ok and tr("IGUI_MewrenMegaphone_AdminResult_ok","操作成功")
        or tr("IGUI_MewrenMegaphone_AdminResult_failed","操作失败")
end
local Window=ISPanel:derive("MewrenMegaphoneAdminWindow")
local function newButton(owner,x,y,w,h,label,code,highlight,parent)
    local b=T.Button:new(x,y,w,h,label,owner,Window.onButton)
    b:initialise();b:instantiate();b.internal=code;T.button(b,highlight)
    local container=parent or owner.body or owner;container:addChild(b);return b
end
local function newEntry(owner,x,y,w,h,multi,maxLen)
    local e=ISTextEntryBox:new("",x,y,w,h)
    e:initialise();e:instantiate()
    if multi then e:setMultipleLine(true) end
    e:setMaxTextLength(maxLen or 3000)
    T.entry(e);(owner.body or owner):addChild(e);return e
end

function Window:new(x,y,w,h,index)
    local o=ISPanel.new(self,x,y,w,h)
    o.moveWithMouse=true;o.background=false
    o.playerIndex=index or 0;o.tab="schedule";o.kind="daily"
    o.schedules={};o.selectedId=nil;o.serverTime="";o.count=0
    o.maxSchedules=MewrenMegaphone.MAX_SCHEDULES
    o.status="";o.good=true;o.pollAt=0
    return o
end
function Window:createChildren()
    ISPanel.createChildren(self)
    local w,h=self.width,self.height
    local m=T.metrics();self.metrics=m
    self.closeButton=newButton(self,w-46,math.floor((m.header-28)/2),28,28,"×","CLOSE",false,self)
    local tabY=m.header+12
    local instantLabel=tr("IGUI_MewrenMegaphone_AdminTabInstant","即时公告")
    local scheduleLabel=tr("IGUI_MewrenMegaphone_AdminTabSchedule","定时任务")
    local tabW=math.max(126,textWidth(instantLabel)+28,textWidth(scheduleLabel)+28)
    tabW=math.min(tabW,math.floor((w-PAD*2-8)/2))
    self.instantTab=newButton(self,PAD,tabY,tabW,m.control,instantLabel,"TAB_INSTANT",false,self)
    self.scheduleTab=newButton(self,PAD+tabW+8,tabY,tabW,m.control,scheduleLabel,"TAB_SCHEDULE",false,self)
    local bodyY=tabY+m.control+18
    self.viewport,self.body,self.scrollbar=T.scrollBody(self,PAD,bodyY,w-PAD*2,h-bodyY-m.footer-10)
    local bw=self.body.width
    self.body.prerender=function(panel) self:paintBody(panel) end

    self.instantHeadingY=14
    self.instantHintY=self.instantHeadingY+m.medium+10
    self.instantHintLines=T.wrap(tr("IGUI_MewrenMegaphone_AdminBroadcastHint","以系统公告名义发送全服横幅，不限字数。"),bw-28,FONT)
    self.instantLabelY=self.instantHintY+#self.instantHintLines*(m.small+4)+14
    local inputY=self.instantLabelY+m.small+8
    local entryH=math.max(120,self.viewport.height-inputY-m.control-42)
    self.instantEntryShell={x=14,y=inputY,w=bw-28,h=entryH}
    local s=self.instantEntryShell
    self.instantEntry=newEntry(self,s.x+8,s.y+7,s.w-16,s.h-14,true,8192)
    local sendLabel=tr("IGUI_MewrenMegaphone_AdminSend","发送广播")
    local sendW=math.max(140,textWidth(sendLabel)+28)
    self.instantSend=newButton(self,bw-14-sendW,s.y+s.h+16,sendW,m.control,sendLabel,"SEND",true)
    self.instantContentH=self.instantSend.y+m.control+14

    self.scheduleHeadingY=0
    self.clockY=m.medium+8
    self.listY=self.clockY+m.small+12
    local rowH=m.medium+m.small+18
    -- Build the form relative to its own card; the list consumes spare height.
    local innerX,innerW=14,bw-28
    local modeY=14
    local ruleLabel=tr("IGUI_MewrenMegaphone_RuleLabel","执行规则")
    local dailyLabel=tr("IGUI_MewrenMegaphone_RuleDaily","每日指定时间")
    local intervalLabel=tr("IGUI_MewrenMegaphone_RuleInterval","周期重复")
    local dailyW=math.max(124,textWidth(dailyLabel)+28)
    local intervalW=math.max(108,textWidth(intervalLabel)+28)
    local modeX=innerX+textWidth(ruleLabel,MEDIUM)+20
    self.ruleLabelY=T.centerY(14,m.control,MEDIUM)
    if modeX+dailyW+8+intervalW>bw-14 then
        modeX=innerX;modeY=14+m.medium+10;self.ruleLabelY=14
    end
    self.dailyButton=newButton(self,modeX,modeY,dailyW,m.control,dailyLabel,"MODE_DAILY",false)
    self.intervalButton=newButton(self,modeX+dailyW+8,modeY,intervalW,m.control,intervalLabel,"MODE_INTERVAL",false)
    local fieldLabelY=modeY+m.control+14
    local fieldX=innerX
    self.fieldLabels={}
    local specs={
        {key="start",label=tr("IGUI_MewrenMegaphone_StartLabel","开始 (HH:MM)"),min=132},
        {key="end",label=tr("IGUI_MewrenMegaphone_EndLabel","结束 (HH:MM)"),min=132},
        {key="interval",label=tr("IGUI_MewrenMegaphone_IntervalLabel","间隔 (分钟)"),min=116},
    }
    for _,spec in ipairs(specs) do
        local fw=math.min(innerW,math.max(spec.min,textWidth(spec.label)+20))
        if fieldX+fw>innerX+innerW and fieldX>innerX then
            fieldX=innerX;fieldLabelY=fieldLabelY+m.small+8+m.control+12
        end
        local shell={x=fieldX,y=fieldLabelY+m.small+8,w=fw,h=m.control}
        self[spec.key.."Shell"]=shell
        self.fieldLabels[spec.key]={text=spec.label,x=fieldX,y=fieldLabelY}
        fieldX=fieldX+fw+12
    end
    self.timeLabel=tr("IGUI_MewrenMegaphone_AdminTimeLabel","时间 (HH:MM)")
    self.timeLabelY=modeY+m.control+14
    self.timeShell={x=innerX,y=self.timeLabelY+m.small+8,
        w=math.min(innerW,math.max(132,textWidth(self.timeLabel)+20)),h=m.control}
    for _,name in ipairs({"time","start","end","interval"}) do
        local box=self[name.."Shell"]
        self[name.."Entry"]=newEntry(self,box.x+8,box.y+6,box.w-16,box.h-12,false,name=="interval" and 6 or 10)
    end
    self.timeEntry:setText("12:00");self.startEntry:setText("00:00")
    self.endEntry:setText("23:59");self.intervalEntry:setText("30")
    self.scheduleMessageLabelY=fieldLabelY+m.small+8+m.control+14
    self.scheduleMessageShell={x=innerX,y=self.scheduleMessageLabelY+m.small+8,w=innerW,h=math.max(64,m.small*2+18)}
    s=self.scheduleMessageShell
    self.scheduleMessage=newEntry(self,s.x+8,s.y+7,s.w-16,s.h-14,true,8192)
    local actionsY=s.y+s.h+16
    local actionX=innerX
    local actions={
        {name="newButton",key="NewTask",label="新建任务",code="NEW"},
        {name="addButton",key="AdminAdd",label="添加定时",code="ADD",em=true},
        {name="saveButton",key="SaveTask",label="保存修改",code="SAVE"},
        {name="toggleButton",key="AdminToggle",label="启用 / 停用",code="TOGGLE"},
        {name="deleteButton",key="AdminRemove",label="删除所选",code="REMOVE"},
    }
    for _,a in ipairs(actions) do
        local label=tr("IGUI_MewrenMegaphone_"..a.key,a.label)
        local aw=math.min(innerW,math.max(92,textWidth(label)+28))
        if actionX+aw>innerX+innerW and actionX>innerX then
            actionX=innerX;actionsY=actionsY+m.control+8
        end
        self[a.name]=newButton(self,actionX,actionsY,aw,m.control,label,a.code,a.em)
        actionX=actionX+aw+8
    end
    self.editorH=actionsY+m.control+14
    self.listH=math.max(rowH*2+4,self.viewport.height-self.listY-16-self.editorH)
    self.editorY=self.listY+self.listH+16
    self.scheduleContentH=self.editorY+self.editorH
    for _,name in ipairs({"dailyButton","intervalButton","timeEntry","startEntry","endEntry","intervalEntry","scheduleMessage","newButton","addButton","saveButton","toggleButton","deleteButton"}) do
        local child=self[name];child:setY(child.y+self.editorY)
    end
    for _,name in ipairs({"timeShell","startShell","endShell","intervalShell","scheduleMessageShell"}) do
        self[name].y=self[name].y+self.editorY
    end
    self.ruleLabelY=self.ruleLabelY+self.editorY
    self.timeLabelY=self.timeLabelY+self.editorY
    self.scheduleMessageLabelY=self.scheduleMessageLabelY+self.editorY
    for _,label in pairs(self.fieldLabels) do label.y=label.y+self.editorY end

    self.scheduleList=ISScrollingListBox:new(14,self.listY+2,bw-28,self.listH-4)
    self.scheduleList:initialise();self.scheduleList:instantiate()
    self.scheduleList.itemheight=rowH;self.scheduleList.font=FONT
    self.scheduleList.drawBorder=false
    self.scheduleList.backgroundColor={r=0,g=0,b=0,a=0}
    self.scheduleList.borderColor={r=0,g=0,b=0,a=0}
    self.scheduleList.doDrawItem=Window.drawListItem
    self.scheduleList:setOnMouseDownFunction(self,Window.onSelect)
    self.body:addChild(self.scheduleList)
    self:refreshControls()
end
function Window:paintLabel(label,x,y,color,font)
    local c=color or T.dim
    self:drawText(label,x,y,c.r,c.g,c.b,1,font or FONT)
end
function Window.drawListItem(list,y,item,alt)
    local v=item.item or {}
    local selected=list.selected==item.index
    local bw=list.width-12
    local bg=selected and T.select or (alt and T.alt or T.panel2)
    T.paintRect(list,0,y,bw,list.itemheight,bg)
    if selected then T.line(list,0,y,2,list.itemheight,T.accent,1) end
    local summary=v.kind=="interval" and tr("IGUI_MewrenMegaphone_IntervalSummary","每 %1 分钟  %2—%3",tostring(v.intervalMinutes or 30),v.startTime or "00:00",v.endTime or "23:59")
        or tr("IGUI_MewrenMegaphone_DailySummary","每日 %1",v.time or "00:00")
    local state=v.enabled and tr("IGUI_MewrenMegaphone_AdminEnabledTag","已启用") or tr("IGUI_MewrenMegaphone_AdminDisabledTag","已停用")
    local stateX=bw-textWidth(state)-12
    local c=v.enabled and T.good or T.dim
    list:drawText(T.fit(summary,stateX-28,MEDIUM),12,y+6,T.hi.r,T.hi.g,T.hi.b,1,MEDIUM)
    list:drawText(state,stateX,y+6+math.floor((T.fontHeight(MEDIUM)-T.fontHeight(FONT))/2),c.r,c.g,c.b,1,FONT)
    list:drawText(T.fit(v.message,bw-24,FONT),12,y+T.fontHeight(MEDIUM)+10,T.text.r,T.text.g,T.text.b,1,FONT)
    return y+list.itemheight
end
function Window:onSelect(item)
    if item==nil then return end
    local data=item
    if item.item then data=item.item end
    if data.id==nil then return end
    self.selectedId=tostring(data.id)
    self:fillSchedule(data)
end
function Window:fillSchedule(schedule)
    self.kind=schedule.kind=="interval" and "interval" or "daily"
    self.timeEntry:setText(tostring(schedule.time or "12:00"))
    self.startEntry:setText(tostring(schedule.startTime or "00:00"))
    self.endEntry:setText(tostring(schedule.endTime or "23:59"))
    self.intervalEntry:setText(tostring(schedule.intervalMinutes or 30))
    self.scheduleMessage:setText(tostring(schedule.message or ""))
    self:refreshControls()
end
function Window:clearForm()
    self.selectedId=nil;self.kind="daily";self.scheduleList.selected=0
    self.timeEntry:setText("12:00")
    self.startEntry:setText("00:00");self.endEntry:setText("23:59")
    self.intervalEntry:setText("30");self.scheduleMessage:setText("")
    self:refreshControls()
end
function Window:currentSchedule()
    if not self.selectedId then return nil end
    for _,s in ipairs(self.schedules) do
        if tostring(s.id)==self.selectedId then return s end
    end
    return nil
end
function Window:rebuildScheduleList()
    local selected=self.selectedId
    self.scheduleList:clear()
    local target=0
    for i,s in ipairs(self.schedules) do
        self.scheduleList:addItem(tostring(s.id),s)
        if tostring(s.id)==selected then target=i end
    end
    self.scheduleList.selected=target
    if target==0 then self.selectedId=nil end
end
function Window:applyState(args)
    self.schedules={}
    for i,s in ipairs(args.schedules or {}) do self.schedules[i]=s end
    self.serverTime=tostring(args.serverTime or "")
    self.maxSchedules=tonumber(args.maxSchedules) or MewrenMegaphone.MAX_SCHEDULES
    self:rebuildScheduleList()
    if self.selectedId then
        local schedule=self:currentSchedule()
        if schedule then self:fillSchedule(schedule) end
    end
    self:refreshControls()
end
function Window:refreshControls()
    local schedule=self.tab=="schedule"
    self.instantEntry:setVisible(not schedule)
    self.instantSend:setVisible(not schedule)
    self.scheduleList:setVisible(schedule)
    local hasSelect=self:currentSchedule()~=nil
    local daily=schedule and self.kind=="daily"
    local interval=schedule and not daily
    self.dailyButton:setVisible(schedule);self.intervalButton:setVisible(schedule)
    self.timeEntry:setVisible(daily)
    self.startEntry:setVisible(interval)
    self.endEntry:setVisible(interval)
    self.intervalEntry:setVisible(interval)
    self.scheduleMessage:setVisible(schedule)
    for _,b in ipairs({self.newButton,self.addButton,self.saveButton,self.toggleButton,self.deleteButton}) do b:setVisible(schedule) end
    self.saveButton:setEnable(hasSelect)
    self.toggleButton:setEnable(hasSelect)
    self.deleteButton:setEnable(hasSelect)
    T.button(self.dailyButton,daily);T.button(self.intervalButton,interval)
    T.button(self.instantTab,not schedule);T.button(self.scheduleTab,schedule)
    local contentH=schedule and self.scheduleContentH or self.instantContentH
    self.body:setHeight(contentH);self.viewport:setScrollHeight(contentH)
    local limit=math.max(0,contentH-self.viewport.height)
    self.viewport:setYScroll(math.max(-limit,math.min(0,self.viewport:getYScroll())))
end
function Window:setStatus(msg,good)
    self.status=tostring(msg or "");self.good=good~=false
end
function Window:send(command,args)
    local player=getSpecificPlayer(self.playerIndex)
    if player then sendClientCommand(player,MewrenMegaphone.MODULE,command,args or {}) end
end
function Window:collect()
    local msg=MewrenMegaphone.normalizeMessage(self.scheduleMessage:getText())
    if msg=="" then return nil,"empty" end
    local args={kind=self.kind,message=msg}
    if self.kind=="daily" then
        args.time=self.timeEntry:getText()
        if MewrenMegaphone.parseTime(args.time)==nil then return nil,"invalid_time" end
    else
        args.startTime=self.startEntry:getText()
        args.endTime=self.endEntry:getText()
        local sh,sm=MewrenMegaphone.parseTime(args.startTime)
        local eh,em=MewrenMegaphone.parseTime(args.endTime)
        if sh==nil or eh==nil then return nil,"invalid_time" end
        if sh*60+sm>eh*60+em then return nil,"invalid_range" end
        args.intervalMinutes=tonumber(self.intervalEntry:getText())
        if not args.intervalMinutes or args.intervalMinutes~=math.floor(args.intervalMinutes) or args.intervalMinutes<5 or args.intervalMinutes>720 then
            return nil,"invalid_interval"
        end
    end
    return args
end
function Window:onButton(button)
    local action=button.internal
    if action=="CLOSE" then self:close();return end
    if action=="TAB_INSTANT" or action=="TAB_SCHEDULE" then
        self.tab=action=="TAB_INSTANT" and "instant" or "schedule"
        self.viewport:setYScroll(0);self:refreshControls();return
    end
    if action=="MODE_DAILY" or action=="MODE_INTERVAL" then
        self.kind=action=="MODE_DAILY" and "daily" or "interval"
        self:refreshControls();return
    end
    if action=="NEW" then self:clearForm();return end
    if action=="SEND" then
        local message=MewrenMegaphone.normalizeMessage(self.instantEntry:getText())
        if message=="" then self:setStatus(resultText("empty",false),false);return end
        self:send("adminBroadcast",{message=message})
    elseif action=="ADD" or action=="SAVE" then
        local args,reason=self:collect()
        if not args then self:setStatus(resultText(reason,false),false);return end
        if action=="SAVE" then
            local current=self:currentSchedule()
            if not current then return end
            args.id=current.id
            self:send("adminUpdateSchedule",args)
        else
            self:send("adminAddSchedule",args)
        end
    elseif action=="REMOVE" or action=="TOGGLE" then
        local current=self:currentSchedule()
        if not current then return end
        self:send(action=="REMOVE" and "adminRemoveSchedule" or "adminToggleSchedule",{id=current.id})
    else return end
    self:setStatus(tr("IGUI_MewrenMegaphone_AdminWorking","正在处理…"),true)
end
function Window:paintBody(panel)
    local bw,m=self.body.width,self.metrics
    local function label(value,x,y,c,font,width)
        c=c or T.dim;font=font or FONT
        panel:drawText(T.fit(value,width or (bw-x-14),font),x,y,c.r,c.g,c.b,1,font)
    end
    if self.tab=="instant" then
        T.panelFrame(panel,0,0,bw,self.instantContentH)
        label(tr("IGUI_MewrenMegaphone_AdminBroadcastHeading","即时系统广播"),14,self.instantHeadingY,T.hi,MEDIUM)
        T.paragraph(panel,self.instantHintLines,14,self.instantHintY,T.text,FONT)
        label(tr("IGUI_MewrenMegaphone_AdminMessageLabel","广播内容"),14,self.instantLabelY,T.text)
        local s=self.instantEntryShell
        T.inputFrame(panel,s.x,s.y,s.w,s.h,self.instantEntry:isFocused())
    else
        label(tr("IGUI_MewrenMegaphone_AdminScheduleHeading","定时广播计划"),0,self.scheduleHeadingY,T.hi,MEDIUM)
        local clock=self.serverTime~="" and tr("IGUI_MewrenMegaphone_AdminServerTime","服务器时间：%1",self.serverTime)
            or tr("IGUI_MewrenMegaphone_AdminServerTimeUnknown","服务器时间：未知")
        local count=tr("IGUI_MewrenMegaphone_AdminCount","任务：%1 / %2",tostring(#self.schedules),tostring(self.maxSchedules))
        local countWidth=textWidth(count)
        label(clock,0,self.clockY,T.text,FONT,bw-countWidth-20)
        label(count,bw-countWidth,self.clockY,T.dim,FONT,countWidth)
        T.panelFrame(panel,0,self.listY,bw,self.listH)
        if #self.schedules==0 then
            local text=tr("IGUI_MewrenMegaphone_AdminScheduleEmpty","暂无定时广播")
            panel:drawTextCentre(T.fit(text,bw-40),bw/2,T.centerY(self.listY,self.listH,FONT),T.dim.r,T.dim.g,T.dim.b,1,FONT)
        end
        T.panelFrame(panel,0,self.editorY,bw,self.editorH)
        label(tr("IGUI_MewrenMegaphone_RuleLabel","执行规则"),14,self.ruleLabelY,T.text,MEDIUM)
        if self.kind=="daily" then
            label(self.timeLabel,self.timeShell.x,self.timeLabelY,T.text)
            local s=self.timeShell
            T.inputFrame(panel,s.x,s.y,s.w,s.h,self.timeEntry:isFocused())
        else
            for _,key in ipairs({"start","end","interval"}) do
                local l,s=self.fieldLabels[key],self[key.."Shell"]
                label(l.text,l.x,l.y,T.text,FONT,s.w)
                T.inputFrame(panel,s.x,s.y,s.w,s.h,self[key.."Entry"]:isFocused())
            end
        end
        label(tr("IGUI_MewrenMegaphone_AdminMessageLabel","广播内容"),14,self.scheduleMessageLabelY,T.text)
        local s=self.scheduleMessageShell
        T.inputFrame(panel,s.x,s.y,s.w,s.h,self.scheduleMessage:isFocused())
    end
end
function Window:prerender()
    T.frame(self,self.width,self.height,tr("IGUI_MewrenMegaphone_AdminTitle","小喇叭公告管理"))
    local text=self.status~="" and self.status or tr("IGUI_MewrenMegaphone_AdminFooter","以服务器现实时间执行；超过 10 分钟的错过任务不补发")
    local c=self.status~="" and (self.good and T.good or T.bad) or T.dim
    self:paintLabel(T.fit(text,self.width-PAD*2),PAD,
        T.centerY(self.height-self.metrics.footer,self.metrics.footer,FONT),c)
end
function Window:update()
    ISPanel.update(self)
    local now=(getTimestampMs and tonumber(getTimestampMs())) or ((getTimestamp and tonumber(getTimestamp()) or 0)*1000)
    if now>self.pollAt then
        self.pollAt=now+30000
        if self.tab=="schedule" then self:send("adminClockRequest",{}) end
    end
end
function Window:close()
    self:setVisible(false);self:removeFromUIManager()
    if API.instance==self then API.instance=nil end
end
function API.open(playerIndex)
    if API.instance then
        API.instance:setVisible(true);API.instance:bringToTop()
        API.instance:send("adminRequest",{});return API.instance
    end
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    local w=math.min(WIDTH,sw-32)
    local h=math.min(HEIGHT,sh-32)
    local window=Window:new(math.floor((sw-w)/2),math.floor((sh-h)/2),w,h,playerIndex)
    window:initialise();window:addToUIManager();window:setAlwaysOnTop(true)
    API.instance=window
    window:setStatus(tr("IGUI_MewrenMegaphone_AdminLoading","读取服务器任务…"),true)
    window:send("adminRequest",{})
    return window
end
function API.receive(command,args)
    local window=API.instance
    if not window then return end
    args=type(args)=="table" and args or {}
    if command=="adminClock" then
        window.serverTime=tostring(args.serverTime or "")
    elseif command=="adminState" then
        window:applyState(args)
        if window.status==tr("IGUI_MewrenMegaphone_AdminLoading","读取服务器任务…") then
            window:setStatus("",true)
        end
    elseif command=="adminResult" then
        local code=tostring(args.code or "")
        local ok=args.ok==true
        window:setStatus(resultText(code,ok),ok)
        if ok then
            if code=="broadcast_sent" then window.instantEntry:setText("") end
            if code=="schedule_removed" or code=="schedule_added" or code=="schedule_added_tomorrow" then window:clearForm() end
        end
    end
end
local function canOpen(player)
    if isServer() and not isClient() then return false end
    if isClient() then return MewrenMegaphone.canAdmin(player) end
    if getDebug then
        local ok,value=pcall(getDebug)
        return ok and value==true
    end
    return false
end
Events.OnFillWorldObjectContextMenu.Add(function(index,context,objects,test)
    if test then return end
    local player=getSpecificPlayer(index)
    if player and canOpen(player) then
        context:addOption(tr("ContextMenu_MewrenMegaphone_Admin","小喇叭公告管理"),index,API.open)
    end
end)
print("[MewrenMegaphone] admin window ready")
