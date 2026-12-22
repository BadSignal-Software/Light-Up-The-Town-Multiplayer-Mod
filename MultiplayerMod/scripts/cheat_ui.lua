-- Uses the same pooled controls, focus handling and colours as the room menu.
return function(R,d)
    local S=R.controls
    local B=S.keys
    local page=d.screen
    local pair,big,line,go=d.pair,d.big,d.line,d.change
    local function nav(id) return function() go(id) end end
    local function call(i,value) return function() S.request(i,value) end end
    local function color(on) return on and d.green or d.red end
    local function flag(title,on) return title..(on and "   ON" or "   OFF") end
    local function state(name,key)
        if S.rules[key] and S.support[key]==false then return name.."   N/A" end
        if key=="lights" and S.rules.lights and S.support.lights and not S.support.unlimited then return "Light limit   4x" end
        return flag(name,S.rules[key])
    end
    local function supported(key) return color(S.rules[key] and S.support[key]~=false) end
    local function back() big("Back to cheats",d.neutral,nav("cheats")) end
    local r=S.rules
    local can=S.owner() and S.enabled and R.inSession()
    local root=page=="home" or page=="host" or not page
    if root or page=="cheats" then
        pair("Multiplayer","Cheats",nav("home"),nav("cheats"),root and d.blue or d.neutral,root and d.neutral or d.blue)
        if root then return false end
    end
    if page=="keys" then
        local total=math.ceil(#B.rows/5)
        local current=B.page
        line("Your keybinds     "..current.." / "..total,26)
        local function turn(n)
            return function() B.page=(current-1+n)%total+1;go("keys") end
        end
        if B.capture then
            line(B.rows[B.capture][1],26)
            line("Press a letter, number, function or mouse key",17)
            line("Ctrl stays assigned to the ten quick actions.",16)
            pair("Cancel","Unbind",function() B.cancel();go("keys") end,function() B.choose(B.capture,0) end,d.neutral,d.red)
        else
            for i=current*5-4,math.min(current*5,#B.rows) do
                local function listen() B.listen(i) end
                pair(B.rows[i][1],B.label(i),listen,listen,d.neutral,d.ice)
            end
            pair("Previous","Next",turn(-1),turn(1))
            pair("Back","Reset all",nav("cheats"),nav("resetkeys"),d.neutral,d.red)
        end
    elseif page=="resetkeys" then
        line("Reset your keybinds?",27)
        pair("Cancel","Reset all",nav("keys"),function() B.reset();go("keys") end,d.neutral,d.red)
    elseif can and page=="time" then
        line("Time of day",29)
        local function tint(s) return r.sky==s and d.honey or d.neutral end
        pair("Day","Evening",call(23,"day"),call(23,"evening"),tint("day"),tint("evening"))
        pair("Night","Snowy",call(23,"night"),call(23,"snowy"),tint("night"),tint("snowy"))
        big("Auto    Restore map lighting",tint("auto"),call(23,"auto"))
        line(S.support.sky==false and "Lighting unavailable on this map" or S.support.preset and "Map lighting preset" or "Applies to both players",17)
        back()
    elseif can and page=="flight" then
        local fly,ghost,turbo=S.labels()
        line("Host controls",28)
        pair("Flight   "..fly,"Noclip   "..ghost,call(8),call(9),color(fly=="ON"),color(ghost=="ON"))
        pair("Turbo   "..turbo,"Return to start",call(10),call(12),color(turbo=="ON"),d.honey)
        pair("Rise","Descend",call(13),call(14),d.ice,d.ice)
        big("Performance   "..S.detail(),d.blue,call(11))
        back()
    elseif can and page=="items" then
        line("Shared rewards",28)
        line("Grants stay in this multiplayer save.",18)
        pair("+100 coins","+1,000 coins",call(15),call(16),d.honey,d.honey)
        pair("Fill cheer",flag("Auto cheer",r.auto),call(17),call(4),d.blue,color(r.auto))
        pair("All decorations","All outfits",call(5),call(6),d.ice,d.ice)
        pair("All towns",flag("Inventory sync",r.follow),call(19),call(7),d.blue,color(r.follow))
        back()
    elseif page=="cheats" or page=="time" or page=="flight" or page=="items" then
        local idle=R.phase=="idle"
        local on=idle and S.draft or (not idle and S.enabled)
        if S.owner() or (idle and not d.pause) then
            big(flag(idle and "Cheats for your next room" or "Room cheats",on),color(on),S.toggle)
        else
            line(flag("Room cheats",on),27)
            line("Only the host can change room rules.",18)
        end
        if can then
            pair("Shared rewards","Summon all players",nav("items"),call(18),d.honey,d.blue)
            pair(state("Free shopping","shop"),state("Unlimited lights","lights"),
                call(20),call(21),supported("shop"),supported("lights"))
            pair("Walk speed   "..r.speed.."x","Time   "..r.sky,call(22),nav("time"),d.ice,d.ice)
            pair("Flight and detail","Keybinds",nav("flight"),nav("keys"),d.blue,d.blue)
        else
            if on and not idle then
                line("Speed  "..r.speed.."x        Time  "..r.sky,18)
                line(state("Shop","shop").."       "..state("Lights","lights"),17)
            end
            if on and not R.inSession() then line("Start the room to use the controls.",17) end
            big("Your keybinds",d.blue,nav("keys"))
        end
    else return false end
    return true
end
