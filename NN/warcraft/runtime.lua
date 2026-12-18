-- The packager places an ASCII representation of the unmodified model
-- inside this scope. No disk access or host process at game time.
do
local pages = {
-- MODEL_PAGES
}
local size, pageSize = 179410659, 12288
local decoded, alphabet, bf = {}, {}, {}
local letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
for i=1,64 do alphabet[letters:sub(i,i)]=i-1 end
local floor, char, unpackFloat, pack = math.floor, string.char, string.unpack, string.pack
local function quartet(a,b,c,d)
    local x,y,z,t = alphabet[a],alphabet[b],alphabet[c],alphabet[d]
    return char(x*4+floor(y/16), (y%16)*16+floor(z/4), (z%4)*64+t)
end
local function page(n)
    local data = decoded[n]
    if not data then
        coroutine.yield()
        data = pages[n]:gsub("(.)(.)(.)(.)",quartet)
        assert(#data==math.min(pageSize,size-(n-1)*pageSize),"bad page")
        decoded[n],pages[n] = data,nil
        coroutine.yield()
    end
    return data
end

-- Keep offsets in Lua's integer domain. With binary32, floor(offset/pageSize)
-- can jump a page early, e.g. for "eggplant" at byte 176295928.
local function locate(offset)
    return offset // pageSize + 1, offset % pageSize + 1
end
local cursor=0
local function bytes(n)
    local p, i = locate(cursor)
    cursor=cursor+n
    assert(cursor<=size,"short model")
    if i+n-1<=pageSize then return page(p):sub(i,i+n-1) end
    return page(p):sub(i)..page(p+1):sub(1,i+n-1-pageSize)
end
function pa_openModel() cursor=0 end
function pa_readU16() local a,b=bytes(2):byte(1,2) return a*256+b end
function paSkipWeights(n) cursor=cursor+2*n end
function pa_readFloat() return (unpackFloat(">f",bytes(4))) end
function pa_readUTF()
    -- This pinned model contains only ASCII names (also valid modified UTF-8).
    local length=pa_readU16()
    local name=bytes(length)
    if #name~=length or name:find("[^ -~]") then
        error("invalid model label at byte "..(cursor-length))
    end
    return name
end
function pa_finishModel() assert(cursor==size,"trailing bytes") end
local last, data = -1,nil
function paWeight(index)
    local offset=4+2*index
    local p,i=locate(offset)
    if last~=p then data=page(p) last=p end
    local a,b=data:byte(i,i+1)
    local key=a*256+b
    local v=bf[key]
    if v==nil then
        v=unpackFloat(">f",char(a,b,0,0))
        bf[key]=v
    end
    return v
end
function pa_lowRGB(pixel) return pixel%16777216 end
function pa_trunc(x) return x<0 and math.ceil(x) or floor(x) end
function pa_trimLower(s) return (s:match("^%s*(.-)%s*$"):lower()) end
function pa_fail(s) error(s) end
pa_exp64,pa_sqrt64=math.exp,math.sqrt

local owner, timer, task, stage, taskStack, taskDepth
local budget, steps=0,0
local function message(p,text)
    DisplayTimedTextToPlayer(p,0,0,12,text)
end
function paCheckpoint()
    budget=0
    coroutine.yield()
end
function paStage(i)
    stage=i
    if i<0 then message(owner,"Classifier: preparing image and model")
    elseif i==0 then message(owner,"Classifier: patch projection")
    elseif i<=12 then message(owner,"Classifier: transformer "..i.."/12")
    else message(owner,"Classifier: scoring 1,800 categories") end
    paCheckpoint()
end
function pa_f(x)
    budget=budget+1
    if budget>=16000 then paCheckpoint() end
    return (unpackFloat("f",pack("f",x)))
end
-- Lower the independent 128-column loop emitted by Wurst into four batches.
-- Each product rounds to float before the sum, and the sum rounds again.
-- Each lane sees input rows in exactly the same order as the scalar loop.
local laneFormat = ("f"):rep(32)
function paAccumulate(z,base,w,v)
    budget=budget+128
    if budget>=16384 then paCheckpoint() end
    for k=0,127,32 do
        local b=base+k
        local p0,p1,p2,p3,p4,p5,p6,p7,p8,p9,p10,p11,p12,p13,p14,p15,p16,p17,p18,p19,p20,p21,p22,p23,p24,p25,p26,p27,p28,p29,p30,p31 =
            unpackFloat(laneFormat,pack(laneFormat,
                v*w[k+0],
                v*w[k+1],
                v*w[k+2],
                v*w[k+3],
                v*w[k+4],
                v*w[k+5],
                v*w[k+6],
                v*w[k+7],
                v*w[k+8],
                v*w[k+9],
                v*w[k+10],
                v*w[k+11],
                v*w[k+12],
                v*w[k+13],
                v*w[k+14],
                v*w[k+15],
                v*w[k+16],
                v*w[k+17],
                v*w[k+18],
                v*w[k+19],
                v*w[k+20],
                v*w[k+21],
                v*w[k+22],
                v*w[k+23],
                v*w[k+24],
                v*w[k+25],
                v*w[k+26],
                v*w[k+27],
                v*w[k+28],
                v*w[k+29],
                v*w[k+30],
                v*w[k+31]))
        z[b+0],z[b+1],z[b+2],z[b+3],z[b+4],z[b+5],z[b+6],z[b+7],z[b+8],z[b+9],z[b+10],z[b+11],z[b+12],z[b+13],z[b+14],z[b+15],z[b+16],z[b+17],z[b+18],z[b+19],z[b+20],z[b+21],z[b+22],z[b+23],z[b+24],z[b+25],z[b+26],z[b+27],z[b+28],z[b+29],z[b+30],z[b+31] =
            unpackFloat(laneFormat,pack(laneFormat,
                z[b+0]+p0,
                z[b+1]+p1,
                z[b+2]+p2,
                z[b+3]+p3,
                z[b+4]+p4,
                z[b+5]+p5,
                z[b+6]+p6,
                z[b+7]+p7,
                z[b+8]+p8,
                z[b+9]+p9,
                z[b+10]+p10,
                z[b+11]+p11,
                z[b+12]+p12,
                z[b+13]+p13,
                z[b+14]+p14,
                z[b+15]+p15,
                z[b+16]+p16,
                z[b+17]+p17,
                z[b+18]+p18,
                z[b+19]+p19,
                z[b+20]+p20,
                z[b+21]+p21,
                z[b+22]+p22,
                z[b+23]+p23,
                z[b+24]+p24,
                z[b+25]+p25,
                z[b+26]+p26,
                z[b+27]+p27,
                z[b+28]+p28,
                z[b+29]+p29,
                z[b+30]+p30,
                z[b+31]+p31))
    end
end
local function stop()
    PauseTimer(timer)
    DestroyTimer(timer)
    owner,timer,task,taskStack,taskDepth=nil,nil,nil,nil,nil
end
local function step()
    -- Editor runs enable Wurst stack traces. Keep suspended classifier frames
    -- separate from the active map callbacks that run between timer ticks.
    local stack,depth=wurst_stack,wurst_stack_depth
    if depth~=nil then wurst_stack,wurst_stack_depth=taskStack,taskDepth end
    local ok,err=coroutine.resume(task)
    if depth~=nil then
        taskStack,taskDepth=wurst_stack,wurst_stack_depth
        wurst_stack,wurst_stack_depth=stack,depth
    end
    if not ok then
        message(owner,"Classifier error: "..tostring(err))
        stop()
    elseif coroutine.status(task)=="dead" then
        stop()
    else
        steps=steps+1
        if steps%2000==0 then
            message(owner,"Classifier running: stage "..stage..", "..steps.." slices. -classify cancel to stop.")
        end
    end
end
function paCancel(p)
    if owner==p then stop() message(p,"Classification cancelled.") end
end
function paSchedule(p,job)
    if owner then message(p,"Classification already running.") return false end
    if nnBenchActive and nnBenchActive() then
        message(p,"Benchmark is running. Use -nnbench cancel to stop it.")
        return false
    end
    if not (pack and unpackFloat and coroutine and coroutine.create) then
        message(p,"Classifier needs Lua string.pack, string.unpack and coroutines.")
        return false
    end
    owner,stage,steps,budget=p,-1,0,0
    taskStack,taskDepth={},0
    task=coroutine.create(job)
    timer=CreateTimer()
    TimerStart(timer,0.004,true,step)
    return true
end
function paClassifierActive() return owner ~= nil end
end


