-- Test the running packet handlers, prop flight and strand guards without Unreal.
local file=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=file:read("*a"):gsub("\r\n","\n")
file:close()
package.path="MultiplayerMod/scripts/?.lua;"..package.path
local world,actors={},{}
function world:IsValid() return true end
package.loaded.UEHelpers={GetWorld=function() return world end}
LoopAsync=function() end
Key=setmetatable({},{__index=function() return 1 end})
RegisterKeyBind=function() end
ModifierKey={}
function FName(s) return s end
local assets={}
local function obj(kind,path)
    local o={path=path}
    function o:IsValid() return not self.dead end
    function o:GetFullName() return kind.." "..path end
    function o:GetAddress() return self end
    function o:GetClass() return {GetFName=function() return {ToString=function() return kind end} end} end
    return o
end
local function mesh(name)
    local path="/Game/Meshes/Decorations/Props/"..name.."."..name
    local o=obj("StaticMesh",path)
    assets[path]=o
    return o
end
local present,cane,other=mesh("Gift_Long"),mesh("CandyCane"),mesh("Gift_Short")
local base=obj("MaterialInstanceConstant","/Game/Meshes/Decorations/MI_Box.MI_Box")
assets[base.path]=base
function StaticFindObject(path)
    if path=="/Script/Engine.StaticMeshActor" or path=="/Script/Engine.StaticMeshComponent" then return obj("Class",path) end
    return assets[path]
end
local function comp(model)
    local c=obj("StaticMeshComponent","mesh")
    c.StaticMesh=model
    c.mat=obj("MaterialInstanceDynamic","/Engine/Transient.MID")
    c.mat.Parent=base
    c.mat.VectorParameterValues={ForEach=function(_,fn)
        local col={ParameterInfo={Name={ToString=function() return "RibbonColor" end}},
            ParameterValue={R=.25,G=.75,B=.1,A=1}}
        fn(0,{get=function() return col end})
    end}
    function c:GetNumMaterials() return 1 end
    function c:GetMaterial() return self.mat end
    function c:SetStaticMesh(asset) self.StaticMesh=asset end
    function c:SetMobility(v) assert(v==2) end
    function c:SetCollisionEnabled(v) assert(v==0) end
    function c:CreateDynamicMaterialInstance(i,m)
        assert(m==base and i==0)
        self.mat=obj("MaterialInstanceDynamic","/Engine/Transient.New")
        function self.mat:SetVectorParameterValue(k,v) self[k]=v end
        function self.mat:SetTextureParameterValue(k,v) self[k]=v end
        return self.mat
    end
    function c:K2_GetComponentScale() return self.scale or {X=1,Y=2,Z=.8} end
    function c:SetWorldScale3D(v) self.scale=v end
    return c
