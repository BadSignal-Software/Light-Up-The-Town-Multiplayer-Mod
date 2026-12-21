local file=assert(io.open("MultiplayerMod/scripts/main.lua","rb"))
local src=file:read("*a")
file:close()
assert(load(src))
local raw="0,0,0|1,0,0|2,0,0"
local env=setmetatable({
    F={actor="actor"},CFG={},isvalid=function(v) return v~=nil end,
    findObj=function(path) return path end,FName=function(x) return x end,
    objPath=function(x) return x end,cable_setter_supported=function() return true end,
    refresh_bulbs=function() end, log=function() end, vlog=function() end
},{__index=_G})
local comp={slots={},writes=0}
function comp:GetMaterialIndex(n) return self.index[n] end
function comp:GetNumMaterials() return 2 end
function comp:SetMaterial(i,m) self.slots[i]=m end
function comp:GetMaterial(i) return self.slots[i] end
function comp:SetHiddenInGame(v) assert(not v) end
function comp:SetVisibility(v) assert(v) end
function comp:SetCableParticleLocations(points)
    assert(points[3].X==100 and points[2].X==50 and points[2].Y==0)
    assert(points[2].Z < -7 and points[2].Z >= -8.5)
    self.writes=self.writes+1
end
env.live_curve=function() return raw,nil,comp end
for _,name in ipairs({"neon_layout","neon_curve","neon_material","is_neon","bulb_slot","show_palette","anchored","decode_curve","match_particle_count","check_cable_shape"}) do
    local fn=assert(src:match("local function "..name.."%b().-\nend"))
    env[name]=assert(load(fn.."\nreturn "..name,name,"t",env))()
end
for i=0,1 do
    comp.index={M_CableBase=i,M_Dec_Light=1-i}
    env.show_palette(comp,"neon")
    assert(comp.slots[i]:find("M_Cable_Neon01"))
    assert(comp.slots[1-i]:find("Translucent_Invis"))
end
comp.slots={[0]="Translucent_Invis",[1]="Dynamic"}
local layout=env.neon_layout(comp)
assert(layout=="neon:ht")
comp.index={M_CableBase=0,M_Dec_Light=1}
env.show_palette(comp,layout)
assert(comp.slots[0]:find("Translucent_Invis") and comp.slots[1]:find("M_Cable_Neon01"))
comp.slots={}
local f={[7]=0,[8]=0,[9]=0,[13]=100,[14]=0,[15]=0,
    [18]="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_Neon.DS_StringLight_Neon",
    [20]="0,0,0|50,0,-10|100,0,0",[21]="approx"}
f[16]=120
local fitted=env.neon_curve(f)
assert(env.anchored(fitted,f))
for _,point in ipairs(env.decode_curve(fitted)) do assert(point.Y==0 and point.Z<=0) end
assert(env.check_cable_shape({},{f=f})=="recheck")
assert(comp.slots[0]:find("M_Cable_Neon01") and comp.writes==1)
raw="0,0,0|50,20,20|100,0,0"
local check={f=f,thrown=true}
assert(env.check_cable_shape({},check)=="recheck" and comp.writes==2)
assert(not check.swing and not check.thrown)
f[7],f[8],f[9],f[13],f[14],f[15]=500,30,-80,-100,-90,220
local points=env.decode_curve(env.neon_curve(f))
for i,p in ipairs(points) do
    local t=(i-1)/(#points-1)
    assert(math.abs(p.X-(500-600*t))+math.abs(p.Y-(30-120*t))<.002)
    local sag=4*t*(1-t)*.085*math.sqrt(600^2+120^2)
    assert(math.abs(p.Z-(-80+300*t-sag))<.001)
end
f[13],f[14]=f[7],f[8]
for _,p in ipairs(env.decode_curve(env.neon_curve(f))) do assert(p.X==500 and p.Y==30) end
f[18]="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_Vintage01.DS_StringLight_Vintage01"
assert(not env.is_neon(f))
print("Neon slot and curve tests passed")
