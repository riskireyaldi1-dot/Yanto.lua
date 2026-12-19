--[[ YANTO HUB v5 FINAL — Chop a Tree and Grow an Egg
     Full Audit: 3 Swing Methods + Training Pad + Knockdown Safe
     + Forest Curtain Wait + Smart Farm + Multi-Zone + Auto Dodge
     + FPS Booster + Server Hopper (max 13 players)
     UI: gaya Yantohub | Target: ~1150 baris ]]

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
-- KONSTANTA (25 ZONA — Dec 2026 update)
--================================================================
local ZONE_LIST = {}
for i = 1, 25 do
    ZONE_LIST[#ZONE_LIST + 1] = "Zone" .. tostring(i)
end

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
local autoTrainEnabled = false

-- Running guards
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

-- Game constants (audit 1:1 dari ValueHat + optimasi)
local TWEEN_SPEED = 100          -- default max (dulu 40)
local LOOP_DELAY = 0.3           -- optimized dari 1 detik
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
local HOLD_PROMPT_FAST = 0.4
local HOLD_PROMPT_SLOW = 0.8
local BATCH_COLLECT_RADIUS = 15
local FRUIT_RECHECK_DELAY = 0.2
local SWING_INTERVAL = 0.35      -- sinkron cooldown server

-- Swing method: 1 = Game Auto Swing prompt, 2 = Tool Activate, 3 = Both
local SWING_METHOD = 3

-- Auto Dodge
local DODGE_DISTANCE = 25
local DODGE_COOLDOWN = 3
local HEALTH_DROP_THRESHOLD = 15
local ENEMY_DETECT_RADIUS = 12
local lastDodgeTime = 0
local lastHealth = 100
local isDodging = false

-- FPS Booster
local FPS_CAP = 30
local savedSettings = {}

-- Server Hopper (MAX 13 PLAYERS sesuai request)
local SERVER_HOP_MAX_PLAYERS = 13
local isHopping = false

-- Knockdown safe
local KNOCKDOWN_WAIT = 2 -- tunggu 2 detik setelah health drop sebelum lanjut

-- Forest curtain
local FOREST_CURTAIN_WAIT = 5 -- tunggu 5 detik kalau kena curtain

--================================================================
-- FPS BOOSTER (Anti Panas HP — full version)
--================================================================
local function enableFPSBooster()
    -- Simpan setting asli untuk restore nanti
    pcall(function()
        savedSettings.Brightness = Lighting.Brightness
        savedSettings.Ambient = Lighting.Ambient
        savedSettings.OutdoorAmbient = Lighting.OutdoorAmbient
        savedSettings.FogEnd = Lighting.FogEnd
        savedSettings.GlobalShadows = Lighting.GlobalShadows
        savedSettings.ShadowSoftness = Lighting.ShadowSoftness
        savedSettings.ColorShift_Top = Lighting.ColorShift_Top
        savedSettings.ColorShift_Bottom = Lighting.ColorShift_Bottom
    end)

    -- 1. Cap FPS (paling impactful untuk suhu GPU mobile)
    if type(setfpscap) == "function" then
        setfpscap(FPS_CAP)
    end

    -- 2. Matikan Global Shadows (shadow rendering = #1 penyebab panas)
    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.ShadowSoftness = 0
    end)

    -- 3. Simplify lighting (kurangi calculation per frame)
    pcall(function()
        Lighting.Brightness = 2
        Lighting.Ambient = Color3.fromRGB(150, 150, 150)
        Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 150)
        Lighting.ColorShift_Top = Color3.fromRGB(0, 0, 0)
        Lighting.ColorShift_Bottom = Color3.fromRGB(0, 0, 0)
        Lighting.FogEnd = 100000
    end)

    -- 4. Matikan SEMUA PostEffect (Bloom, SunRays, Blur, ColorCorrection, DepthOfField)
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

    -- 5. Turunkan Graphics Quality ke minimum via Stats API
    pcall(function()
        savedSettings.GfxLevel = Stats.PerformanceStats.Graphics:GetValueString()
        for i = 1, 10 do
            Stats.PerformanceStats.Graphics:Decrement()
        end
    end)

    -- 6. Matikan particle effects (Fire, Smoke, Sparkles, ParticleEmitter)
    pcall(function()
        savedSettings.Particles = {}
        for _, desc in ipairs(Workspace:GetDescendants()) do
            if desc:IsA("ParticleEmitter") or desc:IsA("Fire")
                or desc:IsA("Smoke") or desc:IsA("Sparkles") then
                savedSettings.Particles[desc] = desc.Enabled
                desc.Enabled = false
            end
        end
        -- Monitor partikel baru yang spawn
        track(Workspace.DescendantAdded:Connect(function(d)
            if not fpsBoosterEnabled then return end
            if d:IsA("ParticleEmitter") or d:IsA("Fire")
                or d:IsA("Smoke") or d:IsA("Sparkles") then
                task.defer(function()
                    if d.Parent then d.Enabled = false end
                end)
            end
        end))
    end)

    -- 7. Matikan decals/textures berat (optional, agresif)
    pcall(function()
        savedSettings.Decals = {}
        for _, desc in ipairs(Workspace:GetDescendants()) do
            if desc:IsA("Decal") or desc:IsA("Texture") then
                savedSettings.Decals[desc] = desc.Transparency
                desc.Transparency = 1
            end
        end
    end)
