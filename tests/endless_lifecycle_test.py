"""Drive real runner callbacks through spawn/death/manual-teleport events."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
policy = (root / 'endless_policy.luau').read_text()
runtime = (root / 'endless_runtime.luau').read_text()
fixture = r'''
local env, files, jobs, classCalls = {}, {}, {}, {}
local queued, joins = 0, 0
local function signal()
    local s={listeners={}}
    function s:Connect(fn)
        local c={fn=fn,on=true};function c:Disconnect() self.on=false end
        self.listeners[#self.listeners+1]=c;return c
    end
    function s:Fire(...) for _,c in ipairs(self.listeners) do if c.on then c.fn(...) end end end
    return s
end
local function folder(children)
    children=children or {}
    function children:FindFirstChild(k) return rawget(self,k) end
    function children:WaitForChild(k) return self:FindFirstChild(k) end
    return children
end
local now=0
local os={clock=function() return now end,time=os.time}
local function character(class)
    local h={Health=100,MaxHealth=100,Died=signal()};function h:Move() end
    local c=folder({Humanoid=h,HumanoidRootPart={Position={X=1,Y=3,Z=2},AssemblyLinearVelocity={X=0,Y=0,Z=0}},UserStates=folder({Grabbed={Value=0},Pin={Value='None'}})})
    function c:GetAttribute(k) if k=='CurrentClass' then return class or 'Sapper' end end
    function c:FindFirstChildOfClass(k) if k=='Humanoid' then return self.Humanoid end end
    h.Parent=c
    return c,h
end
local firstChar,firstHuman=character()
local player={Character=firstChar,CharacterAdded=signal(),OnTeleport=signal(),Idled=signal(),attrs={AssetsLoaded=true,Country='French',Regiment=1,Joined=true}}
function player:GetAttribute(k) return self.attrs[k] end
function player:FindFirstChild() return nil end
function player:FindFirstChildOfClass(k) if k=='Backpack' then return {GetChildren=function() return {} end} end end
local browser={OnClientEvent=signal(),FireServer=function() end}
local function assertCanRequest()
    local c=player.Character
    local h=c and c:FindFirstChildOfClass('Humanoid')
    assert(not c or (h and h.Health<=0),'spawn request fired for a living or loading character')
end
local join={FireServer=function() assertCanRequest();joins+=1 end}
local change={FireServer=function(_,...) assertCanRequest();classCalls[#classCalls+1]={...} end}
local round={Value=20}
local activityCalls=0
local resumeActivity={FireServer=function(_,active) assert(active==true);activityCalls+=1 end}
local rep=folder({ServerBrowserEvent=browser,Remotes=folder({JoinMatch=join,OnAFKSignalReceived=resumeActivity}),Events=folder({Regiment=folder({ChangeClass=change})}),GameStates=folder({Gameplay=folder({RoundNumber=round})})})
function rep:GetAttribute(k) if k=='Version' then return 'v1' end end
local rs={Heartbeat=signal(),BindToRenderStep=function() end,UnbindFromRenderStep=function() end}
local idleModule={}
rep.Client=folder({Modules=folder({AntiAFK=idleModule})})
local idleThread,foreignThread={env={}},{env={}}
local function idleConnection(enabled,thread)
    local c={Enabled=enabled,Thread=thread}
    function c:Disable() self.Enabled=false end
    function c:Enable() self.Enabled=true end
    return c
end
local idleHeartbeat,idlePlayer,unrelated,alreadyDisabled=idleConnection(true,idleThread),idleConnection(true,idleThread),idleConnection(true,foreignThread),idleConnection(false,idleThread)
local function getconnections(s) return s==rs.Heartbeat and {idleHeartbeat,unrelated,alreadyDisabled} or {idlePlayer} end
local function getscriptenvs() return {[idleModule]=idleThread.env} end
local function gettenv(thread) return thread.env end
local http={GenerateGUID=function() return 'lifecycle-ticket' end,JSONEncode=function() return '{}' end}
local services={Players={LocalPlayer=player,GetPlayers=function() return table.create(10,player) end},RunService=rs,ReplicatedStorage=rep,HttpService=http,TeleportService={TeleportInitFailed=signal()},PathfindingService={}}
local game={JobId='current',GetService=function(_,k) return services[k] end,IsLoaded=function() return true end}
local workspace={GetAttribute=function(_,k) if k=='Gamemode' then return 'Endless' elseif k=='Map' then return 'Hougoumont' end end}
local Enum={RenderPriority={Input={Value=100}},TeleportState={Started='started'}}
local Vector3={zero={}}
local task={spawn=function(fn) jobs[#jobs+1]=coroutine.create(fn) end,delay=function() end,wait=function() coroutine.yield() end}
local function getgenv() return env end
local function writefile(k,v) files[k]=v end
local function readfile(k) return files[k] end
local function queue_on_teleport(source) assert(type(source)=='string');queued+=1 end
local function component(key,extra)
    local s=extra or {};env[key]=s
    function s.destroy() if env[key]==s then env[key]=nil end end
    return s
end
local function loadstring(source)
    if source=='policy' then return function() return policy end end
    if source=='loader' then return function() component('SapperLoader',{ready=true}) end end
    if source=='care' then return function() component('GBTeamCare',{isReceivingHeal=function() return false end,shouldHold=function() return false end}) end end
    if source=='builder' then return function() component('GBBuilder',{consider=function(options) env.lastBuildOptions=options end}) end end
    if source=='motion' then return function() component('GBEndlessNavigation') end end
    error('unexpected source')
end
local function step(i)
    local ok,err=coroutine.resume(jobs[i]);assert(ok,err)
end
local start=(function()
'''
checks = r'''
end)()
-- A character can exist before its Humanoid is exposed.
firstChar.Humanoid=nil
local s=start({policy='policy',loader='loader',motion='motion',runtime='runtime',builder='builder',care='care'})
step(1)
assert(joins==0 and #classCalls==0,'loading character must not trigger spawn requests')
firstChar.Humanoid=firstHuman
step(2);step(1)
assert(not s.pendingSapper and s.actualClass=='Sapper' and joins==0)
assert(env.GBBuilder and env.GBBuilder.activePredicate() and env.lastBuildOptions.allowSolo==true,'builder permits meaningful solo chokes; its planner still prioritizes the living group')
assert(s.idleSuppressed==2 and not idleHeartbeat.Enabled and not idlePlayer.Enabled and unrelated.Enabled and not alreadyDisabled.Enabled,'pause only enabled callbacks belonging to the game idle module')
s.config.manageIdle=false;step(1)
assert(idleHeartbeat.Enabled and idlePlayer.Enabled and not alreadyDisabled.Enabled,'opt-out restores exactly the callbacks owned by this runner')
s.config.manageIdle=true;step(1);assert(s.idleSuppressed==2)
env.GBEndlessNavigation.nearest=math.huge
for _=1,25 do rs.Heartbeat:Fire(.21) end
assert(#s.lifeSamples==20 and s.lifeSamples[1].health==100 and s.lifeSamples[1].nearest==nil,'bounded healthy samples omit infinite distances for queued JSON')
player.attrs.AFKDetected=true;step(1);assert(activityCalls==1 and s.activityResumes==1,'resume active gameplay through the normal activity action')
step(1);assert(activityCalls==1,'activity resume is rate limited')
player.attrs.AFKDetected=false
firstHuman.Health=0;firstHuman.Died:Fire()
assert(s.deaths==1 and s.pendingSapper)
assert(#s.deathHistory==1 and s.deathHistory[1].map=='Hougoumont' and s.deathHistory[1].wave==20,'persist a bounded death snapshot before releasing components')
assert(#s.deathHistory[1].samples==20 and s.deathHistory[1].samples[20].position.x==1,'retain pre-death state even if the character is subsequently removed')
step(1)
assert(joins==1 and #classCalls==1 and classCalls[1][1]=='Sapper' and classCalls[1][3]=='French')
for _,t in ipairs({21,45,65}) do now=t;step(1) end
assert(joins==1 and #classCalls==1,'dead cycle must fire only once')
local nextChar,nextHuman=character('Infantry');player.Character=nextChar;player.CharacterAdded:Fire(nextChar)
step(3);step(1)
assert(not s.pendingSapper and s.actualClass=='Infantry')
for _,t in ipairs({86,106,126,146}) do now=t;step(1) end
assert(joins==1 and #classCalls==1,'alive non-Sapper must never retry selection')
assert(s.spawnRequests==1 and s.classRequests==1 and #s.requestLog==2)
assert(s.requestLog[1].kind=='JoinMatch' and s.requestLog[2].kind=='ChangeClass' and s.requestLog[2].class=='Sapper' and s.requestLog[2].jobId=='current' and s.requestLog[2].time==0)
firstHuman.Died:Fire();assert(s.deaths==1,'old life connection leaked')
nextHuman.Health=0;nextHuman.Died:Fire();step(1)
assert(s.deaths==2 and joins==2 and #classCalls==2,'next death requests exactly one new pair')
for _,t in ipairs({167,187,207}) do now=t;step(1) end
assert(joins==2 and #classCalls==2 and s.spawnRequests==2 and s.classRequests==2)
s.requestHop();round.Value=25;local joinsBeforeDeparture=joins;step(1)
assert(s.departureCommitted and joins==joinsBeforeDeparture,'eligible dead life searches for a server without asking to respawn into another block')
nextHuman.Health=100;step(1)
assert(s.departureCommitted and s.rewardStatus~='Finishing five-wave participation block','an incidental new spawn cannot revoke an already eligible departure')
player.OnTeleport:Fire('started');player.OnTeleport:Fire('started')
assert(queued==1,'duplicate teleport events queued duplicate restarts')
assert(#s.deathHistory==2 and s.deathHistory[2].health==0,'record each real Died event, not reloads')
s.destroy();player.OnTeleport:Fire('started')
assert(queued==1 and files['GBEndlessRunner.active']=='stopped:lifecycle-ticket')
assert(not env.GBBuilder and not env.GBTeamCare,'runner stop cleans up owned builder and team care')
assert(idleHeartbeat.Enabled and idlePlayer.Enabled and unrelated.Enabled and not alreadyDisabled.Enabled,'runner stop restores game idle behavior without enabling pre-disabled callbacks')
step(1)
-- A full server stays put across payout boundaries even with no living allies.
round.Value=24;nextHuman.Health=100
local firstJob=#jobs+1
local supported=start({policy='policy',loader='loader',motion='motion',runtime='runtime',builder='builder',care='care'})
step(firstJob)
round.Value=25;step(firstJob)
round.Value=27;step(firstJob)
assert(not supported.departureCommitted and not supported.hopRequests,'wave milestones do not trigger an automatic hop')
services.Players.GetPlayers=function() return {player} end
step(firstJob)
now+=44;step(firstJob)
assert(supported.departureReason~='Sustained low population','brief population dip does not trigger a hop')
now+=1;step(firstJob)
assert(supported.departureReason=='Sustained low population','sustained low population triggers a hop')
supported.destroy()
print('Endless spawn/death Sapper selection, old-life cleanup and manual teleport restart passed')
'''
with tempfile.TemporaryDirectory(prefix='endless-lifecycle-') as directory:
    path = Path(directory) / 'checks.luau'
    path.write_text('local policy=(function()\n' + policy + '\nend)()\n' + fixture + runtime + checks)
    subprocess.run(['luau', str(path)], check=True)
