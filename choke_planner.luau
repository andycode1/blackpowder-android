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
