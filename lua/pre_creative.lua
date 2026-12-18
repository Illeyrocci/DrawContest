-- Creative mode. Local edit text only enters game state via a synchronized
-- submission. Ratings are tagged with the visit so a late vote cannot cross
-- from one drawing to the next.
do
local ENTRY,DRAW,VISIT,RESULTS=100,300,15,12
local resetBoards,visitBoard,restart,intro
local phase,clock,seconds,alive,words,queue,round,artworks,index,ratings
local serial=0
local ui,buttons,rows={},{},{}
local gold="|cffffcc55"
local function live(i)
    return alive[i] and GetPlayerSlotState(Player(i))==PLAYER_SLOT_STATE_PLAYING
end
function creativeRegister(reset,visit,finish)
    resetBoards,visitBoard,restart=reset,visit,finish
end
function creativeSelecting() return phase=="entry" end
function creativeFrozen() return phase~=nil and phase~="drawing" end
function creativeSubject() return artworks[index].slot end

local function place(f,x,y,w,h)
    BlzFrameSetAbsPoint(f,FRAMEPOINT_TOPLEFT,x,y)
    BlzFrameSetSize(f,w,h)
    return f
end
local function panel(id,x,y,w,h)
    return place(BlzCreateFrame("EscMenuBackdrop",BlzGetOriginFrame(ORIGIN_FRAME_GAME_UI,0),0,id),x,y,w,h)
end
local function label(parent,key,x,y,w,h,scale,align)
    local f=BlzCreateFrameByType("TEXT","Creative"..key,parent,"",0)
    BlzFrameSetScale(f,scale)
    place(f,x,y,w/scale,h/scale)
    BlzFrameSetTextAlignment(f,TEXT_JUSTIFY_MIDDLE,align or TEXT_JUSTIFY_CENTER)
    BlzFrameSetEnable(f,false)
    return f
end
local function line(parent,key,x,y,w)
    local f=BlzCreateFrameByType("BACKDROP","Creative"..key,parent,"",0)
    BlzFrameSetTexture(f,"grid\\photo-solid.tga",0,true)
    BlzFrameSetVertexColor(f,BlzConvertColor(220,185,140,65))
    place(f,x,y,w,0.0014)
end
local function button(parent,key,x,y,w,caption,callback)
    local f=BlzCreateFrameByType("GLUETEXTBUTTON","Creative"..key,parent,"ScriptDialogButton",0)
    place(f,x,y,w,0.031)
    BlzFrameSetText(f,caption)
    local trigger=CreateTrigger()
    BlzTriggerRegisterFrameEvent(trigger,f,FRAMEEVENT_CONTROL_CLICK)
    TriggerAddAction(trigger,function()
        if GetTriggerPlayer()~=GetLocalPlayer() then return end
        BlzFrameSetEnable(f,false)
        BlzFrameSetEnable(f,true)
        callback()
    end)
    return f
end
local function show(f,visible) BlzFrameSetVisible(f,visible) end
local function text(f,value) BlzFrameSetText(f,value) end
local function hideAll()
    show(ui.entry,false)
    show(ui.hud,false)
    show(ui.gallery,false)
    show(ui.table,false)
end
local function stopClock()
    if clock then PauseTimer(clock); DestroyTimer(clock); clock=nil end
end
local function countdown(duration,update,done)
    stopClock()
    seconds=duration
    update()
    local t=CreateTimer()
    clock=t
    TimerStart(t,1.,true,function()
        if t~=clock then return end
        seconds=seconds-1
        if seconds==0 then stopClock(); done() else update() end
    end)
end
local function time()
    return string.format("%02d:%02d",math.floor(seconds/60),seconds%60)
end
local function title()
    return gold..dcText("photoRound").." "..round.."/"..#queue.."|r    "..time()
end

-- Keep UI markup and control bytes out of player-supplied text. Count UTF-8
-- characters without cutting a multibyte letter at the packet boundary.
local function clean(s)
    s=s:gsub("[%z\1-\31|]"," "):gsub(" +"," "):gsub("^ ",""):gsub(" $","")
    if #s==0 or #s>240 then return nil end
    local _,length=s:gsub("[^\128-\191]","")
    if length<1 or length>60 then return nil end
    return s
end
local function token() return tostring(serial)..":" end
local function submit()
    if phase~="entry" then return end
    local me=GetPlayerId(GetLocalPlayer())
    if not live(me) or words[me] then return end
    local value=clean(BlzFrameGetText(ui.edit))
    if not value then text(ui.status,dcText("creativeLength")); return end
    if not BlzSendSyncData("DCWord",token()..value) then text(ui.status,dcText("creativeRetry")) end
