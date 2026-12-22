-- One short-lived marker per player. Find candidates on a click, never per frame.
return function(api)
    local M={marks={}}
    local nextPing,heard=0,0
    local valid=api.valid
    function M.clear()
        M.marks={}
        nextPing,heard=0,0
    end
    function M.point(x,y,z)
        x,y,z=tonumber(x),tonumber(y),tonumber(z)
        if x and y and z and math.abs(x)<=1e7 and math.abs(y)<=1e7 and math.abs(z)<=1e7 then
            return {X=x,Y=y,Z=z}
        end
    end
    function M.receive(f,key,peer,now)
        if key=="-" or key~=peer or f[2]~=key or #f~=6 or now<heard then return end
        if f[3]~="NPC" and f[3]~="Coin" and f[3]~="Here" then return end
        local p=M.point(f[4],f[5],f[6])
        if not p then return end
        heard=now+.35
        M.marks.peer={p=p,map=key,label=f[3],expires=now+8}
        api.notify("Friend marked    "..f[3])
    end
    function M.ping(key,now)
        if now<nextPing or key=="-" then return end
        local pc=api.controller()
        local cam=valid(pc) and pc.PlayerCameraManager
        if not valid(cam) then return end
        local loc=cam:GetCameraLocation()
        local x,y,z=loc.X,loc.Y,loc.Z
        local r=cam:GetCameraRotation()
        local pitch,yaw=math.rad(r.Pitch),math.rad(r.Yaw)
        local dx,dy,dz=math.cos(pitch)*math.cos(yaw),math.cos(pitch)*math.sin(yaw),math.sin(pitch)
        local best=math.huge
        local pos,label={X=x+dx*900,Y=y+dy*900,Z=z+dz*900},"Here"
        local function candidate(actor,kind)
            if not valid(actor) then return end
            local a
            if kind=="Coin" then
                if actor.CoinCollected or actor.bHidden then return end
                local mesh=actor.StaticMesh
                if valid(mesh) then a=mesh:K2_GetComponentLocation() end
            end
            a=a or actor:K2_GetActorLocation()
            local u,v,w=a.X-x,a.Y-y,a.Z-z
            local depth=u*dx+v*dy+w*dz
            if depth<20 or depth>8000 then return end
            local miss=math.max(0,u*u+v*v+w*w-depth*depth)
            local tolerance=(kind=="NPC" and 85 or 40)+depth*.045
            local score=miss/(tolerance*tolerance)+depth/80000
            if score<=1 and score<best then
                best,label,pos=score,kind,{X=a.X,Y=a.Y,Z=a.Z}
            end
        end
        for _,a in ipairs(FindAllOf("BP_CharacterInteractionTrigger_C") or {}) do pcall(candidate,a,"NPC") end
        for _,a in ipairs(FindAllOf("BP_Coin_C") or {}) do pcall(candidate,a,"Coin") end
        nextPing=now+.55
        M.marks.self={p=pos,map=key,label=label,expires=now+8}
        api.send(string.format("CAMP2\tping\t%s\t%s\t%.1f\t%.1f\t%.1f",key,label,pos.X,pos.Y,pos.Z))
        api.notify("Marked    "..label)
    end
    function M.project(which,key,now)
        local m=M.marks[which]
        if not m then return end
        if m.expires<now or key~=m.map then M.marks[which]=nil;return end
        local lib=StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
        local pc=api.controller()
        local s={}
        if valid(pc) and valid(lib) and lib:ProjectWorldLocationToWidgetPosition(pc,
            {X=m.p.X,Y=m.p.Y,Z=m.p.Z+60},s,true) and s.X and s.Y then
            return {X=s.X,Y=s.Y},m.label
        end
    end
    return M
end
