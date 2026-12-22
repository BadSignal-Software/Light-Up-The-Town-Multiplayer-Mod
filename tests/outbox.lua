-- Check actual file writes for an entire map on a single game tick.
local src=assert(io.open("MultiplayerMod/scripts/main.lua","r")):read("*a")
local from=assert(src:find("CFG.outgoing={}",1,true))
local to=assert(src:find("local function guidStr",from,true))
local writes,opens,locked={},0,false
local env=setmetatable({CFG={out_file="test"},connected=true,log=error,
    io={open=function()
        opens=opens+1
        if locked then return end
        return {write=function(_,...) writes[#writes+1]=table.concat({...}); return true end,
            close=function() return true end}
    end}},{__index=_G})
local send=assert(load(src:sub(from,to-1).."\nreturn send","outbox","t",env))()
local c=env.CFG
c.outgoing.batching=true
send("BEGIN2\tMidtown\t1\t100")
for i=1,100 do send("ROW2\tMidtown\t1\t"..i) end
send("END2\tMidtown\t1")
c.flushOutbox()
assert(#writes==1 and opens==1 and select(2,writes[1]:gsub("\n",""))==102)
assert(writes[1]:match("100\nEND2\tMidtown\t1\n$"))
locked=true
send("EDIT2\tMidtown\t-\t1:2:3:4")
locked=false
send("P\t123")
assert(writes[2]=="EDIT2\tMidtown\t-\t1:2:3:4\nP\t123\n")
locked=true
send("old")
env.connected=false
c.flushOutbox()
env.connected,locked=true,false
send("new")
assert(writes[3]=="new\n")
print("PASS snapshot batched 102 rows in 1 write, transient lock and disconnect")
