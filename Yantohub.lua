--[[
    YantoHub — Steal an Anime Pack (All-in-One + Dynamic Steal Speed)
    Fitur:
      1. WalkSpeed 0-1000 + Speed x2 + Lock Speed
      2. Pack Preview (Unit, Rarity, Money/s)
      3. Auto Steal by Rarity + Auto Teleport
      4. Dynamic Steal Speed (hitung speed otomatis saat mencuri / carry)
      5. Auto Farm Loop: Treadmill -> Steal -> Place di Kandang -> Treadmill
      6. Anti-AFK
]]

local Players             = game:GetService("Players")
local CollectionService   = game:GetService("CollectionService")
local UserInputService    = game:GetService("UserInputService")
local TweenService        = game:GetService("TweenService")
local RunService          = game:GetService("RunService")
local VirtualUser         = game:GetService("VirtualUser")
local CoreGui             = game:GetService("CoreGui")
local LocalPlayer         = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoSAAPCleanup then pcall(env.__YantoSAAPCleanup) end

local alive = true
local connections = {}
local function track(c) table.insert(connections, c) return c end

print("[YantoHub] Loading SAAP All-in-One...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    -- Speed dasar
    walkSpeed      = 0,      -- 0-1000 (0 untuk tes akun alt speed 0)
    speedX2        = false,
    lockSpeed      = true,

    -- Pack Preview
    previewPack    = true,
    previewAll     = true,

    -- Auto Steal
    autoSteal      = false,
    stealMin       = "Mythical",
    autoTeleport   = true,   -- teleport ke pack & pulang
    stealDelay     = 0.6,
    maxDistance    = 500,

    -- Dynamic Steal Speed
    dynamicSpeed   = true,   -- override speed saat mencuri/carry
    targetEscape   = 1.2,    -- target waktu kabur (detik) untuk kalkulasi speed
    minDynamicSpd  = 150,
    maxDynamicSpd  = 600,

    -- Auto Farm Loop
    autoFarm       = false,
    trainDuration  = 30,
    trainInterval  = 0.8,

    -- Anti-AFK
    antiAfk        = true,
    afkInterval    = 15,
}

local State = {
    mode              = "IDLE", -- IDLE / TRAIN / STEAL / PLACE
    cycle             = 0,
    lastActivity      = tick(),
    trainElapsed      = 0,
    afkTaps           = 0,
    dynamicSpeedNow   = 0,      -- >0 berarti override aktif
    lastCalcSpeed     = 0,
    lastDistance      = 0,
    carrying          = false,
}

local RARITY_ORDER = {
    "Primordial", "Eternal", "Omniversal", "Divine", "Cosmic",
    "Mythical", "Legendary", "Epic", "Rare", "Uncommon", "Common", "Exclusive"
}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do
    RARITY_INDEX[string.lower(name)] = i
end

local RARITY_KEYS = {"rarity", "tier", "grade", "rank", "quality"}
local UNIT_KEYS   = {"unit", "character", "anime", "char", "name", "packunit"}
local INCOME_KEYS = {"income", "money", "cash", "persecond", "persec", "money/s", "cashsec", "earn", "rate"}

local TREADMILL_PAT = {"treadmill", "train", "speed", "run", "latihan"}
local STEAL_PAT     = {"steal", "grab", "take", "pickup", "curi", "collect"}
local PLACE_PAT     = {"place", "drop", "store", "cage", "kandang", "base", "pen", "put", "taruh"}

-- ============================================================
-- THEME & HELPER UI
-- ============================================================
local Theme = {
    Bg      = Color3.fromRGB(12, 12, 15),
    Card    = Color3.fromRGB(20, 20, 24),
    Tile    = Color3.fromRGB(30, 30, 36),
    Input   = Color3.fromRGB(24, 24, 28),
    Accent  = Color3.fromRGB(209, 37, 109),
    Accent2 = Color3.fromRGB(120, 80, 255),
    Outline = Color3.fromRGB(42, 42, 50),
    Text    = Color3.fromRGB(238, 238, 244),
    Muted   = Color3.fromRGB(140, 140, 152),
    Ok      = Color3.fromRGB(120, 230, 160),
    Bad     = Color3.fromRGB(255, 100, 110),
    Warn    = Color3.fromRGB(255, 196, 64),
}

local F = {}
pcall(function()
    F.R = Font.fromEnum(Enum.Font.Gotham)
    F.M = Font.fromEnum(Enum.Font.GothamMedium)
    F.B = Font.fromEnum(Enum.Font.GothamBold)
end)

