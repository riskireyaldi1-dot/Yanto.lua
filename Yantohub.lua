--[[ YANTO HUB v4 — Chop a Tree and Grow an Egg
     OPTIMIZED: Collect Fruit 2-3x faster + FPS Booster (anti panas HP)
     SMART AUTO FARM: Chop → Collect → Return Home → Feed Egg → Back Chop
     + Multi-Zone Range Farm + Auto Dodge PvP
     UI: gaya Yantohub ]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoChopCleanup then pcall(env.__YantoChopCleanup) end
local alive = true
local conns = {}
local function track(c) table.insert(conns, c) return c end

--================================================================
-- KONSTANTA (25 ZONA)
--================================================================
local ZONE_LIST = {}
for i = 1, 25 do ZONE_LIST[#ZONE_LIST + 1] = "Zone" .. tostring(i) end

local selectedZoneStart = "Zone1"
local selectedZoneEnd = "Zone1"
local selectedCollectZone = "Zone1"

-- Toggle states
local smartFarmEnabled = false
local autoTreeEnabled = false
local collectFruitEnabled = false
local equipBestEnabled = false
local upgradeBaseEnabled = false
local upgradeTrainerEnabled = false
local autoDodgeEnabled = false
local fpsBoosterEnabled = false

-- Running guards
local isRunningSmartFarm = false
local isRunningAutoTree = false
local isRunningCollectFruit = false
local isRunningEquipBest = false
local isRunningUpgradeBase = false
local isRunningUpgradeTrainer = false
local isRunningAutoDodge = false

local lastChoppedTree = nil
local currentFarmZoneIndex = 1

-- Game constants
local TWEEN_SPEED = 100 -- DEFAULT 100 (max speed, dulu 40)
local LOOP_DELAY = 0.3 -- OPTIMIZED: dari 1 detik turun ke 0.3
local PROMPT_RADIUS = 7
local RETURN_POS = Vector3.new(70, 3, 2)
local HOME_POS = nil
local EQUIP_BEST_DELAY = 1.5
local UPGRADE_BASE_DELAY = 1.5
local UPGRADE_TRAINER_DELAY = 1.5
local ZONE1_FRUIT_NAME = "Apple"
local ARRIVE_DIST = 1
local MIN_MOVE_TIME = 0.08
local MAX_FRUITS_PER_TRIP = 5

-- Optimized collect constants
local HOLD_PROMPT_FAST = 0.4 -- kalau fireproximityprompt available
local HOLD_PROMPT_SLOW = 0.8 -- fallback InputHoldBegin
local BATCH_COLLECT_RADIUS = 15 -- ambil buah deketan tanpa balik
local FRUIT_RECHECK_DELAY = 0.2 -- cek buah masih ada setelah trigger

-- Auto Dodge
local DODGE_DISTANCE = 25
local DODGE_COOLDOWN = 3
local HEALTH_DROP_THRESHOLD = 15
local ENEMY_DETECT_RADIUS = 12
local lastDodgeTime = 0
local lastHealth = 100
local isDodging = false

-- FPS Booster settings
local FPS_CAP = 30 -- cap FPS biar GPU nggak kerja keras
local savedSettings = {} -- simpan setting asli buat restore

--================================================================
-- FPS BOOSTER (Anti Panas HP)
--================================================================
local function enableFPSBooster()
    -- Simpan setting asli
    savedSettings.RenderQuality = UserInputService:GetPlatform() ~= Enum.Platform.None and "saved" or nil
    pcall(function() savedSettings.GraphicsQuality = Stats.PerformanceStats.Graphics:GetValue() end)

    -- 1. Cap FPS (paling impactful buat suhu)
    if type(setfpscap) == "function" then
        setfpscap(FPS_CAP)
    end

    -- 2. Turunin rendering quality ke minimum
    pcall(function()
        UserInputService.OverrideMouseIconBehavior = Enum.OverrideMouseIconBehavior.AlwaysHide
    end)

    -- 3. Matikan efek lighting berat
    pcall(function()
        savedSettings.Brightness = Lighting.Brightness
        savedSettings.Ambient = Lighting.Ambient
        savedSettings.OutdoorAmbient = Lighting.OutdoorAmbient
        savedSettings.FogEnd = Lighting.FogEnd
        savedSettings.GlobalShadows = Lighting.GlobalShadows
        savedSettings.ShadowSoftness = Lighting.ShadowSoftness

        Lighting.Brightness = 2
        Lighting.Ambient = Color3.fromRGB(128, 128, 128)
        Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
        Lighting.GlobalShadows = false
        Lighting.ShadowSoftness = 0
        Lighting.FogEnd = 100000 -- matikan fog rendering
    end)

    -- 4. Matikan post-processing effects (bloom, blur, dll — paling bikin panas)
    pcall(function()
        savedSettings.Effects = {}
        for _, eff in ipairs(Lighting:GetChildren()) do
            if eff:IsA("PostEffect") then
                savedSettings.Effects[eff] = eff.Enabled
                eff.Enabled = false
            end
        end
        -- Juga scan Workspace dan Camera
        local cam = Workspace.CurrentCamera
        if cam then
            for _, eff in ipairs(cam:GetChildren()) do
                if eff:IsA("PostEffect") then
                    savedSettings.Effects[eff] = eff.Enabled
                    eff.Enabled = false
                end
            end
        end
    end)

    -- 5. Turunin kualitas texture/detail via GraphicsQuality setter
    pcall(function()
        -- Paksa graphics quality ke level terendah
        for i = 1, 10 do
            Stats.PerformanceStats.Graphics:Decrement()
        end
    end)

    -- 6. Matikan particle effects di workspace (optional, agresif)
    pcall(function()
        savedSettings.Particles = {}
        for _, desc in ipairs(Workspace:GetDescendants()) do
            if desc:IsA("ParticleEmitter") or desc:IsA("Fire") or desc:IsA("Smoke") or desc:IsA("Sparkles") then
                savedSettings.Particles[desc] = desc.Enabled
                desc.Enabled = false
            end
        end
        -- Monitor baru spawn
        track(Workspace.DescendantAdded:Connect(function(d)
            if not fpsBoosterEnabled then return end
            if d:IsA("ParticleEmitter") or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
                task.defer(function()
                    if d.Parent then d.Enabled = false end
                end)
            end
        end))
    end)

    -- 7. Reduce draw distance via FogEnd (udah di atas) + camera far plane
    pcall(function()
        local cam = Workspace.CurrentCamera
        if cam then
            savedSettings.CameraFarPlane = cam.FarPlaneMode
            -- Nggak bisa set FarPlane langsung, tapi FogEnd udah handle
        end
    end)
end

local function disableFPSBooster()
    -- Restore FPS cap
    if type(setfpscap) == "function" then
        setfpscap(0) -- unlimited
    end

    -- Restore lighting
    pcall(function()
        if savedSettings.Brightness then Lighting.Brightness = savedSettings.Brightness end
        if savedSettings.Ambient then Lighting.Ambient = savedSettings.Ambient end
        if savedSettings.OutdoorAmbient then Lighting.OutdoorAmbient = savedSettings.OutdoorAmbient end
        if savedSettings.GlobalShadows ~= nil then Lighting.GlobalShadows = savedSettings.GlobalShadows end
        if savedSettings.ShadowSoftness then Lighting.ShadowSoftness = savedSettings.ShadowSoftness end
        if savedSettings.FogEnd then Lighting.FogEnd = savedSettings.FogEnd end
    end)

    -- Restore post-effects
    pcall(function()
        if savedSettings.Effects then
            for eff, wasEnabled in pairs(savedSettings.Effects) do
                if eff.Parent then eff.Enabled = wasEnabled end
            end
        end
    end)

    -- Restore particles
    pcall(function()
        if savedSettings.Particles then
            for part, wasEnabled in pairs(savedSettings.Particles) do
                if part.Parent then part.Enabled = wasEnabled end
            end
        end
    end)

    -- Restore graphics quality (naikin balik)
    pcall(function()
        for i = 1, 10 do
            Stats.PerformanceStats.Graphics:Increment()
        end
    end)

    savedSettings = {}
end

--================================================================
-- DETECT HOME POSITION
--================================================================
local function getObjectCFrame(obj)
    if not obj or not obj.Parent then return nil end
    if obj:IsA("BasePart") then
        return obj.CFrame
    elseif obj:IsA("Model") then
        local root = obj.PrimaryPart or obj:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") then return root.CFrame end
        local ok, pivot = pcall(function() return obj:GetPivot() end)
        if ok and pivot then return pivot end
        local part = obj:FindFirstChildWhichIsA("BasePart", true)
        if part then return part.CFrame end
    else
        local part = obj:FindFirstChildWhichIsA("BasePart", true)
        if part then return part.CFrame end
    end
    return nil
end

local function detectHomePosition()
    local searchPaths = {
        {"Lobby", "Home"}, {"Lobby", "Base"}, {"Lobby", "Spawn"},
        {"Lobby", "Plot"}, {"Lobby", "PlayerPlot"}, {"Lobby", "EggStands"}, {"Lobby", "Pen"},
        {"Home"}, {"Base"}, {"Spawn"},
    }
    for _, pathParts in ipairs(searchPaths) do
        local obj = Workspace
        for _, part in ipairs(pathParts) do obj = obj and obj:FindFirstChild(part) end
        if obj then
            local cf = getObjectCFrame(obj)
            if cf then return cf.Position end
        end
    end
    local lobby = Workspace:FindFirstChild("Lobby")
    if lobby then
        for _, child in ipairs(lobby:GetChildren()) do
            local lower = string.lower(child.Name)
            if lower:find("home") or lower:find("plot") or lower:find("base")
                or lower:find("spawn") or lower:find("egg") or lower:find("pen") then
                local cf = getObjectCFrame(child)
                if cf then return cf.Position end
            end
        end
    end
    return RETURN_POS
end

--================================================================
-- VALIDASI MODEL
--================================================================
local function getHitboxPart(model)
    if not model or not model.Parent or not model:IsA("Model") then return nil end
    local hitbox = model:FindFirstChild("Hitbox")
    if hitbox and hitbox:IsA("BasePart") and hitbox.Parent == model then return hitbox end
    return nil
end

local function getModelTargetCFrame(obj)
    if not obj or not obj.Parent then return nil end
    local baseCF = nil
    local hitbox = obj:IsA("Model") and getHitboxPart(obj) or nil
    if hitbox then baseCF = hitbox.CFrame else baseCF = getObjectCFrame(obj) end
    if not baseCF then return nil end
    return baseCF * CFrame.new(0, 3, 4)
end

local function getTreesFolder(zoneName)
    local lobby = Workspace:FindFirstChild("Lobby")
    if not lobby then return nil end
    local treeZones = lobby:FindFirstChild("TreeZones")
    if not treeZones then return nil end
    local zoneFolder = treeZones:FindFirstChild(zoneName)
    if not zoneFolder then return nil end
    return zoneFolder:FindFirstChild("Trees")
end

local function isValidTreeModel(item, zoneName)
    if not item or not item.Parent then return false end
    if not item:IsA("Model") then return false end
    if not getHitboxPart(item) then return false end
    local treesFolder = getTreesFolder(zoneName)
    if not treesFolder or item.Parent ~= treesFolder then return false end
    return getModelTargetCFrame(item) ~= nil
end

local function hasAvailableTreesInZone(zoneName)
    local treesFolder = getTreesFolder(zoneName)
    if not treesFolder then return false end
    for _, child in ipairs(treesFolder:GetChildren()) do
        if isValidTreeModel(child, zoneName) then return true end
    end
    return false
end

local function shouldPrioritizeChopping()
    return autoTreeEnabled and hasAvailableTreesInZone(selectedZoneStart)
end

local function pickRandomTreeModel(zoneName, excludeModel)
    local treesFolder = getTreesFolder(zoneName)
    if not treesFolder then return nil end
    local otherCandidates = {}
    local fallbackCandidates = {}
    for _, child in ipairs(treesFolder:GetChildren()) do
        if isValidTreeModel(child, zoneName) then
            fallbackCandidates[#fallbackCandidates + 1] = child
            if child ~= excludeModel then otherCandidates[#otherCandidates + 1] = child end
        end
    end
    if #otherCandidates > 0 then return otherCandidates[math.random(1, #otherCandidates)] end
    if #fallbackCandidates > 0 then return fallbackCandidates[math.random(1, #fallbackCandidates)] end
    return nil
end

--================================================================
-- DETEKSI BUAH (OPTIMIZED: nearest-first sorting)
--================================================================
local function getZoneGroundAnchor(zoneName)
    local lobby = Workspace:FindFirstChild("Lobby")
    if not lobby then return nil end
    local treeZones = lobby:FindFirstChild("TreeZones")
    if not treeZones then return nil end
    local zoneFolder = treeZones:FindFirstChild(zoneName)
    if not zoneFolder then return nil end
    local ground = zoneFolder:FindFirstChild("Ground")
    if not ground then return nil end
    return getObjectCFrame(ground)
end

local function detectFruitZone(fruitModel)
    local fruitCF = getObjectCFrame(fruitModel)
    if not fruitCF then return nil end
    local bestZone, bestDist = nil, math.huge
    for _, zoneName in ipairs(ZONE_LIST) do
        local groundCF = getZoneGroundAnchor(zoneName)
        if groundCF then
            local dist = (fruitCF.Position - groundCF.Position).Magnitude
            if dist < bestDist then bestDist, bestZone = dist, zoneName end
        end
    end
    return bestZone
end

local function isValidFruitModel(item, zoneName)
    local groundFruits = Workspace:FindFirstChild("GroundFruits")
    if not item or not item.Parent then return false end
    if not groundFruits or item.Parent ~= groundFruits then return false end
    if not item:IsA("Model") then return false end
    if getObjectCFrame(item) == nil then return false end
    if zoneName == "Zone1" then return item.Name == ZONE1_FRUIT_NAME end
    return detectFruitZone(item) == zoneName
end

-- OPTIMIZED: ambil semua buah valid, sort by jarak (nearest first)
local function getAllFruitsSorted(zoneName)
    local groundFruits = Workspace:FindFirstChild("GroundFruits")
    if not groundFruits then return {} end
    local _, _, myRoot = getCharacterParts()
    local myPos = myRoot and myRoot.Position or Vector3.zero
    local fruits = {}
    for _, child in ipairs(groundFruits:GetChildren()) do
        if isValidFruitModel(child, zoneName) then
            local cf = getObjectCFrame(child)
            if cf then
                local dist = (cf.Position - myPos).Magnitude
                fruits[#fruits + 1] = { model = child, cf = cf, dist = dist }
            end
        end
    end
    -- Sort nearest first
    table.sort(fruits, function(a, b) return a.dist < b.dist end)
    return fruits
end

local function pickTargetFruitModel(zoneName)
    local sorted = getAllFruitsSorted(zoneName)
    if #sorted > 0 then return sorted[1].model end
    return nil
end

local function countAvailableFruits(zoneName)
    local groundFruits = Workspace:FindFirstChild("GroundFruits")
    if not groundFruits then return 0 end
    local count = 0
    for _, child in ipairs(groundFruits:GetChildren()) do
        if isValidFruitModel(child, zoneName) then count = count + 1 end
    end
    return count
end

--================================================================
-- KARAKTER & LOCK
--================================================================
local function getCharacterParts()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 then return nil, nil, nil end
    return char, hum, root
end

local lock = { count = 0, parts = {}, conn = nil, hum = nil, prevPS = false }

local function lockCharacter()
    lock.count = lock.count + 1
    if lock.count > 1 then return end
    local char, hum = getCharacterParts()
    if not char then return end
    lock.hum = hum
    lock.prevPS = hum.PlatformStand
    hum.PlatformStand = true
    lock.parts = {}
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") and d.CanCollide then lock.parts[d] = true end
    end
    lock.conn = RunService.Stepped:Connect(function()
        for p in pairs(lock.parts) do if p.Parent then p.CanCollide = false end end
    end)
end

local function unlockCharacter()
    lock.count = math.max(0, lock.count - 1)
    if lock.count > 0 then return end
    if lock.conn then lock.conn:Disconnect(); lock.conn = nil end
    for p in pairs(lock.parts) do if p.Parent then p.CanCollide = true end end
    lock.parts = {}
    if lock.hum and lock.hum.Parent then lock.hum.PlatformStand = lock.prevPS end
    lock.hum = nil
end

--================================================================
-- GERAKAN (dengan early cancel kalau target hilang)
--================================================================
local function tweenToCFrameOnce(destCF, shouldContinueFn)
    local char, hum, root = getCharacterParts()
    if not (destCF and char and root) then return false end
    if hum.Sit then hum.Sit = false; task.wait() end
    char, hum, root = getCharacterParts()
    if not root then return false end

    local startPos = root.Position
    local rot = root.CFrame.Rotation
    local goalCF = CFrame.new(destCF.Position) * rot
    local dist = (goalCF.Position - startPos).Magnitude

    if dist <= ARRIVE_DIST then
        root.CFrame = goalCF
        root.AssemblyLinearVelocity = Vector3.zero
        return true
    end

    local duration = math.max(dist / math.max(TWEEN_SPEED, 1), MIN_MOVE_TIME)
    local alpha = Instance.new("NumberValue")
    local tween = TweenService:Create(alpha, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Value = 1 })
    local done = false
    local cancelled = false

    local completedConn = tween.Completed:Connect(function() done = true end)
    lockCharacter()

    local stepConn = RunService.Heartbeat:Connect(function()
        local _, _, r = getCharacterParts()
        if not r or (shouldContinueFn and not shouldContinueFn()) then
            cancelled = true
            tween:Cancel()
            return
        end
        r.CFrame = CFrame.new(startPos:Lerp(goalCF.Position, alpha.Value)) * rot
        r.AssemblyLinearVelocity = Vector3.zero
        r.AssemblyAngularVelocity = Vector3.zero
    end)

    tween:Play()
    while not done do RunService.Heartbeat:Wait() end
    stepConn:Disconnect()
    completedConn:Disconnect()
    alpha:Destroy()

    if not cancelled then
        local _, _, r = getCharacterParts()
        if r then r.CFrame = goalCF; r.AssemblyLinearVelocity = Vector3.zero end
    end
    unlockCharacter()
    return not cancelled
end

local function holdAt(getCF, continueFn)
    local _, _, r0 = getCharacterParts()
    if not r0 then return end
    local rot = r0.CFrame.Rotation
    local cf0 = getCF()
    local pos = cf0 and cf0.Position or r0.Position
    lockCharacter()
    local conn = RunService.Heartbeat:Connect(function()
        local _, _, r = getCharacterParts()
        if not r then return end
        r.CFrame = CFrame.new(pos) * rot
        r.AssemblyLinearVelocity = Vector3.zero
        r.AssemblyAngularVelocity = Vector3.zero
    end)
    while continueFn() do
        task.wait(0.1)
        local cf = getCF()
        if cf then pos = cf.Position end
    end
    conn:Disconnect()
    unlockCharacter()
end

--================================================================
-- PROXIMITY PROMPT
--================================================================
local hasFastPrompt = type(fireproximityprompt) == "function"

local function getPromptWorldPosition(prompt)
    local parent = prompt.Parent
    if parent and parent:IsA("BasePart") then return parent.Position
    elseif parent and parent:IsA("Attachment") then return parent.WorldPosition
    elseif parent and parent:IsA("Model") then
        local cf = getObjectCFrame(parent)
        if cf then return cf.Position end
    end
    local _, _, r = getCharacterParts()
    return r and r.Position or nil
end

local function triggerSinglePrompt(prompt)
    pcall(function()
        if hasFastPrompt then
            fireproximityprompt(prompt)
        else
            prompt:InputHoldBegin()
            task.wait(math.max(prompt.HoldDuration, 0.05))
            prompt:InputHoldEnd()
        end
    end)
end

local function triggerNearbyPrompts(centerPos, fruitModel, radius)
    local groundFruits = Workspace:FindFirstChild("GroundFruits")
    local searchRoots = {}
    if fruitModel and fruitModel.Parent then searchRoots[#searchRoots + 1] = fruitModel end
    if groundFruits then searchRoots[#searchRoots + 1] = groundFruits end
    local triggered = false
    for _, rootObj in ipairs(searchRoots) do
        for _, desc in ipairs(rootObj:GetDescendants()) do
            if desc:IsA("ProximityPrompt") and desc.Enabled then
                local pPos = getPromptWorldPosition(desc)
                local _, _, r = getCharacterParts()
                local refPos = centerPos or (r and r.Position)
                if pPos and refPos and (pPos - refPos).Magnitude <= radius then
                    triggerSinglePrompt(desc)
                    triggered = true
                end
            end
        end
    end
    return triggered
end

local function triggerHomePrompts(homePos, radius)
    if not homePos then return end
    local lobby = Workspace:FindFirstChild("Lobby")
    local searchAreas = {}
    if lobby then searchAreas[#searchAreas + 1] = lobby end
    searchAreas[#searchAreas + 1] = Workspace
    for _, area in ipairs(searchAreas) do
        for _, desc in ipairs(area:GetDescendants()) do
            if desc:IsA("ProximityPrompt") and desc.Enabled then
                local pPos = getPromptWorldPosition(desc)
                if pPos and (pPos - homePos).Magnitude <= radius then
                    triggerSinglePrompt(desc)
                end
            end
        end
    end
end

--================================================================
-- REMOTE GAME
--================================================================
local function fireEggGameRemote(remoteName, ...)
    local eggGame = ReplicatedStorage:FindFirstChild("EggGame")
    if not eggGame then return end
    local remotes = eggGame:FindFirstChild("Remotes")
    if not remotes then return end
    local remote = remotes:FindFirstChild(remoteName)
    if not remote then return end
    local args = { ... }
    pcall(function()
        if remote:IsA("RemoteEvent") then remote:FireServer(table.unpack(args))
        elseif remote:IsA("RemoteFunction") then remote:InvokeServer(table.unpack(args)) end
    end)
end

--================================================================
-- AUTO DODGE PVP (FULL)
--================================================================
local function getNearestEnemy()
    local _, _, myRoot = getCharacterParts()
    if not myRoot then return nil, math.huge end
    local nearest, nearestDist = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            local enemyRoot = plr.Character:FindFirstChild("HumanoidRootPart")
            local enemyHum = plr.Character:FindFirstChildOfClass("Humanoid")
            if enemyRoot and enemyHum and enemyHum.Health > 0 then
                local dist = (enemyRoot.Position - myRoot.Position).Magnitude
                if dist < nearestDist then nearest, nearestDist = plr, dist end
            end
        end
    end
    return nearest, nearestDist
end

local function dodgeAway(fromPos)
    if isDodging then return end
    isDodging = true
    local _, _, root = getCharacterParts()
    if not root then isDodging = false; return end
    local dodgeDir
    if fromPos then dodgeDir = (root.Position - fromPos).Unit
    else dodgeDir = Vector3.new(math.random()-0.5, 0, math.random()-0.5).Unit end
    local dodgeTarget = root.Position + (dodgeDir * DODGE_DISTANCE) + Vector3.new(0, 5, 0)
    root.CFrame = CFrame.new(dodgeTarget)
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    lastDodgeTime = tick()
    task.wait(0.5)
    isDodging = false
end

local function runAutoDodgeLoop()
    if isRunningAutoDodge then return end
    isRunningAutoDodge = true
    local _, hum, _ = getCharacterParts()
    if hum then lastHealth = hum.Health end
    local healthConn = nil
    if hum then
        healthConn = track(hum.HealthChanged:Connect(function(newHealth)
            if not autoDodgeEnabled or isDodging then return end
            local drop = lastHealth - newHealth
            if drop >= HEALTH_DROP_THRESHOLD and (tick() - lastDodgeTime) >= DODGE_COOLDOWN then
                local enemy, _ = getNearestEnemy()
                local enemyPos = nil
                if enemy and enemy.Character then
                    local er = enemy.Character:FindFirstChild("HumanoidRootPart")
                    if er then enemyPos = er.Position end
                end
                dodgeAway(enemyPos)
            end
            lastHealth = newHealth
        end))
    end
    while alive and autoDodgeEnabled do
        if not isDodging and (tick() - lastDodgeTime) >= DODGE_COOLDOWN then
            local enemy, dist = getNearestEnemy()
            if enemy and dist <= ENEMY_DETECT_RADIUS then
                local enemyRoot = enemy.Character and enemy.Character:FindFirstChild("HumanoidRootPart")
                if enemyRoot then
                    local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    if myRoot then
                        local toMe = (myRoot.Position - enemyRoot.Position).Unit
                        local enemyLook = enemyRoot.CFrame.LookVector
                        if toMe:Dot(enemyLook) > 0.3 then dodgeAway(enemyRoot.Position) end
                    end
                end
            end
        end
        task.wait(0.2)
    end
    if healthConn then healthConn:Disconnect() end
    isRunningAutoDodge = false
end

--================================================================
-- HELPER
--================================================================
local function getZoneIndex(zoneName)
    for i, z in ipairs(ZONE_LIST) do if z == zoneName then return i end end
    return 1
end

--================================================================
-- OPTIMIZED COLLECT FRUIT (Nearest-first + Batch + Early skip + Rapid recheck)
--================================================================
local function collectSingleFruit(fruitEntry, collectZone)
    -- fruitEntry = { model, cf, dist }
    local fruit = fruitEntry.model
    local fruitCF = fruitEntry.cf

    -- Early skip: buah udah hilang sebelum jalan
    if not fruit.Parent then return false end

    local approachCF = fruitCF * CFrame.new(0, 2, 2)

    -- Tween ke buah (dengan early cancel kalau buah hilang saat jalan)
    local arrived = tweenToCFrameOnce(approachCF, function()
        return alive and (smartFarmEnabled or collectFruitEnabled)
            and fruit.Parent ~= nil
            and isValidFruitModel(fruit, collectZone)
    end)

    if not arrived or not fruit.Parent then return false end

    -- Trigger prompt
    local _, _, r = getCharacterParts()
    triggerNearbyPrompts(r and r.Position, fruit, PROMPT_RADIUS)

    -- Hold singkat + rapid recheck
    local holdTime = hasFastPrompt and HOLD_PROMPT_FAST or HOLD_PROMPT_SLOW
    local tStart = os.clock()
    holdAt(
        function() return approachCF end,
        function()
            if not (smartFarmEnabled or collectFruitEnabled) then return false end
            if not fruit.Parent then return false end -- EARLY SKIP: buah hilang
            if os.clock() - tStart >= holdTime then return false end
            -- Rapid recheck: trigger ulang prompt
            local _, _, rr = getCharacterParts()
            triggerNearbyPrompts(rr and rr.Position, fruit, PROMPT_RADIUS)
            return true
        end
    )

    -- Post-trigger recheck
    task.wait(FRUIT_RECHECK_DELAY)
    return true
end

--================================================================
-- SMART AUTO FARM LOOP (OPTIMIZED)
--================================================================
local function runSmartFarmLoop()
    if isRunningSmartFarm then return end
    isRunningSmartFarm = true
    if not HOME_POS then HOME_POS = detectHomePosition() end

    local startIdx = getZoneIndex(selectedZoneStart)
    local endIdx = getZoneIndex(selectedZoneEnd)
    if startIdx > endIdx then startIdx, endIdx = endIdx, startIdx end
    currentFarmZoneIndex = startIdx

    while alive and smartFarmEnabled do
        local activeZone = ZONE_LIST[currentFarmZoneIndex]
        if not activeZone then currentFarmZoneIndex = startIdx; activeZone = ZONE_LIST[currentFarmZoneIndex] end

        -- ====== FASE 1: CHOP POHON ======
        local targetTree = pickRandomTreeModel(activeZone, lastChoppedTree)
        if targetTree then
            local destCF = getModelTargetCFrame(targetTree)
            if destCF then
                tweenToCFrameOnce(destCF, function()
                    return alive and smartFarmEnabled and isValidTreeModel(targetTree, activeZone)
                end)
                holdAt(
                    function() return getModelTargetCFrame(targetTree) end,
                    function() return smartFarmEnabled and isValidTreeModel(targetTree, activeZone) end
                )
                if not isValidTreeModel(targetTree, activeZone) then lastChoppedTree = targetTree end
            end
        else
            lastChoppedTree = nil
            currentFarmZoneIndex = currentFarmZoneIndex + 1
            if currentFarmZoneIndex > endIdx then currentFarmZoneIndex = startIdx end
            task.wait(0.3)
        end

        -- ====== FASE 2: COLLECT BUAH (OPTIMIZED: nearest-first + batch) ======
        local fruitsCollected = 0
        local collectZone = selectedCollectZone

        -- Ambil semua buah sorted by distance
        local allFruits = getAllFruitsSorted(collectZone)

        for i = 1, math.min(MAX_FRUITS_PER_TRIP, #allFruits) do
            if not smartFarmEnabled then break end

            local entry = allFruits[i]
            if not entry or not entry.model.Parent then continue end

            -- Batch collect: kalau buah berikutnya deket (< BATCH_COLLECT_RADIUS), langsung lanjut
            local success = collectSingleFruit(entry, collectZone)
            if success then fruitsCollected = fruitsCollected + 1 end

            -- Cek apakah buah berikutnya masih dalam batch radius
            if i < #allFruits then
                local nextEntry = allFruits[i + 1]
                if nextEntry and nextEntry.model.Parent then
                    local _, _, myRoot = getCharacterParts()
                    if myRoot then
                        local distToNext = (nextEntry.cf.Position - myRoot.Position).Magnitude
                        if distToNext <= BATCH_COLLECT_RADIUS then
                            -- Langsung ke buah berikutnya tanpa delay
                            task.wait(0.1)
                        else
                            task.wait(LOOP_DELAY)
                        end
                    end
                end
            end
        end

        -- ====== FASE 3: RETURN HOME ======
        if fruitsCollected > 0 and smartFarmEnabled then
            local homeCF = CFrame.new(HOME_POS or RETURN_POS)
            tweenToCFrameOnce(homeCF, function() return alive and smartFarmEnabled end)
            task.wait(0.2)
            triggerHomePrompts(HOME_POS or RETURN_POS, 15)
            task.wait(0.3)
            triggerHomePrompts(HOME_POS or RETURN_POS, 15)
            task.wait(0.2)
        end

        -- ====== FASE 4: LOOP BACK ======
        task.wait(LOOP_DELAY)
    end
    isRunningSmartFarm = false
end

--================================================================
-- MULTI-ZONE MANUAL CHOP
--================================================================
local function runAutoTreeLoop()
    if isRunningAutoTree then return end
    isRunningAutoTree = true
    local startIdx = getZoneIndex(selectedZoneStart)
    local endIdx = getZoneIndex(selectedZoneEnd)
    if startIdx > endIdx then startIdx, endIdx = endIdx, startIdx end
    currentFarmZoneIndex = startIdx
    while alive and autoTreeEnabled do
        local activeZone = ZONE_LIST[currentFarmZoneIndex]
        if not activeZone then currentFarmZoneIndex = startIdx; activeZone = ZONE_LIST[currentFarmZoneIndex] end
        local targetTree = pickRandomTreeModel(activeZone, lastChoppedTree)
        if targetTree then
            local destCF = getModelTargetCFrame(targetTree)
            if destCF then
                tweenToCFrameOnce(destCF, function() return alive and autoTreeEnabled and isValidTreeModel(targetTree, activeZone) end)
                holdAt(function() return getModelTargetCFrame(targetTree) end, function() return autoTreeEnabled and isValidTreeModel(targetTree, activeZone) end)
                if not isValidTreeModel(targetTree, activeZone) then lastChoppedTree = targetTree end
            end
        else
            lastChoppedTree = nil
            currentFarmZoneIndex = currentFarmZoneIndex + 1
            if currentFarmZoneIndex > endIdx then currentFarmZoneIndex = startIdx end
            task.wait(0.3)
        end
        task.wait(LOOP_DELAY)
    end
    isRunningAutoTree = false
end

--================================================================
-- COLLECT FRUIT MANUAL (OPTIMIZED: nearest-first + batch + HOME_POS)
--================================================================
local function runCollectFruitLoop()
    if isRunningCollectFruit then return end
    isRunningCollectFruit = true
    if not HOME_POS then HOME_POS = detectHomePosition() end

    while alive and collectFruitEnabled do
        if shouldPrioritizeChopping() then
            task.wait(LOOP_DELAY)
        else
            local activeZone = selectedCollectZone
            local allFruits = getAllFruitsSorted(activeZone)

            if #allFruits > 0 then
                local _, _, startRoot = getCharacterParts()
                local lookVec = startRoot and startRoot.CFrame.LookVector or Vector3.new(0, 0, -1)
                local returnCF = CFrame.lookAt(HOME_POS or RETURN_POS, (HOME_POS or RETURN_POS) + lookVec)

                -- Collect dengan batch
                for i = 1, math.min(MAX_FRUITS_PER_TRIP, #allFruits) do
                    if not collectFruitEnabled or shouldPrioritizeChopping() then break end
                    local entry = allFruits[i]
                    if not entry or not entry.model.Parent then continue end
                    collectSingleFruit(entry, activeZone)
                    if i < #allFruits then
                        local nextEntry = allFruits[i + 1]
                        if nextEntry and nextEntry.model.Parent then
                            local _, _, myRoot = getCharacterParts()
                            if myRoot and (nextEntry.cf.Position - myRoot.Position).Magnitude <= BATCH_COLLECT_RADIUS then
                                task.wait(0.1)
                            else
                                break -- buah berikutnya jauh, balik dulu
                            end
                        end
                    end
                end

                -- Balik ke home
                if collectFruitEnabled and not shouldPrioritizeChopping() then
                    tweenToCFrameOnce(returnCF, function() return collectFruitEnabled and not shouldPrioritizeChopping() end)
                end
            end
            task.wait(LOOP_DELAY)
        end
    end
    isRunningCollectFruit = false
end

--================================================================
-- REMOTE LOOPS
--================================================================
local function interruptibleWait(getEnabled, delaySec)
    local elapsed = 0
    while getEnabled() and elapsed < delaySec do
        local step = math.min(0.15, delaySec - elapsed)
        task.wait(step); elapsed = elapsed + step
    end
end

local function runEquipBestLoop()
    if isRunningEquipBest then return end
    isRunningEquipBest = true
    while alive and equipBestEnabled do fireEggGameRemote("EquipBestPets"); interruptibleWait(function() return equipBestEnabled end, EQUIP_BEST_DELAY) end
    isRunningEquipBest = false
end

local function runUpgradeBaseLoop()
    if isRunningUpgradeBase then return end
    isRunningUpgradeBase = true
    while alive and upgradeBaseEnabled do fireEggGameRemote("UpgradePen"); interruptibleWait(function() return upgradeBaseEnabled end, UPGRADE_BASE_DELAY) end
    isRunningUpgradeBase = false
end

local function runUpgradeTrainerLoop()
    if isRunningUpgradeTrainer then return end
    isRunningUpgradeTrainer = true
    while alive and upgradeTrainerEnabled do fireEggGameRemote("TrainUpgrade"); interruptibleWait(function() return upgradeTrainerEnabled end, UPGRADE_TRAINER_DELAY) end
    isRunningUpgradeTrainer = false
end

--================================================================
-- UI GAYA YANTOHUB
--================================================================
local parentGui
do
    local okH, hg = pcall(function() return gethui and gethui() end)
    if okH and hg then parentGui = hg
    else local okC, cg = pcall(function() return game:GetService("CoreGui") end); parentGui = (okC and cg) or LocalPlayer:WaitForChild("PlayerGui") end
end

local sg = Instance.new("ScreenGui")
sg.Name = "YantoChopHubGui"; sg.ResetOnSpawn = false; sg.IgnoreGuiInset = true; sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling; sg.Parent = parentGui

local openBtn = Instance.new("TextButton")
openBtn.Size = UDim2.new(0, 96, 0, 36); openBtn.Position = UDim2.new(0.5, -48, 0, 56)
openBtn.BackgroundColor3 = Color3.fromRGB(209, 37, 109); openBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
openBtn.TextScaled = true; openBtn.Font = Enum.Font.GothamBold; openBtn.Text = "Yanto 🪓"; openBtn.BorderSizePixel = 0; openBtn.Parent = sg
Instance.new("UICorner", openBtn).CornerRadius = UDim.new(0, 8)

do
    local dragging, dragStart, startPos = false, nil, nil
    track(openBtn.InputBegan:Connect(function(inp) if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then dragging = true; dragStart = inp.Position; startPos = openBtn.Position end end))
    track(openBtn.InputEnded:Connect(function(inp) if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then dragging = false end end))
    track(UserInputService.InputChanged:Connect(function(inp) if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then local d = inp.Position - dragStart; openBtn.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y) end end))
end

local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 340, 0, 680); panel.Position = UDim2.new(0.5, -170, 0.5, -340)
panel.BackgroundColor3 = Color3.fromRGB(16, 16, 20); panel.Visible = false; panel.BorderSizePixel = 0; panel.Parent = sg
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 36); topBar.BackgroundColor3 = Color3.fromRGB(26, 26, 32); topBar.BorderSizePixel = 0; topBar.Parent = panel
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 10)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -46, 1, 0); titleLbl.Position = UDim2.new(0, 10, 0, 0); titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(240, 240, 245); titleLbl.TextXAlignment = Enum.TextXAlignment.Left; titleLbl.Font = Enum.Font.GothamBold; titleLbl.TextScaled = true
titleLbl.Text = "Yanto Hub v4 — Optimized"; titleLbl.Parent = topBar

local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.new(0, 30, 0, 26); hideBtn.Position = UDim2.new(1, -35, 0, 5)
hideBtn.BackgroundColor3 = Color3.fromRGB(220, 60, 80); hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255); hideBtn.TextScaled = true; hideBtn.Text = "X"; hideBtn.BorderSizePixel = 0; hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 6)
track(hideBtn.MouseButton1Click:Connect(function() panel.Visible = false end))
track(openBtn.MouseButton1Click:Connect(function() panel.Visible = not panel.Visible end))

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -16, 0, 530); scroll.Position = UDim2.new(0, 8, 0, 44)
scroll.BackgroundTransparency = 1; scroll.BorderSizePixel = 0; scroll.ScrollBarThickness = 4; scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y; scroll.Parent = panel
local mainLayout = Instance.new("UIListLayout", scroll); mainLayout.Padding = UDim.new(0, 6)

local HIJAU = Color3.fromRGB(50, 150, 90); local MERAH = Color3.fromRGB(140, 50, 60); local EMAS = Color3.fromRGB(200, 160, 30); local BIRU_MUDA = Color3.fromRGB(60, 140, 200)

local function makeToggle(text, getter, onChange, warna)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 30); b.BackgroundColor3 = getter() and (warna or HIJAU) or MERAH
    b.TextColor3 = Color3.fromRGB(255, 255, 255); b.TextScaled = true; b.Font = Enum.Font.Gotham
    b.Text = text .. (getter() and ": ON" or ": OFF"); b.BorderSizePixel = 0; b.Parent = scroll
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    track(b.MouseButton1Click:Connect(function() local nv = not getter(); onChange(nv); b.Text = text .. (getter() and ": ON" or ": OFF"); b.BackgroundColor3 = getter() and (warna or HIJAU) or MERAH end))
    return b
end

local function makeDropdown(labelText, options, getter, onChange)
    local holder = Instance.new("Frame"); holder.Size = UDim2.new(1, 0, 0, 30); holder.AutomaticSize = Enum.AutomaticSize.Y; holder.BackgroundTransparency = 1; holder.Parent = scroll
    local lay = Instance.new("UIListLayout", holder); lay.Padding = UDim.new(0, 4)
    local btn = Instance.new("TextButton"); btn.Size = UDim2.new(1, 0, 0, 28); btn.BackgroundColor3 = Color3.fromRGB(60, 90, 160)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255); btn.TextScaled = true; btn.Font = Enum.Font.Gotham; btn.Text = labelText .. ": " .. getter(); btn.BorderSizePixel = 0; btn.Parent = holder
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    local list = Instance.new("ScrollingFrame"); list.Size = UDim2.new(1, 0, 0, 140); list.BackgroundColor3 = Color3.fromRGB(24, 24, 30); list.BorderSizePixel = 0; list.ScrollBarThickness = 4; list.Visible = false; list.Parent = holder
    local ll = Instance.new("UIListLayout", list); ll.Padding = UDim.new(0, 2)
    for _, opt in ipairs(options) do
        local ob = Instance.new("TextButton"); ob.Size = UDim2.new(1, -6, 0, 20); ob.BackgroundColor3 = Color3.fromRGB(35, 35, 42)
        ob.TextColor3 = Color3.fromRGB(220, 220, 225); ob.Font = Enum.Font.Gotham; ob.TextSize = 12; ob.Text = opt; ob.BorderSizePixel = 0; ob.Parent = list
        Instance.new("UICorner", ob).CornerRadius = UDim.new(0, 4)
        track(ob.MouseButton1Click:Connect(function() onChange(opt); btn.Text = labelText .. ": " .. getter(); list.Visible = false end))
    end
    task.defer(function() list.CanvasSize = UDim2.new(0, 0, 0, ll.AbsoluteContentSize.Y + 4) end)
    track(btn.MouseButton1Click:Connect(function() list.Visible = not list.Visible end))
    return holder
