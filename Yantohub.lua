--[[ YANTO HUB v6 GALAXY — Chop a Tree and Grow an Egg
     Logic v5 FINAL (utuh) + UI Galaxy Edition (4 tab, drag, minimize)
     Fitur: Smart Farm, Multi-Zone, Auto Swing (3 method), Auto Dodge,
     Auto Train, Server Hopper (max 13), FPS Booster, Knockdown Safe,
     Forest Curtain Wait, Collect Optimized
     Eksekutor: Delta / Android & PC ]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoChopCleanup then pcall(env.__YantoChopCleanup) end
local alive = true
local conns = {}
local function track(c) table.insert(conns, c) return c end

--================================================================
-- KONSTANTA
--================================================================
local ZONE_LIST = {}
for i = 1, 25 do ZONE_LIST[#ZONE_LIST + 1] = "Zone" .. tostring(i) end

local selectedZoneStart = "Zone1"
local selectedZoneEnd = "Zone1"
local selectedCollectZone = "Zone1"

local smartFarmEnabled = false
local autoTreeEnabled = false
local collectFruitEnabled = false
local equipBestEnabled = false
local upgradeBaseEnabled = false
local upgradeTrainerEnabled = false
local autoDodgeEnabled = false
local fpsBoosterEnabled = false
local autoTrainEnabled = false

local isRunningSmartFarm = false
local isRunningAutoTree = false
local isRunningCollectFruit = false
local isRunningEquipBest = false
local isRunningUpgradeBase = false
local isRunningUpgradeTrainer = false
local isRunningAutoDodge = false
local isRunningAutoTrain = false

local lastChoppedTree = nil
local currentFarmZoneIndex = 1
local autoSwingActivated = false
local HOME_POS = nil
local TRAINING_POS = nil

local TWEEN_SPEED = 100
local LOOP_DELAY = 0.3
local PROMPT_RADIUS = 7
local RETURN_POS = Vector3.new(70, 3, 2)
local EQUIP_BEST_DELAY = 1.5
local UPGRADE_BASE_DELAY = 1.5
local UPGRADE_TRAINER_DELAY = 1.5
local ZONE1_FRUIT_NAME = "Apple"
local ARRIVE_DIST = 1
local MIN_MOVE_TIME = 0.08
local MAX_FRUITS_PER_TRIP = 5
local HOLD_PROMPT_FAST = 0.4
local HOLD_PROMPT_SLOW = 0.8
local BATCH_COLLECT_RADIUS = 15
local FRUIT_RECHECK_DELAY = 0.2
local SWING_INTERVAL = 0.35
local SWING_METHOD = 3

local DODGE_DISTANCE = 25
local DODGE_COOLDOWN = 3
local HEALTH_DROP_THRESHOLD = 15
local ENEMY_DETECT_RADIUS = 12
local lastDodgeTime = 0
local lastHealth = 100
local isDodging = false

local FPS_CAP = 30
local savedSettings = {}

local SERVER_HOP_MAX_PLAYERS = 13
local isHopping = false
local KNOCKDOWN_WAIT = 2

--================================================================
-- UTIL DASAR (harus paling awal biar tidak nil-call)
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

local function getCharacterParts()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 then return nil, nil, nil end
    return char, hum, root
end

--================================================================
-- LOCK KARAKTER
--================================================================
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
        for p in pairs(lock.parts) do
            if p.Parent then p.CanCollide = false end
        end
    end)
end

local function unlockCharacter()
    lock.count = math.max(0, lock.count - 1)
    if lock.count > 0 then return end
    if lock.conn then lock.conn:Disconnect(); lock.conn = nil end
    for p in pairs(lock.parts) do
        if p.Parent then p.CanCollide = true end
    end
    lock.parts = {}
    if lock.hum and lock.hum.Parent then lock.hum.PlatformStand = lock.prevPS end
    lock.hum = nil
end

--================================================================
-- FPS BOOSTER
--================================================================
local function enableFPSBooster()
    pcall(function()
        savedSettings.Brightness = Lighting.Brightness
        savedSettings.Ambient = Lighting.Ambient
        savedSettings.OutdoorAmbient = Lighting.OutdoorAmbient
        savedSettings.FogEnd = Lighting.FogEnd
        savedSettings.GlobalShadows = Lighting.GlobalShadows
        savedSettings.ShadowSoftness = Lighting.ShadowSoftness
    end)
    if type(setfpscap) == "function" then setfpscap(FPS_CAP) end
    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.ShadowSoftness = 0
        Lighting.Brightness = 2
        Lighting.Ambient = Color3.fromRGB(150, 150, 150)
        Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 150)
        Lighting.FogEnd = 100000
    end)
    pcall(function()
        savedSettings.Effects = {}
        for _, eff in ipairs(Lighting:GetChildren()) do
            if eff:IsA("PostEffect") then
                savedSettings.Effects[eff] = eff.Enabled
                eff.Enabled = false
            end
        end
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
    pcall(function()
        for i = 1, 10 do Stats.PerformanceStats.Graphics:Decrement() end
    end)
    pcall(function()
        savedSettings.Particles = {}
        for _, desc in ipairs(Workspace:GetDescendants()) do
            if desc:IsA("ParticleEmitter") or desc:IsA("Fire")
                or desc:IsA("Smoke") or desc:IsA("Sparkles") then
                savedSettings.Particles[desc] = desc.Enabled
                desc.Enabled = false
            end
        end
        track(Workspace.DescendantAdded:Connect(function(d)
            if not fpsBoosterEnabled then return end
            if d:IsA("ParticleEmitter") or d:IsA("Fire")
                or d:IsA("Smoke") or d:IsA("Sparkles") then
                task.defer(function() if d.Parent then d.Enabled = false end end)
            end
        end))
    end)
end

local function disableFPSBooster()
    if type(setfpscap) == "function" then setfpscap(0) end
    pcall(function()
        if savedSettings.Brightness then Lighting.Brightness = savedSettings.Brightness end
        if savedSettings.Ambient then Lighting.Ambient = savedSettings.Ambient end
        if savedSettings.OutdoorAmbient then Lighting.OutdoorAmbient = savedSettings.OutdoorAmbient end
        if savedSettings.GlobalShadows ~= nil then Lighting.GlobalShadows = savedSettings.GlobalShadows end
        if savedSettings.ShadowSoftness then Lighting.ShadowSoftness = savedSettings.ShadowSoftness end
        if savedSettings.FogEnd then Lighting.FogEnd = savedSettings.FogEnd end
    end)
    pcall(function()
        if savedSettings.Effects then
            for eff, was in pairs(savedSettings.Effects) do
                if eff.Parent then eff.Enabled = was end
            end
        end
    end)
    pcall(function()
        if savedSettings.Particles then
            for part, was in pairs(savedSettings.Particles) do
                if part.Parent then part.Enabled = was end
            end
        end
    end)
    pcall(function()
        for i = 1, 10 do Stats.PerformanceStats.Graphics:Increment() end
    end)
    savedSettings = {}
end

--================================================================
-- AUTO SWING (3 METHOD)
--================================================================
local function getEquippedTool()
    local char = LocalPlayer.Character
    if not char then return nil end
    for _, item in ipairs(char:GetChildren()) do
        if item:IsA("Tool") then return item end
    end
    return nil
end

local function activateGameAutoSwing()
    if autoSwingActivated then return true end
    local char = LocalPlayer.Character
    if not char then return false end
    for _, desc in ipairs(Workspace:GetDescendants()) do
        if desc:IsA("ProximityPrompt") then
            local combined = string.lower((desc.ObjectText or "") .. " " .. (desc.ActionText or ""))
            if combined:find("ayun") or combined:find("swing") or combined:find("otomatis")
                or combined:find("auto") or combined:find("mulai") or combined:find("start") then
                pcall(function()
                    if type(fireproximityprompt) == "function" then
                        fireproximityprompt(desc)
                    else
                        desc:InputHoldBegin(); task.wait(0.1); desc:InputHoldEnd()
                    end
                end)
                autoSwingActivated = true
                return true
            end
        end
    end
    return false
end

local function swingToolActivate()
    local tool = getEquippedTool()
    if tool then
        pcall(function() tool:Activate() end)
        return true
    end
    return false
end

local function performSwing()
    if SWING_METHOD == 1 then
        if not autoSwingActivated then activateGameAutoSwing() end
    elseif SWING_METHOD == 2 then
        swingToolActivate()
    elseif SWING_METHOD == 3 then
        if not autoSwingActivated then activateGameAutoSwing() end
        swingToolActivate()
    end
end

--================================================================
-- KNOCKDOWN SAFE
--================================================================
local function waitForStandUp()
    local char, hum, root = getCharacterParts()
    if not hum then return end
    local waitTime = 0
    while alive and waitTime < KNOCKDOWN_WAIT do
        char, hum, root = getCharacterParts()
        if not hum then break end
        if hum.FloorMaterial == Enum.Material.Air and root then
            task.wait(0.2)
            waitTime = waitTime + 0.2
        else
            break
        end
    end
    task.wait(0.3)
end

--================================================================
-- FOREST CURTAIN
--================================================================
local function isForestCurtainActive()
    local lobby = Workspace:FindFirstChild("Lobby")
    if not lobby then return false end
    for _, child in ipairs(lobby:GetChildren()) do
        local lower = string.lower(child.Name)
        if lower:find("curtain") or lower:find("barrier") or lower:find("forest") then
            if child:IsA("Model") or child:IsA("BasePart") then
                local cf = getObjectCFrame(child)
                if cf then
                    local _, _, myRoot = getCharacterParts()
                    if myRoot and (cf.Position - myRoot.Position).Magnitude < 20 then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function waitForestCurtain()
    local waitTime = 0
    while alive and isForestCurtainActive() and waitTime < 30 do
        task.wait(1)
        waitTime = waitTime + 1
    end
end

--================================================================
-- DETECT POSISI
--================================================================
local function detectHomePosition()
    local searchPaths = {
        {"Lobby","Home"},{"Lobby","Base"},{"Lobby","Spawn"},{"Lobby","Plot"},
        {"Lobby","PlayerPlot"},{"Lobby","EggStands"},{"Lobby","Pen"},
        {"Home"},{"Base"},{"Spawn"},
    }
    for _, pathParts in ipairs(searchPaths) do
        local obj = Workspace
        for _, partName in ipairs(pathParts) do
            obj = obj and obj:FindFirstChild(partName)
        end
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

local function detectTrainingPad()
    local lobby = Workspace:FindFirstChild("Lobby")
    if not lobby then return nil end
    for _, child in ipairs(lobby:GetChildren()) do
        local lower = string.lower(child.Name)
        if lower:find("train") or lower:find("barrel") or lower:find("stump")
            or lower:find("pelatih") or lower:find("pad") then
            local cf = getObjectCFrame(child)
            if cf then return cf.Position end
        end
    end
    for _, desc in ipairs(lobby:GetDescendants()) do
        if desc:IsA("ProximityPrompt") then
            local combined = string.lower((desc.ObjectText or "") .. " " .. (desc.ActionText or ""))
            if combined:find("train") or combined:find("pelatih") or combined:find("strength")
                or combined:find("kekuatan") or combined:find("tingkat") then
                local wp = nil
                if desc.Adornee and desc.Adornee:IsA("BasePart") then
                    wp = desc.Adornee.Position
                elseif desc.Parent and desc.Parent:IsA("BasePart") then
                    wp = desc.Parent.Position
                end
                if wp then return wp end
            end
        end
    end
    return nil
end

--================================================================
-- VALIDASI MODEL POHON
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

local function pickRandomTreeModel(zoneName, excludeModel)
    local treesFolder = getTreesFolder(zoneName)
    if not treesFolder then return nil end
    local otherCandidates, fallbackCandidates = {}, {}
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
-- DETEKSI BUAH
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
                fruits[#fruits + 1] = { model = child, cf = cf, dist = (cf.Position - myPos).Magnitude }
            end
        end
    end
    table.sort(fruits, function(a, b) return a.dist < b.dist end)
    return fruits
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
-- GERAKAN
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
    local done, cancelled = false, false
    local completedConn = tween.Completed:Connect(function() done = true end)
    lockCharacter()
    local stepConn = RunService.Heartbeat:Connect(function()
        local _, _, r = getCharacterParts()
        if not r or (shouldContinueFn and not shouldContinueFn()) then
            cancelled = true; tween:Cancel(); return
        end
        r.CFrame = CFrame.new(startPos:Lerp(goalCF.Position, alpha.Value)) * rot
        r.AssemblyLinearVelocity = Vector3.zero
        r.AssemblyAngularVelocity = Vector3.zero
    end)
    tween:Play()
    while not done do RunService.Heartbeat:Wait() end
    stepConn:Disconnect(); completedConn:Disconnect(); alpha:Destroy()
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

local function holdAndSwing(getCF, continueFn)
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
    local lastSwingTime = 0
    while continueFn() do
        task.wait(0.1)
        local cf = getCF()
        if cf then pos = cf.Position end
        if tick() - lastSwingTime >= SWING_INTERVAL then
            performSwing()
            lastSwingTime = tick()
        end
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
            prompt:InputHoldBegin(); task.wait(math.max(prompt.HoldDuration, 0.05)); prompt:InputHoldEnd()
        end
    end)
end

local function triggerNearbyPrompts(centerPos, fruitModel, radius)
    local groundFruits = Workspace:FindFirstChild("GroundFruits")
    local searchRoots = {}
    if fruitModel and fruitModel.Parent then searchRoots[#searchRoots + 1] = fruitModel end
    if groundFruits then searchRoots[#searchRoots + 1] = groundFruits end
    for _, rootObj in ipairs(searchRoots) do
        for _, desc in ipairs(rootObj:GetDescendants()) do
            if desc:IsA("ProximityPrompt") and desc.Enabled then
                local pPos = getPromptWorldPosition(desc)
                local _, _, r = getCharacterParts()
                local refPos = centerPos or (r and r.Position)
                if pPos and refPos and (pPos - refPos).Magnitude <= radius then
                    triggerSinglePrompt(desc)
                end
            end
        end
    end
end

local function triggerHomePrompts(homePos, radius)
    if not homePos then return end
    local areas = {}
    local lobby = Workspace:FindFirstChild("Lobby")
    if lobby then areas[#areas + 1] = lobby end
    areas[#areas + 1] = Workspace
    for _, area in ipairs(areas) do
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

local function triggerTrainingPrompt(trainPos, radius)
    if not trainPos then return end
    local lobby = Workspace:FindFirstChild("Lobby")
    if not lobby then return end
    for _, desc in ipairs(lobby:GetDescendants()) do
        if desc:IsA("ProximityPrompt") and desc.Enabled then
            local pPos = getPromptWorldPosition(desc)
            if pPos and (pPos - trainPos).Magnitude <= radius then
                triggerSinglePrompt(desc)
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
-- AUTO DODGE PVP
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
    if fromPos then
        dodgeDir = (root.Position - fromPos).Unit
    else
        dodgeDir = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5).Unit
    end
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
                waitForStandUp()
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
                        if toMe:Dot(enemyLook) > 0.3 then
                            dodgeAway(enemyRoot.Position)
                            waitForStandUp()
                        end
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
-- AUTO TRAIN
--================================================================
local function runAutoTrainLoop()
    if isRunningAutoTrain then return end
    isRunningAutoTrain = true
    if not TRAINING_POS then TRAINING_POS = detectTrainingPad() end
    while alive and autoTrainEnabled and not TRAINING_POS do
        TRAINING_POS = detectTrainingPad()
        task.wait(5)
    end
    if not TRAINING_POS then isRunningAutoTrain = false; return end
    local trainCF = CFrame.new(TRAINING_POS)
    tweenToCFrameOnce(trainCF, function() return alive and autoTrainEnabled end)
    while alive and autoTrainEnabled do
        triggerTrainingPrompt(TRAINING_POS, 10)
        task.wait(1)
    end
    isRunningAutoTrain = false
end

--================================================================
-- SERVER HOPPER (MAX 13)
--================================================================
local function getServerList()
    local placeId = game.PlaceId
    local servers = {}
    local cursor = ""
    for page = 1, 3 do
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100&cursor=%s",
            placeId, cursor)
        local ok, result = pcall(function()
            return HttpService:JSONDecode(game:HttpGet(url))
        end)
        if ok and result and result.data then
            for _, srv in ipairs(result.data) do
                if srv.playing and srv.maxPlayers then
                    servers[#servers + 1] = { id = srv.id, playing = srv.playing, maxPlayers = srv.maxPlayers }
                end
            end
            cursor = result.nextPageCursor or ""
            if cursor == "" then break end
        else
            break
        end
    end
    return servers
end

local function hopToBestServer()
    if isHopping then return end
    isHopping = true
    local servers = getServerList()
    if #servers == 0 then isHopping = false; return end
    local candidates = {}
    for _, srv in ipairs(servers) do
        if srv.playing <= SERVER_HOP_MAX_PLAYERS and srv.id ~= game.JobId then
            candidates[#candidates + 1] = srv
        end
    end
    if #candidates == 0 then
        table.sort(servers, function(a, b) return a.playing < b.playing end)
        for _, srv in ipairs(servers) do
            if srv.id ~= game.JobId then candidates[#candidates + 1] = srv; break end
        end
    end
    if #candidates > 0 then
        local chosen = candidates[math.random(1, #candidates)]
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, chosen.id, LocalPlayer)
        end)
    end
    isHopping = false
end

--================================================================
-- HELPERS
--================================================================
local function getZoneIndex(zoneName)
    for i, z in ipairs(ZONE_LIST) do
        if z == zoneName then return i end
    end
    return 1
end

local function shouldCollectFirst()
    local _, _, myRoot = getCharacterParts()
    if not myRoot then return false end
    local myPos = myRoot.Position
    local fruits = getAllFruitsSorted(selectedCollectZone)
    local fruitDist = (#fruits > 0) and fruits[1].dist or math.huge
    local startIdx = getZoneIndex(selectedZoneStart)
    local endIdx = getZoneIndex(selectedZoneEnd)
    if startIdx > endIdx then startIdx, endIdx = endIdx, startIdx end
    local treeDist = math.huge
    for i = startIdx, endIdx do
        local tf = getTreesFolder(ZONE_LIST[i])
        if tf then
            for _, ch in ipairs(tf:GetChildren()) do
                if isValidTreeModel(ch, ZONE_LIST[i]) then
                    local cf = getObjectCFrame(ch)
                    if cf then
                        local d = (cf.Position - myPos).Magnitude
                        if d < treeDist then treeDist = d end
                    end
                end
            end
        end
    end
    return fruitDist < treeDist
end

--================================================================
-- COLLECT SINGLE FRUIT
--================================================================
local function collectSingleFruit(fruitEntry, collectZone)
    local fruit = fruitEntry.model
    local fruitCF = fruitEntry.cf
    if not fruit.Parent then return false end
    local approachCF = fruitCF * CFrame.new(0, 2, 2)
    local arrived = tweenToCFrameOnce(approachCF, function()
        return alive and (smartFarmEnabled or collectFruitEnabled)
            and fruit.Parent ~= nil
            and isValidFruitModel(fruit, collectZone)
    end)
    if not arrived or not fruit.Parent then return false end
    local _, _, r = getCharacterParts()
    triggerNearbyPrompts(r and r.Position, fruit, PROMPT_RADIUS)
    local holdTime = hasFastPrompt and HOLD_PROMPT_FAST or HOLD_PROMPT_SLOW
    local tStart = os.clock()
    holdAt(
        function() return approachCF end,
        function()
            if not (smartFarmEnabled or collectFruitEnabled) then return false end
            if not fruit.Parent then return false end
            if os.clock() - tStart >= holdTime then return false end
            local _, _, rr = getCharacterParts()
            triggerNearbyPrompts(rr and rr.Position, fruit, PROMPT_RADIUS)
            return true
        end
    )
    task.wait(FRUIT_RECHECK_DELAY)
    return true
end

--================================================================
-- SMART FARM LOOP
--================================================================
local function runSmartFarmLoop()
    if isRunningSmartFarm then return end
    isRunningSmartFarm = true
    if not HOME_POS then HOME_POS = detectHomePosition() end
    if not TRAINING_POS then TRAINING_POS = detectTrainingPad() end
    activateGameAutoSwing()
    local startIdx = getZoneIndex(selectedZoneStart)
    local endIdx = getZoneIndex(selectedZoneEnd)
    if startIdx > endIdx then startIdx, endIdx = endIdx, startIdx end
    currentFarmZoneIndex = startIdx
    while alive and smartFarmEnabled do
        if isForestCurtainActive() then waitForestCurtain() end
        local doCollectFirst = shouldCollectFirst()
        if doCollectFirst then
            local allFruits = getAllFruitsSorted(selectedCollectZone)
            local collected = 0
            for i = 1, math.min(MAX_FRUITS_PER_TRIP, #allFruits) do
                if not smartFarmEnabled then break end
                local entry = allFruits[i]
                if not entry or not entry.model.Parent then continue end
                if collectSingleFruit(entry, selectedCollectZone) then collected = collected + 1 end
                if i < #allFruits then
                    local nextEntry = allFruits[i + 1]
                    if nextEntry and nextEntry.model.Parent then
                        local _, _, mr = getCharacterParts()
                        if mr and (nextEntry.cf.Position - mr.Position).Magnitude <= BATCH_COLLECT_RADIUS then
                            task.wait(0.1)
                        else
                            break
                        end
                    end
                end
            end
            if collected > 0 then
                local homeCF = CFrame.new(HOME_POS or RETURN_POS)
                tweenToCFrameOnce(homeCF, function() return alive and smartFarmEnabled end)
                task.wait(0.2)
                triggerHomePrompts(HOME_POS or RETURN_POS, 15)
                task.wait(0.3)
                triggerHomePrompts(HOME_POS or RETURN_POS, 15)
                task.wait(0.2)
            end
        else
            local activeZone = ZONE_LIST[currentFarmZoneIndex]
            if not activeZone then
                currentFarmZoneIndex = startIdx
                activeZone = ZONE_LIST[currentFarmZoneIndex]
            end
            local targetTree = pickRandomTreeModel(activeZone, lastChoppedTree)
            if targetTree then
                local destCF = getModelTargetCFrame(targetTree)
                if destCF then
                    tweenToCFrameOnce(destCF, function()
                        return alive and smartFarmEnabled and isValidTreeModel(targetTree, activeZone)
                    end)
                    holdAndSwing(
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
        end
        if TRAINING_POS and smartFarmEnabled then
            local _, _, mr = getCharacterParts()
            if mr and (TRAINING_POS - mr.Position).Magnitude <= 50 then
                local trainCF = CFrame.new(TRAINING_POS)
                tweenToCFrameOnce(trainCF, function() return alive and smartFarmEnabled end)
                triggerTrainingPrompt(TRAINING_POS, 10)
                task.wait(0.5)
            end
        end
        task.wait(LOOP_DELAY)
    end
    isRunningSmartFarm = false
end

--================================================================
-- MANUAL LOOPS
--================================================================
local function runAutoTreeLoop()
    if isRunningAutoTree then return end
    isRunningAutoTree = true
    activateGameAutoSwing()
    local startIdx = getZoneIndex(selectedZoneStart)
    local endIdx = getZoneIndex(selectedZoneEnd)
    if startIdx > endIdx then startIdx, endIdx = endIdx, startIdx end
    currentFarmZoneIndex = startIdx
    while alive and autoTreeEnabled do
        local activeZone = ZONE_LIST[currentFarmZoneIndex]
        if not activeZone then
            currentFarmZoneIndex = startIdx
            activeZone = ZONE_LIST[currentFarmZoneIndex]
        end
        local targetTree = pickRandomTreeModel(activeZone, lastChoppedTree)
        if targetTree then
            local destCF = getModelTargetCFrame(targetTree)
            if destCF then
                tweenToCFrameOnce(destCF, function()
                    return alive and autoTreeEnabled and isValidTreeModel(targetTree, activeZone)
                end)
                holdAndSwing(
                    function() return getModelTargetCFrame(targetTree) end,
                    function() return autoTreeEnabled and isValidTreeModel(targetTree, activeZone) end
                )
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

local function runCollectFruitLoop()
    if isRunningCollectFruit then return end
    isRunningCollectFruit = true
    if not HOME_POS then HOME_POS = detectHomePosition() end
    while alive and collectFruitEnabled do
        local allFruits = getAllFruitsSorted(selectedCollectZone)
        if #allFruits > 0 then
            local _, _, startRoot = getCharacterParts()
            local lookVec = startRoot and startRoot.CFrame.LookVector or Vector3.new(0, 0, -1)
            local returnCF = CFrame.lookAt(HOME_POS or RETURN_POS, (HOME_POS or RETURN_POS) + lookVec)
            for i = 1, math.min(MAX_FRUITS_PER_TRIP, #allFruits) do
                if not collectFruitEnabled then break end
                local entry = allFruits[i]
                if not entry or not entry.model.Parent then continue end
                collectSingleFruit(entry, selectedCollectZone)
                if i < #allFruits then
                    local nextEntry = allFruits[i + 1]
                    if nextEntry and nextEntry.model.Parent then
                        local _, _, mr = getCharacterParts()
                        if mr and (nextEntry.cf.Position - mr.Position).Magnitude <= BATCH_COLLECT_RADIUS then
                            task.wait(0.1)
                        else
                            break
                        end
                    end
                end
            end
            if collectFruitEnabled then
                tweenToCFrameOnce(returnCF, function() return collectFruitEnabled end)
            end
        end
        task.wait(LOOP_DELAY)
    end
    isRunningCollectFruit = false
end

local function interruptibleWait(getEnabled, delaySec)
    local elapsed = 0
    while getEnabled() and elapsed < delaySec do
        local step = math.min(0.15, delaySec - elapsed)
        task.wait(step)
        elapsed = elapsed + step
    end
end

local function runEquipBestLoop()
    if isRunningEquipBest then return end
    isRunningEquipBest = true
    while alive and equipBestEnabled do
        fireEggGameRemote("EquipBestPets")
        interruptibleWait(function() return equipBestEnabled end, EQUIP_BEST_DELAY)
    end
    isRunningEquipBest = false
end

local function runUpgradeBaseLoop()
    if isRunningUpgradeBase then return end
    isRunningUpgradeBase = true
    while alive and upgradeBaseEnabled do
        fireEggGameRemote("UpgradePen")
        interruptibleWait(function() return upgradeBaseEnabled end, UPGRADE_BASE_DELAY)
    end
    isRunningUpgradeBase = false
end

local function runUpgradeTrainerLoop()
    if isRunningUpgradeTrainer then return end
    isRunningUpgradeTrainer = true
    while alive and upgradeTrainerEnabled do
        fireEggGameRemote("TrainUpgrade")
        interruptibleWait(function() return upgradeTrainerEnabled end, UPGRADE_TRAINER_DELAY)
    end
    isRunningUpgradeTrainer = false
end

--================================================================
-- UI — YANTOHUB GALAXY EDITION
-- (hanya visual + wiring ke logic di atas; logic tidak diubah)
--================================================================
local PARENT
do
    local ok, h = pcall(function() return gethui and gethui() end)
    if ok and h then
        PARENT = h
    else
        local ok2, cg = pcall(function() return game:GetService("CoreGui") end)
        PARENT = (ok2 and cg) or LocalPlayer:WaitForChild("PlayerGui")
    end
end
pcall(function()
    local old = PARENT:FindFirstChild("YantoHubGalaxy")
    if old then old:Destroy() end
end)

local GC = {
    bg    = Color3.fromRGB(3, 10, 7),
    panel = Color3.fromRGB(6, 24, 16),
    dim   = Color3.fromRGB(12, 40, 28),
    line  = Color3.fromRGB(16, 185, 129),
    neon  = Color3.fromRGB(57, 255, 136),
    text  = Color3.fromRGB(220, 255, 235),
    sub   = Color3.fromRGB(130, 170, 150),
    off   = Color3.fromRGB(34, 52, 44),
    bad   = Color3.fromRGB(255, 82, 96),
}

local function new(class, props, parent)
    local i = Instance.new(class)
    for k, v in pairs(props or {}) do i[k] = v end
    if parent then i.Parent = parent end
    return i
end
local function corner(i, r) return new("UICorner", { CornerRadius = UDim.new(0, r) }, i) end
local function stroke(i, col, th, tr)
    return new("UIStroke", {
        Color = col, Thickness = th or 1, Transparency = tr or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, i)
end
local function tw(i, t, props)
    TweenService:Create(i, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

local uiConns = {}
local uiAlive = true
local function u(c) uiConns[#uiConns + 1] = c return c end

-- State mirror untuk UI
local OPT = {
    smartFarm = false, autoChop = false, collectFruit = false,
    equipBest = false, upgradeBase = false, upgradeTrainer = false,
    autoDodge = false, autoTrain = false, fps = false,
    speed = 100, zoneStart = "Zone1", zoneEnd = "Zone1", collectZone = "Zone1",
}
local Syncers = {}
local OPT_HANDLERS = {}
local refreshStatus = function() end

local function addSync(key, f)
    Syncers[key] = Syncers[key] or {}
    table.insert(Syncers[key], f)
end
local function getOpt(key, fallback)
    local v = OPT[key]
    if v == nil then return fallback end
    return v
end
local function setOpt(key, val)
    OPT[key] = val
    for _, f in ipairs(Syncers[key] or {}) do pcall(f, val) end
    local h = OPT_HANDLERS[key]
    if h then task.spawn(function() pcall(h, val) end) end
    pcall(refreshStatus)
end

-- Wiring UI -> logic asli
OPT_HANDLERS.smartFarm = function(v) smartFarmEnabled = v; if v and not isRunningSmartFarm then task.spawn(runSmartFarmLoop) end end
OPT_HANDLERS.autoChop = function(v) autoTreeEnabled = v; if v and not isRunningAutoTree then task.spawn(runAutoTreeLoop) end end
OPT_HANDLERS.collectFruit = function(v) collectFruitEnabled = v; if v and not isRunningCollectFruit then task.spawn(runCollectFruitLoop) end end
OPT_HANDLERS.equipBest = function(v) equipBestEnabled = v; if v and not isRunningEquipBest then task.spawn(runEquipBestLoop) end end
OPT_HANDLERS.upgradeBase = function(v) upgradeBaseEnabled = v; if v and not isRunningUpgradeBase then task.spawn(runUpgradeBaseLoop) end end
OPT_HANDLERS.upgradeTrainer = function(v) upgradeTrainerEnabled = v; if v and not isRunningUpgradeTrainer then task.spawn(runUpgradeTrainerLoop) end end
OPT_HANDLERS.autoDodge = function(v) autoDodgeEnabled = v; if v and not isRunningAutoDodge then task.spawn(runAutoDodgeLoop) end end
OPT_HANDLERS.autoTrain = function(v) autoTrainEnabled = v; if v and not isRunningAutoTrain then task.spawn(runAutoTrainLoop) end end
OPT_HANDLERS.fps = function(v) fpsBoosterEnabled = v; if v then enableFPSBooster() else disableFPSBooster() end end
OPT_HANDLERS.speed = function(v) TWEEN_SPEED = tonumber(v) or TWEEN_SPEED end
OPT_HANDLERS.zoneStart = function(v) selectedZoneStart = v; lastChoppedTree = nil; currentFarmZoneIndex = getZoneIndex(v) end
OPT_HANDLERS.zoneEnd = function(v) selectedZoneEnd = v end
OPT_HANDLERS.collectZone = function(v) selectedCollectZone = v end

--========== SCREEN GUI ==========
local Gui = new("ScreenGui", {
    Name = "YantoHubGalaxy", ResetOnSpawn = false, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
})
if not pcall(function() Gui.Parent = PARENT end) then
    Gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local cam = Workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(800, 400)
local W = math.clamp(vp.X - 24, 300, 440)
local H = math.clamp(vp.Y - 24, 300, 400)

local Main = new("Frame", {
    Name = "Main", AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, H),
    BackgroundColor3 = GC.bg, BackgroundTransparency = 0.87,
    BorderSizePixel = 0, ClipsDescendants = true,
}, Gui)
corner(Main, 16)
stroke(Main, GC.line, 1.2, 0.35)
local scaleUI = new("UIScale", { Scale = 0.92 }, Main)

--========== GALAXY LAYER ==========
local Galaxy = new("Frame", {
    Name = "Galaxy", Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = 1,
}, Main)
corner(Galaxy, 16)

local function nebula(x, y, size, col, tr, rot)
    local f = new("Frame", {
        Position = UDim2.fromScale(x, y), Size = UDim2.fromOffset(size, size),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = col, BackgroundTransparency = tr,
        BorderSizePixel = 0, ZIndex = 1,
    }, Galaxy)
    corner(f, size)
    new("UIGradient", {
        Rotation = rot,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, f)
    return f
end
local nbList = {
    nebula(0.15, 0.20, 280, Color3.fromRGB(16, 185, 129), 0.80, 45),
    nebula(0.85, 0.75, 320, Color3.fromRGB(4, 90, 55), 0.78, 200),
    nebula(0.55, 0.45, 200, Color3.fromRGB(57, 255, 136), 0.90, 120),
}
for _, n in ipairs(nbList) do
    local p = n.Position
    TweenService:Create(n, TweenInfo.new(9 + math.random() * 5, Enum.EasingStyle.Sine,
        Enum.EasingDirection.InOut, -1, true),
        { Position = UDim2.fromScale(p.X.Scale + 0.06, p.Y.Scale - 0.06) }):Play()
end

local rng = Random.new(77)
for _ = 1, 48 do
    local s = rng:NextInteger(1, 2)
    local star = new("Frame", {
        Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber()),
        Size = UDim2.fromOffset(s, s), BorderSizePixel = 0, ZIndex = 2,
        BackgroundColor3 = (rng:NextNumber() > 0.6) and GC.neon or Color3.fromRGB(210, 255, 225),
        BackgroundTransparency = rng:NextNumber(0.35, 0.8),
    }, Galaxy)
    corner(star, 2)
    TweenService:Create(star, TweenInfo.new(rng:NextNumber(1.2, 3.5), Enum.EasingStyle.Sine,
        Enum.EasingDirection.InOut, -1, true), { BackgroundTransparency = 0.95 }):Play()
end

--========== HEADER ==========
local Header = new("Frame", {
    Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, ZIndex = 5,
}, Main)
new("TextLabel", {
    BackgroundTransparency = 1, Position = UDim2.new(0, 14, 0, 0),
    Size = UDim2.new(1, -70, 1, 0), Font = Enum.Font.GothamBold, TextSize = 16,
    Text = "✦ YantoHub — Galaxy Edition", TextColor3 = GC.neon,
    TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 6,
}, Header)

local MinBtn = new("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
    Size = UDim2.fromOffset(32, 28), BackgroundColor3 = GC.dim, BackgroundTransparency = 0.3,
    Text = "—", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = GC.text,
    AutoButtonColor = false, ZIndex = 7,
}, Header)
corner(MinBtn, 8); stroke(MinBtn, GC.line, 1, 0.5)

new("Frame", {
    Position = UDim2.new(0, 12, 1, -1), Size = UDim2.new(1, -24, 0, 1),
    BackgroundColor3 = GC.line, BackgroundTransparency = 0.6, BorderSizePixel = 0, ZIndex = 5,
}, Header)

local Mini = new("TextButton", {
    Position = UDim2.new(0, 12, 0.5, -24), Size = UDim2.fromOffset(48, 48),
    BackgroundColor3 = GC.bg, BackgroundTransparency = 0.25, Text = "Y",
    Font = Enum.Font.GothamBlack, TextSize = 22, TextColor3 = GC.neon,
    AutoButtonColor = false, Visible = false, ZIndex = 20,
}, Gui)
corner(Mini, 24); stroke(Mini, GC.neon, 1.5, 0.2)

local function showMain(v)
    if v then
        Main.Visible = true; Mini.Visible = false
        scaleUI.Scale = 0.92; tw(scaleUI, 0.18, { Scale = 1 })
    else
        Main.Visible = false; Mini.Visible = true
    end
end
u(MinBtn.Activated:Connect(function() showMain(false) end))
u(Mini.Activated:Connect(function() showMain(true) end))

--========== DRAG PANEL ==========
do
    local dragging, dStart, sPos = false, nil, nil
    u(Header.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dStart = i.Position; sPos = Main.Position
        end
    end))
    u(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement
        or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - dStart
            Main.Position = UDim2.new(sPos.X.Scale, sPos.X.Offset + d.X,
                                      sPos.Y.Scale, sPos.Y.Offset + d.Y)
        end
    end))
    u(UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end))
end

--========== TAB & PAGES ==========
local TabBar = new("Frame", {
    Position = UDim2.new(0, 8, 0, 46), Size = UDim2.new(1, -16, 0, 34),
    BackgroundTransparency = 1, ZIndex = 5,
}, Main)
new("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, TabBar)

local Content = new("Frame", {
    Position = UDim2.new(0, 8, 0, 86), Size = UDim2.new(1, -16, 1, -94),
    BackgroundTransparency = 1, ZIndex = 5,
}, Main)

local Pages, TabBtns = {}, {}
local function makePage(name)
    local p = new("ScrollingFrame", {
        Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
        BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = GC.line,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false, ZIndex = 5,
    }, Content)
    new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, p)
    new("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, p)
    Pages[name] = p
    return p
end
local function selectTab(name)
    for n, p in pairs(Pages) do p.Visible = (n == name) end
    for n, b in pairs(TabBtns) do
        local on = (n == name)
        tw(b, 0.15, { BackgroundTransparency = on and 0.35 or 0.7 })
        b.TextColor3 = on and GC.neon or GC.sub
        b.UIStroke.Transparency = on and 0.1 or 0.7
    end
end
local function makeTab(name, icon, order)
    local b = new("TextButton", {
        Size = UDim2.new(0.25, -5, 1, 0), LayoutOrder = order,
        BackgroundColor3 = GC.panel, BackgroundTransparency = 0.7,
        Text = icon .. " " .. name, Font = Enum.Font.GothamBold, TextSize = 12,
        TextColor3 = GC.sub, AutoButtonColor = false, ZIndex = 6,
    }, TabBar)
    corner(b, 9); stroke(b, GC.line, 1, 0.7)
    b.Activated:Connect(function() selectTab(name) end)
    TabBtns[name] = b
end

local PMain = makePage("Main")
local PFarm = makePage("Farming")
local PColl = makePage("Collection")
local PSet  = makePage("Settings")
makeTab("Main", "🏠", 1)
makeTab("Farming", "🌲", 2)
makeTab("Collection", "🍎", 3)
makeTab("Settings", "⚙️", 4)

--========== KOMPONEN ==========
local function Section(page, text)
    new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Text = text:upper(),
        Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = GC.line,
        TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 6,
    }, page)
end

local function Toggle(page, label, key)
    local row = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = GC.panel, BackgroundTransparency = 0.4,
        Text = "", AutoButtonColor = false, ZIndex = 6,
    }, page)
    corner(row, 10); stroke(row, GC.line, 1, 0.65)
    new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -110, 1, 0), Text = label, Font = Enum.Font.GothamMedium,
        TextSize = 14, TextColor3 = GC.text, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 7,
    }, row)
    local st = new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.new(1, -100, 0, 0),
        Size = UDim2.fromOffset(34, 40), Font = Enum.Font.GothamBold, TextSize = 11,
        Text = "OFF", TextColor3 = GC.sub, ZIndex = 7,
    }, row)
    local sw = new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(44, 22), BackgroundColor3 = GC.off, ZIndex = 7,
    }, row)
    corner(sw, 11)
    local swStroke = stroke(sw, GC.line, 1, 0.7)
    local knob = new("Frame", {
        Position = UDim2.new(0, 3, 0.5, -8), Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = Color3.fromRGB(235, 255, 242), ZIndex = 8,
    }, sw)
    corner(knob, 8)
    local function apply(v)
        v = v and true or false
        tw(sw, 0.15, { BackgroundColor3 = v and GC.line or GC.off })
        tw(knob, 0.15, { Position = v and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8) })
        swStroke.Color = v and GC.neon or GC.line
        swStroke.Transparency = v and 0.1 or 0.7
        st.Text = v and "ON" or "OFF"
        st.TextColor3 = v and GC.neon or GC.sub
    end
    addSync(key, apply)
    apply(OPT[key])
    row.Activated:Connect(function() setOpt(key, not OPT[key]) end)
