-- Exercise the packaged Lua with the compiled Wurst camera and movement code.
local chunk=assert(loadfile("_build/fast-client.lua"))
local function run(me)
    local e=setmetatable({clientId=me},{__index=_G})
    local c=setfenv(chunk,e)()
    local users={[0]=true,[1]=true,[3]=true}
    local frames,sync={},{}
    local clock,cinema,packet,leave,edit,control,x,y
    local resets,restarts=0,0
    local function noop() end
    e.init_RoundIntro()
    e.RoundIntro_introArtist,e.RoundIntro_introReturnX,e.RoundIntro_introReturnY={},{},{}
    e.GetCameraTargetPositionX,e.GetCameraTargetPositionY=function() return 1 end,function() return 2 end
    e.SetCameraPosition=function(a,b) x,y=a,b end
    e.EnableUserControl=function(v) control=v end
    e.EnableOcclusion,e.ShowInterface=noop,noop
    e.BlzFrameSetScale,e.BlzFrameSetTextAlignment=noop,noop
    e.BlzFrameSetTexture,e.BlzFrameSetVertexColor,e.BlzConvertColor=noop,noop,noop
    e.__wurst_callback_error=function(message) error(message) end
    e.TriggerRegisterPlayerEvent=function(t) leave=t end
    e.GetPlayerSlotState=function(i) return users[i] and 1 or 0 end
    e.Start_playerArtist,e.Start_gameLeft={},{}
    for i=0,7 do e.Start_playerArtist[i]={} end
    e.closeColorPalette=noop
    e.IssueImmediateOrder=function(_,s) assert(s=="stop") end
    e.SetUnitX=function(u,v) u.x=v end
    e.SetUnitY=function(u,v) u.y=v end
    e.BlzGetOriginFrame=noop
    e.BlzCreateFrame=function(name)
        local f={}
        if name=="DrawContestPhotoEdit" then edit=f end
        return f
    end
    e.BlzCreateFrameByType=function(_,name,parent)
        assert(not frames[name])
        local f={parent=parent}
        frames[name]=f
        return f
    end
    e.BlzFrameSetTextSizeLimit=function(f,n) f.limit=n end
    e.BlzFrameGetText=function(f) return f.text end
    e.BlzFrameSetFocus=function(f,v) f.focus=v end
    e.BlzTriggerRegisterPlayerSyncEvent=function(t,_,key) sync[key]=t end
    e.BlzGetTriggerSyncData=function() return packet end
    local function deliver(i,key,data)
        c.send(i,"")
        packet=data
        sync[key].fn()
    end
    e.BlzSendSyncData=function(key,data)
        assert(#data<=255)
        deliver(me,key,data)
        return true
    end
    e.TimerStart=function(t,d,periodic,fn)
        t.fn=fn
        if periodic then assert(d==1); clock=t
        else assert(d==5); cinema=t end
    end
    local function tick(n)
        for i=1,n do assert(not clock.destroyed); clock.fn() end
    end
    local function click(f)
        c.send(me,"")
        f.click.fn()
    end
    e.resetRoundBoards=function(full)
        assert(not full and e.creativeFrozen())
        resets=resets+1
    end
    e.creativeRegister(e.resetDrawingBoards,e.visitCreativeBoard,function()
        restarts=restarts+1
        e.creativeStop()
    end)
    e.ModeVote_votedMode=2
    e.creativeStart(e.creativeIntro)
    assert(edit.focus and edit.limit==60 and e.creativeSelecting())
    edit.text="    "
    click(frames.CreativeSubmit)
    assert(edit.visible and not e.RoundIntro_roundIntroActive)
    local prompts={[0]="Летающий кот",[1]="First snow",[3]="가을 하늘"}
    edit.text="  "..prompts[me].."  "
    click(frames.CreativeSubmit)
    assert(not edit.visible and not edit.focus and e.creativeSelecting())
    deliver(me,"DCWord","1:duplicate")
    deliver(2,"DCWord","1:absent")
    for i=3,0,-1 do
        if users[i] and i~=me then deliver(i,"DCWord","1:"..prompts[i]) end
    end
    local token=1
    for round,author in ipairs({0,1,3}) do
        assert(resets==round and not control and e.RoundIntro_roundIntroActive and x==0 and y==0)
        assert(c.tags[9].visible and c.tags[9].text==prompts[author])
        cinema.fn()
        assert(control and not e.creativeFrozen() and frames.CreativeTask.text==prompts[author])
        local hud=frames.CreativeTimer.parent
        assert(math.abs(hud.x+hud.w-0.78)<0.0001 and hud.y==0.558)
        assert(frames.CreativeTimer.x==frames.CreativeTask.x and frames.CreativeTask.x>hud.x)
        tick(299)
        assert(frames.CreativeTimer.text:find("00:01") and frames.CreativeTask.parent.visible)
        tick(1)
        assert(not c.tags[9].visible and not frames.CreativeTask.parent.visible)
        assert(frames.CreativeGalleryTitle.parent.x==0.185)
        for _,owner in ipairs({0,1,3}) do
            token=token+1
            assert(e.creativeSubject()==owner and e.creativeFrozen() and not e.creativeSelecting() and control)
            assert(x==e.slotColumn(owner)*6336 and y==e.slotRow(owner)*6336)
            for i in pairs(users) do
                local u=e.Start_playerArtist[i]
                assert(u.x==x+(2*i-7)*96 and u.y==y-2880+96)
            end
            assert(not e.Start_playerArtist[2].x)
            assert(frames.CreativeGalleryTitle.text:find("00:15"))
            for j=1,10 do assert(frames["CreativeRate"..j].visible==(owner~=me)) end
            local function score(i,n)
                if i==me then click(frames["CreativeRate"..n])
                else deliver(i,"DCRate",token..":"..n) end
            end
            deliver(owner,"DCRate",token..":10")
            deliver(2,"DCRate",token..":10")
            deliver(0,"DCRate",(token-1)..":9")
            deliver(1,"DCRate",token..":11")
            if owner==0 then score(1,1); score(1,7); score(3,10)
            elseif owner==1 then score(0,9) end
            tick(14)
            assert(e.creativeSubject()==owner)
            tick(1)
        end
        assert(frames.CreativeResults.parent.visible and not frames.CreativeGalleryTitle.parent.visible)
        assert(frames.CreativeResults.parent.x==0.17)
        assert(frames.CreativeName1.text=="Artist1" and frames.CreativeMean1.text:find("9.00",1,true))
        assert(frames.CreativeName2.text=="Artist0" and frames.CreativeMean2.text:find("8.50",1,true))
        assert(frames.CreativeName3.text=="Artist3" and frames.CreativeMean3.text:find(e.dcText("creativeNoVotes"),1,true))
        assert(not frames.CreativeName4.visible)
        tick(11)
        assert(restarts==0 and frames.CreativeResults.parent.visible)
        tick(1)
        assert(not frames.CreativeResults.parent.visible)
    end
    assert(restarts==1 and not e.creativeFrozen() and clock.destroyed)
    -- New game, stale messages, entry timeout, departure and early reset.
    e.creativeStart(e.creativeIntro)
    deliver(me,"DCWord","1:stale")
    assert(edit.visible)
    users[1]=nil
    c.send(1,"")
    leave.fn()
    tick(100)
    assert(e.RoundIntro_roundIntroActive)
    cinema.fn()
    assert(frames.CreativeTimer.text:find("1/2") and #frames.CreativeTask.text>0)
    tick(300)
    local old=clock.fn
    e.creativeStop()
    old()
    assert(not e.creativeFrozen() and not frames.CreativeGalleryTitle.parent.visible and clock.destroyed)
    -- Full lobby, maximum-length UTF-8 prompt, all 8 visits and results rows.
    for i=0,7 do users[i]=true end
    e.creativeStart(e.creativeIntro)
    local long=string.rep("я",60)
    edit.text=long
    click(frames.CreativeSubmit)
    local id=assert(tonumber(packet:match("^(%d+):")))
    for i=0,7 do deliver(i,"DCWord",id..":"..long) end
    assert(c.tags[9].visible and c.tags[10].visible and c.tags[9].text..c.tags[10].text==long)
    cinema.fn()
    assert(frames.CreativeTimer.text:find("1/8"))
    tick(300)
    for owner=0,7 do
        assert(e.creativeSubject()==owner)
        for voter=0,7 do deliver(voter,"DCRate",(id+owner+1)..":"..(owner+1)) end
        tick(15)
    end
    for row=1,8 do
        assert(frames["CreativeName"..row].text=="Artist"..(8-row))
        assert(frames["CreativeMean"..row].text:find((9-row)..".00",1,true))
    end
    e.creativeStop()
end
run(0)
run(1)
run(3)
return "Creative: 3 clients, 3 prompts, synchronized entry, 5s intro, 300s drawing, 15s visits, movement, self/late votes, edits, abstentions, results, restart and timeout passed."
