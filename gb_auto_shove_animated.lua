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
