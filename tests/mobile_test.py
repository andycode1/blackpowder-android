from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parent.parent
setup=r'''
local env={};local function getgenv() return env end
local platform='Android'
local input={TouchEnabled=true,KeyboardEnabled=false,GetPlatform=function() return platform end}
local light={GlobalShadows=true};local quality={SavedQualityLevel=7}
local Enum={Platform={Android='Android',IOS='IOS'},SavedQualitySetting={QualityLevel1=1}}
local function UserSettings() return {GetService=function() return quality end} end
local game={GetService=function(_,name) if name=='UserInputService' then return input elseif name=='Lighting' then return light else error('unexpected service: '..name) end end}
local workspace=setmetatable({},{__index=function() error('mobile optimization must not scan or change world objects') end})
local task={spawn=function() error('no background sweep should be scheduled') end}
local create=(function()
'''
checks=r'''
end)()
local mobile=create();assert(mobile.active and not mobile.renderDisabled and mobile.changed==2,'only two global quality settings change')
assert(quality.SavedQualityLevel==1 and not light.GlobalShadows,'mobile applies replicated quality and shadows settings')
mobile.destroy();assert(quality.SavedQualityLevel==7 and light.GlobalShadows,'stop restores owned settings')
platform='OSX';input.TouchEnabled=false;input.KeyboardEnabled=true
local desktop=create();assert(not desktop.active and quality.SavedQualityLevel==7,'desktop unchanged')
desktop.destroy()
print('Mobile stays visible, changes two replicated settings without fps-cap executor calls, schedules no sweep and restores settings; desktop unchanged')
'''
with tempfile.TemporaryDirectory(prefix='mobile-light-') as directory:
    path=Path(directory)/'checks.luau';path.write_text(setup+(root/'mobile_runtime.luau').read_text()+checks)
    subprocess.run(['luau',str(path)],check=True)
