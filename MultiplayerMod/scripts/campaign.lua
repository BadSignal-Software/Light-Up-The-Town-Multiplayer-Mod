-- Location IDs belong to the user save. Several streets share one UWorld.
return function(api)
    local C={}
    local due,known,wanted,cheer,shown,joined
    local lastState,remoteState,lastValue,nextMeter
    local heartbeat,handshake,ready,flagDue
    local under,celebrated,pendingReward
    local function celebrate()
        if celebrated then return end
        celebrated=true
        if api.notify then api.notify("100% CHEER!") end
    end
    local function clearMeter()
        lastState,remoteState,lastValue,nextMeter=nil,nil,nil,0
        cheer,shown,joined=nil,false,false
        heartbeat,handshake,ready,flagDue=0,0,false,0
        C.unlocked,C.full=nil,false
        under,celebrated,pendingReward=false,false,nil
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
        -- Never pre-complete the host's current street from a guest HUD
        -- calculation. The host's native completion owns its coin explosion.
        if f[1]=="complete" and host and id==key and peer==key then return end
        if f[1]=="unlock" or f[1]=="complete" then
            wanted[f[1].."\t"..id]=wanted[f[1].."\t"..id] or { }
        elseif f[1]=="celebrate" and not host and id==key and peer==key then
            celebrate()
        elseif f[1]=="meterstatus" and host and id==key and peer==key then
            local state=name(f[3])
            if state and state~=remoteState then
                remoteState=state
                if state=='waiting' then nextMeter=0 end
                if api.log then api.log("guest meter %s: %s",key,state) end
            end
        elseif f[1]=="meter" and not host and key==id and peer==id then
            local n=tonumber(f[3])
            if n and n>=0 and n<=1 then
                cheer,shown=n,f[4]=="show"
                C.full=n==1 and shown
                -- A late local HUD calculation may overwrite the final frame.
                -- Recheck on the next host heartbeat, not on every game tick.
                if C.full then lastValue=nil end
            end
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
    -- Never walk parent widgets or keep Unreal objects across game ticks.
    local function locate()
        local hud=FindFirstOf("UI_PlayerHUD_C")
        if api.valid(hud) then
            local child=hud.UI_CheerMeter_v2
            if api.valid(child) then return child end
        end
        return FindFirstOf("UI_CheerMeter_v2_C")
    end
    local function visible(ui)
        return ui:IsVisible()
    end
    -- A replicated placement may update the meter without going through
    -- the local input handler. Give the native event time to run first.
    -- Do not call MarkLocationComplete, grant currency, or replay on login.
    local function finishReward(ui,key,now)
        if not pendingReward or now<pendingReward or not api.rewardSeen then return end
        local save=current()
        if not save then return end
        local done=false
        save.CompletedFlags:ForEach(function(_,v)
            if name(v:get())=="Completed_"..key then done=true end
        end)
        pendingReward=nil
        if done or api.rewardSeen() then return end
        local handler
        ui:GetClass():ForEachFunction(function(fn)
            local method=fn:GetFName():ToString()
            if method~="CheckCheerEvent" then return end
            local empty=true
            fn:ForEachProperty(function() empty=false;return true end)
            if empty then handler=method end
        end)
        if handler then
            ui[handler](ui)
        elseif api.log then api.log("No parameterless full-cheer handler on this HUD") end
    end
    local function syncMeter(key,host,now)
        if host and not remoteState then return "awaiting-guest" end
        if not host then
            if key=="Suburb01" and not C.unlocked then return "locked" end
            if not cheer or not shown then return "waiting" end
            if joined and lastValue==cheer then return "visible" end
        end
        local ui=locate()
        if not api.valid(ui) then return "missing" end
        local n=tonumber(ui.CurrentCheerFraction)
        if not n or not (n>=0 and n<math.huge) then return "invalid-fraction" end
        n=math.min(1,n)
        if host then
            -- The HUD can be faded out by the camera or reward animation.
            local flag=(visible(ui) or C.unlocked or n>=1) and "show" or "wait"
            joined=flag=="show"
            C.full=n==1 and joined
            if n<1 and joined then under=true end
            if under and C.full and not celebrated and key~="TutHome" then
                celebrate()
                api.send("CAMP2\tcelebrate\t"..key)
                pendingReward=now+1.25
            end
            if C.full then finishReward(ui,key,now) end
            if lastValue~=n or lastState~=flag or now>=heartbeat then
                api.send("CAMP2\tmeter\t"..key.."\t"..tostring(n).."\t"..flag)
                lastValue,heartbeat=n,now+1
            end
            return flag
        end
        if cheer<1 then under=true elseif under and key~="TutHome" then celebrate() end
        -- Display data only. CheckCheerEvent would run the local reward path.
        if n~=cheer then ui.CurrentCheerFraction=cheer end
        if not joined then
            if not visible(ui) then ui:SetVisibility(3) end
            if ui:GetRenderOpacity()==0 then ui:SetRenderOpacity(1) end
            joined=visible(ui) and ui:GetRenderOpacity()>0
        end
        if not joined then return "hidden" end
        lastValue=cheer
        return "visible"
    end
    function C.tick(now,key,peer,settled,host,loaded)
        if key=="-" or loaded==false then return end
        ready=ready or settled or loaded
        if key=="Suburb01" and now>=flagDue then
            flagDue=now+0.5
            local save=current()
            if save then
                local done=false
                save.CompletedFlags:ForEach(function(_,v)
                    if name(v:get())=="Has_CheerMeter" then done=true end
                end)
                C.unlocked=done
                if api.rememberCheer then api.rememberCheer(done) end
            end
        end
        -- Only the initial map rebuild gates the HUD. Ordinary throws, cable
        -- settling and save reconciliation must never hold back full cheer.
        if peer==key and ready and now>=nextMeter then
            nextMeter=now+0.09
            local ok,result=pcall(syncMeter,key,host,now)
            local state=ok and result or "error"
            if state~=lastState or (not host and state~="visible" and now>=handshake) then
                if api.log and lastState~=state then api.log("local meter %s: %s",key,tostring(result)) end
                lastState=state
                if not host then
                    handshake=now+1
                    api.send("CAMP2\tmeterstatus\t"..key.."\t"..state)
                end
            end
        end
        if now<due then return end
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
