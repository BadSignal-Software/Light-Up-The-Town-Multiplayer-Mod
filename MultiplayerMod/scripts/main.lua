-- LUTTNet v1.6.1 - Light Up The Town (UE4SS Lua)
-- Syncs: decoration place / edit / delete / swap, plus a puppet for the remote player.
-- Transport: appends lines to luttnet_out.txt, polls luttnet_in.txt (RoomClient.cs or the legacy TCP bridge).

local UEHelpers = require("UEHelpers")

-- Files live next to the mod (Mods/LUTTNet/), found from this script's own path,
-- so they don't depend on the game's working directory.
local function script_dir()
    local ok, src = pcall(function() return debug.getinfo(1, "S").source end)
    if ok and type(src) == "string" then
        src = src:gsub("^@", ""):gsub("\\", "/")
        local dir = src:match("^(.*)/[Ss]cripts/[^/]*$") or src:match("^(.*)/[^/]*$")
        if dir then return dir .. "/" end
    end
    return ""
end
local BASE = script_dir()

local CFG = {
    lab = false,
    out_file       = BASE .. "luttnet_out.txt",
    in_file        = BASE .. "luttnet_in.txt",
    puppet_class   = "/Game/Blueprints/BP_HolidayCharacter.BP_HolidayCharacter_C",
    send_particles = true,    -- cable shape; if applying a cable fails the mod retries without it
    post_create    = {},   -- avoid re-running placement/attachment logic on remotely restored decorations
    clone_offset   = 300,     -- how far (units) the F1 test clone is placed from the original
    sync_swap      = true,    -- replicate SwapDecoration (style/type change)
    enable_puppet      = true,   -- show the other player (set false to test if the puppet causes crashes)
    puppet_delay       = 3.0,    -- seconds after connecting before the puppet is spawned
    enable_decorations = true,   -- apply decoration changes from the other player (false = positions only)
    sync_animation = true,    -- movement and the remote player's throw montage
    sync_held_item = true,    -- master switch for held-item sync (what the other player carries)
    held_send      = true,    -- this machine tells the other player what it is holding
    held_show      = true,    -- this machine shows what the other player is holding
    held_use_hand_bone = true, -- attach held items to Bean's LeftHand/RightHand bone (false = old ObjectLeft/ObjectRight points)
    held_trace     = true,    -- crash breadcrumbs: if the game dies inside a held-item step, the next launch turns that side off
    jiggle_lights  = true,    -- bounce newly thrown strings while keeping their ends fixed
    debug_anim     = false,    -- log puppet speed about once a second (set false once animations work)
    tick_ms        = 33,      -- game thread, including live input and decoration updates
}

local MGR = "/Game/Blueprints/DecorationManager/BP_DecorationManager.BP_DecorationManager_C"
local PROP = "/Game/Blueprints/Decorations/Props/BP_Decoration_Prop.BP_Decoration_Prop_C"

-- Some styles can register their own prop Blueprint. Keep the same
-- preview, scale and replay checks on those subclasses as on the base prop.
local appearance
function CFG.isProp(cls,style)
    if cls==PROP then return true end
    if type(cls)~="string" or not cls:match("^/Game/Blueprints/") then return false end
    if cls:find("Cable",1,true) then return appearance and appearance.variant(style)=="Bauble" end
    return (cls:match("^/Game/Blueprints/Decorations/Props/") and cls:match("%.BP_Decoration_[%w_]+_C$"))
        or (appearance and (appearance.variant(style) or appearance.variant(cls)))
end
function CFG.needsStyle(f)
    -- A specialised Blueprint can supply its own model without a data
    -- asset. The base prop still requires one.
    return CFG.isProp(f[2],f[18]) and
        (f[2]==PROP or (f[18] and f[18]~="-") or not appearance.variant(f[2]))
end

-- Struct_DecorationSaveInfo field names (taken from StructDump.txt)
local F = {
    guid   = "GUID_40_8CEB54CB4370901697C12EAAA5622738",
    class  = "Class_38_07E9BBC945681DD2B30A67AE86A668A3",
    start  = "StartTransform_54_CA43A55D4AB4AEE8AFACFE94C75A2249",
    endloc = "EndLocation_34_CD0BDC6340F777CA608C0DADC3997CFE",
    len    = "Length_32_96952E8A4D0D5866C7999080E30C3710",
    parent = "ParentDecoration_28_E4A99FBE4819F4C06E8E20A8712D0013",
    style  = "DecStyleInfo_48_20810CE44AA9DB54BD391792181AC115",
    part   = "ParticlePositions_58_28DA0FB54E7A5EA37BE327BA13DD364A",
    adj    = "UserAttacherAdjustment_52_5C8A6E224C39074EB2A2AB9321504D81",   -- Map<Enum_UserAdjustmentType, Struct_AdjustmentRawData>
    actor  = "ActorRef_30_1628099C45F5C07BEFA560915FF694C4",                -- local-only, read from the master list
}

-- Struct_AdjustmentRawData fields
local RAW = {
    float = "Float_2_DA197CAF4A187BB48BD912BC360C6031",
    bool  = "Bool_7_73560D444D3C409A0210D787351F6211",
    int   = "Int_9_B28930C54F77003ADE54918A464B77AD",
    vec   = "Vector_14_27032DEB4BDE64E9033F9487B2311D74",
    valid = "Validated_16_80D10EDF415EA41371A2D09FF70FC626",
}

local town, campaign
local connected = false
local connectedAt = 0
local on_tick   -- defined near the bottom; driven by the game thread, see install_hooks
local applying  = false      -- true while we replay a remote change (stops echo)
local lastCore  = {}         -- guid string -> last serialized state (diff filter)
local suppress  = {}         -- guid string -> os.clock() until which local events are ignored
local queue     = {}         -- inbound lines waiting for the game thread
local inOffset  = 0
local puppet, target = nil, nil
local pawnCache = nil

local function log(fmt, ...) print(string.format("[LUTTNet] " .. fmt .. "\n", ...)) end
local function vlog(...) if CFG.lab and connected then log(...) end end

---------------------------------------------------------------- helpers
-- A snapshot can contain hundreds of rows. Open the helper's outbox once
-- per game tick, in order. Never carry unsent rows into another connection.
CFG.outgoing={}
function CFG.flushOutbox()
    if #CFG.outgoing==0 then return end
    if not connected then CFG.outgoing={};return end
    local f=io.open(CFG.out_file,"a")
    if not f then
        if #CFG.outgoing>4096 then
            log("room outbox unavailable, resync after restoring file access")
            CFG.outgoing={}
        end
        return
    end
    local written=f:write(table.concat(CFG.outgoing,"\n"),"\n")
    local closed=f:close()
    CFG.outgoing={}
    if not written or not closed then log("room outbox write failed") end
