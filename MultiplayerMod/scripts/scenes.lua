-- Game thread only. Never keep sequence players or pawns across ticks.
return function(api)
    local S, state = {}, {}
    function S.reset()
        if state.changed and next(state.changed) then
            state.due=0
            pcall(S.tick,os.clock(),"-",false,nil,nil,false)
        end
        state={due=0, retry=0, attempts=0, clocks={}, changed={}}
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
    function S.receive(f,host,key,peer,now)
        if key=="-" or key~=peer or key~=f[2] then return end
        if f[1]=="barn" and key=="TutHome" and not host and (f[3]=="outside" or f[3]=="leaving") then
            state.exitUntil=now+1
            state.camera=f[3]=="leaving"
        elseif f[1]=="scene" and f[3] and f[3]:match("^LS_[%w_]+$") and #f[3]<100 then
            local t=tonumber(f[4])
            if t and t>=0 and t<7200 then state.clocks[f[3]]={time=t,at=now} end
        end
    end
    local function clock(player,key,now,active)
        if not api.valid(player) then return end
        if not player:IsPlaying() and not next(state.changed) then return end
        local seq=player.Sequence
        if not api.valid(seq) then seq=player:GetSequence() end
        if not api.valid(seq) then return end
        local id=seq:GetFName():ToString()
        if not id:match("^LS_[%w_]+$") or id:match("^LS_Inactive") then return end
        local playing=player:IsPlaying()
        local rate=player:GetPlayRate()
        local token=player:GetFullName()
        local changed=state.changed[token]
        local slow=false
        if playing and active then
            if id=="LS_01_CamMoveFromBarn" or id=="LS_01_ReturnCamToPlayer" then
                state.departing=now+1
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
        if active and key=="TutHome" and not pawn then return true end
        if active and key=="TutHome" then
            local p=pawn:K2_GetActorLocation()
            local here=locked(p.X,p.Y,p.Z)
            local there=not target or locked(target.x,target.y,target.z)
            hide=here or there
            if not host and here and p.Z>7200 and now<(state.exitUntil or 0) and target and (not there or state.camera)
                and now-target.t<1 and now>=(state.departing or 0) and now>=state.retry and state.attempts<6 then
                state.retry=now+2
                state.attempts=state.attempts+1
                local _,result=pcall(interact)
                api.log("barn exit attempt %d: %s",state.attempts,tostring(result))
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
        return hide
    end
    return S
end
