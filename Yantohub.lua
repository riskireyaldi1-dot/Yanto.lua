--[[
    YantoHub — Steal an Anime Pack (v2)
    Perbaikan v2:
      - Auto Steal: deteksi pack lebih toleran (rarity tak terbaca tetap diterima,
        baca teks GUI, deteksi lewat ProximityPrompt), pack milik sendiri dilewati,
        retry + blacklist, HoldDuration prompt dipaksa 0
      - Cache pack (DescendantAdded) -> tidak scan workspace tiap 1.5 detik
      - Farm loop tidak double place lagi
      - Dynamic speed punya watchdog (tidak nyangkut)
      - Koneksi event ikut dibersihkan saat cleanup
      - Fix posisi label slider + urutan judul section UI
      - Tombol Debug Scan + Set Home manual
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

print("[YantoHub] Loading SAAP v2...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    -- Speed dasar
    walkSpeed      = 0,
    speedX2        = false,
    lockSpeed      = true,

    -- Pack Preview
    previewPack    = true,
    previewAll     = true,
    previewRange   = 250,

    -- Auto Steal
    autoSteal          = false,
    stealMin           = "Mythical",
    allowUnknownRarity = true,   -- terima pack yang rarity-nya tidak terbaca
    autoTeleport       = true,
    stealDelay         = 0.6,
    maxDistance        = 3000,
    stealRetries       = 3,

    -- Dynamic Steal Speed
    dynamicSpeed   = true,
    targetEscape   = 1.2,
    minDynamicSpd  = 150,
    maxDynamicSpd  = 600,
    dynamicHold    = 8,          -- batas maksimal (detik) override speed aktif

    -- Auto Farm Loop
    autoFarm       = false,
    trainDuration  = 30,
    trainInterval  = 0.8,

    -- Anti-AFK
    antiAfk        = true,
    afkInterval    = 15,

    -- Home manual (diisi tombol "Set Home")
    homePos        = nil,
}

local State = {
    mode            = "IDLE",
    cycle           = 0,
    lastActivity    = tick(),
    trainElapsed    = 0,
    afkTaps         = 0,
    dynamicSpeedNow = 0,
    dynamicToken    = 0,
    dynamicSince    = 0,
    lastCalcSpeed   = 0,
    lastDistance    = 0,
    carrying        = false,
    lastReason      = "-",
    lastFind        = { cand = 0, ok = 0, own = 0, rar = 0, far = 0, black = 0, nopos = 0 },
}

local RARITY_ORDER = {
    "Primordial", "Eternal", "Omniversal", "Divine", "Cosmic",
    "Mythical", "Legendary", "Epic", "Rare", "Uncommon", "Common", "Exclusive"
}

local RARITY_KEYS = {"rarity", "tier", "grade", "rank", "quality"}
local UNIT_KEYS   = {"unit", "character", "anime", "char", "name", "packunit"}
local INCOME_KEYS = {"income", "money", "cash", "persecond", "persec", "money/s", "cashsec", "earn", "rate"}

local TREADMILL_PAT = {"treadmill", "train", "speed", "run", "latihan"}
local STEAL_PAT     = {"steal", "grab", "take", "pickup", "curi", "collect", "ambil"}
local PLACE_PAT     = {"place", "drop", "store", "cage", "kandang", "taruh", "deposit", "letakkan", "simpan"}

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

local function setDynamic(speed)
    State.dynamicToken = State.dynamicToken + 1
    State.dynamicSince = tick()
    State.dynamicSpeedNow = speed
    applySpeedForce()
end

local function clearDynamic()
    State.dynamicToken = State.dynamicToken + 1
    State.dynamicSpeedNow = 0
    applySpeedForce()
end

track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
end))

-- FIX: koneksi ini sekarang ikut di-track supaya ter-disconnect saat cleanup
track(LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    if alive then applySpeedForce() end
end))

-- FIX: watchdog, dynamic speed tidak boleh nyangkut walau deteksi carry salah
task.spawn(function()
    while alive do
        if State.dynamicSpeedNow > 0 and (tick() - State.dynamicSince) > Settings.dynamicHold then
            clearDynamic()
        end
        task.wait(0.25)
    end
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

track(LocalPlayer.Idled:Connect(function()
    if Settings.antiAfk then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new(0, 0))
        end)
    end
end))

