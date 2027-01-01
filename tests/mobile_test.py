from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parent.parent
setup=r'''
local env={};local function getgenv() return env end
local platform='Android'
local input={TouchEnabled=true,KeyboardEnabled=false,GetPlatform=function() return platform end}
local fps=30;local function getfpscap() return fps end;local function setfpscap(n) fps=n end
local light={GlobalShadows=true,EnvironmentDiffuseScale=1,EnvironmentSpecularScale=1,ShadowSoftness=0.5,ExposureCompensation=0}
local quality={SavedQualityLevel=7}
local Enum={Platform={Android='Android',IOS='IOS'},SavedQualitySetting={QualityLevel1=1}}
local function UserSettings() return {GetService=function() return quality end} end
local effects={
    {ClassName='ParticleEmitter',Enabled=true},
    {ClassName='PointLight',Enabled=true},
    {ClassName='BloomEffect',Enabled=true},
    {ClassName='Atmosphere',Density=0.3,Haze=2,Glare=0.5},
    {ClassName='Clouds',Enabled=true},
}
local terrain={WaterReflectance=0.5,WaterTransparency=0.5}
local workspace={QueryDescendants=function(_,query) assert(type(query)=='string');return effects end,FindFirstChildOfClass=function() return terrain end}
local game={GetService=function(_,name) if name=='UserInputService' then return input elseif name=='Lighting' then return light else error('unexpected service: '..name) end end}
local task={spawn=function() error('no background sweep should be scheduled') end}
local create=(function()
'''
checks=r'''
end)()
local mobile=create()
assert(mobile.active and not mobile.renderDisabled,'mobile mode active')
assert(fps==60 and quality.SavedQualityLevel==1 and not light.GlobalShadows,'mobile raises FPS cap, lowest quality, no shadows')
assert(light.EnvironmentDiffuseScale==0 and light.EnvironmentSpecularScale==0)
assert(not effects[1].Enabled and not effects[2].Enabled and not effects[3].Enabled,'particles, lights and post effects disabled')
assert(effects[4].Density==0 and effects[4].Haze==0 and not effects[5].Enabled,'atmosphere and clouds reduced')
assert(terrain.WaterReflectance==0 and terrain.WaterTransparency==1)
assert(mobile.changed>=10,'owned setting changes counted')
mobile.destroy();assert(fps==30 and quality.SavedQualityLevel==7 and light.GlobalShadows,'stop restores owned settings and old fps cap')
assert(effects[1].Enabled and effects[2].Enabled and effects[3].Enabled and effects[4].Haze==2 and effects[5].Enabled)
assert(terrain.WaterReflectance==0.5 and terrain.WaterTransparency==0.5)
platform='OSX';input.TouchEnabled=false;input.KeyboardEnabled=true
local desktop=create();assert(not desktop.active and fps==30 and quality.SavedQualityLevel==7,'desktop unchanged')
desktop.destroy()
print('Mobile ultra-low mode: 60 FPS cap, lowest quality, effects disabled, restored on stop; desktop unchanged')
'''
with tempfile.TemporaryDirectory(prefix='mobile-light-') as directory:
    path=Path(directory)/'checks.luau';path.write_text(setup+(root/'mobile_runtime.luau').read_text()+checks)
    subprocess.run(['luau',str(path)],check=True)
