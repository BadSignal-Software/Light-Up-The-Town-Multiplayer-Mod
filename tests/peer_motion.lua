-- Lua 5.3+. Exercise the actual transport and movement functions with no UE or disk writes.
local file=assert(io.open("MultiplayerMod/scripts/main.lua","rb"))
local src=file:read("*a"):gsub("\r\n","\n")
file:close()
local stop=assert(src:find("\ninstall_hooks()\n",1,true))
package.loaded.UEHelpers={}
package.path="MultiplayerMod/scripts/?.lua;"..package.path
LoopAsync=function() end
Key=setmetatable({},{__index=function() return 1 end})
ModifierKey={}
RegisterKeyBind=function() end
StaticFindObject=function() end
io.open=function() end
assert(load(src:sub(1,stop)..[=[
local function motion()
    local now=2
    os.clock=function() return now end
    local input="HELLO\tjoin\tabcd\nWORLD\tTutHome\nP\t0\t1"
    io.open=function(path)
        if path~=CFG.in_file then return end
        local pos=0
        return {
            seek=function(_,whence,to) pos=whence=="end" and #input or to;return pos end,
            read=function(_,n)
                if n=="*l" then return input:match("^[^\n]+") end
                return input:sub(pos+1,pos+n)
            end,
            close=function() end
        }
    end
    read_inbox()
    assert(#queue==2 and not target)
    queue={}
    connected=true
    travel.map,travel.peer,travel.role="TutHome","-","join"
    queue={"WORLD\tTutHome"}
    input=input.."\t2\t355\t0\t0\t-800\t1\n"
    read_inbox()
    assert(#queue==2 and not target)
    while #queue>0 do handle(table.remove(queue,1)) end
    assert(target.air and target.vz==-800)
    input=input.."WORLD\tMidtown\nP\t33\t44\t55\t0\n"
    read_inbox()
    while #queue>0 do handle(table.remove(queue,1)) end
    assert(not target)
    travel.map="Midtown"
    input=input.."P\t33\t44\t55\t0\nP\t34\t44\t55\t0\t0\t0\t-800\t1\n"
    read_inbox()
    assert(#queue==1)
    handle(table.remove(queue,1))
    assert(target.x==34 and target.air and target.vz==-800)
    travel.role=nil
    local controller,mode,calls=false,nil,0
    local move={MovementMode=0}
    function move:IsValid() return true end
    function move:SetMovementMode(m) mode=m end
    function move:SetComponentTickEnabled(v) self.tick=v end
    local actor={CharacterMovement=move}
    function actor:IsValid() return true end
    function actor:GetAddress() return 42 end
    function actor:GetController() return nil end
    function actor:IsPlayerControlled() return controller end
    function actor:SetActorEnableCollision(on) self.collision=on end
    function actor:PlayAnimMontage() calls=calls+1 end
    puppet=actor
    anim={vx=0,vy=0}
    class_name=function() return "AnimMontage" end
    findObj=function() return actor end
    FName=function(v) return v end
    airborne(now,false)
    assert(mode==3 and calls==1)
    target.vz=920
    airborne(now+.05,false)
    airborne(now+.1,false)
    assert(calls==2 and move.Velocity.Z==920)
    target.air,target.vz=false,0
    airborne(now+.2,false)
    assert(mode==0 and move.Velocity.Z==0)
    target.air,target.vz=true,500
    airborne(now+.8,false)
    assert(calls==2 and mode==0)
    local sent=0
    send=function() sent=sent+1 end
    getPawn=function() return actor end
    function actor:K2_GetActorLocation() return {X=0,Y=0,Z=0} end
    function actor:K2_GetActorRotation() return {Yaw=0} end
    class_name=function() return "SpectatorPawn" end
    send_position(now)
    assert(sent==0)
    class_name=function() return "BP_HolidayCharacter_C" end
    send_position(now)
    assert(sent==1)
    controller=true
    anim.collision,anim.tick,anim.mode=true,true,1
    function actor:GetFullName() return "TutHome" end
    UEHelpers.GetWorld=function() return actor end
    travel.tick()
    assert(not puppet and not target and move.tick and actor.collision and mode==1)
    queue={"EDIT2\told"}
    input="BYE\n"
    read_inbox()
    assert(#queue==1 and queue[1]=="BYE")
    input="HELLO\tjoin\t9876\nWORLD\tMarket\n"
    read_inbox()
    assert(#queue==2 and queue[1]=="HELLO\tjoin\t9876" and queue[2]=="WORLD\tMarket")
    print("PASS partial packets, bounce, landing, spectator, possession recovery and session replacement")
end
motion()
]=],"@motion"))()

