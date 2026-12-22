-- Run from the repository root. Optional arguments are outbox and inbox paths.
local file=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=file:read("*a")
file:close()
assert(load(src))
local function extract(name)
    return assert(src:match("local function "..name.."%b()[^\n]*\n.-\nend"))
end
local exercise=assert(load([=[
local pending,checks,gone,lastCore,joinExisting,created = {},{},{},{},{},{}
local CFG={isProp=function() return false end}
local ZERO_GUID="0:0:0:0"
local os={clock=function() return 100 end}
local function apply_upsert(f)
    assert(not created[f[1]])
    created[f[1]]=true
    return true
end
local function log() end
]=]..extract("strand_style").."\n"..extract("queue_upsert").."\n"..extract("process_pending").."\n"..[=[
local function add(g,initial)
    queue_upsert({g,"Cable"},initial)
end
local function drain()
    for _,p in pairs(pending) do p.due=0; p.giveup=0 end
    for i=1,100 do process_pending(1) end
end
add("early",true)
lastCore.early=true
joinExisting.held=true
gone.deleted=true
add("deleted",true)
add("held",true)
add("new",true)
add("new",true)
drain()
assert(created.new and not created.early and not created.deleted and not created.held)
add("early",false)
drain()
assert(created.early)
return add,drain,created,lastCore
]=]))
local add,drain,created,existing=exercise()
if arg and arg[1] then
    local shared,missing=0,0
    for line in io.lines(arg[1]) do
        local g=line:match("^U%s+(%S+)")
        if g then existing[g]=true end
    end
    for line in io.lines(arg[2]) do
        local g=line:match("^U%s+(%S+)")
        if g then
            add(g,true)
            if existing[g] then shared=shared+1 else missing=missing+1 end
        end
    end
    drain()
    local applied=0
    for g in pairs(created) do
        if g:find(":") then assert(not existing[g]); applied=applied+1 end
    end
    assert(applied==missing)
    print("kept",shared,"added",applied)
end
print("join tests passed")