end

local function Dropdown(page, label, key, options, default)
    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, ZIndex = 6,
    }, page)
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, holder)
    local head = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = GC.panel, BackgroundTransparency = 0.4,
        Text = "", AutoButtonColor = false, LayoutOrder = 1, ZIndex = 6,
    }, holder)
    corner(head, 10); stroke(head, GC.line, 1, 0.65)
    new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(0.5, -12, 1, 0), Text = label, Font = Enum.Font.GothamMedium,
        TextSize = 14, TextColor3 = GC.text, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 7,
    }, head)
    local val = new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.new(0.5, 0, 0, 0),
        Size = UDim2.new(0.5, -30, 1, 0), Text = "", Font = Enum.Font.GothamBold,
        TextSize = 14, TextColor3 = GC.neon, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 7,
    }, head)
    local arrow = new("TextLabel", {
        BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -8, 0, 0), Size = UDim2.fromOffset(18, 40),
        Text = "▾", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = GC.line, ZIndex = 7,
    }, head)
    local listH = math.min(#options * 30 + 8, 124)
    local list = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, listH), BackgroundColor3 = GC.bg, BackgroundTransparency = 0.55,
        BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = GC.line,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = false, LayoutOrder = 2, ZIndex = 8,
    }, holder)
    corner(list, 10); stroke(list, GC.line, 1, 0.55)
    new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, list)
    new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
        PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, list)
    local optBtns = {}
    local function apply(v)
        v = v or default
        val.Text = tostring(v)
        for name, b in pairs(optBtns) do
            local on = (name == v)
            b.BackgroundTransparency = on and 0.45 or 1
            b.TextColor3 = on and GC.neon or GC.text
        end
    end
    for idx, name in ipairs(options) do
        local b = new("TextButton", {
            Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = GC.line, BackgroundTransparency = 1,
            Text = name, Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = GC.text,
            AutoButtonColor = false, LayoutOrder = idx, ZIndex = 9,
        }, list)
        corner(b, 7)
        b.Activated:Connect(function()
            setOpt(key, name)
            list.Visible = false; arrow.Text = "▾"
        end)
        optBtns[name] = b
    end
    addSync(key, apply)
    apply(getOpt(key, default))
    head.Activated:Connect(function()
        list.Visible = not list.Visible
        arrow.Text = list.Visible and "▴" or "▾"
    end)