local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do o[k] = v end
    if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
    if o:IsA("GuiButton") then o.AutoButtonColor = false end
    if props and props.FontFace == nil and F.M and (o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox")) then
        pcall(function() o.FontFace = F.M end)
    end
    if parent then o.Parent = parent end
    return o
end

local function corner(o, r)
    return mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o)
end

local function stroke(o, color, tr, thick)
    return mk("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Color = color or Theme.Outline,
        Transparency = tr or 0.35,
        Thickness = thick or 1,
    }, o)
end

local function drag(handle, target)
    local dragging, startIn, startPos = false, nil, nil
    track(handle.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging, startIn, startPos = true, i.Position, target.Position
            i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end))
    track(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - startIn
            target.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + d.X,
                startPos.Y.Scale, startPos.Y.Offset + d.Y
            )
        end
    end))
end

-- ============================================================
-- CHARACTER & SPEED CORE
-- ============================================================
local function getCharacter()
    return LocalPlayer.Character
end

local function getHumanoid()
    local char = getCharacter()
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function getRootPart()
    local char = getCharacter()
    if not char then return nil end
    return char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
end

local function getEffectiveBaseSpeed()
    local target = Settings.walkSpeed * (Settings.speedX2 and 2 or 1)
    return math.clamp(target, 0, 5000)
end

local function applySpeedForce()
    local hum = getHumanoid()
    if not hum then return end
    local target
    if State.dynamicSpeedNow > 0 then
        target = State.dynamicSpeedNow
    else
        if not Settings.lockSpeed then return end
        target = getEffectiveBaseSpeed()
    end
    if math.abs(hum.WalkSpeed - target) > 0.2 then
        pcall(function() hum.WalkSpeed = target end)
    end
end

-- Heartbeat override: menangani penalti carry & dynamic speed
track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
end))

LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    applySpeedForce()
end)

-- ============================================================
-- ANTI-AFK
-- ============================================================
local function touchActivity()
    State.lastActivity = tick()
end

local function doVirtualTap()
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton1(Vector2.new(0, 0))
    end)
end

task.spawn(function()
    while alive do
        if Settings.antiAfk then
            local idle = tick() - State.lastActivity
            if idle >= Settings.afkInterval then
                doVirtualTap()
                State.afkTaps = State.afkTaps + 1
                touchActivity()
            end
        end
        task.wait(1)
    end
end)

track(UserInputService.InputBegan:Connect(function(_, gpe)
    if not gpe then touchActivity() end
end))

-- ============================================================
-- UTIL PACK / PROMPT / POSISI
-- ============================================================
local function hasAny(name, keys)
    local l = string.lower(tostring(name or ""))
    for _, k in ipairs(keys) do
        if string.find(l, k, 1, true) then return true end
    end
    return false
end

