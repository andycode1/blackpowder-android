-- Batch building/repair requests using an owned Hammer, including in Backpack.
-- Server acceptance determines actual repair speed and range.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBAutoRepair then env.GBAutoRepair.destroy() end
local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
-- Keep distant low-health structures out of the queue before sorting by health.
local DEFAULT_RANGE = 12
local state = {
    enabled = true, range = DEFAULT_RANGE, interval = 0.15, maxTargets = 4,
    requests = 0, batches = 0, eligibleTargets = 0, lastBatchSize = 0,
    animations = true, swingAnimations = 0,
}
env.GBAutoRepair = state
local elapsed, nextOrder = 0, 0
local connections, tracked = {}, {}
local destroyed = false
local animationTool, animationController, animationChecked = nil, nil, 0
local repairTrack, ownsRepairTrack, nextAnimation = nil, false, 0
local function stopRepairAnimation()
    if repairTrack and ownsRepairTrack then pcall(function() repairTrack:Stop(0.1) end) end
    repairTrack, ownsRepairTrack = nil, false
end
local function animateRepair(player, character, hammer)
    if not state.animations or hammer.Parent ~= character then stopRepairAnimation(); return end
    local now = os.clock()
    if animationTool ~= hammer or not animationController or now - animationChecked >= 0.75 then
        if animationTool ~= hammer then stopRepairAnimation(); nextAnimation = 0 end
        animationTool, animationController, animationChecked = hammer, nil, now
        if type(filtergc) == 'function' then
            local ok, list = pcall(filtergc, 'table', {Keys={'tool','equipped','player'}}, false)
            if ok and type(list) == 'table' then
                for _, controller in ipairs(list) do
                    if controller.player == player and controller.tool == hammer and controller.equipped
                        and controller.character == character then animationController = controller; break end
                end
            end
        end
    end
    local controller = animationController
    local track = controller and controller.equipped and controller.animations and controller.animations.Hit
    if not track or track.IsPlaying or now < nextAnimation then return end
    -- Match the hammer's normal visual cadence, independently of repair batches.
    track:Play(0.1)
    repairTrack, ownsRepairTrack = track, true
    nextAnimation = now + 0.5
    state.swingAnimations = state.swingAnimations + 1
end
local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end
local function setting(value, fallback, minimum, maximum)
    if not finite(value) then return fallback end
    return math.clamp(value, minimum, maximum)
end
local function track(health)
    if (health.Name == 'BuildingHealth' or health.Name == 'ConstructHealth')
        and (health:IsA('NumberValue') or health:IsA('IntValue')) and not tracked[health] then
        nextOrder = nextOrder + 1
        tracked[health] = nextOrder
    end
end
function state.destroy()
    if destroyed then return end
    destroyed, state.enabled = true, false
    stopRepairAnimation()
    for _, connection in ipairs(connections) do connection:Disconnect() end
    table.clear(connections)
    table.clear(tracked)
    state.status = 'Stopped'
    state.lastBatchSize, state.eligibleTargets = 0, 0
    if env.GBAutoRepair == state then env.GBAutoRepair = nil end
end
-- Cache membership once; health, position and ownership are read fresh each tick.
table.insert(connections, workspace.DescendantAdded:Connect(track))
table.insert(connections, workspace.DescendantRemoving:Connect(function(object)
    tracked[object] = nil
end))
for _, health in ipairs(workspace:QueryDescendants('#BuildingHealth, #ConstructHealth')) do track(health) end
local function candidate(health, origin, range, order)
    local owner = health.Parent
    if not owner or not owner:IsA('PVInstance') then return end
    -- Map doors, boat barricades and objective structures can use the same
    -- repair protocol outside Workspace.Buildings. Discover them map-wide.
    if health.Name ~= 'BuildingHealth' and health.Name ~= 'ConstructHealth' then return end
    local value = health.Value
    local maximum = health:GetAttribute('MaxHealth')
    if not finite(maximum) then maximum = owner:GetAttribute('MaxHealth') end
    if not finite(value) or not finite(maximum) or maximum <= 0 or value <= 0 or value >= maximum then return end
    local distance = (origin - owner:GetPivot().Position).Magnitude
    if not finite(distance) or distance > range then return end
    return {health = health, value = value, ratio = value / maximum, distance = distance, order = order}
end
local function step()
    state.lastBatchSize, state.eligibleTargets = 0, 0
    local player = Players.LocalPlayer
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass('Humanoid')
    if not humanoid or humanoid.Health <= 0 then state.status = 'Waiting for spawn'; return end
    local care=env.GBTeamCare
    if care and care.shouldHold() then state.status='Yielding to surgeon treatment';return end
    local backpack = player:FindFirstChildOfClass('Backpack')
    local hammer = character:FindFirstChild('Hammer') or (backpack and backpack:FindFirstChild('Hammer'))
    local remote = hammer and hammer:FindFirstChild('RemoteEvent')
    if not remote or not remote:IsA('RemoteEvent') then state.status = 'Owned hammer required'; return end
    if hammer:FindFirstChild('Deconstruct') then state.status = 'Deconstruction mode; repair paused'; return end
    local origin = character:GetPivot().Position
    local range = setting(state.range, DEFAULT_RANGE, 0, 500)
    local limit = math.floor(setting(state.maxTargets, 4, 1, 8))
    local candidates = {}
    for health, order in pairs(tracked) do
        local target = candidate(health, origin, range, order)
        if target then table.insert(candidates, target) end
    end
    table.sort(candidates, function(a, b)
        if a.ratio ~= b.ratio then return a.ratio < b.ratio end
        if a.value ~= b.value then return a.value < b.value end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.order < b.order
    end)
    state.eligibleTargets = #candidates
    if #candidates == 0 then state.status = 'No damaged buildings in range'; return end
    for index = 1, math.min(limit, #candidates) do
        if destroyed or not state.enabled then break end
        local target = candidates[index]
        -- FireServer does not yield: distinct targets are dispatched in one heartbeat.
        local ok, err = pcall(function() remote:FireServer('Repair', target.health) end)
        if ok then
            state.requests = state.requests + 1
            state.lastBatchSize = state.lastBatchSize + 1
            if state.lastBatchSize == 1 then
                state.lastDistance, state.lastHealthRatio = target.distance, target.ratio
            end
        else
            state.lastError = tostring(err)
        end
    end
    if state.lastBatchSize > 0 then
        state.batches = state.batches + 1
        state.status = 'Build/repair batch requested'
        local ok, err = pcall(animateRepair, player, character, hammer)
        if not ok then state.lastAnimationError = tostring(err) end
    else
        state.status = 'Repair request failed'
    end
end
table.insert(connections, RunService.Heartbeat:Connect(function(dt)
    if destroyed then return end
    if not state.enabled then elapsed = 0; stopRepairAnimation(); return end
    local character = Players.LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass('Humanoid')
    if not state.animations or not character or not humanoid or humanoid.Health <= 0
        or (animationTool and animationTool.Parent ~= character) then stopRepairAnimation() end
    elapsed = elapsed + dt
    local interval = setting(state.interval, 0.15, 0.05, 5)
    if elapsed < interval then return end
    -- Never catch up with a burst after a stalled frame.
    elapsed = elapsed % interval
    local ok, err = pcall(step)
    if not ok or state.lastBatchSize == 0 then stopRepairAnimation() end
    if not ok then state.lastError, state.status = tostring(err), 'Repair scan failed' end
end))
