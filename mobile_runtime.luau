return function(options)
    options=options or {}
    local e=(type(getgenv)=='function' and getgenv()) or _G
    if e.GBMobilePerformance then e.GBMobilePerformance.destroy() end
    local input=game:GetService('UserInputService')
    local platform;pcall(function() platform=input:GetPlatform() end)
    local mobile=platform==Enum.Platform.Android or platform==Enum.Platform.IOS
        or (input.TouchEnabled and not input.KeyboardEnabled)
    local s={active=(mobile or options.test==true) and options.enabled~=false,mobile=mobile,changed=0,renderDisabled=false,status='Desktop unchanged'}
    e.GBMobilePerformance=s
    local saved=setmetatable({},{__mode='k'});local stopped=false
    local function set(object,key,value)
        pcall(function()
            local properties=saved[object];if not properties then properties={};saved[object]=properties end
            if not properties[key] then properties[key]={original=object[key],applied=value} end
            object[key]=value;s.changed+=1
        end)
    end
    function s.destroy()
        if stopped then return end;stopped=true
        for object,properties in saved do
            for key,record in properties do pcall(function() if object[key]==record.applied then object[key]=record.original end end) end
        end
        e.GBMobileLowActive=nil;s.active=false;s.status='Restored'
        if e.GBMobilePerformance==s then e.GBMobilePerformance=nil end
    end
    if not s.active then return s end
    e.GBMobileLowActive=true;s.status='Mobile lightweight mode; world visible'
    -- Arceus X: never write fast flags or call setfpscap/getfpscap. Those go
    -- through executor hooks that differ per build. Only two ordinary
    -- replicated service properties are changed, and both are restored.
    pcall(function() set(UserSettings():GetService('UserGameSettings'),'SavedQualityLevel',Enum.SavedQualitySetting.QualityLevel1) end)
    set(game:GetService('Lighting'),'GlobalShadows',false)
    -- No scene-wide traversal, per-part writes or DescendantAdded listener.
    -- Keep rendering, textures and normal effects visible. Cosmetic overlay
    -- work is skipped by the loader, and background planning is throttled.
    s.scanComplete=true
    return s
end