local function parseNum(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then
        local n = v:match("[%d%.]+")
        return n and tonumber(n) or nil
    end
    return nil
end

local function getRarityScore(str)
    if not str then return 999 end
    local l = string.lower(tostring(str))
    for name, idx in pairs(RARITY_INDEX) do
        if string.find(l, name, 1, true) then return idx end
    end
    return 999
end

local function getPos(obj)
    if not obj then return nil end
    if obj:IsA("BasePart") then return obj.Position end
    if obj.PrimaryPart then return obj.PrimaryPart.Position end
    local part = obj:FindFirstChildWhichIsA("BasePart", true)
    return part and part.Position
end

local function isPackObject(obj)
    if not obj or (not obj:IsA("Model") and not obj:IsA("BasePart")) then return false end
    local tags = CollectionService:GetTags(obj)
    for _, t in ipairs(tags) do
        local lt = string.lower(t)
        if string.find(lt, "pack") or string.find(lt, "spawned") or string.find(lt, "placed") or string.find(lt, "anime") then
            return true
        end
    end
    local n = string.lower(obj.Name)
    if string.find(n, "pack") or string.find(n, "crate") or string.find(n, "anime") then
        return true
    end
    return false
end

local function extractPackInfo(obj)
    local info = { unit = nil, rarity = nil, income = nil }

    for k, v in pairs(obj:GetAttributes()) do
        if not info.unit   and hasAny(k, UNIT_KEYS)   and type(v) == "string" then info.unit = v end
        if not info.rarity and hasAny(k, RARITY_KEYS) then info.rarity = tostring(v) end
        if not info.income and hasAny(k, INCOME_KEYS) then info.income = parseNum(v) end
    end

    for _, c in ipairs(obj:GetDescendants()) do
        if c:IsA("ValueBase") then
            local ok, v = pcall(function() return c.Value end)
            if ok and v ~= nil then
                if not info.unit   and hasAny(c.Name, UNIT_KEYS)   and type(v) == "string" then info.unit = v end
                if not info.rarity and hasAny(c.Name, RARITY_KEYS) then info.rarity = tostring(v) end
                if not info.income and hasAny(c.Name, INCOME_KEYS) then info.income = parseNum(v) end
            end
        elseif c:IsA("ProximityPrompt") then
            local txt = tostring(c.ObjectText or "") .. " " .. tostring(c.ActionText or "")
            for _, r in ipairs(RARITY_ORDER) do
                if not info.rarity and string.find(string.lower(txt), string.lower(r), 1, true) then
                    info.rarity = r
                end
            end
        end
    end

    return info
end

local function firePrompt(prompt)
    if not prompt then return false end
    local ok = false
    if fireproximityprompt then
        ok = pcall(fireproximityprompt, prompt)
    end
    if not ok and fireprompt then
        ok = pcall(fireprompt, prompt)
    end
    if not ok and getconnections then
        pcall(function()
            for _, c in ipairs(getconnections(prompt.Triggered)) do
                pcall(function() c:Fire() end)
                ok = true
            end
        end)
    end
    return ok
end

local function findPromptByPatterns(patterns, requireEnabled)
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            if (not requireEnabled) or d.Enabled then
                local chain = ""
                local p = d.Parent
                for _ = 1, 4 do
                    if not p then break end
                    chain = chain .. " " .. string.lower(p.Name)
                    p = p.Parent
                end
                local text = string.lower(d.Name) .. " " ..
                             string.lower(tostring(d.ActionText or "")) .. " " ..
                             string.lower(tostring(d.ObjectText or "")) .. " " .. chain
                for _, pat in ipairs(patterns) do
                    if string.find(text, string.lower(pat), 1, true) then
                        return d
                    end
                end
            end
        end
    end
    return nil
end

local function teleportRootTo(pos, yOffset)
    local root = getRootPart()
    if not root or not pos then return false end
    local target = pos + Vector3.new(0, yOffset or 3, 0)
    pcall(function()
        root.CFrame = CFrame.new(target)
    end)
    return true
end

-- ============================================================
-- DETEKSI CARRY PACK
-- ============================================================
local function isCarryingPack()
    local char = getCharacter()
    if not char then return false end

    for k, v in pairs(char:GetAttributes()) do
        local kl = string.lower(k)
        if kl:find("carry") or kl:find("haspack") or kl:find("holding") or kl:find("stealing") then
            if v == true or (type(v) == "string" and v ~= "") or (type(v) == "number" and v > 0) then
                return true
            end
        end
    end

    for _, t in ipairs(CollectionService:GetTags(char)) do
        local lt = string.lower(t)
        if lt:find("carry") or lt:find("pack") or lt:find("steal") then return true end
    end

    for _, c in ipairs(char:GetChildren()) do
        if c:IsA("Model") or c:IsA("Accessory") or c:IsA("BasePart") then
            local cn = string.lower(c.Name)
            if cn:find("pack") or cn:find("anime") or cn:find("crate") or cn:find("carry") then
                return true
            end
        end
    end

    return false
end

-- ============================================================
-- CARI PACK TERBAIK
-- ============================================================
local function findBestPack()
    local minScore = getRarityScore(Settings.stealMin)
    local root = getRootPart()
    if not root then return nil end

    local best, bestScore, bestDist = nil, 999, math.huge
    for _, d in ipairs(workspace:GetDescendants()) do
        if isPackObject(d) then
            local info = extractPackInfo(d)
            local score = getRarityScore(info.rarity)
            if score <= minScore then
                local pos = getPos(d)
                if pos then
                    local dist = (root.Position - pos).Magnitude
                    if dist <= Settings.maxDistance then
                        if score < bestScore or (score == bestScore and dist < bestDist) then
                            best, bestScore, bestDist = d, score, dist
                        end
                    end
                end
            end
        end
    end
    return best
end

-- ============================================================
-- CARI POSISI KANDANG / HOME
-- ============================================================
local function findHomePos()
    local prompt = findPromptByPatterns(PLACE_PAT, false)
    if prompt then
        local pos = getPos(prompt.Parent)
        if pos then return pos, prompt end
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if (d:IsA("Model") or d:IsA("BasePart")) and hasAny(d.Name, {"cage", "kandang", "base", "pen", "drop", "home"}) then
            local pos = getPos(d)
            if pos then
                local p = d:FindFirstChildWhichIsA("ProximityPrompt", true)
                return pos, p
            end
        end
    end
    return nil, nil
end

-- ============================================================
-- KALKULASI DYNAMIC SPEED
-- ============================================================
local function calculateDynamicSpeed(packPos, homePos)
    if not packPos or not homePos then
        return Settings.minDynamicSpd
    end
    local dist = (packPos - homePos).Magnitude
    State.lastDistance = dist
    local needed = dist / math.max(0.2, Settings.targetEscape)
    needed = math.clamp(needed, Settings.minDynamicSpd, Settings.maxDynamicSpd)
    State.lastCalcSpeed = needed
    return needed
end

-- ============================================================
-- AKSI STEAL + TELEPORT + DYNAMIC SPEED
-- ============================================================
local function performTeleportSteal()
    local pack = findBestPack()
    if not pack then return false, "no_pack" end

    local packPos = getPos(pack)
    if not packPos then return false, "no_pack_pos" end

    local homePos, homePrompt = findHomePos()

    -- 1) Aktifkan dynamic speed sebelum/saat mendekat
    if Settings.dynamicSpeed then
        local spd = calculateDynamicSpeed(packPos, homePos)
        State.dynamicSpeedNow = spd
        applySpeedForce()
    end

    -- 2) Teleport ke pack
    if Settings.autoTeleport then
        teleportRootTo(packPos, 3)
        task.wait(0.12)
    else
        local hum = getHumanoid()
        if hum then pcall(function() hum:MoveTo(packPos) end) end
        task.wait(0.4)
    end

    -- 3) Cari & trigger prompt steal
    local prompt = pack:FindFirstChildWhichIsA("ProximityPrompt", true)
    if not prompt then
        prompt = findPromptByPatterns(STEAL_PAT, true)
    end
    local fired = false
    if prompt then
        fired = firePrompt(prompt)
    end
    touchActivity()

    -- 4) Tunggu carry terdeteksi (max ~0.35s)
    local waited = 0
    while waited < 0.35 do
        if isCarryingPack() then break end
        task.wait(0.05)
        waited = waited + 0.05
    end
    State.carrying = isCarryingPack()

    -- 5) Pastikan dynamic speed tetap aktif saat carry
    if Settings.dynamicSpeed then
        local spd = State.lastCalcSpeed > 0 and State.lastCalcSpeed or Settings.minDynamicSpd
        State.dynamicSpeedNow = spd
        applySpeedForce()
    end

    -- 6) Teleport pulang ke kandang jika autoTeleport
    if Settings.autoTeleport then
        if homePos then
            teleportRootTo(homePos, 3)
            task.wait(0.12)
        else
            -- fallback: cari ulang setelah delay
            task.wait(0.1)
            local hp2, hpPrompt2 = findHomePos()
            if hp2 then
                homePos, homePrompt = hp2, hpPrompt2
                teleportRootTo(homePos, 3)
                task.wait(0.12)
            end
        end
    end

    -- 7) Trigger prompt place/drop di kandang
    local placePrompt = homePrompt or findPromptByPatterns(PLACE_PAT, true)
    if placePrompt then
        firePrompt(placePrompt)
    end

    -- 8) Biarkan dynamic speed aktif sebentar untuk escape, lalu restore
    task.delay(1.2, function()
        if State.dynamicSpeedNow > 0 and not isCarryingPack() then
            State.dynamicSpeedNow = 0
            applySpeedForce()
        end
    end)

    return fired or State.carrying, "ok"
