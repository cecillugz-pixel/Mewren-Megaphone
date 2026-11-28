-- Charcoal and brass tokens from the Winter Home Survivor Market.
-- Controls use actual game font metrics; only the functional body scrolls.
require "ISUI/ISPanel"
require "ISUI/ISButton"
MewrenMegaphoneTheme = MewrenMegaphoneTheme or {}
local T = MewrenMegaphoneTheme
local function color(hex, alpha)
    return { r=tonumber(hex:sub(1,2),16)/255, g=tonumber(hex:sub(3,4),16)/255,
        b=tonumber(hex:sub(5,6),16)/255, a=alpha or 1 }
end
T.bg=color("252B2C"); T.title=color("252B2C")
T.panel=color("343B3C"); T.alt=color("3B4243")
T.panel2=color("252B2C"); T.select=color("494B45")
T.border=color("586568",.85); T.borderSoft=color("586568",.65)
T.accent=color("BEA578"); T.accentSoft=color("BEA578",.55)
T.hi=color("D8D9D2"); T.text=color("ADB3AE"); T.dim=color("89928C")
T.good=color("A9BFAE"); T.bad=color("C18A7D"); T.shadow=color("171A1A",.23)
function T.fontHeight(font)
    return math.max(1,getTextManager():getFontHeight(font or UIFont.Small))
end
function T.measure(value,font)
    return getTextManager():MeasureStringX(font or UIFont.Small,tostring(value or ""))
end
function T.centerY(y,h,font) return math.floor(y+(h-T.fontHeight(font))/2) end
function T.metrics()
    local s,m=T.fontHeight(UIFont.Small),T.fontHeight(UIFont.Medium)
    return { small=s, medium=m, control=math.max(32,s+14),
        header=math.max(48,m+24), footer=math.max(36,s+18) }
end
function T.fit(value,width,font)
    value=tostring(value or "")
    if T.measure(value,font)<=width then return value end
    local result=""
    for char in value:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if T.measure(result..char.."…",font)>width then break end
        result=result..char
    end
    return result.."…"
