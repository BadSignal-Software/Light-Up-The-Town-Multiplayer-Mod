-- Game thread only. Never keep sequence players or pawns across ticks.
return function(api)
    local S, state = {}, {}
    -- The tutorial uses two separate BP_InteractionTrigger actors. The button
    -- is a plane on the trigger, not a child widget of the sliding mesh.
    local function triggers(visit)
        for _,a in ipairs(FindAllOf("BP_InteractionTrigger_C") or {}) do
            if api.valid(a) and a:GetClass():GetFName():ToString()=="BP_InteractionTrigger_C" then
                visit(a,a:K2_GetActorLocation())
            end
        end
    end
    local function switch(a,block,temporary)
        local id=a:GetFullName()
        if block then
            if a.InteractionEnabled==true then
                a:ToggleInteractionEnabled(false,"LUTTNet",true)
                if temporary then state.blocked[id]=true end
            end
            if not state.off[id] then
                a:TogglePromptVisible(false)
                state.off[id]=true
            end
        elseif state.blocked[id] or state.off[id] then
            a:ToggleInteractionEnabled(true,"LUTTNet",false)
            state.blocked[id],state.off[id]=nil,nil
        end
    end
    local function tutorialGates(guest)
        triggers(function(a,p)
            if (p.X+20943)^2+(p.Y+10511)^2+(p.Z-7422)^2<90^2 then
                if guest then
                    if a.InteractionEnabled==true then switch(a,true,true) end
                elseif state.blocked[a:GetFullName()] and not state.answered then switch(a,false) end
            end
        end)
        for _,chuck in ipairs(FindAllOf("Character_Chuck_C") or {}) do
            if api.valid(chuck) and api.valid(chuck.DialogueComponent) then
                local trigger=chuck.DialogueComponent.CharacterInteractionTrigger
                if api.valid(trigger) then
                    if guest and trigger.InteractionEnabled==true then switch(trigger,true,true)
                    elseif not guest and state.blocked[trigger:GetFullName()] then switch(trigger,false) end
                end
            end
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
                walk(door.RootComponent,function(c)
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
                    if height>5 or state.opened[prefix] then
                        state.opened[prefix]=height>5 or nil
                        triggers(function(a,p)
                            if (p.X-base.X)^2+(p.Y-base.Y)^2+(p.Z-base.Z)^2<100^2 then
                                switch(a,height>5,false)
                            end
                        end)
                    end
                end
            end
        end
    end
    function S.reset()
        if state.blocked and next(state.blocked) then pcall(tutorialGates,false) end
        pcall(release,false)
        if state.changed and next(state.changed) then
            state.due=0
            pcall(S.tick,os.clock(),"-",false,nil,nil,false)
        end
        state={due=0, retry=0, clocks={}, changed={},sent={},doors={},height={},blocked={},off={},opened={},await={},started={}}
    end
    S.reset()
    -- Both traces hold the pawn at the origin during the intro, then at
    -- this precise locked mark until Chuck takes Bean out of the barn.
    local function locked(x,y,z)
        if not x or not y or not z then return true end
        return (x*x+y*y+z*z < 500^2) or
            ((x+20873.9)^2+(y+10669.3)^2+(z-7297.3)^2 < 24^2)
    end
    local function finishBarn(now)
        local level=FindFirstOf("Tutorial_Home_C")
        if not api.valid(level) then return end
        if not state.dispatched then
            state.dispatched=now
            level:Interactable_DoneInBarn()
        end
        -- Only answer the prompt belonging to this level, never inject E.
        if not state.answered and api.valid(level.DoneDecoratingWidget) then
            state.answered=true
            level:PromptAnswered(true)
            api.log("followed host barn exit")
        end
    end
    -- A distant guest may have no LevelSequencePlayer for this scene yet.
    -- Use the same manager as Convo_HomeTut_End so its director gets all
    -- the map, lighting and travel callbacks, without a second NPC choice.
    local function startEnding(now)
        local manager=FindFirstOf("BP_CinematicManager_C")
        if not api.valid(manager) then return end
        local seq=api.asset("/Game/Sequences/02_HomeTutEnd/LS_HomeTutEnd.LS_HomeTutEnd")
        if not api.valid(seq) then return end
        local settings={
            Skippable_1_1453A28D4141914AF8FA288EA9D37A66=true,
            StartOffset_4_62BAD84C44065E683F3869A87706E1FE=0,
            PlayRate_8_E869A6A54C6524AA0D4ACB9884D5BA09=1
        }
        local player=manager:PlayCinematicSequence(seq,settings,false,false,{})
        if api.valid(player) then
            if not player:IsPlaying() and not player:IsPaused() then player:Play() end
            state.started.LS_HomeTutEnd=true
            state.ending=true
            follow("LS_HomeTutEnd",now)
            api.log("started host tutorial ending through cinematic manager")
        end
    end
    function S.receive(f,host,key,peer,now)
        if key=="-" or key~=peer or key~=f[2] then return end
        if f[1]=="barn" and key=="TutHome" and not host and f[3]=="leaving" then
            if not state.authorized then api.log("host authorized barn departure via %s",f[3]) end
            state.authorized=true
            state.exitUntil=now+12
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
            if t and t>=-0.25 and t<7200 then
                state.clocks[f[3]]={time=t,at=now}
                if not host and key=="TutHome" and (f[3]=="LS_01_CamMoveFromBarn" or f[3]=="LS_01_ReturnCamToPlayer") then
                    if not state.authorized then api.log("host authorized barn departure via camera") end
                    state.authorized,state.exitUntil=true,now+12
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
            if player:IsPlaying() then
                state.started[id]=true
                if id=="LS_HomeTutEnd" then state.ending=true end
                follow(id,now)
            end
        end
        local rate=player:GetPlayRate()
        local token=player:GetFullName()
        local changed=state.changed[token]
        local slow=false
        if playing and active then
            if id=="LS_HomeTutEnd" and key=="TutHome" then
                state.endCamera=now+0.5
            elseif id=="LS_01_CamMoveFromBarn" or id=="LS_01_ReturnCamToPlayer" then
                state.departing=now+0.45
                if not state.barnCamera then
                    state.barnCamera=true
                    api.log("barn departure camera started: %s",id)
                end
            elseif id=="LS_01a_ArrivingHome" or id=="LS_01b_BarnScene" then
                state.introUntil=now+0.35
            end
            -- The opening films start during loading, before both players
            -- have connected. No remote action depends on their timecodes.
            if id=="LS_01a_ArrivingHome" or id=="LS_01b_BarnScene" then return end
            local q=player:GetCurrentTime()
            local t=q.Time.FrameNumber.Value*q.Rate.Denominator/q.Rate.Numerator
            api.send(string.format("CAMP2\tscene\t%s\t%s\t%.3f",key,id,t))
            local other=state.clocks[id]
            -- Tutorial music and dialogue use Wwise's real-time clock. A late
            -- heartbeat must never stretch the picture against that audio.
            slow=key~="TutHome" and other and now-other.at<0.8 and t-other.time>0.55+(now-other.at)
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
                    state.clocks[id]=nil
                    if id~="LS_HomeTutEnd" then state.started[id]=nil end
                elseif active and not host and (id=="LS_HomeTutEnd" and key=="TutHome"
                    or id=="LS_EmileMeet" or id=="LS_Market_EmileStandInteraction") then
                    if not state.pendingScene or id=="LS_HomeTutEnd" then state.pendingScene=id end
                end
            end
            if state.lock and (not active or now>state.lock.untilTime) then pcall(release,true) end
            if (active and key=="TutHome") or next(state.blocked) then
                local ok,err=pcall(tutorialGates,active and not host and key=="TutHome")
                if not ok and not state.gateError then state.gateError=true;api.log("tutorial gate: %s",tostring(err)) end
            end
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
            if host and state.barnCamera and now>=state.due and
                (now<(state.departing or 0) or (there and target and not here and state.refresh)) then
                api.send("CAMP2\tbarn\tTutHome\tleaving")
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
        if active and not host and key=="TutHome" then
            if state.pendingScene=="LS_HomeTutEnd" and not state.ending and now>=state.retry then
                state.retry=now+1
                local ok,err=pcall(startEnding,now)
                if not ok and not state.endError then state.endError=true;api.log("tutorial ending: %s",tostring(err)) end
            elseif not state.barnCamera and state.authorized and not state.answered and
                now<state.exitUntil and now>=(state.introUntil or 0) and now>=state.retry then
                local p=pawn:K2_GetActorLocation()
                if p.Z>7200 and locked(p.X,p.Y,p.Z) then
                    state.retry=now+0.25
                    local ok,err=pcall(finishBarn,now)
                    if not ok and not state.barnError then state.barnError=true;api.log("barn departure: %s",tostring(err)) end
                end
            end
        end
        if active and key=="TutHome" and (state.clocks.LS_HomeTutEnd or now<(state.endCamera or 0)) then hide=true end
        return hide
    end
    return S
end
