-- Only the sender reads their local photo. Queue order and received pixels are synchronized.
do
local active, selecting, seconds, panel, edit, confirm, randomButton, status, clock, waitingPanel, waitingClock
local timer, intro, currentImage, queue, position, choices, alive, ready
local localCode, localPixels
local loadPanel,loadTitle,loadStage,loadPercent,loadFill,lastStage,lastPercent
local barWidth=0.364
local inputLocked=false
local function txt(en,ru) return dcLang() == 'ru' and ru or en end
local function show(frame, visible) BlzFrameSetVisible(frame, visible) end
local function label(parent, name, x, y, w, h, value)
    local f=BlzCreateFrameByType('TEXT',name,parent,'',0)
    BlzFrameSetAbsPoint(f,FRAMEPOINT_TOPLEFT,x,y); BlzFrameSetSize(f,w,h)
    BlzFrameSetText(f,value); BlzFrameSetEnable(f,false); return f
end
local function bar(name,level,r,g,b)
    local f=BlzCreateFrameByType('BACKDROP',name,loadPanel,'',0)
    BlzFrameSetTexture(f,'grid\\white.tga',0,true)
    BlzFrameSetVertexColor(f,BlzConvertColor(255,r,g,b))
    BlzFrameSetAbsPoint(f,FRAMEPOINT_TOPLEFT,0.218,0.293)
    BlzFrameSetSize(f,barWidth,0.009)
    BlzFrameSetLevel(f,level)
    return f
end
local function initLoadPanel()
    -- No dialog buttons or key bindings. Only the photo lifecycle hides this.
    loadPanel=BlzCreateFrame('EscMenuBackdrop',BlzGetOriginFrame(ORIGIN_FRAME_GAME_UI,0),0,802)
    BlzFrameSetAbsPoint(loadPanel,FRAMEPOINT_CENTER,0.4,0.32)
    BlzFrameSetSize(loadPanel,0.43,0.145)
    loadTitle=label(loadPanel,'PhotoLoadTitle',0.218,0.364,barWidth,0.024,'')
    loadStage=label(loadPanel,'PhotoLoadStage',0.218,0.330,0.306,0.031,'')
    loadPercent=label(loadPanel,'PhotoLoadPercent',0.53,0.330,0.052,0.024,'')
    bar('PhotoLoadTrack',2,48,49,56)
    loadFill=bar('PhotoLoadFill',3,245,190,76)
    show(loadPanel,false)
end
local function progress(stage,done,total)
    local percent=math.floor(done*100/total)
    if stage==lastStage and percent==lastPercent then return end
    if stage~=lastStage then BlzFrameSetText(loadStage,dcText(stage)) end
    BlzFrameSetText(loadPercent,'|cffffcc55'..percent..'%|r')
    show(loadFill,percent>0)
    if percent>0 then BlzFrameSetSize(loadFill,barWidth*percent/100,0.009) end
    if not lastStage then show(loadPanel,true) end
    lastStage,lastPercent=stage,percent
end
local function endLoading()
    lastStage,lastPercent=nil,nil
    if loadPanel then show(loadPanel,false) end
end
local function button(parent,name,x,y,w,value)
    local f=BlzCreateFrameByType('GLUETEXTBUTTON',name,parent,'ScriptDialogButton',0)
    BlzFrameSetAbsPoint(f,FRAMEPOINT_TOPLEFT,x,y); BlzFrameSetSize(f,w,0.034)
    BlzFrameSetText(f,value); return f
end
local function live(i)
    return alive[i] and GetPlayerSlotState(Player(i)) == PLAYER_SLOT_STATE_PLAYING
