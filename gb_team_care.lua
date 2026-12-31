-- Normal surgeon offers and callouts; no health or restraint values are changed.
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