end

-- ============================================================
-- PACK PREVIEW
-- ============================================================
local previewGui = Instance.new("ScreenGui")
previewGui.Name = "YantoPackPreview"
previewGui.ResetOnSpawn = false
previewGui.DisplayOrder = 998
pcall(function()
    if gethui then previewGui.Parent = gethui() else previewGui.Parent = CoreGui end
end)

local previewLabels = {}

local function fmtMoney(n)
    if not n then return "?" end
    n = tonumber(n) or 0
    if n >= 1e9 then return string.format("%.2fB/s", n / 1e9) end
    if n >= 1e6 then return string.format("%.2fM/s", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK/s", n / 1e3) end
    return tostring(math.floor(n)) .. "/s"
end

local function updatePreviewLabel(pack, info)
    if not Settings.previewPack then
        if previewLabels[pack] then
            pcall(function() previewLabels[pack]:Destroy() end)
            previewLabels[pack] = nil
        end
        return
    end

    local root = (pack:IsA("Model") and (pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart", true))) or pack
    if not root then return end

    local bg = previewLabels[pack]
    if bg and not bg.Parent then
        previewLabels[pack] = nil
        bg = nil
    end

    if not bg then
        bg = Instance.new("BillboardGui")
        bg.Name = "YantoPreview"
        bg.Size = UDim2.fromOffset(170, 54)
        bg.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
        bg.AlwaysOnTop = true
        bg.MaxDistance = 220
        bg.Adornee = root
        bg.Parent = root

        local frame = Instance.new("Frame")
        frame.Size = UDim2.fromScale(1, 1)
        frame.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
        frame.BackgroundTransparency = 0.15
        frame.Parent = bg
        corner(frame, 8)

        mk("TextLabel", {
            Name = "Unit",
            Position = UDim2.fromOffset(6, 4),
            Size = UDim2.new(1, -12, 0, 18),
            BackgroundTransparency = 1,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 12,
            FontFace = F.B,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Text = "",
        }, frame)
        mk("TextLabel", {
            Name = "Rarity",
            Position = UDim2.fromOffset(6, 21),
            Size = UDim2.new(1, -12, 0, 14),
            BackgroundTransparency = 1,
            TextColor3 = Color3.fromRGB(255, 200, 80),
            TextSize = 10,
            FontFace = F.M,
            TextXAlignment = Enum.TextXAlignment.Left,
            Text = "",
        }, frame)
        mk("TextLabel", {
            Name = "Money",
            Position = UDim2.fromOffset(6, 35),
            Size = UDim2.new(1, -12, 0, 14),
            BackgroundTransparency = 1,
            TextColor3 = Color3.fromRGB(120, 230, 160),
            TextSize = 10,
            FontFace = F.M,
            TextXAlignment = Enum.TextXAlignment.Left,
            Text = "",
        }, frame)

        previewLabels[pack] = bg
    end

    local frame = bg:FindFirstChildOfClass("Frame")
    if frame then
        frame.Unit.Text   = "Unit: " .. (info.unit or "?")
        frame.Rarity.Text = "Rarity: " .. (info.rarity or "?")
        frame.Money.Text  = "Money: " .. fmtMoney(info.income)
    end
end

task.spawn(function()
    while alive do
        for pack, bg in pairs(previewLabels) do
            if not pack or not pack.Parent then
                pcall(function() bg:Destroy() end)
                previewLabels[pack] = nil
            end
        end

        if Settings.previewPack then
            for _, d in ipairs(workspace:GetDescendants()) do
                if isPackObject(d) then
                    local info = extractPackInfo(d)
                    if info.unit or info.rarity or info.income then
                        local score = getRarityScore(info.rarity)
                        if Settings.previewAll or score <= getRarityScore(Settings.stealMin) then
                            updatePreviewLabel(d, info)
                        end
                    end
                end
            end
        end
        task.wait(1.5)
    end
end)

-- ============================================================
-- AUTO STEAL STANDALONE
-- ============================================================
task.spawn(function()
    while alive do
        if Settings.autoSteal and not Settings.autoFarm then
            local ok, reason = performTeleportSteal()
            if ok then
                task.wait(Settings.stealDelay)
            else
                task.wait(0.8)
            end
        else
            task.wait(0.4)
        end
    end
end)

-- ============================================================
-- AUTO FARM LOOP: TREADMILL -> STEAL -> PLACE
-- ============================================================
local function doTrainStep()
    local prompt = findPromptByPatterns(TREADMILL_PAT, true)
    if prompt then
        local pos = getPos(prompt.Parent)
        if pos then
            teleportRootTo(pos, 3)
            task.wait(0.12)
        end
        firePrompt(prompt)
        touchActivity()
        return true
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if (d:IsA("Model") or d:IsA("BasePart")) and hasAny(d.Name, TREADMILL_PAT) then
            local pos = getPos(d)
            if pos then
                teleportRootTo(pos, 3)
                task.wait(0.12)
                local p = d:FindFirstChildWhichIsA("ProximityPrompt", true)
                if p then firePrompt(p) end
                touchActivity()
                return true
            end
        end
    end
    return false
end

task.spawn(function()
    task.wait(1)
    while alive do
        if not Settings.autoFarm then
            if State.mode ~= "IDLE" then
                State.mode = "IDLE"
                State.trainElapsed = 0
            end
            task.wait(0.4)
        else
            if State.mode == "IDLE" then
                State.mode = "TRAIN"
                State.trainElapsed = 0
            end

            if State.mode == "TRAIN" then
                while Settings.autoFarm and State.mode == "TRAIN" and State.trainElapsed < Settings.trainDuration do
                    if not doTrainStep() then
                        State.trainElapsed = Settings.trainDuration
                        break
                    end
                    task.wait(Settings.trainInterval)
                    State.trainElapsed = State.trainElapsed + Settings.trainInterval
                end
                if Settings.autoFarm and State.mode == "TRAIN" then
                    State.mode = "STEAL"
                end

            elseif State.mode == "STEAL" then
                local ok = performTeleportSteal()
                if ok then
                    task.wait(0.8)
                    State.mode = "PLACE"
                else
                    task.wait(1.2)
                    State.mode = "TRAIN"
                    State.trainElapsed = 0
                end

            elseif State.mode == "PLACE" then
                local homePos, homePrompt = findHomePos()
                if homePos and Settings.autoTeleport then
                    teleportRootTo(homePos, 3)
                    task.wait(0.12)
                end
                local p = homePrompt or findPromptByPatterns(PLACE_PAT, true)
                if p then firePrompt(p) end

                task.wait(0.6)
                State.cycle = State.cycle + 1
                State.mode = "TRAIN"
                State.trainElapsed = 0
            end

            task.wait(0.3)
        end
    end
end)

-- ============================================================
-- UI SIMPEL
-- ============================================================
local gui = mk("ScreenGui", {
    Name = "YantoHubSAAP",
    ResetOnSpawn = false,
    DisplayOrder = 999,
})
do
    local done = false
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then gui.Parent = h; done = true end
    end
    if not done then
        pcall(function() gui.Parent = CoreGui end)
        if not gui.Parent then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
    end
end

local W, H = 430, 440
local main = mk("Frame", {
    Name = "Main",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(W, H),
    BackgroundColor3 = Theme.Bg,
    BackgroundTransparency = 0.02,
}, gui)
corner(main, 12)
stroke(main, Theme.Outline, 0.1)

local cam = workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(800, 400)
mk("UIScale", { Scale = math.max(0.55, math.min(1, (vp.X - 16) / W, (vp.Y - 16) / H)) }, main)

-- Header
local header = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 44),
    BackgroundTransparency = 1,
    Active = true,
}, main)

