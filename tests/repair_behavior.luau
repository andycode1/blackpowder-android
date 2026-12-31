-- Extend the instance model only for the repair protocol.
local originalIsA = methods.IsA
local originalQuery = methods.QueryDescendants
function methods:QueryDescendants(selector)
    if selector ~= '#BuildingHealth, #ConstructHealth' then return originalQuery(self, selector) end
    local result = {}
    for _, object in ipairs(self:GetDescendants()) do
        if object.Name == 'BuildingHealth' or object.Name == 'ConstructHealth' then
            table.insert(result, object)
        end
    end
    return result
end
function methods:IsA(class)
    if class == 'PVInstance' then return self.ClassName == 'Model' or self.ClassName == 'Part' end
    return originalIsA(self, class)
end
function methods:GetPivot() return {Position = self.Position or vector(0, 0, 0)} end
local character = new('Model', 'Character', Workspace)
player.Character = character
local humanoid = new('Humanoid', 'Humanoid', character)
humanoid.Health = 100
local backpack = new('Backpack', 'Backpack', player)
local hammer = new('Tool', 'Hammer', backpack)
local remote = new('RemoteEvent', 'RemoteEvent', hammer)
local calls = {}
function remote:FireServer(action, health)
    equal(action, 'Repair', 'repair action')
    if health.fail then error('simulated send failure') end
    table.insert(calls, health)
end
local buildings = new('Folder', 'Buildings', Workspace)
local function target(name, value, maximum, distance, parent)
    local model = new('Model', name, parent or buildings)
    model.Position = vector(distance or 10, 0, 0)
    local health = new('NumberValue', name == 'Construction' and 'ConstructHealth' or 'BuildingHealth', model)
    health.Value = value
    health:SetAttribute('MaxHealth', maximum)
    return health
end
local near = target('Near', 90, 100, 1)
local weak = target('Weak', 20, 200, 7)
local small = target('Small', 5, 10, 6)
local medium = target('Medium', 40, 100, 10)
local full = target('Full', 100, 100)
local dead = target('Dead', 0, 100)
local far = target('Far', 1, 100, 30)
local malformed = target('Bad', 1, 0)
loadRepair()
local state = env.GBAutoRepair
equal(state.range, 12, 'close-range default')
local function tick(dt) RunService.Heartbeat:Fire(dt or 0.16); assert(not state.lastError, state.lastError) end
local function reset() table.clear(calls) end
tick()
reset()
env.GBTeamCare={shouldHold=function() return true end}
tick();equal(#calls,0,'safe treatment pauses passive repair requests')
env.GBTeamCare.shouldHold=function() return false end
tick();equal(#calls,4,'danger releases repair hold along with treatment')
env.GBTeamCare=nil;reset()
local deconstruct = new('Folder', 'Deconstruct', hammer)
tick(); equal(#calls, 0, 'repair never sends deconstruction hits')
deconstruct:Destroy()
tick()
equal(#calls, 4, 'four requests in one tick')
equal(calls[1], weak, 'percentage health beats distance and absolute health')
equal(calls[2], medium, 'second weakest')
equal(calls[3], small, 'third weakest')
equal(calls[4], near, 'nearest healthy target last')
equal(state.eligibleTargets, 4, 'ignore dead, full, invalid and distant')
-- Map-owned repairs use the same protocol outside the player-build folder.
local map = new('Model', 'Map', Workspace)
local boat = new('Model', 'Boat', map)
local mapRepair = target('BoatBarricade', 1, 100, 5, boat)
reset(); tick(); equal(calls[1], mapRepair, 'map boat repair is eligible')
mapRepair.Value = 100
reset(); tick()
for _, health in ipairs(calls) do assert(health ~= mapRepair, 'full map repairs are skipped') end
mapRepair.Value = 0
reset(); tick()
for _, health in ipairs(calls) do assert(health ~= mapRepair, 'destroyed map repairs are skipped') end
map:Destroy()
reset(); tick(0.02); equal(#calls, 0, 'interval respected')
-- A much weaker distant structure must not occupy a repair slot.
far.Parent.Position = vector(8, 0, 0)
reset(); tick(); equal(calls[1], far, 'weak target becomes eligible when nearby')
far.Parent.Position = vector(30, 0, 0)
reset(); tick()
for _, health in ipairs(calls) do assert(health ~= far, 'target leaving range is excluded') end
character.Position = vector(25, 0, 0)
reset(); tick(); equal(#calls, 1, 'range follows character movement')
equal(calls[1], far, 'walking up to a target enables repair')
character.Position = vector(0, 0, 0)
-- Fresh replicated health changes reorder the next batch.
weak.Value = 200
small.Value = 1
reset(); tick(); equal(calls[1], small, 'health changes reprioritize')
-- New construction and ordinary repairs share one heartbeat; no folder rescan.
local construct = target('Construction', 1, 100, 8, Workspace)
reset(); tick(); equal(calls[1], construct, 'new construction discovered')
equal(#calls, 4, 'build and repair share batch')
construct.Parent:Destroy()
reset(); tick(); equal(#calls, 3, 'removed targets pruned')
local fallback = target('Fallback', 2, nil, 10)
fallback.Parent:SetAttribute('MaxHealth', 100)
reset(); tick(); equal(calls[1], fallback, 'parent max health supported')
-- No catch-up burst after lag; bounded settings cannot create unbounded batches.
state.maxTargets = 999
reset(); tick(10); equal(#calls, 4, 'lag does not replay missed batches')
state.maxTargets = 1
reset(); tick(); equal(#calls, 1, 'configurable single target')
state.interval = 0
state.enabled = false; tick(0); state.enabled = true
reset(); tick(0.001); equal(#calls, 0, 'minimum interval prevents per-frame flood')
state.interval = 0 / 0; state.maxTargets = 0 / 0; state.range = 0 / 0
reset(); tick(); equal(#calls, 4, 'invalid settings use defaults')
state.enabled = false
reset(); tick(2); equal(#calls, 0, 'disabled')
state.enabled = true; humanoid.Health = 0
tick(); equal(#calls, 0, 'dead player skipped')
humanoid.Health = 100; hammer.Parent = nil
tick(); equal(#calls, 0, 'owned hammer required')
hammer.Parent = character
tick(); equal(#calls, 4, 'equipped hammer works')
-- One failed target does not prevent requests for the rest of the batch.
fallback.fail = true
reset(); RunService.Heartbeat:Fire(0.16)
equal(#calls, 3, 'send failure isolated')
assert(state.lastError, 'send failure reported')
fallback.fail = nil; state.lastError = nil
-- Re-execution disconnects all previous listeners and the heartbeat.
loadRepair()
local previous = state
state = env.GBAutoRepair
reset(); tick(); equal(#calls, 4, 'one loop after re-execution')
equal(previous.status, 'Stopped', 'old loop stopped')
state.destroy(); state.destroy()
reset(); RunService.Heartbeat:Fire(1); equal(#calls, 0, 'destroy is idempotent')
equal(env.GBAutoRepair, nil, 'global cleared')
print('Auto repair behavior checks passed')
