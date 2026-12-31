-- Single movement owner: strategic routes plus predictive local avoidance.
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
