-- A short-lived, collision-free copy travels from the peer's paw to
-- the confirmed hit. Only the normal placement queue writes a save row.
return function(api)
    local P,active={},{}
    function P.drop(g)
        local flight=active[g]
        active[g]=nil
        if flight and api.valid(flight.actor) then pcall(function() flight.actor:K2_DestroyActor() end) end
    end
    function P.clear()
        for g in pairs(active) do P.drop(g) end
    end
    function P.begin(f,now,bean,held)
        local g=f[1]
        if active[g] then return math.max(0,active[g].finish-now) end
        if not api.safe(bean) or bean.bHidden then return end
        local visual=api.look.decode(f[22])
        local path=visual and visual.mesh
        if not path or path=="-" then
            if not held or held.kind~="S" then return end
            path=held.mesh
        end
        local asset=api.look.asset(path,"StaticMesh")
        if not asset then return end
        local hand=held and held.attach=="ObjectLeft" and "LeftHand" or "RightHand"
        local socket=FName(hand)
        local p=bean.Mesh:DoesSocketExist(socket) and api.point(bean.Mesh:GetSocketLocation(socket))
        local hit=api.point({X=tonumber(f[7]),Y=tonumber(f[8]),Z=tonumber(f[9])})
        if not p or not hit then return end
        local x,y,z=hit.X-p.X,hit.Y-p.Y,hit.Z-p.Z
        local dist=math.sqrt(x*x+y*y+z*z)
        if dist<20 or dist>5000 then return end
        local count=0
        for _ in pairs(active) do count=count+1 end
        if count>=4 then return end
        local duration=math.min(.48,.23+dist/4000)
        local world,cls=api.world(),StaticFindObject("/Script/Engine.StaticMeshActor")
        if not api.valid(world) or not api.valid(cls) then return end
        local actor=world:SpawnActor(cls,p,{Pitch=0,Yaw=0,Roll=0})
        if not api.valid(actor) then return end
        local flight={actor=actor,p=p,x=x,y=y,z=z,height=math.min(105,.16*dist),
            start=now,finish=now+duration}
        active[g]=flight
        local ok=pcall(function()
            actor:SetActorEnableCollision(false)
            local c=actor.StaticMeshComponent
            c:SetMobility(2)
            c:SetCollisionEnabled(0)
            assert(c:SetStaticMesh(asset)~=false)
            local a,b,d=(f[21] or ""):match("^mesh:([%d%.%-]+),([%d%.%-]+),([%d%.%-]+):")
            local scale=api.scale(a,b,d) or api.scale(f[10],f[11],f[12])
            if scale then actor:SetActorScale3D(scale) end
            if visual then api.look.materials(c,visual) end
        end)
        if not ok then P.drop(g); return end
        return duration
    end
    function P.tick(now,hidden)
        for g,f in pairs(active) do
            if hidden or now>f.finish+.6 or not api.valid(f.actor) then P.drop(g)
            else
                local t=math.max(0,math.min(1,(now-f.start)/(f.finish-f.start)))
                local p={X=f.p.X+t*f.x,Y=f.p.Y+t*f.y,Z=f.p.Z+t*f.z+4*f.height*t*(1-t)}
                if not pcall(function() f.actor:K2_SetActorLocation(p,false,{},true) end) then P.drop(g) end
            end
        end
    end
    return P
end