end
local function send(line)
    if not connected then return end
    CFG.outgoing[#CFG.outgoing+1]=line
    if not CFG.outgoing.batching then CFG.flushOutbox() end
end

local function guidStr(g) return string.format("%d:%d:%d:%d", g.A, g.B, g.C, g.D) end

local function parseGuid(s)
    local a, b, c, d = s:match("^(-?%d+):(-?%d+):(-?%d+):(-?%d+)$")
    return { A = tonumber(a) or 0, B = tonumber(b) or 0, C = tonumber(c) or 0, D = tonumber(d) or 0 }
end

local function num(x) return string.format("%.3f", x or 0) end

local function objPath(o)
    if o == nil then return "-" end
    local ok, res = pcall(function()
        if not o:IsValid() then return "-" end
        local n = o:GetFullName()
        return n:match("^%S+%s+(.+)$") or n
    end)
    return ok and res or "-"
end

local function findObj(path)
    if not path or path == "-" or path:lower():find("/engine/transient",1,true) then return nil end
    local ok, o = pcall(StaticFindObject, path)
    if ok and o and o:IsValid() then return o end
    if LoadAsset then
        pcall(LoadAsset, (path:gsub("_C$", "")))
        ok, o = pcall(StaticFindObject, path)
        if ok and o and o:IsValid() then return o end
    end
    return nil
end

local managerThisTick
local function getMgr()
    if managerThisTick and managerThisTick:IsValid() then return managerThisTick end
    local list = FindAllOf("BP_DecorationManager_C")
    if list then
        for _, m in ipairs(list) do
            if m:IsValid() and m:GetFName():ToString():sub(1, 9) ~= "Default__" then managerThisTick=m; return m end
        end
    end
    return nil
end

local function getPawn()
    if pawnCache and pawnCache:IsValid() then return pawnCache end
    local pc = UEHelpers.GetPlayerController()
    if pc and pc:IsValid() then
        local p = pc:K2_GetPawn()
        if p and p:IsValid() then pawnCache = p; return p end
    end
    return nil
end

---------------------------------------------------------------- (de)serialization
local function adj_of(info)
    local parts = {}
    pcall(function()
        info[F.adj]:ForEach(function(k, v)
            pcall(function()
                local t, r = k:get(), v:get()
                local vec = r[RAW.vec]
                parts[#parts + 1] = string.format("%d:%.4f:%d:%d:%.3f:%.3f:%.3f:%d",
                    t, r[RAW.float] or 0, r[RAW.bool] and 1 or 0, r[RAW.int] or 0,
                    vec.X, vec.Y, vec.Z, r[RAW.valid] and 1 or 0)
            end)
        end)
    end)
    if #parts == 0 then return "-" end
    table.sort(parts)
    return table.concat(parts, "|")
end

-- core = guid, class, 10 transform numbers, 3 end-location numbers, length, parent guid, style path
local function core_of(info, g)
    local t = info[F.start]
    local r, p, s = t.Rotation, t.Translation, t.Scale3D
    local e = info[F.endloc]
    return table.concat({
        g, objPath(info[F.class]),
        num(r.X), num(r.Y), num(r.Z), num(r.W),
        num(p.X), num(p.Y), num(p.Z),
        num(s.X), num(s.Y), num(s.Z),
        num(e.X), num(e.Y), num(e.Z),
        num(info[F.len]), guidStr(info[F.parent]), objPath(info[F.style]),
        adj_of(info),
    }, "\t")
end

local function particles(info)
    if not CFG.send_particles then return "-" end
    local parts = {}
    pcall(function()
        info[F.part]:ForEach(function(_, el)
            local v = el:get()
            parts[#parts + 1] = string.format("%.1f,%.1f,%.1f", v.X, v.Y, v.Z)
        end)
    end)
    if #parts == 0 then return "-" end
    return table.concat(parts, "|")
end

local function decode_curve(str)
    local arr = {}
    for x, y, z in str:gmatch("(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)") do
        arr[#arr + 1] = { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
    end
    return arr
end

local function is_neon(f)
    return f[18]=="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_Neon.DS_StringLight_Neon"
end

local function neon_material()
    return findObj("/Game/Meshes/Decorations/M_Cable_Neon01.M_Cable_Neon01")
end

local function build_info(f)
    local cls = findObj(f[2])
    if not cls then return nil, "class not found: " .. tostring(f[2]) end
    local function n(i) return tonumber(f[i]) or 0 end
    local info = {
        [F.guid]   = parseGuid(f[1]),
        [F.class]  = cls,
        [F.start]  = {
            Rotation    = { X = n(3),  Y = n(4),  Z = n(5),  W = n(6) },
            Translation = { X = n(7),  Y = n(8),  Z = n(9) },
            Scale3D     = { X = n(10), Y = n(11), Z = n(12) },
        },
        [F.endloc] = { X = n(13), Y = n(14), Z = n(15) },
        [F.len]    = n(16),
        [F.parent] = parseGuid(f[17] or "0:0:0:0"),
    }
    local style = findObj(f[18])
    if CFG.needsStyle(f) and not style then return nil, "prop style not found: " .. tostring(f[18]) end
    if f[18] and f[18]:find("/Cables/",1,true) and not style then return nil, "cable style unavailable" end
    if style then info[F.style] = style end
    if CFG.send_particles and f[20] and f[20] ~= "-" then
        info[F.part] = decode_curve(f[20])
        if is_neon(f) then
            -- Give the solver exactly the slack in the clean hanging arc.
            local length,points=0,info[F.part]
            for i=2,#points do
                local a,b=points[i-1],points[i]
                length=length+math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2)
            end
            if length>.1 and length<1e7 then info[F.len]=length end
        end
    end
    return info
end

local function short(path) return (tostring(path):match("([^%./]+)$")) or tostring(path) end

-- Pipe files are cleared on disconnect. Keep a bounded, session-local
-- record of the model choices in the existing UE4SS log, without IDs.
function CFG.modelNote(stage,style,mesh,detail)
    local key=stage.." "..short(style).." "..short(mesh)
    CFG.models=CFG.models or {count=0}
    if CFG.models[key] or CFG.models.count>=24 then return end
    CFG.models[key],CFG.models.count=true,CFG.models.count+1
    log("model %s %s",key,detail or "")
end

-- Compare two serialized cores while ignoring scale and cable length: the game reports
-- those differently after a decoration is re-created (e.g. scale 0.7 vs 1.0), which made
-- every periodic refresh look like a change and caused endless destroy/recreate loops.
local function split_tab(str)
    local t = {}
    for part in (str .. "\t"):gmatch("(.-)\t") do t[#t + 1] = part end
    return t
end

local function similar(a, b)
    if a == b then return true end
    if not a or not b then return false end
    local fa, fb = split_tab(a), split_tab(b)
    if #fa ~= #fb then return false end
    if fa[1] ~= fb[1] or fa[2] ~= fb[2] or fa[17] ~= fb[17] or fa[18] ~= fb[18] or fa[19] ~= fb[19] then return false end
    local function close(i, tol) return math.abs((tonumber(fa[i]) or 0) - (tonumber(fb[i]) or 0)) <= tol end
    if CFG.isProp(fa[2],fa[18]) then
        for i=10,12 do if not close(i, 0.002) then return false end end
    end
    for i = 3, 6 do if not close(i, 0.01) then return false end end    -- rotation
    for i = 7, 9 do if not close(i, 1.0) then return false end end     -- translation
    for i = 13, 15 do if not close(i, 1.0) then return false end end   -- end location
    return true
end

-- A save record may still contain the hand-drag shape after the anchors change.
local function anchored(curve, f)
    if not curve or curve == "-" then return false end
    local function matches(point, i)
        local x, y, z = (point or ""):match("^(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)$")
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        if not (x and y and z) then return false end
        return (x - tonumber(f[i]))^2 + (y - tonumber(f[i+1]))^2 + (z - tonumber(f[i+2]))^2 <= 4
    end
    return matches(curve:match("^([^|]+)|"), 7) and matches(curve:match("|([^|]+)$"), 13)
end

-- A wrist can still occupy the middle of a cable after the final hit.
-- Keep actual slack and obstructions, but don't publish folded throw frames.
local function stable_curve(raw,f)
    if not raw or raw=="-" then return end
    if not anchored(raw,f) then
        local reverse={}
        for s in raw:gmatch("[^|]+") do reverse[#reverse+1]=s end
        for i=1,#reverse//2 do
            local j=#reverse+1-i
            reverse[i],reverse[j]=reverse[j],reverse[i]
        end
        raw=table.concat(reverse,"|")
        if not anchored(raw,f) then return end
    end
    local pts=decode_curve(raw)
    if #pts<3 or #pts>513 then return end
    local a,b=pts[1],pts[#pts]
    local x,y,z=b.X-a.X,b.Y-a.Y,b.Z-a.Z
    local span=math.sqrt(x*x+y*y+z*z)
    if span<.1 then return end
    local length,back,progress=0,0,0
    for i=2,#pts do
        local p,q=pts[i-1],pts[i]
        local dx,dy,dz=q.X-p.X,q.Y-p.Y,q.Z-p.Z
        length=length+math.sqrt(dx*dx+dy*dy+dz*dz)
        local delta=(dx*x+dy*y+dz*z)/span
        back=back+math.max(0,-delta)
        progress=progress+delta
        if progress < -span*.2-8 or progress > span*1.2+8 then return end
    end
    local slack=math.min(span*1.8,math.max(span,tonumber(f[16]) or 0))
    if back>span*.28+10 or length>slack*1.4+15 then return end
    return raw
end

-- Read the simulation without forcing a save update inside MasterDecorationList:ForEach.
-- Copy the world-space points immediately. UE4SS wrappers must not survive the call.
local function live_curve(info)
    local actor = info[F.actor]
    if not actor or not actor:IsValid() then return nil, "no actor" end
    local cls = StaticFindObject("/Script/CableComponent.CableComponent")
    if not cls or not cls:IsValid() then return nil, "class missing" end
    local comp = actor:GetComponentByClass(cls)
    if not comp or not comp:IsValid() then return nil, "component missing" end
    local points, parts = {}, {}
    comp:GetCableParticleLocations(points)
    for i, v in ipairs(points) do
        -- Some UE4SS builds expose array elements as wrappers instead of vectors.
        local ok, point = pcall(function() return v:get() end)
        if ok and point then v = point end
        local x, y, z = v.X, v.Y, v.Z
        if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
            return nil, "unreadable particle " .. i .. " (" .. type(v) .. ")"
        end
        parts[#parts+1] = string.format("%.1f,%.1f,%.1f", x, y, z)
    end
    if #parts == 0 then return nil, "empty particle output" end
    return table.concat(parts, "|"), nil, comp
end

-- Empty curves left some restored strings bunched at a single attachment.
-- Approximate the observed spacing (one segment per 20 units, minimum five).
-- For a fresh throw, use the placer's side of the span, independent of endpoint
-- order. Never infer an old decoration's wall side from the player's location at login.
local function fallback_curve(f, placer)
    local x, y, z = tonumber(f[7]), tonumber(f[8]), tonumber(f[9])
    local dx, dy, dz = tonumber(f[13])-x, tonumber(f[14])-y, tonumber(f[15])-z
    local horizontal = math.sqrt(dx*dx + dy*dy)
    local distance = math.sqrt(horizontal*horizontal + dz*dz)
    if distance < 0.1 then return "-" end
    local segments = math.max(5, math.min(256, math.floor((tonumber(f[16]) or distance)/20)))
    local ox, oy = 0, 0
    if placer and horizontal > 1 then
        local nx, ny = -dy/horizontal, dx/horizontal
        local side = (placer.x-x)*nx + (placer.y-y)*ny
        local bow = math.min(12, horizontal*0.12, math.abs(side)*0.25)
        if side < 0 then bow = -bow end
        ox, oy = nx*bow, ny*bow
    end
    local sag = math.min(horizontal*0.14, 60)
    local parts = {}
    for i = 0, segments do
        local t = i/segments
        local bend = 4*t*(1-t)
        parts[i+1] = string.format("%.3f,%.3f,%.3f", x+dx*t+ox*bend, y+dy*t+oy*bend, z+dz*t-sag*bend)
    end
    return table.concat(parts, "|")
end

-- The saved actor scale and the rendered mesh's world scale can differ.
-- A prop style may also choose a random mesh when loaded on each PC.
-- Only allow known icicle variants, never an arbitrary peer-supplied path.
local iceStyle = "/Game/Blueprints/Decorations/Props/Icicles/DS_Prop_Icicles.DS_Prop_Icicles"
local iceMeshes = {}
for _, name in ipairs({"Icicle1Fix","Icicle2Fix","Icicle3Fix","SM_Icicles01","SM_Icicles03"}) do
    local dir = name:sub(1,3) == "SM_" and "/Game/ChristmasTown/Meshes/" or
        "/Game/Blueprints/Decorations/Props/Icicles/"
    iceMeshes[name] = dir .. name .. "." .. name
end

local function prop_scale(x,y,z)
    x,y,z = tonumber(x),tonumber(y),tonumber(z)
    local function valid(n) return n and math.abs(n) >= 0.01 and math.abs(n) <= 20 end
    if valid(x) and valid(y) and valid(z) then return {X=x,Y=y,Z=z} end
end

local strand=require("strand")
local function prop_visual(actor, style, class)
    if not actor or not actor:IsValid() then return end
    local mesh
    pcall(function() mesh=actor.DecStaticMesh end)
    local family=appearance.variant(style) or appearance.variant(class)
    local kind
    if family then mesh,kind=appearance.variantMesh(actor,mesh,family) end
    if not mesh or not mesh:IsValid() then return end
    local ok,v=pcall(function() return mesh:K2_GetComponentScale() end)
    if not ok or not v or not prop_scale(v.X,v.Y,v.Z) then v=actor:GetActorScale3D() end
    if not v or not prop_scale(v.X,v.Y,v.Z) then return end
    local id = kind=="SK" and "SK" or "-"
    if style == iceStyle then
        local path = objPath(mesh.StaticMesh)
        if iceMeshes[short(path)] == path then id = short(path) end
    end
    local label=string.format("mesh:%.4f,%.4f,%.4f:%s",v.X,v.Y,v.Z,id)
    if style~=iceStyle then
        local path=appearance.model(mesh,kind)
        local ok,info=pcall(appearance.capture,mesh,path)
        return label,(ok and info) or (appearance.pathOK(path) and path or nil)
    end
    return label
end

local function match_prop(actor, f)
    local x,y,z,id = (f[21] or ""):match("^mesh:([%d%.%-]+),([%d%.%-]+),([%d%.%-]+):([%w_%-]+)$")
    local target = prop_scale(x,y,z)
    local mesh
    pcall(function() mesh=actor.DecStaticMesh end)
    local family=appearance.variant(f[18]) or appearance.variant(f[2])
    if family then mesh=appearance.variantMesh(actor,mesh,family,id=="SK" and "SK" or "SM") end
    local visible = target and mesh and mesh:IsValid()
    if not visible then target = prop_scale(f[10],f[11],f[12]) end
    if not target then return "scale-unavailable" end
    local variant = ""
    if visible and f[18] == iceStyle and iceMeshes[id] then
        local path = iceMeshes[id]
        if objPath(mesh.StaticMesh) ~= path then
            local asset = findObj(path)
            if asset and asset:IsValid() and asset:GetClass():GetFName():ToString() == "StaticMesh" then
                mesh:SetStaticMesh(asset)
            end
        end
        variant = objPath(mesh.StaticMesh) == path and (" "..id) or " variant-mismatch"
    end
    if visible and f[22] then
        local d=appearance.decode(f[22])
        if d then
            if d.mesh~="-" and appearance.model(mesh,id)~=d.mesh then
                local asset=appearance.asset(d.mesh,id=="SK" and "SkeletalMesh" or "StaticMesh")
                if asset then
                    if id=="SK" then
                        if not pcall(function() mesh:SetSkeletalMesh(asset,false) end) then mesh:SetSkeletalMeshAsset(asset) end
                    else
                        -- A static placed mesh can reject a swap after
                        -- BeginPlay. Retry only on a variant owned by this
                        -- remote decoration and restore its mobility.
                        local changed=mesh:SetStaticMesh(asset)
                        if changed==false and family and mesh.Mobility==0 then
                            mesh:SetMobility(2)
                            pcall(function() mesh:SetStaticMesh(asset) end)
                            mesh:SetMobility(0)
                        end
                    end
                    f.materialKey=nil
                end
                if appearance.model(mesh,id)~=d.mesh then variant=" variant-mismatch" end
            end
            if f.materialKey~=d.key or not appearance.matches(mesh,f.materials) then
                -- A missing material must not skip the world-scale match.
                local ok,materials=pcall(appearance.materials,mesh,d)
                f.materials=ok and materials or nil
                f.materialKey=d.key
                if not f.materials then variant=" material-mismatch" end
            end
        end
    end
    local function read()
        if visible then return mesh:K2_GetComponentScale() end
        return actor:GetActorScale3D()
    end
    local function matches(v)
        return math.max(math.abs(v.X-target.X), math.abs(v.Y-target.Y), math.abs(v.Z-target.Z)) < 0.002
    end
    local v = read()
    local changed = not matches(v)
    if changed then
        if visible then mesh:SetWorldScale3D(target) else actor:SetActorScale3D(target) end
        v = read()
    end
    local result = not matches(v) and "mismatch" or (changed and "corrected" or "matched")
    if family then
        CFG.modelNote("received",f[18]=="-" and f[2] or f[18],
            visible and appearance.model(mesh,id) or "-",result..variant)
    end
    return string.format("%s-scale-%s %.3f/%.3f%s",visible and "mesh" or "actor",result,v.X,target.X,variant)
end

-- A neon span has two authoritative sockets. Transient hand particles
-- can form a hook even when both endpoint checks pass.
local function neon_curve(f)
    local x,y,z=tonumber(f[7]),tonumber(f[8]),tonumber(f[9])
    local dx,dy,dz=tonumber(f[13])-x,tonumber(f[14])-y,tonumber(f[15])-z
    local span=math.sqrt(dx*dx+dy*dy+dz*dz)
    if not (span>0.1 and span<1e7) then return "-" end
    local n=math.max(5,math.min(256,math.floor(span/20)))
    local sag=math.min(85,math.sqrt(dx*dx+dy*dy)*.085)
    local out={}
    for i=0,n do
        local t=i/n
        out[i+1]=string.format("%.3f,%.3f,%.3f",x+dx*t,y+dy*t,z+dz*t-4*t*(1-t)*sag)
    end
    return table.concat(out,"|")
end

local function capture(info, core, fresh)
    local f = split_tab(core)
    f[20] = particles(info)
    if f[2]:find("Cable",1,true) and not is_neon(f) then f[20]=stable_curve(f[20],f) or "-" end
    if CFG.isProp(f[2],f[18]) then
        local ok, visual, look = pcall(prop_visual, info[F.actor], f[18],f[2])
        if ok then f[21],f[22] = visual,look end
        if appearance.variant(f[18])=="Bauble" or appearance.variant(f[2])=="Bauble" then
            -- Hanging ornaments sometimes have only a root during the
            -- first scan. Retain size while the mesh finishes loading.
            if not f[21] then
                local s=tonumber(("|"..f[19]):match("|1:([%d%.]+):"))
                if s and prop_scale(s,s,s) then
                    f[21]=string.format("mesh:%.4f,%.4f,%.4f:-",s,s,s)
                end
            end
            return f
        end
    end
    if CFG.send_particles and is_neon(f) then
        f[20]=neon_curve(f)
    elseif CFG.send_particles and f[2]:find("Cable", 1, true) and not anchored(f[20], f) then
        local ok, live, reason = pcall(live_curve, info)
        live=ok and stable_curve(live,f)
        if live then
            f[20] = live
            if fresh then vlog("cable %s: using live particles", f[1]) end
        else
            local placer
            if fresh then
                pcall(function()
                    local p = getPawn():K2_GetActorLocation()
                    placer = { x = p.X, y = p.Y }
                end)
            end
            f[20], f[21] = fallback_curve(f, placer), "approx"
            if fresh then
                local why = ok and (reason or "endpoints differ") or tostring(live)
                vlog("cable %s: approximate candidate (%s)", f[1], why)
            end
        end
    end
    if f[2]:find("Cable",1,true) and strand.trim(f[18]) then
        -- The two trims can share a mesh. Preserve the actual material
        -- used by the placed cable as well as its data asset.
        local ok,skin=pcall(appearance.foil,info[F.actor])
        if ok and skin then f[21],f[22]=f[21] or "trim",skin end
    elseif f[2]:find("Cable",1,true) and strand.special(f[18]) then
        strand.observe(strand.styleName(f[18]),info[F.actor],info[F.style],appearance)
    end
    return f, "U\t" .. table.concat(f, "\t")
end

-- Field 21 is optional. An actual curve can replace an approximation once
-- without treating normal solver motion as a stream of decoration edits.
local function curve_upgrade(old, f)
    return old and (old[20] == "-" or old[21] == "approx") and f[21] ~= "approx"
        and f[20] and f[20] ~= "-" and f[2]:find("Cable", 1, true)
end

-- The game periodically calls UpdateDecorationInfo for ~100 decorations within milliseconds.
-- A player never produces that many real edits, so a flood like that is ignored.
-- v0.10: the flood test counts DIFFERENT decorations, not calls. Dragging out a string of lights makes the game call
-- UpdateDecorationInfo for that ONE decoration many times a second; counting calls mistook that for a bulk refresh,
-- so only the start-of-placement state (the two orbs) was sent and the finished lights never arrived.
local recentCalls, bulkUntil = {}, 0
local function is_bulk(g)
    local now = os.clock()
    if now<bulkUntil then return true end
    -- One timestamp per GUID. A drag can fire hundreds of updates.
    recentCalls[g]=now
    local distinct=0
    for id,at in pairs(recentCalls) do
        if now-at>.5 then recentCalls[id]=nil else distinct=distinct+1 end
    end
    if distinct > 8 then
        if now > bulkUntil then log("bulk refresh from the game detected (%d decorations) - ignoring it", distinct) end
        bulkUntil = now + 1.0
    end
    return now < bulkUntil
end

---------------------------------------------------------------- apply remote changes (game thread)
local ZERO_GUID = "0:0:0:0"
local adjQueue = {}   -- guid -> { list = {...}, due = clock, tries = n }

-- LAB (solo test, no friend needed): F1 re-creates your last placed/edited decoration next to it using
-- the same code path a remote decoration goes through; F2 switches which extra game calls are tried.
local VARIANTS = {
    { name = "baseline: create + adjustments",       calls = {} },
    { name = "+ LoadBehavior",                       calls = { "LoadBehavior" } },
    { name = "+ LoadBehavior + ForceSetAsleep",      calls = { "LoadBehavior", "ForceSetAsleep" } },
    { name = "+ SpawnMeshes + ForceSetAsleep",       calls = { "SpawnMeshes", "ForceSetAsleep" } },
    { name = "+ ForceSetAsleep only",                calls = { "ForceSetAsleep" } },
    { name = "+ SetAttachmentFinalized",             calls = { "SetAttachmentFinalized" } },
    { name = "+ LoadBehavior + SetAttachmentFinalized", calls = { "LoadBehavior", "SetAttachmentFinalized" } },
    { name = "+ SetAttachmentFinalized + ForceSetAsleep", calls = { "SetAttachmentFinalized", "ForceSetAsleep" } },
    { name = "+ LoadBehavior + SetAttachmentFinalized + ForceSetAsleep", calls = { "LoadBehavior", "SetAttachmentFinalized", "ForceSetAsleep" } },
}
local variant, cloneCount = 1, 0
local postPlan = {}      -- guid -> variant index to run after the decoration exists
local lastLine, lastTouched = {}, nil   -- guid -> last serialized line; most recently sent guid

local function queue_adj(g, str, fields)
    local list = {}
    for item in (str or "-"):gmatch("[^|]+") do
        local t, fl, b, i, x, y, z, v = item:match("^(%-?%d+):(%-?[%d%.]+):(%d):(%-?%d+):(%-?[%d%.]+):(%-?[%d%.]+):(%-?[%d%.]+):(%d)$")
        if t then
            list[#list + 1] = { type = tonumber(t), float = tonumber(fl), bool = b == "1", int = tonumber(i),
                                x = tonumber(x), y = tonumber(y), z = tonumber(z), valid = v == "1" }
        end
    end
    if fields and CFG.isProp(fields[2],fields[18]) then
        for _,en in ipairs(list) do
            if en.type == 1 and en.float == 0 and tonumber(fields[10]) and tonumber(fields[10]) > 0 then
                en.float = tonumber(fields[10])
            end
        end
    end
    if #list > 0 or postPlan[g] or #CFG.post_create > 0 then adjQueue[g] = { list = list, due = os.clock() + 0.3, tries = 0 } end
end

local function apply_adjustments()
    if next(adjQueue) == nil then return end
    local now, due, any = os.clock(), {}, false
    for g, a in pairs(adjQueue) do
        if now >= a.due then due[g] = a; any = true end
    end
    if not any then return end
    local mgr = getMgr()
    if not mgr then return end
    local actors = {}
    pcall(function()
        mgr.MasterDecorationList:ForEach(function(k, v)
            pcall(function()
                local g = guidStr(k:get())
                if not due[g] then return end
                local a = v:get()[F.actor]
                if a and a:IsValid() then actors[g] = a end
            end)
        end)
    end)
    for g, a in pairs(due) do
        local actor = actors[g]
        if actor then
            adjQueue[g] = nil
            applying = true
            local ok, e = pcall(function()
                for _, en in ipairs(a.list) do
                    actor:ApplyUserAdjustment(en.type, {
                        [RAW.float] = en.float, [RAW.bool] = en.bool, [RAW.int] = en.int,
                        [RAW.vec] = { X = en.x, Y = en.y, Z = en.z }, [RAW.valid] = en.valid,
                    }, true)
                end
            end)
            local calls = (postPlan[g] and VARIANTS[postPlan[g]].calls) or CFG.post_create
            for _, name in ipairs(calls) do
                local okc, ec = pcall(function() actor[name](actor) end)
                log("post-create %s on %s: %s", name, g, okc and "ok" or tostring(ec))
            end
            postPlan[g] = nil
            applying = false
            suppress[g] = os.clock() + 2.0
            if ok then log("applied %d adjustment(s) to %s", #a.list, g) else log("adjustments failed for %s: %s", g, tostring(e)) end
        else
            a.tries = a.tries + 1
            a.due = now + 0.3
            if a.tries > 10 then adjQueue[g] = nil; log("no actor found for %s - adjustments dropped", g) end
        end
    end
end
local cache = {}
-- A throw can register two GUIDs at the exact same transform. Only omit
-- the zeroed preview if there is a sized twin and nothing depends on it.
local function prop_duplicates(entries,twins)
    local sized, zero, parents, skip = {}, {}, {}, {}
    local empty = "1:0.0000:0:0:0.000:0.000:0.000:1|2:0.0000:0:0:0.000:0.000:0.000:1"
    local function inspect(f, candidate)
        if f[17] then parents[f[17]] = true end
        if not CFG.isProp(f[2],f[18]) then return end
        local key = table.concat(f,"\t",2,18)
        if candidate and f[19] == empty and not cache[f[1]] then
            zero[f[1]] = key
        else
            if twins then twins[f[1]]=nil end
            if (tonumber(f[19]:match("^1:([%d%.]+):")) or 0) > 0 then sized[key] = true end
        end
    end
    for _,e in pairs(entries) do inspect(e.fields,true) end
    if next(zero) then
        for _,f in pairs(cache) do inspect(f,false) end
        for g,key in pairs(zero) do
            -- The zero-size preview can survive its placed twin. Do not
            -- publish it as a new present after the real gift is deleted.
            if not parents[g] and (sized[key] or (twins and twins[g]==key)) then
                skip[g] = true
                if twins then twins[g]=key end
            elseif twins then twins[g]=nil end
        end
    end
    return skip
end
-- Props are registered before impact. A new entry can appear without a
-- separate UpdateDecorationInfo event. Only retain plain data between ticks.
local propWatch = { due=0, untilTime=0, staged={}, cables={} }
local function watch_props()
    if not connected or applying or not CFG.enable_decorations then return end
    local now = os.clock()
    propWatch.due = math.min(propWatch.due, now+0.08)
    propWatch.untilTime = now+3
end

local function placed_prop(info, f)
    if CFG.needsStyle(f) and (not f[18] or f[18]=="-") then return false end
    local actor = info[F.actor]
    local finalized
    if actor and actor:IsValid() then
        pcall(function() finalized = actor.AttachmentFinalized end)
        if finalized == false then return false end
    end
    if tonumber(f[7]) == 0 and tonumber(f[8]) == 0 and tonumber(f[9]) == 0 then
        -- The save record can lag behind a world hit. Use the actor's world
        -- transform only when the Blueprint explicitly confirmed attachment.
        if not finalized then return false end
        local t = actor:GetTransform()
        local r, p, s = t.Rotation, t.Translation, t.Scale3D
        if p.X == 0 and p.Y == 0 and p.Z == 0 then return false end
        f[3], f[4], f[5], f[6] = num(r.X), num(r.Y), num(r.Z), num(r.W)
        f[7], f[8], f[9] = num(p.X), num(p.Y), num(p.Z)
        f[10], f[11], f[12] = num(s.X), num(s.Y), num(s.Z)
    end
    return true
end
local dirty, refreshing, deferredHeld = {}, {}, nil
local function cancel_local_read(g)
    dirty[g], refreshing[g] = nil, nil
    propWatch.cables[g] = nil
    propWatch.staged[g] = nil
    if deferredHeld == g then deferredHeld = nil end
end
local pending = {}   -- guid -> { f = fields, due = clock, giveup = clock } waiting to be applied
local gone = {}      -- guid -> true: the other player deleted it, so nothing should wait for it as a parent

local function descendants(g, out, depth)
    out = out or {}
    depth = depth or 0
    if depth > 30 then return out end
    for cg, fields in pairs(cache) do
        if fields[17] == g and cg ~= g then
            out[#out + 1] = cg
            descendants(cg, out, depth + 1)
        end
    end
    return out
end

local throws = { names={"Player_Throw_01_Montage", "Player_Throw_var2_v01_Montage",
                        "Player_Throw_var3_v01_Montage"} }

local function create_from_fields(mgr, f)
    local info, err = build_info(f)
    if not info then log("upsert skipped: %s", err); return false end
    local ok, e = pcall(function() mgr:CreateDecorationFromSaveInfo(parseGuid(f[1]), info) end)
    if not ok and info[F.part] then
        log("create with particles failed (%s) - retrying without", tostring(e))
        info[F.part] = nil
        ok, e = pcall(function() mgr:CreateDecorationFromSaveInfo(parseGuid(f[1]), info) end)
    end
    if not ok then
        log("create failed: %s", tostring(e))
        return false
    end
    -- Unreal Blueprint calls can return without raising a Lua error even if
    -- no decoration was registered. Check the manager before caching success.
    local found,actor = false,nil
    local checked, checkErr = pcall(function()
        mgr.MasterDecorationList:ForEach(function(k, v)
            if guidStr(k:get()) == f[1] then
                found=true
                if CFG.isProp(f[2],f[18]) then pcall(function() actor=v:get()[F.actor] end) end
            end
        end)
    end)
    if not checked then
        log("create verification failed for %s: %s", f[1], tostring(checkErr))
        return false
    end
    if not found then log("create registered no decoration: %s", f[1]) end
    if found and CFG.isProp(f[2],f[18]) then
        -- A live prop here proves registration even if it is removed
        -- before the delayed appearance check. A GUID alone does not.
        pcall(function() if actor and actor:IsValid() then f.confirmed=true end end)
        if actor and f[21] then pcall(match_prop,actor,f) end
        if throws.props then pcall(throws.props.handoff,f[1],actor) end
    end
    return found
end

-- A GUID can be registered before its actor exists. Check after Blueprint
-- setup and report the result to the sender over the existing line protocol.
local checks = {}
local function retry_placement(g, p, status)
    if not p.retried then
        -- The registry has one parent slot for a two-pin strand. If a
        -- valid span was rejected as a child, replay its world-space pins
        -- once without the failed attachment. Keep the source row intact.
        local f=p.f
        if f[17] and f[17]~=ZERO_GUID and f[2]:find("Cable",1,true)
            and not CFG.isProp(f[2],f[18]) and anchored(f[20],f) then
            p.f={table.unpack(f)}
            p.f[17]=ZERO_GUID
        end
        p.retried = true
        p.due = os.clock() + 0.7
        pending[g] = p
        log("retrying placement %s (%s)", g, status)
    else
        send("ACK\t" .. g .. "\t" .. status)
    end
end

-- The shipped game extends CableComponent. Confirm the vector array and
-- both flags from reflection before using its non-standard setter.
local function cable_setter_supported()
    local fn = StaticFindObject("/Script/CableComponent.CableComponent:SetCableParticleLocations")
    if not fn or not fn:IsValid() then return false end
    local args = {}
    fn:ForEachProperty(function(pr)
        local name = pr:GetFName():ToString()
        if name == "ReturnValue" then return end
        local kind = pr:GetClass():GetFName():ToString()
        if kind == "ArrayProperty" then
            kind = pr:GetInner():GetStruct():GetFName():ToString()
        elseif kind == "BoolProperty" then
            kind = name
        end
        args[#args+1] = kind
    end)
    return #args == 3 and args[1] == "Vector" and
        ((args[2] == "bResetVelocities" and args[3] == "bPreserveFixedEnds") or
         (args[3] == "bResetVelocities" and args[2] == "bPreserveFixedEnds"))
end

-- The receiver can allocate a different number of particles. Keep its topology
-- and interpolate along the transmitted polyline, including both end points.
local function match_particle_count(points, n)
    if #points == n then return points end
    local result = {}
    for i = 1, n do
        local t = (i-1)*(#points-1)/(n-1)
        local j = math.min(math.floor(t)+1, #points-1)
        local a, b, u = points[j], points[j+1], t-(j-1)
        result[i] = { X=a.X+(b.X-a.X)*u, Y=a.Y+(b.Y-a.Y)*u, Z=a.Z+(b.Z-a.Z)*u }
    end
    return result
end

-- Cable particles and the instanced bulbs have separate transforms. The
-- Blueprint normally updates the instances on its own cable tick, which
-- can already be asleep by the time we correct the remote particle array.
local function strand_style(style)
    return style and (style:find("/Cables/StringLights/",1,true) or
        (strand and strand.special(style) and strand.styleName(style)) or
        (style:find("/Cables/",1,true) and style:match("%.[%w_]+$") and
            (style:lower():find("garland",1,true) or style:lower():find("tinsel",1,true))))
end

local function refresh_bulbs(actor, p)
    local style = p.f[18]
    -- Tinsel uses the same cable actor but lives outside StringLights.
    if not strand_style(style) then return end
    local ok, err = pcall(function() actor:UpdateMeshTransforms() end)
    -- A placed cable on this PC can expose the actual repeated bulb
    -- even when the other player's equipped tool only showed a bundle.
    if ok and not p.sampled and strand.special(style) then
        p.sampled=true
        local name=strand.styleName(style)
        local model=strand.observe(name,actor,nil,appearance)
        if model and throws.learnLamp then throws.learnLamp(name,model) end
    end
    p.meshStatus = ok and "mesh-update-called" or "mesh-update-failed"
    if not ok then log("cable mesh update failed %s: %s", p.f[1], tostring(err)) end
end

-- A short damped vibration about the sender's curve. Limit movement to
-- vertical displacement so a wall-facing span never flips through the wall.
-- Work on fresh points, never mutate the saved curve or either anchor.
local function swing_frame(points, t)
    if t >= 1.1 then return points end
    local first, last = points[1], points[#points]
    local span = math.sqrt((last.X-first.X)^2+(last.Y-first.Y)^2+(last.Z-first.Z)^2)
    local amp = math.min(32, 0.11*span)*math.exp(-2.6*t)
    local phase = t*math.max(13, math.min(26, 300/math.sqrt(math.max(span,1))))
    local frame = {first}
    for i=2,#points-1 do
        local v, u = points[i], (i-1)/(#points-1)
        local dz = math.sin(math.pi*u)*math.sin(phase) -
            0.35*math.sin(2*math.pi*u)*math.sin(1.8*phase)
        frame[i] = {X=v.X, Y=v.Y, Z=v.Z-amp*dz}
    end
    frame[#points] = last
    return frame
end

local function swing_step(actor, comp, p, target, finish)
    local now = os.clock()
    local frame = finish and target or swing_frame(target, now-p.swing)
    local ok, result = pcall(function()
        return comp:SetCableParticleLocations(frame, true, true)
    end)
    if ok and result ~= false then
        refresh_bulbs(actor, p)
        if frame ~= target and p.meshStatus == "mesh-update-called" then return "swing" end
    end
    p.swing = nil
    if not ok or result == false or frame ~= target then
        -- A failed mesh update must not strand the cable partway through a bounce.
        comp:SetCableParticleLocations(target, true, true)
        refresh_bulbs(actor, p)
    end
    return "recheck"
end

local function check_cable_shape(actor, p, finish)
    local f = p.f
    local raw, reason, comp = live_curve({[F.actor]=actor})
    if not raw then return "curve-unreadable: " .. tostring(reason) end
    local neon=is_neon(f)
    if f[22] and not p.trimApplied and strand.trim(f[18]) then
        local d=appearance.decode(f[22])
        if d then
            local ok,applied=pcall(appearance.materials,comp,d)
            p.trimApplied=ok and applied~=nil
        end
    end
    local live, sent = decode_curve(raw), decode_curve(neon and neon_curve(f) or f[20])
    -- Neon uses the cable surface itself. Keep its native material when
    -- present and restore the tube on remotely created segments.
    if neon then
        p.thrown,p.swing,p.landingCurve=nil,nil,nil
    end
    if neon and not p.neonReady then
        local material=neon_material()
        if material then
            local current=objPath(comp:GetMaterial(0)) or ""
            if not current:find("M_Cable_Neon01",1,true) then comp:SetMaterial(0,material) end
            comp:SetHiddenInGame(false,false)
            comp:SetVisibility(true,false)
            p.neonReady=true
        end
    end
    if #live < 3 or #sent < 3 then return "curve-too-short" end
    -- An approximate arc should only repair broken endpoints. Preserve the
    -- game's own bends around scenery when both anchors already match.
    if not neon and f[21]=="approx" and stable_curve(raw,f) and not p.swing then
        if p.thrown then p.landingCurve=live
        else return "curve-matched" end
    end
    local target = match_particle_count(p.landingCurve or sent, #live)
    if p.swing then return swing_step(actor, comp, p, target, finish) end
    local worst = 0
    for i, v in ipairs(live) do
        local w = target[i]
        worst = math.max(worst, (v.X-w.X)^2 + (v.Y-w.Y)^2 + (v.Z-w.Z)^2)
    end
    local detail = string.format(" (max %.1f, points %d/%d)", math.sqrt(worst), #live, #sent)
    local tolerance = (neon or p.refined) and 1 or 9
    if p.thrown and CFG.jiggle_lights and not p.writes and cable_setter_supported() then
        p.thrown = nil
        if worst > 9 then
            if comp:SetCableParticleLocations(target, true, true) == false then return "curve-rejected" .. detail end
            p.writes = 1
        end
        refresh_bulbs(actor, p)
        if p.meshStatus == "mesh-update-called" then
            p.swing = os.clock()
            vlog("remote string %s: landing", f[1])
            return "swing"
        end
        return "recheck"
    end
    if worst <= tolerance or (p.writes or 0) >= 2 then
        -- Also handle a cable that settled on its own or a mesh that wasn't
        -- ready during the write. Don't update it twice after a successful call.
        if worst <= tolerance and p.meshStatus ~= "mesh-update-called" then refresh_bulbs(actor, p) end
        local status = worst > tolerance and "curve-drift" or (p.writes and "curve-corrected" or "curve-matched")
        return status .. detail .. (p.meshStatus and " " .. p.meshStatus or "")
    end
    if not cable_setter_supported() then return "curve-setter-unavailable" .. detail end

    -- Only touch this remote instance. The first pass leaves simulation alone.
    -- If physics pulls it back through the wall, settle the restored cable once.
    local result = comp:SetCableParticleLocations(target, true, true)
    if result == false then return "curve-rejected" .. detail end
    p.writes = (p.writes or 0)+1
    if p.writes == 2 then actor:ForceSetAsleep() end
    refresh_bulbs(actor, p)
    vlog("remote cable %s: applied curve %d%s", f[1], p.writes, detail)
    return "recheck"
end

local function verify_placements(finish, onlyGuid)
    if not next(checks) then return end
    local now, due, actors = os.clock(), {}, {}
    for g, p in pairs(checks) do
        if (finish and p.swing and (not onlyGuid or onlyGuid == g)) or
            (not finish and now >= p.due) then due[g] = "missing" end
    end
    if not next(due) then return end
    local mgr = getMgr()
    local ok = mgr and pcall(function()
        mgr.MasterDecorationList:ForEach(function(k, v)
            local g = guidStr(k:get())
            if due[g] then
                local actor = v:get()[F.actor]
                due[g] = actor and actor:IsValid() and "spawned" or "no-actor"
                if due[g] == "spawned" then actors[g] = actor end
            end
        end)
    end)
    for g, status in pairs(due) do
        local p = checks[g]
        checks[g] = nil
        if not ok then status = "unverified" end
        -- Stay outside MasterDecorationList iteration and never overwrite a
        -- local placement or a more recent edit with an old network message.
        local f = p.f
        if status=="spawned" and f[17] and f[17]~=ZERO_GUID and f[2]:find("Cable",1,true)
            and not CFG.isProp(f[2],f[18]) and actors[g].bHidden==true and anchored(f[20],f)
            and not p.retried and cache[g]==f and f.received then
            -- Some two-prop attachments register an invisible child. Leave
            -- one full setup interval before falling back to the world pins.
            if p.hiddenOnce then status="retry-child"
            else p.hiddenOnce,status=true,"recheck" end
        end
        if status=="spawned" and cache[g] then cache[g].confirmed=true end
        if status == "spawned" and CFG.isProp(f[2],f[18]) and cache[g] == f and f.received then
            -- Report the live actor pivot after the adjustment pass. A parent
            -- may offset it, so never push the actor away from its attachment.
            status = "prop-spawned"
            pcall(function()
                local pos = actors[g]:K2_GetActorLocation()
                local d = math.sqrt((pos.X-tonumber(f[7]))^2 + (pos.Y-tonumber(f[8]))^2 +
                                    (pos.Z-tonumber(f[9]))^2)
                status = string.format("prop-spawned %s (pivot offset %.1f)", short(f[18]), d)
            end)
            applying = true
            -- ApplyUserAdjustment can repaint the same dynamic material
            -- without changing its address. Reassert the sender's colours
            -- once after setup, without creating instances every frame.
            if not p.scaleChecked and (appearance.variant(f[18]) or appearance.variant(f[2])) then
                f.materialKey=nil
            end
            local measured, result = pcall(match_prop, actors[g], f)
            applying = false
            if throws.props then pcall(throws.props.handoff,g,actors[g]) end
            status = status .. " " .. (measured and result or "scale-unavailable")
            if not measured then vlog("prop scale %s: %s", g, tostring(result)) end
            if f[21] and (appearance.variant(f[18]) or appearance.variant(f[2]))=="Bauble" and not p.baubleChecked then
                p.baubleChecked,status=true,"recheck"
            elseif not p.scaleChecked and f[21] and (f[22] or not measured or result:find("corrected",1,true)
                or result:find("mismatch",1,true) or not result:find("mesh-scale",1,true)) then
                p.scaleChecked, status = true, "recheck"
            end
        elseif status == "spawned" and CFG.send_particles and cache[g] == f and f.received
            and f[2]:find("Cable",1,true) and anchored(f[20],f) and
            (p.thrown or p.swing or f[21]~="approx" or is_neon(f) or (f[17] and f[17]~=ZERO_GUID)) then
            applying = true
            local read, result = pcall(check_cable_shape, actors[g], p, finish)
            applying = false
            if not read then log("curve check failed %s: %s", g, tostring(result)) end
            status = read and result or "curve-check-failed"
        end
        -- A fresh throw gets an early check for the bounce. If the Blueprint
        -- isn't ready, give it the normal setup interval before diagnosing it.
        if p.thrown and not p.waited and (status == "missing" or status == "no-actor"
            or status == "curve-too-short" or status:find("curve-unreadable",1,true)) then
            status, p.waited = "recheck", true
        end
        if status=="missing" and cache[g]==f and f.received and not f.confirmed and not dirty[g] then
            cache[g],lastCore[g]=nil,nil
            if f[17] and f[17]~=ZERO_GUID and not gone[f[17]] and not p.retried then
                status="retry-child"
            end
        end
        if status == "swing" then
            p.due = now
            checks[g] = p
        elseif status == "recheck" then
            p.due = now + (p.thrown and p.waited and 0.15 or 0.65)
            checks[g] = p
        elseif status=="retry-child" or (status == "no-actor" and cache[g] == p.f and not p.retried) then
            retry_placement(g, p, status)
        else
            send("ACK\t" .. g .. "\t" .. status)
        end
    end
end

local function apply_upsert(f, repair)
    local mgr = getMgr()
    if not mgr then return log("upsert dropped: no decoration manager (not in a level?)") end
    local g = f[1]
    local core = table.concat(f, "\t", 1, 19)
    -- Avoid removing a working prop if the replacement style is unavailable.
    if (CFG.needsStyle(f) or (f[18] and f[18]:find("/Cables/",1,true))) and not findObj(f[18]) then
        log("decoration %s: missing style %s", g, tostring(f[18]))
        return
    end
    -- Older peers may send stale hand particles or no shape at all.
    if CFG.send_particles and is_neon(f) then
        f[20]=neon_curve(f)
    elseif CFG.send_particles and not CFG.isProp(f[2],f[18]) and f[2]:find("Cable",1,true) then
        local clean=stable_curve(f[20],f)
        if clean then f[20]=clean else f[20],f[21]=fallback_curve(f),"approx" end
    end
    if not repair and similar(lastCore[g], core) and not curve_upgrade(cache[g], f) then
        -- Recheck an existing remote mesh on F6 or a visual-only change.
        -- Never take ownership of a local prop echoed by the other player.
        if CFG.isProp(f[2],f[18]) and cache[g] and cache[g].received then
            f.confirmed=cache[g].confirmed
            f.received = true
            cache[g] = f
        end
        return true
    end

    local rebuilt = false
    applying = true
    local ok, e = pcall(function()
        local kids = {}
        if lastCore[g] then
            -- replacing a decoration that has children (cable chains): take the children out first,
            -- so nothing is left pointing at a destroyed parent, then rebuild them parent-first.
            kids = descendants(g)
            for i = #kids, 1, -1 do mgr:DestroyDecoration(parseGuid(kids[i]), true) end
            mgr:DestroyDecoration(parseGuid(g), true)
        end
        if not create_from_fields(mgr, f) then return end
        rebuilt = true
        queue_adj(g, f[19], f)
        local until_ = os.clock() + 2.0
        suppress[g] = until_
        for _, cg in ipairs(kids) do
            suppress[cg] = until_
            local cf = cache[cg]
            if cf and create_from_fields(mgr, cf) then
                queue_adj(cg, cf[19], cf)
                if cf.received then checks[cg] = {f=cf,due=os.clock()+0.6} end
            end
        end
        if #kids > 0 then log("rebuilt %d child decoration(s) of %s", #kids, g) end
    end)
    applying = false
    if not ok or not rebuilt then
        log("upsert failed for %s: %s", g, tostring(e or "decoration was not created"))
        -- If the old actor was destroyed, its cached state is no longer valid.
        lastCore[g], cache[g] = nil, nil
        return
    end
    lastCore[g] = core
    f.received = true
    cache[g] = f
    cancel_local_read(g)
    suppress[g] = os.clock() + 2.0


    vlog("<- U %s %s", g, short(CFG.isProp(f[2],f[18]) and f[18] or f[2]))
    return true
end

local function forgetDecoration(g)
    if throws.props then throws.props.drop(g) end
    if propWatch.links then
        propWatch.links[g]=nil
        for child,parent in pairs(propWatch.links) do
            if parent==g then propWatch.links[child]=nil end
        end
    end
    if throws.flight and throws.flight.id==g then throws.land() end
    if throws.previews then throws.previews[g]=nil end
    if throws.draw and throws.draw.id==g then throws.draw=nil end
    cancel_local_read(g)
    if propWatch.missing then propWatch.missing[g]=nil end
    if propWatch.cuts then propWatch.cuts[g]=nil end
    if propWatch.twins then propWatch.twins[g]=nil end
    checks[g], adjQueue[g], postPlan[g], pending[g] = nil, nil, nil, nil
    lastCore[g], cache[g], lastLine[g] = nil, nil, nil
    if lastTouched == g then lastTouched = nil end
    gone[g] = true
end

local function apply_destroy(g)
    if gone[g] then return true end
    if not g or g == ZERO_GUID or not g:match("^%-?%d+:%-?%d+:%-?%d+:%-?%d+$") then return end
    local mgr = getMgr()
    if not mgr then return end
    if mgr.DecorationsFullyLoaded==false then return false end
    -- Cancel delayed placement, adjustment and bounce before asking the
    -- manager to remove anything. A Blueprint can return nil on a no-op.
    if throws.props then throws.props.drop(g) end
    pending[g],checks[g],adjQueue[g],postPlan[g]=nil,nil,nil,nil
    cancel_local_read(g)
    local now=os.clock()
    local attempts=propWatch.removal or {}
    propWatch.removal=attempts
    local state=attempts[g] or {tries=0,due=0}
    if now<state.due then return false end
    local function exists()
        local found=false
        mgr.MasterDecorationList:ForEach(function(k)
            if guidStr(k:get())==g then found=true;return true end
        end)
        return found
    end
    local ok,present=pcall(exists)
    if not ok then return false end
    if present then
        applying=true
        local done,err=pcall(function() mgr:DestroyDecoration(parseGuid(g),true) end)
        applying=false
        suppress[g]=now+2
        if not done then vlog("destroy %s: %s",g,tostring(err)) end
        ok,present=pcall(exists)
        if not ok or present then
            state.tries=state.tries+1
            state.due=now+math.min(2,.1*state.tries)
            attempts[g]=state
            if state.tries==3 then log("removal still pending %s",g) end
            return false
        end
    end
    attempts[g]=nil
    forgetDecoration(g)
    vlog("<- D %s",g)
    return true
end

-- Remote updates are queued: cables are held briefly so rapid edits collapse into one change,
-- and a decoration waits for its parent to exist before it is created.
local joinExisting = {}
local function queue_upsert(f, initial, live, parentOnMap)
    local g = f[1]
    -- A peer's saved pose is not a live edit. Never tear down an existing
    -- cable chain, undo a local deletion or replace a queued edit on join.
    if initial and (joinExisting[g] or lastCore[g] or gone[g] or pending[g]) then return end
    gone[g] = nil
    if checks[g] and checks[g].swing then
        if similar(lastCore[g], table.concat(f, "\t", 1, 19)) then return end
        verify_placements(true, g)
    end
    checks[g] = nil
    -- Unfinished decorations can exist in the manager before the player
    -- places them. They contain an identity transform at the world origin.
    -- Never turn those temporary previews into persistent remote actors.
    if f[7] == "0.000" and f[8] == "0.000" and f[9] == "0.000"
        and f[13] == "0.000" and f[14] == "0.000" and f[15] == "0.000" then
        return
    end
    local now = os.clock()
    if propWatch and propWatch.removal then propWatch.removal[g]=nil end
    local old = pending[g]
    local isCable = f[2] and not CFG.isProp(f[2],f[18]) and f[2]:find("Cable", 1, true)
    -- Only the original release carries this transient flag. Snapshots, edits
    -- and retries must not restart the effect on existing decorations.
    -- Streaming can coalesce the release flag with a newer curve. A new
    -- live strand is still a throw. Never infer one for a snapshot or edit.
    local fresh=live and not initial and not cache[g] and not lastCore[g]
    local supported = isCable and f[18] and strand_style(f[18])
    local thrown = supported and (f[21]=="throw" or fresh) and anchored(f[20], f)
        and (not cache[g] or curve_upgrade(cache[g], f))
    if f[21] == "throw" then f[21] = nil end
    -- A live release can already supply the landing point. A newer curve
    -- for the same throw must neither skip nor restart the flight.
    local delay = isCable and 0.7 or 0
    if old and old.thrown and isCable and anchored(f[20],f) then
        delay,thrown=math.max(0,old.due-now),true
        if throws and throws.flight and throws.flight.id==g then
            pcall(throws.launch,f,now)
        end
    elseif thrown then
        delay=0
        if live and not initial and not (cache[g] and cache[g].received) then
            local ok,duration=pcall(throws.launch,f,now)
            if ok and duration then delay=duration end
        end
        if f[21]=="approx" then delay=math.max(.35,delay) end
    elseif supported and f[21]=="approx" then
        delay=live and 0.35 or 1.8
    elseif live and isCable and anchored(f[20],f) then
        delay=0.075
    end
    if fresh and not isCable and throws and throws.propLaunch and CFG.isProp(f[2],f[18]) then
        if old then
            delay=math.max(0,old.due-now)
            if throws.props then pcall(throws.props.adjust,f,now) end
        else
            local ok,duration=pcall(throws.propLaunch,f,now)
            if ok and duration then delay=duration end
        end
    end
    local deadline = old and old.giveup or (now + 3.0)
    pending[g] = { f=f, initial=initial, thrown=thrown, due=math.min(now + delay,deadline),
                   giveup=deadline,
                   orphanAt=live and not parentOnMap and (now+0.25) or nil }
end

local function process_pending(maxN)
    local now, done = os.clock(), 0
    for g, p in pairs(pending) do
        if done >= maxN then break end
        -- The peer can send INIT before our own snapshot populates lastCore.
        if p.initial and (joinExisting[g] or lastCore[g] or gone[g]) then
            pending[g] = nil
        elseif now >= p.due then
            -- v0.10.2: a parent the other player already deleted (e.g. the temporary start piece of a string) will never
            -- arrive, so don't wait the full timeout for it: that made placed lights show up 6-7 seconds late.
            local par = p.f[17]
            local hasPar = par ~= nil and par ~= ZERO_GUID
            local known = (not hasPar) or (lastCore[par] ~= nil)
            local deleted = hasPar and gone[par]
            local replacing = hasPar and pending[par] and not deleted
            -- A placed prop can be registered before it has its final
            -- scale. Wait for its adjustments before attaching a strand.
            if hasPar and not deleted and adjQueue and adjQueue[par] and
                (p.f[2]:find("Cable",1,true) or appearance.variant(p.f[18]) or appearance.variant(p.f[2])) then
                replacing=true
            end
            local orphan=not known and p.orphanAt and now>=p.orphanAt and not pending[par]
            if ((known or deleted) and not replacing) or orphan or
                (now>=p.giveup and (not replacing or now>=p.giveup+3)) then
                local missing=not known and not deleted and par~=g
                if not known then
                    if missing then vlog("waiting for late parent of %s",g) end
                    p.f[17] = ZERO_GUID
                end
                pending[g] = nil
                local repair = p.retried and cache[g] == p.f
                if apply_upsert(p.f, repair) then
                    if propWatch and (missing or propWatch.links) then
                        propWatch.links=propWatch.links or {}
                        propWatch.links[g]=missing and par or nil
                    end
                    p.due = now + (p.thrown and 0.065 or 0.6)
                    checks[g] = p
                else
                    retry_placement(g, p, "create-failed")
                end
                done = done + 1
            end
        end
    end
end

-- A snapshot or a fast child edit can arrive before the parent has
-- registered. Restore the link only after both are in the loaded manager.
-- Queue a normal upsert outside ForEach so descendants stay parent-first.
function CFG.relink(present,now)
    local links=propWatch.links
    if not links then return end
    for g,par in pairs(links) do
        local row=cache[g]
        if not row or not row.received or row[17]~=ZERO_GUID or gone[g] or gone[par] then
            links[g]=nil
        elseif present[g] and present[par] and lastCore[par] and not
            (pending[g] or pending[par] or dirty[g] or dirty[par] or adjQueue[par] or adjQueue[g]) then
            local parent=par
            for i=1,30 do
                if parent==g or not cache[parent] then break end
                parent=cache[parent][17]
                if parent==ZERO_GUID then
                    local f={table.unpack(row)}
                    f[17]=par
                    pending[g]={f=f,due=now,giveup=now+3}
                    break
                end
            end
            links[g]=nil
            return
        end
    end
end

---------------------------------------------------------------- outbound hooks
-- v0.5: the hooks no longer read the game's parameter structs. A crash dump showed an access
-- violation inside UE4SS while one of our hook callbacks read a struct passed by the game.
-- Now a hook only notes WHICH decoration (4 integers) changed; the real data is read a moment
-- later, from the decoration manager's own list, outside the game's function call.

local function mark_dirty(self, guidP, deleting)
    if applying then return end
    local ok, g = pcall(function() return guidStr(guidP:get()) end)
    if not ok then return end
    if propWatch.removal and propWatch.removal[g] then return end
    if deleting and throws.draw and throws.draw.id==g then throws.draw.removed=true end
    -- A cut can immediately follow a placement or a bulk style update.
    -- Never suppress the removal of a known GUID. Confirm it after the hook.
    local cutting = deleting == true and (lastCore[g]~=nil or (checks[g] and checks[g].swing))
    if cutting and cache[g] and CFG.isProp(cache[g][2],cache[g][18]) then
        propWatch.cuts=propWatch.cuts or {}
        propWatch.cuts[g]=os.clock()+3
    end
    if not cutting and is_bulk(g) then return end
    local sup = suppress[g]
    if sup and os.clock() < sup and not cutting then return end
    dirty[g] = os.clock()
end

-- While a string is being drawn its free end is still the player's hand.
-- H/P already handle the puppet. Never persist that preview as a placed cable.
local function held_guid()
    local pawn = getPawn()
    if not pawn then return nil end
    local ok, g = pcall(function() return guidStr(pawn.CurrentHeldDecoration) end)
    if ok then return g end
end

-- The held GUID can advance before the old hand record is retired.
-- Keep only plain numbers from the manager, never a live actor or struct.
function throws.trackDraw(f,held)
    if not strand_style(f[18]) then return end
    local p=throws.strand.point({X=tonumber(f[7]),Y=tonumber(f[8]),Z=tonumber(f[9])})
    if not p or (p.X==0 and p.Y==0 and p.Z==0) then return end
    p.id=f[1]
    local previous=throws.draw
    if previous and previous.id==p.id then
        p.held,p.removed=previous.held,previous.removed
    end
    if held==p.id then
        p.held=true
        -- A new held GUID also starts a line when the camera skips
        -- the throw montage. Never re-arm from the cut row itself.
        if throws.snipped and throws.snipped~=p.id then throws.snipped=nil end
    end
    local hit=throws.cast and throws.cast.hit
    if hit and (hit.X-p.X)^2+(hit.Y-p.Y)^2+(hit.Z-p.Z)^2<100^2 then p.held=true end
    -- A cancelled hand record can remain in the manager for several scans.
    -- Keep it out of the save stream without turning the wire back on.
    if not throws.snipped then throws.draw=p end
    throws.previews=throws.previews or {}
    local last={x=tonumber(f[13]),y=tonumber(f[14]),z=tonumber(f[15])}
    throws.previews[p.id]=last
    pcall(function()
        local pos=getPawn():K2_GetActorLocation()
        last.atHand=(last.x-pos.X)^2+(last.y-pos.Y)^2+(last.z-pos.Z)^2<=105^2
    end)
end

function throws.cutDraw()
    local held=held_guid()
    throws.snipped=(held and held~=ZERO_GUID and held) or (throws.draw and throws.draw.id) or "cut"
    throws.draw,throws.cast,throws.snip=nil,nil,nil
    throws.waiting=nil
end

-- A completed span and the free lead are different things. The next
-- preview GUID can be late or absent. Carry its socket as visual state
-- only, using the end opposite the previous lamp even on reversed rows.
function throws.continueDraw(f,now)
    local cast=throws.cast
    if not cast or now-cast.at>3 or not strand_style(f[18]) then return end
    local start=throws.strand.point({X=tonumber(f[7]),Y=tonumber(f[8]),Z=tonumber(f[9])})
    local finish=throws.strand.point({X=tonumber(f[13]),Y=tonumber(f[14]),Z=tonumber(f[15])})
    if not start or not finish then return end
    local function dist(a,b)
        return (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2
    end
    local from=cast.from
    if from and dist(from,finish)<dist(from,start) then start,finish=finish,start end
    if not from and cast.hit and dist(cast.hit,start)<dist(cast.hit,finish) then finish=start end
    if not ((from and (from.id==f[1] or dist(from,start)<30^2))
        or (cast.hit and dist(cast.hit,finish)<100^2)) then return end
    if finish.X==0 and finish.Y==0 and finish.Z==0 then return end
    local current=throws.draw
    if current and current.id~=f[1] and current.id~="lead" then return end
    finish.id="lead"
    throws.draw,throws.cast=finish,nil
end

local function hand_preview(f, pawn, info)
    if not pawn or CFG.isProp(f[2],f[18]) or not f[2]:find("Cable", 1, true) then return false end
    local drag=f[19]:match("^0:[^|]+|1:[^|]+|3:[^|]+|4:[^|]+$")
    local last=throws.previews and throws.previews[f[1]]
    if not drag and not last then return false end
    local ex,ey,ez=tonumber(f[13]),tonumber(f[14]),tonumber(f[15])
    local ok, near = pcall(function()
        local p = pawn:K2_GetActorLocation()
        return (ex-p.X)^2+(ey-p.Y)^2+(ez-p.Z)^2 <= 105^2
    end)
    local finalized
    if info then pcall(function()
        local actor=info[F.actor]
        if actor and actor:IsValid() then finalized=actor.AttachmentFinalized end
    end) end
    -- A completed hit on a nearby prop is not a hand preview.
    if finalized==true and ((f[17] and f[17]~=ZERO_GUID and f[17]~=f[1]) or
        (info and anchored(particles(info),f))) then return false end
    if drag and ok and near then return true,true end
    if finalized==true then return false end
    if not last then return false end
    -- Moving away must not turn the last hand position into a socket.
    local same=(ex-last.x)^2+(ey-last.y)^2+(ez-last.z)^2<4
    return (ok and near and (same or finalized==false)) or (same and (drag or last.atHand))
end

local function clean_parent(fields, present)
    local par = fields[17]
    if (CFG.isProp(fields[2],fields[18]) or fields[2]:find("Cable", 1, true)) and par ~= ZERO_GUID and
        (par == fields[1] or not present[par]) then
        fields[17] = ZERO_GUID
        return true
    end
end

-- The Blueprint reads the component's current world particles and writes them
-- back to the manager. Only call it on the local finished actor, after ForEach.
-- Never hold a pointer into the map across the call or between game ticks.
local function refresh_cable(actor, g)
    if not actor or applying then return false end
    applying = true
    local ok, err = pcall(function()
        if not actor:IsValid() then error("invalid cable actor") end
        actor:UpdateDecorationInfoInManager()
    end)
    applying = false
    if not ok then log("cable %s: manager refresh failed: %s", g, tostring(err)) end
    return ok
end

-- At release the two pins can already be correct while the middle of
-- the cable still reaches the hand. Show a tight span for impossible
-- stretches, then sample the actual simulation after the landing.
local function release_shape(f)
    local points=decode_curve(f[20])
    local function distance(a,b)
        return math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2)
    end
    local span=distance(points[1],points[#points])
    local length=0
    for i=2,#points do length=length+distance(points[i-1],points[i]) end
    if length<=math.max(span,tonumber(f[16]) or 0)*1.25+12 then return end
    local shape={}
    for i,v in ipairs(match_particle_count({points[1],points[#points]},#points)) do
        shape[i]=string.format("%.1f,%.1f,%.1f",v.X,v.Y,v.Z)
    end
    f[20]=table.concat(shape,"|")
end

local function sample_cables(now,held)
    local due={}
    for g,s in pairs(propWatch.cables) do
        if cache[g]~=s.f or s.f.received or gone[g] or pending[g] or g==held then
            propWatch.cables[g]=nil
        elseif now>=s.due then
            s.pass=s.pass+1
            s.due=now+(s.pass==1 and 0.75 or 1.4)
            if s.pass>=3 then propWatch.cables[g]=nil end
            s.raw=nil
            if not dirty[g] then due[g]=s end
        end
    end
    if not next(due) then return end
    local mgr=getMgr()
    if not mgr then return end
    mgr.MasterDecorationList:ForEach(function(k,v)
        local g=guidStr(k:get())
        local s=due[g]
        if not s then return end
        local info=v:get()
        local ok,raw=pcall(live_curve,info)
        if not ok or raw==s.transient then return end
        raw=stable_curve(raw,s.f)
        if not raw then return end
        local pts,old=decode_curve(raw),decode_curve(s.f[20])
        if #pts<3 or #pts>512 or #old<2 then return end
        old=match_particle_count(old,#pts)
        for i,p in ipairs(pts) do
            local q=old[i]
            if (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2>1 then
                s.raw=raw
                return
            end
        end
    end)
    for g,s in pairs(due) do
        if s.raw and cache[g]==s.f and not dirty[g] then
            s.f[20],s.raw=s.raw,nil
            local row=table.concat(s.f,"\t")
            lastLine[g]="U\t"..row
            if town and town.ready() then town.edit(g,row) else send(lastLine[g]) end
            vlog("-> settled cable %s pass %d",g,s.pass)
        end
    end
end

local function flush_dirty()
    local now = os.clock()
    local scan = connected and CFG.enable_decorations and now >= propWatch.due
    if not scan and next(dirty) == nil and not deferredHeld and not next(propWatch.cables) then return end
    local held = held_guid()
    local sampleHeld=held and held~=ZERO_GUID and (scan or not throws.draw or throws.draw.id~=held)
    if connected and CFG.enable_decorations and next(propWatch.cables) then
        local ok,err=pcall(sample_cables,now,held)
        if not ok then vlog("cable sample: %s",tostring(err)) end
    end
    if deferredHeld and deferredHeld ~= held then
        dirty[deferredHeld] = dirty[deferredHeld] or now
        deferredHeld = nil
    end
    local ready = {}
    for g, t in pairs(dirty) do
        -- Wait until the hook unwinds. A manager refresh has already
        -- sampled the finished actor, so read it on the next tick.
        if now-t >= (refreshing[g] and 0 or 0.055) then ready[g] = true end
    end
    if not scan and not next(ready) then return end
    local mgr = getMgr()
    if not mgr then return end
    if mgr.DecorationsFullyLoaded==false then return end
    if scan then propWatch.due = now + (now < propWatch.untilTime and 0.12 or 0.45) end

    local found, present, heldPresent = {}, {}, false
    local scaleBudget=10
    local ok, err = pcall(function()
        mgr.MasterDecorationList:ForEach(function(k, v)
            local g = guidStr(k:get())
            if g ~= held then present[g] = true else heldPresent=true end
            if propWatch.removal and propWatch.removal[g] then return end
            local old = cache[g]
            local checkSize = scan and scaleBudget>0 and old and CFG.isProp(old[2],old[18]) and not old.received and
                (old.settle or now >= propWatch.untilTime) and now >= (old.nextSize or 0)
            if checkSize then
                -- A gift can change model after attachment, even if the
                -- player immediately starts throwing the next one.
                if old.settle then old.settle=old.settle>1 and old.settle-1 or nil end
                old.nextSize=now+(old.settle and .65 or 3)
                scaleBudget=scaleBudget-1
            end
            local discover = scan and (not old or checkSize) and not pending[g] and not gone[g]
                and g ~= held and g ~= ZERO_GUID and not (suppress[g] and now < suppress[g])
            if not ready[g] and not discover and not (sampleHeld and g==held) then return end
            local read, reason = pcall(function()
                local info = v:get()
                if g==held and g~=ZERO_GUID and objPath(info[F.class]):find("Cable",1,true) and not CFG.isProp(objPath(info[F.class]),objPath(info[F.style])) then
                    local row=split_tab(core_of(info,g))
                    throws.trackDraw(row,held)
                    deferredHeld=g
                    -- The live cable can have a different material from
                    -- the spool. Sample at most twice per new anchor.
                    local style=strand.styleName(row[18])
                    if style=="Tinsel" or strand.special(style) then
                        local sample=propWatch.anchor
                        if not sample or sample.id~=g or sample.style~=style then
                            sample={id=g,style=style,tries=0,due=now}
                            propWatch.anchor=sample
                        end
                        if sample.tries<2 and now>=sample.due then
                            sample.tries,sample.due=sample.tries+1,now+.25
                            if style=="Tinsel" then
                                local ok,foil=pcall(appearance.foil,info[F.actor])
                                if ok and foil then sample.foil=foil end
                            else
                                strand.observe(style,info[F.actor],info[F.style],appearance)
                            end
                        end
                    end
                    return
                end
                if not ready[g] and not checkSize and not CFG.isProp(objPath(info[F.class]),objPath(info[F.style])) then
                    -- Hierarchy/physics refreshes can suppress a child's hook.
                    -- Recover only finalized attached spans, never held ends.
                    if not objPath(info[F.class]):find("Cable",1,true)
                        or not strand_style(objPath(info[F.style])) then return end
                    local actor=info[F.actor]
                    if not actor or not actor:IsValid() or actor.AttachmentFinalized~=true then return end
                    ready[g]=true
                end
                local core = core_of(info, g)
                local f = split_tab(core)
                if CFG.isProp(f[2],f[18]) then
                    -- A reload can already have a GUID and an actor. Neither
                    -- makes it a placed decoration. Wait for a stable record.
                    if g == held or g == ZERO_GUID or pending[g] or not placed_prop(info, f) then
                        ready[g], dirty[g], propWatch.staged[g] = nil, nil, nil
                        return
                    end
                    core = table.concat(f, "\t")
                    if not cache[g] and not similar(propWatch.staged[g], core) then
                        propWatch.staged[g], dirty[g], ready[g] = core, now, nil
                        return
                    end
                    ready[g], propWatch.staged[g] = true, nil
                elseif g == held and f[2]:find("Cable", 1, true) then
                    deferredHeld = g
                    return
                end
                local preview,drag=hand_preview(f, getPawn(), info)
                if preview then
                    -- The drag adjustments can arrive before the pawn's
                    -- new GUID. Let them bridge that gap without placing it.
                    if drag and not old and (not held or held==ZERO_GUID) then
                        throws.trackDraw(f,held)
                    end
                    present[g], ready[g] = nil, nil
                    dirty[g] = now
                    return
                end
                if f[7] == "0.000" and f[8] == "0.000" and f[9] == "0.000"
                    and f[13] == "0.000" and f[14] == "0.000" and f[15] == "0.000" then
                    present[g] = nil
                    return
                end
                local fields = capture(info, core, true)
                local e = { fields = fields }
                found[g] = e
                if fields[21] == "approx" and held and connected and not refreshing[g]
                    and not (cache[g] and cache[g].received) then
                    e.actor = info[F.actor]
                end
            end)
            if not read then
                -- A failed read must not be mistaken for a delete.
                ready[g] = nil
                cancel_local_read(g)
                log("decoration read failed %s: %s", g, tostring(reason))
            end
        end)
    end)
    if not ok then return log("flush error: %s", tostring(err)) end
    if scan then CFG.relink(present,now) end
    if throws.previews then
        for id in pairs(throws.previews) do
            if id~=held and (found[id] or not present[id] and (ready[id] or not dirty[id])) then
                local pin=throws.draw
                if pin and pin.id==id then
                    if found[id] then throws.draw=nil
                    elseif pin.removed then throws.cutDraw()
                    elseif not pin.held then throws.draw=nil end
                end
                -- Preserve the last hand position across a missing row.
                -- Its reappearance is not a new placement.
                if not throws.draw or throws.draw.id~=id then throws.previews[id]=nil end
            end
        end
    end
    -- Some removals bypass DestroyDecoration entirely. Require two complete
    -- reads of the loaded manager. Ignore hand previews and pending rebuilds.
    local removedHeld
    if scan then
        local missing=propWatch.missing or {}
        propWatch.missing=missing
        for g in pairs(propWatch.twins or {}) do
            if not present[g] then propWatch.twins[g]=nil end
        end
        for g,untilTime in pairs(propWatch.cuts or {}) do
            if now>untilTime then propWatch.cuts[g]=nil end
        end
        for g in pairs(lastCore) do
            local verifying=checks[g] and not (cache[g] and cache[g].confirmed)
            -- CurrentHeldDecoration can still name a deleted prop. Only
            -- override it after a destroy event and two absent manager reads.
            local cut=held==g and not heldPresent and propWatch.cuts and propWatch.cuts[g]
            if present[g] or (held==g and not cut) or pending[g] or verifying or (dirty[g] and not cut) then
                missing[g]=nil
            elseif missing[g] and now-missing[g]>=0.10 then
                ready[g],missing[g]=true,nil
                if cut then removedHeld=g end
            else
                missing[g]=missing[g] or now
                propWatch.due=math.min(propWatch.due,now+0.12)
            end
        end
    end
    propWatch.twins=propWatch.twins or {}
    for g in pairs(prop_duplicates(found,propWatch.twins)) do
        ready[g], dirty[g], propWatch.staged[g] = nil, nil, nil
    end

    for g in pairs(ready) do
        dirty[g], propWatch.staged[g] = nil, nil
        local e, retry = found[g], refreshing[g]
        refreshing[g] = nil
        if e then
            local f, old = e.fields, cache[g]
            if not old and not CFG.isProp(f[2],f[18]) and f[2]:find("Cable",1,true) then throws.continueDraw(f,now) end
            clean_parent(f, present)
            local core = table.concat(f, "\t", 1, 19)
            if retry then
                vlog("cable %s: after manager refresh: %s", g, f[21] or "captured")
            end
            local resized = old and not old.received and CFG.isProp(f[2],f[18]) and f[21] and (f[21] ~= old[21] or (f[22] and f[22]~=old[22]))
            if resized or not similar(lastCore[g], core) or (old and not old.received and curve_upgrade(old, f)) then
                if e.actor and refresh_cable(e.actor, g) then
                    refreshing[g], dirty[g] = true, now
                else
                    gone[g] = nil
                    if CFG.isProp(f[2],f[18]) and (appearance.variant(f[18]) or appearance.variant(f[2])) then
                        CFG.modelNote("sent",f[18]=="-" and f[2] or f[18],
                            f[22] and f[22]:match("^[^|]+") or "-",f[21])
                        if not old then f.settle,f.nextSize=2,now+.25
                        else f.settle,f.nextSize=old.settle,old.nextSize end
                    end
                    lastCore[g], cache[g] = core, f
                    if f[21] == "approx" then dirty[g] = now + 0.10 end
                    lastTouched = g
                    local thrown = (not old or (not old.received and curve_upgrade(old, f)))
                        and strand_style(f[18])
                        and f[21] == nil and anchored(f[20], f)
                    if (not f[21] or f[21]=="trim") and not is_neon(f) and f[2]:find("Cable",1,true) and anchored(f[20],f) then
                        local initial=f[20]
                        if thrown or f[21]=="trim" then release_shape(f) end
                        propWatch.cables[g]={f=f,pass=0,due=now+0.4,transient=initial~=f[20] and initial or nil}
                    end
                    lastLine[g] = "U\t" .. table.concat(f, "\t")
                    local line = lastLine[g] .. (thrown and "\tthrow" or "")
                    if town and town.ready() then town.edit(g,line:sub(3)) else send(line) end
                    vlog("-> U %s %s", g, short(CFG.isProp(f[2],f[18]) and f[18] or f[2]))
                end
            end
        elseif not present[g] and (g ~= held or g==removedHeld) and lastCore[g] then
            forgetDecoration(g)
            if town and town.ready() then town.edit(g,nil) else send("D\t" .. g) end
            vlog("-> D %s", g)
        end
    end
end

local hooked = {}
local function install_hooks()
    local want = {
        UpdateDecorationInfo = mark_dirty,
        SpawnAndRegisterDecorationV2 = watch_props, -- signal only, no native parameters read
        UpdateDecorationStyle = mark_dirty,
        DestroyDecoration    = function(self, guidP) mark_dirty(self, guidP, true) end,
        SwapDecoration       = mark_dirty,
        AddDecUserAdjustment = mark_dirty,
        ReceiveTick          = function() if on_tick then on_tick() end end,   -- runs every frame on the game thread
    }
    for name, cb in pairs(want) do
        if not hooked[name] then
            local ok = pcall(RegisterHook, MGR .. ":" .. name, cb)
            if ok then hooked[name] = true; log("hooked %s", name) end
        end
    end
end

---------------------------------------------------------------- snapshot on connect
local function isvalid(o)
    if o == nil then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v == true
end

local function snapshot(initial,key)
    if initial then joinExisting = {} end
    verify_placements(true)  -- restore any active swing before reading the manager
    local mgr = getMgr()
    if not mgr then return false end
    if key and mgr.DecorationsFullyLoaded == false then return false end
    local failed = false
    local heldStr = held_guid()

    local entries = {}
    local ok, err = pcall(function()
        mgr.MasterDecorationList:ForEach(function(k, v)
            local read = pcall(function()
                local g = guidStr(k:get())
                if g == heldStr then
                    deferredHeld = g
                    return
                end
                local info = v:get()
                local core = core_of(info, g)
                local fields = capture(info, core)
                if g==ZERO_GUID or hand_preview(fields,getPawn(),info) then return end
                local stale=false
                if CFG.isProp(fields[2],fields[18]) and not placed_prop(info,fields) then
                    -- Never tear down a live preview. An orphaned save row
                    -- has no valid actor and still occupies its GUID.
                    if not key or town.host() or isvalid(info[F.actor]) then return end
                    stale=true
                end
                if fields[7] == "0.000" and fields[8] == "0.000" and fields[9] == "0.000"
                    and fields[13] == "0.000" and fields[14] == "0.000" and fields[15] == "0.000" then
                    if not key or town.host() or isvalid(info[F.actor]) then return end
                    stale=true
                end
                if initial then joinExisting[g]=true end
                if key and not town.host() then
                    local actor=info[F.actor]
                    stale=stale or not isvalid(actor) or actor.bHidden==true
                end
                entries[#entries + 1] = { g = g, fields = fields, stale=stale }
            end)
            if not read then failed = true end
        end)
    end)
    if not ok then log("snapshot error: %s", tostring(err)); return false end
    if key and failed then return false end
    propWatch.twins=propWatch.twins or {}
    local duplicates = prop_duplicates(entries,propWatch.twins)
    for i=#entries,1,-1 do
        if duplicates[entries[i].g] then
            if key and not town.host() then entries[i].stale=true
            else table.remove(entries,i) end
        end
    end

    -- send parents before children so the other side can attach them correctly
    local byG = {}
    for _, e in ipairs(entries) do byG[e.g] = e end
    for _, e in ipairs(entries) do
        local g, fields = e.g, e.fields
        clean_parent(fields, byG)
        local core = table.concat(fields, "\t", 1, 19)
        local old = cache[g]
        if old and similar(lastCore[g], core) then
            fields.confirmed=true
            fields.received = old.received
            if old.received and CFG.isProp(fields[2],fields[18]) and old[21] then fields[21],fields[22] = old[21],old[22] end
            if fields[21] == "approx" and anchored(old[20], fields) then
                fields[20], fields[21], fields[22] = old[20], old[21], old[22]
            end
        end
        lastCore[g], cache[g] = core, fields
        e.parent, e.line = fields[17], (initial and "INIT\t" or "U\t") .. table.concat(fields, "\t")
    end
    local function depth(e, d)
        local par = byG[e.parent]
        if not par or d > 30 then return d end
        return depth(par, d + 1)
    end
    for _, e in ipairs(entries) do e.depth = depth(e, 0) end
    table.sort(entries, function(x, y)
        if x.depth ~= y.depth then return x.depth < y.depth end
        return x.g < y.g
    end)
    if key then return town.enter(key,entries) end
    for _, e in ipairs(entries) do send(e.line) end
    log("snapshot: sent %d decorations", #entries)
    return true
end

---------------------------------------------------------------- held item: crash breadcrumbs
-- Every risky native step of the held-item code writes "BEGIN <side>:<step>" to a file BEFORE it runs and "END"
-- after. A Lua pcall cannot catch a crash inside UE4SS, but the file survives it. If the game dies inside a step,
-- the file still says BEGIN on the next launch: that side (send / show) is then switched off automatically and
-- remembered in luttnet_held_disabled.txt, so the game keeps working and the step name says where it died.
-- Delete luttnet_held_disabled.txt to try again.
local TRACE_FILE    = BASE .. "luttnet_held_trace.txt"
local DISABLED_FILE = BASE .. "luttnet_held_disabled.txt"

local function read_all(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function write_all(path, text, mode)
    local fh = io.open(path, mode or "w")
    if fh then fh:write(text); fh:close() end
end

do
    local last = read_all(TRACE_FILE) or ""
    local side, stepName = last:match("^BEGIN%s+(%a+):(%S+)")
    if side then
        write_all(DISABLED_FILE, side .. ":" .. stepName .. "\n", "a")
        log("the last run died inside held-item step '%s:%s' - that side of held item sync is now OFF", side, stepName)
    end
    local dis = read_all(DISABLED_FILE) or ""
    if dis:find("send:", 1, true) then CFG.held_send = false end
    if dis:find("show:", 1, true) then CFG.held_show = false end
    if dis ~= "" then
        log("held item: send=%s show=%s (delete luttnet_held_disabled.txt to try again)", tostring(CFG.held_send), tostring(CFG.held_show))
    end
    write_all(TRACE_FILE, "END\n", "w")
end

local function trace_begin(name)
    if CFG.held_trace then write_all(TRACE_FILE, "BEGIN " .. name .. "\n", "w") end
end

local function trace_end()
    if CFG.held_trace then write_all(TRACE_FILE, "END\n", "w") end
end

-- Runs fn inside a breadcrumb + pcall; returns whatever fn returns, or nil if it raised a Lua error.
local function step(name, fn)
    trace_begin(name)
    local res = table.pack(pcall(fn))
    trace_end()
    if res[1] then return table.unpack(res, 2, res.n) end
    return nil
end

---------------------------------------------------------------- held item: what the REMOTE player carries


local function class_name(o)
    local n = nil
    pcall(function() n = o:GetClass():GetFName():ToString() end)
    return n
end

-- Observe the local character, never the puppet. Only these built-in montages
-- can be requested by a peer. Do not call Throw2 (it would place another item).
local function throw_path(i)
    local name = throws.names[i]
    return "/Game/Blueprints/Player/Animation/Throw/" .. name .. "." .. name
end

local function reset_throws()
    if throws.props then throws.props.clear() end
    if throws.flight or throws.pinned then throws.land() end
    throws.draw,throws.previews=nil,nil
    throws.cast,throws.snip,throws.snipped=nil,nil,nil
    throws.aim,throws.lastAim,throws.refreshAt,throws.emptyAt=nil,nil,nil,nil
    throws.releasedProp=nil
    throws.index, throws.pos, throws.last, throws.pending = nil, nil, nil, nil
    throws.sent, throws.waiting, throws.kick = nil, nil, nil
    throws.queue={}
end

local function observe_throw()
    if not connected or not CFG.sync_animation then return end
    local pawn = getPawn()
    if not pawn then return end
    local now, index, pos, rate = os.clock(), nil, nil, 1
    pcall(function()
        local ok, montage = pcall(function() return pawn:GetCurrentMontage() end)
        if not ok or not isvalid(montage) then
            montage = pawn.Mesh:GetAnimInstance():GetCurrentActiveMontage()
        end
        if not isvalid(montage) then return end
        local path = objPath(montage)
        for i in ipairs(throws.names) do
            if path == throw_path(i) then index = i; break end
        end
        if not index then return end
        local instance = pawn.Mesh:GetAnimInstance()
        pos = instance:Montage_GetPosition(montage)
        rate = instance:Montage_GetPlayRate(montage)
    end)
    local started = index and (index ~= throws.index or
        (pos and throws.pos and pos + 0.05 < throws.pos))
    throws.index, throws.pos = index, pos

    -- Some camera modes may skip the montage. Detect an actual release, not
    -- a mouse click, initial save state, equipment change or cancelled preview.
    local ok, guid = pcall(function() return guidStr(pawn.LastThrownDecoration) end)
    if ok then
        if throws.last and guid ~= ZERO_GUID and guid ~= throws.last and guid~=held_guid() and
            (not throws.sent or now - throws.sent > 0.55) then
            throws.waiting = now + 0.1
        end
        throws.last = guid
    end
    if started or (throws.waiting and now >= throws.waiting) then
        throws.waiting = nil
        if not started and throws.draw and guid==throws.draw.id then return end
        if not throws.sent or now - throws.sent > 0.15 then
            throws.sent = now
            watch_props()
            local msg=string.format("T\t%d\t%.3f", index or 1, tonumber(rate) or 1)
            local impact
            -- The hit is only a visual prediction. Placement still requires
            -- the manager's confirmed anchors, even if the aim changes.
            pcall(function()
                local hit=pawn.CurrentMouseHit
                if not hit or hit.bBlockingHit==false then return end
                local p=throws.strand.point(hit.ImpactPoint)
                if p and (p.X~=0 or p.Y~=0 or p.Z~=0) then
                    impact=p
                    msg=msg..string.format("\t%.1f\t%.1f\t%.1f",p.X,p.Y,p.Z)
                end
            end)
            throws.startCast(now,impact,ok and guid,started)
            send(msg)
            vlog("-> throw %s", throws.names[index or 1])
        end
    end
end

local function receive_throw(f)
    if not connected or not CFG.sync_animation or not CFG.enable_puppet then return end
    local i, rate = tonumber(f[1]), tonumber(f[2]) or 1
    if not throws.names[i] or not (rate >= 0.25 and rate <= 4) then return end
    throws.queue=throws.queue or {}
    if #throws.queue>=4 then table.remove(throws.queue,1) end
    local aim
    if #f==5 then aim=throws.strand.point({X=tonumber(f[3]),Y=tonumber(f[4]),Z=tonumber(f[5])}) end
    table.insert(throws.queue,{index=i, rate=rate, at=os.clock(),aim=aim})
end

local function play_throw()
    local now=os.clock()
    local q=throws.queue
    if not q or not isvalid(puppet) then return end
    while q[1] and now-q[1].at>0.85 do table.remove(q,1) end
    if not q[1] or (throws.kick and now-throws.kick<0.17) then return end
    local event=q[1]
    if event.aim and not event.released and not (throws.flight and throws.flight.id) then
        event.released=true
        throws.aim={p=event.aim,at=now+.09/event.rate}
    end
    local ok, duration = pcall(function()
        local montage = findObj(throw_path(event.index))
        if not isvalid(montage) or class_name(montage) ~= "AnimMontage" then return end
        return puppet:PlayAnimMontage(montage, event.rate, FName("None"))
    end)
    if ok and tonumber(duration) and duration > 0 then
        table.remove(q,1)
        throws.kick=now
        vlog("<- throw %s", throws.names[event.index])
    else
        event.tries=(event.tries or 0)+1
        if event.tries<3 then return end
        table.remove(q,1)
        log("throw playback failed %s: %s", throws.names[event.index], tostring(duration))
    end
end

-- The held mesh uses a separate vertex-colour material on the bulbs. Its
-- dynamic instance is local, so send the six colours, never the instance.
local lightDir = "/Game/Meshes/Decorations/Items/Current/SkeletalMesh/Cable/StringLight/"
local heldLights = lightDir .. "HeldCableSK.HeldCableSK"
throws.strand=strand
function throws.tool(w)
    return w and (w.mesh==heldLights or w.mesh==throws.strand.lantern or
        throws.strand.trim(w.style) or throws.strand.special(w.style))
end
local function bulb_slot(comp)
    local i = comp:GetMaterialIndex(FName("M_Dec_Light"))
    if i and i >= 0 then return i end
    for slot = 0, comp:GetNumMaterials()-1 do
        local path = objPath(comp:GetMaterial(slot))
        if path:find("M_Dec_Light",1,true) or path:find("M_Light_VertexColor",1,true) then return slot end
    end
end

local function read_palette(comp)
    local slot = bulb_slot(comp)
    if not slot then return end
    local mat = comp:GetMaterial(slot)
    if class_name(mat) ~= "MaterialInstanceDynamic" then return end
    local colors, lit = {}, false
    for i = 1, 6 do
        local c = mat:K2_GetVectorParameterValue(FName("Color0"..i))
        if c.R + c.G + c.B > 0 then lit = true end
        colors[i] = string.format("%.4f,%.4f,%.4f", c.R, c.G, c.B)
    end
    if lit then return table.concat(colors, "|") end
end

-- Only transmit slot roles, never asset paths supplied by a peer.
local function neon_layout(comp)
    local n=comp:GetNumMaterials()
    if n<2 or n>8 then return "neon" end
    local roles={}
    for i=0,n-1 do
        local path=objPath(comp:GetMaterial(i)) or ""
        roles[i+1]=path:find("Translucent_Invis",1,true) and "h"
            or path:find("M_Cable_Neon01",1,true) and "t" or "-"
    end
    local layout=table.concat(roles)
    -- A dynamic material can have a transient name. With only two slots
    -- the invisible one unambiguously identifies its counterpart.
    if n==2 and layout:find("h") and layout:find("-") then layout=layout:gsub("-","t") end
    if layout:find("t") and layout:find("h") then return "neon:"..layout end
    return "neon"
end

local function show_palette(comp, palette)
    local layout=palette and palette:match("^neon:([ht%-]+)$")
    if layout and #layout<=8 and #layout==comp:GetNumMaterials() and layout:find("t") and layout:find("h") then
        local tube=neon_material()
        local hide=findObj("/Engine/Engine_MI_Shaders/Instances/M_Shader_SimpleTranslucent_Invis.M_Shader_SimpleTranslucent_Invis")
        if isvalid(tube) and isvalid(hide) then
            for i=1,#layout do
                local role=layout:sub(i,i)
                if role~="-" then comp:SetMaterial(i-1,role=="t" and tube or hide) end
            end
            return
        end
    end
    if layout then palette="neon" end
    local slot = bulb_slot(comp)
    if not slot then return end
    if palette=="neon" then
        -- BP_Item_Cable_StringLightNeon shares HeldCableSK with regular
        -- lights, but overrides the cable and bulb slots independently.
        local cable=comp:GetMaterialIndex(FName("M_CableBase"))
        if (not cable or cable<0) and comp:GetNumMaterials()==2 then cable=1-slot end
        local tube=neon_material()
        local hide=findObj("/Engine/Engine_MI_Shaders/Instances/M_Shader_SimpleTranslucent_Invis.M_Shader_SimpleTranslucent_Invis")
        if cable and cable>=0 and cable~=slot and isvalid(tube) and isvalid(hide) then
            comp:SetMaterial(cable,tube)
            comp:SetMaterial(slot,hide)
        else
            log("held neon: cable slot or material missing")
        end
        return
    end
    if not palette then return end
    local mat = findObj(lightDir .. "M_Light_VertexColor.M_Light_VertexColor")
    if not isvalid(mat) or class_name(mat) ~= "Material" then return end
    local inst = comp:CreateDynamicMaterialInstance(slot, mat, FName("None"))
    if not isvalid(inst) or not palette then return end
    local i = 0
    for s in palette:gmatch("[^|]+") do
        local r,g,b = s:match("^([%d.]+),([%d.]+),([%d.]+)$")
        r,g,b = tonumber(r),tonumber(g),tonumber(b)
        i = i+1
        if i > 6 or not r or not g or not b or math.max(r,g,b) > 100 then return end
        inst:SetVectorParameterValue(FName("Color0"..i), {R=r,G=g,B=b,A=1})
    end
end

local heldWanted   = nil    -- { kind, mesh, sx, sy, sz, attach, socket, lx, ly, lz, rp, ry, rr } or nil = empty hands
local heldKey      = "-"
local heldVisual   = nil    -- the plain mesh actor we attach to the puppet (never a game decoration, so nothing syncs back)
local gripBulb
local heldDirty    = false
local heldFailures = 0
local heldRetryAt  = 0
local heldBadMesh  = {}     -- mesh paths that could not be shown; never retried this session
local puppetBornAt = 0      -- when the current puppet was spawned (the item is attached a moment later)

local function destroy_held_visual(keepSpool)
    throws.strand.dispose(throws.wire)
    throws.strand.dispose(throws.bridge)
    throws.strand.dispose(throws.span)
    throws.bridge,throws.span=nil,nil
    if isvalid(throws.handBulb) then pcall(function() throws.handBulb:K2_DestroyActor() end) end
    if isvalid(throws.anchor) then pcall(function() throws.anchor:K2_DestroyActor() end) end
    throws.handBulb,throws.anchor=nil,nil
    throws.wire,throws.aim,throws.lastAim=nil,nil,nil
    throws.flight,throws.grip,throws.pinned=nil,nil,nil
    throws.lastLink=nil
    if isvalid(gripBulb) then pcall(function() gripBulb:K2_DestroyActor() end) end
    gripBulb=nil
    if keepSpool then return end
    if heldVisual ~= nil then
        pcall(function() if heldVisual:IsValid() then heldVisual:K2_DestroyActor() end end)
    end
    heldVisual = nil
end

local ATTACH_OK = { ObjectRight = true, ObjectLeft = true, Mesh = true, CharacterMesh0 = true }

-- Recheck on the existing held-item heartbeat, never on every frame.
local function revealHeld(a, kind)
    local comp = kind == "K" and a.SkeletalMeshComponent or a.StaticMeshComponent
    if not isvalid(comp) then return false end
    a:SetActorHiddenInGame(false)
    comp:SetHiddenInGame(false, false)
    comp:SetVisibility(true, false)
    return true
end

function throws.learnLamp(style,model)
    if not heldWanted or heldWanted.style~=style or heldWanted.lamp then return end
    local lamp=appearance.decode(model)
    if not lamp or lamp.mesh=="-" then return end
    heldWanted.lamp=lamp
    heldKey=heldKey.."|"..lamp.key
    heldDirty=true
end

local function set_held_wanted(f)
    -- f = { kind, meshPath, sx, sy, sz, attachComponent, socket, lx, ly, lz, pitch, yaw, roll }
    -- Everything here came over the network, so it is checked before it is ever handed to the engine.
    local kind = f[1]
    local previous=heldWanted
    local key
    local function heldNumber(i,default)
        local n=tonumber(f[i])
        if not n or not (math.abs(n)<=100000) then return default end
        return n
    end
    if kind ~= "S" and kind ~= "K" then
        heldWanted, key = nil, "-"
    elseif type(f[2]) ~= "string" or not (f[2]:match("^/[%w_/%.%-]+$") or appearance.pathOK(f[2])) then
        heldWanted, key = nil, "-"
    else
        local n=heldNumber
        local function sc(i) local v = n(i, 1); if v < 0.01 then v = 0.01 elseif v > 20 then v = 20 end; return v end
        local attach = ATTACH_OK[f[6] or ""] and f[6] or "ObjectRight"
        local socket = (f[7] and f[7]:match("^[%w_%.%-]+$")) and f[7] or "None"
        heldWanted = { kind = kind, mesh = f[2], sx = sc(3), sy = sc(4), sz = sc(5),
                       attach = attach, socket = socket,
                       lx = n(8, 0), ly = n(9, 0), lz = n(10, 0), rp = n(11, 0), ry = n(12, 0), rr = n(13, 0) }
        if f[15] and #f[15]<=48 and f[15]:match("^[%w_]+$") then heldWanted.style=f[15] end
        local shaped=strand.special(heldWanted.style)
        if (f[2]==heldLights or shaped) and f[14] and #f[14]>0 and #f[14]<=256 then heldWanted.palette=f[14] end
        if f[20] and appearance then heldWanted.look=appearance.decode(f[20]) end
        if f[21] and f[21]~="" and appearance then
            local model=appearance.decode(f[21])
            if model and shaped and model.mesh~="-" then heldWanted.lamp=model
            elseif model and heldWanted.style=="Tinsel" and model.mesh=="-" then heldWanted.foil=model end
        elseif shaped then
            heldWanted.lamp=appearance.decode(strand.model(heldWanted.style))
        end
        if throws.tool(heldWanted) then
            if f[16]=="cut" then
                throws.aim,throws.lastAim=nil,nil
                for _,event in ipairs(throws.queue or {}) do event.aim=nil end
                if throws.pinned or throws.flight then throws.land() end
            elseif f[16] and #f[16]<=48 and f[16]~=ZERO_GUID and
                (f[16]=="lead" or f[16]:match("^%-?%d+:%-?%d+:%-?%d+:%-?%d+$")) then
                local pin=throws.strand.point({X=tonumber(f[17]),Y=tonumber(f[18]),Z=tonumber(f[19])})
                if pin and (pin.X~=0 or pin.Y~=0 or pin.Z~=0) then
                    pin.id=f[16]
                    heldWanted.pin=pin
                end
            end
            throws.strand.scale(heldWanted)
            attach,heldWanted.attach="ObjectLeft","ObjectLeft"
        end
        key = table.concat({ kind, f[2], attach, socket, heldWanted.palette or "",heldWanted.style or "",
            heldWanted.sx,heldWanted.sy,heldWanted.sz,heldWanted.lx,heldWanted.ly,
            heldWanted.lz,heldWanted.rp,heldWanted.ry,heldWanted.rr }, "|")
        if throws.tool(heldWanted) and CFG.held_use_hand_bone then
            -- Wrist animation and a moving hand endpoint are not tool changes.
            key=table.concat({kind,f[2],heldWanted.palette or "",heldWanted.style or ""},"|")
        end
    end
    local trim=heldWanted and strand.trim(heldWanted.style)
    if heldWanted and heldWanted.look and not trim then key=key.."|"..heldWanted.look.key end
    if heldWanted and heldWanted.lamp then key=key.."|"..heldWanted.lamp.key end
    if key ~= heldKey then
        heldKey = key
        heldDirty,heldRetryAt,heldFailures = true,0,0
        throws.releasedProp=nil
        if kind=="-" and previous and (previous.style=="CandyCane" or previous.style=="Bauble") and isvalid(heldVisual) then
            -- H can clear the hand while the sender is still verifying
            -- the hit. Hand the visible cane directly to the flight.
            heldRetryAt=os.clock()+.45
            throws.releasedProp=previous
        end
        vlog("<- H %s", key)
    elseif heldWanted and not heldDirty and not heldBadMesh[heldWanted.mesh] then
        if not isvalid(heldVisual) or (throws.tool(heldWanted) and
            (not isvalid(gripBulb) or not isvalid(throws.handBulb) or not throws.wire or not throws.bridge)) then
            heldDirty = true
        else
            if isvalid(puppet) and puppet.bHidden then return end
            local ok, visible = pcall(revealHeld, heldVisual, heldWanted.kind)
            if ok and not visible then heldDirty = true end
            if trim and previous and
                ((heldWanted.look and (not previous.look or previous.look.key~=heldWanted.look.key))
                or (heldWanted.foil and (not previous.foil or previous.foil.key~=heldWanted.foil.key))) then
                -- The foil can finish loading after the first hand packet.
                -- Repaint the existing actors without losing a cast or pin.
                pcall(function()
                    local c=heldWanted.kind=="K" and heldVisual.SkeletalMeshComponent or heldVisual.StaticMeshComponent
                    if heldWanted.look then appearance.materials(c,heldWanted.look) end
                    local mat=strand.fabric(c,heldWanted,isvalid,objPath)
                    local tip=gripBulb.StaticMeshComponent
                    if heldWanted.foil and heldWanted.foil.slots[0] and heldWanted.foil.slots[0].base~="-"
                        and appearance.materials(tip,heldWanted.foil) then mat=tip:GetMaterial(0) end
                    if not isvalid(mat) then return end
                    gripBulb.StaticMeshComponent:SetMaterial(0,mat)
                    throws.handBulb.StaticMeshComponent:SetMaterial(0,mat)
                    for _,wire in ipairs({throws.bridge,throws.wire,throws.span}) do
                        for _,a in ipairs(wire.parts) do
                            if isvalid(a) then a:K2_GetRootComponent():SetMaterial(0,mat) end
                        end
                    end
                end)
            end
        end
    end
end

function throws.hold(actor)
    actor=actor or gripBulb
    local right,sock
    if CFG.held_use_hand_bone and isvalid(puppet.Mesh) and puppet.Mesh:DoesSocketExist(FName("RightHand")) then
        right,sock=puppet.Mesh,FName("RightHand")
    else
        right,sock=puppet.ObjectRight,FName("None")
    end
    assert(isvalid(right) and class_name(right):find("Component",1,true))
    assert(actor:K2_AttachToComponent(right,sock,2,2,1,false)~=false)
    actor:K2_SetActorRelativeLocation({X=4,Y=0,Z=3},false,{},true)
end

local function build_held_visual()
    local w = heldWanted
    if not w or not isvalid(puppet) then destroy_held_visual();return end
    if heldBadMesh[w.mesh] then return end

    -- 1) the mesh asset. It must exist locally AND be the kind of asset the sender said it is.
    local mesh = step("show:find_mesh", function() return findObj(w.mesh) end)
    if not isvalid(mesh) then
        -- Streaming and style changes can leave the asset unavailable for
        -- a frame. A failed lookup is not a permanent blacklist.
        heldDirty,heldRetryAt=true,os.clock()+.45
        return
    end
    local wantClass = (w.kind == "K") and "SkeletalMesh" or "StaticMesh"
    local gotClass = class_name(mesh)
    if gotClass ~= wantClass then
        destroy_held_visual()
        heldBadMesh[w.mesh] = true
        log("held: %s is a %s, expected a %s - item skipped", short(w.mesh), tostring(gotClass), wantClass)
        return
    end

    -- 2) a plain engine actor to carry it (never a game decoration, so nothing syncs back)
    local isSkel = (w.kind == "K")
    local cls = StaticFindObject(isSkel and "/Script/Engine.SkeletalMeshActor" or "/Script/Engine.StaticMeshActor")
    if not isvalid(cls) then log("held: engine actor class missing"); return end
    local world = UEHelpers.GetWorld()
    if not isvalid(world) then log("held: no world"); return end
    destroy_held_visual()
    local loc = puppet:K2_GetActorLocation()
    local a = step("show:spawn", function()
        return world:SpawnActor(cls, { X = loc.X, Y = loc.Y, Z = loc.Z }, { Pitch = 0, Yaw = 0, Roll = 0 })
    end)
    if not isvalid(a) then log("held: spawn failed"); return end
    heldVisual = a

    local comp = nil
    pcall(function() comp = isSkel and a.SkeletalMeshComponent or a.StaticMeshComponent end)
    if not isvalid(comp) then log("held: no mesh component on the spawned actor"); destroy_held_visual(); return end

    -- 3) mesh + look
    local ready = step("show:mesh", function()
        comp:SetMobility(2)                                   -- Movable, otherwise the mesh can't be set at runtime
        if isSkel then
            if not pcall(function() comp:SetSkeletalMesh(mesh, true) end) then
                comp:SetSkeletalMeshAsset(mesh)
            end
        else
            comp:SetStaticMesh(mesh)
        end
        -- This visual is driven by the character's animated hand. Simulating
        -- a second rigid body here can pull it off the socket.
        comp:SetSimulatePhysics(false)
        comp:SetCollisionEnabled(0)
        a:SetActorEnableCollision(false)
        a:SetActorScale3D({ X = w.sx, Y = w.sy, Z = w.sz })
        return true
    end)
    if not ready then destroy_held_visual(); log("held: mesh setup failed"); return end
    if w.look then
        step("show:finish",function() appearance.materials(comp,w.look) end)
    end
    if w.style=="Present" then
        -- Preserve the present's proportions, including a long or flat box.
        -- Fit a miniature equip pose to a paw-sized minimum, not a fixed cube.
        pcall(function()
            local ext={}
            a:GetActorBounds(false,{},ext,false)
            local radius=math.max(ext.X,ext.Y,ext.Z)
            if radius>0 and radius<15 then
                local k=math.min(8,15/radius)
                a:SetActorScale3D({X=k*w.sx,Y=k*w.sy,Z=k*w.sz})
            end
        end)
    end
    if w.mesh == heldLights and not throws.strand.trim(w.style) then step("show:bulbs", function() show_palette(comp, w.palette) end) end

    -- The cable tool owns both hands. Its origin can be closer to the
    -- throwing hand than the hand holding the loop.
    local pair=throws.tool(w)
    if pair then w.attach,w.socket="ObjectLeft","None" end

    -- 4) attach to the puppet. The parent must really be a component: handing an actor (or anything else)
    --    to K2_AttachToComponent is a type confusion inside the engine, and that is not catchable from Lua.
    local parent = nil
    local function try_parent(getter)
        if isvalid(parent) then return end
        local p = nil
        pcall(function() p = getter() end)
        local cn = isvalid(p) and class_name(p) or nil
        if cn and cn:find("Component", 1, true) then parent = p end
    end
    if w.attach == "CharacterMesh0" or w.attach == "Mesh" then
        try_parent(function() return puppet.Mesh end)
    else
        try_parent(function() return puppet[w.attach] end)
    end
    try_parent(function() return puppet.ObjectRight end)
    try_parent(function() return puppet.Mesh end)
    if not isvalid(parent) then log("held: nothing on the puppet to attach to"); destroy_held_visual(); return end

    -- v0.10.1: ObjectLeft / ObjectRight are first-person hold points: on the puppet they sit in front of the body near
    -- the ground, which is where the "ring" ended up. Prefer the real hand bone of Bean's skeleton when it exists.
    local socketName = w.socket
    local onBone = false
    if CFG.held_use_hand_bone and (w.attach == "ObjectLeft" or w.attach == "ObjectRight") then
        local bone = (w.attach == "ObjectLeft") and "LeftHand" or "RightHand"
        local meshComp = nil
        pcall(function() meshComp = puppet.Mesh end)
        if isvalid(meshComp) then
            local exists = step("show:hand_bone_exists", function() return meshComp:DoesSocketExist(FName(bone)) end)
            if exists then parent = meshComp; socketName = bone; onBone = true end
        end
    end

    -- EAttachmentRule: 0 KeepRelative, 1 KeepWorld, 2 SnapToTarget
    -- IMPORTANT: the SocketName parameter is an FName. UE4SS 3.0.1's FName parameter handler only accepts an FName
    -- userdata: a plain Lua string (or nil) makes it dereference a null pointer, which is a native crash that pcall
    -- cannot catch (this was the v0.7.1 / v0.7.2 held-item crash, UE4SS.dll+0x2cccd1). So always pass FName(...).
    local attached = step("show:attach", function()
        local sock = FName(socketName)
        return a:K2_AttachToComponent(parent, sock, 2, 2, 1, false) ~= false
    end)
    if not attached then log("held: attach failed (parent %s, socket %s)", tostring(w.attach), tostring(socketName)); destroy_held_visual(); return end
    pcall(function() a:K2_SetActorRelativeLocation({ X = w.lx, Y = w.ly, Z = w.lz }, false, {}, true) end)
    pcall(function() a:K2_SetActorRelativeRotation({ Pitch = w.rp, Yaw = w.ry, Roll = w.rr }, false, {}, true) end)
    local shown, reason = pcall(revealHeld, a, w.kind)
    -- HeldCableSK is the loose bundle. The leading bulb has its own grip
    -- and must not swing through the hand with the rest of the cable.
    if pair then
        if onBone then
            -- Measure once in the neutral pose. Rotate around the upper
            -- edge of the loop, independent of the wrist's orientation.
            pcall(function()
                a:K2_SetActorRotation({Pitch=0,Yaw=0,Roll=0},true)
                local pos,origin,ext=a:K2_GetActorLocation(),{},{}
                local px,py,pz=pos.X,pos.Y,pos.Z
                a:GetActorBounds(false,origin,ext,false)
                local x,y,z=origin.X-px,origin.Y-py,origin.Z-pz+ext.Z*0.88
                if ext.Z>1 and x*x+y*y+z*z<=80^2 then
                    throws.grip={x=x,y=y,z=z,bone=FName(socketName)}
                end
            end)
        end
        local ok,err=pcall(function()
            local path,size=throws.strand.lead(w)
            local bulb=findObj(path)
            local carrier=StaticFindObject("/Script/Engine.StaticMeshActor")
            local shaped=w.lamp and isvalid(bulb) and class_name(bulb)=="StaticMesh"
            if not isvalid(bulb) or class_name(bulb)~="StaticMesh" then bulb=findObj(throws.strand.bulb) end
            assert(isvalid(bulb) and class_name(bulb)=="StaticMesh" and isvalid(carrier))
            gripBulb=world:SpawnActor(carrier,{X=loc.X,Y=loc.Y,Z=loc.Z},{Pitch=0,Yaw=0,Roll=0})
            assert(isvalid(gripBulb))
            gripBulb:SetActorEnableCollision(false)
            local c=gripBulb.StaticMeshComponent
            c:SetMobility(2)
            c:SetCollisionEnabled(0)
            c:SetStaticMesh(bulb)
            throws.hold()
            local extent={}
            pcall(function() gripBulb:GetActorBounds(false,{},extent,false) end)
            local radius=extent.X and extent.Y and extent.Z and math.max(extent.X,extent.Y,extent.Z)
            local scale
            if radius and radius>0 then
                local s=math.min(6,size/radius)
                scale=s
                gripBulb:SetActorScale3D({X=s,Y=s,Z=s})
            end
            local neon=(w.palette or ""):match("^neon")
            local trim=throws.strand.trim(w.style)
            local fabric
            if trim then
                if w.foil then
                    pcall(function()
                        if w.foil.slots[0] and w.foil.slots[0].base~="-" and appearance.materials(c,w.foil) then
                            fabric=c:GetMaterial(0)
                        end
                    end)
                end
                pcall(function()
                    if not isvalid(fabric) then fabric=throws.strand.fabric(comp,w,isvalid,objPath) end
                end)
            end
            if fabric then c:SetMaterial(0,fabric)
            elseif shaped and next(w.lamp.slots) then pcall(appearance.materials,c,w.lamp)
            elseif neon then
                local tube=neon_material()
                if isvalid(tube) then c:SetMaterial(0,tube) end
            elseif w.palette then pcall(show_palette,c,w.palette) end
            -- The projectile can leave the wrist. The feed bulb never does.
            gripBulb:SetActorHiddenInGame(true)
            local from=throws.strand.point(gripBulb:K2_GetActorLocation())
            local function marker(key)
                local a=world:SpawnActor(carrier,from,{Pitch=0,Yaw=0,Roll=0})
                assert(isvalid(a))
                throws[key]=a
                a:SetActorEnableCollision(false)
                local mesh=a.StaticMeshComponent
                mesh:SetMobility(2)
                mesh:SetCollisionEnabled(0)
                return mesh
            end
            local hand=marker("handBulb")
            hand:SetStaticMesh(bulb)
            throws.hold(throws.handBulb)
            if scale then throws.handBulb:SetActorScale3D({X=scale,Y=scale,Z=scale}) end
            if fabric then hand:SetMaterial(0,fabric)
            elseif shaped and next(w.lamp.slots) then pcall(appearance.materials,hand,w.lamp)
            elseif neon then
                local tube=neon_material()
                if isvalid(tube) then hand:SetMaterial(0,tube) end
            elseif w.palette then pcall(show_palette,hand,w.palette) end
            revealHeld(throws.handBulb,"S")
            local checked,supported=pcall(cable_setter_supported)
            local api={asset=findObj,carrier=carrier,valid=isvalid,class=class_name,
                drive=checked and supported,cable=StaticFindObject("/Script/CableComponent.CableActor"),
                start=parent,socket=FName(socketName),tip=hand,none=FName("None")}
            if trim then api.fabric,api.width,api.foil=fabric,trim=="Garland" and 13 or 14,trim=="Tinsel" end
            throws.bridge=throws.strand.make(world,from,neon,api)
            api.start,api.socket,api.tip=hand,api.none,c
            local wire,why=throws.strand.make(world,from,neon,api)
            throws.wire=wire
            throws.strand.hide(wire,true)
            -- The far leg needs a fixed component only on native cables.
            -- The segmented renderer takes its start directly from the hit.
            if wire then
                if wire.native then api.start=marker("anchor") else api.cable=nil end
                throws.span=throws.strand.make(world,from,neon,api)
                if throws.span then throws.span.worldSpan=true end
                throws.strand.hide(throws.span,true)
            end
            if wire and not neon and not trim then
                local colors={}
                for color in (w.palette or ""):gmatch("[^|]+") do colors[#colors+1]=color end
                local function tint(comp,i)
                    if shaped and next(w.lamp.slots) then
                        -- Reuse the projectile material instances on every
                        -- copy, including non-standard emissive slots.
                        for index in pairs(w.lamp.slots) do
                            local mat=c:GetMaterial(index)
                            if isvalid(mat) then comp:SetMaterial(index,mat) end
                        end
                        return
                    end
                    if #colors==0 then return end
                    local color=colors[i%#colors+1]
                    pcall(show_palette,comp,string.rep(color,6,"|"))
                end
                throws.strand.dress(wire,world,from,carrier,bulb,scale,tint,w.mesh==throws.strand.lantern)
                throws.strand.dress(throws.span,world,from,carrier,bulb,scale,tint,w.mesh==throws.strand.lantern)
            end
            if not wire and not throws.wireWarning then throws.wireWarning=true;log("lead wire: %s",tostring(why)) end
        end)
        if not ok then
            destroy_held_visual(true)
            if not throws.bulbWarning then throws.bulbWarning=true;log("grip bulb: %s",tostring(err)) end
        end
    end
    if not shown then log("held: visibility unavailable: %s", tostring(reason)) end
    vlog("held: showing %s on %s%s", short(w.mesh), tostring(w.attach), onBone and (" (hand bone " .. socketName .. ")") or " (hold point)")
end

-- The leading bulb is a collision-free visual. Only the normal placement
-- queue creates a decoration, with the sender's final anchors and curve.
function throws.land()
    throws.flight,throws.pinned,throws.lastLink=nil,nil,nil
    if isvalid(gripBulb) and isvalid(puppet) then
        gripBulb:SetActorHiddenInGame(true)
        if not pcall(throws.hold) then
            destroy_held_visual()
            heldDirty=true
        end
    end
end

function throws.launch(f,now)
    if not CFG.sync_animation or not isvalid(gripBulb) or not isvalid(throws.handBulb)
        or not isvalid(puppet) or puppet.bHidden then return end
    local x,y,z=tonumber(f[13]),tonumber(f[14]),tonumber(f[15])
    if not (x and y and z) then return end
    local pin,b=throws.pinned,throws.flight
    local previous=pin or (b and b.previous)
    local ax,ay,az=tonumber(f[7]),tonumber(f[8]),tonumber(f[9])
    -- Placement rows can run in either direction. Use the opposite
    -- endpoint when the last hit is stored at the end of the row.
    if previous and f[1] and ax and ay and az and
        (x-previous.X)^2+(y-previous.Y)^2+(z-previous.Z)^2<30^2 and
        (ax-previous.X)^2+(ay-previous.Y)^2+(az-previous.Z)^2>=30^2 then
        x,y,z=ax,ay,az
    end
    if pin then
        -- An out-of-order animation or placement for the current socket
        -- must not launch the already attached bulb a second time.
        if (x-pin.X)^2+(y-pin.Y)^2+(z-pin.Z)^2<15^2 then return end
        local link=throws.lastLink
        if f[1] and link and (link.id==f[1] or (not link.id and
            (x-link.X)^2+(y-link.Y)^2+(z-link.Z)^2<30^2)) then
            link.id=f[1]
            return
        end
    end
    local p=b and {X=b.x,Y=b.y,Z=b.z} or throws.strand.point(throws.handBulb:K2_GetActorLocation())
    if not p then return end
    local predicted=f[1]==false
    if b and not previous and not predicted and (not b.id or b.id==f[1]) then
        -- A reversed chain can list the previous socket last. Only switch
        -- ends if the cursor actually hit the other socket.
        local tx,ty,tz=b.x+b.dx,b.y+b.dy,b.z+b.dz
        if ax and ay and az and (ax-tx)^2+(ay-ty)^2+(az-tz)^2<55^2
            and (x-tx)^2+(y-ty)^2+(z-tz)^2>100^2 then x,y,z=ax,ay,az end
    end
    local dx,dy,dz=x-p.X,y-p.Y,z-p.Z
    local d=math.sqrt(dx*dx+dy*dy+dz*dz)
    if not (d>15 and d<5000) then return end
    -- The cursor hit may still be on Bean's capsule when a montage
    -- starts. Only confirmed endpoints may produce near-vertical shots.
    if predicted and dx*dx+dy*dy<32^2 then return end
    if not predicted and b and (not b.id or b.id==f[1]) then
        local confirming=not b.id
        b.id=f[1]
        if b.toX==x and b.toY==y and b.toZ==z then
            if confirming then return math.max(0,b.start+b.duration-now) end
            return
        end
        b.toX,b.toY,b.toZ=x,y,z
        local t=math.min(1,math.max(0,(now-b.start)/b.duration))
        local c=b.correction
        local k=c and (c.t>=1 and 1 or math.max(0,(t-c.t)/(1-c.t))) or 0
        local ox,oy,oz=c and c.ox+k*c.x or 0,c and c.oy+k*c.y or 0,c and c.oz+k*c.z or 0
        if t>=1 then
            -- The predicted bulb is already at rest. Blend from there
            -- instead of restarting the throw from the hand.
            b.x,b.y,b.z=b.x+b.dx+ox,b.y+b.dy+oy,b.z+b.dz+oz
            b.dx,b.dy,b.dz=x-b.x,y-b.y,z-b.z
            b.start,b.duration,b.height,b.correction=now,.09,0,nil
        else
            b.correction={t=t,x=dx-b.dx-ox,y=dy-b.dy-oy,z=dz-b.dz-oz,ox=ox,oy=oy,oz=oz}
        end
        b.landed=false
        return math.max(0,b.start+b.duration-now)
    end
    if b then return end
    if not predicted then
        throws.aim=nil
        local last=throws.lastAim
        throws.lastAim=nil
        if last and now-last.at<.42 and (last.x-x)^2+(last.y-y)^2+(last.z-z)^2<40^2 then return end
    end
    local duration=math.min(.54,.30+d/4150)
    -- The separate T event already has a GUID-based fallback. An edit can
    -- arrive before it, so never enqueue another arm animation here.
    -- KeepWorld on all three channels. While attached, the animated hand
    -- can overwrite world movement after the network tick.
    if pin then
        if isvalid(throws.anchor) then
            throws.anchor:K2_SetActorLocation({X=pin.X,Y=pin.Y,Z=pin.Z},false,{},true)
        end
        gripBulb:K2_SetActorLocation(p,false,{},true)
        throws.pinned=nil
    else
        gripBulb:K2_DetachFromActor(1,1,1)
    end
    throws.flight={id=f[1],start=now,duration=duration,x=p.X,y=p.Y,z=p.Z,previous=pin,
        dx=dx,dy=dy,dz=dz,height=math.min(75,d*0.11),toX=x,toY=y,toZ=z}
    return duration
end

function throws.advance(now,hidden)
    local aim=throws.aim
    if hidden then throws.aim=nil
    elseif aim and now>=aim.at then
        throws.aim=nil
        local done=throws.flight
        -- A new cast can start before the preceding placement is acknowledged.
        -- If the sender has already advanced the held anchor, retire only the
        -- visual flight; the independent placement queue still owns the old span.
        if done and done.landed and now-aim.at<.3 then
            local pin=heldWanted and heldWanted.pin
            if pin and (pin.X-done.toX)^2+(pin.Y-done.toY)^2+(pin.Z-done.toZ)^2<100^2 then
                gripBulb:K2_SetActorLocation({X=pin.X,Y=pin.Y,Z=pin.Z},false,{},true)
                throws.pinned,throws.flight=pin,nil
            elseif not pin and not done.id then throws.land() end
        end
        if now-aim.at<.3 and not throws.flight then
            throws.launch({false,[13]=aim.p.X,[14]=aim.p.Y,[15]=aim.p.Z},now)
        end
    end
    local b=throws.flight
    if hidden or not isvalid(gripBulb) then
        if b or throws.pinned then throws.land() end
        return
    end
    local pin=heldWanted and heldWanted.pin
    if pin and cache and cache[pin.id] and cache[pin.id].confirmed then pin=nil end
    local placed=b and b.id and cache and cache[b.id]
    -- The next segment may already be in hand when the previous span
    -- settles. Transfer directly to the new socket without flashing an
    -- empty lead for a frame between the two.
    local oldPin=b and b.previous
    local changed=pin and (not oldPin or
        (pin.X-oldPin.X)^2+(pin.Y-oldPin.Y)^2+(pin.Z-oldPin.Z)^2>1)
    -- A new held packet can beat the placement row. Keep both legs
    -- visible until that row arrives, with the usual lost-packet limit.
    local waiting=b and b.landed and oldPin and not b.id and now-b.start-b.duration<1.25
    if not b or (b.landed and changed and
        ((not b.id and not waiting) or (placed and placed.confirmed))) then
        if pin and not throws.aim then
            local old=throws.pinned
            if old and old.id==pin.id and old.X==pin.X and old.Y==pin.Y and old.Z==pin.Z then return end
            local pos=puppet:K2_GetActorLocation()
            if (pin.X-pos.X)^2+(pin.Y-pos.Y)^2+(pin.Z-pos.Z)^2>15000^2 then
                if old or b then throws.land() end
                return
            end
            if not old and not b then gripBulb:K2_DetachFromActor(1,1,1) end
            gripBulb:K2_SetActorLocation({X=pin.X,Y=pin.Y,Z=pin.Z},false,{},true)
            local from=oldPin or old
            if from and (pin.X-from.X)^2+(pin.Y-from.Y)^2+(pin.Z-from.Z)^2>=30^2 then
                throws.lastLink={X=from.X,Y=from.Y,Z=from.Z,id=b and b.id}
            end
            throws.flight,throws.pinned=nil,pin
        elseif throws.pinned and not pin then throws.land() end
        return
    end
    local t=math.max(0,math.min(1,(now-b.start)/b.duration))
    if b.landed then
        -- Keep the lead paid out until the placement checker sees a live
        -- actor. The first anchor may have no placement until another cast.
        local age=now-b.start-b.duration
        if oldPin and not changed and placed and placed.confirmed and age<1.25 then return end
        if b.id and not (placed and placed.confirmed) and age<3.1 then return end
        if not b.id and age<1.25 then return end
        if not b.id then throws.lastAim={at=now,x=b.x+b.dx,y=b.y+b.dy,z=b.z+b.dz} end
        return throws.land()
    end
    local ok=pcall(function()
        local x,y,z=b.x+t*b.dx,b.y+t*b.dy,b.z+t*b.dz+4*t*(1-t)*b.height
        local c=b.correction
        if c then
            local k=c.t>=1 and 1 or math.max(0,(t-c.t)/(1-c.t))
            x,y,z=x+c.ox+k*c.x,y+c.oy+k*c.y,z+c.oz+k*c.z
        end
        gripBulb:K2_SetActorLocation({X=x,Y=y,Z=z},false,{},true)
    end)
    if not ok then return throws.land() end
    b.landed=t>=1
end

local function update_held_visual()
    if not (CFG.sync_held_item and CFG.held_show) then return end
    if not isvalid(puppet) then return end
    -- An empty-hand heartbeat during release must not destroy the line.
    if not heldDirty or throws.flight then return end
    local now = os.clock()
    if now < heldRetryAt or now - puppetBornAt < 1.0 then return end   -- let the new puppet settle first
    heldDirty = false
    local ok, e = pcall(build_held_visual)
    if ok and heldWanted and not heldBadMesh[heldWanted.mesh] and not heldDirty
        and (not isvalid(heldVisual) or (throws.tool(heldWanted) and not isvalid(gripBulb))) then
        heldDirty,heldRetryAt=true,now+.5
    end
    if not ok then
        heldFailures = heldFailures + 1
        heldRetryAt = now + 2.0
        log("held visual error: %s", tostring(e))
        if heldFailures >= 3 then
            CFG.held_show = false
            destroy_held_visual()
            log("showing the other player's held item switched off after repeated errors")
        end
    end
end

---------------------------------------------------------------- puppet (remote player)
-- A spawned character can acquire a player controller during travel.
-- Never destroy its controller, or move/destroy a player-controlled actor.
local function safeProxy(p)
    if not isvalid(p) then return false end
    local ok, safe = pcall(function()
        if p:IsPlayerControlled() then return false end
        local c = p:GetController()
        return not isvalid(c) or not c:IsPlayerController()
    end)
    return ok and safe
end

local anim = {}
throws.display=require("display")(UEHelpers.GetEngine,isvalid)
local function spawn_puppet()
    local localPawn=getPawn()
    if not isvalid(localPawn) or class_name(localPawn)~="BP_HolidayCharacter_C" then return end
    local cls = findObj(CFG.puppet_class)
    if not cls then return log("puppet class not found: %s", CFG.puppet_class) end
    local world = UEHelpers.GetWorld()
    local mode=throws.display.capture()
    local ok, p = pcall(function()
        -- BeginPlay runs before collision can be disabled. Start above the
        -- trigger volumes, then move to the target in update_puppet this tick.
        return world:SpawnActor(cls, { X = target.x, Y = target.y, Z = target.z+3000 }, { Pitch = 0, Yaw = target.yaw, Roll = 0 })
    end)
    throws.display.restore(mode)
    if not ok or not p or not p:IsValid() then return log("puppet spawn failed: %s", tostring(p)) end
    if not safeProxy(p) then
        log("proxy acquired control or ownership unknown; abandoning spawn")
        target, connectedAt = nil, math.huge
        return
    end
    puppet = p
    anim = { vx=0,vy=0,dbg=0 }
    -- Keep only values that we change ourselves. If travel gives the local
    -- controller this character, undo the disabled physics on that one pawn.
    pcall(function()
        anim.collision=p:GetActorEnableCollision()
        anim.tick=p.CharacterMovement:IsComponentTickEnabled()
        anim.mode=p.CharacterMovement.MovementMode
    end)
    pcall(function() puppet:SetActorEnableCollision(false) end)
    pcall(function() puppet.CharacterMovement:SetMovementMode(0, 0) end)
    -- Keep the animation graph running, but don't integrate gravity on the proxy.
    pcall(function() puppet.CharacterMovement:SetComponentTickEnabled(false) end)
    heldDirty = true      -- a new puppet needs the held item attached again
    puppetBornAt = os.clock()
    vlog("puppet spawned")
end

local function remove_puppet()
    destroy_held_visual()
    if safeProxy(puppet) then pcall(function() puppet:K2_DestroyActor() end) end
    puppet, target = nil, nil
end

-- Animation: the puppet is teleported every tick, so the game never sees it "move" and keeps it in idle.
-- We write a Velocity into its movement component, which is what the walk/run animation reads.
-- Preferred source: the real velocity measured on the other player's game (sent with each position).
-- Fallback (other player on an older version): measure how fast the puppet itself moved this tick.
local function airborne(now,teleported)
    local fresh = not teleported and now-target.t<0.45
    local vz=fresh and target.vz or 0
    local air=fresh and (target.air==true or (target.air==nil and math.abs(vz)>60))
    local movement=puppet.CharacterMovement
    -- A trampoline can reverse vertical velocity without a grounded frame.
    local rebound=air and anim.air and vz>100 and (anim.vz or 0)<-60
    anim.vz=vz
    if air~=anim.air or rebound then
        movement:SetMovementMode(air and 3 or 0,0)
        anim.air=air
        if air and not (throws.kick and now-throws.kick<0.45) then
            local name=vz>0 and "Player_Jump_01_Montage" or "PlayerAnim_FallStart_Montage"
            local m=findObj("/Game/Blueprints/Player/Animation/Movement/JumpingFalling/"..name.."."..name)
            if isvalid(m) and class_name(m)=="AnimMontage" then
                puppet:PlayAnimMontage(m,1,FName("None"))
            end
        end
    end
    movement.Velocity={X=anim.vx,Y=anim.vy,Z=vz}
end

-- Spring about the hand socket. No rigid body, collision or changes to the
-- sender's pose. Clamp after stalls and discard inertia on item changes.
local function swing_held(now)
    local w=heldWanted
    if not w or (not throws.tool(w) and not w.mesh:find("/Cable/",1,true))
        or not isvalid(heldVisual) then
        anim.spring=nil
        return
    end
    local id=heldVisual:GetAddress()
    local s=anim.spring
    if not s or s.id~=id or now-s.t>0.25 then
        s={id=id,t=now,x=0,v=0,y=0,u=0,speed=0,side=0,vz=0,yaw=anim.yaw or target.yaw}
        anim.spring=s
    end
    local dt=math.min(0.04,now-s.t)
    if dt<=0 and not throws.grip then return end
    s.t=now
    local angle=anim.yaw or target.yaw
    local yaw=math.rad(angle)
    local speed=anim.vx*math.cos(yaw)+anim.vy*math.sin(yaw)
    local side=anim.vy*math.cos(yaw)-anim.vx*math.sin(yaw)
    local turn=(angle-s.yaw+180)%360-180
    local vz=anim.air and target.vz or 0
    local function clamp(v,n) return math.max(-n,math.min(n,v)) end
    s.v=s.v+clamp((s.speed-speed)*0.32,135)
    s.u=s.u+clamp((s.vz-vz)*0.11+(side-s.side)*0.27+turn*4,135)
    s.vz,s.speed,s.side,s.yaw=vz,speed,side,angle
    if throws.kick and s.kick~=throws.kick and now-throws.kick<0.15 then
        s.kick=throws.kick
        s.v,s.u=s.v-230,s.u+135
    end
    local g=throws.grip
    local hand=g and puppet.Mesh:GetSocketLocation(g.bone)
    if hand then
        -- Let the wrist excite the bundle even when Bean is standing still.
        -- Remove root movement already accounted for by the velocity spring.
        if s.hx and dt>0 then
            local dx,dy=hand.X-s.hx-anim.vx*dt,hand.Y-s.hy-anim.vy*dt
            s.v=s.v-clamp((dx*math.cos(yaw)+dy*math.sin(yaw))*3,40)
            s.u=s.u+clamp((dy*math.cos(yaw)-dx*math.sin(yaw))*3,40)
        end
        s.hx,s.hy=hand.X,hand.Y
    end
    local stride=math.sin(now*11)*math.min(14,math.sqrt(speed^2+side^2)*0.048)
    s.v=s.v+((stride-s.x)*96-4.8*s.v)*dt
    s.u=s.u+((stride*.65-s.y)*110-5*s.u)*dt
    s.x,s.y=clamp(s.x+s.v*dt,34),clamp(s.y+s.u*dt,30)
    if not CFG.jiggle_lights then s.x,s.y,s.u,s.v=0,0,0,0 end
    if hand then
        local pitch,roll=math.rad(s.x),math.rad(s.y)
        local up=g.z*math.cos(roll)-g.y*math.sin(roll)
        local right=g.z*math.sin(roll)+g.y*math.cos(roll)
        local front=g.x*math.cos(pitch)-up*math.sin(pitch)
        local height=g.x*math.sin(pitch)+up*math.cos(pitch)
        heldVisual:K2_SetActorLocationAndRotation({
            X=hand.X-front*math.cos(yaw)+right*math.sin(yaw),
            Y=hand.Y-front*math.sin(yaw)-right*math.cos(yaw),Z=hand.Z-height},
            {Pitch=s.x,Yaw=angle,Roll=s.y},false,{},true)
        return
    end
    if math.abs(s.x)+math.abs(s.y)<0.03 and math.abs(s.v)+math.abs(s.u)<0.25 then
        if s.rest then return end
        s.x,s.y,s.rest=0,0,true
    else s.rest=false end
    heldVisual:K2_SetActorRelativeRotation({Pitch=w.rp+s.x,Yaw=w.ry,Roll=w.rr+s.y},false,{},true)
end

local function set_puppet_velocity(oldX, oldY, newX, newY, teleported)
    if not CFG.sync_animation then return end
    local now = os.clock()
    local dt = anim.lastT and (now - anim.lastT) or nil
    anim.lastT = now

    local vx, vy
    if target and target.vx and (now - (target.t or 0)) < 0.5 then
        vx, vy = target.vx, target.vy
    else
        if not dt or dt < 0.005 then return end
        if dt > 0.25 then dt = 0.25 end
        vx, vy = (newX - oldX) / dt, (newY - oldY) / dt
    end
    if teleported then vx,vy,anim.vx,anim.vy,anim.spring=0,0,0,0,nil end
    anim.vx = anim.vx * 0.5 + vx * 0.5          -- smooth: positions only arrive every ~100 ms
    anim.vy = anim.vy * 0.5 + vy * 0.5
    local speed = math.sqrt(anim.vx * anim.vx + anim.vy * anim.vy)
    if speed < 15 then anim.vx, anim.vy, speed = 0, 0, 0 end   -- standing still -> idle

    local ok,err=pcall(airborne,now,teleported)
    if not ok and not anim.warned then anim.warned=true;log("jump playback: %s",tostring(err)) end

    if CFG.debug_anim then
        anim.dbg = anim.dbg + 1
        if anim.dbg % 30 == 0 then   -- about once a second
            local gv = "?"
            pcall(function() local v = puppet:GetVelocity(); gv = string.format("%.0f", math.sqrt(v.X * v.X + v.Y * v.Y)) end)
            log("anim: speed=%.0f  puppet:GetVelocity()=%s  (%s)", speed, gv, (target and target.vx) and "sender velocity" or "measured")
        end
    end
end

function throws.render(now,hidden)
    local L,feed=throws.strand,throws.handBulb
    local b=throws.flight
    local idle=hidden or not (b or throws.pinned)
    if feed.bHidden~=hidden then feed:SetActorHiddenInGame(hidden) end
    if gripBulb.bHidden~=idle then gripBulb:SetActorHiddenInGame(idle) end
    if idle then
        L.hide(throws.wire,true)
        L.hide(throws.span,true)
        if hidden then return L.hide(throws.bridge,true) end
    end
    local right=L.point(feed:K2_GetActorLocation())
    if not right then
        L.hide(throws.bridge,true)
        L.hide(throws.wire,true)
        L.hide(throws.span,true)
        return
    end
    local yaw=anim.yaw or target.yaw
    if throws.bridge then
        local left=L.point(puppet.Mesh:GetSocketLocation(FName("LeftHand")))
        if left then L.update(throws.bridge,now,left,right,CFG.jiggle_lights,yaw,false,false)
        else L.hide(throws.bridge,true) end
    end
    if idle or not throws.wire then return end
    local tip=L.point(gripBulb:K2_GetActorLocation())
    if not tip then L.hide(throws.wire,true);L.hide(throws.span,true);return end
    L.update(throws.wire,now,right,tip,CFG.jiggle_lights,yaw,true,throws.pinned~=nil or b.landed)
    -- While the next attachment travels, the old end stays put. The
    -- permanent decoration takes over this leg when placement succeeds.
    local placed=b and b.id and cache and cache[b.id]
    if throws.span and b and b.previous and not (placed and placed.confirmed) then
        L.update(throws.span,now,b.previous,tip,false,0,true,true)
    else L.hide(throws.span,true) end
end

local function update_puppet(companion)
    if not CFG.enable_puppet then return end
    if not connected or not target then return end
    if os.clock() - (target.t or 0) > 5 then remove_puppet(); log("peer stopped sending positions - puppet removed"); return end
    if not (puppet and puppet:IsValid()) then
        if os.clock() - connectedAt < CFG.puppet_delay then return end
        spawn_puppet()
    end
    if not safeProxy(puppet) then return end
    pcall(function()
        local cur = puppet:K2_GetActorLocation()
        local dest=companion or target
        local dx, dy, dz = dest.x - cur.X, dest.y - cur.Y, dest.z - cur.Z
        local teleport = (dx * dx + dy * dy + dz * dz > 1500 * 1500)
        local now=os.clock()
        local dt=math.max(0,math.min(0.15,now-(anim.poseAt or now-0.033)))
        anim.poseAt=now
        local a = teleport and 1.0 or 1-math.exp(-13*dt)
        local vertical=target.air and not teleport and 1-math.exp(-22*dt) or a
        local nx, ny, nz = cur.X + dx * a, cur.Y + dy * a, cur.Z + dz * vertical
        local yaw=anim.yaw or target.yaw
        anim.yaw=yaw+((target.yaw-yaw+180)%360-180)*a
        puppet:K2_SetActorLocationAndRotation(
            { X = nx, Y = ny, Z = nz },
            { Pitch = 0, Yaw = anim.yaw, Roll = 0 }, false, {}, true)
        set_puppet_velocity(cur.X, cur.Y, nx, ny, teleport)
    end)
    if companion then
        if heldVisual or gripBulb then destroy_held_visual();heldDirty=true end
        return
    end
    update_held_visual()
    play_throw()
    pcall(swing_held,os.clock())
    local now=os.clock()
    pcall(throws.advance,now,puppet.bHidden)
    if isvalid(gripBulb) and isvalid(throws.handBulb) then
        local ok=pcall(throws.render,now,puppet.bHidden)
        if not ok then destroy_held_visual();heldDirty=true end
    elseif throws.wire or throws.span or throws.bridge then
        -- The game can remove the tool before the hand heartbeat. The
        -- independent lamps would otherwise stay at their last positions.
        destroy_held_visual()
        heldDirty,heldRetryAt=true,now+.15
    end
end

---------------------------------------------------------------- held item: what the LOCAL player carries
-- Sent as  H <S|K> <meshPath> <scale xyz> <attachComponent> <socket> <relative loc xyz> <relative rot pyr>
-- (S = static mesh, K = skeletal mesh) or  H -  when the hands are empty.
-- v0.7.2: while the hands are empty the only native work is two cheap property reads.
-- The heavier lookups (find the held actor, its mesh component, the mesh path) run once per pickup, not every
-- tick, and every one of them is wrapped in a crash breadcrumb (see the top of the held-item section).
local ACTOR_REF = "ActorRef_30_1628099C45F5C07BEFA560915FF694C4"   -- local-only actor field of the decoration save-info
local lastHeldKey, lastHeldAt = "", 0
local SMC, SKC = nil, nil
local lastIdent, lastDetectAt = nil, 0
local heldDesc = nil             -- what we last worked out the player is holding (nil = empty hands)
local heldNeedsDescribe = false
local heldTries, heldDescribeAt = 0, 0
local EMPTY_IDENT = "-|-"

-- UE4SS key callbacks only flag input. The game still performs the cut.
pcall(RegisterKeyBind,Key.X or 0x58,function()
    if connected and throws.tool(heldDesc) then throws.snip=true end
end)

function throws.startCast(now,hit,guid,started)
    if not throws.tool(heldDesc) or (throws.snipped and not started and guid==throws.snipped) then return end
    throws.snipped=nil
    throws.cast={at=now,hit=hit,from=throws.draw,guid=guid}
end

function throws.drawPin(now)
    local cast=throws.cast
    if cast and now-cast.at>3 then throws.cast=nil
    elseif cast and cast.hit and now-cast.at>=.25 and not cast.predicted and
        (not throws.draw or (cast.from and throws.draw.id==cast.from.id)) then
        -- A hit alone is not an attachment. Wait for the pawn to report
        -- a release if its new cable isn't available in the manager yet.
        local held=held_guid()
        if (held and held~=ZERO_GUID and (not cast.from or held~=cast.from.id))
            or (throws.last and throws.last~=ZERO_GUID and throws.last~=cast.guid) then
            local p=cast.hit
            throws.draw={id="lead",X=p.X,Y=p.Y,Z=p.Z}
            cast.predicted=true
        end
    end
    return throws.draw
end

local function find_class(path)
    local ok, c = pcall(StaticFindObject, path)
    if ok and isvalid(c) then return c end
    return nil
end

-- Cheap fingerprint of "what is in the hands right now": equipped item name + held decoration guid.
local function held_identity(pawn)
    local eq, g = "-", "-"
    pcall(function()
        local a = pawn.EquippedItem
        if isvalid(a) then eq = a:GetFName():ToString() end
    end)
    pcall(function() g = guidStr(pawn.CurrentHeldDecoration) end)
    if g == ZERO_GUID then g = "-" end
    local ok,style=pcall(throws.strand.style,pawn,objPath)
    return eq .. "|" .. g .. (ok and style and eq~="-" and ("|"..style) or "")
end

local function find_held_actor(pawn)
    local a = nil
    pcall(function() a = pawn.EquippedItem end)            -- tools / items (scissors, string lights ...)
    if isvalid(a) then return a end

    local g = nil
    pcall(function() g = guidStr(pawn.CurrentHeldDecoration) end)
    if not g or g == ZERO_GUID then return nil end

    local mgr = getMgr()
    if not mgr then return nil end
    local actor = nil
    pcall(function()
        mgr.MasterDecorationList:ForEach(function(k, v)
            if actor then return end
            pcall(function()
                if guidStr(k:get()) == g then actor = v:get()[ACTOR_REF] end
            end)
        end)
    end)
    if isvalid(actor) then return actor end
    return nil
end

-- Returns "S"/"K" and the mesh if the component is a static/skeletal mesh component that has a mesh.
local function mesh_from(c)
    if not isvalid(c) then return nil, nil end
    local cn = class_name(c) or ""
    if cn:find("StaticMeshComponent", 1, true) then
        local m = nil
        pcall(function() m = c.StaticMesh end)
        if isvalid(m) then return "S", m end
    elseif cn:find("SkeletalMeshComponent", 1, true) then
        local m = nil
        pcall(function() m = c:GetSkeletalMeshAsset() end)
        if not isvalid(m) then pcall(function() m = c.SkeletalMeshAsset end) end
        if not isvalid(m) then pcall(function() m = c.SkeletalMesh end) end
        if isvalid(m) then return "K", m end
    end
    return nil, nil
end

local function describe_item(pawn)
    local actor = step("send:find_actor", function() return find_held_actor(pawn) end)
    if not isvalid(actor) then return nil end

    local kind, comp, mesh = nil, nil, nil

    -- A string tool can expose a static leading bulb as its root. Prefer
    -- the skeletal bundle so both pieces and the palette travel together.
    local item=class_name(actor)
    local good,style=pcall(throws.strand.style,pawn,objPath)
    local trim=(good and throws.strand.trim(style)) or throws.strand.trim(item)
    local shaped=(good and strand.special(style)) or ((item or ""):find("Cable") and strand.special(item))
    if shaped and (not good or not strand.special(style)) then style=shaped end
    if shaped and heldDesc and heldDesc.style==style and
        (item or ""):find("BP_Decoration_Cable",1,true) then return heldDesc end
    local previous=heldDesc and throws.strand.trim(heldDesc.style)
    if previous and (not trim or previous==trim) and (item or ""):find("BP_Decoration_Cable",1,true) then
        -- The manager owns the anchor, not the tool. Its root is often
        -- only the small tip. A new anchor must not replace the spool.
        return heldDesc
    end
    if trim or shaped or item=="BP_Item_Cable_StringLight_C" or item=="BP_Item_Cable_StringLightNeon_C"
        or item=="BP_Item_Cable_StringLight_Lantern_C" then
        SKC=SKC or find_class("/Script/Engine.SkeletalMeshComponent")
        if SKC then
            comp=step("send:bundle",function() return actor:GetComponentByClass(SKC) end)
            kind,mesh=step("send:bundle_mesh",function() return mesh_from(comp) end)
        end
    end
    if shaped then
        -- The leading bulb can be the root even when the actual spool is
        -- static. A dedicated roll takes priority over a generic helper.
        local function choose(c)
            if c.bVisible==false or c.bHiddenInGame==true then return end
            local k,m=mesh_from(c)
            if not k then return end
            local path=objPath(m)
            if appearance.roll(path) and (strand.special(path)==shaped or not kind) then
                kind,mesh,comp=k,m,c
            end
        end
        appearance.components(actor,"Static",choose)
        appearance.components(actor,"Skeletal",choose)
    elseif trim then
        -- A static foil roll and a skeletal helper can coexist on the
        -- same item. Prefer a visible roll that actually names this trim.
        local best=0
        local function choose(c)
            if c.bVisible==false or c.bHiddenInGame==true then return end
            local k,m=mesh_from(c)
            if not k then return end
            local name=objPath(m)
            if throws.strand.trim(name)~=trim then return end
            local s=name:lower()
            if s:find("tip") or s:find("endpoint") or s:find("anchor") then return end
            local score=(k=="K" and 2 or 1)+(s:find("held") and 4 or 0)
            if score>best then kind,mesh,comp,best=k,m,c,score end
        end
        appearance.components(actor,"Skeletal",choose)
        appearance.components(actor,"Static",choose)
    end
    -- 1) the root component is the cheapest and safest place to look
    local root = step("send:root", function() return actor:K2_GetRootComponent() end)
    if not kind and isvalid(root) then
        kind, mesh = step("send:root_mesh", function() return mesh_from(root) end)
        if kind then comp = root end
    end
    -- 2) otherwise ask the actor for a mesh component by class (only with a class we know is valid)
    if not kind then
        SMC = SMC or find_class("/Script/Engine.StaticMeshComponent")
        if SMC then
            comp = step("send:smc", function() return actor:GetComponentByClass(SMC) end)
            if isvalid(comp) then kind, mesh = step("send:smc_mesh", function() return mesh_from(comp) end) end
        end
    end
    if not kind then
        SKC = SKC or find_class("/Script/Engine.SkeletalMeshComponent")
        if SKC then
            comp = step("send:skc", function() return actor:GetComponentByClass(SKC) end)
            if isvalid(comp) then kind, mesh = step("send:skc_mesh", function() return mesh_from(comp) end) end
        end
    end
    if not kind or not isvalid(mesh) then return nil end

    local path = step("send:path", function() return objPath(mesh) end)
    if not path or path == "-" or path:find("/Transient", 1, true) then return nil end   -- runtime-made meshes can't be found by the peer
    if trim and (path==strand.bulb or path:lower():find("endpoint",1,true) or
        comp.bVisible==false or comp.bHiddenInGame==true) then
        if previous==trim then return heldDesc end
        return nil
    end

    local d = { kind = kind, mesh = path, sx = 1, sy = 1, sz = 1,
                attach = "ObjectRight", socket = "None", lx = 0, ly = 0, lz = 0, rp = 0, ry = 0, rr = 0 }
    -- The attach-parent / socket / relative-transform lookups stay removed (the v0.7.1 crash report pointed at them),
    -- so the other side always uses the puppet's ObjectRight.
    -- which hand? the nearer of the two hand points (components ObjectLeft / ObjectRight) to the held actor.
    local hand = step("send:hand", function()
        local ap = actor:K2_GetActorLocation()
        local best, bd = nil, 250 * 250                      -- further than 2.5 m from both hands: leave the default
        for _, name in ipairs({ "ObjectLeft", "ObjectRight" }) do
            local c = pawn[name]
            if isvalid(c) then
                local hp = c:K2_GetComponentLocation()
                local dx, dy, dz = ap.X - hp.X, ap.Y - hp.Y, ap.Z - hp.Z
                local d2 = dx * dx + dy * dy + dz * dz
                if d2 < bd then best, bd = name, d2 end
            end
        end
        return best
    end)
    if hand then d.attach = hand end

    local sx, sy, sz = step("send:scale", function()
        local sc = comp:K2_GetComponentScale()
        return sc.X, sc.Y, sc.Z
    end)
    if sx then d.sx, d.sy, d.sz = sx, sy, sz end
    -- Between cable segments EquippedItem can be empty and the manager
    -- returns only the active decoration's end mesh.
    if (item=="BP_Item_Cable_StringLight_C" or item=="BP_Decoration_Cable_C")
        and path=="/Game/Meshes/Decorations/bigbulb.bigbulb" then
        if heldDesc and heldDesc.mesh==heldLights and not (heldDesc.palette or ""):match("^neon")
            and (not good or not style or heldDesc.style==style) then
            return heldDesc
        end
        d.kind,d.mesh,d.sx,d.sy,d.sz="K",heldLights,1,1,1
    end
    if not shaped and not trim and (item or ""):find("StringLight",1,true) and
        not (item:find("Neon",1,true) or item:find("Lantern",1,true)) then
        shaped=strand.special(path)
        if shaped then style=shaped end
    end
    if good then d.style=style end
    d.style=d.style or trim or shaped or throws.strand.trim(path)
    if shaped then
        d.detail=strand.observe(d.style,actor,pawn.CurrentDecorationASS,appearance)
        if d.kind=="S" and not appearance.roll(path) and
            (strand.special(path) or path==strand.bulb or (d.detail and d.detail:match("^[^|]+")==path)) then
            d.kind,d.mesh="K",heldLights
        end
        CFG.modelNote("light",d.style,d.detail and d.detail:match("^[^|]+") or "-",short(d.mesh))
    elseif trim=="Tinsel" then
        local ok,foil=pcall(appearance.foil,actor)
        d.detail=ok and foil or (previous==trim and heldDesc.detail or nil)
    end
    local label=(tostring(item)..path):lower()
    pcall(function() label=label..objPath(pawn.CurrentDecorationASS):lower() end)
    local family=appearance.variant(label)
    if family and not shaped and not trim and not throws.tool(d) then
        d.style=family
        local box,modelKind=appearance.variantMesh(actor,kind=="S" and comp or nil,family)
        if isvalid(box) and box~=comp then
            local model=appearance.model(box,modelKind)
            local sc=box:K2_GetComponentScale()
            if appearance.pathOK(model) and prop_scale(sc.X,sc.Y,sc.Z) then
                comp,path=box,model
                d.kind,d.mesh,d.sx,d.sy,d.sz=modelKind=="SK" and "K" or "S",model,sc.X,sc.Y,sc.Z
            end
        end
    elseif label:gsub("[^%w]",""):find("candycane",1,true) then d.style="CandyCane" end
    if throws.strand.trim(d.style) or (shaped and path==d.mesh) or not throws.tool(d) then
        local ok,look=pcall(appearance.capture,comp,path)
        if ok then d.look=look end
        if trim and previous==trim and heldDesc.mesh==path and heldDesc.kind==d.kind then
            if not d.look or d.look==path then d.look=heldDesc.look or d.look end
            if math.min(d.sx,d.sy,d.sz)<.15 then d.sx,d.sy,d.sz=heldDesc.sx,heldDesc.sy,heldDesc.sz end
        end
    end
    if item=="BP_Item_Cable_StringLight_Lantern_C" then
        d.kind,d.mesh="K",throws.strand.lantern
    elseif item=="BP_Item_Cable_StringLightNeon_C" then
        d.kind,d.mesh="K",heldLights
    end
    if throws.tool(d) then
        d.attach="ObjectLeft"
        throws.strand.scale(d)
    end
    if (d.mesh==heldLights or shaped) and not throws.strand.trim(d.style) then
        if item=="BP_Item_Cable_StringLightNeon_C" or d.style=="Neon" then
            d.palette=step("send:neon",function() return neon_layout(comp) end) or "neon"
        else
            d.attach="ObjectLeft"
            d.palette = step("send:bulbs", function() return read_palette(comp) end)
            if not d.palette then
                d.palette=step("send:tool_colors",function() return throws.strand.colors(actor) end)
            end
        end
    end
    return d
end

local function describe_held(pawn)
    -- Keep crash breadcrumbs around the native item read as a unit,
    -- rather than opening and truncating a file for every field.
    trace_begin("send:describe")
    local tracing=CFG.held_trace
    CFG.held_trace=false
    local ok,d=pcall(describe_item,pawn)
    CFG.held_trace=tracing
    trace_end()
    if ok then return d end
end

local function send_held(pawn)
    if not (CFG.sync_held_item and CFG.held_send) then return end
    local now = os.clock()
    if now - connectedAt < 4 then return end                 -- let the connection and the snapshot settle first
    if throws.snip then throws.cutDraw() end

    -- Inspect the item identity independently of position heartbeats.
    if now - lastDetectAt >= 0.09 then
        lastDetectAt = now
        local ok,ident=pcall(held_identity,pawn)
        if not ok then return end
        if heldDesc and (strand.trim(heldDesc.style) or strand.special(heldDesc.style)) and ident:sub(1,2)=="-|" then
            -- Keep emitting the latest hand anchor across the brief swap
            -- from EquippedItem to CurrentHeldDecoration. A real switch,
            -- cut or empty inventory must still clear the old tether.
            local good,style=pcall(strand.style,pawn,objPath)
            if not throws.snipped and (throws.draw or (throws.cast and now-throws.cast.at<1))
                and good and style==heldDesc.style then
                ident=lastIdent or ident
                throws.refreshAt=now+.2
            end
        end
        if ident==EMPTY_IDENT and throws.tool(heldDesc) then
            throws.emptyAt=throws.emptyAt or now
            if now-throws.emptyAt<.38 then return end
        else throws.emptyAt=nil end
        if ident ~= lastIdent then
            lastIdent = ident
            heldTries, heldDescribeAt = 0, now
            if ident == EMPTY_IDENT then
                heldDesc, heldNeedsDescribe = nil, false
            else
                heldNeedsDescribe = true
            end
        end
        -- 2) something new in the hands: work out what it is. The decoration may not be registered the very
        --    moment it is picked up, so retry a few times before giving up.
        if not heldNeedsDescribe and heldDesc and now>=(throws.refreshAt or 0) then
            -- Material instances can change without a new EquippedItem.
            local d=describe_held(pawn)
            if d and (not throws.tool(heldDesc) or throws.tool(d)) and
                (d.palette or not heldDesc.palette or d.mesh~=heldDesc.mesh) then heldDesc=d end
            throws.refreshAt=now+(throws.tool(heldDesc) and .85 or 1.5)
        end
        if heldNeedsDescribe and now>=heldDescribeAt then
            local d = describe_held(pawn)
            if d then
                heldDesc, heldNeedsDescribe = d, false
                throws.refreshAt=now+.22
            else
                heldTries = heldTries + 1
                -- Keep the original retry window for slowly registered meshes.
                heldDescribeAt = now + (heldTries==1 and 0.09 or 0.25)
                if heldTries >= 8 then heldDesc, heldNeedsDescribe = nil, false end
            end
        end
    end

    local d = heldDesc
    if not heldNeedsDescribe and not throws.tool(d) then
        throws.draw,throws.cast,throws.snipped=nil,nil,nil
    end
    local key, line
    if d then
        line = string.format("H\t%s\t%s\t%.3f\t%.3f\t%.3f\t%s\t%s\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f",
            d.kind, d.mesh, d.sx, d.sy, d.sz, d.attach, d.socket, d.lx, d.ly, d.lz, d.rp, d.ry, d.rr)
        -- The pin is transient H state, never a persistent EDIT2. Older
        -- clients ignore the tail. Movement comes from the puppet hand.
        local pin=throws.tool(d) and throws.drawPin(now)
        local cut=throws.tool(d) and throws.snipped
        if d.palette or d.style or pin or cut then line=line.."\t"..(d.palette or "") end
        if d.style or pin or cut then line=line.."\t"..(d.style or "") end
        if pin then
            line=line..string.format("\t%s\t%.2f\t%.2f\t%.2f",pin.id,pin.X,pin.Y,pin.Z)
        elseif cut then
            line=line.."\tcut"
        end
        local detail=d.detail
        if strand.special(d.style) then detail=strand.model(d.style) or detail end
        if d.style=="Tinsel" and pin and propWatch.anchor and propWatch.anchor.id==pin.id then
            detail=propWatch.anchor.foil or detail
        end
        if d.look or detail then
            local cols=split_tab(line)
            -- cols includes the H prefix. Leave room for cut/pin fields.
            for i=#cols+1,20 do cols[i]="" end
            cols[21],cols[22]=d.look or "",detail
            line=table.concat(cols,"\t")
        end
        key=line
    else
        key, line = "-", "H\t-"
    end
    if heldNeedsDescribe then return end                      -- still working it out: don't flash "empty" at the peer
    if key ~= lastHeldKey or now - lastHeldAt > (throws.draw and .65 or 5) then
        if key ~= lastHeldKey then vlog("-> H %s", key) end
        lastHeldKey, lastHeldAt = key, now
        send(line)
    end
end

-- F9: print what the game says you are holding, and what the puppet has to attach it to
local wantHeldDump = false
local function dump_held()
    local pawn = getPawn()
    if not pawn then return log("F9: no player pawn yet") end
    local eq = nil
    pcall(function() eq = pawn.EquippedItem end)
    log("F9: EquippedItem = %s", isvalid(eq) and objPath(eq) or "none")
    local g = "?"
    pcall(function() g = guidStr(pawn.CurrentHeldDecoration) end)
    log("F9: CurrentHeldDecoration = %s", g)
    local d = describe_held(pawn)
    if d then
        log("F9: would send kind=%s mesh=%s attach=%s socket=%s scale=%.2f,%.2f,%.2f", d.kind, d.mesh, d.attach, d.socket, d.sx, d.sy, d.sz)
    else
        log("F9: no mesh found for the held thing (hands empty, or it has no static/skeletal mesh)")
    end
    if isvalid(puppet) then
        pcall(function() log("F9: puppet ObjectRight=%s ObjectLeft=%s", tostring(isvalid(puppet.ObjectRight)), tostring(isvalid(puppet.ObjectLeft))) end)
        pcall(function()
            local names = {}
            puppet.Mesh:GetAllSocketNames():ForEach(function(_, v)
                if #names < 40 then names[#names + 1] = v:get():ToString() end
            end)
            log("F9: puppet mesh sockets: %s", table.concat(names, ", "))
        end)
        pcall(function()
            local mesh = puppet.Mesh
            local n = mesh:GetNumBones()
            local names = {}
            for i = 0, n - 1 do
                local nm = mesh:GetBoneName(i):ToString()
                local l = nm:lower()
                if l:find("hand", 1, true) or l:find("arm", 1, true) or l:find("wrist", 1, true) then names[#names + 1] = nm end
            end
            log("F9: puppet bones (hand/arm): %s", table.concat(names, ", "))
        end)
    else
        log("F9: no puppet yet")
    end
end
if CFG.lab then RegisterKeyBind(Key.F9, function() wantHeldDump = true end) end
local wantResync = false
RegisterKeyBind(Key.F6, function() wantResync = true end)     -- F6: send every decoration to the other player again

local pose = {}
local function send_position(now)
    if not connected then return end
    local pawn = getPawn()
    if not pawn or class_name(pawn)~="BP_HolidayCharacter_C" then return end
    pcall(function()
        local l, r = pawn:K2_GetActorLocation(), pawn:K2_GetActorRotation()
        local extra = ""
        if CFG.sync_animation then
            local vx, vy, vz = 0, 0, 0
            pcall(function() local v = pawn:GetVelocity(); vx, vy, vz = v.X, v.Y, v.Z end)
            local air=math.abs(vz)>60
            pcall(function() air=pawn.CharacterMovement:IsFalling() or math.abs(vz)>150 end)
            pose.air=air
            extra = string.format("\t%.0f\t%.0f\t%.0f\t%d", vx, vy, vz,air and 1 or 0)
        end
        local line=string.format("P\t%.1f\t%.1f\t%.1f\t%.1f%s", l.X, l.Y, l.Z, r.Yaw, extra)
        -- Idle players used to fill the relay with duplicate positions.
        if line~=pose.line or now>=pose.heartbeat then
            send(line)
            pose.line,pose.heartbeat=line,now+0.35
        end
    end)
end

---------------------------------------------------------------- inbound
local progress = require("progress")({
    guid=guidStr, parse=parseGuid, valid=isvalid, path=objPath, asset=findObj, send=send, log=log
})

-- Optional isolation test. Leave the network and decoration paths unchanged.
local pauseProgress = io.open(BASE .. "pause_progress.txt", "r")
if pauseProgress then pauseProgress:close(); log("progress paused for this session") end

-- Changing outfits can invalidate an attachment without changing the
-- equipped item ID. Defer rebuilding until the character mesh settles.
local function refreshWardrobeHands(closed)
    if closed then
        -- Read the equipped actor again, even if the same lights returned.
        lastIdent, lastHeldKey = nil, ""
        lastDetectAt = -1
    end
    if heldWanted and CFG.sync_held_item and CFG.held_show then
        heldDirty = true
        heldRetryAt = math.max(heldRetryAt, os.clock() + 0.25)
    end
end

appearance=require("appearance")({valid=isvalid,asset=findObj,class=class_name,path=objPath})
throws.props=require("prop_flight")({world=UEHelpers.GetWorld,safe=safeProxy,valid=isvalid,
    point=throws.strand.point,look=appearance,scale=prop_scale})
function throws.propLaunch(f,now)
    if CFG.sync_animation and CFG.held_show then
        local released=throws.releasedProp
        local family=appearance.variant(f[18]) or appearance.variant(f[2])
        local cane=(f[18] or ""):lower():gsub("[^%w]",""):find("candycane",1,true)
        if released and (now>heldRetryAt or released.style~=(cane and "CandyCane" or family)) then
            released=nil
        end
        local duration=throws.props.begin(f,now,puppet,heldWanted or released,heldVisual)
        if duration and released then heldRetryAt,throws.releasedProp=0,nil end
        return duration
    end
end
local coats = require("coats")({
    look=appearance,
    valid=isvalid, safe=safeProxy, asset=findObj, path=objPath, send=send, log=log,
    refreshHands=refreshWardrobeHands
})
town = require("town")({
    send=send,log=log,split=split_tab,remove=apply_destroy,
    saved=function(g) return joinExisting[g] end,
    cancel=function(g)
        if cache[g] then return apply_destroy(g) end
        if pending[g] then forgetDecoration(g) end
        return true
    end,
    place=function(f,live,parentOnMap) queue_upsert(f,false,live,parentOnMap) end,
    -- Same pins, new points. Keep the actor, its children and any current
    -- landing animation. An echoed local edit must never take ownership.
    refine=function(row)
        local f=split_tab(row)
        local g=f[1]
        if not CFG.send_particles or is_neon(f) or not f[2]:find("Cable",1,true) or
            f[21]=="approx" or not anchored(f[20],f) then return end
        local queued=pending[g]
        local previous=queued and queued.f or cache[g]
        if not previous or not (queued or previous.received) or previous[20]==f[20] or
            not anchored(f[20],previous) or not similar(table.concat(previous,"\t",1,19),table.concat(f,"\t",1,19)) then return end
        local clean=stable_curve(f[20],f)
        if not clean then return end
        previous[20],previous[21],previous[22]=clean,f[21],f[22]
        if queued then return end
        local p=checks[g]
        if not p or p.f~=previous then p={f=previous}; checks[g]=p end
        p.writes,p.meshStatus,p.due,p.refined,p.landingCurve=nil,nil,os.clock(),true,nil
    end,
    same=function(a,b)
        local x,y=split_tab(a),split_tab(b)
        return similar(table.concat(x,"\t",1,19),table.concat(y,"\t",1,19))
            and (not CFG.isProp(x[2],x[18]) or (x[21]==y[21] and x[22]==y[22]))
    end
})
local travel = { map = "-", peer = "-" }
campaign = require("campaign")({send=send,log=log,valid=isvalid,
    notify=function(msg) if travel.notify then travel.notify(msg) end end,
    rewardSeen=function() return travel.rewards.observed end,
    rememberCheer=function(done) if travel.rememberCheer then travel.rememberCheer(done) end end})
travel.rewards=require("rewards")({send=send,log=log,valid=isvalid,asset=findObj,world=UEHelpers.GetWorld,
    guid=guidStr,collected=progress.collected,
    guest=function()
        if pauseProgress then return false end
        if travel.joining and travel.joining() then return true end
        return connected and travel.role=="join" and (travel.peer=="-" or travel.map=="-" or travel.peer==travel.map)
    end})
function travel.character(p)
    return isvalid(p) and class_name(p)=="BP_HolidayCharacter_C"
end
travel.dialogue=require("dialogue")({valid=isvalid,send=send,log=log,asset=findObj,defer=ExecuteInGameThread,
    busy=function(now)
        return not connected or not travel.ready or travel.map~=travel.peer or travel.scenes.busy(now)
            or not target or now-target.t>1
    end,
    canTalkToChuck=function(now,pawn)
        return connected and travel.role=="host" and travel.map=="TutHome" and
            travel.peer==travel.map and travel.scenes.canTalkToChuck(now,pawn)
    end,
    notify=function(msg) if travel.notify then travel.notify(msg) end end,
    actors=function()
        local pc=UEHelpers.GetPlayerController()
        local p=isvalid(pc) and pc:K2_GetPawn()
        if travel.character(p) then return p,safeProxy(puppet) and puppet or nil end
    end})
travel.scenes=require("scenes")({asset=findObj,world=UEHelpers.GetWorld,controller=UEHelpers.GetPlayerController,
    defer=ExecuteInGameThread,character=travel.character,
    valid=isvalid,send=send,log=log,endingAudio=travel.dialogue.ending,
    notify=function(msg) if travel.notify then travel.notify(msg) end end})
if CFG.lab then
    local function grant()
        if connected and travel.ready and town.ready() and not pauseProgress then
            travel.grants=(travel.grants or 0)+1
        end
    end
    for _,key in ipairs({0xBB,0x6B}) do -- UK +/= key and keypad +
        pcall(RegisterKeyBind,key,{ModifierKey.CONTROL},grant)
    end
end
function travel.reset()
    pose={}
    CFG.models=nil
    strand.resetModels()
    travel.grants=0
    town.leave()
    travel.rewards.reset()
    campaign.travel()
    travel.scenes.reset()
    travel.retry = 0
    coats.travel()
    travel.dialogue.reset()
    joinExisting = {}
    progress.reset()
    remove_puppet()
    reset_throws()
    heldWanted, heldKey, lastHeldKey, lastIdent = nil, "-", "", nil
    heldDesc,heldNeedsDescribe,heldTries,heldDescribeAt=nil,false,0,0
    dirty, refreshing, deferredHeld, checks, pending, adjQueue = {}, {}, nil, {}, {}, {}
    lastLine, lastTouched, lastCore, cache, suppress, gone, postPlan = {}, nil, {}, {}, {}, {}, {}
    propWatch = { due=0, untilTime=0, staged={}, cables={} }
    connectedAt = os.clock()
    travel.ready = false
end

function travel.tick()
    local w = UEHelpers.GetWorld()
    local pawn = getPawn()
    if isvalid(puppet) and isvalid(pawn) and puppet:GetAddress()==pawn:GetAddress() then
        -- A possessed proxy is no longer ours to teleport or destroy.
        puppet,target,connectedAt=nil,nil,math.huge
        destroy_held_visual()
        if pawn:IsPlayerControlled() then
            local movement=pawn.CharacterMovement
            if anim.collision then pawn:SetActorEnableCollision(true) end
            if anim.tick and isvalid(movement) then
                movement:SetComponentTickEnabled(true)
                if movement.MovementMode==0 and (anim.mode==1 or anim.mode==3) then
                    movement:SetMovementMode(anim.mode,0)
                end
            end
        end
    end
    local key = pawn and isvalid(w) and (travel.role and campaign.location() or w:GetFullName()) or "-"
    if key ~= travel.map then
        if connected and travel.role and travel.map~="-" and key=="-" then
            travel.displayMode=throws.display.capture()
        end
        -- Old world objects can already be tearing down.
        if travel.map ~= "-" and key ~= "-" then
            puppet, heldVisual, gripBulb, throws.wire = nil, nil, nil, nil
            throws.bridge,throws.span,throws.handBulb,throws.anchor=nil,nil,nil,nil
        end
        travel.reset()
        travel.map = key
        travel.worldSince=os.clock()
        log("local world %s", key)
        send("WORLD\t" .. key)
    end
    if puppet and not safeProxy(puppet) then
        log("proxy lost or player-controlled; releasing reference")
        puppet, target, connectedAt = nil, nil, isvalid(puppet) and math.huge or os.clock()
        destroy_held_visual()
    end
    if connected and not travel.opening and key ~= "-" and not travel.ready and (town.ready() or (not travel.role and key == travel.peer))
        and os.clock() - connectedAt >= CFG.puppet_delay and os.clock() >= (travel.retry or 0) then
        travel.retry = os.clock()+1
        travel.ready = snapshot(true,travel.role and key or nil)
        if travel.ready and travel.displayMode then
            throws.display.restore(travel.displayMode)
            travel.displayMode=nil
        end
    end
end

local function handle(line)
    if line:sub(1,2)=="P\t" then
        if not connected or travel.map=="-" or travel.map~=travel.peer then return end
        local x,y,z,yaw,rest=line:match("^P\t(%-?[%d%.]+)\t(%-?[%d%.]+)\t(%-?[%d%.]+)\t(%-?[%d%.]+)(.*)$")
        x,y,z,yaw=tonumber(x),tonumber(y),tonumber(z),tonumber(yaw)
        if not (x and y and z and yaw) or math.max(math.abs(x),math.abs(y),math.abs(z),math.abs(yaw))>=1e8 then return end
        target={x=x,y=y,z=z,yaw=yaw,t=os.clock()}
        local vx,vy,vz=rest:match("^\t(%-?[%d%.]+)\t(%-?[%d%.]+)\t(%-?[%d%.]+)")
        vx,vy,vz=tonumber(vx),tonumber(vy),tonumber(vz)
        if vx and vy and vz and math.max(math.abs(vx),math.abs(vy),math.abs(vz))<1e5 then
            target.vx,target.vy,target.vz=vx,vy,vz
            local air=rest:match("^\t[^\t]+\t[^\t]+\t[^\t]+\t([01])$")
            if air then target.air=air=="1" end
        end
        return
    end
    local f = {}
    for part in (line .. "\t"):gmatch("(.-)\t") do f[#f + 1] = part end
    local kind = table.remove(f, 1)
    if kind == "WORLD" then
        if f[1] ~= travel.peer then
            if travel.role then
                remove_puppet()
                target = nil
                reset_throws()
                if not town.host() then travel.rewards.reset() end
                campaign.peerTravel(town.host())
                if not travel.scenes.peerTravel(travel.map,f[1],town.host(),os.clock()) then
                    travel.scenes.reset()
                end
                progress.reset()
                coats.travel()
                travel.dialogue.reset()
                heldWanted,heldKey,lastHeldKey,lastIdent = nil,"-","",nil
            else travel.reset() end
            pose={}
            travel.peer = f[1] or "-"
            log("peer world %s", travel.peer)
        end
        return
    end
    if connected and travel.role then
        if kind=="OWN" then
            if town.ready() and not pauseProgress then progress.receive(f[1],f[2]) end
            return
        end
        if kind=="CAMP2" then
            if f[1]=="sandbox" or f[1]=="summon" or f[1]=="ping" then
                if town.ready() and travel.controls then
                    travel.controls.receive(f,os.clock(),travel.map,travel.peer)
                end
                return
            end
            if f[1]=="burst" then
                if town.ready() and not pauseProgress then
                    travel.rewards.receive(f,town.host(),travel.map,travel.peer,os.clock())
                end
                return
            end
            if town.ready() and (f[1]=="voice" or f[1]=="hello") then
                travel.dialogue.receive(f,travel.map,travel.peer,os.clock())
                return
            end
            if town.ready() then travel.scenes.receive(f,town.host(),travel.map,travel.peer,os.clock()) end
            if town.ready() and not pauseProgress then campaign.receive(f,town.host(),travel.map,travel.peer) end
            return
        end
        if kind=="U" or kind=="D" or kind=="INIT" then return end
        if (CFG.enable_decorations or kind=="TOWN2") and town.receive(line) then return end
    end
    if kind ~= "HELLO" and kind ~= "BYE" and (travel.map == "-" or travel.map ~= travel.peer) then return end
    if not connected and kind~="HELLO" and kind~="BYE" then return end
    if kind == "COAT" then coats.receive(f); return end
    if kind == "OWN" then
        if not pauseProgress then progress.receive(f[1],f[2]) end
        return
    end
    if kind == "U" or kind == "INIT" then
        if CFG.enable_decorations then queue_upsert(f, kind == "INIT") end
    elseif kind == "D" then if CFG.enable_decorations then apply_destroy(f[1]) end
    elseif kind == "ACK" and f[1] and f[2] then vlog("peer placement %s: %s", f[1], f[2])
    elseif kind == "T" then receive_throw(f)
    elseif kind == "HELLO" then
        CFG.outgoing={batching=CFG.outgoing.batching}
        reset_throws()
        coats.reset()
        connected = true; connectedAt = os.clock(); lastHeldKey = ""; lastIdent = nil; log("peer connected")
        travel.role = (f[1]=="host" or f[1]=="join") and f[1] or nil
        town.start(travel.role)
        campaign.reset()
        travel.peer = "-"
        if travel.role then travel.map = "-" end
        travel.reset()
        send("WORLD\t" .. travel.map)
    elseif kind == "BYE" then
        CFG.outgoing={}
        travel.displayMode=nil
        travel.dialogue.reset()
        coats.reset()
        travel.scenes.reset()
        town.start(nil)
        travel.rewards.reset()
        campaign.reset()
        travel.role=nil
        reset_throws()
        propWatch = { due=0, untilTime=0, staged={}, cables={} }
        verify_placements(true)
        checks, pending, adjQueue = {}, {}, {}
        travel.ready = false; travel.peer = "-"
        connected = false; heldWanted = nil; heldKey = "-"; remove_puppet(); log("peer disconnected")
    elseif kind == "H" then if CFG.sync_held_item and CFG.held_show then set_held_wanted(f) end
    end
end

local function read_inbox()
    local fh = io.open(CFG.in_file, "rb")
    if not fh then return end
    local size = fh:seek("end")
    -- A new bridge may already have written more than the old file size.
    fh:seek("set",0)
    local header=fh:read("*l")
    if header and header:match("^HELLO\t%w+\t%x+$") and header~=travel.header then
        travel.header,inOffset,queue=header,0,{}
    elseif header=="BYE" and connected then
        travel.header,inOffset,queue=nil,size,{"BYE"}
        fh:close()
        return
    elseif size < inOffset then inOffset = 0 end
    if size == inOffset or #queue>256 then fh:close(); return end
    fh:seek("set", inOffset)
    -- Bound each read after a loading hitch. Leave incomplete rows on disk
    -- until their newline arrives, including at the end of a full chunk.
    local data = fh:read(131072)
    fh:close()
    if not data then return end
    local last=data:reverse():find("\n",1,true)
    if not last then return end
    local cut=#data-last+1
    inOffset = inOffset + cut
    for line in data:sub(1, cut):gmatch("([^\n]*)\n") do
        line = line:gsub("\r$", "")
        -- A WORLD and its first pose can arrive together. Keep the wire
        -- order across map/session boundaries, coalescing only adjacent poses.
        if line:sub(1,2)=="P\t" and #queue>0 and queue[#queue]:sub(1,2)=="P\t" then
            queue[#queue]=line
        elseif line ~= "" then
            queue[#queue + 1] = line
        end
    end
end

---------------------------------------------------------------- main loop
do  -- start reading from the end of any stale inbox
    local fh = io.open(CFG.in_file, "rb")
    if fh then travel.header=fh:read("*l"); inOffset = fh:seek("end"); fh:close() end
end

local wantClone, wantVariant = false, false

local function do_clone()
    local g = lastTouched
    local line = g and lastLine[g]
    if not line then return log("clone: place or edit a decoration first") end
    local f = split_tab(line:sub(3))                       -- drop the leading "U\t"
    if #f < 19 then return log("clone: unexpected message format") end
    cloneCount = cloneCount + 1
    local ng = parseGuid(f[1])
    local a = (ng.A + 100000 + cloneCount) % 4294967296
    if a > 2147483647 then a = a - 4294967296 end
    ng.A = a
    f[1] = guidStr(ng)
    local dx = CFG.clone_offset
    f[7]  = num((tonumber(f[7]) or 0) + dx)                -- translation X
    f[13] = num((tonumber(f[13]) or 0) + dx)               -- end location X
    f[17] = ZERO_GUID                                      -- the clone has no parent
    if f[20] and f[20] ~= "-" then
        f[20] = f[20]:gsub("(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)",
            function(x, y, z) return string.format("%.1f,%s,%s", (tonumber(x) or 0) + dx, y, z) end)
    end
    postPlan[f[1]] = variant
    lastCore[f[1]] = nil
    log("clone #%d of %s using variant %d: %s", cloneCount, g, variant, VARIANTS[variant].name)
    apply_upsert(f)
end

-- Several keys for each action in case one is taken by another mod or the game. The callbacks only set
-- a flag; the real work runs on the next game-thread tick.
local function bind(name, ctrl, fn)
    if not CFG.lab then return end
    local ok, err = pcall(function()
        local key = Key[name]
        if not key then error("unknown key") end
        if ctrl then RegisterKeyBind(key, { ModifierKey.CONTROL }, fn) else RegisterKeyBind(key, fn) end
    end)
    if not ok then log("could not bind %s%s: %s", ctrl and "Ctrl+" or "", name, tostring(err)) end
end
local function want_clone() wantClone = true end
local function want_variant() wantVariant = true end
bind("F1", false, want_clone);  bind("F1", true, want_clone);  bind("NUM_ONE", false, want_clone);  bind("F3", false, want_clone)
bind("F2", false, want_variant); bind("F2", true, want_variant); bind("NUM_TWO", false, want_variant); bind("F4", false, want_variant)

-- Key-free alternative: create an empty file named clone.txt (or variant.txt) in Mods\LUTTNet\ and the mod
-- picks it up within a second and deletes it.
local function take_file(name)
    local fh = io.open(BASE .. name, "r")
    if not fh then return false end
    fh:close()
    os.remove(BASE .. name)
    return true
end

local wantDump = false
local function dump_functions()
    local C = "/Game/Blueprints/Cables/BP_Decoration_Cable.BP_Decoration_Cable_C:"
    local D = "/Game/Blueprints/Decorations/BP_Decoration.BP_Decoration_C:"
    local targets = {
        "/Script/CableComponent.CableComponent:GetCableParticleLocations",
        "/Script/CableComponent.CableComponent:SetCableParticleLocations",
        C .. "UpdateMeshTransforms", C .. "GetUpdatedLightInstancePositions", C .. "GetLightInstanceTransforms",
        "/Script/CableComponent.CableComponent", C:sub(1, -2),
        C .. "ApplySaveInfo", C .. "AttachToWorldHit", C .. "AttachtoEndSphere", C .. "SetAttachmentFinalized",
        C .. "SetCableAsleep", C .. "ForceSetAsleep", C .. "LoadBehavior", C .. "ChildAttached", C .. "SetUpFromDecorationInfo",
        C .. "ApplyDecorationSaveInfo", C .. "UpdateDecorationInfoInManager",
        D .. "AttachDecToWorldHit", D .. "SetAttachmentFinalized", D .. "LoadBehavior", D .. "SetUpFromDecorationInfo",
        D .. "ApplyDecorationSaveInfo", D .. "OverrideSaveInfo", D .. "GetSaveInfo", D .. "ForceHit", D .. "ApplyUserAdjustment",
        MGR .. ":CreateDecorationFromSaveInfo", MGR .. ":SpawnAndRegisterDecorationV2",
    }
    local out = {}
    local function tname(pr) return pr:GetClass():GetFName():ToString() end
    local function walk(st, indent, depth)
        st:ForEachProperty(function(pr)
            local t = tname(pr)
            local line = indent .. pr:GetFName():ToString() .. " : " .. t
            if t == "StructProperty" then
                local ok, inner = pcall(function() return pr:GetStruct() end)
                if ok and inner then
                    out[#out + 1] = line .. " <" .. inner:GetFName():ToString() .. ">"
                    if depth < 2 then walk(inner, indent .. "    ", depth + 1) end
                    return
                end
            end
            out[#out + 1] = line
        end)
    end
    for _, path in ipairs(targets) do
        out[#out + 1] = "=== " .. path
        local ok, obj = pcall(StaticFindObject, path)
        if ok and obj and obj:IsValid() then
            local ok2, e = pcall(walk, obj, "  ", 0)
            if not ok2 then out[#out + 1] = "  ERROR: " .. tostring(e) end
        else
            out[#out + 1] = "  NOT FOUND"
        end
    end
    local fh = io.open(BASE .. "FunctionDump.txt", "w")
    if fh then fh:write(table.concat(out, "\n")); fh:close() end
    log("F7: wrote FunctionDump.txt (%d lines) to %s", #out, BASE)
end
if CFG.lab then RegisterKeyBind(Key.F7, function() wantDump = true end) end

local tick, lastErr, lastTickAt = 0, "", 0
on_tick = function()
    local now = os.clock()
    if now - lastTickAt < CFG.tick_ms / 1000 then return end
    lastTickAt = now
    -- Never reuse a previous tick's pawn across respawn, travel or shutdown.
    pawnCache,managerThisTick = nil,nil
    tick = tick + 1
    if CFG.lab and tick % 15 == 0 then
        if take_file("clone.txt") then wantClone = true; log("lab: clone.txt found") end
        if take_file("variant.txt") then wantVariant = true; log("lab: variant.txt found") end
    end
    if wantDump then wantDump = false; pcall(dump_functions) end
    if wantVariant then
        wantVariant = false
        variant = variant % #VARIANTS + 1
        log("variant is now %d: %s", variant, VARIANTS[variant].name)
    end
    if wantClone then wantClone = false; pcall(do_clone) end
    if wantHeldDump then wantHeldDump = false; pcall(dump_held) end
    if wantResync then
        wantResync = false
        if travel.role then town.resend() elseif connected then log("F6: resending all decorations"); pcall(snapshot) else log("F6: not connected") end
    end
    CFG.outgoing.batching=true
    local ok, err = pcall(function()
        local checkIntro=(travel.role and travel.map=="TutHome") or (travel.loading and travel.loading())
        local sampled,opening=pcall(travel.scenes.opening,now,checkIntro)
        travel.opening=sampled and opening
        if not sampled and travel.introError~=opening then
            travel.introError=opening
            log("intro timing: %s",tostring(opening))
        end
        -- During the opening the pawn is cinematic. Keep loading, world
        -- detection and the room handshake running without scanning each frame.
        if not travel.opening or now>=(travel.nextIntroPoll or 0) then
            travel.nextIntroPoll=now+0.1
            travel.tick()
            if connected or travel.opening or tick % 3 == 0 then read_inbox() end
        end
        if travel.pollLoading then travel.pollLoading(now) end
        for _ = 1, 20 do
            local line = table.remove(queue, 1)
            if not line then break end
            local ok2, err2 = pcall(handle, line)
            if not ok2 then log("handle error: %s | %s", tostring(err2), line:sub(1, 80)) end
            -- HELLO resets travel.map. Let travel.tick resolve it first.
            if line:sub(1,6)=="HELLO\t" then break end
        end
        -- Poll the room and drain packets throughout the intro. Defer the
        -- initial decoration scan and per-frame avatar work until it ends.
        if not connected or travel.opening then
            if not connected and not travel.opening and travel.soloHost and travel.soloHost() and not pauseProgress then
                local id=campaign.location()
                if id~="-" then campaign.tick(now,id,"-",true,true,true) end
            end
            local guest=travel.role=="join" or (travel.joining and travel.joining())
            pcall(travel.scenes.presentation,now,guest,travel.opening,guest and getPawn() or nil)
            return
        end
        local together=travel.map==travel.peer
        -- A pending decoration rebuild or inventory error must not starve a
        -- cinematic callback or leave the guest waiting for movement input.
        local hideProxy,private,companion=false,false,nil
        if travel.role and town.ready() and (travel.ready or travel.map=="TutHome") then
            local pawn=getPawn()
            local good,why=pcall(travel.dialogue.tick,now,travel.map,town.host(),pawn,puppet,together)
            if not good and travel.dialogueError~=why then
                travel.dialogueError=why
                log("dialogue: %s",tostring(why))
            end
            if together and travel.map=="Suburb01" then
                local ok,value=pcall(travel.dialogue.private,now,travel.map,pawn,campaign.unlocked)
                private=ok and value
                if not ok and travel.noraError~=value then
                    travel.noraError=value
                    log("Nora interaction: %s",tostring(value))
                end
            end
            local success,hide,personal=pcall(travel.scenes.tick,now,travel.map,town.host(),pawn,target,together,private)
            -- Nora owns an interactive HUD transition, not a passive film.
            pcall(travel.scenes.presentation,now,not town.host() and not private,false,pawn,false)
            if success then private=personal end
            if success and together and not hide then
                local ok,offset=pcall(travel.scenes.companion,now,town.host(),pawn,target)
                if ok then companion=offset end
            end
            if success and hide then
                hideProxy=true
                if travel.map=="Suburb01" or travel.map=="Midtown" then
                    -- Keep the native dialogue component alive through Wwise's
                    -- end-of-event callback. Never respawn a Bean in the shot.
                    if safeProxy(puppet) and not puppet.bHidden then
                        anim.conversation=true
                        puppet:SetActorHiddenInGame(true)
                    end
                    if heldVisual or gripBulb or throws.wire then
                        destroy_held_visual()
                        heldDirty=true
                    end
                elseif puppet then remove_puppet() end
            elseif success and anim.conversation and safeProxy(puppet) then
                puppet:SetActorHiddenInGame(false)
                anim.conversation=nil
            elseif not success and travel.sceneError~=hide then
                travel.sceneError=hide
                log("scene sync: %s",tostring(hide))
            end
        end
        if town.ready() and not pauseProgress then
            local settled=travel.ready and not town.busy() and not next(pending) and not next(checks)
            local success,reason=pcall(campaign.tick,now,travel.map,travel.peer,settled,town.host(),travel.ready)
            if not success and reason~=travel.warning then
                travel.warning=reason
                log("campaign sync: %s",tostring(reason))
            end
        end
        if not travel.ready then return end
        if (travel.grants or 0)>0 then
            travel.grants=travel.grants-1
            progress.testCoin()
        end
        if not pauseProgress and (town.ready() or together) then progress.tick(now) end
        if together and town.ready() and not pauseProgress then
            local ok,err=pcall(travel.rewards.tick,now,travel.map,town.host(),campaign.full)
            if not ok and err~=travel.rewardError then travel.rewardError=err;log("coin visuals: %s",tostring(err)) end
        end
        if together and not private then
            if now >= (pose.due or 0) then
                send_position(now)
                pose.due=now+(pose.air and 0.04 or 0.09)
            end
            if CFG.sync_held_item and CFG.held_send and now-lastDetectAt>=0.09 then
                local pawn=getPawn()
                if pawn then
                    local good,why=pcall(send_held,pawn)
                    if not good then log("send_held error: %s",tostring(why)) end
                end
            end
            observe_throw()
        end
        flush_dirty()
        if town.ready() and CFG.enable_decorations then town.step(held_guid()) end
        if hideProxy or not together then throws.advance(os.clock(),true) end
        throws.props.tick(now,hideProxy or not together)
        process_pending(1)
        verify_placements()
        apply_adjustments()
        if hideProxy or not together then return end
        update_puppet(companion)
        if os.clock() - puppetBornAt >= 1 then coats.tick(now,getPawn(),puppet,heldVisual) end
    end)
    managerThisTick=nil
    CFG.outgoing.batching=nil
    CFG.flushOutbox()
    if not ok and tostring(err) ~= lastErr then lastErr = tostring(err); log("tick error: %s", lastErr) end
end

-- Lobby polling is independent of DecorationManager.ReceiveTick. This lets
-- the title and pause menus work even when simulation is stopped.
do
    local ok,reason=pcall(function()
        local rooms=require("rooms")(BASE,log,function()
            if travel.map=="-" or os.clock()-(travel.worldSince or 0)<2 or campaign.location()=="-" then return false end
            local mgr=getMgr()
            return mgr~=nil and mgr.DecorationsFullyLoaded~=false
        end,function() return connected end)
        travel.notify=rooms.notify
        rooms.captureDisplay=function()
            travel.displayMode=throws.display.capture()
        end
        travel.loading=rooms.loadingSave
        travel.joining=function() return rooms.role=="join" and rooms.loadingSave() end
        travel.rememberCheer=rooms.rememberCheer
        function rooms.position()
            if not connected or travel.map=="-" or travel.map~=travel.peer or not target
                or not safeProxy(puppet) or puppet.bHidden then return end
            local pc=UEHelpers.GetPlayerController()
            if not isvalid(pc) then return end
            local lib=StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
            local pos=puppet:K2_GetActorLocation()
            local screen={}
            if not isvalid(lib) then return end
            if lib:ProjectWorldLocationToWidgetPosition(pc,{X=pos.X,Y=pos.Y,Z=pos.Z+95},screen,true)
                and type(screen.X)=="number" and type(screen.Y)=="number"
                and screen.X==screen.X and screen.Y==screen.Y
                and math.abs(screen.X)<100000 and math.abs(screen.Y)<100000 then
                return {X=screen.X,Y=screen.Y}
            end
        end
        -- An unsupported optional control must never disable the room UI.
        local installed,controls=pcall(function()
            return require("sandbox")(rooms,{
                base=BASE,log=log,valid=isvalid,send=send,controller=UEHelpers.GetPlayerController,
                notify=rooms.notify,host=town.host,fill=campaign.fill,
                linked=function() return connected and town.ready() and travel.role==rooms.role end,
                player=function()
                    if travel.opening or pauseProgress or (connected and not travel.ready) then return end
                    local pc=UEHelpers.GetPlayerController()
                    local p=isvalid(pc) and pc:K2_GetPawn()
                    if travel.character(p) and p~=puppet then
                        return campaign.location(),p,p["Cinematic Mode"]==true or travel.scenes.busy(os.clock())
                    end
                end
            })
        end)
        rooms.location=campaign.location
        travel.soloHost=function()
            return rooms.phase=="solo" and rooms.inSession() and rooms.role=="host"
                and rooms.controls and rooms.controls.enabled
        end
        if installed then travel.controls,rooms.controls=controls,controls
        else log("Room controls unavailable: %s",tostring(controls)) end
        travel.pollLoading=require("room_ui")(rooms,log)
    end)
    if not ok then log("Multiplayer menu unavailable: %s",tostring(reason)) end
end

install_hooks()
NotifyOnNewObject(MGR, function() install_hooks() end)
if CFG.lab then RegisterKeyBind(Key.F8, function() install_hooks() end) end
log("loaded v1.6.1")
