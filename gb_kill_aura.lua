-- Kiara: configuration-driven melee aura with optional weapon swing animations.
-- Refresh targets at dispatch; leave character orientation alone by default.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBKillAura then env.GBKillAura.destroy() end
local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local player = Players.LocalPlayer
local state = {enabled=true, version='2.5', revision='shared-rendered-target-facing', range=11, allowBackpack=false, maxTargets=3, autoFace=false,
    respectWeaponRange=false, frontOnly=true, hitDelay=0.1, recoveryMargin=0.35,
    headshots=true, avoidBombers=true, headshotRequests=0, animations=true, animationSpeedScale=1, swingAnimations=0,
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
local function animateSwing(tool,fallback,followSelection,prepareDuration)
    if rotationBlocked(player.Character) then return fallback end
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
    local controller=animationController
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
        local zombies=workspace:FindFirstChild('Zombies')
        if not zombies then guard.suspend();state.status='No zombies';return end
        local limit=number(state.range,11,0,30)
        if state.respectWeaponRange then limit=math.min(limit,number(config:GetAttribute('LimitRange'),6,0,30)) end
        local function live()
            return state.enabled and env.GBKillAura==state and player.Character==character
                and humanoid.Health>0 and root.Parent==character and config.Parent==tool
                and (tool.Parent==character or (state.allowBackpack and tool.Parent==backpack))
        end
        local ignore={character,zombies,workspace.CurrentCamera}
        for _,agent in ipairs(zombies:GetChildren()) do
            local ref=agent:FindFirstChild('ClientRef')
            if ref and ref.Value then ignore[#ignore+1]=ref.Value end
        end
        for _,mate in ipairs(Players:GetPlayers()) do
            if mate.Character then ignore[#ignore+1]=mate.Character end
        end
        local sight=RaycastParams.new();sight.FilterType=Enum.RaycastFilterType.Exclude
        sight.FilterDescendantsInstances=ignore;sight.IgnoreWater=true
        local function target(agent,preferredPart,searchLimit,forFacing)
            if not live() or agent.Parent~=zombies or agent:HasTag('Invincible') then return end
            -- Never let the aura detonate the bomber the player is baiting.
            local kind=agent:GetAttribute('Type')
            if state.avoidBombers and (kind=='Barrel' or kind=='Bomber' or agent:HasTag('Bomber')) then return end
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
                if workspace:Raycast(origin,part.Position-origin,sight) then return end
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
        if #candidates==0 then state.status=state.facingPart and 'Waiting to face target' or 'Waiting for nearby zombie';return end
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
