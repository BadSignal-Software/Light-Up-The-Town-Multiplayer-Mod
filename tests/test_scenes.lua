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
