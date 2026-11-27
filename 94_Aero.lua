local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

assert(game.PlaceId == 3279760276, "This script is for '94 REMASTERED.")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    for _ = 1, 50 do
        task.wait(0.1)
        LocalPlayer = Players.LocalPlayer
        if LocalPlayer then break end
    end
end
if not LocalPlayer then return end

local env = (getgenv and getgenv()) or _G
if env.Aero94 and type(env.Aero94.unload) == "function" then
    pcall(env.Aero94.unload)
end

local C = {
    window = Color3.fromRGB(20, 20, 20),
    header = Color3.fromRGB(24, 24, 24),
    child = Color3.fromRGB(23, 23, 23),
    frame = Color3.fromRGB(30, 30, 30),
    hover = Color3.fromRGB(40, 40, 40),
    accent = Color3.fromRGB(179, 44, 58),
    text = Color3.fromRGB(255, 255, 255),
    dim = Color3.fromRGB(150, 150, 150),
    faint = Color3.fromRGB(105, 105, 105),
    danger = Color3.fromRGB(255, 92, 122),
    good = Color3.fromRGB(88, 232, 168),
    black = Color3.fromRGB(0, 0, 0),
}

local CONFIG_PATH = "94_Aero_config.json"

local Config = {
    ESP = {
        enabled = false,
        boxes = true,
        names = true,
        health = true,
        distance = true,
        tracers = false,
        showAllies = false,
        targetHighlight = true,
        maxDistance = 2500,
        maxPlayers = 16,
        refresh = 30,
        opacity = 85,
        detailDistance = 1200,
        showWeapon = false,
        enemyColor = Color3.fromRGB(255, 105, 105),
        allyColor = Color3.fromRGB(100, 200, 255),
    },
    Silent = {
        enabled = false,
        targetPart = "Head",
        fov = 160,
        maxDistance = 2000,
        hitChance = 100,
        teamCheck = false,
        visibility = false,
        prediction = false,
        gravity = false,
        requireADS = false,
        showFov = false,
    },
    Weapons = {
        infiniteAmmo = false,
        rpgNoReload = false,
        wallPenetration = false,
        wallPower = 100,
    },
    Settings = {
        version = "1.0",
    },
}

local function deepCopy(t)
    local o = {}
    for k, v in pairs(t) do
        if type(v) == "table" then o[k] = deepCopy(v) else o[k] = v end
    end
    return o
end

local Defaults = deepCopy(Config)

local function serialize(v)
    local tv = typeof(v)
    if tv == "Color3" then return { __type = "Color3", r = v.R, g = v.G, b = v.B } end
    if tv == "EnumItem" then
        return { __type = "Enum", enum = v.EnumType and v.EnumType.Name, name = v.Name }
    end
    if tv == "table" then
        local o = {}
        for k, val in pairs(v) do o[k] = serialize(val) end
        return o
    end
    return v
end

local function deserialize(v)
    if typeof(v) == "table" then
        if v.__type == "Color3" then return Color3.new(v.r, v.g, v.b) end
        if v.__type == "Enum" then
            local ok, item = pcall(function() return Enum[v.enum][v.name] end)
            if ok then return item end
            return nil
        end
        local o = {}
        for k, val in pairs(v) do o[k] = deserialize(val) end
        return o
    end
    return v
end

local function applyTable(dst, src)
    for k, v in pairs(src) do
        if dst[k] ~= nil and type(dst[k]) == "table" and type(v) == "table" then
            applyTable(dst[k], v)
        elseif dst[k] ~= nil and type(v) ~= "table" then
            dst[k] = v
        end
    end
end

local function loadConfig()
    if isfile and readfile then
        local ok, data = pcall(function()
            if not isfile(CONFIG_PATH) then return nil end
            return HttpService:JSONDecode(readfile(CONFIG_PATH))
        end)
        if ok and data then
            local ok2, decoded = pcall(deserialize, data)
            if ok2 and type(decoded) == "table" then applyTable(Config, decoded) end
        end
    end
end

local function saveConfig()
    if writefile then
        local ok = pcall(function()
            writefile(CONFIG_PATH, HttpService:JSONEncode(serialize(Config)))
        end)
        return ok
    end
    return false
end

loadConfig()

local function clearTable(t)
    for k in pairs(t) do t[k] = nil end
end

local S = {
    stopped = false,
    startClock = os.clock(),
    version = Config.Settings.version,
    hookReady = false,
    hookStatus = "waiting for ACS",
    ammoStatus = "off",
    ammoFault = nil,
    ammoRefills = 0,
    drawing = Drawing ~= nil,
    espRendered = 0,
    targetName = "none",
    lastTarget = "none",
    travelTime = 0,
    seen = 0,
    localShots = 0,
    redirected = 0,
    wallShots = 0,
    errors = 0,
    lastError = "",
    fps = 0,
    frameMs = 0,
}

local records = {}
local drawings = {}
local fovCircle, targetDot
local hookHandler, originalProjectile, currentWrapper
local ammoScript, ammoEnvironment
local menuVisible = true
local menuPos = nil
local uiS = 1
local menuGui, hudGui, fallbackGui
local menuFrame, watermark, watermarkSub
local activeSlider = nil
local dropdownOverlay, dropdownBlocker
local uiConns = {}
local coreConns = {}
local statusLabels = {}
local toggleRefreshers = {}
local viewportToken = 0
local viewportConn
local buildUI, buildUIInternal, buildFallback, toggleMenu, unload

local function create(class, props)
    local o = Instance.new(class)
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then o[k] = v end
        end
        if props.Parent then o.Parent = props.Parent end
    end
    return o
end

local function track(c)
    table.insert(uiConns, c)
    return c
end

local function trackCore(c)
    table.insert(coreConns, c)
    return c
end

local function makeGui(name, order, ignoreInset)
    local g = Instance.new("ScreenGui")
    g.Name = name
    g.ResetOnSpawn = false
    g.IgnoreGuiInset = ignoreInset and true or false
    g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    g.DisplayOrder = order or 100
    g.Enabled = true
    if syn and syn.protect_gui then pcall(function() syn.protect_gui(g) end) end
    if protect_gui then pcall(function() protect_gui(g) end) end
    local function try(f)
        local ok, parent = pcall(f)
        if ok and parent then
            local ok2 = pcall(function() g.Parent = parent end)
            if ok2 and g.Parent then return true end
        end
        return false
    end
    if gethui and try(gethui) then return g end
    if try(function() return game:GetService("CoreGui") end) then return g end
    if try(function() return LocalPlayer:WaitForChild("PlayerGui") end) then return g end
    pcall(function() g.Parent = LocalPlayer.PlayerGui end)
    if not g.Parent then
        warn("[94_Aero] Could not parent GUI: " .. tostring(name))
    end
    return g
end

local function addCorner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 6)
    c.Parent = parent
    return c
end

local function addStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color or C.frame
    s.Thickness = thickness or 1
    s.Parent = parent
    return s
end

local function isTap(input)
    return input and (input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch)
end

local function sx(n)
    return math.floor(n * uiS + 0.5)
end

local function fs(n)
    return math.max(9, math.floor(n * uiS + 0.5))
end

local function newDrawing(kind, props)
    if not Drawing then return nil end
    local ok, d = pcall(function() return Drawing.new(kind) end)
    if not ok or not d then return nil end
    drawings[d] = true
    d.Visible = false
    for k, v in pairs(props or {}) do
        pcall(function() d[k] = v end)
    end
    return d
end

local function removeDrawing(d)
    if not d then return end
    drawings[d] = nil
    pcall(function() d:Remove() end)
end

local function clearDrawings()
    for d in pairs(drawings) do pcall(function() d:Remove() end) end
    clearTable(drawings)
end

local function hideRecord(record)
    record.visible = false
    if record.drawings then
        for _, d in pairs(record.drawings) do d.Visible = false end
    end
end

local function removeRecord(p)
    local record = records[p]
    if record and record.drawings then
        for _, d in pairs(record.drawings) do removeDrawing(d) end
    end
    records[p] = nil
end

