--[[ YANTO HUB — Chop a Tree and Grow an Egg
     Logika: audit 1:1 dari ChopATreeAndGrowAnEgg.lua (ValueHat)
     UI: gaya Yantohub (Steal an Anime Pack) ]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoChopCleanup then pcall(env.__YantoChopCleanup) end
local alive = true
local conns = {}
local function track(c) table.insert(conns, c) return c end

--================ KONSTANTA (identik asli) ================
local ZONE_LIST = {}
for i = 1, 22 do ZONE_LIST[#ZONE_LIST + 1] = "Zone" .. tostring(i) end
local selectedZone = "Zone1"
local selectedCollectZone = "Zone1"
local autoTreeEnabled = false
local collectFruitEnabled = false
local equipBestEnabled = false
local upgradeBaseEnabled = false
local upgradeTrainerEnabled = false
local isRunningAutoTree = false
local isRunningCollectFruit = false
local isRunningEquipBest = false
local isRunningUpgradeBase = false
local isRunningUpgradeTrainer = false
local lastChoppedTree = nil
local TWEEN_SPEED = 40
local LOOP_DELAY = 1
local PROMPT_RADIUS = 7
local RETURN_POS = Vector3.new(70, 3, 2)
local EQUIP_BEST_DELAY = 1.5
local UPGRADE_BASE_DELAY = 1.5
local UPGRADE_TRAINER_DELAY = 1.5
local ZONE1_FRUIT_NAME = "Apple"
local ARRIVE_DIST = 1
local MIN_MOVE_TIME = 0.08

--================ VALIDASI MODEL ================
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
    local treeZones = lobby and lobby:FindFirstChild("TreeZones")
    local zoneFolder = treeZones and treeZones:FindFirstChild(zoneName)
    return zoneFolder and zoneFolder:FindFirstChild("Trees")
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
    return autoTreeEnabled and hasAvailableTreesInZone(selectedZone)
end

local function pickRandomTreeModel(zoneName, excludeModel)
    local treesFolder = getTreesFolder(zoneName)
    if not treesFolder then return nil end
    local otherCandidates, fallbackCandidates = {}, {}
    for _, child in ipairs(treesFolder:GetChildren()) do
        if isValidTreeModel(child, zoneName) then
            fallbackCandidates[#fallbackCandidates + 1] = child
            if child ~= excludeModel then
                otherCandidates[#otherCandidates + 1] = child
            end
        end
    end
    if #otherCandidates > 0 then return otherCandidates[math.random(1, #otherCandidates)] end
    if #fallbackCandidates > 0 then return fallbackCandidates[math.random(1, #fallbackCandidates)] end
    return nil
end

--================ BUAH (GroundFruits!) ================
local function getZoneGroundAnchor(zoneName)
    local lobby = Workspace:FindFirstChild("Lobby")
    local treeZones = lobby and lobby:FindFirstChild("TreeZones")
    local zoneFolder = treeZones and treeZones:FindFirstChild(zoneName)
    local ground = zoneFolder and zoneFolder:FindFirstChild("Ground")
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
    if not item or not item.Parent or not groundFruits or item.Parent ~= groundFruits then return false end
    if not item:IsA("Model") then return false end
    if getObjectCFrame(item) == nil then return false end
    if zoneName == "Zone1" then return item.Name == ZONE1_FRUIT_NAME end
    return detectFruitZone(item) == zoneName
end

local function pickTargetFruitModel(zoneName)
    local groundFruits = Workspace:FindFirstChild("GroundFruits")
    if not groundFruits then return nil end
    for _, child in ipairs(groundFruits:GetChildren()) do
        if isValidFruitModel(child, zoneName) then return child end
    end
    return nil
end

--================ KARAKTER & LOCK ================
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
    lock.count += 1
    if lock.count > 1 then return end
    local char, hum = getCharacterParts()
    if not char then return end
    lock.hum, lock.prevPS = hum, hum.PlatformStand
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

--================ GERAK (TweenService, identik asli) ================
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

--================ PROMPT ================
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
        if type(fireproximityprompt) == "function" then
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

--================ REMOTE GAME ================
local function fireEggGameRemote(remoteName, ...)
    local eggGame = ReplicatedStorage:FindFirstChild("EggGame")
    local remotes = eggGame and eggGame:FindFirstChild("Remotes")
    local remote = remotes and remotes:FindFirstChild(remoteName)
    if not remote then return end
    local args = { ... }
    pcall(function()
        if remote:IsA("RemoteEvent") then remote:FireServer(table.unpack(args))
        elseif remote:IsA("RemoteFunction") then remote:InvokeServer(table.unpack(args)) end
    end)
end

--================ LOOP FITUR (identik asli) ================
local function holdAtTreeUntilHitboxGone(targetTree, activeZone)
    holdAt(
        function() return getModelTargetCFrame(targetTree) end,
        function() return autoTreeEnabled and (selectedZone == activeZone) and isValidTreeModel(targetTree, activeZone) end
    )
end

local function runAutoTreeLoop()
    if isRunningAutoTree then return end
    isRunningAutoTree = true
    while alive and autoTreeEnabled do
        local activeZone = selectedZone
        local targetTree = pickRandomTreeModel(activeZone, lastChoppedTree)
        if targetTree then
            local destCF = getModelTargetCFrame(targetTree)
            if destCF then
                tweenToCFrameOnce(destCF, function()
                    return autoTreeEnabled and (selectedZone == activeZone) and isValidTreeModel(targetTree, activeZone)
                end)
                holdAtTreeUntilHitboxGone(targetTree, activeZone)
                if not isValidTreeModel(targetTree, activeZone) then
                    lastChoppedTree = targetTree
                end
            end
        else
            lastChoppedTree = nil
        end
        task.wait(LOOP_DELAY)
    end
    isRunningAutoTree = false
end

local function runCollectFruitLoop()
    if isRunningCollectFruit then return end
    isRunningCollectFruit = true
    while alive and collectFruitEnabled do
        if shouldPrioritizeChopping() then
            task.wait(LOOP_DELAY)
            continue
        end
        local activeZone = selectedCollectZone
        local fruitModel = pickTargetFruitModel(activeZone)
        if fruitModel then
            local _, _, startRoot = getCharacterParts()
            local lookVec = startRoot and startRoot.CFrame.LookVector or Vector3.new(0, 0, -1)
            local returnCF = CFrame.lookAt(RETURN_POS, RETURN_POS + lookVec)
            local fruitCF = getObjectCFrame(fruitModel)
            if fruitCF then
                local approachCF = fruitCF * CFrame.new(0, 2, 2)
                tweenToCFrameOnce(approachCF, function()
                    return collectFruitEnabled and not shouldPrioritizeChopping()
                        and (selectedCollectZone == activeZone)
                        and isValidFruitModel(fruitModel, activeZone)
                end)
                if collectFruitEnabled and not shouldPrioritizeChopping() and (selectedCollectZone == activeZone) then
                    local tStart = os.clock()
                    holdAt(
                        function() return approachCF end,
                        function()
                            if not collectFruitEnabled or shouldPrioritizeChopping()
                                or selectedCollectZone ~= activeZone
                                or not fruitModel.Parent
                                or os.clock() - tStart >= 0.8 then
                                return false
                            end
                            local _, _, r = getCharacterParts()
                            triggerNearbyPrompts(r and r.Position, fruitModel, PROMPT_RADIUS)
                            return true
                        end
                    )
                end
                if collectFruitEnabled and not shouldPrioritizeChopping() then
                    tweenToCFrameOnce(returnCF, function()
                        return collectFruitEnabled and not shouldPrioritizeChopping()
                    end)
                end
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
        elapsed += step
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

--================ UI GAYA YANTOHUB ================
local parentGui
do
    local okH, hg = pcall(function() return gethui and gethui() end)
    if okH and hg then parentGui = hg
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
    local dragging, dragStart, startPos = false, nil, nil
    track(openBtn.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dragStart = inp.Position; startPos = openBtn.Position
        end
    end))
    track(openBtn.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end))
    track(UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            local d = inp.Position - dragStart
            openBtn.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
end

local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 340, 0, 500)
panel.Position = UDim2.new(0.5, -170, 0.5, -250)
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
titleLbl.Text = "Yanto Hub — Chop a Tree"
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
scroll.Size = UDim2.new(1, -16, 0, 350)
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

local function makeToggle(text, getter, onChange)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 30)
    b.BackgroundColor3 = getter() and HIJAU or MERAH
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
        b.BackgroundColor3 = getter() and HIJAU or MERAH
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
    list.Size = UDim2.new(1, 0, 0, 110)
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
            dragging = true
            updateFrom(inp.Position)
        end
    end))
    track(bar.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end))
    track(UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            updateFrom(inp.Position)
        end
    end))
    return holder
