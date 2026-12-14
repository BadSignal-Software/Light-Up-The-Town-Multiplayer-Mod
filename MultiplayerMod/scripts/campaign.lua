-- Location IDs belong to the user save. Several streets share one UWorld.
return function(api)
    local C={}
    local due,known,wanted,cheer,shown,joined
    local lastState,remoteState
    local function clearMeter()
        lastState,remoteState=nil,nil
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
        elseif f[1]=="meterstatus" and host and id==key and peer==key then
            local state=name(f[3])
            if state and state~=remoteState then
                remoteState=state
                if api.log then api.log("guest meter %s: %s",key,state) end
            end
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
    -- A user widget nested in a panel can be on screen without being
    -- registered as a top-level viewport widget. Prefer the live HUD child.
    local function visible(w)
        local ok,v=pcall(function() return w:GetVisibility() end)
        if ok and type(v)=="number" then return v~=1 and v~=2 end
        return w:IsVisible()
    end
    local function locate()
        local fallback
        for _,hud in ipairs(FindAllOf("UI_PlayerHUD_C") or {}) do
            if api.valid(hud) then
                local ok,child=pcall(function() return hud.UI_CheerMeter_v2 end)
                if ok and api.valid(child) and visible(hud) then
                    if hud:IsInViewport() or api.valid(hud:GetParent()) then return child end
                    fallback=child
                end
            end
        end
        for _,ui in ipairs(FindAllOf("UI_CheerMeter_v2_C") or {}) do
            if api.valid(ui) and (api.valid(ui:GetParent()) or ui:IsInViewport()) then return ui end
        end
        return fallback
    end
    local function syncMeter(key,host)
        local ui=locate()
        if not ui then return "missing" end
        local n=tonumber(ui.CurrentCheerFraction)
        if not n or n<0 or n>1 then return "invalid-fraction" end
        if host then
            local flag=visible(ui) and "show" or "wait"
            joined=flag=="show"
            api.send("CAMP2\tmeter\t"..key.."\t"..tostring(n).."\t"..flag)
            return flag
        end
        if not cheer or not shown then return "waiting" end
        if not joined or (n<1 and cheer>0 and cheer<1) then
            if math.abs(n-cheer)>0.001 then ui.CurrentCheerFraction=cheer end
        end
        if not joined then
            if not visible(ui) then ui:SetVisibility(3) end
            if ui:GetRenderOpacity()==0 then ui:SetRenderOpacity(1) end
            joined=visible(ui) and ui:GetRenderOpacity()>0
        end
        if not visible(ui) or ui:GetRenderOpacity()==0 then return "hidden" end
        return "visible"
    end
    function C.tick(now,key,peer,settled,host)
        if now<due or key=="-" then return end
        due=now+1
        local save=current()
        if not save then return end
        if peer==key and (settled or not joined) then
            local ok,result=pcall(syncMeter,key,host)
            local state=ok and result or "error"
            if state~=lastState then
                lastState=state
                if api.log then api.log("local meter %s: %s",key,tostring(result)) end
                if not host then api.send("CAMP2\tmeterstatus\t"..key.."\t"..state) end
            end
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