local function addPlayer(p)
    if p ~= LocalPlayer then records[p] = records[p] or { weaponRefresh = 0, visible = false } end
end

local function allies(p)
    if LocalPlayer.Team and p.Team and not LocalPlayer.Neutral and not p.Neutral then
        return LocalPlayer.TeamColor == p.TeamColor
    end
    local mine, theirs = LocalPlayer.Character, p.Character
    local a, b = mine and mine:FindFirstChild("TEAM"), theirs and theirs:FindFirstChild("TEAM")
    return a and b and a:IsA("ValueBase") and b:IsA("ValueBase") and a.Value == b.Value or false
end

local function validPlayer(p, forAim)
    if p == LocalPlayer or not p.Parent then return nil end
    if p.Team and p.Team.Name == "Choosing" then return nil end
    local c = p.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    local root = c and c:FindFirstChild("HumanoidRootPart")
    if not h or h.Health <= 0 or not root or not root:IsA("BasePart") then return nil end
    local friendly = allies(p)
    if forAim then
        if Config.Silent.teamCheck and friendly then return nil end
        if c:FindFirstChildOfClass("ForceField") then return nil end
    elseif friendly and not Config.ESP.showAllies then
        return nil
    end
    return c, h, root, friendly
end

local function normalizePart(value)
    local part = type(value) == "table" and value[1] or value
    if part == "Head" or part == "Torso" or part == "HumanoidRootPart" then return part end
    return "Head"
end

local function aimPart(c)
    local name = normalizePart(Config.Silent.targetPart)
    local part = c:FindFirstChild(name)
    if not part and name == "Torso" then part = c:FindFirstChild("UpperTorso") end
    return part and part:IsA("BasePart") and part or nil
end

local function lineClear(origin, position, enemy)
    local camera = workspace.CurrentCamera
    local ignore = {}
    if LocalPlayer.Character then table.insert(ignore, LocalPlayer.Character) end
    if camera then table.insert(ignore, camera) end
    local acs = workspace:FindFirstChild("ACS_WorkSpace")
    if acs then
        for _, name in ipairs({ "Client", "Server", "Boulets" }) do
            local folder = acs:FindFirstChild(name)
            if folder then table.insert(ignore, folder) end
        end
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    params.FilterDescendantsInstances = ignore
    local direction = position - origin
    if direction.Magnitude < 0.001 then return true end
    for _ = 1, 8 do
        local hit = workspace:Raycast(origin, direction, params)
        if not hit or hit.Instance:IsDescendantOf(enemy) then return true end
        local part = hit.Instance
        if part:IsA("BasePart") and (part.Transparency >= 0.95
            or (not part.CanCollide and part.Name ~= "Head" and part.Name ~= "Torso")) then
            table.insert(ignore, part)
            params.FilterDescendantsInstances = ignore
        else
            return false
        end
    end
    return false
end

local function selectTarget(origin)
    local camera = workspace.CurrentCamera
    local myChar = LocalPlayer.Character
    local myHum = myChar and myChar:FindFirstChildOfClass("Humanoid")
    if not camera or not myHum or myHum.Health <= 0 then return nil end
    if LocalPlayer.Team and LocalPlayer.Team.Name == "Choosing" then return nil end
    local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
    local candidates = {}
    for p in pairs(records) do
        local c, _, root = validPlayer(p, true)
        if c then
            local part = aimPart(c)
            if part and (part.Position - origin).Magnitude <= Config.Silent.maxDistance then
                local point, onScreen = camera:WorldToViewportPoint(part.Position)
                if onScreen and point.Z > 0 then
                    local distance = (Vector2.new(point.X, point.Y) - center).Magnitude
                    if distance <= Config.Silent.fov then
                        table.insert(candidates, {
                            player = p,
                            character = c,
                            root = root,
                            part = part,
                            score = distance,
                        })
                    end
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.score == b.score then return a.player.UserId < b.player.UserId end
        return a.score < b.score
    end)
    for _, candidate in ipairs(candidates) do
        if Config.Weapons.wallPenetration or not Config.Silent.visibility
            or lineClear(origin, candidate.part.Position, candidate.character) then
            return candidate
        end
    end
    return nil
end

local function adsActive()
    return not Config.Silent.requireADS or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
        or UIS:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL2)
end

local function localShot(origin, direction, speed, behavior, replicatedSettings)
    local c = LocalPlayer.Character
    return replicatedSettings == nil and typeof(origin) == "Vector3" and typeof(direction) == "Vector3"
        and type(speed) == "number" and type(behavior) == "table"
        and typeof(behavior.SettingFolder) == "Instance" and behavior.SettingFolder:IsA("Tool")
        and c ~= nil and behavior.SettingFolder.Parent == c
end

local function intercept(origin, position, velocity, speed, acceleration)
    if speed ~= speed or speed <= 0 or speed == math.huge then return nil end
    local relative = position - origin
    if relative.Magnitude < 0.001 then return nil end
    local a = velocity:Dot(velocity) - speed * speed
    local b = 2 * relative:Dot(velocity)
    local c = relative:Dot(relative)
    local t
    if math.abs(a) < 0.000001 then
        if math.abs(b) < 0.000001 then return nil end
        t = -c / b
    else
        local discriminant = b * b - 4 * a * c
        if discriminant < 0 then return nil end
        local root = math.sqrt(discriminant)
        local t1, t2 = (-b - root) / (2 * a), (-b + root) / (2 * a)
        if t1 > 0 and t2 > 0 then
            t = math.min(t1, t2)
        elseif t1 > 0 then
            t = t1
        elseif t2 > 0 then
            t = t2
        end
    end
    if not t or t <= 0 or t > 5 then return nil end
    for _ = 1, 16 do
        local delta = relative + velocity * t - acceleration * (0.5 * t * t)
        local nextT = delta.Magnitude / speed
        if nextT ~= nextT or nextT <= 0 or nextT > 5 then return nil end
        if math.abs(nextT - t) < 0.00001 then
            t = nextT
            break
        end
        t = nextT
    end
    local delta = relative + velocity * t - acceleration * (0.5 * t * t)
    if delta.Magnitude < 0.001 or math.abs(delta.Magnitude / speed - t) > 0.002 then return nil end
    return delta.Unit, t
end

local function applyShotModifiers(behavior)
    if not Config.Weapons.wallPenetration then return false end
    local power = math.clamp(tonumber(Config.Weapons.wallPower) or 100, 1, 250)
    Config.Weapons.wallPower = power
    behavior.BulletPenetration = power
    S.wallShots = S.wallShots + 1
    return true
end

local function redirect(origin, direction, speed, behavior)
    if not Config.Silent.enabled or S.stopped or UIS:GetFocusedTextBox() or not adsActive() then
        return direction
    end
    if Config.Silent.hitChance < 100 and math.random() * 100 >= Config.Silent.hitChance then
        return direction
    end
    local candidate = selectTarget(origin)
    if not candidate then return direction end
    local velocity = Config.Silent.prediction and candidate.root.AssemblyLinearVelocity or Vector3.zero
    if velocity.Magnitude > 180 then velocity = Vector3.zero end
    local acceleration = Config.Silent.gravity and typeof(behavior.Acceleration) == "Vector3"
        and behavior.Acceleration or Vector3.zero
    local solved, flight = intercept(origin, candidate.part.Position, velocity, speed, acceleration)
    if not solved then return direction end
    if direction.Magnitude < 0.001 or solved:Dot(direction.Unit) < math.cos(math.rad(70)) then
        return direction
    end
    S.lastTarget = candidate.player.Name
    S.travelTime = flight
    return solved * direction.Magnitude, candidate
end

local function makeWrapper(nextFunction)
    return function(self, origin, direction, speed, behavior, tracer, weaponData, replicatedSettings, ...)
        S.seen = S.seen + 1
        if localShot(origin, direction, speed, behavior, replicatedSettings) then
            S.localShots = S.localShots + 1
            applyShotModifiers(behavior)
            local ok, changed, candidate = pcall(redirect, origin, direction, speed, behavior)
            if ok then
                if candidate then
                    direction = changed
                    S.redirected = S.redirected + 1
                end
            else
                S.errors = S.errors + 1
                S.lastError = tostring(changed)
                Config.Silent.enabled = false
            end
        end
        return nextFunction(self, origin, direction, speed, behavior, tracer, weaponData, replicatedSettings, ...)
    end