end

local function Slider(page, label, key, min, max, step)
    step = step or 1
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 56), BackgroundColor3 = GC.panel, BackgroundTransparency = 0.4,
        ZIndex = 6,
    }, page)
    corner(row, 10); stroke(row, GC.line, 1, 0.65)
    new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 4),
        Size = UDim2.new(0.6, 0, 0, 22), Text = label, Font = Enum.Font.GothamMedium,
        TextSize = 14, TextColor3 = GC.text, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 7,
    }, row)
    local vl = new("TextLabel", {
        BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 0, 4), Size = UDim2.new(0.3, 0, 0, 22),
        Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = GC.neon,
        TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 7, Text = "",
    }, row)
    local trackBtn = new("TextButton", {
        Position = UDim2.new(0, 14, 0, 36), Size = UDim2.new(1, -28, 0, 8),
        BackgroundColor3 = GC.off, Text = "", AutoButtonColor = false, ZIndex = 7,
    }, row)
    corner(trackBtn, 4)
    local fill = new("Frame", {
        Size = UDim2.fromScale(0, 1), BackgroundColor3 = GC.line, BorderSizePixel = 0, ZIndex = 8,
    }, trackBtn)
    corner(fill, 4)
    new("UIGradient", { Color = ColorSequence.new(GC.line, GC.neon) }, fill)
    local knob = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5),
        Size = UDim2.fromOffset(18, 18), BackgroundColor3 = Color3.fromRGB(235, 255, 242), ZIndex = 9,
    }, trackBtn)
    corner(knob, 9); stroke(knob, GC.neon, 1.5, 0)
    local function apply(v)
        v = tonumber(v) or min
        local a = math.clamp((v - min) / (max - min), 0, 1)
        fill.Size = UDim2.fromScale(a, 1)
        knob.Position = UDim2.fromScale(a, 0.5)
        vl.Text = tostring(v)
    end
    addSync(key, apply)
    apply(getOpt(key, min))
    local dragging = false
    local function fromX(x)
        local a = math.clamp((x - trackBtn.AbsolutePosition.X) / trackBtn.AbsoluteSize.X, 0, 1)
        local raw = min + (max - min) * a
        local v = math.floor(raw / step + 0.5) * step
        if v ~= OPT[key] then setOpt(key, v) end
    end
    u(trackBtn.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            if row.Parent and row.Parent:IsA("ScrollingFrame") then row.Parent.ScrollingEnabled = false end
            fromX(i.Position.X)
        end
    end))
    u(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement
        or i.UserInputType == Enum.UserInputType.Touch) then fromX(i.Position.X) end
    end))
    u(UserInputService.InputEnded:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            if row.Parent and row.Parent:IsA("ScrollingFrame") then row.Parent.ScrollingEnabled = true end
        end
    end))
