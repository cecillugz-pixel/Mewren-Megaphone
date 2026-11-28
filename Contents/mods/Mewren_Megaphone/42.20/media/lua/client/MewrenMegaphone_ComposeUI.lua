-- Compact player compose dialog, using the same charcoal-and-brass controls.
if isServer() and not isClient() then return end
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "MewrenMegaphone_Shared"
require "MewrenMegaphone_Theme"
MewrenMegaphoneComposeUI = MewrenMegaphoneComposeUI or {}
local UI,T=MewrenMegaphoneComposeUI,MewrenMegaphoneTheme
local Window=ISPanel:derive("MewrenMegaphoneComposeWindow")
local function tr(key,fallback)
    local ok,value=pcall(getText,key)
    return ok and value and value~=key and tostring(value) or fallback
end
function Window:new(x,y,w,h,index)
    local o=ISPanel.new(self,x,y,w,h)
    o.background=false;o.moveWithMouse=true;o.index=index;o.limit=MewrenMegaphone.getMaxCharacters()
    return o
end
function Window:createChildren()
    ISPanel.createChildren(self)
    local m=T.metrics();self.metrics=m
    local function button(x,y,w,h,label,code,em)
        local b=T.Button:new(x,y,w,h,label,self,Window.onButton)
        b:initialise();b:instantiate();b.internal=code;T.button(b,em)
        self:addChild(b);return b
    end
    self.closeButton=button(self.width-46,math.floor((m.header-28)/2),28,28,"×","CANCEL",false)
    local buttonY=self.height-m.footer-m.control-12
    local sendLabel=tr("IGUI_MewrenMegaphone_Send","发送")
    local cancelLabel=tr("IGUI_MewrenMegaphone_Cancel","取消")
    local sendW=math.max(100,T.measure(sendLabel)+28)
    local cancelW=math.max(100,T.measure(cancelLabel)+28)
    self.sendButton=button(self.width-18-sendW,buttonY,sendW,m.control,sendLabel,"SEND",true)
    self.cancelButton=button(self.sendButton.x-8-cancelW,buttonY,cancelW,m.control,cancelLabel,"CANCEL",false)
    local bodyY=m.header+14
    self.viewport,self.body,self.scrollbar=T.scrollBody(self,18,bodyY,self.width-36,buttonY-bodyY-14)
    self.hintLines=T.wrap(tr("IGUI_MewrenMegaphone_ComposeHint","消耗 1 张喇叭卡，向所有在线玩家发送消息。"),self.body.width,UIFont.Small)
    self.messageLabelY=#self.hintLines*(m.small+4)+14
    self.entryX=0;self.entryY=self.messageLabelY+m.small+8;self.entryW=self.body.width
    self.entryH=math.max(88,self.viewport.height-self.entryY-2)
    self.body:setHeight(self.entryY+self.entryH+2);self.viewport:setScrollHeight(self.body.height)
    self.entry=ISTextEntryBox:new("",8,self.entryY+7,self.entryW-16,self.entryH-14)
    self.entry:initialise();self.entry:instantiate();self.entry:setMultipleLine(true)
    self.entry:setMaxTextLength(self.limit*4+16);T.entry(self.entry);self.body:addChild(self.entry)
    self.body.prerender=function(panel)
        T.paragraph(panel,self.hintLines,0,0,T.text,UIFont.Small)
        panel:drawText(tr("IGUI_MewrenMegaphone_AdminMessageLabel","广播内容"),0,self.messageLabelY,
            T.text.r,T.text.g,T.text.b,1,UIFont.Small)
        T.inputFrame(panel,0,self.entryY,self.entryW,self.entryH,self.entry:isFocused())
    end
    self.entry:focus();self:update()
end
function Window:count()
    return MewrenMegaphone.utf8Length(MewrenMegaphone.normalizeMessage(self.entry and self.entry:getText() or ""))
end
function Window:update()
    ISPanel.update(self)
    if self.sendButton then local count=self:count();self.sendButton:setEnable(count>0 and count<=self.limit) end
end
function Window:prerender()
    T.frame(self,self.width,self.height,tr("IGUI_MewrenMegaphone_ComposeHeading","全服广播"))
    local count=self:count()
    local c=count>self.limit and T.bad or T.dim
    self:drawTextRight(tostring(count).." / "..tostring(self.limit),self.width-18,
        T.centerY(self.height-self.metrics.footer,self.metrics.footer,UIFont.Small),c.r,c.g,c.b,1,UIFont.Small)
end
function Window:onButton(button)
    if button.internal=="SEND" then
        local content=MewrenMegaphone.normalizeMessage(self.entry:getText())
        local length=MewrenMegaphone.utf8Length(content)
        if length==0 or length>self.limit then return end
        local player=getSpecificPlayer(self.index)
        if player then sendClientCommand(player,MewrenMegaphone.MODULE,"submit",{message=content}) end
    end
    self:close()
end
function Window:close()
    self:setVisible(false);self:removeFromUIManager()
    if UI.instance==self then UI.instance=nil end
end
function UI.open(index)
    index=tonumber(index) or 0
    if UI.instance then UI.instance:close() end
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    local w=math.min(600,sw-32);local h=math.min(math.max(360,T.metrics().small*6+230),sh-32)
    local win=Window:new(math.floor((sw-w)/2),math.floor((sh-h)/2),w,h,index)
    win:initialise();win:addToUIManager();win:setAlwaysOnTop(true)
    UI.instance=win
    return win
end