end

local function installHook()
    if S.stopped then return false, "stopped" end
    if hookHandler and currentWrapper and hookHandler.SimulateProjectile == currentWrapper then
        return true
    end
    local module = RS:FindFirstChild("GunSys")
    module = module and module:FindFirstChild("Mod")
    module = module and module:FindFirstChild("ProjectileHandler")
    if not (module and module:IsA("ModuleScript")) then
        return false, "GunSys.Mod.ProjectileHandler not found"
    end
    local ok, handler = pcall(require, module)
    if not ok then return false, tostring(handler) end
    if type(handler) ~= "table" or type(handler.SimulateProjectile) ~= "function" then
        return false, "SimulateProjectile missing"
    end
    if table.isfrozen and table.isfrozen(handler) then return false, "handler frozen" end
    hookHandler = handler
    originalProjectile = handler.SimulateProjectile
    currentWrapper = makeWrapper(originalProjectile)
    local ok2, err = pcall(function() handler.SimulateProjectile = currentWrapper end)
    if not ok2 then return false, tostring(err) end
    if S.stopped then
        if hookHandler.SimulateProjectile == currentWrapper then
            pcall(function() hookHandler.SimulateProjectile = originalProjectile end)
        end
        return false, "stopped"
    end
    return true
end

task.spawn(function()
    local lastError = ""
    for _ = 1, 40 do
        if S.stopped then return end
        local ok, err = installHook()
        if ok then
            if S.stopped then
                if hookHandler and currentWrapper and hookHandler.SimulateProjectile == currentWrapper then
                    pcall(function() hookHandler.SimulateProjectile = originalProjectile end)
                end
                return
            end
            S.hookReady = true
            S.hookStatus = "ready"
            return
        end
        lastError = tostring(err)
        S.hookStatus = "waiting: " .. lastError
        task.wait(0.5)
    end
    S.hookStatus = "failed: " .. lastError
    Config.Silent.enabled = false
end)

local function createOverlay(record)
    if record.drawings or not Drawing then return end
    local d = {}
    d.outline = newDrawing("Square", { Thickness = 3, Filled = false, Color = C.black })
    d.box = newDrawing("Square", { Thickness = 1, Filled = false })
    d.label = newDrawing("Text", { Size = 13, Center = true, Outline = true, Font = 2 })
    d.healthBack = newDrawing("Line", { Thickness = 4, Color = C.black })
    d.health = newDrawing("Line", { Thickness = 2 })
    d.tracer = newDrawing("Line", { Thickness = 1, Transparency = 0.65 })
    if not (d.outline and d.box and d.label and d.healthBack and d.health and d.tracer) then
        for _, x in pairs(d) do removeDrawing(x) end
        return
    end
    record.drawings = d
end

local function fastBounds(c, root, camera)
    local head = c:FindFirstChild("Head")
    local topPosition = head and head:IsA("BasePart")
        and head.Position + Vector3.new(0, head.Size.Y * 0.65 + 0.25, 0)
        or root.Position + Vector3.new(0, 3.2, 0)
    local top = camera:WorldToViewportPoint(topPosition)
    local bottom = camera:WorldToViewportPoint(root.Position - Vector3.new(0, 3.1, 0))
    if top.Z <= 0.1 or bottom.Z <= 0.1 then return nil end
    local height = math.clamp(math.abs(bottom.Y - top.Y), 12, camera.ViewportSize.Y * 1.5)
    local width = height * 0.52
    local centerX = (top.X + bottom.X) * 0.5
    local low = Vector2.new(centerX - width * 0.5, math.min(top.Y, bottom.Y))
    local high = Vector2.new(centerX + width * 0.5, math.min(top.Y, bottom.Y) + height)
    if high.X < 0 or high.Y < 0 or low.X > camera.ViewportSize.X or low.Y > camera.ViewportSize.Y then
        return nil
    end
    return low, high
end

local function cachedWeapon(record, c)
    if record.character ~= c then
        record.character, record.weapon, record.weaponRefresh = c, "", 0
    end
    if os.clock() >= record.weaponRefresh then
        record.weaponRefresh = os.clock() + 0.75
        local tool = c:FindFirstChildOfClass("Tool")
        record.weapon = tool and tool.Name or ""
    end
    return record.weapon
end

local function renderESP(camera)
    S.espRendered = 0
    local origin = camera.CFrame.Position
    local candidates = {}
    for p, record in pairs(records) do
        hideRecord(record)
        if Config.ESP.enabled then
            local c, hum, root, friendly = validPlayer(p, false)
            if c then
                local offset = root.Position - origin
                local distanceSquared = offset:Dot(offset)
                if distanceSquared <= Config.ESP.maxDistance * Config.ESP.maxDistance then
                    table.insert(candidates, {
                        player = p,
                        record = record,
                        character = c,
                        humanoid = hum,
                        root = root,
                        friendly = friendly,
                        distanceSquared = distanceSquared,
                    })
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.distanceSquared == b.distanceSquared then return a.player.UserId < b.player.UserId end
        return a.distanceSquared < b.distanceSquared
    end)
    for index = 1, #candidates do
        if S.espRendered >= math.clamp(Config.ESP.maxPlayers, 4, 32) then break end
        local item = candidates[index]
        local low, high = fastBounds(item.character, item.root, camera)
        if low then
            local record, hum = item.record, item.humanoid
            createOverlay(record)
            local d = record.drawings
            if d then
                local distance = math.sqrt(item.distanceSquared)
                local highlighted = Config.ESP.targetHighlight and item.player.Name == S.targetName
                local color = highlighted and Color3.fromRGB(255, 210, 80)
                    or item.friendly and Config.ESP.allyColor or Config.ESP.enemyColor
                local alpha = math.clamp(Config.ESP.opacity / 100
                    * (1 - 0.35 * distance / math.max(Config.ESP.maxDistance, 1)), 0.25, 1)
                local size, detailed = high - low, distance <= Config.ESP.detailDistance
                d.outline.Position, d.outline.Size, d.outline.Transparency = low, size, alpha * 0.8
                d.outline.Visible = Config.ESP.boxes
                d.box.Position, d.box.Size, d.box.Color, d.box.Transparency = low, size, color, alpha
                d.box.Thickness, d.box.Visible = highlighted and 2 or 1, Config.ESP.boxes
                local title = Config.ESP.names and item.player.DisplayName or ""
                local details = {}
                if Config.ESP.health and detailed then
                    table.insert(details, tostring(math.floor(hum.Health + 0.5)) .. " HP")
                end
                if Config.ESP.distance then
                    table.insert(details, string.format("%.0f st", distance))
                end
                if Config.ESP.showWeapon and detailed then
                    local weaponName = cachedWeapon(record, item.character)
                    if weaponName ~= "" then table.insert(details, weaponName) end
                end
                local detailText = table.concat(details, "  •  ")
                local label = title .. (title ~= "" and detailText ~= "" and "\n" or "") .. detailText
                d.label.Text = label
                d.label.Position = Vector2.new((low.X + high.X) / 2, low.Y - (title ~= "" and detailText ~= "" and 29 or 16))
                d.label.Color, d.label.Transparency, d.label.Visible = color, alpha, label ~= ""
                local fraction = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
                d.healthBack.From, d.healthBack.To = Vector2.new(low.X - 5, high.Y), Vector2.new(low.X - 5, low.Y)
                d.health.From, d.health.To = d.healthBack.From, Vector2.new(low.X - 5, high.Y - size.Y * fraction)
                d.health.Color, d.health.Transparency = Color3.fromRGB(255 * (1 - fraction), 220 * fraction, 70), alpha
                d.healthBack.Transparency = alpha * 0.65
                d.health.Visible, d.healthBack.Visible = Config.ESP.health and detailed, Config.ESP.health and detailed
                d.tracer.From, d.tracer.To = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y),
                    Vector2.new((low.X + high.X) / 2, high.Y)
                d.tracer.Color, d.tracer.Transparency, d.tracer.Visible = color, alpha * 0.65,
                    Config.ESP.tracers and detailed
                record.visible = true
                S.espRendered = S.espRendered + 1
            end
        end
    end
