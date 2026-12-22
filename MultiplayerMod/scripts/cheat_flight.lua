-- Only operate on the pawn possessed by the local player controller.
return function(report,log)
    local F={}
    local state
    local function pawn()
        local pc=require("UEHelpers").GetPlayerController()
        if not pc or not pc:IsValid() then return end
        local p=pc:K2_GetPawn()
        if p and p:IsValid() and p:GetClass():GetFName():ToString()=="BP_HolidayCharacter_C" then return p end
    end
    local function position(p)
        local v=p:K2_GetActorLocation()
        return {X=v.X,Y=v.Y,Z=v.Z}
    end
    local function matches(p)
        return p and state and p:GetAddress()==state.id and p:GetFullName()==state.name
    end
    local function restore(p,back)
        if not matches(p) then return end
        local m=p.CharacterMovement
        if back then
            m:StopMovementImmediately()
            p:K2_SetActorLocation(state.home,false,{},true)
        end
        p:SetActorEnableCollision(state.collision)
        m.MaxFlySpeed=state.speed
        m.BrakingDecelerationFlying=state.brake
        if m.MovementMode==5 then m:SetMovementMode(state.mode,0) end
        state=nil
    end
    function F.reset()
        if not state then return end
        local ok,why=pcall(function()
            local p=pawn()
            if not matches(p) then p=StaticFindObject(state.path) end
            if p and p:IsValid() then restore(p,state.ghost and matches(p)) end
        end)
        if not ok then log("Flight restore: "..tostring(why)) end
        state=nil
    end
    function F.active() return state~=nil end
    function F.labels()
        return state and "ON" or "OFF",state and state.ghost and "ON" or "OFF",state and state.fast and "ON" or "OFF"
    end
    function F.tick(key)
        if not state and not key then return end
        local p=pawn()
        if state and not matches(p) then
            local old=StaticFindObject(state.path)
            if old and old:IsValid() and matches(old) then restore(old,false) end
            state=nil
            report("Flight stopped - pawn changed")
            return
        end
        if not p then return report("Wait for your character") end
        local m=p.CharacterMovement
        if state and m.MovementMode~=5 then
            restore(p,false)
            return report("Game ended flight")
        end
        if not key then return end
        if key==10 or (key==6 and state) then
            if not state then return report("No active flight") end
            local back=key==10 or state.ghost
            restore(p,back)
            return report(back and "Returned to takeoff" or "Flight off")
        end
        if not state then
            if key~=6 and key~=7 then return report("Enable flight first") end
            local mode=m.MovementMode
            if (mode~=1 and mode~=3) or not p:GetActorEnableCollision() then return report("Start while walking or jumping") end
            local name=p:GetFullName()
            state={home=position(p),name=name,path=name:gsub("^%S+%s+",""),id=p:GetAddress(),
                   collision=true,mode=mode,speed=m.MaxFlySpeed,brake=m.BrakingDecelerationFlying}
            m:StopMovementImmediately()
            m:SetMovementMode(5,0)
            assert(m.MovementMode==5,"Flying mode unavailable")
            m.MaxFlySpeed=950
            m.BrakingDecelerationFlying=3600
        end
        if key==7 then
            state.ghost=not state.ghost
            p:SetActorEnableCollision(not state.ghost)
            return report(state.ghost and "Noclip on - 0 to return" or "Collision on - still flying")
        elseif key==8 then
            state.fast=not state.fast
            m.MaxFlySpeed=state.fast and 2400 or 950
            return report(state.fast and "Turbo on" or "Turbo off")
        elseif key==11 or key==12 then
            local v=position(p)
            v.Z=v.Z+(key==11 and 1 or -1)*(state.fast and 500 or 150)
            p:K2_SetActorLocation(v,not state.ghost,{},true)
        else report("Fly with WASD and PgUp / PgDn") end
    end
    return F
end
