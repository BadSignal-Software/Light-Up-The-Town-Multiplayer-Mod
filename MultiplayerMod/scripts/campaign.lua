-- Location IDs belong to the user save. Several streets share one UWorld.
return function(api)
    local C={}
    local due,known,wanted,cheer,previous
    function C.reset()
        due,known,wanted,cheer,previous=0,nil,{},nil,nil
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
            wanted[f[1].."\t"..id]=true
        elseif f[1]=="meter" and not host and key==id and peer==id then
            local n=tonumber(f[3])
            if n and n>=0 and n<=1 then cheer=n end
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
    -- Only call Blueprint functions whose reflected signature takes no arguments.
    local function refresh(ui,method)
        ui:GetClass():ForEachFunction(function(fn)
            if fn:GetFName():ToString()==method then
                local empty=true
                fn:ForEachProperty(function() empty=false; return true end)
                if empty then ui[method](ui) end
                return true
            end
        end)
    end
    function C.travel()
        cheer,previous=nil,nil
    end
    function C.tick(now,key,peer,settled,host)
        if now<due or key=="-" then return end
        due=now+1
        local save=current()
        if not save then return end
        local have=scan(save)
        -- Seed from the host only. The guest contributes newly earned IDs.
        for entry in pairs(have) do
            if (host or known) and not (known and known[entry]) and not wanted[entry] then
                api.send("CAMP2\t"..entry)
            end
        end
        known=have
        for entry in pairs(wanted) do
            local kind,id=entry:match("^(%w+)\t(.+)$")
            if have[entry] then wanted[entry]=nil
            elseif kind=="unlock" then save:AddUnlockedLocation(id)
            elseif have["unlock\t"..id] then save:MarkLocationComplete(id) end
        end
        if not settled then previous=nil; return end
        local ui=FindFirstOf("UI_CheerMeter_v2_C")
        if not api.valid(ui) then return end
        if previous~=key then
            refresh(ui,"CheckCheer")
            previous=key
        end
        if peer~=key then return end
        local n=tonumber(ui.CurrentCheerFraction)
        if not n then return end
        if host and n>=0 and n<=1 then
            api.send("CAMP2\tmeter\t"..key.."\t"..tostring(n))
        elseif not host and cheer and math.abs(n-cheer)>0.001 then
            ui.CurrentCheerFraction=cheer
            refresh(ui,"Update_UI_Material")
        end
    end
    return C
end
