loadVisuals()
local v=env.GBVisuals
assert(v and not v.destroyed)
assert(not v.gui,"no controls GUI")
for _,object in ipairs(gui:GetDescendants()) do
    assert(object.Name~="GBVisualsControls","old settings menu removed")
    assert(not object:IsA("TextButton"),"no buttons")
end
equal(camera.FieldOfView,100,"initial FOV")
for i=1,100 do
    camera.FieldOfView=60+i%30; Lighting.Brightness=50; Lighting.ClockTime=0
    colorEffect.Enabled=true; fog.Density=1
    equal(camera.FieldOfView,100,"FOV writer resisted")
    equal(Lighting.Brightness,3,"flash writer resisted")
    equal(Lighting.ClockTime,12,"clock writer resisted")
    equal(colorEffect.Enabled,false,"post effect writer resisted")
    equal(fog.Density,0,"fog writer resisted")
end
equal(smoke.Enabled,false,"smoke stripped")
equal(fire.Enabled,true,"fuse preserved")
smoke.Enabled=true;equal(smoke.Enabled,false,"repeat smoke resisted")
equal(particles.Value,false,"options applied")
particles.Value=true;equal(particles.Value,false,"options writer resisted")
equal(vignette.Enabled,false,"vignette suppressed")
vignette.Enabled=true;equal(vignette.Enabled,false,"vignette writer resisted")
-- Simulate a missed property signal; the final render guard still repairs it.
camera._props.FieldOfView=42
Lighting._props.Brightness=100
RunService:Frame()
equal(camera.FieldOfView,100,"late render FOV repair")
equal(Lighting.Brightness,3,"late render flash repair")
remotePlayer=new("Player","Teammate",Players)
remotePlayer.Character=new("Model","TeammateCharacter",Workspace)
local teammateHum=new("Humanoid","Humanoid",remotePlayer.Character)
teammateHum.Health=90;teammateHum.MaxHealth=100
local teammateRoot=new("Part","HumanoidRootPart",remotePlayer.Character)
teammateRoot.Position=vector(0,0,20)
RunService:Frame();assert(not v.lastError,v.lastError)
assert(v.playerObjects[remotePlayer].box.Visible,"visible teammate")
remotePlayer.DisplayName="Medic"
RunService:Frame()
equal(v.playerObjects[remotePlayer].name.Text,"Medic","display name label")
teammateRoot.Position=vector(0,0,700)
RunService:Frame()
equal(v.playerObjects[remotePlayer].box.Visible,false,"distant teammate culled")
assert(not v.setOption("PlayerRange",0/0),"invalid player range rejected")
assert(v.setOption("PlayerRange",1000))
RunService:Frame()
assert(v.playerObjects[remotePlayer].box.Visible,"player range adjustable")
v.setOption("PlayerRange",500)
-- A partially visible character keeps its box when an endpoint is offscreen.
local originalProject=methods.WorldToViewportPoint
function methods:WorldToViewportPoint(point)
    return vector(640,point.Y>0 and -10 or 40,point.Z),point.Y<=0
end
teammateRoot.Position=vector(0,0,20)
RunService:Frame()
assert(v.playerObjects[remotePlayer].box.Visible,"partial viewport intersection visible")
assert(v.playerObjects[remotePlayer].name.Position.Y>=0,"label remains in viewport")
methods.WorldToViewportPoint=originalProject
teammateRoot.Position=vector(0,0,-20)
RunService:Frame();equal(v.playerObjects[remotePlayer].box.Visible,false,"behind camera hidden")
teammateRoot.Position=vector(0,0,20)
RunService:Frame()
Players.PlayerRemoving:Fire(remotePlayer)
assert(not v.playerObjects[remotePlayer],"departed teammate removed")
remotePlayer:Destroy();remotePlayer=nil
local lateEffect=new("BloomEffect","Bloom",camera)
equal(lateEffect.Enabled,false,"new camera effect")
local lateSmoke=new("Smoke","NewSmoke",Workspace)
equal(lateSmoke.Enabled,false,"future smoke")
local lateVignette=new("ScreenGui","InfectionVignette",gui)
equal(lateVignette.Enabled,false,"respawn overlay")
local nextCamera=new("Camera","Replacement",Workspace)
Workspace.CurrentCamera=nextCamera
equal(camera.FieldOfView,70,"old camera restored")
equal(nextCamera.FieldOfView,100,"replacement camera locked")
equal(lateEffect.Enabled,true,"old camera effect restored")
RunService:Frame();assert(not v.lastError,v.lastError)
equal(v.threatCount,2,"only requested types")
assert(v.threats[bomber] and v.threats[igniter] and not v.threats[normal])
assert(v.setOption("Bombers",false));assert(not v.threats[bomber])
assert(v.setOption("Bombers",true));assert(v.threats[bomber])
v.setOption("ThreatRange",50)
assert(v.threats[bomber] and not v.threats[igniter],"range filtering")
v.setOption("ThreatRange",500)
local function checkRedHighlight(model)
    local highlight = assert(v.threats[model], "missing highlight")
    equal(highlight.Adornee,model,"highlight targets the enemy")
    equal(highlight.DepthMode,Enum.HighlightDepthMode.AlwaysOnTop,"enemy highlights show through walls")
    equal(highlight.FillColor.R,200/255,"red fill")
    equal(highlight.FillColor.G,25/255,"red fill tint")
    equal(highlight.OutlineColor.R,210/255,"red outline")
    equal(highlight.OutlineColor.G,65/255,"red outline tint")
    equal(highlight.FillTransparency,0.82,"faint fill to reduce clutter")