end

local function refillAmmo()
    if not (Config.Weapons.infiniteAmmo or Config.Weapons.rpgNoReload) then
        S.ammoStatus = S.ammoFault or "off"
        return
    end
    if not getsenv then
        S.ammoStatus = "getsenv unavailable"
        return
    end
    local character = LocalPlayer.Character
    local health = character and character:FindFirstChildOfClass("Humanoid")
    local saude = character and character:FindFirstChild("Saude")
    local client = saude and saude:FindFirstChild("ACS_Client")
    if not client or not health or health.Health <= 0 then
        ammoScript, ammoEnvironment = nil, nil
        S.ammoStatus = "waiting for character"
        return
    end
    if client ~= ammoScript then
        ammoEnvironment = getsenv(client)
        ammoScript = client
    end
    local e = ammoEnvironment
    if not e.Equipped or type(e.Settings) ~= "table" then
        S.ammoStatus = "equip a weapon"
        return
    end
    local weapon = character:FindFirstChildOfClass("Tool")
    if not weapon or not weapon:FindFirstChild("ACS_Modulo") then
        S.ammoStatus = "equip an ACS weapon"
        return
    end
    local settings = e.Settings
    local capacity, reserve = settings.Ammo, settings.StoredAmmo
    if type(capacity) ~= "number" or capacity ~= capacity or capacity < 1 or capacity > 10000
        or type(reserve) ~= "number" or reserve ~= reserve or reserve < 0 or reserve > 100000 then
        S.ammoStatus = "unsupported capacity"
        return
    end
    assert(type(e.CheckGunFull) == "function" and type(e.InsertShell) == "function", "ammo accessors missing")
    local magazineValues, reserveValues = debug.getupvalues(e.CheckGunFull), debug.getupvalues(e.InsertShell)
    assert(#magazineValues == 1 and #reserveValues == 1
        and type(magazineValues[1]) == "number" and type(reserveValues[1]) == "number", "ammo layout changed")
    local launcher = settings.ExplosionType == "RPG"
        or string.find(string.upper(weapon.Name), "RPG", 1, true) ~= nil
    if not Config.Weapons.infiniteAmmo and not launcher then
        S.ammoStatus = "no-reload waiting for RPG"
        return
    end
    local noReload = launcher and Config.Weapons.rpgNoReload
    local shootValues, spawnValues
    if noReload then
        assert(settings.Mode == "Semi" or settings.Mode == "Auto" or settings.Mode == "Burst",
            "unsupported RPG firing mode")
        assert(type(e.Shootable) == "function" and type(e.SpawnShot) == "function", "RPG accessors missing")
        shootValues, spawnValues = debug.getupvalues(e.Shootable), debug.getupvalues(e.SpawnShot)
        assert(#shootValues == 3 and type(shootValues[1]) == "boolean" and type(shootValues[2]) == "boolean"
            and shootValues[3] == magazineValues[1] and #spawnValues == 5
            and type(spawnValues[5]) == "boolean", "RPG chamber layout changed")
    end
    local changed = false
    local desiredReserve = math.max(reserve, capacity)
    if reserveValues[1] < desiredReserve then
        debug.setupvalue(e.InsertShell, 1, desiredReserve)
        changed = true
    end
    if (not launcher or noReload) and not e.Reloading and not e.AnimDebounce then
        if magazineValues[1] < capacity then
            debug.setupvalue(e.CheckGunFull, 1, capacity)
            changed = true
        end
        if noReload then
            if not shootValues[2] then
                debug.setupvalue(e.Shootable, 2, true)
                changed = true
            end
            if spawnValues[5] then
                debug.setupvalue(e.SpawnShot, 5, false)
                changed = true
            end
        end
    end
    if changed then S.ammoRefills = S.ammoRefills + 1 end
    if noReload and (e.Reloading or e.AnimDebounce) then
        S.ammoStatus = weapon.Name .. " | waiting"
        return
    end
    S.ammoStatus = weapon.Name .. (noReload and " | no reload" or launcher and " | reserve" or " | ammo")
end

local function closeDropdown()
    if dropdownOverlay then
        pcall(function() dropdownOverlay:Destroy() end)
        dropdownOverlay = nil
    end
    if dropdownBlocker then
        pcall(function() dropdownBlocker:Destroy() end)
        dropdownBlocker = nil
    end
end

local function makeSection(parent, text)
    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, sx(30)),
        BackgroundTransparency = 1,
        Parent = parent,
    })
    create("TextLabel", {
        Parent = row,
        Size = UDim2.new(1, 0, 0, sx(20)),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = fs(12),
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = text,
    })
    create("Frame", {
        Parent = row,
        Size = UDim2.fromOffset(sx(26), math.max(2, sx(2))),
        Position = UDim2.new(0, 0, 0, sx(23)),
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
    })
    return row
end

local function makeToggle(parent, label, get, set)
    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, sx(30)),
        BackgroundTransparency = 1,
        Parent = parent,
    })
    create("TextLabel", {
        Parent = row,
        Size = UDim2.new(1, -sx(40), 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(13),
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })
    local box = create("TextButton", {
        Parent = row,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(sx(18), sx(18)),
        BackgroundColor3 = C.frame,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    })
    addCorner(box, 4)
    local stroke = addStroke(box, C.frame, 1)
    local m1 = create("Frame", {
        Parent = box,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.36, 0, 0.56, 0),
        Size = UDim2.fromOffset(sx(7), math.max(2, sx(2))),
        BackgroundColor3 = C.text,
        BorderSizePixel = 0,
        Rotation = 45,
        Visible = false,
    })
    local m2 = create("Frame", {
        Parent = box,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.60, 0, 0.42, 0),
        Size = UDim2.fromOffset(sx(11), math.max(2, sx(2))),
        BackgroundColor3 = C.text,
        BorderSizePixel = 0,
        Rotation = -45,
        Visible = false,
    })
    local function refresh()
        local on = get() and true or false
        box.BackgroundColor3 = on and C.accent or C.frame
        stroke.Color = on and C.accent or C.frame
        m1.Visible = on
        m2.Visible = on
    end
    box.InputBegan:Connect(function(input)
        if isTap(input) then
            set(not get())
            refresh()
        end
    end)
    refresh()
    table.insert(toggleRefreshers, refresh)
    return row
end

local function makeSlider(parent, label, min, max, get, set, decimals)
    decimals = decimals or 0
    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, sx(40)),
        BackgroundTransparency = 1,
        Parent = parent,
    })
    create("TextLabel", {
        Parent = row,
        Size = UDim2.new(1, -sx(70), 0, sx(18)),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(13),
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })
    local val = create("TextLabel", {
        Parent = row,
        Size = UDim2.fromOffset(sx(70), sx(18)),
        Position = UDim2.new(1, -sx(70), 0, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(12),
        TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "",
    })
    local trackBtn = create("TextButton", {
        Parent = row,
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        Size = UDim2.new(1, 0, 0, sx(20)),
        Position = UDim2.new(0, 0, 0, sx(19)),
    })
    local th = math.max(3, sx(4))
    local track = create("Frame", {
        Parent = trackBtn,
        BackgroundColor3 = C.frame,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, th),
        Position = UDim2.new(0, 0, 0.5, -math.floor(th * 0.5)),
    })
    addCorner(track, 2)
    local fill = create("Frame", {
        Parent = track,
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
        Size = UDim2.new(0, 0, 1, 0),
    })
    addCorner(fill, 2)
    local knob = create("Frame", {
        Parent = trackBtn,
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(sx(12), sx(12)),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
    })
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = knob
    local function refresh()
        local v = get()
        local a = 0
        if max > min then a = math.clamp((v - min) / (max - min), 0, 1) end
        fill.Size = UDim2.new(a, 0, 1, 0)
        knob.Position = UDim2.new(a, 0, 0.5, 0)
        val.Text = string.format("%." .. decimals .. "f", v)
    end
    local function updateFromX(x)
        local ap = trackBtn.AbsolutePosition
        local as = trackBtn.AbsoluteSize
        if not ap or not as then return end
        local rel = math.clamp((x - ap.X) / math.max(as.X, 1), 0, 1)
        local raw = min + (max - min) * rel
        local v
        if decimals <= 0 then
            v = math.floor(raw + 0.5)
        else
            local m = 10 ^ decimals
            v = math.floor(raw * m + 0.5) / m
        end
        set(v)
        refresh()
    end
    trackBtn.InputBegan:Connect(function(input)
        if isTap(input) then
            activeSlider = updateFromX
            updateFromX(input.Position.X)
        end
    end)
    refresh()
    return row