local logo = mk("Frame", {
    Position = UDim2.fromOffset(12, 10),
    Size = UDim2.fromOffset(24, 24),
    BackgroundColor3 = Theme.Accent,
}, header)
corner(logo, 7)
mk("TextLabel", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "Y",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 13,
    FontFace = F.B,
}, logo)

mk("TextLabel", {
    Position = UDim2.fromOffset(44, 0),
    Size = UDim2.new(1, -90, 0, 44),
    BackgroundTransparency = 1,
    Text = "YantoHub · Steal Anime Pack",
    TextColor3 = Theme.Text,
    TextSize = 13,
    FontFace = F.B,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local closeB = mk("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -10, 0.5, 0),
    Size = UDim2.fromOffset(26, 26),
    BackgroundTransparency = 1,
    Text = "✕",
    TextColor3 = Theme.Muted,
    TextSize = 13,
}, header)
closeB.MouseButton1Click:Connect(function()
    alive = false
    if env.__YantoSAAPCleanup then env.__YantoSAAPCleanup() end
end)

mk("Frame", {
    Position = UDim2.fromOffset(0, 44),
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = Theme.Outline,
}, main)
drag(header, main)

-- Status bar
local statusBar = mk("Frame", {
    Position = UDim2.new(0, 10, 1, -28),
    Size = UDim2.new(1, -20, 0, 20),
    BackgroundTransparency = 1,
}, main)
local statusLabel = mk("TextLabel", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "State: IDLE | Speed: 0 | Calc: 0",
    TextColor3 = Theme.Muted,
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, statusBar)

-- Scroll
local scroll = mk("ScrollingFrame", {
    Position = UDim2.fromOffset(10, 52),
    Size = UDim2.new(1, -20, 1, -86),
    BackgroundTransparency = 1,
    ScrollBarThickness = 2,
    ScrollBarImageColor3 = Theme.Accent,
    CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, main)
mk("UIListLayout", {
    Padding = UDim.new(0, 6),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, scroll)

local layoutOrder = 0
local function nextOrder()
    layoutOrder = layoutOrder + 1
    return layoutOrder
end

local function addSection(title)
    local card = mk("Frame", {
        LayoutOrder = nextOrder(),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Card,
    }, scroll)
    corner(card, 10)
    mk("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
    }, card)
    mk("UIListLayout", { Padding = UDim.new(0, 6) }, card)
    mk("TextLabel", {
        LayoutOrder = nextOrder(),
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        Text = title,
        TextColor3 = Theme.Text,
        TextSize = 12,
        FontFace = F.B,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)
    return card
end

local function addRow(parent, title, desc)
    local row = mk("Frame", {
        LayoutOrder = nextOrder(),
        Size = UDim2.new(1, 0, 0, desc and 42 or 32),
        BackgroundColor3 = Theme.Tile,
    }, parent)
    corner(row, 8)
    mk("TextLabel", {
        Position = UDim2.fromOffset(10, desc and 4 or 0),
        Size = UDim2.new(1, -90, 0, desc and 18 or 32),
        BackgroundTransparency = 1,
        Text = title,
        TextColor3 = Theme.Text,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, row)
    if desc then
        mk("TextLabel", {
            Position = UDim2.fromOffset(10, 21),
            Size = UDim2.new(1, -90, 0, 14),
            BackgroundTransparency = 1,
            Text = desc,
            TextColor3 = Theme.Muted,
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, row)
    end
    return row
end

local function addToggle(parent, title, desc, default, cb)
    local state = default == true
    local row = addRow(parent, title, desc)
    local pill = mk("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.fromOffset(36, 18),
        BackgroundColor3 = state and Theme.Accent or Theme.Outline,
    }, row)
    corner(pill, 9)
    local knob = mk("Frame", {
        Position = state and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2),
        Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.new(1, 1, 1),
    }, pill)
    corner(knob, 7)
    local btn = mk("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
    }, row)
    btn.MouseButton1Click:Connect(function()
        state = not state
        pill.BackgroundColor3 = state and Theme.Accent or Theme.Outline
        local goal = state and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2)
        pcall(function() TweenService:Create(knob, TweenInfo.new(0.12), { Position = goal }):Play() end)
        if cb then cb(state) end
    end)
    return state
end

local function addButton(parent, text, color, cb)
    local b = mk("TextButton", {
        LayoutOrder = nextOrder(),
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundColor3 = color or Theme.Accent,
        Text = text,
        TextColor3 = Color3.new(1, 1, 1),
        TextSize = 11,
        FontFace = F.B,
    }, parent)
    corner(b, 8)
    b.MouseButton1Click:Connect(function() if cb then cb() end end)
    return b
end

-- 1. SPEED
local sSpeed = addSection("⚡ SPEED & DYNAMIC")
local sliderRow = addRow(sSpeed, "WalkSpeed (0 - 1000)", "0 = tes akun alt speed 0")
local valLabel = mk("TextLabel", {
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -8, 2, 0),
    Size = UDim2.fromOffset(60, 16),
    BackgroundTransparency = 1,
    Text = tostring(Settings.walkSpeed),
    TextColor3 = Theme.Accent,
    TextSize = 11,
    FontFace = F.B,
    TextXAlignment = Enum.TextXAlignment.Right,
}, sliderRow)

