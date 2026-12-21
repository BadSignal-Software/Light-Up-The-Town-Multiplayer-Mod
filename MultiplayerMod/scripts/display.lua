-- Keep each PC's window mode across multiplayer loads and proxy BeginPlay.
-- Remember a number only. Never keep a settings UObject across map changes.
return function(engine,valid)
    local function settings()
        local e=engine()
        if not valid(e) then return end
        local s=e.GameUserSettings
        if valid(s) then return s end
    end
    local function snapshot()
        local s=settings()
        if not s then return end
        local mode=s:GetFullscreenMode()
        if mode==1 or mode==2 then return mode end
    end
    local function restore(mode)
        if mode~=1 and mode~=2 then return end
        local s=settings()
        if not s then return end
        local actual=s:GetFullscreenMode()
        if actual==0 or (actual==1 and mode==2) then
            s:SetFullscreenMode(mode)
            s:ApplyResolutionSettings(false)
        end
    end
    return {
        capture=function()
            local ok,mode=pcall(snapshot)
            if ok then return mode end
        end,
        restore=function(mode) return pcall(restore,mode) end
    }
end