end

local function makeInfo(parent, text, color)
    return create("TextLabel", {
        Parent = parent,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(11),
        TextColor3 = color or C.faint,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        Text = text,
    })
end

local function makeDropdown(parent, label, options, get, set)
    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, sx(30)),
        BackgroundTransparency = 1,
        Parent = parent,
    })
    create("TextLabel", {
        Parent = row,
        Size = UDim2.new(1, -sx(140), 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(13),
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })
    local btn = create("TextButton", {
        Parent = row,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(sx(130), sx(24)),
        BackgroundColor3 = C.frame,
        BorderSizePixel = 0,
        Text = tostring(get()),
        TextColor3 = C.text,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(12),
        AutoButtonColor = false,
    })
    addCorner(btn, 6)
    addStroke(btn, C.frame, 1)
    btn.InputBegan:Connect(function(input)
        if not isTap(input) then return end
        closeDropdown()
        local ap = btn.AbsolutePosition
        local as = btn.AbsoluteSize
        if not ap or not as then return end
        local blocker = create("TextButton", {
            Parent = menuGui,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 40,
        })
        local list = create("Frame", {
            Parent = menuGui,
            BackgroundColor3 = C.header,
            BorderSizePixel = 0,
            ZIndex = 41,
        })
        addCorner(list, 8)
        addStroke(list, C.frame, 1)
        local itemH = sx(30)
        local pad = sx(4)
        local h = #options * itemH + pad * 2
        local cam = workspace.CurrentCamera
        local vpH = cam and cam.ViewportSize.Y or 720
        local y = ap.Y + as.Y + sx(4)
        if y + h > vpH then y = ap.Y - h - sx(4) end
        list.Position = UDim2.fromOffset(ap.X, y)
        list.Size = UDim2.fromOffset(as.X, h)
        create("UIListLayout", {
            Parent = list,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 0),
        })
        create("UIPadding", {
            Parent = list,
            PaddingTop = UDim.new(0, pad),
            PaddingBottom = UDim.new(0, pad),
        })
        for i, opt in ipairs(options) do
            local ob = create("TextButton", {
                Parent = list,
                Size = UDim2.new(1, 0, 0, itemH),
                BackgroundColor3 = C.header,
                BorderSizePixel = 0,
                Text = tostring(opt),
                TextColor3 = (tostring(opt) == tostring(get())) and C.accent or C.text,
                Font = Enum.Font.GothamMedium,
                TextSize = fs(12),
                AutoButtonColor = false,
                LayoutOrder = i,
            })
            ob.InputBegan:Connect(function(inp)
                if isTap(inp) then
                    set(opt)
                    btn.Text = tostring(opt)
                    closeDropdown()
                end
            end)
        end
        blocker.InputBegan:Connect(function(inp)
            if isTap(inp) then closeDropdown() end
        end)
        dropdownOverlay, dropdownBlocker = list, blocker
    end)
    return row
end

local function makeButton(parent, label, callback, accent, danger)
    local btn = create("TextButton", {
        Parent = parent,
        Size = UDim2.new(1, 0, 0, sx(34)),
        BackgroundColor3 = accent and C.accent or C.frame,
        BorderSizePixel = 0,
        Text = label,
        TextColor3 = danger and C.danger or C.text,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(13),
        AutoButtonColor = false,
    })
    addCorner(btn, 6)
    btn.InputBegan:Connect(function(input)
        if isTap(input) then callback() end
    end)
    return btn
end

local function makeStat(parent, key, label)
    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, sx(26)),
        BackgroundTransparency = 1,
        Parent = parent,
    })
    create("TextLabel", {
        Parent = row,
        Size = UDim2.new(1, -sx(110), 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(12),
        TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })
    local val = create("TextLabel", {
        Parent = row,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(sx(110), sx(18)),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = fs(12),
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "-",
    })
    statusLabels[key] = val
    return row
end

local function makeColumn(parent, x, y, w, h, title)
    local panel = create("Frame", {
        Parent = parent,
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(w, h),
        BackgroundColor3 = C.child,
        BorderSizePixel = 0,
    })
    addCorner(panel, 10)
    create("TextLabel", {
        Parent = panel,
        Position = UDim2.fromOffset(sx(12), sx(10)),
        Size = UDim2.new(1, -sx(24), 0, sx(18)),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = fs(13),
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    })
    create("Frame", {
        Parent = panel,
        Position = UDim2.fromOffset(sx(12), sx(31)),
        Size = UDim2.fromOffset(sx(24), math.max(2, sx(2))),
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
    })
    local sf = create("ScrollingFrame", {
        Parent = panel,
        Position = UDim2.fromOffset(0, sx(40)),
        Size = UDim2.new(1, 0, 1, -sx(40)),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = math.max(2, sx(3)),
        ScrollBarImageColor3 = C.frame,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollingEnabled = true,
    })
    create("UIListLayout", {
        Parent = sf,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, sx(4)),
    })
    create("UIPadding", {
        Parent = sf,
        PaddingLeft = UDim.new(0, sx(12)),
        PaddingRight = UDim.new(0, sx(12)),
        PaddingTop = UDim.new(0, sx(6)),
        PaddingBottom = UDim.new(0, sx(12)),
    })
    return sf
end