end

local function Button(page, label, callback)
    local b = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = GC.line, BackgroundTransparency = 0.55,
        Text = label, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = GC.text,
        AutoButtonColor = false, ZIndex = 6,
    }, page)
    corner(b, 10); stroke(b, GC.neon, 1, 0.4)
    b.Activated:Connect(function()
        tw(b, 0.08, { BackgroundTransparency = 0.25 })
        task.delay(0.1, function() tw(b, 0.15, { BackgroundTransparency = 0.55 }) end)
        task.spawn(pcall, callback)
    end)
    return b
end

--========== TAB: MAIN ==========
Section(PMain, "Status Fitur")
local chipsFrame = new("Frame", {
    Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1, ZIndex = 6,
}, PMain)
new("UIGridLayout", {
    CellSize = UDim2.new(0.3333, -5, 0, 28), CellPadding = UDim2.fromOffset(6, 6),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, chipsFrame)
local chips = {}
local chipDefs = {
    { "Smart", "smartFarm" }, { "Chop", "autoChop" }, { "Fruit", "collectFruit" },
    { "Equip", "equipBest" }, { "Base", "upgradeBase" }, { "Train", "upgradeTrainer" },
    { "Dodge", "autoDodge" }, { "ATrain", "autoTrain" }, { "FPS", "fps" },
}
for idx, d in ipairs(chipDefs) do
    local chip = new("Frame", {
        BackgroundColor3 = GC.panel, BackgroundTransparency = 0.4, LayoutOrder = idx, ZIndex = 6,
    }, chipsFrame)
    corner(chip, 8); stroke(chip, GC.line, 1, 0.7)
    local dot = new("Frame", {
        Position = UDim2.new(0, 8, 0.5, -4), Size = UDim2.fromOffset(8, 8),
        BackgroundColor3 = GC.off, ZIndex = 7,
    }, chip)
    corner(dot, 4)
    new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.new(0, 22, 0, 0),
        Size = UDim2.new(1, -24, 1, 0), Text = d[1], Font = Enum.Font.GothamMedium,
        TextSize = 12, TextColor3 = GC.text, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 7,
    }, chip)
    chips[d[2]] = dot
