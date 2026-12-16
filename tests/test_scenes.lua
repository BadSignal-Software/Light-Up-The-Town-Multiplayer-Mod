local make=dofile("MultiplayerMod/scripts/scenes.lua")
local sent,press,rate,frame={},0,1,120
local input={}
function input:InjectInputVectorForAction(action,v) assert(action=="interact" and v.X==1); press=press+1 end
function FindFirstOf() return input end
function StaticFindObject() return "interact" end
local pl={Sequence={GetFName=function() return {ToString=function() return "LS_01b_BarnScene" end} end}}
function pl:IsPlaying() return true end
function pl:GetFullName() return "test" end
function pl:GetPlayRate() return rate end
function pl:SetPlayRate(v) rate=v end
function pl:GetCurrentTime() return {Time={FrameNumber={Value=frame}},Rate={Numerator=30,Denominator=1}} end
function FindAllOf() return {pl} end
local s=make({send=function(v) sent[v]=true end,log=print,valid=function(x) return x~=nil end})
local function pawn(x,y,z) return {K2_GetActorLocation=function() return {X=x,Y=y,Z=z} end} end
local barn=pawn(-20873.9,-10669.3,7297.3)
local out=pawn(-20264,-10124,7299)
local target={x=-20264,y=-10124,z=7299,t=1}
local k="TutHome"
assert(s.tick(0,k,true,out,nil,true))
assert(sent["CAMP2\tbarn\tTutHome\toutside"])
s.reset()
local msg={"barn",k,"outside"}
s.receive(msg,true,k,k,1)
assert(s.tick(1,k,true,barn,target,true) and press==0)
s.receive(msg,false,k,k,1)
assert(s.tick(1,k,false,barn,target,true) and press==1)
assert(s.tick(1.3,k,false,barn,target,true) and press==1)
assert(s.tick(1.45,k,false,out,target,true))
target.x=target.x+110
assert(not s.tick(1.5,k,false,out,target,true) and press==1)
s.receive({"scene",k,"LS_01b_BarnScene","1"},false,k,k,2)
s.tick(2,k,false,out,target,true)
assert(rate==0.5)
s.tick(3,k,false,out,target,true)
assert(rate==1)
s.reset()
target.t=4
assert(s.tick(4,k,false,barn,target,true) and press==1)
assert(not s.tick(5,"Suburb01",false,barn,target,true))
s.reset()
target.x,target.y,target.z,target.t=-20873.9,-10669.3,7297.3,6
s.receive({"barn",k,"leaving"},false,k,k,6)
assert(s.tick(6,k,false,barn,target,true) and press==2)
target.t=9
assert(s.tick(9,k,false,barn,target,true) and press==2)
print("scene checks passed")

local plays,locks=0,0
local pc={GetFullName=function() return "local" end,K2_GetPawn=function() return nil end,
    SetIgnoreMoveInput=function(_,v) locks=locks+(v and 1 or -1) end}
pl.Sequence.GetFName=function() return {ToString=function() return "LS_EmileMeet" end} end
function pl:IsPlaying() return plays>0 end
function pl:IsPaused() return false end
function pl:Play() plays=plays+1 end
s=make({controller=function() return pc end,send=function() end,log=print,valid=function(x) return x~=nil end})
s.receive({"scene","Market","LS_EmileMeet","1"},false,"Market","Market",10)
s.tick(10,"Market",false,out,target,true)
s.tick(10.4,"Market",false,out,target,true)
assert(plays==1 and locks==1)
s.tick(12,"Market",false,out,target,true)
assert(locks==0)

local request
local old=io.open
io.open=function(path)
    if path=="room.live" then return {read=function() return "abc\tplay\tworld" end,close=function() end} end
    assert(path=="room.barn")
    return {write=function(_,a,b) request=a..b end,close=function() end}
end
s=make({base="",send=function() end,log=print,valid=function(x) return x~=nil end})
for _,t in ipairs({20,22}) do
    target.t=t
    s.receive({"barn",k,"leaving"},false,k,k,t)
    s.tick(t,k,false,barn,target,true)
    if t==20 then assert(not request) end
end
assert(request=="abc\tbarn")
io.open=old

local door=pawn(10,20,30)
function door:GetFullName() return "garage" end
local function node(child)
    return {GetOwner=function() return door end,AttachChildren={ForEach=function(_,fn)
        if child then fn(1,{get=function() return child end}) end
    end}}
end
local mesh=node()
door.RootComponent=node(node(mesh))
mesh.AttachParent=door.RootComponent
mesh.Mobility=2
mesh.GetFName=function() return {ToString=function() return "Panel" end} end
mesh.RelativeLocation={X=0,Y=0,Z=0}
mesh.RelativeRotation={Pitch=0,Yaw=0,Roll=0}
local height
function mesh:K2_SetRelativeLocationAndRotation(p) height=p.Z end
function FindAllOf(name) if name=="BP_AnimObject_GarageDoor_C" then return {door} end end
s=make({controller=function() return pc end,send=function() end,log=print,valid=function(x) return x~=nil end})
s.receive({"garage",k,"10_20_Panel","0","0","150","0","0","0"},false,k,k,30)
s.tick(30,k,false,out,target,true)
assert(height==150)