end

local function makeSlider(labelText, min, max, getter, onChange)
    local holder = Instance.new("Frame"); holder.Size = UDim2.new(1, 0, 0, 42); holder.BackgroundTransparency = 1; holder.Parent = scroll
    local label = Instance.new("TextLabel"); label.Size = UDim2.new(1, 0, 0, 16); label.BackgroundTransparency = 1; label.TextColor3 = Color3.fromRGB(235, 235, 240); label.Font = Enum.Font.Gotham; label.TextSize = 13; label.TextXAlignment = Enum.TextXAlignment.Left; label.Text = labelText .. ": " .. getter(); label.Parent = holder
    local bar = Instance.new("Frame"); bar.Size = UDim2.new(1, -8, 0, 12); bar.Position = UDim2.new(0, 4, 0, 22); bar.BackgroundColor3 = Color3.fromRGB(40, 40, 48); bar.BorderSizePixel = 0; bar.Parent = holder
    Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 6)
    local fill = Instance.new("Frame"); fill.BackgroundColor3 = Color3.fromRGB(209, 37, 109); fill.BorderSizePixel = 0; fill.Parent = bar
    Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 6)
    local function refresh() local ratio = math.clamp((getter()-min)/(max-min),0,1); fill.Size = UDim2.new(ratio,0,1,0); label.Text = labelText .. ": " .. getter() end
    refresh()
    local dragging = false
    local function updateFrom(pos) local ratio = math.clamp((pos.X-bar.AbsolutePosition.X)/bar.AbsoluteSize.X,0,1); onChange(math.floor(min+ratio*(max-min)+0.5)); refresh() end
    track(bar.InputBegan:Connect(function(inp) if inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch then dragging=true; updateFrom(inp.Position) end end))
    track(bar.InputEnded:Connect(function(inp) if inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch then dragging=false end end))
    track(UserInputService.InputChanged:Connect(function(inp) if dragging and (inp.UserInputType==Enum.UserInputType.MouseMovement or inp.UserInputType==Enum.UserInputType.Touch) then updateFrom(inp.Position) end end))
    return holder
