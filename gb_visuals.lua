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
