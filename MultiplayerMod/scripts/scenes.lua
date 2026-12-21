-- Game thread only. Never keep sequence players or pawns across ticks.
return function(api)
    local S, state = {}, {}
    local function openingScene(id)
        return id=="LS_01a_ArrivingHome" or id=="LS_01b_BarnScene"
    end
    local function seconds(player)
        local q=player:GetCurrentTime()
        return (q.Time.FrameNumber.Value+(tonumber(q.Time.SubFrame) or 0))*q.Rate.Denominator/q.Rate.Numerator
    end
    -- These two shots run on each PC before the room handshake can finish.
    -- Compare picture progress with local elapsed time only. Never chase a
    -- network timestamp, seek across dialogue events or restart Wwise tracks.
    local film,nextSample,inOpening=nil,0,false
    local function restoreRate(player)
        if film and film.rate and math.abs(player:GetPlayRate()-film.rate)<0.001 then
            player:SetPlayRate(1)
        end
        film=nil
    end
    local function checkOpening(player,id,now)
        local token=player:GetFullName()
        if film and film.token~=token then film=nil end
        if film and film.id~=id then restoreRate(player) end
        local rate=player:GetPlayRate()
        local t=seconds(player)
        if math.abs(rate-(film and film.rate or 1))>0.001 then
            -- Another system has taken control of this player.
            film=nil
            return
        end
        if not film then
            film={id=id,token=token,origin=now-t,stamp=now,t=t}
            api.log("intro timing %s at %.2fs",id,t)
            return
        end
        local elapsed,advanced=now-film.stamp,t-film.t
        film.stamp,film.t=now,t
        -- A pause, seek, skip or long loading break starts a new comparison.
        if advanced<=0 or elapsed>1.5 or math.abs(advanced-elapsed)>0.65 then
            restoreRate(player)
            return
        end
        local drift=now-film.origin-t
        if film.rate then
            if math.abs(drift)<0.035 or (film.rate-1)*drift<=0 or now-film.since>12 then
                api.log("intro timing %s returned to normal (offset %.3fs)",id,drift)
                restoreRate(player)
            end
        elseif math.abs(drift)<0.095 then
            film.offset=nil
        elseif film.offset and drift*film.offset>0 then
            -- Correct sustained drift gradually. The local clock stays in
            -- charge across the handshake and ordinary frame jitter is ignored.
            local speed=drift>0 and 1.04 or 0.96
            player:SetPlayRate(speed)
            film.rate,film.since=speed,now
            api.log("intro timing %s offset %.3fs, rate %.2f",id,drift,speed)
        else
            film.offset=drift
        end
    end
    function S.opening(now,enabled)
        if not enabled and not film then inOpening=false;return false end
        if enabled and now<nextSample then return inOpening end
        inOpening=false
        nextSample=now+0.2
        local manager=FindFirstOf("BP_CinematicManager_C")
        local player=api.valid(manager) and manager.CurrentSequencePlayer or nil
        if not api.valid(player) then film=nil;return false end
        local seq=player.Sequence
        if not api.valid(seq) then seq=player:GetSequence() end
        local id=api.valid(seq) and seq:GetFName():ToString()
        if not openingScene(id) then
            if film and film.token==player:GetFullName() then restoreRate(player) end
            film=nil
            return false
        end
        if not enabled or not player:IsPlaying() then
            if film and film.token==player:GetFullName() then restoreRate(player) end
            film=nil
            return false
        end
        checkOpening(player,id,now)
        inOpening=true
        state.introUntil=now+0.35
        return true
    end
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
    local function tutorialGates(guest,tutorial)
        if tutorial or not guest then triggers(function(a,p)
            if (p.X+20943)^2+(p.Y+10511)^2+(p.Z-7422)^2<90^2 then
                if guest then
                    if a.InteractionEnabled==true then switch(a,true,true) end
                elseif state.blocked[a:GetFullName()] and not state.barnCamera then switch(a,false) end
            end
        end) end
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
        local lock={pc=pc:GetFullName(),untilTime=now+1,id=id}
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
    -- Only the tutorial director offers this override during a cinematic.
    -- Let the host use the normal input path. Mirror the two decisions
    -- separately so a slow guest still runs MapOpened before the click.
    local function mapWidget(pawn)
        local map=pawn.MapRef
        if api.valid(map) and api.valid(map.MapWidget) then return map.MapWidget end
    end
    local function prompt(m,hide)
        local director=FindFirstOf("LS_HomeTutEnd_DirectorBP_C")
        if not api.valid(director) then return end
        local tip=director.MapTut
        if not api.valid(tip) then return end
        if hide and not m.tip then
            local opacity=tip:GetRenderOpacity()
            if type(opacity)~="number" then return end
            m.tip,m.opacity=tip:GetFullName(),opacity
            tip:SetRenderOpacity(0)
        elseif not hide and m.tip==tip:GetFullName() then
            tip:SetRenderOpacity(m.opacity)
            m.tip=nil
        end
    end
    local function releaseMap()
        local m=state.map
        if not m or not m.pawn then return end
        local pc=api.controller()
        local pawn=api.valid(pc) and pc:K2_GetPawn()
        if not api.valid(pawn) or pawn:GetFullName()~=m.pawn then return end
        if m.waiting then
            pawn.ForceLetPlayerOpenMap=true
            if m.tip then pcall(prompt,m,false) end
        end
        if m.original~=nil then pawn.CanOpenMap=m.original end
        local ui=mapWidget(pawn)
        if ui and m.disabled==ui:GetFullName() then ui:SetIsEnabled(true) end
        m.pawn=nil
    end
    local function announce(m,stage)
        if m.sent==stage or m.sent=="Suburb01" then return end
        m.sent=stage
        api.send("CAMP2\tfirstmap\tTutHome\t"..stage)
    end
    local bound
    local function bindMap()
        if bound then return end
        local path="/Game/Sequences/02_HomeTutEnd/LS_HomeTutEnd.LS_HomeTutEnd_DirectorBP_C:MapLocationPressed"
        bound=pcall(RegisterHook,path,function(_,arg)
            local m=state.map
            if not m or not m.host then return end
            pcall(function()
                local widget=arg:get()
                if api.valid(widget) and widget.MapLocationRow.RowName:ToString()=="Suburb01" then
                    announce(m,"Suburb01")
                end
            end)
        end)
    end
    local function firstMap(now,pawn,host)
        local m=state.map
        if m.done then return end
        local ui=mapWidget(pawn)
        if host then
            m.host=true
            if not bound and now>=(m.retry or 0) then m.retry=now+2;bindMap() end
            if ui and ui.BypassButtonFunctionality then
                announce(m,"open")
            elseif m.sent=="open" and not ui then
                -- Fallback for builds without a hookable sequence director.
                -- The tutorial map cannot be closed until the correct click.
                announce(m,"Suburb01")
            end
            return
        end
        if pawn.ForceLetPlayerOpenMap==true then
            m.waiting=true
            pawn.ForceLetPlayerOpenMap=false
        end
        if not m.waiting and not (ui and ui.BypassButtonFunctionality) then return end
        if not m.pawn then
            m.pawn=pawn:GetFullName()
            m.original=pawn.CanOpenMap
            if m.waiting and not m.open then
                pcall(prompt,m,true)
                if api.notify then api.notify("Waiting for the host to open the map") end
            end
        end
        if m.pawn~=pawn:GetFullName() then return end
        if pawn.CanOpenMap then pawn.CanOpenMap=false end
        if not ui and m.open and not m.requested then
            -- Same mode and immediate flag as IA_OpenMap in game 1.1.1.
            m.requested=now
            pawn:SwitchPlayerMode(2,false)
            ui=mapWidget(pawn)
        end
        if ui and ui.BypassButtonFunctionality then
            m.waiting=false
            if not m.disabled and ui:GetIsEnabled() then
                ui:SetIsEnabled(false)
                m.disabled=ui:GetFullName()
            end
            if not m.select or now<(m.next or 0) then return end
            m.selectAt=m.selectAt or now
            m.next=now+0.15
            -- Only pass the live local button from this widget tree. Never
            -- turn a packet into a level name, object path or raw travel call.
            for _,button in ipairs(FindAllOf("UI_MapLocation_C") or {}) do
                if api.valid(button) and button.MapLocationRow.RowName:ToString()=="Suburb01" then
                    local tree=button:GetOuter()
                    local owner=api.valid(tree) and tree:GetOuter()
                    if api.valid(owner) and owner:GetFullName()==ui:GetFullName() then
                        ui:LocationButtonPressed(button)
                        m.done=true
                        if m.original~=nil then pawn.CanOpenMap=m.original end
                        api.log("followed host tutorial map selection")
                        return
                    end
                end
            end
        end
    end
    -- Host travel can arrive before the guest's local map finishes opening.
    function S.peerTravel(key,destination,host,now)
        if not host and key=="TutHome" and destination=="Suburb01" and state.ending then
            local m=state.map
            m.open,m.select,m.untilTime=true,true,now+6
            return true
        end
    end
    -- Leave the HUD, subtitles and interactive conversation widgets alive.
    -- Store only names and the opacity we actually replaced, never widget refs.
    local function prompts(hide)
        if not hide and not state.opacity then return end
        local old=state.opacity or {}
        state.opacity=old
        local function visit(w)
            if not api.valid(w) then return end
            local id=w:GetFullName()
            local alpha=w:GetRenderOpacity()
            if hide and alpha>0 then
                old[id]=alpha
                w:SetRenderOpacity(0)
            elseif not hide and old[id] and alpha==0 then
                w:SetRenderOpacity(old[id])
            end
        end
        local hud=FindFirstOf("UI_PlayerHUD_C")
        if api.valid(hud) then visit(hud.UI_TutorialPromptBOX) end
        for _,class in ipairs({"UI_Tut_All_C","UI_Tut_01_ThrowDecs_C","UI_Tut_02_UndoCut_C",
            "UI_Helpers_HomeTut_C","UI_DecorationAdjustTutorial_C"}) do
            visit(FindFirstOf(class))
        end
        if not hide then state.opacity=nil end
    end
    function S.presentation(now,guest,opening,pawn,conversation)
        if not guest and not state.opacity then return end
        local shot=guest and (opening or conversation or state.lock or state.map.pawn
            or now<(state.shotUntil or 0) or now<(state.departing or 0)
            or (api.valid(pawn) and pawn["Cinematic Mode"]==true))
        if not shot then
            state.nextGuard=nil
            prompts(false)
            return
        end
        if now<(state.nextGuard or 0) then return end
        state.nextGuard=now+0.15
        if api.valid(pawn) and now>=(state.idleDue or 0) then
            state.idleDue=now+1
            -- Refresh the game's own timeout. Never move Bean or take the camera.
            pcall(function() pawn:RestartInactiveTimer() end)
        end
        prompts(true)
    end
    function S.reset()
        pcall(prompts,false)
        pcall(releaseMap)
        if state.blocked and next(state.blocked) then pcall(tutorialGates,false) end
        pcall(release,false)
        if state.changed and next(state.changed) then
            state.due=0
            pcall(S.tick,os.clock(),"-",false,nil,nil,false)
        end
        state={due=0, retry=0, clocks={}, changed={},sent={},doors={},height={},blocked={},off={},opened={},await={},started={},map={}}
    end
    S.reset()
    -- Both traces hold the pawn at the origin during the intro, then at
    -- this precise locked mark until Chuck takes Bean out of the barn.
    local function locked(x,y,z)
        if not x or not y or not z then return true end
        return (x*x+y*y+z*z < 500^2) or
            ((x+20873.9)^2+(y+10669.3)^2+(z-7297.3)^2 < 24^2)
    end
    function S.canTalkToChuck(now,pawn)
        if state.ending or state.lock or now<(state.introUntil or 0) or
            now<(state.departing or 0) or pawn.CanMove==false then return false end
        local p=pawn:K2_GetActorLocation()
        return not locked(p.X,p.Y,p.Z)
    end
    -- Both paths use fixed local assets and let the director run its cues.
    local endingPath="/Game/Sequences/02_HomeTutEnd/LS_HomeTutEnd.LS_HomeTutEnd"
    local function startSequence(path,skippable)
        local manager=FindFirstOf("BP_CinematicManager_C")
        if not api.valid(manager) then return end
        local current=manager.CurrentSequencePlayer
        if api.valid(current) and (current:IsPlaying() or current:IsPaused()) then return end
        local seq=api.asset(path)
        if not api.valid(seq) then return end
        local settings={
            Skippable_1_1453A28D4141914AF8FA288EA9D37A66=skippable,
            StartOffset_4_62BAD84C44065E683F3869A87706E1FE=0,
            PlayRate_8_E869A6A54C6524AA0D4ACB9884D5BA09=1
        }
        -- The manager owns the tutorial ending, including its camera cuts.
        -- A returned player can still be initialising. Never call Play twice.
        if path==endingPath then
            state.endRequested=os.clock()
            state.endAttempts=(state.endAttempts or 0)+1
            api.log("requesting guest tutorial ending")
        end
        local player=manager:PlayCinematicSequence(seq,settings,false,false,{})
        if path==endingPath then return end
        if api.valid(player) then
            if not player:IsPlaying() and not player:IsPaused() then player:Play() end
            return player:IsPlaying()
        end
    end
    -- Leave DecorationManager.ReceiveTick before entering a cinematic or
    -- calling a hooked voice event. Carry no UE objects across callbacks.
    local function endingStep(now,audio)
        if state.queued or now<state.retry then return end
        local session=state
        local function run()
            if session~=state then return end
            state.queued=nil
            local clock=state.clocks.LS_HomeTutEnd
            if not state.following or not clock or os.clock()-clock.at>1 then return end
            local pc=api.controller()
            local pawn=api.valid(pc) and pc:K2_GetPawn()
            if not api.valid(pawn) or (api.character and not api.character(pawn)) then return end
            if audio then
                if state.ending and not state.audioDone and os.clock()<=state.audioUntil then
                    state.audioDone=api.endingAudio(pawn)
                end
            elseif not state.ending and not state.endRequested then
                if pawn.GetValidStackableWidgetExists and pawn:GetValidStackableWidgetExists() then return end
                startSequence(endingPath,true)
            end
        end
        state.retry=now+0.12
        state.queued=true
        local ok,err=pcall(api.defer,function()
            local success,reason=pcall(run)
            if not success and not session.endError then
                session.endError=true
                api.log("tutorial ending: %s",tostring(reason))
            end
        end)
        if not ok then state.queued=nil;error(err) end
    end
    local function barnSignal(stage,now)
        if state.walked or state.ending then return end
        if not state.authorized then api.log("host confirmed barn exit (%s)",stage) end
        state.authorized=true
        if stage~="confirmed" then state.hostCamera=state.hostCamera or now end
        if stage=="walk" then state.hostWalk=state.hostWalk or now end
    end
    local function confirmBarn(level,now)
        if not state.dispatched then
            level:Interactable_DoneInBarn()
            state.dispatched=now
            return -- let CommonUI finish pushing the prompt before popping it
        end
        local prompt=level.DoneDecoratingWidget
        if not api.valid(prompt) then
            -- The level may still be waiting for the last tutorial response.
            if now-state.dispatched>2 and not state.reopened then
                state.reopened=true
                state.dispatched=nil
            end
            return
        end
        level:PromptAnswered(true)
        state.answered=now
        api.log("followed host barn exit")
    end
    local function menuWidget()
        -- Same stack as BP_HolidayCharacter.GetValidStackableWidgetExists.
        local ui=FindFirstOf("BP_UI_Manager_C")
        if not api.valid(ui) or not api.valid(ui.UI_Base) then return end
        local stack=ui.UI_Base.UI_StackBase_Menu
        if api.valid(stack) then return stack.ActiveStackableWidget end
    end
    local function guestBarn(now,pawn)
        if not state.authorized or state.ending or state.walked or now<(state.introUntil or 0)
            or now<(state.barnCheck or 0) then return end
        state.barnCheck=now+0.12
        local p=pawn:K2_GetActorLocation()
        if p.Z<=7200 then return end
        if not locked(p.X,p.Y,p.Z) then
            if state.barnCamera or state.hostWalk then
                state.walked=true
                api.send("CAMP2\tbarn\tTutHome\twalking")
            end
            return
        end
        local level=FindFirstOf("Tutorial_Home_C")
        local widget=menuWidget()
        if api.valid(widget) and api.valid(level) then
            local tutorial=level["As UI Tut All"]
            if api.valid(tutorial) and widget:GetFullName()==tutorial:GetFullName() then widget=nil end
        end
        if api.valid(widget) then
            local prompt=api.valid(level) and level.DoneDecoratingWidget or nil
            if not api.valid(prompt) or widget:GetFullName()~=prompt:GetFullName() then return end
            -- Only clear our own tutorial modal if it survived confirmation.
            if state.answered and now-state.answered>1 and not state.removed then
                state.removed=true
                prompt:RemoveSelfWidgetFromStack()
                return
            end
        end
        state.barnReady=state.barnReady or now
        if not state.answered and not state.barnCamera and now-state.barnReady<5 then
            if api.valid(level) then confirmBarn(level,now) end
            return
        end
        if not state.hostCamera then return end
        -- The game's StartWalking audio marker can be missed. A successful
        -- prompt call is not evidence that the exit camera actually played.
        local since=now-math.max(state.answered or state.barnReady,state.hostCamera)
        if not state.barnCamera and since>=3 and (state.cameraAttempts or 0)<2
            and now>=(state.cameraRetry or 0) then
            state.cameraAttempts=(state.cameraAttempts or 0)+1
            state.cameraRetry=now+2
            if startSequence("/Game/Sequences/01_BarnTutorial/LS_01_CamMoveFromBarn.LS_01_CamMoveFromBarn",false) then
                state.barnCamera=now
                api.log("recovered missing barn departure camera")
            end
            return
        end
        if not state.hostWalk or api.valid(widget) then return end
        local voice=pawn.DialogueComponent
        if api.valid(voice) and voice.InConversation then return end
        -- Do not skip the guest's own shot when the host loaded faster.
        if state.barnCamera then
            if now-state.barnCamera<10 or now<(state.departing or 0) then return end
        elseif since<14 then return end
        if pawn.CanMove==true then
            state.walked=true
        elseif pawn.CanMove==false then
            if not state.walkCue then
                state.walkCue=now
                -- This is the director's normal transition to the Walk prompt.
                if api.valid(level) then
                    level:SendMessage("OutOfBarnCamMoveDone")
                    api.log("replayed missed barn walk cue")
                end
            elseif now-state.walkCue>=1 and not state.unblocked and pawn["Cinematic Mode"]~=true then
                pawn:SetMovementEnabled(true)
                state.unblocked=true
                api.log("restored barn movement after missed walk cue")
            end
        end
        if state.walked then api.send("CAMP2\tbarn\tTutHome\twalking") end
    end
    function S.receive(f,host,key,peer,now)
        if key=="-" or key~=peer or key~=f[2] then return end
        if f[1]=="firstmap" and key=="TutHome" and not host and #f==3 then
            if f[3]=="open" or f[3]=="Suburb01" then state.map.open=true end
            if f[3]=="Suburb01" then state.map.select=true end
        elseif f[1]=="barn" and key=="TutHome" and #f==3 then
            if host and f[3]=="walking" and state.barnCamera then
                state.walkAck=true
            elseif not host and (f[3]=="confirmed" or f[3]=="leaving" or f[3]=="walk") then
                barnSignal(f[3],now)
            end
        elseif f[1]=="garage" and key=="TutHome" and f[3] and #f[3]<64 and f[3]:match("^%-?%d+_%-?%d+_StaticMesh$") then
            local v={}
            for i=1,6 do
                local a=tonumber(f[i+3])
                if not a or not (math.abs(a)<100000) then return end
                v[i]=a
            end
            if v[3]>=0 and v[3]<=275 then state.doors[f[3]]=v end
        elseif f[1]=="presence" and (key=="Suburb01" or key=="Midtown") and #f==3 then
            if f[3]=="away" then state.away=now+1
            elseif f[3]=="back" then state.away=nil end
        elseif f[1]=="scene" and f[3] and f[3]:match("^LS_[%w_]+$") and #f[3]<100 then
            -- Older builds broadcast Bellflower. Never start or retime it.
            if f[3]=="LS_EmileMeet" then return end
            local t=tonumber(f[4])
            if t and t>=-0.25 and t<7200 then
                state.clocks[f[3]]={time=t,at=now}
                if not host and key=="TutHome" and (f[3]=="LS_01_CamMoveFromBarn" or f[3]=="LS_01_ReturnCamToPlayer") then
                    barnSignal(f[3]=="LS_01_ReturnCamToPlayer" and "walk" or "leaving",now)
                end
            end
        end
    end
    local function clock(player,key,now,active,pawn)
        if not api.valid(player) then return end
        local playing=player:IsPlaying()
        local shopPause=key=="Midtown" and now<(state.shopUntil or 0) and api.valid(pawn)
            and (pawn["Cinematic Mode"]==true or pawn.CanMove==false)
        if not playing and not shopPause and not next(state.changed)
            and (not state.pendingScene or state.pendingScene=="LS_HomeTutEnd") then return end
        local seq=player.Sequence
        if not api.valid(seq) then seq=player:GetSequence() end
        if not api.valid(seq) then return end
        local id=seq:GetFName():ToString()
        if not id:match("^LS_[%w_]+$") or id:match("^LS_Inactive") then return end
        if id=="LS_EmileMeet" then
            -- The shop Blueprint owns entry, dialogue pauses and input release.
            if active and key=="Midtown" and (playing or (shopPause and player:IsPaused())) then
                state.shopUntil=now+0.45
                state.shotUntil=state.shopUntil
            end
            return
        end
        if active and state.pendingScene==id and id~="LS_HomeTutEnd" then
            if not playing and not state.started[id] and not player:IsPaused() then
                player:Play()
                api.log("following host scene %s",id)
            end
            if player:IsPlaying() then
                state.started[id]=true
                follow(id,now)
            end
        end
        local rate=player:GetPlayRate()
        local token=player:GetFullName()
        local changed=state.changed[token]
        local slow=false
        if playing and active then
            state.shotUntil=now+0.4
            if id=="LS_HomeTutEnd" and key=="TutHome" then
                if not state.ending then
                    api.log("tutorial ending camera playing")
                    state.audioUntil=now+1
                end
                state.endCamera=now+0.5
                state.ending=true
                -- The guest bypasses Chuck's conversation, which normally
                -- locks input. Only renew while the local camera is playing.
                if state.following and api.controller then follow(id,now) end
            elseif id=="LS_01_CamMoveFromBarn" or id=="LS_01_ReturnCamToPlayer" then
                state.departing=now+0.45
                if not state.barnCamera then
                    state.barnCamera=now
                    api.log("barn departure camera started: %s",id)
                end
            elseif openingScene(id) then
                state.introUntil=now+0.35
                return
            end
            local t=seconds(player)
            api.send(string.format("CAMP2\tscene\t%s\t%s\t%.3f",key,id,t))
            local other=state.clocks[id]
            if (id=="LS_Suburb01Intro" and key=="Suburb01") or
                (key~="TutHome" and other and now-other.at<0.8) then
                state.walkUntil=now+0.4
            end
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
    function S.tick(now,key,host,pawn,target,active,private)
        local hide=false
        state.following=active and not host and key=="TutHome"
        if now>=state.due then
            state.pendingScene=nil
            for id,other in pairs(state.clocks) do
                if now-other.at>1 then
                    state.clocks[id]=nil
                    if id~="LS_HomeTutEnd" then state.started[id]=nil end
                elseif active and not host and (id=="LS_HomeTutEnd" and key=="TutHome"
                    or (id=="LS_Market_EmileStandInteraction" and key=="Market")) then
                    if not state.pendingScene or id=="LS_HomeTutEnd" then state.pendingScene=id end
                end
            end
            if state.lock and (not active or host or now>state.lock.untilTime) then pcall(release,true) end
            if (active and not host) or next(state.blocked) then
                local ok,err=pcall(tutorialGates,active and not host,key=="TutHome")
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
            if host and state.barnCamera and not state.walkAck and not state.ending and now>=state.due then
                if not here or (pawn.CanMove==true and now-state.barnCamera>=8) then state.hostWalk=true end
                local stage=state.hostWalk and "walk" or "leaving"
                if stage~=state.lastStage or (there and state.refresh) then
                    api.send("CAMP2\tbarn\tTutHome\t"..stage)
                    state.lastStage=stage
                end
            end
        end
        if now>=state.due then
            state.due=now+0.25
            if active or next(state.changed) then
                for _,player in ipairs(FindAllOf("LevelSequencePlayer") or {}) do
                    local ok,err=pcall(clock,player,key,now,active,pawn)
                    if not ok and not state.warned then
                        state.warned=true
                        api.log("scene clock: %s",tostring(err))
                    end
                end
            end
        end
        if active and not host and key=="TutHome" then
            if state.pendingScene=="LS_HomeTutEnd" and not state.ending then
                if state.endRequested and now-state.endRequested>=3 and state.endAttempts<2 then
                    -- Only retry if the manager is still idle. A paused or
                    -- playing camera always retains ownership of its player.
                    state.endRequested=nil
                end
                if not state.endRequested then endingStep(now,false) end
            elseif state.authorized and not state.ending and not state.walked then
                local ok,err=pcall(guestBarn,now,pawn)
                if not ok and state.barnError~=tostring(err) then
                    state.barnError=tostring(err)
                    api.log("barn departure: %s",state.barnError)
                end
            end
        end
        local m=state.map
        if key=="TutHome" and pawn and state.ending and (active or now<(m.untilTime or 0)) then
            if not m.done then
                local ok,err=pcall(firstMap,now,pawn,host)
                if not ok or (m.requested and now>m.requested+3 and m.waiting)
                    or (m.selectAt and not m.done and now>m.selectAt+3) then
                    api.log("tutorial map control: %s",tostring(err or "map unavailable"))
                    m.done=true
                    pcall(releaseMap)
                end
            end
        elseif m.pawn then pcall(releaseMap) end
        if state.lock and state.lock.id=="LS_HomeTutEnd" and
            (not state.following or now>=(state.endCamera or 0)) then
            pcall(release,false)
        end
        if state.following and state.ending and api.endingAudio and not state.audioDone
            and now<=state.audioUntil and now<(state.endCamera or 0) then
            endingStep(now,true)
        end
        if active and key=="TutHome" and (state.clocks.LS_HomeTutEnd or now<(state.endCamera or 0) or m.pawn) then hide=true end
        if active and (key=="Suburb01" or key=="Midtown") then
            private=private or (key=="Midtown" and now<(state.shopUntil or 0))
            if private and now>=(state.nextAway or 0) then
                api.send("CAMP2\tpresence\t"..key.."\taway")
                state.nextAway=now+0.35
            elseif not private and state.nextAway then
                state.nextAway=nil
                api.send("CAMP2\tpresence\t"..key.."\tback")
            end
            hide=private or now<(state.away or 0)
        end
        return hide,private
    end
    -- Render the walking companion one sample behind on shared marks.
    -- Keep the real movement packets untouched for gameplay and interactions.
    function S.companion(now,host,pawn,target)
        if now>=(state.walkUntil or 0) or not target or now-target.t>0.5 or not api.valid(pawn) then
            state.walkLast,state.walkPrev=nil,nil
            return
        end
        if target~=state.walkLast then state.walkPrev,state.walkLast=state.walkLast,target end
        local prev=state.walkPrev
        local p=prev and now-prev.t<0.24 and prev or target
        local here=pawn:K2_GetActorLocation()
        if (p.x-here.X)^2+(p.y-here.Y)^2>180^2 or math.abs(p.z-here.Z)>100 then return end
        local yaw=math.rad(p.yaw)
        local x,y=-math.sin(yaw),math.cos(yaw)
        local lateral=(p.x-here.X)*x+(p.y-here.Y)*y
        local shift=(host and 84 or -84)-lateral
        return {x=p.x+x*shift,y=p.y+y*shift,z=p.z}
    end
    function S.busy(now)
        return state.lock or state.map.pawn or now<(state.shotUntil or 0)
            or now<(state.away or 0) or state.nextAway
    end
    return S
end
