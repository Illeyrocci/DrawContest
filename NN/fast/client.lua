-- One independent Lua environment per Warcraft client.
local titles,details={},{}
function BlzSetAbilityTooltip(id,s,lvl) titles[id..":"..lvl]=s end
function BlzSetAbilityExtendedTooltip(id,s,lvl) details[id..":"..lvl]=s end
dcTips()
local count=0
for id,title in pairs(titles) do
    assert(#title>0 and details[id] and #details[id]>0)
    count=count+1
end
assert(count==18 and titles["1095577657:0"]:find(dcText("clear"),1,true))
__wurst_callback_classifyCapturedField=classifyCapturedField
__wurst_callback_onBoardResult=onBoardResult
__wurst_callback_onRaceLeave=onRaceLeave
__wurst_callback_releaseClickFocus=releaseClickFocus
init_PixelArtClassifier()
init_DrawingControls()
init_DrawingRace()
local f=assert(io.open("_build/fixtures.rgb","rb"))
local images=f:read("*a")
f:close()
local function pixel(n,i)
    if n==0 then return 16777215 end
    local j=((n-1)*3600+i)*3+1
    local r,g,b=images:byte(j,j+2)
    return r*65536+g*256+b
end
local function draw(p,n,ink)
    local bg=ink==0xffffff and 0 or 0xffffff
    for i=0,3599 do
        local c=pixel(n,i)
        if ink then c=c==0xffffff and bg or ink end
        Start_tileColors[p*3600+(59-math.floor(i/60))*60+i%60]=c
    end
end
for p=0,7 do
    Start_boardOn[p]=true
    Start_boardOrigin_x[p],Start_boardOrigin_y[p]=slotColumn(p)*6336-2880,slotRow(p)*6336-2880
    for cell=0,3599 do Start_tileWhite[p*3600+cell]=p*3600+cell end
    registerClassification(p,slotColumn(p)*6336,slotRow(p)*6336-2880-576*0.45)
end
-- Check the packaged scorer with two actual compiled grid allocations and
-- field captures. Keep this outside the classifier's request counters.
if clientId==0 then
    local ref,img = PixelGrid_new_PixelGrid(),PixelGrid_new_PixelGrid()
    draw(0,2,0xff0000)
    captureField(0,ref)
    draw(0,2,0x0000ff)
    captureField(0,img)
    assert(scorePixelArt(ref,img)==80)
    draw(0,2,0xff0000)
    captureField(0,img)
    assert(scorePixelArt(ref,img)==100)
    draw(0,0)
end
-- Run the actual compiled spell callbacks and flood fill.
local function cell(p,x,y) return p*3600+y*60+x end
local function move(p,x,y)
    caster.x=Start_boardOrigin_x[p]+(x+.5)*96
    caster.y=Start_boardOrigin_y[p]+(y+.5)*96
end
local function testPaint()
    caster.owner,spellCaster=clientId,caster
    Painter_self_storage[1],Painter_painting_storage[1]=caster,true
    Painter_ink_red_storage[1],Painter_ink_green_storage[1],Painter_ink_blue_storage[1]=180,40,40
    RoundIntro_roundIntroActive=true
    onPaintToggle()
    assert(Painter_painting_storage[1],"cinematic accepted paint toggle")
    onChat()
    onFill()
    onClearBoard()
    onRaceCheck()
    RoundIntro_roundIntroActive=false
    local red=packColor(180,40,40)
    local white,black=0xffffff,0
    onPaintToggle()
    assert(not Painter_painting_storage[1] and caster.level==2)
    onPaintToggle()
    assert(Painter_painting_storage[1] and caster.level==1)
    onPaintToggle()
    for p=0,7 do draw(p,0) end
    local p=clientId
    move(p,10,10)
    assert(tileAt(caster.x,caster.y)==cell(p,10,10))
    for y=9,15 do for x=9,15 do
        if x==9 or x==15 or y==9 or y==15 then Start_tileColors[cell(p,x,y)]=black end
    end end
    onFill()
    for y=0,59 do for x=0,59 do
        local expected=white
        if x>=9 and x<=15 and y>=9 and y<=15 then
            expected=(x==9 or x==15 or y==9 or y==15) and black or red
        end
        assert(Start_tileColors[cell(p,x,y)]==expected)
        if expected==red then assert(imageColors[cell(p,x,y)]==red) end
    end end
    assert(fillRegion(cell(p,10,10),180,40,40)==0)
    draw(p,0)
    assert(fillRegion(cell(p,0,0),180,40,40)==3600)
    for i=0,3599 do
        assert(Start_tileColors[p*3600+i]==red and imageColors[p*3600+i]==red)
        assert(Start_tileColors[((p+1)%8)*3600+i]==white)
    end
    -- An isolated tile sharing only a corner or a linear-array row edge.
    for i=0,3599 do Start_tileColors[p*3600+i]=black end
    for _,xy in ipairs({{59,0},{0,1},{58,1}}) do Start_tileColors[cell(p,xy[1],xy[2])]=white end
    assert(fillRegion(cell(p,59,0),180,40,40)==1)
    assert(Start_tileColors[cell(p,0,1)]==white and Start_tileColors[cell(p,58,1)]==white)
    move(p,60,0)
    assert(tileAt(caster.x,caster.y)==-1)
    move(p,0,0)
    Start_boardOn[p]=false
    assert(tileAt(caster.x,caster.y)==-1 and fillRegion(cell(p,0,0),180,40,40)==0)
    Start_boardOn[p]=true
    assert(fillRegion(-1,180,40,40)==0 and fillRegion(8*3600,180,40,40)==0)
    for i=0,7 do draw(i,0) end
    spellCaster=nil
    onPaintToggle()
    onFill()
end
testPaint()
local function testBrush()
    spellCaster=caster
    Painter_brushRadius_storage[1]=Start_BRUSH_MIN
    assert(Start_BRUSH_MIN==1 and Start_BRUSH_MAX==5)
    local red=packColor(180,40,40)
    local white=0xffffff
    local p=clientId
    onBrushDown()
    assert(Painter_brushRadius_storage[1]==1)
    for radius=1,5 do
        assert(Painter_brushRadius_storage[1]==radius)
        if radius>1 then
            assert(caster.brushLevels[Start_BRUSH_DOWN]==radius and caster.brushLevels[Start_BRUSH_UP]==radius)
        end
        draw(p,0)
        move(p,30,30)
        stamp(caster.x,caster.y,180,40,40,radius)
        local n=0
        for y=0,59 do for x=0,59 do
            local inside=(x-30)^2+(y-30)^2<=(radius-1)^2
            assert(Start_tileColors[cell(p,x,y)]==(inside and red or white))
            if inside then
                n=n+1
                assert(imageColors[cell(p,x,y)]==red)
            end
        end end
        assert(n==({1,5,13,29,49})[radius])
        onBrushUp()
    end
    assert(Painter_brushRadius_storage[1]==5)
    -- Clip the circle at each corner, without row wrapping or touching another board.
    for _,corner in ipairs({{0,0},{59,0},{0,59},{59,59}}) do
        draw(p,0)
        move(p,corner[1],corner[2])
        stamp(caster.x,caster.y,180,40,40,5)
        for y=0,59 do for x=0,59 do
            local inside=(x-corner[1])^2+(y-corner[2])^2<=16
            assert(Start_tileColors[cell(p,x,y)]==(inside and red or white))
        end end
        for i=0,3599 do assert(Start_tileColors[((p+1)%8)*3600+i]==white) end
    end
    draw(p,0)
    move(p,60,0)
    stamp(caster.x,caster.y,180,40,40,5)
    for i=0,3599 do assert(Start_tileColors[p*3600+i]==white) end
    for radius=4,1,-1 do
        onBrushDown()
        assert(Painter_brushRadius_storage[1]==radius)
        assert(caster.brushLevels[Start_BRUSH_DOWN]==radius and caster.brushLevels[Start_BRUSH_UP]==radius)
    end
    onBrushDown()
    assert(Painter_brushRadius_storage[1]==1)
    spellCaster=nil
    onBrushUp()
    assert(Painter_brushRadius_storage[1]==1)
end
testBrush()
local client={lang=dcLang(),tr=dcText,word=raceWord,localized=localizedVerdict,tags=tags,instructions=instructionImages,results=results,draw=draw,active=paClassifierActive,
              captures=0,predictions=0,outgoing=outgoing,expected=expected,names=PixelArtClassifier_englishNames,
              colors=PixelArtClassifier_colors,clear=clearClassification}
registerRaceButton(onRaceCheck)
assert(not check.visible and check.anchor==FRAMEPOINT_TOPLEFT and check.x==0)
assert(check.y<=0.56 and check.y-check.h>0.52 and check.x+check.w<0.4)
function client.race()
    startRace()
    client.table,client.button,client.places=board,check,DrawingRace_place
    assert(board.anchor==FRAMEPOINT_TOPRIGHT and board.x>0.7 and board.y<=0.56)
end
function client.stopRace()
    stopRace()
end
local function clickControl(p,control)
    sender,clicked=p,control
    control.focused=p==clientId
    control.click.fn()
    assert(not control.focused,"Button retained keyboard focus")
    clicked=nil
end
function client.clickClear(p)
    caster.owner,spellCaster=p,caster
    onClearBoard()
    for i=0,3599 do assert(Start_tileColors[p*3600+i]==0xffffff) end
end
function client.click(p)
    clickControl(p,check)
end
function client.leave(p)
    sender=p
    leave.fn()
end
local predict,capture=paPredict,captureField
function paPredict(canvas)
    client.predictions=client.predictions+1
    return predict(canvas)
end
function captureField(p,target)
    if target and target~=Start_comparisonGrid then
        assert(p==clientId)
        client.captures=client.captures+1
    end
    capture(p,target)
end
function client.send(p,s)
    results[p],sender,message=nil,p,s
    onChat()
end
function client.classify(p)
    sender=p
    classifyField(p)
end
function client.cancel(p)
    paCancel(p)
end
String_charsetlength=#String_charset
assert(Start_ZOOM_MAX==4000 and Start_previousZoom==4000)
for _,case in ipairs({{0,2000},{1999,2000},{2000,2000},{3000,3000},{3100,3100},{4000,4000},{4100,4000}}) do
    client.send(clientId,"-zoom "..case[1])
    assert(camera[CAMERA_FIELD_TARGET_DISTANCE]==case[2])
    camera[CAMERA_FIELD_TARGET_DISTANCE]=case[1]
    enforceLocalZoom()
    assert(camera[CAMERA_FIELD_TARGET_DISTANCE]==case[2] and not zoomTransition)
end
client.send(clientId,"-zoom invalid")
client.send((clientId+1)%8,"-zoom 2500")
assert(camera[CAMERA_FIELD_TARGET_DISTANCE]==4000)
-- Simulate a client whose wheel cannot request distances above 3000.
local function sampleZoom(distance)
    camera[CAMERA_FIELD_TARGET_DISTANCE]=distance
    enforceLocalZoom()
    return camera[CAMERA_FIELD_TARGET_DISTANCE]
end
assert(sampleZoom(2800)==2800 and not zoomTransition)
assert(sampleZoom(2900)==2900 and not zoomTransition)
client.send((clientId+1)%8,"-zoom 4000")
sampleZoom(3000)
assert(zoomTransition and zoomTransition.target==4000 and zoomTransition.duration<=0.5)
for _,distance in ipairs({3000,3400,3800,4000}) do
    assert(sampleZoom(distance)==distance and zoomTransition)
end
zoomTransition=nil
assert(sampleZoom(3000)<3000 and not zoomTransition)
enforceLocalZoom()
assert(not zoomTransition)
sampleZoom(3000)
assert(zoomTransition and zoomTransition.target==4000)
client.send(clientId,"-zoom 2500")
client.send(clientId,"-zoom 3000")
enforceLocalZoom()
assert(not zoomTransition and camera[CAMERA_FIELD_TARGET_DISTANCE]==3000)
assert(sampleZoom(1800)==2000 and not zoomTransition)
assert(sampleZoom(4200)==4000 and not zoomTransition)
function client.deliver(p,data)
    sender,sync=p,data
    receiver.fn()
    refreshRaceButton()
end
function client.tick()
    ticks=ticks+1
    for _,t in ipairs(timers) do
        if t.fn and (not t.expire or t.expire<=ticks) then t.fn() end
    end
end
function client.check()
    assert(not paClassifierActive() and not timers[1].fn and #tags==8)
    for k=2,#timers do assert(timers[k].destroyed) end
    return #timers
end
function client.checkField(n)
    for i=0,3599 do
        assert(PixelGrid_rgb_storage[ClassifyCommand_localGrid][i]==pixel(n,i))
        assert(Start_tileColors[(59-math.floor(i/60))*60+i%60]==pixel(n,i))
    end
end
return client