end
function world:SpawnActor(_,pos)
    local a=obj("StaticMeshActor","flight")
    a.pos=pos
    a.StaticMeshComponent=comp()
    function a:SetActorEnableCollision(v) assert(v==false) end
    function a:SetActorScale3D(s) self.scale=s end
    function a:K2_SetActorLocation(p) self.pos=p end
    function a:K2_SetActorLocationAndRotation(p,r) self.pos,self.rot=p,r end
    function a:K2_DestroyActor() self.dead=true end
    actors[#actors+1]=a
    return a
end
local bean=obj("BP_HolidayCharacter_C","Peer")
function bean:IsPlayerControlled() return false end
function bean:GetController() return nil end
bean.Mesh={DoesSocketExist=function() return true end,GetSocketLocation=function() return {X=0,Y=0,Z=65} end}
local stop=assert(src:find("\ninstall_hooks()\n",1,true))
io.open=function() end
local test=[=[
local function variants(present,cane,other,comp,obj,bean,actors)
    local id="5:6:7:8"
    local source=obj("Prop","present")
    source.DecStaticMesh=comp(present)
    local style="/Game/Blueprints/Decorations/Props/DS_Prop_Gift.DS_Prop_Gift"
    local f={id,PROP,0,0,0,1,400,0,65,1,1,1,0,0,0,0,ZERO_GUID,style,"-","-"}
    f[21],f[22]=prop_visual(source,style)
    assert(f[22] and f[22]:find("RibbonColor"))
    local remote=obj("Prop","proxy")
    remote.DecStaticMesh=comp(other)
    match_prop(remote,f)
    assert(remote.DecStaticMesh.StaticMesh==present)
    assert(remote.DecStaticMesh.mat.RibbonColor.G==.75)
    local first=remote.DecStaticMesh.mat
    match_prop(remote,f)
    assert(first==remote.DecStaticMesh.mat)
    assert(not appearance.decode("/Game/../Unsafe.Unsafe"))
    assert(not appearance.decode("/Game/PropsFake/Bauble.Bauble"))
    assert(appearance.decode("/Game/Props/Bauble.Bauble"))
    assert(not appearance.decode("/Game/Meshes/Gift.Gift|0:-;vRibbonColor=1,2,3,10000"))
    assert(not appearance.decode("/Game/Meshes/Gift.Gift|0:-;tWrappingPaper=/Engine/Transient.Invalid"))
    -- Matching a hidden template would report success but leave the default
    -- green cube in the world. Only the visible styled box should change.
    local function variant(actor,model,scale)
        local box=comp(model)
        box.scale=scale
        function box:GetOwner() return actor end
        actor.DecStaticMesh=comp(other)
        actor.DecStaticMesh.bVisible=false
        function actor:K2_GetComponentsByClass() return {self.DecStaticMesh,box} end
        return box
    end
    local flat=variant(source,present,{X=1.2,Y=.55,Z=.16})
    local cube=variant(remote,other,{X=1,Y=1,Z=1})
    local paper=obj("Texture2D","/Game/Textures/Props/T_Wrap.T_Wrap")
    local oldFind=StaticFindObject
    StaticFindObject=function(path) if path==paper.path then return paper end return oldFind(path) end
    flat.mat.TextureParameterValues={ForEach=function(_,visit)
        visit(0,{get=function() return {ParameterInfo={Name={ToString=function() return "WrappingPaper" end}},
            ParameterValue=paper} end})
    end}
    local class="/Game/Blueprints/Decorations/Props/Present/BP_Decoration_Present.BP_Decoration_Present_C"
    local gift={table.unpack(f)}
    gift[2]=class
    local captured=capture({[F.actor]=source},table.concat(gift,"\t",1,19))
    assert(captured[22]:find("WrappingPaper") and captured[21]:find("0.1600",1,true))
    match_prop(remote,captured)
    assert(cube.StaticMesh==present and cube.mat.WrappingPaper==paper)
    assert(cube.scale.X==1.2 and cube.scale.Y==.55 and cube.scale.Z==.16)
    assert(remote.DecStaticMesh.StaticMesh==other and remote.DecStaticMesh.bVisible==false)
    assert(not CFG.isProp("/Game/Blueprints/Cables/BP_Decoration_Cable.BP_Decoration_Cable_C"))
    do
        -- The sender placed a bear. The guest's Blueprint rolled a turtle
        -- on its visible component and kept a hidden default mesh.
        local bear=obj("StaticMesh","/Game/Props/Toys/Bear.Bear")
        local turtle=obj("StaticMesh","/Game/Props/Toys/Turtle.Turtle")
        local lookup=StaticFindObject
        StaticFindObject=function(path) if path==bear.path then return bear end return lookup(path) end
        local a,b=obj("Prop","a"),obj("Prop","b")
        local toy=variant(a,bear,{X=.4,Y=.5,Z=.6})
        local proxy=variant(b,turtle,{X=1,Y=1,Z=1})
        local plush={table.unpack(f)}
        plush[18]="/Game/Blueprints/DecorationData/DS_Prop_Teddies.DS_Prop_Teddies"
        local row=capture({[F.actor]=a},table.concat(plush,"\t",1,19))
        assert(row[22]:find(bear.path,1,true))
        proxy.Mobility=0
        function proxy:SetMobility(n) self.Mobility=n end
        function proxy:SetStaticMesh(m)
            if self.Mobility==0 then return false end
            self.StaticMesh=m
        end
        match_prop(b,row)
        assert(proxy.StaticMesh==bear and proxy.Mobility==0 and proxy.scale.Y==toy.scale.Y)
        assert(b.DecStaticMesh.StaticMesh==other and proxy.mat.RibbonColor.G==.75)
        local bunny=obj("SkeletalMesh","/Game/Props/Toys/Bunny.Bunny")
        StaticFindObject=function(path)
            if path==bunny.path then return bunny end
            if path=="/Script/Engine.SkeletalMeshComponent" then return obj("Class",path) end
            return lookup(path)
        end
        local function jointed(actor,asset)
            local sk=comp()
            sk.SkeletalMeshAsset=asset
            function sk:GetOwner() return actor end
            function sk:GetSkeletalMeshAsset() return self.SkeletalMeshAsset end
            function sk:SetSkeletalMesh(v) self.SkeletalMeshAsset=v end
            function actor:K2_GetComponentsByClass(cls)
                return cls.path:find("Skeletal") and {sk} or {self.DecStaticMesh}
            end
            return sk
        end
        jointed(a,bunny)
        local changed=jointed(b,obj("SkeletalMesh","/Game/Props/Toys/Elephant.Elephant"))
        row=capture({[F.actor]=a},table.concat(plush,"\t",1,19))
        assert(row[21]:match(":SK$") and row[22]:find(bunny.path,1,true))
        match_prop(b,row)
        assert(changed.SkeletalMeshAsset==bunny)
        StaticFindObject=lookup
        -- A standalone bauble can have a hanging loop but no DS asset.
        local ball={table.unpack(f)}
        local parent="9:3:4:2"
        ball[2]="/Game/Blueprints/Decorations/Ornaments/BP_Decoration_Bauble.BP_Decoration_Bauble_C"
        ball[17],ball[18]=parent,"-"
        a.AttachmentFinalized=false
        assert(CFG.isProp(ball[2]) and not CFG.needsStyle(ball) and not placed_prop({[F.actor]=a},ball))
        a.AttachmentFinalized=true
        assert(placed_prop({[F.actor]=a},ball))
        local ornament=obj("StaticMesh","/Game/Props/BaubleBall.BaubleBall")
        local sphere=variant(a,ornament,{X=.7,Y=.7,Z=.7})
        local hook=comp(obj("StaticMesh","/Game/Props/Bauble_Hook.Bauble_Hook"))
        function hook:GetOwner() return a end
        function a:K2_GetComponentsByClass() return {hook,sphere} end
        row=capture({[F.actor]=a},table.concat(ball,"\t",1,19))
        assert(row[22]:find(ornament.path,1,true) and row[17]==parent)
        row[17],row.received=ZERO_GUID,true
        cache[id],cache[parent],lastCore[parent]=row,f,"registered"
        propWatch.links={[id]=parent}
        CFG.relink({[id]=true},1)
        assert(not pending[id],"relinked to an absent parent")
        CFG.relink({[id]=true,[parent]=true},2)
        assert(pending[id].f[17]==parent and pending[id].f[22]==row[22] and row[17]==ZERO_GUID)
        forgetDecoration(id)
        forgetDecoration(parent)
        assert(not pending[id] and not propWatch.links[id])
    end
    puppet=bean
    local now=10
    os.clock=function() return now end
    source.DecStaticMesh=comp(cane)
    f[18]="/Game/Blueprints/Decorations/Props/CandyCane/DS_Prop_CandyCane.DS_Prop_CandyCane"
    f[21],f[22]=prop_visual(source,"CandyCane")
    queue_upsert(f,false,true)
    local delay=pending[id].due-now
    assert(delay>.2 and delay<=.48 and #actors==1)
    queue_upsert(f,false,true)
    assert(#actors==1 and pending[id].due==now+delay)
    throws.props.tick(now+delay/2,false)
    local a=actors[1]
    assert(a.StaticMeshComponent.StaticMesh==cane and math.abs(a.pos.X-200)<.01 and a.pos.Z>65)
    assert(a.scale.Y==2)
    assert(a.rot.Pitch<0 and not a.dead)
    local halfway=a.pos.X
    f[7]=450
    now=now+delay/2
    queue_upsert(f,false,true)
    throws.props.tick(now,false)
    assert(a.pos.X==halfway and #actors==1,"refined hit restarted the flight")
    throws.props.tick(now+delay+.05,false)
    assert(a.pos.X==450 and a.pos.Z==65 and math.abs(a.rot.Pitch)<.01)
    assert(not throws.props.handoff(id,nil) and not a.dead)
    assert(not throws.props.handoff(id,remote) and not a.dead)
    remote.DecStaticMesh.bVisible=true
    assert(throws.props.handoff(id,remote) and a.dead)
    forgetDecoration(id)
    assert(a.dead and not pending[id])
    queue_upsert(f,true,false)
    assert(#actors==1,"snapshot launched a prop")
    forgetDecoration(id)
    set_held_wanted({"S",cane.path,.5,.5,.5,"ObjectRight","None",0,0,0,0,0,0,"","CandyCane"})
    heldVisual=obj("StaticMeshActor","hand")
    local hand=heldVisual
    function hand:K2_GetActorLocation() return {X=10,Y=0,Z=65} end
    function hand:K2_DestroyActor() self.dead=true end
    set_held_wanted({"-"})
    update_held_visual()
    assert(not hand.dead,"empty hand packet caused a gap before the release")
    now=now+.15
    queue_upsert(f,false,true)
    update_held_visual()
    assert(hand.dead and #actors==2 and actors[2].pos.X==10 and actors[2].scale.X==.5)
    local x=10
    for frame=1,9 do
        throws.props.tick(now+(pending[id].due-now)*frame/10,false)
        assert(not actors[2].dead and actors[2].pos.X>x and actors[2].pos.X<450)
        x=actors[2].pos.X
    end
    forgetDecoration(id)
    assert(actors[2].dead,"delete during flight left a visual actor")
    local curve={[7]=0,[8]=0,[9]=0,[13]=200,[14]=0,[15]=0,[16]=225}
    assert(stable_curve("200,0,0|100,0,-45|0,0,0",curve)=="0,0,0|100,0,-45|200,0,0")
    assert(not stable_curve("0,0,0|360,0,20|40,0,-200|200,0,0",curve))
    assert(not stable_curve("0,0,0|40,600,20|200,0,0",curve))
    local parent="1:1:1:1"
    local cable={id,"BP_Decoration_Cable_C",0,0,0,1,200,0,0,1,1,1,0,0,0,200,parent,
        "/Game/Blueprints/DecorationData/Cables/DS_Cable_Garland.DS_Cable_Garland","0:1|1:1|3:0|4:0","200,0,0|100,0,-20|0,0,0"}
    local actor=obj("Cable","c")
    actor.AttachmentFinalized=true
    assert(not hand_preview(cable,{K2_GetActorLocation=function() return {X=0,Y=0,Z=0} end},{[F.actor]=actor}))
    do
        local attempt={f=cable}
        retry_placement(id,attempt,"retry-child")
        assert(attempt.retried and pending[id].f[17]==ZERO_GUID)
        assert(pending[id].f[20]==cable[20] and cable[17]==parent)
        pending[id]=nil
    end
    assert(strand_style(cable[18]))
    assert(throws.strand.trim(cable[18])=="Garland")
    for _,name in ipairs({"Icicle","Stars","Love"}) do
        local path="/Game/Meshes/Decorations/Lights/"..name.."."..name
        local model=comp(obj("StaticMesh",path))
        local tool=obj("BP_Item_Cable_C","tool")
        function model:GetOwner() return tool end
        function tool:K2_GetComponentsByClass() return {model} end
        local asset="/Game/Blueprints/DecorationData/Cables/DS_StringLights_"..name..".DS_StringLights_"..name
        local style=strand.styleName(asset)
        local desc=strand.observe(style,tool,nil,appearance)
        assert(style==name and strand_style(asset) and desc and desc:find(path,1,true))
        local h={"K",heldLights,1,1,1,"ObjectRight","None",0,0,0,0,0,0,"",style,id,10,20,30,"",desc}
        set_held_wanted(split_tab(table.concat(h,"\t")))
        assert(throws.tool(heldWanted) and heldWanted.pin.Z==30 and strand.lead(heldWanted)==path)
        h[21]="/Engine/Transient.Bad"
        set_held_wanted(h)
        assert(not heldWanted.lamp and strand.lead(heldWanted)==strand.bulb)
    end
    assert(not strand.special("/Game/Meshes/Decorations/Props/Icicles.Icicles"))
    for _,style in ipairs({"Garland","Tinsel"}) do
        local h={"S",cane.path,"1","1","1","ObjectRight","None","0","0","0","0","0","0","",style,id,10,20,30,f[22]}
        set_held_wanted(h)
        assert(throws.tool(heldWanted) and heldWanted.style==style and heldWanted.attach=="ObjectLeft")
        assert(heldWanted.pin.X==10 and heldWanted.look.mesh==cane.path)
        h[16]="cut";set_held_wanted(h)
        assert(not heldWanted.pin)
    end
    -- Exercise the actual held sender, including a manager-only anchor,
    -- a disappearing EquippedItem and a late change to the foil material.
    reset_throws()
    connected,connectedAt=true,0
    CFG.held_trace=false
    local messages={}
    send=function(line) messages[#messages+1]=line end
    local pawn={CurrentHeldDecoration=parseGuid(ZERO_GUID)}
    getPawn=function() return pawn end
    local function material(name) return obj("MaterialInstanceConstant","/Game/Materials/Trim/"..name.."."..name) end
    local foil,hidden=material("TinselFoil"),material("Invisible")
    local roll=obj("StaticMesh","/Game/Meshes/Trim/Held Tinsel.Held Tinsel")
    local visible=comp(roll)
    local tip=comp(obj("StaticMesh",strand.bulb))
    local tool=obj("BP_Item_Cable_Tinsel_C","tool")
    function tool:GetFName() return {ToString=function() return "trimtool" end} end
    function tool:K2_GetRootComponent() return tip end
    function tool:K2_GetComponentsByClass() return {tip,visible} end
    function visible:GetOwner() return tool end
    function tip:GetOwner() return tool end
    function visible:GetNumMaterials() return 2 end
    function visible:GetMaterial(i) return i==0 and hidden or foil end
    visible.scale={X=.72,Y=.72,Z=.72}
    pawn.CurrentDecorationASS=obj("DataAsset","/Game/Blueprints/DecorationData/Cables/DS_Tinsel.DS_Tinsel")
    pawn.EquippedItem=tool
    local function read()
        now=now+1
        send_held(pawn)
        local line=assert(table.remove(messages,1),"missing hand update")
        assert(#messages==0)
        local cols=split_tab(line)
        assert(table.remove(cols,1)=="H")
        set_held_wanted(cols)
        return heldWanted
    end
    local h=read()
    assert(h.style=="Tinsel" and h.mesh==roll.path and h.sx==.72)
    assert(strand.fabric(visible,h,isvalid,objPath)==foil)
    local key=heldKey
    foil=material("TinselFoilRed")
    assert(read().look.slots[1].base==foil.path and heldKey==key,"recolour rebuilt the tool")
    throws.draw={id=id,X=350,Y=40,Z=90}
    visible.scale.Z=.001
    assert(read().sz==.72 and heldKey==key)
    pawn.CurrentHeldDecoration=parseGuid(id)
    pawn.EquippedItem=nil
    propWatch.anchor={id=id,style="Tinsel",foil="-|0:"..foil.path}
    local anchor=obj("BP_Decoration_Cable_C","anchor")
    getMgr=function() return {MasterDecorationList={ForEach=function(_,visit)
        visit({get=function() return parseGuid(id) end},{get=function() return {[F.actor]=anchor} end})
    end}} end
    assert(describe_held(pawn)==heldDesc)
    for i=1,3 do
        throws.draw.X=throws.draw.X+5
        local received=read()
        assert(received.pin.X==throws.draw.X and heldKey==key and received.foil.slots[0].base==foil.path)
    end
    pawn.CurrentHeldDecoration=parseGuid(ZERO_GUID)
    assert(read().pin and heldKey==key)
    pawn.EquippedItem=tool
    visible.scale.Z=.72
    throws.snip=true
    assert(not read().pin and heldKey==key)
    pawn.EquippedItem=nil
    pawn.CurrentDecorationASS=nil
    now=now+1
    send_held(pawn)
    assert(not read(),"unequipping left a ghost roll")
    -- A style folder can carry the shape while all three assets use
    -- the same colour suffix. The root is the tip, not the bundle.
    for _,name in ipairs({"Heart","Star","Icicle"}) do
        local dir="/Game/Blueprints/DecorationData/Cables/StringLights/"..name.."/"
        local style=dir.."DS_StringLight_WarmWhite.DS_StringLight_WarmWhite"
        local root="/Game/Meshes/Decorations/Lights/"..name.."/"
        local bundle=obj("StaticMesh",root.."HeldRoll.HeldRoll")
        local lamp=obj("StaticMesh",root.."SM_Lamp.SM_Lamp")
        local other=obj("StaticMesh",root.."SM_CableBody.SM_CableBody")
        local tool=obj("BP_Item_Cable_StringLight_C","lights")
        local roll,body,tip=comp(bundle),comp(other),comp(lamp)
        function tool:GetFName() return {ToString=function() return "sameTool" end} end
        function tool:K2_GetRootComponent() return tip end
        function tool:K2_GetComponentsByClass() return {body,roll,tip} end
        for _,piece in ipairs({roll,body,tip}) do function piece:GetOwner() return tool end end
        function tip:GetClass() return {GetFName=function() return {ToString=function() return "InstancedStaticMeshComponent" end} end} end
        pawn.EquippedItem=tool
        pawn.CurrentDecorationASS=obj("DataAsset",style)
        local w=read()
        assert(strand.special(w.style)==name,"shape lost to generic colour suffix")
        assert(w.mesh==bundle.path and w.kind=="S","wrong hand bundle")
        assert(w.lamp and strand.lead(w)==lamp.path,"whole cable used as a bulb")
        assert(throws.tool(w) and w.attach=="ObjectLeft")
        -- The remote tool may only expose a generic bundle. Learn the
        -- actual lamp when its first completed span updates on this PC.
        strand.resetModels()
        local packet={"K",heldLights,1,1,1,"ObjectLeft","None",0,0,0,0,0,0,"",w.style,id,10,20,30}
        set_held_wanted(packet)
        assert(not heldWanted.lamp)
        function tool:UpdateMeshTransforms() end
        refresh_bulbs(tool,{f={[18]=style}})
        assert(heldWanted.pin.id==id and strand.lead(heldWanted)==lamp.path)
        local remembered=heldKey
        set_held_wanted(packet)
        assert(heldKey==remembered and strand.lead(heldWanted)==lamp.path)
    end
    do
        local sphere=obj("StaticMesh","/Game/Props/BaubleBall.BaubleBall")
        local cap=obj("StaticMesh","/Game/Props/Bauble_Cap.Bauble_Cap")
        local lookup=StaticFindObject
        StaticFindObject=function(path) if path==sphere.path then return sphere end return lookup(path) end
        local prop=obj("Prop","ball")
        local model=variant(prop,sphere,{X=.38,Y=.38,Z=.38})
        prop.DecStaticMesh=comp(cap)
        local form={table.unpack(f)}
        form[2]="/Game/Blueprints/Cables/BP_Decoration_Cable.BP_Decoration_Cable_C"
        form[18]="/Game/Blueprints/DecorationData/Ornaments/DS_Ornament_Blue.DS_Ornament_Blue"
        form[1]="10:10:10:10"
        local row=capture({[F.actor]=prop},table.concat(form,"\t",1,19))
        assert(row[21]:find("0.3800",1,true) and row[22]:find("BaubleBall"))
        assert(CFG.isProp(row[2],row[18]))
        local copy=obj("Prop","proxy")
        copy.DecStaticMesh=comp(sphere)
        match_prop(copy,row)
        assert(copy.DecStaticMesh.scale.X==model.scale.X)
        local count=#actors
        puppet=bean
        queue_upsert(row,false,true)
        local t=pending[row[1]].due-os.clock()
        assert(t>=.26 and t<=.48 and #actors==count+1,"ornament used cable delay")
        throws.props.tick(os.clock()+t/2,false)
        assert(actors[#actors].pos.Z>65 and actors[#actors].scale.X==.38)
        forgetDecoration(row[1])
        assert(actors[#actors].dead)
        StaticFindObject=lookup
    end
    print("PASS prop look/flight, no duplicate or snapshot throws, cable shape, prop anchors, trim hand and snip")
end
return variants
]=]
assert(load(src:sub(1,stop)..test,"variants"))()(present,cane,other,comp,obj,bean,actors)
