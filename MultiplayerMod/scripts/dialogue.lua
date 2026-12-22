-- Relay voice IDs, never conversation actions. Use the local Wwise events,
-- language and subtitles. Only the speaker's game owns dialogue choices.
return function(api)
    local D,state,hooks={},{},{}
    local radius=1500 -- Unreal centimetres from the NPC
    local base="/Game/Blueprints/ConversationSystem/CharacterVoiceComponent.CharacterVoiceComponent_C:"
    local function unwrap(v)
        local ok,r=pcall(function() return v:get() end)
        return ok and r or v
    end
    local function class(a) return a:GetClass():GetFName():ToString() end
    local function npc(s)
        return type(s)=="string" and #s<=64 and s:match("^Character_[%w_]+_C$")
    end
    local function line(s)
        return type(s)=="string" and #s>0 and #s<=128 and s~="None" and s:match("^[%w_ .%-]+$")
    end
    -- Suburb01's Nora tutorial is a local overlap conversation. Its lines
    -- can start before CharacterInteracted, including Bean's reply.
    local function introduction(key,id)
        id=id:lower()
        if key=="Midtown" then return id:match("^emilemeet_") or id=="emile_interact_ringbell" end
        if key~="Suburb01" then return false end
        return id=="nora_interact_heybean" or id=="nora_interact_iwouldlovethat" or id=="bean_interact_dadmakinglights"
    end
    local function distance(a,b) return (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2 end
    function D.private(now,key,pawn,unlocked)
        if key~="Suburb01" or not api.valid(pawn) then return false end
        if unlocked and not state.noraEnd then return false end
        if api.asset and not state.warmed then
            state.warmed=true
            for _,lineID in ipairs({"nora_interact_heybean","bean_interact_dadmakinglights","nora_interact_iwouldlovethat"}) do
                local event="Play_"..lineID
                api.asset("/Game/WwiseAudio/Events/Default_Work_Unit/"..event.."."..event)
            end
        end
        if now>=(state.checkNora or 0) then
            state.checkNora=now+0.12
            local nora=FindFirstOf("Character_Nora_C")
            local voice=api.valid(nora) and nora.DialogueComponent
            if api.valid(voice) and (voice.InConversation or voice.IsSpeaking)
                and distance(nora:K2_GetActorLocation(),pawn:K2_GetActorLocation())<1000^2 then
                state.privateUntil=now+0.6
            end
            if state.noraEnd or (state.privateUntil and now<state.privateUntil) then
                local tip=FindFirstOf("UI_CheerMeterTut_C")
                if api.valid(tip) and tip:IsVisible() then
                    state.privateUntil=now+0.4
                    state.noraEnd=nil
                elseif state.noraEnd and now-state.noraEnd>=9 then
                    -- Only recover the local pawn after the last spoken line.
                    -- Never advance a live conversation or dismiss an open menu.
                    local own=pawn.DialogueComponent
                    if now-state.noraEnd>25 or pawn.CanMove==true then
                        state.noraEnd=nil
                    elseif pawn.CanMove==false and pawn["Cinematic Mode"]~=true
                        and api.valid(own) and api.valid(voice) and not own.IsSpeaking and not voice.IsSpeaking
                        and not own.InConversation and not voice.InConversation
                        and not pawn:GetValidStackableWidgetExists()
                        and distance(nora:K2_GetActorLocation(),pawn:K2_GetActorLocation())<1000^2 then
                        state.noraEnd=nil
                        pawn:SetMovementEnabled(true)
                        api.log("restored movement after Nora's final line")
                    end
                end
            end
        end
        return now<(state.privateUntil or 0)
    end
    local function blocked(name)
        return not state.host and name=="Character_Chuck_C"
    end
    function D.reset()
        state={inbox={},recent={},ending={},due=0,serial=0,lastInteraction=-100,lastPress=-100}
    end
    D.reset()
    local function emit(speaker,name,now)
        local talk=state.talk
        local token=speaker.."\t"..name
        if now-(state.recent[token] or -100)<0.8 then return end
        state.recent[token]=now
        talk.expires=now+12
        state.serial=state.serial+1
        api.send(string.format("CAMP2\tvoice\t%s\t%d\t%s\t%s\t%.1f\t%.1f\t%.1f\t%s",
            state.key,state.serial,talk.name,speaker,talk.X,talk.Y,talk.Z,name))
    end
    local function interaction(self,who)
        if not state.key or state.playing then return end
        local actor=unwrap(self):GetOwner()
        local pawn=unwrap(who)
        if not api.valid(actor) or not api.valid(pawn) or pawn:GetAddress()~=state.pawn then return end
        local name=class(actor)
        if not npc(name) or blocked(name) then return end
        local p=actor:K2_GetActorLocation()
        state.lastInteraction=os.clock()
        state.talk={name=name,X=p.X,Y=p.Y,Z=p.Z,expires=state.lastInteraction+12}
        state.press=nil
        -- Blueprint post hooks can see a synchronous first line before the
        -- CharacterInteracted callback which caused it.
        local first=state.first
        state.first=nil
        if first and first.speaker==name and state.lastInteraction-first.at<0.1 then
            emit(name,first.id,first.at)
        end
    end
    local function speak(self,id)
        if not state.key or state.playing then return end
        local actor=unwrap(self):GetOwner()
        if not api.valid(actor) then return end
        local now=os.clock()
        local speaker=class(actor)
        local talk=state.talk
        local name=unwrap(id):ToString()
        if not line(name) then return end
        if introduction(state.key,name) then
            if state.key=="Midtown" then
                state.talk,state.first=nil,nil
                return
            end
            if speaker=="Character_Nora_C" and name:lower()=="nora_interact_iwouldlovethat" then
                state.noraEnd=now
            end
            state.privateUntil=now+1
            state.talk,state.first=nil,nil
            return
        end
        -- This line is started by the tutorial's *accepted* Done answer.
        -- Start the peer's native dialogue now, before the walking marker.
        if state.host and state.key=="TutHome" and speaker=="Character_Chuck_C" and
            name:lower()=="seq01_chuck_wowbean" and not state.doneSent then
            state.doneSent=true
            api.send("CAMP2\tbarn\tTutHome\tconfirmed")
            return
        end
        if state.key=="TutHome" and (name=="02_HTEnd_Bean_Full" or name=="02_HTEnd_Chuck_Full") then
            state.ending[name]=true
        end
        if actor:GetAddress()==state.pawn then
            speaker="Bean"
        elseif not npc(speaker) or blocked(speaker) then return end
        -- Exclude greetings, scripted intro and incidental NPC chatter.
        if not talk or now>talk.expires or (speaker~="Bean" and speaker~=talk.name) then
            if speaker~="Bean" then state.first={speaker=speaker,id=name,at=now} end
            return
        end
        if speaker~="Bean" then
            local p=actor:K2_GetActorLocation()
            if distance(p,talk)>radius^2 then return end
            talk.X,talk.Y,talk.Z=p.X,p.Y,p.Z
        end
        emit(speaker,name,now)
    end
    local function bind(name,fn)
        if hooks[name] then return end
        hooks[name]=pcall(RegisterHook,base..name,function(...)
            local ok,err=pcall(fn,...)
            if not ok and not state.warned then state.warned=true;api.log("voice hook: %s",tostring(err)) end
        end)
        if hooks[name] then api.log("hooked %s",name) end
    end
    -- Input callbacks only record intent. Normal interaction has first refusal.
    local function pressed()
        local now=os.clock()
        if state.key and now-state.lastPress>0.45 then
            state.press,state.lastPress=now,now
        end
    end
    if Key then
        pcall(RegisterKeyBind,Key.E,pressed)
        if Key.GAMEPAD_FACE_BUTTON_LEFT then pcall(RegisterKeyBind,Key.GAMEPAD_FACE_BUTTON_LEFT,pressed) end
    end
    -- The other Bean can receive the trigger overlap first. Resolve the
    -- local Chuck's own enabled trigger even when the selection is empty.
    local function nearbyChuck(now,pawn)
        if not state.host or state.key~="TutHome" or pawn["Cinematic Mode"]==true or
            not api.canTalkToChuck(now,pawn) then return end
        local selected=pawn.SelectedInteractable
        if not api.valid(selected) then selected=pawn.ClosestInteractable end
        local pos=pawn:K2_GetActorLocation()
        local match
        for _,actor in ipairs(FindAllOf("Character_Chuck_C") or {}) do
            local voice=api.valid(actor) and actor.DialogueComponent
            local trigger=api.valid(voice) and voice.CharacterInteractionTrigger
            if api.valid(trigger) and trigger.InteractionEnabled==true and
                not voice.InConversation and not voice.IsSpeaking and
                (not api.valid(selected) or selected:GetAddress()==trigger:GetAddress()) then
                local reach=math.min(tonumber(trigger.SphereRadius) or 200,250)
                if reach>0 and distance(pos,trigger:K2_GetActorLocation())<=reach^2 then
                    if match then return end
                    match=voice
                end
            end
        end
        if not match then return end
        local own=pawn.DialogueComponent
        if api.valid(own) and (own.InConversation or own.IsSpeaking) then return end
        if pawn.GetValidStackableWidgetExists and pawn:GetValidStackableWidgetExists() then return end
        return match
    end
    -- These are DT_Lines row names. Never use a network string as a sound
    -- path, and never start a conversation or take control of either pawn.
    local greetings={"greeting_bean_hello","greeting_bean_hi1"}
    local function greet(now,pawn,proxy,received)
        if not api.valid(proxy) or proxy.bHidden or pawn.CanMove==false or pawn["Cinematic Mode"]==true
            or (api.busy and api.busy(now)) or now<(state.privateUntil or 0)
            or now<(state.greetAfter or 0) or now-state.lastInteraction<0.9 then return end
        if not received and (api.valid(pawn.SelectedInteractable) or api.valid(pawn.ClosestInteractable)) then return end
        if pawn.GetValidStackableWidgetExists and pawn:GetValidStackableWidgetExists() then return end
        if distance(pawn:K2_GetActorLocation(),proxy:K2_GetActorLocation())>250^2 then return end
        local own,other=pawn.DialogueComponent,proxy.DialogueComponent
        if not api.valid(own) or not api.valid(other) or own.InConversation or own.IsSpeaking
            or other.InConversation or other.IsSpeaking then return end
        local n=received or (state.greeting or 0)+1
        local source=received and other or own
        state.playing=true
        local ok,err=pcall(function() source:PlayDialogueFromID(FName(greetings[(n-1)%2+1])) end)
        state.playing=false
        if not ok then api.log("Bean greeting: %s",tostring(err));return end
        state.greetAfter=now+1.5
        if not received then
            state.greeting=n
            api.send("CAMP2\thello\t"..state.key.."\t"..n)
        end
    end
    local function deferredPress(at)
        local session=state
        local key,host=state.key,state.host
        if not api.defer then return end
        -- Chuck may start a cinematic synchronously. Leave ReceiveTick and
        -- recheck the live pawn, role and native hook before dispatch.
        api.defer(function()
            if state~=session or state.lastPress~=at or state.key~=key or state.host~=host then return end
            local now=os.clock()
            if now-at>0.5 or now-state.lastInteraction<0.9 then return end
            local ok,err=pcall(function()
                local player,proxy=api.actors()
                if not api.valid(player) or player:GetAddress()~=state.pawn then return end
                local voice=nearbyChuck(now,player)
                if voice then
                    state.lastInteraction=now
                    voice:CharacterInteracted(player)
                else
                    greet(now,player,proxy)
                end
            end)
            if not ok then api.log("Bean interaction: %s",tostring(err)) end
        end)
    end
    local function triggerOwner(trigger)
        local actor=trigger:GetAttachParentActor()
        if api.valid(actor) and npc(class(actor)) then return actor end
        if trigger.GetOwner then
            local owner=trigger:GetOwner()
            if api.valid(owner) and npc(class(owner)) then return owner end
        end
        -- A detached trigger can still be referenced by its voice component.
        -- Resolve this relationship only on an actual interaction attempt.
        local id=trigger:GetAddress()
        for _,voice in ipairs(FindAllOf("CharacterVoiceComponent_C") or {}) do
            if api.valid(voice) then
                local t=voice.CharacterInteractionTrigger
                if api.valid(t) and t:GetAddress()==id then
                    local owner=voice:GetOwner()
                    if api.valid(owner) and npc(class(owner)) then return owner end
                end
            end
        end
    end
    local function assist(now,pawn)
        if state.host and state.key=="TutHome" and not state.hinted and api.notify
            and now>=(state.checkChuck or 0) then
            state.checkChuck=now+0.4
            if not api.valid(pawn.SelectedInteractable) and nearbyChuck(now,pawn) then
                state.hinted=true
                api.notify("Talk to Chuck     E / Gamepad X")
            end
        end
        local at=state.press
        if not at or now-at<0.12 then return end
        state.press=nil
        if now-at>0.5 or now-state.lastInteraction<0.9 or pawn["Cinematic Mode"]==true then return end
        -- Chuck has a dedicated tutorial path. On other streets a missed
        -- interaction can happen on either PC when the proxy overlaps first.
        if state.host and state.key=="TutHome" then return deferredPress(at) end
        local playerVoice=pawn.DialogueComponent
        if api.valid(playerVoice) and playerVoice.InConversation then return end
        if pawn.GetValidStackableWidgetExists and pawn:GetValidStackableWidgetExists() then return end
        local trigger=pawn.SelectedInteractable
        if not api.valid(trigger) then trigger=pawn.ClosestInteractable end
        -- Nora's overlap can leave the local selection empty. Her voice
        -- component still owns the native trigger even when it isn't attached.
        local nora
        if state.key=="Suburb01" then
            local actor=FindFirstOf("Character_Nora_C")
            local voice=api.valid(actor) and actor.DialogueComponent
            local own=api.valid(voice) and voice.CharacterInteractionTrigger
            if api.valid(own) and own.InteractionEnabled==true and
                (not api.valid(trigger) or trigger:GetAddress()==own:GetAddress()) and
                distance(own:K2_GetActorLocation(),pawn:K2_GetActorLocation())<=math.min(tonumber(own.SphereRadius) or 200,250)^2 then
                nora,trigger=actor,own
            end
        end
        if not api.valid(trigger) then
            -- A proxy can occupy the overlap list before the local pawn.
            -- Recover only a single enabled NPC in actual interaction range.
            for _,a in ipairs(FindAllOf("BP_CharacterInteractionTrigger_C") or {}) do
                if api.valid(a) and a.InteractionEnabled==true and
                    distance(a:K2_GetActorLocation(),pawn:K2_GetActorLocation())<=math.min(tonumber(a.SphereRadius) or 200,250)^2 then
                    local owner=triggerOwner(a)
                    if api.valid(owner) and npc(class(owner)) and not blocked(class(owner)) then
                        if api.valid(trigger) then return end
                        trigger=a
                    end
                end
            end
        end
        if not api.valid(trigger) then return deferredPress(at) end
        if not trigger.GetClass or class(trigger)~="BP_CharacterInteractionTrigger_C" or
            trigger.InteractionEnabled~=true then return end
        local actor=nora or triggerOwner(trigger)
        if not api.valid(actor) or not npc(class(actor)) or class(actor)=="Character_Chuck_C" then return end
        local voice=actor.DialogueComponent
        if not api.valid(voice) or voice.InConversation or voice.IsSpeaking then return end
        local reach=tonumber(trigger.SphereRadius) or 250
        if distance(pawn:K2_GetActorLocation(),trigger:K2_GetActorLocation())>math.min(reach+50,450)^2 then return end
        -- Same event as BP_CharacterInteractionTrigger.InteractionLogic.
        -- Native interaction can start a camera. Leave the manager tick
        -- and re-resolve the trigger first, without retaining UE pointers.
        if nora or not api.defer then return voice:CharacterInteracted(pawn) end
        local session,id,owner=state,trigger:GetAddress(),actor:GetAddress()
        api.defer(function()
            if state~=session or state.lastPress~=at or os.clock()-at>.55
                or os.clock()-state.lastInteraction<.9 then return end
            pcall(function()
                local player=api.actors()
                if not api.valid(player) or player:GetAddress()~=state.pawn or player["Cinematic Mode"] then return end
                for _,t in ipairs(FindAllOf("BP_CharacterInteractionTrigger_C") or {}) do
                    if api.valid(t) and t:GetAddress()==id and t.InteractionEnabled==true then
                        local a=triggerOwner(t)
                        if not api.valid(a) and state.key=="Suburb01" then a=FindFirstOf("Character_Nora_C") end
                        if not api.valid(a) or a:GetAddress()~=owner or blocked(class(a)) then return end
                        local v=a.DialogueComponent
                        if api.valid(v) and not v.InConversation and not v.IsSpeaking and
                            distance(player:K2_GetActorLocation(),t:K2_GetActorLocation())<=math.min(reach+50,450)^2 then
                            state.lastInteraction=os.clock()
                            v:CharacterInteracted(player)
                        end
                        return
                    end
                end
            end)
        end)
    end
    function D.receive(f,key,peer,now)
        if f[1]=="hello" then
            local n=tonumber(f[3])
            if key=="-" or key~=peer or key~=f[2] or #f~=3 or not n or n%1~=0 or n>2147483647
                or n<=(state.heard or 0) or #state.inbox>=8 then return end
            state.heard=n
            if now>=(state.greetAfter or 0) then
                state.inbox[#state.inbox+1]={key=key,hello=n,at=now}
            end
            return
        end
        if key=="-" or key~=peer or f[2]~=key or #f~=9 or not npc(f[4]) or
            (f[5]~="Bean" and f[5]~=f[4]) or not line(f[9]) then return end
        if introduction(key,f[9]) then return end
        -- The full-length tracks follow the local cinematic, even when
        -- the listener was nowhere near Chuck when the host answered.
        if key=="TutHome" and (f[9]=="02_HTEnd_Bean_Full" or f[9]=="02_HTEnd_Chuck_Full") then return end
        local n=tonumber(f[3])
        if not n or n%1~=0 or n<1 or n>2147483647 or n<=(state.received or 0) then return end
        local p={X=tonumber(f[6]),Y=tonumber(f[7]),Z=tonumber(f[8])}
        if not p.X or not p.Y or not p.Z or math.max(math.abs(p.X),math.abs(p.Y),math.abs(p.Z))>1e7 then return end
        if #state.inbox>=8 then return end
        state.received=n
        state.inbox[#state.inbox+1]={key=key,name=f[4],speaker=f[5],at=now,pos=p,id=f[9]}
    end
    local function play(event,now,pawn,puppet)
        if event.key~=state.key or now-event.at>1 or
            (state.host and event.name=="Character_Chuck_C") then return end
        if event.hello then return greet(now,pawn,puppet,event.hello) end
        -- Don't play an old Done prompt over an ending already underway.
        if event.name=="Character_Chuck_C" and (state.ending["02_HTEnd_Bean_Full"]
            or state.ending["02_HTEnd_Chuck_Full"]) then return end
        local token=event.speaker.."\t"..event.id
        if now-(state.recent[token] or -100)<1 then return end
        local pos=pawn:K2_GetActorLocation()
        if distance(pos,event.pos)>radius^2 then return end
        -- Match only an already loaded NPC. Never look up a network asset path.
        for _,voice in ipairs(FindAllOf("CharacterVoiceComponent_C") or {}) do
            if api.valid(voice) then
                local actor=voice:GetOwner()
                if api.valid(actor) and class(actor)==event.name then
                    local p=actor:K2_GetActorLocation()
                    if distance(p,event.pos)<500^2 and distance(pos,p)<=radius^2 then
                        local source=voice
                        if event.speaker=="Bean" then
                            if not api.valid(puppet) then return end
                            source=puppet.DialogueComponent
                        end
                        if not api.valid(source) or source.IsSpeaking or source.InConversation then return end
                        state.recent[token]=now
                        state.playing=true
                        local ok,err=pcall(function() source:PlayDialogueFromID(FName(event.id)) end)
                        state.playing=false
                        if not ok then api.log("voice playback: %s",tostring(err)) end
                        return
                    end
                end
            end
        end
    end
    -- Convo_HomeTut_End normally starts these alongside the sequence.
    -- A following guest bypasses that conversation and has no visible proxy.
    function D.ending(pawn)
        if state.host or state.key~="TutHome" then return end
        local function track(actor,id)
            if state.ending[id] or not api.valid(actor) then return end
            local source=actor.DialogueComponent
            if not api.valid(source) then return end
            state.playing=true
            local ok,err=pcall(function() source:PlayDialogueFromID(FName(id)) end)
            state.playing=false
            state.ending[id]=ok
            if not ok then api.log("ending audio: %s",tostring(err)) end
        end
        track(pawn,"02_HTEnd_Bean_Full")
        if not state.ending["02_HTEnd_Chuck_Full"] then
            track(FindFirstOf("Character_Chuck_C"),"02_HTEnd_Chuck_Full")
        end
        return state.ending["02_HTEnd_Bean_Full"] and state.ending["02_HTEnd_Chuck_Full"]
    end
    function D.tick(now,key,host,pawn,puppet,active)
        if not active or key=="-" or not api.valid(pawn) then state.key,state.press=nil,nil;return end
        if state.key~=key or state.host~=host or state.pawn~=pawn:GetAddress() then state.press=nil end
        state.key,state.host,state.pawn=key,host,pawn:GetAddress()
        if now>=state.due then
            state.due=now+2
            bind("CharacterInteracted",interaction)
            bind("PlayDialogueFromID",speak)
            for k,t in pairs(state.recent) do if now-t>3 then state.recent[k]=nil end end
        end
        if state.first and now-state.first.at>=0.1 then state.first=nil end
        if state.inbox[1] then
            local event=table.remove(state.inbox,1)
            if api.defer then
                local session=state
                api.defer(function()
                    if session~=state or state.key~=event.key then return end
                    local ok,err=pcall(function()
                        local player,proxy=api.actors()
                        if api.valid(player) and player:GetAddress()==state.pawn then
                            play(event,os.clock(),player,proxy)
                        end
                    end)
                    if not ok then api.log("voice playback: %s",tostring(err)) end
                end)
            else play(event,now,pawn,puppet) end
        end
        assist(now,pawn)
    end
    return D
end