local bar = mk("Frame", {
    Position = UDim2.fromOffset(10, 24),
    Size = UDim2.new(1, -80, 0, 6),
    BackgroundColor3 = Theme.Input,
}, sliderRow)
corner(bar, 3)
local fill = mk("Frame", {
    Size = UDim2.new(Settings.walkSpeed / 1000, 0, 1, 0),
    BackgroundColor3 = Theme.Accent,
}, bar)
corner(fill, 3)

local function setWalk(v)
    v = math.clamp(math.floor(v + 0.5), 0, 1000)
    Settings.walkSpeed = v
    fill.Size = UDim2.new(v / 1000, 0, 1, 0)
    valLabel.Text = tostring(v)
    applySpeedForce()
end

local draggingSlider = false
local function updateSlider(x)
    local frac = math.clamp((x - bar.AbsolutePosition.X) / math.max(1, bar.AbsoluteSize.X), 0, 1)
    setWalk(frac * 1000)
end
bar.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
        draggingSlider = true
        updateSlider(i.Position.X)
    end
end)
track(UserInputService.InputChanged:Connect(function(i)
    if draggingSlider and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
        updateSlider(i.Position.X)
    end
end))
track(UserInputService.InputEnded:Connect(function(i)
    if draggingSlider and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1) then
        draggingSlider = false
    end
end))

