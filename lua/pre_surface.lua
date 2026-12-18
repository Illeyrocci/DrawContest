-- Picture transport for Repeat. Only a local button click reads a local file.
-- No network data is used as a path or interpreted as a preload script.
do
local CHANNEL, COUNT, WIDTH = "DCPx", 960, 240
local FLOOR, SIDE = 5760, 240
local tileSize = FLOOR/SIDE
local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local value={}
for i=1,#alphabet do value[alphabet:byte(i)]=i-1 end
local tiles, serial, running, sync = {}, 0, nil, nil

-- The converter writes 16 bounded preload files in CustomMapData. Temporarily
-- borrow a stock tooltip as a string buffer and restore it before returning.
function dcReadPhoto(code)
    if #code~=8 or not code:match("^[0-9A-F]+$") then return nil end
    local ability=1097690227
    local saved=BlzGetAbilityTooltip(ability,0) or ""
    local parts={}
    for i=1,16 do
        BlzSetAbilityTooltip(ability,"",0)
        Preloader("DrawContest\\"..code.."\\"..i..".pld")
        local data=BlzGetAbilityTooltip(ability,0) or ""
        BlzSetAbilityTooltip(ability,saved,0)
        if #data~=14400 or data:find("[^A-Za-z0-9+/]") then return nil end
        parts[i]=data
    end
    return table.concat(parts)
end

local function stop()
    if running then
        PauseTimer(running.timer)
        DestroyTimer(running.timer)
        running=nil
    end
end