end

local function makeSectionLabel(text, color)
    local lbl = Instance.new("TextLabel"); lbl.Size = UDim2.new(1, 0, 0, 20); lbl.BackgroundTransparency = 1
    lbl.TextColor3 = color or EMAS; lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 14; lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.Text = text; lbl.Parent = scroll
    return lbl
end

--=== SECTION: FPS BOOSTER ===
makeSectionLabel("🧊 FPS BOOSTER (Anti Panas)", BIRU_MUDA)

makeToggle("FPS Booster (Cap 30 + Low GFX)",
    function() return fpsBoosterEnabled end,
    function(en)
        fpsBoosterEnabled = en
        if en then enableFPSBooster() else disableFPSBooster() end
    end,
    BIRU_MUDA
)

--=== SECTION: SMART FARM ===
makeSectionLabel("⚡ SMART AUTO FARM", EMAS)

makeDropdown("Zone Start", ZONE_LIST, function() return selectedZoneStart end, function(sel) selectedZoneStart = sel; lastChoppedTree = nil; currentFarmZoneIndex = getZoneIndex(sel) end)
makeDropdown("Zone End", ZONE_LIST, function() return selectedZoneEnd end, function(sel) selectedZoneEnd = sel end)
makeDropdown("Collect Zone", ZONE_LIST, function() return selectedCollectZone end, function(sel) selectedCollectZone = sel end)