addToggle(sSpeed, "Speed x2", "Kalikan WalkSpeed dasar dengan 2", false, function(v)
    Settings.speedX2 = v
    applySpeedForce()
end)
addToggle(sSpeed, "Lock Speed", "Tahan speed saat respawn", true, function(v)
    Settings.lockSpeed = v
    applySpeedForce()
end)
addToggle(sSpeed, "Dynamic Steal Speed", "Hitung & paksa speed tinggi saat steal/carry walau base 0", true, function(v)
    Settings.dynamicSpeed = v
    if not v then State.dynamicSpeedNow = 0 end
    applySpeedForce()
end)
addButton(sSpeed, "Reset Speed ke 16", Theme.Warn, function()
    Settings.speedX2 = false
    setWalk(16)
end)

-- 2. PACK PREVIEW
local sPrev = addSection("👁 PACK PREVIEW")
addToggle(sPrev, "Aktifkan Preview Pack", "Tampilkan Unit, Rarity, Money/s di atas pack", true, function(v)
    Settings.previewPack = v
end)
addToggle(sPrev, "Preview Semua Rarity", "OFF = hanya rarity di atas filter Auto Steal", true, function(v)
    Settings.previewAll = v
end)

-- 3. AUTO STEAL
local sSteal = addSection("🥷 AUTO STEAL + TELEPORT")
addToggle(sSteal, "Auto Steal", "Curi pack sesuai rarity minimum", false, function(v)
    Settings.autoSteal = v
end)
addToggle(sSteal, "Auto Teleport", "Teleport ke pack & pulang ke kandang", true, function(v)
    Settings.autoTeleport = v
end)

