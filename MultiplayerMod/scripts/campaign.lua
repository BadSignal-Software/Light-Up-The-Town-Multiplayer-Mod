-- Location IDs belong to the user save. Several streets share one UWorld.
return function(api)
    local C={}
    local due,known,wanted,cheer,shown,joined
    local function clearMeter()
        cheer,shown,joined=nil,false,false
    end
    function C.reset()
        clearMeter()
        due,known,wanted=0,nil,{}
    end
    C.reset()
    local function name(v)
        if type(v)~="string" and v then v=v:ToString() end
        if type(v)=="string" and #v<=80 and v:match("^[%w_ %-]+$") and v~="-" and v~="None" then return v end
    end
    local function current()
        local gi=FindFirstOf("GameInstance_LUTT_C")
        if api.valid(gi) and api.valid(gi.CurrentUserSave) then return gi.CurrentUserSave end
    end
    function C.location()
        local ok,id=pcall(function() return name(current().CurrentLocation) end)
        return ok and id or "-"
    end
    function C.receive(f,host,key,peer)
        local id=name(f[2])
        if not id then return end
        if f[1]=="unlock" or f[1]=="complete" then
            wanted[f[1].."\t"..id]=wanted[f[1].."\t"..id] or { }
        elseif f[1]=="meter" and not host and key==id and peer==id then
            local n=tonumber(f[3])
            if n and n>=0 and n<=1 then cheer,shown=n,f[4]=="show" end
        end
    end
    local function scan(save)
        local result={}
        save.UnlockedLocations:ForEach(function(_,v)
            local id=name(v:get())
            if id then result["unlock\t"..id]=true end
        end)
        save.CompletedFlags:ForEach(function(_,v)
            local id=(name(v:get()) or ""):match("^Completed_(.+)$")
            if id and result["unlock\t"..id] then result["complete\t"..id]=true end
        end)
        return result
    end
    -- Copy strings before changing the array. Never retain a UE element wrapper.
    local function append(save,field,value)
        local arr=save[field]
        local copy={}
        arr:ForEach(function(_,v)
            local s=v:get()
            copy[#copy+1]=type(s)=="string" and s or s:ToString()
        end)
        assert(#copy==#arr,"partial save read")
        for _,s in ipairs(copy) do if s==value then return end end
        copy[#copy+1]=value
        save[field]=copy
    end
    function C.travel()
        clearMeter()
        due=0
    end
    local function syncMeter(key,host)
        local hud=FindFirstOf("UI_PlayerHUD_C")
        local ui
        if api.valid(hud) then
            if not hud:IsInViewport() or not hud:IsVisible() then return end
            ui=hud.UI_CheerMeter_v2
        end
        if not api.valid(ui) then return end
        local n=tonumber(ui.CurrentCheerFraction)
        if not n then return end
        if host then
            if n>=0 and n<=1 then
                local flag=ui:IsVisible() and "show" or "wait"
                joined=flag=="show"
                api.send("CAMP2\tmeter\t"..key.."\t"..tostring(n).."\t"..flag)
            end
            return
        end
        if not cheer or not shown then return end
        -- The first snapshot includes empty and full meters. Later updates
        -- leave the native completion transition alone.
        if not joined or (n<1 and cheer>0 and cheer<1) then
            if math.abs(n-cheer)>0.001 then ui.CurrentCheerFraction=cheer end
        end
        if not joined and shown then
            if not ui:IsVisible() then ui:SetVisibility(3) end -- HitTestInvisible
            joined=ui:IsVisible()
        end
    end
    function C.tick(now,key,peer,settled,host)
        if now<due or key=="-" then return end
        due=now+1
        local save=current()
        if not save then return end
        if peer==key and (settled or not joined) then
            local ok,err=pcall(syncMeter,key,host)
            if not ok and api.log then api.log("meter sync: %s",tostring(err)) end
        end
        local have=scan(save)
        -- Seed from the host only. The guest contributes newly earned IDs.
        for entry in pairs(have) do
            if (host or known) and not (known and known[entry]) and not wanted[entry] then
                api.send("CAMP2\t"..entry)
            end
        end
        known=have
        -- Let local gameplay finish first. Never dispatch a second full-cheer event.
        for entry,p in pairs(wanted) do
            local kind,id=entry:match("^(%w+)\t(.+)$")
            p.after=p.after or now+3
            if have[entry] then wanted[entry]=nil
            elseif settled and now>=p.after and (kind=="unlock" or have["unlock\t"..id]) then
                p.after=now+10
                if kind=="unlock" then append(save,"UnlockedLocations",id)
                else append(save,"CompletedFlags","Completed_"..id) end
                return
            end
        end
    end
    return C
end
