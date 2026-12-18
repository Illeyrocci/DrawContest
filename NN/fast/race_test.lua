-- Eight isolated Warcraft clients, real model, simulated UI and packet delivery.
-- Force the random draw to the heart class for this fixture only.
return function(clients)
    local function all(fn)
        for p=0,7 do fn(clients[p],p) end
    end
    local function text(cell)
        return (cell.text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
    end
    local function advance(n)
        for i=1,n do all(function(c) c.tick() end) end
    end
    local function sync(p)
        local packet=assert(table.remove(clients[p].outgoing,1))
        all(function(c)
            c.deliver(p,packet)
            c.deliver(p,packet) -- replay must not double-score
            assert(c.table.held==0)
        end)
    end
    all(function(c)
        c.draw(0,3)
        c.classify(0)
        c.race()
        assert(not c.active())
        local b,t=c.table,c.tags[9]
        assert(t.visible and t.permanent and t.text==c.word(c.expected[2]) and t.y==1020 and math.abs(t.x)<250)
        assert(#c.tags==9 and #c.instructions==1)
        local image=c.instructions[1]
        assert(image.visible and image.path=="RaceUI\\Instructions_"..c.lang..".tga" and image.w==4200 and image.h==2100)
        assert(image.x==0 and image.y==-350 and image.ox==2100 and image.oy==1050 and not image.constantHeight)
        local f=assert(io.open("NN/warcraft/RaceInstructions.txt","rb"))
        local lines={}
        for line in f:lines() do lines[#lines+1]=line:gsub("\r$","") end
        f:close()
        assert(#lines==6)
        assert(table.concat(lines," ")=="- Чтобы рисовать, выбирайте цвета, нажав на способность с иконкой свитка, или [E]. - Прочие способности помогут вам рисовать красивее и удобнее. - Если ваш рисунок определится таким же словом, как в задании, вы займете место - тем престижнее, чем быстрее это сделаете. - Чтобы сдать ваш рисунок на проверку, нажмите на кнопку в верхнем левом углу. - Написав -word, вы можете проголосовать за смену задания (нужно хотя бы половина игроков) - Написав -game, вы можете проголосовать за рестарт, с голосования за режим игры (нужно хотя бы половина игроков).")
        assert(b.held==0 and b.rows==9 and b.cols==3 and b.visible and not b.minimized)
        assert(b.title:find(t.text,1,true) and b.y<c.button.y-c.button.h)
        assert(c.button.visible and c.button.enabled and c.button.text==c.tr("check"))
        for row=1,8 do assert(text(b[row][0])=="Artist"..(row-1)) end
        c.draw(0,1)
        c.click(0)
        c.draw(2,0)
        c.click(2)
    end)
    advance(400)
    sync(0)
    sync(2)
    all(function(c)
        assert(c.places[0]==0 and c.places[2]==0)
        assert(text(c.table[1][1])==c.word(c.expected[1]) and c.tags[1].text==c.word(c.expected[1]))
        assert(text(c.table[3][1])==c.word(-1))
        c.draw(0,1)
        c.clickClear(0)
        assert(not c.tags[1].visible and text(c.table[1][1])=="—")
        for i=0,7 do
            c.draw(i,2+i%2)
            c.click(i)
            c.click(i)
            c.draw(i,0)
        end
        assert(not c.button.enabled and c.button.text==c.tr("checking"))
    end)
    advance(400)
    all(function(c)
        assert(#c.outgoing==1)
        for i=0,7 do assert(c.places[i]==0) end
    end)
    for place,slot in ipairs({5,1,7,0,2,4,3,6}) do
        sync(slot)
        all(function(c,p)
            local row=c.table[place]
            assert(c.places[slot]==place and text(row[0])=="Artist"..slot)
            assert(text(row[1])==c.word(c.expected[2]) and text(row[2])==tostring(place))
            assert(c.tags[slot+1].text==c.word(c.expected[2]))
            if p==slot then assert(not c.button.enabled and c.button.text==c.tr("done")) end
            c.click(slot)
        end)
    end
    all(function(c,p)
        local before=c.tags[9].text
        for _,cmd in ipairs({"-lang","-lang it","-lang auto"}) do
            c.send(3,cmd)
            assert(c.results[3]==nil and c.tags[9].text==before and c.tags[6].text==before)
        end
        assert(c.tags[9].text==before and text(c.table[1][1])==before)
    end)
    all(function(c)
        assert(not c.active())
        c.clickClear(5)
        c.leave(5)
        assert(c.places[5]==1 and text(c.table[1][1])==c.word(c.expected[2]))
        local old,n,previous=c.table,#c.tags,c.tags[9].text
        c.stopRace()
        assert(old.destroyed and not c.button.visible and not c.tags[9].visible)
        local image=c.instructions[1]
        assert(not image.visible)
        c.race()
        assert(c.table~=old and c.tags[9].text~=previous and #c.tags==n and c.tags[9].visible)
        for p=0,7 do assert(c.places[p]==0) end
        assert(#c.instructions==1 and c.instructions[1]==image and image.visible)
    end)
    return "Race passed on 8 clients: exact instructions, field capture, ranking, cleanup, new task, reused tags and reset places."
end
