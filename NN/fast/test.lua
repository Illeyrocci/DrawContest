-- Run against the compiled Wurst functions and embedded Lua in independent clients.
local loadClient=assert(loadfile("_build/fast-client.lua"))
local function create(id)
    local env=setmetatable({clientId=id,string=setmetatable({},{__index=string})},{__index=_G})
    return setfenv(loadClient,env)()
end
local log,clients={},{}
local codes={"en","ko","en","ru","es","fr","it","de"}
local hearts={"heart","심장","heart","сердце","corazón","coeur","cuore","Herz"}
local checks={"Check","확인","Check","Проверить","Comprobar","Vérifier","Verifica","Prüfen"}
local start=os.clock()
for p=0,7 do
    local c=create(p)
    assert(c.word(c.expected[2])==hearts[p+1] and c.tr("check")==checks[p+1])
    clients[p]=c
    for q=0,7 do
        c.draw(q,q+1)
        c.classify(q)
        c.draw(q,0)
    end
    assert(c.captures==1)
end
local ticks,packets=0,0
repeat
    ticks=ticks+1
    assert(ticks<=1250)
    for p=0,7 do
        local c=clients[p]
        c.tick()
        if #c.outgoing>0 then
            local packet=table.remove(c.outgoing,1)
            c.value=tonumber(assert(packet:match("^1:(%d+)$")))
            for q=0,7 do clients[q].deliver(p,packet) end
            packets=packets+1
        end
    end
until packets==8
for p=0,7 do
    local c=clients[p]
    assert(c.check()==9 and c.predictions==1 and #c.outgoing==0)
    for q=0,7 do
        local t=c.tags[q+1]
        assert(c.lang==codes[p+1])
        local id=clients[q].value
        assert(t.permanent and t.visible and t.text==c.localized(math.floor(id/13)-1,id%13,c.lang))
        if p==q then assert(c.results[q]:find(t.text.."  (",1,true)) end
        assert(t.x>=-9472 and t.x<=9472 and t.y>=-9728 and t.y<=9216)
        assert(t.y==clients[0].tags[q+1].y)
        for j=1,q do assert(t.x~=c.tags[j].x or t.y~=c.tags[j].y) end
    end
end
log[1]=string.format("8 clients, 8 simultaneous requests, 1 prediction/client, 64 viewer-localized labels, %d ticks",ticks)
-- All clients still have the same sync history. Run the race before solo tests.
log[#log+1]=dofile("NN/fast/race_test.lua")(clients)
clients=nil
collectgarbage()
local c=create(0)
local function request(cmd)
    start=os.clock()
    if cmd then c.send(0,cmd) else c.classify(0) end
    local n=0
    while #c.outgoing==0 do
        n=n+1
        assert(n<=1250,"five second timer budget exceeded")
        c.tick()
    end
    local packet=table.remove(c.outgoing,1)
    c.deliver(0,packet)
    c.check()
    local tag=c.tags[1]
    assert(tag.visible and c.results[0]:find(tag.text.."  (",1,true),c.results[0])
    log[#log+1]=string.format("%d ticks, %.3f s CPU, %s",n,os.clock()-start,c.results[0])
    return tag.text
end
local known={"black dog","blue heart","red heart","white dog"}
for n=1,#c.expected do
    c.draw(0,n)
    local s=request()
    c.checkField(n)
    assert(s:find(" "..c.names[c.expected[n]],1,true))
    if known[n] then assert(s==known[n]) end
end
c.draw(0,0)
assert(request()=="blank")
c.draw(0,2)
for i,ink in ipairs({0,0xffffff,0x888888,0x804020,0xff0000,0xff8000,0xffff00,0x00ff00,0x00ffff,0x0000ff,0x8000ff,0xff80cb,0xffe3c0}) do
    c.draw(0,3,ink)
    assert(request()==c.colors[i-1].." heart")
end
c.classify(0)
c.classify(0)
assert(c.results[0]:find("already"))
c.cancel(0)
c.classify(0)
for i=1,400 do c.tick() end
local stale=assert(table.remove(c.outgoing,1))
c.clear(0)
assert(not c.tags[1].visible and not c.active())
c.classify(0)
c.deliver(0,stale)
c.deliver(0,"9999:0")
c.deliver(0,"arbitrary text")
assert(c.active() and not c.tags[1].visible)
c.clear(0)
local count=c.predictions
c.classify(1)
for i=1,2001 do c.tick() end
assert(c.predictions==count and #c.outgoing==0)
c.check()
assert(request()=="beige heart")
return table.concat(log,"\n").."\nAll checks passed."