local function makeTabButton(parent, name, index, onSelect)
    local btn = create("TextButton", {
        Parent = parent,
        Size = UDim2.new(1, 0, 0, sx(40)),
        BackgroundColor3 = C.child,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    })
    addCorner(btn, 8)
    local bar = create("Frame", {
        Parent = btn,
        Size = UDim2.fromOffset(math.max(3, sx(3)), sx(18)),
        Position = UDim2.new(0, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
        Visible = false,
    })
    addCorner(bar, 2)
    local lbl = create("TextLabel", {
        Parent = btn,
        Size = UDim2.new(1, -sx(20), 1, 0),
        Position = UDim2.fromOffset(sx(16), 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(13),
        TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = name,
    })
    btn.InputBegan:Connect(function(input)
        if isTap(input) then onSelect(index) end
    end)
    return { btn = btn, bar = bar, lbl = lbl }
end

local function updateStatus()
    local up = math.floor(os.clock() - S.startClock)
    local function put(key, text, color)
        local l = statusLabels[key]
        if l then
            l.Text = text
            if color then l.TextColor3 = color end
        end
    end
    if hookHandler and currentWrapper and hookHandler.SimulateProjectile ~= currentWrapper then
        S.hookReady = false
        S.hookStatus = "replaced"
        Config.Silent.enabled = false
    end
    for _, refresh in ipairs(toggleRefreshers) do pcall(refresh) end
    if watermarkSub then
        watermarkSub.Text = string.format("esp %s   silent %s   %d fps",
            Config.ESP.enabled and "on" or "off",
            Config.Silent.enabled and "on" or "off",
            math.floor(S.fps + 0.5))
    end
    put("hook", S.hookStatus, S.hookReady and C.good or C.danger)
    put("target", S.targetName ~= "none" and S.targetName or "none",
        S.targetName ~= "none" and C.good or C.dim)
    put("shots", tostring(S.localShots))
    put("redirected", tostring(S.redirected))
    put("wall", tostring(S.wallShots))
    put("errors", tostring(S.errors), S.errors > 0 and C.danger or C.dim)
    put("esp", string.format("%d/%d", S.espRendered, Config.ESP.maxPlayers))
    put("ammo", S.ammoStatus, (Config.Weapons.infiniteAmmo or Config.Weapons.rpgNoReload) and C.good or C.dim)
    put("fps", string.format("%d fps", math.floor(S.fps + 0.5)))
    put("frame", string.format("%.2f ms", S.frameMs))
    put("uptime", string.format("%02d:%02d", math.floor(up / 60), up % 60))
    put("drawing", S.drawing and "yes" or "no", S.drawing and C.good or C.danger)
end

function toggleMenu(force)
    if force == nil then
        menuVisible = not menuVisible
    else
        menuVisible = force and true or false
    end
    if menuFrame then menuFrame.Visible = menuVisible end
    if not menuVisible then closeDropdown() end
end

buildFallback = function(err)
    for _, c in ipairs(uiConns) do pcall(function() c:Disconnect() end) end
    uiConns = {}
    statusLabels = {}
    toggleRefreshers = {}
    activeSlider = nil
    if menuGui then pcall(function() menuGui:Destroy() end) end
    if hudGui then pcall(function() hudGui:Destroy() end) end
    menuGui, hudGui = nil, nil
    menuFrame, watermark, watermarkSub = nil, nil, nil
    if fallbackGui then pcall(function() fallbackGui:Destroy() end) end
    local g = makeGui("94_Aero_Fallback", 999999, true)
    fallbackGui = g
    local f = create("Frame", {
        Parent = g,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.fromOffset(480, 168),
        BackgroundColor3 = C.window,
        BorderSizePixel = 0,
    })
    addCorner(f, 10)
    addStroke(f, C.danger, 1)
    create("TextLabel", {
        Parent = f,
        Position = UDim2.fromOffset(16, 12),
        Size = UDim2.new(1, -32, 0, 24),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = 16,
        TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "aero | '94",
    })
    create("TextLabel", {
        Parent = f,
        Position = UDim2.fromOffset(16, 40),
        Size = UDim2.new(1, -32, 0, 64),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = C.dim,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Text = "Menu error: " .. tostring(err),
    })
    local retry = makeButton(f, "Retry UI", function()
        if fallbackGui then
            pcall(function() fallbackGui:Destroy() end)
            fallbackGui = nil
        end
        task.defer(buildUI)
    end, true)
    retry.Position = UDim2.fromOffset(16, 116)
    retry.Size = UDim2.fromOffset(140, 32)
    local close = makeButton(f, "Close", function()
        if fallbackGui then fallbackGui.Enabled = false end
    end, false)
    close.Position = UDim2.fromOffset(168, 116)
    close.Size = UDim2.fromOffset(100, 32)
end

buildUIInternal = function()
    closeDropdown()
    for _, c in ipairs(uiConns) do pcall(function() c:Disconnect() end) end
    uiConns = {}
    statusLabels = {}
    toggleRefreshers = {}
    activeSlider = nil
    if fallbackGui then
        pcall(function() fallbackGui:Destroy() end)
        fallbackGui = nil
    end
    if menuGui then pcall(function() menuGui:Destroy() end) end
    if hudGui then pcall(function() hudGui:Destroy() end) end

    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    uiS = math.clamp(math.min(vp.X / 880, vp.Y / 700), 0.5, 1.8)
    local W, H = sx(850), sx(650)
    local px, py
    if menuPos then
        px, py = menuPos.x, menuPos.y
    else
        px = math.max(math.floor((vp.X - W) * 0.5), 0)
        py = math.max(math.floor((vp.Y - H) * 0.5), 0)
    end
    px = math.clamp(px, -W + sx(80), math.max(vp.X - sx(80), 0))
    py = math.clamp(py, 0, math.max(vp.Y - sx(60), 0))

    menuGui = makeGui("94_Aero_Menu", 999999, true)
    hudGui = makeGui("94_Aero_HUD", 999998, false)

    local menu = create("Frame", {
        Parent = menuGui,
        Position = UDim2.fromOffset(px, py),
        Size = UDim2.fromOffset(W, H),
        BackgroundColor3 = C.window,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    })
    addCorner(menu, 10)
    addStroke(menu, C.frame, 1)
    menu.Visible = menuVisible
    menuFrame = menu

    local header = create("Frame", {
        Parent = menu,
        Size = UDim2.new(1, 0, 0, sx(57)),
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
    })
    addCorner(header, 10)
    create("Frame", {
        Parent = header,
        Size = UDim2.new(1, 0, 0, sx(10)),
        Position = UDim2.new(0, 0, 1, -sx(10)),
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
    })

    local titleBox = create("Frame", {
        Parent = header,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.new(0, 0, 0, sx(30)),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
    })
    create("UIListLayout", {
        Parent = titleBox,
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, sx(10)),
        VerticalAlignment = Enum.VerticalAlignment.Center,
    })
    local diamond = create("Frame", {
        Parent = titleBox,
        Size = UDim2.fromOffset(sx(14), sx(14)),
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
        Rotation = 45,
        LayoutOrder = 1,
    })
    addCorner(diamond, 2)
    create("TextLabel", {
        Parent = titleBox,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = fs(24),
        TextColor3 = C.accent,
        Text = "aero",
        LayoutOrder = 2,
    })
    create("TextLabel", {
        Parent = titleBox,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(11),
        TextColor3 = C.faint,
        Text = "'94 remastered",
        LayoutOrder = 3,
    })

    local closeBtn = create("TextButton", {
        Parent = header,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -sx(54), 0.5, 0),
        Size = UDim2.fromOffset(sx(66), sx(30)),
        BackgroundColor3 = C.frame,
        BorderSizePixel = 0,
        Text = "CLOSE",
        TextColor3 = C.dim,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(11),
        AutoButtonColor = false,
        ZIndex = 6,
    })
    addCorner(closeBtn, 6)
    closeBtn.InputBegan:Connect(function(input)
        if isTap(input) then toggleMenu(false) end
    end)

    local exit = create("TextButton", {
        Parent = header,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -sx(10), 0.5, 0),
        Size = UDim2.fromOffset(sx(36), sx(36)),
        BackgroundColor3 = C.header,
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 5,
    })
    create("Frame", {
        Parent = exit,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.fromOffset(sx(15), math.max(2, sx(2))),
        BackgroundColor3 = C.dim,
        BorderSizePixel = 0,
        Rotation = 45,
    })
    create("Frame", {
        Parent = exit,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.fromOffset(sx(15), math.max(2, sx(2))),
        BackgroundColor3 = C.dim,
        BorderSizePixel = 0,
        Rotation = -45,
    })
    exit.InputBegan:Connect(function(input)
        if isTap(input) then toggleMenu(false) end
    end)

    local dragging, dragStart, startPos = false, nil, nil
    track(header.InputBegan:Connect(function(input)
        if isTap(input) then
            dragging = true
            dragStart = input.Position
            startPos = menu.Position
        end
    end))
    track(UIS.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart
            local cv = workspace.CurrentCamera
            local vpx = cv and cv.ViewportSize.X or 1280
            local vpy = cv and cv.ViewportSize.Y or 720
            local nx = math.clamp(startPos.X.Offset + d.X, -W + sx(80), vpx - sx(80))
            local ny = math.clamp(startPos.Y.Offset + d.Y, 0, vpy - sx(60))
            menu.Position = UDim2.new(startPos.X.Scale, nx, startPos.Y.Scale, ny)
            menuPos = { x = nx, y = ny }
        end
    end))
    track(UIS.InputEnded:Connect(function(input)
        if isTap(input) then dragging = false end
    end))

    local sidebar = create("Frame", {
        Parent = menu,
        Position = UDim2.fromOffset(sx(10), sx(67)),
        Size = UDim2.fromOffset(sx(160), H - sx(77)),
        BackgroundColor3 = C.child,
        BorderSizePixel = 0,
    })
    addCorner(sidebar, 10)
    create("UIListLayout", {
        Parent = sidebar,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, sx(4)),
    })
    create("UIPadding", {
        Parent = sidebar,
        PaddingTop = UDim.new(0, sx(10)),
        PaddingLeft = UDim.new(0, sx(10)),
        PaddingRight = UDim.new(0, sx(10)),
    })

    local content = create("Frame", {
        Parent = menu,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
    })

    local TAB_NAMES = { "Visuals", "Silent", "Weapons", "Config", "Status" }
    local tabs, pages = {}, {}
    for i, name in ipairs(TAB_NAMES) do
        local page = create("Frame", {
            Parent = content,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Visible = (i == 1),
        })
        pages[i] = page
        tabs[i] = makeTabButton(sidebar, name, i, function(idx)
            closeDropdown()
            for j, p in ipairs(pages) do p.Visible = (j == idx) end
            for j, t in ipairs(tabs) do
                local sel = (j == idx)
                t.bar.Visible = sel
                t.lbl.TextColor3 = sel and C.text or C.dim
                t.btn.BackgroundColor3 = sel and C.frame or C.child
            end
        end)
    end
    tabs[1].bar.Visible = true
    tabs[1].lbl.TextColor3 = C.text
    tabs[1].btn.BackgroundColor3 = C.frame

    local cx1 = sx(180)
    local cy = sx(67)
    local cw = sx(325)
    local ch = H - sx(77)
    local cx2 = cx1 + cw + sx(10)

    local v1 = makeColumn(pages[1], cx1, cy, cw, ch, "ESP")
    makeToggle(v1, "Master ESP", function() return Config.ESP.enabled end,
        function(v) Config.ESP.enabled = v end)
    makeToggle(v1, "Boxes", function() return Config.ESP.boxes end,
        function(v) Config.ESP.boxes = v end)
    makeToggle(v1, "Names", function() return Config.ESP.names end,
        function(v) Config.ESP.names = v end)
    makeToggle(v1, "Health Bars", function() return Config.ESP.health end,
        function(v) Config.ESP.health = v end)
    makeToggle(v1, "Distance", function() return Config.ESP.distance end,
        function(v) Config.ESP.distance = v end)
    makeToggle(v1, "Tracers", function() return Config.ESP.tracers end,
        function(v) Config.ESP.tracers = v end)
    makeToggle(v1, "Show Teammates", function() return Config.ESP.showAllies end,
        function(v) Config.ESP.showAllies = v end)
    makeToggle(v1, "Highlight Target", function() return Config.ESP.targetHighlight end,
        function(v) Config.ESP.targetHighlight = v end)
    makeToggle(v1, "Weapon Name", function() return Config.ESP.showWeapon end,
        function(v) Config.ESP.showWeapon = v end)

    local v2 = makeColumn(pages[1], cx2, cy, cw, ch, "Display")
    makeSlider(v2, "Max Distance", 100, 6000, function() return Config.ESP.maxDistance end,
        function(v) Config.ESP.maxDistance = v end, 0)
    makeSlider(v2, "Max Players", 4, 32, function() return Config.ESP.maxPlayers end,
        function(v) Config.ESP.maxPlayers = v end, 0)
    makeSlider(v2, "Refresh Rate", 10, 60, function() return Config.ESP.refresh end,
        function(v) Config.ESP.refresh = v end, 0)
    makeSlider(v2, "Opacity", 25, 100, function() return Config.ESP.opacity end,
        function(v) Config.ESP.opacity = v end, 0)
    makeSlider(v2, "Detail Distance", 100, 3000, function() return Config.ESP.detailDistance end,
        function(v) Config.ESP.detailDistance = v end, 0)
    makeInfo(v2, "Enemy red, teammate blue. ESP uses the Drawing API and updates independently of the menu.", C.faint)

    local s1 = makeColumn(pages[2], cx1, cy, cw, ch, "Aim")
    makeToggle(s1, "Silent Aim", function() return Config.Silent.enabled end,
        function(v) Config.Silent.enabled = v end)
    makeDropdown(s1, "Hit Part", { "Head", "Torso", "HumanoidRootPart" },
        function() return Config.Silent.targetPart end,
        function(v) Config.Silent.targetPart = normalizePart(v) end)
    makeSlider(s1, "FOV Radius", 25, 600, function() return Config.Silent.fov end,
        function(v) Config.Silent.fov = v end, 0)
    makeSlider(s1, "Max Distance", 100, 4000, function() return Config.Silent.maxDistance end,
        function(v) Config.Silent.maxDistance = v end, 0)
    makeSlider(s1, "Hit Chance", 0, 100, function() return Config.Silent.hitChance end,
        function(v) Config.Silent.hitChance = v end, 0)
    makeToggle(s1, "Show FOV", function() return Config.Silent.showFov end,
        function(v) Config.Silent.showFov = v end)
    makeToggle(s1, "Require Right Click / L2", function() return Config.Silent.requireADS end,
        function(v) Config.Silent.requireADS = v end)

    local s2 = makeColumn(pages[2], cx2, cy, cw, ch, "Checks")
    makeToggle(s2, "Team Check", function() return Config.Silent.teamCheck end,
        function(v) Config.Silent.teamCheck = v end)
    makeToggle(s2, "Visibility Check", function() return Config.Silent.visibility end,
        function(v) Config.Silent.visibility = v end)
    makeToggle(s2, "Movement Prediction", function() return Config.Silent.prediction end,
        function(v) Config.Silent.prediction = v end)
    makeToggle(s2, "Bullet Drop Compensation", function() return Config.Silent.gravity end,
        function(v) Config.Silent.gravity = v end)
    makeInfo(s2, "The ACS projectile hook redirects only local shots. If the hook is replaced, silent aim turns off automatically.", C.faint)

    local w1 = makeColumn(pages[3], cx1, cy, cw, ch, "Ammo")
    makeToggle(w1, "Infinite Ammo", function() return Config.Weapons.infiniteAmmo end,
        function(v) S.ammoFault = nil; Config.Weapons.infiniteAmmo = v end)
    makeToggle(w1, "RPG No Reload", function() return Config.Weapons.rpgNoReload end,
        function(v) S.ammoFault = nil; Config.Weapons.rpgNoReload = v end)
    makeInfo(w1, "Refills ACS magazine and reserve values. RPG no reload restores the chamber between shots.", C.faint)

    local w2 = makeColumn(pages[3], cx2, cy, cw, ch, "Ballistics")
    makeToggle(w2, "Shoot Through Walls", function() return Config.Weapons.wallPenetration end,
        function(v) Config.Weapons.wallPenetration = v end)
    makeSlider(w2, "Wall Power", 1, 250, function() return Config.Weapons.wallPower end,
        function(v) Config.Weapons.wallPower = v end, 0)
    makeInfo(w2, "Wall power is written into the ACS projectile behavior for local shots only.", C.faint)

    local c1 = makeColumn(pages[4], cx1, cy, cw, ch, "Configuration")
    makeButton(c1, "Save Config", function() saveConfig() end, false)
    makeButton(c1, "Load Config", function()
        loadConfig()
        task.defer(buildUI)
    end, false)
    makeButton(c1, "Reset To Defaults", function()
        Config = deepCopy(Defaults)
        task.defer(buildUI)
    end, false)

    local c2 = makeColumn(pages[4], cx2, cy, cw, ch, "Session")
    makeButton(c2, "Close Menu", function() toggleMenu(false) end, false)
    makeButton(c2, "Unload", function() unload() end, false, true)
    makeInfo(c2, "Reopen with the centered watermark. RightShift also toggles the menu.", C.faint)

    local st1 = makeColumn(pages[5], cx1, cy, cw, ch, "Runtime")
    makeStat(st1, "hook", "ACS Hook")
    makeStat(st1, "target", "Target")
    makeStat(st1, "shots", "Local Shots")
    makeStat(st1, "redirected", "Redirected")
    makeStat(st1, "wall", "Wall Shots")
    makeStat(st1, "errors", "Errors")

    local st2 = makeColumn(pages[5], cx2, cy, cw, ch, "Performance")
    makeStat(st2, "esp", "ESP Drawn")
    makeStat(st2, "ammo", "Ammo")
    makeStat(st2, "fps", "FPS")
    makeStat(st2, "frame", "Frame Work")
    makeStat(st2, "uptime", "Uptime")
    makeStat(st2, "drawing", "Drawing API")

    watermark = create("TextButton", {
        Parent = hudGui,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, sx(8)),
        Size = UDim2.fromOffset(sx(230), sx(42)),
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    })
    addCorner(watermark, 8)
    addStroke(watermark, C.frame, 1)
    local wmDiamond = create("Frame", {
        Parent = watermark,
        Position = UDim2.fromOffset(sx(12), sx(14)),
        Size = UDim2.fromOffset(sx(10), sx(10)),
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
        Rotation = 45,
    })
    addCorner(wmDiamond, 2)
    create("TextLabel", {
        Parent = watermark,
        Position = UDim2.fromOffset(sx(28), sx(5)),
        Size = UDim2.fromOffset(sx(190), sx(16)),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = fs(14),
        TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "aero | '94",
    })
    watermarkSub = create("TextLabel", {
        Parent = watermark,
        Position = UDim2.fromOffset(sx(28), sx(21)),
        Size = UDim2.fromOffset(sx(192), sx(14)),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = fs(10),
        TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "esp off   silent off",
    })
    watermark.InputBegan:Connect(function(input)
        if isTap(input) then toggleMenu() end
    end)

    updateStatus()
    if not menuGui or not menuGui.Parent or not menuFrame then
        error("menu GUI could not be parented")
    end
