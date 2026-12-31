local C=require('../navigation_core')
local mates={{x=0,z=0},{x=5,z=0},{x=50,z=0}}
local clustered=C.teamScore(8,0,mates,{}, {},8,0)
local lone=C.teamScore(50,0,mates,{}, {},8,0)
assert(clustered>lone,'prefer teammate cluster to isolated teammate')
assert(C.teamScore(8,0,mates,{{x=8,z=2}}, {},8,0)>clustered,'existing barricades improve a safe team anchor')
assert(C.teamScore(8,0,mates,{},{{kind='Barrel',x=8,z=0,radius=18}},8,0)==nil,'bomber invalidates a team anchor')
assert(C.teamScore(8,0,mates,{},{{kind='Fire',x=8,z=0,radius=6}},8,0)==nil,'fire invalidates a team anchor')
assert(C.teamScore(8,0,{}, {},{},8,0)==nil,'no invented teammates in solo tests')
-- Measured R6 root-to-ground distance is ~3, despite HipHeight=0.
-- Floor continuity must use actual ground, independent of root height.
assert(C.floorOK(100,100.01,1))
assert(C.floorOK(100,102,0.9))
assert(not C.floorOK(100,94,1),'reject a ledge')
assert(not C.floorOK(100,100,0.4),'reject a steep landing')
assert(C.isStuck(0.1,1,false) and not C.isStuck(0.1,1,true))
assert(not C.isStuck(4,1,false) and not C.isStuck(0.1,0.2,false))
assert(C.waypointReached(1,0.2))
assert(not C.waypointReached(1,4),'do not skip to the floor above at the same XY')
local x,z=C.turnToward(1,0,-1,0,math.rad(15))
assert(x>0.96 and math.abs(z)<0.27,'limit a 180-degree turn instead of snapping')
assert(C.supportPath(0,0,1,0,4,0.85,100,function() return 100,1 end))
assert(not C.supportPath(0,0,1,0,4,0.85,100,function(x) if x>2 then return nil end;return 100,1 end),'brake before cliff')
assert(not C.supportPath(0,0,1,0,4,0.85,100,function(x) if x>1.1 and x<1.7 then return nil end;return 100,1 end),'detect a gap between old sparse samples')
assert(not C.supportPath(0,0,1,0,4,0.85,100,function(_,z) if z>0.5 then return nil end;return 100,1 end),'check outer foot, not only center ray')
assert(C.supportPath(0,0,1,0,4,0.85,100,function(x) return 100-x*0.3,0.95 end),'allow supported gradual downhill')
assert(C.profile('Barrel','',true).radius>C.profile('Barrel','',false).radius)
assert(not C.profile('Igniter','').chase and not C.profile('Fast','').chase)
assert(C.attackPriority('Fast',11)>C.attackPriority('Normal',3),'face an incoming runner before a nearby shambler')
assert(C.attackPriority('Fast',23)>0,'notice runner before it reaches weapon distance')
assert(C.attackPriority('Barrel',3)==nil,'never aim the automatic melee at a bomber')
assert(C.profile('Cuirassier','Charge').cap>C.profile('Normal','').cap)
local fire={x=0,z=0,halfX=3,halfZ=15,radius=2.5,axisX=1,axisZ=0}
assert(C.margin(fire,8,0)>0,'beside a narrow fire rectangle can be outside its hazard')
assert(C.margin(fire,0,10)<0,'inside the long fire rectangle is hazardous')
fire.kind='Fire'
assert(C.hazardWorsens({fire},8,0,-1,0,13.75),'catch a smoothed steering arc into fire')
assert(not C.hazardWorsens({fire},8,0,1,0,13.75),'permit escape away from fire')
local function best(enemies,gx,gz) return C.rank(0,0,13.75,enemies,gx,gz,0,0)[1] end
local open=best({},25,0)
assert(open.x>0.9 and open.throttle==1,'move toward an open goal')
local bomber=best({{x=9,z=0,radius=18,weight=10}},25,0)
assert(bomber.x<0,'escape bomber even when combat goal is ahead')
local corner=best({{kind='Barrel',x=9,z=0,radius=18,weight=10},{kind='Sapper',x=-5,z=4,radius=7,weight=4},{kind='Cuirassier',x=-5,z=-4,radius=8,weight=4}},25,0)
assert(corner.x<0 and corner.throttle==1,'accept melee risk to escape an imminent bomber instead of hesitating')
local crossed=best({{x=5,z=0,radius=4.5,weight=2},{x=-4,z=5,vx=12,vz=-5,radius=8,weight=5}},10,0)
assert(crossed.risk<100,'all-nearby crossing runner changes the selected lane')
local side=best({{x=2,z=0,radius=4.5,weight=2},{x=0,z=3,radius=4.5,weight=2}},15,15)
assert(side.x<0 and side.z<0,'escape away from both surrounding threats')
local avoid={}
avoid[0]=1000
assert(C.rank(0,0,13.75,{},25,0,0,0,avoid)[1].heading~=0,'stuck sector must be avoided')
for _,v in ipairs(C.rank(0,0,13.75,{},0,0,0,0)) do
    assert(v.score==v.score and math.abs(v.x*v.x+v.z*v.z-1)<1e-6)
end
print('Navigation floor, threat prediction, movement and stuck recovery checks passed')

for _,candidate in ipairs(C.rank(0,0,16,{{kind='Fast',x=20,z=0,radius=8,weight=5,vx=-25,vz=0}},5,5,0,0,nil,true)) do
    assert(candidate.throttle==1,'urgent movement must not select a slow candidate')
end

assert(C.attackPriority('Fast',40)>0,'face approaching runner before it reaches preparation distance')
assert(C.attackPriority('Normal',3)>C.attackPriority('Fast',30),'clear immediate grab threat before distant runner')

assert(C.crowded({{x=14,z=0,radius=4.5},{x=0,z=14,radius=4.5},{x=-14,z=0,radius=4.5}},0,0),'leave closing crowd before grab range')
assert(not C.crowded({{x=40,z=0,radius=4.5},{x=0,z=40,radius=4.5},{x=-40,z=0,radius=4.5}},0,0),'distant crowd does not force emergency')

assert(C.movementThrottle(1,-1,true)==1,'urgent reversal must not reduce movement to 15 percent')
assert(C.movementThrottle(0.65,-1,true)==1,'urgent turns retain default Humanoid movement rate')
assert(C.movementThrottle(1,-1,false)==1,'quiet turns retain default Humanoid movement rate')

assert(not C.teamArrived(1,10),'upstairs teammate is not a basement arrival')
assert(C.teamArrived(2,1),'nearby teammate on same floor is an arrival')
assert(C.attackPriority('Normal',8,true)>C.attackPriority('Fast',20),'nearby rescue outranks distant runner facing')
assert(C.attackPriority('Normal',2)>C.attackPriority('Normal',8,true),'immediate self-defense still outranks rescue')
assert(C.attackPriority('Barrel',2,true)==nil,'rescue never targets a bomber')

local occupied=C.profile('Fast','Tackle',false,false)
assert(occupied.chase and occupied.radius<6 and occupied.weight<4,'occupied runner allows a nearby rescue approach')
assert(not C.profile('Fast','Charge',false,false).chase,'charging runner still triggers avoidance')
assert(C.profile('Barrel','Grab',false,false).radius>=18,'bomber hazard is never reduced by an occupied phase')

assert(C.blockerName(2.5)==nil and C.blockerName(nil)==nil,'footprint distance is not an instance blocker')