end

-- Wiring UI -> logika (persis callback UI asli)
makeSlider("Tween Speed", 10, 100,
    function() return TWEEN_SPEED end,
    function(v) TWEEN_SPEED = tonumber(v) or TWEEN_SPEED end)

makeDropdown("Select Zone", ZONE_LIST,
    function() return selectedZone end,
    function(sel) selectedZone = sel; lastChoppedTree = nil end)

makeToggle("Auto Chop",
    function() return autoTreeEnabled end,
    function(en)
        autoTreeEnabled = en
        if en and not isRunningAutoTree then task.spawn(runAutoTreeLoop) end
    end)

makeDropdown("Collect Zone", ZONE_LIST,
    function() return selectedCollectZone end,
    function(sel) selectedCollectZone = sel end)

makeToggle("Collect Fruit",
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

local outBox = Instance.new("TextBox")
outBox.Size = UDim2.new(1, -16, 0, 86)
outBox.Position = UDim2.new(0, 8, 0, 402)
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
            outBox.Text = string.format(
                "Chop:%s Collect:%s Equip:%s Base:%s Trainer:%s\nZone:%s CollectZone:%s Speed:%d\nGroundFruits:%s | EggGame:%s",
                tostring(autoTreeEnabled), tostring(collectFruitEnabled), tostring(equipBestEnabled),
                tostring(upgradeBaseEnabled), tostring(upgradeTrainerEnabled),
                selectedZone, selectedCollectZone, TWEEN_SPEED,
                Workspace:FindFirstChild("GroundFruits") and "OK" or "NOT FOUND",
                ReplicatedStorage:FindFirstChild("EggGame") and "OK" or "NOT FOUND")
        end)
    end
end)

env.__YantoChopCleanup = function()
    alive = false
    for i = #conns, 1, -1 do
        pcall(function() conns[i]:Disconnect() end)
        conns[i] = nil
    end
    pcall(function() unlockCharacter() end)
    pcall(function() sg:Destroy() end)
end

print("[YantoChopHub] Siap (audit 1:1).")
