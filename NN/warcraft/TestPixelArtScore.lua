-- Run from the project root with Lua 5.1+.
dofile("lua/pre_score.lua")
local white,black,red,blue = 0xffffff,0,0xff0000,0x0000ff
local function grid(f)
    local out = {}
    for y=0,59 do
        for x=0,59 do out[60*y+x]=f(x,y) end
    end
    return out
end
local function solid(c) return grid(function() return c end) end
local function move(a,dx,dy,bg)
    return grid(function(x,y)
        x,y = x-dx,y-dy
        if x<0 or y<0 or x>=60 or y>=60 then return bg or white end
        return a[y*60+x]
    end)
end
local function scene(dx,dy,ink,omit,eye)
    return grid(function(x,y)
        if (x-15)^2+(y-15)^2<=64 then
            if eye and (x-15)^2+(y-15)^2<=eye^2 then return white end
            return ink
        end
        if x>=33 and x<=46 and y>=10 and y<=21 then return ink end
        if x>=11 and x<=18 and y>=34 and y<=49 then return ink end
        if y>=31 and y<=45 and math.abs(x-30)<=(y-30)/2 then return ink end
        if not omit and (x-45-dx)^2+(y-42-dy)^2<=25 then return ink end
        return white
    end)
end
local function noise(seed)
    return grid(function()
        seed = seed*16807%2147483647
        return seed%16777216
    end)
end
local a = scene(0,0,red)
local b = scene(0,0,blue)
local random = noise(23)
local checker = grid(function(x,y) return (x+y)%2==0 and red or white end)
local function rows(a)
    local out = {}
    for y=0,59 do
        out[y+1] = {}
        for x=0,59 do out[y+1][x+1]=a[60*y+x] end
    end
    return out
end
local cases = 0
local function check(label,ref,img,lo,hi)
    local score = scorePixelArt(ref,img)
    assert(score==math.floor(score) and score>=lo and score<=(hi or lo),label.." scored "..score)
    cases=cases+1
    return score
end
check("five objects",a,scene(0,0,red),100)
check("recolor",a,b,80)
check("translation",a,move(a,-6,0),92)
check("translation XY",a,move(a,6,8),87)
check("clipped top",a,move(a,6,-8),60,86)
check("translation + recolor",a,move(b,-6,0),72)
check("moving one object",a,scene(2,-8,red),60,98)
check("missing object",a,scene(0,0,red,true),60,98)
check("distorted hole",scene(0,0,red,false,2),scene(0,0,red,false,5),60,98)
check("blank",a,solid(white),0)
check("solid over objects",a,solid(blue),0)
check("solid target",solid(red),solid(blue),0)
check("solid near",solid(red),solid(0xfe0100),99)
check("white target",solid(white),solid(white),100)
check("abstract",random,rows(random),100)
check("different noise",random,noise(83),0,35)
check("noise vs drawing",a,random,0,35)
local function binary(seed)
    local n = noise(seed)
    return grid(function(x,y) return n[y*60+x]%2==0 and black or white end)
end
check("unrelated binary patterns",binary(31),binary(52),0,40)
check("different density",checker,binary(31),0,50)
check("checker recolor",checker,grid(function(x,y) return (x+y)%2==0 and blue or black end),80)
check("flat one-based",a,{(table.unpack or unpack)(a,0,3599)},100)
local point = grid(function(x,y) return x==3 and y==3 and black or white end)
check("large shift",point,move(point,53,53),80)
check("low contrast",scene(0,0,0xf4f4f4),move(scene(0,0,0xf4f4f4),6,0),92)
-- A textured reference and a hand-drawn copy with a flatter palette,
-- wider face, larger eyes and a slightly displaced nose.
local function portrait(x,y,rough)
    local function oval(cx,cy,w,h)
        return ((x-cx)/w)^2+((y-cy)/h)^2<1
    end
    if oval(24,28,rough and 20 or 18,24) then
        if oval(17,22,rough and 4 or 3,3) or oval(31,22,rough and 4 or 3,3) then return 0x302237 end
        if oval(rough and 26 or 24,31,3,8) then return rough and 0xff0000 or 0xc22b53 end
        if oval(24,41,7,2) then return 0x6a3422 end
        if oval(24,32,14,18) then return rough and 0xffffff or 0xc3bdb5 end
        return rough and 0x875400 or 0x68462c
    end
    return rough and 0x55ad45 or 0x466841
end
local textured = grid(function(x,y)
    local shade = (random[y*60+x]%43)-21
    return portrait(x,y,false)+shade*0x010101
end)
local sketch = grid(function(x,y) return portrait(x,y,true) end)
local roughScore = check("simplified portrait",textured,sketch,40,85)
check("offset portrait",textured,move(sketch,4,0,sketch[0]),30,roughScore)
check("portrait vs empty",textured,solid(white),0)
check("portrait vs dot",textured,point,0,10)
check("portrait vs noise",textured,noise(71),0,20)
check("portrait vs scribble",textured,grid(function(x,y)
    return math.abs(y-30-20*math.sin(x/4))<2 and black or white
end),0,20)
PixelGrid_rgb_storage = {[7]=a,[13]=b}
check("Wurst grids",7,13,80)
for i=0,3599 do assert(a[i]==(b[i]==white and white or red)) end
return "Pixel art score: "..cases.." checks passed"