local rarityRow = addRow(sSteal, "Min Rarity", "Klik untuk ganti rarity minimum")
local rarityVal = mk("TextLabel", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -8, 0.5, 0),
    Size = UDim2.fromOffset(80, 22),
    BackgroundColor3 = Theme.Input,
    Text = Settings.stealMin,
    TextColor3 = Theme.Accent,
    TextSize = 10,
    FontFace = F.B,
}, rarityRow)
corner(rarityVal, 6)
local rarityIdx = 1
for i, r in ipairs(RARITY_ORDER) do
    if string.lower(r) == string.lower(Settings.stealMin) then rarityIdx = i break end
end
local rarityClick = mk("TextButton", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "",
}, rarityRow)
rarityClick.MouseButton1Click:Connect(function()
    rarityIdx = (rarityIdx % #RARITY_ORDER) + 1
    Settings.stealMin = RARITY_ORDER[rarityIdx]
    rarityVal.Text = Settings.stealMin
end)

-- 4. AUTO FARM LOOP
local sFarm = addSection("🔄 AUTO FARM LOOP")
addToggle(sFarm, "Auto Farm Loop", "Treadmill → Steal → Place → ulang", false, function(v)
    Settings.autoFarm = v
    if not v then State.mode = "IDLE" end
end)

local trainRow = addRow(sFarm, "Durasi Treadmill (detik)", "Default 30 detik per siklus")
local trainBox = mk("TextBox", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -8, 0.5, 0),
    Size = UDim2.fromOffset(56, 22),
    BackgroundColor3 = Theme.Input,
    Text = tostring(Settings.trainDuration),
    TextColor3 = Theme.Text,
    TextSize = 10,
    ClearTextOnFocus = false,
}, trainRow)
corner(trainBox, 6)
trainBox.FocusLost:Connect(function()
    local n = tonumber(trainBox.Text)
    if n and n >= 5 then
        Settings.trainDuration = n
        trainBox.Text = tostring(math.floor(n))
    else
        trainBox.Text = tostring(Settings.trainDuration)
    end
end)

-- 5. ANTI-AFK
local sAfk = addSection("🛡 ANTI-AFK")
addToggle(sAfk, "Anti-AFK Aktif", "Tap virtual otomatis saat idle", true, function(v)
    Settings.antiAfk = v
    if v then touchActivity() end
end)
addButton(sAfk, "Test Tap Sekarang", Theme.Accent2, function()
    doVirtualTap()
    touchActivity()
end)

-- Live status
task.spawn(function()
    while alive do
        local hum = getHumanoid()
        local curSpeed = hum and math.floor(hum.WalkSpeed + 0.5) or 0
        statusLabel.Text = string.format(
            "State: %s | WS: %d | Calc: %d | Dist: %d | Cycle: %d",
            State.mode,
            curSpeed,
            math.floor(State.lastCalcSpeed or 0),
            math.floor(State.lastDistance or 0),
            State.cycle
        )
        task.wait(0.4)
    end
end)

task.defer(function()
    task.wait(0.3)
    applySpeedForce()
end)

env.__YantoSAAPCleanup = function()
    alive = false
    State.dynamicSpeedNow = 0
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    for _, bg in pairs(previewLabels) do
        pcall(function() bg:Destroy() end)
    end
    pcall(function() previewGui:Destroy() end)
    pcall(function() gui:Destroy() end)
end

print("[YantoHub] Loaded OK — SAAP All-in-One + Dynamic Steal Speed")