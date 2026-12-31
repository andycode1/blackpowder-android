"""Focused config/lifecycle checks with network and tasks left inert."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
runtime = (root / 'endless_runtime.luau').read_text()
prefix = r'''
local env={}
local files,bindings,jobs={},{},{}
local guid=0
local function getgenv() return env end
local function writefile(k,v) files[k]=v end
local function readfile(k) return assert(files[k]) end
local task={spawn=function(fn) jobs[#jobs+1]=fn end,delay=function() end,wait=function() end}
local rs={BindToRenderStep=function(_,key,fn) bindings[key]=fn end,UnbindFromRenderStep=function(_,key) bindings[key]=nil end}
local player={Character=nil}
local services={Players={LocalPlayer=player},RunService=rs,ReplicatedStorage={},TeleportService={},PathfindingService={}}
services.HttpService={GenerateGUID=function() guid+=1;return 'ticket-'..guid end,JSONEncode=function() return '{"parts":{},"carry":{}}' end}
local game={GetService=function(_,name) return services[name] end}
local Enum={RenderPriority={Input={Value=100}}}
local realLoad=loadstring
local function loadstring(source)
    if source=='policy' then return function() return {} end end
    return realLoad(source)
end
local start=(function()
'''
suffix = r'''
end)()
local parts={policy='policy',runtime='runtime',loader='loader',motion='motion'}
env.GBEndlessConfig={hopWave=25,targetWave=20,maxTargetWave=22,dryRun=true}
local first=start(parts)
assert(env.GBEndlessRunner==first and not bindings.GBEndlessRoaming)
assert(first.config.hopWave==25 and first.config.maxTargetWave==22)
local payload=first.buildResumeScript()
assert(string.find(payload,'ticket%-1') and string.find(payload,'JSONDecode'))
first.departureCommitted=true;first.departureCommitReason='Life ended; restart on a lower wave'
local newer=start(parts)
assert(first.stopped and env.GBEndlessRunner==newer)
assert(newer.departureCommitted,'same-job reload preserves an already eligible departure')
assert(files['GBEndlessRunner.active']=='ticket-2' and not bindings.GBEndlessRoaming)
newer.destroy();newer.destroy()
assert(not env.GBEndlessRunner and not bindings.GBEndlessRoaming)
assert(files['GBEndlessRunner.active']=='stopped:ticket-2')
env.GBEndlessConfig={hopWave=0,targetWave=0/0,maxTargetWave=1000,refreshSeconds=1}
local clamped=start(parts)
assert(clamped.config.hopWave==3 and clamped.config.targetWave==2)
assert(clamped.config.maxTargetWave==2 and clamped.config.refreshSeconds==20)
clamped.destroy()
game.JobId='new-job'
local arrived=start(parts,{jobId='old-job',departureCommitted=true,departureCommitReason='Life ended',config={dryRun=true}})
assert(not arrived.departureCommitted,'queued arrival must not inherit the old server departure latch')
arrived.destroy()
print('Endless runtime config, replacement, stop and queued-token checks passed')
'''
with tempfile.TemporaryDirectory(prefix='endless-runtime-') as directory:
    path = Path(directory) / 'checks.luau'
    path.write_text(prefix + runtime + suffix)
    subprocess.run(['luau', str(path)], check=True)