-- ============================================================
-- UTIL UMUM
-- ============================================================
local function hasAny(name, keys)
    local l = string.lower(tostring(name or ""))
    for _, k in ipairs(keys) do
        if string.find(l, k, 1, true) then return true end
    end
    return false
end

local SUFFIX = { k = 1e3, m = 1e6, b = 1e9, t = 1e12 }
local function parseNum(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then
        local n, suf = v:match("([%d%.]+)%s*([KkMmBbTt]?)")
        n = n and tonumber(n)
        if not n then return nil end
        local mul = (suf and SUFFIX[string.lower(suf)]) or 1
        return n * mul
    end
    return nil
end

-- FIX: cocokkan nama rarity terpanjang (Uncommon != Common). nil = tidak dikenali
local function getRarityScore(str)
    if str == nil then return nil end
    local l = string.lower(tostring(str))
    local bestIdx, bestLen
    for i, name in ipairs(RARITY_ORDER) do
        local ln = string.lower(name)
        if l == ln then return i end
        if string.find(l, ln, 1, true) and (not bestLen or #ln > bestLen) then
            bestIdx, bestLen = i, #ln
        end
    end
    return bestIdx
end

local function getPos(obj)
    if not obj then return nil end
    if obj:IsA("BasePart") then return obj.Position end
    if obj:IsA("Model") and obj.PrimaryPart then return obj.PrimaryPart.Position end
    local part = obj:FindFirstChildWhichIsA("BasePart", true)
    return part and part.Position
end

local function textHasAny(text, pats)
    for _, p in ipairs(pats) do
        if string.find(text, p, 1, true) then return true end
    end
    return false
end

local function promptChainText(d)
    local parts = { d.Name, tostring(d.ActionText or ""), tostring(d.ObjectText or "") }
    local p = d.Parent
    for _ = 1, 2 do
        if not p or p == workspace then break end
        table.insert(parts, p.Name)
        p = p.Parent
    end
    return string.lower(table.concat(parts, " "))
end

-- ============================================================
-- KEPEMILIKAN (supaya tidak "mencuri" pack sendiri)
-- ============================================================
local function ownerMatches(v)
    if v == nil then return false end
    if v == LocalPlayer then return true end
    local tv = tostring(v)
    return tv == LocalPlayer.Name or tv == LocalPlayer.DisplayName or tv == tostring(LocalPlayer.UserId)
end

local function ownedBySelf(inst)
    if inst.Name == LocalPlayer.Name or inst.Name == LocalPlayer.DisplayName then return true end
    for k, v in pairs(inst:GetAttributes()) do
        local kl = string.lower(k)
        if (kl:find("owner") or kl:find("player") or kl:find("user")) and ownerMatches(v) then
            return true
        end
    end
    local ov = inst:FindFirstChild("Owner")
    if ov and ov:IsA("ValueBase") then
        local ok, val = pcall(function() return ov.Value end)
        if ok and ownerMatches(val) then return true end
    end
    return false
end

local function isOwnObject(obj)
    local char = getCharacter()
    if char and (obj == char or obj:IsDescendantOf(char)) then return true end
    local cur = obj
    for _ = 1, 8 do
        if not cur or cur == workspace or cur == game then break end
        if ownedBySelf(cur) then return true end
        cur = cur.Parent
    end
    return false
end

local function findOwnBase()
    local myChar = getCharacter()
    for _, top in ipairs(workspace:GetChildren()) do
        if top ~= myChar and not Players:GetPlayerFromCharacter(top) then
            if (top:IsA("Model") or top:IsA("Folder")) and ownedBySelf(top) then return top end
            for _, ch in ipairs(top:GetChildren()) do
                if (ch:IsA("Model") or ch:IsA("Folder")) and ownedBySelf(ch) then return ch end
            end
        end
    end
    return nil
end

-- ============================================================
-- PACK: DETEKSI, CACHE, INFO
-- ============================================================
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

local candidates   = {}   -- [obj] = prompt (Instance) atau true
local placePrompts = {}   -- [prompt] = true
local weak = { __mode = "k" }
local infoCache = setmetatable({}, weak)
local blacklist = setmetatable({}, weak)

local function packRootFromPrompt(d)
    local p = d.Parent
    if p and p:IsA("Attachment") then p = p.Parent end
    if not p then return nil end
    if p:IsA("BasePart") and p.Parent and p.Parent:IsA("Model") and p.Parent ~= workspace then
        return p.Parent
    end
    return p
end

local function registerObject(d)
    if d:IsA("ProximityPrompt") then
        local text = promptChainText(d)
        if textHasAny(text, STEAL_PAT) then
            local root = packRootFromPrompt(d)
            if root and root ~= workspace then candidates[root] = d end
        end
        if textHasAny(text, PLACE_PAT) then
            placePrompts[d] = true
        end
    elseif d:IsA("Model") or d:IsA("BasePart") then
        if candidates[d] == nil and isPackObject(d) then
            candidates[d] = true
        end
    end
end

local scanning = false
local function scanWorkspace()
    if scanning then return end
    scanning = true
    task.spawn(function()
        local n = 0
        for _, d in ipairs(workspace:GetDescendants()) do
            if not alive then break end
            pcall(registerObject, d)
            n = n + 1
            if n % 400 == 0 then task.wait() end
        end
        scanning = false
    end)
end

scanWorkspace()
track(workspace.DescendantAdded:Connect(function(d)
    if alive then pcall(registerObject, d) end
end))

-- rescan berkala (jaga-jaga ActionText prompt berubah setelah spawn)
task.spawn(function()
    while alive do
        task.wait(40)
        if alive then scanWorkspace() end
    end
end)

local function extractPackInfo(obj)
    local info = { unit = nil, rarity = nil, income = nil }

    local function feed(name, v)
        if v == nil then return end
        if not info.unit   and type(v) == "string" and hasAny(name, UNIT_KEYS) then info.unit = v end
        if not info.rarity and hasAny(name, RARITY_KEYS) then info.rarity = tostring(v) end
        if not info.income and hasAny(name, INCOME_KEYS) then info.income = parseNum(v) end
    end

    for k, v in pairs(obj:GetAttributes()) do feed(k, v) end

    local desc = obj:GetDescendants()
    for i = 1, math.min(#desc, 250) do
        local c = desc[i]
        if c:IsA("ValueBase") then
            local ok, v = pcall(function() return c.Value end)
            if ok then feed(c.Name, v) end
        elseif c:IsA("ProximityPrompt") then
            local txt = string.lower(tostring(c.ObjectText or "") .. " " .. tostring(c.ActionText or ""))
            if not info.rarity then
                for _, r in ipairs(RARITY_ORDER) do
                    if string.find(txt, string.lower(r), 1, true) then info.rarity = r break end
                end
            end
        elseif c:IsA("TextLabel") then
            local txt = c.Text
            if txt and txt ~= "" then
                if not info.rarity and #txt <= 20 and getRarityScore(txt) then info.rarity = txt end
                if not info.income and string.find(txt, "/s", 1, true) then info.income = parseNum(txt) end
            end
        end
    end
    return info
end

local function getInfoCached(obj)
    local c = infoCache[obj]
    if c and (tick() - c.t) < 2 then return c.info end
    local info = extractPackInfo(obj)
    infoCache[obj] = { t = tick(), info = info }
    return info
end

-- ============================================================
-- PROMPT
-- ============================================================
local function firePrompt(prompt)
    if not prompt or not prompt.Parent then return false end
    pcall(function() prompt.HoldDuration = 0 end)
    pcall(function() prompt.RequiresLineOfSight = false end)
    pcall(function()
        if prompt.MaxActivationDistance < 40 then prompt.MaxActivationDistance = 40 end
    end)

    local ok = false
    if fireproximityprompt then
        ok = pcall(fireproximityprompt, prompt)
    end
    if not ok then
        ok = pcall(function()
            prompt:InputHoldBegin()
            task.wait(0.05)
            prompt:InputHoldEnd()
        end)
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
                if textHasAny(promptChainText(d), patterns) then
                    return d
                end
            end
        end
    end
    return nil
end

local function getStealPrompt(pack)
    local stored = candidates[pack]
    if typeof(stored) == "Instance" and stored.Parent and stored.Enabled then
        return stored
    end
    local anyEnabled
    for _, d in ipairs(pack:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled then
            if textHasAny(promptChainText(d), STEAL_PAT) then return d end
            anyEnabled = anyEnabled or d
        end
    end
    return anyEnabled
end

local function nearestPlacePrompt(pos, maxDist)
    local best, bd = nil, maxDist or math.huge
    for d, _ in pairs(placePrompts) do
        if not d.Parent then
            placePrompts[d] = nil
        elseif d.Enabled then
            local pp = getPos(d.Parent)
            if pp and pos then
                local dist = (pp - pos).Magnitude
                if dist < bd then best, bd = d, dist end
            end
        end
    end
    return best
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
        if c:IsA("Model") or c:IsA("Accessory") or c:IsA("BasePart") or c:IsA("Tool") then
            local cn = string.lower(c.Name)
            if cn:find("pack") or cn:find("anime") or cn:find("crate") or cn:find("carry") then
                return true
            end
        end
    end

    return false
end

local function packTaken(pack, baseCarry)
    if not pack.Parent then return true end
    local char = getCharacter()
    if char and pack:IsDescendantOf(char) then return true end
    if (not baseCarry) and isCarryingPack() then return true end
    return false
end

-- ============================================================
-- CARI PACK TERBAIK
-- ============================================================
local function findBestPack()
    local stats = { cand = 0, ok = 0, own = 0, rar = 0, far = 0, black = 0, nopos = 0 }
    local root = getRootPart()
    if not root then return nil, stats end

    local minScore = getRarityScore(Settings.stealMin) or 11
    local best, bestScore, bestDist = nil, 999, math.huge
    local now = tick()

    for obj, _ in pairs(candidates) do
        if (not obj.Parent) or (not obj:IsDescendantOf(workspace)) then
            candidates[obj] = nil
        else
            stats.cand = stats.cand + 1
            if blacklist[obj] and blacklist[obj] > now then
                stats.black = stats.black + 1
            elseif isOwnObject(obj) then
                stats.own = stats.own + 1
            else
                local info = getInfoCached(obj)
                local score = getRarityScore(info.rarity)
                local pass
                if score == nil then
                    pass = Settings.allowUnknownRarity
                    score = 998
                else
                    pass = score <= minScore
                end
                if not pass then
                    stats.rar = stats.rar + 1
                else
                    local pos = getPos(obj)
                    if not pos then
                        stats.nopos = stats.nopos + 1
                    else
                        local dist = (root.Position - pos).Magnitude
                        if dist > Settings.maxDistance then
                            stats.far = stats.far + 1
                        else
                            stats.ok = stats.ok + 1
                            if (not best) or score < bestScore or (score == bestScore and dist < bestDist) then
                                best, bestScore, bestDist = obj, score, dist
                            end
                        end
                    end
                end
            end
        end
    end
    return best, stats
end

-- ============================================================
-- HOME / KANDANG
-- ============================================================
local homeCache = nil

local function getHome()
    if Settings.homePos then
        return Settings.homePos, nearestPlacePrompt(Settings.homePos, 40)
    end
    if homeCache then
        return homeCache.pos, homeCache.prompt
    end

    local pos, prompt
    local base = findOwnBase()
    if base then
        for _, d in ipairs(base:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Enabled and textHasAny(promptChainText(d), PLACE_PAT) then
                prompt = d
                pos = getPos(d.Parent)
                break
            end
        end
        if not pos then
            for _, d in ipairs(base:GetDescendants()) do
                if (d:IsA("Model") or d:IsA("BasePart")) and hasAny(d.Name, PLACE_PAT) then
                    pos = getPos(d)
                    if pos then break end
                end
            end
        end
        pos = pos or getPos(base)
    end

    if not pos then
        local root = getRootPart()
        if root then
            local p = nearestPlacePrompt(root.Position, math.huge)
            if p then
                pos = getPos(p.Parent)
                prompt = p
            end
        end
    end

    if pos then homeCache = { pos = pos, prompt = prompt } end
    return pos, prompt
end

local function homeStatus()
    if Settings.homePos then return "manual" end
    if homeCache then return "auto" end
    return "-"
end

-- ============================================================
-- DYNAMIC SPEED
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
-- AKSI: STEAL (tanpa place) & PLACE (terpisah, tidak double lagi)
-- ============================================================
local function stealPack()
    local pack, stats = findBestPack()
    State.lastFind = stats
    if not pack then
        State.lastReason = "no_pack"
        return false, "no_pack"
    end

    local packPos = getPos(pack)
    if not packPos then
        State.lastReason = "no_pack_pos"
        return false, "no_pack_pos"
    end

    local homePos = getHome()
    if Settings.dynamicSpeed then
        setDynamic(calculateDynamicSpeed(packPos, homePos))
    end

    local prompt = getStealPrompt(pack)
    local baseCarry = isCarryingPack()
    local taken, fired = false, false

    for _ = 1, math.max(1, Settings.stealRetries) do
        local p = getPos(pack) or packPos
        if Settings.autoTeleport then
            teleportRootTo(p, prompt and 3 or 0.5)
            task.wait(0.12)
        else
            local hum = getHumanoid()
            if hum then pcall(function() hum:MoveTo(p) end) end
            task.wait(0.5)
        end

        if prompt and prompt.Parent then
            if firePrompt(prompt) then fired = true end
        end
        touchActivity()

        local waited = 0
        while waited < 0.4 do
            if packTaken(pack, baseCarry) then
                taken = true
                break
            end
            task.wait(0.05)
            waited = waited + 0.05
        end
        if taken then break end
    end

    State.carrying = taken

    if not taken then
        blacklist[pack] = tick() + 6
    end

    local success = taken or (fired and prompt ~= nil)
    if success then
        if Settings.dynamicSpeed then
            local spd = State.lastCalcSpeed > 0 and State.lastCalcSpeed or Settings.minDynamicSpd
            setDynamic(spd)
        end
        State.lastReason = taken and "steal_ok" or "steal_fired"
        return true, "ok"
    end

    clearDynamic()
    State.lastReason = "no_carry"
    return false, "no_carry"
end

local function placeAtHome()
    local homePos, homePrompt = getHome()

    if homePos then
        if Settings.autoTeleport then
            teleportRootTo(homePos, 3)
            task.wait(0.15)
        else
            local hum = getHumanoid()
            local t0 = tick()
            while alive and (tick() - t0) < 8 do
                local r = getRootPart()
                if not r or (r.Position - homePos).Magnitude < 10 then break end
                if hum then pcall(function() hum:MoveTo(homePos) end) end
                task.wait(0.2)
            end
        end
    end

    local p = homePrompt
    if not p or not p.Parent then
        p = nearestPlacePrompt(homePos or (getRootPart() and getRootPart().Position), 60)
    end
    if p then firePrompt(p) end
    touchActivity()

    -- lepas override speed sebentar lagi (kecuali ada steal baru yang mengambil alih)
    local tok = State.dynamicToken
    task.delay(1.0, function()
        if State.dynamicToken == tok then clearDynamic() end
    end)
end

-- ============================================================
-- PACK PREVIEW
-- ============================================================
local previewLabels = {}

local function fmtMoney(n)
    if not n then return "?" end
    n = tonumber(n) or 0
    if n >= 1e12 then return string.format("%.2fT/s", n / 1e12) end
    if n >= 1e9 then return string.format("%.2fB/s", n / 1e9) end
    if n >= 1e6 then return string.format("%.2fM/s", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK/s", n / 1e3) end
    return tostring(math.floor(n)) .. "/s"
end

local function updatePreviewLabel(pack, info)
    local root = (pack:IsA("Model") and (pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart", true))) or pack
    if not root or not root:IsA("BasePart") then return end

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
        local u, r, m = frame:FindFirstChild("Unit"), frame:FindFirstChild("Rarity"), frame:FindFirstChild("Money")
        if u then u.Text = "Unit: " .. (info.unit or "?") end
        if r then r.Text = "Rarity: " .. (info.rarity or "?") end
        if m then m.Text = "Money: " .. fmtMoney(info.income) end
    end
end

task.spawn(function()
    while alive do
        pcall(function()
            for pack, bg in pairs(previewLabels) do
                if (not pack.Parent) or (not Settings.previewPack) then
                    pcall(function() bg:Destroy() end)
                    previewLabels[pack] = nil
                end
            end

            if Settings.previewPack then
                local root = getRootPart()
                local minScore = getRarityScore(Settings.stealMin) or 11
                local count = 0
                if root then
                    for obj, _ in pairs(candidates) do
                        if count >= 60 then break end
                        if obj.Parent then
                            local pos = getPos(obj)
                            if pos and (pos - root.Position).Magnitude <= Settings.previewRange then
                                local info = getInfoCached(obj)
                                if info.unit or info.rarity or info.income then
                                    local score = getRarityScore(info.rarity)
                                    local show = Settings.previewAll
                                        or (score == nil and Settings.allowUnknownRarity)
                                        or (score ~= nil and score <= minScore)
                                    if show then
                                        updatePreviewLabel(obj, info)
                                        count = count + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end)
        task.wait(1.5)
    end
end)

-- ============================================================
-- AUTO STEAL STANDALONE
-- ============================================================
task.spawn(function()
    while alive do
        if Settings.autoSteal and not Settings.autoFarm then
            local okRun, res = pcall(function()
                local ok = stealPack()
                if ok then
                    placeAtHome()
                    task.wait(Settings.stealDelay)
                else
                    task.wait(0.8)
                end
            end)
            if not okRun then
                State.lastReason = "err: " .. tostring(res)
                task.wait(1)
            end
        else
            task.wait(0.4)
        end
    end
end)

-- ============================================================
-- AUTO FARM LOOP: TREADMILL -> STEAL -> PLACE
-- ============================================================
local trainPrompt = nil

local function doTrainStep()
    if not (trainPrompt and trainPrompt.Parent and trainPrompt.Enabled) then
        trainPrompt = findPromptByPatterns(TREADMILL_PAT, true)
    end
    local prompt = trainPrompt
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
        local okRun, err = pcall(function()
            if not Settings.autoFarm then
                if State.mode ~= "IDLE" then
                    State.mode = "IDLE"
                    State.trainElapsed = 0
                end
                task.wait(0.4)
                return
            end

            if State.mode == "IDLE" then
                State.mode = "TRAIN"
                State.trainElapsed = 0
            end

            if State.mode == "TRAIN" then
                while alive and Settings.autoFarm and State.mode == "TRAIN" and State.trainElapsed < Settings.trainDuration do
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
                local ok = stealPack()
                if ok then
                    task.wait(0.3)
                    State.mode = "PLACE"
                else
                    task.wait(1.2)
                    State.mode = "TRAIN"
                    State.trainElapsed = 0
                end

            elseif State.mode == "PLACE" then
                placeAtHome()
                task.wait(0.6)
                State.cycle = State.cycle + 1
                State.mode = "TRAIN"
                State.trainElapsed = 0
            end

            task.wait(0.3)
        end)
        if not okRun then
            State.lastReason = "err: " .. tostring(err)
            State.mode = "TRAIN"
            task.wait(1)
        end
    end
end)

-- ============================================================
-- DEBUG REPORT
-- ============================================================
local function describePrompt(d)
    return string.format("%s | act=%s | obj=%s | hold=%s | dist=%s | en=%s",
        d.Name, tostring(d.ActionText), tostring(d.ObjectText),
        tostring(d.HoldDuration), tostring(d.MaxActivationDistance), tostring(d.Enabled))
end

local function buildDebugReport()
    local L = {}
    local function add(s) L[#L + 1] = s end

    add("== YantoHub Debug ==")
    add("PlaceId " .. tostring(game.PlaceId) .. " | mode " .. State.mode
        .. " | minRarity " .. Settings.stealMin .. " | unknownOK " .. tostring(Settings.allowUnknownRarity))

    local pack, st = findBestPack()
    add(string.format("Find: cand=%d ok=%d own=%d rar=%d far=%d black=%d nopos=%d",
        st.cand, st.ok, st.own, st.rar, st.far, st.black, st.nopos))
    add("Best: " .. (pack and pack:GetFullName() or "none"))
    local hp = getHome()
    add("Home(" .. homeStatus() .. "): " .. (hp and tostring(hp) or "none"))
    add("Carrying: " .. tostring(isCarryingPack()) .. " | lastReason: " .. tostring(State.lastReason))

    add("-- Kandidat pack (maks 12) --")
    local n = 0
    for obj, pr in pairs(candidates) do
        if obj.Parent then
            n = n + 1
            if n > 12 then break end
            local info = extractPackInfo(obj)
            add(string.format("[%d] %s (%s) own=%s unit=%s rarity=%s inc=%s",
                n, obj:GetFullName(), obj.ClassName, tostring(isOwnObject(obj)),
                tostring(info.unit), tostring(info.rarity), tostring(info.income)))
            if typeof(pr) == "Instance" and pr.Parent then
                add("    prompt: " .. describePrompt(pr))
            end
            local attrs = {}
            for k, v in pairs(obj:GetAttributes()) do
                table.insert(attrs, k .. "=" .. tostring(v))
            end
            if #attrs > 0 then add("    attrs: " .. table.concat(attrs, ", ")) end
        end
    end
    if n == 0 then add("(tidak ada kandidat)") end

    add("-- Semua ProximityPrompt (maks 30) --")
    local pc = 0
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            pc = pc + 1
            if pc <= 30 then
                add("[" .. pc .. "] " .. d:GetFullName() .. " | " .. describePrompt(d))
            end
        end
    end
    add("Total prompt: " .. pc)

    return table.concat(L, "\n")
end

-- ============================================================
-- UI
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
    Text = "YantoHub v2 - Steal Anime Pack",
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
    Text = "X",
    TextColor3 = Theme.Muted,
    TextSize = 13,
}, header)
closeB.MouseButton1Click:Connect(function()
    if env.__YantoSAAPCleanup then env.__YantoSAAPCleanup() end
end)

mk("Frame", {
    Position = UDim2.fromOffset(0, 44),
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = Theme.Outline,
}, main)
drag(header, main)

-- Status bar (2 baris)
local statusBar = mk("Frame", {
    Position = UDim2.new(0, 10, 1, -40),
    Size = UDim2.new(1, -20, 0, 34),
    BackgroundTransparency = 1,
}, main)
local statusLabel = mk("TextLabel", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "State: IDLE",
    TextColor3 = Theme.Muted,
    TextSize = 10,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
}, statusBar)

-- Scroll
local scroll = mk("ScrollingFrame", {
    Position = UDim2.fromOffset(10, 52),
    Size = UDim2.new(1, -20, 1, -98),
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
    -- FIX: SortOrder harus LayoutOrder, kalau tidak judul section muncul di bawah isinya
    mk("UIListLayout", {
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, card)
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
    b.MouseButton1Click:Connect(function() if cb then cb(b) end end)
    return b
end

-- 1. SPEED
local sSpeed = addSection("SPEED & DYNAMIC")
local sliderRow = addRow(sSpeed, "WalkSpeed (0 - 1000)", "0 = tes akun alt speed 0")
-- FIX: posisi Y label sebelumnya Scale 2 (keluar dari baris)
local valLabel = mk("TextLabel", {
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -8, 0, 4),
    Size = UDim2.fromOffset(60, 16),
    BackgroundTransparency = 1,
    Text = tostring(Settings.walkSpeed),
    TextColor3 = Theme.Accent,
    TextSize = 11,
    FontFace = F.B,
    TextXAlignment = Enum.TextXAlignment.Right,
}, sliderRow)

local bar = mk("Frame", {
    Position = UDim2.fromOffset(10, 33),
    Size = UDim2.new(1, -20, 0, 6),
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
-- FIX: sekarang di-track
track(bar.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
        draggingSlider = true
        updateSlider(i.Position.X)
    end
end))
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
addToggle(sSpeed, "Dynamic Steal Speed", "Speed tinggi otomatis saat steal/carry", true, function(v)
    Settings.dynamicSpeed = v
    if not v then clearDynamic() end
end)
addButton(sSpeed, "Reset Speed ke 16", Theme.Warn, function()
    Settings.speedX2 = false
    setWalk(16)
end)

-- 2. PACK PREVIEW
local sPrev = addSection("PACK PREVIEW")
addToggle(sPrev, "Aktifkan Preview Pack", "Unit, Rarity, Money/s di atas pack", true, function(v)
    Settings.previewPack = v
end)
addToggle(sPrev, "Preview Semua Rarity", "OFF = hanya rarity sesuai filter Auto Steal", true, function(v)
    Settings.previewAll = v
end)

-- 3. AUTO STEAL
local sSteal = addSection("AUTO STEAL + TELEPORT")
addToggle(sSteal, "Auto Steal", "Curi pack sesuai rarity minimum", false, function(v)
    Settings.autoSteal = v
    if v then
        scanWorkspace()
        touchActivity()
    end
end)
addToggle(sSteal, "Auto Teleport", "Teleport ke pack & pulang ke kandang", true, function(v)
    Settings.autoTeleport = v
end)
addToggle(sSteal, "Terima Rarity Tak Terbaca", "Pack tanpa info rarity tetap dicuri", true, function(v)
    Settings.allowUnknownRarity = v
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

-- 4. HOME
local sHome = addSection("HOME / KANDANG")
addButton(sHome, "Set Home di Posisi Sekarang", Theme.Accent2, function()
    local r = getRootPart()
    if r then
        Settings.homePos = r.Position
        homeCache = nil
    end
end)
addButton(sHome, "Hapus Home Manual (pakai auto)", Theme.Tile, function()
    Settings.homePos = nil
    homeCache = nil
end)

-- 5. AUTO FARM LOOP
local sFarm = addSection("AUTO FARM LOOP")
addToggle(sFarm, "Auto Farm Loop", "Treadmill > Steal > Place > ulang", false, function(v)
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

-- 6. ANTI-AFK
local sAfk = addSection("ANTI-AFK")
addToggle(sAfk, "Anti-AFK Aktif", "Tap virtual otomatis saat idle", true, function(v)
    Settings.antiAfk = v
    if v then touchActivity() end
end)
addButton(sAfk, "Test Tap Sekarang", Theme.Accent2, function()
    doVirtualTap()
    touchActivity()
end)

-- 7. DEBUG
local sDbg = addSection("DEBUG")
local dbgBox = mk("TextBox", {
    LayoutOrder = nextOrder(),
    Size = UDim2.new(1, 0, 0, 120),
    BackgroundColor3 = Theme.Input,
    Text = "Tekan Debug Scan, hasilnya disalin ke clipboard dan tampil di sini.",
    TextColor3 = Theme.Muted,
    TextSize = 9,
    MultiLine = true,
    TextWrapped = true,
    ClearTextOnFocus = false,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
}, sDbg)
corner(dbgBox, 6)

addButton(sDbg, "Debug Scan (salin ke clipboard)", Theme.Accent, function(btn)
    local ok, report = pcall(buildDebugReport)
    if not ok then report = "Debug error: " .. tostring(report) end
    print(report)
    local copied = false
    if setclipboard then copied = pcall(setclipboard, report) end
    dbgBox.Text = string.sub(report, 1, 8000)
    btn.Text = copied and "Tersalin ke clipboard!" or "Debug selesai (clipboard tidak ada)"
    task.delay(2, function()
        if btn.Parent then btn.Text = "Debug Scan (salin ke clipboard)" end
    end)
end)
addButton(sDbg, "Rescan Workspace", Theme.Tile, function()
    homeCache = nil
    scanWorkspace()
end)

-- Live status
task.spawn(function()
    while alive do
        pcall(function()
            local hum = getHumanoid()
            local curSpeed = hum and math.floor(hum.WalkSpeed + 0.5) or 0
            local f = State.lastFind
            statusLabel.Text = string.format(
                "State: %s | WS: %d | Calc: %d | Dist: %d | Cycle: %d\nFind c:%d ok:%d own:%d rar:%d far:%d | Home: %s | %s",
                State.mode,
                curSpeed,
                math.floor(State.lastCalcSpeed or 0),
                math.floor(State.lastDistance or 0),
                State.cycle,
                f.cand, f.ok, f.own, f.rar, f.far,
                homeStatus(),
                tostring(State.lastReason)
            )
        end)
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
    pcall(function() gui:Destroy() end)
    env.__YantoSAAPCleanup = nil
end

print("[YantoHub] Loaded OK - SAAP v2")
