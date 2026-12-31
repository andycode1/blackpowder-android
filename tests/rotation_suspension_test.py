"""Run the real rotation paths while grabs and treatment own the character."""
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
MOCK = (ROOT / 'tests/runtime_mock.luau').read_text()
FIXTURE = r'''
local originalIndex=vectorMeta.__index
vectorMeta.__index=function(v,key)
    if key=='Unit' then return vector(v.X/v.Magnitude,v.Y/v.Magnitude,v.Z/v.Magnitude) end
    return originalIndex(v,key)
end
local Vector3={new=vector,zero=vector(0,0,0)}
local character=new('Model','Patient',Workspace)
local human=new('Humanoid','Humanoid',character)
human.Health=100;human.AutoRotate=true
local root=new('Part','HumanoidRootPart',character)
root.Position=vector(0,0,0);root.AssemblyMass=10
root.CFrame={LookVector=vector(0,0,1),Rotation={}}
local values=new('Folder','UserStates',character)
local grabbed=new('IntValue','Grabbed',values);grabbed.Value=0
local pin=new('StringValue','Pin',values);pin.Value='None'
env.GBTeamCare={shouldHold=function() return false end}
local transforms=0
local CFrame={lookAt=function() transforms+=1;return {} end}
'''


def helper(source):
    start = source.index('-- Grab and treatment animations temporarily own character orientation.')
    end = source.index('\nend\n', start) + len('\nend\n')
    return source[start:end]


checks = []
for filename in ('sapper loader.lua', 'gb_kill_aura.lua', 'endless runner.lua'):
    source = (ROOT / filename).read_text()
    assert 'local function aim(' not in source
    assert 'local function faceTarget(' not in source
    assert 'autoFace=true' not in source
    gate_start = source.index('        if rotationBlocked(character) then')
    gate_end = source.index('\n        end', gate_start) + len('\n        end')
    checks.append((filename, FIXTURE + helper(source) + r'''
local state={autoFace=true}
local suspended,stopped=0,0
local guard={suspend=function() suspended+=1 end}
local function stopPreparation() stopped+=1 end
local busy=true
local function checkHeartbeat()
''' + source[gate_start:gate_end] + r'''
end
local function blocked(message)
    local before=suspended
    assert(rotationBlocked(character),message)
    checkHeartbeat()
    assert(suspended==before+1,message)
end
assert(checkHeartbeat()==nil and suspended==0,'free characters pass the grab/treatment pause check')
state.facingPart={};state.facingAgent={};state.facingUpdatedAt=100
grabbed.Value=1;blocked('a grab clears facing even while an old action is busy')
assert(not state.facingPart and not state.facingAgent and not state.facingUpdatedAt,
    'grabs clear the published facing request')
assert(stopped==1,'grabs release old preparation poses')
grabbed.Value=0;pin.Value='Tackle';blocked('pins pause the old action')
pin.Value='None'
local marker=new('Folder','HealCancelControl',character)
blocked('treatment pauses poses even when safe-treatment holding is false')
marker:Destroy();root.Anchored=true;blocked('game-owned anchoring pauses old poses')
root.Anchored=false;human.PlatformStand=true;blocked('platform standing pauses old poses')
human.PlatformStand=false;human.Sit=true;blocked('sitting pauses old poses')
human.Sit=false;human:SetAttribute('BraceStruggling',true);blocked('brace recovery pauses old poses')
human:SetAttribute('BraceStruggling',nil)
env.GBTeamCare.shouldHold=function() return true end
blocked('accepted treatment pauses poses before its marker arrives')
env.GBTeamCare=nil
local before=suspended;checkHeartbeat()
assert(suspended==before,'normal action resumes after restraint ends')
assert(human.AutoRotate==true and transforms==0,'state checks preserve native character rotation')
'''))

shove = (ROOT / 'gb_auto_shove_animated.lua').read_text()
render_start = shove.index("Enum.RenderPriority.Last.Value+2,function()\n") + len("Enum.RenderPriority.Last.Value+2,function()\n")
render_end = shove.index('\nend)\nconnection=', render_start)
checks.append(('gb_auto_shove_animated.lua', FIXTURE + helper(shove) + r'''
local player={Character=character}
local state={enabled=true,autoEvade=true}
local dodgeDirection,dodgeUntil,dodgeHuman=vector(1,0,0),math.huge,human
local ended,moves=0,0
function human:Move() moves+=1 end
local function endDodge() ended+=1;dodgeDirection=nil end
local function renderDodge()
''' + shove[render_start:render_end] + r'''
end
grabbed.Value=1;renderDodge()
assert(ended==1 and moves==0,'queued dodge input releases on a grab')
grabbed.Value=0;dodgeDirection=vector(1,0,0)
local marker=new('Folder','HealCancelControl',character)
renderDodge();assert(ended==2 and moves==0,'queued dodge input releases during treatment')
marker:Destroy();dodgeDirection=vector(1,0,0)
renderDodge();assert(moves==1,'normal input remains available after treatment')
'''))

for bundle in ('sapper loader.lua', 'endless runner.lua'):
    source = (ROOT / bundle).read_text()
    embedded = source.split('-- BEGIN EMBEDDED gb_auto_shove_animated.lua\n', 1)[1]
    embedded = embedded.split('\n-- END EMBEDDED gb_auto_shove_animated.lua', 1)[0]
    assert embedded == shove, f'{bundle} has a stale rotation fix in its shove component'
runner = (ROOT / 'endless runner.lua').read_text()
embedded_navigation = runner.split('-- BEGIN PART gb_navigation.lua\nparts.motion=[====[', 1)[1]
embedded_navigation = embedded_navigation.split(']====]\n-- END PART gb_navigation.lua', 1)[0]
assert embedded_navigation == (ROOT / 'gb_navigation.lua').read_text()

with tempfile.TemporaryDirectory(prefix='rotation-suspension-') as directory:
    script = Path(directory) / 'checks.luau'
    for filename, program in checks:
        script.write_text(MOCK + program + "\nprint('PASS: " + filename + " rotation suspension')\n")
        subprocess.run(['luau', str(script)], check=True)
