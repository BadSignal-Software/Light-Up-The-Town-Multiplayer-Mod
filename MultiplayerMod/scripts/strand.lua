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
function L.trim(name)
    if type(name)~="string" then return end
    local key=name:lower()
    if key:find("garland",1,true) then return "Garland" end
    if key:find("tinsel",1,true) then return "Tinsel" end
end
function L.special(name)
    if type(name)~="string" then return end
    local key=name:lower()
    if key:find("/props/",1,true) then return end
    if key:find("icicle",1,true) then return "Icicle" end
    if key:find("heart",1,true) or (key:find("love",1,true) and not key:find("glove",1,true)) then return "Heart" end
    if key:find("star",1,true) and not key:find("start",1,true) then return "Star" end
end
function L.styleName(name)
    if type(name)~="string" then return end
    local trim=L.trim(name)
    if trim then return trim end
    local key=name:lower()
    if not (key:find("/cables/",1,true) or key:find("stringlight",1,true)) then return end
    local _,pos=key:find("/ds_stringlights?_")
    local suffix=pos and name:sub(pos+1):match("^([%w_]+)%.")
    local shape=L.special(name)
    -- Preserve the family if the asset name only describes the colour.
    if shape and not L.special(suffix) then
        return suffix and (shape.."_"..suffix):sub(1,48) or shape
    end
    return suffix
end
function L.style(pawn,path)
    -- Some tools reuse the same mesh and GUID after an inventory change.
    local asset=pawn.CurrentDecorationASS
    local name=path(asset) or ""
    return L.styleName(name)
end
-- The held bundle often uses the common skeletal mesh, while the
-- individual lights come from an instanced component on the cable.
-- Cache plain descriptors only, and only for the three shaped families.
local models={}
function L.resetModels() models={} end
function L.model(style)
    return models[style] and models[style].model
end
function L.observe(style,actor,data,look)
    local family=L.special(style)
    if not family or not look then return end
    local known=models[style]
    if not known or known.rank<5 then
        local ok,model,rank=pcall(look.light,actor,data,family,L.special)
        if ok and model and (not known or rank>known.rank) then
            known={model=model,rank=rank}
            models[style]=known
        end
    end
    return known and known.model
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
    if L.trim(w.style) then return "/Engine/BasicShapes/Sphere.Sphere",4.5 end
    local shape=L.special(w.style)
    if shape and w.lamp then return w.lamp.mesh,shape=="Icicle" and 14 or 10 end
    if w.mesh==L.lantern then
        local name=w.style=="LanternSmall" and "LanternSmall" or "LanternLarge"
        return lunar..name.."."..name, name=="LanternSmall" and 8 or 12
    end
    if (w.palette or ""):match("^neon") then return "/Engine/BasicShapes/Sphere.Sphere",2.7 end
    return L.bulb,10.6
end
function L.scale(w)
    if L.trim(w.style) then
        if math.min(w.sx or 0,w.sy or 0,w.sz or 0)<.15 then w.sx,w.sy,w.sz=1,1,1 end
        return
    end
    -- A tool can be very small for a few frames as it fades in or out.
    -- Never let that temporary transform replace the stable equipped size.
    -- HeldCableSK uses the same equipped size for all its materials.
    -- The large and small lanterns share a separate held mesh.
    if L.special(w.style) and not w.mesh:find("HeldCableSK",1,true) and
        math.min(w.sx or 0,w.sy or 0,w.sz or 0)>.15 then return end
    local s=w.mesh==L.lantern and 1 or .639
    w.sx,w.sy,w.sz=s,s,s
end
-- Tinsel items can have an invisible helper slot before the foil. A MID
-- name is temporary, so also consider the packaged parent from the sender.
function L.fabric(comp,w,valid,path)
    local best,rank
    for i=0,math.min(8,comp:GetNumMaterials())-1 do
        local mat=comp:GetMaterial(i)
        if valid(mat) then
            local slot=w.look and w.look.slots[i]
            local name=((path(mat) or "").." "..(slot and slot.base or "")):lower()
            if not name:find("invis") and not name:find("hidden") and not name:find("transparent") then
                local score=L.trim(name)==w.style and 3 or name:find("foil") and 2 or 1
                if not rank or score>rank then best,rank=mat,score end
            end
        end
    end
    return best
end
function L.dispose(wire)
    if not wire then return end
    pcall(L.hide,wire,true)
    for _,a in ipairs(wire.lamps or {}) do
        pcall(function() if a:IsValid() then a:K2_DestroyActor() end end)
    end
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
        c.CableWidth=api.width or (neon and 4.3 or 3.8)
        c.CableLength=70
        c.bAttachStart=true
        c.bAttachEnd=true
        c.EndLocation={X=0,Y=0,Z=0}
        assert(api.valid(api.tip) and api.class(api.tip)=="StaticMeshComponent")
        assert(api.valid(api.start) and api.class(api.start):find("Component",1,true))
        assert(actor:K2_AttachToComponent(api.start,api.socket,2,2,1,false)~=false)
        c:SetAttachEndToComponent(api.tip,api.none)
        local mat=api.fabric or api.asset(neon and tube or black)
        if api.valid(mat) then c:SetMaterial(0,mat) end
        return {parts={actor},native=true,length=70,drive=api.drive,foil=api.foil}
    end)
    if ok then return wire end
    if actor then L.dispose({parts={actor}}) end