end

Section(PMain, "Kontrol Utama")
Toggle(PMain, "Smart Farm (All-in-One)", "smartFarm")
Toggle(PMain, "Auto Chop (Multi-Zone)", "autoChop")
Toggle(PMain, "Collect Fruit", "collectFruit")

Section(PMain, "Info")
local dbg = new("TextLabel", {
    Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundColor3 = GC.bg, BackgroundTransparency = 0.5, Font = Enum.Font.Code,
    TextSize = 11, TextColor3 = GC.sub, TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
    Text = "", ZIndex = 6,
}, PMain)
corner(dbg, 8); stroke(dbg, GC.line, 1, 0.75)
new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6),
    PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, dbg)

refreshStatus = function()
    for key, dot in pairs(chips) do
        dot.BackgroundColor3 = OPT[key] and GC.neon or GC.off
    end
    local cz = ZONE_LIST[currentFarmZoneIndex] or "?"
    local homeStr = HOME_POS and string.format("%.0f,%.0f,%.0f", HOME_POS.X, HOME_POS.Y, HOME_POS.Z) or "..."
    local trainStr = TRAINING_POS and "OK" or "scan"
    local fpsStr = "N/A"
    pcall(function() fpsStr = tostring(math.floor(Stats.PerformanceStats.Framerate:GetValue())) end)
    dbg.Text = string.format(
        "Range: %s → %s | Cur: %s\nCollect: %s | Fruits: %d\nSpeed: %d | FPS: %s\nHome: %s | Train: %s | Swing: %s",
        selectedZoneStart, selectedZoneEnd, cz, selectedCollectZone,
        countAvailableFruits(selectedCollectZone), TWEEN_SPEED, fpsStr,
        homeStr, trainStr, tostring(autoSwingActivated))
