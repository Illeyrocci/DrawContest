-- Use the packaged samples, compiled chat/capture and real photo queue.
local chunk=assert(loadfile("_build/fast-client.lua"))
local wire,layout={},{}
local function run(me)
    local e=setmetatable({clientId=me},{__index=_G})
    local c=setfenv(chunk,e)()
    local sync={}
    local frames={}
    local packet,timer,transfer,cleanup,confirm,clicked
    local clock,cinema,focus,restarts,departures
    local function noop() end
    e.init_RoundIntro()
    e.RoundIntro_introArtist,e.RoundIntro_introReturnX,e.RoundIntro_introReturnY={},{},{}
    for i=0,7 do e.RoundIntro_introReturnX[i],e.RoundIntro_introReturnY[i]=100+i,200+i end
    e.GetCameraTargetPositionX,e.GetCameraTargetPositionY=function() return 42 end,function() return 43 end
    e.SetCameraPosition=function(x,y) focus={x,y} end
    e.EnableOcclusion,e.EnableUserControl,e.ShowInterface=noop,noop,noop
    e.BlzFrameSetScale,e.BlzFrameSetTextAlignment=noop,noop
    e.__wurst_callback_error=function(message) error(message) end
    e.TriggerRegisterPlayerEvent=function(t) departures=t end
    e.resetRoundBoards=function(full)
        assert(not full and e.photoFrozen())
        for i=0,7 do c.draw(i,0) end
    end
    restarts=0
    e.photoRegister(e.resetDrawingBoards,e.capturePhotoBoard,e.celebratePhoto,function()
        restarts=restarts+1
        e.photoStop()
        e.ModeVote_votedMode=0
    end)
    local function finishCinema(winner)
        assert(cinema and not cinema.destroyed and e.RoundIntro_roundIntroActive and e.photoFrozen())
        if winner then
            assert(focus[1]==100+winner and focus[2]==200+winner)
            local text=frames.DrawContestWinner
            assert(text.visible and text.text:find(e.dcText("winner"),1,true) and text.text:find("Artist"..winner,1,true))
        else assert(focus[1]==0 and focus[2]==0) end
        cinema.fn()
        assert(cinema.destroyed and not e.RoundIntro_roundIntroActive)
        if winner then assert(not frames.DrawContestWinner.visible) end
    end
    local function intro()
        e.startRoundIntro(1)
        c.send(0,"-photo")
        finishCinema()
    end
    e.BlzTriggerRegisterPlayerSyncEvent=function(t,_,key) sync[key]=t end
    e.BlzGetTriggerSyncData=function() return packet end
    e.TriggerExecute=function(t)
        assert(not frames.PhotoLoadTitle.parent.visible,"loading panel covered the intro")
        t.fn()
    end
    e.BlzCreateFrame=function() return {} end
    e.BlzCreateFrameByType=function(_,key,parent)
        local f={parent=parent}
        frames[key]=f
        assert(key~="PhotoMissing","Removed photo vote button was created")
        if key=="PhotoConfirm" then confirm=f end
        return f
    end
    e.BlzGetOriginFrame=noop
    e.BlzFrameSetTexture=noop
    e.BlzFrameSetVertexColor=noop
    e.BlzFrameSetTextSizeLimit=noop
    e.BlzFrameSetLevel=noop
    e.BlzFrameSetFocus=noop
    e.BlzConvertColor=noop
    e.BlzGetTriggerFrame=function() return clicked end
    e.SetImageColor=function(i,r,g,b,a) i.r,i.g,i.b,i.a=r,g,b,a end
    e.DestroyImage=function(image) image.destroyed=true end
    e.GetPlayersAll=noop
    local announcement
    e.DisplayTimedTextToForce=function(_,_,message) announcement=message end
    local function vote(i,count,needed)
        c.send(i,"-photo")
        assert(announcement:find("Artist"..i,1,true) and announcement:find("-photo ("..count.."/"..needed..")",1,true))
    end
    local function voteToFinish()
        vote(2,1,4)
        c.send(2,"-photo")
        vote(0,2,4)
        vote(1,3,4)
        assert(not e.photoFrozen())
        vote(3,4,4)
        assert(e.photoFrozen())
    end
    e.GetRandomInt=function(a,b) return a end
    e.TimerStart=function(t,d,periodic,fn)
        t.fn=fn
        if d==5 then assert(not periodic); cinema=t; return end
        assert(periodic)
        if d==1 then clock=t end
        if d==0.005 then timer=t elseif d==0.02 then transfer=t elseif d==0.01 then cleanup=t else assert(d==1) end
    end
    local function finish()
        local ticks=0
        while timer and timer.fn do
            ticks=ticks+1
            assert(ticks<2500,"comparison timer stuck")
            timer.fn()
        end
    end
    local function board() return e.BlzGetFrameByName("Multiboard",0) end
    local f=assert(io.open("_build/test-photo.txt","rb"))
    local code,text=f:read(8),f:read("*a")
    f:close()
    local tooltip="original"
    e.BlzGetAbilityTooltip=function() return tooltip end
    e.BlzSetAbilityTooltip=function(_,s) tooltip=s end
    e.Preloader=function(name)
        assert(me==0,"a receiver tried to read a local file")
        local part=assert(tonumber(name:match("^DrawContest\\"..code.."\\(%d+)%.pld$")))
        tooltip=text:sub((part-1)*14400+1,part*14400)
    end
    e.BlzFrameGetText=function() return code end
    local tick,drop=0,true
    local function deliver(key,data,who)
        c.send(who,"")
        packet=data
        assert(sync[key]).fn()
    end
    e.BlzSendSyncData=function(key,s)
        assert(me==0 and #s<=255)
        if key=="DCPhoto" then assert(s=="U"..code); deliver(key,s,0); return true end
        assert(key=="DCPx" and #s==248)
        if drop then drop=false; return true end
        wire[tick]=wire[tick] or {}
        table.insert(wire[tick],s)
        deliver(key,s,0)
        return true
    end
    local function start(custom)
        e.ModeVote_votedMode=1
        e.photoStart(intro)
        c.send(0,"-compare")
        assert(not timer or timer.destroyed)
        for i=0,7 do
            if custom and i==0 and me==0 then
                c.send(0,""); clicked=confirm; confirm.click.fn()
                assert(tooltip=="original")
            else deliver("DCPhoto",i==0 and custom and "U"..code or "R",i) end
        end
        if custom then
            tick=0
            local window=frames.PhotoLoadTitle.parent
            assert(window.visible and frames.PhotoLoadTitle.text:find("Artist0"))
            assert(frames.PhotoLoadStage.text==e.dcText("photoLoading"))
            assert(not frames.PhotoLoadFill.visible)
            c.send(0,"-photo")
            local seen={}
            while transfer and transfer.fn do
                assert(window.visible and e.photoInputBlocked(me))
                local stage=frames.PhotoLoadStage.text
                local percent=tonumber(frames.PhotoLoadPercent.text:match("^|c%x%x%x%x%x%x%x%x(%d+)%%|r$"))
                assert(percent>=(seen[stage] or 0) and percent<=100)
                if percent>0 then
                    assert(frames.PhotoLoadFill.visible)
                    assert(math.abs(frames.PhotoLoadFill.w-frames.PhotoLoadTrack.w*percent/100)<0.00001)
                end
                seen[stage]=percent
                tick=tick+1
                assert(tick<550,"transfer stalled")
                if me~=0 then
                    for _,s in ipairs(wire[tick] or {}) do
                        deliver("DCPx",s:sub(1,8)..string.rep("A",240),2)
                        deliver("DCPx",s,0)
                        deliver("DCPx",s,0)
                    end
                end
                transfer.fn()
            end
            for _,stage in ipairs({"photoLoading","photoVerifying","photoDrawing"}) do
                assert(seen[e.dcText(stage)]>=95,stage)
            end
            assert(not window.visible and not e.photoInputBlocked(me))
        end
        local b=board()
        assert(b.visible and b.rows==9 and b.cols==4 and b.anchor==e.FRAMEPOINT_TOPRIGHT)
        assert(b[0][1].text==e.dcText("photoScore") and b[1][1].text=="-")
        assert(b.title:find("05:00") and b[0][3].text==e.dcText("photoOverall"))
        return b
    end
    local function drawTemplate(slot,data)
        assert(#data==10800)
        for y=0,59 do for x=0,59 do
            local p=(y*60+x)*3+1
            e.Start_tileColors[slot*3600+(59-y)*60+x]=data:byte(p)*65536+data:byte(p+1)*256+data:byte(p+2)
        end end
    end
    local b=start()
    local key=e.PHOTO_ASSETS[1]:lower()
    local data=assert(e.PHOTO_SAMPLES[key])
    assert(c.instructions[#c.instructions].path:lower()==key)
    c.send(0,"-compare")
    c.send(0,"-next")
    for _,mode in ipairs({2,3}) do
        e.ModeVote_votedMode=mode
        c.send(0,"-photo")
    end
    e.ModeVote_votedMode=1
    assert(not timer and not e.photoFrozen())
    local function tick(n)
        for i=1,n do clock.fn() end
    end
    local function rank(row,col)
        return tonumber(b[row][col].text:match("^|c%x%x%x%x%x%x%x%x(%d+)|r$"))
    end
    drawTemplate(4,data)
    drawTemplate(7,data)
    vote(2,1,4)
    tick(299)
    assert(not timer and b.title:find("00:01"))
    tick(1)
    assert(e.photoFrozen() and b[1][1].text==e.dcText("checking"))
    finish()
    assert(b.held==0 and b[1][0].text=="Artist4" and b[2][0].text=="Artist7")
    assert(b[1][1].text:find("100 / 100",1,true) and rank(1,2)==1 and rank(2,2)==1 and rank(3,2)==3)
    finishCinema(4)
    assert(b.visible and b.title:find("00:06") and rank(3,3)==3)
    c.send(0,"-photo")
    tick(6)
    assert(b.destroyed and e.Start_tileColors[4*3600]==0xffffff)
    for n=2,8 do
        b=board()
        assert(b.title:find(n.."/8") and b.title:find("05:00") and b[1][1].text=="-")
        assert(rank(1,3)==1)
        local winner=n==8 and 0 or 7
        drawTemplate(winner,data)
        voteToFinish()
        local work=timer
        c.send(5,"-photo")
        assert(work==timer and e.photoFrozen())
        finish()
        finishCinema(winner)
        if n<8 then
            assert(b[1][0].text=="Artist7" and rank(1,2)==1 and rank(1,3)==1)
            tick(6)
        end
    end
    assert(b.title:find(e.dcText("photoFinal"),1,true) and b[1][0].text=="Artist7")
    -- Totals 9, 15, 16, 17... Last round's winner comes third overall.
    assert(rank(1,2)==2 and rank(1,3)==1 and b[2][0].text=="Artist4" and rank(2,3)==2)
    assert(b[3][0].text=="Artist0" and rank(3,2)==1 and rank(3,3)==3 and rank(4,3)==4 and rank(5,3)==4)
    tick(11)
    assert(restarts==0 and b.visible)
    tick(1)
    assert(restarts==1 and b.destroyed and not e.photoFrozen())
    b=start(true)
    local count,covered,area=0,{},0
    for _,img in ipairs(c.instructions) do
        if img.path=="grid\\photo-solid.tga" then
            local x,y=(img.x-img.ox+2880)/24,(2880-img.y-img.oy)/24
            local w,h=img.w/24,img.h/24
            assert(img.visible and img.a==255 and img.w==2*img.ox and img.h==2*img.oy)
            assert(x%1==0 and y%1==0 and x>=0 and x+w<=240 and y>=0 and y+h<=240)
            assert((h==1 or h==2 or h==4) and w>=h and w%h==0)
            local blue=0
            for j=y,y+h-1 do for i=x,x+w-1 do
                local p=j*240+i
                assert(not covered[p],"overlapping rectangles")
                covered[p]=true
                blue=blue+p*37%256
                area=area+1
            end end
            assert(img.r==x+math.floor(w/2) and img.g==y+math.floor(h/2))
            assert(img.b==math.floor(blue/(w*h)+0.5))
            count=count+1
            local tile=table.concat({x,y,w,h,img.r,img.g,img.b},",")
            if me==0 then layout[count]=tile else assert(layout[count]==tile) end
        end
    end
    assert(area==57600 and count<=14400 and #layout==count)
    for y=0,59 do for x=0,59 do
        local blue=0
        for j=0,3 do for k=0,3 do
            blue=blue+((y*4+j)*240+x*4+k)*37%256
        end end
        e.Start_tileColors[3600+(59-y)*60+x]=(4*x+2)*65536+(4*y+2)*256+math.floor((blue+8)/16)
    end end
    voteToFinish()
    finish()
    finishCinema(1)
    assert(b[1][0].text=="Artist1" and b[1][1].text:find("100 / 100",1,true))
    tick(6)
    assert(b.destroyed)
    assert(frames.PhotoLoadTitle.parent.visible and frames.PhotoLoadStage.text==e.dcText("photoClearing"))
    while cleanup and cleanup.fn do cleanup.fn() end
    assert(board().title:find("2/8"))
    assert(not frames.PhotoLoadTitle.parent.visible)
    for _,img in ipairs(c.instructions) do
        if img.path=="grid\\photo-solid.tga" then assert(img.destroyed and not img.visible) end
    end
    drawTemplate(2,data)
    voteToFinish()
    finish()
    finishCinema(2)
    assert(board()[1][1].text:find("100 / 100",1,true))
    tick(6)
    voteToFinish()
    e.photoStop()
    assert(board().destroyed and timer.destroyed)
    -- No sender data: timeout must switch everyone to a standard texture.
    e.photoStart(intro)
    for i=0,7 do deliver("DCPhoto",i==0 and "U00000000" or "R",i) end
    for n=1,2251 do transfer.fn() end
    assert(transfer.destroyed and board().visible and c.instructions[#c.instructions].path:lower()==key)
    assert(not frames.PhotoLoadTitle.parent.visible)
    e.photoStop()
    e.photoStart(function() error("cancelled transfer revealed") end)
    for i=0,7 do deliver("DCPhoto",i==0 and "U00000000" or "R",i) end
    assert(frames.PhotoLoadTitle.parent.visible)
    e.photoStop()
    assert(transfer.destroyed and not frames.PhotoLoadTitle.parent.visible)
    -- Losing a voter removes their vote. Losing nonvoters can meet the
    -- threshold automatically. Seven players still need four votes.
    local function leave(i)
        c.send(i,"")
        departures.fn()
    end
    b=start()
    vote(0,1,4)
    vote(1,2,4)
    vote(2,3,4)
    leave(2)
    c.send(2,"-photo")
    vote(3,3,4)
    assert(not e.photoFrozen())
    leave(7)
    assert(e.photoFrozen() and announcement:find("-photo (3/3)",1,true))
    e.photoStop()
    assert(timer.destroyed)
    -- A player who leaves during scoring cannot win with a captured field.
    b=start()
    drawTemplate(0,data)
    drawTemplate(2,data)
    voteToFinish()
    timer.fn()
    leave(0)
    finish()
    finishCinema(2)
    assert(b[1][0].text=="Artist2" and b[8][1].text==e.dcText("leftGame") and not rank(8,3))
    e.photoStop()
    assert(clock.destroyed and not e.photoFrozen())
    -- A one-player queue goes straight from the first winner to final results.
    e.GetPlayerSlotState=function(i) return i==me and e.PLAYER_SLOT_STATE_PLAYING or 0 end
    e.photoStart(intro)
    tick(100)
    b=board()
    assert(b.rows==2 and b.title:find("1/1") and not rank(1,3))
    c.send((me+1)%8,"-photo")
    assert(not e.photoFrozen())
    c.send(me,"-photo")
    finish()
    finishCinema(me)
    assert(b.title:find(e.dcText("photoFinal"),1,true) and rank(1,3)==1)
    tick(12)
    assert(restarts==2 and b.destroyed)
end
run(0)
run(3)
return "Repeat: 300s, -photo half-vote threshold, duplicates, departures, round reset, 5s winner, shared ranks, 8 rounds, final restart, 480 TGA, 240 sender and receiver, packet loss, spoofing, automatic fallback and cleanup passed."