end

buildUI = function()
    local ok, err = pcall(buildUIInternal)
    if not ok then
        warn("[94_Aero] buildUI error: " .. tostring(err))
        local ok2, err2 = pcall(buildFallback, err)
        if not ok2 then
            warn("[94_Aero] fallback error: " .. tostring(err2))
        end
    end
end

function unload()
    if S.stopped then return end
    S.stopped = true
    if hookHandler and currentWrapper and hookHandler.SimulateProjectile == currentWrapper then
        pcall(function() hookHandler.SimulateProjectile = originalProjectile end)
    end
    if viewportConn then pcall(function() viewportConn:Disconnect() end) end
    viewportConn = nil
    for _, c in ipairs(coreConns) do pcall(function() c:Disconnect() end) end
    for _, c in ipairs(uiConns) do pcall(function() c:Disconnect() end) end
    coreConns = {}
    uiConns = {}
    closeDropdown()
    for _, record in pairs(records) do
        if record.drawings then
            for _, d in pairs(record.drawings) do removeDrawing(d) end
        end
    end
    clearTable(records)
    clearDrawings()
    if menuGui then pcall(function() menuGui:Destroy() end) end
    if hudGui then pcall(function() hudGui:Destroy() end) end
    if fallbackGui then pcall(function() fallbackGui:Destroy() end) end
    menuGui, hudGui, fallbackGui = nil, nil, nil
    menuFrame, watermark, watermarkSub = nil, nil, nil
    fovCircle, targetDot = nil, nil
    env.Aero94 = nil