end

--========== TAB: FARMING ==========
Section(PFarm, "Zone & Kecepatan")
Dropdown(PFarm, "Zone Start", "zoneStart", ZONE_LIST, "Zone1")
Dropdown(PFarm, "Zone End", "zoneEnd", ZONE_LIST, "Zone1")
Slider(PFarm, "Tween Speed", "speed", 10, 100)

Section(PFarm, "Upgrade Otomatis")
Toggle(PFarm, "Equip Best Pets", "equipBest")
Toggle(PFarm, "Upgrade Base", "upgradeBase")
Toggle(PFarm, "Upgrade Trainer", "upgradeTrainer")

--========== TAB: COLLECTION ==========
Section(PColl, "Buah")
Dropdown(PColl, "Collect Zone", "collectZone", ZONE_LIST, "Zone1")
Toggle(PColl, "Collect Fruit", "collectFruit")

Section(PColl, "Training & Defense")
Toggle(PColl, "Auto Train (Strength)", "autoTrain")
Toggle(PColl, "Auto Dodge PvP", "autoDodge")

--========== TAB: SETTINGS ==========
Section(PSet, "Performa")
Toggle(PSet, "FPS Boost (Anti Panas)", "fps")

Section(PSet, "Server")
Button(PSet, "🌐 Hop Server (≤13 Players)", function() hopToBestServer() end)