makeToggle("SMART FARM (Chop→Collect→Feed→Chop)",
    function() return smartFarmEnabled end,
    function(en) smartFarmEnabled = en; if en and not isRunningSmartFarm then task.spawn(runSmartFarmLoop) end end,
    EMAS
)

--=== SECTION: MANUAL ===
makeSectionLabel("🔧 MANUAL TOGGLES", Color3.fromRGB(150, 150, 160))

makeSlider("Tween Speed", 10, 100, function() return TWEEN_SPEED end, function(v) TWEEN_SPEED = tonumber(v) or TWEEN_SPEED end)

makeToggle("Auto Chop (Multi-Zone)", function() return autoTreeEnabled end, function(en) autoTreeEnabled = en; if en and not isRunningAutoTree then task.spawn(runAutoTreeLoop) end end)
makeToggle("Collect Fruit (Optimized)", function() return collectFruitEnabled end, function(en) collectFruitEnabled = en; if en and not isRunningCollectFruit then task.spawn(runCollectFruitLoop) end end)
makeToggle("Equip Best", function() return equipBestEnabled end, function(en) equipBestEnabled = en; if en and not isRunningEquipBest then task.spawn(runEquipBestLoop) end end)
makeToggle("Upgrade Base", function() return upgradeBaseEnabled end, function(en) upgradeBaseEnabled = en; if en and not isRunningUpgradeBase then task.spawn(runUpgradeBaseLoop) end end)
makeToggle("Upgrade Trainer", function() return upgradeTrainerEnabled end, function(en) upgradeTrainerEnabled = en; if en and not isRunningUpgradeTrainer then task.spawn(runUpgradeTrainerLoop) end end)
makeToggle("Auto Dodge PvP", function() return autoDodgeEnabled end, function(en) autoDodgeEnabled = en; if en and not isRunningAutoDodge then task.spawn(runAutoDodgeLoop) end end)

