"""Run the separate loader's actual Kiara under a clocked runtime model."""
import ast
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / 'sapper loader.lua').read_text().split('-- BEGIN EMBEDDED gb_kill_aura.lua\n', 1)[1].split('\n-- END EMBEDDED gb_kill_aura.lua', 1)[0]
tree = ast.parse((root / 'tests/kill_aura_test.py').read_text())
setup = next(ast.literal_eval(n.value) for n in tree.body if isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id == 'setup' for t in n.targets))
setup = setup.split('local pending={}')[0]
scheduler = r'''
local testTime=0
local os={clock=function() return testTime end}
local pending={}
local task={}
local function resumeTask(co)
    local ok,delay=coroutine.resume(co);assert(ok,delay)
    if coroutine.status(co)~='dead' then pending[#pending+1]={co=co,at=testTime+math.max(.001,delay or .001)} end
end
function task.spawn(fn) resumeTask(coroutine.create(fn)) end
function task.wait(duration) return coroutine.yield(duration or .01) end
function task.delay(delay,fn) pending[#pending+1]={co=coroutine.create(fn),at=testTime+delay} end
local cf={}
cf.__index=cf
local function frame(point,direction) return setmetatable({Position=point,LookVector=direction},cf) end
function cf:Lerp(other,alpha)
    local v=self.LookVector*(1-alpha)+other.LookVector*alpha
    return frame(self.Position,v.Unit)
end
local CFrame={lookAt=function(pos,point) return frame(pos,(point-pos).Unit) end}
rootPart.CFrame=frame(rootPart.Position,vector(0,0,1))
local function advance(duration)
    local untilTime=testTime+duration
    while testTime<untilTime-.000001 do
        local dt=math.min(.01,untilTime-testTime);testTime+=dt
        RunService.Heartbeat:Fire(dt)
        local list=pending;pending={}
        for _,entry in ipairs(list) do
            if entry.at<=testTime+.000001 then resumeTask(entry.co) else pending[#pending+1]=entry end
        end
    end
end
local function hits()
    local r={} for _,c in ipairs(calls) do if c[1]=='HitZombieZM' then r[#r+1]=c end end return r
end
local function count(kind)
    local n=0 for _,c in ipairs(calls) do if c[1]==kind then n+=1 end end return n
end
local loadAura
local filtergc
local function reset()
    if env.GBKillAura then env.GBKillAura.destroy() end
    for _,a in ipairs(zombies:GetChildren()) do a:Destroy() end
    first,part,health=enemy(4)
    blocked=false;blockHead=false;human.Health=100;tool.Parent=character
    config:SetAttribute('CanShove',false);config:SetAttribute('MaxHits',3)
    rootPart.CFrame=frame(rootPart.Position,vector(0,0,1))
    function remote:FireServer(...) calls[#calls+1]=table.pack(...) end
    calls={};loadAura();advance(.05)
    return env.GBKillAura
end
'''
checks = r'''
local s=reset();s.maxTargets=1
local headed,torso=enemy(4)
local exposedHead=new('Part','Head',torso.Parent);exposedHead.Position=vector(0,2,4)
advance(.35)
assert(#hits()==1 and hits()[1][2]==headed and hits()[1][4]==true,'exposed head gets the available slot before a torso-only peer')
s=reset();advance(1.2)
assert(count('Swing')>=2,'reduced extra recovery reaches the next normal swing sooner')
s=reset()
assert(not s.autoFace and s.anticipateRunners,'loader preserves native rotation and early runner preparation')
advance(.28)
assert(#hits()==1 and count('Swing')==1)
local second,secondPart=enemy(4)
advance(.06)
assert(#hits()==2 and s.lateContacts==1,'a mob entering after initial contact is hit during the same swing')
local third,thirdPart=enemy(4)
local fourth,fourthPart=enemy(4)
advance(.08)
assert(#hits()==3 and s.lastBatchSize==3 and count('Swing')==1,'one shared cap covers all contact scans')
advance(.4)
assert(#hits()==3,'same mobs are never repeated and a fourth cannot bypass the cap')
assert(s.observedHealthDrops==0,'requests alone are not reported as damage')

-- Use the weapon's actual cleave capacity rather than a fixed three-mob ceiling.
s=reset();config:SetAttribute('MaxHits',5)
for i=1,5 do enemy(4) end
advance(.35)
assert(#hits()==5 and s.lastBatchSize==5,'weapon capacity allows five distinct contacts')
advance(.2);assert(#hits()==5,'weapon capacity still bounds the entire swing')
s=reset();s.maxTargets=2
for i=1,3 do enemy(4) end
advance(.35);assert(#hits()==2,'explicit lower user cap is respected')
-- A newly prioritized runner cannot steal facing from a valid active swing.
s=reset();advance(.28)
local incoming,incomingPart=enemy(4);incoming:SetAttribute('Type','Fast')
incomingPart.Position=vector(4,0,0)
advance(.06)
assert(s.facingAgent==first,'active facing stays with the original target')
assert(rootPart.CFrame.LookVector.Z>.9,'follow-through does not twist sideways')

s=reset();advance(.28)
local late,latePart=enemy(40)
advance(.05);latePart.Position=vector(2,0,4);advance(.05)
assert(#hits()==2 and hits()[2][3]==latePart.Position,'late entry refreshes the rendered position')
local waiting,waitingPart=enemy(4);blocked=true;advance(.08)
assert(#hits()==2,'a new wall prevents late contacts')
blocked=false;advance(.05);assert(#hits()==3,'an unobstructed unused slot remains available')

s=reset();advance(.23);part.Position=vector(0,0,40);advance(.07)
assert(#hits()==0,'a target leaving before first contact is skipped')
part.Position=vector(0,0,4);advance(.06)
assert(#hits()==1 and s.lateContacts==1,'a missed first check does not discard the active window')
advance(.6)
local expired,expiredPart=enemy(4)
advance(.02);assert(#hits()==1,'no contacts are sent after blade window ends')

for _,cancel in ipairs({'destroy','unequip','death','replace','respawn','disable'}) do
    s=reset();advance(.28)
    local a,b=enemy(4)
    if cancel=='destroy' then s.destroy()
    elseif cancel=='unequip' then tool.Parent=backpack
    elseif cancel=='death' then human.Health=0
    elseif cancel=='replace' then loadAura();env.GBKillAura.enabled=false
    elseif cancel=='respawn' then player.Character=new('Model','Replacement',Workspace)
    else s.enabled=false end
    advance(.15)
    assert(#hits()==1,'lingering contact cancels on '..cancel)
    player.Character=character
end

s=reset();advance(.28)
local bomber,bomberPart=enemy(4);bomber:SetAttribute('Type','Barrel')
local shielded,shieldedPart=enemy(4);new('ForceField','ForceField',shielded)
advance(.1);assert(#hits()==1,'late bombers and spawn protection stay excluded')

s=reset()
local originalFire=remote.FireServer
local failed=false
function remote:FireServer(...)
    local args=table.pack(...)
    if args[1]=='HitZombieZM' and not failed then failed=true;error('transient synthetic dispatch failure') end
    originalFire(self,...)
end
local a,b=enemy(4);local c,d=enemy(4)
advance(.35)
assert(failed and #hits()==3 and s.lastBatchSize==3,'a failed dispatch neither aborts the group nor consumes a slot')

s=reset();first:Destroy()
local runner,runnerPart=enemy(20);runner:SetAttribute('Type','Fast')
local phase=new('StringValue','State',runner);phase.Value='Charge'
s.destroy();calls={};loadAura();s=env.GBKillAura
advance(.05)
assert(count('PrepareSwing')==1 and count('Swing')==0,'runner preparation starts outside attack reach')
advance(.2);assert(#hits()==0,'anticipation does not send an out-of-range hit')
runnerPart.Position=vector(0,0,8);advance(.2)
assert(#hits()==1,'a closing runner receives a valid early prepared swing')

s=reset();first:SetAttribute('Type','Runner');config:SetAttribute('CanShove',true)
advance(.05)
assert(count('FeedbackStun')==1 and count('Swing')==0,'imminent runner can be interrupted before a swing is ready')
advance(.15);assert(count('FeedbackStun')==1,'emergency shove is globally rate limited')
assert(s.emergencyShoves==1,'diagnostics label shove requests rather than force kills')

s=reset();advance(.28);config:SetAttribute('CanShove',true)
local r,rp=enemy(4);r:SetAttribute('Type','ViralRunner')
advance(.05)
assert(count('FeedbackStun')==0 and #hits()==2,'an available active contact is used instead of an unnecessary shove')

s=reset();advance(.28);part.Position=vector(4,0,-1);advance(.1)
assert(rootPart.CFrame.LookVector.Z>.9,'moving targets do not force character rotation during the blade window')
s.destroy()
local visual={Length=3,IsPlaying=false,Stopped=signal(),generation=0}
function visual:Play(_,_,speed)
    self.generation+=1;local token=self.generation
    self.IsPlaying=true;self.speed=speed
    task.delay(self.Length/speed,function()
        if token==self.generation then self.IsPlaying=false;self.Stopped:Fire() end
    end)
end
function visual:Stop() self.generation+=1;self.IsPlaying=false;self.Stopped:Fire() end
local controller={player=player,tool=tool,character=character,equipped=true,dirs={Up=true},swingType='Up',animations={SwingDown=visual}}
filtergc=function() return {controller} end
s=reset();advance(.23)
assert(math.abs(visual.Length/visual.speed-.55)<.00001,'default visual length matches the configured weapon swing')
s.animationSpeedScale=.25
advance(1.25)
assert(s.swings==2 and visual.IsPlaying and not s.lastAnimationError,'a cosmetic slow swing cannot stall the next ready attack')
s.destroy();filtergc=nil
print('PASS: loader linger, shared cleave cap, late entries, moving positions/facing, walls, spawn/bomber safety, dispatch retry, cancellation, runner preparation and emergency cooldown')
'''
with tempfile.TemporaryDirectory(prefix='loader-melee-') as directory:
    path = Path(directory) / 'checks.luau'
    path.write_text((root / 'tests/runtime_mock.luau').read_text()+setup+scheduler+'\nloadAura=function()\n'+source+'\nend\n'+checks)
    subprocess.run(['luau', str(path)], check=True)

    # Exercise the actual loader revision against the established duelist cases.
    guard_tree = ast.parse((root / 'tests/cuirassier_test.py').read_text())
    guard_parts = {n.targets[0].id: ast.literal_eval(n.value) for n in guard_tree.body
                   if isinstance(n, ast.Assign) and isinstance(n.targets[0], ast.Name)
                   and n.targets[0].id in ('setup', 'checks')}
    guard_extra = r'''
local s=reset(1);advance(.65)
actors[1].sword.Value='Swing';advance(.15)
assert(#hits()==1,'duelist contact leaves two ordinary cleave slots')
local late=spawn('Normal',4);advance(.05)
assert(#hits()==2,'a mob arriving after the guard initial check uses a spare slot')
spawn('Normal',6);advance(.05)
assert(#hits()==3,'guard late contacts share the same three-target cap')
spawn('Normal',4);advance(.1)
assert(#hits()==3,'guard cannot refill its cap with extra late arrivals')
s.destroy()
print('PASS: loader duelist regression and late mixed-group contacts')
'''
    guard_path = Path(directory) / 'guard.luau'
    guard_path.write_text((root / 'tests/runtime_mock.luau').read_text()+guard_parts['setup']
                         +'\nloadAura=function()\n'+source
                         +'\nenv.GBKillAura.autoFace=false\nend\n'
                         +guard_parts['checks']+guard_extra)
    subprocess.run(['luau', str(guard_path)], check=True)
