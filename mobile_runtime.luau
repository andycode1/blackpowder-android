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
    local oldFpsCap,fpsCapApplied=nil,false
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
        if fpsCapApplied and type(setfpscap)=='function' and oldFpsCap then pcall(setfpscap,oldFpsCap) end
        fpsCapApplied=false
        e.GBMobileLowActive=nil;s.active=false;s.status='Restored'
        if e.GBMobilePerformance==s then e.GBMobilePerformance=nil end
    end
    if not s.active then return s end
    e.GBMobileLowActive=true;s.status='Ultra-low mobile mode active'
    -- Arceus X documented APIs. Request 60 FPS only through the documented
    -- getfpscap/setfpscap pair, always guarded and restored on stop.
    if type(getfpscap)=='function' then
        local ok,value=pcall(getfpscap)
        if ok and type(value)=='number' and value==value then oldFpsCap=value end
    end
    if type(setfpscap)=='function' then
        local ok=pcall(setfpscap,60)
        if ok then fpsCapApplied=true;s.fpsCap=60 end
    end
    -- Lowest replicated game quality, no global shadows, no fancy lighting.
    pcall(function() set(UserSettings():GetService('UserGameSettings'),'SavedQualityLevel',Enum.SavedQualitySetting.QualityLevel1) end)
    local lighting=game:GetService('Lighting')
    set(lighting,'GlobalShadows',false)
    set(lighting,'EnvironmentDiffuseScale',0)
    set(lighting,'EnvironmentSpecularScale',0)
    set(lighting,'ShadowSoftness',0)
    -- One bounded engine-side query. No per-part rewrite, no descendant listener.
    local ok,objects=pcall(function() return workspace:QueryDescendants('ParticleEmitter,Trail,Beam,Smoke,Fire,Sparkles,PointLight,SpotLight,SurfaceLight,BloomEffect,BlurEffect,ColorCorrectionEffect,DepthOfFieldEffect,SunRaysEffect,Atmosphere,Clouds') end)
    if ok and type(objects)=='table' then
        for _,object in ipairs(objects) do
            local class=object.ClassName
            if class=='Atmosphere' then
                set(object,'Density',0);set(object,'Haze',0);set(object,'Glare',0)
            elseif class=='Clouds' then
                set(object,'Enabled',false)
            elseif class=='PointLight' or class=='SpotLight' or class=='SurfaceLight'
                or class=='ParticleEmitter' or class=='Trail' or class=='Beam'
                or class=='Smoke' or class=='Fire' or class=='Sparkles'
                or class=='BloomEffect' or class=='BlurEffect' or class=='ColorCorrectionEffect'
                or class=='DepthOfFieldEffect' or class=='SunRaysEffect' then
                set(object,'Enabled',false)
            end
        end
    end
    pcall(function()
        local terrain=workspace:FindFirstChildOfClass('Terrain')
        if terrain then set(terrain,'WaterReflectance',0);set(terrain,'WaterTransparency',1) end
    end)
    s.scanComplete=true
    return s
end
