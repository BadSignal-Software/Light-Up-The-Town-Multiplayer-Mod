-- Exercise the real room poller without touching Steam or save files.
local ui=assert(loadfile("MultiplayerMod/scripts/room_ui.lua"))()
package.preload.native_rooms=function() return function() return {} end end
Key={}
function RegisterKeyBind() end
function FindAllOf() return {} end
local now=0
os.clock=function() return now end
local native,worker,queued
function LoopAsync(ms,fn) assert(ms==100 and not worker);worker=fn end
function ExecuteInGameThread(fn) assert(not queued);queued=fn end
function LoopInGameThreadWithDelay(ms,fn) assert(ms==100 and not native);native=fn;return 1 end
local polls,loading=0,false
local r={phase="lobby",untilTime=0,loadingSave=function() return loading end,
    poll=function() polls=polls+1 end}
local loadingTick=ui(r,error)
assert(native and not worker)
for i=1,1200 do now=now+0.1;assert(native()==false) end
assert(polls>200 and polls<=301 and not queued)
loading=true
now=now+1
native()
loadingTick(now)
local before=polls
for i=1,9 do now=now+0.1;native() end
assert(polls==before)
now=now+2
native()
assert(polls==before+1 and not queued,"lost load fallback")
loading=false
loadingTick(now)
now=now+1
native()
assert(polls==before+3)

-- Registration failure must fall back to a bounded queue.
function LoopInGameThreadWithDelay() error("hook unavailable") end
ui(r,error)
for i=1,100 do worker() end
assert(queued)
queued()
queued=nil
worker()
assert(queued)
