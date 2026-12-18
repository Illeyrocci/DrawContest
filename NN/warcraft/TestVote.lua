function BlzGetLocale() return "ruRU" end
dofile("NN/fast/locale.lua")
-- Run the compiled Wurst functions on a Lua 5.1 host with Warcraft UI stubs.
local f=assert(io.open("_build/classifier-functions.lua","rb"))
local source=f:read("*a"):gsub("\r","")
f:close()
assert(source:find("\n\tstartModeVote()",1,true))
local functions={}
for name,body in source:gmatch("\nfunction ([%w_]+)(%(.-\nend)\n") do
    if name:find("Vote") or name:match("^vote") or name=="updateTieLabel" or name:find("photoIntro") or name:find("creativeIntro")
        or name:find("RoundIntro") or name=="maintainIntroCamera" or name=="registerIntroArtist"
        or name:find("releaseClickFocus") or name:match("^framehandle_") then
        local plain=body:gsub("__wurst_safe_[%w_]-_([A-Z])","%1"):gsub("__wurst_safe_","")
        functions[#functions+1]="function "..name..plain
    end
end
local script=table.concat(functions,"\n")
local function client(me,users,blue)
    local e=setmetatable({},{__index=_G})
    local actor,clicked
    for _,name in ipairs({"TITLES","ballot","totals","eligible","panels","options","counters","choiceMarks"}) do
        e["ModeVote_"..name]={}
    end
    for i=0,23 do e.ModeVote_ballot[i]=0 end
    for _,name in ipairs({"introArtist","introReturnX","introReturnY","introWasPaused"}) do
        e["RoundIntro_"..name]={}
    end
    e.PLAYER_SLOT_STATE_PLAYING,e.MAP_CONTROL_USER=1,2
    e.FRAMEPOINT_TOP,e.FRAMEPOINT_TOPLEFT,e.FRAMEPOINT_TOPRIGHT=1,2,3
    e.TEXT_JUSTIFY_LEFT,e.TEXT_JUSTIFY_CENTER,e.TEXT_JUSTIFY_RIGHT=4,5,6
    e.__wurst_stringConcat=function(a,b) return a..b end
    e.__wurst_callback_error=function(err) e.err=err end
    e.Player=function(i) return i end
    e.GetPlayerId=e.Player
    e.PLAYER_COLOR_BLUE=1
    e.GetPlayerColor=function(i) return i==(blue or 1) and 1 or 0 end
    e.GetPlayerName=function(i) return "Artist"..i end
    e.GetPlayerSlotState=function(i) return users[i] and 1 or 0 end
    e.GetPlayerController=function(i) return users[i]=="bot" and 0 or 2 end
    e.IsPlayerObserver=function(i) return users[i]=="observer" end
    e.GetLocalPlayer=function() return me end
    e.GetTriggerPlayer=function() return actor end
    e.BlzGetTriggerFrame=function() return clicked end
    local function noop() end
    e.photoStop=function() e.photoReady=nil end
    e.photoStart=function(fn) e.photoReady=assert(fn) end
    e.creativeStart=function(fn) e.creativeReady=assert(fn) end
    e.creativeBeginDrawing=function() assert(e.creativeReady and not e.RoundIntro_roundIntroActive) e.drawing=true end
    e.photoBeginScoring=function() assert(e.photoReady and not e.RoundIntro_roundIntroActive) e.scoring=true end
    e.positionStandings=function() assert(e.scoring) end
    e.prepareRace=function() assert(not e.racePrepared) e.racePrepared=true end
    e.startRace=function() assert(not e.raceStarted and e.racePrepared and not e.RoundIntro_roundIntroActive) e.raceStarted=true end
    e.CAMERA_FIELD_TARGET_DISTANCE=1
    e.cameraX,e.cameraY,e.zoom=123,456,2800
    e.control,e.interface,e.occlusion=true,true,true
    e.GetCameraTargetPositionX=function() return e.cameraX end
    e.GetCameraTargetPositionY=function() return e.cameraY end
    e.GetCameraField=function() return e.zoom end
    e.SetCameraPosition=function(x,y) e.cameraX,e.cameraY=x,y end
    e.SetCameraField=function(_,v,d) assert(d==0) e.zoom=v end
    e.EnableUserControl=function(v) e.control=v end
    e.ShowInterface=function(v,d) assert(d==0) e.interface=v end
    e.EnableOcclusion=function(v) e.occlusion=v end
    e.closeColorPalette=noop
    e.clearClassification=noop
    e.IsUnitPaused=function(u) return u.paused end
    e.IssueImmediateOrder=function(u,order) assert(order=="stop") u.stopped=true return true end
    e.PauseUnit=function(u,v) u.paused=v end
    e.ClearSelection=function() e.selected=nil end
    e.SelectUnit=function(u,v) assert(v) e.selected=u end
    e.CreateTrigger=function() return {} end
    e.TriggerAddAction=function(t,fn)
        local previous=t.action
        t.action=function()
            if previous then previous() end
            fn()
        end
    end
    e.TriggerRegisterPlayerEvent=noop
    e.BlzTriggerRegisterFrameEvent=function(t,b) b.trigger=t end
    e.DestroyTrigger=function(t) t.destroyed=true end
    e.CreateTimer=e.CreateTrigger
    e.TimerStart=function(t,d,periodic,fn)
        assert((d==1 and periodic) or (d==5 and not periodic))
        t.fn,t.duration,t.periodic=fn,d,periodic
    end
    e.PauseTimer=noop
    e.DestroyTimer=e.DestroyTrigger
    e.BlzCreateFrame=function(template) assert(template=="EscMenuBackdrop") return {visible=true,scale=1} end
    e.BlzCreateFrameByType=function(kind,key,parent,style)
        local frame={kind=kind,parent=parent,style=style,visible=true,enabled=true,scale=1}
        e[key]=frame
        return frame
    end
    e.BlzFrameSetSize=function(t,w,h) t.w,t.h=w*t.scale,h*t.scale end
    e.BlzFrameSetAbsPoint=function(t,_,x,y) t.x,t.y=x,y end
    e.BlzFrameSetPoint=function(t,_,p,anchor,x,y)
        assert(t.parent==p)
        t.y=-y*t.scale
        t.x=x*t.scale
        if anchor==1 then t.x=t.x+(p.w-t.w)*0.5 end
        if anchor==3 then t.x=t.x+p.w-t.w end
        assert(t.x>=0 and t.y>=0 and t.x+t.w<=p.w and t.y+t.h<=p.h)
    end
    e.BlzFrameSetScale=function(t,s) t.scale=s end
    e.BlzFrameSetEnable=function(t,b) t.enabled=b end
    e.BlzFrameGetEnable=function(t) return t.enabled end
    e.BlzFrameSetFocus=function(t,b)
        assert(actor==me and t==clicked and not b)
        t.focused=b
    end
    e.BlzFrameSetText=function(t,s) t.text=s end
    e.BlzFrameSetVisible=function(t,v) t.visible=v end
    e.BlzFrameSetTextAlignment=noop
    e.BlzFrameSetTexture=noop
    e.BlzFrameSetVertexColor=noop
    e.BlzConvertColor=noop
    setfenv(assert(loadstring(script)),e)()
    e.init_ModeVote()
    e.init_RoundIntro()
    for i=0,7 do
        if users[i] and users[i]~="observer" then
            e.registerIntroArtist(i,{paused=i==7},i*100,1000+i)
        end
    end
    e.startModeVote()
    assert(e.ModeVote_remaining==20 and e.ModeVote_countdown.text:find("20 "))
    local modes={"Повтори","Классика","Гонка"}
    local leads={
        "Максимально точно срисуй картину с образца.",
        "Нарисуй самую красивую картину на выбранную тему.",
        "Нарисуй объект, обозначенный в задании, раньше других."
    }
    for i=1,3 do
        local b=e.ModeVote_options[i]
        assert(b.text==modes[i])
        local copy=e["DrawContestVote"..i.."Info"].text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|n"," ")
        assert(copy:find(leads[i],1,true)==1,copy)
        local p=e.ModeVote_panels[i]
        assert(b.style=="ScriptDialogButton" and b.parent==p and not e.ModeVote_choiceMarks[i].visible)
        assert(e["DrawContestVote"..i.."Info"].y>b.y+b.h)
        assert(p.x-p.w/2>=0 and p.x+p.w/2<=0.8 and p.y<=0.6 and p.y-p.h>0)
        if i>1 then assert(p.x-e.ModeVote_panels[i-1].x>p.w) end
    end
    e.click=function(p,mode)
        actor,clicked=p,e.ModeVote_options[mode]
        clicked.focused=p==me
        clicked.trigger.action()
        assert(not e.err,e.err)
        assert(not clicked.focused and clicked.enabled)
    end
    e.leave=function(p)
        actor=p
        e.ModeVote_voteLeaves.action()
        assert(not e.err,e.err)
    end
    e.finish=function(winner)
        for i=1,20 do
            assert(e.ModeVote_remaining==21-i and e.ModeVote_voteHeader.visible)
            e.ModeVote_voteTimer.fn()
            assert(not e.err,e.err)
        end
        assert(e.ModeVote_votedMode==winner and not e.ModeVote_voteHeader.visible)
        assert(not e.raceStarted and (e.racePrepared==true)==(winner==3))
        assert(e.ModeVote_voteTimer.destroyed and e.ModeVote_voteClicks.destroyed)
        for i=1,3 do assert(not e.ModeVote_panels[i].visible) end
        e.click(me,1)
        assert(e.ModeVote_votedMode==winner)
        assert((e.photoReady~=nil)==(winner==1))
        if winner~=3 then assert(not e.RoundIntro_roundIntroActive) end
        assert((e.creativeReady~=nil)==(winner==2))
        if winner==2 then e.creativeReady() end
        if winner==1 then e.photoReady() end
        assert(e.RoundIntro_roundIntroActive and not e.control and not e.interface and not e.occlusion)
        assert(e.cameraX==0 and e.cameraY==0 and e.zoom==4000)
        for i,u in pairs(e.RoundIntro_introArtist) do assert(u.paused and (i==7 or u.stopped)) end
        local intro=e.RoundIntro_introTimer
        assert(intro.duration==5 and not intro.periodic and not intro.destroyed)
        e.startRoundIntro(winner) -- a repeat cannot skip or restart the timer
        assert(e.RoundIntro_introTimer==intro)
        e.cameraX,e.cameraY,e.zoom=100,200,2200
        e.maintainIntroCamera()
        assert(e.cameraX==0 and e.cameraY==0 and e.zoom==4000 and not e.control)
        intro.fn()
        assert((e.scoring==true)==(winner==1))
        assert((e.drawing==true)==(winner==2))
        assert(intro.destroyed and not e.RoundIntro_roundIntroActive and e.control and e.interface and e.occlusion)
        assert((e.raceStarted==true)==(winner==3) and e.zoom==2800)
        if e.RoundIntro_introArtist[me] then
            assert(e.cameraX==me*100 and e.cameraY==1000+me and e.selected==e.RoundIntro_introArtist[me])
        else
            assert(e.cameraX==123 and e.cameraY==456)
        end
        for i,u in pairs(e.RoundIntro_introArtist) do assert(u.paused==(i==7)) end
    end
    return e
end
local users={[0]=true,true,true,true,true,true,true,true}
for me=0,7 do
    local c=client(me,users,5)
    for i=0,7 do
        c.click(i,3)
        c.click(i,3)
        c.click(i,i<4 and 1 or 2)
    end
    assert(c.ModeVote_totals[1]==4 and c.ModeVote_totals[2]==4 and c.ModeVote_totals[3]==0)
    assert(c.ModeVote_tieLabel.text:find("Artist5"))
    for i=1,3 do assert(c.ModeVote_choiceMarks[i].visible==(i==(me<4 and 1 or 2))) end
    c.finish(2)
end
local a=client(2,{[0]="bot",[1]="observer",[2]=true,[5]=true,[6]=true})
a.click(0,1) a.click(1,1) a.click(2,3) a.click(5,1) a.click(6,2)
assert(a.ModeVote_totals[1]==1)
assert(a.ModeVote_decidingSlot==-1)
a.finish(1)
local b=client(0,users)
b.click(0,1) b.click(1,3) b.click(2,3)
b.finish(3)
local c=client(3,users)
c.click(0,2) c.click(1,3) c.leave(0)
assert(c.ModeVote_totals[2]==0 and c.ModeVote_decidingSlot==1)
c.finish(3)
client(0,users).finish(1)
local d=client(0,users)
d.click(0,3) d.click(2,2)
d.finish(2)
local left=client(0,users)
left.click(0,3) left.click(1,3) left.click(2,2) left.leave(1)
assert(left.ModeVote_decidingSlot==-1 and not left.ModeVote_tieLabel.text:find("Artist"))
left.finish(2)
-- Host chose the trailing mode in a 2:2:1 tie.
local outsider=client(0,users)
outsider.click(0,1) outsider.click(1,3) outsider.click(2,2) outsider.click(3,1) outsider.click(4,2)
outsider.finish(3)
-- A tie for second never overrides the outright winner.
local majority=client(0,users)
majority.click(0,1) majority.click(1,2) majority.click(2,3) majority.click(3,3)
majority.finish(3)
local again=client(0,users)
again.click(0,3)
again.finish(3)
local header,button=again.ModeVote_voteHeader,again.ModeVote_options[3]
again.raceStarted,again.racePrepared=nil,nil
again.restartModeVote()
assert(again.ModeVote_voteHeader==header and again.ModeVote_options[3]==button)
assert(again.ModeVote_votedMode==0 and again.ModeVote_remaining==20 and header.visible)
for i=0,7 do assert(again.ModeVote_ballot[i]==0) end
again.click(0,3)
again.finish(3)
return "Opening vote and five-second cinematic passed: UI, input lock, frozen artists, center camera, restoration, race activation, ties and departures."