Section(PSet, "Umum")
Button(PSet, "Matikan Semua Fitur", function()
    for _, k in ipairs({ "smartFarm", "autoChop", "collectFruit", "equipBest",
        "upgradeBase", "upgradeTrainer", "autoDodge", "autoTrain" }) do
        setOpt(k, false)
    end
end)
Button(PSet, "— Minimize Panel", function() showMain(false) end)
local unload = Button(PSet, "✕ Hapus UI (logic tetap jalan)", function()
    uiAlive = false
    for _, c in ipairs(uiConns) do pcall(function() c:Disconnect() end) end
    pcall(function() Gui:Destroy() end)
    print("[YantoHub] UI dihapus. Logic tetap aktif.")
end)
unload.BackgroundColor3 = GC.bad
stroke(unload, GC.bad, 1, 0.3)
new("TextLabel", {
    Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
    Text = "YantoHub Galaxy Edition v6\nGeser header untuk memindahkan panel",
    Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = GC.sub, TextWrapped = true, ZIndex = 6,
}, PSet)

--========== START UI ==========
refreshStatus()
task.spawn(function()
    while uiAlive do
        task.wait(1)
        if uiAlive then pcall(refreshStatus) end
    end
end)
selectTab("Main")
tw(scaleUI, 0.25, { Scale = 1 })

--================================================================
-- CLEANUP (re-execute aman)
--================================================================
env.__YantoChopCleanup = function()
    alive = false
    uiAlive = false
    pcall(function() disableFPSBooster() end)
    for _, c in ipairs(uiConns) do pcall(function() c:Disconnect() end) end
    for i = #conns, 1, -1 do
        pcall(function() conns[i]:Disconnect() end)
        conns[i] = nil
    end
    pcall(function() unlockCharacter() end)
    pcall(function() Gui:Destroy() end)
end

print("[YantoChopHub v6 GALAXY] Ready. Smart Farm + Swing + Dodge + Train + Hopper + FPS Boost.")
