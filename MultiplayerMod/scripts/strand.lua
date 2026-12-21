-- The game owns the held tool and the placed decoration. These visuals
-- belong only to the remote character and never enter the save manager.
local L={}
local lunar="/Game/Meshes/Decorations/ValentinesLunar/Lantern/"
L.lantern=lunar.."LanternHeldItem.LanternHeldItem"
L.bulb="/Game/Meshes/Decorations/bigbulb.bigbulb"
local tube="/Game/Meshes/Decorations/M_Cable_Neon01.M_Cable_Neon01"
local black="/Game/Meshes/Decorations/MI_Cable_Black.MI_Cable_Black"
local function finite(v)
    return type(v)=="number" and math.abs(v)<1e7
end
function L.point(p)
    if p and finite(p.X) and finite(p.Y) and finite(p.Z) then
        return {X=p.X,Y=p.Y,Z=p.Z}
    end
end
function L.style(pawn,path)
    -- Some tools reuse the same mesh and GUID after an inventory change.
    local asset=pawn.CurrentDecorationASS
    local name=path(asset) or ""
    return name:match("/StringLights/DS_StringLight_([%w_]+)%.")
end
function L.colors(actor)
    -- The item blueprint exposes its colour array before the dynamic
    -- material exists. Copy values during iteration, never the wrappers.
    local palette={}
    actor.Colors:ForEach(function(_,entry)
        if #palette>=6 then return end
        local c=entry:get()
        local r,g,b=c.R,c.G,c.B
        if finite(r) and finite(g) and finite(b) and math.min(r,g,b)>=0 and math.max(r,g,b)<=100 then
            palette[#palette+1]=string.format("%.4f,%.4f,%.4f",r,g,b)
        end
    end)
    local n=#palette
    if n==0 then return end
    for i=n+1,6 do palette[i]=palette[(i-1)%n+1] end
    return table.concat(palette,"|")
end
function L.lead(w)
    if w.mesh==L.lantern then
        local name=w.style=="LanternSmall" and "LanternSmall" or "LanternLarge"
        return lunar..name.."."..name, name=="LanternSmall" and 8 or 12
    end
    if (w.palette or ""):match("^neon") then return "/Engine/BasicShapes/Sphere.Sphere",2.4 end
    return L.bulb,9.5
end
function L.scale(w)
    -- A tool can be very small for a few frames as it fades in or out.
    -- Never let that temporary transform replace the stable equipped size.
    -- HeldCableSK uses the same equipped size for all its materials.
    -- The large and small lanterns share a separate held mesh.
    local s=w.mesh==L.lantern and 1 or .639
    w.sx,w.sy,w.sz=s,s,s
end
function L.dispose(wire)
    if not wire then return end
    for _,a in ipairs(wire.parts) do
        pcall(function() if a:IsValid() then a:K2_DestroyActor() end end)
    end
end

-- Use the engine's plain cable, never a BP_Decoration_Cable. Both ends
-- follow real components, so no Euler conversion or per-segment scaling
-- is needed. Keep the mesh fallback for builds without this class.
local function tether(world,from,neon,api)
    local actor
    local ok,wire=pcall(function()
        local cls=api.cable
        if not api.valid(cls) then return end
        actor=world:SpawnActor(cls,from,{Pitch=0,Yaw=0,Roll=0})
        assert(api.valid(actor))
        actor:SetActorEnableCollision(false)
        local c=actor:K2_GetRootComponent()
        assert(api.valid(c) and api.class(c)=="CableComponent")
        c:SetMobility(2)
        c:SetCollisionEnabled(0)
        c.bEnableCollision=false
        c.CableWidth=neon and 3 or 1.9
        c.CableLength=70
        c.bAttachStart=true
        c.bAttachEnd=true
        c.EndLocation={X=0,Y=0,Z=0}
        assert(api.valid(api.tip) and api.class(api.tip)=="StaticMeshComponent")
        assert(api.valid(api.start) and api.class(api.start):find("Component",1,true))
        assert(actor:K2_AttachToComponent(api.start,api.socket,2,2,1,false)~=false)
        c:SetAttachEndToComponent(api.tip,api.none)
        local mat=api.asset(neon and tube or black)
        if api.valid(mat) then c:SetMaterial(0,mat) end
        return {parts={actor},native=true,length=70}
    end)
    if ok then return wire end
    if actor then L.dispose({parts={actor}}) end
end

function L.make(world,from,neon,api)
    if not L.point(from) then return nil,"missing hand location" end
    local cable=tether(world,from,neon,api)
    if cable then return cable end
    local wire={parts={}}
    local ok,err=pcall(function()
        local shape=api.asset("/Engine/BasicShapes/Cylinder.Cylinder")
        local material=api.asset(neon and tube or black)
        if not api.valid(material) then material=api.asset("/Game/Meshes/Decorations/M_CableBase.M_CableBase") end
        local cls=api.carrier
        assert(api.valid(cls) and api.valid(shape) and api.class(shape)=="StaticMesh" and api.valid(material))
        local width=neon and 0.032 or 0.019
        wire.width=width
        for i=1,5 do
            local a=world:SpawnActor(cls,from,{Pitch=0,Yaw=0,Roll=0})
            assert(api.valid(a))
            wire.parts[i]=a
            a:SetActorHiddenInGame(true)
            a:SetActorEnableCollision(false)
            local c=a.StaticMeshComponent
            c:SetMobility(2)
            c:SetCollisionEnabled(0)
            c:SetStaticMesh(shape)
            c:SetMaterial(0,material)
        end
    end)
    if ok then return wire end
    L.dispose(wire)
    return nil,err
end

function L.hide(wire,value)
    if not wire or wire.hidden==value then return end
    for _,a in ipairs(wire.parts) do
        if a:IsValid() then a:SetActorHiddenInGame(value) end
    end
    wire.hidden=value
end

-- Fit a hanging lead from the loop to the moving bulb. A spring on the
-- middle of the lead lags turns and jumps. The two ends stay pinned.
function L.update(wire,now,hand,bulb,jiggle)
    local dx,dy,dz=bulb.X-hand.X,bulb.Y-hand.Y,bulb.Z-hand.Z
    local distance=math.sqrt(dx*dx+dy*dy+dz*dz)
    if distance<2 or distance>5200 then return L.hide(wire,true) end
    if wire.native then
        -- Leave some slack at rest and pay the lead out in flight. Never
        -- alter NumSegments on a live solver or write its particle array.
        local length=distance+math.min(jiggle and 17 or 5,distance*.30)
        if math.abs(length-wire.length)>1 then
            local actor=wire.parts[1]
            if not actor:IsValid() then return end
            actor:K2_GetRootComponent().CableLength=length
            wire.length=length
        end
        return L.hide(wire,false)
    end
    local dt=math.max(.001,math.min(.05,now-(wire.t or now)))
    local reset=not wire.t or now-wire.t>.25
    wire.t=now
    local lag={}
    for _,k in ipairs({"X","Y","Z"}) do
        local s=wire[k]
        if reset then s={x=hand[k],v=0};wire[k]=s end
        s.v=s.v+((hand[k]-s.x)*180-17*s.v)*dt
        s.x=s.x+s.v*dt
        lag[k]=jiggle and math.max(-12,math.min(12,(s.x-hand[k])*.48)) or 0
    end
    local sag=math.min(24,distance*.29)
    local x,y,z=hand.X,hand.Y,hand.Z
    for i,a in ipairs(wire.parts) do
        local t=i/#wire.parts
        local bend=4*t*(1-t)
        local nx=hand.X+dx*t+lag.X*bend
        local ny=hand.Y+dy*t+lag.Y*bend
        local nz=hand.Z+dz*t+(lag.Z-sag)*bend
        local u,v,w=nx-x,ny-y,nz-z
        local h=math.sqrt(u*u+v*v)
        local len=math.sqrt(h*h+w*w)
        -- Engine cylinder is 100 cm long along local Z, centred at origin.
        a:K2_SetActorLocationAndRotation({X=(x+nx)*.5,Y=(y+ny)*.5,Z=(z+nz)*.5},
            {Pitch=-math.deg(math.atan(h,w)),Yaw=math.deg(math.atan(v,u)),Roll=0},false,{},true)
        a:SetActorScale3D({X=wire.width,Y=wire.width,Z=(len+.55)/100})
        x,y,z=nx,ny,nz
    end
    L.hide(wire,false)
end
return L
