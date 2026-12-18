-- Each client runs the CNN only for its own field and syncs a compact result.
do
local ids = {
-- LABELS
}
local packed = {
-- WEIGHTS
}
local weights, decoded = {}, 0
local jobs, current = {}, nil
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local yield = coroutine.yield
local fmt = "<"..("f"):rep(32)
local count = #packed

function paCheckpoint() yield() end
function paSlot() return current.slot end
function paInput(i, rgb) current.pixels[i]=rgb end
function paClassifierActive() return next(jobs)~=nil end
function paPending(player) return jobs[GetPlayerId(player)]~=nil end
-- Use only outputs of the loaded CNN, and never repeat the previous task.
function paRaceTarget(previous)
    local excluded
    for i,id in ipairs(ids) do if id==previous then excluded=i break end end
    if not excluded or #ids<2 then return ids[GetRandomInt(1,#ids)] end
    local index=GetRandomInt(1,#ids-1)
    if index>=excluded then index=index+1 end
    return ids[index]
end

local function load()
    while decoded<count do
        local bytes=packed[decoded+1]
        local base=decoded*4096
        for i=0,4095,32 do
            local values={string.unpack(fmt,bytes,1+i*4)}
            for j=1,32 do weights[base+i+j]=values[j] end
        end
        decoded=decoded+1
        packed[decoded]=nil
        if decoded%2==0 then yield() end
    end
end

-- Sample the bounding square with a two-pixel margin, four taps per output.
local function normalize(rgb,canvas)
    if canvas<0 then canvas=16777215 end
    local r,g,b=floor(canvas/65536),floor(canvas/256)%256,canvas%256
    local ink,peak,x0,x1,y0,y1={},0,59,0,59,0
    for y=0,59 do
        for x=0,59 do
            local i=y*60+x
            local p=rgb[i]
            local v=max(abs(floor(p/65536)-r),abs(floor(p/256)%256-g),abs(p%256-b))
            ink[i]=v
            peak=max(peak,v)
            if v>32 then
                x0,x1=min(x0,x),max(x1,x)
                y0,y1=min(y0,y),max(y1,y)
            end
        end
        if y%16==15 then yield() end
    end
    if peak==0 then return nil end
    if x1<x0 then
        for i=0,3599 do
            if ink[i]>0 then
                local x,y=i%60,floor(i/60)
                x0,x1=min(x0,x),max(x1,x)
                y0,y1=min(y0,y),max(y1,y)
            end
        end
    end
    local side=max(x1-x0+1,y1-y0+1)
    local function sample(x,y)
        if x<0 or x>=60 or y<0 or y>=60 then return 0 end
        return ink[60*y+x]
    end
    local xs,ys,out={},{},{}
    for i=0,63 do
        local d=(2*i-63)*side*2
        xs[i]=floor(((x0+x1+1)*112+d)/224)
        ys[i]=floor(((y0+y1+1)*112+d)/224)
    end
    for y=0,31 do
        local a,b=ys[2*y],ys[2*y+1]
        for x=0,31 do
            local u,v=xs[2*x],xs[2*x+1]
            local sum=sample(u,a)+sample(v,a)+sample(u,b)+sample(v,b)
            out[32*y+x+1]=floor((sum*255+2*peak)/(4*peak))/255
        end
    end
    return out
end

-- CHW planes. Copy a zero border once per plane for branch-free 3x3 reads.
local function conv(input,n,channels,outputs,stride,pool,offset)
    local padded,output={},{}
    local pitch=n+2
    local pitch2=2*pitch
    for c=0,channels-1 do
        local base=c*pitch*pitch
        for j=1,pitch do
            padded[base+j]=0
            padded[base+pitch*(n+1)+j]=0
        end
        for y=0,n-1 do
            local row=base+(y+1)*pitch
            padded[row+1],padded[row+pitch]=0,0
            for x=1,n do padded[row+x+1]=input[c*n*n+y*n+x] end
        end
        if c%8==7 then yield() end
    end
    local size=floor(n/stride)
    local bias=offset+channels*outputs*9
    local plane=size*size
    local work=0
    for o=0,outputs-1 do
        local sums={}
        for i=1,plane do sums[i]=weights[bias+o] end
        for c=0,channels-1 do
            local k=offset+(o*channels+c)*9
            local a,b,d=weights[k],weights[k+1],weights[k+2]
            local e,f,g=weights[k+3],weights[k+4],weights[k+5]
            local h,j,l=weights[k+6],weights[k+7],weights[k+8]
            local pos=c*pitch*pitch+1
            local t=1
            for y=0,size-1 do
                local p=pos+y*stride*pitch
                for x=1,size do
                    sums[t]=sums[t]+a*padded[p]+b*padded[p+1]+d*padded[p+2]
                        +e*padded[p+pitch]+f*padded[p+pitch+1]+g*padded[p+pitch+2]
                        +h*padded[p+pitch2]+j*padded[p+pitch2+1]+l*padded[p+pitch2+2]
                    p=p+stride
                    t=t+1
                end
            end
            work=work+plane*9
            if work>=30000 then work=0 yield() end
        end
        if pool then
            local t=o*plane/4
            for y=0,size-1,2 do
                for x=1,size,2 do
                    local p=y*size+x
                    t=t+1
                    output[t]=max(0,sums[p],sums[p+1],sums[p+size],sums[p+size+1])
                end
            end
        else
            for i=1,plane do output[o*plane+i]=max(0,sums[i]) end
        end
    end
    yield()
    return output,bias+outputs
end

local function dense(input,outputs,offset,rectify)
    local result,n,work={},#input,0
    local bias=offset+n*outputs
    for o=1,outputs do
        local sum=weights[bias+o-1]
        local k=offset+(o-1)*n-1
        for i=1,n do sum=sum+input[i]*weights[k+i] end
        result[o]=rectify and max(0,sum) or sum
        work=work+n
        if work>=20000 then work=0 yield() end
    end
    return result,bias+outputs
end

function paPredict(canvas)
    local x=normalize(current.pixels,canvas)
    if not x then return -1 end
    load()
    local k=1
    x,k=conv(x,32,1,24,2,false,k)
    x,k=conv(x,16,24,32,1,true,k)
    x,k=conv(x,8,32,64,1,true,k)
    x,k=conv(x,4,64,96,1,false,k)
    x,k=conv(x,4,96,96,1,false,k)
    x,k=dense(x,256,k,true)
    x,k=dense(x,#ids,k,false)
    local best=1
    for i=2,#x do if x[i]>x[best] then best=i end end
    return ids[best]
end

local function say(player,text) DisplayTimedTextToPlayer(player,0,0,15,text) end
local boards, valid = {}, {}
for _,id in ipairs(ids) do valid[id]=true end
local prefix="opCNN"
local receiver, ticker
local function stop(job)
    jobs[job.slot]=nil
    PauseTimer(job.clock)
    DestroyTimer(job.clock)
    if not paClassifierActive() then PauseTimer(ticker) end
end

-- Everything that owns a Warcraft handle runs on all peers. The coroutine,
-- its workspace and the pending outbound packet exist only on the artist's PC.
function paDisplay(verdict,category,color)
    local seconds=TimerGetElapsed(current.clock)
    say(current.player,verdict.."  ("..string.format("%.2f",seconds).." "..dcText("sec")..")")
    local value=category<0 and 0 or (category+1)*13+color
    current.packet=string.format("%d:%d",current.serial,value)
end

local function tick()
    local job=jobs[GetPlayerId(GetLocalPlayer())]
    if not job then return end
    if job.task then
        local stack,depth=wurst_stack,wurst_stack_depth
        if depth~=nil then wurst_stack,wurst_stack_depth=job.stack,job.depth end
        current=job
        local ok,err=coroutine.resume(job.task)
        current=nil
        if depth~=nil then
            job.stack,job.depth=wurst_stack,wurst_stack_depth
            wurst_stack,wurst_stack_depth=stack,depth
        end
        if not ok then say(job.player,dcText("error")) end
        if not ok or coroutine.status(job.task)=="dead" then
            job.task=nil
            job.packet=job.packet or (job.serial..":error")
        end
    end
    if job.packet then
        if job.retry>0 then
            job.retry=job.retry-1
        elseif BlzSendSyncData(prefix,job.packet) then
            job.packet=nil
        else
            job.retry=60
        end
    end
end

function paRegister(player,x,y,callback)
    if not receiver then
        receiver=CreateTrigger()
        TriggerAddAction(receiver,callback)
        ticker=CreateTimer()
    end
    BlzTriggerRegisterPlayerSyncEvent(receiver,player,prefix,false)
    local tag=CreateTextTag()
    SetTextTagPermanent(tag,true)
    SetTextTagVisibility(tag,false)
    SetTextTagColor(tag,255,220,100,255)
    boards[GetPlayerId(player)]={tag=tag,x=x,y=y,serial=0}
end

function paSchedule(player,fn)
    local slot=GetPlayerId(player)
    local board=boards[slot]
    if not board then return false end
    if jobs[slot] then say(player,dcText("busy")) return false end
    board.serial=board.serial+1
    local job={slot=slot,player=player,serial=board.serial,clock=CreateTimer()}
    if not paClassifierActive() then TimerStart(ticker,0.004,true,tick) end
    jobs[slot]=job
    -- Release even if the owner disconnects or the sync message never arrives.
    TimerStart(job.clock,8,false,function()
        if jobs[slot]==job then
            stop(job)
            say(player,dcText("timeout"))
        end
    end)
    if player==GetLocalPlayer() then
        job.task=coroutine.create(fn)
        job.stack,job.depth,job.pixels,job.retry={},0,{},0
    end
    return true
end

-- Only a sync event can publish an answer. Sender identity comes from Warcraft.
-- Reject malformed, duplicate, cancelled or superseded answers.
function paReceive(player)
    local job=jobs[GetPlayerId(player)]
    if not job then return -1 end
    local packet=BlzGetTriggerSyncData()
    if not packet or #packet>20 then return -1 end
    local serial,raw=packet:match("^(%d+):(%w+)$")
    if serial~=tostring(job.serial) then return -1 end
    if raw=="error" then stop(job) return -1 end
    if #raw>5 or not raw:match("^%d+$") then return -1 end
    local value=tonumber(raw)
    if value~=0 and not valid[floor(value/13)-1] then return -1 end
    stop(job)
    return value
end

local function caption(b,verdict,height)
    -- Text tags start at their left edge. Count UTF-8 characters, with extra
    -- space for Hangul, to center the caption approximately over the board.
    local units=0
    for i=1,#verdict do
        local c=verdict:byte(i)
        if c<128 or c>=192 then units=units+(c>=224 and 2 or 1) end
    end
    local size=min(height,1.6/max(1,units))
    SetTextTagText(b.tag,verdict,size)
    SetTextTagPos(b.tag,b.x-units*size*530,b.y,12)
    SetTextTagVisibility(b.tag,true)
end

function paShow(player,verdict)
    caption(boards[GetPlayerId(player)],verdict,0.038)
end

-- Same lettering as Race, without its instructions. Allocate the same number
-- of tags on all clients, even when the fallback word is localized.
local creativeLines={}
function paCreativePrompt(text)
    if text and not creativeLines[1] then
        for i=1,4 do
            local tag=CreateTextTag()
            SetTextTagPermanent(tag,true)
            SetTextTagColor(tag,255,220,100,255)
            creativeLines[i]=tag
        end
    end
    local lines={}
    while text and #text>0 and #lines<4 do
        local width,cut,space=0,#text,nil
        for i=1,#text do
            local c=text:byte(i)
            if c<128 or c>=192 then
                width=width+(c>=224 and 2 or 1)
                if c==32 then space=i end
                if width>32 and #lines<3 then
                    cut=space and space>=i/2 and space-1 or i-1
                    break
                end
            end
        end
        lines[#lines+1]=text:sub(1,cut)
        text=text:sub(cut+1):gsub("^ +","")
    end
    for i,tag in ipairs(creativeLines) do
        if lines[i] then caption({tag=tag,x=0,y=(#lines+1-2*i)*185},lines[i],0.060)
        else SetTextTagVisibility(tag,false) end
    end
end
local racePrompt, raceInstructions
function paRacePrompt(word)
    if not racePrompt then
        racePrompt=CreateTextTag()
        SetTextTagPermanent(racePrompt,true)
        SetTextTagColor(racePrompt,255,220,100,255)
    end
    if not raceInstructions then
        -- A world-space image, not an engine-wrapped text tag. The six lines
        -- are rasterized individually and remain anchored beneath the word.
        raceInstructions=CreateImage("RaceUI\\Instructions_"..dcLang()..".tga",4200,2100,0,0,-350,0,2100,1050,0,1)
        SetImageConstantHeight(raceInstructions,false,0)
    end
    caption({tag=racePrompt,x=0,y=1020},word,0.060)
    SetImageRenderAlways(raceInstructions,true)
end
function paHideRacePrompt()
    if not racePrompt then return end
    SetTextTagVisibility(racePrompt,false)
    SetImageRenderAlways(raceInstructions,false)
end

function paCancel(player)
    local job=jobs[GetPlayerId(player)]
    if job then stop(job) say(player,dcText("cancelled")) end
end
function paClear(player)
    local slot=GetPlayerId(player)
    if jobs[slot] then stop(jobs[slot]) end
    if boards[slot] then SetTextTagVisibility(boards[slot].tag,false) end
end
end
