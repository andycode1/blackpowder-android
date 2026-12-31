"""Exercise real builder safety, repair bursts, equipment handoff and team gating."""
from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parent.parent
fixture=r'''
local now=0
local os={clock=function() return now end}
local env={}
local function getgenv() return env end
local vector
local mt={__sub=function(a,b) return vector(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end,
__add=function(a,b) return vector(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end,
__unm=function(a) return vector(-a.X,-a.Y,-a.Z) end,
__mul=function(a,b) if type(a)=='number' then a,b=b,a end;return vector(a.X*b,a.Y*b,a.Z*b) end}
mt.__div=function(a,b) return vector(a.X/b,a.Y/b,a.Z/b) end
local frame
local cfmt={}
cfmt.__mul=function(a,b) return frame(a.Position+b.Position,a.yaw+b.yaw) end
frame=function(position,yaw)
 yaw=yaw or 0
 return setmetatable({Position=position,yaw=yaw,RightVector=vector(math.cos(yaw),0,-math.sin(yaw)),LookVector=vector(-math.sin(yaw),0,-math.cos(yaw)),
 ToOrientation=function() return 0,yaw,0 end,
 PointToWorldSpace=function(_,v) return position+vector(v.X*math.cos(yaw)+v.Z*math.sin(yaw),v.Y,-v.X*math.sin(yaw)+v.Z*math.cos(yaw)) end},cfmt)
end
local CFrame={new=function(v) return frame(v,0) end,Angles=function(_,y) return frame(vector(0,0,0),y) end}
CFrame.lookAt=function(at,toward) local d=toward-at;return frame(at,math.atan2(-d.X,-d.Z)) end
local RaycastParams={new=function() return {} end}
local OverlapParams={new=function() return {} end}
local Instance={new=function() return {Destroy=function() end,IsDescendantOf=function() return true end} end}
mt.__index=function(a,k)
 if k=='Unit' then return vector(a.X/a.Magnitude,a.Y/a.Magnitude,a.Z/a.Magnitude) end
 if k=='Dot' then return function(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end end
end
vector=function(x,y,z) return setmetatable({X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z)},mt) end
local Vector3={new=function(x,y,z) return vector(x,y,z) end,zero=vector(0,0,0)}
local origin=vector(0,0,0)
local signal={}
function signal:Connect(fn) self.callback=fn;self.connected=true;return {Disconnect=function() self.connected=false end} end
local Enum={Material={Air='Air'},RaycastFilterType={Include='Include',Exclude='Exclude'}}
local h={Health=100,FloorMaterial='Grass',Sit=false}
local r={Position=origin,AssemblyLinearVelocity=origin,CFrame=frame(origin,0)}
local hammer={Name='Hammer'};local axe={Name='Axe'}
local backpack={}
local pin,grab={Value='None'},{Value=0}
local values={FindFirstChild=function(_,name) return name=='Pin' and pin or grab end}
local c={HumanoidRootPart=r}
function c:FindFirstChildOfClass(k) if k=='Humanoid' then return h end end
function c:FindFirstChild(k)
 if k=='HumanoidRootPart' then return r elseif k=='UserStates' then return values
 elseif k=='Hammer' and hammer.Parent==self then return hammer elseif k=='Axe' and axe.Parent==self then return axe end
end
function backpack:FindFirstChild(k) if k=='Hammer' and hammer.Parent==self then return hammer elseif k=='Axe' and axe.Parent==self then return axe end end
function h:EquipTool(tool) hammer.Parent=backpack;axe.Parent=backpack;tool.Parent=c end
hammer.Parent=backpack;axe.Parent=c
local owner={GetPivot=function() return {Position=origin} end,GetAttribute=function() return 210 end}
local target={Name='BuildingHealth',Parent=owner,Value=21,GetAttribute=function() return 210 end}
local calls=0
hammer.RemoteEvent={FireServer=function(_,action,t) assert(action=='Repair');calls+=1;t.Value=math.min(210,t.Value+22) end}
function hammer:FindFirstChild(k) if k=='Build' then return {} end end
local hit={IsPlaying=false,Play=function() end}
local p={Character=c,Backpack=backpack,Neutral=true,UserId=99}
owner.Parent={Name='99'}
local players={p}
local controller={player=p,character=c,tool=hammer,equipped=true,animations={Hit=hit}}
local function filtergc() return {controller} end
local zombies={}
local fires={}
local buildingHealths={target}
local workspace={GetAttribute=function() return 'Test map' end,QueryDescendants=function() return {} end,Buildings={QueryDescendants=function() return buildingHealths end,GetChildren=function() return {} end}}
function workspace:FindFirstChild(k) if k=='Zombies' then return {GetChildren=function() return zombies end} end end
local game={ReplicatedStorage={FindFirstChild=function() end},CollectionService={GetTagged=function() return fires end},Players={GetPlayers=function() return players end}}
game.ReplicatedStorage.GameStates={Gameplay={UnlimitedBuilds={Value=false}}}
local fuseSignal={}
function fuseSignal:Connect(fn) self.callback=fn;self.connected=true;return {Disconnect=function() self.connected=false end} end
local fuse={Event=fuseSignal,IsA=function(_,class) return class=='BindableEvent' end}
game.ReplicatedStorage.FindFirstChild=function(_,name)
 if name=='Events' then return {FindFirstChild=function(_,name)
  if name=='InstructorEvents' then return {FindFirstChild=function(_,name) if name=='BomberFuseLit' then return fuse end end} end
 end} end
end
local originalTypeof=typeof
local function typeof(value) return type(value)=='table' and value.testInstance and 'Instance' or originalTypeof(value) end
function game:GetService(k) if k=='Players' then return {LocalPlayer=p} elseif k=='RunService' then return {Heartbeat=signal} end end
local task={}
task.wait=function(t) now+=t;if task.onWait then task.onWait(t) end;return t end
task.spawn=function(fn) fn() end
local builder=(function()
'''
checks=r'''
end)()
-- Placement/equipment adapter checks use an injected certified site. The
-- real geometric rejection and planner are exercised in choke-specific tests.
local geometricValidation=builder.validateChokePlacement
builder.validateChokePlacement=function() return true end
assert(builder.chokeSupported(3,3.5,5),'supported narrow gap can begin team cover')
assert(not builder.chokeSupported(nil,3,5) and not builder.chokeSupported(8,3,5),'reject isolated end and bypass gap')
assert(not builder.chokeSupported(1,3,5),'reject wall overlapping placement footprint')
assert(builder.endsSupported(2,3.5,3.5),'both barricade ends meet nearby cover')
assert(not builder.endsSupported(2,nil,3.5) and not builder.endsSupported(2,5,3.5),'reject a bypass around an open barricade end')
local size=vector(5.4,3,3)
assert(builder.alignedExtension(frame(origin),size,frame(vector(5.7,0,0)),size),'wall end stays connected even if a ray passes through timber gaps')
assert(not builder.alignedExtension(frame(origin),size,frame(vector(7,0,0)),size),'wide bypass gap is not a meaningful extension')
assert(not builder.alignedExtension(frame(origin),size,frame(vector(5.7,0,2)),size),'staggered decorative row does not close the wall')
assert(builder.alignedExtension(frame(vector(0,2.3,0)),size,frame(vector(5.1,1.5,0)),vector(4.1,2.18,4)),
    'barricade can extend shorter stakes on the same floor despite different Bound center heights')
assert(not builder.alignedExtension(frame(vector(0,7,0)),size,frame(vector(5.1,1.5,0)),vector(4.1,2.18,4)),
    'comparing footprint bases still rejects structures on another storey')
assert(not builder.footprintsOverlap(frame(origin),size,frame(vector(5.6,0,0)),size),'adjacent barricades must fit even when broad circles overlap')
assert(builder.footprintsOverlap(frame(origin),size,frame(vector(5.2,0,0)),size),'unfinished overlapping blueprint remains blocked')
assert(builder.footprintsOverlap(frame(origin),size,frame(vector(0,0,0),math.pi/4),size),'rotated crossing walls overlap')
assert(not builder.footprintsOverlap(frame(origin),size,frame(vector(0,5,0)),size),'separate storeys do not overlap')
local ok,err=builder.resume(target);assert(ok,err)
assert(calls==4 and target.Value==109 and builder.keepingHammer and hammer.Parent==c,'short animated hammer burst')
assert(builder.swingAnimations==4)
local enemy={FindFirstChildOfClass=function() return {Health=100} end,FindFirstChild=function() return {Position=vector(10,0,0)} end}
zombies={enemy};signal.callback(.11)
assert(axe.Parent==c and not builder.keepingHammer,'nearby threat switches to axe')
local before=calls
ok=builder.resume(target);assert(not ok and calls==before,'danger prevents construction')
local fastEnemy={GetAttribute=function() return 'Fast' end,FindFirstChildOfClass=function() return {Health=100} end,FindFirstChild=function() return {Position=vector(45,0,0)} end}
zombies={fastEnemy};ok=builder.resume(target);assert(not ok and calls==before,'runner beyond old 30-stud cutoff interrupts building early')
local closingEnemy={GetAttribute=function() return 'Fast' end,FindFirstChildOfClass=function() return {Health=100} end,FindFirstChild=function() return {Position=vector(70,0,0),AssemblyLinearVelocity=vector(-30,0,0)} end}
zombies={closingEnemy};ok=builder.resume(target);assert(not ok and calls==before,'rapidly closing threat gets more than fixed cutoff distance')
zombies={}
local firePart={Position=vector(5,0,0),Size=vector(2,1,2),IsA=function() return true end,IsDescendantOf=function() return true end}
fires={firePart};ok=builder.resume(target);assert(not ok and calls==before,'tagged ground fire prevents construction')
fires={};h.Health=50;ok=builder.resume(target);assert(not ok and calls==before,'low health prevents construction')
h.Health=100;pin.Value='Runner';ok=builder.resume(target);assert(not ok and calls==before,'pin prevents construction')
pin.Value='None';r.AssemblyLinearVelocity=vector(3,0,0);ok=builder.resume(target);assert(not ok and calls==before,'movement prevents stationary work')
r.AssemblyLinearVelocity=origin
env.GBKillAura={attackInProgress=true};ok=builder.resume(target);assert(not ok and calls==before,'never interrupt active melee to construct')
h:EquipTool(hammer);builder.keepingHammer=true;zombies={enemy};signal.callback(.11)
assert(hammer.Parent==c,'equipment handoff waits for current swing')
env.GBKillAura.attackInProgress=false;signal.callback(.11);assert(axe.Parent==c,'handoff resumes after swing')
zombies={}
local body={testInstance=true,Parent={},IsA=function(_,class) return class=='PVInstance' end,GetPivot=function() return {Position=vector(20,0,0)} end}
fuseSignal.callback(body)
assert(builder.fuseHazard(origin),'observed fuse survives absence of a living zombie')
ok=builder.resume(target);assert(not ok and calls==before,'lit bomber body prevents construction')
now+=6.1;assert(not builder.fuseHazard(origin),'expired fuse does not permanently block recovery')
fuseSignal.callback(body);body.Parent=nil;assert(not builder.fuseHazard(origin),'removed fuse body clears hazard')
local holdTreatment=true
env.GBTeamCare={isReceivingHeal=function() return true end,shouldHold=function() return holdTreatment end}
h:EquipTool(hammer);builder.keepingHammer=true;signal.callback(.11)
assert(hammer.Parent==c and not builder.keepingHammer,'yield construction without swapping tools during safe treatment')
holdTreatment=false;builder.keepingHammer=true;zombies={enemy};signal.callback(.11)
assert(axe.Parent==c,'unsafe treatment marker cannot prevent emergency combat handoff')
env.GBTeamCare=nil;zombies={}
local realBuild,realResume=builder.build,builder.resume
local scheduled=0;builder.build=function() scheduled+=1;return true end;builder.resume=function() scheduled+=1;return true end
builder.consider({atTeamAnchor=true});now+=5;builder.consider({atTeamAnchor=true});assert(scheduled==0,'solo auto-building off by default')
players={p,{Character={FindFirstChildOfClass=function() return {Health=100} end,FindFirstChild=function() return {Position=vector(10,0,0)} end}}}
builder.consider({atTeamAnchor=false});now+=5;builder.consider({atTeamAnchor=false});assert(scheduled==0,'nearby team without anchor is insufficient')
builder.consider({atTeamAnchor=true});now+=4.1;builder.consider({atTeamAnchor=true});assert(scheduled==1,'quiet team anchor permits work')
-- Safe moving team approach deliberately brakes before scheduling work.
now+=7;r.AssemblyLinearVelocity=vector(3,0,0)
local heldDuringBrake=false
task.onWait=function(dt)
 if dt==0.05 then heldDuringBrake=builder.preparing and builder.shouldHold();r.AssemblyLinearVelocity=origin end
end
builder.consider({atTeamAnchor=true});task.onWait=nil
assert(heldDuringBrake and scheduled==2 and not builder.preparing,'builder stops safe team approach before starting work')
now+=7;r.AssemblyLinearVelocity=vector(3,0,0)
task.onWait=function(dt) if dt==0.05 then zombies={enemy} end end
builder.consider({atTeamAnchor=true});task.onWait=nil
assert(scheduled==2 and not builder.preparing,'danger while braking cancels construction')
zombies={};r.AssemblyLinearVelocity=origin
-- Run the real placement path: rejected forward heading, accepted alternative,
-- server confirmation, construction, then a threat arriving during a later search.
builder.build=realBuild;builder.resume=realResume;builder.requireTeamCover=false;players={p};buildingHealths={}
workspace.GetAttribute=function() return 'Test map' end
workspace.GetPartsInPart=function() return {} end
workspace.Raycast=function(_,position) return {Position=vector(position.X,0,position.Z),Normal=vector(0,1,0)} end
workspace.Blockcast=function() return nil end
local asset={GetAttribute=function() return 'BuildBarricade' end}
game.ReplicatedStorage.GameAssets={World={Buildings={FindFirstChild=function() return asset end}}}
game.ReplicatedStorage.GameStates={Gameplay={UnlimitedBuilds={Value=false}}}
owner.GetPivot=function() return {Position=vector(0,0,-4)} end
local updates,placements=0,0
controller.NoBuildZones={}
controller.Action_BuildBarricade=function()
 controller.ghostBuilding={Destroy=function() end};controller.selectedBuilding='Barricade'
 controller.ghostBox={Size=size,CFrame=frame(vector(0,1.5,-4))}
end
controller.update=function(self)
 updates+=1
 if updates>=2 then self.allowed=true;self.selectedSpot=frame(vector(0,0,-4)) end
end
controller.activate=function(self)
 assert(self.allowed and self.selectedSpot,'must use the normal checked spot')
 placements+=1;target.Value=21;buildingHealths={target}
end
controller.deactivate=function() end
ok,err=builder.build('Barricade');assert(ok,err)
assert(updates==2 and placements==1 and builder.placed==1 and builder.selectedHeading==30,'try a second physical heading and confirm placement')
assert(builder.candidateChecks==2 and #builder.placementRejections==1,'retain bounded rejection diagnostics')
buildingHealths={}
workspace.Blockcast=function(_,_,_,delta)
 if delta.Z>5.9 and math.abs(delta.X)<0.01 then return nil end
 return {Instance={}}
end
ok,err=builder.build('Barricade');assert(ok,err)
assert(placements==2,'a fully supported backwards exit permits a lane with blocked sides')
buildingHealths={}
workspace.Raycast=function(_,position,delta)
 if delta.Y==-5 and position.Z>2.5 and position.Z<3.5 then return nil end
 return {Position=vector(position.X,0,position.Z),Normal=vector(0,1,0)}
end
ok=builder.build('Barricade')
assert(not ok and placements==2,'reject an exit whose endpoint has floor but crosses an unsupported gap')
workspace.Blockcast=function() return nil end
workspace.Raycast=function(_,position) return {Position=vector(position.X,0,position.Z),Normal=vector(0,1,0)} end
buildingHealths={};updates=0
controller.update=function(self) updates+=1;self.allowed=false end
local began=now
task.onWait=function(dt) if dt==0.05 then zombies={enemy} end end
ok,err=builder.build('Barricade');task.onWait=nil
assert(not ok and placements==2 and updates==1 and now-began<1,'threat during turning aborts before any placement')
assert(axe.Parent==c and not builder.running,'threat handoff restores combat tool')
zombies={}
h:EquipTool(hammer);builder.keepingHammer=true;env.GBBuilder={}
builder.releaseHammer();assert(hammer.Parent==c,'superseded builder cannot swap a newer controller tool')
env.GBBuilder=builder
buildingHealths={}
controller.update=function(self) self.allowed=true;self.selectedSpot=frame(vector(0,0,-4)) end
builder.plannedSite={walk=r.Position+vector(0,-1,0),center=vector(0,1.5,-4),facing=vector(0,0,-1)}
local placedBefore=builder.placed
ok,err=builder.build('Barricade');assert(ok,err)
assert(builder.placed==placedBefore+1,'ordinary root-height settling must not reject an accurately reached build position')
builder.plannedSite=nil;buildingHealths={};controller.equipped=false
local equipBegan=now
task.onWait=function() if now-equipBegan>=.65 then controller.equipped=true end end
ok,err=builder.build('Barricade');task.onWait=nil;assert(ok,err)
assert(builder.equipWait>=.65,'wait for the actual Hammer controller instead of assuming equipment is ready after 0.3 seconds')
builder.failedSites={};buildingHealths={};controller.equipped=false
ok,err=builder.build('Barricade')
assert(not ok and tostring(err):find('did not become ready') and #builder.failedSites==0,
    'equipment timeout is bounded and does not blacklist a geometrically valid site')
controller.equipped=true
local heldOrigin=r.Position
target.Value=21;r.AssemblyLinearVelocity=origin
task.onWait=function(dt)
 if dt==.11 then r.Position=heldOrigin+vector(.2,0,0);r.AssemblyLinearVelocity=vector(3,0,0);assert(builder.shouldHold(),'small crowd nudge retains a safe construction hold') end
end
ok,err=builder.resume(target);task.onWait=nil;assert(ok,err)
r.Position=heldOrigin;r.AssemblyLinearVelocity=origin;target.Value=21
task.onWait=function(dt) if dt==.11 then r.Position=heldOrigin+vector(2,0,0) end end
ok,err=builder.resume(target);task.onWait=nil
assert(not ok and tostring(err):find('Moved away'),'a real displacement still interrupts work: '..tostring(err))
r.Position=heldOrigin;r.AssemblyLinearVelocity=origin
buildingHealths={};local placedBeforeOwnership=builder.placed;local activatedAt
local foreignOwner={Parent={Name='88'},GetPivot=owner.GetPivot,GetAttribute=owner.GetAttribute}
local foreign={Name='BuildingHealth',Parent=foreignOwner,Value=21,GetAttribute=target.GetAttribute}
controller.activate=function()
    activatedAt=now;target.Value=21;buildingHealths={foreign}
end
task.onWait=function() if activatedAt and now-activatedAt>=.4 then buildingHealths={foreign,target} end end
ok,err=builder.build('Barricade');task.onWait=nil;assert(ok,err)
assert(builder.placed==placedBeforeOwnership+1 and builder.lastStructure==owner,
    'nearby teammate placement cannot be mistaken for the requested owned structure')
builder.validateChokePlacement=geometricValidation;buildingHealths={}
controller.activate=function() error('open-field placement must not activate') end
ok,err=builder.build('Barricade')
assert(not ok and tostring(err):find('Not a choke'),'normal placement permission cannot override the mandatory choke check')
builder.destroy();assert(not signal.connected and not fuseSignal.connected,'destroy disconnects equipment and fuse monitors')
print('Builder placement search, footprint geometry, threat interruption, bursts, equipment handoff and team timing passed')
'''
with tempfile.TemporaryDirectory(prefix='builder-test-') as d:
    path=Path(d)/'test.luau'
    path.write_text(fixture+(root/'gb_builder.lua').read_text()+checks)
    subprocess.run(['luau',str(path)],check=True)
