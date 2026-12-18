function BlzGetLocale() return "ruRU" end
dofile("NN/fast/locale.lua")
-- Execute the compiled synchronized restart-vote and board-reset functions.
local f=assert(io.open("_build/classifier-functions.lua","rb"))
local source=f:read("*a"):gsub("\r","")
f:close()
local include={liveVoter=true,clearRestartVotes=true,restartVoteCount=true,
    restartVoteThreshold=true,announceRestart=true,resetRoundBoards=true,
    finishWinnerRound=true,checkRestartVotes=true,castRestartVote=true,onRestartVoterLeave=true,
    registerRestartVotes=true,onChat=true}
local functions={}
for name,body in source:gmatch("\nfunction ([%w_]+)(%(.-\nend)\n") do
    if include[name] then
        local plain=body:gsub("__wurst_safe_[%w_]-_([A-Z])","%1"):gsub("__wurst_safe_","")
        functions[#functions+1]="function "..name..plain
        include[name]=nil
    end
end
assert(not next(include))
local script=table.concat(functions,"\n")

local function client(me,users)
    local e=setmetatable({},{__index=_G})
    local actor,chat
    e.Start_PLAYERS,e.Start_TILE,e.Start_BRUSH_MIN,e.Start_SPEED_START=8,96,1,1000
    e.Start_PAINT_TOGGLE,e.Start_BRUSH_DOWN,e.Start_BRUSH_UP=1,2,3
    e.PLAYER_SLOT_STATE_PLAYING,e.MAP_CONTROL_USER=1,2
    e.ModeVote_votedMode,e.DrawingRace_raceActive,e.RoundIntro_roundIntroActive=3,true,false
    for _,name in ipairs({"wordVotes","gameVotes","gameLeft","playerArtist","boardOn","showInfo"}) do
        e["Start_"..name]={}
    end
    for _,name in ipairs({"ink_red","ink_green","ink_blue","painting","brushRadius","speed"}) do
        e["Painter_"..name.."_storage"]={}
    end
    for slot=0,7 do
        if users[slot] and users[slot]~="observer" then
            e.Start_boardOn[slot]=true
            e.Start_playerArtist[slot]={slot=slot,levels={}}
            e.Painter_ink_red_storage[slot]=123
            e.Painter_ink_green_storage[slot]=50
            e.Painter_ink_blue_storage[slot]=50
            e.Painter_painting_storage[slot]=false
            e.Painter_brushRadius_storage[slot]=4
            e.Painter_speed_storage[slot]=1500
        end
    end
    e.Player=function(i) return i end
    e.GetPlayerId=e.Player
    e.GetLocalPlayer=function() return me end
    e.GetTriggerPlayer=function() return actor end
    e.GetEventPlayerChatString=function() return chat end
    e.GetPlayerSlotState=function(i) return users[i] and 1 or 0 end
    e.GetPlayerController=function(i) return users[i]=="bot" and 0 or 2 end
    e.IsPlayerObserver=function(i) return users[i]=="observer" end
    e.__wurst_intDiv=function(a,b) return math.floor(a/b) end
    e.__wurst_stringConcat=function(a,b) return (a or "")..(b or "") end
    e.player_getName=function(i) return "Artist"..i end
    e.player_print=function() end
    e.DisplayTimedTextToPlayer=function() end
    e.closeColorPalette=function() end
    e.cleared={}
    e.clearField=function(p) e.cleared[p]=(e.cleared[p] or 0)+1 end
    e.boardCenter=function(p) return p*100,1000+p end
    e.IssueImmediateOrder=function(u,s) assert(s=="stop") u.stopped=true end
    e.SetUnitX=function(u,x) u.x=x end
    e.SetUnitY=function(u,y) u.y=y end
    e.HashMap_HashMap_get=function(_,u) return u.slot end
    e.__wurst_objectToIndex=function(u) return u end
    e.Painter_setTipColor=function(p,r,g,b) assert(r==255 and g==255 and b==255) end
    e.applyMotion=function(u,v) u.speed=v end
    e.SetUnitAbilityLevel=function(u,id,v) u.levels[id]=v end
    e.SetCameraPosition=function(x,y) e.cameraX,e.cameraY=x,y end
    e.ClearSelection=function() e.selected=nil end
    e.SelectUnit=function(u,v) assert(v) e.selected=u end
    e.wordRestarts,e.gameRestarts,e.stops=0,0,0
    e.raceWinner=function() return e.winner or -1 end
    e.startWinnerIntro=function(slot,callback) e.winnerShown=slot e.winnerCallback=callback e.RoundIntro_roundIntroActive=true end
    e.photoStop=function() e.photoStopped=true end
    e.creativeStop=function() e.creativeStopped=true end
    e.stopRace=function() e.DrawingRace_raceActive=false e.stops=e.stops+1 end
    e.startRoundIntro=function(mode)
        assert(mode==3 and not e.DrawingRace_raceActive)
        e.RoundIntro_roundIntroActive=true
        e.wordRestarts=e.wordRestarts+1
    end
    e.restartModeVote=function()
        assert(not e.DrawingRace_raceActive)
        e.ModeVote_votedMode=0
        e.gameRestarts=e.gameRestarts+1
    end
    setfenv(assert(loadstring(script)),e)()
    e.__wurst_callback_finishWinnerRound=e.finishWinnerRound
    e.string_startsWith=function(s,prefix) return s:sub(1,#prefix)==prefix end
    e.send=function(p,s) actor,chat=p,s e.onChat() end
    e.leave=function(p) actor=p e.onRestartVoterLeave() users[p]=nil end
    e.finishIntro=function() e.RoundIntro_roundIntroActive=false e.DrawingRace_raceActive=true end
    return e
end

for me=0,7 do
    local c=client(me,{[0]=true,true,true,true,true,true,true,true})
    assert(c.restartVoteThreshold()==4)
    c.send(0,"-word") c.send(0,"-word") c.send(1,"-word") c.send(2,"-word")
    assert(c.restartVoteCount(false)==3 and c.wordRestarts==0)
    c.send(3,"-word")
    assert(c.wordRestarts==1 and c.stops==1 and c.RoundIntro_roundIntroActive)
    for p=0,7 do
        local u=c.Start_playerArtist[p]
        assert(c.cleared[p]==1 and not c.Start_wordVotes[p] and not c.Start_gameVotes[p])
        assert(u.stopped and u.x==p*100-48 and u.y==1000+p-48)
        assert(c.Painter_ink_red_storage[p]==255 and c.Painter_ink_green_storage[p]==255 and c.Painter_ink_blue_storage[p]==255)
        assert(c.Painter_brushRadius_storage[p]==4)
    end
    c.send(4,"-game") -- ignored during the mandatory intro
    assert(c.restartVoteCount(true)==0)
    c.finishIntro()
    for p=0,3 do c.send(p,"-game") end
    assert(c.gameRestarts==1 and c.stops==2 and c.ModeVote_votedMode==0 and c.photoStopped and c.creativeStopped)
    for p=0,7 do
        local u=c.Start_playerArtist[p]
        assert(c.cleared[p]==2 and c.Start_showInfo[p])
        assert(c.Painter_painting_storage[p] and c.Painter_brushRadius_storage[p]==1 and c.Painter_speed_storage[p]==1000)
        assert(u.levels[1]==1 and u.levels[2]==1 and u.levels[3]==1)
    end
    assert(c.selected==c.Start_playerArtist[me] and c.cameraX==me*100)
    c.send(0,"-game")
    assert(c.gameRestarts==1)
end

local odd=client(0,{[0]=true,true,true,true,true,"bot","observer"})
assert(odd.restartVoteThreshold()==3)
odd.send(5,"-word") odd.send(6,"-word")
odd.send(0,"-word") odd.send(1,"-word")
assert(odd.wordRestarts==0 and odd.restartVoteCount(false)==2)
odd.leave(4)
assert(odd.wordRestarts==1 and odd.restartVoteThreshold()==2)

local single=client(0,{[0]=true})
single.send(0,"-word")
assert(single.wordRestarts==1 and single.restartVoteThreshold()==1)
single.finishIntro()
single.send(0,"-game")
assert(single.gameRestarts==1)

local result = "Restart commands passed: independent unique votes, ceil-half thresholds, departures, blocked intro, new word, full restart and board/brush reset."

local w=client(0,{[0]=true,[1]=true})
w.winner=1
w.send(0,"-game")
assert(w.winnerShown==1 and w.gameRestarts==0 and w.stops==0 and not w.cleared[1])
w.winnerCallback()
assert(w.gameRestarts==1 and w.stops==1 and w.cleared[1]==1)

return result
