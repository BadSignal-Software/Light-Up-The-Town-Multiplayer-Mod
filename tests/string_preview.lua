-- Run from the repository root with Lua 5.3+.
local file=assert(io.open("MultiplayerMod/scripts/main.lua","rb"))
local source=file:read("*a")
file:close()
local function extract(name)
    return assert(source:match("local function "..name.."%b()%s*.-\nend"))
end
local now,placed=0,{}
local env
env=setmetatable({
    CFG={isProp=function() return false end},
    os={clock=function() return now end}, ZERO_GUID="0:0:0:0",
    checks={},pending={},cache={},lastCore={},gone={},joinExisting={},
    anchored=function() return true end,
    apply_upsert=function(f)
        placed[#placed+1]=f
        env.lastCore[f[1]]=true
        return true
    end
},{__index=_G})
local queue,step=assert(load(extract("strand_style").."\n"..extract("queue_upsert").."\n"..extract("process_pending")..
    "\nreturn queue_upsert,process_pending","queue","t",env))()
local function cable(g,par,x,mode)
    return {g,"BP_Decoration_Cable_C",0,0,0,1,10,0,0,1,1,1,x,0,0,500,par,
        "/Game/Cables/StringLights/Test","adj","curve",mode}
end
local root=env.ZERO_GUID
local a,b="1:2:3:4","2:3:4:5"
queue(cable(a,root,14224,"approx"),false)
now=0.71; step(1)
assert(#placed==0)
now=0.95; queue(cable(a,root,15737,"throw"),false)
now=1.12; step(1)
assert(#placed==1 and placed[1][13]==15737)
queue(cable(b,a,14398,"approx"),false)
now=2.01; step(1)
assert(#placed==1)
queue(cable(b,a,17202,"throw"),false)
now=2.2; step(1)
assert(#placed==2 and placed[2][17]==a and placed[2][13]==17202)
queue(cable("3:4:5:6",root,40,"approx"),false)
now=4.1; step(1)
assert(#placed==3)
-- A real release may wait for a visible bulb. A correction during flight
-- keeps the original deadline. Joins and previews do not launch anything.
local flights=0
env.throws={launch=function() flights=flights+1;return .18 end}
env.is_neon=function() return false end
local g="4:5:6:7"
now=5
queue(cable(g,root,140,"throw"),false,true)
now=5.1
queue(cable(g,root,140,"throw"),false,true)
step(1)
assert(flights==1 and #placed==3)
now=5.19
step(1)
assert(#placed==4 and placed[4][1]==g and not placed[4][21])
queue(cable("5:6:7:8",root,140,"throw"),true)
step(1)
assert(flights==1 and #placed==5)
-- A release that the network has already coalesced with its refinement.
queue(cable("6:7:8:9",root,150,nil),false,true)
step(1)
assert(flights==2 and #placed==5)
now=now+.2
step(1)
assert(#placed==6)
print("String preview coalescing and fallback passed")