end
checkRedHighlight(bomber)
checkRedHighlight(igniter)
-- Live mobile layout: agent health/type, separate camera body with no Humanoid.
local body=new("Model","m_Zombie",nextCamera)
local ref=new("ObjectValue","ClientRef",bomber)
ref.Value=body
-- A typed rendered model must not consume a second slot for the same agent.
body:SetAttribute("Type","Barrel")
local bodyHum=new("Humanoid","Humanoid",body);bodyHum.Health=100
local bodyRoot=new("Part","HumanoidRootPart",body);bodyRoot.Position=vector(0,0,30)
RunService:Frame()
equal(v.threatCount,2,"agent and rendered body deduplicated")
assert(not v.threats[body],"rendered duplicate has no separate marker")
equal(v.threats[bomber].Adornee,body,"ClientRef rendered body is highlighted")
local replacement=new("Model","m_Zombie",nextCamera)
ref.Value=replacement
RunService:Frame()
equal(v.threats[bomber].Adornee,replacement,"replaced body retargeted")
ref.Value=nil
RunService:Frame()
assert(not v.threats[bomber],"missing rendered body releases highlight")
ref:Destroy();body:Destroy();replacement:Destroy()
RunService:Frame()
checkRedHighlight(bomber)
assert(not v.setOption("ThroughWalls",true))
assert(not v.setOption("ThreatLabels",true))
-- Nutcracker uses hostile bot agents and separate rendered bodies.
local nutMap=new("Model","The Nutcracker",Workspace)
local botsFolder=new("Folder","Bots",Workspace)
local mouse,mouseHealth=zombie("Bot",25);mouse.Parent=botsFolder
mouse:SetAttribute("Nation","MouseKingdom")
local mouseBody=new("Model","m_Zombie",nextCamera)
local mouseRef=new("ObjectValue","ClientRef",mouse);mouseRef.Value=mouseBody
local mouseOrig=new("ObjectValue","Orig",mouseBody);mouseOrig.Value=mouse
mouseRef.Value=nil -- live Nutcracker layout uses the reverse body link

local friendly=zombie("Bot",20);friendly.Parent=botsFolder;friendly:SetAttribute("Nation","ToyKingdom")
local unknown=zombie("Bot",20);unknown.Parent=botsFolder
RunService:Frame()
assert(v.threats[mouse] and v.threats[mouse].Adornee==mouseBody,"mouse agent highlights rendered body")
assert(not v.threats[friendly] and not v.threats[unknown],"other and unidentified bots excluded")
equal(v.threatCount,3,"mouse adds one marker")
assert(v.setOption("NutcrackerEnemies",false));assert(not v.threats[mouse])
assert(v.setOption("NutcrackerEnemies",true));assert(v.threats[mouse])
mouseHealth.Health=0;RunService:Frame();assert(not v.threats[mouse],"dead mouse removed")
mouseHealth.Health=45;RunService:Frame();assert(v.threats[mouse])
nutMap:Destroy();RunService:Frame();assert(not v.threats[mouse],"map removal releases bot marker")
botsFolder:Destroy();mouseBody:Destroy()
local extra={}
for i=1,40 do extra[i]=zombie("Barrel",100+i) end
RunService:Frame();equal(v.threatCount,32,"marker cap")
for _,model in ipairs(extra) do model:Destroy() end
RunService:Frame();equal(v.threatCount,2,"removed enemies cleaned")
local runner=zombie("Fast",15)
local sapper=zombie("Sapper",16)
local armored=zombie("Cuirassier",17)
RunService:Frame()
checkRedHighlight(runner)
checkRedHighlight(sapper)
checkRedHighlight(armored)
local chargeState=new("StringValue","State",armored)
for _,state in ipairs({"BeginCharge", "Charge", "EndCharge", "Impale", "CrashWall", "KnockDown", "FollowPath", ""}) do
    chargeState.Value=state
    RunService:Frame()
    equal(v.threats[armored]~=nil,true,"cuirassier highlighted in every state: "..state)
    if state=="Charge" then checkRedHighlight(armored) end