end

local function disableFPSBooster()
    -- Restore FPS cap ke unlimited
    if type(setfpscap) == "function" then
        setfpscap(0)
    end

    -- Restore lighting
    pcall(function()
        if savedSettings.Brightness then Lighting.Brightness = savedSettings.Brightness end
        if savedSettings.Ambient then Lighting.Ambient = savedSettings.Ambient end
        if savedSettings.OutdoorAmbient then Lighting.OutdoorAmbient = savedSettings.OutdoorAmbient end
        if savedSettings.GlobalShadows ~= nil then Lighting.GlobalShadows = savedSettings.GlobalShadows end
        if savedSettings.ShadowSoftness then Lighting.ShadowSoftness = savedSettings.ShadowSoftness end
        if savedSettings.FogEnd then Lighting.FogEnd = savedSettings.FogEnd end
        if savedSettings.ColorShift_Top then Lighting.ColorShift_Top = savedSettings.ColorShift_Top end
        if savedSettings.ColorShift_Bottom then Lighting.ColorShift_Bottom = savedSettings.ColorShift_Bottom end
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

    -- Restore decals
    pcall(function()
        if savedSettings.Decals then
            for dec, wasTransparency in pairs(savedSettings.Decals) do
                if dec.Parent then dec.Transparency = wasTransparency end
            end
        end
    end)

    -- Restore graphics quality
    pcall(function()
        for i = 1, 10 do
            Stats.PerformanceStats.Graphics:Increment()
        end
    end)

    savedSettings = {}
end

--================================================================
-- AUTO SWING (3 METHODS: Game Prompt / Tool Activate / Both)
--================================================================
local function getEquippedTool()
    local char = LocalPlayer.Character
    if not char then return nil end
    for _, item in ipairs(char:GetChildren()) do
        if item:IsA("Tool") then
            return item
        end
    end
    return nil
end

-- Method 1: Trigger prompt "Ayunan Otomatis" bawaan game
local function activateGameAutoSwing()
    if autoSwingActivated then return true end
    local char = LocalPlayer.Character
    if not char then return false end

    -- Scan semua ProximityPrompt di workspace untuk keyword auto swing
    for _, desc in ipairs(Workspace:GetDescendants()) do
        if desc:IsA("ProximityPrompt") then
            local objText = string.lower(desc.ObjectText or "")
            local actText = string.lower(desc.ActionText or "")
            local combined = objText .. " " .. actText

            if combined:find("ayun") or combined:find("swing")
                or combined:find("otomatis") or combined:find("auto")
                or combined:find("mulai") or combined:find("start") then
                pcall(function()
                    if type(fireproximityprompt) == "function" then
                        fireproximityprompt(desc)
                    else
                        desc:InputHoldBegin()
                        task.wait(0.1)
                        desc:InputHoldEnd()
                    end
                end)
                autoSwingActivated = true
                return true
            end
        end
    end
    return false
end

-- Method 2: Tool Activate (klik axe berulang)
local function swingToolActivate()
    local tool = getEquippedTool()
    if tool then
        pcall(function() tool:Activate() end)
        return true
    end
    return false
end

-- Method 3: Combined — coba game prompt dulu, fallback ke tool activate
local function performSwing()
    if SWING_METHOD == 1 then
        -- Hanya game auto swing prompt (sekali di awal udah cukup)
        if not autoSwingActivated then
            activateGameAutoSwing()
        end
    elseif SWING_METHOD == 2 then
        -- Hanya tool activate berulang
        swingToolActivate()
    elseif SWING_METHOD == 3 then
        -- Both: pastikan auto swing aktif + tool activate sebagai backup
        if not autoSwingActivated then
            activateGameAutoSwing()
        end
        swingToolActivate()
    end
end

--================================================================
-- KNOCKDOWN SAFE (tunggu karakter berdiri setelah kena pukul)
--================================================================
local function waitForStandUp()
    local char, hum, root = getCharacterParts()
    if not hum then return end
    -- Cek apakah karakter knockdown (PlatformStand forced oleh game, atau position di bawah tanah)
    local waitTime = 0
    while alive and waitTime < KNOCKDOWN_WAIT do
        char, hum, root = getCharacterParts()
        if not hum then break end
        -- Kalau health drop drastis dan karakter nggak bergerak, kemungkinan knockdown
        if hum.FloorMaterial == Enum.Material.Air and root then
            -- Karakter di udara/jatuh, tunggu landing
            task.wait(0.2)
            waitTime = waitTime + 0.2
        else
            break
        end
    end
    -- Extra safety wait
    task.wait(0.3)
end

--================================================================
-- FOREST CURTAIN DETECTION (auto wait kalau kena tirai)
--================================================================
local function isForestCurtainActive()
    -- Deteksi: apakah ada barrier/curtain yang block jalan
    -- Biasanya berupa model bernama "Curtain"/"Barrier"/"Forest" yang visible
    local lobby = Workspace:FindFirstChild("Lobby")
    if not lobby then return false end
    for _, child in ipairs(lobby:GetChildren()) do
        local lower = string.lower(child.Name)
        if lower:find("curtain") or lower:find("barrier") or lower:find("forest") then
            -- Cek apakah curtain ini visible/blocking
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
-- DETECT POSITIONS (Home + Training Pad)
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
        {"Lobby", "Plot"}, {"Lobby", "PlayerPlot"},
        {"Lobby", "EggStands"}, {"Lobby", "Pen"},
        {"Home"}, {"Base"}, {"Spawn"},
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
    -- Fallback: scan Lobby children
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

    -- Cari training pad/barrel/stump
    for _, child in ipairs(lobby:GetChildren()) do
        local lower = string.lower(child.Name)
        if lower:find("train") or lower:find("barrel") or lower:find("stump")
            or lower:find("pelatih") or lower:find("pad") then
            local cf = getObjectCFrame(child)
            if cf then return cf.Position end
        end
    end

    -- Fallback: cari ProximityPrompt dengan keyword training
    for _, desc in ipairs(lobby:GetDescendants()) do
        if desc:IsA("ProximityPrompt") then
            local combined = string.lower((desc.ObjectText or "") .. " " .. (desc.ActionText or ""))
            if combined:find("train") or combined:find("pelatih")
                or combined:find("strength") or combined:find("kekuatan")
                or combined:find("tingkat") then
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

local TRAINING_POS = nil

--================================================================
-- VALIDASI MODEL (full, identik ValueHat audit)
--================================================================
local function getHitboxPart(model)
    if not model or not model.Parent or not model:IsA("Model") then return nil end
    local hitbox = model:FindFirstChild("Hitbox")
    if hitbox and hitbox:IsA("BasePart") and hitbox.Parent == model then
        return hitbox
    end
    return nil
end

local function getModelTargetCFrame(obj)
    if not obj or not obj.Parent then return nil end
    local baseCF = nil
    local hitbox = obj:IsA("Model") and getHitboxPart(obj) or nil
    if hitbox then
        baseCF = hitbox.CFrame
    else
        baseCF = getObjectCFrame(obj)
    end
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

local function pickRandomTreeModel(zoneName, excludeModel)
    local treesFolder = getTreesFolder(zoneName)
    if not treesFolder then return nil end
    local otherCandidates = {}
    local fallbackCandidates = {}
    for _, child in ipairs(treesFolder:GetChildren()) do
        if isValidTreeModel(child, zoneName) then
            fallbackCandidates[#fallbackCandidates + 1] = child
            if child ~= excludeModel then
                otherCandidates[#otherCandidates + 1] = child
            end
        end
    end
    if #otherCandidates > 0 then
        return otherCandidates[math.random(1, #otherCandidates)]
    end
    if #fallbackCandidates > 0 then
        return fallbackCandidates[math.random(1, #fallbackCandidates)]
    end
    return nil
end

--================================================================
-- DETEKSI BUAH (GroundFruits + nearest-first sorting)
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
    local bestZone = nil
    local bestDist = math.huge
    for _, zoneName in ipairs(ZONE_LIST) do
        local groundCF = getZoneGroundAnchor(zoneName)
        if groundCF then
            local dist = (fruitCF.Position - groundCF.Position).Magnitude
            if dist < bestDist then
                bestDist = dist
                bestZone = zoneName
            end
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
    if zoneName == "Zone1" then
        return item.Name == ZONE1_FRUIT_NAME
    end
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
                local dist = (cf.Position - myPos).Magnitude
                fruits[#fruits + 1] = { model = child, cf = cf, dist = dist }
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
-- KARAKTER & LOCK (ref-counted + Stepped force)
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
        if d:IsA("BasePart") and d.CanCollide then
            lock.parts[d] = true
        end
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
    if lock.conn then
        lock.conn:Disconnect()
        lock.conn = nil
    end
    for p in pairs(lock.parts) do
        if p.Parent then p.CanCollide = true end
    end
    lock.parts = {}
    if lock.hum and lock.hum.Parent then
        lock.hum.PlatformStand = lock.prevPS
    end
    lock.hum = nil
end

--================================================================
-- GERAKAN (TweenService + early cancel)
--================================================================
local function tweenToCFrameOnce(destCF, shouldContinueFn)
    local char, hum, root = getCharacterParts()
    if not (destCF and char and root) then return false end
    if hum.Sit then
        hum.Sit = false
        task.wait()
    end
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
        if r then
            r.CFrame = goalCF
            r.AssemblyLinearVelocity = Vector3.zero
        end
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

-- Hold DENGAN auto-swing (untuk chop pohon — FIX utama v5)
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
        -- Perform swing setiap SWING_INTERVAL detik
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
    if parent and parent:IsA("BasePart") then
        return parent.Position
    elseif parent and parent:IsA("Attachment") then
        return parent.WorldPosition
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
    if fruitModel and fruitModel.Parent then
        searchRoots[#searchRoots + 1] = fruitModel
    end
    if groundFruits then
        searchRoots[#searchRoots + 1] = groundFruits
    end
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
        if remote:IsA("RemoteEvent") then
            remote:FireServer(table.unpack(args))
        elseif remote:IsA("RemoteFunction") then
            remote:InvokeServer(table.unpack(args))
        end
    end)
end

--================================================================
-- AUTO DODGE PVP (FULL: HealthChanged + proximity + dot product)
--================================================================
local function getNearestEnemy()
    local _, _, myRoot = getCharacterParts()
    if not myRoot then return nil, math.huge end
    local nearest = nil
    local nearestDist = math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            local enemyRoot = plr.Character:FindFirstChild("HumanoidRootPart")
            local enemyHum = plr.Character:FindFirstChildOfClass("Humanoid")
            if enemyRoot and enemyHum and enemyHum.Health > 0 then
                local dist = (enemyRoot.Position - myRoot.Position).Magnitude
                if dist < nearestDist then
                    nearest = plr
                    nearestDist = dist
                end
            end
        end
    end
    return nearest, nearestDist
end

local function dodgeAway(fromPos)
    if isDodging then return end
    isDodging = true
    local _, _, root = getCharacterParts()
    if not root then
        isDodging = false
        return
    end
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
    -- Knockdown safe: tunggu sebentar setelah dodge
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
                -- Knockdown safe after dodge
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
                        local dot = toMe:Dot(enemyLook)
                        if dot > 0.3 then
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
-- AUTO TRAIN LOOP
--================================================================
local function runAutoTrainLoop()
    if isRunningAutoTrain then return end
    isRunningAutoTrain = true

    if not TRAINING_POS then
        TRAINING_POS = detectTrainingPad()
    end

    -- Retry detection tiap 5 detik kalau belum ketemu
    while alive and autoTrainEnabled and not TRAINING_POS do
        TRAINING_POS = detectTrainingPad()
        task.wait(5)
    end
    if not TRAINING_POS then
        isRunningAutoTrain = false
        return
    end

    -- Jalan ke training pad
    local trainCF = CFrame.new(TRAINING_POS)
    tweenToCFrameOnce(trainCF, function() return alive and autoTrainEnabled end)

    -- Loop trigger prompt training
    while alive and autoTrainEnabled do
        triggerTrainingPrompt(TRAINING_POS, 10)
        task.wait(1)
    end

    isRunningAutoTrain = false
end

--================================================================
-- SERVER HOPPER (MAX 13 PLAYERS)
--================================================================
local function getServerList()
    local placeId = game.PlaceId
    local servers = {}
    local cursor = ""
    local maxPages = 3 -- limit biar nggak terlalu lama

    for page = 1, maxPages do
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100&cursor=%s",
            placeId, cursor
        )
        local ok, result = pcall(function()
            local raw = game:HttpGet(url)
            return HttpService:JSONDecode(raw)
        end)
        if ok and result and result.data then
            for _, srv in ipairs(result.data) do
                if srv.playing and srv.maxPlayers then
                    servers[#servers + 1] = {
                        id = srv.id,
                        playing = srv.playing,
                        maxPlayers = srv.maxPlayers,
                    }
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
    if #servers == 0 then
        isHopping = false
        return
    end

    -- Filter: server dengan pemain <= 13 (SERVER_HOP_MAX_PLAYERS)
    -- Exclude server yang sama (game.JobId)
    local candidates = {}
    for _, srv in ipairs(servers) do
        if srv.playing <= SERVER_HOP_MAX_PLAYERS and srv.id ~= game.JobId then
            candidates[#candidates + 1] = srv
        end
    end

    -- Kalau nggak ada yang <= 13, ambil yang paling sedikit playernya
    if #candidates == 0 then
        table.sort(servers, function(a, b) return a.playing < b.playing end)
        for _, srv in ipairs(servers) do
            if srv.id ~= game.JobId then
                candidates[#candidates + 1] = srv
                break
            end
        end
    end

    if #candidates > 0 then
        -- Pilih random dari candidates biar nggak selalu server yang sama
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

-- Distance-based priority (FIX: bukan rigid shouldPrioritizeChopping)
local function shouldCollectFirst()
    local _, _, myRoot = getCharacterParts()
    if not myRoot then return false end
    local myPos = myRoot.Position

    -- Jarak ke buah terdekat
    local fruits = getAllFruitsSorted(selectedCollectZone)
    local fruitDist = (#fruits > 0) and fruits[1].dist or math.huge

    -- Jarak ke pohon terdekat di range zona chop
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

    -- Collect dulu kalau buah lebih dekat ATAU nggak ada pohon
    return fruitDist < treeDist
end

--================================================================
-- COLLECT SINGLE FRUIT (Optimized: early skip + rapid recheck)
--================================================================
local function collectSingleFruit(fruitEntry, collectZone)
    local fruit = fruitEntry.model
    local fruitCF = fruitEntry.cf

    -- Early skip: buah udah hilang
    if not fruit.Parent then return false end

    local approachCF = fruitCF * CFrame.new(0, 2, 2)

    -- Tween ke buah dengan early cancel
    local arrived = tweenToCFrameOnce(approachCF, function()
        return alive and (smartFarmEnabled or collectFruitEnabled)
            and fruit.Parent ~= nil
            and isValidFruitModel(fruit, collectZone)
    end)

    if not arrived or not fruit.Parent then return false end

    -- Trigger prompt
    local _, _, r = getCharacterParts()
    triggerNearbyPrompts(r and r.Position, fruit, PROMPT_RADIUS)

    -- Hold dengan rapid recheck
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
-- SMART FARM LOOP (FULL: swing + distance priority + train + knockdown safe + curtain)
--================================================================
local function runSmartFarmLoop()
    if isRunningSmartFarm then return end
    isRunningSmartFarm = true

    if not HOME_POS then HOME_POS = detectHomePosition() end
    if not TRAINING_POS then TRAINING_POS = detectTrainingPad() end

    -- Aktifkan auto swing sekali di awal
    activateGameAutoSwing()

    local startIdx = getZoneIndex(selectedZoneStart)
    local endIdx = getZoneIndex(selectedZoneEnd)
    if startIdx > endIdx then startIdx, endIdx = endIdx, startIdx end
    currentFarmZoneIndex = startIdx

    while alive and smartFarmEnabled do
        -- Forest curtain check
        if isForestCurtainActive() then
            waitForestCurtain()
        end

        -- Distance-based decision
        local doCollectFirst = shouldCollectFirst()

        if doCollectFirst then
            -- ====== COLLECT BUAH ======
            local allFruits = getAllFruitsSorted(selectedCollectZone)
            local collected = 0

            for i = 1, math.min(MAX_FRUITS_PER_TRIP, #allFruits) do
                if not smartFarmEnabled then break end
                local entry = allFruits[i]
                if not entry or not entry.model.Parent then continue end

                if collectSingleFruit(entry, selectedCollectZone) then
                    collected = collected + 1
                end

                -- Batch: kalau buah berikutnya deket, langsung lanjut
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

            -- Return home + feed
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
            -- ====== CHOP POHON (dengan HOLD + SWING!) ======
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
                    -- HOLD + SWING (ini fix utama — dulu cuma hold diam!)
                    holdAndSwing(
                        function() return getModelTargetCFrame(targetTree) end,
                        function() return smartFarmEnabled and isValidTreeModel(targetTree, activeZone) end
                    )
                    if not isValidTreeModel(targetTree, activeZone) then
                        lastChoppedTree = targetTree
                    end
                end
            else
                lastChoppedTree = nil
                currentFarmZoneIndex = currentFarmZoneIndex + 1
                if currentFarmZoneIndex > endIdx then
                    currentFarmZoneIndex = startIdx
                end
                task.wait(0.3)
            end
        end

        -- ====== QUICK TRAIN (kalau training pad deket) ======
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
-- MANUAL LOOPS (Auto Chop + Collect + Remote)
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
                if not isValidTreeModel(targetTree, activeZone) then
                    lastChoppedTree = targetTree
                end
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
-- UI GAYA YANTOHUB (FULL, tidak dikompres)
--================================================================
local parentGui
do
    local okH, hg = pcall(function() return gethui and gethui() end)
    if okH and hg then
        parentGui = hg
    else
        local okC, cg = pcall(function() return game:GetService("CoreGui") end)
        parentGui = (okC and cg) or LocalPlayer:WaitForChild("PlayerGui")
    end
end

local sg = Instance.new("ScreenGui")
sg.Name = "YantoChopHubGui"
sg.ResetOnSpawn = false
sg.IgnoreGuiInset = true
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = parentGui

-- Tombol pembuka (draggable)
local openBtn = Instance.new("TextButton")
openBtn.Size = UDim2.new(0, 96, 0, 36)
openBtn.Position = UDim2.new(0.5, -48, 0, 56)
openBtn.BackgroundColor3 = Color3.fromRGB(209, 37, 109)
openBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
openBtn.TextScaled = true
openBtn.Font = Enum.Font.GothamBold
openBtn.Text = "Yanto 🪓"
openBtn.BorderSizePixel = 0
openBtn.Parent = sg
Instance.new("UICorner", openBtn).CornerRadius = UDim.new(0, 8)

do
    local dragging = false
    local dragStart = nil
    local startPos = nil
    track(openBtn.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dragStart = inp.Position; startPos = openBtn.Position
        end
    end))
    track(openBtn.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
    track(UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            local delta = inp.Position - dragStart
            openBtn.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
end

-- Panel
local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 340, 0, 740)
panel.Position = UDim2.new(0.5, -170, 0.5, -370)
panel.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
panel.Visible = false
panel.BorderSizePixel = 0
panel.Parent = sg
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
topBar.BorderSizePixel = 0
topBar.Parent = panel
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 10)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -46, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(240, 240, 245)
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextScaled = true
titleLbl.Text = "Yanto Hub v5 FINAL"
titleLbl.Parent = topBar

local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.new(0, 30, 0, 26)
hideBtn.Position = UDim2.new(1, -35, 0, 5)
hideBtn.BackgroundColor3 = Color3.fromRGB(220, 60, 80)
hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
hideBtn.TextScaled = true
hideBtn.Text = "X"
hideBtn.BorderSizePixel = 0
hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 6)
track(hideBtn.MouseButton1Click:Connect(function() panel.Visible = false end))
track(openBtn.MouseButton1Click:Connect(function() panel.Visible = not panel.Visible end))

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -16, 0, 590)
scroll.Position = UDim2.new(0, 8, 0, 44)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 4
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.Parent = panel
local mainLayout = Instance.new("UIListLayout", scroll)
mainLayout.Padding = UDim.new(0, 6)

local HIJAU = Color3.fromRGB(50, 150, 90)
local MERAH = Color3.fromRGB(140, 50, 60)
local EMAS = Color3.fromRGB(200, 160, 30)
local BIRU = Color3.fromRGB(60, 140, 200)
local UNGU = Color3.fromRGB(140, 80, 200)
local ORANYE = Color3.fromRGB(200, 100, 50)

local function makeToggle(text, getter, onChange, warna)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 30)
    b.BackgroundColor3 = getter() and (warna or HIJAU) or MERAH
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.TextScaled = true
    b.Font = Enum.Font.Gotham
    b.Text = text .. (getter() and ": ON" or ": OFF")
    b.BorderSizePixel = 0
    b.Parent = scroll
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    track(b.MouseButton1Click:Connect(function()
        local nv = not getter()
        onChange(nv)
        b.Text = text .. (getter() and ": ON" or ": OFF")
        b.BackgroundColor3 = getter() and (warna or HIJAU) or MERAH
    end))
    return b
end

local function makeDropdown(labelText, options, getter, onChange)
    local holder = Instance.new("Frame")
    holder.Size = UDim2.new(1, 0, 0, 30)
    holder.AutomaticSize = Enum.AutomaticSize.Y
    holder.BackgroundTransparency = 1
    holder.Parent = scroll
    local lay = Instance.new("UIListLayout", holder)
    lay.Padding = UDim.new(0, 4)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 28)
    btn.BackgroundColor3 = Color3.fromRGB(60, 90, 160)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.TextScaled = true
    btn.Font = Enum.Font.Gotham
    btn.Text = labelText .. ": " .. getter()
    btn.BorderSizePixel = 0
    btn.Parent = holder
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    local list = Instance.new("ScrollingFrame")
    list.Size = UDim2.new(1, 0, 0, 140)
    list.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 4
    list.Visible = false
    list.Parent = holder
    local ll = Instance.new("UIListLayout", list)
    ll.Padding = UDim.new(0, 2)
    for _, opt in ipairs(options) do
        local ob = Instance.new("TextButton")
        ob.Size = UDim2.new(1, -6, 0, 20)
        ob.BackgroundColor3 = Color3.fromRGB(35, 35, 42)
        ob.TextColor3 = Color3.fromRGB(220, 220, 225)
        ob.Font = Enum.Font.Gotham
        ob.TextSize = 12
        ob.Text = opt
        ob.BorderSizePixel = 0
        ob.Parent = list
        Instance.new("UICorner", ob).CornerRadius = UDim.new(0, 4)
        track(ob.MouseButton1Click:Connect(function()
            onChange(opt)
            btn.Text = labelText .. ": " .. getter()
            list.Visible = false
        end))
    end
    task.defer(function() list.CanvasSize = UDim2.new(0, 0, 0, ll.AbsoluteContentSize.Y + 4) end)
    track(btn.MouseButton1Click:Connect(function() list.Visible = not list.Visible end))
    return holder
end

local function makeSlider(labelText, min, max, getter, onChange)
    local holder = Instance.new("Frame")
    holder.Size = UDim2.new(1, 0, 0, 42)
    holder.BackgroundTransparency = 1
    holder.Parent = scroll
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 0, 16)
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.fromRGB(235, 235, 240)
    label.Font = Enum.Font.Gotham
    label.TextSize = 13
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Text = labelText .. ": " .. getter()
    label.Parent = holder
    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, -8, 0, 12)
    bar.Position = UDim2.new(0, 4, 0, 22)
    bar.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
    bar.BorderSizePixel = 0
    bar.Parent = holder
    Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 6)
    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = Color3.fromRGB(209, 37, 109)
    fill.BorderSizePixel = 0
    fill.Parent = bar
    Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 6)
    local function refresh()
        local ratio = math.clamp((getter() - min) / (max - min), 0, 1)
        fill.Size = UDim2.new(ratio, 0, 1, 0)
        label.Text = labelText .. ": " .. getter()
    end
    refresh()
    local dragging = false
    local function updateFrom(pos)
        local ratio = math.clamp((pos.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        onChange(math.floor(min + ratio * (max - min) + 0.5))
        refresh()
    end
    track(bar.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true; updateFrom(inp.Position)
        end
    end))
    track(bar.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
    track(UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            updateFrom(inp.Position)
        end
    end))
    return holder
end

local function makeSectionLabel(text, color)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 20)
    lbl.BackgroundTransparency = 1
    lbl.TextColor3 = color or EMAS
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 14
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = text
    lbl.Parent = scroll
    return lbl
end

local function makeButton(text, callback, color)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 30)
    b.BackgroundColor3 = color or Color3.fromRGB(80, 80, 90)
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.TextScaled = true
    b.Font = Enum.Font.GothamBold
    b.Text = text
    b.BorderSizePixel = 0
    b.Parent = scroll
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    track(b.MouseButton1Click:Connect(callback))
    return b
end

--=== SECTION: FPS BOOSTER ===
makeSectionLabel("🧊 FPS BOOSTER (Anti Panas HP)", BIRU)
makeToggle("FPS Booster (Cap 30 + Low GFX + No Particles)",
    function() return fpsBoosterEnabled end,
    function(en)
        fpsBoosterEnabled = en
        if en then enableFPSBooster() else disableFPSBooster() end
    end, BIRU)

--=== SECTION: SMART FARM ===
makeSectionLabel("⚡ SMART AUTO FARM", EMAS)
makeDropdown("Zone Start", ZONE_LIST,
    function() return selectedZoneStart end,
    function(sel) selectedZoneStart = sel; lastChoppedTree = nil; currentFarmZoneIndex = getZoneIndex(sel) end)
makeDropdown("Zone End", ZONE_LIST,
    function() return selectedZoneEnd end,
    function(sel) selectedZoneEnd = sel end)
makeDropdown("Collect Zone", ZONE_LIST,
    function() return selectedCollectZone end,
    function(sel) selectedCollectZone = sel end)
makeToggle("SMART FARM (Chop+Swing→Collect→Feed→Train)",
    function() return smartFarmEnabled end,
    function(en)
        smartFarmEnabled = en
        if en and not isRunningSmartFarm then task.spawn(runSmartFarmLoop) end
    end, EMAS)

--=== SECTION: TRAINING ===
makeSectionLabel("💪 AUTO TRAINING", UNGU)
makeToggle("Auto Train (Strength Up)",
    function() return autoTrainEnabled end,
    function(en)
        autoTrainEnabled = en
        if en and not isRunningAutoTrain then task.spawn(runAutoTrainLoop) end
    end, UNGU)

--=== SECTION: MANUAL ===
makeSectionLabel("🔧 MANUAL TOGGLES", Color3.fromRGB(150, 150, 160))
makeSlider("Tween Speed", 10, 100,
    function() return TWEEN_SPEED end,
    function(v) TWEEN_SPEED = tonumber(v) or TWEEN_SPEED end)
makeToggle("Auto Chop (+Auto Swing)",
    function() return autoTreeEnabled end,
    function(en)
        autoTreeEnabled = en
        if en and not isRunningAutoTree then task.spawn(runAutoTreeLoop) end
    end)
makeToggle("Collect Fruit (Optimized)",
    function() return collectFruitEnabled end,
    function(en)
        collectFruitEnabled = en
        if en and not isRunningCollectFruit then task.spawn(runCollectFruitLoop) end
    end)
makeToggle("Equip Best",
    function() return equipBestEnabled end,
    function(en)
        equipBestEnabled = en
        if en and not isRunningEquipBest then task.spawn(runEquipBestLoop) end
    end)
makeToggle("Upgrade Base",
    function() return upgradeBaseEnabled end,
    function(en)
        upgradeBaseEnabled = en
        if en and not isRunningUpgradeBase then task.spawn(runUpgradeBaseLoop) end
    end)
makeToggle("Upgrade Trainer",
    function() return upgradeTrainerEnabled end,
    function(en)
        upgradeTrainerEnabled = en
        if en and not isRunningUpgradeTrainer then task.spawn(runUpgradeTrainerLoop) end
    end)
makeToggle("Auto Dodge PvP (+Knockdown Safe)",
    function() return autoDodgeEnabled end,
    function(en)
        autoDodgeEnabled = en
        if en and not isRunningAutoDodge then task.spawn(runAutoDodgeLoop) end
    end)

--=== SECTION: SERVER HOPPER ===
makeSectionLabel("🌐 SERVER HOPPER (Max 13 Players)", ORANYE)
makeButton("Hop to Server (≤13 Players)", function() hopToBestServer() end, ORANYE)

--=== STATUS BOX ===
local outBox = Instance.new("TextBox")
outBox.Size = UDim2.new(1, -16, 0, 100)
outBox.Position = UDim2.new(0, 8, 0, 642)
outBox.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
outBox.TextColor3 = Color3.fromRGB(225, 225, 235)
outBox.TextSize = 10
outBox.Font = Enum.Font.Code
outBox.TextEditable = false
outBox.MultiLine = true
outBox.TextXAlignment = Enum.TextXAlignment.Left
outBox.TextYAlignment = Enum.TextYAlignment.Top
outBox.Text = "Status: siap"
outBox.BorderSizePixel = 0
outBox.Parent = panel
Instance.new("UICorner", outBox).CornerRadius = UDim.new(0, 6)

task.spawn(function()
    while alive do
        task.wait(1)
        pcall(function()
            local currentZone = ZONE_LIST[currentFarmZoneIndex] or "?"
            local homeStr = HOME_POS and string.format("(%.0f,%.0f,%.0f)", HOME_POS.X, HOME_POS.Y, HOME_POS.Z) or "..."
            local trainStr = TRAINING_POS and "OK" or "scanning..."
            local fruitsAvail = countAvailableFruits(selectedCollectZone)
            local fpsStr = "N/A"
            pcall(function() fpsStr = tostring(math.floor(Stats.PerformanceStats.Framerate:GetValue())) end)
            outBox.Text = string.format(
                "⚡Smart:%s 🛡Dodge:%s 🧊FPS:%s 💪Train:%s\nChop:%s Collect:%s Equip:%s Base:%s\nRange:%s→%s Cur:%s Spd:%d Fruits:%d\nFPS:%s Home:%s Train:%s Swing:%s",
                tostring(smartFarmEnabled), tostring(autoDodgeEnabled),
                tostring(fpsBoosterEnabled), tostring(autoTrainEnabled),
                tostring(autoTreeEnabled), tostring(collectFruitEnabled),
                tostring(equipBestEnabled), tostring(upgradeBaseEnabled),
                selectedZoneStart, selectedZoneEnd, currentZone,
                TWEEN_SPEED, fruitsAvail, fpsStr, homeStr, trainStr,
                tostring(autoSwingActivated))
        end)
    end
end)

--================================================================
-- CLEANUP
--================================================================
env.__YantoChopCleanup = function()
    alive = false
    pcall(function() disableFPSBooster() end)
    for i = #conns, 1, -1 do
        pcall(function() conns[i]:Disconnect() end)
        conns[i] = nil
    end
    pcall(function() unlockCharacter() end)
    pcall(function() sg:Destroy() end)
end

print("[YantoChopHub v5 FINAL] All systems ready. Server hop max 13 players.")
