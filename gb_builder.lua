-- Short construction bursts. The Endless controller schedules automatic work.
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