end
local function rate(n)
    if phase~="gallery" then return end
    local me=GetPlayerId(GetLocalPlayer())
    if live(me) and me~=creativeSubject() then
        BlzSendSyncData("DCRate",token()..n)
    end
end
local function updateEntry()
    local me=GetPlayerId(GetLocalPlayer())
    local waiting=not live(me) or words[me]~=nil
    text(ui.entryTitle,gold..dcText(waiting and "creativeWaiting" or "creativeEntry").."|r    "..time())
    show(ui.edit,not waiting)
    show(ui.submit,not waiting)
    show(ui.status,not waiting)
    show(ui.entry,true)
end
local function updateGallery()
    local me=GetPlayerId(GetLocalPlayer())
    local owner=creativeSubject()
    local eligible=live(me) and me~=owner
    local heading=me==owner and dcText("creativeOwn") or GetPlayerName(Player(owner))
    if eligible then heading=dcText("creativeRate").."  "..heading end
    text(ui.galleryTitle,gold..heading.."|r    "..index.."/"..#artworks.."    "..time())
    for n=1,10 do
        show(buttons[n],eligible)
        text(buttons[n],ratings[me]==n and ("|cff88ff66["..n.."]|r") or tostring(n))
    end
    text(ui.galleryPrompt,queue[round])
end
local beginRound
local function results()
    phase="results"
    hideAll()
    -- Compare the unrounded means. Missing votes never enter the divisor.
    table.sort(artworks,function(a,b)
        local x=a.count>0 and a.sum/a.count or -1
        local y=b.count>0 and b.sum/b.count or -1
        if x==y then return a.slot<b.slot end
        return x>y
    end)
    for i,row in ipairs(rows) do
        local work=artworks[i]
        show(row.name,work~=nil)
        show(row.mean,work~=nil)
        if work then
            local score=work.count>0 and string.format("%.2f",work.sum/work.count) or dcText("creativeNoVotes")
            text(row.name,GetPlayerName(Player(work.slot)))
            text(row.mean,(work.count>0 and gold or "|cffaaaaaa")..score.."|r")
        end
    end
    text(ui.tablePrompt,queue[round])
    show(ui.table,true)
    countdown(RESULTS,function()
        text(ui.tableTitle,gold..dcText("photoResultsTitle").." "..round.."/"..#queue.."|r    "..time())
    end,function()
        if round==#queue then restart() else beginRound() end
    end)
end
local function nextVisit()
    index=index+1
    if index>#artworks then results(); return end
    serial=serial+1
    ratings={}
    visitBoard()
    show(ui.gallery,true)
    countdown(VISIT,updateGallery,nextVisit)
end
local function beginGallery()
    phase="gallery"
    show(ui.hud,false)
    paCreativePrompt(nil)
    index,artworks=0,{}
    for i=0,7 do
        if live(i) then artworks[#artworks+1]={slot=i,sum=0,count=0} end
    end
    nextVisit()
end
function creativeBeginDrawing()
    if phase~="intro" then return end
    phase="drawing"
    show(ui.hud,true)
    text(ui.task,queue[round])
    countdown(DRAW,function() text(ui.timer,title()) end,beginGallery)
end
beginRound=function()
    phase="intro"
    round=round+1
    hideAll()
    resetBoards()
    paCreativePrompt(queue[round])
    intro()
end
local function finishEntry()
    stopClock()
    BlzFrameSetFocus(ui.edit,false)
    queue,round={},0
    for i=0,7 do
        if live(i) then queue[#queue+1]=words[i] or raceWord(paRaceTarget(-1)) end
    end
    if #queue>0 then beginRound() else creativeStop() end
end
local function checkReady()
    for i=0,7 do
        if live(i) and not words[i] then updateEntry(); return end
    end
    finishEntry()
end
local function receiveWord(i,payload)
    if phase~="entry" or words[i] then return end
    local value=clean(payload)
    if not value then return end
    words[i]=value
    if GetLocalPlayer()==Player(i) then BlzFrameSetFocus(ui.edit,false) end
    checkReady()
end
local function receiveRating(i,payload)
    if phase~="gallery" or i==creativeSubject() then return end
    local n=tonumber(payload)
    if not n or n<1 or n>10 or n~=math.floor(n) then return end
    local work=artworks[index]
    if not ratings[i] then work.count=work.count+1 end
    work.sum=work.sum-(ratings[i] or 0)+n
    ratings[i]=n
    updateGallery()
end
local function listen(key,receive)
    local t=CreateTrigger()
    for i=0,7 do BlzTriggerRegisterPlayerSyncEvent(t,Player(i),key,false) end
    TriggerAddAction(t,function()
        local i=GetPlayerId(GetTriggerPlayer())
        local data=BlzGetTriggerSyncData()
        local prefix=token()
        if phase and live(i) and data:sub(1,#prefix)==prefix then receive(i,data:sub(#prefix+1)) end
    end)
end
local function initUI()
    if ui.entry then return end
    ui.entry=panel(850,0.16,0.41,0.48,0.185)
    ui.entryTitle=label(ui.entry,"EntryTitle",0.18,0.388,0.44,0.027,1.17)
    ui.edit=BlzCreateFrame("DrawContestPhotoEdit",ui.entry,0,851)
    place(ui.edit,0.19,0.35,0.42,0.032)
    BlzFrameSetTextSizeLimit(ui.edit,60)
    ui.status=label(ui.entry,"Status",0.19,0.314,0.42,0.025,1)
    ui.submit=button(ui.entry,"Submit",0.305,0.282,0.19,dcText("creativeSubmit"),submit)

    local hudX=0.78-0.31
    ui.hud=panel(852,hudX,0.558,0.31,0.083)
    ui.timer=label(ui.hud,"Timer",hudX+0.015,0.547,0.28,0.02,1.08)
    ui.task=label(ui.hud,"Task",hudX+0.015,0.527,0.28,0.04,1)
    ui.gallery=panel(853,0.185,0.558,0.43,0.113)
    ui.galleryTitle=label(ui.gallery,"GalleryTitle",0.20,0.544,0.40,0.021,1.13)
    ui.galleryPrompt=label(ui.gallery,"GalleryPrompt",0.20,0.523,0.40,0.030,1)
    for n=1,10 do
        buttons[n]=button(ui.gallery,"Rate"..n,0.206+(n-1)*0.039,0.492,0.037,tostring(n),function() rate(n) end)
    end

    ui.table=panel(854,0.17,0.525,0.46,0.416)
    ui.tableTitle=label(ui.table,"Results",0.19,0.501,0.42,0.03,1.35)
    ui.tablePrompt=label(ui.table,"ResultsPrompt",0.19,0.469,0.42,0.034,1.06)
    text(label(ui.table,"Names",0.21,0.429,0.216,0.023,1.1,TEXT_JUSTIFY_LEFT),gold..dcText("player").."|r")
    text(label(ui.table,"Means",0.432,0.429,0.158,0.023,1.1,TEXT_JUSTIFY_RIGHT),gold..dcText("creativeAverage").."|r")
    line(ui.table,"Rule",0.205,0.401,0.39)
    for i=1,8 do
        local y=0.393-(i-1)*0.032
        rows[i]={name=label(ui.table,"Name"..i,0.21,y,0.216,0.027,1.18,TEXT_JUSTIFY_LEFT),
            mean=label(ui.table,"Mean"..i,0.432,y,0.158,0.027,1.18,TEXT_JUSTIFY_RIGHT)}
    end
    hideAll()
    listen("DCWord",receiveWord)
    listen("DCRate",receiveRating)
    local leaves=CreateTrigger()
    for i=0,7 do TriggerRegisterPlayerEvent(leaves,Player(i),EVENT_PLAYER_LEAVE) end
    TriggerAddAction(leaves,function()
        if not phase then return end
        alive[GetPlayerId(GetTriggerPlayer())]=false
        if phase=="entry" then checkReady() end
    end)
end
function creativeStop()
    if not phase then return end
    stopClock()
    if phase=="entry" then BlzFrameSetFocus(ui.edit,false) end
    hideAll()
    paCreativePrompt(nil)
    phase,intro,alive,words,queue,artworks,ratings=nil,nil,nil,nil,nil,nil,nil
end
function creativeStart(callback)
    creativeStop()
    initUI()
    serial=serial+1
    phase,intro,alive,words="entry",callback,{},{}
    for i=0,7 do
        local p=Player(i)
        alive[i]=GetPlayerSlotState(p)==PLAYER_SLOT_STATE_PLAYING and GetPlayerController(p)==MAP_CONTROL_USER and not IsPlayerObserver(p)
    end
    text(ui.edit,"")
    text(ui.status,dcText("creativeLength"))
    countdown(ENTRY,updateEntry,finishEntry)
    if live(GetPlayerId(GetLocalPlayer())) then BlzFrameSetFocus(ui.edit,true) end
end
end