end
function T.wrap(value,width,font)
    local lines,line={},""
    for char in tostring(value or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if char=="\n" then lines[#lines+1]=line;line=""
        else
            if line~="" and T.measure(line..char,font)>width then
                lines[#lines+1]=line;line=""
            end
            line=line..char
        end
    end
    lines[#lines+1]=line
    return lines
end
function T.paragraph(panel,lines,x,y,c,font)
    local pitch=T.fontHeight(font)+4
    for i,line in ipairs(lines) do
        panel:drawText(line,x,y+(i-1)*pitch,c.r,c.g,c.b,1,font)
    end
end
function T.paintRect(panel,x,y,w,h,c,alpha)
    panel:drawRect(x,y,w,h,alpha or c.a,c.r,c.g,c.b)
end
T.line=T.paintRect
function T.stroke(panel,x,y,w,h,c,alpha)
    panel:drawRectBorder(x,y,w,h,alpha or c.a,c.r,c.g,c.b)
end
function T.frame(panel,w,h,title)
    local m=T.metrics()
    T.paintRect(panel,0,0,w,h,T.bg)
    T.line(panel,1,m.header,w-2,1,T.borderSoft)
    T.stroke(panel,0,0,w,h,T.border)
    T.line(panel,18,h-m.footer,w-36,1,T.borderSoft)
    panel:drawText(T.fit(title,w-82,UIFont.Medium),18,
        T.centerY(0,m.header,UIFont.Medium),T.hi.r,T.hi.g,T.hi.b,1,UIFont.Medium)
end
function T.panelFrame(panel,x,y,w,h)
    T.paintRect(panel,x,y,w,h,T.panel)
    T.stroke(panel,x,y,w,h,T.borderSoft,.45)
end
function T.innerFrame(panel,x,y,w,h) T.paintRect(panel,x,y,w,h,T.panel2) end
function T.inputFrame(panel,x,y,w,h,focus)
    T.paintRect(panel,x,y,w,h,T.panel2)
    T.stroke(panel,x,y,w,h,focus and T.accent or T.borderSoft,focus and .9 or .6)
end
function T.button(button,emphasize)
    button.emphasize=emphasize==true
    button.textColor=emphasize and T.accent or T.hi
    -- Styling must never reset the native enabled/disabled state.
end
function T.entry(entry)
    if entry.setHasFrame then entry:setHasFrame(false) else entry.hasFrame=false end
    entry.backgroundColor={r=0,g=0,b=0,a=0};entry.borderColor={r=0,g=0,b=0,a=0}
    entry.textColor=T.hi
end
local Button=ISButton:derive("MewrenMegaphoneButton")
T.Button=Button
function Button:prerender()
    local disabled=self.enable==false
    local hover=not disabled and self:isMouseOver()
    local fill=self.emphasize and T.select or T.panel2
    if hover then fill=T.alt end
    local a=disabled and .45 or 1
    T.paintRect(self,0,0,self.width,self.height,fill,a)
    T.stroke(self,0,0,self.width,self.height,
        self.emphasize and T.accent or T.borderSoft,a*.75)
    if self.updateTooltip then self:updateTooltip() end
end
function Button:render()
    local font=self.font or UIFont.Small
    local c=self.textColor or T.hi
    self:drawTextCentre(T.fit(self.title,self.width-(self.title=="×" and 8 or 20),font),self.width/2,
        T.centerY(0,self.height,font),c.r,c.g,c.b,self.enable==false and .42 or 1,font)
end
-- A compact self-contained scroll bar; no dependency on the market mod.
local Scroll=ISPanel:derive("MewrenMegaphoneScrollBar")
function Scroll:new(host)
    local o=ISPanel.new(self,host.width-10,0,10,host.height)
    o.host=host;o.background=false;o.scrolling=false;o.thumbHeight=0
    return o
end
function Scroll:geometry()
    local content,view=self.host:getScrollHeight(),self.host.height
    self.overflow=math.max(0,content-view)
    self.thumbHeight=self.overflow>0 and math.min(view,math.max(24,view*view/content)) or 0
    self.travel=math.max(1,view-self.thumbHeight)
    self.thumbY=self.overflow>0 and -self.host:getYScroll()/self.overflow*self.travel or 0
end
function Scroll:setOffset(offset)
    self.host:setYScroll(-math.max(0,math.min(self.overflow,offset)))
end
function Scroll:prerender()
    self:geometry()
    if self.thumbHeight<=0 then return end
    T.line(self,4,0,2,self.height,T.panel2)
    T.line(self,2,self.thumbY,5,self.thumbHeight,
        (self.scrolling or self:isMouseOver()) and T.accent or T.dim)
end
function Scroll:onMouseDown(x,y)
    self:geometry()
    if self.overflow<=0 then return false end
    if y>=self.thumbY and y<=self.thumbY+self.thumbHeight then
        self.scrolling=true;self.dragY=y;self.dragOffset=-self.host:getYScroll()
        self:setCapture(true)
    else self:setOffset((y-self.thumbHeight/2)/self.travel*self.overflow) end
    return true
end
function Scroll:onMouseMove(dx,dy)
    if self.scrolling then
        self:setOffset(self.dragOffset+(self:getMouseY()-self.dragY)/self.travel*self.overflow)
    end
end
Scroll.onMouseMoveOutside=Scroll.onMouseMove
function Scroll:onMouseUp(x,y) self.scrolling=false;self:setCapture(false);return true end
Scroll.onMouseUpOutside=Scroll.onMouseUp
function T.scrollBody(owner,x,y,w,h)
    local view=ISPanel:new(x,y,w,h);view:initialise();view:instantiate()
    view.background=false;view:setScrollChildren(true);owner:addChild(view)
    local body=ISPanel:new(0,0,w-14,h);body:initialise();body:instantiate()
    body.background=false;view:addChild(body)
    view.prerender=function(panel) panel:setStencilRect(0,0,panel.width,panel.height) end
    view.render=function(panel) panel:clearStencilRect() end
    view.onMouseWheel=function(panel,delta)
        local limit=math.max(0,body.height-panel.height)
        panel:setYScroll(math.max(-limit,math.min(0,panel:getYScroll()-delta*40)))
        return limit>0
    end
    body.onMouseWheel=function(_,delta) return view:onMouseWheel(delta) end
    -- Keep the bar outside the scrolling viewport so it never moves or clips.
    local bar=Scroll:new(view);bar.x=x+w-10;bar.y=y
    bar:initialise();bar:instantiate();owner:addChild(bar)
    return view,body,bar
end
