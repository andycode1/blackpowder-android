-- Sapper loader: self-contained visuals, repair, parry and loader-specific Kiara.
-- Build means progressing/repairing placed structures, not placing blueprints.
local loaderEnv = (type(getgenv) == 'function' and getgenv()) or _G
local oldLoader = loaderEnv.SapperLoader
if type(oldLoader) == 'table' and type(oldLoader.destroy) == 'function' then
    pcall(oldLoader.destroy)
end
local loader = {version = '1.2', components = {}, errors = {}, stopped = false}
loaderEnv.SapperLoader = loader
local componentKeys = {visuals = 'GBVisuals', build = 'GBAutoRepair', parry = 'GBAutoShove', aura = 'GBKillAura'}
function loader.destroy()
    if loader.stopped then return end
    loader.stopped = true
    for _, name in ipairs({'aura', 'parry', 'build', 'visuals'}) do
        local component = loader.components[name]
        if component and loaderEnv[componentKeys[name]] == component and type(component.destroy) == 'function' then
            local ok, err = pcall(component.destroy)
            if not ok then loader.errors[name .. 'Cleanup'] = tostring(err) end
        end
    end
    if loaderEnv.SapperLoader == loader then loaderEnv.SapperLoader = nil end
end
local function start(name, initialize)
    local key = componentKeys[name]
    local previous = loaderEnv[key]
    if name=='visuals' and loaderEnv.GBMobileLowActive then
        if previous and previous.destroy then previous.destroy() end
        local skipped={mobileSkipped=true}
        function skipped.destroy() if loaderEnv.GBVisuals==skipped then loaderEnv.GBVisuals=nil end end
        loaderEnv.GBVisuals=skipped;loader.components.visuals=skipped
        return
    end
    local ok, err = pcall(initialize)
    local component = loaderEnv[key]
    if type(component) == 'table' and component ~= previous then loader.components[name] = component end
    if not ok then
        loader.errors[name] = tostring(err)
        warn('[Sapper Loader] ' .. name .. ' failed: ' .. tostring(err))
    elseif not loader.components[name] then
        loader.errors[name] = 'Component did not initialize'
        warn('[Sapper Loader] ' .. name .. ' did not initialize')
    end
end

start('visuals', function()
-- BEGIN EMBEDDED gb_visuals.lua
-- gb_visuals.lua
-- Automatic visuals: no settings menu, buttons or keybinds.
-- FOV stays at the original script's 100; re-execution is safe.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

-- ---------------------------------------------------------------------------
-- teardown of a previous run
-- ---------------------------------------------------------------------------
local env = (type(getgenv) == "function" and getgenv()) or _G
local previous = env.GBVisuals
if type(previous) == "table" and type(previous.destroy) == "function" then
    pcall(previous.destroy)
end

local V = {
    version = "2.3.0-auto",
    drawings = {},
    connections = {},
    playerObjects = {},
    guards = {},
    renderGuards = {},
    threats = {},
    destroyed = false,
}
env.GBVisuals = V
V.settings = {
    LockFOV = true, FOV = 100, FullBright = true, CleanEffects = true,
    PlayerESP = true, InfectionMeter = true, Bombers = true, Igniters = true,
    Runners = true, Sappers = true, Cuirassiers = true, NutcrackerEnemies = true, ThreatRange = 500, PlayerRange = 500,
}
-- drawing registry survives re-exec: any Drawing left behind by an instance that
-- could not tear down cleanly would otherwise freeze on screen as a stale box.
local registryKey = "__GBVisualsDrawings"
local DrawingRegistry = env[registryKey] or {}
env[registryKey] = DrawingRegistry
for key, value in pairs(DrawingRegistry) do
    local orphan = type(key) == "number" and value or key
    pcall(function()
        orphan.Visible = false
        orphan:Remove()
    end)
    DrawingRegistry[key] = nil
end

local localPlayer = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local function try(fn)
    local ok = pcall(fn)
    return ok
end

local function set(object, property, value)
    try(function()
        if object[property] ~= value then object[property] = value end
    end)
end

-- ---------------------------------------------------------------------------
-- Property guards: fix changes immediately, with a late render pass as backup.
-- Each property remembers its pre-script value for toggles and unload.
-- ---------------------------------------------------------------------------
local function connect(signal, callback)
    local connection = signal:Connect(callback)
    V.connections[connection] = true
    return connection
end

local function enforce(record)
    if V.destroyed or record.writing then return end
    if V.settings[record.group] then
        record.writing = true
        set(record.object, record.property, record.value)
        record.writing = false
        record.applied = true
    elseif record.applied then
        record.applied = false
        record.writing = true
        set(record.object, record.property, record.original)
        record.writing = false
    end
end

local function guard(object, property, value, group, renderGuard)
    local properties = V.guards[object]
    if not properties then properties = {}; V.guards[object] = properties end
    if properties[property] then return end
    local ok, original = pcall(function() return object[property] end)
    if not ok then return end
    local record = {
        object = object, property = property, value = value,
        original = original, group = group, renderGuard = renderGuard,
    }
    properties[property] = record
    if renderGuard then V.renderGuards[record] = true end
    record.connection = object:GetPropertyChangedSignal(property):Connect(function()
        enforce(record)
    end)
    enforce(record)
end

local function release(object)
    local properties = V.guards[object]
    if not properties then return end
    V.guards[object] = nil
    for _, record in pairs(properties) do
        V.renderGuards[record] = nil
        record.connection:Disconnect()
        if record.applied then set(object, record.property, record.original) end
    end
end

local LIGHTING_VALUES = {
    Brightness = 3, Ambient = Color3.new(1, 1, 1), OutdoorAmbient = Color3.new(1, 1, 1),
    ClockTime = 12, FogStart = 0, FogEnd = 100000, GlobalShadows = false,
    EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 0, ExposureCompensation = 0,
    ColorShift_Top = Color3.new(0, 0, 0), ColorShift_Bottom = Color3.new(0, 0, 0),
}
for property, value in pairs(LIGHTING_VALUES) do
    guard(Lighting, property, value, "FullBright", true)
end

local function trackLightingEffect(object)
    if object:IsA("Atmosphere") then
        for _, property in ipairs({"Density", "Haze", "Glare", "Offset"}) do
            guard(object, property, 0, "FullBright", true)
        end
    elseif object:IsA("PostEffect") then
        -- Includes camera-local and newly created effects, not just Lighting.
        guard(object, "Enabled", false, "FullBright", true)
    end
end

local OPTION_VALUES = {
    CastShadows = false, Particles = false, ParticleLevel = 0, GunSmoke = false,
    BulletHoles = false, Ragdolls = false, Gore = false, LowHealth = false,
    NameTags = true, Brightness = 1, Contrast = 0,
}
local function trackOption(object)
    local value = OPTION_VALUES[object.Name]
    if value == nil then return end
    if object:IsA("BoolValue") or object:IsA("NumberValue") or object:IsA("IntValue") then
        guard(object, "Value", value, "CleanEffects", false)
    end
end

local function trackGui(object)
    if object.Name == "BloodLossVignette" or object.Name == "InfectionVignette" then
        if object:IsA("ScreenGui") then guard(object, "Enabled", false, "FullBright", true)
        elseif object:IsA("GuiObject") then guard(object, "Visible", false, "FullBright", true) end
    end
end

local STRIP_CLASSES = {
    ParticleEmitter = "Enabled", Smoke = "Enabled", Sparkles = "Enabled",
    Beam = "Enabled", Trail = "Enabled", Explosion = "Visible",
}
local FIRE_WORDS = {"fire", "flame", "burn", "ignit", "lamp", "torch", "candle", "ember", "fuse"}
local function isFireEffect(instance)
    local node = instance
    for _ = 1, 5 do
        if not node then break end
        local name = string.lower(node.Name)
        for _, word in ipairs(FIRE_WORDS) do
            if string.find(name, word, 1, true) then return true end
        end
        node = node.Parent
    end
    return false
end
local function trackWorldEffect(object)
    local property = STRIP_CLASSES[object.ClassName]
    if property and not isFireEffect(object) then
        guard(object, property, false, "CleanEffects", false)
    end
end

-- Query filtering is used when available; older clients need a one-time fallback.
local function query(root, selector)
    local ok, result = pcall(function() return root:QueryDescendants(selector) end)
    if ok then return result end
    return root:GetDescendants()
end
for _, object in ipairs(query(Lighting, "Atmosphere, PostEffect")) do trackLightingEffect(object) end
connect(Lighting.DescendantAdded, trackLightingEffect)
connect(Lighting.DescendantRemoving, release)
for _, object in ipairs(query(Workspace, "ParticleEmitter, Smoke, Sparkles, Beam, Trail, Explosion")) do
    trackWorldEffect(object)
end
connect(Workspace.DescendantAdded, function(object)
    trackWorldEffect(object)
    local current = Workspace.CurrentCamera
    if current and object:IsDescendantOf(current) then trackLightingEffect(object) end
end)
connect(Workspace.DescendantRemoving, release)

local playerGui, options
local guiConnections, optionConnections = {}, {}
local function disconnectGroup(group)
    for _, connection in ipairs(group) do
        connection:Disconnect()
        V.connections[connection] = nil
    end
    table.clear(group)
end
local function attachOptions()
    local current = localPlayer:FindFirstChild("Options")
    if options == current then return end
    disconnectGroup(optionConnections)
    if options then
        for _, object in ipairs(options:GetChildren()) do release(object) end
    end
    options = current
    if not options then return end
    for _, object in ipairs(options:GetChildren()) do trackOption(object) end
    optionConnections[1] = connect(options.ChildAdded, trackOption)
    optionConnections[2] = connect(options.ChildRemoved, release)
end
local function attachGui()
    local current = localPlayer:FindFirstChildOfClass("PlayerGui")
    if playerGui == current then return end
    disconnectGroup(guiConnections)
    if playerGui then
        for _, object in ipairs(query(playerGui, "ScreenGui, GuiObject")) do release(object) end
    end
    playerGui = current
    if not playerGui then return end
    for _, object in ipairs(query(playerGui, "ScreenGui, GuiObject")) do trackGui(object) end
    guiConnections[1] = connect(playerGui.DescendantAdded, trackGui)
    guiConnections[2] = connect(playerGui.DescendantRemoving, release)
end
connect(localPlayer.ChildAdded, function() attachOptions(); attachGui() end)
connect(localPlayer.ChildRemoved, function() attachOptions(); attachGui() end)
attachOptions()
attachGui()

local cameraConnection
local function attachCamera()
    if cameraConnection then
        cameraConnection:Disconnect()
        V.connections[cameraConnection] = nil
    end
    if camera then
        release(camera)
        for _, object in ipairs(query(camera, "Atmosphere, PostEffect")) do release(object) end
    end
    camera = Workspace.CurrentCamera
    if not camera then return end
    guard(camera, "FieldOfView", V.settings.FOV, "LockFOV", true)
    for _, object in ipairs(query(camera, "Atmosphere, PostEffect")) do trackLightingEffect(object) end
    cameraConnection = connect(camera.DescendantAdded, trackLightingEffect)
end
connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), attachCamera)
attachCamera()

-- ---------------------------------------------------------------------------
-- ESP
-- ---------------------------------------------------------------------------
local esp = {
    playerColor = Color3.fromRGB(120, 225, 255),
    healthGood = Color3.fromRGB(80, 240, 110),
    healthBad = Color3.fromRGB(255, 70, 70),
}

local function draw(class, props)
    if V.drawingUnavailable then return nil end
    local ok, object = pcall(function() return Drawing.new(class) end)
    if not ok or not object then V.drawingUnavailable = true; return nil end
    for property, value in pairs(props or {}) do set(object, property, value) end
    V.drawings[object] = true
    DrawingRegistry[object] = true
    return object
end

local function removeDrawings(bundle)
    if not bundle then return end
    for _, object in pairs(bundle) do
        pcall(function() object.Visible = false; object:Remove() end)
        V.drawings[object] = nil
        DrawingRegistry[object] = nil
    end
end

