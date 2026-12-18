function BlzGetLocale() return "enUS" end
dofile("NN/fast/locale.lua")
-- Exercise the compiled color picker on independent simulated clients.
local f=assert(io.open("_build/classifier-functions.lua","rb"))
local source=f:read("*a"):gsub("\r","")
f:close()
assert(source:find("createColorPalette(__wurst_callback_onColorConfirmed)",1,true))
local functions={}
for name,body in source:gmatch("\nfunction ([%w_]+)(%(.-\nend)\n") do
    if name:find("ColorPalette") or name:find("palette") or name:find("releaseClickFocus")
        or name:match("^framehandle_") or name=="onColorConfirmed" then
        local plain=body:gsub("__wurst_safe_[%w_]-_([A-Z])","%1"):gsub("__wurst_safe_","")
        functions[#functions+1]="function "..name..plain
    end
end
local script=table.concat(functions,"\n")
local function display(rgb)
    local function q(v) return math.floor(math.floor((v*11+127)/255)*255/11+0.5) end
    return q(math.floor(rgb/65536))*65536+q(math.floor(rgb/256)%256)*256+q(rgb%256)
end
local function client(me)
    local e=setmetatable({},{__index=_G})
    local actor,clicked,event,editText
    local function noop() end
    local function localChange() assert(actor==nil or actor==me,"remote UI write") end
    for _,name in ipairs({"Target","Draft","Base","Value","Valid","SavedCount","Saved","Fields","Basic","Custom","CustomFaces","ValueButtons","ValueFaces","HueButtons"}) do
        local array={}
        if name=="SavedCount" then for i=0,7 do array[i]=0 end end
        e["ColorPalette_palette"..name]=array
    end
    e.ColorPalette_BASIC={}
    local faces, editCount = {}, 0
    e.ColorPalette_paletteRenderedPreview=-1
    e.ColorPalette_paletteRenderedBase=-1
    e.ColorPalette_paletteRenderedCustom={}
    e.Framehandle_GAME_UI={}
    e.FRAMEEVENT_CONTROL_CLICK,e.FRAMEEVENT_EDITBOX_TEXT_CHANGED,e.FRAMEEVENT_EDITBOX_ENTER=1,2,3
    e.FRAMEPOINT_TOP,e.FRAMEPOINT_TOPLEFT,e.FRAMEPOINT_CENTER,e.FRAMEPOINT_LEFT,e.FRAMEPOINT_RIGHT=1,2,3,4,5
    e.TEXT_JUSTIFY_MIDDLE,e.TEXT_JUSTIFY_LEFT,e.TEXT_JUSTIFY_CENTER=1,2,3
    e.GetPlayerId=function(p) return p end
    e.GetOwningPlayer=function(u) return u.owner end
    e.GetLocalPlayer=function() return me end
    e.GetTriggerPlayer=function() return actor end
    e.BlzGetTriggerFrame=function() return clicked end
    e.BlzGetTriggerFrameText=function() return editText end
    e.BlzGetTriggerFrameEvent=function() return event end
    e.StringCase=function(s,upper) return upper and s:upper() or s:lower() end
    e.string_trim=function(s) return s:match("^%s*(.-)%s*$") end
    e.string_startsWith=function(s,p) return s:sub(1,#p)==p end
    e.string_substring=function(s,a,b) return s:sub(a+1,b) end
    e.string_substring1=function(s,a) return s:sub(a+1) end
    e.string_length=function(s) return #s end
    e.__wurst_intDiv=function(a,b) return math.floor(a/b) end
    e.__wurst_modInt=function(a,b) return a%b end
    e.__wurst_stringConcat=function(a,b) return (a or "")..(b or "") end
    e.__wurst_callback_error=function(err) error(err) end
    e.__wurst_objectToIndex=function(u) return u end
    e.HashMap_HashMap_get=function(_,u) return u end
    e.Painter_ink_red_storage,e.Painter_ink_green_storage,e.Painter_ink_blue_storage={},{},{}
    e.Painter_setTipColor=function(u,r,g,b) u.color=r*65536+g*256+b end
    e.info=noop
    e.packColor=function(r,g,b) return r*65536+g*256+b end
    e.hexColor=function(rgb) return string.format("%06X",rgb) end
    e.CreateTrigger=function() return {actions={}} end
    e.TriggerAddAction=function(t,a) t.actions[#t.actions+1]=a end
    e.BlzTriggerRegisterFrameEvent=function(t,b,id) b.events[id]=t end
    e.BlzLoadTOCFile=function(path) assert(path=="PaletteUI\\Palette.toc"); return true end
    e.BlzCreateFrame=function(t,parent,_,context)
        assert(t=="DrawContestPaletteHit" or t=="DrawContestPaletteEdit",t)
        local frame={kind=t,parent=parent,enabled=true,events={}}
        if t=="DrawContestPaletteEdit" then e["PaletteEdit"..editCount]=frame; editCount=editCount+1
        else faces[context]={kind="face",parent=frame,events={}} end
        return frame
    end
    e.BlzGetFrameByName=function(name,context) assert(name=="DrawContestPaletteHitFace"); return faces[context] end
    e.BlzFrameSetAlpha=function(frame,alpha) assert(alpha==0); frame.alpha=alpha end
    e.BlzCreateFrameByType=function(kind,key,parent,style)
        local frame={kind=kind,parent=parent,style=style,enabled=true,events={}}
        e[key]=frame
        return frame
    end
    e.BlzFrameSetSize=function(t,w,h) assert(w>0 and h>0) t.w,t.h=w,h end
    e.BlzFrameSetAbsPoint=noop
    e.BlzFrameSetPoint=function(t,_,p,__,x,y)
        localChange()
        if t.parent==p and _==e.FRAMEPOINT_TOPLEFT then assert(x>=0 and -y>=0 and x+t.w<=p.w+0.000001 and -y+t.h<=p.h+0.000001) end
    end
    e.BlzFrameSetAllPoints=noop
    e.BlzFrameClearAllPoints=noop
    e.BlzFrameSetLevel=noop
    e.BlzFrameSetTextAlignment=noop
    e.BlzFrameSetTexture=function(t,path)
        localChange()
        assert(path:match("^PaletteUI\\.+%.blp$"),path)
        local index=tonumber(path:match("^PaletteUI\\c(%d+)%.blp$"))
        if index then
            assert(index>=0 and index<1728)
            local function q(v) return math.floor(v*255/11+0.5) end
            t.rgb=q(math.floor(index/144))*65536+q(math.floor(index/12)%12)*256+q(index%12)
        end
        t.texture=path
    end
    e.BlzFrameSetTextSizeLimit=noop
    e.BlzFrameSetEnable=function(b,v) localChange() b.enabled=v end
    e.BlzFrameGetEnable=function(b) return b.enabled end
    e.BlzFrameSetFocus=function(b,v) localChange() b.focused=v end
    e.BlzFrameSetText=function(t,s)
        localChange()
        -- No text-changed listeners may exist when refreshing editboxes.
        assert(not t.events[e.FRAMEEVENT_EDITBOX_TEXT_CHANGED])
        t.text=s

    end
    e.BlzFrameSetVisible=function(t,v) localChange() t.visible=v end
    e.BlzFrameSetVertexColor=function() error("BACKDROP tint must not be used") end
    e.BlzConvertColor=function(_,r,g,b) return r*65536+g*256+b end
    setfenv(assert(loadstring(script)),e)()
    e.init_ColorPalette()
    e.createColorPalette(e.onColorConfirmed)
    for _,array in ipairs({"Basic","Custom","Value","Hue"}) do
        local data=e["ColorPalette_palette"..((array=="Value" or array=="Hue") and array.."Buttons" or array)]
        for i,frame in pairs(data) do e["Palette"..array..i]=frame end
    end
    e.PaletteSave=e.ColorPalette_paletteAdd
    e.PaletteOkay=e.ColorPalette_paletteOkay
    e.PaletteCancel=e.ColorPalette_paletteCancel
    e.units={}
    for i=0,7 do e.units[i]={owner=i,color=0x123456} end
    e.open=function(p)
        local u=e.units[p]
        actor=p
        e.openColorPalette(u,e.paletteRed(u.color),e.paletteGreen(u.color),e.paletteBlue(u.color))
        actor=nil
    end
    e.input=function(p,b,id,s)
        actor,clicked,event,editText=p,b,id,s
        if actor==me then b.focused=true if s then b.text=s end end
        for _,a in ipairs(assert(b.events[id]).actions) do a() end
        if actor==me and id~=2 then assert(not b.focused) end
        actor=nil
    end
    e.click=function(p,key) e.input(p,e[key],1) end
    e.edit=function(p,i,s,id) e.input(p,e.ColorPalette_paletteFields[i],id or 3,s) end
    return e
end
for me=0,7 do
    local c=client(me)
    local p=c.ColorPalette_palettePanel
    assert(not p.visible)
    for i,label in ipairs({"Red component","Green component","Blue component"}) do
        assert(c["PaletteLabel"..i].text=="|cff263445"..label.."|r")
    end
    for i=0,7 do c.open(i) end
    assert(p.visible and c.PalettePreview.rgb==display(0x123456) and not c.PaletteSpectrumImage and c.ValueBorder and c.HueGradient.texture=="PaletteUI\\hue.blp")
    for i=0,7 do
        local rgb=0x10AB00+i
        c.edit(i,0,string.format("#%06x",rgb))
        assert(c.ColorPalette_paletteDraft[i]==rgb)
        c.click(i,"PaletteSave") c.click(i,"PaletteSave")
        assert(c.ColorPalette_paletteSavedCount[i]==1)
    end
    assert(c.CustomFace0.rgb==display(0x10AB00+me) and c.PaletteCustom0.enabled and not c.PaletteCustom1.enabled)
    c.edit(me,0,"#xyz123")
    assert(not c.PaletteOkay.enabled and not c.PaletteSave.enabled)
    c.click(me,"PaletteSave") c.click(me,"PaletteOkay") -- even forged invalid events cannot accept
    assert(c.units[me].color==0x123456 and p.visible)
    c.edit(me,0,"#000000")
    c.edit(me,0,"#00FF00")
    assert(c.PalettePreview.rgb==0x00FF00)
    c.click(me,"PaletteValue10")
    assert(c.PalettePreview.rgb==0)
    c.click(me,"PaletteValue0")
    assert(c.PalettePreview.rgb==0x00FF00)
    c.click(me,"PaletteValue5")
    assert(c.ColorPalette_paletteDraft[me]==0x007F00)
    c.click(me,"PaletteHue48")
    assert(c.ColorPalette_paletteDraft[me]==0x00007F)
    c.click(me,"PaletteValue0")
    assert(c.ColorPalette_paletteDraft[me]==0x0000FF)
    local hues={}
    for i=0,71 do
        c.click(me,"PaletteHue"..i)
        local rgb=c.ColorPalette_paletteDraft[me]
        assert(not hues[rgb],"duplicate hue")
        hues[rgb]=true
    end
    c.click(me,"PaletteBasic0")
    assert(c.PalettePreview.rgb==0xFFFFFF and not c.HueMarker.visible)
    c.edit(me,1,"25") c.edit(me,2,"0") c.edit(me,3,"128",3)
    assert(c.PalettePreview.rgb==display(0x190080) and c.PaletteEdit0.text=="#190080")
    c.edit(me,1,"256")
    assert(not c.PaletteOkay.enabled)
    c.click(me,"PaletteCustom0")
    assert(c.PalettePreview.rgb==display(0x10AB00+me) and c.PaletteOkay.enabled)
    c.click(me,"PaletteCancel")
    assert(not p.visible and c.units[me].color==0x123456)
    c.open(me)
    assert(c.CustomFace0.rgb==display(0x10AB00+me))
    c.click(me,"PaletteCustom0") c.click(me,"PaletteOkay")
    assert(not p.visible and c.units[me].color==0x10AB00+me)
    c.open(me)
    for i=1,24 do c.edit(me,0,string.format("%06X",i)) c.click(me,"PaletteSave") end
    assert(c.ColorPalette_paletteSavedCount[me]==24 and c.PaletteCustom23.enabled)
    for i=0,7 do if i~=me then assert(c.ColorPalette_paletteSavedCount[i]==1) end end
end
return "Color picker passed on eight simulated clients: RGB/HEX, 72 hues, brightness, private swatches, deduplication, capacity, confirm and cancel."