end
chargeState.Value="Charge"
RunService:Frame()
assert(v.setOption("Cuirassiers",false));assert(not v.threats[armored],"cuirassier toggle")
assert(v.setOption("Cuirassiers",true));checkRedHighlight(armored)
-- Mobile uses agent state while highlighting the separate rendered body.
local armoredBody=new("Model","m_Zombie",nextCamera)
armoredBody:SetAttribute("CurrentState","FollowPath")
local armoredRef=new("ObjectValue","ClientRef",armored)
armoredRef.Value=armoredBody
RunService:Frame()
equal(v.threats[armored].Adornee,armoredBody,"charging agent highlights rendered body")
chargeState.Value="EndCharge";armoredBody:SetAttribute("CurrentState","Charge")
RunService:Frame();assert(v.threats[armored],"cuirassier remains highlighted after charge")
armoredRef:Destroy();armoredBody:Destroy();chargeState:Destroy()
armored:SetAttribute("CurrentState","Charge")
RunService:Frame();checkRedHighlight(armored)
armored:SetAttribute("CurrentState","FollowPath")
RunService:Frame();assert(v.threats[armored],"walking cuirassier remains highlighted")
for _, object in ipairs(v.markerFolder:GetDescendants()) do
    assert(object:IsA("Highlight"), "only native highlights are created")
end
runner:Destroy();sapper:Destroy();armored:Destroy()
local runners={}
for i=1,40 do runners[i]=zombie("Fast",5+i/10) end
RunService:Frame()
equal(v.threatCount,32,"crowded marker cap")
assert(v.threats[bomber] and v.threats[igniter],"explosive threats prioritized over closer runners")
for _,model in ipairs(runners) do model:Destroy() end
RunService:Frame()
bomberHum.Health=0;RunService:Frame();assert(not v.threats[bomber])
assert(v.setOption("FullBright",false))
equal(Lighting.Brightness,1,"brightness restored")
equal(colorEffect.Enabled,true,"grade restored")
Lighting.Brightness=2;equal(Lighting.Brightness,2,"disabled guard yields")
assert(v.setOption("FullBright",true));equal(Lighting.Brightness,3)
assert(v.setOption("CleanEffects",false));equal(smoke.Enabled,true);equal(particles.Value,true)
assert(v.setOption("LockFOV",false));equal(nextCamera.FieldOfView,70)
assert(v.setOption("LockFOV",true));equal(nextCamera.FieldOfView,100)
assert(not v.setOption("ThreatRange",0/0));assert(not v.setOption("FOV",120))
Workspace.CurrentCamera=nil;RunService:Frame();assert(not v.lastError,v.lastError)
assert(v.setOption("InfectionMeter",false))
assert(v.setOption("InfectionMeter",true))
for _,drawing in ipairs(drawingObjects) do
    if not drawing.Removed then assert(not drawing.Visible,"no stale overlay without camera") end
end
Workspace.CurrentCamera=nextCamera
v.setOption("Igniters",false)
loadVisuals()
assert(v.destroyed,"previous instance unloaded")
v=env.GBVisuals
equal(v.settings.Igniters,true,"automatic defaults restored on rerun")
RunService:Frame();assert(not v.lastError,v.lastError)
v.destroy();v.destroy()
equal(nextCamera.FieldOfView,70,"unload FOV")
equal(Lighting.Brightness,1,"unload brightness")
assert(next(RunService.steps)==nil,"render callback removed")
assert(next(v.guards)==nil and next(v.threats)==nil,"guards and threats cleared")
for _,o in ipairs(drawingObjects) do assert(o.Removed,"drawing leak") end
Lighting.Brightness=7;equal(Lighting.Brightness,7,"callbacks disconnected")
-- Native threat controls still operate if the executor lacks Drawing.
Drawing=nil
loadVisuals();v=env.GBVisuals
RunService:Frame();assert(not v.lastError,v.lastError)
equal(nextCamera.FieldOfView,100)
assert(v.drawingUnavailable,"missing Drawing detected")
assert(v.threats[igniter],"native markers survive absent Drawing")
v.destroy()
print("PASS: automatic defaults, no controls, FOV, flashes, camera swaps, effects, threat types / priority / lifecycle, player ESP, rerun, cleanup, Drawing fallback")
