-- Room sandbox. Local key presses and remote rules enter through separate gates.
return function(R,api)
    local S={enabled=false}
    local serial,job,finished=0,nil,{}
    local valid,log=api.valid,api.log
    local function changed() R.revision=R.revision+1 end
    local function report(msg)
        S.status=msg
        R.notify(msg)
        changed()
    end
    local catalog=require("cheat_catalog")
    local deco,gear="OwnedDecorations","OwnedClothing"
    local sets={[deco]={},[gear]={}}
    for _,path in ipairs(catalog) do
        local field=path:find("/DS_",1,true) and deco or gear
        local shared=path:find("^/Game/Blueprints/") and (field==deco or path:find("/CL_",1,true))
        table.insert(sets[field],{path=path,shared=shared})
    end
    local function pathOf(o) return (o:GetFullName():gsub("^%S+%s+","")) end
    local function resolve(p)
        if p then
            local w=StaticFindObject(p)
            if valid(w) then return w end
        end
    end
    local function read(save,field)
        local arr=save[field]
        local copy,seen={},{}
        arr:ForEach(function(_,el)
            local v=el:get()
            if field=="Coins" or field=="SpentCoins" then
                v={A=v.A,B=v.B,C=v.C,D=v.D}
                seen[string.format("%d:%d:%d:%d",v.A,v.B,v.C,v.D)]=true
            else
                assert(valid(v),"Unresolved inventory entry")
                seen[pathOf(v)]=true
            end
            copy[#copy+1]=v
        end)
        assert(#copy==#arr,"Incomplete inventory read")
        return copy,seen
    end
    local function commit(save,field,values,expected)
        save[field]=values
        local actual,seen=read(save,field)
        assert(#actual==#values,"Count mismatch")
        for id in pairs(expected) do assert(seen[id],"Entry missing after write") end
    end
    local function coins(save)
        local values,keys=read(save,"Coins")
        local _,spent=read(save,"SpentCoins")
        local stamp=os.time()%2147483647
        local batch=math.min(job.left,48)
        for i=1,batch do
            local id,v
            repeat
                serial=serial+1
                v={A=1280660564,B=stamp,C=math.random(1,2147483646),D=serial}
                id=string.format("%d:%d:%d:%d",v.A,v.B,v.C,v.D)
            until not keys[id] and not spent[id]
            values[#values+1]=v
            keys[id]=true
        end
        commit(save,"Coins",values,keys)
        job.left=job.left-batch
        if job.left==0 then report("Added "..job.count.." coins");job=nil end
    end
    local function unlock(save,field,guest)
        local values,keys=read(save,field)
        local initial=#values
        local list=sets[field]
        if guest then
            for _,item in ipairs(list) do
                if item.shared and not keys[item.path] then return end
            end
        end
        local missing=0
        for _,item in ipairs(list) do
            local p=item.path
            if not keys[p] then
                local obj=resolve(p)
                if not obj and LoadAsset then
                    pcall(LoadAsset,p)
                    obj=resolve(p)
                end
                if valid(obj) and pathOf(obj)==p then
                    values[#values+1]=obj
                    keys[p]=true
                else
                    missing=missing+1
                    log("Unavailable "..p)
                end
            end
        end
        if #values>initial then commit(save,field,values,keys) end
        finished[field]=missing==0
        report((field==deco and "Decorations " or "Clothing ")..(#list-missing).."/"..#list)
    end
    local B=require("bindings")(api.base,changed,R.notify)
    local rules=require("session_rules")(api,catalog,report)
    local flight=require("cheat_flight")(report,log)
    local detail=require("cheat_detail")(report,log)
    local marks=require("pings")(api)
    S.keys,S.marks,S.support=B,marks,rules
    S.times={"auto","day","evening","night","snowy"}
    local speeds={1,1.25,1.5,2,.75}
    local function initial()
        return {shop=false,lights=false,speed=1,sky="auto",auto=false,follow=false}
    end
    S.rules=initial()
    local world,queued,summon,travelAt,expires,signature,lastRole,session
    local nextSend,nextFollow,lastSummon=0,0,0
    local function off()
        S.enabled,S.quick,S.rules=false,false,initial()
        B.open=false
        job,queued,summon,travelAt,expires,signature=nil,nil,nil,nil,nil,nil
        finished={}
        flight.reset()
        if detail.label():match("^ON") then detail.toggle() end
        rules.reset()
        nextSend=0
        changed()
    end
    function S.owner()
        return R.role=="host" and R.phase~="idle" and R.phase~="connecting" and R.phase~="retry"
            and (R.phase~="playing" or api.host())
    end
    function S.toggle()
        if R.phase=="idle" then
            S.draft=not S.draft
            changed()
            return
        end
        if not S.owner() then return end
        if S.enabled then off() else S.enabled=true;nextSend=0;changed() end
    end
    local function sync(now)
        if not S.owner() or not api.linked() or now<nextSend then return end
        local r=S.rules
        api.send(table.concat({"CAMP2","sandbox","1",S.enabled and "1" or "0",
            r.shop and "1" or "0",r.lights and "1" or "0",r.speed,r.sky,
            r.auto and "1" or "0",r.follow and "1" or "0"},"\t"))
        nextSend=now+2
    end
    local function allowed(v,list)
        for i,n in ipairs(list) do if v==n then return i end end
    end
    local function cycle(v,list) return list[allowed(v,list)%#list+1] end
    function S.receive(f,now,map,peer)
        if not R.inSession() or not api.linked() then return end
        if f[1]=="ping" then return marks.receive(f,map,peer,now) end
        if R.role~="join" or api.host() then return end
        if f[1]=="sandbox" and #f==9 and f[2]=="1" then
            for _,i in ipairs({3,4,5,8,9}) do if f[i]~="0" and f[i]~="1" then return end end
            if not allowed(tonumber(f[6]),speeds) or not allowed(f[7],S.times) then return end
            local sig=table.concat(f,"|")
            expires=now+8
            if sig==signature then return end
            if S.enabled~=(f[3]=="1") then R.notify(f[3]=="1" and "Host enabled cheats" or "Host disabled cheats") end
            if f[3]=="0" then off()
            else
                S.enabled=true
                S.rules={shop=f[4]=="1",lights=f[5]=="1",speed=tonumber(f[6]),sky=f[7],
                    auto=f[8]=="1",follow=f[9]=="1"}
                if not S.rules.follow then finished={} end
                changed()
            end
            signature=sig
        elseif f[1]=="summon" and #f==5 and S.enabled and expires and now<expires
            and now>=lastSummon and f[2]==peer and peer~="-" then
            local pos=marks.point(f[3],f[4],f[5])
            if pos then
                summon={map=peer,point=pos,expires=now+45}
                lastSummon=now+2
                report("Host summoned the party")
            end
        end
    end
    function S.labels() return flight.labels() end
    function S.detail() return detail.label() end
    function S.request(i,value)
        if not S.owner() or not R.inSession() or not S.enabled then return end
        if queued or not B.rows[i] or i<3 then return end
        if value and (i~=23 or not allowed(value,S.times)) then return end
        queued={i=i,value=value,ticket=R.ticket,world=R.world}
    end
    local function action(i,value,save,p,now,map)
        local r=S.rules
        if i==3 or i==15 or i==16 then
            if job then return report("Coin grant in progress") end
            local n=i==15 and 100 or i==16 and 1000 or 999
            job={left=n,count=n}
        elseif i==4 then r.auto=not r.auto
        elseif i==5 or i==6 then unlock(save,i==5 and deco or gear,false)
        elseif i==7 then r.follow=not r.follow;finished={}
        elseif i==11 then detail.toggle()
        elseif i>=8 and i<=14 then flight.tick(i-2)
        elseif i==17 then api.fill(map)
        elseif i==18 then
            if not api.linked() then return report("Waiting for a friend") end
            local a=p:K2_GetActorLocation()
            nextSend=0
            sync(now)
            api.send(string.format("CAMP2\tsummon\t%s\t%.1f\t%.1f\t%.1f",map,a.X,a.Y,a.Z))
            report("Summon sent")
        elseif i==19 then
            if not rules.towns(save,p) then
                travelAt=now+30
                report("Open your map to read the towns")
            end
        elseif i==20 then r.shop=not r.shop
        elseif i==21 then r.lights=not r.lights
        elseif i==22 then r.speed=cycle(r.speed,speeds)
        elseif i==23 then r.sky=value or cycle(r.sky,S.times) end
        nextSend=0
        changed()
    end
    -- Called by the existing game-thread menu timer, including while paused.
    function S.tick(now,menu,inControls)
        if not inControls and B.capture then B.cancel() end
        if R.phase=="idle" then
            if lastRole then off();marks.clear() end
            lastRole,world,session=nil,nil,nil
        elseif R.role=="host" or R.role=="join" then
            if lastRole~=R.role or (world and R.world~="-" and world~=R.world) then
                off()
                marks.clear()
                S.enabled=R.role=="host" and not lastRole and S.draft==true or false
                S.draft=false
                S.status=nil
                lastRole=R.role
            end
            if R.world~="-" then world=R.world end
        end
        if detail.due() then detail.step() end
        local input=B.take()
        if not R.inSession() then
            if session then
                -- Preserve the room switch when a solo host admits a guest.
                local keep=R.role=="host" and R.world==world and S.enabled and
                    (R.phase=="loading" or R.phase=="ask" or R.phase=="lobby" or R.phase=="ready")
                off();marks.clear();session=nil
                S.enabled=keep or false
            end
            return
        end
        if session and session~=R.ticket then
            if R.role=="join" then off() end
            marks.clear()
            nextSend=0
        end
        session=R.ticket
        if R.role=="join" and S.enabled and (not api.linked() or not expires or now>expires) then off() end
        if input==1 and not menu then S.quick=not S.quick end
        if menu then S.quick=false end
        B.open=S.quick or inControls
        if input and input>2 and not menu then S.request(input) end
        sync(now)
        if not (S.enabled or input==2) then return end
        local map,p,blocked=api.player()
        if not valid(p) or not map or map=="-" or blocked then
            queued=nil
            return
        end
        if input==2 and not menu and api.linked() then marks.ping(map,now) end
        if not S.enabled then return end
        local gi=FindFirstOf("GameInstance_LUTT_C")
        local save=valid(gi) and gi.CurrentUserSave
        if not valid(save) then return end
        local q=queued
        queued=nil
        if S.owner() then
            if q and q.ticket==R.ticket and q.world==R.world then action(q.i,q.value,save,p,now,map) end
            if flight.active() then flight.tick() end
            if job then coins(save) end
            if S.rules.auto then api.fill(map) end
            if travelAt and (now>travelAt or rules.towns(save,p)) then travelAt=nil end
            sync(now)
        elseif summon then
            if now>summon.expires then summon=nil;report("Summon expired")
            elseif rules.summon(summon,p,map) then summon=nil end
        end
        if S.rules.follow and now>=nextFollow then
            nextFollow=now+1
            for _,field in ipairs({deco,gear}) do
                if not finished[field] then unlock(save,field,true) end
            end
        end
        rules.update(S.rules,p,now,map)
    end
    function S.fail(err)
        off()
        log("Multiplayer controls: "..tostring(err))
        report("Controls stopped safely. Check UE4SS.log")
    end
    return S
end
