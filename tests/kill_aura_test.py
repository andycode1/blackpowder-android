"""Target refresh, visibility, cancellation and no-turn behavior in a small runtime model."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
setup = r'''
for _,z in ipairs(zombies:GetChildren()) do z:Destroy() end
local oldIndex=vectorMeta.__index
vectorMeta.__index=function(v,k)
    if k=='Unit' then return vector(v.X/v.Magnitude,v.Y/v.Magnitude,v.Z/v.Magnitude) end
    return oldIndex(v,k)
end
vectorMeta.__mul=function(v,n) return vector(v.X*n,v.Y*n,v.Z*n) end
vectorMeta.__unm=function(v) return vector(-v.X,-v.Y,-v.Z) end
local workspace=Workspace
local RaycastParams={new=function() return {} end}
local character=new('Model','Character',Workspace)
player.Character=character
local human=new('Humanoid','Humanoid',character);human.Health=100
local rootPart=new('Part','HumanoidRootPart',character);rootPart.Position=vector(0,0,0)
local backpack=new('Backpack','Backpack',player)
local tool=new('Tool','Sword',character)
local config=new('Configuration','Configuration',tool)
for k,v in pairs({Damage=30,LimitRange=6,PrepareTime=0.15,DealTime=0.3,SwingTime=0.55}) do config:SetAttribute(k,v) end
new('Configuration','Up',config)
local remote=new('RemoteEvent','RemoteEvent',tool)
local calls={}
function remote:FireServer(...) calls[#calls+1]=table.pack(...) end
function methods:HasTag(tag) return self:GetAttribute(tag)==true end
local function enemy(distance)
    local agent,health=zombie('Normal',distance)
    local body=new('Model','Body',camera)
    local part=new('Part','Torso',body);part.Position=vector(0,0,distance)
    local ref=new('ObjectValue','ClientRef',agent);ref.Value=body
    return agent,part,health
end
local first,part,health=enemy(4)
local wall=new('Part','Wall',Workspace)
local blocked=false
local blockHead=false
function Workspace:Raycast(_,direction,params)
    if blocked or (blockHead and direction.Y>1) then return {Instance=wall} end
    local body=part.Parent
    if not table.find(params.FilterDescendantsInstances,body) and not table.find(params.FilterDescendantsInstances,camera) then return {Instance=part} end
    return nil
end
local pending={}
local waits={}
local task={}
function task.spawn(fn)
    local co=coroutine.create(fn)
    local ok,err=coroutine.resume(co);assert(ok,err)
    if coroutine.status(co)~='dead' then pending[#pending+1]=co end
end
function task.wait(duration) waits[#waits+1]=duration;coroutine.yield() end
function task.delay(_,fn) task.spawn(function() task.wait(0);fn() end) end
local function resume()
    local list=pending;pending={}
    for _,co in ipairs(list) do
        local ok,err=coroutine.resume(co);assert(ok,err)
        if coroutine.status(co)~='dead' then pending[#pending+1]=co end
    end
end
local function hits()
    local r={} for _,c in ipairs(calls) do if c[1]=='HitZombieZM' then r[#r+1]=c end end return r
end
local function finish() for _=1,5 do resume() end end
local loadAura
local function start() calls={};loadAura();RunService:Frame();return env.GBKillAura end
'''
checks = r'''
local originalFrame=rootPart.CFrame
local s=start()
assert(not s.autoFace,'must not turn by default')
-- Move the existing target and introduce a new target during preparation.
part.Position=vector(3,0,4)
local second,secondPart=enemy(3)
resume() -- swing
assert(waits[#waits]==0.1,"first contact must use the normal controller timing, not DealTime")
part.Position=vector(4,0,3)
resume() -- hit
local sent=hits()
assert(#sent==2,'new targets and zombies behind rendered bodies must be eligible in the same batch')
local found=false
for _,c in ipairs(sent) do
    if c[2]==first then assert(c[3]==part.Position,'hit must use latest moving position');found=true end
end
assert(found and rootPart.CFrame==originalFrame,'group hits do not rotate character')
finish()
s=start();resume();part.Position=vector(0,0,50);secondPart.Position=vector(0,0,50);resume()
assert(#hits()==0,'targets moving out of range must be skipped');finish()
part.Position=vector(0,0,4)
s=start();resume();blocked=true;resume()
assert(#hits()==0,'wall appearing during swing blocks damage requests');finish();blocked=false
s=start();resume();health.Health=0;secondPart.Position=vector(0,0,50);resume()
assert(#hits()==0,'target death cancels pending hit');finish();health.Health=100
s=start();resume();s.destroy();resume()
assert(#hits()==0,'destroy cancels pending hit');finish()
s=start();resume();tool.Parent=backpack;resume()
assert(#hits()==0,'unequipping cancels pending hit');finish();tool.Parent=character
s=start();resume();human.Health=0;resume()
assert(#hits()==0,'death cancels pending hit');finish();human.Health=100
s=start();resume();local old=s;s=start();resume();resume()
assert(not old.enabled and #hits()==1,'replacement leaves only new loop able to hit');finish()
env.GBKillAura.destroy()
part.Position=vector(0,0,4)
local shield=new('ForceField','ForceField',first)
s=start();assert(#calls==0,'protected spawn zombies must not trigger swing sounds');finish()
shield:Destroy()
local phase=new('StringValue','State',first);phase.Value='Spawn'
s=start();assert(#calls==0,'spawn phase without replicated shield must also wait');finish()
phase.Value='Idle'
part.Position=vector(0,0,-4)
s=start();assert(#calls==0,'known rejected rear targets must not trigger empty swings');finish()
assert(rootPart.CFrame==originalFrame,'skipping rear targets must not turn the character')
env.GBKillAura.destroy()
part.Position=vector(0,0,4)
secondPart.Position=vector(0,0,3)
local third=enemy(5)
local fourth=enemy(6)
local fifth=enemy(7)
s=start();resume();resume()
local batch=hits()
assert(#batch==3 and s.targetCap==3,'batch must respect the observed/configured cleave cap')
finish()
assert(s.lastDamagedTargets==0,'requests without health changes must not be reported as damage')
RunService:Frame();resume();resume()
batch=hits()
local unique={}
for _,call in ipairs(batch) do unique[call[2]]=true end
local count=0 for _ in pairs(unique) do count+=1 end
assert(#batch==6 and count==5,'subsequent swings rotate through the whole larger group')
finish();env.GBKillAura.destroy()
local head=new('Part','Head',part.Parent);head.Position=vector(0,2,4)
local bomber,bomberTorso=enemy(2);bomber:SetAttribute('Type','Barrel')
local bomberHead=new('Part','Head',bomberTorso.Parent);bomberHead.Position=vector(0,2,2)
s=start();resume();head.Position=vector(1,2,4);resume()
local headSeen=false
for _,call in ipairs(hits()) do
    assert(call[2]~=bomber,'a bomber mixed into a group must never receive an aura hit')
    if call[2]==first then
        assert(call[3]==head.Position and call[4]==true and call[6]=='Head','head position, flag and part name must agree')
        headSeen=true
    end
end
assert(headSeen and s.headshotRequests==1,'headshot requests use the current head position')
finish()
third:Destroy();fourth:Destroy();fifth:Destroy();secondPart.Position=vector(0,0,50)
s=start();resume();first:SetAttribute('Type','Barrel');resume()
assert(#hits()==0,'a target becoming a bomber during preparation must be rejected at dispatch');finish()
s=start();assert(#calls==0,'bombers alone must not trigger preparation or swing sounds');finish()
first:SetAttribute('Type','Normal');head.Position=vector(0,2,4)
s=start();blockHead=true;resume();resume()
assert(#hits()==1 and hits()[1][4]==false and hits()[1][6]=='Torso','occluded head falls back to visible torso without claiming a headshot')
finish();blockHead=false
s=start();s.headshots=false;resume();resume()
assert(#hits()==1 and hits()[1][4]==false and hits()[1][6]=='Torso','head targeting can be disabled independently of bomber protection')
finish();env.GBKillAura.destroy()
print('kill aura behavior checks passed')
'''
with tempfile.TemporaryDirectory(prefix='kiara-tests-') as directory:
    runner=Path(directory)/'behavior.luau'
    runner.write_text((root/'tests/runtime_mock.luau').read_text()+setup+'\nloadAura=function()\n'+(root/'gb_kill_aura.lua').read_text()+'\nend\n'+checks)
    subprocess.run(['luau',str(runner)],check=True)
