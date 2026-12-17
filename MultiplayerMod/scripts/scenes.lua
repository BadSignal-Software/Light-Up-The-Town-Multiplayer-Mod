-- Game thread only. Never keep sequence players or pawns across ticks.
return function(api)
    local S, state = {}, {}
    -- Only mask the guest's E in the two tutorial interaction zones.
    -- A transient higher-priority mapping leaves the game's bindings intact.
    local function gate(block)
        if not block and not state.mask then return end
        local sub=FindFirstOf("EnhancedInputLocalPlayerSubsystem")
        if not api.valid(sub) then return end
        if state.mask then
            local ctx=state.mask
            if api.valid(ctx) then
                if block then return end
                sub:RemoveMappingContext(ctx,{})
            end
            state.mask=nil
        end
        if block then
            local ctx=StaticConstructObject(StaticFindObject("/Script/EnhancedInput.InputMappingContext"),sub)
            local dummy=StaticConstructObject(StaticFindObject("/Script/EnhancedInput.InputAction"),ctx)
            dummy.bConsumeInput=true
            ctx:MapKey(dummy,{KeyName=FName("E")})
            sub:AddMappingContext(ctx,1000,{})
            state.mask=ctx
        end
    end
    local function release(restore)
        local lock=state.lock
        if not lock then return end
        local pc=api.controller()
        if api.valid(pc) and pc:GetFullName()==lock.pc then
            pc:SetIgnoreMoveInput(false)
            state.lock=nil
            local pawn=pc:K2_GetPawn()
            if restore and lock.pos and api.valid(pawn) and pawn:GetFullName()==lock.pawn then
                pawn:K2_SetActorLocation(lock.pos,false,{},true)
            end
        end
    end
    local function follow(id,now)
        if state.lock then state.lock.untilTime=now+1;return end
        local pc=api.controller()
        if not api.valid(pc) then return end
        local lock={pc=pc:GetFullName(),untilTime=now+1}
        local pawn=pc:K2_GetPawn()
        if id:find("Emile") and api.valid(pawn) then
            local p=pawn:K2_GetActorLocation()
            lock.pos={X=p.X,Y=p.Y,Z=p.Z}
            lock.pawn=pawn:GetFullName()
        end
        pc:SetIgnoreMoveInput(true)
        state.lock=lock
    end
    local function garage(host,now)
        -- This build exposes AttachChildren but no callable GetComponentsByClass.
        local function walk(parent,visit,depth)
            if depth>12 or not api.valid(parent) then return end
            parent.AttachChildren:ForEach(function(_,ref)
                local child=ref:get()
                if api.valid(child) and api.valid(child:GetOwner()) and
                    child:GetOwner():GetFullName()==parent:GetOwner():GetFullName() then
                    visit(child)
                    walk(child,visit,depth+1)
                end
            end)
        end
        for _,door in ipairs(FindAllOf("BP_AnimObject_GarageDoor_C") or {}) do
            if api.valid(door) then
                local base=door:K2_GetActorLocation()
                local prefix=string.format("%.0f_%.0f_",base.X,base.Y)
                local prompts={}
                walk(door.RootComponent,function(c)
                    if c.GetClass and c:GetClass():GetFName():ToString()=="WidgetComponent" then
                        prompts[#prompts+1]=c
                        return
                    end
                    if not api.valid(c) or not api.valid(c.AttachParent) or c.Mobility~=2 then return end
                    local token=prefix..c:GetFName():ToString()
                    -- Only the sliding mesh moves. Audio component names vary by client.
                    if token~=prefix.."StaticMesh" then return end
                    local p,r=c.RelativeLocation,c.RelativeRotation
                    local v=state.doors[token]
                    state.doors[token]=nil
                    local last=state.height[token]
                    local z=p.Z
                    -- Detect a local animation before applying any arriving snapshot.
                    -- Suppress old host echoes while the guest is moving the door.
                    if last and math.abs(z-last)>0.15 then
                        if host then
                            v=nil
                        else
                            api.send(string.format("CAMP2\tgarage\tTutHome\t%s\t0\t0\t%.1f\t0\t0\t0",token,z))
                            state.await[token]=now+1.5
                        end
                    end
                    if v and not host and state.await[token] then
                        if math.abs(v[3]-z)<0.15 or now>=state.await[token] then
                            state.await[token]=nil
                        else
                            v=nil
                        end
                    end
                    if v and math.abs(v[3]-z)>0.15 then
                        c:K2_SetRelativeLocationAndRotation({X=p.X,Y=p.Y,Z=v[3]},
                            {Pitch=r.Pitch,Yaw=r.Yaw,Roll=r.Roll},false,{},true)
                        z=c.RelativeLocation.Z
                    end
                    state.height[token]=z
                    if host then
                        local data=string.format("%.1f\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f",p.X,p.Y,z,r.Pitch,r.Yaw,r.Roll)
                        if state.sent[token]~=data or state.refresh then
                            api.send("CAMP2\tgarage\tTutHome\t"..token.."\t"..data)
                            state.sent[token]=data
                        end
                    end
                end,1)
                local height=state.height[prefix.."StaticMesh"]
                if height then
                    -- Hide only this actor's floating interaction widget.
                    -- Restore only components hidden here when the door closes.
                    for _,widget in ipairs(prompts) do
                        local id=widget:GetFullName()
                        if height>270 and widget:IsVisible() then
                            widget:SetVisibility(false,false)
                            state.hidden[id]=true
                        elseif height<5 and state.hidden[id] then
                            widget:SetVisibility(true,false)
                            state.hidden[id]=nil
                        end
                    end
                end
            end
        end
    end
    function S.reset()
        pcall(gate,false)
        pcall(release,false)
        if state.changed and next(state.changed) then
            state.due=0
            pcall(S.tick,os.clock(),"-",false,nil,nil,false)
        end
        state={due=0, retry=0, clocks={}, changed={},sent={},doors={},height={},hidden={},await={},started={}}
    end
    S.reset()
    -- Both traces hold the pawn at the origin during the intro, then at
    -- this precise locked mark until Chuck takes Bean out of the barn.
    local function locked(x,y,z)
        if not x or not y or not z then return true end
        return (x*x+y*y+z*z < 4) or
            ((x+20873.9)^2+(y+10669.3)^2+(z-7297.3)^2 < 24^2)
    end
    local function interact()
        local input=FindFirstOf("EnhancedInputLocalPlayerSubsystem")
        local action=StaticFindObject("/Game/Input/IA_Interact.IA_Interact")
        if not api.valid(input) or not api.valid(action) then return false end
        local v={X=1,Y=0,Z=0}
        if input.InjectInputVectorForAction then
            input:InjectInputVectorForAction(action,v,{},{})
        else
            input:InjectInputForAction(action,{ValueType=0,Value=v},{},{})
        end
        return true
    end
    -- Tutorial_Home binds Dispatcher_InteractStart to this zero-argument
    -- level event. Calling it avoids the guest's view-dependent NPC selection.
    local function finishBarn(now)
        -- Prefer this world's live level script over the first matching object.
        local level
        if api.world then
            pcall(function()
                local a=api.world().PersistentLevel.LevelScriptActor
                if api.valid(a) and a:GetFullName():find("Tutorial_Home_C ",1,true) then level=a end
            end)
        end
        if not level then level=FindFirstOf("Tutorial_Home_C") end
        if not api.valid(level) then return "waiting for Tutorial_Home_C" end
        -- Commit before dispatch: a callback can change the map or throw after
        -- starting dialogue. Never replay it on subsequent host heartbeats.
        state.dispatched=now
        level:Interactable_DoneInBarn()
        return "sent Interactable_DoneInBarn"
    end
    function S.receive(f,host,key,peer,now)
        if key=="-" or key~=peer or key~=f[2] then return end
        if f[1]=="barn" and key=="TutHome" and not host and (f[3]=="outside" or f[3]=="leaving") then
            if not state.authorized then api.log("host authorized barn departure via %s",f[3]) end
            state.authorized=true
            state.exitUntil=now+1
            state.camera=f[3]=="leaving"
        elseif f[1]=="garage" and key=="TutHome" and f[3] and #f[3]<64 and f[3]:match("^%-?%d+_%-?%d+_StaticMesh$") then
            local v={}
            for i=1,6 do
                local a=tonumber(f[i+3])
                if not a or not (math.abs(a)<100000) then return end
                v[i]=a
            end
            if v[3]>=0 and v[3]<=275 then state.doors[f[3]]=v end
        elseif f[1]=="scene" and f[3] and f[3]:match("^LS_[%w_]+$") and #f[3]<100 then
            local t=tonumber(f[4])
            if t and t>=0 and t<7200 then
                state.clocks[f[3]]={time=t,at=now}
                if not host and key=="TutHome" and f[3]=="LS_01_CamMoveFromBarn" then
                    if not state.authorized then api.log("host authorized barn departure via camera") end
                    state.authorized,state.camera,state.exitUntil=true,true,now+1
                end
            end
        end
    end
    local function clock(player,key,now,active)
        if not api.valid(player) then return end
        if not player:IsPlaying() and not next(state.changed) and not state.pendingScene then return end
        local seq=player.Sequence
        if not api.valid(seq) then seq=player:GetSequence() end
        if not api.valid(seq) then return end
        local id=seq:GetFName():ToString()
        if not id:match("^LS_[%w_]+$") or id:match("^LS_Inactive") then return end
        local playing=player:IsPlaying()
        if active and state.pendingScene==id then
            if not playing and not state.started[id] and not player:IsPaused() then
                player:Play()
                api.log("following host scene %s",id)
            end
            if player:IsPlaying() then state.started[id]=true;follow(id,now) end
        end
        local rate=player:GetPlayRate()
        local token=player:GetFullName()
        local changed=state.changed[token]
        local slow=false
        if playing and active then
            if id=="LS_01_CamMoveFromBarn" or id=="LS_01_ReturnCamToPlayer" then
                state.departing=now+0.45
                if not state.barnCamera then
                    state.barnCamera=true
                    api.log("barn departure camera started: %s",id)
                end
            elseif id=="LS_01a_ArrivingHome" or id=="LS_01b_BarnScene" then
                state.introUntil=now+0.35
            end
            local q=player:GetCurrentTime()
            local t=q.Time.FrameNumber.Value*q.Rate.Denominator/q.Rate.Numerator
            api.send(string.format("CAMP2\tscene\t%s\t%s\t%.3f",key,id,t))
            local other=state.clocks[id]
            -- Slow only the leading instance of the same playing sequence.
            -- Never seek past dialogue cues, skip a scene or resume a pause.
            slow=other and now-other.at<0.8 and t-other.time>0.55+(now-other.at)
        end
        if changed and (not slow or math.abs(rate-0.5)>0.001) then
            if math.abs(rate-0.5)<0.001 then player:SetPlayRate(1) end
            state.changed[token]=nil
        elseif slow and rate==1 then
            player:SetPlayRate(0.5)
            state.changed[token]=true
        end
    end
    function S.tick(now,key,host,pawn,target,active)
        local hide=false
        if now>=state.due then
            state.pendingScene=nil
            for id,other in pairs(state.clocks) do
                if now-other.at>1 then
                    state.clocks[id],state.started[id]=nil,nil
                elseif active and not host and (id=="LS_HomeTutEnd" and key=="TutHome"
                    or id=="LS_EmileMeet" or id=="LS_Market_EmileStandInteraction") then
                    state.pendingScene=id
                end
            end
            if state.lock and now>state.lock.untilTime then pcall(release,true) end
            if state.mask and (not active or host or key~="TutHome") then pcall(gate,false) end
            if active and key=="TutHome" and api.controller then
                state.refresh=now>=(state.nextRefresh or 0)
                if state.refresh then state.nextRefresh=now+2 end
                local ok,err=pcall(garage,host,now)
                if not ok and not state.garageError then state.garageError=true;api.log("garage: %s",tostring(err)) end
            end
        end
        if active and key=="TutHome" and not pawn then return true end
        if active and key=="TutHome" then
            local p=pawn:K2_GetActorLocation()
            local here=locked(p.X,p.Y,p.Z)
            local there=not target or locked(target.x,target.y,target.z)
            -- Keep the proxy out of the return camera and off the shared spawn mark.
            local overlap=target and (target.x-p.X)^2+(target.y-p.Y)^2+(target.z-p.Z)^2<85^2
            if here or there or now<(state.departing or 0) then state.revealed=false end
            local camera=state.clocks.LS_01_ReturnCamToPlayer or state.clocks.LS_01_CamMoveFromBarn
            if camera and now-camera.at<0.55 then state.revealed=false
            elseif not here and not there and not overlap and now>=(state.departing or 0) then state.revealed=true end
            hide=not state.revealed
            if api.controller and now>=state.due then
                local byChuck=(p.X+17922.8)^2+(p.Y+10545.4)^2+(p.Z-7398.6)^2<350^2
                if state.pendingScene=="LS_HomeTutEnd" then
                    state.ending=true
                    -- Some maps only construct the player when the local NPC is used.
                    if byChuck and not state.started.LS_HomeTutEnd and not state.talked then
                        state.talked=true
                        pcall(interact)
                    end
                end
                local ok,err=pcall(gate,not host and ((here and p.Z>7200 and not state.authorized) or
                    (byChuck and (not state.ending or state.pendingScene=="LS_HomeTutEnd"))))
                if not ok and not state.gateError then state.gateError=true;api.log("interaction gate: %s",tostring(err)) end
            end
            if host and there and now>=state.due and now<(state.departing or 0) then
                api.send("CAMP2\tbarn\tTutHome\tleaving")
            elseif host and not here and there and now>=state.due then
                api.send("CAMP2\tbarn\tTutHome\toutside")
            end
        end
        if now>=state.due then
            state.due=now+0.25
            if active or next(state.changed) then
                for _,player in ipairs(FindAllOf("LevelSequencePlayer") or {}) do
                    local ok,err=pcall(clock,player,key,now,active)
                    if not ok and not state.warned then
                        state.warned=true
                        api.log("scene clock: %s",tostring(err))
                    end
                end
            end
        end
        -- Sample the local camera first so a manual exit, overlapping
        -- intro or repeated packet cannot start the same sequence twice.
        if active and not host and key=="TutHome" and not state.barnCamera and state.authorized then
            local pos=pawn:K2_GetActorLocation()
            local waiting=pos.Z>7200 and locked(pos.X,pos.Y,pos.Z)
                and now<(state.exitUntil or 0) and now>=(state.introUntil or 0)
                and (state.camera or (target and now-target.t<1 and not locked(target.x,target.y,target.z)))
            if waiting and state.mask then pcall(gate,false) end
            -- A dispatched Blueprint event is not confirmation. If the player
            -- is still stuck and no local camera started, use the same input
            -- path as manual E once, with the guest mapping unmasked.
            if waiting and state.attempt and now-state.attempt>=1.5 and not state.fallback and not state.mask then
                state.fallback=true
                local ok,result=pcall(interact)
                api.log("barn interact fallback: %s",tostring(ok and result or "unavailable"))
            end
            if state.dispatched then
                if waiting and not state.warnedExit and now-state.dispatched>5 then
                    state.warnedExit=true
                    api.log("barn departure camera not observed after event; manual E available")
                end
            elseif waiting and now>=state.retry then
                state.attempt=state.attempt or now
                state.retry=now+0.5
                local ok,result=pcall(finishBarn,now)
                if result~=state.lastExit then
                    state.lastExit=result
                    api.log("barn exit %s: %s",ok and "status" or "error",tostring(result))
                end
            end
        end
        return hide
    end
    return S
end
