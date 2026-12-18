function BlzGetLocale() return ({"enUS","koKR","plPL","ruRU","esMX","frFR","itIT","deDE"})[clientId+1] end
-- Lua 5.1 hosts lack unpacking of binary floats and cannot yield across xpcall.
local nativeUnpack=unpack
function string.unpack(fmt,x,i)
    assert(fmt=="<"..("f"):rep(32))
    local numbers={}
    for j=1,32 do
        local d,c,b,a=x:byte(i,i+3)
        i=i+4
        local e=(a%128)*2+math.floor(b/128)
        local m=(b%128)*65536+c*256+d
        if e~=0 then m=m+8388608 else e=1 end
        numbers[j]=math.ldexp(a>=128 and -m or m,e-150)
    end
    return nativeUnpack(numbers)
end
local ticks,timers,results,sender,message=0,{},{},0,""
local sync,receiver,tags,outgoing=nil,nil,{},{}
function GetLocalPlayer() return clientId end
function CreateTrigger() return {} end
function TriggerAddAction(t,fn)
    local previous=t.fn
    t.fn=function()
        if previous then previous() end
        fn()
    end
end
function BlzTriggerRegisterPlayerSyncEvent(t,p,key,server)
    receiver=t
    assert(not server and key=="opCNN")
    t[p]=true