local function createBundle()
    return {
        box = draw("Square", {
            Thickness = 1, Filled = false, Visible = false,
            Color = esp.playerColor, Transparency = 1,
        }),
        hpBack = draw("Square", {
            Thickness = 1, Filled = true, Visible = false,
            Color = Color3.fromRGB(0, 0, 0), Transparency = 0.4,
        }),
        hpFill = draw("Square", {
            Thickness = 1, Filled = true, Visible = false,
            Color = esp.healthGood, Transparency = 1,
        }),
        name = draw("Text", {
            Size = 14, Center = true, Outline = true, Visible = false,
            Color = Color3.fromRGB(255, 255, 255), Transparency = 1, Font = 2,
        }),
        info = draw("Text", {
            Size = 12, Center = true, Outline = true, Visible = false,
            Color = Color3.fromRGB(215, 215, 215), Transparency = 1, Font = 2,
        }),
        head = draw("Circle", {
            Thickness = 1, Filled = true, Visible = false,
            Color = esp.playerColor, Transparency = 0.35,
            Radius = 3,
        }),
    }
end

local function hide(bundle)
    if not bundle then return end
    for _, object in pairs(bundle) do
        -- Drawing objects are userdata, not tables: no type gate here
        pcall(function() if object.Visible then object.Visible = false end end)
    end
end

-- ---------------------------------------------------------------------------
-- infection meter (bottom right, always on screen)
-- ---------------------------------------------------------------------------
local meter = {
    width = 170,
    height = 14,
    margin = 22,
    rightOffset = 118,  -- extra clearance from the bottom-right badge / hotbar UI
    labelGap = 19,
}

local meterBack = draw("Square", {
    ZIndex = 1,
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(0, 0, 0), Transparency = 0.45,
})
local meterFill = draw("Square", {
    ZIndex = 2,
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(100, 220, 130), Transparency = 0.85,
})
local meterBorder = draw("Square", {
    Thickness = 1, Filled = false, Visible = false,
    Color = Color3.fromRGB(235, 235, 235), Transparency = 0.45,
})
local meterTurnTick = draw("Square", {
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(255, 255, 255), Transparency = 0.35,
})
local meterLabel = draw("Text", {
    ZIndex = 4,
    Size = 15, Center = false, Outline = true, Visible = false,
    Color = Color3.fromRGB(180, 255, 200), Transparency = 1, Font = 2,
})
-- dark plate behind the label so the text reads against any background
local meterLabelBack = draw("Square", {
    ZIndex = 1,
    Thickness = 1, Filled = true, Visible = false,
    Color = Color3.fromRGB(0, 0, 0), Transparency = 0.45,
})

local function infectionValue()
    local character = localPlayer.Character
    local userStates = character and character:FindFirstChild("UserStates")
    local infected = userStates and userStates:FindFirstChild("Infected")
    if infected and (infected:IsA("NumberValue") or infected:IsA("IntValue")) then
        local value = infected.Value
        if value == value and math.abs(value) < math.huge then return value end
    end
    return nil
end

local meterObjects = {meterBack, meterFill, meterBorder, meterTurnTick, meterLabel, meterLabelBack}
local function renderInfectionMeter()
    if not (meterBack and meterFill and meterBorder and meterTurnTick and meterLabel and meterLabelBack) then return end
    for _, object in pairs(meterObjects) do
        object.Visible = V.settings.InfectionMeter and camera ~= nil
    end
    if not V.settings.InfectionMeter or not camera then return end
    local viewport = camera.ViewportSize
    local left = math.max(8, viewport.X - meter.width - meter.margin - meter.rightOffset)
    local top = viewport.Y - meter.height - meter.margin
    local value = infectionValue()
    local ratio = math.clamp((value or 0) / 100, 0, 1)

    local color, textColor, label
    if not value then
        color = Color3.fromRGB(170, 170, 170)
        textColor = Color3.fromRGB(225, 225, 225)
        label = "INFECTION  --"
    elseif value >= 80 then
        color = Color3.fromRGB(255, 60, 60)
        textColor = Color3.fromRGB(210, 65, 65)
        label = ("INFECTION  %d%%  TURN"):format(math.floor(value))
    elseif value >= 50 then
        color = Color3.fromRGB(255, 175, 60)
        textColor = Color3.fromRGB(255, 210, 120)
        label = ("INFECTION  %d%%  TURN"):format(math.floor(value))
    else
        color = Color3.fromRGB(100, 220, 130)
        textColor = Color3.fromRGB(150, 255, 180)
        label = ("INFECTION  %d%%"):format(math.floor(value))
    end

    meterBack.Size = Vector2.new(meter.width, meter.height)
    meterBack.Position = Vector2.new(left, top)
    meterBorder.Size = Vector2.new(meter.width, meter.height)
    meterBorder.Position = Vector2.new(left, top)
    meterFill.Size = Vector2.new(math.max(0, meter.width * ratio), meter.height)
    meterFill.Position = Vector2.new(left, top)
    meterFill.Color = color
    meterTurnTick.Size = Vector2.new(1, meter.height)
    meterTurnTick.Position = Vector2.new(left + meter.width * 0.5, top)

    meterLabel.Text = label
    meterLabel.Color = textColor
    meterLabel.Position = Vector2.new(left, top - meter.labelGap)
    -- plate sits behind the text (15px font ≈ 7.6px per glyph, 11px line box)
    local labelWidth = #label * 7.6 + 6
    meterLabelBack.Size = Vector2.new(labelWidth, 15)
    meterLabelBack.Position = Vector2.new(left - 3, top - meter.labelGap - 1)
    meterLabelBack.Transparency = 0.45

    -- pulse when one hit away from turning
    if value and value >= 50 then
        local pulse = 0.5 + 0.5 * math.sin(os.clock() * 6)
        meterFill.Transparency = 0.7 + pulse * 0.25
    else
        meterFill.Transparency = 0.85
    end

    meterBack.Visible = true
    meterBorder.Visible = true
    meterFill.Visible = true
    meterTurnTick.Visible = true
    meterLabel.Visible = true
    meterLabelBack.Visible = true
end

local function bundleFor(store, key, factory)
    local bundle = store[key]
    if not bundle then
        bundle = factory()
        if not (bundle.box and bundle.hpBack and bundle.hpFill and bundle.name and bundle.info and bundle.head) then
            removeDrawings(bundle)
            return nil
        end
        store[key] = bundle
    end
    return bundle
end

local function project(worldPoint)
    local point, onScreen = camera:WorldToViewportPoint(worldPoint)
    if not point or point.Z <= 0.05 then return nil end
    return point, onScreen
end

local function healthColor(ratio)
    local good, bad = esp.healthGood, esp.healthBad
    return Color3.new(
        bad.R + (good.R - bad.R) * ratio,
        bad.G + (good.G - bad.G) * ratio,
        bad.B + (good.B - bad.B) * ratio
    )
end

local infoTimes = {}
local function renderPlayer(player)
    if player == localPlayer then return end
    if V.drawingUnavailable then hide(V.playerObjects[player]); return end
    if not V.settings.PlayerESP then hide(V.playerObjects[player]); return end
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not (humanoid and root and humanoid.Health > 0) then
        hide(V.playerObjects[player])
        return
    end
    local topWorld = root.Position + Vector3.new(0, 2.8, 0)
    local bottomWorld = root.Position - Vector3.new(0, 3.0, 0)
    -- facing gate: a box must never be drawn for something behind the camera.
    -- LookVector dot is authoritative even when an executor's projection is sloppy.
    local cameraCFrame = camera.CFrame
    local offset = root.Position - cameraCFrame.Position
    local distance = offset.Magnitude
    if distance > V.settings.PlayerRange then
        hide(V.playerObjects[player])
        return
    end
    if offset:Dot(cameraCFrame.LookVector) <= 0.5 then
        hide(V.playerObjects[player])
        return
    end
    local topPoint = project(topWorld)
    local bottomPoint = project(bottomWorld)
    if not (topPoint and bottomPoint) then
        hide(V.playerObjects[player])
        return
    end
    local height = math.abs(bottomPoint.Y - topPoint.Y)
    if height < 4 then
        hide(V.playerObjects[player])
        return
    end
    -- belt and braces: some executors report onScreen for points outside the frame
    local viewport = camera.ViewportSize
    local guard = 40
    if math.max(topPoint.X, bottomPoint.X) < -guard or math.min(topPoint.X, bottomPoint.X) > viewport.X + guard
        or math.max(topPoint.Y, bottomPoint.Y) < 0 or math.min(topPoint.Y, bottomPoint.Y) > viewport.Y then
        hide(V.playerObjects[player])
        return
    end
    local width = math.max(4, height * 0.5)
    local left = topPoint.X - width / 2
    local maxHealth = math.max(1, humanoid.MaxHealth)
    local ratio = math.clamp(humanoid.Health / maxHealth, 0, 1)
    local bundle = bundleFor(V.playerObjects, player, createBundle)
    if not bundle then return end

    bundle.box.Visible = true
    bundle.box.Color = esp.playerColor
    bundle.box.Transparency = 0.85
    bundle.box.Size = Vector2.new(width, height)
    bundle.box.Position = Vector2.new(left, topPoint.Y)

    bundle.name.Visible = true
    local displayName = player.DisplayName
    local name = displayName and displayName ~= "" and displayName or player.Name
    if bundle.name.Text ~= name then bundle.name.Text = name end
    bundle.name.Color = esp.playerColor
    local labelTop = math.max(2, topPoint.Y - 30)
    bundle.name.Position = Vector2.new(topPoint.X, labelTop)

    bundle.info.Visible = true
    local now = os.clock()
    if not infoTimes[player] or now >= infoTimes[player] then
        local text = ("%d studs  %d hp"):format(math.floor(distance), math.floor(humanoid.Health))
        if bundle.info.Text ~= text then bundle.info.Text = text end
        infoTimes[player] = now + 0.1
    end
    bundle.info.Color = Color3.fromRGB(215, 215, 215)
    bundle.info.Position = Vector2.new(topPoint.X, labelTop + 14)

    -- health bar to the left of the box
    local barWidth = 3
    local barLeft = left - 6
    bundle.hpBack.Visible = true
    bundle.hpBack.Size = Vector2.new(barWidth, height)
    bundle.hpBack.Position = Vector2.new(barLeft, topPoint.Y)
    bundle.hpFill.Visible = true
    bundle.hpFill.Size = Vector2.new(barWidth, math.max(1, height * ratio))
    bundle.hpFill.Position = Vector2.new(barLeft, topPoint.Y + height - math.max(1, height * ratio))
    bundle.hpFill.Color = healthColor(ratio)

    bundle.head.Visible = true
    bundle.head.Position = Vector2.new(topPoint.X, topPoint.Y)
    bundle.head.Color = esp.playerColor
    bundle.head.Radius = 3
end

-- Match the original red zombie highlight style with a faint fill.
local THREAT_FILL = Color3.fromRGB(200, 25, 25)
local THREAT_OUTLINE = Color3.fromRGB(210, 65, 65)
local THREAT_GROUPS = {
    Barrel = "Bombers",
    Bomber = "Bombers",
    Igniter = "Igniters",
    Sapper = "Sappers",
    Fast = "Runners",
    Runner = "Runners",
    Cuirassier = "Cuirassiers",
}
local function removeThreat(model)
    local highlight = V.threats[model]
    if not highlight then return end
    highlight:Destroy()
    V.threats[model] = nil
end

