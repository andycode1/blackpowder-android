-- Focused runtime model: property signals, instance lifetime and render ordering.
local function signal()
    local self = {listeners = {}}
    function self:Connect(fn)
        local c = {Connected = true, fn = fn}
        function c:Disconnect() self.Connected = false end
        table.insert(self.listeners, c)
        return c
    end
    function self:Fire(...)
        local copy = table.clone(self.listeners)
        for _, c in ipairs(copy) do if c.Connected then c.fn(...) end end
    end
    return self
end
local vectorMeta = {}
vectorMeta.__index = function(v, k)
    if k == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
    if k == "Dot" then return function(a,b) return a.X*b.X + a.Y*b.Y + a.Z*b.Z end end
end
local function vector(x,y,z) return setmetatable({X=x,Y=y,Z=z or 0}, vectorMeta) end
vectorMeta.__sub = function(a,b) return vector(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vectorMeta.__add = function(a,b) return vector(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
local Vector3, Vector2 = {new=vector}, {new=vector}
local Color3 = {new=function(r,g,b) return {R=r,G=g,B=b} end}
function Color3.fromRGB(r,g,b) return Color3.new(r/255,g/255,b/255) end
local UDim, UDim2 = {new=function(...) return {...} end}, {}
UDim2.new = function(...) return {...} end
UDim2.fromScale = UDim2.new
UDim2.fromOffset = UDim2.new
local Enum = setmetatable({}, {__index=function(t,k)
    local e = setmetatable({}, {__index=function(e2,k2)
        local value = {Name=k2,Value=100}
        rawset(e2,k2,value)
        return value
    end})
    rawset(t,k,e); return e
end})
local parents = {
    Part="BasePart", ColorCorrectionEffect="PostEffect", BloomEffect="PostEffect",
    TextLabel="GuiObject", TextButton="GuiObject", Frame="GuiObject", ScrollingFrame="GuiObject",
}
local methods = {}
function methods:IsA(c) return self.ClassName == c or parents[self.ClassName] == c or c == "Instance" end
function methods:GetChildren() return table.clone(self._children) end
function methods:GetDescendants()
    local result = {}
    local function visit(o)
        for _, child in ipairs(o._children) do table.insert(result,child); visit(child) end
    end
    visit(self); return result
end
function methods:QueryDescendants(selector)
    local result = {}
    for _, o in ipairs(self:GetDescendants()) do
        for class in selector:gmatch("[%w_]+") do
            if o:IsA(class) then table.insert(result,o); break end
        end
    end
    return result
end
function methods:FindFirstChild(name) for _,o in ipairs(self._children) do if o.Name==name then return o end end end
function methods:FindFirstChildOfClass(class) for _,o in ipairs(self._children) do if o:IsA(class) then return o end end end
function methods:IsDescendantOf(parent)
    local p=self.Parent
    while p do if p==parent then return true end; p=p.Parent end
    return false
end
function methods:WorldToViewportPoint(point)
    return vector(640+point.X*10,360-point.Y*10,point.Z),point.Z>0
end
function methods:GetAttribute(k) return self._attributes[k] end
function methods:SetAttribute(k,v) self._attributes[k]=v end
function methods:GetPropertyChangedSignal(k)
    if not self._signals[k] then self._signals[k]=signal() end
    return self._signals[k]
end
function methods:Destroy()
    if self._destroyed then return end
    self.Parent=nil
    for _,o in ipairs(self:GetChildren()) do o:Destroy() end
    self._destroyed=true
end
local function ancestors(parent, event, object)
    while parent do parent[event]:Fire(object); parent=parent.Parent end
end
local mt = {
    __index=function(self,k) return methods[k] or self._props[k] end,
    __newindex=function(self,k,v)
        if k:sub(1,1)=="_" then rawset(self,k,v); return end
        local old=self._props[k]
        if old==v then return end
        if k=="Parent" then
            if old then
                ancestors(old,"DescendantRemoving",self)
                local i=table.find(old._children,self); if i then table.remove(old._children,i) end
            end
            self._props[k]=v
            if old then old.ChildRemoved:Fire(self) end
            if v then table.insert(v._children,self); v.ChildAdded:Fire(self); ancestors(v,"DescendantAdded",self) end
        else self._props[k]=v end
        if self._signals[k] then self._signals[k]:Fire() end
    end,
}
local Instance = {}
function Instance.new(class)
    return setmetatable({_props={ClassName=class,Name=class,Enabled=true,Visible=true,Value=0,
        FieldOfView=70,Brightness=1,ClockTime=18,Density=0.5,Haze=2,Glare=1,Offset=0.3,
        CFrame={Position=vector(0,0,0),LookVector=vector(0,0,1)},ViewportSize=vector(1280,720),
        DescendantAdded=signal(),DescendantRemoving=signal(),ChildAdded=signal(),ChildRemoved=signal(),Activated=signal()},
        _children={},_signals={},_attributes={}}, mt)
end
local env={}
local function getgenv() return env end
local Drawing={}
local drawingObjects={}
function Drawing.new(class)
    local o={Class=class,Visible=false,Remove=function(self) self.Removed=true end}
    table.insert(drawingObjects,o); return o
end
local function new(class,name,parent) local o=Instance.new(class);o.Name=name;o.Parent=parent;return o end
local Workspace=new("Workspace","Workspace")
local Lighting=new("Lighting","Lighting")
local camera=new("Camera","Camera",Workspace)
Workspace.CurrentCamera=camera
local Players=new("Players","Players")
local player=new("Player","Local",Players)
Players.LocalPlayer=player
local gui=new("PlayerGui","PlayerGui",player)
local options=new("Folder","Options",player)
local particles=new("BoolValue","Particles",options);particles.Value=true
local vignette=new("ScreenGui","BloodLossVignette",gui)
local colorEffect=new("ColorCorrectionEffect","Grade",Lighting)
local fog=new("Atmosphere","Atmosphere",Lighting)
local smoke=new("Smoke","Smoke",Workspace)
local fire=new("ParticleEmitter","FuseFlame",Workspace)
local zombies=new("Folder","Zombies",Workspace)
local function zombie(kind,distance)
    local model=new("Model",kind,zombies); model:SetAttribute("Type",kind)
    local h=new("Humanoid","Humanoid",model);h.Health=100
    local root=new("Part","HumanoidRootPart",model);root.Position=vector(0,0,distance)
    return model,h
end
local bomber,bomberHum=zombie("Barrel",30)
local igniter=zombie("Igniter",80)
local normal=zombie("Normal",20)
local RunService={Heartbeat=signal(),steps={}}
function RunService:BindToRenderStep(name,priority,fn) self.steps[name]={fn=fn,priority=priority} end
function RunService:UnbindFromRenderStep(name) self.steps[name]=nil end
function RunService:Frame() for _,s in pairs(self.steps) do s.fn() end;self.Heartbeat:Fire(0.2) end
Players.PlayerRemoving=signal()
local remotePlayer
function Players:GetPlayers() return remotePlayer and {player,remotePlayer} or {player} end
function Players:GetPlayerFromCharacter() return nil end
local UserInputService={InputBegan=signal()}
function UserInputService:GetFocusedTextBox() return nil end
local services={Workspace=Workspace,Lighting=Lighting,Players=Players,RunService=RunService,UserInputService=UserInputService}
local game={GetService=function(_,k) return services[k] end}
local function equal(actual,expected,message) assert(actual==expected,(message or "mismatch")..": "..tostring(actual).." ~= "..tostring(expected)) end