-- Limit image handle operations per tick, including on a restart or vote.
function dcClearPhoto(done,progress)
    stop()
    if #tiles==0 then
        if done then done() end
        return
    end
    local total=#tiles
    if progress then progress("photoClearing",0,total) end
    local job={timer=CreateTimer()}
    running=job
    TimerStart(job.timer,0.01,true,function()
        if running~=job then return end
        for i=#tiles,math.max(1,#tiles-959),-1 do
            if tiles[i] then
                SetImageRenderAlways(tiles[i],false)
                DestroyImage(tiles[i])
            end
            tiles[i]=nil
        end
        if progress then progress("photoClearing",total-#tiles,total) end
        if #tiles==0 then
            stop()
            if done then done() end
        end
    end)
end

function dcShowStandard(path)
    local img=CreateImage(path,FLOOR,FLOOR,0.,0.,0.,0.,FLOOR/2,FLOOR/2,0.,1)
    if img then
        SetImageConstantHeight(img,false,0.)
        SetImageRenderAlways(img,true)
    end
    return img
end

local function receive()
    local job=running
    if not job or not job.parts or GetTriggerPlayer()~=job.owner then return end
    local packet=BlzGetTriggerSyncData()
    if #packet~=248 or packet:sub(1,4)~=job.token then return end
    local index=tonumber(packet:sub(5,8):match("^%d%d%d%d$") or "")
    if not index or index<1 or index>COUNT or job.parts[index] then return end
    local block=packet:sub(9)
    if block:find("[^A-Za-z0-9+/]") then return end
    job.parts[index]=block
    job.received=job.received+1
end

-- Send only on the owner's client. Retry gaps after a pass and never change
-- the shared state based on the local send result or local filesystem.
local function send(job)
    if GetLocalPlayer()~=job.owner or not job.payload then return end
    local sent,scanned=0,0
    while sent<4 and scanned<COUNT do
        local n=job.next
        job.next=n%COUNT+1
        scanned=scanned+1
        if not job.parts[n] and job.tick-(job.last[n] or -100)>=60 then
            local part=job.payload:sub((n-1)*WIDTH+1,n*WIDTH)
            if not BlzSendSyncData(CHANNEL,job.token..string.format("%04d",n)..part) then return end
            job.last[n]=job.tick
            sent=sent+1
        end
    end
end

-- Keep the full 240x240 input for scoring. The floor starts with one tile
-- per 4x4 cell. Each subdivision (4 -> 2 -> 1) costs three more images.
local IMAGE_LIMIT = 14400
local SPLITS = math.floor((IMAGE_LIMIT-60*60)/3)
local function mean(r,g,b,n)
    return math.floor((r+n/2)/n)*65536+math.floor((g+n/2)/n)*256+math.floor((b+n/2)/n)
end

-- Rank areas by total color error if drawn as one rectangle. The error of
-- a parent is at least that of any child. Bins avoid sorting 18,000 nodes
-- in a single tick; all clients traverse cells and ties in the same order.
local function record(job,index,n,r,g,b,squares)
    local error2=squares-(r*r+g*g+b*b)/n
    local rank=math.floor(math.sqrt(error2))
    job.level[index]=rank
    job.hist[rank]=(job.hist[rank] or 0)+1
    job.peak=math.max(job.peak,rank)
end

local function decodeStrip(job,first)
    local pixels=job.pixels
    for y=first,first+3 do
        for block=0,3 do
            local s=job.parts[y*4+block+1]
            for k=0,59 do
                local a,b,c,d=s:byte(k*4+1,k*4+4)
                a,b,c,d=value[a],value[b],value[c],value[d]
                local r=a*4+math.floor(b/16)
                local g=b%16*16+math.floor(c/4)
                local blue=c%4*64+d
                pixels[y*SIDE+block*60+k]=r*65536+g*256+blue
            end
        end
    end
    for x=0,SIDE-1,4 do
        local cell=first*15+x/4
        local sr,sg,sb,ss=0,0,0,0
        for q=0,3 do
            local pos=first*SIDE+x+(q%2)*2+math.floor(q/2)*2*SIDE
            local r,g,b,s=0,0,0,0
            for i=0,3 do
                local rgb=pixels[pos+i%2+math.floor(i/2)*SIDE]
                local a,h,c=math.floor(rgb/65536),math.floor(rgb/256)%256,rgb%256
                r,g,b,s=r+a,g+h,b+c,s+a*a+h*h+c*c
            end
            local index=cell*5+q+1
            job.mean[index]=mean(r,g,b,4)
            record(job,index,4,r,g,b,s)
            sr,sg,sb,ss=sr+r,sg+g,sb+b,ss+s
        end
        job.ref[cell]=mean(sr,sg,sb,16)
        record(job,cell*5,16,sr,sg,sb,ss)
    end
end

local function chooseDetail(job)
    local free=SPLITS
    -- Skip subdivisions that buy only a nearly imperceptible color change.
    job.cutoff=11
    for rank=job.peak,12,-1 do
        local count=job.hist[rank] or 0
        if count>free then
            job.cutoff=rank
            job.tieCount,job.tieQuota,job.tie=count,free,0
            return
        end
        free=free-count
    end
end

local function split(job,index)
    local rank=job.level[index]
    if rank~=job.cutoff then return rank>job.cutoff end
    if not job.tieQuota then return false end
    -- Spread equal-priority details across the picture rather than
    -- spending the entire remaining budget on the first few rows.
    job.tie=job.tie+job.tieQuota
    if job.tie<job.tieCount then return false end
    job.tie=job.tie-job.tieCount
    return true
end

local function drawTile(t)
    local w,h=t.width*tileSize,t.height*tileSize
    -- Player tiles have a transparent rim. Photo tiles must cover the entire rectangle.
    local img=CreateImage("grid\\photo-solid.tga",w,h,0.,
        t.x*tileSize+w/2-FLOOR/2,FLOOR/2-t.y*tileSize-h/2,0.,w/2,h/2,0.,1)
    tiles[#tiles+1]=img or false
    if img then
        local rgb=t.rgb
        SetImageConstantHeight(img,false,0.)
        SetImageColor(img,math.floor(rgb/65536),math.floor(rgb/256)%256,rgb%256,255)
        SetImageRenderAlways(img,true)
    end
end

local function drawRows(job)
    local y=job.row
    local runs={}
    -- Runs with exactly the same color coalesce at no further quality cost.
    local function add(x,row,size,rgb)
        local t=runs[row]
        if t and t.rgb==rgb and t.height==size and t.x+t.width==x then
            t.width=t.width+size
        else
            if t then drawTile(t) end
            runs[row]={x=x,y=row,width=size,height=size,rgb=rgb}
        end
    end
    for x=0,SIDE-1,4 do
        local cell=y*15+x/4
        if not split(job,cell*5) then
            add(x,y,4,job.ref[cell])
        else
            for q=0,3 do
                local cx,cy=x+q%2*2,y+math.floor(q/2)*2
                local index=cell*5+q+1
                if not split(job,index) then
                    add(cx,cy,2,job.mean[index])
                else
                    for i=0,3 do
                        local px,py=cx+i%2,cy+math.floor(i/2)
                        add(px,py,1,job.pixels[py*SIDE+px])
                    end
                end
            end
        end
    end
    for row=y,y+3 do if runs[row] then drawTile(runs[row]) end end
    job.row=y+4
end

function dcTransferPhoto(owner,code,localPixels,ready,failed,progress)
    if not sync then
        sync=CreateTrigger()
        for i=0,7 do BlzTriggerRegisterPlayerSyncEvent(sync,Player(i),CHANNEL,false) end
        TriggerAddAction(sync,receive)
    end
    serial=(serial+1)%10000
    local job={owner=owner,token=string.format("%04d",serial),timer=CreateTimer(),
        parts={},received=0,next=1,last={},tick=0,payload=localPixels,
        check=1,a=1,b=0,row=0,ref={},pixels={},mean={},level={},hist={},peak=0}
    running=job
    progress("photoLoading",0,COUNT)
    TimerStart(job.timer,0.02,true,function()
        if running~=job then return end
        job.tick=job.tick+1
        if job.received<COUNT then
            if job.tick>2250 or GetPlayerSlotState(owner)~=PLAYER_SLOT_STATE_PLAYING then
                stop(); failed(); return
            end
            progress("photoLoading",job.received,COUNT)
            send(job)
            return
        end
        -- Adler-32 over ASCII, split into ticks for the game instruction limit.
        if job.check<=COUNT then
            for n=job.check,job.check+15 do
                local s=job.parts[n]
                for i=1,WIDTH do
                    job.a=(job.a+s:byte(i))%65521
                    job.b=(job.b+job.a)%65521
                end
            end
            decodeStrip(job,(job.check-1)/4)
            job.check=job.check+16
            progress("photoVerifying",job.check-1,COUNT)
            if job.check>COUNT and string.format("%04X%04X",job.b,job.a)~=code then
                stop(); failed()
            end
            return
        end
        if job.row==0 then chooseDetail(job) end
        drawRows(job)
        progress("photoDrawing",job.row,SIDE)
        if job.row==SIDE then stop(); ready(job.ref) end
    end)
end
end