end
function BlzSendSyncData(key,data)
    assert(key=="opCNN" and receiver[clientId])
    outgoing[#outgoing+1]=data
    return true
end
function BlzGetTriggerSyncData() return sync end
function CreateTextTag()
    local t={}
    tags[#tags+1]=t
    return t
end
function SetTextTagPermanent(t,v) t.permanent=v end
function SetTextTagVisibility(t,v) t.visible=v end
function SetTextTagColor(t,r,g,b,a) assert(a>0) end
function SetTextTagText(t,s,h) t.text,t.height=s,h assert(h>0) end
function SetTextTagPos(t,x,y,z) t.x,t.y=x,y end
local instructionImages={}
function CreateImage(path,w,h,_,x,y,z,ox,oy,oz,layer)
    local image={path=path,w=w,h=h,x=x,y=y,z=z,ox=ox,oy=oy,oz=oz,layer=layer}
    instructionImages[#instructionImages+1]=image
    return image
end
function SetImageConstantHeight(image,value,height) image.constantHeight=value end
function SetImageRenderAlways(image,value) image.visible=value end
function CreateTimer()
    local t={}
    timers[#timers+1]=t
    return t
end
function TimerStart(t,d,periodic,fn)
    t.start=ticks
    assert(not t.destroyed)
    if periodic then assert(d==0.004) t.fn=fn
    else t.expire=ticks+d/0.004 t.fn=fn end
end
function PauseTimer(t) t.fn=nil end
function DestroyTimer(t) t.destroyed=true end
function TimerGetElapsed(t) return (ticks-t.start)*0.004 end
function DisplayTimedTextToPlayer(p,_,_,_,s) results[p]=s end
function GetPlayerId(p) return p end
function GetTriggerPlayer() return sender end
function GetEventPlayerChatString() return message end
function SubString(s,a,b) return s:sub(a+1,b) end
function player_print() end
StringCase,StringLength=string.lower,string.len
S2I=tonumber
CAMERA_FIELD_TARGET_DISTANCE,CAMERA_FIELD_FARZ=1,2
local camera={}
local zoomTransition
function GetCameraField(field) return camera[field] end
function SetCameraField(field,value,duration)
    if field==CAMERA_FIELD_TARGET_DISTANCE then
        assert(duration>=0)
        if duration>0 then
            assert(not zoomTransition,"Zoom transition restarted")
            zoomTransition={target=value,duration=duration}
            return
        end
        zoomTransition=nil
    end
    camera[field]=value
end
function SetCameraFieldForPlayer(p,field,value,duration)
    if p==clientId then SetCameraField(field,value,duration) end
end
__wurst_safe_GetPlayerId,__wurst_safe_DisplayTimedTextToPlayer=GetPlayerId,DisplayTimedTextToPlayer
__wurst_objectClass,__wurst_objectFree,__wurst_objectMax,__wurst_objectFreeCount={},{},0,0
PixelGrid={}
PixelGrid_bg_storage,PixelGrid_canvas_storage,PixelGrid_queue_storage={},{},{}
PixelGrid_rgb_storage,PixelGrid_tail_storage,PixelGrid_votes_storage={},{},{}
Start_TILES,Start_CELLS,Start_PLAYERS=60,3600,8
Start_tileColors,Start_boardOn={},{[0]=true,[1]=true}
PixelGrid_category_storage,PixelGrid_colorId_storage={},{}
DrawingRace_place,DrawingRace_finishOrder,DrawingRace_names,DrawingRace_lastCategory={},{},{},{}
DrawingRace_entered,DrawingRace_departed={},{}
for i=0,7 do DrawingRace_place[i]=0 end
local board,check,leave,clicked
Start_tileWhite={}
local imageColors={}
function SetImageColor(id,r,g,b,a)
    assert(a==255 and id~=nil)
    imageColors[id]=r*65536+g*256+b
end
Start_fillQueue,Start_boardOrigin_x,Start_boardOrigin_y={},{},{}
Painter_painting_storage, Painter_self_storage={},{}
Painter_brushRadius_storage={}
Painter_ink_red_storage, Painter_ink_green_storage, Painter_ink_blue_storage={},{},{}
local caster={}
local spellCaster
function GetSpellAbilityUnit() return spellCaster end
function __wurst_objectToIndex(u) return u end
function HashMap_HashMap_get(_,u) return u==caster and 1 or nil end
function SetUnitAbilityLevel(u,id,level)
    assert(u==caster)
    if id==Start_PAINT_TOGGLE then u.level=level
    else
        assert(id==Start_BRUSH_DOWN or id==Start_BRUSH_UP)
        u.brushLevels=u.brushLevels or {}
        u.brushLevels[id]=level
    end
end
function unit_getPos(u) return u.x,u.y end
function unit_getOwner(u) return u.owner end
function info() end
function vec2_op_minus(ax,ay,bx,by) return ax-bx,ay-by end
function real_toInt(x) return math.floor(x) end
function __wurst_stringConcat(a,b) return a..b end
function GetRandomInt(a,b) assert(a==1 and (b==741 or b==740)) return math.min(heartIndex,b) end
function DestroyTrigger(t) t.destroyed=true end
function DestroyMultiboard(b) b.destroyed=true end
PLAYER_SLOT_STATE_PLAYING, MAP_CONTROL_USER=1,2
function Player(p) return p end
function GetPlayerSlotState() return 1 end
function GetPlayerController() return 2 end
function GetPlayerName(p) return "Artist"..p end
function IsPlayerObserver() return false end
function TriggerRegisterPlayerEvent(t) leave=t end
function BlzCreateFrameByType(kind,key)
    assert(kind=="GLUETEXTBUTTON")
    assert(key=="RaceCheck")
    check={}
    return check
end
function BlzFrameSetSize(f,w,h) f.w,f.h=w,h end
FRAMEPOINT_TOPLEFT,FRAMEPOINT_TOPRIGHT=1,2
function BlzFrameSetAbsPoint(f,anchor,x,y) f.anchor,f.x,f.y=anchor,x,y end
function BlzFrameSetVisible(f,v) f.visible=v end
function BlzFrameSetEnable(f,v) f.enabled=v end
function BlzFrameGetEnable(f) return f.enabled end
function BlzGetTriggerFrame() return clicked end
function BlzFrameSetFocus(f,v)
    assert(sender==clientId and f==clicked and not v)
    f.focused=v
end
function BlzFrameSetText(f,v) f.text=v end
function BlzTriggerRegisterFrameEvent(t,f) f.click=t end
function BlzGetFrameByName(key) assert(key=="Multiboard") return board end
function BlzFrameClearAllPoints() end
function CreateMultiboard() board={held=0} return board end
function MultiboardSetColumnCount(b,n) b.cols=n end
function MultiboardSetRowCount(b,n) b.rows=n end
function MultiboardSetTitleText(b,title) b.title=title end
function MultiboardSetItemsStyle(b,text,icons) assert(text and not icons) end
function MultiboardDisplay(b,v) b.visible=v end
function MultiboardMinimize(b,v) b.minimized=v end
function MultiboardGetItem(b,r,c)
    assert(r>=0 and r<b.rows and c>=0 and c<b.cols)
    b[r]=b[r] or {}
    b[r][c]=b[r][c] or {}
    b.held=b.held+1
    return b[r][c]
end
function MultiboardSetItemWidth(cell,w) cell.w=w end
function MultiboardSetItemValue(cell,v) cell.text=v end
function MultiboardReleaseItem(cell) board.held=board.held-1 end

