-- Endless runner: reassess departure from wave 22; prefer lowest eligible wave (0-20).
local parts={}
-- BEGIN PART mobile_runtime.luau
parts.mobile=[====[return function(options)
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
]====]
-- END PART mobile_runtime.luau
-- BEGIN PART webhook_runtime.luau
parts.webhook=[====[return function(runner,carry)
    local e=(type(getgenv)=='function' and getgenv()) or _G;local http=game:GetService('HttpService');local p=game.Players.LocalPlayer
    local url=e.GBWebhook or carry.webhook
    local interval=math.clamp(tonumber(e.GBWebhookInterval) or carry.interval or 3600,60,86400)
    local data=carry.data or {started=os.time(),earned=0,buckets={}}
    local s={status='Webhook disabled',sent=0,data=data};local busy,stopped=false,false
    local lastSend,lastSample=-math.huge,-math.huge;local failures,nextSend=0,0;local killed=false
    -- Arceus X documents request/http_request as aliases; also accept the
    -- documented http library exposed on getgenv().
    local httpLib=type(e.http)=='table' and e.http or nil
    local requestFunction=request or http_request
        or (httpLib and type(httpLib.request)=='function' and httpLib.request)
        or (type(e.request)=='function' and e.request)
        or (type(e.http_request)=='function' and e.http_request)
    local valid=type(url)=='string' and (url:match('^https://discord%.com/api/webhooks/%d+/[%w_%-]+$')
        or url:match('^https://discordapp%.com/api/webhooks/%d+/[%w_%-]+$'))
    local function finite(n) return type(n)=='number' and n==n and math.abs(n)<math.huge end
    local function readWallet()
        local stats=p:FindFirstChild('leaderstats');local francs=stats and stats:FindFirstChild('Francs')
        return francs and francs.Value
    end
    function s.sample(now)
        now=now or os.time();local wallet=readWallet()
        if finite(wallet) then
            if finite(data.wallet) then
                local increase=math.max(0,wallet-data.wallet)
                data.earned+=increase
                local hour=math.floor((now-data.started)/3600)
                local bucket=data.buckets[#data.buckets]
                if not bucket or bucket.hour~=hour then bucket={hour=hour,earned=0};data.buckets[#data.buckets+1]=bucket end
                bucket.earned+=increase
                while #data.buckets>24 do table.remove(data.buckets,1) end
            end
            data.wallet=wallet
        end
        local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
        s.health=h and h.Health or 0
        return data
    end
    local function graph()
        local lines={};local maximum=1
        for _,b in data.buckets do maximum=math.max(maximum,b.earned) end
        for i=math.max(1,#data.buckets-7),#data.buckets do
            local b=data.buckets[i]
            lines[#lines+1]=string.format('H%02d %-12s %d F',b.hour+1,string.rep('█',math.floor(b.earned/maximum*12+.5)),b.earned)
        end
        return '```text\n'..(#lines>0 and table.concat(lines,'\n') or 'Waiting for wallet samples')..'\n```'
    end
    function s.payload(now)
        now=now or os.time();local hours=math.max((now-data.started)/3600,1/60)
        local b=e.GBBuilder;local a=e.GBKillAura;local n=e.GBEndlessNavigation;local m=e.GBMobilePerformance
        local fields={
            {name='💰 Session Francs',value=string.format('**%d F** earned · Wallet %s',data.earned,tostring(data.wallet or 'pending')),inline=true},
            {name='📈 Average / hour',value=string.format('**%.0f F/h** · %.1f h elapsed',data.earned/hours,(now-data.started)/3600),inline=true},
            {name='🗺️ Current run',value=tostring(workspace:GetAttribute('Map'))..' · Wave '..tostring(runner.wave or '?'),inline=false},
            {name='🛡️ Survival',value=string.format('HP %s · Deaths %d · Hops %d',tostring(s.health or '?'),runner.deaths or 0,runner.hops or 0),inline=true},
            {name='🔨 Construction',value=string.format('%d owned · %d full health',b and b.ownStructures or 0,b and b.fullHealthStructures or 0),inline=true},
            {name='⚔️ Combat / movement',value=string.format('%d hit requests · %d observed health drops\n%s',a and a.requests or 0,a and a.observedHealthDrops or 0,n and n.status or 'Starting'),inline=false},
            {name='⚡ Device',value=m and m.active and 'Mobile · lightweight, world visible' or 'Desktop · unchanged',inline=false},
            {name='Hourly earnings · last 8 sampled hours',value=graph(),inline=false}}
        return {username='Blackpowder • Field Report',allowed_mentions={parse={}},embeds={{
            title='✦ BLACKPOWDER  /  OPERATIONS',description='**Session performance report**\n'..tostring(runner.status or 'Running'),
            color=0x32D9BA,fields=fields,timestamp=os.date('!%Y-%m-%dT%H:%M:%SZ',now),
            footer={text='Wallet increases observed • current hour partial • requests ≠ confirmed kills'}}}}
    end
    function s.carry() return {webhook=url,interval=interval,data=data} end
    function s.tick()
        if stopped then return end
        local now=os.time()
        if now-lastSample>=15 then s.sample(now);lastSample=now end
        if not valid or type(requestFunction)~='function' or killed or busy or now<nextSend or now-lastSend<interval then return end
        busy=true;lastSend=now;s.status='Sending report'
        local payload=s.payload(now)
        task.spawn(function()
            local ok,response=pcall(function() return requestFunction({Url=url,Method='POST',Headers={['Content-Type']='application/json'},Body=http:JSONEncode(payload)}) end)
            busy=false;if stopped then return end
            local code=ok and type(response)=='table' and tonumber(response.StatusCode)
            if code and code>=200 and code<300 then s.sent+=1;failures=0;s.status='Report delivered'
            elseif code==401 or code==403 or code==404 then killed=true;s.status='Webhook unavailable; sending disabled'
            else
                failures=math.min(failures+1,6)
                local delay=math.min(3600,60*2^failures)
                if code==429 then pcall(function() delay=math.max(60,math.min(3600,tonumber(http:JSONDecode(response.Body).retry_after) or delay)) end) end
                nextSend=now+delay;lastSend=now-interval;s.status='Delivery deferred; retry later'
            end
        end)
    end
    function s.destroy() stopped=true end
    s.status=valid and (type(requestFunction)=='function' and 'Webhook ready' or 'Executor HTTP request unavailable') or 'Webhook disabled or invalid URL'
    return s
end
]====]
-- END PART webhook_runtime.luau
-- BEGIN PART gb_team_care.lua
parts.care=[====[-- Normal surgeon offers and callouts; no health or restraint values are changed.
local env=(type(getgenv)=='function' and getgenv()) or _G
if env.GBTeamCare then env.GBTeamCare.destroy() end
local Players=game:GetService('Players')
local player=Players.LocalPlayer
local state={enabled=true,revision='team-care-3-infection-blessing',status='Starting',acceptedOffers=0,surgeonCalls=0,chaplainCalls=0,blessingThreshold=35,thanksSent=0,treatmentGrace=3}
env.GBTeamCare=state
local connection,elapsed=nil,0
local character,lastHealth,lastGrabbed,lastPin,lastBurning
local acceptedAt,lastRequest,lastVoice=-math.huge,-math.huge,-math.huge
local thankedHeal=false
local lastAttacker,offerSeen,hadFire
local pendingThanks={}
local promptModule
local lastDamageAt=-math.huge
local acceptedSurgeon
local lastBlessingRequest=-math.huge
function state.infectionPercent()
    local c=player.Character;local values=c and c:FindFirstChild('UserStates')
    local value=values and values:FindFirstChild('Infected')
    local n=value and (value:IsA('NumberValue') or value:IsA('IntValue')) and value.Value
    if type(n)=='number' and n==n and math.abs(n)<math.huge then return n end
end
local function alive(c)
    local h=c and c:FindFirstChildOfClass('Humanoid')
    local r=c and c:FindFirstChild('HumanoidRootPart')
    if h and h.Health>0 and r then return h,r end
end
local function friendly(mate)
    return mate~=player and (player.Neutral or mate.Team==player.Team)
end
local function nearbyMate(r,distance,surgeon,bucket)
    for _,mate in ipairs(Players:GetPlayers()) do
        local c=mate.Character;local h,mr=alive(c)
        if friendly(mate) and h and (mr.Position-r.Position).Magnitude<=distance
            and (not surgeon or c:GetAttribute('CurrentClass')=='Surgeon')
            and (not bucket or c:FindFirstChild('Water Bucket') or c:FindFirstChild('WaterBucket') or c:FindFirstChild('Bucket')) then return c end
    end
end
local function restrained(c)
    local values=c:FindFirstChild('UserStates')
    local grabbed=values and values:FindFirstChild('Grabbed')
    local pin=values and values:FindFirstChild('Pin')
    return grabbed and grabbed.Value or 0,pin and pin.Value or 'None'
end
local function burning(c)
    local value=c:GetAttribute('Burning')
    return type(value)=='number' and value or (c:HasTag('Burning') and 2 or 0)
end
local function active()
    return state.enabled and env.GBTeamCare==state and (not state.activePredicate or state.activePredicate())
end
-- Check the recovery destination as well as the patient's current location.
local function safeArea(c,position)
    local builder=env.GBBuilder
    if builder and builder.fuseHazard and builder.fuseHazard(position) then return false,'Lit bomber fuse nearby' end
    local zombies=workspace:FindFirstChild('Zombies')
    local count=0
    local rays=RaycastParams.new();rays.FilterType=Enum.RaycastFilterType.Exclude
    rays.FilterDescendantsInstances={c,zombies,workspace.CurrentCamera};rays.RespectCanCollide=true;rays.IgnoreWater=true
    if zombies then
        for _,agent in ipairs(zombies:GetChildren()) do
            local zh,zr=alive(agent)
            if zh and math.abs(zr.Position.Y-position.Y)<8 then
                local delta=zr.Position-position;local distance=delta.Magnitude
                local kind=agent:GetAttribute('Type')
                local fast=kind=='Fast' or kind=='Runner' or kind=='ViralRunner' or kind=='Cuirassier'
                local velocity=zr.AssemblyLinearVelocity
                local closing=velocity and distance>0.1 and math.max(0,-velocity:Dot(delta)/distance) or 0
                if distance<closing*3+12 then return false,'Threat closing before treatment can finish' end
                if fast and distance<50 then return false,'Fast threat nearby' end
                if (kind=='Barrel' or kind=='Bomber' or kind=='Igniter') and distance<35 then return false,'Fire or bomber threat nearby' end
                if distance<30 then
                    count+=1
                    if count>=4 or distance<9 or not workspace:Raycast(position,delta,rays) then return false,'Enemies prevent a safe heal' end
                end
            end
        end
    end
    for _,fire in ipairs(game:GetService('CollectionService'):GetTagged('Fire')) do
        if fire:IsA('BasePart') and fire:IsDescendantOf(workspace) and (fire.Position-position).Magnitude<12+fire.Size.Magnitude/2 then return false,'Fire nearby' end
    end
    return true
end
function state.safeToHeal()
    if not active() then return false,'Team care inactive' end
    local c=player.Character;local h,r=alive(c)
    if not h then return false,'Waiting for spawn' end
    local grabbed,pin=restrained(c)
    if grabbed>0 or pin~='None' or burning(c)>0 or h.Sit or h.FloorMaterial==Enum.Material.Air then return false,'Player cannot heal safely' end
    if c==character and lastHealth and h.Health<lastHealth-0.05 then return false,'Damage received; release treatment immediately' end
    if os.clock()-lastDamageAt<2 then return false,'Recent damage; escape before healing' end
    local aura=env.GBKillAura
    if aura and aura.attackInProgress then return false,'Finishing melee action' end
    return safeArea(c,r.Position)
end
function state.isReceivingHeal()
    local c=player.Character
    return active() and c and c:FindFirstChild('HealCancelControl')~=nil or false
end
function state.shouldHold()
    local _,r=alive(player.Character)
    local sh,sr=alive(acceptedSurgeon)
    local pending=os.clock()-acceptedAt<state.treatmentGrace and sh~=nil and r~=nil and (sr.Position-r.Position).Magnitude<=12
    return r~=nil and (pending or (state.isReceivingHeal() and nearbyMate(r,12,true)~=nil)) and state.safeToHeal() or false
end
-- Navigation owns the route, floor checks and emergency avoidance. Never chase
-- a running surgeon or a surgeon surrounded by enemies just to obtain a heal.
function state.recoveryGoal()
    state.recoverySurgeon=nil
    local c=player.Character;local h,r=alive(c)
    if not h or h.Health/math.max(h.MaxHealth,1)>0.55 or not state.safeToHeal() then return end
    local best,bestDistance
    for _,mate in ipairs(Players:GetPlayers()) do
        local mc=mate.Character;local mh,mr=alive(mc)
        if friendly(mate) and mh and mc:GetAttribute('CurrentClass')=='Surgeon' then
            local distance=(mr.Position-r.Position).Magnitude
            local grabbed,pin=restrained(mc)
            if distance<=65 and math.abs(mr.Position.Y-r.Position.Y)<6 and grabbed==0 and pin=='None'
                and burning(mc)==0 and (not mr.AssemblyLinearVelocity or mr.AssemblyLinearVelocity.Magnitude<4)
                and safeArea(c,mr.Position) and (not bestDistance or distance<bestDistance) then
                best=mr;bestDistance=distance;state.recoverySurgeon=mate.Name
            end
        end
    end
    if best then
        local dx,dz=r.Position.X-best.Position.X,r.Position.Z-best.Position.Z
        local distance=math.sqrt(dx*dx+dz*dz)
        if distance<0.1 then dx,dz,distance=1,0,1 end
        return Vector3.new(best.Position.X+dx/distance*4,best.Position.Y,best.Position.Z+dz/distance*4)
    end
end
local function queueThanks(reason)
    for _,entry in ipairs(pendingThanks) do if entry.reason==reason then return end end
    if #pendingThanks<3 then pendingThanks[#pendingThanks+1]={reason=reason,at=os.clock()} end
end
local function voice(kind,message)
    local h=alive(player.Character)
    local remote=player.Character and player.Character:FindFirstChild('TriggerVoice')
    if not h or not remote or not remote:IsA('RemoteEvent') or os.clock()-lastVoice<4 then return false end
    remote:FireServer(kind,message);lastVoice=os.clock();return true
end
local function findAttacker(r)
    local zombies=workspace:FindFirstChild('Zombies')
    if zombies then
        for _,agent in ipairs(zombies:GetChildren()) do
            local h,zr=alive(agent);local phase=agent:FindFirstChild('State')
            if h and phase and (phase.Value=='Grab' or phase.Value=='Tackle' or phase.Value=='Impale') and (zr.Position-r.Position).Magnitude<7 then return agent end
        end
    end
end
local function tick()
    if not active() then state.status='Paused';return end
    local c=player.Character;local h,r=alive(c)
    if not h then state.status='Waiting for spawn';return end
    local grabbed,pin=restrained(c);local burn=burning(c)
    if character~=c then
        character=c;lastHealth=h.Health;lastGrabbed=grabbed;lastPin=pin;lastBurning=burn
        acceptedAt=-math.huge;acceptedSurgeon=nil;lastDamageAt=-math.huge;lastAttacker=nil;offerSeen=nil;thankedHeal=false;pendingThanks={};hadFire=burn>=2
        lastBlessingRequest=-math.huge
    end
    local now=os.clock()
    if h.Health<lastHealth-0.05 then lastDamageAt=now;state.damageReleases=(state.damageReleases or 0)+1 end
    local receiving=c:FindFirstChild('HealCancelControl')~=nil
    if h.Health>lastHealth+0.05 and not thankedHeal and (receiving or now-acceptedAt<30)
        and nearbyMate(r,12,true) then queueThanks('healing');thankedHeal=true end
    if not receiving and now-acceptedAt>=30 then thankedHeal=false end
    if grabbed>0 or pin~='None' then lastAttacker=findAttacker(r) or lastAttacker end
    if (lastGrabbed>0 or lastPin~='None') and grabbed==0 and pin=='None' and nearbyMate(r,14) then
        local ah=lastAttacker and lastAttacker:FindFirstChildOfClass('Humanoid')
        local phase=lastAttacker and lastAttacker:FindFirstChild('State')
        if lastAttacker and (not lastAttacker.Parent or not ah or ah.Health<=0 or (phase and phase.Value~='Grab' and phase.Value~='Tackle' and phase.Value~='Impale')) then queueThanks('grab rescue') end
        lastAttacker=nil
    end
    if burn>=2 then hadFire=true end
    if hadFire and burn==0 then
        if nearbyMate(r,15,false,true) then queueThanks('fire rescue') end
        hadFire=false
    end
    lastHealth=h.Health;lastGrabbed=grabbed;lastPin=pin;lastBurning=burn
    local infection=state.infectionPercent();state.infection=infection
    -- A voice request needs no movement or treatment hold. In particular,
    -- full HP and mobile's disabled infection HUD must not suppress it.
    if infection and infection>=state.blessingThreshold and now-lastBlessingRequest>=45
        and grabbed==0 and pin=='None' then
        if voice('CalloutClass','Chaplain') then
            lastBlessingRequest=now;state.chaplainCalls+=1;state.status='Requested a chaplain blessing';return
        end
    end
    if #pendingThanks>0 and grabbed==0 and pin=='None' then
        local entry=pendingThanks[1]
        if now-entry.at>30 then table.remove(pendingThanks,1)
        elseif voice('CalloutGeneral','Thanks') then
            state.thanksSent+=1;state.lastThanksReason=entry.reason;table.remove(pendingThanks,1)
        end
    end
    if receiving then state.status=state.safeToHeal() and 'Receiving heal; holding position' or 'Healing danger; movement released';return end
    if not promptModule then
        local client=game.ReplicatedStorage:FindFirstChild('Client')
        local modules=client and client:FindFirstChild('Modules')
        local module=modules and modules:FindFirstChild('CallForLocalPrompt')
        if module then local ok,value=pcall(require,module);if ok then promptModule=value end end
    end
    local prompt=promptModule and promptModule.CurrentPrompt
    local target=promptModule and promptModule.Target
    local event=promptModule and promptModule.TargetEvent
    local th,tr=alive(target)
    local mate=target and Players:GetPlayerFromCharacter(target)
    if prompt and prompt.Enabled and prompt~=offerSeen and th and tr and mate and friendly(mate)
        and target:GetAttribute('CurrentClass')=='Surgeon' and (tr.Position-r.Position).Magnitude<=6.5
        and event and event:IsA('RemoteEvent') and event:IsDescendantOf(target)
        and h.Health<h.MaxHealth and state.safeToHeal() then
        -- Match the ordinary proximity prompt's AcceptRequest and cleanup path.
        event:FireServer('AcceptRequest',h);promptModule:Clear()
        offerSeen=prompt;acceptedAt=now;acceptedSurgeon=target;thankedHeal=false;state.acceptedOffers+=1;state.status='Surgeon offer accepted';return
    end
    if h.Health/math.max(h.MaxHealth,1)<=0.35 and now-lastRequest>=45 and now-acceptedAt>=10 and grabbed==0 and pin=='None' then
        if voice('CalloutClass','Surgeon') then lastRequest=now;state.surgeonCalls+=1;state.status='Requested a surgeon';return end
    end
    state.status=prompt and 'Waiting for safe surgeon offer' or 'Watching for team assistance'
end
function state.destroy()
    state.enabled=false
    if connection then connection:Disconnect() end
    if env.GBTeamCare==state then env.GBTeamCare=nil end
end
state.tick=tick
connection=game:GetService('RunService').Heartbeat:Connect(function(dt)
    elapsed+=dt;if elapsed<0.1 then return end;elapsed=0
    local ok,err=pcall(tick)
    if not ok then state.lastError=tostring(err);state.status='Error' end
end)
return state
]====]
-- END PART gb_team_care.lua
-- BEGIN PART gb_builder.lua
parts.builder=[====[-- Short construction bursts. The Endless controller schedules automatic work.
-- BEGIN CHOKE GEOMETRY
local Chokes=(function()
-- Geometry only: a nearby building is not proof of a useful choke.
local Chokes={}
local function horizontal(v) return Vector3.new(v.X,0,v.Z) end
function Chokes.inspect(point,forward,world)
    forward=horizontal(forward)
    if forward.Magnitude<.1 then return nil,'no approach direction' end
    forward=forward.Unit
    local right=Vector3.new(-forward.Z,0,forward.X)
    local floor=world.floor(point)
    if not floor or floor.Normal.Y<.85 then return nil,'no level passage floor' end
    local center=Vector3.new(point.X,floor.Position.Y,point.Z)
    local distances,parts={},{}
    for index,sign in {-1,1} do
        local far,part=0,nil
        for _,height in {1.5,3.8} do
            local hit=world.ray(center+Vector3.new(0,height,0),right*sign*24)
            if not hit or math.abs(hit.Normal.Y)>.35 or math.abs(hit.Normal:Dot(right))<.6 then return nil,'open or low end' end
            if hit.Distance>far then far=hit.Distance;part=hit.Instance end
        end
        distances[index]=far;parts[index]=part
        -- A freestanding post is not a choke. The map wall must continue
        -- laterally past the proposed end, at both body and head height.
        for _,outward in {1.5,4,7} do
            for _,height in {1.5,3.8} do
                local outside=center+right*sign*(far+outward)+Vector3.new(0,height,0)
                if not world.solid(outside,Vector3.new(.8,.9,2)) then return nil,'walk-around end' end
            end
        end
    end
    local left,rightDistance=distances[1],distances[2]
    local width=left+rightDistance
    if width<3.5 or width>24 then return nil,'passage too narrow or wide' end
    local midpoint=center+right*((rightDistance-left)/2)
    for step=0,math.ceil(width/2) do
        local x=-width/2+.6+(width-1.2)*step/math.max(1,math.ceil(width/2))
        local at=midpoint+right*x
        local support=world.floor(at)
        if not support or support.Normal.Y<.85 or math.abs(support.Position.Y-center.Y)>1.2 then return nil,'broken passage floor' end
    end
    for _,sign in {-1,1} do
        local at=midpoint+forward*sign*4
        local support=world.floor(at)
        if not support or support.Normal.Y<.85 or math.abs(support.Position.Y-center.Y)>2
            or world.solid(at+Vector3.new(0,2.5,0),Vector3.new(1.6,3,1.6)) then return nil,'dead-end or obstructed passage' end
    end
    return {center=midpoint,forward=forward,right=right,width=width,left=-width/2,rightEdge=width/2,
        leftWall=parts[1],rightWall=parts[2]}
end

function Chokes.gaps(left,right,intervals)
    local ordered={}
    for _,span in intervals do
        if span[2]>left and span[1]<right then ordered[#ordered+1]={math.max(left,span[1]),math.min(right,span[2])} end
    end
    table.sort(ordered,function(a,b) return a[1]<b[1] end)
    local result,cursor={},left
    for _,span in ordered do
        if span[1]>cursor then result[#result+1]={cursor,span[1]} end
        cursor=math.max(cursor,span[2])
    end
    if cursor<right then result[#result+1]={cursor,right} end
    return result
end

function Chokes.fill(gap,kinds,capacity)
    local width=gap[2]-gap[1]
    if width<=.75 then return {} end
    local stake,barricade=kinds.Stakes,kinds.Barricade
    local best,score
    for stakes=0,math.min(capacity,6) do
        for walls=0,math.min(capacity-stakes,6) do
            local n=stakes+walls
            if n>0 and (stakes==0 or stake) and (walls==0 or barricade) then
                local occupied=stakes*(stake or 0)+walls*(barricade or 0)
                local space=(width-occupied)/(n+1)
                if space>=.18 and space<=.75 then
                    local cost=walls*1.5+n*.1+space*.05
                    if not score or cost<score then
                        best={stakes=stakes,walls=walls,space=space};score=cost
                    end
                end
            end
        end
    end
    if not best then return nil end
    local result,cursor={},gap[1]+best.space
    for _,entry in {{'Stakes',best.stakes},{'Barricade',best.walls}} do
        for _=1,entry[2] do
            local size=kinds[entry[1]]
            result[#result+1]={kind=entry[1],offset=cursor+size/2}
            cursor+=size+best.space
        end
    end
    return result
end
return Chokes

end)()
-- END CHOKE GEOMETRY
-- BEGIN CHOKE SITES
local ChokeSites=(function()
-- Private spawn-route survey, three approved maps only. Revalidate every candidate.
return {
["Hougoumont"]={
{routes=12,x=101.7507019,y=-163.7385406,z=-431.8083496,fz=0.7071068287,sources=8,fx=0.7071068287,width=12.72792196},
{routes=8,x=101.7507019,y=-163.7385406,z=-439.072876,fz=0.7071068287,sources=7,fx=0.7071068287,width=12.72792196},
{routes=5,x=79.2507019,y=-163.7385406,z=-523.2381592,fz=1,sources=5,fx=6.123234263e-17,width=8.999938965},
{routes=7,x=101.7507172,y=-163.7385406,z=-446.4663696,fz=-0.9842044711,sources=5,fx=0.1770354658,width=9.144411802},
{routes=6,x=101.7507019,y=-163.713028,z=-422.0811768,fz=-0.9842048883,sources=5,fx=0.177033335,width=9.144437075},
{routes=4,x=59.13446808,y=-163.6626892,z=-479.7602539,fz=0.1334636062,sources=4,fx=0.9910537601,width=9.333499908},
{routes=4,x=297.8783569,y=-159.9837036,z=-499.518219,fz=0.7071068287,sources=4,fx=-0.7071068287,width=22.48749781},
{routes=3,x=281.0950928,y=-160.3344727,z=-476.3106995,fz=0.7071068287,sources=3,fx=-0.7071068287,width=13.04323673},
{routes=3,x=286.1441956,y=-160.4433899,z=-481.4380493,fz=0.7071068287,sources=3,fx=-0.7071068287,width=13.2452184},
{routes=3,x=292.2573547,y=-160.0123138,z=-487.6459351,fz=0.7071068287,sources=3,fx=-0.7071068287,width=13.4897542},
{routes=3,x=263.8134155,y=-160.8179779,z=-417.9584351,fz=-0.9998188615,sources=3,fx=0.0190328341,width=13.54801702},
{routes=3,x=263.813385,y=-160.8299103,z=-399.9552002,fz=-0.9998189807,sources=3,fx=0.01902774908,width=13.54807615},
{routes=3,x=263.8134155,y=-160.8418884,z=-381.9520264,fz=-0.9998189211,sources=3,fx=0.01902803965,width=13.54807663},
{routes=3,x=263.813385,y=-160.8239288,z=-408.9568176,fz=-0.9998189807,sources=3,fx=0.01902774908,width=13.54807711},
{routes=3,x=263.8134155,y=-160.8358917,z=-390.9536133,fz=-0.9998188615,sources=3,fx=0.0190328341,width=13.54807758},
{routes=3,x=263.8134155,y=-160.8132172,z=-425.4471741,fz=-0.9938216209,sources=3,fx=0.1109886393,width=13.62976933},
{routes=3,x=263.8134155,y=-160.7783203,z=-434.5027466,fz=-0.9938217402,sources=3,fx=0.1109887064,width=13.62977219},
{routes=3,x=284.0198975,y=-160.3005066,z=-479.2166748,fz=-0.9459004998,sources=3,fx=0.324457109,width=14.59416103},
{routes=3,x=289.7932739,y=-160.4433899,z=-485.0108032,fz=1,sources=3,fx=6.123234263e-17,width=18.78982544},
{routes=3,x=295.8068848,y=-159.9672699,z=-491.1152039,fz=1,sources=3,fx=6.123234263e-17,width=19.12741089},
{routes=3,x=263.8134155,y=-160.8179779,z=-420.2216187,fz=0.7071068287,sources=3,fx=-0.7071068287,width=19.15631819},
{routes=3,x=263.8134155,y=-160.8132172,z=-427.6193848,fz=0.7071068287,sources=3,fx=-0.7071068287,width=19.15631914},
{routes=3,x=263.813385,y=-160.8338928,z=-392.068512,fz=0.7071068287,sources=3,fx=0.7071068287,width=19.1564045},
{routes=3,x=263.8134155,y=-160.8279114,z=-400.8956299,fz=0.7071068287,sources=3,fx=0.7071068287,width=19.1564045},
{routes=3,x=263.813385,y=-160.8159943,z=-418.5497437,fz=0.7071068287,sources=3,fx=0.7071068287,width=19.15640497},
{routes=3,x=263.813385,y=-160.8239288,z=-411.0520325,fz=0.7071068287,sources=3,fx=-0.7071068287,width=19.15640497},
{routes=3,x=263.813385,y=-160.8219452,z=-409.7226562,fz=0.7071068287,sources=3,fx=0.7071068287,width=19.15640497},
{routes=3,x=263.813385,y=-160.8358917,z=-392.7127686,fz=0.7071068287,sources=3,fx=-0.7071068287,width=19.15640545},
{routes=3,x=263.813385,y=-160.8299103,z=-401.8823853,fz=0.7071068287,sources=3,fx=-0.7071068287,width=19.15640545},
{routes=2,x=70.60831451,y=-163.7385254,z=-626.1133423,fz=0.9908232689,sources=2,fx=0.1351634711,width=10.38017488},
{routes=2,x=101.7506943,y=-163.7385406,z=-429.701355,fz=0.7071068287,sources=2,fx=-0.7071068287,width=12.72792196},
{routes=1,x=316.0834961,y=-159.8139038,z=-523.6970215,fz=0,sources=1,fx=1,width=5.579589844},
{routes=1,x=183.632019,y=-163.622879,z=-403.1352539,fz=-0.1179655343,sources=1,fx=0.9930177331,width=8.056219459},
{routes=1,x=252.9914551,y=-161.4534912,z=-502.5817261,fz=-0.003762740875,sources=1,fx=0.999992907,width=9.774147511},
{routes=1,x=279.9651489,y=-160.3342133,z=-502.5766907,fz=-0.003762013046,sources=1,fx=0.999992907,width=9.784187555},
{routes=1,x=270.9719543,y=-160.6489563,z=-502.5763245,fz=-0.003766202135,sources=1,fx=0.9999928474,width=9.784920216},
{routes=1,x=280.1091309,y=-160.2285461,z=-502.5765076,fz=0.7071068287,sources=1,fx=0.7071068287,width=13.83735085},
{routes=1,x=263.5587158,y=-161.13974,z=-500.7443848,fz=0.7071068287,sources=1,fx=-0.7071068287,width=19.01942015},
{routes=1,x=261.5024719,y=-160.9828033,z=-504.8722839,fz=0.7071068287,sources=1,fx=0.7071068287,width=20.3018055},
},
["Tyrolean Village"]={
{routes=4,x=-4.934047699,y=105.1795883,z=-27.91451263,fz=0.7071068287,sources=4,fx=0.7071068287,width=20.04078674},
{routes=1,x=5.452424049,y=106.6863022,z=-30.7478447,fz=0.7071068287,sources=1,fx=-0.7071068287,width=12.02690887},
{routes=2,x=-39.59573364,y=101.8917999,z=29.92980003,fz=0.7071068287,sources=1,fx=-0.7071068287,width=15.84777904},
{routes=2,x=-51.49998474,y=107,z=-93.75000763,fz=1,sources=1,fx=6.123234263e-17,width=23},
},
["Irrenanstalt Schwarzbach"]={
{routes=26,x=-890.1890869,y=200.6813202,z=-1523.457275,fz=0.9683696628,sources=23,fx=-0.2495198101,width=13.83249903},
{routes=26,x=-972.0412598,y=207.2001648,z=-1646.23291,fz=0,sources=23,fx=1,width=15.45532227},
{routes=26,x=-922.317627,y=198.9619904,z=-1609.393066,fz=0.7083531618,sources=23,fx=0.705858171,width=18.31614017},
{routes=26,x=-915.7155151,y=197.4854584,z=-1603.38562,fz=0.7083589435,sources=23,fx=0.7058525085,width=18.57112026},
{routes=26,x=-909.1152954,y=196.0093231,z=-1597.380005,fz=0.7083576918,sources=23,fx=0.705853641,width=18.82588434},
{routes=26,x=-902.5067139,y=194.531311,z=-1591.366821,fz=0.7083563209,sources=23,fx=0.7058549523,width=19.08099413},
{routes=26,x=-893.68573,y=192.5585327,z=-1583.340454,fz=0.7083588839,sources=23,fx=0.7058525085,width=19.42168665},
{routes=26,x=-873.5454102,y=189.2640839,z=-1565.457764,fz=0.7083566785,sources=23,fx=0.7058546543,width=19.53372526},
{routes=26,x=-887.0546875,y=191.0900421,z=-1577.306763,fz=0.7083522677,sources=23,fx=0.7058590055,width=19.67765903},
{routes=26,x=-973.5435181,y=207.3388672,z=-1646.390503,fz=0.7071068287,sources=23,fx=0.7071068287,width=19.7832377},
{routes=26,x=-880.4191284,y=190.1774445,z=-1571.268921,fz=0.7083569765,sources=23,fx=0.7058542967,width=19.93402123},
{routes=18,x=-1160.868408,y=203.4929047,z=-1464.747192,fz=1,sources=18,fx=6.123234263e-17,width=9.582519531},
{routes=36,x=-1153.722046,y=209.4931335,z=-1503.664185,fz=-0.999727428,sources=18,fx=0.02334508859,width=10.1112771},
{routes=18,x=-1152.974487,y=209.4931335,z=-1514.040649,fz=-0.9720036983,sources=18,fx=0.2349659353,width=10.5767343},
{routes=18,x=-1022.635193,y=208.7234497,z=-1640.539185,fz=0.7071068287,sources=18,fx=-0.7071068287,width=13.35186315},
{routes=36,x=-1080.044067,y=205.850708,z=-1529.598145,fz=0.01186564099,sources=18,fx=0.9999295473,width=23.57795525},
{routes=36,x=-1089.076904,y=205.850708,z=-1530.388428,fz=0,sources=18,fx=1,width=23.60180664},
{routes=5,x=-1073.21875,y=185.7011414,z=-1429.393799,fz=0.7071068287,sources=5,fx=-0.7071068287,width=17.17824125},
{routes=3,x=-858.2012329,y=198.8690186,z=-1511.496948,fz=-0.1269774735,sources=1,fx=-0.9919056296,width=6.806193829},
{routes=3,x=-876.2841187,y=199.8104706,z=-1511.742432,fz=-0.1269824058,sources=1,fx=-0.9919049144,width=17.4601841},
{routes=2,x=-891.1974487,y=200.8452454,z=-1505.030762,fz=-0.9200929999,sources=1,fx=0.39169994,width=17.76000857},
{routes=2,x=-890.7507324,y=200.33255,z=-1515.457642,fz=-0.8884988427,sources=1,fx=-0.4588787556,width=18.05228019},
{routes=3,x=-866.838623,y=199.3394775,z=-1514.736084,fz=-0.1269687861,sources=1,fx=-0.9919067025,width=18.41392422},
{routes=3,x=-869.6757202,y=199.4964752,z=-1513.466797,fz=0.7071068287,sources=1,fx=-0.7071068287,width=18.55136776},
},
}

end)()
-- END CHOKE SITES
local e=(type(getgenv)=='function' and getgenv()) or _G
if e.GBBuilder then e.GBBuilder.destroy() end
local p=game:GetService('Players').LocalPlayer
local s={running=false,stopped=false,status='Ready',attempts=0,placed=0,placedByKind={},completed=0,targetStructures=10,threatRange=30,workBurstSeconds=2,placementCooldown=2,revision='builder-3.0-group-chokes-only',requests=0,failedSites={},workFailures=setmetatable({},{__mode='k'}),completedSet=setmetatable({},{__mode='k'})}
e.GBBuilder=s
function s.threatDecision(t)
    local d=t.distance
    if type(d)~='number' or d~=d or d<=10 then return false,'Contact threat',false end
    local kind=t.kind or 'Normal';local phase=t.phase or ''
    local closing=math.max(0,t.closing or 0);local speed=t.speed or 0
    local fast=kind=='Fast' or kind=='Runner' or kind=='ViralRunner' or kind=='Cuirassier'
    if kind=='Barrel' or kind=='Bomber' then return d>math.max(35,closing*3+23),'Bomber clearance',false end
    if kind=='Igniter' then return d>math.max(30,closing*3+12),'Igniter clearance',false end
    local radius=fast and 50 or 30
    if d>=math.max(radius,closing*2.5+12) then return true,'Outside approach window',false end
    local charge=phase=='Charge' or phase=='BeginCharge' or phase=='Impale'
    if charge then return false,'Charging threat',false end
    if phase~='' and t.shielded and closing<3 and speed<5 and d>=(fast and 18 or 12) then
        return true,'Occupied behind healthy cover',true
    end
    if s.extendAlliedLines and kind=='Normal' and t.shielded and d>=20
        and closing<2 and speed<9 and (phase=='FollowPath' or phase=='PursueTarget') then
        return true,'Working behind healthy cover during the wave',true
    end
    local attack=phase=='Claw' or phase=='Attack' or phase=='AttackPlayer' or phase=='AttackStructure' or phase=='Grab' or phase=='Tackle'
    if attack and t.otherTarget and t.facingAway and closing<3 and speed<6 and d>=(fast and 20 or 16) then
        return true,'Occupied with teammate',true
    end
    if s.extendAlliedLines and kind=='Normal' and d>=18 and closing<1 and speed<4 then
        return true,'Slow zombie outside immediate work range',false
    end
    return false,'Unprotected approaching threat',false
end
function s.chokeSupported(left,right,width)
    if type(left)~='number' or type(right)~='number' or type(width)~='number' or width<=0 then return false end
    local half=width/2
    return left>=half-0.2 and right>=half-0.2 and left<=half+1.5 and right<=half+1.5
end
-- A useful barricade closes a lane at both ends. One nearby wall is not
-- enough: an open end lets zombies walk around the structure.
function s.endsSupported(left,right,maxGap)
    maxGap=tonumber(maxGap) or 3.5
    return type(left)=='number' and type(right)=='number'
        and left>=0 and right>=0 and left<=maxGap and right<=maxGap
end
function s.alignedExtension(at,size,other,otherSize)
    local base=at.Position.Y-size.Y/2
    local otherBase=other.Position.Y-otherSize.Y/2
    if math.abs(base-otherBase)>0.75 or math.abs(at.RightVector:Dot(other.RightVector))<0.98 then return false end
    local delta=other.Position-at.Position
    local gap=math.abs(delta:Dot(at.RightVector))-(size.X+otherSize.X)/2
    return gap>=0.15 and gap<=1.1 and math.abs(delta:Dot(at.LookVector))<=math.min(size.Z,otherSize.Z)*0.25
end
-- Horizontal separating-axis test; model decoration is not the placement footprint.
function s.footprintsOverlap(a,asize,b,bsize)
    if math.abs(a.Position.Y-b.Position.Y)>(asize.Y+bsize.Y)/2 then return false end
    local delta=b.Position-a.Position
    for _,axis in {a.RightVector,a.LookVector,b.RightVector,b.LookVector} do
        local ar=math.abs(axis:Dot(a.RightVector))*asize.X/2+math.abs(axis:Dot(a.LookVector))*asize.Z/2
        local br=math.abs(axis:Dot(b.RightVector))*bsize.X/2+math.abs(axis:Dot(b.LookVector))*bsize.Z/2
        if math.abs(delta:Dot(axis))>=ar+br+0.15 then return false end
    end
    return true
end
function s.coverageOverlaps(a,asize,b,bsize) return s.footprintsOverlap(a,asize,b,bsize) end
function s.defendedNormal(at,mates,fallback)
    local vote,nearest,nearestSide=0,math.huge,nil
    for _,mate in mates do
        local delta=mate-at.Position
        local side=delta:Dot(at.LookVector)
        if math.abs(side)>0.75 and delta.Magnitude<35 then
            vote+=(side>0 and 1 or -1)/math.max(1,delta.Magnitude/12)
            if delta.Magnitude<nearest then nearest=delta.Magnitude;nearestSide=side end
        end
    end
    if math.abs(vote)<0.01 then vote=nearestSide or (fallback-at.Position):Dot(at.LookVector) end
    return at.LookVector*(vote>=0 and 1 or -1)
end
local function footprint(building)
    local bound=building:FindFirstChild('Bound')
    if bound and bound:IsA('BasePart') then return bound.CFrame,bound.Size end
    return building:GetBoundingBox()
end
local function coverage(building)
    local hit=building:FindFirstChild('Hitbox')
    if hit and hit:IsA('BasePart') then return hit.CFrame,hit.Size end
    return footprint(building)
end
function s.capacity()
    local own,total,full,built=0,0,0,0;local kinds={}
    for _,folder in workspace.Buildings:GetChildren() do
        for _,building in folder:GetChildren() do
            local health=building.FindFirstChild and building:FindFirstChild('BuildingHealth')
            if building:HasTag('Building') or (health and health.Value>0) then
                total+=1
                if folder.Name==tostring(p.UserId) then
                    own+=1;local kind=building.Name or 'Unknown';kinds[kind]=(kinds[kind] or 0)+1
                    local maximum=health and (health:GetAttribute('MaxHealth') or building:GetAttribute('MaxHealth'))
                    if type(maximum)=='number' and health.Value>=maximum then full+=1;s.completedSet[building]=true end
                    if health and health.Value>0 and s.completedSet[building] then built+=1 end
                end
            end
        end
    end
    s.ownStructures=own;s.serverStructures=total
    s.remainingStructures=math.max(0,s.targetStructures-own)
    s.ownByKind=kinds
    s.fullHealthStructures=full;s.completedOwned=built;s.unfinishedStructures=own-built;s.damagedStructures=math.max(0,built-full)
    return own,total
end
local function buildingAt(part)
    while part and part~=workspace.Buildings do
        if part:FindFirstChild('BuildingHealth') then return part end
        part=part.Parent
    end
end
local function failedNear(position,kind)
    for i=#s.failedSites,1,-1 do
        local failure=s.failedSites[i]
        if os.clock()-failure.time>(failure.seconds or 30) then table.remove(s.failedSites,i)
        elseif (not kind or not failure.kind or kind==failure.kind) and (failure.position-position).Magnitude<(failure.radius or 6) then return true end
    end
    return false
end
local function rememberFailure(position,seconds,radius,kind)
    s.failedSites[#s.failedSites+1]={position=position,time=os.clock(),seconds=seconds or 30,radius=radius or 6,kind=kind}
    if #s.failedSites>12 then table.remove(s.failedSites,1) end
    s.plannedSite=nil
end
function s.failurePause(reason)
    reason=tostring(reason):lower()
    if reason:find('teammate in placement',1,true) then return 2,2 end
    for _,transient in {'threat','restrained','grounded and stationary','melee swing','team left','controller did not become ready','treatment','health too low','cap reached'} do
        if reason:find(transient,1,true) then return nil end
    end
    return 30,6
end
function s.rejectSite(reason)
    if s.plannedSite then rememberFailure(s.plannedSite.walk) end
    s.lastSiteReject=reason;s.status='Seeking another team-wall extension'
end
local controller,monitorConnection,fuseConnection,siteProbe
local quietSince,quietSite,lastAction,lastPlacement=nil,nil,-math.huge,-math.huge
local function teamNear(position)
    local count=0
    for _,mate in game.Players:GetPlayers() do
        local mc=mate~=p and mate.Character;local mh=mc and mc:FindFirstChildOfClass('Humanoid');local mr=mc and mc:FindFirstChild('HumanoidRootPart')
        if mh and mh.Health>0 and mr and (p.Neutral or mate.Team==p.Team)
            and math.abs(mr.Position.Y-position.Y)<4 and (mr.Position-position).Magnitude<18 then count+=1 end
    end
    return count
end
function s.atSite(position)
    if not s.plannedSite then return false end
    local delta=s.plannedSite.walk-position
    return delta.X*delta.X+delta.Z*delta.Z<0.45*0.45 and math.abs(delta.Y)<1.75
end
function s.retreatExits(position,at,size,baseY,ghost)
    local c=p.Character
    local rays=RaycastParams.new();rays.FilterType=Enum.RaycastFilterType.Exclude
    rays.FilterDescendantsInstances={c,workspace.CurrentCamera,workspace.Zombies,ghost}
    rays.RespectCanCollide=true;rays.IgnoreWater=true
    local floors=RaycastParams.new();floors.FilterType=Enum.RaycastFilterType.Exclude
    floors.FilterDescendantsInstances={c,workspace.CurrentCamera,workspace.Zombies,workspace.Buildings}
    floors.RespectCanCollide=true;floors.IgnoreWater=true
    local away=position-at.Position;away=Vector3.new(away.X,0,away.Z)
    if away.Magnitude<0.1 then return 0 end
    local exits=0
    local directions={at.RightVector,-at.RightVector,away.Unit}
    if s.extendAlliedLines then
        -- A clear exit can run diagonally past a cart or wall end.
        for _,side in {-1,1} do
            for _,amount in {0.6,1.4} do
                local diagonal=away.Unit+at.RightVector*side*amount
                if diagonal.Magnitude>0.1 then directions[#directions+1]=diagonal.Unit end
            end
        end
    end
    local paths={}
    for _,direction in directions do
        paths[#paths+1]={delta=direction*6,steps=6}
        if s.extendAlliedLines then paths[#paths+1]={delta=direction*4,steps=4} end
    end
    for _,path in paths do
        local delta=path.delta
        local supported=not workspace:Blockcast(CFrame.new(position),Vector3.new(2,3,2),delta,rays)
        if supported then
            local function clearance(point)
                local offset=point-at.Position
                return math.max(math.abs(offset:Dot(at.RightVector))-size.X/2,
                    math.abs(offset:Dot(at.LookVector))-size.Z/2)
            end
            local initialClearance=clearance(position)
            local previousClearance=initialClearance
            local standingFloor=s.extendAlliedLines and workspace:Raycast(position,Vector3.new(0,-5,0),floors)
            local previousFloor=standingFloor and standingFloor.Position.Y or baseY
            for step=1,path.steps do
                local point=position+delta*(step/path.steps)
                local gap=clearance(point)
                -- If the stance is just inside the padding, accept only a
                -- retreat that immediately moves away from the real footprint.
                local backingOut=s.extendAlliedLines and initialClearance>=0 and initialClearance<1
                    and step==1 and gap>previousClearance
                if gap<1 and not backingOut then supported=false;break end
                previousClearance=gap
                local floor=workspace:Raycast(point,Vector3.new(0,-5,0),floors)
                if not floor or floor.Normal.Y<0.78 or math.abs(floor.Position.Y-previousFloor)>1.6 then supported=false;break end
                if s.extendAlliedLines then previousFloor=floor.Position.Y end
            end
        end
        if supported then exits+=1 end
    end
    return exits
end
local fuseBodies=setmetatable({},{__mode='k'})
local fireCache,lastFireScan={},-math.huge
-- Fused bomber bodies can remain lethal after their Humanoid dies. Team care
-- uses this same observed-event cache instead of relying only on live enemies.
function s.fuseHazard(position)
    local now=os.clock()
    for body,litAt in pairs(fuseBodies) do
        if now-litAt>6 or not body.Parent then fuseBodies[body]=nil
        elseif (body:GetPivot().Position-position).Magnitude<35 then return true end
    end
    return false
end
local function cancelGhost()
    if controller then
        controller:deactivate()
        if controller.ghostBuilding then controller.ghostBuilding:Destroy();controller.ghostBuilding=nil end
        controller.selectedBuilding=nil;controller.selectedSpot=nil;controller.allowed=false
    end
end
function s.destroy()
    s.stopped=true;s.preparing=false;cancelGhost()
    if s.chokePlanner then s.chokePlanner.destroy() end
    if siteProbe then siteProbe:Destroy();siteProbe=nil end
    if monitorConnection then monitorConnection:Disconnect() end
    if fuseConnection then fuseConnection:Disconnect() end
    if s.releaseHammer then s.releaseHammer() end
    s.status='Stopped'
end
local function safe(c,h,r,allowMoving)
    if s.stopped or p.Character~=c or h.Health<=0 then return false,'No living character' end
    if s.activePredicate and not s.activePredicate() then return false,'Runner inactive' end
    local navigation=e.GBEndlessNavigation
    if s.extendAlliedLines and navigation and navigation.escapeNow then
        return false,'Breaking off construction to escape'
    end
    local values=c:FindFirstChild('UserStates')
    local grab=values and values:FindFirstChild('Grabbed');local pin=values and values:FindFirstChild('Pin')
    if grab and grab.Value>0 or pin and pin.Value~='None' then return false,'Player restrained' end
    local aura=e.GBKillAura
    if aura and (aura.attackInProgress or (aura.isActionBusy and aura.isActionBusy())) then return false,'Melee swing in progress' end
    local care=e.GBTeamCare
    if care and (care.isReceivingHeal() or care.shouldHold()) then return false,'Yielding to surgeon treatment' end
    if h.Health<60 then return false,'Health too low for construction' end
    local now=os.clock()
    if s.fuseHazard(r.Position) then return false,'Lit bomber fuse nearby' end
    if now-lastFireScan>1 then
        lastFireScan=now;fireCache={}
        for _,fire in workspace:QueryDescendants('Fire[Enabled = true]') do
            local part=fire:FindFirstAncestorWhichIsA('BasePart')
            if part and not part:IsDescendantOf(c) then
                local name=part:GetFullName():lower()
                if not name:find('torch',1,true) and not name:find('lantern',1,true) and not name:find('fuse',1,true) then fireCache[#fireCache+1]=part end
            end
        end
    end
    for _,part in fireCache do
        if part.Parent and (part.Position-r.Position).Magnitude<12+part.Size.Magnitude/2 then return false,'Fire nearby' end
    end
    for _,fire in game.CollectionService:GetTagged('Fire') do
        if fire:IsA('BasePart') and fire:IsDescendantOf(workspace) and (fire.Position-r.Position).Magnitude<12+fire.Size.Magnitude/2 then return false,'Fire nearby' end
    end
    if h.FloorMaterial==Enum.Material.Air or h.Sit or (not allowMoving and r.AssemblyLinearVelocity.Magnitude>2) then return false,'Must be grounded and stationary' end
    local zombies=workspace:FindFirstChild('Zombies')
    local occupied={};local occupiedCount=0
    local mates,ignore={},{c,workspace.CurrentCamera,zombies}
    for _,mate in game.Players:GetPlayers() do
        local mc=mate~=p and mate.Character;local mh=mc and mc:FindFirstChildOfClass('Humanoid');local mr=mc and mc:FindFirstChild('HumanoidRootPart')
        if mc then ignore[#ignore+1]=mc end
        if mh and mh.Health>0 and mr and (p.Neutral or mate.Team==p.Team) then mates[#mates+1]=mr.Position end
    end
    local rays=RaycastParams.new();rays.FilterType=Enum.RaycastFilterType.Exclude
    rays.FilterDescendantsInstances=ignore;rays.RespectCanCollide=true;rays.IgnoreWater=true
    local laneDistance=math.huge
    if zombies then
        for _,z in zombies:GetChildren() do
            local zh=z:FindFirstChildOfClass('Humanoid');local zr=z:FindFirstChild('HumanoidRootPart')
            if zh and zh.Health>0 and zr then
                local delta=zr.Position-r.Position
                local kind=z.GetAttribute and z:GetAttribute('Type')
                if kind~='Barrel' and kind~='Bomber' and kind~='Igniter' and delta.Magnitude<math.min(140,laneDistance) and math.abs(delta.Y)<12 then
                    laneDistance=delta.Magnitude;s.lastLaneTarget=zr.Position;s.lastLaneAt=now
                end
                local velocity=zr.AssemblyLinearVelocity
                local closing=velocity and delta.Magnitude>0.1 and math.max(0,-velocity:Dot(delta.Unit)) or 0
                local phase=z:FindFirstChild('State');phase=phase and phase.Value or ''
                local shielded=false
                if workspace.Raycast and delta.Magnitude>10 and delta.Magnitude<60 then
                    local hit=workspace:Raycast(r.Position,delta,rays)
                    local building=hit and hit.Instance and buildingAt(hit.Instance)
                    local health=building and building:FindFirstChild('BuildingHealth')
                    local maximum=health and (health:GetAttribute('MaxHealth') or building:GetAttribute('MaxHealth'))
                    shielded=building and building.Name~='Caltrops' and type(maximum)=='number' and health.Value>=math.max(80,maximum*0.65) or false
                end
                local otherTarget=false
                for _,mate in mates do if (mate-zr.Position).Magnitude<math.min(7,delta.Magnitude-6) then otherTarget=true;break end end
                local facingAway=zr.CFrame and delta.Magnitude>0.1 and zr.CFrame.LookVector:Dot(-delta.Unit)<-0.2 or false
                local allowed,reason,isOccupied=s.threatDecision({kind=kind,distance=delta.Magnitude,closing=closing,
                    speed=velocity and velocity.Magnitude or 0,phase=phase,shielded=shielded,otherTarget=otherTarget,facingAway=facingAway})
                if not allowed then s.occupiedThreats={};s.opportunityReason=reason;return false,'Threat approaching; construction stopped early: '..reason end
                if isOccupied then occupied[z]=true;occupiedCount+=1 end
            end
        end
    end
    s.occupiedThreats=occupied;s.occupiedCount=occupiedCount
    s.opportunityReason=occupiedCount>0 and 'Short construction window while enemies are occupied' or 'Clear construction window'
    return true
end
function s.opportunityAt(position)
    local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local r=c and c:FindFirstChild('HumanoidRootPart')
    if not h or not r then return false,'No living character' end
    return safe(c,h,{Position=position,AssemblyLinearVelocity=r.AssemblyLinearVelocity},true)
end
function s.wantsBuild()
    if not (s.preparing or s.running or (s.plannedSite and os.clock()<s.plannedSite.expires)) then return false end
    return s.readyToHoldHammer()
end
function s.ready()
    local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local r=c and c:FindFirstChild('HumanoidRootPart')
    if not h or not r then return false,'No living character' end
    local settling=s.workingTarget and s.workOrigin and (r.Position-s.workOrigin).Magnitude<1.25
    return safe(c,h,r,settling)
end
function s.shouldHold()
    if s.preparing then return s.readyToHoldHammer() end
    return s.running and s.ready()
end
function s.readyToHoldHammer()
    local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local r=c and c:FindFirstChild('HumanoidRootPart')
    return h and r and safe(c,h,r,true) or false
end
function s.releaseHammer()
    if e.GBBuilder~=s then s.keepingHammer=false;return end
    if e.GBKillAura and e.GBKillAura.attackInProgress then return end
    -- A safe treatment owns equipment. In danger shouldHold releases this gate
    -- even if the game's treatment marker has not disappeared yet.
    if e.GBTeamCare and e.GBTeamCare.shouldHold() then s.keepingHammer=false;return end
    local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
    local held=c and c:FindFirstChild('Hammer')
    local axe=c and (c:FindFirstChild('Axe') or p.Backpack:FindFirstChild('Axe'))
    if held and h and h.Health>0 and axe then h:EquipTool(axe);s.combatHandoffs=(s.combatHandoffs or 0)+1 end
    s.keepingHammer=false
end
local function hammerController(hammer,c,unequipped)
    -- Arceus X does not expose filtergc. Never call an unsupported global;
    -- animations are optional and construction uses the Hammer RemoteEvent.
    if type(filtergc)~='function' then return nil end
    local ok,list=pcall(filtergc,'table',{Keys={'tool','equipped','player','NoBuildZones'}},false)
    if not ok or type(list)~='table' then return nil end
    for _,v in ipairs(list) do
        if v.player==p and v.tool==hammer and v.character==c and (v.equipped or unequipped) then return v end
    end
end
local function equipHammer(hammer,c,h,r)
    s.keepingHammer=true
    if hammer.Parent~=c then h:EquipTool(hammer) end
    local began=os.clock()
    repeat
        local ready,why=safe(c,h,r);assert(ready,why)
        local owner=hammer.Parent==c and hammerController(hammer,c)
        if owner then s.equipWait=os.clock()-began;return owner end
        if hammer.Parent==c and type(filtergc)~='function' then
            s.equipWait=os.clock()-began;return nil
        end
        assert(os.clock()-began<1.5,'Hammer controller did not become ready')
        task.wait(0.05)
    until false
end
local function siteClear(at,size,c)
    if not siteProbe or not siteProbe:IsDescendantOf(workspace) then
        if siteProbe then siteProbe:Destroy() end
        siteProbe=Instance.new('Part');siteProbe.Name='__GBBuildSiteProbe'
        siteProbe.Anchored=true;siteProbe.CanCollide=false;siteProbe.CanTouch=false;siteProbe.CanQuery=false;siteProbe.Transparency=1
        siteProbe.Parent=workspace.CurrentCamera or workspace
    end
    siteProbe.Size=size;siteProbe.CFrame=at
    local overlap=OverlapParams.new();overlap.FilterType=Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances={c,workspace.CurrentCamera,workspace.Zombies,workspace.Buildings,siteProbe}
    for _,part in workspace:GetPartsInPart(siteProbe,overlap) do
        if part.CanCollide and not part:GetAttribute('IgnoreBuild') then return false,part:GetFullName() end
    end
    return true
end
-- BEGIN CHOKE PLANNER
local ChokePlanner=(function()
return function(s,p,e,H,Chokes,Atlas)
    local planner={}
    local context,contextAt,contextCharacter,contextMap
    local probe,scanTicket,scanning,lastScan= nil,0,false,-math.huge
    local selectedAt=-math.huge
    local routeCache={};local routeBusy=false;local routeTicket=0
    local function horizontal(v) return Vector3.new(v.X,0,v.Z) end
    local function worldFor(c)
        local map=workspace:GetAttribute('Map')
        if context and contextCharacter==c and contextMap==map and os.clock()-contextAt<1 then return context end
        contextAt=os.clock();contextCharacter=c;contextMap=map
        local ignore={c,workspace.CurrentCamera,workspace.Zombies,workspace.Buildings}
        for _,mate in game.Players:GetPlayers() do if mate.Character then ignore[#ignore+1]=mate.Character end end
        local rays=RaycastParams.new();rays.FilterType=Enum.RaycastFilterType.Exclude
        rays.FilterDescendantsInstances=ignore;rays.RespectCanCollide=true;rays.IgnoreWater=true
        local root=c and c:FindFirstChild('HumanoidRootPart')
        if root then rays.CollisionGroup=root.CollisionGroup end
        local overlap=OverlapParams.new();overlap.FilterType=Enum.RaycastFilterType.Exclude;overlap.FilterDescendantsInstances=ignore
        context={}
        function context.ray(at,delta) return workspace:Raycast(at,delta,rays) end
        function context.floor(at) return context.ray(at+Vector3.new(0,1.5,0),Vector3.new(0,-10,0)) end
        function context.solid(at,size)
            if not probe or not probe:IsDescendantOf(workspace) then
                probe=Instance.new('Part');probe.Name='__GBChokeQuery';probe.Anchored=true
                probe.CanCollide=false;probe.CanTouch=false;probe.CanQuery=false;probe.Transparency=1;probe.Parent=workspace.CurrentCamera
            end
            probe.CFrame=CFrame.new(at);probe.Size=size
            for _,part in workspace:GetPartsInPart(probe,overlap) do if part.CanCollide and part.Anchored then return true end end
            return false
        end
        context.rays=rays
        return context
    end
    function planner.inspect(point,forward)
        return Chokes.inspect(point,forward,worldFor(p.Character))
    end
    local function routeKey(at)
        return string.format('%.0f:%.0f:%.0f',at.X*2,at.Y*2,at.Z*2)
    end
    local function cachedRoute(at,root)
        local cached=routeCache[routeKey(at)]
        if cached and os.clock()-cached.time<8 and cached.character==p.Character
            and (cached.origin-root.Position).Magnitude<5 then return cached end
    end
    local function routeRejected(at,root)
        local cached=s.extendAlliedLines and cachedRoute(at,root)
        return cached and not cached.allowed
    end
    local function reachable(site,root)
        local key=routeKey(site.walk)
        local cached=cachedRoute(site.walk,root)
        if cached then site.accessVerified=cached.allowed;return cached.allowed end
        if routeBusy then return false end
        routeBusy=true;routeTicket+=1
        local ticket=routeTicket;local character=p.Character;local origin=root.Position
        s.chokeRouteStatus='checking ordinary walking access'
        task.spawn(function()
            local path
            local ok,allowed=pcall(function()
                path=game:GetService('PathfindingService'):CreatePath({AgentRadius=1.25,AgentHeight=5,AgentCanJump=false,AgentCanClimb=false,WaypointSpacing=3})
                path:ComputeAsync(origin,site.walk)
                local points=path.Status==Enum.PathStatus.Success and path:GetWaypoints() or {}
                local routeEndsAtSite=#points>=2 and (points[#points].Position+Vector3.new(0,3,0)-site.walk).Magnitude<=4
                if not routeEndsAtSite then
                    -- Navmesh can omit short approaches beside barricades.
                    -- Check the direct segment with the same swept clearance
                    -- and floor samples used for ordinary waypoints.
                    if not s.extendAlliedLines or (site.walk-origin).Magnitude>12 then return false end
                    points={}
                end
                -- The navmesh may stop short of the hammer stance. Validate
                -- the remaining segment instead of certifying only its endpoint.
                points[#points+1]={Position=site.walk-Vector3.new(0,3,0)}
                local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Exclude
                local ignore={character,workspace.Zombies,workspace.CurrentCamera}
                for _,mate in game.Players:GetPlayers() do if mate.Character then ignore[#ignore+1]=mate.Character end end
                params.FilterDescendantsInstances=ignore;params.RespectCanCollide=true;params.IgnoreWater=true;params.CollisionGroup=root.CollisionGroup
                local last=origin
                for _,point in points do
                    if point.Action==Enum.PathWaypointAction.Jump then return false end
                    local goal=point.Position+Vector3.new(0,3,0)
                    local delta=goal-last
                    local steps=math.max(1,math.ceil(delta.Magnitude/1.5))
                    if delta.Magnitude>50 then return false end
                    for step=1,steps do
                        local nextPoint=last+delta*(step/steps)
                        local before=last+delta*((step-1)/steps)
                        if delta.Magnitude>0.01 and workspace:Blockcast(CFrame.new(before),Vector3.new(2,3,2),nextPoint-before,params) then return false end
                        local floor=workspace:Raycast(nextPoint+Vector3.new(0,1,0),Vector3.new(0,-6,0),params)
                        if not floor or floor.Normal.Y<.75 or math.abs(nextPoint.Y-floor.Position.Y-3)>2 then return false end
                    end
                    last=goal
                end
                return true
            end)
            if path then pcall(function() path:Destroy() end) end
            if ticket==routeTicket then
                routeBusy=false
                if p.Character==character then
                    routeCache[key]={time=os.clock(),character=character,origin=origin,allowed=ok and allowed}
                    s.chokeRouteStatus=ok and allowed and 'ordinary walking route verified' or 'no verified walking route'
                    if not ok or not allowed then
                        if s.extendAlliedLines then
                            if s.plannedSite==site then s.plannedSite=nil end
                            s.nextSiteCheck=nil
                        else H.rejectRoute(site.walk) end
                    end
                end
            end
        end)
        return false
    end
    local function addCandidate(found,source)
        if not found then return end
        local candidates=s.chokeCandidates
        for _,before in candidates do
            if (before.center-found.center).Magnitude<7 and math.abs(before.forward:Dot(found.forward))>.9 then
                before.sources=math.max(before.sources or 0,source or 1);return
            end
        end
        if #candidates<100 then
            found.sources=source or 1;candidates[#candidates+1]=found
        end
    end
    function planner.refresh(defender)
        local map=workspace:GetAttribute('Map')
        if s.chokeMap~=map then
            s.chokeMap=map;s.chokeCandidates={};lastScan=-math.huge;scanTicket+=1;scanning=false
            routeCache={};routeTicket+=1;routeBusy=false;s.activeChoke=nil;s.plannedSite=nil
            for _,row in Atlas[map] or {} do
                addCandidate({center=Vector3.new(row.x,row.y,row.z),forward=Vector3.new(row.fx,0,row.fz),width=row.width},row.sources)
            end
        end
        if scanning or os.clock()-lastScan<(e.GBMobileLowActive and 60 or 20) then return end
        local spawns=workspace:FindFirstChild('ZombieSpawns')
        local sources={}
        for _,part in spawns and spawns:GetChildren() or {} do
            if part:IsA('BasePart') then
                local duplicate=false
                for _,at in sources do if (at-part.Position).Magnitude<18 then duplicate=true;break end end
                if not duplicate then sources[#sources+1]=part.Position end
            end
        end
        if #sources==0 then return end
        lastScan=os.clock();scanning=true;scanTicket+=1
        local ticket=scanTicket;local character=p.Character
        s.chokeScanStatus='checking spawn approaches'
        task.spawn(function()
            local ok,why=pcall(function()
                local world=worldFor(character)
                for sourceIndex=1,math.min(#sources,e.GBMobileLowActive and 4 or 8) do
                    if ticket~=scanTicket or s.stopped or p.Character~=character or workspace:GetAttribute('Map')~=map then return end
                    local path=game:GetService('PathfindingService'):CreatePath({AgentRadius=1.25,AgentHeight=5,AgentCanJump=false,AgentCanClimb=false,WaypointSpacing=6})
                    local success=pcall(function() path:ComputeAsync(sources[sourceIndex]+Vector3.new(0,2,0),defender) end)
                    if success and path.Status==Enum.PathStatus.Success then
                        local points=path:GetWaypoints()
                        for i=2,#points do
                            local delta=points[i].Position-points[i-1].Position
                            if horizontal(delta).Magnitude>1 and math.abs(delta.Y)<3 then
                                local count=math.min(12,math.ceil(horizontal(delta).Magnitude/5))
                                for step=0,count-1 do
                                    local at=points[i-1].Position+delta*(step/count)
                                    addCandidate(Chokes.inspect(at,delta,world),1)
                                    for angle=0,3 do addCandidate(Chokes.inspect(at,Vector3.new(math.cos(angle*math.pi/4),0,math.sin(angle*math.pi/4)),world),1) end
                                end
                            end
                            if i%8==0 then task.wait() end
                        end
                    end
                    path:Destroy();task.wait()
                end
            end)
            if ticket==scanTicket then scanning=false;s.chokeScanStatus=ok and 'spawn approaches checked' or tostring(why) end
        end)
    end
    local function intervals(section,healths)
        local out,team={},0
        for _,health in healths do
            local building=health.Parent
            if building and building.Name~='Caltrops' and health.Value>0 then
                local at,size=H.footprint(building)
                local delta=at.Position-section.center
                if math.abs(delta.Y-size.Y/2-.8)<1.5 and math.abs(delta:Dot(section.forward))<.8 then
                    local half=(math.abs(at.RightVector:Dot(section.right))*size.X+math.abs(at.LookVector:Dot(section.right))*size.Z)/2
                    local x=delta:Dot(section.right)
                    out[#out+1]={x-half,x+half}
                    if building.Parent and building.Parent.Name~=tostring(p.UserId) then team+=1 end
                end
            end
        end
        return out,team
    end
    local function layout(section,kinds,healths,capacity)
        local covered,team=intervals(section,healths)
        local cells={}
        for _,gap in Chokes.gaps(section.left,section.rightEdge,covered) do
            local additions=Chokes.fill(gap,kinds,capacity-#cells)
            if not additions then return nil,team end
            for _,cell in additions do cells[#cells+1]=cell end
        end
        return cells,team
    end
    function planner.validate(at,size,standing,kind,site)
        if site and site.anchor then
            local anchor=site.anchor
            local health=anchor:FindFirstChild('BuildingHealth')
            if not anchor.Parent or not health or health.Value<=0 then return false,'Allied line is gone' end
            if not s.extendAlliedLines or not site.accessVerified then return false,'Verified reinforcement route required' end
            if (at.Position-site.center).Magnitude>0.65 then return false,'Placement drifted from allied line' end
            local cf,anchorSize=H.footprint(anchor)
            if s.footprintsOverlap(at,size,cf,anchorSize) then return false,'Placement overlaps allied barricade' end
            return true
        end
        local direction=site and site.choke and site.choke.forward or horizontal(at.Position-standing)
        local section,why=planner.inspect(at.Position,direction)
        if not section then return false,'Not a choke: '..tostring(why) end
        local half=(math.abs(at.RightVector:Dot(section.right))*size.X+math.abs(at.LookVector:Dot(section.right))*size.Z)/2
        local offset=(at.Position-section.center):Dot(section.right)
        if offset-half<section.left+.04 or offset+half>section.rightEdge-.04 then return false,'Footprint exceeds choke ends' end
        if site and site.choke and math.abs((at.Position-site.choke.center):Dot(site.choke.forward))>.75 then return false,'Placement drifted away from choke line' end
        if not site or not site.choke then return false,'Checked choke plan required' end
        if not site.accessVerified then return false,'Ordinary walking access has not been verified' end
        local mates={};local livingGroup=false
        for _,mate in game.Players:GetPlayers() do
            local c=mate~=p and mate.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local r=c and c:FindFirstChild('HumanoidRootPart')
            if h and h.Health>0 and r and (p.Neutral or mate.Team==p.Team) then
                livingGroup=true
                if math.abs(r.Position.Y-standing.Y)<4 then mates[#mates+1]=r.Position end
            end
        end
        if #mates>0 then
            local defended=s.defendedNormal(CFrame.lookAt(section.center,section.center+section.forward),mates,standing)
            if (standing-section.center):Dot(defended)<1 then return false,'Player is on exposed side of group choke' end
            local connected=false
            for _,mate in mates do if (mate-standing).Magnitude<24 and not worldFor(p.Character).ray(standing,mate-standing) then connected=true;break end end
            if not connected and (not s.extendAlliedLines or s.requireTeamCover) then return false,'Group left the checked choke' end
        elseif s.requireTeamCover or (livingGroup and not s.extendAlliedLines) then return false,'No group at the choke' end
        local own,total=s.capacity()
        local capacity=math.min(s.targetStructures-own,game.ReplicatedStorage.GameStates.Gameplay.UnlimitedBuilds.Value and 10 or 30-total)
        if site.segmentsRemaining and site.segmentsRemaining>capacity then return false,'Remaining slots cannot finish the choke plan' end
        s.lastChoke={center=section.center,width=section.width,forward=section.forward,purpose='closing a mapped passage'}
        return true,nil,section
    end
    function planner.siteGoal()
        local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local r=c and c:FindFirstChild('HumanoidRootPart')
        if not h or not r or s.running or s.preparing or not H.safe(c,h,r,true) then return end
        local own,total=s.capacity()
        if os.clock()-H.lastPlacement()<s.placementCooldown and (s.unfinishedStructures or 0)==0
            and not (s.plannedSite and s.plannedSite.work) then return end
        local mates,allMates={},{};local livingGroup=false
        for _,mate in game.Players:GetPlayers() do
            local mc=mate~=p and mate.Character;local mh=mc and mc:FindFirstChildOfClass('Humanoid');local mr=mc and mc:FindFirstChild('HumanoidRootPart')
            if mh and mh.Health>0 and mr and (p.Neutral or mate.Team==p.Team) then
                livingGroup=true
                allMates[#allMates+1]=mr.Position
                if math.abs(mr.Position.Y-r.Position.Y)<4 then mates[#mates+1]=mr.Position end
            end
        end
        if #mates==0 and (s.requireTeamCover or (livingGroup and not s.extendAlliedLines)) then s.plannedSite=nil;return end
        -- Reuse the living roster for all candidates. Cap the travel incentive
        -- so a large group cannot pull the builder across the map.
        local function supportBonus(at)
            if not s.extendAlliedLines then return 0 end
            local count=0
            for _,mate in allMates do
                if math.abs(mate.Y-at.Y)<4 and (mate-at).Magnitude<18 then
                    count+=1
                    if count==4 then break end
                end
            end
            return count*4
        end
        local defender=r.Position
        if #mates>0 then
            local nearest=math.huge
            for _,at in mates do if (at-r.Position).Magnitude<nearest then nearest=(at-r.Position).Magnitude;defender=at end end
        end
        planner.refresh(defender)
        local now=os.clock()
        if s.plannedSite and now<s.plannedSite.expires and s.plannedSite.choke
            and (s.plannedSite.anchor and s.plannedSite.anchor.Parent
                or planner.inspect(s.plannedSite.choke.center,s.plannedSite.choke.forward))
            and ((s.extendAlliedLines and not s.requireTeamCover) or #mates==0 or H.teamNear(s.plannedSite.walk)>0) and s.opportunityAt(s.plannedSite.walk) then
            local work=s.plannedSite.work
            local maximum=work and work.Parent and (work:GetAttribute('MaxHealth') or work.Parent:GetAttribute('MaxHealth'))
            if (not work and own<s.targetStructures and now-H.lastPlacement()>=s.placementCooldown)
                or (work and maximum and work.Value>0 and work.Value<maximum) then
                if reachable(s.plannedSite,r) then return s.plannedSite.walk end
                return
            end
        end
        s.plannedSite=nil
        if now-selectedAt<(e.GBMobileLowActive and 1.5 or .4) then return end
        selectedAt=now
        local hammer=c:FindFirstChild('Hammer') or p.Backpack:FindFirstChild('Hammer')
        local owner=hammer and H.hammerController(hammer,c,true)
        if not owner then return end
        local world=worldFor(c)
        local reference=world.floor(r.Position)
        if not reference then return end
        local rootHeight=math.clamp(r.Position.Y-reference.Position.Y,2,4)
        local healths=workspace.Buildings:QueryDescendants('#BuildingHealth')
        local profiles={}
        local function addProfile(section)
            if not section then return end
            for _,existing in profiles do
                if (existing.center-section.center).Magnitude<2.5
                    and math.abs(existing.forward:Dot(section.forward))>.9 then return end
            end
            profiles[#profiles+1]=section
        end
        for _,health in healths do
            local building=health.Parent
            if building and health.Value>0 and building.Name~='Caltrops' and (building:GetPivot().Position-defender).Magnitude<(s.extendAlliedLines and 48 or 32) then
                local pivot=building:GetPivot()
                local physical=H.footprint(building)
                local section=planner.inspect(physical.Position,pivot.LookVector)
                if section then
                    if s.extendAlliedLines and not s.completedSet[building] then
                        section.alliedLine=true
                    end
                    addProfile(section)
                    local defended=s.defendedNormal(
                        CFrame.lookAt(section.center,section.center+section.forward),mates,r.Position)
                    -- Check a second line on the team's side of the existing barricades.
                    for _,depth in s.extendAlliedLines and not s.completedSet[building] and {6,10} or {} do
                        local backup=planner.inspect(section.center+defended*depth,section.forward)
                        if backup and (backup.center-section.center):Dot(defended)>=4 then
                            backup.alliedLine=true
                            addProfile(backup)
                        end
                    end
                end
            end
        end
        for _,candidate in s.chokeCandidates or {} do
            if (candidate.center-defender).Magnitude<80 and math.abs(candidate.center.Y-reference.Position.Y)<4 then
                local section=planner.inspect(candidate.center,candidate.forward)
                if section then section.sources=candidate.sources;addProfile(section) end
            end
        end
        if s.extendAlliedLines then
            -- A cart or existing structure can obstruct one cross-section
            -- while leaving the same passage buildable a few studs away.
            for i=1,math.min(#profiles,4) do
                local base=profiles[i]
                local defended=s.defendedNormal(
                    CFrame.lookAt(base.center,base.center+base.forward),mates,r.Position)
                for _,offset in {3.5,7,11,-3.5,-7} do
                    local nearby=planner.inspect(base.center+defended*offset,base.forward)
                    if nearby then
                        nearby.alliedLine=base.alliedLine
                        nearby.sources=base.sources
                        addProfile(nearby)
                    end
                end
            end
        end
        s.siteCandidates=0;s.siteRejects={};s.chokeCount=#profiles
        local activeProfile
        local active=s.activeChoke
        if active and s.activeChokeMap==workspace:GetAttribute('Map') and (active.center-defender).Magnitude<24 then
            local current=planner.inspect(active.center,active.forward)
            if current then
                current.alliedLine=active.alliedLine
                activeProfile=current
                if s.extendAlliedLines then table.insert(profiles,1,current) else profiles={current} end
            end
        end
        local function reject(why) s.siteRejects[why]=(s.siteRejects[why] or 0)+1 end
        local best,cost,maintenance,maintenanceCost
        local function checkStanding(at,section,siteMates)
            local mates=siteMates or mates
            local maxRise=siteMates and 16 or (s.extendAlliedLines and 8 or 3)
            if math.abs(at.Y-r.Position.Y)>maxRise or (at-r.Position).Magnitude>90 then return nil,'different floor or too far' end
            local defended=s.defendedNormal(CFrame.lookAt(section.center,section.center+section.forward),mates,r.Position)
            if (at-section.center):Dot(defended)<1 then return nil,'standing point on enemy side' end
            if #mates>0 then
                local connected=false
                local range=s.extendAlliedLines and 32 or 24
                for _,mate in mates do if (mate-at).Magnitude<range and not world.ray(at,mate-at) then connected=true;break end end
                -- A teammate can be around a corner from the site. If they
                -- share our approach, the normal walking route check still
                -- has to certify the rest of the way to the site.
                if not connected and s.extendAlliedLines and (at-r.Position).Magnitude<16 then
                    for _,mate in mates do
                        if (mate-at).Magnitude<range and (mate-r.Position).Magnitude<18
                            and not world.ray(r.Position,mate-r.Position) then connected=true;break end
                    end
                end
                -- The walking-route check handles corners and walls after
                -- this nearby, same-floor support check.
                if not connected and s.extendAlliedLines then
                    for _,mate in mates do
                        if (mate-at).Magnitude<range then connected=true;break end
                    end
                end
                if not connected and (not s.extendAlliedLines or s.requireTeamCover) then
                    return nil,'no clear route to nearby teammate'
                end
            end
            if world.solid(at,Vector3.new(2,3,2)) then return nil,'standing space blocked' end
            return at
        end
        local function standingFor(spot,face,section,siteMates)
            local floor=world.floor(spot-face*rootHeight)
            if not floor or floor.Normal.Y<.85 then return nil,'no level standing floor' end
            local at=spot-face*(floor.Position.Y+rootHeight-spot.Y)
            floor=world.floor(at)
            if not floor or math.abs(floor.Position.Y-spot.Y)>1.5 then return nil,'standing floor differs from placement floor' end
            return checkStanding(Vector3.new(at.X,floor.Position.Y+rootHeight,at.Z),section,siteMates)
        end
        -- Help finish an existing choke before adding another segment.
        for _,health in healths do
            local building=health.Parent
            local maximum=building and (health:GetAttribute('MaxHealth') or building:GetAttribute('MaxHealth'))
            if building and building.Name~='Caltrops' and type(maximum)=='number' and health.Value>0 and health.Value<maximum
                and (not s.workFailures[health] or now-s.workFailures[health]>5) then
                local physical=H.footprint(building)
                local section=planner.inspect(physical.Position,building:GetPivot().LookVector)
                if section then
                    section.alliedLine=s.extendAlliedLines and not s.completedSet[building]
                    local defended=s.defendedNormal(CFrame.lookAt(section.center,section.center+section.forward),mates,r.Position)
                    local face=-defended
                    local at=standingFor(building:GetPivot().Position,face,section)
                    if not at and s.extendAlliedLines then
                        -- Hammer work can reach a barricade from the side without
                        -- using the exact stance required to place a new one.
                        for _,offset in {-2.5,2.5,-4,4} do
                            local point=physical.Position+defended*3+section.right*offset
                            local floor=world.floor(point)
                            if floor and floor.Normal.Y>=.85 then
                                local candidate=checkStanding(floor.Position+Vector3.new(0,rootHeight,0),section)
                                if candidate and (candidate-building:GetPivot().Position).Magnitude<7.5
                                    and s.opportunityAt(candidate) then at=candidate;break end
                            end
                        end
                    end
                    if at and not routeRejected(at,r) and (at-building:GetPivot().Position).Magnitude<7.5 and s.opportunityAt(at) then
                        local value=(at-r.Position).Magnitude-30-supportBonus(at)
                        local site={walk=at,work=health,kind=building.Name,choke=section,purpose='finishing a choke line',expires=now+8}
                        if not s.completedSet[building] or own>=s.targetStructures or health.Value<=maximum*.4 then
                            if not cost or value<cost then best=site;cost=value end
                        elseif not maintenanceCost or value<maintenanceCost then maintenance=site;maintenanceCost=value end
                    end
                end
            end
        end
        if best then s.plannedSite=best;if reachable(best,r) then return best.walk end;return end
        local unlimited=game.ReplicatedStorage.GameStates.Gameplay.UnlimitedBuilds.Value
        local capacity=math.min(s.targetStructures-own,unlimited and 10 or 30-total)
        if capacity<=0 or now-H.lastPlacement()<s.placementCooldown then
            s.plannedSite=maintenance;return maintenance and reachable(maintenance,r) and maintenance.walk or nil
        end
        local assets={}
        for _,kind in {'Stakes','Barricade'} do
            local asset=game.ReplicatedStorage.GameAssets.World.Buildings:FindFirstChild(kind)
            local bound=asset and asset:FindFirstChild('Bound')
            if bound then assets[kind]={size=bound.Size,relative=asset:GetPivot():Inverse()*bound.CFrame} end
        end
        for _,section in profiles do
            local defended=s.defendedNormal(CFrame.lookAt(section.center,section.center+section.forward),mates,r.Position)
            local face=-defended
            local rotation=CFrame.lookAt(Vector3.zero,face)*(owner.rotation or CFrame.new())
            local widths={}
            for kind,data in assets do
                local physical=rotation*data.relative
                widths[kind]=math.abs(physical.RightVector:Dot(section.right))*data.size.X+math.abs(physical.LookVector:Dot(section.right))*data.size.Z
            end
            local cells,team=layout(section,widths,healths,capacity)
            local choices={}
            local function addLayout(line)
                for _,cell in line or {} do
                    local duplicate=false
                    for _,other in choices do
                        if other.kind==cell.kind and math.abs(other.offset-cell.offset)<0.15 then duplicate=true;break end
                    end
                    if not duplicate then
                        choices[#choices+1]={kind=cell.kind,offset=cell.offset,segments=#line}
                    end
                end
            end
            addLayout(cells)
            if s.extendAlliedLines then
                -- A different mix can fit the same passage without putting
                -- a wide or deep footprint against a prop.
                for _,kind in {'Stakes','Barricade'} do
                    if widths[kind] then addLayout(layout(section,{[kind]=widths[kind]},healths,capacity)) end
                end
            end
            if #choices==0 and not cells then reject('remaining slots cannot close passage') end
            for _,cell in choices do
                s.siteCandidates+=1
                local data=assets[cell.kind]
                local center=section.center+section.right*cell.offset
                local offset=(rotation*data.relative).Position
                local spot=center-Vector3.new(offset.X,0,offset.Z)
                local floor=world.floor(spot)
                local at,standingReason
                if floor then at,standingReason=standingFor(Vector3.new(spot.X,floor.Position.Y,spot.Z),face,section) end
                local target=floor and CFrame.new(Vector3.new(spot.X,floor.Position.Y,spot.Z))*rotation*data.relative
                local clear=at and not routeRejected(at,r) and not H.failedNear(at,cell.kind)
                if clear then
                    for _,mate in mates do
                        local d=mate-target.Position
                        if math.abs(d:Dot(target.RightVector))<=data.size.X/2+1.25 and math.abs(d:Dot(target.LookVector))<=data.size.Z/2+1.25 then clear=false;reject('teammate footprint');break end
                    end
                end
                if clear then
                    for _,health in healths do if health.Parent and health.Value>0 then local cf,size=H.footprint(health.Parent);if s.footprintsOverlap(target,data.size,cf,size) then clear=false;reject('existing blueprint');break end end end
                end
                if clear then
                    local footprintClear,blocker=H.siteClear(target,data.size,c)
                    if not footprintClear then clear=false;reject('structure footprint blocked');s.lastSiteBlocker=blocker
                    elseif s.retreatExits(at,target,data.size,floor.Position.Y)<=0 then clear=false;reject('no clear retreat from placement')
                    elseif not s.opportunityAt(at) then clear=false;reject(s.opportunityReason or 'unsafe work window') end
                elseif at and H.failedNear(at,cell.kind) then reject('recently failed placement') end
                if clear then
                    -- When working alone, favor a gap we can close immediately.
                    local support=supportBonus(at)
                    local extraWork=s.extendAlliedLines and support==0 and (cell.segments-1)*4 or 0
                    local value=(at-r.Position).Magnitude-support+extraWork-team*5-(section.sources or 1)*1.5+cell.segments-(section==activeProfile and 100 or 0)-(section.alliedLine and 12 or 0)
                    if not cost or value<cost then
                        best={walk=at,center=target.Position,facing=face,kind=cell.kind,choke=section,purpose=support>0 and 'closing a choke with the team' or 'closing a choke',expires=now+8,segmentsRemaining=cell.segments}
                        cost=value
                    end
                elseif not at then reject(standingReason or 'no placement floor') end
            end
        end
        s.reinforcementAnchors=0
        if not best and s.extendAlliedLines and (#allMates>0 or not s.requireTeamCover) then
            local alliedPositions={}
            local ownFolder=tostring(p.UserId)
            for _,health in healths do
                local barricade=health.Parent
                if barricade and barricade.Name=='Barricade' and health.Value>0
                    and barricade.Parent and barricade.Parent.Name~=ownFolder then
                    alliedPositions[#alliedPositions+1]=H.footprint(barricade).Position
                end
            end
            for _,health in healths do
                local anchor=health.Parent
                if anchor and anchor.Name=='Barricade' and health.Value>0 and anchor.Parent then
                    local cf,size=H.footprint(anchor)
                    local ownAnchor=anchor.Parent.Name==ownFolder
                    local joinsAlliedLine=not ownAnchor
                    if ownAnchor then
                        for _,at in alliedPositions do
                            if (at-cf.Position).Magnitude<9 and math.abs(at.Y-cf.Position.Y)<2 then
                                joinsAlliedLine=true;break
                            end
                        end
                    end
                    local lineMates={}
                    for _,mate in allMates do
                        if (cf.Position-mate).Magnitude<28 and math.abs(cf.Position.Y-mate.Y)<5 then
                            lineMates[#lineMates+1]=mate
                        end
                    end
                    local distance=(cf.Position-r.Position).Magnitude
                    -- Solo reinforcement is limited to a nearby, mapped choke.
                    -- Either owner's barricade can anchor that line.
                    local soloLine=#lineMates==0 and not s.requireTeamCover and distance<24
                        and math.abs(cf.Position.Y-r.Position.Y)<5
                        and planner.inspect(cf.Position,anchor:GetPivot().LookVector)
                    if ((joinsAlliedLine and #lineMates>0) or soloLine) and distance<55 then
                        s.reinforcementAnchors+=1
                        local forward=horizontal(anchor:GetPivot().LookVector).Unit
                        local right=Vector3.new(-forward.Z,0,forward.X)
                        local section={center=cf.Position,forward=forward,right=right}
                        local face=-s.defendedNormal(CFrame.lookAt(cf.Position,cf.Position+forward),lineMates,r.Position)
                        -- Only add a rear layer to a team line with a defender
                        -- holding this segment, not just passing within 28 studs.
                        local occupied=false
                        for _,mate in lineMates do
                            local offset=mate-cf.Position
                            local depth=offset:Dot(-face)
                            if depth>=0 and depth<=8 and math.abs(offset:Dot(right))<=6 then
                                occupied=true;break
                            end
                        end
                        local rotation=CFrame.lookAt(Vector3.zero,face)*(owner.rotation or CFrame.new())
                        for _,kind in {'Barricade','Stakes'} do
                            local data=assets[kind]
                            if not data then continue end
                            local physical=rotation*data.relative
                            local half=(math.abs(cf.RightVector:Dot(right))*size.X+math.abs(cf.LookVector:Dot(right))*size.Z
                                +math.abs(physical.RightVector:Dot(right))*data.size.X+math.abs(physical.LookVector:Dot(right))*data.size.Z)/2
                            local options={{-1,.35,0},{1,.35,0},{-1,.8,1.5},{1,.8,1.5},{-1,1.2,3},{1,1.2,3}}
                            if (soloLine or occupied) and kind=='Barricade' then
                                local rearCovered,frontCovered,thirdCovered=false,false,false
                                local rearSide
                                for _,other in ipairs(healths) do
                                    if other~=health and other.Parent and other.Parent.Name=='Barricade' and other.Value>0 then
                                        local footprint=H.footprint(other.Parent)
                                        local offset=footprint.Position-cf.Position
                                        if math.abs(offset.Y)<2 and math.abs(offset:Dot(right))<5 then
                                            local depth=offset:Dot(-face)
                                            if depth>3 and depth<10 then
                                                rearCovered=true
                                                rearSide=offset:Dot(right)>0 and 1 or -1
                                            end
                                            if depth< -3 and depth>(soloLine and -16 or -10) then frontCovered=true end
                                            if depth>=10 and depth<16 then thirdCovered=true end
                                        end
                                    end
                                end
                                -- Measure both solo setbacks from the verified front
                                -- row. Neither backup can restart the sequence.
                                if not frontCovered then
                                    local depth=not rearCovered and 6 or (soloLine and not thirdCovered and 12)
                                    if depth==12 then
                                        options[#options+1]={-rearSide,0,depth,true}
                                    elseif depth then
                                        options[#options+1]={-1,0,depth,true}
                                        options[#options+1]={1,0,depth,true}
                                    end
                                end
                            end
                            for _,option in ipairs(options) do
                                local side,gap,setback,layer=option[1],option[2],option[3],option[4]
                                local lateral=layer and 1.5 or (half+gap)
                                local center=cf.Position+right*side*lateral-face*setback
                                local spot=center-Vector3.new(physical.X,0,physical.Z)
                                local floor=world.floor(spot)
                                if floor then
                                    spot=Vector3.new(spot.X,floor.Position.Y,spot.Z)
                                    local at,why=standingFor(spot,face,section,lineMates)
                                    if not at then reject(why or "No reinforcement stance") end
                                    local target=CFrame.new(spot)*physical
                                    local clear=at and not routeRejected(at,r) and not H.failedNear(at,kind) and H.siteClear(target,data.size,c)
                                    if at and not clear then reject('reinforcement footprint blocked or recently failed') end
                                    if clear then
                                        for _,other in healths do
                                            if other.Parent and other.Value>0 then
                                                local otherCF,otherSize=H.footprint(other.Parent)
                                                if s.footprintsOverlap(target,data.size,otherCF,otherSize) then clear=false;reject('reinforcement overlaps structure');break end
                                            end
                                        end
                                    end
                                    if clear then
                                        for _,mate in lineMates do
                                            local d=mate-target.Position
                                            if math.abs(d:Dot(target.RightVector))<data.size.X/2+1.25
                                                and math.abs(d:Dot(target.LookVector))<data.size.Z/2+1.25 then clear=false;break end
                                        end
                                    end
                                    if clear and s.retreatExits(at,target,data.size,floor.Position.Y)<=0 then clear=false;reject("no reinforcement retreat") end
                                    if clear and not s.opportunityAt(at) then clear=false;reject(s.opportunityReason or "unsafe reinforcement") end
                                    if clear then
                                        local gapBonus=0
                                        for _,neighbor in alliedPositions do
                                            local offset=neighbor-target.Position
                                            local along=offset:Dot(right)*side
                                            if along>2 and along<8 and math.abs(offset:Dot(forward))<2
                                                and math.abs(offset.Y)<2 then gapBonus=8;break end
                                        end
                                        local value=(at-r.Position).Magnitude-supportBonus(at)+setback*2-gapBonus-(layer and 16 or 0)+(kind=='Stakes' and 4 or 0)
                                        if not cost or value<cost then
                                            best={walk=at,center=target.Position,facing=face,kind=kind,anchor=anchor,
                                                choke=section,purpose=layer and 'adding a staggered shelter layer' or soloLine and 'reinforcing solo choke' or 'extending allied barricade line',expires=now+8}
                                            cost=value
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        best=best or maintenance
        s.plannedSite=best
        if best and not best.work and not best.anchor then s.activeChoke=best.choke;s.activeChokeMap=workspace:GetAttribute('Map') end
        if not best then s.status=scanning and 'Checking spawn routes for a useful choke' or 'No checked choke needs construction' end
        s.nextSiteCheck=not best and e.GBMobileLowActive and now+1.5 or nil
        return best and reachable(best,r) and best.walk or nil
    end
    function planner.destroy() scanTicket+=1;routeTicket+=1;if probe then probe:Destroy();probe=nil end end
    return planner
end

end)()
-- END CHOKE PLANNER
local chokePlanner=ChokePlanner(s,p,e,{safe=safe,footprint=footprint,failedNear=failedNear,
    teamNear=teamNear,siteClear=siteClear,hammerController=hammerController,
    rejectRoute=function(at) rememberFailure(at,15,4) end,
    lastPlacement=function() return lastPlacement end},Chokes,ChokeSites)
s.chokePlanner=chokePlanner
s.siteGoal=chokePlanner.siteGoal
s.inspectChoke=chokePlanner.inspect
s.validateChokePlacement=chokePlanner.validate

local function work(target,c,h,r,hammer)
    local started=os.clock()
    local burst=math.clamp(s.workBurstSeconds,0.5,8)
    local deadline=started+burst
    local extended=false
    local maximum=target:GetAttribute('MaxHealth') or target.Parent:GetAttribute('MaxHealth')
    assert(type(maximum)=='number','Unknown maximum health')
    s.initialHealth=target.Value;s.status='Constructing'
    s.workingTarget=target;s.workOrigin=r.Position
    repeat
        local ready,why=safe(c,h,r,true);assert(ready,why)
        assert((r.Position-s.workOrigin).Magnitude<1.25,'Moved away from construction hold')
        assert(target.Parent and target.Value>0,'Structure removed')
        assert((target.Parent:GetPivot().Position-r.Position).Magnitude<=8,'Structure out of reach')
        assert(hammer.Parent and (hammer.Parent==c or hammer.Parent==p.Backpack) and hammer:FindFirstChild('Build'),'Hammer unavailable or mode changed')
        if target.Value>=maximum then break end
        hammer.RemoteEvent:FireServer('Repair',target);s.requests+=1
        if hammer.Parent==c then
            local owner=hammerController(hammer,c)
            local hit=owner and owner.animations and owner.animations.Hit
            if hit and not hit.IsPlaying then hit:Play(0.1);s.swingAnimations=(s.swingAnimations or 0)+1 end
        end
        -- Poll safety between normal hammer intervals for a prompt handoff.
        for _=1,5 do
            task.wait(0.11);local ready2,why2=safe(c,h,r,true);assert(ready2,why2)
            assert((r.Position-s.workOrigin).Magnitude<1.25,'Moved away from construction hold')
        end
        if not extended and s.extendAlliedLines and os.clock()>=deadline
            and target.Parent and target.Value>s.initialHealth and target.Value<maximum
            and not s.completedSet[target.Parent] then
            -- Finish a progressing blueprint in the same opening. Each
            -- hammer interval still rechecks threats and retreat priority.
            deadline=started+math.min(burst+2,8)
            extended=true
        end
    until not target.Parent or target.Value>=maximum or os.clock()>deadline
    assert(target.Parent,'Structure removed during construction');s.finalHealth=target.Value
    if target.Value<=s.initialHealth and target.Value<maximum then s.workFailures[target]=os.clock()
    else s.workFailures[target]=nil end
    if target.Value>=maximum then
        if not s.completedSet[target.Parent] then s.completed+=1 end
        s.completedSet[target.Parent]=true;s.status='Build confirmed complete'
    else s.status='Construction paused after short burst' end
end
function s.resume(target)
    if s.running or s.stopped then return false,'Builder busy or stopped' end
    s.running=true;s.lastError=nil
    local ok,err=xpcall(function()
        local c=assert(p.Character,'No character');local h=assert(c:FindFirstChildOfClass('Humanoid'));local r=assert(c:FindFirstChild('HumanoidRootPart'))
        local ready,why=safe(c,h,r);assert(ready,why)
        local hammer=c:FindFirstChild('Hammer') or p.Backpack:FindFirstChild('Hammer');assert(hammer,'Owned Hammer required')
        assert(target and target.Parent and target.Name=='BuildingHealth','Missing building health')
        equipHammer(hammer,c,h,r)
        work(target,c,h,r,hammer)
    end,tostring)
    s.running=false
    s.workingTarget=nil;s.workOrigin=nil
    if s.plannedSite and s.plannedSite.work==target then
        local maximum=target.Parent and (target:GetAttribute('MaxHealth') or target.Parent:GetAttribute('MaxHealth'))
        if not maximum or target.Value>=maximum or s.workFailures[target] then s.plannedSite=nil end
    end
    if not ok then s.lastError=err;s.status='Construction interrupted';s.releaseHammer() end
    return ok,err
end
function s.build(kind)
    if kind=='Caltrops' then s.status='Caltrops disabled; Stakes preferred';return false,s.status end
    if s.running or s.stopped then return false,'Builder busy or stopped' end
    s.running=true;s.lastError=nil;s.attempts+=1;s.candidateChecks=0;s.placementRejections={}
    local originalTool,hammer,c,h,r,created,initialYaw,originalAutoRotate
    local function turnTo(desired,deadline)
        if s.snapPlacementTurn then
            local ready,why=safe(c,h,r);assert(ready,why)
            r.CFrame=CFrame.new(r.Position)*CFrame.Angles(0,desired,0)
            return
        end
        repeat
            local ready,why=safe(c,h,r);assert(ready,why)
            assert(os.clock()<deadline,'Placement turn timed out')
            local dt=task.wait(0.05)
            local afterWait,afterReason=safe(c,h,r);assert(afterWait,afterReason)
            local look=r.CFrame.LookVector
            local yaw=math.atan2(-look.X,-look.Z)
            local difference=math.atan2(math.sin(desired-yaw),math.cos(desired-yaw))
            local step=math.clamp(difference,-math.rad(100)*math.min(dt,0.1),math.rad(100)*math.min(dt,0.1))
            r.CFrame=CFrame.new(r.Position)*CFrame.Angles(0,yaw+step,0)
            if math.abs(difference-step)<0.01 then return end
        until false
    end
    local ok,err=xpcall(function()
        c=assert(p.Character,'No character');h=assert(c:FindFirstChildOfClass('Humanoid'));r=assert(c:FindFirstChild('HumanoidRootPart'))
        local ready,why=safe(c,h,r);assert(ready,why)
        local map=workspace:GetAttribute('Map')
        local look=r.CFrame.LookVector;initialYaw=math.atan2(-look.X,-look.Z)
        originalAutoRotate=h.AutoRotate;h.AutoRotate=false
        if s.plannedSite then
            assert(s.atSite(r.Position),'Not at checked team-wall extension')
            assert(not s.requireTeamCover or teamNear(s.plannedSite.walk)>0,'Team left checked build site')
            local face=s.plannedSite.facing
            turnTo(math.atan2(-face.X,-face.Z),os.clock()+4.5)
        end
        originalTool=c:FindFirstChildOfClass('Tool') or p.Backpack:FindFirstChild('Axe')
        hammer=c:FindFirstChild('Hammer') or p.Backpack:FindFirstChild('Hammer');assert(hammer,'Owned Hammer required')
        local asset=game.ReplicatedStorage.GameAssets.World.Buildings:FindFirstChild(kind or 'Barricade');assert(asset,'Unknown building')
        controller=equipHammer(hammer,c,h,r)
        assert(hammer:FindFirstChild('Build'),'Hammer must be in build mode')
        local choose=controller['Action_'..asset:GetAttribute('ActionName')];assert(choose,'Missing normal build action')
        choose();task.wait(0.2)
        s.candidateChecks=0;s.placementRejections={}
        local function checkPlacement()
            controller.allowed=false;controller.selectedSpot=nil
            controller:update(0)
            if s.plannedSite then
                for _=1,3 do
                    if controller.allowed and controller.selectedSpot then break end
                    task.wait(0.05);local ready,why=safe(c,h,r);assert(ready,why);controller:update(0)
                end
            end
            local projected=controller.rayparams and workspace:Raycast(r.Position,(r.CFrame.LookVector-Vector3.new(0,1,0)).Unit*6,controller.rayparams)
            s.lastPlacementProbe={position=tostring(r.Position),facing=tostring(r.CFrame.LookVector),allowed=controller.allowed,
                spot=controller.selectedSpot and tostring(controller.selectedSpot.Position),hit=projected and projected.Instance:GetFullName(),
                hitPosition=projected and tostring(projected.Position),planned=s.plannedSite and tostring(s.plannedSite.center),
                footprint=controller.ghostBox and tostring(controller.ghostBox.CFrame.Position)}
            local ready2,why2=safe(c,h,r);assert(ready2,why2)
            if s.plannedSite then
                assert(s.atSite(r.Position),'Moved away from checked build site')
                assert(not s.requireTeamCover or teamNear(s.plannedSite.walk)>0,'Team left checked build site')
            end
            assert(controller.allowed and controller.selectedSpot,'Normal placement check rejected this spot')
            local at=controller.selectedSpot
            if (kind or 'Barricade')=='Stakes' then
                assert(not s.requireTeamCover or teamNear(r.Position)>0,'Stakes require the active team hold')
                s.placementPurpose=s.plannedSite and s.plannedSite.purpose or 'reinforcing defended side'
            end
            for _,zone in controller.NoBuildZones do
                local v=zone.CFrame:PointToObjectSpace(at.Position+Vector3.new(0,0.25,0))
                assert(math.abs(v.X)>zone.Size.X/2 or math.abs(v.Y)>zone.Size.Y/2 or math.abs(v.Z)>zone.Size.Z/2,'No-build zone')
            end
            -- Unfinished blueprints may be noncollidable and absent from overlap queries.
            local boxSize=controller.ghostBox.Size
            for _,health in workspace.Buildings:QueryDescendants('#BuildingHealth') do
                if health.Parent and health.Value>0 then
                    local cf,size=footprint(health.Parent)
                    assert(not s.footprintsOverlap(controller.ghostBox.CFrame,boxSize,cf,size),'Existing blueprint occupies footprint')
                end
            end
            local own,total=s.capacity()
            local unlimited=game.ReplicatedStorage.GameStates.Gameplay.UnlimitedBuilds.Value
            assert(unlimited or (own<10 and total<30),'Building cap reached')
            local overlap=OverlapParams.new();overlap.FilterType=Enum.RaycastFilterType.Include;overlap.FilterDescendantsInstances={workspace.Buildings}
            for _,part in workspace:GetPartsInPart(controller.ghostBox,overlap) do
                assert(not part.CanCollide,'Existing structure occupies footprint')
            end
            local rays=RaycastParams.new();rays.FilterType=Enum.RaycastFilterType.Exclude
            rays.FilterDescendantsInstances={c,workspace.CurrentCamera,workspace.Zombies,workspace.Buildings};rays.RespectCanCollide=true;rays.IgnoreWater=true
            local box=controller.ghostBox
            for _,offset in {Vector3.zero,Vector3.new(box.Size.X/2,0,box.Size.Z/2),Vector3.new(-box.Size.X/2,0,box.Size.Z/2),Vector3.new(box.Size.X/2,0,-box.Size.Z/2),Vector3.new(-box.Size.X/2,0,-box.Size.Z/2)} do
                local point=box.CFrame:PointToWorldSpace(offset)
                local floor=workspace:Raycast(Vector3.new(point.X,at.Position.Y+3,point.Z),Vector3.new(0,-6,0),rays)
                -- Tyrolean's cobbles and ramps have small normal/height
                -- variation even when a barricade is visibly placeable.
                -- Keep the footprint grounded, but allow ordinary walkable
                -- slopes and a little replication error between corners.
                assert(floor and floor.Normal.Y>0.78 and math.abs(floor.Position.Y-at.Position.Y)<1.6,'Unsupported or sloped footprint')
            end
            local exits=s.retreatExits(r.Position,box.CFrame,box.Size,at.Position.Y,controller.ghostBuilding)
            s.lastRetreatExits=exits
            assert(exits>0,'No supported retreat exit')
            local meaningful,reason=s.validateChokePlacement(box.CFrame,box.Size,r.Position,kind or 'Stakes',s.plannedSite)
            assert(meaningful,reason)
            s.placementPurpose='closing a mapped choke'
            -- Avoid placing a structure on another player.
            for _,other in game.Players:GetPlayers() do
                local root=other~=p and other.Character and other.Character:FindFirstChild('HumanoidRootPart')
                if root then
                    local point=box.CFrame:PointToObjectSpace(root.Position)
                    assert(math.abs(point.X)>box.Size.X/2+1.25 or math.abs(point.Z)>box.Size.Z/2+1.25
                        or math.abs(point.Y)>box.Size.Y/2+3,'Teammate in placement footprint')
                end
            end
            return at
        end
        local searchDeadline=os.clock()+5
        local at
        local facing=r.CFrame.LookVector;local baseYaw=math.atan2(-facing.X,-facing.Z)
        -- A planned extension has one orientation. An unplanned spot gets
        -- only a small left/right adjustment, and failures restore the yaw.
        for _,heading in (s.plannedSite and {0} or {0,30,-30}) do
            if heading~=0 then turnTo(baseYaw+math.rad(heading),searchDeadline) end
            local stillSafe,reason=safe(c,h,r);assert(stillSafe,reason)
            s.candidateChecks+=1
            local accepted,result=pcall(checkPlacement)
            if accepted then at=result;s.selectedHeading=heading;break end
            s.placementRejections[#s.placementRejections+1]=tostring(result)
        end
        assert(at,s.placementRejections[#s.placementRejections] or 'No checked placement available')
        local before={};for _,v in workspace.Buildings:QueryDescendants('#BuildingHealth') do before[v]=true end
        controller:activate();controller:deactivate();s.status='Awaiting placement confirmation'
        local deadline=os.clock()+3
        repeat
            task.wait(0.1)
            for _,v in workspace.Buildings:QueryDescendants('#BuildingHealth') do
                if not before[v] and v.Parent.Parent and v.Parent.Parent.Name==tostring(p.UserId)
                    and (v.Parent:GetPivot().Position-at.Position).Magnitude<3 then created=v;break end
            end
        until created or s.stopped or os.clock()>deadline
        assert(created,'Server did not confirm placement');s.placed+=1;s.lastStructure=created.Parent;s.initialHealth=created.Value;s.plannedSite=nil
        local builtKind=created.Parent.Name or kind or 'Barricade'
        s.placedByKind[builtKind]=(s.placedByKind[builtKind] or 0)+1;lastPlacement=os.clock()
        assert(workspace:GetAttribute('Map')==map,'Map changed')
        work(created,c,h,r,hammer)
    end,function(v)return tostring(v) end)
    cancelGhost()
    s.workingTarget=nil;s.workOrigin=nil
    if not ok then
        -- Equipment/attack timing says nothing about the site's geometry.
        if r and (#s.placementRejections>0 or s.status=='Awaiting placement confirmation') then
            local seconds,radius=s.failurePause(err)
            if seconds then rememberFailure(r.Position,seconds,radius,kind or 'Stakes') end
        end
        if not s.extendAlliedLines and initialYaw and c and h and r and safe(c,h,r) then pcall(turnTo,initialYaw,os.clock()+2.5) end
        if hammer and hammer.Parent==c and s.readyToHoldHammer() then
            -- A rejected placement in a quiet camp need not cause a tool swap.
            s.keepingHammer=true
        else
            s.keepingHammer=false
            if e.GBBuilder==s and originalTool and originalTool.Parent and h and h.Health>0 and p.Character==c
                and originalTool.Parent~=c and not (e.GBKillAura and e.GBKillAura.attackInProgress) then pcall(function()h:EquipTool(originalTool)end) end
            s.releaseHammer()
        end
    end
    s.running=false
    if h and p.Character==c and originalAutoRotate~=nil then h.AutoRotate=originalAutoRotate end
    if not ok then s.lastError=err;s.status='Build interrupted' end
    return ok,err
end
-- Called by the runner once per second. Team placement is the default.
function s.consider(options)
    options=options or {}
    if s.running or s.preparing or s.stopped then return end
    s.capacity()
    local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local r=c and c:FindFirstChild('HumanoidRootPart')
    if not h or not r then quietSince=nil;s.status='No living character';return end
    local ready,why=safe(c,h,r,true)
    if not ready then quietSince=nil;s.status=why;return end
    local mates=teamNear(r.Position)
    s.nearbyTeammates=mates
    if s.plannedSite and s.plannedSite.choke and not s.plannedSite.accessVerified then s.status='Checking walking access to choke';return end
    if s.plannedSite and not s.atSite(r.Position) then quietSince=nil;s.status='Approaching checked build site';return end
    if not options.allowSolo and (mates==0 or not options.atTeamAnchor) then quietSince=nil;s.status='Waiting for team building opportunity';return end
    local now=os.clock()
    local target=s.plannedSite and s.plannedSite.work
    if not target then
        for _,health in workspace.Buildings:QueryDescendants('#BuildingHealth') do
            local building=health.Parent
            local maximum=building and (health:GetAttribute('MaxHealth') or building:GetAttribute('MaxHealth'))
            if building and building.Name~='Caltrops' and building.Parent and building.Parent.Name==tostring(p.UserId)
                and type(maximum)=='number' and maximum>0 and health.Value>0 and health.Value<maximum
                and (not s.completedSet[building] or s.ownStructures>=s.targetStructures or health.Value<=maximum*.4)
                and (building:GetPivot().Position-r.Position).Magnitude<=7.5
                and (not s.workFailures[health] or now-s.workFailures[health]>5) then target=health;break end
        end
    end
    local position=s.plannedSite and s.plannedSite.walk or r.Position
    if quietSite and (quietSite-position).Magnitude>1 then quietSince=nil end
    quietSite=position;quietSince=quietSince or now
    s.quietSeconds=now-quietSince
    if now-quietSince<(target and 0.25 or (s.plannedSite and 0.5 or 4)) or now-lastAction<(target and 0.55 or s.placementCooldown) then return end
    if not target and not s.plannedSite then quietSince=nil;s.status='Seeking a checked choke point';return end
    if not target then
        local own,total=s.capacity()
        if own>=s.targetStructures or (not game.ReplicatedStorage.GameStates.Gameplay.UnlimitedBuilds.Value and total>=30) then
            s.status=own>=s.targetStructures and 'Ten structure slots occupied; maintaining completed work' or 'Server building cap reached';return
        end
    end
    if not target and (now-lastPlacement<s.placementCooldown or failedNear(r.Position,s.plannedSite and s.plannedSite.kind or 'Stakes')) then s.status='Waiting for another useful build site';return end
    s.preparing=true;s.status='Stopping at team anchor to build'
    task.spawn(function()
        local deadline=os.clock()+1.25
        local settled,reason=s.ready()
        while not settled and not s.stopped and os.clock()<deadline do
            local safeMoving,whyMoving=safe(c,h,r,true)
            if not safeMoving then reason=whyMoving;break end
            task.wait(0.05);settled,reason=s.ready()
        end
        s.preparing=false
        if not settled or s.stopped then quietSince=nil;s.status=reason or 'Could not stop safely';return end
        if s.plannedSite and not s.atSite(r.Position) then quietSince=nil;s.status='Approaching checked build site';return end
        if not options.allowSolo and teamNear(r.Position)==0 then quietSince=nil;s.status='Team left checked build site';return end
        lastAction=os.clock()
        if target then s.resume(target)
        else
            local before=s.placed;s.build(s.plannedSite and s.plannedSite.kind or 'Stakes')
            if s.placed>before then lastPlacement=os.clock() end
        end
    end)
end
local events=game.ReplicatedStorage:FindFirstChild('Events')
local instructor=events and events:FindFirstChild('InstructorEvents')
local fuse=instructor and instructor:FindFirstChild('BomberFuseLit')
if fuse and fuse:IsA('BindableEvent') then
    fuseConnection=fuse.Event:Connect(function(body)
        if typeof(body)=='Instance' and body:IsA('PVInstance') then fuseBodies[body]=os.clock() end
    end)
end
local monitorElapsed=0
monitorConnection=game:GetService('RunService').Heartbeat:Connect(function(dt)
    monitorElapsed+=dt;if monitorElapsed<0.1 then return end;monitorElapsed=0
    if s.keepingHammer and not s.readyToHoldHammer() then s.releaseHammer() end
end)
return s
]====]
-- END PART gb_builder.lua
-- BEGIN PART sapper loader.lua
parts.loader=[====[-- Sapper loader: self-contained visuals, repair, parry and loader-specific Kiara.
-- Build means progressing/repairing placed structures, not placing blueprints.
local loaderEnv = (type(getgenv) == 'function' and getgenv()) or _G
local oldLoader = loaderEnv.SapperLoader
if type(oldLoader) == 'table' and type(oldLoader.destroy) == 'function' then
    pcall(oldLoader.destroy)
end
local loader = {version = '1.2', components = {}, errors = {}, stopped = false}
loaderEnv.SapperLoader = loader
local componentKeys = {visuals = 'GBVisuals', build = 'GBAutoRepair', parry = 'GBAutoShove', aura = 'GBKillAura'}
function loader.destroy()
    if loader.stopped then return end
    loader.stopped = true
    for _, name in ipairs({'aura', 'parry', 'build', 'visuals'}) do
        local component = loader.components[name]
        if component and loaderEnv[componentKeys[name]] == component and type(component.destroy) == 'function' then
            local ok, err = pcall(component.destroy)
            if not ok then loader.errors[name .. 'Cleanup'] = tostring(err) end
        end
    end
    if loaderEnv.SapperLoader == loader then loaderEnv.SapperLoader = nil end
end
local function start(name, initialize)
    local key = componentKeys[name]
    local previous = loaderEnv[key]
    if name=='visuals' and loaderEnv.GBMobileLowActive then
        if previous and previous.destroy then previous.destroy() end
        local skipped={mobileSkipped=true}
        function skipped.destroy() if loaderEnv.GBVisuals==skipped then loaderEnv.GBVisuals=nil end end
        loaderEnv.GBVisuals=skipped;loader.components.visuals=skipped
        return
    end
    local ok, err = pcall(initialize)
    local component = loaderEnv[key]
    if type(component) == 'table' and component ~= previous then loader.components[name] = component end
    if not ok then
        loader.errors[name] = tostring(err)
        warn('[Sapper Loader] ' .. name .. ' failed: ' .. tostring(err))
    elseif not loader.components[name] then
        loader.errors[name] = 'Component did not initialize'
        warn('[Sapper Loader] ' .. name .. ' did not initialize')
    end
end

start('visuals', function()
-- BEGIN EMBEDDED gb_visuals.lua
-- gb_visuals.lua
-- Automatic visuals: no settings menu, buttons or keybinds.
-- FOV stays at the original script's 100; re-execution is safe.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

-- ---------------------------------------------------------------------------
-- teardown of a previous run
-- ---------------------------------------------------------------------------
local env = (type(getgenv) == "function" and getgenv()) or _G
local previous = env.GBVisuals
if type(previous) == "table" and type(previous.destroy) == "function" then
    pcall(previous.destroy)
end

local V = {
    version = "2.3.0-auto",
    drawings = {},
    connections = {},
    playerObjects = {},
    guards = {},
    renderGuards = {},
    threats = {},
    destroyed = false,
}
env.GBVisuals = V
V.settings = {
    LockFOV = true, FOV = 100, FullBright = true, CleanEffects = true,
    PlayerESP = true, InfectionMeter = true, Bombers = true, Igniters = true,
    Runners = true, Sappers = true, Cuirassiers = true, NutcrackerEnemies = true, ThreatRange = 500, PlayerRange = 500,
}
-- drawing registry survives re-exec: any Drawing left behind by an instance that
-- could not tear down cleanly would otherwise freeze on screen as a stale box.
local registryKey = "__GBVisualsDrawings"
local DrawingRegistry = env[registryKey] or {}
env[registryKey] = DrawingRegistry
for key, value in pairs(DrawingRegistry) do
    local orphan = type(key) == "number" and value or key
    pcall(function()
        orphan.Visible = false
        orphan:Remove()
    end)
    DrawingRegistry[key] = nil
end

local localPlayer = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local function try(fn)
    local ok = pcall(fn)
    return ok
end

local function set(object, property, value)
    try(function()
        if object[property] ~= value then object[property] = value end
    end)
end

-- ---------------------------------------------------------------------------
-- Property guards: fix changes immediately, with a late render pass as backup.
-- Each property remembers its pre-script value for toggles and unload.
-- ---------------------------------------------------------------------------
local function connect(signal, callback)
    local connection = signal:Connect(callback)
    V.connections[connection] = true
    return connection
end

local function enforce(record)
    if V.destroyed or record.writing then return end
    if V.settings[record.group] then
        record.writing = true
        set(record.object, record.property, record.value)
        record.writing = false
        record.applied = true
    elseif record.applied then
        record.applied = false
        record.writing = true
        set(record.object, record.property, record.original)
        record.writing = false
    end
end

local function guard(object, property, value, group, renderGuard)
    local properties = V.guards[object]
    if not properties then properties = {}; V.guards[object] = properties end
    if properties[property] then return end
    local ok, original = pcall(function() return object[property] end)
    if not ok then return end
    local record = {
        object = object, property = property, value = value,
        original = original, group = group, renderGuard = renderGuard,
    }
    properties[property] = record
    if renderGuard then V.renderGuards[record] = true end
    record.connection = object:GetPropertyChangedSignal(property):Connect(function()
        enforce(record)
    end)
    enforce(record)
end

local function release(object)
    local properties = V.guards[object]
    if not properties then return end
    V.guards[object] = nil
    for _, record in pairs(properties) do
        V.renderGuards[record] = nil
        record.connection:Disconnect()
        if record.applied then set(object, record.property, record.original) end
    end
end

local LIGHTING_VALUES = {
    Brightness = 3, Ambient = Color3.new(1, 1, 1), OutdoorAmbient = Color3.new(1, 1, 1),
    ClockTime = 12, FogStart = 0, FogEnd = 100000, GlobalShadows = false,
    EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 0, ExposureCompensation = 0,
    ColorShift_Top = Color3.new(0, 0, 0), ColorShift_Bottom = Color3.new(0, 0, 0),
}
for property, value in pairs(LIGHTING_VALUES) do
    guard(Lighting, property, value, "FullBright", true)
end

local function trackLightingEffect(object)
    if object:IsA("Atmosphere") then
        for _, property in ipairs({"Density", "Haze", "Glare", "Offset"}) do
            guard(object, property, 0, "FullBright", true)
        end
    elseif object:IsA("PostEffect") then
        -- Includes camera-local and newly created effects, not just Lighting.
        guard(object, "Enabled", false, "FullBright", true)
    end
end

local OPTION_VALUES = {
    CastShadows = false, Particles = false, ParticleLevel = 0, GunSmoke = false,
    BulletHoles = false, Ragdolls = false, Gore = false, LowHealth = false,
    NameTags = true, Brightness = 1, Contrast = 0,
}
local function trackOption(object)
    local value = OPTION_VALUES[object.Name]
    if value == nil then return end
    if object:IsA("BoolValue") or object:IsA("NumberValue") or object:IsA("IntValue") then
        guard(object, "Value", value, "CleanEffects", false)
    end
end

local function trackGui(object)
    if object.Name == "BloodLossVignette" or object.Name == "InfectionVignette" then
        if object:IsA("ScreenGui") then guard(object, "Enabled", false, "FullBright", true)
        elseif object:IsA("GuiObject") then guard(object, "Visible", false, "FullBright", true) end
    end
end

local STRIP_CLASSES = {
    ParticleEmitter = "Enabled", Smoke = "Enabled", Sparkles = "Enabled",
    Beam = "Enabled", Trail = "Enabled", Explosion = "Visible",
}
local FIRE_WORDS = {"fire", "flame", "burn", "ignit", "lamp", "torch", "candle", "ember", "fuse"}
local function isFireEffect(instance)
    local node = instance
    for _ = 1, 5 do
        if not node then break end
        local name = string.lower(node.Name)
        for _, word in ipairs(FIRE_WORDS) do
            if string.find(name, word, 1, true) then return true end
        end
        node = node.Parent
    end
    return false
end
local function trackWorldEffect(object)
    local property = STRIP_CLASSES[object.ClassName]
    if property and not isFireEffect(object) then
        guard(object, property, false, "CleanEffects", false)
    end
end

-- Query filtering is used when available; older clients need a one-time fallback.
local function query(root, selector)
    local ok, result = pcall(function() return root:QueryDescendants(selector) end)
    if ok then return result end
    return root:GetDescendants()
end
for _, object in ipairs(query(Lighting, "Atmosphere, PostEffect")) do trackLightingEffect(object) end
connect(Lighting.DescendantAdded, trackLightingEffect)
connect(Lighting.DescendantRemoving, release)
for _, object in ipairs(query(Workspace, "ParticleEmitter, Smoke, Sparkles, Beam, Trail, Explosion")) do
    trackWorldEffect(object)
end
connect(Workspace.DescendantAdded, function(object)
    trackWorldEffect(object)
    local current = Workspace.CurrentCamera
    if current and object:IsDescendantOf(current) then trackLightingEffect(object) end
end)
connect(Workspace.DescendantRemoving, release)

local playerGui, options
local guiConnections, optionConnections = {}, {}
local function disconnectGroup(group)
    for _, connection in ipairs(group) do
        connection:Disconnect()
        V.connections[connection] = nil
    end
    table.clear(group)
end
local function attachOptions()
    local current = localPlayer:FindFirstChild("Options")
    if options == current then return end
    disconnectGroup(optionConnections)
    if options then
        for _, object in ipairs(options:GetChildren()) do release(object) end
    end
    options = current
    if not options then return end
    for _, object in ipairs(options:GetChildren()) do trackOption(object) end
    optionConnections[1] = connect(options.ChildAdded, trackOption)
    optionConnections[2] = connect(options.ChildRemoved, release)
end
local function attachGui()
    local current = localPlayer:FindFirstChildOfClass("PlayerGui")
    if playerGui == current then return end
    disconnectGroup(guiConnections)
    if playerGui then
        for _, object in ipairs(query(playerGui, "ScreenGui, GuiObject")) do release(object) end
    end
    playerGui = current
    if not playerGui then return end
    for _, object in ipairs(query(playerGui, "ScreenGui, GuiObject")) do trackGui(object) end
    guiConnections[1] = connect(playerGui.DescendantAdded, trackGui)
    guiConnections[2] = connect(playerGui.DescendantRemoving, release)
end
connect(localPlayer.ChildAdded, function() attachOptions(); attachGui() end)
connect(localPlayer.ChildRemoved, function() attachOptions(); attachGui() end)
attachOptions()
attachGui()

local cameraConnection
local function attachCamera()
    if cameraConnection then
        cameraConnection:Disconnect()
        V.connections[cameraConnection] = nil
    end
    if camera then
        release(camera)
        for _, object in ipairs(query(camera, "Atmosphere, PostEffect")) do release(object) end
    end
    camera = Workspace.CurrentCamera
    if not camera then return end
    guard(camera, "FieldOfView", V.settings.FOV, "LockFOV", true)
    for _, object in ipairs(query(camera, "Atmosphere, PostEffect")) do trackLightingEffect(object) end
    cameraConnection = connect(camera.DescendantAdded, trackLightingEffect)
end
connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), attachCamera)
attachCamera()

-- ---------------------------------------------------------------------------
-- ESP
-- ---------------------------------------------------------------------------
local esp = {
    playerColor = Color3.fromRGB(120, 225, 255),
    healthGood = Color3.fromRGB(80, 240, 110),
    healthBad = Color3.fromRGB(255, 70, 70),
}

local function draw(class, props)
    if V.drawingUnavailable then return nil end
    local ok, object = pcall(function() return Drawing.new(class) end)
    if not ok or not object then V.drawingUnavailable = true; return nil end
    for property, value in pairs(props or {}) do set(object, property, value) end
    V.drawings[object] = true
    DrawingRegistry[object] = true
    return object
end

local function removeDrawings(bundle)
    if not bundle then return end
    for _, object in pairs(bundle) do
        pcall(function() object.Visible = false; object:Remove() end)
        V.drawings[object] = nil
        DrawingRegistry[object] = nil
    end
end

local function createBundle()
    return {
        box = draw("Square", {
            Thickness = 1, Filled = false, Visible = false,
            Color = esp.playerColor, Transparency = 1,
        }),
        hpBack = draw("Square", {
            Thickness = 1, Filled = true, Visible = false,
            Color = Color3.fromRGB(0, 0, 0), Transparency = 0.4,
        }),
        hpFill = draw("Square", {
            Thickness = 1, Filled = true, Visible = false,
            Color = esp.healthGood, Transparency = 1,
        }),
        name = draw("Text", {
            Size = 14, Center = true, Outline = true, Visible = false,
            Color = Color3.fromRGB(255, 255, 255), Transparency = 1, Font = 2,
        }),
        info = draw("Text", {
            Size = 12, Center = true, Outline = true, Visible = false,
            Color = Color3.fromRGB(215, 215, 215), Transparency = 1, Font = 2,
        }),
        head = draw("Circle", {
            Thickness = 1, Filled = true, Visible = false,
            Color = esp.playerColor, Transparency = 0.35,
            Radius = 3,
        }),
    }
end

local function hide(bundle)
    if not bundle then return end
    for _, object in pairs(bundle) do
        -- Drawing objects are userdata, not tables: no type gate here
        pcall(function() if object.Visible then object.Visible = false end end)
    end
end

-- ---------------------------------------------------------------------------
-- infection meter (bottom right, always on screen)
-- ---------------------------------------------------------------------------
local meter = {
    width = 170,
    height = 14,
    margin = 22,
    rightOffset = 118,  -- extra clearance from the bottom-right badge / hotbar UI
    labelGap = 19,
}

local meterBack = draw("Square", {
    ZIndex = 1,
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(0, 0, 0), Transparency = 0.45,
})
local meterFill = draw("Square", {
    ZIndex = 2,
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(100, 220, 130), Transparency = 0.85,
})
local meterBorder = draw("Square", {
    Thickness = 1, Filled = false, Visible = false,
    Color = Color3.fromRGB(235, 235, 235), Transparency = 0.45,
})
local meterTurnTick = draw("Square", {
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(255, 255, 255), Transparency = 0.35,
})
local meterLabel = draw("Text", {
    ZIndex = 4,
    Size = 15, Center = false, Outline = true, Visible = false,
    Color = Color3.fromRGB(180, 255, 200), Transparency = 1, Font = 2,
})
-- dark plate behind the label so the text reads against any background
local meterLabelBack = draw("Square", {
    ZIndex = 1,
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(0, 0, 0), Transparency = 0.45,
})

local function infectionValue()
    local character = localPlayer.Character
    local userStates = character and character:FindFirstChild("UserStates")
    local infected = userStates and userStates:FindFirstChild("Infected")
    if infected and (infected:IsA("NumberValue") or infected:IsA("IntValue")) then
        local value = infected.Value
        if value == value and math.abs(value) < math.huge then return value end
    end
    return nil
end

local meterObjects = {meterBack, meterFill, meterBorder, meterTurnTick, meterLabel, meterLabelBack}
local function renderInfectionMeter()
    if not (meterBack and meterFill and meterBorder and meterTurnTick and meterLabel and meterLabelBack) then return end
    for _, object in pairs(meterObjects) do
        object.Visible = V.settings.InfectionMeter and camera ~= nil
    end
    if not V.settings.InfectionMeter or not camera then return end
    local viewport = camera.ViewportSize
    local left = math.max(8, viewport.X - meter.width - meter.margin - meter.rightOffset)
    local top = viewport.Y - meter.height - meter.margin
    local value = infectionValue()
    local ratio = math.clamp((value or 0) / 100, 0, 1)

    local color, textColor, label
    if not value then
        color = Color3.fromRGB(170, 170, 170)
        textColor = Color3.fromRGB(225, 225, 225)
        label = "INFECTION  --"
    elseif value >= 80 then
        color = Color3.fromRGB(255, 60, 60)
        textColor = Color3.fromRGB(210, 65, 65)
        label = ("INFECTION  %d%%  TURN"):format(math.floor(value))
    elseif value >= 50 then
        color = Color3.fromRGB(255, 175, 60)
        textColor = Color3.fromRGB(255, 210, 120)
        label = ("INFECTION  %d%%  TURN"):format(math.floor(value))
    else
        color = Color3.fromRGB(100, 220, 130)
        textColor = Color3.fromRGB(150, 255, 180)
        label = ("INFECTION  %d%%"):format(math.floor(value))
    end

    meterBack.Size = Vector2.new(meter.width, meter.height)
    meterBack.Position = Vector2.new(left, top)
    meterBorder.Size = Vector2.new(meter.width, meter.height)
    meterBorder.Position = Vector2.new(left, top)
    meterFill.Size = Vector2.new(math.max(0, meter.width * ratio), meter.height)
    meterFill.Position = Vector2.new(left, top)
    meterFill.Color = color
    meterTurnTick.Size = Vector2.new(1, meter.height)
    meterTurnTick.Position = Vector2.new(left + meter.width * 0.5, top)

    meterLabel.Text = label
    meterLabel.Color = textColor
    meterLabel.Position = Vector2.new(left, top - meter.labelGap)
    -- plate sits behind the text (15px font ≈ 7.6px per glyph, 11px line box)
    local labelWidth = #label * 7.6 + 6
    meterLabelBack.Size = Vector2.new(labelWidth, 15)
    meterLabelBack.Position = Vector2.new(left - 3, top - meter.labelGap - 1)
    meterLabelBack.Transparency = 0.45

    -- pulse when one hit away from turning
    if value and value >= 50 then
        local pulse = 0.5 + 0.5 * math.sin(os.clock() * 6)
        meterFill.Transparency = 0.7 + pulse * 0.25
    else
        meterFill.Transparency = 0.85
    end

    meterBack.Visible = true
    meterBorder.Visible = true
    meterFill.Visible = true
    meterTurnTick.Visible = true
    meterLabel.Visible = true
    meterLabelBack.Visible = true
end

local function bundleFor(store, key, factory)
    local bundle = store[key]
    if not bundle then
        bundle = factory()
        if not (bundle.box and bundle.hpBack and bundle.hpFill and bundle.name and bundle.info and bundle.head) then
            removeDrawings(bundle)
            return nil
        end
        store[key] = bundle
    end
    return bundle
end

local function project(worldPoint)
    local point, onScreen = camera:WorldToViewportPoint(worldPoint)
    if not point or point.Z <= 0.05 then return nil end
    return point, onScreen
end

local function healthColor(ratio)
    local good, bad = esp.healthGood, esp.healthBad
    return Color3.new(
        bad.R + (good.R - bad.R) * ratio,
        bad.G + (good.G - bad.G) * ratio,
        bad.B + (good.B - bad.B) * ratio
    )
end

local infoTimes = {}
local function renderPlayer(player)
    if player == localPlayer then return end
    if V.drawingUnavailable then hide(V.playerObjects[player]); return end
    if not V.settings.PlayerESP then hide(V.playerObjects[player]); return end
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not (humanoid and root and humanoid.Health > 0) then
        hide(V.playerObjects[player])
        return
    end
    local topWorld = root.Position + Vector3.new(0, 2.8, 0)
    local bottomWorld = root.Position - Vector3.new(0, 3.0, 0)
    -- facing gate: a box must never be drawn for something behind the camera.
    -- LookVector dot is authoritative even when an executor's projection is sloppy.
    local cameraCFrame = camera.CFrame
    local offset = root.Position - cameraCFrame.Position
    local distance = offset.Magnitude
    if distance > V.settings.PlayerRange then
        hide(V.playerObjects[player])
        return
    end
    if offset:Dot(cameraCFrame.LookVector) <= 0.5 then
        hide(V.playerObjects[player])
        return
    end
    local topPoint = project(topWorld)
    local bottomPoint = project(bottomWorld)
    if not (topPoint and bottomPoint) then
        hide(V.playerObjects[player])
        return
    end
    local height = math.abs(bottomPoint.Y - topPoint.Y)
    if height < 4 then
        hide(V.playerObjects[player])
        return
    end
    -- belt and braces: some executors report onScreen for points outside the frame
    local viewport = camera.ViewportSize
    local guard = 40
    if math.max(topPoint.X, bottomPoint.X) < -guard or math.min(topPoint.X, bottomPoint.X) > viewport.X + guard
        or math.max(topPoint.Y, bottomPoint.Y) < 0 or math.min(topPoint.Y, bottomPoint.Y) > viewport.Y then
        hide(V.playerObjects[player])
        return
    end
    local width = math.max(4, height * 0.5)
    local left = topPoint.X - width / 2
    local maxHealth = math.max(1, humanoid.MaxHealth)
    local ratio = math.clamp(humanoid.Health / maxHealth, 0, 1)
    local bundle = bundleFor(V.playerObjects, player, createBundle)
    if not bundle then return end

    bundle.box.Visible = true
    bundle.box.Color = esp.playerColor
    bundle.box.Transparency = 0.85
    bundle.box.Size = Vector2.new(width, height)
    bundle.box.Position = Vector2.new(left, topPoint.Y)

    bundle.name.Visible = true
    local displayName = player.DisplayName
    local name = displayName and displayName ~= "" and displayName or player.Name
    if bundle.name.Text ~= name then bundle.name.Text = name end
    bundle.name.Color = esp.playerColor
    local labelTop = math.max(2, topPoint.Y - 30)
    bundle.name.Position = Vector2.new(topPoint.X, labelTop)

    bundle.info.Visible = true
    local now = os.clock()
    if not infoTimes[player] or now >= infoTimes[player] then
        local text = ("%d studs  %d hp"):format(math.floor(distance), math.floor(humanoid.Health))
        if bundle.info.Text ~= text then bundle.info.Text = text end
        infoTimes[player] = now + 0.1
    end
    bundle.info.Color = Color3.fromRGB(215, 215, 215)
    bundle.info.Position = Vector2.new(topPoint.X, labelTop + 14)

    -- health bar to the left of the box
    local barWidth = 3
    local barLeft = left - 6
    bundle.hpBack.Visible = true
    bundle.hpBack.Size = Vector2.new(barWidth, height)
    bundle.hpBack.Position = Vector2.new(barLeft, topPoint.Y)
    bundle.hpFill.Visible = true
    bundle.hpFill.Size = Vector2.new(barWidth, math.max(1, height * ratio))
    bundle.hpFill.Position = Vector2.new(barLeft, topPoint.Y + height - math.max(1, height * ratio))
    bundle.hpFill.Color = healthColor(ratio)

    bundle.head.Visible = true
    bundle.head.Position = Vector2.new(topPoint.X, topPoint.Y)
    bundle.head.Color = esp.playerColor
    bundle.head.Radius = 3
end

-- Match the original red zombie highlight style with a faint fill.
local THREAT_FILL = Color3.fromRGB(200, 25, 25)
local THREAT_OUTLINE = Color3.fromRGB(210, 65, 65)
local THREAT_GROUPS = {
    Barrel = "Bombers",
    Bomber = "Bombers",
    Igniter = "Igniters",
    Sapper = "Sappers",
    Fast = "Runners",
    Runner = "Runners",
    Cuirassier = "Cuirassiers",
}
local function removeThreat(model)
    local highlight = V.threats[model]
    if not highlight then return end
    highlight:Destroy()
    V.threats[model] = nil
end

local function updateThreats()
    local current = Workspace.CurrentCamera
    local candidates = {}
    local seen = {}
    local cameraPosition = current and current.CFrame.Position
    local bots = Workspace:FindFirstChild("Bots")
    local botBodies = {}
    if bots and current then
        for _, body in ipairs(current:GetChildren()) do
            if body:IsA("Model") then
                local orig = body:FindFirstChild("Orig")
                local agent = orig and orig:IsA("ObjectValue") and orig.Value
                if agent and agent.Parent == bots then botBodies[agent] = body end
            end
        end
    end
    local function collect(container)
        if not container then return end
        for _, model in ipairs(container:GetChildren()) do
            if model:IsA("Model") and not Players:GetPlayerFromCharacter(model) then
                local kind = model:GetAttribute("Type")
                local group = THREAT_GROUPS[kind]
                if container == bots then
                    -- Nutcracker agents are separate from the ordinary zombie folder.
                    group = kind == "Bot" and model:GetAttribute("Nation") == "MouseKingdom"
                        and "NutcrackerEnemies" or nil
                end
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
                if group and V.settings[group]
                    and humanoid and humanoid.Health > 0
                    and root and root:IsA("BasePart") and current then
                    local distance = (root.Position - cameraPosition).Magnitude
                    if distance <= V.settings.ThreatRange then
                        -- Mobile separates invisible simulation agents from rendered bodies.
                        -- Keep lifecycle checks on the agent, but adorn its ClientRef.
                        local ref = model:FindFirstChild("ClientRef")
                        local adornee = model
                        if ref and ref:IsA("ObjectValue") then
                            adornee = ref.Value
                        end
                        if container == bots then adornee = botBodies[model] or adornee end
                        if adornee and adornee:IsA("Model") and adornee:IsDescendantOf(Workspace)
                            and not seen[adornee] then
                            seen[adornee] = true
                            candidates[#candidates + 1] = {
                                model = model, adornee = adornee,
                                priority = group == "Runners" and 2 or 1, distance = distance,
                            }
                        end
                    end
                end
            end
        end
    end
    collect(Workspace:FindFirstChild("Zombies"))
    collect(bots)
    -- Some versions parent rendered zombie models directly to the camera.
    collect(current)
    table.sort(candidates, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.distance < b.distance
    end)
    local wanted = {}
    for i = 1, math.min(32, #candidates) do wanted[candidates[i].model] = candidates[i] end
    for model in pairs(V.threats) do
        if not wanted[model] then removeThreat(model) end
    end
    for model, candidate in pairs(wanted) do
        if not V.threats[model] then
            local highlight = Instance.new("Highlight")
            highlight.Name = "GBThreatHighlight"
            highlight.Adornee = candidate.adornee
            highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            highlight.FillColor = THREAT_FILL
            highlight.FillTransparency = 0.82
            highlight.OutlineColor = THREAT_OUTLINE
            highlight.OutlineTransparency = 0.25
            highlight.Parent = V.markerFolder
            V.threats[model] = highlight
        end
        -- ClientRef can change when the game rebuilds a rendered body.
        V.threats[model].Adornee = candidate.adornee
    end
    V.threatCount = math.min(32, #candidates)
end

local function refreshGuards()
    for _, properties in pairs(V.guards) do
        for _, record in pairs(properties) do enforce(record) end
    end
end

-- Native in-world markers need no ScreenGui and still work without Drawing.
V.markerFolder = Instance.new("Folder")
V.markerFolder.Name = "GBVisualsThreats"
V.markerFolder.Parent = Workspace

-- Optional executor API for maintenance; there are no interactive controls.
function V.setOption(key, value)
    if V.destroyed or V.settings[key] == nil or key == "FOV" then return false end
    if type(value) ~= type(V.settings[key]) then return false end
    if key == "ThreatRange" or key == "PlayerRange" then
        if value ~= value or math.abs(value) == math.huge then return false end
        value = math.clamp(value, 50, 2000)
    end
    V.settings[key] = value
    refreshGuards()
    if key == "PlayerESP" and not value then
        for _, bundle in pairs(V.playerObjects) do hide(bundle) end
    end
    if key == "InfectionMeter" then pcall(renderInfectionMeter) end
    updateThreats()
    return true
end
local function render()
    if V.destroyed then return end
    camera = Workspace.CurrentCamera
    if not camera then
        for _, bundle in pairs(V.playerObjects) do hide(bundle) end
        for _, object in pairs(meterObjects) do
            object.Visible = false
        end
        return
    end
    for _, player in ipairs(Players:GetPlayers()) do
        local ok, err = pcall(renderPlayer, player)
        if not ok then hide(V.playerObjects[player]); V.lastError = tostring(err) end
    end
end
connect(Players.PlayerRemoving, function(player)
    removeDrawings(V.playerObjects[player])
    V.playerObjects[player] = nil
    infoTimes[player] = nil
end)

-- Run after the game's camera update, before projecting overlay positions.
-- Only the small lighting/camera guard set belongs in this per-frame pass.
local renderName = "GBVisuals.Finalize"
RunService:UnbindFromRenderStep(renderName)
RunService:BindToRenderStep(renderName, Enum.RenderPriority.Last.Value + 1, function()
    for record in pairs(V.renderGuards) do enforce(record) end
    local ok, err = pcall(render)
    if not ok then V.lastError = tostring(err) end
end)
local elapsed = 0
connect(RunService.Heartbeat, function(delta)
    if V.destroyed then return end
    elapsed = elapsed + delta
    if elapsed < 0.15 then return end
    elapsed = 0
    local ok, err = pcall(function()
        updateThreats()
        renderInfectionMeter()
    end)
    if not ok then V.lastError = tostring(err) end
end)

function V.destroy()
    if V.destroyed then return end
    V.destroyed = true
    RunService:UnbindFromRenderStep(renderName)
    for connection in pairs(V.connections) do connection:Disconnect() end
    for object in pairs(V.guards) do release(object) end
    for model in pairs(V.threats) do removeThreat(model) end
    for object in pairs(V.drawings) do
        pcall(function() object.Visible = false; object:Remove() end)
        DrawingRegistry[object] = nil
    end
    V.markerFolder:Destroy()
    table.clear(V.connections)
    table.clear(V.drawings)
    table.clear(V.playerObjects)
    table.clear(infoTimes)
    if env.GBVisuals == V then env.GBVisuals = nil end
end
updateThreats()
print("[VIS] ready: automatic threat highlights, FOV 100 locked, full bright; no controls")

-- END EMBEDDED gb_visuals.lua
end)

start('build', function()
-- BEGIN EMBEDDED gb_auto_repair.lua
-- Batch building/repair requests using an owned Hammer, including in Backpack.
-- Server acceptance determines actual repair speed and range.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBAutoRepair then env.GBAutoRepair.destroy() end
local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
-- Keep distant low-health structures out of the queue before sorting by health.
local DEFAULT_RANGE = 12
local state = {
    enabled = true, range = DEFAULT_RANGE, interval = 0.15, maxTargets = 4,
    requests = 0, batches = 0, eligibleTargets = 0, lastBatchSize = 0,
    animations = true, swingAnimations = 0,
}
env.GBAutoRepair = state
local elapsed, nextOrder = 0, 0
local connections, tracked = {}, {}
local destroyed = false
local animationTool, animationController, animationChecked = nil, nil, 0
local repairTrack, ownsRepairTrack, nextAnimation = nil, false, 0
local function stopRepairAnimation()
    if repairTrack and ownsRepairTrack then pcall(function() repairTrack:Stop(0.1) end) end
    repairTrack, ownsRepairTrack = nil, false
end
local function animateRepair(player, character, hammer)
    if not state.animations or hammer.Parent ~= character then stopRepairAnimation(); return end
    local now = os.clock()
    if animationTool ~= hammer or not animationController or now - animationChecked >= 0.75 then
        if animationTool ~= hammer then stopRepairAnimation(); nextAnimation = 0 end
        animationTool, animationController, animationChecked = hammer, nil, now
        if type(filtergc) == 'function' then
            local ok, list = pcall(filtergc, 'table', {Keys={'tool','equipped','player'}}, false)
            if ok and type(list) == 'table' then
                for _, controller in ipairs(list) do
                    if controller.player == player and controller.tool == hammer and controller.equipped
                        and controller.character == character then animationController = controller; break end
                end
            end
        end
    end
    local controller = animationController
    local track = controller and controller.equipped and controller.animations and controller.animations.Hit
    if not track or track.IsPlaying or now < nextAnimation then return end
    -- Match the hammer's normal visual cadence, independently of repair batches.
    track:Play(0.1)
    repairTrack, ownsRepairTrack = track, true
    nextAnimation = now + 0.5
    state.swingAnimations = state.swingAnimations + 1
end
local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end
local function setting(value, fallback, minimum, maximum)
    if not finite(value) then return fallback end
    return math.clamp(value, minimum, maximum)
end
local function track(health)
    if (health.Name == 'BuildingHealth' or health.Name == 'ConstructHealth')
        and (health:IsA('NumberValue') or health:IsA('IntValue')) and not tracked[health] then
        nextOrder = nextOrder + 1
        tracked[health] = nextOrder
    end
end
function state.destroy()
    if destroyed then return end
    destroyed, state.enabled = true, false
    stopRepairAnimation()
    for _, connection in ipairs(connections) do connection:Disconnect() end
    table.clear(connections)
    table.clear(tracked)
    state.status = 'Stopped'
    state.lastBatchSize, state.eligibleTargets = 0, 0
    if env.GBAutoRepair == state then env.GBAutoRepair = nil end
end
-- Cache membership once; health, position and ownership are read fresh each tick.
table.insert(connections, workspace.DescendantAdded:Connect(track))
table.insert(connections, workspace.DescendantRemoving:Connect(function(object)
    tracked[object] = nil
end))
for _, health in ipairs(workspace:QueryDescendants('#BuildingHealth, #ConstructHealth')) do track(health) end
local function candidate(health, origin, range, order)
    local owner = health.Parent
    if not owner or not owner:IsA('PVInstance') then return end
    -- Map doors, boat barricades and objective structures can use the same
    -- repair protocol outside Workspace.Buildings. Discover them map-wide.
    if health.Name ~= 'BuildingHealth' and health.Name ~= 'ConstructHealth' then return end
    local value = health.Value
    local maximum = health:GetAttribute('MaxHealth')
    if not finite(maximum) then maximum = owner:GetAttribute('MaxHealth') end
    if not finite(value) or not finite(maximum) or maximum <= 0 or value <= 0 or value >= maximum then return end
    local distance = (origin - owner:GetPivot().Position).Magnitude
    if not finite(distance) or distance > range then return end
    return {health = health, value = value, ratio = value / maximum, distance = distance, order = order}
end
local function step()
    state.lastBatchSize, state.eligibleTargets = 0, 0
    local player = Players.LocalPlayer
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass('Humanoid')
    if not humanoid or humanoid.Health <= 0 then state.status = 'Waiting for spawn'; return end
    local care=env.GBTeamCare
    if care and care.shouldHold() then state.status='Yielding to surgeon treatment';return end
    local backpack = player:FindFirstChildOfClass('Backpack')
    local hammer = character:FindFirstChild('Hammer') or (backpack and backpack:FindFirstChild('Hammer'))
    local remote = hammer and hammer:FindFirstChild('RemoteEvent')
    if not remote or not remote:IsA('RemoteEvent') then state.status = 'Owned hammer required'; return end
    if hammer:FindFirstChild('Deconstruct') then state.status = 'Deconstruction mode; repair paused'; return end
    local origin = character:GetPivot().Position
    local range = setting(state.range, DEFAULT_RANGE, 0, 500)
    local limit = math.floor(setting(state.maxTargets, 4, 1, 8))
    local candidates = {}
    for health, order in pairs(tracked) do
        local target = candidate(health, origin, range, order)
        if target then table.insert(candidates, target) end
    end
    table.sort(candidates, function(a, b)
        if a.ratio ~= b.ratio then return a.ratio < b.ratio end
        if a.value ~= b.value then return a.value < b.value end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.order < b.order
    end)
    state.eligibleTargets = #candidates
    if #candidates == 0 then state.status = 'No damaged buildings in range'; return end
    for index = 1, math.min(limit, #candidates) do
        if destroyed or not state.enabled then break end
        local target = candidates[index]
        -- FireServer does not yield: distinct targets are dispatched in one heartbeat.
        local ok, err = pcall(function() remote:FireServer('Repair', target.health) end)
        if ok then
            state.requests = state.requests + 1
            state.lastBatchSize = state.lastBatchSize + 1
            if state.lastBatchSize == 1 then
                state.lastDistance, state.lastHealthRatio = target.distance, target.ratio
            end
        else
            state.lastError = tostring(err)
        end
    end
    if state.lastBatchSize > 0 then
        state.batches = state.batches + 1
        state.status = 'Build/repair batch requested'
        local ok, err = pcall(animateRepair, player, character, hammer)
        if not ok then state.lastAnimationError = tostring(err) end
    else
        state.status = 'Repair request failed'
    end
end
table.insert(connections, RunService.Heartbeat:Connect(function(dt)
    if destroyed then return end
    if not state.enabled then elapsed = 0; stopRepairAnimation(); return end
    local character = Players.LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass('Humanoid')
    if not state.animations or not character or not humanoid or humanoid.Health <= 0
        or (animationTool and animationTool.Parent ~= character) then stopRepairAnimation() end
    elapsed = elapsed + dt
    local interval = setting(state.interval, 0.15, 0.05, 5)
    if elapsed < interval then return end
    -- Never catch up with a burst after a stalled frame.
    elapsed = elapsed % interval
    local ok, err = pcall(step)
    if not ok or state.lastBatchSize == 0 then stopRepairAnimation() end
    if not ok then state.lastError, state.status = tostring(err), 'Repair scan failed' end
end))

-- END EMBEDDED gb_auto_repair.lua
end)

start('parry', function()
-- BEGIN EMBEDDED gb_auto_shove_animated.lua
-- Experimental direct brace requests; owned axe may remain in Backpack.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBAutoShove then env.GBAutoShove.destroy() end
local Players = game:GetService('Players')
local player = Players.LocalPlayer
local state = {enabled=true, mode='PartialParryAnimated', revision='edge-retry-1', range=12, autoFace=false, requestInterval=0.12, estimatedImpact=0.83,
    attempts=0, parries=0, blocks=0, damageEvents=0, counterRequests=0, skippedCounters=0, shoveAnimations=0, parryUntil=0, counterStart=0.45, counterEnd=0.9, counterDelay=0, recoveryReleases=0, skipBlockRecovery=true, manualUntil=0, autoEvade=false, dodges=0, status='Starting'}
env.GBAutoShove = state
local connection
local evasionConnection
local dodgeHuman
local dodgeDirection,dodgeUntil,dodgeChecked=nil,0,0
local dodgeOrigin
local dodgeRenderName='GBVisuals.SapperEvasion'
local function endDodge()
    if dodgeOrigin and dodgeHuman and dodgeHuman.Parent then
        local root=dodgeHuman.Parent:FindFirstChild('HumanoidRootPart')
        if root then state.lastDodgeDistance=(root.Position-dodgeOrigin).Magnitude end
    end
    dodgeOrigin=nil
    dodgeDirection=nil
    if dodgeHuman then
        pcall(function() dodgeHuman:Move(Vector3.zero,false) end)
    end
    dodgeHuman=nil
end
local inputConnection, inputEndConnection
local braceConnection, braceCharacter
local blockModule, originalBlockEntered, blockWrapper
local directRemote
local function stopDirect()
    if directRemote then pcall(function() directRemote:FireServer('StopBraceBlock') end); directRemote=nil end
end
-- Read the real weapon controller so custom/mobile input paths also pause defense.
local attackController, controllerChecked = nil, 0
local function manualBusy()
    local character=player.Character
    local tool=character and character:FindFirstChildOfClass('Tool')
    if not tool then return false end
    if not attackController or attackController.tool~=tool or attackController.character~=character
        or os.clock()-controllerChecked>0.5 then
        attackController=nil
        controllerChecked=os.clock()
        if type(filtergc)=='function' then
            local ok,list=pcall(filtergc,'table',{Keys={'tool','equipped','player'}},false)
            if ok and type(list)=='table' then
                for _,v in ipairs(list) do
                    if v.player==player and v.character==character and v.tool==tool and v.equipped then
                        attackController=v;break
                    end
                end
            end
        end
    end
    local v=attackController
    if not v then return true end -- Unknown weapon state: give manual input priority.
    return v.m1Down==true or v.mouse2Down==true or v.shoveActive==true
        or v.powerHold==true or (v.stance~=nil and v.stance~='Hold')
end
-- Grab and treatment animations temporarily own character orientation.
local function rotationBlocked(character)
    if not character then return true end
    local humanoid=character:FindFirstChildOfClass('Humanoid')
    local root=character:FindFirstChild('HumanoidRootPart')
    if not humanoid or not root or humanoid.Health<=0 or root.Anchored
        or humanoid.Sit or humanoid.PlatformStand or humanoid:GetAttribute('BraceStruggling')~=nil then return true end
    local values=character:FindFirstChild('UserStates')
    local grabbed=values and values:FindFirstChild('Grabbed')
    local pin=values and values:FindFirstChild('Pin')
    if (grabbed and grabbed.Value>0) or (pin and pin.Value~='None') then return true end
    if character:FindFirstChild('HealCancelControl') then return true end
    local care=env.GBTeamCare
    return care and care.shouldHold and care.shouldHold() or false
end
local cosmeticTrack
local function stopCosmetic()
    if cosmeticTrack then pcall(function() cosmeticTrack:Stop(0.05) end);cosmeticTrack=nil end
end
local function playCosmeticShove()
    -- Only a compatible equipped weapon; never equip or change input/cooldowns.
    if rotationBlocked(player.Character) then return end
    local aura=env.GBKillAura
    if aura and aura.enabled and (aura.attackInProgress or aura.status=='Finishing swing follow-through' or aura.cuirassierActive) then return end
    if manualBusy() then return end
    local controller=attackController
    local track=controller and controller.animations and controller.animations.Shove
    if track and not track.IsPlaying then
        local ok,err=pcall(function() track:Play(0.05,1,1) end)
        if ok then cosmeticTrack=track;state.shoveAnimations+=1
        else state.animationError=tostring(err) end
    end
end
-- BEGIN COUNTER BOOKKEEPING
local observed = setmetatable({}, {__mode='k'})
local countered = setmetatable({}, {__mode='k'})
local pendingCounters = setmetatable({}, {__mode='k'})
local attackEpoch = setmetatable({}, {__mode='k'})
local function observeAttack(model,value)
    if observed[model]~=value then
        attackEpoch[model]=(attackEpoch[model] or 0)+1
        observed[model]=value
        pendingCounters[model]=nil
        countered[model]=nil
    end
end
local function reserveCounter(model,torso,body)
    if observed[model]~='Swing' or countered[model] or pendingCounters[model] then return end
    local entry={model=model,torso=torso,body=body,epoch=attackEpoch[model]}
    pendingCounters[model]=entry
    return entry
end
local function releaseCounter(entry)
    if pendingCounters[entry.model]==entry then pendingCounters[entry.model]=nil end
end
local function counterCurrent(entry)
    return observed[entry.model]=='Swing' and attackEpoch[entry.model]==entry.epoch
end
local function commitCounter(entry)
    if counterCurrent(entry) then countered[entry.model]=true end
end
-- END COUNTER BOOKKEEPING
local lastHuman, lastHealth
local function enemyState(m)
    local s=m:FindFirstChild('State')
    return s and s.Value or m:GetAttribute('CurrentState')
end
function state.destroy()
    state.enabled=false
    stopCosmetic()
    stopDirect()
    if connection then connection:Disconnect() end
    if evasionConnection then evasionConnection:Disconnect() end
    game:GetService('RunService'):UnbindFromRenderStep(dodgeRenderName)
    endDodge()
    if inputConnection then inputConnection:Disconnect() end
    if inputEndConnection then inputEndConnection:Disconnect() end
    if braceConnection then braceConnection:Disconnect() end
    if blockModule and blockModule.Entered==blockWrapper then blockModule.Entered=originalBlockEntered end
    if env.GBAutoShove==state then env.GBAutoShove=nil end
end
-- Use the game's own Exited cleanup; do not edit Anchored or Pin independently.
local hookOK,hookError=pcall(function()
    blockModule=require(game.ReplicatedStorage.Modules.Gameplay.CharacterStates.SapperBlock)
    originalBlockEntered=blockModule.Entered
    blockWrapper=function(block,...)
        local result=table.pack(originalBlockEntered(block,...))
        local manager=block.StateManager
        if state.enabled and state.skipBlockRecovery and manager and manager.Character==player.Character then
            task.defer(function()
                if state.enabled and manager.ActiveStates.SapperBlock==block then
                    local ok,err=pcall(manager.RemoveState,manager,'SapperBlock')
                    if ok then
                        state.recoveryReleases+=1
                        -- Actual attack input pauses defense; recovery alone must not cancel a fresh brace.
                        local animation=manager:GetAnimation('SapperBlock')
                        if animation and animation.IsPlaying then animation:Stop(0.08) end

                    else state.lastError=tostring(err) end
                end
            end)
        end
        return table.unpack(result,1,result.n)
    end
    blockModule.Entered=blockWrapper
end)
if not hookOK then state.recoveryHookError=tostring(hookError) end
local inputs=game:GetService('UserInputService')
local attackHeld=false
local function isAttack(input)
    return input.UserInputType==Enum.UserInputType.MouseButton1 or input.KeyCode==Enum.KeyCode.ButtonR2
end
inputConnection=inputs.InputBegan:Connect(function(input,processed)
    if processed or inputs:GetFocusedTextBox() or not isAttack(input) then return end
    attackHeld=true
    stopCosmetic()
    state.manualUntil=os.clock()+0.15
    stopDirect()
end)
inputEndConnection=inputs.InputEnded:Connect(function(input)
    if not isAttack(input) then return end
    attackHeld=false
    state.manualUntil=math.max(state.manualUntil,os.clock()+0.15)
end)
-- Evasion is independent of weapon input: it never starts an attack or teleports.
local function dodgeCandidate(c,human,root,threats)
    local ray=RaycastParams.new()
    ray.FilterType=Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances={c,workspace:FindFirstChild('Zombies'),workspace.CurrentCamera}
    local origin=root.Position
    local travel=math.min(9,math.max(0,human.WalkSpeed)*0.45+1)
    if travel<1 then return end
    local best,bestScore=nil,-math.huge
    for i=0,15 do
        local theta=i*math.pi/8
        local dir=Vector3.new(math.cos(theta),0,math.sin(theta))
        local step=dir*travel
        local blocked=workspace:Blockcast(CFrame.new(origin),Vector3.new(2,3,2),step,ray)
        local safe=not blocked
        for _,fraction in ipairs({0.5,1}) do
            if not safe then break end
            local floor=workspace:Raycast(origin+step*fraction+Vector3.new(0,2,0),Vector3.new(0,-8,0),ray)
            safe=floor~=nil and floor.Normal.Y>0.65 and origin.Y-floor.Position.Y<4.5
                and floor.Position.Y-origin.Y<1.5 and floor.Material~=Enum.Material.Water
        end
        if safe then
            local endpoint=origin+step
            local score=math.huge
            for _,position in ipairs(threats) do
                local delta=endpoint-position
                score=math.min(score,Vector3.new(delta.X,0,delta.Z).Magnitude)
            end
            if score>bestScore then best,bestScore=dir,score end
        end
    end
    return best,bestScore
end
evasionConnection=game:GetService('RunService').Heartbeat:Connect(function()
    if not state.enabled or not state.autoEvade then if dodgeDirection then endDodge() end;return end
    local now=os.clock()
    if now-dodgeChecked<0.08 then return end
    dodgeChecked=now
    local ok,err=pcall(function()
        local c=player.Character
        local h=c and c:FindFirstChildOfClass('Humanoid')
        local root=c and c:FindFirstChild('HumanoidRootPart')
        if not h or h.Health<=0 or not root or root.Anchored or h.Sit then endDodge();return end
        local threats={}
        local zombies=workspace:FindFirstChild('Zombies')
        if zombies then for _,m in ipairs(zombies:GetChildren()) do
            local r=m:FindFirstChild('HumanoidRootPart')
            local health=m:FindFirstChildOfClass('Humanoid')
            if m:GetAttribute('Type')=='Sapper' and enemyState(m)~='Spawn' and r and health and health.Health>0
                and (r.Position-root.Position).Magnitude<=9 then
                local ref=m:FindFirstChild('ClientRef')
                local body=ref and ref.Value
                local ac=body and body:FindFirstChildOfClass('AnimationController')
                local an=ac and ac:FindFirstChildOfClass('Animator')
                if enemyState(m)~='Swing' then threats[#threats+1]=r.Position
                elseif an then for _,track in ipairs(an:GetPlayingAnimationTracks()) do
                    if track.Animation.Name=='Axe_Swing' and track.TimePosition>=0.05 and track.TimePosition<=1 then
                        threats[#threats+1]=r.Position;break
                    end
                end end
            end
        end end
        state.evasionThreats=#threats
        if #threats<2 or now<dodgeUntil then return end
        local direction,clearance=dodgeCandidate(c,h,root,threats)
        if not direction then state.evasionStatus='No clear grounded dodge route';return end
        if dodgeHuman~=h then endDodge();dodgeHuman=h end
        dodgeOrigin=root.Position
        dodgeDirection,dodgeUntil=direction,now+0.45
        state.dodges+=1
        state.evasionStatus='Short evasive movement'
        state.predictedDodgeClearance=clearance
    end)
    if not ok then state.evasionError=tostring(err);endDodge() end
end)
game:GetService('RunService'):BindToRenderStep(dodgeRenderName,Enum.RenderPriority.Last.Value+2,function()
    if not dodgeDirection then return end
    local h=dodgeHuman
    if not state.enabled or not state.autoEvade or os.clock()>=dodgeUntil or not h or h.Health<=0
        or not player.Character or h.Parent~=player.Character or rotationBlocked(player.Character) then endDodge();return end
    h:Move(dodgeDirection,false)
end)
connection=game:GetService('RunService').Heartbeat:Connect(function(dt)
    if not state.enabled then return end
    local ok,err=pcall(function()
        local c=player.Character
        local human=c and c:FindFirstChildOfClass('Humanoid')
        if human~=lastHuman then lastHuman,lastHealth=human,human and human.Health end
        if human and lastHealth and human.Health<lastHealth then state.damageEvents+=1; state.lastDamage=lastHealth-human.Health end
        lastHealth=human and human.Health
        if not human or human.Health<=0 then stopDirect();state.status='Waiting for spawn';return end
        if rotationBlocked(c) then
            stopDirect();endDodge();stopCosmetic()
            state.status='Facing paused for grab or treatment';return
        end
        local care=env.GBTeamCare
        if care and care.shouldHold() then stopDirect();state.status='Yielding to surgeon treatment';return end
        if braceCharacter~=c then
            if braceConnection then braceConnection:Disconnect() end
            braceCharacter=c
            braceConnection=c:GetAttributeChangedSignal('BraceBlock'):Connect(function()
                if state.enabled and os.clock()>=state.parryUntil and not manualBusy() and os.clock()>=state.manualUntil and directRemote and (state.visibleThreats or 0)>0
                    and player.Character==c and human.Health>0 and not c:GetAttribute('BraceBlock') then
                    -- One event-driven rearm per clear; periodic retry remains bounded.
                    local ok,err=pcall(function() directRemote:FireServer('BraceBlock') end)
                    state.lastRequest=os.clock()
                    state.immediateRearms=(state.immediateRearms or 0)+1
                    if not ok then state.lastError=tostring(err) end
                end
            end)
        end
        local manualOverride=attackHeld or manualBusy() or os.clock()<state.manualUntil
        if manualOverride then stopDirect() end
        local root=c:FindFirstChild('HumanoidRootPart')
        if not root then stopDirect();return end
        local ownedPack=player:FindFirstChildOfClass('Backpack')
        local counterAxe=c:FindFirstChild('Axe') or (ownedPack and ownedPack:FindFirstChild('Axe'))
        local counterRemote=counterAxe and counterAxe:FindFirstChild('RemoteEvent')
        local target,nearest,bestScore=nil,state.range,math.huge
        local visible,attackers=0,0
        local counterTargets={}
        local params=RaycastParams.new()
        params.FilterType=Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances={c,workspace:FindFirstChild('Zombies'),workspace.CurrentCamera}
        local zombies=workspace:FindFirstChild('Zombies')
        if not zombies then stopDirect();state.status='No zombies';return end
        for _,m in ipairs(zombies:GetChildren()) do
            if m:GetAttribute('Type')=='Sapper' then
                local s=enemyState(m)
                local prior=observed[m]
                observeAttack(m,s)
                if s~=prior then
                    if s=='Parried' and prior then state.parries+=1;state.lastOutcome='Server state Parried'
                    elseif s=='Blocked' and prior then state.blocks+=1;state.lastOutcome='Server state Blocked' end
                    if s=='Blocked' or s=='Parried' then
                        state.lastOutcomeViral=m:HasTag('ViralSapper')
                        local equipped=c:FindFirstChildOfClass('Tool')
                        state.lastOutcomeWeapon=equipped and equipped.Name or 'None'
                        if s=='Blocked' and state.lastOutcomeViral then state.viralBlocks=(state.viralBlocks or 0)+1 end
                    end
                end
                local h=m:FindFirstChildOfClass('Humanoid')
                local r=m:FindFirstChild('HumanoidRootPart')
                if h and h.Health>0 and r then
                    local delta=r.Position-root.Position
                    local distance=delta.Magnitude
                    if distance>0.001 and distance<=state.range then
                        local ref=m:FindFirstChild('ClientRef')
                        local body=ref and ref.Value
                        local torso=body and (body:FindFirstChild('Torso') or body.PrimaryPart)
                        if torso then
                            local obstruction=workspace:Raycast(root.Position,torso.Position-root.Position,params)
                            if not obstruction or obstruction.Instance:IsDescendantOf(body) then
                                visible+=1
                                local attacking=s=='Swing'
                                if attacking then attackers+=1 end
                                local score=distance+(attacking and -1000 or 0)
                                if attacking then
                                    local ac=body:FindFirstChildOfClass('AnimationController')
                                    local animator=ac and ac:FindFirstChildOfClass('Animator')
                                    if animator then
                                        for _,track in ipairs(animator:GetPlayingAnimationTracks()) do
                                            if track.Animation and track.Animation.Name=='Axe_Swing' then
                                                if counterRemote and distance<=6 and not countered[m] and not pendingCounters[m]
                                                    and track.TimePosition>=state.counterStart and track.TimePosition<=state.counterEnd then
                                                    local entry=reserveCounter(m,torso,body)
                                                    if entry then counterTargets[#counterTargets+1]=entry end
                                                end

                                                local remaining=state.estimatedImpact-track.TimePosition
                                                -- Prefer imminent swings; deprioritize recovery after the estimated impact.
                                                score=score+(remaining>=-0.2 and math.abs(remaining)*100 or 200)
                                                break
                                            end
                                        end
                                    end
                                end
                                if score<bestScore then target,nearest,bestScore=m,distance,score end
                            end
                        end
                    end
                end
            end
        end
        local backpack=player:FindFirstChildOfClass('Backpack')
        local axe=c:FindFirstChild('Axe') or (backpack and backpack:FindFirstChild('Axe'))
        local remote=axe and axe:FindFirstChild('RemoteEvent')
        state.visibleThreats,state.attackingThreats=visible,attackers
        if not target or not remote then
            stopDirect();state.status='Waiting for visible nearby sapper and owned axe';return
        end
        if #counterTargets>0 then
            -- Keep brace up during scheduling. Only release at the actual counter dispatch.
            state.parryUntil=0
            task.delay(state.counterDelay,function()
                local ok,err=pcall(function()
                    if not state.enabled or env.GBAutoShove~=state or player.Character~=c or human.Health<=0 then return end
                    local valid={}
                    for _,entry in ipairs(counterTargets) do
                        releaseCounter(entry)
                        local health=entry.model:FindFirstChildOfClass('Humanoid')
                        local enemyRoot=entry.model:FindFirstChild('HumanoidRootPart')
                        local currentRef=entry.model:FindFirstChild('ClientRef')
                        local reason
                        if not counterCurrent(entry) or enemyState(entry.model)~='Swing' then reason='Attack changed'
                        elseif not health or health.Health<=0 or not enemyRoot then reason='Target removed/dead'
                        elseif not currentRef or currentRef.Value~=entry.body or entry.torso.Parent~=entry.body then reason='Rendered body changed'
                        elseif (enemyRoot.Position-root.Position).Magnitude>6 then reason='Moved out of counter range'
                        elseif counterAxe.Parent~=c and counterAxe.Parent~=backpack then reason='Owned axe unavailable'
                        else
                            local blocked=workspace:Raycast(root.Position,entry.torso.Position-root.Position,params)
                            if blocked and not blocked.Instance:IsDescendantOf(entry.body) then reason='Line of sight blocked' end
                        end
                        if reason then state.skippedCounters+=1;state.lastCounterSkip=reason
                        else valid[#valid+1]=entry end
                    end
                    if #valid==0 then return end
                    counterRemote:FireServer('StopBraceBlock')
                    local sent=0
                    for _,entry in ipairs(valid) do
                        local success,failure=pcall(function()
                            counterRemote:FireServer('FeedbackStun',entry.model,entry.torso.Position)
                        end)
                        if success then
                            commitCounter(entry)
                            sent+=1
                            state.counterRequests+=1
                            state.lastCounterDistance=(entry.model.HumanoidRootPart.Position-root.Position).Magnitude
                            state.lastCounterWindow=entry.model:GetAttribute('ParryWindow')
                        else state.lastError=tostring(failure) end
                    end
                    if sent>0 then playCosmeticShove() end
                    if state.enabled and env.GBAutoShove==state and player.Character==c and human.Health>0
                        and not attackHeld and not manualBusy() then
                        counterRemote:FireServer('BraceBlock')
                        directRemote=counterRemote
                        state.lastRequest=os.clock()
                        state.dispatchRearms=(state.dispatchRearms or 0)+1
                    end
                end)
                for _,entry in ipairs(counterTargets) do releaseCounter(entry) end
                if not ok then state.lastError=tostring(err) end
            end)
        end
        if manualOverride then state.status='Manual attack priority; timed counters still enabled';return end
        if os.clock()<state.parryUntil then state.status='Brace released for timed counter-shove';return end
        state.targetState=enemyState(target)
        state.targetDistance=nearest
        if directRemote~=remote then stopDirect() end
        if not directRemote or not c:GetAttribute('BraceBlock') then
            if not state.lastRequest or os.clock()-state.lastRequest>=math.max(0.1,state.requestInterval) then
                remote:FireServer('BraceBlock')
                directRemote=remote
                state.lastRequest=os.clock()
                state.attempts+=1
            end
        end
        state.status=attackers>1 and 'Multiple attackers; protection not guaranteed' or 'Brace active; manual facing'
        state.axeInBackpack=axe.Parent==backpack

    end)
    if not ok then state.lastError=tostring(err);stopDirect();state.status='Error; brace stopped' end
end)

-- END EMBEDDED gb_auto_shove_animated.lua
end)

start('aura', function()
-- BEGIN EMBEDDED gb_kill_aura.lua
-- Kiara: configuration-driven melee aura with optional weapon swing animations.
-- Refresh targets at dispatch; leave character orientation alone by default.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBKillAura then env.GBKillAura.destroy() end
local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local player = Players.LocalPlayer
local state = {enabled=true, version='2.5', revision='shared-rendered-target-facing', range=11, allowBackpack=false, maxTargets=3, autoFace=false,
    respectWeaponRange=false, frontOnly=true, hitDelay=0.1, recoveryMargin=0.35,
    headshots=true, avoidBombers=true, bomberDetectionRange=35, headshotRequests=0, animations=true, animationSpeedScale=1, swingAnimations=0,
    anticipateRunners=false, preparationRange=23,
    cuirassierCombat=true, cuirassierRange=11, cuirassierParries=0, cuirassierCounters=0,
    cuirassierRemovals=0, requests=0, swings=0, observedHealthDrops=0, observedRemovals=0, status='Starting'}
env.GBKillAura = state
-- Replicated grab phases plus a living restrained teammate identify rescue work.
function state.rescueVictim(agent)
    local phase=agent:FindFirstChild('State')
    if not phase or (phase.Value~='Grab' and phase.Value~='Tackle' and phase.Value~='Impale') then return end
    local ar=agent:FindFirstChild('HumanoidRootPart')
    if not ar then return end
    for _,mate in ipairs(Players:GetPlayers()) do
        local c=mate~=player and mate.Character
        local h=c and c:FindFirstChildOfClass('Humanoid')
        local r=c and c:FindFirstChild('HumanoidRootPart')
        local values=c and c:FindFirstChild('UserStates')
        local grabbed=values and values:FindFirstChild('Grabbed')
        local pin=values and values:FindFirstChild('Pin')
        if h and h.Health>0 and r and (player.Neutral or mate.Team==player.Team)
            and ((grabbed and grabbed.Value>0) or (pin and pin.Value~='None'))
            and (r.Position-ar.Position).Magnitude<=6 then return c end
    end
end
local connection, busy, elapsed = nil, false, 0
local lastSent=setmetatable({}, {__mode='k'})
local guard, activeSwingTrack
-- Grab and treatment animations temporarily own character orientation.
local function rotationBlocked(character)
    if not character then return true end
    local humanoid=character:FindFirstChildOfClass('Humanoid')
    local root=character:FindFirstChild('HumanoidRootPart')
    if not humanoid or not root or humanoid.Health<=0 or root.Anchored
        or humanoid.Sit or humanoid.PlatformStand or humanoid:GetAttribute('BraceStruggling')~=nil then return true end
    local values=character:FindFirstChild('UserStates')
    local grabbed=values and values:FindFirstChild('Grabbed')
    local pin=values and values:FindFirstChild('Pin')
    if (grabbed and grabbed.Value>0) or (pin and pin.Value~='None') then return true end
    if character:FindFirstChild('HealCancelControl') then return true end
    local care=env.GBTeamCare
    return care and care.shouldHold and care.shouldHold() or false
end
function state.isActionBusy()
    return busy or (activeSwingTrack and activeSwingTrack.IsPlaying) or (guard and guard.active) or false
end
local preparationTracks, preparationConnection = {}, nil
local preparationToken=0
local function stopPreparation()
    preparationToken+=1
    if preparationConnection then preparationConnection:Disconnect();preparationConnection=nil end
    for _,track in ipairs(preparationTracks) do pcall(function() track:Stop(0.06) end) end
    preparationTracks={}
end
local facingHumanoid,previousAutoRotate
local function releaseFacing()
    if facingHumanoid and facingHumanoid.Parent then
        facingHumanoid.AutoRotate=previousAutoRotate
    end
    facingHumanoid=nil
end

local function updateEndlessFacing(dt)
    local part=state.facingPart
    local character=player.Character
    if not state.enabled or not state.endlessFacing or not state.endlessFacing()
        or not part or not part.Parent or os.clock()-(state.facingUpdatedAt or 0)>0.15
        or rotationBlocked(character) then
        releaseFacing()
        return
    end
    local humanoid=character:FindFirstChildOfClass('Humanoid')
    local root=character:FindFirstChild('HumanoidRootPart')
    if facingHumanoid~=humanoid then
        releaseFacing()
        facingHumanoid=humanoid
        previousAutoRotate=humanoid.AutoRotate
        humanoid.AutoRotate=false
    end
    local delta=part.Position-root.Position
    if delta.X*delta.X+delta.Z*delta.Z<0.01 then return end
    local look=root.CFrame.LookVector
    local yaw=math.atan2(look.X,look.Z)
    local targetYaw=math.atan2(delta.X,delta.Z)
    local errorYaw=math.atan2(math.sin(targetYaw-yaw),math.cos(targetYaw-yaw))
    local frameTime=math.min(dt,0.05)
    local step=math.clamp(errorYaw*(1-math.exp(-14*frameTime)),-10*frameTime,10*frameTime)
    if math.abs(step)<0.001 then return end
    local nextYaw=yaw+step
    root.CFrame=CFrame.lookAt(root.Position,root.Position+Vector3.new(math.sin(nextYaw),0,math.cos(nextYaw)))
end

function state.destroy()
    releaseFacing()
    state.enabled=false
    state.facingPart=nil;state.facingAgent=nil
    stopPreparation()
    if connection then connection:Disconnect() end
    if guard then guard.destroy() end
    if activeSwingTrack then pcall(function() activeSwingTrack:Stop(0.08) end);activeSwingTrack=nil end
    if env.GBKillAura==state then env.GBKillAura=nil end
end
local function number(value, fallback, low, high)
    if type(value)~='number' or value~=value then value=fallback end
    return math.clamp(value,low,high)
end
local function weapon(container)
    if not container then return end
    for _,tool in ipairs(container:GetChildren()) do
        local config=tool:FindFirstChild('Configuration')
        local remote=tool:FindFirstChild('RemoteEvent')
        if tool:IsA('Tool') and config and remote and remote:IsA('RemoteEvent')
            and type(config:GetAttribute('Damage'))=='number'
            and type(config:GetAttribute('LimitRange'))=='number'
            and type(config:GetAttribute('PrepareTime'))=='number' then
            local direction=config:FindFirstChild('Up') and 'Up'
            if not direction then
                for _,name in ipairs({'Down','Right','Left'}) do
                    if config:FindFirstChild(name) then direction=name;break end
                end
            end
            if direction then return tool,config,remote,direction end
        end
    end
end
local animationTool,animationController,animationChecked
local preparedChargeSide,lastChargeSide
local function weaponController(tool)
    if animationTool~=tool or not animationChecked or os.clock()-animationChecked>0.75 then
        if animationTool~=tool then preparedChargeSide,lastChargeSide=nil,nil end
        animationTool,animationController,animationChecked=tool,nil,os.clock()
        if type(filtergc)=='function' then
            local ok,list=pcall(filtergc,'table',{Keys={'tool','equipped','player'}},false)
            if ok and type(list)=='table' then
                for _,controller in ipairs(list) do
                    if controller.player==player and controller.tool==tool and controller.equipped
                        and controller.character==player.Character then animationController=controller;break end
                end
            end
        end
    end
    return animationController
end
local function nativeThrustCharge(character,tool)
    if not character:HasTag('Charging') or tool.Parent~=character then return false end
    local controller=weaponController(tool)
    if controller and controller.Stats and controller.Stats.ThrustCharge then return true end
    local name=tool.Name:lower():gsub('sabre','saber')
    return name=='heavy saber' or name=='lance' or name=='pike'
end
local function animateSwing(tool,fallback,followSelection,prepareDuration)
    if rotationBlocked(player.Character) then return fallback end
    local controller=weaponController(tool)
    local direction=fallback
    if controller and followSelection and controller.dirs and controller.dirs[controller.swingType] then direction=controller.swingType end
    if state.animations and controller and controller.tool.Parent==player.Character then
        local ok,err=pcall(function()
            local prefix=controller.preAnimText or ''
            local name=direction=='Up' and 'SwingDown' or (direction=='Down' and 'Thrust' or ('Swing'..direction))
            local tracks=controller.animations or {}
            local function findAnimation(trackName)
                return tracks[prefix..trackName] or tracks[trackName]
            end
            local function selectAnimations()
                local charging=controller.character and controller.character:HasTag('Charging')
                if not charging then preparedChargeSide,lastChargeSide=nil,nil end
                if charging and not (controller.Stats and controller.Stats.ThrustCharge) then
                    local side=preparedChargeSide
                    if not side then
                        local selected=controller.swingType
                        if selected=='Left' or selected=='Right' then side=selected
                        elseif direction=='Left' or direction=='Right' then side=direction
                        else side=lastChargeSide=='Left' and 'Right' or 'Left' end
                    end
                    local prepare=findAnimation('ChargePrepare'..side)
                    local hold=findAnimation('ChargeHold'..side)
                    local swing=findAnimation('ChargeSwing'..side)
                    if prepare and hold and swing then return prepare,hold,swing,side end
                end
                local prepareSuffix=direction=='Up' and 'Down' or (direction=='Down' and 'Thrust' or direction)
                local holdSuffix=direction=='Up' and 'Up' or (direction=='Down' and 'Thrust' or direction)
                return findAnimation('Prepare'..prepareSuffix),findAnimation('Hold'..holdSuffix),
                    findAnimation(name) or findAnimation('Thrust')
            end
            local function stopChargePoses()
                for _,trackName in ipairs({'ChargeHoldLeft','ChargeHoldRight','ChargePrepareLeft','ChargePrepareRight'}) do
                    local stale=findAnimation(trackName)
                    if stale and stale.IsPlaying then stale:Stop(0.04) end
                end
            end
            local prepare,hold,track,chargeSide=selectAnimations()
            if prepareDuration then
                -- Combat can become ready before a slowed visual finishes.
                -- Keep the current follow-through instead of cutting it off
                -- to draw back for another swing.
                if activeSwingTrack and activeSwingTrack.IsPlaying then return end
                stopPreparation()
                stopChargePoses()
                preparedChargeSide=chargeSide
                local token=preparationToken
                local function playHold()
                    if token~=preparationToken or not state.enabled or env.GBKillAura~=state
                        or not state.animations or tool.Parent~=player.Character or not controller.equipped
                        or rotationBlocked(player.Character) then return end
                    prepare,hold,track,chargeSide=selectAnimations()
                    preparedChargeSide=chargeSide
                    if hold then
                        preparationTracks[#preparationTracks+1]=hold
                        hold.Priority=Enum.AnimationPriority.Action3
                        hold:Play(0.04,1,1)
                        state.holdAnimations=(state.holdAnimations or 0)+1
                    end
                end
                if prepare then
                    preparationTracks[#preparationTracks+1]=prepare
                    prepare.Looped=false
                    prepare.Priority=Enum.AnimationPriority.Action3
                    preparationConnection=prepare.Stopped:Once(playHold)
                    -- Reserve the end of the existing preparation window for
                    -- the drawn-back hold pose; do not add combat delay.
                    local speed=prepare.Length>0 and prepare.Length/math.max(0.05,prepareDuration*0.8) or 1
                    prepare:Play(0.04,1,speed)
                    state.prepareAnimations=(state.prepareAnimations or 0)+1
                else playHold() end
                return
            end
            stopPreparation()
            stopChargePoses()
            if track then
                local config=tool:FindFirstChild('Configuration')
                local duration=number(config and config:GetAttribute('SwingTime'),1.05,0.2,5)
                local length=track.Length
                local scale=number(state.animationSpeedScale,1,0.25,1)
                local speed=math.min(1,length>0 and length/duration or 1)*scale
                -- Let the complete visual finish rather than repeatedly snapping
                -- an unfinished axe swing back to the beginning.
                if activeSwingTrack and activeSwingTrack.IsPlaying then return end
                track.Looped=false
                track.Priority=Enum.AnimationPriority.Action3
                if chargeSide then speed*=1.25 end
                track:Play(0.1,1,speed)
                lastChargeSide,preparedChargeSide=chargeSide,nil
                state.lastAnimationTrack=chargeSide and ('ChargeSwing'..chargeSide) or name
                state.animationSpeed=speed
                activeSwingTrack=track
                state.swingAnimations+=1
            end
        end)
        if not ok then state.lastAnimationError=tostring(err) end
    end
    return direction
end
-- A prepared side swing can meet several separately timed sword attacks.
-- Keep this coordinator separate from ordinary swings so it never competes
-- with the regular loop for the same weapon's preparation/cooldown.
local function createCuirassierGuard()
    local g={active=false,epoch=0,actors={},nextReady=0,windowUntil=0,generation=0,lastSwordEvent=0}
    local supportTool,supportAt,supportDirection,supportCooldown
    local function urgent(ctx,entry)
        if state.rescueVictim(entry.agent) then return true end
        local kind=entry.agent:GetAttribute('Type')
        if kind~='Normal' and kind~='Fast' then return false end
        local enemyRoot=entry.agent:FindFirstChild('HumanoidRootPart')
        local distance=enemyRoot and (enemyRoot.Position-ctx.root.Position).Magnitude or entry.distance
        return distance<=5
    end
    local function supported(ctx)
        local now=os.clock()
        supportTool,supportAt,supportDirection,supportCooldown=ctx.tool,now,nil,0.3
        if type(filtergc)=='function' then
            local ok,controllers=pcall(filtergc,'table',{Keys={'tool','equipped','player'}},false)
            if ok and type(controllers)=='table' then
                for _,controller in ipairs(controllers) do
                    if controller.player==player and controller.tool==ctx.tool and controller.equipped and controller.dirs then
                        local preferred=controller.swingType
                        if not controller.dirs[preferred] then preferred=controller.lastSwingType end
                        if preferred and controller.dirs[preferred] then
                            supportDirection=preferred
                        else
                            supportDirection=controller.dirs.Up and 'Up' or (controller.dirs.Down and 'Down' or (controller.dirs.Right and 'Right' or (controller.dirs.Left and 'Left')))
                        end
                        supportCooldown=number(controller.cooldown,0.3,0,2)
                        break
                    end
                end
            end
        end
        if not supportDirection then
            if ctx.tool:GetAttribute('MeleeType')=='Axe' or ctx.config:FindFirstChild('Left') then supportDirection='Left'
            elseif ctx.config:FindFirstChild('Right') then supportDirection='Right' end
        end
        return supportDirection,supportCooldown
    end
    local function valid(epoch)
        return g.active and g.epoch==epoch and g.ctx and g.ctx.live()
    end
    local function deactivate()
        g.active=false;g.epoch+=1;g.preparedAt=nil;g.preparing=false;g.windowUntil=0
        state.cuirassierActive=false
        stopPreparation()
    end
    local prepare,beginSwing
    local function send(agent,part,health,delta,counter)
        local ctx=g.ctx
        if not ctx or not ctx.live() or os.clock()>=g.windowUntil then return false end
        if not g.contacts[agent] and g.unique>=g.cap then return false end
        local record=g.actors[agent]
        if record and not g.contacts[agent] and g.guardUsed>=g.guardSlots then return false end
        local headshot=part.Name=='Head'
        ctx.remote:FireServer('HitZombieZM',agent,part.Position,headshot,delta.Unit*25,part.Name,-delta.Unit,g.direction)
        if not g.contacts[agent] then
            g.unique+=1
            if record then g.guardUsed+=1 end
        end
        g.contacts[agent]=true
        lastSent[agent]=state.swings
        state.requests+=1
        if headshot then state.headshotRequests+=1 end
        state.lastHitPart=part.Name;state.lastTargetType=agent:GetAttribute('Type')
        state.lastHitPosition=part.Position;state.lastHitDistance=delta.Magnitude
        state.lastBatchSize=g.unique
        if record then
            record.lastContact=os.clock()
            if counter then record.lastCounter=record.lastContact;state.cuirassierCounters+=1
            else record.lastGuard=record.lastContact;record.guardGeneration=g.generation end
        end
        return true
    end
    local function guardTarget(record,counter)
        if not g.ctx then return end
        local name=counter and state.headshots and 'Head' or 'Right Arm'
        local part,health,delta=g.ctx.target(record.agent,name)
        if not part and name=='Right Arm' then part,health,delta=g.ctx.target(record.agent,'Left Arm') end
        if not part or delta.Magnitude>math.min(number(state.range,11,0,30),11) then return end
        return part,health,delta
    end
    local function contact(record,counter)
        local part,health,delta=guardTarget(record,counter)
        if not part then return false end
        return send(record.agent,part,health,delta,counter)
    end
    prepare=function()
        if not valid(g.epoch) or g.preparedAt or g.preparing then return end
        local epoch=g.epoch
        g.preparing=true
        task.spawn(function()
            while valid(epoch) and (busy or os.clock()<g.nextReady or (activeSwingTrack and activeSwingTrack.IsPlaying)) do task.wait(0.02) end
            if valid(epoch) then
                local ok,err=pcall(function()
                    animateSwing(g.ctx.tool,g.sideDirection or g.ctx.direction,false,number(g.ctx.config:GetAttribute('PrepareTime'),0.4,0.05,5)+0.02)
                    g.ctx.remote:FireServer('PrepareSwing')
                    g.preparedAt=os.clock()
                    g.readyAt=g.preparedAt+number(g.ctx.config:GetAttribute('PrepareTime'),0.4,0.05,5)+0.02
                    state.status='Preparing cuirassier guard'
                end)
                if not ok then state.lastError=tostring(err) end
            end
            if g.epoch==epoch then g.preparing=false end
        end)
    end
    beginSwing=function(counter,emergency)
        local now=os.clock()
        state.guardBeginAttempts=(state.guardBeginAttempts or 0)+1
        if not valid(g.epoch) then state.guardBeginFailure='invalid';return false end
        if busy and not emergency then state.guardBeginFailure='busy';return false end
        if not g.preparedAt and not emergency then state.guardBeginFailure='unprepared';return false end
        if not emergency and now<g.readyAt then state.guardBeginFailure='not-ready';return false end
        if now<g.nextReady then state.guardBeginFailure='cooldown';return false end
        local ctx=g.ctx
        g.preparedAt=nil
        local duration=number(ctx.config:GetAttribute('SwingTime'),1.05,0.2,5)
        g.nextReady=now+duration+(g.cooldown or 0.3)
        g.windowUntil=now+math.max(0.15,duration-0.05)
        g.generation+=1
        g.direction=counter and ctx.direction or g.sideDirection
        g.contacts={};g.unique=0
        local dc=ctx.config:FindFirstChild(g.direction)
        local cap=(dc and dc:GetAttribute('MaxHits')) or ctx.config:GetAttribute('MaxHits')
        g.cap=math.min(math.floor(number(cap,3,1,16)),math.floor(number(state.maxTargets,3,1,16)))
        local minimum=emergency and 0 or 1
        g.guardSlots=math.max(minimum,g.cap-math.min(g.cap-minimum,g.urgentCount or 0))
        g.guardUsed=0
        ctx.remote:FireServer('Swing',g.direction=='Up' and 'Over' or (g.direction=='Down' and 'Down' or 'Side'),g.direction)
        animateSwing(ctx.tool,g.direction,false)
        state.swings+=1;state.lastBatchSize=0
        state.guardBeginSuccess=(state.guardBeginSuccess or 0)+1
        state.status=counter and 'Cuirassier thrust counter' or 'Cuirassier side guard'
        local epoch,generation=g.epoch,g.generation
        -- Reserve slots for known duelists; fill remaining slots with the usual
        -- head/body hits so a lone cuirassier does not starve ordinary zombies.
        local slots=math.max(0,g.cap-math.min(g.guardSlots,g.threats or 0))
        if slots>0 then
            task.delay(0.1,function()
                if not valid(epoch) or g.generation~=generation then return end
                local ok,err=pcall(function()
                    local candidates=g.ctx.collect()
                    for pass=1,2 do
                        for _,entry in ipairs(candidates) do
                            if slots<=0 then break end
                            local kind=entry.agent:GetAttribute('Type')
                            local close=urgent(g.ctx,entry)
                            if kind~='Cuirassier' and not g.contacts[entry.agent] and ((pass==1)==close) then
                                local part,health,delta=g.ctx.target(entry.agent)
                                if part and send(entry.agent,part,health,delta,false) then slots-=1 end
                            end
                        end
                    end
                end)
                if not ok then state.lastError=tostring(err) end
            end)
        end
        prepare()
        return true
    end
    local function onSword(record,value)
        record.lastHandledValue=value
        g.lastSwordEvent=os.clock()
        if (value=='Prepare' or value=='Swing' or value=='Thrust' or value=='Charge') and not g.active then
            g.active=true
            g.epoch+=1
            g.preparedAt=nil
            g.preparing=false
        end
        if value=='Prepare' or value=='Swing' or value=='Charge' then record.counterToken+=1 end
        if value=='Parry' and record.lastGuard and os.clock()-record.lastGuard<1.5 then
            state.cuirassierParries+=1
        end
        if not valid(g.epoch) then return end
        if value=='Prepare' then prepare()
        elseif value=='Swing' then
            if (os.clock()<g.windowUntil and g.direction==g.sideDirection) or beginSwing(false,true) then
                if record.guardGeneration~=g.generation then
                    if guardTarget(record,false) then contact(record,false) end
                end
            else state.cuirassierMissedWindows=(state.cuirassierMissedWindows or 0)+1 end
        elseif value=='Thrust' then
            record.counterToken+=1
            local token,epoch=record.counterToken,g.epoch
            task.spawn(function()
                -- WeaponState's hit phase is shorter than the thrust animation.
                -- Do not cancel merely because it changes back to None.
                task.wait(0.15)
                for _=1,16 do
                    if not valid(epoch) or record.counterToken~=token or record.agent.Parent~=g.ctx.zombies then return end
                    if os.clock()<g.windowUntil or beginSwing(true,true) then
                        if guardTarget(record,true) then contact(record,true) end
                        return
                    end
                    prepare();task.wait(0.05)
                end
            end)
        end
    end
    function g.update(ctx)
        if not g.ctx or g.ctx.character~=ctx.character or g.ctx.tool~=ctx.tool then deactivate() end
        g.ctx=ctx
        if not state.cuirassierCombat then g.destroy();return end
        for agent,record in pairs(g.actors) do
            if agent.Parent~=ctx.zombies then
                if record.lastCounter and os.clock()-record.lastCounter<5 then
                    state.cuirassierRemovals+=1;state.observedRemovals+=1
                    state.status='Cuirassier removed after counter'
                end
                record.connection:Disconnect();record.healthConnection:Disconnect();g.actors[agent]=nil
            end
        end
        for _,agent in ipairs(ctx.zombies:GetChildren()) do
            if agent:GetAttribute('Type')=='Cuirassier' and not g.actors[agent] then
                local sword=agent:FindFirstChild('WeaponState')
                local health=agent:FindFirstChildOfClass('Humanoid')
                if sword and sword:IsA('StringValue') and health then
                    local record={agent=agent,weapon=sword,counterToken=0,lastHealth=health.Health,lastHandledValue=sword.Value}
                    record.connection=sword:GetPropertyChangedSignal('Value'):Connect(function()
                        local ok,err=pcall(onSword,record,sword.Value)
                        if not ok then state.lastError=tostring(err) end
                    end)
                    record.healthConnection=health:GetPropertyChangedSignal('Health'):Connect(function()
                        if record.lastContact and os.clock()-record.lastContact<2 and health.Health<record.lastHealth then state.observedHealthDrops+=1 end
                        record.lastHealth=health.Health
                    end)
                    g.actors[agent]=record
                end
            end
        end
        for _,record in pairs(g.actors) do
            local value=record.weapon.Value
            if value~=record.lastHandledValue then
                local ok,err=pcall(onSword,record,value)
                if not ok then state.lastError=tostring(err) end
            end
        end
        local side,cooldown
        if next(g.actors) then side,cooldown=supported(ctx) end
        local threats=0
        if state.cuirassierCombat and side then
            for agent in pairs(g.actors) do
                local phase=agent:FindFirstChild('State')
                local charging=phase and (phase.Value=='Charge' or phase.Value=='BeginCharge' or phase.Value=='Impale')
                local part,_,delta=ctx.target(agent,'Right Arm')
                if not part then part,_,delta=ctx.target(agent,'Left Arm') end
                if not charging and part and delta.Magnitude<=number(state.cuirassierRange,11,0,15) then threats+=1 end
            end
        end
        g.threats=threats;state.cuirassierThreats=threats
        local incoming=false
        for _,record in pairs(g.actors) do
            local value=record.weapon.Value
            if value=='Prepare' or value=='Swing' or value=='Thrust' or value=='Charge' then
                incoming=true
                break
            end
        end
        g.urgentCount=0
        for _,entry in ipairs(ctx.candidates) do
            if urgent(ctx,entry) then g.urgentCount+=1 end
        end
        if threats>0 and incoming then
            -- An ordinary preparation/swing owns this action until recovery.
            -- Activating the guard here used to cancel the prepared attack.
            if busy and not g.active then
                state.guardDeferred=(state.guardDeferred or 0)+1
                return
            end
            if not g.active then g.active=true;g.epoch+=1;g.preparedAt=nil;g.preparing=false end
            g.sideDirection,g.cooldown=side,cooldown
            state.cuirassierActive=true
            -- The guard activates from an actual Cuirassier sword event. Nearby
            -- idle Cuirassiers must not cancel ordinary weapon attacks.
            -- A walking/unengaged cuirassier may never swing at this distance.
            -- Keep the ordinary exposed-head opportunity instead of waiting forever.
            if g.urgentCount==0 and g.preparedAt and os.clock()>=g.readyAt then
                for agent,record in pairs(g.actors) do
                    if agent:GetAttribute('Stance')~=true and record.weapon.Value~='' then
                        local part,health,delta=ctx.target(agent,state.headshots and 'Head' or 'Right Arm')
                        local phase=agent:FindFirstChild('State')
                        local charging=phase and (phase.Value=='Charge' or phase.Value=='BeginCharge' or phase.Value=='Impale')
                        if part and not charging and beginSwing(true) then
                            local epoch,generation=g.epoch,g.generation
                            task.delay(0.1,function()
                                if not valid(epoch) or generation~=g.generation then return end
                                for candidate,entry in pairs(g.actors) do
                                    if candidate:GetAttribute('Stance')~=true and entry.weapon.Value~='' then
                                        local hit,h,d=ctx.target(candidate,state.headshots and 'Head' or 'Right Arm')
                                        if hit then send(candidate,hit,h,d,true) end
                                    end
                                end
                            end)
                            break
                        end
                    end
                end
            end
            if g.preparedAt and os.clock()>=g.readyAt
                and os.clock()-g.preparedAt>0.9 and os.clock()-g.lastSwordEvent>0.5
                and not busy and beginSwing(true) then
                for agent,record in pairs(g.actors) do
                    if record.weapon.Value~='' then
                        local part,health,delta=guardTarget(record,true)
                        if part then
                            send(agent,part,health,delta,true)
                            break
                        end
                    end
                end
            end
        elseif g.active then deactivate() end
    end
    function g.destroy()
        deactivate()
        for agent,record in pairs(g.actors) do
            record.connection:Disconnect();record.healthConnection:Disconnect();g.actors[agent]=nil
        end
    end
    g.suspend=deactivate
    return g
end
guard=createCuirassierGuard()
connection=RunService.Heartbeat:Connect(function(dt)
    updateEndlessFacing(dt)
    elapsed+=dt
    if elapsed<0.05 then return end
    elapsed=0
    if not state.enabled then stopPreparation();return end
    local ok,err=pcall(function()
        local character=player.Character
        local humanoid=character and character:FindFirstChildOfClass('Humanoid')
        local root=character and character:FindFirstChild('HumanoidRootPart')
        if not root or not humanoid or humanoid.Health<=0 then guard.suspend();state.status='Waiting for spawn';return end
        if rotationBlocked(character) then
            state.facingPart=nil;state.facingAgent=nil;state.facingUpdatedAt=nil
            if activeSwingTrack and activeSwingTrack.IsPlaying then activeSwingTrack:Stop(0.08) end
            stopPreparation();guard.suspend();state.status='Facing paused for grab or treatment';return
        end
        local care=env.GBTeamCare
        if not busy and care and care.shouldHold() then state.facingPart=nil;state.facingAgent=nil;stopPreparation();guard.suspend();state.status='Yielding to surgeon treatment';return end
        local builder=env.GBBuilder
        if not state.isActionBusy() and builder and builder.wantsBuild and builder.wantsBuild() then
            state.facingPart=nil;state.facingAgent=nil;stopPreparation();guard.suspend();state.status='Yielding to safe construction';return
        end
        local backpack=player:FindFirstChildOfClass('Backpack')
        local tool,config,remote,direction=weapon(character)
        if not tool and state.allowBackpack then tool,config,remote,direction=weapon(backpack) end
        if not tool then guard.suspend();state.status='Equip a supported melee weapon';return end
        if nativeThrustCharge(character,tool) then
            releaseFacing()
            state.facingPart=nil;state.facingAgent=nil;state.facingUpdatedAt=nil
            if activeSwingTrack and activeSwingTrack.IsPlaying then activeSwingTrack:Stop(0.08) end
            stopPreparation();guard.suspend()
            state.status='Native thrust charge'
            return
        end
        local zombies=workspace:FindFirstChild('Zombies')
        if not zombies then guard.suspend();state.status='No zombies';return end
        local limit=number(state.range,11,0,30)
        if state.respectWeaponRange then limit=math.min(limit,number(config:GetAttribute('LimitRange'),6,0,30)) end
        local function live()
            return state.enabled and env.GBKillAura==state and player.Character==character
                and humanoid.Health>0 and root.Parent==character and config.Parent==tool
                and not nativeThrustCharge(character,tool)
                and (tool.Parent==character or (state.allowBackpack and tool.Parent==backpack))
        end
        local ignore={character,zombies,workspace.CurrentCamera}
        local nearestBomber
        local detectionRange=number(state.bomberDetectionRange,35,0,60)
        for _,agent in ipairs(zombies:GetChildren()) do
            local kind=agent:GetAttribute('Type')
            if kind=='Barrel' or kind=='Bomber' or agent:HasTag('Bomber') then
                local bodyRoot=agent:FindFirstChild('HumanoidRootPart')
                local health=agent:FindFirstChildOfClass('Humanoid')
                if bodyRoot and health and health.Health>0 then
                    local distance=(bodyRoot.Position-root.Position).Magnitude
                    if distance<=detectionRange and (not nearestBomber or distance<nearestBomber) then
                        nearestBomber=distance
                    end
                end
            end
            local ref=agent:FindFirstChild('ClientRef')
            if ref and ref.Value then ignore[#ignore+1]=ref.Value end
        end
        for _,mate in ipairs(Players:GetPlayers()) do
            if mate.Character then ignore[#ignore+1]=mate.Character end
        end
        state.nearestBomberDistance=nearestBomber
        local sight=RaycastParams.new();sight.FilterType=Enum.RaycastFilterType.Exclude
        sight.FilterDescendantsInstances=ignore;sight.IgnoreWater=true
        local function meleeObstructed(origin,point)
            local params=sight
            local exclusions
            for _=1,8 do
                local hit=workspace:Raycast(origin,point-origin,params)
                if not hit then return false end
                local part=hit.Instance
                local name=part.Name:lower():gsub('[%s_%-]','')
                local folder=workspace:FindFirstChild('IgnoreParts')
                local spawnBarrier=part:IsA('BasePart') and part.Transparency>=0.99
                    and (name=='spawnbarrier' or name=='zombiebarrier'
                        or ((name=='barrier' or name=='doorpass') and folder and part:IsDescendantOf(folder)))
                if not spawnBarrier then return true end
                if not exclusions then
                    exclusions=table.clone(ignore)
                    params=RaycastParams.new()
                    params.FilterType=Enum.RaycastFilterType.Exclude
                    params.IgnoreWater=true
                end
                exclusions[#exclusions+1]=part
                params.FilterDescendantsInstances=exclusions
            end
            return true
        end
        local function hasBomberCover(agent,body)
            local barrel=body:FindFirstChild('HumanoidRootPart') or agent:FindFirstChild('HumanoidRootPart')
            if not barrel then return false end
            local position=barrel.Position
            -- A protected player could still set off a blast beside a teammate.
            for _,mate in ipairs(Players:GetPlayers()) do
                local other=mate~=player and mate.Character
                local human=other and other:FindFirstChildOfClass('Humanoid')
                local otherRoot=other and other:FindFirstChild('HumanoidRootPart')
                if human and human.Health>0 and otherRoot and (otherRoot.Position-position).Magnitude<35 then
                    return false
                end
            end
            local mapName=workspace:GetAttribute('Map')
            local map=type(mapName)=='string' and workspace:FindFirstChild(mapName)
            if not map then return false end
            for _,height in {-1,0,1} do
                local from=root.Position+Vector3.new(0,height,0)
                local hit=workspace:Raycast(from,position-from,sight)
                local wall=hit and hit.Instance
                if not wall or not wall:IsA('BasePart') or not wall.Anchored or not wall.CanCollide
                    or wall.Transparency>0.1 or not wall:IsDescendantOf(map) then return false end
            end
            return true
        end
        local function target(agent,preferredPart,searchLimit,forFacing)
            if not live() or agent.Parent~=zombies or agent:HasTag('Invincible') then return end
            local kind=agent:GetAttribute('Type')
            local bomber=kind=='Barrel' or kind=='Bomber' or agent:HasTag('Bomber')
            local phase=agent:FindFirstChild('State')
            if agent:FindFirstChildOfClass('ForceField') or (phase and phase:IsA('StringValue') and phase.Value=='Spawn') then return end
            local health=agent:FindFirstChildOfClass('Humanoid')
            local ref=agent:FindFirstChild('ClientRef')
            local body=ref and ref:IsA('ObjectValue') and ref.Value or agent
            if not health or health.Health<=0 or not body then return end
            local function checkPart(part)
                if not part or not part:IsA('BasePart') then return end
                local delta=part.Position-root.Position
                if delta.Magnitude<0.001 or delta.Magnitude>(searchLimit or limit) then return end
                local bearing=Vector3.new(delta.X,0,delta.Z)
                if not forFacing and state.frontOnly and not state.autoFace and bearing.Magnitude>0.001
                    and root.CFrame.LookVector:Dot(bearing.Unit)<0.5 then return end
                -- A low barricade can obstruct a waist-height ray while the
                -- target's head is exposed. Keep the same root-based reach.
                local eye=character:FindFirstChild('Head')
                local origin=eye and (eye.Position-root.Position).Magnitude<=4 and eye.Position or root.Position
                if meleeObstructed(origin,part.Position) then return end
                if bomber and state.avoidBombers and not hasBomberCover(agent,body) then return end
                return part,delta
            end
            if preferredPart then
                local part,delta=checkPart(body:FindFirstChild(preferredPart))
                if part then return part,health,delta end
                return
            end
            if state.headshots then
                local head,delta=checkPart(body:FindFirstChild('Head'))
                if head then return head,health,delta end
            end
            local part,delta=checkPart(body:FindFirstChild('Torso') or body:FindFirstChild('UpperTorso'))
            if part then return part,health,delta end
            if bomber and state.avoidBombers then
                -- A limb can protrude beside cover even when the head and torso
                -- are hidden. It must pass the same range, sight and cover checks.
                for _,name in ipairs({'Right Arm','Left Arm','Right Leg','Left Leg'}) do
                    local limb,offset=checkPart(body:FindFirstChild(name))
                    if limb then return limb,health,offset end
                end
            end
        end
        local function collectTargets()
            local candidates={}
            for _,agent in ipairs(zombies:GetChildren()) do
                local part,_,delta=target(agent)
                if part then
                    local kind=agent:GetAttribute('Type')
                    local rescue=state.rescueVictim(agent)~=nil
                    local priority=delta.Magnitude<3 and -2 or (rescue and -1 or (kind=='Fast' and 1 or 2))
                    candidates[#candidates+1]={agent=agent,distance=delta.Magnitude,priority=priority}
                end
            end
            table.sort(candidates,function(a,b)
                -- Clear grab-range threats and incoming runners before rotating
                -- through the rest of a larger crowd for fairness.
                if a.priority~=b.priority then return a.priority<b.priority end
                local ar,br=lastSent[a.agent] or 0,lastSent[b.agent] or 0
                if ar~=br then return ar<br end
                return a.distance<b.distance
            end)
            return candidates
        end
        local candidates=collectTargets()
        -- Navigation follows the rendered part used by contact checks. The
        -- replicated agent root may lag behind a moving rendered body.
        local focusAgent=busy and state.facingAgent or (candidates[1] and candidates[1].agent)
        local focusPart=focusAgent and target(focusAgent,nil,state.facingMaxRange or limit,true)
        if not focusPart then
            local distance=math.huge
            for _,agent in ipairs(zombies:GetChildren()) do
                local part,_,delta=target(agent,nil,limit,true)
                if part and delta.Magnitude<distance then focusAgent=agent;focusPart=part;distance=delta.Magnitude end
            end
        end
        state.facingAgent=focusAgent;state.facingPart=focusPart;state.facingUpdatedAt=os.clock()
        guard.update({character=character,root=root,tool=tool,config=config,remote=remote,direction=direction,
            zombies=zombies,live=live,target=target,collect=collectTargets,candidates=candidates})
        if guard.active or busy or os.clock()<guard.nextReady then return end
        if activeSwingTrack and activeSwingTrack.IsPlaying then state.status='Finishing swing follow-through';return end
        local anticipatory=false
        if #candidates==0 and state.anticipateRunners then
            local preparationLimit=math.max(limit,number(state.preparationRange,23,0,30))
            for _,agent in ipairs(zombies:GetChildren()) do
                local kind=agent:GetAttribute('Type')
                local phase=agent:FindFirstChild('State')
                local approaching=phase and (phase.Value=='Charge' or phase.Value=='PursueTarget' or phase.Value=='FollowPath')
                if (kind=='Fast' or kind=='Runner' or kind=='ViralRunner') and approaching then
                    -- Begin the windup while turning in Endless; contact still
                    -- requires the ordinary facing, reach and sight checks.
                    local allowTurning=state.endlessFacing and state.endlessFacing()
                    local part,_,delta=target(agent,nil,preparationLimit,allowTurning)
                    if part then candidates={{agent=agent,distance=delta.Magnitude}};anticipatory=true;break end
                end
            end
        end
        if #candidates==0 then
            if nearestBomber then
                state.status=nearestBomber>limit and 'Barrel detected outside melee reach'
                    or 'Barrel detected; waiting for a clear, covered hit'
            else
                state.status=state.facingPart and 'Waiting to face target' or 'Waiting for nearby zombie'
            end
            return
        end
        state.facingAgent=candidates[1].agent
        state.facingPart=target(state.facingAgent,nil,anticipatory and number(state.preparationRange,23,0,30) or limit,true)
        state.facingMaxRange=anticipatory and number(state.preparationRange,23,0,30) or limit
        state.facingUpdatedAt=os.clock()
        busy=true;state.attackInProgress=true
        task.spawn(function()
            local success,failure=pcall(function()
                if not live() then return end
                state.lastWeapon=tool.Name
                state.lastUnequipped=tool.Parent~=character
                state.status='Preparing'
                local prepareDuration=number(config:GetAttribute('PrepareTime'),0.4,0.05,5)+0.02
                direction=animateSwing(tool,direction,true,prepareDuration)
                remote:FireServer('PrepareSwing')
                task.wait(prepareDuration)
                if not live() then return end
                if guard.active then state.status='Cuirassier guard took priority';return end
                candidates=collectTargets()
                if #candidates==0 and state.facingAgent and target(state.facingAgent,nil,limit,true) then
                    state.status='Holding preparation while facing moving target'
                    state.facingHolds=(state.facingHolds or 0)+1
                    local deadline=os.clock()+0.3
                    while live() and not guard.active and #candidates==0 and os.clock()<deadline
                        and target(state.facingAgent,nil,limit,true) do
                        task.wait(0.02);candidates=collectTargets()
                    end
                end
                if anticipatory and #candidates==0 then
                    state.status='Holding preparation for incoming runner'
                    local deadline=os.clock()+0.8
                    while live() and not guard.active and #candidates==0 and os.clock()<deadline do
                        task.wait(0.02)
                        candidates=collectTargets()
                    end
                    if not live() or guard.active then return end
                end
                if #candidates==0 then
                    -- A target dying during the backswing must not snap the
                    -- pose away. Finish visually, without dispatching an attack.
                    animateSwing(tool,direction,false)
                    state.status='Target gone; finishing visual swing'
                    return
                end
                if state.endlessFacing and state.endlessFacing() then
                    local swingAgent=state.facingAgent
                    if not swingAgent or not target(swingAgent) then swingAgent=candidates[1].agent end
                    state.facingAgent=swingAgent
                    state.facingMaxRange=limit
                end
                direction=animateSwing(tool,direction,false)
                remote:FireServer('Swing',direction=='Up' and 'Over' or (direction=='Down' and 'Down' or 'Side'),direction)
                state.swings+=1
                local swingId=state.swings
                local recoverAt=os.clock()+number(config:GetAttribute('SwingTime'),1.05,0.2,5)
                    +number(state.recoveryMargin,0.35,0.15,2)
                -- DealTime is not the initial contact delay. The normal controller
                -- starts hit checks at 0.1 seconds; late batches lost group damage.
                local hitDelay=number(state.hitDelay,0.1,0.05,0.25)
                task.wait(hitDelay)
                candidates=collectTargets()
                if state.endlessFacing and state.endlessFacing() then
                    -- A moving enemy can cross the edge of the swing cone
                    -- between frames. Give the current aim a brief chance to catch up.
                    local swingAgent=state.facingAgent
                    local missedInitialContact=#candidates==0
                    local deadline=os.clock()+0.08
                    while #candidates==0 and live() and not guard.active and os.clock()<deadline
                        and state.endlessFacing() and swingAgent and target(swingAgent,nil,limit,true) do
                        task.wait(0.02)
                        candidates=collectTargets()
                    end
                    if missedInitialContact and #candidates>0 then
                        state.recoveredHitWindows=(state.recoveredHitWindows or 0)+1
                    end
                    for i,entry in ipairs(candidates) do
                        if entry.agent==state.facingAgent then
                            table.remove(candidates,i)
                            table.insert(candidates,1,entry)
                            break
                        end
                    end
                end
                local observations={}
                local directionConfig=config:FindFirstChild(direction)
                local cap=(directionConfig and directionConfig:GetAttribute('MaxHits')) or config:GetAttribute('MaxHits')
                state.targetCap=math.floor(number(cap,3,1,16))
                state.eligibleTargets=#candidates
                for i=1,math.min(#candidates,state.targetCap,math.floor(number(state.maxTargets,3,1,16))) do
                    local agent=candidates[i].agent
                    local part,health,delta=target(agent)
                    if part then
                        observations[#observations+1]={agent=agent,health=health,before=health.Health}
                        local headshot=part.Name=='Head'
                        remote:FireServer('HitZombieZM',agent,part.Position,headshot,delta.Unit*25,part.Name,-delta.Unit,direction)
                        state.requests+=1
                        if state.rescueVictim(agent) then state.rescueRequests=(state.rescueRequests or 0)+1 end
                        if headshot then state.headshotRequests+=1 end
                        lastSent[agent]=state.swings
                        state.lastHitPart=part.Name
                        state.lastTargetType=agent:GetAttribute('Type')
                        state.lastHitPosition=part.Position
                        state.lastHitDistance=delta.Magnitude
                        local bearing=Vector3.new(delta.X,0,delta.Z)
                        state.lastHitFacingDot=bearing.Magnitude>.001 and root.CFrame.LookVector:Dot(bearing.Unit) or 1
                    end
                end
                state.lastBatchSize=#observations
                if #observations==0 then state.emptyHitWindows=(state.emptyHitWindows or 0)+1 end
                state.status=#observations>0 and 'Hit requests sent' or 'No target in hit window'
                -- Observation must not impose a minimum attack duration on fast weapons.
                task.delay(0.8,function()
                    if not state.enabled or env.GBKillAura~=state then return end
                    local dropped,removed=0,0
                    for _,entry in ipairs(observations) do
                        if entry.health.Health<entry.before then dropped+=1 end
                        if entry.agent.Parent~=zombies then removed+=1 end
                    end
                    state.observedHealthDrops+=dropped
                    state.observedRemovals+=removed
                    -- An older result must not overwrite a newer swing's status.
                    if state.swings==swingId then
                        state.lastDamagedTargets=dropped
                        state.lastRemovedTargets=removed
                        state.status=removed>0 and ('Targets removed: '..removed) or (dropped>0 and ('Health drops observed: '..dropped) or 'No health drop observed')
                    end
                end)
                task.wait(math.max(0,recoverAt-os.clock()))
            end)
            if not success or not live() or not guard.active then stopPreparation() end
            if not success then state.lastError=tostring(failure);state.status='Error' end
            busy=false;state.attackInProgress=false
        end)
    end)
    if not ok then state.lastError=tostring(err);state.status='Error' end
end)
-- END EMBEDDED gb_kill_aura.lua
end)

loader.ready = next(loader.errors) == nil
print(loader.ready and '[Sapper Loader] visuals, auto-repair, parry and kill aura loaded' or '[Sapper Loader] loaded with component errors; inspect getgenv().SapperLoader.errors')
]====]
-- END PART sapper loader.lua
-- BEGIN PART gb_navigation.lua
parts.motion=[====[-- Single movement owner: strategic routes plus predictive local avoidance.
local env=(type(getgenv)=='function' and getgenv()) or _G
if env.GBEndlessNavigation and env.GBEndlessNavigation.destroy then env.GBEndlessNavigation.destroy() end
local Core=(function()
local Core={}
function Core.teamScore(x,z,members,buildings,enemies,originX,originZ)
    local count,cover=0,0
    for _,member in ipairs(members) do
        if (x-member.x)^2+(z-member.z)^2<28^2 then count=count+1 end
    end
    if count==0 then return nil end
    for _,building in ipairs(buildings) do
        if (x-building.x)^2+(z-building.z)^2<20^2 then cover=math.min(cover+1,3) end
    end
    local risk=0
    for _,enemy in ipairs(enemies) do
        local margin=Core.margin(enemy,x,z)
        if (enemy.kind=='Fire' or enemy.kind=='Barrel' or enemy.kind=='Bomber') and margin<3 then return nil end
        risk=risk+math.max(0,8-margin)^2*(enemy.weight or 1)
    end
    local distance=math.sqrt((x-originX)^2+(z-originZ)^2)
    return count*16+cover*5-distance*0.12-risk*4,count,cover
end
function Core.margin(enemy,x,z,time)
    time=time or 0
    local dx,dz=x-enemy.x-(enemy.vx or 0)*time,z-enemy.z-(enemy.vz or 0)*time
    if enemy.halfX and enemy.halfZ then
        local ax,az=enemy.axisX or 1,enemy.axisZ or 0
        local qx=math.abs(dx*ax+dz*az)-enemy.halfX
        local qz=math.abs(-dx*az+dz*ax)-enemy.halfZ
        return math.sqrt(math.max(qx,0)^2+math.max(qz,0)^2)+math.min(math.max(qx,qz),0)-(enemy.radius or 2.5)
    end
    return math.sqrt(dx*dx+dz*dz)-(enemy.radius or 4.5)
end
function Core.hazardWorsens(enemies,x,z,dx,dz,speed)
    for _,enemy in ipairs(enemies) do
        if enemy.kind=='Fire' or enemy.kind=='Barrel' or enemy.kind=='Bomber' then
            local current=Core.margin(enemy,x,z,0)
            for _,time in ipairs({0.2,0.45}) do
                local future=Core.margin(enemy,x+dx*speed*time,z+dz*speed*time,time)
                if future<0 and future<current-0.1 then return true end
            end
        end
    end
    return false
end
function Core.blockerName(value)
    return typeof(value)=='Instance' and value:GetFullName() or nil
end
function Core.teamArrived(distance,height)
    return distance<4 and math.abs(height)<3.5
end
function Core.attackPriority(kind,distance,rescue)
    local fast=kind=='Fast' or kind=='Runner' or kind=='ViralRunner'
    if kind=='Barrel' or kind=='Bomber' then return nil end
    if distance<3 then return 500-distance end
    if rescue and distance<=18 then return 400-distance end
    if distance>=(fast and 45 or 14) then return nil end
    if distance<5 then return (fast and 320 or 250)-distance end
    return (fast and (distance<26 and 300 or 120)
        or (kind=='Sapper' and 45 or (distance<5 and 65 or 15)))-distance
end
function Core.profile(kind,state,fuse,viral)
    if kind=='Barrel' or kind=='Bomber' then
        return {radius=fuse and 23 or 18,weight=10,cap=18,chase=false,label=fuse and 'lit bomber' or 'bomber'}
    elseif state=='Grab' or state=='Tackle' then
        -- An enemy holding a player is occupied, rather than an incoming charge.
        return {radius=3,weight=2,cap=4,chase=true,label='grabbing enemy'}
    elseif kind=='Fast' or kind=='Runner' or kind=='ViralRunner' then
        return {radius=viral and 10 or 8,weight=5,cap=36,chase=false,label='runner'}
    elseif kind=='Igniter' then
        return {radius=11,weight=7,cap=20,chase=false,label='igniter'}
    elseif kind=='Cuirassier' then
        local charging=state=='Charge' or state=='BeginCharge' or state=='Impale'
        return {radius=charging and 14 or 8,weight=charging and 9 or 4,cap=70,chase=not charging,label=charging and 'charge' or 'cuirassier'}
    elseif kind=='Sapper' then
        return {radius=viral and 9 or 7,weight=4,cap=22,chase=true,label='sapper'}
    elseif kind=='Fire' then
        return {radius=6,weight=9,cap=0,chase=false,label='fire'}
    end
    return {radius=4.5,weight=1.5,cap=20,chase=true,label='shambler'}
end
function Core.floorOK(referenceY,nextY,normalY,rise,drop)
    return type(referenceY)=='number' and type(nextY)=='number' and normalY>=0.65
        and nextY-referenceY<=(rise or 2.25) and referenceY-nextY<=(drop or 2.75)
end
function Core.isStuck(distance,commandTime,restrained)
    return not restrained and commandTime>=0.8 and distance<0.75
end
function Core.waypointReached(horizontalDistance,floorDelta)
    return horizontalDistance<2.4 and math.abs(floorDelta)<1.6
end
function Core.turnToward(cx,cz,tx,tz,maxAngle)
    local current=math.atan2(cz,cx)
    local target=math.atan2(tz,tx)
    local delta=(target-current+math.pi)%(2*math.pi)-math.pi
    local angle=current+math.clamp(delta,-maxAngle,maxAngle)
    return math.cos(angle),math.sin(angle)
end
function Core.supportPath(px,pz,dx,dz,distance,halfWidth,referenceY,sample)
    local count=math.max(1,math.ceil((distance+0.55)/0.35))
    local last={referenceY,referenceY,referenceY}
    for i=1,count do
        local forward=(distance+0.55)*i/count
        for rail=-1,1 do
            local x=px+dx*forward-dz*halfWidth*rail
            local z=pz+dz*forward+dx*halfWidth*rail
            local y,normal=sample(x,z)
            local index=rail+2
            if type(y)~='number' then return false,'missing footprint support',forward end
            if normal<0.75 or y-last[index]>1.1 or last[index]-y>1.1 then
                return false,'unsafe footprint height',forward
            end
            last[index]=y
        end
    end
    return true
end
function Core.movementThrottle(chosen,alignment,emergency)
    -- Navigation changes direction and stops when blocked; it never varies the
    -- Humanoid's requested travel rate during an ordinary movement command.
    return 1
end
function Core.crowded(enemies,x,z)
    local count=0
    for _,enemy in ipairs(enemies) do
        if Core.margin(enemy,x,z)<12 then count+=1;if count>=3 then return true end end
    end
    return false
end
function Core.rank(px,pz,speed,enemies,gx,gz,previousX,previousZ,avoid,urgent)
    local results={}
    local bomberEmergency=false
    for _,enemy in ipairs(enemies) do
        if (enemy.kind=='Barrel' or enemy.kind=='Bomber') and Core.margin(enemy,px,pz)<6 then bomberEmergency=true end
    end
    local goalX,goalZ=(gx or px)-px,(gz or pz)-pz
    local goalDistance=math.sqrt(goalX*goalX+goalZ*goalZ)
    if goalDistance>0.001 then goalX=goalX/goalDistance;goalZ=goalZ/goalDistance end
    for i=0,23 do
        local angle=i*math.pi/12
        local dx,dz=math.cos(angle),math.sin(angle)
        for _,throttle in ipairs({1}) do
            local moveSpeed=speed*throttle
            local risk,worst,escape=0,math.huge,0
            local blastRisk,blastEscape=0,0
            for _,enemy in ipairs(enemies) do
                local ex,ez=enemy.x-px,enemy.z-pz
                local radius,weight=enemy.radius or 4.5,enemy.weight or 1.5
                local vx,vz=(enemy.vx or 0)-dx*moveSpeed,(enemy.vz or 0)-dz*moveSpeed
                local vv=vx*vx+vz*vz
                local t=vv>0.001 and math.clamp(-(ex*vx+ez*vz)/vv,0.12,1.05) or 1.05
                local cx,cz=ex+vx*t,ez+vz*t
                local closest=math.sqrt(cx*cx+cz*cz)
                local margin=closest-radius
                if enemy.halfX then
                    margin=math.huge
                    for _,at in ipairs({0.12,0.35,0.7,1.05}) do
                        margin=math.min(margin,Core.margin(enemy,px+dx*moveSpeed*at,pz+dz*moveSpeed*at,at))
                    end
                end
                local current=math.sqrt(ex*ex+ez*ez)
                local tx,tz=ex+vx*0.7,ez+vz*0.7
                local terminal=math.sqrt(tx*tx+tz*tz)
                risk=risk+math.max(0,-margin)^2*weight
                worst=math.min(worst,margin)
                local currentMargin=Core.margin(enemy,px,pz,0)
                if bomberEmergency and (enemy.kind=='Barrel' or enemy.kind=='Bomber') then
                    local terminalMargin=Core.margin(enemy,px+dx*moveSpeed*0.9,pz+dz*moveSpeed*0.9,0.9)
                    blastRisk=blastRisk+math.max(0,-terminalMargin)^2
                    blastEscape=blastEscape+math.clamp(terminalMargin-currentMargin,-20,20)
                end
                if currentMargin<2 then
                    local terminalMargin=Core.margin(enemy,px+dx*moveSpeed*0.7,pz+dz*moveSpeed*0.7,0.7)
                    escape=escape+math.clamp(terminalMargin-currentMargin,-6,6)*weight
                end
            end
            if #enemies==0 then worst=4 end
            local forward=dx*goalX+dz*goalZ
            local progress=goalDistance>0.1 and math.min(moveSpeed,goalDistance*2)*forward or 0
            local continuity=dx*(previousX or 0)+dz*(previousZ or 0)
            local penalty=avoid and avoid[i] or 0
            local score=-risk*12+math.clamp(worst,-20,3)*2+escape*2+progress*0.7+continuity*0.9-penalty
            -- An imminent blast outranks scratch-risk optimization. Geometry is
            -- still checked by the caller; this never permits a cliff shortcut.
            if bomberEmergency then score=score-risk*0.2-blastRisk*200+blastEscape*300+continuity*12 end
            results[#results+1]={x=dx,z=dz,throttle=throttle,score=score,risk=risk,margin=worst,heading=i}
        end
    end
    table.sort(results,function(a,b)
        if math.abs(a.score-b.score)<0.00001 then return a.throttle>b.throttle end
        return a.score>b.score
    end)
    return results
end
return Core

end)()
local Players=game:GetService('Players')
local RS=game:GetService('RunService')
local Pathfinding=game:GetService('PathfindingService')
local Input=game:GetService('UserInputService')
local player=Players.LocalPlayer
local key='GBEndlessNavigation'
local state={enabled=true,allowJump=false,stayWithTeam=true,status='starting',revision='navigation-3.19-cover-and-target-facing',plans=0,grabs=0,stuckRecoveries=0,pathRequests=0,pathFailures=0,nearby=0,movingSamples=0,activeSamples=0,distance=0,edgeBrakes=0}
env.GBEndlessNavigation=state
if env.GBEndlessNavigationStartPaused then state.enabled=false;env.GBEndlessNavigationStartPaused=nil end
local connections,lifeConnections={},{}
local cache=setmetatable({},{__mode='k'})
local fuseBodies=setmetatable({},{__mode='k'})
local fuseLocations={}
local fireCache,lastFireScan={},-math.huge
local taggedFires=setmetatable({},{__mode='k'})
local character,human,root
local direction,throttle,goal,goalAt,goalKind=nil,0,nil,-math.huge,nil
local steerDirection,steerThrottle=nil,0
local sensorParams,sensorAt,sensorAllowed=nil,-math.huge,false
local sensorBlockedSince=nil
local latestThreats={}
local waypoints,index,pathObject,pathConnection,pathBusy,pathTicket={},1,nil,nil,false,0
local lastPath,lastPlan,lastSample,lastJump,lastRecovery=-math.huge,-math.huge,-math.huge,-math.huge,-math.huge
local pathDestination,pathDirty=nil,false
local previousPosition,progressPosition,progressAt,commandTime=nil,nil,0,0
local rejected={}
local waypointKey,waypointBest,waypointProgressAt=nil,math.huge,0
local siteRouteGoal,siteBest,siteProgressAt=nil,math.huge,0
local stopped=false
local teamCache,buildingCache,lastTeamScan={},{},-math.huge
local teamVisibilityParams
local recovering=false
local escapeDirection,escapeUntil=nil,0
local function connect(signal,fn) local c=signal:Connect(fn);connections[#connections+1]=c;return c end
local function clear(list) for _,c in ipairs(list) do c:Disconnect() end;table.clear(list) end
local function clearPath()
    pathTicket=pathTicket+1;pathBusy=false;waypoints={};index=1
    pathDestination=nil;pathDirty=false
    if pathConnection then pathConnection:Disconnect();pathConnection=nil end
    if pathObject then pcall(function() pathObject:Destroy() end);pathObject=nil end
end
local function release()
    state.defendingCover=false;state.buildApproachSafe=false
    direction=nil;throttle=0;steerDirection=nil;steerThrottle=0;sensorAt=-math.huge;sensorBlockedSince=nil
    state.trackingRenderedTarget=false
    if human and human.Parent then human:Move(Vector3.zero,false) end
end
local function recordRestraint(kind)
    local aura=env.GBKillAura;local builder=env.GBBuilder
    state.failureHistory=state.failureHistory or {}
    state.failureHistory[#state.failureHistory+1]={kind=kind,time=os.clock(),health=human and human.Health,
        position=root and root.Position,focus=state.focusType,nearby=state.nearby,status=state.status,
        input=state.inputThrottle,building=builder and builder.status,working=builder and builder.running,
        attacking=aura and aura.attackInProgress,aura=aura and aura.status,recent=table.clone(state.recent or {})}
    if #state.failureHistory>6 then table.remove(state.failureHistory,1) end
end
local function reset(c)
    release();clear(lifeConnections);clearPath()
    character=c;human=nil;root=nil;goal=nil;goalAt=-math.huge;lastPath=-math.huge
    previousPosition=nil;progressPosition=nil;commandTime=0;progressAt=os.clock()
    state.unreachableTeamGoals={}
    state.escapeNow=false
    cache=setmetatable({},{__mode='k'});rejected={};escapeDirection=nil;escapeUntil=0;recovering=false;lastTeamScan=-math.huge
    local attached
    local function attach(v)
        if not attached and v.Name=='GrabRemote' and v:IsA('RemoteEvent') then
            attached=true
            lifeConnections[#lifeConnections+1]=v.OnClientEvent:Connect(function(kind)
                if kind=='Grabbed' then state.grabs=state.grabs+1;recordRestraint('grab');release();clearPath() end
            end)
        end
    end
    local pinWatched=false
    local function watchPin(values)
        local pin=values and values:FindFirstChild('Pin')
        if pinWatched or not pin then return end
        pinWatched=true
        local previous=pin.Value
        lifeConnections[#lifeConnections+1]=pin.Changed:Connect(function(value)
            if value~='None' and previous=='None' then state.pins=(state.pins or 0)+1;recordRestraint('pin '..tostring(value)) end
            previous=value
        end)
    end
    if c then
        local values=c:FindFirstChild('UserStates');if values then watchPin(values) end
        local function watchHealth(h)
            if not h:IsA('Humanoid') then return end
            local previousHealth=h.Health
            lifeConnections[#lifeConnections+1]=h.HealthChanged:Connect(function(value)
                if value<previousHealth then
                    state.damageHistory=state.damageHistory or {}
                    local b=env.GBBuilder;local a=env.GBKillAura
                    state.damageHistory[#state.damageHistory+1]={time=os.clock(),before=previousHealth,after=value,
                        position=root and root.Position,velocity=root and root.AssemblyLinearVelocity,status=state.status,
                        nearby=state.nearby,focus=state.focusType,emergency=state.emergency,building=b and b.status,
                        attacking=a and a.status,lastReject=state.lastSensorReject,recent=table.clone(state.recent or {})}
                    if #state.damageHistory>8 then table.remove(state.damageHistory,1) end
                end
                previousHealth=value
            end)
        end
        local h=c:FindFirstChildOfClass('Humanoid');if h then watchHealth(h) end
        lifeConnections[#lifeConnections+1]=c.ChildAdded:Connect(function(v) if v:IsA('Humanoid') then watchHealth(v) end end)

        lifeConnections[#lifeConnections+1]=c.ChildAdded:Connect(function(v)
            if v.Name=='UserStates' then
                watchPin(v)
                lifeConnections[#lifeConnections+1]=v.ChildAdded:Connect(function() watchPin(v) end)
            end
        end)
        local remote=c:FindFirstChild('GrabRemote');if remote then attach(remote) end
        lifeConnections[#lifeConnections+1]=c.ChildAdded:Connect(attach)
    end
end
connect(player.CharacterAdded,reset)
reset(player.Character)
for _,part in ipairs(game.CollectionService:GetTagged('Fire')) do if part:IsA('BasePart') then taggedFires[part]=true end end
connect(game.CollectionService:GetInstanceAddedSignal('Fire'),function(part) if part:IsA('BasePart') then taggedFires[part]=true end end)
connect(game.CollectionService:GetInstanceRemovedSignal('Fire'),function(part) taggedFires[part]=nil end)
local events=game.ReplicatedStorage:FindFirstChild('Events')
local instructor=events and events:FindFirstChild('InstructorEvents')
local lit=instructor and instructor:FindFirstChild('BomberFuseLit')
if lit and lit:IsA('BindableEvent') then connect(lit.Event,function(body)
    if typeof(body)=='Instance' and body:IsA('PVInstance') then
        local now=os.clock();fuseBodies[body]=now;fuseLocations[body]={time=now,position=body:GetPivot().Position}
    end
end) end
local function worldParams(ignore)
    local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances=ignore;params.RespectCanCollide=true
    params.IgnoreWater=true
    params.CollisionGroup=root.CollisionGroup
    return params
end
local function ground(pos,params)
    return workspace:Raycast(pos+Vector3.new(0,3,0),Vector3.new(0,-19,0),params)
end
local function horizontal(v) return Vector3.new(v.X,0,v.Z) end
local function lingeringBombers(now,enemies,counts,seen)
    local urgent=false;state.litBomberBodies=0
    for body,entry in pairs(fuseLocations) do
        if now-entry.time>6 then fuseLocations[body]=nil
        else
            if body.Parent then
                local ok,position=pcall(function() return body:GetPivot().Position end)
                if ok then entry.position=position end
            end
            if not seen[body] then
                local delta=entry.position-root.Position
                if horizontal(delta).Magnitude<85 and math.abs(delta.Y)<8 then
                    local hazard={kind='Bomber',x=entry.position.X,z=entry.position.Z,vx=0,vz=0,radius=23,weight=10}
                    enemies[#enemies+1]=hazard;counts['lit bomber body']=(counts['lit bomber body'] or 0)+1
                    state.litBomberBodies+=1
                    if Core.margin(hazard,root.Position.X,root.Position.Z)<6 then urgent=true end
                end
            end
        end
    end
    return urgent
end
local function threats(now)
    local enemies,ignore={}, {character}
    local nearest,combatDistance,combatTarget=math.huge,math.huge,nil
    local defensiveTarget,defensivePriority
    local rescueTarget,rescueDistance
    local emergency=false
    local counts={}
    local seenFuse={}
    local zombies=workspace:FindFirstChild('Zombies')
    if zombies then
        ignore[#ignore+1]=zombies
        for _,agent in ipairs(zombies:GetChildren()) do
            local ar=agent:FindFirstChild('HumanoidRootPart')
            local ah=agent:FindFirstChildOfClass('Humanoid')
            local ref=agent:FindFirstChild('ClientRef')
            if ref and ref.Value then ignore[#ignore+1]=ref.Value end
            if ar and ah and ah.Health>0 then
                local pos=ar.Position
                local delta=pos-root.Position
                local distance=horizontal(delta).Magnitude
                if distance<85 and math.abs(delta.Y)<14 then
                    local kind=agent:GetAttribute('Type') or 'Normal'
                    local value=agent:FindFirstChild('State')
                    local phase=value and value.Value or ''
                    local fused=(fuseBodies[agent] or (ref and ref.Value and fuseBodies[ref.Value]))
                    if fused then seenFuse[agent]=true;if ref and ref.Value then seenFuse[ref.Value]=true end end
                    local profile=Core.profile(kind,phase,fused and now-fused<6,agent:HasTag('ViralRunner') or agent:HasTag('ViralSapper'))
                    local before=cache[agent]
                    local velocity=horizontal(ar.AssemblyLinearVelocity)
                    if before and now-before.t>0.01 then
                        local observed=horizontal(pos-before.p)/(now-before.t)
                        if observed.Magnitude<profile.cap*3 then velocity=observed end
                    end
                    if velocity.Magnitude>profile.cap and velocity.Magnitude>0 then velocity=velocity.Unit*profile.cap end
                    if before then velocity=before.v:Lerp(velocity,0.65) end
                    cache[agent]={p=pos,t=now,v=velocity}
                    local radius=profile.radius
                    -- Only treat the same floor band as an immediate collision threat.
                    if math.abs(delta.Y)<7 then
                        enemies[#enemies+1]={x=pos.X,z=pos.Z,vx=velocity.X,vz=velocity.Z,radius=radius,weight=profile.weight,kind=kind,model=agent}
                        counts[profile.label]=(counts[profile.label] or 0)+1
                        nearest=math.min(nearest,distance)
                        local approaching=distance>0.1 and -velocity:Dot(horizontal(delta).Unit) or 0
                        local ttc=approaching>1 and math.max(0,distance-radius)/approaching or math.huge
                        if distance<radius+1.5 or (profile.weight>=4 and ttc<1.2) then emergency=true end
                        if (kind=='Fast' or kind=='Runner' or kind=='ViralRunner') and phase~='Tackle' and phase~='Grab' and distance<45 then emergency=true end
                    end
                    if profile.chase and distance<combatDistance then combatDistance=distance;combatTarget=agent end
                    local aura=env.GBKillAura
                    local victim=distance<=18 and aura and aura.rescueVictim and aura.rescueVictim(agent)
                    if victim and (not rescueDistance or distance<rescueDistance) then rescueTarget=agent;rescueDistance=distance end
                    local priority=Core.attackPriority(kind,distance,victim~=nil and victim~=false)
                    if priority then
                        if not defensivePriority or priority>defensivePriority then defensiveTarget=agent;defensivePriority=priority end
                    end
                end
            end
        end
    end
    emergency=lingeringBombers(now,enemies,counts,seenFuse) or emergency
    if now-lastFireScan>2 then
        lastFireScan=now;fireCache={}
        for _,fire in ipairs(workspace:QueryDescendants('Fire[Enabled = true]')) do
            local part=fire:FindFirstAncestorWhichIsA('BasePart')
            if part and not part:IsDescendantOf(character) then
                local name=string.lower(part:GetFullName())
                if not name:find('torch',1,true) and not name:find('lantern',1,true) and not name:find('fuse',1,true) then fireCache[#fireCache+1]=part end
            end
        end
    end
    local fires,seen={},{}
    for part in pairs(taggedFires) do if part.Parent and part:IsDescendantOf(workspace) then fires[#fires+1]=part;seen[part]=true end end
    for _,part in ipairs(fireCache) do if not seen[part] then fires[#fires+1]=part end end
    for _,part in ipairs(fires) do
        if part.Parent then
            local delta=part.Position-root.Position
            if horizontal(delta).Magnitude<75 and math.abs(delta.Y)<part.Size.Y/2+5 then
                local axis=horizontal(part.CFrame.RightVector)
                axis=axis.Magnitude>0.01 and axis.Unit or Vector3.new(1,0,0)
                local threat={x=part.Position.X,z=part.Position.Z,vx=0,vz=0,radius=2.5,weight=9,kind='Fire',
                    halfX=part.Size.X/2,halfZ=part.Size.Z/2,axisX=axis.X,axisZ=axis.Z}
                enemies[#enemies+1]=threat
                if Core.margin(threat,root.Position.X,root.Position.Z)<2 then emergency=true end
                counts.fire=(counts.fire or 0)+1
            end
        end
    end
    state.rescueTarget=rescueTarget
    -- A teammate in an active grab/pin is an urgent objective. Keep rescue
    -- priority at close range even when another nearby threat raises the
    -- general emergency flag; immediate self-defense still wins below 3 studs.
    if rescueTarget and human.Health>=60 and rescueDistance<=8
        and (not combatTarget or combatDistance>3) then
        combatTarget=rescueTarget;combatDistance=rescueDistance
    end
    state.crowdPressure=Core.crowded(enemies,root.Position.X,root.Position.Z)
    emergency=emergency or state.crowdPressure
    state.threatTypes=counts;state.nearby=#enemies;state.nearest=nearest;state.emergency=emergency
    return enemies,ignore,combatTarget,combatDistance,emergency,defensiveTarget
end
local function safeProbe(dx,dz,distance,reference,params,jump,origin)
    origin=origin or root.Position
    local delta=Vector3.new(dx,0,dz)*distance
    local center=origin+Vector3.new(0,jump and 2.2 or 0.15,0)
    local size=Vector3.new(math.clamp(root.Size.X,1.6,2.2),2.7,math.clamp(root.Size.Z+0.65,1.6,2.2))
    local hit=workspace:Blockcast(CFrame.new(center)*root.CFrame.Rotation,size,delta,params)
    if hit then return false,'wall',hit.Instance end
    if jump and workspace:Blockcast(CFrame.new(root.Position),size,Vector3.new(0,2.2,0),params) then return false,'ceiling' end
    return Core.supportPath(origin.X,origin.Z,dx,dz,distance,math.max(0.85,root.Size.X/2+0.1),reference.Position.Y,function(x,z)
        local floor=ground(Vector3.new(x,origin.Y,z),params)
        if floor then return floor.Position.Y,floor.Normal.Y end
    end)
end
local function spaceScore(pos,enemies)
    local score=0
    for _,enemy in ipairs(enemies) do
        local deficit=math.max(0,2-Core.margin(enemy,pos.X,pos.Z))
        score=score-deficit*deficit*enemy.weight
    end
    return score
end
local function teamGoal(enemies,reference,params,now)
    if not state.stayWithTeam then return end
    local sight=RaycastParams.new();sight.FilterType=Enum.RaycastFilterType.Exclude
    local ignore=table.clone(params.FilterDescendantsInstances or {})
    for _,mate in Players:GetPlayers() do if mate.Character then ignore[#ignore+1]=mate.Character end end
    sight.FilterDescendantsInstances=ignore;sight.RespectCanCollide=true;sight.IgnoreWater=true
    teamVisibilityParams=sight
    if now-lastTeamScan>1 then
        lastTeamScan=now;teamCache={};buildingCache={}
        for _,mate in ipairs(Players:GetPlayers()) do
            local c=mate~=player and mate.Character
            local h=c and c:FindFirstChildOfClass('Humanoid')
            local r=c and c:FindFirstChild('HumanoidRootPart')
            if h and h.Health>0 and r and (player.Neutral or mate.Team==player.Team)
                and math.abs(r.Position.Y-root.Position.Y)<32 and horizontal(r.Position-root.Position).Magnitude<180 then
                teamCache[#teamCache+1]={x=r.Position.X,z=r.Position.Z,y=r.Position.Y}
            end
        end
        -- Only existing, built structures provide a cover preference.
        if #teamCache>0 then
            for _,health in ipairs(workspace.Buildings:QueryDescendants('#BuildingHealth')) do
                local owner=health.Parent
                if health:IsA('ValueBase') and type(health.Value)=='number' and health.Value>0 and owner and owner:IsA('PVInstance') and owner.Name~='Caltrops' then
                    local pivot=owner:GetPivot()
                    local at=pivot.Position
                    if math.abs(at.Y-root.Position.Y)<8 and horizontal(at-root.Position).Magnitude<180 then
                        buildingCache[#buildingCache+1]={x=at.X,z=at.Z,position=at,forward=pivot.LookVector}
                    end
                end
            end
        end
    end
    state.teamMembers=#teamCache
    local best,bestScore,bestCover
    for i=1,math.min(#teamCache,8) do
        local mate=teamCache[i]
        for j=0,4 do
            local a=j*math.pi/2
            local radius=j==4 and 0 or (math.abs(mate.y-root.Position.Y)>4 and 4 or 8)
            local point=Vector3.new(mate.x+math.cos(a)*radius,mate.y,mate.z+math.sin(a)*radius)
            local score,_,cover=Core.teamScore(point.X,point.Z,teamCache,buildingCache,enemies,root.Position.X,root.Position.Z)
            if score then score=score-math.abs(mate.y-root.Position.Y)*0.5 end
            if score and score>0 and (not bestScore or score>bestScore) then
                local floor=ground(point,params)
                local unreachable=false
                for _,failure in state.unreachableTeamGoals or {} do
                    if now-failure.time<15 and math.abs(failure.position.Y-mate.y)<4
                        and horizontal(failure.position-point).Magnitude<8 then unreachable=true;break end
                end
                -- A ray beside an upstairs teammate can land on the storey
                -- below. That is not a team anchor, even at the same X/Z.
                if not unreachable and floor and math.abs(floor.Position.Y+3-mate.y)<3.5
                    and Core.floorOK(reference.Position.Y,floor.Position.Y,floor.Normal.Y,32,32)
                    and not workspace:Raycast(Vector3.new(point.X,floor.Position.Y+3,point.Z),Vector3.new(mate.x,mate.y,mate.z)-Vector3.new(point.X,floor.Position.Y+3,point.Z),sight)
                    and not workspace:Blockcast(CFrame.new(floor.Position+Vector3.new(0,3,0)),Vector3.new(2,3,2),Vector3.new(0,0.1,0),params) then
                    best=Vector3.new(point.X,floor.Position.Y+3,point.Z);bestScore=score;bestCover=cover
                end
            end
        end
    end
    local elevatedOnly=#teamCache>0
    for _,mate in ipairs(teamCache) do
        if math.abs(mate.y-root.Position.Y)<4 then elevatedOnly=false;break end
    end
    if elevatedOnly and (not best or math.abs(best.Y-root.Position.Y)>=4) then
        local shelter,shelterScore
        for _,cover in ipairs(buildingCache) do
            local normal=cover.forward and horizontal(cover.forward)
            if normal and normal.Magnitude>0.1 and horizontal(cover.position-root.Position).Magnitude<24 then
                for _,side in {-1,1} do
                    local point=cover.position+normal.Unit*side*4
                    local floor=ground(point,params)
                    if floor and Core.floorOK(reference.Position.Y,floor.Position.Y,floor.Normal.Y,2,2) then
                        local at=Vector3.new(point.X,floor.Position.Y+3,point.Z)
                        local delta=horizontal(at-root.Position)
                        local distance=delta.Magnitude
                        local safe=true
                        local nearest=math.huge
                        for _,enemy in ipairs(enemies) do
                            local margin=Core.margin(enemy,at.X,at.Z,0.45)
                            local hazardous=enemy.kind=='Fire' or enemy.kind=='Barrel' or enemy.kind=='Bomber' or enemy.kind=='Igniter'
                            if margin<(hazardous and 6 or 2) then safe=false;break end
                            nearest=math.min(nearest,margin)
                        end
                        if safe and (distance<0.4 or safeProbe(delta.Unit.X,delta.Unit.Z,distance,reference,params,false)) then
                            local score=math.min(nearest,18)-distance*0.35
                            if not shelterScore or score>shelterScore then shelter=at;shelterScore=score end
                        end
                    end
                end
            end
        end
        if shelter then state.teamCover=1;return shelter,true end
    end
    state.teamCover=bestCover or 0
    return best
end
local function constructionHazard(enemies,position)
    for _,enemy in ipairs(enemies) do
        if (enemy.kind=='Fire' or enemy.kind=='Barrel' or enemy.kind=='Bomber' or enemy.kind=='Igniter')
            and Core.margin(enemy,position.X,position.Z)<6 then return true end
    end
    -- A removed bomber can still have a pending blast.
    for body,entry in pairs(fuseLocations) do
        if os.clock()-entry.time<=6 then
            local at=entry.position
            if body.Parent then
                local ok,value=pcall(function() return body:GetPivot().Position end)
                if ok then at=value end
            end
            local delta=at-position
            if math.abs(delta.Y)<8 and horizontal(delta).Magnitude<29 then return true end
        end
    end
    return false
end
local function constructionSite(enemies)
    local builder=env.GBBuilder
    if builder and not builder.plannedSite and builder.nextSiteCheck and os.clock()<builder.nextSiteCheck then return end
    local ratio=human.Health/math.max(human.MaxHealth,1)
    if ratio<0.55 or (recovering and ratio<0.8) or not builder or not builder.siteGoal
        or not builder.readyToHoldHammer or not builder.opportunityAt then return end
    if constructionHazard(enemies,root.Position) or not builder.readyToHoldHammer() then return end
    local site=builder.siteGoal()
    if site and not constructionHazard(enemies,site) and builder.opportunityAt(site) then return site,builder end
end
local function constructionThreats(enemies,builder)
    local adjusted={}
    for _,enemy in ipairs(enemies) do
        if enemy.model and builder.occupiedThreats and builder.occupiedThreats[enemy.model]
            and enemy.kind~='Fire' and enemy.kind~='Barrel' and enemy.kind~='Bomber' and enemy.kind~='Igniter' then
            local occupied=table.clone(enemy)
            -- Keep body clearance while removing the speculative grab envelope
            -- of an enemy verified busy with somebody else's target.
            occupied.radius=math.min(enemy.radius or 4.5,2.75)
            occupied.weight=math.min(enemy.weight or 1,0.5)
            adjusted[#adjusted+1]=occupied
        else adjusted[#adjusted+1]=enemy end
    end
    return adjusted
end
local function strategicGoal(enemies,combat,combatDistance,emergency,reference,params,now)
    local old=goal
    local ratio=human.Health/math.max(human.MaxHealth,1)
    recovering=ratio<0.55 or (recovering and ratio<0.8)
    local care=env.GBTeamCare
    local surgeon=not emergency and care and care.recoveryGoal and care.recoveryGoal()
    if surgeon then
        local floor=ground(surgeon,params)
        if floor and Core.floorOK(reference.Position.Y,floor.Position.Y,floor.Normal.Y,5,5)
            and not workspace:Blockcast(CFrame.new(floor.Position+Vector3.new(0,3,0)),Vector3.new(2,3,2),Vector3.new(0,0.1,0),params) then
            goal=Vector3.new(surgeon.X,floor.Position.Y+3,surgeon.Z);goalKind='seeking surgeon';goalAt=now
            if old and (goal-old).Magnitude>10 then lastPath=-math.huge end
            return
        end
    end
    local nearby=0
    for _,enemy in ipairs(enemies) do if Core.margin(enemy,root.Position.X,root.Position.Z)<12 then nearby=nearby+1 end end
    local team,shelter=teamGoal(enemies,reference,params,now)
    state.teamMode=team and (recovering and 'recover with team' or 'support team') or 'no safe teammate anchor'
    if shelter then
        goal=team;goalKind='sheltering at ground cover';goalAt=now
        return
    end
    local rescuing=combat and combat==state.rescueTarget
    local site=not state.escapeNow and env.GBBuilder and constructionSite(enemies)
    if site then
        goal=site;goalKind='building approach';goalAt=now
        if old and (goal-old).Magnitude>6 then lastPath=-math.huge end
        return
    end
    if team and (recovering or emergency or nearby>=3 or (combatDistance>15 and not rescuing)) then
        goal=team;goalKind=recovering and 'recover with team' or 'regroup with team';goalAt=now
        if old and (goal-old).Magnitude>10 then lastPath=-math.huge end
        return
    end
    local combatPocket=false
    if not emergency and not recovering and combat and combat.Parent then
        local ar=combat:FindFirstChild('HumanoidRootPart')
        if ar then
            local away=horizontal(root.Position-ar.Position)
            if away.Magnitude>0.01 then
                -- Target an open pocket near melee reach, not the mob's center.
                local tangent=Vector3.new(-away.Unit.Z,0,away.Unit.X)
                -- Stay inside the normal melee reach from the target root;
                -- the former 8+5 stud offset left the player outside reach
                -- when a barricade or wall forced the route to stop early.
                local point=ar.Position+away.Unit*(rescuing and 4.5 or 5.5)+tangent*(rescuing and 1 or 1.5)
                local floor=ground(point,params)
                -- Global goals may be on another floor; only local movement uses small step limits.
                local safe=true
                for _,enemy in ipairs(enemies) do
                    if (enemy.kind=='Fire' or enemy.kind=='Barrel' or enemy.kind=='Bomber') and Core.margin(enemy,point.X,point.Z)<2 then safe=false;break end
                end
                if safe and floor and Core.floorOK(reference.Position.Y,floor.Position.Y,floor.Normal.Y,18,18) then
                    goal=Vector3.new(point.X,floor.Position.Y+3,point.Z);goalKind=rescuing and 'rescuing teammate' or 'combat pocket'
                    combatPocket=true
                end
            end
        end
    end
    if not combatPocket then
        local best,bestScore
        for ring=1,2 do
            local radius=ring==1 and 16 or 28
            for i=0,11 do
                local a=i*math.pi/6
                local point=root.Position+Vector3.new(math.cos(a),0,math.sin(a))*radius
                local floor=ground(point,params)
                if floor and Core.floorOK(reference.Position.Y,floor.Position.Y,floor.Normal.Y,5,5) then
                    point=Vector3.new(point.X,floor.Position.Y+3,point.Z)
                    local score=spaceScore(point,enemies)
                    -- Prefer exits with room to keep walking beyond the waypoint.
                    for j=0,3 do
                        local angle=j*math.pi/2
                        local hit=workspace:Raycast(point,Vector3.new(math.cos(angle),0,math.sin(angle))*7,params)
                        score=score+(hit and hit.Distance or 7)*0.25
                    end
                    if direction then score=score+horizontal(point-root.Position).Unit:Dot(direction)*2 end
                    if not emergency then score=score+(i==math.floor(now/4)%12 and 3 or 0) end
                    if not bestScore or score>bestScore then best=point;bestScore=score end
                end
            end
        end
        if best then goal=best;goalKind=emergency and 'escape corridor' or 'roaming' end
    end
    if not goal then goal=root.Position+(direction or root.CFrame.LookVector)*12;goalKind='recovery' end
    goalAt=now
    if old and (goal-old).Magnitude>10 then lastPath=-math.huge end
end
local function healthyCover(hit)
    local part=hit and hit.Instance
    while part and part~=workspace.Buildings do
        local health=part:FindFirstChild('BuildingHealth')
        if health then
            local maximum=health:GetAttribute('MaxHealth') or part:GetAttribute('MaxHealth')
            if type(maximum)=='number' and health.Value>=maximum*0.4 then return part end
            return
        end
        part=part.Parent
    end
end
local function coverDefense(enemies,params)
    local eye=character:FindFirstChild('Head')
    if not eye or human.Health<55 then return end
    local sight=RaycastParams.new();sight.FilterType=Enum.RaycastFilterType.Exclude
    local ignore=table.clone(params.FilterDescendantsInstances or {})
    for _,mate in ipairs(Players:GetPlayers()) do if mate.Character then ignore[#ignore+1]=mate.Character end end
    sight.FilterDescendantsInstances=ignore;sight.RespectCanCollide=true;sight.IgnoreWater=true
    local selected,nearest,approach
    for _,enemy in ipairs(enemies) do
        local distance=math.sqrt((enemy.x-root.Position.X)^2+(enemy.z-root.Position.Z)^2)
        if (enemy.kind=='Fire' or enemy.kind=='Barrel' or enemy.kind=='Bomber' or enemy.kind=='Igniter') and Core.margin(enemy,root.Position.X,root.Position.Z)<6 then return end
        if (enemy.kind=='Fast' or enemy.kind=='Runner' or enemy.kind=='ViralRunner') and distance<45 then return end
        if enemy.kind=='Cuirassier' and distance<24 then return end
        if enemy.model and distance<28 then
            local ar=enemy.model:FindFirstChild('HumanoidRootPart')
            local obstruction=ar and workspace:Raycast(root.Position,ar.Position-root.Position,sight)
            local cover=healthyCover(obstruction)
            if not cover and distance<12 then return end
            local ref=enemy.model:FindFirstChild('ClientRef')
            local body=ref and ref.Value or enemy.model
            local head=body:FindFirstChild('Head')
            local reach=head and (head.Position-root.Position).Magnitude
            if cover and reach and reach<=26 and not workspace:Raycast(eye.Position,head.Position-eye.Position,sight)
                and (not nearest or reach<nearest) then
                local advance=math.max(0,reach-7)
                local room=math.max(0,(obstruction.Distance or 0)-1.75)
                if reach<=8 then selected=ar;nearest=reach;approach=nil
                elseif room>=reach-8 then
                    local offset=horizontal(ar.Position-root.Position)
                    selected=ar;nearest=reach;approach=root.Position+offset.Unit*math.min(advance,room)
                end
            end
        end
    end
    return selected,approach
end
local function requestPath(now,force)
    if pathBusy and now-lastPath>4 then
        pathTicket=pathTicket+1;pathBusy=false
        state.pathTimeouts=(state.pathTimeouts or 0)+1
    end
    if pathObject and index<=#waypoints and pathDestination and goal
        and (goal-pathDestination).Magnitude<6 and not force and not pathDirty then return end
    if pathBusy or not goal or now-lastPath<(force and 0.45 or 1.25) then return end
    if pathConnection then pathConnection:Disconnect();pathConnection=nil end
    if pathObject then pcall(function() pathObject:Destroy() end);pathObject=nil end
    pathBusy=true;lastPath=now;pathTicket=pathTicket+1
    local ticket=pathTicket;local currentCharacter=character
    local origin,destination=root.Position,goal
    local destinationKind=goalKind
    pathDestination=destination;pathDirty=false
    state.pathRequests=state.pathRequests+1
    task.spawn(function()
        local path
        local ok,result=pcall(function()
            path=Pathfinding:CreatePath({AgentRadius=1.25,AgentHeight=5,AgentCanJump=state.allowJump==true,AgentCanClimb=false,WaypointSpacing=3})
            path:ComputeAsync(origin,destination)
            return path.Status==Enum.PathStatus.Success and path:GetWaypoints() or {}
        end)
        if stopped or ticket~=pathTicket or player.Character~=currentCharacter then if path then pcall(function() path:Destroy() end) end;return end
        pathBusy=false
        if ok and #result>=2 then
            waypoints=result;index=2;pathObject=path
            -- The character can move while ComputeAsync yields. Start at a nearby
            -- visible point on this floor, rather than walking back to stale point 2.
            local params=worldParams({character,workspace:FindFirstChild('Zombies')})
            local currentFloor=ground(root.Position,params)
            local best,bestDistance=2,math.huge
            for i=2,math.min(#result,14) do
                local offset=horizontal(result[i].Position-root.Position)
                local height=currentFloor and math.abs(result[i].Position.Y-currentFloor.Position.Y) or math.huge
                if height<2 and offset.Magnitude<12 and offset.Magnitude<bestDistance
                    and not workspace:Raycast(root.Position,offset,params) then best=i;bestDistance=offset.Magnitude end
            end
            index=best
            pathConnection=path.Blocked:Connect(function(blockedIndex)
                if blockedIndex>=index then state.pathBlocked=(state.pathBlocked or 0)+1;lastPath=-math.huge;goalAt=-math.huge;pathDirty=true end
            end)
            state.pathStatus='following'
        else
            state.pathFailures=state.pathFailures+1;state.pathStatus='no navmesh route';waypoints={};index=1
            if destinationKind=='regroup with team' or destinationKind=='recover with team' then
                state.unreachableTeamGoals=state.unreachableTeamGoals or {}
                table.insert(state.unreachableTeamGoals,{position=destination,time=os.clock()})
                if #state.unreachableTeamGoals>8 then table.remove(state.unreachableTeamGoals,1) end
                if goal==destination then goal=nil;goalAt=-math.huge end
            end
            if path then pcall(function() path:Destroy() end) end
        end
    end)
end
local function plan(now)
    state.defendingCover=false;state.coverApproach=false;state.buildApproachSafe=false
    local enemies,ignore,combat,combatDistance,emergency,defensiveTarget=threats(now)
    latestThreats=enemies
    local escapeNow=false
    if state.endlessRunner then
        escapeNow=state.crowdPressure==true
        for _,enemy in ipairs(enemies) do
            local current=Core.margin(enemy,root.Position.X,root.Position.Z)
            local soon=Core.margin(enemy,root.Position.X,root.Position.Z,0.45)
            if current<1.5 or (soon<2.5 and soon<current-1) then
                escapeNow=true
                break
            end
        end
    end
    state.escapeNow=escapeNow
    if escapeNow then emergency=true;state.emergency=true end
    local params=worldParams(ignore)
    sensorParams=params
    local reference=ground(root.Position,params)
    if not reference then state.status='airborne';return end
    local site,constructionBuilder
    if not escapeNow and not state.goalOverride then site,constructionBuilder=constructionSite(enemies) end
    state.buildBackgroundEmergency=emergency
    if site then
        if not goal or (goal-site).Magnitude>6 then lastPath=-math.huge end
        goal=site;goalKind='building approach';goalAt=now
        state.buildApproachSafe=true;emergency=false;state.emergency=false
    elseif goalKind=='building approach' then
        goal=nil;goalAt=-math.huge;clearPath();siteRouteGoal=nil
    end
    local defended,approach
    if not escapeNow and not state.buildApproachSafe then defended,approach=coverDefense(enemies,params) end
    if defended then
        local offset=horizontal(defended.Position-root.Position)
        if offset.Magnitude>0.1 then
            local canApproach=not approach or safeProbe(offset.Unit.X,offset.Unit.Z,math.min((approach-root.Position).Magnitude,4),reference,params,false)
            if canApproach then
                direction=offset.Unit;throttle=approach and 1 or 0;goal=approach or root.Position;goalAt=now
                goalKind=approach and 'approaching barricade attack' or 'defending barricade'
                state.defendingCover=not approach;state.coverApproach=approach~=nil
                state.status=goalKind;state.goalKind=goalKind;state.goal=goal;state.focusType='covered enemy';return
            end
        end
    end
    local force=false
    if not progressPosition then progressPosition=root.Position;progressAt=now end
    if now-progressAt>=0.9 then
        local moved=horizontal(root.Position-progressPosition).Magnitude
        if Core.isStuck(moved,commandTime,false) and now-lastRecovery>1 then
            state.stuckRecoveries=state.stuckRecoveries+1;lastRecovery=now;force=true;goalAt=-math.huge;lastPath=-math.huge
            if state.heading then rejected[state.heading]=now+2 end
            clearPath()
        end
        progressPosition=root.Position;progressAt=now;commandTime=0
    end
    if typeof(state.goalOverride)=='Vector3' and not emergency then
        if horizontal(state.goalOverride-root.Position).Magnitude<2.7 and math.abs(state.goalOverride.Y-root.Position.Y)<4 then
            state.arrived=true;state.goalOverride=nil;goal=nil
        else goal=state.goalOverride;goalKind='requested route';goalAt=now end
    end
    if now-goalAt>(emergency and 0.9 or 2) or not goal or Core.teamArrived(horizontal(goal-root.Position).Magnitude,goal.Y-root.Position.Y) then strategicGoal(enemies,combat,combatDistance,emergency,reference,params,now) end
    local quiet=true
    for _,enemy in ipairs(enemies) do if Core.margin(enemy,root.Position.X,root.Position.Z)<12 then quiet=false;break end end
    local teamVisible=(goalKind=='recover with team' or goalKind=='regroup with team')
        and not workspace:Raycast(root.Position,goal-root.Position,teamVisibilityParams or params)
    state.atTeamAnchor=teamVisible and (goalKind=='recover with team' or goalKind=='regroup with team')
        and horizontal(goal-root.Position).Magnitude<12 and math.abs(goal.Y-root.Position.Y)<3.5 and quiet and not emergency
    if goalKind=='building approach' and not emergency then
        local distance=horizontal(goal-root.Position).Magnitude
        if not siteRouteGoal or (siteRouteGoal-goal).Magnitude>1 then siteRouteGoal=goal;siteBest=distance;siteProgressAt=now end
        if distance<siteBest-0.3 then siteBest=distance;siteProgressAt=now end
        if distance>0.35 and now-siteProgressAt>3 then
            local builder=env.GBBuilder;if builder and builder.rejectSite then builder.rejectSite('Approach made no progress for three seconds') end
            clearPath();goal=nil;goalAt=-math.huge;direction=nil;throttle=0;siteRouteGoal=nil;state.status='rejected obstructed build approach';return
        end
    else siteRouteGoal=nil end
    -- Commit to one staging point, then approach the stance head-on.
    if state.endlessRunner and goalKind=='building approach' and not emergency
        and constructionBuilder and not constructionBuilder.snapPlacementTurn and constructionBuilder.plannedSite then
        local planned=constructionBuilder.plannedSite
        local facing=planned.facing
        local toSite=horizontal(goal-root.Position)
        if not planned.approachAligned and facing and toSite.Magnitude>0.45 and toSite.Magnitude<6
            and math.abs(goal.Y-root.Position.Y)<1.75 then
            local entry=goal-facing*2.2
            local toEntry=horizontal(entry-root.Position)
            if toSite.Unit:Dot(facing)<0.85 and toEntry.Magnitude>0.65
                and safeProbe(toEntry.Unit.X,toEntry.Unit.Z,toEntry.Magnitude,reference,params,false)
                and safeProbe(facing.X,facing.Z,2.2,reference,params,false,entry) then
                direction=toEntry.Unit;throttle=math.clamp(toEntry.Magnitude/3,0.2,1)
                state.status='lining up build approach';state.goalKind=goalKind;state.goal=goal
                return
            end
            planned.approachAligned=true
        end
    end
    if goalKind=='building approach' and horizontal(goal-root.Position).Magnitude<0.35 and math.abs(goal.Y-root.Position.Y)<1.75 and (quiet or state.buildApproachSafe) and not emergency then
        state.atTeamAnchor=true;direction=nil;throttle=0;state.status='holding at wall extension';state.goalKind=goalKind;state.goal=goal;return
    end
    if goalKind=='building approach' and (quiet or state.buildApproachSafe) and not emergency then
        local offset=horizontal(goal-root.Position)
        if offset.Magnitude>=0.35 and offset.Magnitude<2.5 and math.abs(goal.Y-root.Position.Y)<1.75
            and safeProbe(offset.Unit.X,offset.Unit.Z,math.min(offset.Magnitude,1.5),reference,params,false) then
            -- Predictive heading ranking looks several studs ahead. At a
            -- precise placement point that can orbit instead of converging.
            direction=offset.Unit;throttle=math.clamp(offset.Magnitude/3,0.08,0.45)
            state.status='settling at build site';state.goalKind=goalKind;state.goal=goal;return
        end
    end
    if goalKind=='seeking surgeon' and horizontal(goal-root.Position).Magnitude<1.5 and math.abs(goal.Y-root.Position.Y)<3.5 and quiet and not emergency then
        direction=nil;throttle=0;state.status='near surgeon; waiting for offer';state.goalKind=goalKind;state.goal=goal;return
    end
    if goalKind=='sheltering at ground cover' and quiet and not emergency
        and horizontal(goal-root.Position).Magnitude<1.5 and math.abs(goal.Y-root.Position.Y)<2 then
        direction=nil;throttle=0;state.status='holding at ground cover';state.goalKind=goalKind;state.goal=goal;return
    end
    if teamVisible and (goalKind=='recover with team' or goalKind=='regroup with team') and Core.teamArrived(horizontal(goal-root.Position).Magnitude,goal.Y-root.Position.Y) and quiet and not emergency then
        direction=nil;throttle=0;state.status='holding with team';state.goalKind=goalKind;state.goal=goal;return
    end
    requestPath(now,force)
    if not goal then direction=nil;throttle=0;state.status='replanning unreachable team route';return end
    local waypoint=waypoints[index]
    while waypoint and Core.waypointReached(horizontal(waypoint.Position-root.Position).Magnitude,waypoint.Position.Y-reference.Position.Y) do
        index=index+1;waypoint=waypoints[index]
    end
    state.pathIndex=index;state.pathPoints=#waypoints
    state.waypointHeight=waypoint and waypoint.Position.Y-reference.Position.Y
    state.goalDistance=horizontal(goal-root.Position).Magnitude
    if waypoint and not emergency then
        local currentKey=tostring(pathTicket)..':'..tostring(index)
        local distance=horizontal(waypoint.Position-root.Position).Magnitude
        if currentKey~=waypointKey then waypointKey=currentKey;waypointBest=distance;waypointProgressAt=now end
        if distance<waypointBest-0.6 then waypointBest=distance;waypointProgressAt=now end
        if now-waypointProgressAt>3 then
            state.routeRecoveries=(state.routeRecoveries or 0)+1
            if state.heading then rejected[state.heading]=now+2 end
            clearPath();lastPath=-math.huge;waypointKey=nil
            requestPath(now,true)
            waypoint=nil
        end
    end
    local teamRoute=goalKind=='recover with team' or goalKind=='regroup with team'
    if teamRoute and not teamVisible and not emergency
        and (not waypoint or workspace:Raycast(root.Position,horizontal(waypoint.Position-root.Position),params)) then
        if waypoint then pathDirty=true;requestPath(now,true) end
        direction=nil;throttle=0;state.status='routing around wall to team';return
    end
    local elevatedWithoutRoute=teamRoute and not waypoint and math.abs(goal.Y-root.Position.Y)>=4
    local target=waypoint and waypoint.Position or (elevatedWithoutRoute and root.Position or goal)
    -- During an immediate escape, score directions for clearance rather
    -- than pulling movement back toward an interrupted build or team goal.
    if escapeNow then target=root.Position end
    local avoid={}
    for heading,expiry in pairs(rejected) do if now<expiry then avoid[heading]=50 else rejected[heading]=nil end end
    local bombUrgent,runnerUrgent=false,false
    for _,enemy in ipairs(enemies) do
        local margin=Core.margin(enemy,root.Position.X,root.Position.Z)
        if (enemy.kind=='Barrel' or enemy.kind=='Bomber') and margin<6 then bombUrgent=true end
        if state.endlessRunner and emergency and margin<10
            and (enemy.kind=='Fast' or enemy.kind=='Runner' or enemy.kind=='ViralRunner') then
            runnerUrgent=true
        end
    end
    local rankingThreats=state.buildApproachSafe and constructionThreats(enemies,constructionBuilder) or enemies
    local ranked=Core.rank(root.Position.X,root.Position.Z,human.WalkSpeed,rankingThreats,target.X,target.Z,direction and direction.X or 0,direction and direction.Z or 0,avoid,emergency or bombUrgent)
    local selected,jump,reason,part
    local tried={}
    -- Full-length checks first. Short steps let a tight corner be negotiated without freezing.
    local fullProbe=math.clamp(human.WalkSpeed*0.3,2.5,5)
    local fastExit=runnerUrgent or escapeNow
    local probes=fastExit and {fullProbe,fullProbe,1.5} or {fullProbe,1.5}
    for pass,distance in ipairs(probes) do
        local count=0
        for _,candidate in ipairs(ranked) do
            local fullSpeedOnly=bombUrgent or (fastExit and pass==1)
            local probeKey=tostring(distance)..':'..candidate.heading
            if (not fullSpeedOnly or candidate.throttle==1) and not tried[probeKey] then
                tried[probeKey]=true;count+=1
                local ok,why,object=safeProbe(candidate.x,candidate.z,distance,reference,params,false)
                if ok then selected=candidate;if distance<2 then selected.throttle=math.min(selected.throttle,0.65) end;break end
                reason,part=why,object
                if count>=24 then break end
            end
        end
        if selected then break end
    end
    -- Keep a clear heading through minor score changes instead of choosing
    -- alternating steps on every plan. New danger can still force a turn.
    if state.endlessRunner and selected and direction and not bombUrgent and not escapeNow then
        for _,candidate in ipairs(ranked) do
            if candidate.x*direction.X+candidate.z*direction.Z>0.99
                and (not fastExit or candidate.throttle==1)
                and candidate.score>=selected.score-3
                and candidate.risk<=selected.risk+0.1
                and safeProbe(candidate.x,candidate.z,fullProbe,reference,params,false) then
                selected=candidate
                break
            end
        end
    end
    local wantsJump=waypoint and waypoint.Action==Enum.PathWaypointAction.Jump
    if state.allowJump and (not selected or wantsJump) and now-lastJump>1.2 then
        for i=1,math.min(8,#ranked) do
            local candidate=ranked[i]
            if safeProbe(candidate.x,candidate.z,2.8,reference,params,true) then selected=candidate;jump=true;break end
        end
    end
    state.plans=state.plans+1;state.goalKind=goalKind;state.goal=goal
    if not selected then
        direction=nil;throttle=0;state.status='blocked; replanning';state.lastReject=reason;state.lastBlocker=Core.blockerName(part)
        goalAt=-math.huge;requestPath(now,true)
        return
    end
    if bombUrgent and escapeDirection and now<escapeUntil then
        local held
        for _,candidate in ipairs(ranked) do
            if candidate.throttle==1 and candidate.x*escapeDirection.X+candidate.z*escapeDirection.Z>0.96 then held=candidate;break end
        end
        if held and held.score>=selected.score-500 and safeProbe(held.x,held.z,math.clamp(human.WalkSpeed*0.3,2.5,5),reference,params,false) then selected=held end
    end
    if bombUrgent then
        if not escapeDirection or now>=escapeUntil then escapeDirection=Vector3.new(selected.x,0,selected.z);escapeUntil=now+0.6 end
        state.bomberEscape=true
    else escapeDirection=nil;state.bomberEscape=false end
    direction=Vector3.new(selected.x,0,selected.z);throttle=selected.throttle
    state.heading=selected.heading;state.predictedRisk=selected.risk
    state.status=jump and 'jumping low obstacle' or (emergency and 'evading '..tostring(next(state.threatTypes) or 'crowd') or goalKind)
    if jump then human.Jump=true;lastJump=now end
    local facing=(emergency and defensiveTarget) or combat
    state.focusType=facing and facing:GetAttribute('Type')
    state.recent=state.recent or {}
    state.recent[#state.recent+1]={time=now,position=root.Position,direction=direction,throttle=throttle,status=state.status,focus=state.focusType,risk=selected.risk}
    if #state.recent>16 then table.remove(state.recent,1) end
end
RS:BindToRenderStep(key,Enum.RenderPriority.Input.Value+3,function(dt)
    if stopped then return end
    local ok,err=pcall(function()
        if not state.enabled or (state.activePredicate and not state.activePredicate()) then release();state.status='paused';return end
        if character~=player.Character then reset(player.Character) end
        human=character and character:FindFirstChildOfClass('Humanoid');root=character and character:FindFirstChild('HumanoidRootPart')
        if not human or not root or human.Health<=0 then release();state.status='waiting for spawn';return end
        local values=character:FindFirstChild('UserStates');local grabbed=values and values:FindFirstChild('Grabbed');local pin=values and values:FindFirstChild('Pin')
        if not grabbed or not pin or grabbed.Value>0 or pin.Value~='None' or human.Sit then release();state.status='restrained';return end
        if Input:GetFocusedTextBox() then release();state.status='typing';return end
        local care=env.GBTeamCare
        local builder=env.GBBuilder
        if state.buildApproachSafe and (not builder or not builder.readyToHoldHammer or not builder.readyToHoldHammer()
            or not goal or not builder.opportunityAt or not builder.opportunityAt(goal)
            or constructionHazard(latestThreats,root.Position) or constructionHazard(latestThreats,goal)) then
            release();clearPath();goal=nil;goalAt=-math.huge;lastPlan=-math.huge;siteRouteGoal=nil
        end
        local now=os.clock()
        if now-lastSample>=0.15 then
            state.activeSamples=state.activeSamples+1
            local speed=horizontal(root.AssemblyLinearVelocity).Magnitude
            if speed>2 then state.movingSamples=state.movingSamples+1 end
            state.speed=speed
            if previousPosition then state.distance=state.distance+horizontal(root.Position-previousPosition).Magnitude end
            previousPosition=root.Position;lastSample=now
        end
        if now-lastPlan>=0.1 and human.FloorMaterial~=Enum.Material.Air then
            lastPlan=now;local begin=os.clock();plan(now);state.planMs=(os.clock()-begin)*1000
            state.maxPlanMs=math.max(state.maxPlanMs or 0,state.planMs)
        end
        -- Keep threat sensing active while stationary so a new threat can break the hold.
        local holdBlocked=constructionHazard(latestThreats,root.Position)
            or state.escapeNow
        if not holdBlocked then
            local position=root.Position
            for _,enemy in ipairs(latestThreats) do
                if Core.margin(enemy,position.X,position.Z)<1.5
                    or Core.margin(enemy,position.X,position.Z,0.35)<0 then
                    holdBlocked=true
                    break
                end
            end
        end
        if not holdBlocked and care and care.shouldHold() then
            release();human:Move(Vector3.zero,false);state.status='holding for surgeon treatment';return
        end
        if not holdBlocked and builder and builder.shouldHold and builder.shouldHold() then
            release();human:Move(Vector3.zero,false);state.status='holding for construction';return
        end
        state.trackingRenderedTarget=false
        if direction then
            local movementDirection=direction
            if not steerDirection then
                local initial=horizontal(root.CFrame.LookVector)
                steerDirection=initial.Magnitude>0.01 and initial.Unit or movementDirection
            end
            local turnRate=state.emergency and 4.2 or 2.3
            local x,z=Core.turnToward(steerDirection.X,steerDirection.Z,movementDirection.X,movementDirection.Z,turnRate*math.min(dt,0.05))
            steerDirection=Vector3.new(x,0,z)
            local immediate = state.emergency and (not state.endlessRunner
                or state.escapeNow or (state.nearest or math.huge)<9)
            if state.bomberEscape or immediate then
                steerDirection=movementDirection;steerThrottle=throttle
            end
            state.steeringDirection=steerDirection
            if state.defendingCover then
                human:Move(Vector3.zero,false);steerThrottle=0;state.inputThrottle=0;return
            end
            if goalKind=='building approach' and goal and not state.emergency and horizontal(goal-root.Position).Magnitude<3 then
                steerDirection=direction
            end
            local acceleration=throttle>steerThrottle and 2.5 or 7
            steerThrottle=steerThrottle+math.clamp(throttle-steerThrottle,-acceleration*dt,acceleration*dt)
            if Core.hazardWorsens(latestThreats,root.Position.X,root.Position.Z,steerDirection.X,steerDirection.Z,human.WalkSpeed*steerThrottle)
                and not Core.hazardWorsens(latestThreats,root.Position.X,root.Position.Z,direction.X,direction.Z,human.WalkSpeed) then
                steerDirection=direction;steerThrottle=math.max(steerThrottle,0.85)
                state.hazardCorrections=(state.hazardCorrections or 0)+1
                sensorAt=-math.huge
            end
            if now-sensorAt>=0.04 and sensorParams then
                sensorAt=now
                local reference=ground(root.Position,sensorParams)
                sensorAllowed=false
                if reference and human.FloorMaterial~=Enum.Material.Air then
                    local velocity=horizontal(root.AssemblyLinearVelocity)
                    local speed=velocity.Magnitude
                    local stoppingDistance=math.max(1.5,speed*0.2+speed*speed/110)
                    local allowed,why=safeProbe(steerDirection.X,steerDirection.Z,stoppingDistance,reference,sensorParams,false)
                    sensorAllowed=allowed;state.lastSensorReject=not allowed and why or nil
                    -- A safe planned exit may differ from a smoothed arc into a wall.
                    -- Change walking direction while preserving the physical yaw cap.
                    if not sensorAllowed and not Core.hazardWorsens(latestThreats,root.Position.X,root.Position.Z,direction.X,direction.Z,human.WalkSpeed)
                        and safeProbe(direction.X,direction.Z,stoppingDistance,reference,sensorParams,false) then
                        steerDirection=direction;sensorAllowed=true
                        state.clearanceCorrections=(state.clearanceCorrections or 0)+1
                    end
                    if sensorAllowed and speed>4 then
                        sensorAllowed=safeProbe(velocity.Unit.X,velocity.Unit.Z,stoppingDistance,reference,sensorParams,false)
                    end
                end
                if not sensorAllowed then state.edgeBrakes=state.edgeBrakes+1 end
            end
            if sensorAllowed then
                sensorBlockedSince=nil
                local inputThrottle=Core.movementThrottle(steerThrottle,steerDirection:Dot(direction),state.emergency)
                if goalKind=='building approach' and goal and not state.emergency then inputThrottle=math.min(inputThrottle,math.clamp(horizontal(goal-root.Position).Magnitude/2,0.2,1)) end
                human:Move(steerDirection*inputThrottle,false)
                state.inputThrottle=inputThrottle
                if human.WalkSpeed*inputThrottle>2 then commandTime=commandTime+dt end
            else
                human:Move(Vector3.zero,false);steerThrottle=0
                state.status='braking for ground or clearance'
                sensorBlockedSince=sensorBlockedSince or now
                -- A sensor brake issues no movement, so the ordinary stuck
                -- detector's commandTime never increases. Replan explicitly.
                if now-sensorBlockedSince>=0.2 then
                    if state.heading then rejected[state.heading]=now+1.5 end
                    state.sensorReplans=(state.sensorReplans or 0)+1
                    lastPlan=-math.huge;goalAt=-math.huge;sensorBlockedSince=now
                    if now-lastPath>1.25 then requestPath(now,true) end
                end
            end
        else human:Move(Vector3.zero,false) end
        state.direction=direction;state.throttle=throttle
    end)
    if not ok then state.lastError=tostring(err);state.status='navigation error';release();clearPath() end
end)
function state.resetRoute()
    goal=nil;goalAt=-math.huge;lastPath=-math.huge;release();clearPath()
end
function state.inspectAt(position,moveDirection,distance)
    local c=player.Character
    local r=c and c:FindFirstChild('HumanoidRootPart')
    if not r then return false,'no character' end
    local savedRoot=root
    root=r
    local ignore={c};local zombies=workspace:FindFirstChild('Zombies');if zombies then ignore[#ignore+1]=zombies end
    local params=worldParams(ignore)
    local reference=ground(position,params)
    local allowed,reason=false,'no ground'
    if reference then allowed,reason=safeProbe(moveDirection.X,moveDirection.Z,distance,reference,params,false,position) end
    root=savedRoot
    return allowed,reason
end
function state.destroy()
    if stopped then return end
    stopped=true;RS:UnbindFromRenderStep(key);release();clearPath();clear(connections);clear(lifeConnections);state.status='stopped'
    if env.GBEndlessNavigation==state then env.GBEndlessNavigation=nil end
end
]====]
-- END PART gb_navigation.lua
-- BEGIN PART endless_policy.luau
parts.policy=[====[local Policy={}
local function finite(v) return type(v)=='number' and v==v and math.abs(v)<math.huge end
local mapPriorities={tyroleanvillage=1,hougoumont=2,lahayesainte=3,irrenanstaltschwarzbach=4}
local function mapPriority(map)
    if type(map)~='string' then return nil end
    return mapPriorities[map:lower():gsub('[^%a]','')]
end
function Policy.allowedMap(map)
    return mapPriority(map)~=nil
end
function Policy.skipMap(map) return not Policy.allowedMap(map) end
function Policy.needsHop(mode,wave,threshold,map)
    return (map~=nil and Policy.skipMap(map)) or mode~='Endless' or (finite(wave) and wave>=threshold)
end
-- Payouts follow server wave milestones. The wallet confirms the boundary.
function Policy.observeRewards(progress,wave,francs,alive,now,lifeId)
    local newLife=alive and ((lifeId and progress.lifeId and lifeId~=progress.lifeId)
        or (progress.alive==false and progress.wasAlive))
    if newLife then
        progress.targetWave=nil
        progress.paidWave=nil
        progress.payoutAt=nil
    end
    if newLife or not alive then progress.eligibleWave=nil end
    if alive and not newLife and progress.alive and finite(wave)
        and wave>=5 and wave%5==0 and progress.wave==wave-1 then
        progress.eligibleWave=wave
    end
    if lifeId then progress.lifeId=lifeId end
    local milestone=progress.eligibleWave
    if alive and milestone and finite(wave) and wave>=milestone and wave<=milestone+1
        and finite(francs) and finite(progress.francs) and francs>progress.francs
        and progress.paidWave~=milestone then
        progress.paidWave=milestone
        progress.payoutAt=now
    end
    if finite(francs) then progress.francs=francs end
    progress.wave=wave
    progress.alive=alive
    progress.wasAlive=progress.wasAlive or alive
    return progress
end

function Policy.rewardDeparture(progress,requested,now)
    if not requested then return false,'Normal play' end
    if not progress.alive then
        if progress.wasAlive then return true,'Life ended; restart on a lower wave' end
        return false,'Waiting for first spawn'
    end
    local wave=progress.wave
    if not finite(wave) then return false,'Waiting for server wave' end
    if not progress.targetWave then
        -- The wallet update for entering wave 5 can arrive late.
        progress.targetWave=math.max(5,math.ceil((wave-1)/5)*5)
    end
    local target=progress.targetWave
    if progress.paidWave and progress.paidWave>=target then
        if now-progress.payoutAt<2 then return false,'Confirming francs before departure' end
        return true,'Server milestone payout observed'
    end
    if wave<target then return false,'Waiting for server wave '..target end
    if wave>target+1 then return true,'Payout window passed without a confirmed credit' end
    return false,'Waiting for francs to replicate'
end
function Policy.populationStatus(count,minimum,since,now,grace)
    if not finite(count) or not finite(minimum) or count>=minimum then return nil,false end
    since=since or now
    return since,now-since>=grace
end
function Policy.lateDeparture(progress,wave,livingTeammates,healthRatio)
    if not finite(wave) or wave<22 then return false end
    if not progress.alive then return progress.wasAlive==true,'Late-wave life ended' end
    if finite(livingTeammates) and livingTeammates<8 then return true,'Late waves with fewer than eight living teammates' end
    if finite(healthRatio) and healthRatio<=.55 then return true,'Late waves with low health' end
    return false
end
function Policy.select(rows,settings,current,visited,now,version)
    local ranked={}
    for _,row in ipairs(rows) do
        local wave,count=row.Wave,row.Players
        local id=row.JobId
        if type(id)=='string' and #id>0 and id~=current and row.Gamemode=='Endless'
            and not Policy.skipMap(row.Map)
            and row.Platform=='PC/Console' and not row.CustomInfo and not row.IsPrivate
            and not row.VCOnly and not row.Hardcore and (not version or row.Version==version)
            and finite(wave) and wave>=0 and wave<=settings.maxTargetWave and wave<settings.hopWave
            and finite(count) and count>=settings.minPlayers and count<20
            and (not visited[id] or now-visited[id]>settings.visitCooldown) then
            ranked[#ranked+1]=row
        end
    end
    table.sort(ranked,function(a,b)
        local am,bm=mapPriority(a.Map),mapPriority(b.Map)
        if am~=bm then return am<bm end
        if a.Wave~=b.Wave then return a.Wave<b.Wave end
        local ar,br=a.Players<19,b.Players<19
        if ar~=br then return ar end
        local ap,bp=a.Region==settings.preferredRegion,b.Region==settings.preferredRegion
        if ap~=bp then return ap end
        if a.Players~=b.Players then return a.Players>b.Players end
        return a.JobId<b.JobId
    end)
    return ranked[1],#ranked
end
return Policy
]====]
-- END PART endless_policy.luau
-- BEGIN PART endless_runtime.luau
parts.runtime=[====[return function(parts,carry)
    local env=(type(getgenv)=='function' and getgenv()) or _G
    local previous=env.GBEndlessRunner
    if not carry and previous and previous.jobId==game.JobId then
        carry={config=previous.config,visited=previous.visited,history=previous.history,hops=previous.hops,
            deaths=previous.deaths,deathHistory=previous.deathHistory,departureCommitted=previous.departureCommitted,departureCommitReason=previous.departureCommitReason,jobId=game.JobId,rewardProgress=previous.rewardProgress,telemetry=previous.telemetry and previous.telemetry.carry(),mobileLowMode=previous.mobileLowMode}
    end
    if previous and previous.destroy then previous.destroy() end
    carry=carry or {}
    local Players=game:GetService('Players')
    local RS=game:GetService('RunService')
    local Rep=game:GetService('ReplicatedStorage')
    local HTTP=game:GetService('HttpService')
    local Teleport=game:GetService('TeleportService')
    local player=Players.LocalPlayer
    local Policy=assert(loadstring(parts.policy))()
    local cfg={hopWave=25,targetWave=20,maxTargetWave=20,minPlayers=10,populationGrace=45,visitCooldown=900,
        preferredRegion='US West',preferredMap='',refreshSeconds=45,autoJoin=true,autoEquip=true,preferredClass='Sapper',dryRun=false,hoppingEnabled=true,buildingEnabled=true,allowSoloBuilding=true,teamCareEnabled=true,manageIdle=true}
    for k,v in pairs(carry.config or env.GBEndlessConfig or {}) do if cfg[k]~=nil then cfg[k]=v end end
    local function setting(k,default,low,high)
        local v=tonumber(cfg[k]);if not v or v~=v or math.abs(v)==math.huge then v=default end
        cfg[k]=math.clamp(v,low,high)
    end
    setting('hopWave',25,3,100);setting('targetWave',20,0,cfg.hopWave-1)
    setting('maxTargetWave',20,0,cfg.hopWave-1);setting('refreshSeconds',45,20,180)
    setting('minPlayers',10,1,19);setting('populationGrace',45,10,180);setting('visitCooldown',900,60,7200)
    local state={config=cfg,status='loading',hops=carry.hops or 0,visited=carry.visited or {},history=carry.history or {},errors={},stopped=false,deaths=carry.deaths or 0,pendingSapper=true}
    state.jobId=game.JobId
    state.deathHistory=carry.deathHistory or {}
    state.departureCommitted=carry.jobId==game.JobId and carry.departureCommitted or false
    state.departureCommitReason=state.departureCommitted and carry.departureCommitReason or nil
    state.rewardProgress=carry.jobId==game.JobId and carry.rewardProgress or {}
    state.rewardProgress=state.rewardProgress or {}
    env.GBEndlessRunner=state
    local token=carry.token or HTTP:GenerateGUID(false)
    local tokenFile='GBEndlessRunner.active'
    local persistentToken=type(writefile)=='function' and type(readfile)=='function'
    if persistentToken then local ok=pcall(writefile,tokenFile,token);persistentToken=ok end
    local connections={}
    local lifeConnections={}
    local ownedLoader,ownedMotion,ownedBuilder,ownedCare
    local lastRows,lastRowsAt={},0
    local lastRequest,lastJoin,lastEquip=-math.huge,-math.huge,-math.huge
    local lastClassRequest,lastActivityResume=-math.huge,-math.huge
    local cycleRequested=false
    state.requestLog={}
    local function logRequest(kind,class)
        state.requestLog[#state.requestLog+1]={time=os.clock(),kind=kind,class=class,jobId=game.JobId}
        if #state.requestLog>10 then table.remove(state.requestLog,1) end
    end
    local hopPending,hopStarted=false,0
    local resumeQueued=false
    local refreshPending=false
    local function errorAt(k,err) state.errors[k]=tostring(err) end
    local function active() return not state.stopped and env.GBEndlessRunner==state end
    local ownedMobile
    local mobileEnabled=env.GBMobileLowMode
    if mobileEnabled==nil then mobileEnabled=carry.mobileLowMode end
    state.mobileLowMode=mobileEnabled~=false
    local function setupOptionalRuntime()
        if parts.mobile and not ownedMobile then
            local ok,part=pcall(function() return assert(loadstring(parts.mobile))()({enabled=state.mobileLowMode}) end)
            if ok then ownedMobile=part;state.performance=part else errorAt('mobile','Mobile optimization unavailable') end
        end
        if parts.webhook and not state.telemetry then
            local ok,part=pcall(function() return assert(loadstring(parts.webhook))()(state,carry.telemetry or {}) end)
            if ok then state.telemetry=part else errorAt('telemetry','Reporting unavailable') end
        end
    end
    local pausedIdle={}
    local function manageIdle(enabled)
        if not enabled then
            for connection in pairs(pausedIdle) do pcall(function() connection:Enable() end) end
            pausedIdle={};state.idleSuppressed=0;return
        end
        -- Arceus X documented API path: getconnections + gettenv, with
        -- getscriptenvs/getsenv to resolve the game's AntiAFK module env.
        -- No getfenv: it is absent from the Arceus X API surface.
        if type(getconnections)~='function' then state.idleStatus='Executor cannot manage game idle callbacks';return end
        local client=Rep:FindFirstChild('Client');local modules=client and client:FindFirstChild('Modules')
        local module=modules and modules:FindFirstChild('AntiAFK')
        if not module then return end
        local moduleEnv
        if type(getscriptenvs)=='function' then
            local ok,map=pcall(getscriptenvs)
            if ok and type(map)=='table' then moduleEnv=map[module] end
        end
        if not moduleEnv and type(getsenv)=='function' then
            local ok,env=pcall(getsenv,module)
            if ok and type(env)=='table' then moduleEnv=env end
        end
        if not moduleEnv or type(gettenv)~='function' then state.idleStatus='Executor cannot inspect game idle callback environments';return end
        for _,signal in ipairs({RS.Heartbeat,player.Idled}) do
            local listed,connections=pcall(getconnections,signal)
            if listed and type(connections)=='table' then
                for _,connection in ipairs(connections) do
                    if connection.Enabled==true and connection.Thread then
                        local ok,env=pcall(gettenv,connection.Thread)
                        if ok and env==moduleEnv then
                            local disabled=pcall(function() connection:Disable() end)
                            if disabled then pausedIdle[connection]=true end
                        end
                    end
                end
            end
        end
        local count=0;for _ in pairs(pausedIdle) do count+=1 end
        state.idleSuppressed=count;state.idleStatus='Game idle callbacks paused while runner is active'
    end
    local function listen(signal,fn) local c=signal:Connect(fn);connections[#connections+1]=c;return c end
    local function releasePath() if ownedMotion and ownedMotion.resetRoute then ownedMotion.resetRoute() end end
    function state.destroy()
        if state.stopped then return end
        state.stopped=true;state.status='stopped';releasePath()
        manageIdle(false)
        for _,c in ipairs(connections) do c:Disconnect() end
        for _,c in ipairs(lifeConnections) do c:Disconnect() end
        if ownedCare and env.GBTeamCare==ownedCare then ownedCare.destroy() end
        if ownedBuilder and env.GBBuilder==ownedBuilder then ownedBuilder.destroy() end
        if ownedMotion and env.GBEndlessNavigation==ownedMotion then ownedMotion.destroy() end
        if ownedLoader and env.SapperLoader==ownedLoader then ownedLoader.destroy() end
        if state.telemetry then state.telemetry.destroy() end
        if ownedMobile then ownedMobile.destroy() end
        local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid');if h then h:Move(Vector3.zero,false) end
        if persistentToken then
            local ok,current=pcall(readfile,tokenFile)
            if ok and current==token then pcall(writefile,tokenFile,'stopped:'..token) end
        end
        if env.GBEndlessRunner==state then env.GBEndlessRunner=nil end
    end
    local function bootstrap()
        local resume={parts=parts,carry={config=cfg,visited=state.visited,history=state.history,hops=state.hops+1,deaths=state.deaths,deathHistory=state.deathHistory,departureCommitted=state.departureCommitted,departureCommitReason=state.departureCommitReason,token=token,jobId=game.JobId,rewardProgress=state.rewardProgress}}
        resume.carry.telemetry=state.telemetry and state.telemetry.carry()
        resume.carry.mobileLowMode=state.mobileLowMode
        local data=HTTP:JSONEncode(resume)
        local check=persistentToken and ('local ok,t=pcall(readfile,'..string.format('%q',tokenFile)..');if not ok or t~='..string.format('%q',token)..' then return end;') or ''
        return 'task.spawn(function() '..check..' if not game:IsLoaded() then game.Loaded:Wait() end; local e=(type(getgenv)=="function" and getgenv()) or _G;if e.GBEndlessRunner then return end;local p=game:GetService("HttpService"):JSONDecode('..string.format('%q',data)..');assert(loadstring(p.parts.runtime))()(p.parts,p.carry) end)'
    end
    local function queueResume()
        if resumeQueued then return true end
        local queue=queue_on_teleport
        if type(queue)~='function' then return false,'queue_on_teleport unavailable; continuous hopping requires executor support' end
        local ok,result=pcall(function() queue(bootstrap()) end)
        if ok then resumeQueued=true end
        return ok,result
    end
    state.buildResumeScript=bootstrap
    local function refresh()
        if refreshPending or not active() then return end
        refreshPending=true;lastRequest=os.clock()
        Rep.ServerBrowserEvent:FireServer('Refresh')
        task.delay(15,function() if active() then refreshPending=false end end)
    end
    local function readRound()
        local states=Rep:FindFirstChild('GameStates')
        local play=states and states:FindFirstChild('Gameplay')
        local round=play and play:FindFirstChild('RoundNumber')
        return round and round.Value
    end
    local function tryHop()
        if hopPending or not active() then return end
        if os.clock()-lastRowsAt>90 then state.status='refreshing server browser';if os.clock()-lastRequest>cfg.refreshSeconds then refresh() end;return end
        local selected,count=Policy.select(lastRows,cfg,game.JobId,state.visited,os.time(),Rep:GetAttribute('Version'))
        state.candidateCount=count;state.destination=selected and {id=selected.JobId,wave=selected.Wave,map=selected.Map,players=selected.Players}
        if not selected then state.status='no eligible Endless server; waiting for refresh';return end
        if cfg.dryRun then state.status='dry-run destination ready';return end
        local previousVisit=state.visited[selected.JobId]
        state.visited[selected.JobId]=os.time()
        state.history[#state.history+1]={from=game.JobId,mode=state.mode,wave=state.wave,to=selected.JobId,listedWave=selected.Wave,time=os.time()}
        if #state.history>8 then table.remove(state.history,1) end
        local ok,err=queueResume()
        if not ok then table.remove(state.history);state.visited[selected.JobId]=previousVisit;state.status='cannot queue restart';errorAt('queue',err);return end
        hopPending=true;hopStarted=os.clock();state.status='joining Endless wave '..tostring(selected.Wave)
        state.teleportPending=true
        state.hopRequests=(state.hopRequests or 0)+1
        task.spawn(function()
            local success,result=pcall(function() return Rep.ServerBrowserFunc:InvokeServer('Join',{Type='Normal',ID=selected.JobId},false,false) end)
            if active() and (not success or result==false) then hopPending=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport',result) end
        end)
    end
    function state.requestHop()
        if active() and cfg.hoppingEnabled then state.manualHopRequested=true end
    end
    local function setupComponents()
        if ownedLoader then return end
        local ok,err=pcall(function() assert(loadstring(parts.loader))() end)
        if not ok then errorAt('loader',err);return end
        ownedLoader=env.SapperLoader
        if not ownedLoader or not ownedLoader.ready then errorAt('loader','Sapper loader reported component errors') end
        if env.GBGroupStrafe and env.GBGroupStrafe.destroy then env.GBGroupStrafe.destroy() end
        local good,why=pcall(function() assert(loadstring(parts.motion))() end)
        if good then
            ownedMotion=env.GBEndlessNavigation
            if ownedMotion then ownedMotion.endlessRunner=true end
            if ownedMotion then ownedMotion.activePredicate=function() return active() and not cfg.dryRun and not hopPending and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map')) end end
        else errorAt('motion',why) end
        if parts.builder then
            local built,why=pcall(function() assert(loadstring(parts.builder))() end)
            if built then
                ownedBuilder=env.GBBuilder
                if ownedBuilder then ownedBuilder.extendAlliedLines=true;ownedBuilder.snapPlacementTurn=true;ownedBuilder.requireTeamCover=not cfg.allowSoloBuilding;ownedBuilder.activePredicate=function() return active() and cfg.buildingEnabled and not cfg.dryRun and not hopPending and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map')) end end
            else errorAt('builder',why) end
        end
        if parts.care then
            local good,why=pcall(function() assert(loadstring(parts.care))() end)
            if good then
                ownedCare=env.GBTeamCare
                if ownedCare then ownedCare.activePredicate=function() return active() and cfg.teamCareEnabled and not cfg.dryRun and not hopPending and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map')) end end
            else errorAt('team care',why) end
        end
        if env.GBKillAura then
            env.GBKillAura.autoFace=false;env.GBKillAura.frontOnly=true
            env.GBKillAura.endlessFacing=function()
                return active() and not cfg.dryRun and not hopPending and not state.departureCommitted
                    and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map'))
                    and not (ownedMotion and ownedMotion.bomberEscape)
                    and not (ownedBuilder and (ownedBuilder.running or ownedBuilder.preparing))
            end
            env.GBKillAura.anticipateRunners=true;env.GBKillAura.preparationRange=30
            if ownedMobile and ownedMobile.active then env.GBKillAura.animations=false end
        end
        if ownedMobile and ownedMobile.active then
            if env.GBAutoRepair then env.GBAutoRepair.animations=false end
            if env.GBAutoShove then env.GBAutoShove.animations=false end
        end
        local sampleElapsed=0
        listen(RS.Heartbeat,function(dt)
            local low=ownedMobile and ownedMobile.active
            sampleElapsed+=dt;if sampleElapsed<(low and 1 or 0.2) then return end;sampleElapsed=0
            if not active() then return end
            local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local root=c and c:FindFirstChild('HumanoidRootPart')
            if not h or h.Health<=0 or not root then return end
            local n=ownedMotion;local b=ownedBuilder;local a=env.GBKillAura
            local v=root.AssemblyLinearVelocity;local position=root.Position
            local sample={time=os.clock(),health=h.Health,position={x=position.X,y=position.Y,z=position.Z},
                speed=math.sqrt(v.X*v.X+v.Z*v.Z),navigation=n and n.status,nearby=n and n.nearby,
                nearest=n and type(n.nearest)=='number' and n.nearest<math.huge and n.nearest or nil,focus=n and n.focusType,input=n and n.inputThrottle,
                tool=c:FindFirstChildOfClass('Tool') and c:FindFirstChildOfClass('Tool').Name,
                afk=player:GetAttribute('AFKDetected')==true,beenHit=c:GetAttribute('BeenHit')==true,
                building=b and b.status,working=b and b.running,attacking=a and a.status,threats=n and table.clone(n.threatTypes or {})}
            state.lifeSamples=state.lifeSamples or {};state.lifeSamples[#state.lifeSamples+1]=sample
            if #state.lifeSamples>(low and 4 or 20) then table.remove(state.lifeSamples,1) end
        end)
    end
    local function joinAndEquip()
        local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
        local actualClass=c and c:GetAttribute('CurrentClass')
        state.actualClass=actualClass
        if actualClass=='Sapper' and h and h.Health>0 then state.pendingSapper=false;state.spawnState='Alive as Sapper' end
        if h and h.Health>0 then
            cycleRequested=true
            state.pendingSapper=false
        end
        if cfg.autoJoin and not (cfg.hoppingEnabled and state.departureCommitted)
            and (not c or (h and h.Health<=0)) and not cycleRequested
            and os.clock()-lastJoin>20 and not cfg.dryRun then
            local remotes=Rep:FindFirstChild('Remotes')
            local join=remotes and remotes:FindFirstChild('JoinMatch')
            local events=Rep:FindFirstChild('Events');local regiment=events and events:FindFirstChild('Regiment')
            local change=regiment and regiment:FindFirstChild('ChangeClass')
            if join and (cfg.preferredClass~='Sapper' or change) then
                -- Claim the cycle before firing; CharacterAdded must not reopen it.
                cycleRequested=true
                lastJoin=os.clock()
                state.pendingSapper=cfg.preferredClass=='Sapper'
                join:FireServer()
                state.spawnRequests=(state.spawnRequests or 0)+1
                logRequest('JoinMatch',cfg.preferredClass)
                if cfg.preferredClass=='Sapper' then
                    change:FireServer('Sapper',player:GetAttribute('Regiment') or 1,player:GetAttribute('Country') or 'French','Infantry')
                    lastClassRequest=os.clock()
                    state.classRequests=(state.classRequests or 0)+1
                    logRequest('ChangeClass','Sapper')
                    state.spawnState='Sapper requested; waiting for server spawn'
                end
            end
        end
        if cfg.autoEquip and not (ownedCare and ownedCare.shouldHold()) and not (ownedBuilder and (ownedBuilder.running or ownedBuilder.preparing or (ownedBuilder.keepingHammer and ownedBuilder.readyToHoldHammer()))) and h and h.Health>0 and os.clock()-lastEquip>2 and not cfg.dryRun then
            local values=c:FindFirstChild('UserStates');local grabbed=values and values:FindFirstChild('Grabbed');local pin=values and values:FindFirstChild('Pin')
            if grabbed and grabbed.Value>0 or pin and pin.Value~='None' then return end
            lastEquip=os.clock()
            local current=c:FindFirstChildOfClass('Tool')
            if current and current:FindFirstChild('Configuration') and current.Configuration:GetAttribute('Damage') then return end
            local backpack=player:FindFirstChildOfClass('Backpack')
            for _,tool in ipairs(backpack and backpack:GetChildren() or {}) do
                local config=tool:FindFirstChild('Configuration')
                if tool:IsA('Tool') and config and type(config:GetAttribute('Damage'))=='number' and config:GetAttribute('LimitRange') then h:EquipTool(tool);break end
            end
        end
    end
    local function bindLife(character)
        for _,c in ipairs(lifeConnections) do c:Disconnect() end
        table.clear(lifeConnections)
        local initialHuman=character:FindFirstChildOfClass('Humanoid')
        if not initialHuman or initialHuman.Health>0 then cycleRequested=true end
        state.pendingSapper=false
        state.lifeSamples={}
        local lifeStarted=os.clock()
        local deathHandled=false
        releasePath()
        task.spawn(function()
            local h=character:FindFirstChildOfClass('Humanoid') or character:WaitForChild('Humanoid',10)
            if not h or not active() or player.Character~=character then return end
            lifeConnections[#lifeConnections+1]=h.Died:Connect(function()
                if deathHandled or not active() or player.Character~=character then return end
                deathHandled=true
                local n=ownedMotion;local b=ownedBuilder;local a=env.GBKillAura
                local root=character:FindFirstChild('HumanoidRootPart');local position=root and root.Position
                local entry={time=os.time(),jobId=game.JobId,map=workspace:GetAttribute('Map'),wave=readRound(),health=h.Health,
                    position=position and {x=position.X,y=position.Y,z=position.Z},navigation=n and n.status,
                    nearby=n and n.nearby,focus=n and n.focusType,building=b and b.status,
                    working=b and b.running,attacking=a and a.status,damage={},samples=table.clone(state.lifeSamples or {})}
                local history=n and n.damageHistory or {}
                for i=math.max(1,#history-3),#history do
                    local damage=history[i]
                    if damage.time and damage.time>=lifeStarted then
                        entry.damage[#entry.damage+1]={before=damage.before,after=damage.after,status=damage.status,
                            nearby=damage.nearby,focus=damage.focus,building=damage.building,attacking=damage.attacking,lastReject=damage.lastReject}
                    end
                end
                state.deathHistory[#state.deathHistory+1]=entry
                if #state.deathHistory>8 then table.remove(state.deathHistory,1) end
                state.deaths=state.deaths+1;state.pendingSapper=true
                state.spawnState='dead; Sapper selection will be requested again'
                cycleRequested=false;releasePath()
            end)
        end)
    end
    task.spawn(function()
        if not game:IsLoaded() then game.Loaded:Wait() end
        -- Auto-execute safety: only touch mobile settings or game APIs once
        -- this is actually Blackpowder. Unrelated games exit with no changes.
        local browser=Rep:WaitForChild('ServerBrowserEvent',15)
        if not browser then state.destroy();state.status='not Blackpowder; stopped';return end
        if not active() then return end
        setupOptionalRuntime()
        listen(player.CharacterAdded,bindLife)
        listen(player.OnTeleport,function(teleportState)
            if teleportState==Enum.TeleportState.Started and active() then
                local ok,err=queueResume()
                if not ok then errorAt('queue',err) end
            end
        end)
        if player.Character then bindLife(player.Character) end
        listen(browser.OnClientEvent,function(kind,data)
            if kind=='ReturnListing' and type(data)=='table' then lastRows=data;lastRowsAt=os.clock();refreshPending=false;state.listedServers=#data end
            if kind=='TeleFailCallback' then hopPending=false;resumeQueued=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport','server rejected join') end
        end)
        listen(Teleport.TeleportInitFailed,function(who,result,message)
            if who==player then hopPending=false;resumeQueued=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport',tostring(result)..': '..tostring(message)) end
        end)
        state.visited[game.JobId]=os.time()
        if cfg.hoppingEnabled then refresh() end
        while active() do
            local ok,err=pcall(function()
                local mode=workspace:GetAttribute('Gamemode');local map=workspace:GetAttribute('Map');local wave=readRound()
                state.mode=mode;state.wave=wave
                if state.telemetry then state.telemetry.tick() end
                local rewardCharacter=player.Character
                local rewardHuman=rewardCharacter and rewardCharacter:FindFirstChildOfClass('Humanoid')
                local stats=player:FindFirstChild('leaderstats')
                local francs=stats and stats:FindFirstChild('Francs')
                local lifeId
                if rewardCharacter then
                    local ok,id=pcall(function() return rewardCharacter:GetDebugId() end)
                    lifeId=ok and id or (tostring(rewardCharacter)..':'..tostring(state.deaths))
                end
                local plannedHop=state.departureCommitted or state.manualHopRequested
                -- Preserve an eligible dead life's departure before a new
                -- character resets the payout state in observeRewards.
                if cfg.hoppingEnabled and plannedHop then
                    local ready,reason=Policy.rewardDeparture(state.rewardProgress,true,os.clock())
                    if ready then state.departureCommitted=true;state.departureCommitReason=reason end
                end
                Policy.observeRewards(state.rewardProgress,wave,
                    francs and francs.Value,rewardHuman~=nil and rewardHuman.Health>0,os.clock(),lifeId)
                local members=Players:GetPlayers();local living=0
                for _,mate in members do
                    local mc=mate~=player and mate.Character;local mh=mc and mc:FindFirstChildOfClass('Humanoid')
                    if mh and mh.Health>0 and (player.Neutral or mate.Team==player.Team) then living+=1 end
                end
                state.livingTeammates=living
                local rewardReady,rewardReason=Policy.rewardDeparture(state.rewardProgress,plannedHop,os.clock())
                if cfg.hoppingEnabled and plannedHop and rewardReady then state.departureCommitted=true;state.departureCommitReason=rewardReason end
                if state.departureCommitted then rewardReady=true;rewardReason=state.departureCommitReason end
                state.rewardStatus=rewardReason

                state.playerCount=#members
                local populationReady
                state.lowPopulationSince,populationReady=Policy.populationStatus(state.playerCount,cfg.minPlayers,state.lowPopulationSince,os.clock(),cfg.populationGrace)
                for id,time in pairs(state.visited) do if os.time()-time>cfg.visitCooldown*2 then state.visited[id]=nil end end
                if hopPending and os.clock()-hopStarted>45 then hopPending=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport','join timed out') end
                if cfg.hoppingEnabled and os.clock()-lastRequest>cfg.refreshSeconds then refresh() end
                manageIdle(cfg.manageIdle and not cfg.dryRun and mode=='Endless' and Policy.allowedMap(map))
                if cfg.hoppingEnabled and mode and Policy.needsHop(mode,nil,cfg.hopWave,map) then state.departureReason='Unsupported map or mode';tryHop()
                elseif mode=='Endless' and Policy.allowedMap(map) then
                    state.status=cfg.dryRun and 'dry-run Endless monitor' or 'running Endless'
                    if not cfg.dryRun and player:GetAttribute('AssetsLoaded') then
                        if player:GetAttribute('AFKDetected') and os.clock()-lastActivityResume>15 then
                            local remotes=Rep:FindFirstChild('Remotes')
                            local resume=remotes and remotes:FindFirstChild('OnAFKSignalReceived')
                            if resume then
                                -- Same resume message as the game's normal InputBegan handler.
                                resume:FireServer(true);lastActivityResume=os.clock()
                                state.activityResumes=(state.activityResumes or 0)+1
                            end
                        end
                        setupComponents();joinAndEquip()
                        state.motionStatus=ownedMotion and ownedMotion.status
                        if cfg.buildingEnabled and ownedBuilder and not (ownedCare and (ownedCare.isReceivingHeal() or ownedCare.shouldHold())) then
                            ownedBuilder.consider({allowSolo=cfg.allowSoloBuilding,atTeamAnchor=ownedMotion and (ownedMotion.atTeamAnchor or ownedMotion.status=='holding with team')})
                            state.buildingStatus=ownedBuilder.status
                        end
                        state.teamCareStatus=ownedCare and ownedCare.status
                        local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
                        if not h or h.Health<=0 then state.status='waiting for allowed spawn window' end
                    end
                    if cfg.hoppingEnabled and populationReady then state.departureReason='Sustained low population';tryHop()
                    elseif cfg.hoppingEnabled and plannedHop then
                        if rewardReady then state.departureReason=rewardReason;tryHop()
                        else state.status=rewardReason end
                    end
                else state.status='waiting for game mode' end
            end)
            if not ok then errorAt('loop',err) end
            task.wait(1)
        end
    end)
    return state
end
]====]
-- END PART endless_runtime.luau
local env=(type(getgenv)=='function' and getgenv()) or _G
local carry=env.__GBEndlessResume
env.__GBEndlessResume=nil
return assert(loadstring(parts.runtime))()(parts,carry)
