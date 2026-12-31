"""Deterministic guard timing, cancellation, removal and mixed-group checks."""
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
function methods:HasTag(tag) return self:GetAttribute(tag)==true end
local workspace=Workspace
local RaycastParams={new=function() return {} end}
local character=new('Model','Character',Workspace);player.Character=character
local human=new('Humanoid','Humanoid',character);human.Health=100
local rootPart=new('Part','HumanoidRootPart',character);rootPart.Position=vector(0,0,0)
local originalFrame=rootPart.CFrame
local backpack=new('Backpack','Backpack',player)
local tool=new('Tool','Axe',character);tool:SetAttribute('MeleeType','Axe')
local config=new('Configuration','Configuration',tool)
for k,v in pairs({Damage=85,LimitRange=6,PrepareTime=0.4,DealTime=0.6,SwingTime=1.05}) do config:SetAttribute(k,v) end
new('Configuration','Up',config)
local remote=new('RemoteEvent','RemoteEvent',tool)
local calls={}
function remote:FireServer(...) calls[#calls+1]=table.pack(...) end
local wall=new('Part','Wall',Workspace)
local blocked=false
function Workspace:Raycast() return blocked and {Instance=wall} or nil end
local now=0
local os={clock=function() return now end}
local jobs={}
local task={}
local function resumeJob(co)
    local ok,delay=coroutine.resume(co);assert(ok,delay)
    if coroutine.status(co)~='dead' then jobs[#jobs+1]={co=co,at=now+(delay or 0)} end
end
function task.spawn(fn) resumeJob(coroutine.create(fn)) end
function task.wait(delay) return coroutine.yield(delay or 0) end
function task.delay(delay,fn) jobs[#jobs+1]={co=coroutine.create(fn),at=now+delay} end
local function flush()
    for _=1,1000 do
        local found
        for i,job in ipairs(jobs) do if job.at<=now+0.000001 then found=i;break end end
        if not found then return end
        local job=table.remove(jobs,found);resumeJob(job.co)
    end
    error('scheduler did not settle')
end
local function advance(duration)
    local deadline=now+duration
    while now<deadline-0.000001 do
        local dt=math.min(0.01,deadline-now);now+=dt
        flush();RunService.Heartbeat:Fire(dt);flush()
    end
end
local function spawn(kind,distance)
    local agent,health=zombie(kind,distance)
    if kind=='Cuirassier' then agent:SetAttribute('Stance',true) end
    local phase=new('StringValue','State',agent);phase.Value='Idle'
    local sword=new('StringValue','WeaponState',agent);sword.Value='None'
    local body=new('Model','Body',camera)
    local torso=new('Part','Torso',body);torso.Position=vector(0,0,distance)
    local arm=new('Part','Right Arm',body);arm.Position=vector(0.6,0,distance)
    local left=new('Part','Left Arm',body);left.Position=vector(-0.6,0,distance)
    local head=new('Part','Head',body);head.Position=vector(0,2,distance)
    local ref=new('ObjectValue','ClientRef',agent);ref.Value=body
    return {agent=agent,health=health,sword=sword,body=body,head=head}
end
local loadAura
local filtergc
local actors={}
local function reset(count,options)
    if env.GBKillAura then env.GBKillAura.destroy() end
    for _,z in ipairs(zombies:GetChildren()) do z:Destroy() end
    human.Health=100;tool.Parent=character;blocked=false;tool:SetAttribute('MeleeType','Axe')
    actors={}
    for _=1,count do actors[#actors+1]=spawn('Cuirassier',3.5) end
    calls={}
    loadAura()
    local s=env.GBKillAura
    if options then for k,v in pairs(options) do s[k]=v end end
    return s
end
local function hits()
    local out={} for _,c in ipairs(calls) do if c[1]=='HitZombieZM' then out[#out+1]=c end end return out
end
local function swings()
    local out={} for _,c in ipairs(calls) do if c[1]=='Swing' then out[#out+1]=c end end return out
end
'''
checks = r'''
local s=reset(3)
advance(0.65)
assert(s.cuirassierActive and #swings()==0,'guard prepares and waits instead of consuming a normal swing')
for _,a in ipairs(actors) do a.sword.Value='Swing' end
assert(#swings()==1 and swings()[1][2]=='Side','one side swing meets the simultaneous group')
assert(#hits()==3,'each sword attacker receives one contact in that swing')
for _,call in ipairs(hits()) do assert(call[6]=='Right Arm' and call[8]=='Left','guard uses the matching side direction and arm') end
for _,a in ipairs(actors) do a.sword.Value='Parry' end
assert(s.cuirassierParries==3,'parry counts require replicated outcomes')
advance(0.3)
assert(#hits()==3,'do not waste recovery hits while parry blocks damage')
assert(rootPart.CFrame==originalFrame,'guard does not move or turn the character')

s=reset(3);advance(0.65)
actors[1].sword.Value='Swing';advance(0.2)
actors[2].sword.Value='Swing';advance(0.2)
actors[3].sword.Value='Swing'
assert(#swings()==1 and #hits()==3,'staggered sword attacks reuse the active swing instead of waiting for cooldown')
actors[1].sword.Value='None';actors[1].sword.Value='Swing'
assert(#hits()==3,'duplicate state notifications cannot consume another contact')

s=reset(3);advance(0.65)
actors[1].sword.Value='Thrust';advance(0.05)
actors[1].head.Position=vector(1,2,3.5)
actors[1].sword.Value='None';advance(0.09)
assert(#hits()==0,'thrust counter allows the head pose to open')
advance(0.03)
assert(#hits()==1 and hits()[1][4] and hits()[1][6]=='Head','counter survives the short hit phase returning to None')
assert(hits()[1][3]==actors[1].head.Position and hits()[1][8]=='Up','counter uses a fresh head and its actual swing direction')
local cachedHealth=actors[1].health
actors[1].agent.Parent=nil;advance(0.15)
assert(cachedHealth.Health==100 and s.cuirassierRemovals==1 and s.observedRemovals==1,'removal is recorded even without a final zero-health replication')

s=reset(1);advance(0.65)
local far=spawn('Cuirassier',50);advance(0.12)
far.sword.Value='Thrust';advance(0.3)
assert(#swings()==0 and #hits()==0,'an unrelated distant thrust must not consume the nearby guard')
s=reset(1);advance(0.65)
actors[1].sword.Value='Thrust';blocked=true;advance(0.3)
assert(#swings()==0 and #hits()==0,'a blocked counter must not consume the prepared guard')
s=reset(1);advance(0.65)
actors[1].sword.Value='Thrust';advance(0.05);actors[1].sword.Value='Prepare';advance(0.3)
assert(#hits()==0,'a new attack generation cancels the old thrust counter')
s=reset(1);advance(0.65)
actors[1].sword.Value='Thrust';human.Health=0;advance(0.3)
assert(#hits()==0 and not s.cuirassierActive,'death cancels queued counters and suspends guard')
s=reset(1);advance(0.65)
actors[1].sword.Value='Thrust';tool.Parent=backpack;advance(0.3)
assert(#hits()==0 and not s.cuirassierActive,'unequipping invalidates the pending guard')
s=reset(1);advance(0.65)
actors[1].sword.Value='Thrust';s.destroy();advance(0.3)
assert(#hits()==0,'destroy cancels the delayed thrust contact')
s=reset(1);advance(0.65)
actors[1].sword.Value='Thrust';local old=s;loadAura();advance(0.3)
assert(not old.enabled and #hits()==0,'replacement disconnects the old state and cancels its timers')
s=reset(1);advance(0.65);blocked=true;actors[1].sword.Value='Swing'
assert(#hits()==0 and #swings()==0,'new wall obstruction blocks the reaction before consuming a swing')

s=reset(1)
local n1=spawn('Normal',2);local n2=spawn('Normal',3);local bomb=spawn('Barrel',2)
advance(0.65);actors[1].sword.Value='Swing';advance(0.12)
assert(#swings()==1 and #hits()==3,'ordinary head hits share the attack when guard has spare slots')
local normalHeads=0
for _,call in ipairs(hits()) do
    assert(call[2]~=bomb.agent,'mixed guard never targets a bomber')
    if call[2]==n1.agent or call[2]==n2.agent then assert(call[4] and call[6]=='Head');normalHeads+=1 end
end
assert(normalHeads==2,'normal head targeting remains enabled during the duel')
s=reset(3);spawn('Normal',2);spawn('Normal',3);spawn('Normal',4)
advance(0.8)
local ordinary=0
for _,call in ipairs(hits()) do if call[2]:GetAttribute('Type')=='Normal' then ordinary+=1 end end
assert(#hits()==3 and ordinary==3,'close grab threats are cleared without waiting for a cuirassier swing')

s=reset(1);filtergc=function() error('unsupported executor lookup') end;advance(0.65)
actors[1].sword.Value='Swing'
assert(#hits()==1 and not s.lastError,'failed optional controller lookup falls back safely for Axe')
filtergc=nil
s=reset(1);actors[1].agent:SetAttribute('Stance',false);advance(0.9)
assert(#swings()==1 and swings()[1][2]=='Over' and #hits()==1 and hits()[1][6]=='Head','an unengaged cuirassier gets an exposed-head attack instead of an indefinite guard wait')
s=reset(1,{cuirassierCombat=false});advance(1)
assert(not s.cuirassierActive and #hits()>0 and swings()[1][2]=='Over','opt-out retains ordinary aura attacks')
s=reset(1);tool:SetAttribute('MeleeType','Spear');advance(1)
assert(not s.cuirassierActive and #hits()>0,'unsupported side-swing weapons retain the ordinary attack path')
env.GBKillAura.destroy()
print('cuirassier guard checks passed')
'''
with tempfile.TemporaryDirectory(prefix='kiara-cuir-tests-') as directory:
    runner=Path(directory)/'guard.luau'
    runner.write_text((root/'tests/runtime_mock.luau').read_text()+setup+'\nloadAura=function()\n'+(root/'gb_kill_aura.lua').read_text()+'\nend\n'+checks)
    subprocess.run(['luau',str(runner)],check=True)
