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
    -- The manager may register a GUID before its visible component exists.
    -- Keep one stationary copy at the hit through that short hand-off.
    function P.handoff(g,actor)
        local flight=active[g]
        if not flight then return true end
        if not api.valid(actor) or actor.bHidden==true then return false end
        local c
        pcall(function() c=actor.DecStaticMesh end)
        if flight.family then c=api.look.variantMesh(actor,c,flight.family,"SM") end
        if not api.valid(c) or not api.valid(c.StaticMesh) or c.bVisible==false or c.bHiddenInGame==true then return false end
        P.drop(g)
        return true
    end
    local function rotation(f)
        local x,y,z,w=tonumber(f[3]),tonumber(f[4]),tonumber(f[5]),tonumber(f[6])
        if not (x and y and z and w) then return end
        local n=x*x+y*y+z*z+w*w
        if not (n>.98 and n<1.02) then return end
        local pitch=math.asin(math.max(-1,math.min(1,2*(z*x-w*y)/n)))
        return {Pitch=math.deg(pitch),Yaw=math.deg(math.atan(2*(w*z+x*y),n-2*(y*y+z*z))),
            Roll=math.deg(math.atan(-2*(w*x+y*z),n-2*(x*x+y*y)))}
    end
    local function scaleOf(f)
        local a,b,d=(f[21] or ""):match("^mesh:([%d%.%-]+),([%d%.%-]+),([%d%.%-]+):")
        return api.scale(a,b,d) or api.scale(f[10],f[11],f[12])
    end
    function P.adjust(f,now)
        local flight=active[f[1]]
        if not flight then return end
        local hit=api.point({X=tonumber(f[7]),Y=tonumber(f[8]),Z=tonumber(f[9])})
        if not hit then return end
        flight.scale,flight.rot=scaleOf(f) or flight.scale,rotation(f) or flight.rot
        if hit.X==flight.p.X+flight.x and hit.Y==flight.p.Y+flight.y and hit.Z==flight.p.Z+flight.z then return end
        -- Blend a refined hit over the remaining arc without launching
        -- a second actor or jumping back to the hand.
        local point=flight.pos or flight.p
        local t=math.min(1,math.max(0,(now-flight.start)/(flight.finish-flight.start)))
        flight.height=flight.height*(1-t)^2
        flight.x,flight.y,flight.z=hit.X-point.X,hit.Y-point.Y,hit.Z-point.Z
        flight.p,flight.start=point,now
        flight.finish=math.max(now+.001,flight.finish)
    end
    function P.begin(f,now,bean,held,visualActor)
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
        local same=held and held.mesh==path
        if same and p and api.valid(visualActor) then
            local here=api.point(visualActor:K2_GetActorLocation())
            if here and (here.X-p.X)^2+(here.Y-p.Y)^2+(here.Z-p.Z)^2<100^2 then p=here end
        end
        local hit=api.point({X=tonumber(f[7]),Y=tonumber(f[8]),Z=tonumber(f[9])})
        if not p or not hit then return end
        local x,y,z=hit.X-p.X,hit.Y-p.Y,hit.Z-p.Z
        local dist=math.sqrt(x*x+y*y+z*z)
        if dist<20 or dist>5000 then return end
        local count=0
        for _ in pairs(active) do count=count+1 end
        if count>=4 then return end
        local duration=math.min(.48,.26+dist/4000)
        local world,cls=api.world(),StaticFindObject("/Script/Engine.StaticMeshActor")
        if not api.valid(world) or not api.valid(cls) then return end
        local actor=world:SpawnActor(cls,p,{Pitch=0,Yaw=0,Roll=0})
        if not api.valid(actor) then return end
        local flight={actor=actor,p=p,x=x,y=y,z=z,height=math.min(105,.16*dist),
            start=now,finish=now+duration,release=now,duration=duration,rot=rotation(f),
            family=api.look.variant(f[18]) or api.look.variant(f[2]),scale=scaleOf(f),
            initial=same and api.scale(held.sx,held.sy,held.sz)}
        active[g]=flight
        local ok=pcall(function()
            actor:SetActorEnableCollision(false)
            local c=actor.StaticMeshComponent
            c:SetMobility(2)
            c:SetCollisionEnabled(0)
            assert(c:SetStaticMesh(asset)~=false)
            local scale=flight.initial or flight.scale
            if scale then actor:SetActorScale3D(scale) end
            if visual then pcall(api.look.materials,c,visual) end
        end)
        if not ok then P.drop(g); return end
        return duration
    end
    function P.tick(now,hidden)
        for g,f in pairs(active) do
            if hidden or now>f.finish+.8 or not api.valid(f.actor) then P.drop(g)
            else
                local t=math.max(0,math.min(1,(now-f.start)/(f.finish-f.start)))
                local p={X=f.p.X+t*f.x,Y=f.p.Y+t*f.y,Z=f.p.Z+t*f.z+4*f.height*t*(1-t)}
                local u=math.min(1,math.max(0,(now-f.release)/f.duration))
                f.pos=p
                if f.scale and f.initial then
                    local k=u*u*(3-2*u)
                    local s={}
                    for _,axis in ipairs({"X","Y","Z"}) do
                        s[axis]=f.initial[axis]*(1-k)+f.scale[axis]*k
                    end
                    pcall(function() f.actor:SetActorScale3D(s) end)
                    if u==1 then f.initial=nil end
                elseif f.scale and f.scale~=f.applied then pcall(function() f.actor:SetActorScale3D(f.scale) end) end
                f.applied=f.scale
                local moved=false
                if f.rot then
                    local r={Pitch=f.rot.Pitch*u-28*math.sin(math.pi*u),Yaw=f.rot.Yaw*u,Roll=f.rot.Roll*u}
                    local ok,result=pcall(function() return f.actor:K2_SetActorLocationAndRotation(p,r,false,{},true) end)
                    moved=ok and result~=false
                end
                if not moved and not pcall(function() f.actor:K2_SetActorLocation(p,false,{},true) end) then P.drop(g) end
            end
        end
    end
    return P
end