local function updateThreats()
    local current = Workspace.CurrentCamera
    local candidates = {}
    local seen = {}
    local cameraPosition = current and current.CFrame.Position
    local bots = Workspace:FindFirstChild("Bots")
    local botBodies = {}
    if bots and current then
        for _, body in ipairs(current:GetChildren()) do
            if body:IsA("Model") then
                local orig = body:FindFirstChild("Orig")
                local agent = orig and orig:IsA("ObjectValue") and orig.Value
                if agent and agent.Parent == bots then botBodies[agent] = body end
            end
        end
    end
    local function collect(container)
        if not container then return end
        for _, model in ipairs(container:GetChildren()) do
            if model:IsA("Model") and not Players:GetPlayerFromCharacter(model) then
                local kind = model:GetAttribute("Type")
                local group = THREAT_GROUPS[kind]
                if container == bots then
                    -- Nutcracker agents are separate from the ordinary zombie folder.
                    group = kind == "Bot" and model:GetAttribute("Nation") == "MouseKingdom"
                        and "NutcrackerEnemies" or nil
                end
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
                if group and V.settings[group]
                    and humanoid and humanoid.Health > 0
                    and root and root:IsA("BasePart") and current then
                    local distance = (root.Position - cameraPosition).Magnitude
                    if distance <= V.settings.ThreatRange then
                        -- Mobile separates invisible simulation agents from rendered bodies.
                        -- Keep lifecycle checks on the agent, but adorn its ClientRef.
                        local ref = model:FindFirstChild("ClientRef")
                        local adornee = model
                        if ref and ref:IsA("ObjectValue") then
                            adornee = ref.Value
                        end
                        if container == bots then adornee = botBodies[model] or adornee end
                        if adornee and adornee:IsA("Model") and adornee:IsDescendantOf(Workspace)
                            and not seen[adornee] then
                            seen[adornee] = true
                            candidates[#candidates + 1] = {
                                model = model, adornee = adornee,
                                priority = group == "Runners" and 2 or 1, distance = distance,
                            }
                        end
                    end
                end
            end
        end
    end
    collect(Workspace:FindFirstChild("Zombies"))
    collect(bots)
    -- Some versions parent rendered zombie models directly to the camera.
    collect(current)
    table.sort(candidates, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.distance < b.distance
    end)
    local wanted = {}
    for i = 1, math.min(32, #candidates) do wanted[candidates[i].model] = candidates[i] end
    for model in pairs(V.threats) do
        if not wanted[model] then removeThreat(model) end
    end
    for model, candidate in pairs(wanted) do
        if not V.threats[model] then
            local highlight = Instance.new("Highlight")
            highlight.Name = "GBThreatHighlight"
            highlight.Adornee = candidate.adornee
            highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            highlight.FillColor = THREAT_FILL
            highlight.FillTransparency = 0.82
            highlight.OutlineColor = THREAT_OUTLINE
            highlight.OutlineTransparency = 0.25
            highlight.Parent = V.markerFolder
            V.threats[model] = highlight
        end
        -- ClientRef can change when the game rebuilds a rendered body.
        V.threats[model].Adornee = candidate.adornee
    end
    V.threatCount = math.min(32, #candidates)
end

local function refreshGuards()
    for _, properties in pairs(V.guards) do
        for _, record in pairs(properties) do enforce(record) end
    end
end

-- Native in-world markers need no ScreenGui and still work without Drawing.
V.markerFolder = Instance.new("Folder")
V.markerFolder.Name = "GBVisualsThreats"
V.markerFolder.Parent = Workspace

-- Optional executor API for maintenance; there are no interactive controls.
function V.setOption(key, value)
    if V.destroyed or V.settings[key] == nil or key == "FOV" then return false end
    if type(value) ~= type(V.settings[key]) then return false end
    if key == "ThreatRange" or key == "PlayerRange" then
        if value ~= value or math.abs(value) == math.huge then return false end
        value = math.clamp(value, 50, 2000)
    end
    V.settings[key] = value
    refreshGuards()
    if key == "PlayerESP" and not value then
        for _, bundle in pairs(V.playerObjects) do hide(bundle) end
    end
    if key == "InfectionMeter" then pcall(renderInfectionMeter) end
    updateThreats()
    return true
end
local function render()
    if V.destroyed then return end
    camera = Workspace.CurrentCamera
    if not camera then
        for _, bundle in pairs(V.playerObjects) do hide(bundle) end
        for _, object in pairs(meterObjects) do
            object.Visible = false
        end
        return
    end
    for _, player in ipairs(Players:GetPlayers()) do
        local ok, err = pcall(renderPlayer, player)
        if not ok then hide(V.playerObjects[player]); V.lastError = tostring(err) end
    end
end
connect(Players.PlayerRemoving, function(player)
    removeDrawings(V.playerObjects[player])
    V.playerObjects[player] = nil
    infoTimes[player] = nil
end)

-- Run after the game's camera update, before projecting overlay positions.
-- Only the small lighting/camera guard set belongs in this per-frame pass.
local renderName = "GBVisuals.Finalize"
RunService:UnbindFromRenderStep(renderName)
RunService:BindToRenderStep(renderName, Enum.RenderPriority.Last.Value + 1, function()
    for record in pairs(V.renderGuards) do enforce(record) end
    local ok, err = pcall(render)
    if not ok then V.lastError = tostring(err) end
end)
local elapsed = 0
connect(RunService.Heartbeat, function(delta)
    if V.destroyed then return end
    elapsed = elapsed + delta
    if elapsed < 0.15 then return end
    elapsed = 0
    local ok, err = pcall(function()
        updateThreats()
        renderInfectionMeter()
    end)
    if not ok then V.lastError = tostring(err) end
end)

function V.destroy()
    if V.destroyed then return end
    V.destroyed = true
    RunService:UnbindFromRenderStep(renderName)
    for connection in pairs(V.connections) do connection:Disconnect() end
    for object in pairs(V.guards) do release(object) end
    for model in pairs(V.threats) do removeThreat(model) end
    for object in pairs(V.drawings) do
        pcall(function() object.Visible = false; object:Remove() end)
        DrawingRegistry[object] = nil
    end
    V.markerFolder:Destroy()
    table.clear(V.connections)
    table.clear(V.drawings)
    table.clear(V.playerObjects)
    table.clear(infoTimes)
    if env.GBVisuals == V then env.GBVisuals = nil end
end
updateThreats()
print("[VIS] ready: automatic threat highlights, FOV 100 locked, full bright; no controls")

-- END EMBEDDED gb_visuals.lua
end)

start('build', function()
-- BEGIN EMBEDDED gb_auto_repair.lua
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

-- END EMBEDDED gb_auto_repair.lua
end)

start('parry', function()
-- BEGIN EMBEDDED gb_auto_shove_animated.lua
-- Experimental direct brace requests; owned axe may remain in Backpack.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBAutoShove then env.GBAutoShove.destroy() end
local Players = game:GetService('Players')
local player = Players.LocalPlayer
local state = {enabled=true, mode='PartialParryAnimated', revision='edge-retry-1', range=12, autoFace=false, requestInterval=0.12, estimatedImpact=0.83,
    attempts=0, parries=0, blocks=0, damageEvents=0, counterRequests=0, skippedCounters=0, shoveAnimations=0, parryUntil=0, counterStart=0.45, counterEnd=0.9, counterDelay=0, recoveryReleases=0, skipBlockRecovery=true, manualUntil=0, autoEvade=false, dodges=0, status='Starting'}
env.GBAutoShove = state
local connection
local evasionConnection
local dodgeHuman
local dodgeDirection,dodgeUntil,dodgeChecked=nil,0,0
local dodgeOrigin
local dodgeRenderName='GBVisuals.SapperEvasion'
local function endDodge()
    if dodgeOrigin and dodgeHuman and dodgeHuman.Parent then
        local root=dodgeHuman.Parent:FindFirstChild('HumanoidRootPart')
        if root then state.lastDodgeDistance=(root.Position-dodgeOrigin).Magnitude end
    end
    dodgeOrigin=nil
    dodgeDirection=nil
    if dodgeHuman then
        pcall(function() dodgeHuman:Move(Vector3.zero,false) end)
    end
    dodgeHuman=nil
end
local inputConnection, inputEndConnection
local braceConnection, braceCharacter
local blockModule, originalBlockEntered, blockWrapper
local directRemote
local function stopDirect()
    if directRemote then pcall(function() directRemote:FireServer('StopBraceBlock') end); directRemote=nil end
end
-- Read the real weapon controller so custom/mobile input paths also pause defense.
local attackController, controllerChecked = nil, 0
local function manualBusy()
    local character=player.Character
    local tool=character and character:FindFirstChildOfClass('Tool')
    if not tool then return false end
    if not attackController or attackController.tool~=tool or attackController.character~=character
        or os.clock()-controllerChecked>0.5 then
        attackController=nil
        controllerChecked=os.clock()
        if type(filtergc)=='function' then
            local ok,list=pcall(filtergc,'table',{Keys={'tool','equipped','player'}},false)
            if ok and type(list)=='table' then
                for _,v in ipairs(list) do
                    if v.player==player and v.character==character and v.tool==tool and v.equipped then
                        attackController=v;break
                    end
                end
            end
        end
    end
    local v=attackController
    if not v then return true end -- Unknown weapon state: give manual input priority.
    return v.m1Down==true or v.mouse2Down==true or v.shoveActive==true
        or v.powerHold==true or (v.stance~=nil and v.stance~='Hold')
end
-- Grab and treatment animations temporarily own character orientation.
local function rotationBlocked(character)
    if not character then return true end
    local humanoid=character:FindFirstChildOfClass('Humanoid')
    local root=character:FindFirstChild('HumanoidRootPart')
    if not humanoid or not root or humanoid.Health<=0 or root.Anchored
        or humanoid.Sit or humanoid.PlatformStand or humanoid:GetAttribute('BraceStruggling')~=nil then return true end
    local values=character:FindFirstChild('UserStates')
    local grabbed=values and values:FindFirstChild('Grabbed')
    local pin=values and values:FindFirstChild('Pin')
    if (grabbed and grabbed.Value>0) or (pin and pin.Value~='None') then return true end
    if character:FindFirstChild('HealCancelControl') then return true end
    local care=env.GBTeamCare
    return care and care.shouldHold and care.shouldHold() or false
end
local cosmeticTrack
local function stopCosmetic()
    if cosmeticTrack then pcall(function() cosmeticTrack:Stop(0.05) end);cosmeticTrack=nil end
end
local function playCosmeticShove()
    -- Only a compatible equipped weapon; never equip or change input/cooldowns.
    if rotationBlocked(player.Character) then return end
    local aura=env.GBKillAura
    if aura and aura.enabled and (aura.attackInProgress or aura.status=='Finishing swing follow-through' or aura.cuirassierActive) then return end
    if manualBusy() then return end
    local controller=attackController
    local track=controller and controller.animations and controller.animations.Shove
    if track and not track.IsPlaying then
        local ok,err=pcall(function() track:Play(0.05,1,1) end)
        if ok then cosmeticTrack=track;state.shoveAnimations+=1
        else state.animationError=tostring(err) end
    end
end
-- BEGIN COUNTER BOOKKEEPING
local observed = setmetatable({}, {__mode='k'})
local countered = setmetatable({}, {__mode='k'})
local pendingCounters = setmetatable({}, {__mode='k'})
local attackEpoch = setmetatable({}, {__mode='k'})
local function observeAttack(model,value)
    if observed[model]~=value then
        attackEpoch[model]=(attackEpoch[model] or 0)+1
        observed[model]=value
        pendingCounters[model]=nil
        countered[model]=nil
    end
end
local function reserveCounter(model,torso,body)
    if observed[model]~='Swing' or countered[model] or pendingCounters[model] then return end
    local entry={model=model,torso=torso,body=body,epoch=attackEpoch[model]}
    pendingCounters[model]=entry
    return entry
end
local function releaseCounter(entry)
    if pendingCounters[entry.model]==entry then pendingCounters[entry.model]=nil end
end
local function counterCurrent(entry)
    return observed[entry.model]=='Swing' and attackEpoch[entry.model]==entry.epoch
end
local function commitCounter(entry)
    if counterCurrent(entry) then countered[entry.model]=true end
end
-- END COUNTER BOOKKEEPING
local lastHuman, lastHealth
local function enemyState(m)
    local s=m:FindFirstChild('State')
    return s and s.Value or m:GetAttribute('CurrentState')
end
function state.destroy()
    state.enabled=false
    stopCosmetic()
    stopDirect()
    if connection then connection:Disconnect() end
    if evasionConnection then evasionConnection:Disconnect() end
    game:GetService('RunService'):UnbindFromRenderStep(dodgeRenderName)
    endDodge()
    if inputConnection then inputConnection:Disconnect() end
    if inputEndConnection then inputEndConnection:Disconnect() end
    if braceConnection then braceConnection:Disconnect() end
    if blockModule and blockModule.Entered==blockWrapper then blockModule.Entered=originalBlockEntered end
    if env.GBAutoShove==state then env.GBAutoShove=nil end
end
-- Use the game's own Exited cleanup; do not edit Anchored or Pin independently.
local hookOK,hookError=pcall(function()
    blockModule=require(game.ReplicatedStorage.Modules.Gameplay.CharacterStates.SapperBlock)
    originalBlockEntered=blockModule.Entered
    blockWrapper=function(block,...)
        local result=table.pack(originalBlockEntered(block,...))
        local manager=block.StateManager
        if state.enabled and state.skipBlockRecovery and manager and manager.Character==player.Character then
            task.defer(function()
                if state.enabled and manager.ActiveStates.SapperBlock==block then
                    local ok,err=pcall(manager.RemoveState,manager,'SapperBlock')
                    if ok then
                        state.recoveryReleases+=1
                        -- Actual attack input pauses defense; recovery alone must not cancel a fresh brace.
                        local animation=manager:GetAnimation('SapperBlock')
                        if animation and animation.IsPlaying then animation:Stop(0.08) end

                    else state.lastError=tostring(err) end
                end
            end)
        end
        return table.unpack(result,1,result.n)
    end
    blockModule.Entered=blockWrapper
end)
if not hookOK then state.recoveryHookError=tostring(hookError) end
local inputs=game:GetService('UserInputService')
local attackHeld=false
local function isAttack(input)
    return input.UserInputType==Enum.UserInputType.MouseButton1 or input.KeyCode==Enum.KeyCode.ButtonR2
end
inputConnection=inputs.InputBegan:Connect(function(input,processed)
    if processed or inputs:GetFocusedTextBox() or not isAttack(input) then return end
    attackHeld=true
    stopCosmetic()
    state.manualUntil=os.clock()+0.15
    stopDirect()
end)
inputEndConnection=inputs.InputEnded:Connect(function(input)
    if not isAttack(input) then return end
    attackHeld=false
    state.manualUntil=math.max(state.manualUntil,os.clock()+0.15)
end)
-- Evasion is independent of weapon input: it never starts an attack or teleports.
local function dodgeCandidate(c,human,root,threats)
    local ray=RaycastParams.new()
    ray.FilterType=Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances={c,workspace:FindFirstChild('Zombies'),workspace.CurrentCamera}
    local origin=root.Position
    local travel=math.min(9,math.max(0,human.WalkSpeed)*0.45+1)
    if travel<1 then return end
    local best,bestScore=nil,-math.huge
    for i=0,15 do
        local theta=i*math.pi/8
        local dir=Vector3.new(math.cos(theta),0,math.sin(theta))
        local step=dir*travel
        local blocked=workspace:Blockcast(CFrame.new(origin),Vector3.new(2,3,2),step,ray)
        local safe=not blocked
        for _,fraction in ipairs({0.5,1}) do
            if not safe then break end
            local floor=workspace:Raycast(origin+step*fraction+Vector3.new(0,2,0),Vector3.new(0,-8,0),ray)
            safe=floor~=nil and floor.Normal.Y>0.65 and origin.Y-floor.Position.Y<4.5
                and floor.Position.Y-origin.Y<1.5 and floor.Material~=Enum.Material.Water
        end
        if safe then
            local endpoint=origin+step
            local score=math.huge
            for _,position in ipairs(threats) do
                local delta=endpoint-position
                score=math.min(score,Vector3.new(delta.X,0,delta.Z).Magnitude)
            end
            if score>bestScore then best,bestScore=dir,score end
        end
    end
    return best,bestScore
end
evasionConnection=game:GetService('RunService').Heartbeat:Connect(function()
    if not state.enabled or not state.autoEvade then if dodgeDirection then endDodge() end;return end
    local now=os.clock()
    if now-dodgeChecked<0.08 then return end
    dodgeChecked=now
    local ok,err=pcall(function()
        local c=player.Character
        local h=c and c:FindFirstChildOfClass('Humanoid')
        local root=c and c:FindFirstChild('HumanoidRootPart')
        if not h or h.Health<=0 or not root or root.Anchored or h.Sit then endDodge();return end
        local threats={}
        local zombies=workspace:FindFirstChild('Zombies')
        if zombies then for _,m in ipairs(zombies:GetChildren()) do
            local r=m:FindFirstChild('HumanoidRootPart')
            local health=m:FindFirstChildOfClass('Humanoid')
            if m:GetAttribute('Type')=='Sapper' and enemyState(m)~='Spawn' and r and health and health.Health>0
                and (r.Position-root.Position).Magnitude<=9 then
                local ref=m:FindFirstChild('ClientRef')
                local body=ref and ref.Value
                local ac=body and body:FindFirstChildOfClass('AnimationController')
                local an=ac and ac:FindFirstChildOfClass('Animator')
                if enemyState(m)~='Swing' then threats[#threats+1]=r.Position
                elseif an then for _,track in ipairs(an:GetPlayingAnimationTracks()) do
                    if track.Animation.Name=='Axe_Swing' and track.TimePosition>=0.05 and track.TimePosition<=1 then
                        threats[#threats+1]=r.Position;break
                    end
                end end
            end
        end end
        state.evasionThreats=#threats
        if #threats<2 or now<dodgeUntil then return end
        local direction,clearance=dodgeCandidate(c,h,root,threats)
        if not direction then state.evasionStatus='No clear grounded dodge route';return end
        if dodgeHuman~=h then endDodge();dodgeHuman=h end
        dodgeOrigin=root.Position
        dodgeDirection,dodgeUntil=direction,now+0.45
        state.dodges+=1
        state.evasionStatus='Short evasive movement'
        state.predictedDodgeClearance=clearance
    end)
    if not ok then state.evasionError=tostring(err);endDodge() end
end)
game:GetService('RunService'):BindToRenderStep(dodgeRenderName,Enum.RenderPriority.Last.Value+2,function()
    if not dodgeDirection then return end
    local h=dodgeHuman
    if not state.enabled or not state.autoEvade or os.clock()>=dodgeUntil or not h or h.Health<=0
        or not player.Character or h.Parent~=player.Character or rotationBlocked(player.Character) then endDodge();return end
    h:Move(dodgeDirection,false)
end)
connection=game:GetService('RunService').Heartbeat:Connect(function(dt)
    if not state.enabled then return end
    local ok,err=pcall(function()
        local c=player.Character
        local human=c and c:FindFirstChildOfClass('Humanoid')
        if human~=lastHuman then lastHuman,lastHealth=human,human and human.Health end
        if human and lastHealth and human.Health<lastHealth then state.damageEvents+=1; state.lastDamage=lastHealth-human.Health end
        lastHealth=human and human.Health
        if not human or human.Health<=0 then stopDirect();state.status='Waiting for spawn';return end
        if rotationBlocked(c) then
            stopDirect();endDodge();stopCosmetic()
            state.status='Facing paused for grab or treatment';return
        end
        local care=env.GBTeamCare
        if care and care.shouldHold() then stopDirect();state.status='Yielding to surgeon treatment';return end
        if braceCharacter~=c then
            if braceConnection then braceConnection:Disconnect() end
            braceCharacter=c
            braceConnection=c:GetAttributeChangedSignal('BraceBlock'):Connect(function()
                if state.enabled and os.clock()>=state.parryUntil and not manualBusy() and os.clock()>=state.manualUntil and directRemote and (state.visibleThreats or 0)>0
                    and player.Character==c and human.Health>0 and not c:GetAttribute('BraceBlock') then
                    -- One event-driven rearm per clear; periodic retry remains bounded.
                    local ok,err=pcall(function() directRemote:FireServer('BraceBlock') end)
                    state.lastRequest=os.clock()
                    state.immediateRearms=(state.immediateRearms or 0)+1
                    if not ok then state.lastError=tostring(err) end
                end
            end)
        end
        local manualOverride=attackHeld or manualBusy() or os.clock()<state.manualUntil
        if manualOverride then stopDirect() end
        local root=c:FindFirstChild('HumanoidRootPart')
        if not root then stopDirect();return end
        local ownedPack=player:FindFirstChildOfClass('Backpack')
        local counterAxe=c:FindFirstChild('Axe') or (ownedPack and ownedPack:FindFirstChild('Axe'))
        local counterRemote=counterAxe and counterAxe:FindFirstChild('RemoteEvent')
        local target,nearest,bestScore=nil,state.range,math.huge
        local visible,attackers=0,0
        local counterTargets={}
        local params=RaycastParams.new()
        params.FilterType=Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances={c,workspace:FindFirstChild('Zombies'),workspace.CurrentCamera}
        local zombies=workspace:FindFirstChild('Zombies')
        if not zombies then stopDirect();state.status='No zombies';return end
        for _,m in ipairs(zombies:GetChildren()) do
            if m:GetAttribute('Type')=='Sapper' then
                local s=enemyState(m)
                local prior=observed[m]
                observeAttack(m,s)
                if s~=prior then
                    if s=='Parried' and prior then state.parries+=1;state.lastOutcome='Server state Parried'
                    elseif s=='Blocked' and prior then state.blocks+=1;state.lastOutcome='Server state Blocked' end
                    if s=='Blocked' or s=='Parried' then
                        state.lastOutcomeViral=m:HasTag('ViralSapper')
                        local equipped=c:FindFirstChildOfClass('Tool')
                        state.lastOutcomeWeapon=equipped and equipped.Name or 'None'
                        if s=='Blocked' and state.lastOutcomeViral then state.viralBlocks=(state.viralBlocks or 0)+1 end
                    end
                end
                local h=m:FindFirstChildOfClass('Humanoid')
                local r=m:FindFirstChild('HumanoidRootPart')
                if h and h.Health>0 and r then
                    local delta=r.Position-root.Position
                    local distance=delta.Magnitude
                    if distance>0.001 and distance<=state.range then
                        local ref=m:FindFirstChild('ClientRef')
                        local body=ref and ref.Value
                        local torso=body and (body:FindFirstChild('Torso') or body.PrimaryPart)
                        if torso then
                            local obstruction=workspace:Raycast(root.Position,torso.Position-root.Position,params)
                            if not obstruction or obstruction.Instance:IsDescendantOf(body) then
                                visible+=1
                                local attacking=s=='Swing'
                                if attacking then attackers+=1 end
                                local score=distance+(attacking and -1000 or 0)
                                if attacking then
                                    local ac=body:FindFirstChildOfClass('AnimationController')
                                    local animator=ac and ac:FindFirstChildOfClass('Animator')
                                    if animator then
                                        for _,track in ipairs(animator:GetPlayingAnimationTracks()) do
                                            if track.Animation and track.Animation.Name=='Axe_Swing' then
                                                if counterRemote and distance<=6 and not countered[m] and not pendingCounters[m]
                                                    and track.TimePosition>=state.counterStart and track.TimePosition<=state.counterEnd then
                                                    local entry=reserveCounter(m,torso,body)
                                                    if entry then counterTargets[#counterTargets+1]=entry end
                                                end

                                                local remaining=state.estimatedImpact-track.TimePosition
                                                -- Prefer imminent swings; deprioritize recovery after the estimated impact.
                                                score=score+(remaining>=-0.2 and math.abs(remaining)*100 or 200)
                                                break
                                            end
                                        end
                                    end
                                end
                                if score<bestScore then target,nearest,bestScore=m,distance,score end
                            end
                        end
                    end
                end
            end
        end
        local backpack=player:FindFirstChildOfClass('Backpack')
        local axe=c:FindFirstChild('Axe') or (backpack and backpack:FindFirstChild('Axe'))
        local remote=axe and axe:FindFirstChild('RemoteEvent')
        state.visibleThreats,state.attackingThreats=visible,attackers
        if not target or not remote then
            stopDirect();state.status='Waiting for visible nearby sapper and owned axe';return
        end
        if #counterTargets>0 then
            -- Keep brace up during scheduling. Only release at the actual counter dispatch.
            state.parryUntil=0
            task.delay(state.counterDelay,function()
                local ok,err=pcall(function()
                    if not state.enabled or env.GBAutoShove~=state or player.Character~=c or human.Health<=0 then return end
                    local valid={}
                    for _,entry in ipairs(counterTargets) do
                        releaseCounter(entry)
                        local health=entry.model:FindFirstChildOfClass('Humanoid')
                        local enemyRoot=entry.model:FindFirstChild('HumanoidRootPart')
                        local currentRef=entry.model:FindFirstChild('ClientRef')
                        local reason
                        if not counterCurrent(entry) or enemyState(entry.model)~='Swing' then reason='Attack changed'
                        elseif not health or health.Health<=0 or not enemyRoot then reason='Target removed/dead'
                        elseif not currentRef or currentRef.Value~=entry.body or entry.torso.Parent~=entry.body then reason='Rendered body changed'
                        elseif (enemyRoot.Position-root.Position).Magnitude>6 then reason='Moved out of counter range'
                        elseif counterAxe.Parent~=c and counterAxe.Parent~=backpack then reason='Owned axe unavailable'
                        else
                            local blocked=workspace:Raycast(root.Position,entry.torso.Position-root.Position,params)
                            if blocked and not blocked.Instance:IsDescendantOf(entry.body) then reason='Line of sight blocked' end
                        end
                        if reason then state.skippedCounters+=1;state.lastCounterSkip=reason
                        else valid[#valid+1]=entry end
                    end
                    if #valid==0 then return end
                    counterRemote:FireServer('StopBraceBlock')
                    local sent=0
                    for _,entry in ipairs(valid) do
                        local success,failure=pcall(function()
                            counterRemote:FireServer('FeedbackStun',entry.model,entry.torso.Position)
                        end)
                        if success then
                            commitCounter(entry)
                            sent+=1
                            state.counterRequests+=1
                            state.lastCounterDistance=(entry.model.HumanoidRootPart.Position-root.Position).Magnitude
                            state.lastCounterWindow=entry.model:GetAttribute('ParryWindow')
                        else state.lastError=tostring(failure) end
                    end
                    if sent>0 then playCosmeticShove() end
                    if state.enabled and env.GBAutoShove==state and player.Character==c and human.Health>0
                        and not attackHeld and not manualBusy() then
                        counterRemote:FireServer('BraceBlock')
                        directRemote=counterRemote
                        state.lastRequest=os.clock()
                        state.dispatchRearms=(state.dispatchRearms or 0)+1
                    end
                end)
                for _,entry in ipairs(counterTargets) do releaseCounter(entry) end
                if not ok then state.lastError=tostring(err) end
            end)
        end
        if manualOverride then state.status='Manual attack priority; timed counters still enabled';return end
        if os.clock()<state.parryUntil then state.status='Brace released for timed counter-shove';return end
        state.targetState=enemyState(target)
        state.targetDistance=nearest
        if directRemote~=remote then stopDirect() end
        if not directRemote or not c:GetAttribute('BraceBlock') then
            if not state.lastRequest or os.clock()-state.lastRequest>=math.max(0.1,state.requestInterval) then
                remote:FireServer('BraceBlock')
                directRemote=remote
                state.lastRequest=os.clock()
                state.attempts+=1
            end
        end
        state.status=attackers>1 and 'Multiple attackers; protection not guaranteed' or 'Brace active; manual facing'
        state.axeInBackpack=axe.Parent==backpack

    end)
    if not ok then state.lastError=tostring(err);stopDirect();state.status='Error; brace stopped' end
end)

-- END EMBEDDED gb_auto_shove_animated.lua
end)

start('aura', function()
-- BEGIN EMBEDDED gb_kill_aura.lua
-- Kiara: configuration-driven melee aura with optional weapon swing animations.
-- Refresh targets at dispatch; leave character orientation alone by default.
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBKillAura then env.GBKillAura.destroy() end
local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local player = Players.LocalPlayer
local state = {enabled=true, version='2.5', revision='shared-rendered-target-facing', range=11, allowBackpack=false, maxTargets=3, autoFace=false,
    respectWeaponRange=false, frontOnly=true, hitDelay=0.1, recoveryMargin=0.35,
    headshots=true, avoidBombers=true, bomberDetectionRange=35, headshotRequests=0, animations=true, animationSpeedScale=1, swingAnimations=0,
    anticipateRunners=false, preparationRange=23,
    cuirassierCombat=true, cuirassierRange=11, cuirassierParries=0, cuirassierCounters=0,
    cuirassierRemovals=0, requests=0, swings=0, observedHealthDrops=0, observedRemovals=0, status='Starting'}
env.GBKillAura = state
-- Replicated grab phases plus a living restrained teammate identify rescue work.
function state.rescueVictim(agent)
    local phase=agent:FindFirstChild('State')
    if not phase or (phase.Value~='Grab' and phase.Value~='Tackle' and phase.Value~='Impale') then return end
    local ar=agent:FindFirstChild('HumanoidRootPart')
    if not ar then return end
    for _,mate in ipairs(Players:GetPlayers()) do
        local c=mate~=player and mate.Character
        local h=c and c:FindFirstChildOfClass('Humanoid')
        local r=c and c:FindFirstChild('HumanoidRootPart')
        local values=c and c:FindFirstChild('UserStates')
        local grabbed=values and values:FindFirstChild('Grabbed')
        local pin=values and values:FindFirstChild('Pin')
        if h and h.Health>0 and r and (player.Neutral or mate.Team==player.Team)
            and ((grabbed and grabbed.Value>0) or (pin and pin.Value~='None'))
            and (r.Position-ar.Position).Magnitude<=6 then return c end
    end
end
local connection, busy, elapsed = nil, false, 0
local lastSent=setmetatable({}, {__mode='k'})
local guard, activeSwingTrack
-- Grab and treatment animations temporarily own character orientation.
local function rotationBlocked(character)
    if not character then return true end
    local humanoid=character:FindFirstChildOfClass('Humanoid')
    local root=character:FindFirstChild('HumanoidRootPart')
    if not humanoid or not root or humanoid.Health<=0 or root.Anchored
        or humanoid.Sit or humanoid.PlatformStand or humanoid:GetAttribute('BraceStruggling')~=nil then return true end
    local values=character:FindFirstChild('UserStates')
    local grabbed=values and values:FindFirstChild('Grabbed')
    local pin=values and values:FindFirstChild('Pin')
    if (grabbed and grabbed.Value>0) or (pin and pin.Value~='None') then return true end
    if character:FindFirstChild('HealCancelControl') then return true end
    local care=env.GBTeamCare
    return care and care.shouldHold and care.shouldHold() or false
end
function state.isActionBusy()
    return busy or (activeSwingTrack and activeSwingTrack.IsPlaying) or (guard and guard.active) or false
end
local preparationTracks, preparationConnection = {}, nil
local preparationToken=0
local function stopPreparation()
    preparationToken+=1
    if preparationConnection then preparationConnection:Disconnect();preparationConnection=nil end
    for _,track in ipairs(preparationTracks) do pcall(function() track:Stop(0.06) end) end
    preparationTracks={}
end
local facingHumanoid,previousAutoRotate
local function releaseFacing()
    if facingHumanoid and facingHumanoid.Parent then
        facingHumanoid.AutoRotate=previousAutoRotate
    end
    facingHumanoid=nil
end

local function updateEndlessFacing(dt)
    local part=state.facingPart
    local character=player.Character
    if not state.enabled or not state.endlessFacing or not state.endlessFacing()
        or not part or not part.Parent or os.clock()-(state.facingUpdatedAt or 0)>0.15
        or rotationBlocked(character) then
        releaseFacing()
        return
    end
    local humanoid=character:FindFirstChildOfClass('Humanoid')
    local root=character:FindFirstChild('HumanoidRootPart')
    if facingHumanoid~=humanoid then
        releaseFacing()
        facingHumanoid=humanoid
        previousAutoRotate=humanoid.AutoRotate
        humanoid.AutoRotate=false
    end
    local delta=part.Position-root.Position
    if delta.X*delta.X+delta.Z*delta.Z<0.01 then return end
    local look=root.CFrame.LookVector
    local yaw=math.atan2(look.X,look.Z)
    local targetYaw=math.atan2(delta.X,delta.Z)
    local errorYaw=math.atan2(math.sin(targetYaw-yaw),math.cos(targetYaw-yaw))
    local frameTime=math.min(dt,0.05)
    local step=math.clamp(errorYaw*(1-math.exp(-14*frameTime)),-10*frameTime,10*frameTime)
    if math.abs(step)<0.001 then return end
    local nextYaw=yaw+step
    root.CFrame=CFrame.lookAt(root.Position,root.Position+Vector3.new(math.sin(nextYaw),0,math.cos(nextYaw)))
end

function state.destroy()
    releaseFacing()
    state.enabled=false
    state.facingPart=nil;state.facingAgent=nil
    stopPreparation()
    if connection then connection:Disconnect() end
    if guard then guard.destroy() end
    if activeSwingTrack then pcall(function() activeSwingTrack:Stop(0.08) end);activeSwingTrack=nil end
    if env.GBKillAura==state then env.GBKillAura=nil end
end
local function number(value, fallback, low, high)
    if type(value)~='number' or value~=value then value=fallback end
    return math.clamp(value,low,high)
end
local function weapon(container)
    if not container then return end
    for _,tool in ipairs(container:GetChildren()) do
        local config=tool:FindFirstChild('Configuration')
        local remote=tool:FindFirstChild('RemoteEvent')
        if tool:IsA('Tool') and config and remote and remote:IsA('RemoteEvent')
            and type(config:GetAttribute('Damage'))=='number'
            and type(config:GetAttribute('LimitRange'))=='number'
            and type(config:GetAttribute('PrepareTime'))=='number' then
            local direction=config:FindFirstChild('Up') and 'Up'
            if not direction then
                for _,name in ipairs({'Down','Right','Left'}) do
                    if config:FindFirstChild(name) then direction=name;break end
                end
            end
            if direction then return tool,config,remote,direction end
        end
    end
end
local animationTool,animationController,animationChecked
local preparedChargeSide,lastChargeSide
local function weaponController(tool)
    if animationTool~=tool or not animationChecked or os.clock()-animationChecked>0.75 then
        if animationTool~=tool then preparedChargeSide,lastChargeSide=nil,nil end
        animationTool,animationController,animationChecked=tool,nil,os.clock()
        if type(filtergc)=='function' then
            local ok,list=pcall(filtergc,'table',{Keys={'tool','equipped','player'}},false)
            if ok and type(list)=='table' then
                for _,controller in ipairs(list) do
                    if controller.player==player and controller.tool==tool and controller.equipped
                        and controller.character==player.Character then animationController=controller;break end
                end
            end
        end
    end
    return animationController
end
local function nativeThrustCharge(character,tool)
    if not character:HasTag('Charging') or tool.Parent~=character then return false end
    local controller=weaponController(tool)
    if controller and controller.Stats and controller.Stats.ThrustCharge then return true end
    local name=tool.Name:lower():gsub('sabre','saber')
    return name=='heavy saber' or name=='lance' or name=='pike'
end
local function animateSwing(tool,fallback,followSelection,prepareDuration)
    if rotationBlocked(player.Character) then return fallback end
    local controller=weaponController(tool)
    local direction=fallback
    if controller and followSelection and controller.dirs and controller.dirs[controller.swingType] then direction=controller.swingType end
    if state.animations and controller and controller.tool.Parent==player.Character then
        local ok,err=pcall(function()
            local prefix=controller.preAnimText or ''
            local name=direction=='Up' and 'SwingDown' or (direction=='Down' and 'Thrust' or ('Swing'..direction))
            local tracks=controller.animations or {}
            local function findAnimation(trackName)
                return tracks[prefix..trackName] or tracks[trackName]
            end
            local function selectAnimations()
                local charging=controller.character and controller.character:HasTag('Charging')
                if not charging then preparedChargeSide,lastChargeSide=nil,nil end
                if charging and not (controller.Stats and controller.Stats.ThrustCharge) then
                    local side=preparedChargeSide
                    if not side then
                        local selected=controller.swingType
                        if selected=='Left' or selected=='Right' then side=selected
                        elseif direction=='Left' or direction=='Right' then side=direction
                        else side=lastChargeSide=='Left' and 'Right' or 'Left' end
                    end
                    local prepare=findAnimation('ChargePrepare'..side)
                    local hold=findAnimation('ChargeHold'..side)
                    local swing=findAnimation('ChargeSwing'..side)
                    if prepare and hold and swing then return prepare,hold,swing,side end
                end
                local prepareSuffix=direction=='Up' and 'Down' or (direction=='Down' and 'Thrust' or direction)
                local holdSuffix=direction=='Up' and 'Up' or (direction=='Down' and 'Thrust' or direction)
                return findAnimation('Prepare'..prepareSuffix),findAnimation('Hold'..holdSuffix),
                    findAnimation(name) or findAnimation('Thrust')
            end
            local function stopChargePoses()
                for _,trackName in ipairs({'ChargeHoldLeft','ChargeHoldRight','ChargePrepareLeft','ChargePrepareRight'}) do
                    local stale=findAnimation(trackName)
                    if stale and stale.IsPlaying then stale:Stop(0.04) end
                end
            end
            local prepare,hold,track,chargeSide=selectAnimations()
            if prepareDuration then
                -- Combat can become ready before a slowed visual finishes.
                -- Keep the current follow-through instead of cutting it off
                -- to draw back for another swing.
                if activeSwingTrack and activeSwingTrack.IsPlaying then return end
                stopPreparation()
                stopChargePoses()
                preparedChargeSide=chargeSide
                local token=preparationToken
                local function playHold()
                    if token~=preparationToken or not state.enabled or env.GBKillAura~=state
                        or not state.animations or tool.Parent~=player.Character or not controller.equipped
                        or rotationBlocked(player.Character) then return end
                    prepare,hold,track,chargeSide=selectAnimations()
                    preparedChargeSide=chargeSide
                    if hold then
                        preparationTracks[#preparationTracks+1]=hold
                        hold.Priority=Enum.AnimationPriority.Action3
                        hold:Play(0.04,1,1)
                        state.holdAnimations=(state.holdAnimations or 0)+1
                    end
                end
                if prepare then
                    preparationTracks[#preparationTracks+1]=prepare
                    prepare.Looped=false
                    prepare.Priority=Enum.AnimationPriority.Action3
                    preparationConnection=prepare.Stopped:Once(playHold)
                    -- Reserve the end of the existing preparation window for
                    -- the drawn-back hold pose; do not add combat delay.
                    local speed=prepare.Length>0 and prepare.Length/math.max(0.05,prepareDuration*0.8) or 1
                    prepare:Play(0.04,1,speed)
                    state.prepareAnimations=(state.prepareAnimations or 0)+1
                else playHold() end
                return
            end
            stopPreparation()
            stopChargePoses()
            if track then
                local config=tool:FindFirstChild('Configuration')
                local duration=number(config and config:GetAttribute('SwingTime'),1.05,0.2,5)
                local length=track.Length
                local scale=number(state.animationSpeedScale,1,0.25,1)
                local speed=math.min(1,length>0 and length/duration or 1)*scale
                -- Let the complete visual finish rather than repeatedly snapping
                -- an unfinished axe swing back to the beginning.
                if activeSwingTrack and activeSwingTrack.IsPlaying then return end
                track.Looped=false
                track.Priority=Enum.AnimationPriority.Action3
                if chargeSide then speed*=1.25 end
                track:Play(0.1,1,speed)
                lastChargeSide,preparedChargeSide=chargeSide,nil
                state.lastAnimationTrack=chargeSide and ('ChargeSwing'..chargeSide) or name
                state.animationSpeed=speed
                activeSwingTrack=track
                state.swingAnimations+=1
            end
        end)
        if not ok then state.lastAnimationError=tostring(err) end
    end
    return direction
end
-- A prepared side swing can meet several separately timed sword attacks.
-- Keep this coordinator separate from ordinary swings so it never competes
-- with the regular loop for the same weapon's preparation/cooldown.
local function createCuirassierGuard()
    local g={active=false,epoch=0,actors={},nextReady=0,windowUntil=0,generation=0,lastSwordEvent=0}
    local supportTool,supportAt,supportDirection,supportCooldown
    local function urgent(ctx,entry)
        if state.rescueVictim(entry.agent) then return true end
        local kind=entry.agent:GetAttribute('Type')
        if kind~='Normal' and kind~='Fast' then return false end
        local enemyRoot=entry.agent:FindFirstChild('HumanoidRootPart')
        local distance=enemyRoot and (enemyRoot.Position-ctx.root.Position).Magnitude or entry.distance
        return distance<=5
    end
    local function supported(ctx)
        local now=os.clock()
        supportTool,supportAt,supportDirection,supportCooldown=ctx.tool,now,nil,0.3
        if type(filtergc)=='function' then
            local ok,controllers=pcall(filtergc,'table',{Keys={'tool','equipped','player'}},false)
            if ok and type(controllers)=='table' then
                for _,controller in ipairs(controllers) do
                    if controller.player==player and controller.tool==ctx.tool and controller.equipped and controller.dirs then
                        local preferred=controller.swingType
                        if not controller.dirs[preferred] then preferred=controller.lastSwingType end
                        if preferred and controller.dirs[preferred] then
                            supportDirection=preferred
                        else
                            supportDirection=controller.dirs.Up and 'Up' or (controller.dirs.Down and 'Down' or (controller.dirs.Right and 'Right' or (controller.dirs.Left and 'Left')))
                        end
                        supportCooldown=number(controller.cooldown,0.3,0,2)
                        break
                    end
                end
            end
        end
        if not supportDirection then
            if ctx.tool:GetAttribute('MeleeType')=='Axe' or ctx.config:FindFirstChild('Left') then supportDirection='Left'
            elseif ctx.config:FindFirstChild('Right') then supportDirection='Right' end
        end
        return supportDirection,supportCooldown
    end
    local function valid(epoch)
        return g.active and g.epoch==epoch and g.ctx and g.ctx.live()
    end
    local function deactivate()
        g.active=false;g.epoch+=1;g.preparedAt=nil;g.preparing=false;g.windowUntil=0
        state.cuirassierActive=false
        stopPreparation()
    end
    local prepare,beginSwing
    local function send(agent,part,health,delta,counter)
        local ctx=g.ctx
        if not ctx or not ctx.live() or os.clock()>=g.windowUntil then return false end
        if not g.contacts[agent] and g.unique>=g.cap then return false end
        local record=g.actors[agent]
        if record and not g.contacts[agent] and g.guardUsed>=g.guardSlots then return false end
        local headshot=part.Name=='Head'
        ctx.remote:FireServer('HitZombieZM',agent,part.Position,headshot,delta.Unit*25,part.Name,-delta.Unit,g.direction)
        if not g.contacts[agent] then
            g.unique+=1
            if record then g.guardUsed+=1 end
        end
        g.contacts[agent]=true
        lastSent[agent]=state.swings
        state.requests+=1
        if headshot then state.headshotRequests+=1 end
        state.lastHitPart=part.Name;state.lastTargetType=agent:GetAttribute('Type')
        state.lastHitPosition=part.Position;state.lastHitDistance=delta.Magnitude
        state.lastBatchSize=g.unique
        if record then
            record.lastContact=os.clock()
            if counter then record.lastCounter=record.lastContact;state.cuirassierCounters+=1
            else record.lastGuard=record.lastContact;record.guardGeneration=g.generation end
        end
        return true
    end
    local function guardTarget(record,counter)
        if not g.ctx then return end
        local name=counter and state.headshots and 'Head' or 'Right Arm'
        local part,health,delta=g.ctx.target(record.agent,name)
        if not part and name=='Right Arm' then part,health,delta=g.ctx.target(record.agent,'Left Arm') end
        if not part or delta.Magnitude>math.min(number(state.range,11,0,30),11) then return end
        return part,health,delta
    end
    local function contact(record,counter)
        local part,health,delta=guardTarget(record,counter)
        if not part then return false end
        return send(record.agent,part,health,delta,counter)
    end
    prepare=function()
        if not valid(g.epoch) or g.preparedAt or g.preparing then return end
        local epoch=g.epoch
        g.preparing=true
        task.spawn(function()
            while valid(epoch) and (busy or os.clock()<g.nextReady or (activeSwingTrack and activeSwingTrack.IsPlaying)) do task.wait(0.02) end
            if valid(epoch) then
                local ok,err=pcall(function()
                    animateSwing(g.ctx.tool,g.sideDirection or g.ctx.direction,false,number(g.ctx.config:GetAttribute('PrepareTime'),0.4,0.05,5)+0.02)
                    g.ctx.remote:FireServer('PrepareSwing')
                    g.preparedAt=os.clock()
                    g.readyAt=g.preparedAt+number(g.ctx.config:GetAttribute('PrepareTime'),0.4,0.05,5)+0.02
                    state.status='Preparing cuirassier guard'
                end)
                if not ok then state.lastError=tostring(err) end
            end
            if g.epoch==epoch then g.preparing=false end
        end)
    end
    beginSwing=function(counter,emergency)
        local now=os.clock()
        state.guardBeginAttempts=(state.guardBeginAttempts or 0)+1
        if not valid(g.epoch) then state.guardBeginFailure='invalid';return false end
        if busy and not emergency then state.guardBeginFailure='busy';return false end
        if not g.preparedAt and not emergency then state.guardBeginFailure='unprepared';return false end
        if not emergency and now<g.readyAt then state.guardBeginFailure='not-ready';return false end
        if now<g.nextReady then state.guardBeginFailure='cooldown';return false end
        local ctx=g.ctx
        g.preparedAt=nil
        local duration=number(ctx.config:GetAttribute('SwingTime'),1.05,0.2,5)
        g.nextReady=now+duration+(g.cooldown or 0.3)
        g.windowUntil=now+math.max(0.15,duration-0.05)
        g.generation+=1
        g.direction=counter and ctx.direction or g.sideDirection
        g.contacts={};g.unique=0
        local dc=ctx.config:FindFirstChild(g.direction)
        local cap=(dc and dc:GetAttribute('MaxHits')) or ctx.config:GetAttribute('MaxHits')
        g.cap=math.min(math.floor(number(cap,3,1,16)),math.floor(number(state.maxTargets,3,1,16)))
        local minimum=emergency and 0 or 1
        g.guardSlots=math.max(minimum,g.cap-math.min(g.cap-minimum,g.urgentCount or 0))
        g.guardUsed=0
        ctx.remote:FireServer('Swing',g.direction=='Up' and 'Over' or (g.direction=='Down' and 'Down' or 'Side'),g.direction)
        animateSwing(ctx.tool,g.direction,false)
        state.swings+=1;state.lastBatchSize=0
        state.guardBeginSuccess=(state.guardBeginSuccess or 0)+1
        state.status=counter and 'Cuirassier thrust counter' or 'Cuirassier side guard'
        local epoch,generation=g.epoch,g.generation
        -- Reserve slots for known duelists; fill remaining slots with the usual
        -- head/body hits so a lone cuirassier does not starve ordinary zombies.
        local slots=math.max(0,g.cap-math.min(g.guardSlots,g.threats or 0))
        if slots>0 then
            task.delay(0.1,function()
                if not valid(epoch) or g.generation~=generation then return end
                local ok,err=pcall(function()
                    local candidates=g.ctx.collect()
                    for pass=1,2 do
                        for _,entry in ipairs(candidates) do
                            if slots<=0 then break end
                            local kind=entry.agent:GetAttribute('Type')
                            local close=urgent(g.ctx,entry)
                            if kind~='Cuirassier' and not g.contacts[entry.agent] and ((pass==1)==close) then
                                local part,health,delta=g.ctx.target(entry.agent)
                                if part and send(entry.agent,part,health,delta,false) then slots-=1 end
                            end
                        end
                    end
                end)
                if not ok then state.lastError=tostring(err) end
            end)
        end
        prepare()
        return true
    end
    local function onSword(record,value)
        record.lastHandledValue=value
        g.lastSwordEvent=os.clock()
        if (value=='Prepare' or value=='Swing' or value=='Thrust' or value=='Charge') and not g.active then
            g.active=true
            g.epoch+=1
            g.preparedAt=nil
            g.preparing=false
        end
        if value=='Prepare' or value=='Swing' or value=='Charge' then record.counterToken+=1 end
        if value=='Parry' and record.lastGuard and os.clock()-record.lastGuard<1.5 then
            state.cuirassierParries+=1
        end
        if not valid(g.epoch) then return end
        if value=='Prepare' then prepare()
        elseif value=='Swing' then
            if (os.clock()<g.windowUntil and g.direction==g.sideDirection) or beginSwing(false,true) then
                if record.guardGeneration~=g.generation then
                    if guardTarget(record,false) then contact(record,false) end
                end
            else state.cuirassierMissedWindows=(state.cuirassierMissedWindows or 0)+1 end
        elseif value=='Thrust' then
            record.counterToken+=1
            local token,epoch=record.counterToken,g.epoch
            task.spawn(function()
                -- WeaponState's hit phase is shorter than the thrust animation.
                -- Do not cancel merely because it changes back to None.
                task.wait(0.15)
                for _=1,16 do
                    if not valid(epoch) or record.counterToken~=token or record.agent.Parent~=g.ctx.zombies then return end
                    if os.clock()<g.windowUntil or beginSwing(true,true) then
                        if guardTarget(record,true) then contact(record,true) end
                        return
                    end
                    prepare();task.wait(0.05)
                end
            end)
        end
    end
    function g.update(ctx)
        if not g.ctx or g.ctx.character~=ctx.character or g.ctx.tool~=ctx.tool then deactivate() end
        g.ctx=ctx
        if not state.cuirassierCombat then g.destroy();return end
        for agent,record in pairs(g.actors) do
            if agent.Parent~=ctx.zombies then
                if record.lastCounter and os.clock()-record.lastCounter<5 then
                    state.cuirassierRemovals+=1;state.observedRemovals+=1
                    state.status='Cuirassier removed after counter'
                end
                record.connection:Disconnect();record.healthConnection:Disconnect();g.actors[agent]=nil
            end
        end
        for _,agent in ipairs(ctx.zombies:GetChildren()) do
            if agent:GetAttribute('Type')=='Cuirassier' and not g.actors[agent] then
                local sword=agent:FindFirstChild('WeaponState')
                local health=agent:FindFirstChildOfClass('Humanoid')
                if sword and sword:IsA('StringValue') and health then
                    local record={agent=agent,weapon=sword,counterToken=0,lastHealth=health.Health,lastHandledValue=sword.Value}
                    record.connection=sword:GetPropertyChangedSignal('Value'):Connect(function()
                        local ok,err=pcall(onSword,record,sword.Value)
                        if not ok then state.lastError=tostring(err) end
                    end)
                    record.healthConnection=health:GetPropertyChangedSignal('Health'):Connect(function()
                        if record.lastContact and os.clock()-record.lastContact<2 and health.Health<record.lastHealth then state.observedHealthDrops+=1 end
                        record.lastHealth=health.Health
                    end)
                    g.actors[agent]=record
                end
            end
        end
        for _,record in pairs(g.actors) do
            local value=record.weapon.Value
            if value~=record.lastHandledValue then
                local ok,err=pcall(onSword,record,value)
                if not ok then state.lastError=tostring(err) end
            end
        end
        local side,cooldown
        if next(g.actors) then side,cooldown=supported(ctx) end
        local threats=0
        if state.cuirassierCombat and side then
            for agent in pairs(g.actors) do
                local phase=agent:FindFirstChild('State')
                local charging=phase and (phase.Value=='Charge' or phase.Value=='BeginCharge' or phase.Value=='Impale')
                local part,_,delta=ctx.target(agent,'Right Arm')
                if not part then part,_,delta=ctx.target(agent,'Left Arm') end
                if not charging and part and delta.Magnitude<=number(state.cuirassierRange,11,0,15) then threats+=1 end
            end
        end
        g.threats=threats;state.cuirassierThreats=threats
        local incoming=false
        for _,record in pairs(g.actors) do
            local value=record.weapon.Value
            if value=='Prepare' or value=='Swing' or value=='Thrust' or value=='Charge' then
                incoming=true
                break
            end
        end
        g.urgentCount=0
        for _,entry in ipairs(ctx.candidates) do
            if urgent(ctx,entry) then g.urgentCount+=1 end
        end
        if threats>0 and incoming then
            -- An ordinary preparation/swing owns this action until recovery.
            -- Activating the guard here used to cancel the prepared attack.
            if busy and not g.active then
                state.guardDeferred=(state.guardDeferred or 0)+1
                return
            end
            if not g.active then g.active=true;g.epoch+=1;g.preparedAt=nil;g.preparing=false end
            g.sideDirection,g.cooldown=side,cooldown
            state.cuirassierActive=true
            -- The guard activates from an actual Cuirassier sword event. Nearby
            -- idle Cuirassiers must not cancel ordinary weapon attacks.
            -- A walking/unengaged cuirassier may never swing at this distance.
            -- Keep the ordinary exposed-head opportunity instead of waiting forever.
            if g.urgentCount==0 and g.preparedAt and os.clock()>=g.readyAt then
                for agent,record in pairs(g.actors) do
                    if agent:GetAttribute('Stance')~=true and record.weapon.Value~='' then
                        local part,health,delta=ctx.target(agent,state.headshots and 'Head' or 'Right Arm')
                        local phase=agent:FindFirstChild('State')
                        local charging=phase and (phase.Value=='Charge' or phase.Value=='BeginCharge' or phase.Value=='Impale')
                        if part and not charging and beginSwing(true) then
                            local epoch,generation=g.epoch,g.generation
                            task.delay(0.1,function()
                                if not valid(epoch) or generation~=g.generation then return end
                                for candidate,entry in pairs(g.actors) do
                                    if candidate:GetAttribute('Stance')~=true and entry.weapon.Value~='' then
                                        local hit,h,d=ctx.target(candidate,state.headshots and 'Head' or 'Right Arm')
                                        if hit then send(candidate,hit,h,d,true) end
                                    end
                                end
                            end)
                            break
                        end
                    end
                end
            end
            if g.preparedAt and os.clock()>=g.readyAt
                and os.clock()-g.preparedAt>0.9 and os.clock()-g.lastSwordEvent>0.5
                and not busy and beginSwing(true) then
                for agent,record in pairs(g.actors) do
                    if record.weapon.Value~='' then
                        local part,health,delta=guardTarget(record,true)
                        if part then
                            send(agent,part,health,delta,true)
                            break
                        end
                    end
                end
            end
        elseif g.active then deactivate() end
    end
    function g.destroy()
        deactivate()
        for agent,record in pairs(g.actors) do
            record.connection:Disconnect();record.healthConnection:Disconnect();g.actors[agent]=nil
        end
    end
    g.suspend=deactivate
    return g
end
guard=createCuirassierGuard()
connection=RunService.Heartbeat:Connect(function(dt)
    updateEndlessFacing(dt)
    elapsed+=dt
    if elapsed<0.05 then return end
    elapsed=0
    if not state.enabled then stopPreparation();return end
    local ok,err=pcall(function()
        local character=player.Character
        local humanoid=character and character:FindFirstChildOfClass('Humanoid')
        local root=character and character:FindFirstChild('HumanoidRootPart')
        if not root or not humanoid or humanoid.Health<=0 then guard.suspend();state.status='Waiting for spawn';return end
        if rotationBlocked(character) then
            state.facingPart=nil;state.facingAgent=nil;state.facingUpdatedAt=nil
            if activeSwingTrack and activeSwingTrack.IsPlaying then activeSwingTrack:Stop(0.08) end
            stopPreparation();guard.suspend();state.status='Facing paused for grab or treatment';return
        end
        local care=env.GBTeamCare
        if not busy and care and care.shouldHold() then state.facingPart=nil;state.facingAgent=nil;stopPreparation();guard.suspend();state.status='Yielding to surgeon treatment';return end
        local builder=env.GBBuilder
        if not state.isActionBusy() and builder and builder.wantsBuild and builder.wantsBuild() then
            state.facingPart=nil;state.facingAgent=nil;stopPreparation();guard.suspend();state.status='Yielding to safe construction';return
        end
        local backpack=player:FindFirstChildOfClass('Backpack')
        local tool,config,remote,direction=weapon(character)
        if not tool and state.allowBackpack then tool,config,remote,direction=weapon(backpack) end
        if not tool then guard.suspend();state.status='Equip a supported melee weapon';return end
        if nativeThrustCharge(character,tool) then
            releaseFacing()
            state.facingPart=nil;state.facingAgent=nil;state.facingUpdatedAt=nil
            if activeSwingTrack and activeSwingTrack.IsPlaying then activeSwingTrack:Stop(0.08) end
            stopPreparation();guard.suspend()
            state.status='Native thrust charge'
            return
        end
        local zombies=workspace:FindFirstChild('Zombies')
        if not zombies then guard.suspend();state.status='No zombies';return end
        local limit=number(state.range,11,0,30)
        if state.respectWeaponRange then limit=math.min(limit,number(config:GetAttribute('LimitRange'),6,0,30)) end
        local function live()
            return state.enabled and env.GBKillAura==state and player.Character==character
                and humanoid.Health>0 and root.Parent==character and config.Parent==tool
                and not nativeThrustCharge(character,tool)
                and (tool.Parent==character or (state.allowBackpack and tool.Parent==backpack))
        end
        local ignore={character,zombies,workspace.CurrentCamera}
        local nearestBomber
        local detectionRange=number(state.bomberDetectionRange,35,0,60)
        for _,agent in ipairs(zombies:GetChildren()) do
            local kind=agent:GetAttribute('Type')
            if kind=='Barrel' or kind=='Bomber' or agent:HasTag('Bomber') then
                local bodyRoot=agent:FindFirstChild('HumanoidRootPart')
                local health=agent:FindFirstChildOfClass('Humanoid')
                if bodyRoot and health and health.Health>0 then
                    local distance=(bodyRoot.Position-root.Position).Magnitude
                    if distance<=detectionRange and (not nearestBomber or distance<nearestBomber) then
                        nearestBomber=distance
                    end
                end
            end
            local ref=agent:FindFirstChild('ClientRef')
            if ref and ref.Value then ignore[#ignore+1]=ref.Value end
        end
        for _,mate in ipairs(Players:GetPlayers()) do
            if mate.Character then ignore[#ignore+1]=mate.Character end
        end
        state.nearestBomberDistance=nearestBomber
        local sight=RaycastParams.new();sight.FilterType=Enum.RaycastFilterType.Exclude
        sight.FilterDescendantsInstances=ignore;sight.IgnoreWater=true
        local function meleeObstructed(origin,point)
            local params=sight
            local exclusions
            for _=1,8 do
                local hit=workspace:Raycast(origin,point-origin,params)
                if not hit then return false end
                local part=hit.Instance
                local name=part.Name:lower():gsub('[%s_%-]','')
                local folder=workspace:FindFirstChild('IgnoreParts')
                local spawnBarrier=part:IsA('BasePart') and part.Transparency>=0.99
                    and (name=='spawnbarrier' or name=='zombiebarrier'
                        or ((name=='barrier' or name=='doorpass') and folder and part:IsDescendantOf(folder)))
                if not spawnBarrier then return true end
                if not exclusions then
                    exclusions=table.clone(ignore)
                    params=RaycastParams.new()
                    params.FilterType=Enum.RaycastFilterType.Exclude
                    params.IgnoreWater=true
                end
                exclusions[#exclusions+1]=part
                params.FilterDescendantsInstances=exclusions
            end
            return true
        end
        local function hasBomberCover(agent,body)
            local barrel=body:FindFirstChild('HumanoidRootPart') or agent:FindFirstChild('HumanoidRootPart')
            if not barrel then return false end
            local position=barrel.Position
            -- A protected player could still set off a blast beside a teammate.
            for _,mate in ipairs(Players:GetPlayers()) do
                local other=mate~=player and mate.Character
                local human=other and other:FindFirstChildOfClass('Humanoid')
                local otherRoot=other and other:FindFirstChild('HumanoidRootPart')
                if human and human.Health>0 and otherRoot and (otherRoot.Position-position).Magnitude<35 then
                    return false
                end
            end
            local mapName=workspace:GetAttribute('Map')
            local map=type(mapName)=='string' and workspace:FindFirstChild(mapName)
            if not map then return false end
            for _,height in {-1,0,1} do
                local from=root.Position+Vector3.new(0,height,0)
                local hit=workspace:Raycast(from,position-from,sight)
                local wall=hit and hit.Instance
                if not wall or not wall:IsA('BasePart') or not wall.Anchored or not wall.CanCollide
                    or wall.Transparency>0.1 or not wall:IsDescendantOf(map) then return false end
            end
            return true
        end
        local function target(agent,preferredPart,searchLimit,forFacing)
            if not live() or agent.Parent~=zombies or agent:HasTag('Invincible') then return end
            local kind=agent:GetAttribute('Type')
            local bomber=kind=='Barrel' or kind=='Bomber' or agent:HasTag('Bomber')
            local phase=agent:FindFirstChild('State')
            if agent:FindFirstChildOfClass('ForceField') or (phase and phase:IsA('StringValue') and phase.Value=='Spawn') then return end
            local health=agent:FindFirstChildOfClass('Humanoid')
            local ref=agent:FindFirstChild('ClientRef')
            local body=ref and ref:IsA('ObjectValue') and ref.Value or agent
            if not health or health.Health<=0 or not body then return end
            local function checkPart(part)
                if not part or not part:IsA('BasePart') then return end
                local delta=part.Position-root.Position
                if delta.Magnitude<0.001 or delta.Magnitude>(searchLimit or limit) then return end
                local bearing=Vector3.new(delta.X,0,delta.Z)
                if not forFacing and state.frontOnly and not state.autoFace and bearing.Magnitude>0.001
                    and root.CFrame.LookVector:Dot(bearing.Unit)<0.5 then return end
                -- A low barricade can obstruct a waist-height ray while the
                -- target's head is exposed. Keep the same root-based reach.
                local eye=character:FindFirstChild('Head')
                local origin=eye and (eye.Position-root.Position).Magnitude<=4 and eye.Position or root.Position
                if meleeObstructed(origin,part.Position) then return end
                if bomber and state.avoidBombers and not hasBomberCover(agent,body) then return end
                return part,delta
            end
            if preferredPart then
                local part,delta=checkPart(body:FindFirstChild(preferredPart))
                if part then return part,health,delta end
                return
            end
            if state.headshots then
                local head,delta=checkPart(body:FindFirstChild('Head'))
                if head then return head,health,delta end
            end
            local part,delta=checkPart(body:FindFirstChild('Torso') or body:FindFirstChild('UpperTorso'))
            if part then return part,health,delta end
            if bomber and state.avoidBombers then
                -- A limb can protrude beside cover even when the head and torso
                -- are hidden. It must pass the same range, sight and cover checks.
                for _,name in ipairs({'Right Arm','Left Arm','Right Leg','Left Leg'}) do
                    local limb,offset=checkPart(body:FindFirstChild(name))
                    if limb then return limb,health,offset end
                end
            end
        end
        local function collectTargets()
            local candidates={}
            for _,agent in ipairs(zombies:GetChildren()) do
                local part,_,delta=target(agent)
                if part then
                    local kind=agent:GetAttribute('Type')
                    local rescue=state.rescueVictim(agent)~=nil
                    local priority=delta.Magnitude<3 and -2 or (rescue and -1 or (kind=='Fast' and 1 or 2))
                    candidates[#candidates+1]={agent=agent,distance=delta.Magnitude,priority=priority}
                end
            end
            table.sort(candidates,function(a,b)
                -- Clear grab-range threats and incoming runners before rotating
                -- through the rest of a larger crowd for fairness.
                if a.priority~=b.priority then return a.priority<b.priority end
                local ar,br=lastSent[a.agent] or 0,lastSent[b.agent] or 0
                if ar~=br then return ar<br end
                return a.distance<b.distance
            end)
            return candidates
        end
        local candidates=collectTargets()
        -- Navigation follows the rendered part used by contact checks. The
        -- replicated agent root may lag behind a moving rendered body.
        local focusAgent=busy and state.facingAgent or (candidates[1] and candidates[1].agent)
        local focusPart=focusAgent and target(focusAgent,nil,state.facingMaxRange or limit,true)
        if not focusPart then
            local distance=math.huge
            for _,agent in ipairs(zombies:GetChildren()) do
                local part,_,delta=target(agent,nil,limit,true)
                if part and delta.Magnitude<distance then focusAgent=agent;focusPart=part;distance=delta.Magnitude end
            end
        end
        state.facingAgent=focusAgent;state.facingPart=focusPart;state.facingUpdatedAt=os.clock()
        guard.update({character=character,root=root,tool=tool,config=config,remote=remote,direction=direction,
            zombies=zombies,live=live,target=target,collect=collectTargets,candidates=candidates})
        if guard.active or busy or os.clock()<guard.nextReady then return end
        if activeSwingTrack and activeSwingTrack.IsPlaying then state.status='Finishing swing follow-through';return end
        local anticipatory=false
        if #candidates==0 and state.anticipateRunners then
            local preparationLimit=math.max(limit,number(state.preparationRange,23,0,30))
            for _,agent in ipairs(zombies:GetChildren()) do
                local kind=agent:GetAttribute('Type')
                local phase=agent:FindFirstChild('State')
                local approaching=phase and (phase.Value=='Charge' or phase.Value=='PursueTarget' or phase.Value=='FollowPath')
                if (kind=='Fast' or kind=='Runner' or kind=='ViralRunner') and approaching then
                    -- Begin the windup while turning in Endless; contact still
                    -- requires the ordinary facing, reach and sight checks.
                    local allowTurning=state.endlessFacing and state.endlessFacing()
                    local part,_,delta=target(agent,nil,preparationLimit,allowTurning)
                    if part then candidates={{agent=agent,distance=delta.Magnitude}};anticipatory=true;break end
                end
            end
        end
        if #candidates==0 then
            if nearestBomber then
                state.status=nearestBomber>limit and 'Barrel detected outside melee reach'
                    or 'Barrel detected; waiting for a clear, covered hit'
            else
                state.status=state.facingPart and 'Waiting to face target' or 'Waiting for nearby zombie'
            end
            return
        end
        state.facingAgent=candidates[1].agent
        state.facingPart=target(state.facingAgent,nil,anticipatory and number(state.preparationRange,23,0,30) or limit,true)
        state.facingMaxRange=anticipatory and number(state.preparationRange,23,0,30) or limit
        state.facingUpdatedAt=os.clock()
        busy=true;state.attackInProgress=true
        task.spawn(function()
            local success,failure=pcall(function()
                if not live() then return end
                state.lastWeapon=tool.Name
                state.lastUnequipped=tool.Parent~=character
                state.status='Preparing'
                local prepareDuration=number(config:GetAttribute('PrepareTime'),0.4,0.05,5)+0.02
                direction=animateSwing(tool,direction,true,prepareDuration)
                remote:FireServer('PrepareSwing')
                task.wait(prepareDuration)
                if not live() then return end
                if guard.active then state.status='Cuirassier guard took priority';return end
                candidates=collectTargets()
                if #candidates==0 and state.facingAgent and target(state.facingAgent,nil,limit,true) then
                    state.status='Holding preparation while facing moving target'
                    state.facingHolds=(state.facingHolds or 0)+1
                    local deadline=os.clock()+0.3
                    while live() and not guard.active and #candidates==0 and os.clock()<deadline
                        and target(state.facingAgent,nil,limit,true) do
                        task.wait(0.02);candidates=collectTargets()
                    end
                end
                if anticipatory and #candidates==0 then
                    state.status='Holding preparation for incoming runner'
                    local deadline=os.clock()+0.8
                    while live() and not guard.active and #candidates==0 and os.clock()<deadline do
                        task.wait(0.02)
                        candidates=collectTargets()
                    end
                    if not live() or guard.active then return end
                end
                if #candidates==0 then
                    -- A target dying during the backswing must not snap the
                    -- pose away. Finish visually, without dispatching an attack.
                    animateSwing(tool,direction,false)
                    state.status='Target gone; finishing visual swing'
                    return
                end
                if state.endlessFacing and state.endlessFacing() then
                    local swingAgent=state.facingAgent
                    if not swingAgent or not target(swingAgent) then swingAgent=candidates[1].agent end
                    state.facingAgent=swingAgent
                    state.facingMaxRange=limit
                end
                direction=animateSwing(tool,direction,false)
                remote:FireServer('Swing',direction=='Up' and 'Over' or (direction=='Down' and 'Down' or 'Side'),direction)
                state.swings+=1
                local swingId=state.swings
                local recoverAt=os.clock()+number(config:GetAttribute('SwingTime'),1.05,0.2,5)
                    +number(state.recoveryMargin,0.35,0.15,2)
                -- DealTime is not the initial contact delay. The normal controller
                -- starts hit checks at 0.1 seconds; late batches lost group damage.
                local hitDelay=number(state.hitDelay,0.1,0.05,0.25)
                task.wait(hitDelay)
                candidates=collectTargets()
                if state.endlessFacing and state.endlessFacing() then
                    -- A moving enemy can cross the edge of the swing cone
                    -- between frames. Give the current aim a brief chance to catch up.
                    local swingAgent=state.facingAgent
                    local missedInitialContact=#candidates==0
                    local deadline=os.clock()+0.08
                    while #candidates==0 and live() and not guard.active and os.clock()<deadline
                        and state.endlessFacing() and swingAgent and target(swingAgent,nil,limit,true) do
                        task.wait(0.02)
                        candidates=collectTargets()
                    end
                    if missedInitialContact and #candidates>0 then
                        state.recoveredHitWindows=(state.recoveredHitWindows or 0)+1
                    end
                    for i,entry in ipairs(candidates) do
                        if entry.agent==state.facingAgent then
                            table.remove(candidates,i)
                            table.insert(candidates,1,entry)
                            break
                        end
                    end
                end
                local observations={}
                local directionConfig=config:FindFirstChild(direction)
                local cap=(directionConfig and directionConfig:GetAttribute('MaxHits')) or config:GetAttribute('MaxHits')
                state.targetCap=math.floor(number(cap,3,1,16))
                state.eligibleTargets=#candidates
                for i=1,math.min(#candidates,state.targetCap,math.floor(number(state.maxTargets,3,1,16))) do
                    local agent=candidates[i].agent
                    local part,health,delta=target(agent)
                    if part then
                        observations[#observations+1]={agent=agent,health=health,before=health.Health}
                        local headshot=part.Name=='Head'
                        remote:FireServer('HitZombieZM',agent,part.Position,headshot,delta.Unit*25,part.Name,-delta.Unit,direction)
                        state.requests+=1
                        if state.rescueVictim(agent) then state.rescueRequests=(state.rescueRequests or 0)+1 end
                        if headshot then state.headshotRequests+=1 end
                        lastSent[agent]=state.swings
                        state.lastHitPart=part.Name
                        state.lastTargetType=agent:GetAttribute('Type')
                        state.lastHitPosition=part.Position
                        state.lastHitDistance=delta.Magnitude
                        local bearing=Vector3.new(delta.X,0,delta.Z)
                        state.lastHitFacingDot=bearing.Magnitude>.001 and root.CFrame.LookVector:Dot(bearing.Unit) or 1
                    end
                end
                state.lastBatchSize=#observations
                if #observations==0 then state.emptyHitWindows=(state.emptyHitWindows or 0)+1 end
                state.status=#observations>0 and 'Hit requests sent' or 'No target in hit window'
                -- Observation must not impose a minimum attack duration on fast weapons.
                task.delay(0.8,function()
                    if not state.enabled or env.GBKillAura~=state then return end
                    local dropped,removed=0,0
                    for _,entry in ipairs(observations) do
                        if entry.health.Health<entry.before then dropped+=1 end
                        if entry.agent.Parent~=zombies then removed+=1 end
                    end
                    state.observedHealthDrops+=dropped
                    state.observedRemovals+=removed
                    -- An older result must not overwrite a newer swing's status.
                    if state.swings==swingId then
                        state.lastDamagedTargets=dropped
                        state.lastRemovedTargets=removed
                        state.status=removed>0 and ('Targets removed: '..removed) or (dropped>0 and ('Health drops observed: '..dropped) or 'No health drop observed')
                    end
                end)
                task.wait(math.max(0,recoverAt-os.clock()))
            end)
            if not success or not live() or not guard.active then stopPreparation() end
            if not success then state.lastError=tostring(failure);state.status='Error' end
            busy=false;state.attackInProgress=false
        end)
    end)
    if not ok then state.lastError=tostring(err);state.status='Error' end
end)
-- END EMBEDDED gb_kill_aura.lua
end)

loader.ready = next(loader.errors) == nil
print(loader.ready and '[Sapper Loader] visuals, auto-repair, parry and kill aura loaded' or '[Sapper Loader] loaded with component errors; inspect getgenv().SapperLoader.errors')