end

fovCircle = newDrawing("Circle", {
    Radius = Config.Silent.fov,
    Thickness = 1,
    Filled = false,
    Color = C.accent,
    Transparency = 0.55,
})
targetDot = newDrawing("Circle", {
    Radius = 4,
    Thickness = 1,
    Filled = true,
    Color = Color3.fromRGB(255, 210, 80),
})

for _, p in ipairs(Players:GetPlayers()) do addPlayer(p) end
trackCore(Players.PlayerAdded:Connect(addPlayer))
trackCore(Players.PlayerRemoving:Connect(removeRecord))

trackCore(UIS.InputBegan:Connect(function(input, processed)
    if processed or UIS:GetFocusedTextBox() then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        toggleMenu()
    elseif input.KeyCode == Enum.KeyCode.P then
        Config.ESP.enabled = not Config.ESP.enabled
    elseif input.KeyCode == Enum.KeyCode.V then
        Config.Silent.enabled = not Config.Silent.enabled
    end
end))

trackCore(UIS.InputChanged:Connect(function(input)
    if activeSlider and (input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch) then
        activeSlider(input.Position.X)
    end
end))
trackCore(UIS.InputEnded:Connect(function(input)
    if isTap(input) then activeSlider = nil end
end))

local espAccum, aimAccum, statusAccum = 0, 0, 0
local fpsAccum, fpsFrames = 0, 0
trackCore(RunService.RenderStepped:Connect(function(dt)
    if S.stopped then return end
    local start = os.clock()
    local camera = workspace.CurrentCamera
    if camera then
        espAccum = espAccum + dt
        local interval = 1 / math.clamp(Config.ESP.refresh, 10, 60)
        if espAccum >= interval then
            espAccum = espAccum % interval
            renderESP(camera)
        end
        aimAccum = aimAccum + dt
        if aimAccum >= 0.05 then
            aimAccum = aimAccum % 0.05
            local candidate = Config.Silent.enabled and adsActive() and not UIS:GetFocusedTextBox()
                and selectTarget(camera.CFrame.Position) or nil
            S.targetName = candidate and candidate.player.Name or "none"
            if fovCircle then
                fovCircle.Position = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
                fovCircle.Radius = Config.Silent.fov
                fovCircle.Visible = Config.Silent.enabled and Config.Silent.showFov
            end
            if targetDot then
                if candidate then
                    local q, visible = camera:WorldToViewportPoint(candidate.part.Position)
                    targetDot.Position = Vector2.new(q.X, q.Y)
                    targetDot.Visible = visible and Config.Silent.enabled and Config.Silent.showFov
                else
                    targetDot.Visible = false
                end
            end
        end
        statusAccum = statusAccum + dt
        if statusAccum >= 0.5 then
            statusAccum = statusAccum % 0.5
            updateStatus()
        end
    else
        for _, record in pairs(records) do hideRecord(record) end
        if fovCircle then fovCircle.Visible = false end
        if targetDot then targetDot.Visible = false end
    end
    fpsAccum = fpsAccum + dt
    fpsFrames = fpsFrames + 1
    if fpsAccum >= 0.5 then
        S.fps = fpsFrames / fpsAccum
        fpsAccum, fpsFrames = 0, 0
    end
    S.frameMs = S.frameMs + ((os.clock() - start) * 1000 - S.frameMs) * 0.1
end))

local ammoAccum = 0
trackCore(RunService.Heartbeat:Connect(function(dt)
    if S.stopped then return end
    if not (Config.Weapons.infiniteAmmo or Config.Weapons.rpgNoReload) then
        S.ammoStatus = S.ammoFault or "off"
        return
    end
    ammoAccum = ammoAccum + dt
    if ammoAccum < 0.1 then return end
    ammoAccum = ammoAccum % 0.1
    local ok, err = pcall(refillAmmo)
    if not ok then
        Config.Weapons.infiniteAmmo = false
        Config.Weapons.rpgNoReload = false
        S.ammoFault = "ammo: " .. tostring(err)
        S.ammoStatus = S.ammoFault
        S.errors = S.errors + 1
        S.lastError = S.ammoFault
    end
end))

local function watchCamera()
    if S.stopped then return end
    if viewportConn then pcall(function() viewportConn:Disconnect() end) end
    viewportConn = nil
    local cam = workspace.CurrentCamera
    if not cam or not cam.GetPropertyChangedSignal then return end
    viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
        viewportToken = viewportToken + 1
        local token = viewportToken
        task.delay(0.35, function()
            if token == viewportToken and not S.stopped then buildUI() end
        end)
    end)
end

watchCamera()
trackCore(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    viewportToken = viewportToken + 1
    task.delay(0.1, watchCamera)
end))

env.Aero94 = {
    unload = unload,
    toggleMenu = toggleMenu,
    buildUI = buildUI,
    config = function() return Config end,
    status = S,
    debug = {
        records = function() return records end,
        drawings = function() return drawings end,
        selectTarget = selectTarget,
        intercept = intercept,
        installHook = installHook,
        menu = function() return menuFrame end,
        watermark = function() return watermark end,
        watermarkSub = function() return watermarkSub end,
    },
}

buildUI()
