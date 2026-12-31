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