end
local function randomPath()
    return PHOTO_ASSETS[GetRandomInt(1,#PHOTO_ASSETS)]
end
-- Wurst owns the fields, winner cinematic and full game reset. The callbacks
-- are registered once at map initialization, before the first mode vote.
local resetBoards,captureBoard,celebrate,restart
function photoRegister(reset,capture,winner,finish)
    resetBoards,captureBoard,celebrate,restart=reset,capture,winner,finish
end
local ROUND_SECONDS,RESULT_SECONDS,FINAL_SECONDS=300,6,12
local phase,roundTimer,remaining,slot,drawing,reference,standings
local participants,scores,places,totals,photoVotes
local showCurrent
function photoSlot() return slot end
function photoSetDrawing(grid) drawing=grid end
function photoFrozen() return active and phase~="drawing" or false end

local function stopRoundTimer()
    if roundTimer then
        PauseTimer(roundTimer)
        DestroyTimer(roundTimer)
        roundTimer=nil
    end
end
local function repeatTimer(interval,action)
    stopRoundTimer()
    local t=CreateTimer()
    roundTimer=t
    TimerStart(t,interval,true,function()
        if roundTimer==t then action() end
    end)
end
local function resetScores()
    stopRoundTimer()
    if standings then
        MultiboardDisplay(standings,false)
        DestroyMultiboard(standings)
        standings=nil
    end
    reference,slot,drawing=nil,nil,nil
    scores,places={},{}
end
local function writeCell(row,col,text,width)
    local cell=MultiboardGetItem(standings,row,col)
    MultiboardSetItemValue(cell,text)
    MultiboardSetItemWidth(cell,width)
    MultiboardReleaseItem(cell)
end
-- Equal scores share a place (1,1,3). Slot order only settles presentation
-- and whose field the single winner cinematic shows.
local function ranking(values,ascending)
    local order,ranks={},{}
    for i=0,7 do
        if live(i) and values[i]~=nil then order[#order+1]=i end
    end
    table.sort(order,function(a,b)
        if values[a]==values[b] then return a<b end
        if ascending then return values[a]<values[b] end
        return values[a]>values[b]
    end)
    local rank=0
    for row,i in ipairs(order) do
        if row==1 or values[i]~=values[order[row-1]] then rank=row end
        ranks[i]=rank
    end
    return order,ranks
end
local function updateTitle()
    local label=dcText("photoRound").." "..position.."/"..#queue
    if phase=="final" then label=dcText("photoFinal")
    elseif phase=="results" then label=dcText("photoResultsTitle").." "..position.."/"..#queue
    elseif phase=="scoring" then label=dcText("checking") end
    if phase=="drawing" or phase=="results" or phase=="final" then
        label=label..string.format("    |cffffffff%02d:%02d|r",math.floor(remaining/60),remaining%60)
    end
    MultiboardSetTitleText(standings,"|cffffcc55"..label.."|r")
end
local function placeText(rank)
    return rank and "|cffffcc55"..rank.."|r" or "-"
end
local function refreshScores()
    local order,overall=ranking(totals,true)
    if phase=="winner" or phase=="results" then order=ranking(scores,false) end
    local seen={}
    for _,i in ipairs(order) do seen[i]=true end
    for i=0,7 do if participants[i] and not seen[i] then order[#order+1]=i end end
    for row,i in ipairs(order) do
        local value="-"
        if not live(i) then value=dcText("leftGame")
        elseif scores[i]~=nil then value="|cff88ff66"..scores[i].." / 100|r"
        elseif phase=="scoring" then value=dcText("checking") end
        writeCell(row,0,participants[i],0.125)
        writeCell(row,1,value,0.099)
        writeCell(row,2,placeText(places[i]),0.06)
        writeCell(row,3,placeText(overall[i]),0.068)
    end
    updateTitle()
end
local function displayBoard()
    refreshScores()
    MultiboardDisplay(standings,true)
    MultiboardMinimize(standings,false)
end

-- Return here after the same five-second winner shot that Race uses.
function photoResults()
    if not active or phase~="winner" then return end
    local last=position==#queue
    phase=last and "final" or "results"
    remaining=last and FINAL_SECONDS or RESULT_SECONDS
    displayBoard()
    repeatTimer(1.,function()
        remaining=remaining-1
        if remaining>0 then updateTitle(); return end
        stopRoundTimer()
        if last then restart()
        else position=position+1; showCurrent() end
    end)
end
local function finishScoring()
    stopRoundTimer()
    local order
    order,places=ranking(scores,false)
    for _,i in ipairs(order) do totals[i]=(totals[i] or 0)+places[i] end
    phase="winner"
    slot=order[1]
    refreshScores()
    MultiboardDisplay(standings,false)
    if slot then celebrate() else photoResults() end
end

-- Freeze all drawing before the first capture. Process just one field at a
-- time so eight dense drawings cannot exceed the per-tick instruction limit.
local function endRound()
    if phase~="drawing" then return end
    phase="scoring"
    photoVotes=nil
    refreshScores()
    slot=-1
    local task
    repeatTimer(0.005,function()
        if not task then
            repeat slot=slot+1 until slot>=8 or live(slot)
            if slot>=8 then finishScoring(); return end
            drawing=nil
            captureBoard()
            task=coroutine.create(function()
                return scorePixelArt(reference,drawing,coroutine.yield)
            end)
            return
        end
        local ok,value=coroutine.resume(task)
        if ok and coroutine.status(task)~="dead" then return end
        task=nil
        if live(slot) then
            if ok then scores[slot]=value
            else
                scores[slot]=0
                DisplayTimedTextToPlayer(Player(slot),0.,0.,5.,dcText("photoError"))
            end
            refreshScores()
        end
    end)
end
-- Recount after departures as both the voter pool and the threshold can change.
local function checkPhotoVotes(voter)
    local players,votes=0,0
    for i=0,7 do
        if live(i) then
            players=players+1
            if photoVotes[i] then votes=votes+1 end
        end
    end
    if players==0 or votes==0 then return end
    local needed=math.ceil(players/2)
    local prefix=voter and ("|cffffcc55"..GetPlayerName(voter).."|r: ") or ""
    DisplayTimedTextToForce(GetPlayersAll(),7.,prefix.."-photo ("..votes.."/"..needed..")")
    if votes>=needed then endRound() end
end
function photoBeginScoring()
    if not active or phase~="intro" then return end
    phase="drawing"
    photoVotes={}
    remaining=ROUND_SECONDS
    local count=0
    for i=0,7 do if participants[i] then count=count+1 end end
    standings=CreateMultiboard()
    MultiboardSetColumnCount(standings,4)
    MultiboardSetRowCount(standings,count+1)
    MultiboardSetItemsStyle(standings,true,false)
    writeCell(0,0,dcText("player"),0.125)
    writeCell(0,1,dcText("photoScore"),0.099)
    writeCell(0,2,dcText("place"),0.06)
    writeCell(0,3,dcText("photoOverall"),0.068)
    displayBoard()
    repeatTimer(1.,function()
        remaining=remaining-1
        if remaining==0 then endRound() else updateTitle() end
    end)
end

-- Standard references were averaged from the actual 480x480 textures.
local function makeReference(data)
    local result={}
    for i=0,3599 do
        local r,g,b=data:byte(3*i+1,3*i+3)
        result[i]=r*65536+g*256+b
    end
    return result
end

showCurrent=function()
    phase="loading"
    resetScores()
    if currentImage then SetImageRenderAlways(currentImage,false); DestroyImage(currentImage); currentImage=nil end
    if not active or not queue[position] then return end
    local item=queue[position]
    resetBoards()
    BlzFrameSetText(loadTitle,'|cffffcc55'..dcText('repeatMode')..'   '..position..' / '..#queue..'|r     '..GetPlayerName(Player(item.slot)))
    local function reveal(ref)
        reference=ref
        endLoading()
        phase="intro"
        DisplayTimedTextToForce(GetPlayersAll(),6.,'|cffffcc55'..GetPlayerName(Player(item.slot))..'|r: '..(item.custom and item.name or txt('Random','Случайно')))
        TriggerExecute(intro)
    end
    local function standard()
        currentImage=dcShowStandard(item.name)
        reveal(makeReference(PHOTO_SAMPLES[item.name:lower()]))
    end
    local function fallback()
        DisplayTimedTextToForce(GetPlayersAll(),5.,dcText("photoFallback"))
        item.custom=false
        item.name=randomPath()
        dcClearPhoto(standard,progress)
    end
    dcClearPhoto(function()
        if not item.custom then standard()
        elseif not live(item.slot) then fallback()
        else
            local payload=localCode==item.name and localPixels or nil
            dcTransferPhoto(Player(item.slot),item.name,payload,reveal,fallback,progress)
        end
    end,progress)
end
local function finishSelection()
    if not selecting then return end
    selecting=false; PauseTimer(timer); DestroyTimer(timer); timer=nil
    if inputLocked then BlzFrameSetFocus(edit,false); inputLocked=false end
    show(panel,false); show(waitingPanel,false); queue={}
    for i=0,7 do if live(i) and choices[i] and choices[i]~='' then queue[#queue+1]={slot=i,custom=true,name=choices[i]} end end
    for i=0,7 do if live(i) and (not choices[i] or choices[i]=='') then queue[#queue+1]={slot=i,custom=false,name=randomPath()} end end
    position=1; if #queue>0 then showCurrent() end
end
local function updateSelection()
    local i=GetPlayerId(GetLocalPlayer())
    local locked=selecting and live(i)
    show(panel,locked and not ready[i])
    show(waitingPanel,locked and ready[i])
    if locked ~= inputLocked then
        if not locked then BlzFrameSetFocus(edit,false) end
        inputLocked=locked
    end
    if ready[i] then BlzFrameSetFocus(edit,false) end
    if selecting then
        local time=txt('Time: ','Время: ')..seconds
        BlzFrameSetText(clock,time); BlzFrameSetText(waitingClock,time)
    end
end
local function everyoneReady()
    local any=false
    for i=0,7 do
        if live(i) then
            any=true
            if not ready[i] then return false end
        end
    end
    return any
end
local function valid(s)
    return #s==8 and s:match("^[0-9A-F]+$")~=nil
end
local function submit(usePhoto)
    local who=GetTriggerPlayer(); local i=GetPlayerId(who)
    if not selecting or not live(i) or ready[i] or GetLocalPlayer()~=who then return end
    if not usePhoto then BlzSendSyncData('DCPhoto','R'); return end
    local code=BlzFrameGetText(edit):upper():gsub("%s","")
    if not valid(code) then BlzFrameSetText(status,dcText("photoCode")); return end
    local pixels=dcReadPhoto(code)
    if not pixels then BlzFrameSetText(status,dcText("photoMissing")); return end
    localCode,localPixels=code,pixels
    if not BlzSendSyncData('DCPhoto','U'..code) then BlzFrameSetText(status,dcText("photoError")) end
end
local function initUI()
    if panel then return end
    initLoadPanel()
    panel=BlzCreateFrame('EscMenuBackdrop',BlzGetOriginFrame(ORIGIN_FRAME_GAME_UI,0),0,0)
    BlzFrameSetAbsPoint(panel,FRAMEPOINT_CENTER,0.4,0.32); BlzFrameSetSize(panel,0.48,0.21)
    label(panel,'PhotoTitle',0.18,0.401,0.44,0.026,dcText("photoCode"))
    clock=label(panel,'PhotoClock',0.18,0.365,0.20,0.024,'')
    local border=BlzCreateFrameByType('BACKDROP','PhotoInputBorder',panel,'',0)
    BlzFrameSetTexture(border,'grid\\white.tga',0,true)
    BlzFrameSetVertexColor(border,BlzConvertColor(255,180,139,65))
    BlzFrameSetAbsPoint(border,FRAMEPOINT_TOPLEFT,0.188,0.339); BlzFrameSetSize(border,0.424,0.034)
    BlzFrameSetLevel(border,3)
    edit=BlzCreateFrame('DrawContestPhotoEdit',panel,0,800)
    BlzFrameSetAbsPoint(edit,FRAMEPOINT_TOPLEFT,0.19,0.337); BlzFrameSetSize(edit,0.42,0.03)
    BlzFrameSetLevel(edit,4)
    BlzFrameSetText(edit,''); BlzFrameSetTextSizeLimit(edit,12)
    status=label(panel,'PhotoStatus',0.19,0.298,0.42,0.022,'')
    confirm=button(panel,'PhotoConfirm',0.19,0.27,0.195,txt('Confirm','Подтвердить'))
    randomButton=button(panel,'PhotoRandom',0.405,0.27,0.195,txt('Random','Случайно'))
    waitingPanel=BlzCreateFrame('EscMenuBackdrop',BlzGetOriginFrame(ORIGIN_FRAME_GAME_UI,0),0,801)
    BlzFrameSetAbsPoint(waitingPanel,FRAMEPOINT_CENTER,0.4,0.32); BlzFrameSetSize(waitingPanel,0.48,0.13)
    label(waitingPanel,'PhotoWaiting',0.19,0.355,0.42,0.027,txt('Waiting for other players...','Ожидание выбора других игроков...'))
    waitingClock=label(waitingPanel,'PhotoWaitingClock',0.19,0.315,0.30,0.024,'')
    show(panel,false); show(waitingPanel,false)
    local clicks=CreateTrigger()
    BlzTriggerRegisterFrameEvent(clicks,confirm,FRAMEEVENT_CONTROL_CLICK)
    BlzTriggerRegisterFrameEvent(clicks,randomButton,FRAMEEVENT_CONTROL_CLICK)
    TriggerAddAction(clicks,function()
        local f=BlzGetTriggerFrame(); local who=GetTriggerPlayer()
        if who==GetLocalPlayer() then BlzFrameSetEnable(f,false); BlzFrameSetEnable(f,true) end
        if f==confirm then submit(true)
        elseif f==randomButton then submit(false)
        end
    end)
    local sync=CreateTrigger()
    for i=0,7 do BlzTriggerRegisterPlayerSyncEvent(sync,Player(i),'DCPhoto',false) end
    TriggerAddAction(sync,function()
        local i=GetPlayerId(GetTriggerPlayer()); local s=BlzGetTriggerSyncData()
        if not selecting or not live(i) or ready[i] then return end
        if s=='R' then choices[i]='' elseif s:sub(1,1)=='U' and valid(s:sub(2)) then choices[i]=s:sub(2) else return end
        ready[i]=true
        if everyoneReady() then finishSelection() else updateSelection() end
    end)
    local leaves=CreateTrigger()
    for i=0,7 do TriggerRegisterPlayerEvent(leaves,Player(i),EVENT_PLAYER_LEAVE) end
    TriggerAddAction(leaves,function()
        local i=GetPlayerId(GetTriggerPlayer()); if not active then return end
        alive[i]=false
        if standings then refreshScores() end
        if selecting then
            if everyoneReady() then finishSelection() else updateSelection() end
        elseif phase=="drawing" then
            photoVotes[i]=nil
            checkPhotoVotes()
        end
    end)
end
function photoStart(callback)
    photoStop(); initUI(); active=true; selecting=true; seconds=100
    phase="selection"
    participants,totals={},{}
    choices={}; alive={}; ready={}; queue={}; position=0
    intro=CreateTrigger(); TriggerAddAction(intro,callback)
    for i=0,7 do local p=Player(i); alive[i]=GetPlayerSlotState(p)==PLAYER_SLOT_STATE_PLAYING and GetPlayerController(p)==MAP_CONTROL_USER and not IsPlayerObserver(p) end
    for i=0,7 do if live(i) then participants[i]=GetPlayerName(Player(i)) end end
    BlzFrameSetText(edit,''); BlzFrameSetText(status,''); updateSelection()
    timer=CreateTimer(); TimerStart(timer,1.,true,function() seconds=seconds-1; if seconds<=0 then finishSelection() else updateSelection() end end)
end
function photoNext(who)
    if not active or phase~="drawing" then return end
    local i=GetPlayerId(who)
    if not live(i) then return end
    if photoVotes[i] then
        DisplayTimedTextToPlayer(who,0.,0.,4.,dcText("voted"))
        return
    end
    photoVotes[i]=true
    checkPhotoVotes(who)
end
function photoInputBlocked(who)
    return photoFrozen() and alive[GetPlayerId(who)] or false
end
function photoStop()
    phase=nil
    participants,totals,photoVotes=nil,nil,nil
    dcClearPhoto()
    endLoading()
    localCode,localPixels=nil,nil
    resetScores()
    active=false; selecting=false
    if inputLocked then BlzFrameSetFocus(edit,false); inputLocked=false end
    if timer then PauseTimer(timer); DestroyTimer(timer); timer=nil end
    if currentImage then SetImageRenderAlways(currentImage,false); DestroyImage(currentImage); currentImage=nil end
    if panel then show(panel,false); show(waitingPanel,false) end
    if intro then DestroyTrigger(intro); intro=nil end
end
end