end

function L.make(world,from,neon,api)
    if not L.point(from) then return nil,"missing hand location" end
    -- Prefer a controllable span. On builds without the particle setter,
    -- use the segmented version if the engine cylinder is packaged.
    -- Tinsel has no lamp pool to align. Prefer the continuous UVs of
    -- the native cable even on builds with only the stock solver.
    local cable=(api.drive~=false or api.foil) and tether(world,from,neon,api)
    if cable then return cable end
    local wire={parts={}}
    local ok,err=pcall(function()
        local shape=api.asset("/Engine/BasicShapes/Cylinder.Cylinder")
        local material=api.fabric or api.asset(neon and tube or black)
        if not api.valid(material) then material=api.asset("/Game/Meshes/Decorations/M_CableBase.M_CableBase") end
        local cls=api.carrier
        assert(api.valid(cls) and api.valid(shape) and api.class(shape)=="StaticMesh" and api.valid(material))
        local width=api.width and api.width/100 or neon and 0.043 or 0.038
        wire.width=width
        for i=1,8 do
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
    if api.drive==false and not api.foil then
        local fallback=tether(world,from,neon,api)
        if fallback then return fallback end
    end
    return nil,err
end

-- Reuse the tip mesh and its measured scale. These never register with the
-- decoration manager. No asset lookup or actor creation on the flight tick.
function L.dress(wire,world,from,carrier,mesh,scale,tint,lantern)
    if not wire or not scale or wire.lamps then return end
    wire.lamps,wire.count,wire.spacing={},0,lantern and 115 or 65
    local s=scale*(lantern and .8 or .76)
    for i=1,(lantern and 5 or 9) do
        local a
        local ok=pcall(function()
            a=world:SpawnActor(carrier,from,{Pitch=0,Yaw=0,Roll=0})
            assert(a and a:IsValid())
            a:SetActorHiddenInGame(true)
            a:SetActorEnableCollision(false)
            local c=a.StaticMeshComponent
            c:SetMobility(2)
            c:SetCollisionEnabled(0)
            assert(c:SetStaticMesh(mesh)~=false)
            a:SetActorScale3D({X=s,Y=s,Z=s})
            if tint then tint(c,i) end
        end)
        if not ok then
            if a then L.dispose({parts={a}}) end
            break
        end
        wire.lamps[i]=a
    end
end

function L.hide(wire,value)
    if not wire or wire.hidden==value then return end
    if value then
        for i=1,#(wire.lamps or {}) do
            local a=wire.lamps[i]
            if a:IsValid() then a:SetActorHiddenInGame(true) end
        end
        wire.count=0
    end
    for _,a in ipairs(wire.parts) do
        if a:IsValid() then a:SetActorHiddenInGame(value) end
    end
    wire.hidden=value
end

local function light_span(wire,points,length,flying)
    if not wire.lamps then return end
    -- Pay bulbs out from the tip. Once the pool is full distribute them
    -- across the entire span, including on long cross-street throws.
    local spacing=math.max(wire.spacing,length/(#wire.lamps+1))
    local count=flying and math.min(#wire.lamps,math.max(0,math.floor((length-25)/spacing))) or 0
    for i=1,math.max(count,wire.count) do
        local a=wire.lamps[i]
        if a:IsValid() then
            if i<=count then
                local at=(1-i*spacing/length)*(#points-1)
                local j=math.floor(at)+1
                local p,q,t=points[j],points[j+1],at%1
                a:K2_SetActorLocation({X=p.X+(q.X-p.X)*t,Y=p.Y+(q.Y-p.Y)*t,
                    Z=p.Z+(q.Z-p.Z)*t},false,{},true)
            end
            if (i<=count)~=(i<=wire.count) then a:SetActorHiddenInGame(i>count) end
        end
    end
    wire.count=count
end

-- Fit a hanging lead from the loop to the moving bulb. A spring on the
-- middle of the lead lags turns and jumps. The two ends stay pinned.
function L.update(wire,now,hand,bulb,jiggle,yaw,flying,pinned)
    local dx,dy,dz=bulb.X-hand.X,bulb.Y-hand.Y,bulb.Z-hand.Z
    local distance=math.sqrt(dx*dx+dy*dy+dz*dz)
    if distance<2 or distance>(pinned and 15000 or 5200) then return L.hide(wire,true) end
    local comp
    if wire.native then
        if not wire.parts[1]:IsValid() then return L.hide(wire,true) end
        comp=wire.parts[1]:K2_GetRootComponent()
        -- Never resize a live solver. Only drive a verified extension,
        -- with exactly the number of points allocated by this instance.
        if wire.drive and not wire.n then
            local samples={}
            local ok=pcall(function() comp:GetCableParticleLocations(samples) end)
            if not ok or #samples>65 then wire.drive=false
            elseif #samples>=3 then wire.n=#samples-1 end
        end
    end
    local dt=math.max(.001,math.min(.05,now-(wire.t or now)))
    local reset=not wire.t or now-wire.t>.25 or wire.hidden or (wire.flying and not flying)
    wire.flying=flying
    wire.t=now
    local lag={}
    for _,k in ipairs({"X","Y","Z"}) do
        local s=wire[k]
        if reset then s={x=hand[k],v=0};wire[k]=s end
        s.v=s.v+((hand[k]-s.x)*120-10*s.v)*dt
        s.x=s.x+s.v*dt
        lag[k]=jiggle and math.max(-16,math.min(16,(s.x-hand[k])*.68)) or 0
    end
    -- Bow forward around the coat while held. As line pays out, transfer
    -- this bend toward the wrist instead of pulling the whole span sideways.
    local angle=math.rad(yaw or 0)
    local fx,fy=math.cos(angle),math.sin(angle)
    local forward=lag.X*fx+lag.Y*fy
    local guard=wire.worldSpan and 0 or math.min(27,distance*.55)
    local sag=math.min(flying and 45 or 25,distance*.32)
    if pinned then
        -- Gravity acts vertically. A nearly vertical run needs very
        -- little slack even when the lamp is high above the player.
        local drop=math.min(145,math.sqrt(dx*dx+dy*dy)*.16)
        if reset then wire.drop=drop end
        wire.drop=(wire.drop or sag)+(drop-(wire.drop or sag))*(1-math.exp(-10*dt))
        sag=wire.drop
    else wire.drop=nil end
    local n=wire.native and (wire.n or 8) or #wire.parts
    local points,length={hand},0
    for i=1,n do
        local t=i/n
        local bend=4*t*(1-t)
        local bow=flying and guard*(1-t)^3 or guard-math.min(0,forward)
        local p=points[i]
        local q={X=hand.X+dx*t+(lag.X+fx*bow)*bend,
            Y=hand.Y+dy*t+(lag.Y+fy*bow)*bend,Z=hand.Z+dz*t+(lag.Z-sag)*bend}
        points[i+1]=q
        length=length+math.sqrt((q.X-p.X)^2+(q.Y-p.Y)^2+(q.Z-p.Z)^2)
    end
    if comp then
        if not wire.drive and not pinned then length=distance+math.min(jiggle and 17 or 5,distance*.30) end
        if wire.foil then
            -- Keep the foil texture at a consistent density as line pays
            -- out instead of stretching one repeat across the street.
            local repeats=math.max(1,math.min(80,math.floor(length/36+.5)))
            if repeats~=wire.repeats then
                wire.repeats=repeats
                pcall(function() comp.TileMaterial=repeats end)
            end
        end
        if math.abs(length-wire.length)>1 then
            comp.CableLength=length
            wire.length=length
        end
        if wire.drive and wire.n then
            local ok,accepted=pcall(function() return comp:SetCableParticleLocations(points,true,true) end)
            if not ok or accepted==false then wire.drive=false end
        end
        -- If only the stock solver is available, sample its rope instead
        -- of drawing the lights on an unrelated synthetic arc.
        if not wire.drive and flying and wire.lamps then
            local ok,actual=pcall(function()
                local raw,out={},{}
                comp:GetCableParticleLocations(raw)
                if #raw<2 or #raw>65 then return end
                for i,v in ipairs(raw) do
                    local wrapped,p=pcall(function() return v:get() end)
                    out[i]=assert(L.point(wrapped and p or v))
                end
                local function near(a,b)
                    return (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2<=12^2
                end
                -- A stock solver may still expose the previous hand pose.
                -- Never leave the bulbs at that position after a move.
                if not near(out[1],hand) or not near(out[#out],bulb) then return end
                -- Even with both ends pinned the middle can still be at
                -- the previous hand position after a large movement.
                local arc=0
                for i=2,#out do
                    local a,b=out[i-1],out[i]
                    arc=arc+math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2)
                    if arc>length*1.5+35 then return end
                end
                return out
            end)
            if ok and actual then points=actual end
        end
    else
        for i,a in ipairs(wire.parts) do
            local p,q=points[i],points[i+1]
            local u,v,w=q.X-p.X,q.Y-p.Y,q.Z-p.Z
            local h=math.sqrt(u*u+v*v)
            local len=math.sqrt(h*h+w*w)
            -- Engine cylinder is 100 cm long along local Z, centred at origin.
            a:K2_SetActorLocationAndRotation({X=(p.X+q.X)*.5,Y=(p.Y+q.Y)*.5,Z=(p.Z+q.Z)*.5},
                {Pitch=-math.deg(math.atan(h,w)),Yaw=math.deg(math.atan(v,u)),Roll=0},false,{},true)
            a:SetActorScale3D({X=wire.width,Y=wire.width,Z=(len+.55)/100})
        end
    end
    L.hide(wire,false)
    light_span(wire,points,length,flying)
end
return L
