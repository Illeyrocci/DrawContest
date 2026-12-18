-- Shared by Wurst and Lua. All iteration affecting a score has a fixed order.
do
local floor, sqrt, min, max = math.floor, math.sqrt, math.min, math.max
local SIZE, CELLS = 60, 3600
-- The 61x61 vertex lattice has room for signed displacements without row
-- wraparound. Vertical and horizontal segments occupy separate index ranges.
local ROW, H = 128, 32768

local function pixels(grid)
    if type(grid) == "number" then return PixelGrid_rgb_storage[grid] end
    local first = grid[0] ~= nil and 0 or 1
    if first == 0 and type(grid[0]) == "number" then return grid end
    local flat = {}
    if type(grid[first]) == "table" then
        for y=0,59 do
            local row = grid[first+y]
            for x=0,59 do flat[60*y+x] = row[first+x] end
        end
    else
        for i=0,3599 do flat[i] = grid[i+1] end
    end
    return flat
end

local function distance(a,b)
    local r = floor(a/65536)-floor(b/65536)
    local g = floor(a/256)%256-floor(b/256)%256
    local blue = a%256-b%256
    return sqrt(r*r+g*g+blue*blue)
end

-- Pick a single dominant border color, then exclude only exterior-connected
-- pixels. A white object inside a black outline is still part of the picture.
local function background(rgb,step)
    local counts, color, best = {}, nil, 0
    local function count(i)
        local c = rgb[i]
        local n = (counts[c] or 0)+1
        counts[c] = n
        if n>best then best,color = n,c end
    end
    local function border(fn)
        for x=0,59 do fn(x) fn(3540+x) end
        for y=1,58 do fn(60*y) fn(60*y+59) end
    end
    border(count)
    local bg, queue = {}, {}
    if best<=118 then return bg end
    local function visit(i)
        if not bg[i] and rgb[i]==color then
            bg[i] = true
            queue[#queue+1] = i
        end
    end
    border(visit)
    local k = 1
    while k<=#queue do
        if k%512==0 then step() end
        local i = queue[k]
        if i%60>0 then visit(i-1) end
        if i%60<59 then visit(i+1) end
        if i>=60 then visit(i-60) end
        if i<3540 then visit(i+60) end
        k = k+1
    end
    return bg
end

-- Connected segments share a vertex. Short components get a modest boost
-- so a large silhouette cannot drown out all the interior details.
local function weightComponents(edges, weight, step)
    local queue, total = {}, 0
    local function enqueue(e)
        if weight[e]==0 then
            weight[e] = -1
            queue[#queue+1] = e
        end
    end
    local function vertex(p)
        enqueue(p) enqueue(p-ROW) enqueue(H+p) enqueue(H+p-1)
    end
    local processed = 0
    for i=1,#edges do
        if weight[edges[i]]==0 then
            queue = {}
            enqueue(edges[i])
            local k = 1
            while k<=#queue do
                processed = processed+1
                if processed%512==0 then step() end
                local e = queue[k]
                local p = e%H
                vertex(p)
                vertex(p+(e>=H and 1 or ROW))
                k = k+1
            end
            local w = 1+16/sqrt(max(8,#queue))
            for j=1,#queue do weight[queue[j]] = w end
            total = total+#queue*w
        end
    end
    return total
end

local function contours(rgb,step)
    local ids, strength, hist = {}, {}, {}
    local peak = 0
    local function add(p,a,b)
        if a==b then return end
        local d = floor(distance(a,b))
        ids[#ids+1],strength[#ids+1] = p,d
        hist[d] = (hist[d] or 0)+1
        if d>peak then peak=d end
    end
    for y=0,59 do
        if y%10==0 then step() end
        for x=0,59 do
            local i,p = 60*y+x, ROW*y+x
            if x<59 then add(p+1,rgb[i],rgb[i+1]) end
            if y<59 then add(H+p+ROW,rgb[i],rgb[i+60]) end
        end
    end
    -- Preserve faint drawings. On highly textured images prefer strong
    -- boundaries. Keep equal strengths together, even on a checkerboard.
    local cutoff, n = min(35,max(1,floor(peak/3))), 0
    for d=peak,cutoff,-1 do
        n = n+(hist[d] or 0)
        if n>=1000 then cutoff=d break end
    end
    local edges, weight = {}, {}
    for i=1,#ids do
        if i%3000==0 then step() end
        if strength[i]>=cutoff then
            local e = ids[i]
            edges[#edges+1],weight[e] = e,0
        end
    end
    return {edges=edges, weight=weight, total=weightComponents(edges,weight,step)}
end

local function offsetXY(delta)
    local x = (delta+64)%ROW-64
    return x,(delta-x)/ROW
end

-- Vote with evenly spaced reference segments against every parallel segment.
-- Bound the pair count even if almost every neighboring pair changes color.
local function candidates(a,b,checkpoint)
    local votes, seen = {}, {}
    local step = max(1,math.ceil(#a*#b/60000))
    local work = 0
    for i=1,#a,step do
        work = work+#b
        if work>=4500 then checkpoint() work=0 end
        local p = a[i]
        for j=1,#b do
            local d = b[j]-p
            if d>=-7611 and d<=7611 then
                if not votes[d] then seen[#seen+1]=d votes[d]=0 end
                votes[d] = votes[d]+1
            end
        end
    end
    local best = {0}
    for i=1,#seen do
        if i%1500==0 then checkpoint() end
        local d = seen[i]
        if d~=0 then
            for k=2,4 do
                if not best[k] or votes[d]>votes[best[k]] then
                    table.insert(best,k,d)
                    best[5] = nil
                    break
                end
            end
        end
    end
    return best
end

local offsets = {0, -1,1,-ROW,ROW, -ROW-1,-ROW+1,ROW-1,ROW+1,
    -2,2,-2*ROW,2*ROW, -2*ROW-1,-2*ROW+1,2*ROW-1,2*ROW+1,
    -ROW-2,-ROW+2,ROW-2,ROW+2}
local credit = {[0]=1, [1]=0.8, [2]=0.65, [4]=0.35, [5]=0.25}

-- Greedy one-to-one matches, shortest distances first. Compact the list
-- of unmatched edges after each pass. No clipping of the denominator.
local function match(a,b,shift,step)
    local left, used, sum = {}, {}, 0
    local src, target = a.weight,b.weight
    local pending = a.edges
    local work = 0
    for k=1,#offsets do
        work = work+#pending
        if work>=4500 then step() work=0 end
        local d = offsets[k]
        local x,y = offsetXY(d)
        local w = credit[x*x+y*y]
        local n = 0
        for i=1,#pending do
            local p = pending[i]
            local q = p+shift+d
            if target[q] and not used[q] then
                used[q] = true
                sum = sum+w*min(src[p],target[q])
            else
                n = n+1
                left[n] = p
            end
        end
        if n==0 then break end
        for i=#left,n+1,-1 do left[i]=nil end
        pending = left
    end
    return 2*sum/(a.total+b.total)
end

local function colors(a,b,dx,dy,bg,step)
    local total, count = 0, 0
    for i=0,CELLS-1 do
        if i%900==0 then step() end
        if not bg[i] then
            count = count+1
            local x,y = i%SIZE+dx,floor(i/SIZE)+dy
            if x>=0 and x<SIZE and y>=0 and y<SIZE then
                local rgb = b[y*SIZE+x]
                if a[i]==rgb then total=total+1
                else total=total+max(0,1-distance(a[i],rgb)/200) end
            end
        end
    end
    return total/max(1,count)
end

-- Compare local contrast on a 15x15 grid. Averaging over 4x4 pixels drops
-- fine shading; measuring RGB distance preserves edges across palette changes.
local function regions(rgb,step)
    local cells = {}
    local sr,sg,sb,energy,coarse = 0.,0.,0.,0.,0.
    for y=0,14 do
        if y%5==0 then step() end
        for x=0,14 do
            local r,g,b = 0,0,0
            for v=0,3 do
                local start = 60*(4*y+v)+4*x
                for i=start,start+3 do
                    local c = rgb[i]
                    local cr,cg,cb = floor(c/65536),floor(c/256)%256,c%256
                    r,g,b = r+cr,g+cg,b+cb
                    energy = energy+cr*cr+cg*cg+cb*cb
                end
            end
            cells[y*15+x] = floor(r/16)*65536+floor(g/16)*256+floor(b/16)
            sr,sg,sb = sr+r,sg+g,sb+b
            coarse = coarse+(r*r+g*g+b*b)/16
        end
    end
    local h,v,sum = {},{},0.
    for y=0,14 do
        for x=0,14 do
            local i = 15*y+x
            h[i] = distance(cells[i-min(x,1)],cells[i+min(14-x,1)])
            v[i] = distance(cells[i-15*min(y,1)],cells[i+15*min(14-y,1)])
            sum = sum+h[i]+v[i]
        end
    end
    local mean,norm = sum/450,0.
    for i=0,224 do
        h[i],v[i] = h[i]-mean,v[i]-mean
        norm = norm+h[i]*h[i]+v[i]*v[i]
    end
    -- Independent noise keeps about 1/16 of its variance after averaging.
    -- Downweight alignments based mostly on those residual fluctuations.
    local base = (sr*sr+sg*sg+sb*sb)/CELLS
    local retained = max(0,coarse-base)/max(1e-9,energy-base)
    return {h=h,v=v,norm=sqrt(norm),signal=min(1,4*retained)}
end

-- Correlate horizontal and vertical contrasts separately. Keep the entire
-- picture in the denominator so clipping a difficult part cannot help.
local BROAD_LIMIT = 0.70
local function broadMatch(a,b,step)
    local t,d = regions(a,step),regions(b,step)
    local norm = t.norm*d.norm
    if norm<1e-9 then return 0,0,0,0 end
    local best,dx,dy,dist = 0,0,0,0
    for y=-2,2 do
        step()
        for x=-2,2 do
            local sum = 0.
            for row=max(0,-y),min(14,14-y) do
                for i=row*15+max(0,-x),row*15+min(14,14-x) do
                    local j = i+y*15+x
                    sum = sum+t.h[i]*d.h[j]+t.v[i]*d.v[j]
                end
            end
            local s,r = sum/norm,4*sqrt(x*x+y*y)
            if s>best+1e-9 or (math.abs(s-best)<1e-9 and r<dist) then
                best,dx,dy,dist = s,4*x,4*y,r
            end
        end
    end
    -- Small correlations occur by chance. Reserve full marks for fine detail.
    local shape = BROAD_LIMIT*sqrt(max(0,(best-0.12)/0.88))
    return shape*min(t.signal,d.signal),dx,dy,dist
end

local function points(shape,dist,color)
    local confidence = min(1,2*shape)
    local position = max(0,1-dist/15)
    return floor(60*shape+confidence*(20*position+20*color)+0.5)
end

-- Lua accepts flat or row-major 60x60 tables of packed 0xRRGGBB values
-- (both 0- and 1-based). Wurst passes two live PixelGrid instance IDs.
local function synchronous() end
-- Optional Lua checkpoint for timer-driven jobs. The Wurst API stays synchronous.
function scorePixelArt(reference,drawing,step)
    step = step or synchronous
    local a,b = pixels(reference),pixels(drawing)
    local same,flatA,flatB = true,true,true
    for i=0,CELLS-1 do
        if a[i]~=b[i] then same=false end
        if a[i]~=a[0] then flatA=false end
        if b[i]~=b[0] then flatB=false end
    end
    if same then return 100 end
    if flatB and b[0]==0xffffff then return 0 end
    -- A solid target has no shape or position. Score the whole canvas.
    if flatA then return floor(100*colors(a,b,0,0,{},step)+0.5) end
    if flatB then return 0 end

    local t,d = contours(a,step),contours(b,step)
    if t.total==0 or d.total==0 then return 0 end
    local shifts = candidates(t.edges,d.edges,step)
    local best,dx,dy,dist = -1,0,0,0
    for i=1,#shifts do
        local x,y = offsetXY(shifts[i])
        local s,r = match(t,d,shifts[i],step),sqrt(x*x+y*y)
        if s>best+1e-9 or (math.abs(s-best)<1e-9 and r<dist) then
            best,dx,dy,dist = s,x,y,r
        end
        if best>=1-1e-9 and dist==0 then break end
    end
    -- Random nearby matches are common on dense textures. Discount their
    -- baseline, preserving perfect matches and leaving sparse shapes alone.
    local chance = min(0.60,max(0,(sqrt(#t.edges*#d.edges)-400)/1400))
    local shape = max(0,min(1,(best-chance)/(1-chance)))
    local bg = background(a,step)
    local color = colors(a,b,dx,dy,bg,step)
    local fine = points(shape,dist,color)
    -- A single mark can dominate the normalized contrast of an empty field.
    -- Require enough contour evidence for the coarse pass to help.
    local support = min(1,#t.edges/64,#d.edges/64)
    if fine>=points(BROAD_LIMIT*support,0,1) then return fine end
    local broad,x,y,r = broadMatch(a,b,step)
    broad = broad*support
    if fine>=points(broad,r,1) then return fine end
    -- Both passes use one consistent translation for all three components.
    if dx~=x or dy~=y then color=colors(a,b,x,y,bg,step) end
    return max(fine,points(broad,r,color))
end
end