--=== STATUS ===
local outBox = Instance.new("TextBox")
outBox.Size = UDim2.new(1, -16, 0, 100); outBox.Position = UDim2.new(0, 8, 0, 582)
outBox.BackgroundColor3 = Color3.fromRGB(24, 24, 30); outBox.TextColor3 = Color3.fromRGB(225, 225, 235); outBox.TextSize = 10; outBox.Font = Enum.Font.Code
outBox.TextEditable = false; outBox.MultiLine = true; outBox.TextXAlignment = Enum.TextXAlignment.Left; outBox.TextYAlignment = Enum.TextYAlignment.Top
outBox.Text = "Status: siap"; outBox.BorderSizePixel = 0; outBox.Parent = panel
Instance.new("UICorner", outBox).CornerRadius = UDim.new(0, 6)

task.spawn(function()
    while alive do
        task.wait(1)
        pcall(function()
            local currentZone = ZONE_LIST[currentFarmZoneIndex] or "?"
            local homeStr = HOME_POS and string.format("(%.0f,%.0f,%.0f)", HOME_POS.X, HOME_POS.Y, HOME_POS.Z) or "detecting..."
            local fruitsAvail = countAvailableFruits(selectedCollectZone)
            local fpsStr = "N/A"
            pcall(function() fpsStr = tostring(math.floor(Stats.PerformanceStats.Framerate:GetValue())) end)
            outBox.Text = string.format(
                "⚡Smart:%s 🛡Dodge:%s 🧊FPS:%s\nChop:%s Collect:%s Equip:%s Base:%s Trainer:%s\nRange:%s→%s Cur:%s | ColZone:%s\nSpeed:%d | Fruits:%d | FPS:%s | Home:%s\nGF:%s | EG:%s",
                tostring(smartFarmEnabled), tostring(autoDodgeEnabled), tostring(fpsBoosterEnabled),
                tostring(autoTreeEnabled), tostring(collectFruitEnabled), tostring(equipBestEnabled),
                tostring(upgradeBaseEnabled), tostring(upgradeTrainerEnabled),
                selectedZoneStart, selectedZoneEnd, currentZone, selectedCollectZone,
                TWEEN_SPEED, fruitsAvail, fpsStr, homeStr,
                Workspace:FindFirstChild("GroundFruits") and "OK" or "NO",
                ReplicatedStorage:FindFirstChild("EggGame") and "OK" or "NO"
            )
        end)
    end
end)

--================================================================
-- CLEANUP
--================================================================
env.__YantoChopCleanup = function()
    alive = false
    pcall(function() disableFPSBooster() end)
    for i = #conns, 1, -1 do pcall(function() conns[i]:Disconnect() end); conns[i] = nil end
    pcall(function() unlockCharacter() end)
    pcall(function() sg:Destroy() end)
end

print("[YantoChopHub v4] Optimized Collect + FPS Booster Ready.")
