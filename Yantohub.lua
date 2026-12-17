--[[
    YantoHub v2 (fixed) - Steal an Anime Pack
    Perbaikan utama dibanding v1:
      - Kandidat pack hanya dari folder asli game (PlacedPacks / SpawnedPacks / MutatedPacks),
        bukan lagi MeshPart "Pack_body", "PackAreaRock", "Crater", dll.
      - Pencarian prompt STRICT: hanya StealPrompt. Prompt Upgrade / Robux / Skip / Open / Like / Gift
        tidak pernah ditembak (v1 bisa menembak prompt Robux & Open karena pola "pen" cocok dengan "Open").
      - Posisi dari Attachment (CustomPromptProxyAttachment) kini terbaca (v1 mengembalikan nil).
      - Steal diverifikasi: tunggu prompt Enabled, HoldDuration 1.5 ditangani, cek benar-benar carry.
        Kalau gagal, TIDAK pulang & place, dan pack itu masuk cooldown.
      - Deteksi plot milik sendiri (own) + Set Home manual.
      - Rarity: "Uncommon" tidak lagi salah terbaca "Common".
      - Treadmill tidak lagi menembak prompt Upgrade/Robux; hanya berdiri di treadmill plot sendiri.
      - UIListLayout pakai SortOrder.LayoutOrder, label slider tidak keluar baris,
        koneksi ikut dibersihkan, Anti-AFK pakai Idled + ClickButton2.
]]

local Players           = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService  = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local RunService        = game:GetService("RunService")
local VirtualUser       = game:GetService("VirtualUser")
local CoreGui           = game:GetService("CoreGui")
local LocalPlayer       = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoSAAPCleanup then pcall(env.__YantoSAAPCleanup) end

local alive = true
local connections = {}
local function track(c) table.insert(connections, c) return c end

print("[YantoHub] Loading v2...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    walkSpeed      = 0,       -- 0-1000 (0 = tes akun alt speed 0)
    speedX2        = false,
    lockSpeed      = true,

    previewPack    = true,
    previewAll     = true,

    autoSteal      = false,
    stealMin       = "Mythical",
    unknownOK      = false,   -- ikut curi pack yang rarity-nya tidak terbaca
    autoTeleport   = true,
    stealDelay     = 0.6,
    maxDistance    = 6000,    -- stage jauh sampai x 3700+, jadi jangan kecil
    homePos        = nil,     -- Vector3, diisi tombol "Set Home"

    dynamicSpeed   = true,
    targetEscape   = 1.2,
    minDynamicSpd  = 150,
    maxDynamicSpd  = 600,

    autoFarm       = false,
    trainDuration  = 30,
    trainInterval  = 0.8,

    antiAfk        = true,
    afkInterval    = 15,
}

local State = {
    mode            = "IDLE",
    cycle           = 0,
    lastActivity    = tick(),
    trainElapsed    = 0,
    afkTaps         = 0,
    dynamicSpeedNow = 0,
    dynamicUntil    = 0,
    lastCalcSpeed   = 0,
    lastDistance    = 0,
    carrying        = false,
    lastReason      = "-",
    lastStats       = nil,
    busy            = false,
}

local RARITY_ORDER = {
    "Primordial", "Eternal", "Omniversal", "Divine", "Cosmic",
    "Mythical", "Legendary", "Epic", "Rare", "Uncommon", "Common", "Exclusive"
}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do
    RARITY_INDEX[string.lower(name)] = i
end

local RARITY_KEYS = {"rarity", "tier", "grade", "quality"}
local UNIT_KEYS   = {"unit", "character", "char", "packunit", "unitname"}
local INCOME_KEYS = {"income", "money", "cash", "persecond", "persec", "cashsec", "earn"}
local OWNER_KEYS  = {"owner", "ownerid", "userid", "player", "playername", "plotowner"}
local CARRY_KEYS  = {"carry", "haspack", "holding", "stealing"}
local SKIP_NAMES  = {"rock", "crater", "area"}
local PLACE_WORDS = {"place", "drop", "deliver", "store", "put", "taruh"}
local BAD_PROMPT  = {"robux", "upgrade", "skip", "open", "like", "gift", "claim", "buy", "purchase", "shop", "reward"}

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
            track(i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End then dragging = false end
            end))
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
        local n, s = v:match("([%d%.]+)%s*([KkMmBbTt]?)")
        n = n and tonumber(n)
        if not n then return nil end
        return n * (SUFFIX[string.lower(s or "")] or 1)
    end
    return nil
end

-- "Uncommon" harus dicek sebelum "Common": urutan ipairs menjamin itu
local function getRarityScore(str)
    if not str then return 999 end
    local l = string.lower(tostring(str))
    if RARITY_INDEX[l] then return RARITY_INDEX[l] end
    for i, name in ipairs(RARITY_ORDER) do
        if string.find(l, string.lower(name), 1, true) then return i end
    end
    return 999
end

local function rarityFromText(txt)
    local l = " " .. string.lower(tostring(txt or "")) .. " "
    for _, name in ipairs(RARITY_ORDER) do
        if string.find(l, "%f[%a]" .. string.lower(name) .. "%f[%A]") then return name end
    end
    return nil
end

-- posisi world dari Attachment / Part / Model / apa pun
local function getPos(inst)
    if not inst then return nil end
    if inst:IsA("Attachment") then return inst.WorldPosition end
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Model") then
        local ok, cf = pcall(function() return inst:GetPivot() end)
        if ok and cf then return cf.Position end
    end
    local part = inst:FindFirstChildWhichIsA("BasePart", true)
    return part and part.Position
end

local function promptPos(p)
    return p and getPos(p.Parent)
end

-- ============================================================
-- CHARACTER & SPEED CORE
-- ============================================================
local function getCharacter() return LocalPlayer.Character end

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

track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
end))

track(LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    applySpeedForce()
end))

-- ============================================================
-- ANTI-AFK
-- ============================================================
local function touchActivity() State.lastActivity = tick() end

local function doVirtualTap()
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end

track(LocalPlayer.Idled:Connect(function()
    if Settings.antiAfk then doVirtualTap() end
end))

task.spawn(function()
    while alive do
        if Settings.antiAfk then
            if tick() - State.lastActivity >= Settings.afkInterval then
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
-- PLOT MILIK SENDIRI
-- ============================================================
local function matchesMe(v)
    if v == LocalPlayer then return true end
    local t = typeof(v)
    if t == "number" then return v == LocalPlayer.UserId end
    if t == "string" then
        local l = string.lower(v)
        return l == string.lower(LocalPlayer.Name)
            or l == string.lower(LocalPlayer.DisplayName)
            or v == tostring(LocalPlayer.UserId)
    end
    return false
end

local function plotBelongsToMe(plot)
    for k, v in pairs(plot:GetAttributes()) do
        if hasAny(k, OWNER_KEYS) and matchesMe(v) then return true end
    end
    for _, c in ipairs(plot:GetChildren()) do
        if c:IsA("ValueBase") and hasAny(c.Name, OWNER_KEYS) then
            local ok, v = pcall(function() return c.Value end)
            if ok and matchesMe(v) then return true end
        end
    end
    local sign = plot:FindFirstChild("Sign")
    if sign then
        local nm = string.lower(LocalPlayer.Name)
        local dn = string.lower(LocalPlayer.DisplayName)
        for _, d in ipairs(sign:GetDescendants()) do
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                local t = string.lower(d.Text or "")
                if t ~= "" and (string.find(t, nm, 1, true) or string.find(t, dn, 1, true)) then
                    return true
                end
            end
        end
    end
    return false
end

local ownPlotCache, ownPlotSure = nil, false

local function getOwnPlot()
    if ownPlotCache and ownPlotCache.Parent and ownPlotSure then return ownPlotCache end
    local plots = workspace:FindFirstChild("Plots")
    if not plots then return nil end
    for _, plot in ipairs(plots:GetChildren()) do
        if plotBelongsToMe(plot) then
            ownPlotCache, ownPlotSure = plot, true
            return plot
        end
    end
    -- fallback: tebakan = plot terdekat saat pertama kali dicek (hanya sekali)
    if not ownPlotCache or not ownPlotCache.Parent then
        local root = getRootPart()
        if root then
            local best, bd = nil, 250
            for _, plot in ipairs(plots:GetChildren()) do
                local p = getPos(plot)
                if p then
                    local d = (p - root.Position).Magnitude
                    if d < bd then best, bd = plot, d end
                end
            end
            ownPlotCache = best
        end
    end
    return ownPlotCache
end

local function isOwn(obj)
    local own = getOwnPlot()
    return own ~= nil and obj:IsDescendantOf(own)
end

local function getHomePos()
    if Settings.homePos then return Settings.homePos end
    local own = getOwnPlot()
    return own and getPos(own) or nil
end

-- ============================================================
-- PROMPT
-- ============================================================
local function promptText(p)
    return string.lower(p.Name) .. " " .. string.lower(tostring(p.ActionText or "")) .. " "
        .. string.lower(tostring(p.ObjectText or ""))
end

local function isBadPrompt(p)
    return hasAny(promptText(p), BAD_PROMPT)
end

local function isStealPrompt(p)
    if isBadPrompt(p) then return false end
    local l = string.lower(p.Name)
    local a = string.lower(tostring(p.ActionText or ""))
    return l == "stealprompt" or string.find(l, "steal", 1, true) ~= nil or a == "steal"
end

local function triggerPrompt(prompt)
    if not prompt then return false end
    pcall(function() prompt.RequiresLineOfSight = false end)
    local hold = prompt.HoldDuration
    local fired = false
    if fireproximityprompt then
        pcall(function() prompt.HoldDuration = 0 end)
        fired = pcall(fireproximityprompt, prompt)
        task.wait(0.05)
        pcall(function() prompt.HoldDuration = hold end)
    elseif fireprompt then
        fired = pcall(fireprompt, prompt)
    end
    return fired
end

local function holdPrompt(prompt)
    if not prompt then return false end
    local ok1 = pcall(prompt.InputHoldBegin, prompt)
    task.wait((prompt.HoldDuration or 0) + 0.15)
    pcall(prompt.InputHoldEnd, prompt)
    return ok1
end

local function teleportRootTo(pos, yOffset)
    local root = getRootPart()
    if not root or not pos then return false end
    pcall(function()
        root.CFrame = CFrame.new(pos + Vector3.new(0, yOffset or 3, 0))
        root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    end)
    return true
end

local function findPlacePrompt()
    local own = getOwnPlot()
    if not own then return nil end
    for _, d in ipairs(own:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled and not isBadPrompt(d) and not isStealPrompt(d) then
            local t = string.lower(d.Name) .. " " .. string.lower(tostring(d.ActionText or ""))
            if hasAny(t, PLACE_WORDS) then return d end
        end
    end
    return nil
end

-- ============================================================
-- DETEKSI CARRY
-- ============================================================
local function attrsCarry(inst)
    for k, v in pairs(inst:GetAttributes()) do
        if hasAny(k, CARRY_KEYS) then
            if v == true or (type(v) == "string" and v ~= "") or (type(v) == "number" and v > 0) then
                return true
            end
        end
    end
    return false
end

local function isCarryingPack()
    local char = getCharacter()
    if not char then return false end
    if attrsCarry(char) or attrsCarry(LocalPlayer) then return true end

    for _, t in ipairs(CollectionService:GetTags(char)) do
        local lt = string.lower(t)
        if lt:find("carry") or lt:find("steal") then return true end
    end

    for _, c in ipairs(char:GetDescendants()) do
        if c:IsA("Model") or c:IsA("MeshPart") or c:IsA("Accessory") or c:IsA("Tool") then
            local cn = string.lower(c.Name)
            if (cn:find("pack") or cn:find("carry")) and not cn:find("backpack") then
                return true
            end
        end
    end
    return false
end

-- ============================================================
-- KUMPULKAN & ANALISA PACK
-- ============================================================
local function collectPacks()
    local list = {}
    local function add(obj, origin)
        if obj:IsA("Model") or obj:IsA("BasePart") then
            list[#list + 1] = { obj = obj, origin = origin }
        end
    end

    local plots = workspace:FindFirstChild("Plots")
    if plots then
        for _, plot in ipairs(plots:GetChildren()) do
            local pm = plot:FindFirstChild("PlotModel")
            local pp = pm and pm:FindFirstChild("PlacedPacks")
            if pp then
                for _, c in ipairs(pp:GetChildren()) do add(c, "plot") end
            end
        end
    end

    local gameFolder = workspace:FindFirstChild("Game")
    local packs = gameFolder and gameFolder:FindFirstChild("Packs")
    if packs then
        for _, stage in ipairs(packs:GetChildren()) do
            local sp = stage:FindFirstChild("SpawnedPacks")
            if sp then
                for _, c in ipairs(sp:GetChildren()) do add(c, "world") end
            end
        end
    end

    local mut = workspace:FindFirstChild("MutatedPacks")
    if mut then
        for _, m in ipairs(mut:GetChildren()) do
            for _, c in ipairs(m:GetChildren()) do add(c, "mutated") end
        end
    end

    -- fallback kalau struktur folder berubah: cari Model ber-attribute PackId
    if #list == 0 then
        for _, d in ipairs(workspace:GetDescendants()) do
            if d:IsA("Model") and d:GetAttribute("PackId") and not hasAny(d.Name, SKIP_NAMES) then
                add(d, "scan")
            end
        end
    end
    return list
end

local function extractPackInfo(obj)
    local info = { unit = nil, rarity = nil, income = nil }

    for k, v in pairs(obj:GetAttributes()) do
        if not info.unit   and hasAny(k, UNIT_KEYS) and type(v) == "string" then info.unit = v end
        if not info.rarity and hasAny(k, RARITY_KEYS) then info.rarity = tostring(v) end
        if not info.income and hasAny(k, INCOME_KEYS) then info.income = parseNum(v) end
    end

    for _, c in ipairs(obj:GetDescendants()) do
        if c:IsA("ValueBase") then
            local ok, v = pcall(function() return c.Value end)
            if ok and v ~= nil then
                if not info.unit   and hasAny(c.Name, UNIT_KEYS) and type(v) == "string" then info.unit = v end
                if not info.rarity and hasAny(c.Name, RARITY_KEYS) then info.rarity = tostring(v) end
                if not info.income and hasAny(c.Name, INCOME_KEYS) then info.income = parseNum(v) end
            end
        elseif c:IsA("TextLabel") then
            local txt = c.Text
            if txt and txt ~= "" then
                if not info.rarity then info.rarity = rarityFromText(txt) end
                if not info.income then
                    local m = txt:match("([%d%.]+%s*[KkMmBbTt]?)%s*/%s*[sS]")
                    if m then info.income = parseNum(m) end
                end
            end
        end
    end

    if not info.unit and info.rarity and obj:IsA("Model") then info.unit = obj.Name end
    return info
end

-- StealPrompt terbaik di dalam pack: yang Enabled dulu, lalu terdekat ke pemain
local function getStealPrompt(obj, fromPos)
    local best, bestEn, bestD = nil, false, math.huge
    for _, d in ipairs(obj:GetDescendants()) do
        if d:IsA("ProximityPrompt") and isStealPrompt(d) then
            local pp = promptPos(d)
            local dist = (pp and fromPos) and (pp - fromPos).Magnitude or math.huge
            local better = false
            if d.Enabled and not bestEn then
                better = true
            elseif d.Enabled == bestEn and dist < bestD then
                better = true
            end
            if better or not best then
                best, bestEn, bestD = d, d.Enabled, dist
            end
        end
    end
    return best
end

local failedUntil = setmetatable({}, { __mode = "k" })

local function scanPacks()
    local out = {}
    local stats = { cand = 0, ok = 0, own = 0, rar = 0, far = 0, black = 0, nopos = 0, noprompt = 0, cool = 0 }
    local root = getRootPart()
    if not root then return out, stats end

    local minScore = getRarityScore(Settings.stealMin)
    local now = tick()

    for _, e in ipairs(collectPacks()) do
        local obj = e.obj
        stats.cand = stats.cand + 1

        if hasAny(obj.Name, SKIP_NAMES) then
            stats.black = stats.black + 1
        elseif isOwn(obj) then
            stats.own = stats.own + 1
        elseif failedUntil[obj] and failedUntil[obj] > now then
            stats.cool = stats.cool + 1
        else
            local pos = getPos(obj)
            if not pos then
                stats.nopos = stats.nopos + 1
            elseif (pos - root.Position).Magnitude > Settings.maxDistance then
                stats.far = stats.far + 1
            else
                local prompt = getStealPrompt(obj, root.Position)
                if not prompt then
                    stats.noprompt = stats.noprompt + 1
                else
                    local info = extractPackInfo(obj)
                    local score = getRarityScore(info.rarity)
                    local pass = score <= minScore or (score == 999 and Settings.unknownOK)
                    if not pass then
                        stats.rar = stats.rar + 1
                    else
                        stats.ok = stats.ok + 1
                        out[#out + 1] = {
                            obj = obj, prompt = prompt, info = info, score = score,
                            dist = (pos - root.Position).Magnitude,
                        }
                    end
                end
            end
        end
    end
    return out, stats
end

local function pickBest(list)
    local best
    for _, c in ipairs(list) do
        if not best or c.score < best.score or (c.score == best.score and c.dist < best.dist) then
            best = c
        end
    end
    return best
end

local function findBestPack()
    local list, stats = scanPacks()
    State.lastStats = stats
    return pickBest(list)
end

-- ============================================================
-- DYNAMIC SPEED
-- ============================================================
local function calculateDynamicSpeed(packPos, homePos)
    if not packPos or not homePos then return Settings.minDynamicSpd end
    local dist = (packPos - homePos).Magnitude
    State.lastDistance = dist
    local needed = math.clamp(dist / math.max(0.2, Settings.targetEscape), Settings.minDynamicSpd, Settings.maxDynamicSpd)
    State.lastCalcSpeed = needed
    return needed
end

task.spawn(function()
    while alive do
        if State.dynamicSpeedNow > 0 and tick() > State.dynamicUntil and not isCarryingPack() then
            State.dynamicSpeedNow = 0
            applySpeedForce()
        end
        task.wait(0.3)
    end
end)

-- ============================================================
-- STEAL
-- ============================================================
local function waitCarry(timeout)
    local t = 0
    while t < timeout do
        if isCarryingPack() then return true end
        task.wait(0.05)
        t = t + 0.05
    end
    return isCarryingPack()
end

local function performTeleportSteal()
    local cand = findBestPack()
    if not cand then return false, "no_pack" end

    local pack, prompt = cand.obj, cand.prompt
    local ppos = promptPos(prompt) or getPos(pack)
    if not ppos then return false, "no_pos" end

    local homePos = getHomePos()

    if Settings.dynamicSpeed then
        State.dynamicSpeedNow = calculateDynamicSpeed(ppos, homePos)
        State.dynamicUntil = tick() + 30
        applySpeedForce()
    end

    -- 1) menuju pack
    if Settings.autoTeleport then
        teleportRootTo(ppos, 2)
    else
        local hum = getHumanoid()
        if hum then pcall(function() hum:MoveTo(ppos) end) end
        local root, t = getRootPart(), 0
        while root and t < 4 and (root.Position - ppos).Magnitude > math.max(4, (prompt.MaxActivationDistance or 10) - 2) do
            task.wait(0.1)
            t = t + 0.1
        end
    end

    -- 2) tunggu prompt aktif (game mengaktifkannya saat pemain dekat)
    local t = 0
    while t < 1.2 and not prompt.Enabled do
        if t > 0.55 and t < 0.65 and Settings.autoTeleport then teleportRootTo(ppos, 1) end
        task.wait(0.05)
        t = t + 0.05
    end
    if not prompt.Enabled then
        failedUntil[pack] = tick() + 15
        State.dynamicUntil = tick() + 0.2
        return false, "prompt_disabled"
    end

    -- 3) steal + verifikasi carry (percobaan 1: fire hold=0, percobaan 2: tahan beneran)
    triggerPrompt(prompt)
    touchActivity()
    local carried = waitCarry(0.7)
    if not carried then
        holdPrompt(prompt)
        carried = waitCarry(1.0)
    end
    State.carrying = carried

    if not carried then
        failedUntil[pack] = tick() + 20
        State.dynamicUntil = tick() + 0.2
        return false, "steal_failed"
    end

    -- 4) pulang & place
    if Settings.autoTeleport and homePos then
        teleportRootTo(homePos, 3)
        task.wait(0.15)
    elseif homePos then
        local hum = getHumanoid()
        if hum then pcall(function() hum:MoveTo(homePos) end) end
        local root, tt = getRootPart(), 0
        while root and tt < 8 and (root.Position - homePos).Magnitude > 6 do
            task.wait(0.1)
            tt = tt + 0.1
        end
    end

    local placePrompt = findPlacePrompt()
    if placePrompt then triggerPrompt(placePrompt) end

    State.dynamicUntil = tick() + Settings.targetEscape + 1.5
    return true, "ok"
end

-- ============================================================
-- PACK PREVIEW
-- ============================================================
local previewLabels = {}

local function fmtMoney(n)
    if not n then return "?" end
    n = tonumber(n) or 0
    if n >= 1e9 then return string.format("%.2fB/s", n / 1e9) end
    if n >= 1e6 then return string.format("%.2fM/s", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK/s", n / 1e3) end
    return tostring(math.floor(n)) .. "/s"
end

local function previewAnchor(pack)
    if pack:IsA("BasePart") then return pack end
    if pack:IsA("Model") then
        return pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart", true)
    end
    return nil
end

local function updatePreviewLabel(pack, info)
    local root = previewAnchor(pack)
    if not root then return end

    local bg = previewLabels[pack]
    if bg and not bg.Parent then previewLabels[pack] = nil; bg = nil end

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
        frame.Name = "F"
        frame.Size = UDim2.fromScale(1, 1)
        frame.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
        frame.BackgroundTransparency = 0.15
        frame.Parent = bg
        corner(frame, 8)

        mk("TextLabel", { Name = "Unit", Position = UDim2.fromOffset(6, 4), Size = UDim2.new(1, -12, 0, 18),
            BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 12, FontFace = F.B,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Text = "" }, frame)
        mk("TextLabel", { Name = "Rarity", Position = UDim2.fromOffset(6, 21), Size = UDim2.new(1, -12, 0, 14),
            BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(255, 200, 80), TextSize = 10, FontFace = F.M,
            TextXAlignment = Enum.TextXAlignment.Left, Text = "" }, frame)
        mk("TextLabel", { Name = "Money", Position = UDim2.fromOffset(6, 35), Size = UDim2.new(1, -12, 0, 14),
            BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(120, 230, 160), TextSize = 10, FontFace = F.M,
            TextXAlignment = Enum.TextXAlignment.Left, Text = "" }, frame)

        previewLabels[pack] = bg
    end

    local frame = bg:FindFirstChild("F")
    if frame then
        frame.Unit.Text   = "Unit: " .. (info.unit or pack.Name)
        frame.Rarity.Text = "Rarity: " .. (info.rarity or "?")
        frame.Money.Text  = "Money: " .. fmtMoney(info.income)
    end
end

local function clearPreviews()
    for pack, bg in pairs(previewLabels) do
        pcall(function() bg:Destroy() end)
        previewLabels[pack] = nil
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
            local minScore = getRarityScore(Settings.stealMin)
            for _, e in ipairs(collectPacks()) do
                if not hasAny(e.obj.Name, SKIP_NAMES) then
                    local info = extractPackInfo(e.obj)
                    if info.rarity or info.income then
                        if Settings.previewAll or getRarityScore(info.rarity) <= minScore then
                            updatePreviewLabel(e.obj, info)
                        end
                    end
                end
            end
        else
            clearPreviews()
        end
        task.wait(1.5)
    end
end)

-- ============================================================
-- AUTO STEAL STANDALONE
-- ============================================================
task.spawn(function()
    while alive do
        if Settings.autoSteal and not Settings.autoFarm and not State.busy then
            State.busy = true
            local ok, a, b = pcall(performTeleportSteal)
            State.busy = false
            if ok then
                State.lastReason = tostring(b or a)
                if a then task.wait(Settings.stealDelay) else task.wait(0.8) end
            else
                State.lastReason = "error: " .. tostring(a)
                task.wait(1.5)
            end
        else
            task.wait(0.4)
        end
    end
end)

-- ============================================================
-- TREADMILL (tanpa menembak prompt Upgrade / Robux)
-- ============================================================
local function findOwnTreadmill()
    local own = getOwnPlot()
    if not own then return nil end
    for _, c in ipairs(own:GetChildren()) do
        if string.find(string.lower(c.Name), "treadmil", 1, true) then return c end
    end
    return nil
end

local function treadmillSurface(tm)
    local best, vol = nil, 0
    for _, d in ipairs(tm:GetDescendants()) do
        if d:IsA("BasePart") and not d:FindFirstAncestor("OverHead") and not hasAny(d.Name, {"overhead", "prompt", "proxy"}) then
            local v = d.Size.X * d.Size.Y * d.Size.Z
            if v > vol then best, vol = d, v end
        end
    end
    return best
end

local function doTrainStep()
    local tm = findOwnTreadmill()
    if not tm then return false end
    local part = treadmillSurface(tm)
    if not part then return false end
    teleportRootTo(part.Position + Vector3.new(0, part.Size.Y / 2, 0), 3)
    touchActivity()
    return true
end

-- ============================================================
-- AUTO FARM LOOP
-- ============================================================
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
                if Settings.autoFarm and State.mode == "TRAIN" then State.mode = "STEAL" end

            elseif State.mode == "STEAL" then
                State.busy = true
                local ok, a, b = pcall(performTeleportSteal)
                State.busy = false
                if ok and a then
                    State.lastReason = "ok"
                    task.wait(0.8)
                    State.mode = "PLACE"
                else
                    State.lastReason = ok and tostring(b) or ("error: " .. tostring(a))
                    task.wait(1.2)
                    State.mode = "TRAIN"
                    State.trainElapsed = 0
                end

            elseif State.mode == "PLACE" then
                local homePos = getHomePos()
                if homePos and Settings.autoTeleport then
                    teleportRootTo(homePos, 3)
                    task.wait(0.12)
                end
                local p = findPlacePrompt()
                if p then triggerPrompt(p) end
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
-- DEBUG DUMP
-- ============================================================
local function dumpDebug()
    local lines = {}
    local function L(s) lines[#lines + 1] = s end

    local list, stats = scanPacks()
    local best = pickBest(list)
    local own = getOwnPlot()
    local home = Settings.homePos

    L("== YantoHub Debug v2 ==")
    L(string.format("PlaceId %s | mode %s | minRarity %s | unknownOK %s",
        tostring(game.PlaceId), State.mode, Settings.stealMin, tostring(Settings.unknownOK)))
    L(string.format("Find: cand=%d ok=%d own=%d rar=%d far=%d black=%d nopos=%d noprompt=%d cool=%d",
        stats.cand, stats.ok, stats.own, stats.rar, stats.far, stats.black, stats.nopos, stats.noprompt, stats.cool))
    L("OwnPlot: " .. (own and own:GetFullName() or "nil") .. (own and not ownPlotSure and " (TEBAKAN)" or ""))
    L("Best: " .. (best and best.obj:GetFullName() or "nil"))
    if home then
        L(string.format("Home(manual): %.1f, %.1f, %.1f", home.X, home.Y, home.Z))
    else
        local hp = getHomePos()
        L("Home(auto): " .. (hp and string.format("%.1f, %.1f, %.1f", hp.X, hp.Y, hp.Z) or "nil"))
    end
    L("Carrying: " .. tostring(isCarryingPack()) .. " | lastReason: " .. tostring(State.lastReason))

    L("-- Kandidat pack (maks 12) --")
    local root = getRootPart()
    local n = 0
    for _, e in ipairs(collectPacks()) do
        if n >= 12 then break end
        n = n + 1
        local obj = e.obj
        local info = extractPackInfo(obj)
        local pr = getStealPrompt(obj, root and root.Position)
        L(string.format("[%d] %s (%s) own=%s unit=%s rarity=%s inc=%s",
            n, obj:GetFullName(), obj.ClassName, tostring(isOwn(obj)),
            tostring(info.unit), tostring(info.rarity), tostring(info.income)))
        if pr then
            L(string.format("    prompt: %s | act=%s | hold=%s | maxDist=%s | en=%s",
                pr.Name, tostring(pr.ActionText), tostring(pr.HoldDuration),
                tostring(pr.MaxActivationDistance), tostring(pr.Enabled)))
        end
        local at = {}
        for k, v in pairs(obj:GetAttributes()) do at[#at + 1] = k .. "=" .. tostring(v) end
        if #at > 0 then L("    attrs: " .. table.concat(at, ", ")) end
    end

    L("-- StealPrompt (maks 30) --")
    local total, shown = 0, 0
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            total = total + 1
            if isStealPrompt(d) and shown < 30 then
                shown = shown + 1
                L(string.format("[%d] %s | act=%s | hold=%s | en=%s",
                    shown, d:GetFullName(), tostring(d.ActionText), tostring(d.HoldDuration), tostring(d.Enabled)))
            end
        end
    end
    L("Total prompt: " .. total)

    local text = table.concat(lines, "\n")
    print(text)
    if setclipboard then pcall(setclipboard, text) end
    return text
end

-- ============================================================
-- UI
-- ============================================================
local gui = mk("ScreenGui", { Name = "YantoHubSAAP", ResetOnSpawn = false, DisplayOrder = 999 })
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

local W, H = 430, 460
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

local header = mk("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Active = true }, main)

local logo = mk("Frame", { Position = UDim2.fromOffset(12, 10), Size = UDim2.fromOffset(24, 24), BackgroundColor3 = Theme.Accent }, header)
corner(logo, 7)
mk("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "Y",
    TextColor3 = Color3.new(1, 1, 1), TextSize = 13, FontFace = F.B }, logo)

mk("TextLabel", {
    Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -90, 0, 44), BackgroundTransparency = 1,
    Text = "YantoHub v2 · Steal Anime Pack", TextColor3 = Theme.Text, TextSize = 13, FontFace = F.B,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local closeB = mk("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(26, 26),
    BackgroundTransparency = 1, Text = "X", TextColor3 = Theme.Muted, TextSize = 13,
}, header)
closeB.MouseButton1Click:Connect(function()
    if env.__YantoSAAPCleanup then env.__YantoSAAPCleanup() end
end)

mk("Frame", { Position = UDim2.fromOffset(0, 44), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Theme.Outline }, main)
drag(header, main)

local statusBar = mk("Frame", { Position = UDim2.new(0, 10, 1, -28), Size = UDim2.new(1, -20, 0, 20), BackgroundTransparency = 1 }, main)
local statusLabel = mk("TextLabel", {
    Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "State: IDLE",
    TextColor3 = Theme.Muted, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, statusBar)

local scroll = mk("ScrollingFrame", {
    Position = UDim2.fromOffset(10, 52), Size = UDim2.new(1, -20, 1, -86), BackgroundTransparency = 1,
    ScrollBarThickness = 2, ScrollBarImageColor3 = Theme.Accent, CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, main)
mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, scroll)

local layoutOrder = 0
local function nextOrder() layoutOrder = layoutOrder + 1 return layoutOrder end

local function addSection(title)
    local card = mk("Frame", {
        LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.Card,
    }, scroll)
    corner(card, 10)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, card)
    -- FIX: tanpa SortOrder.LayoutOrder urutan isi kartu acak (default = Name)
    mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, card)
    mk("TextLabel", {
        LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1,
        Text = title, TextColor3 = Theme.Text, TextSize = 12, FontFace = F.B,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)
    return card
end

local function addRow(parent, title, desc)
    local row = mk("Frame", {
        LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, desc and 42 or 32), BackgroundColor3 = Theme.Tile,
    }, parent)
    corner(row, 8)
    mk("TextLabel", {
        Position = UDim2.fromOffset(10, desc and 4 or 0), Size = UDim2.new(1, -90, 0, desc and 18 or 32),
        BackgroundTransparency = 1, Text = title, TextColor3 = Theme.Text, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    }, row)
    if desc then
        mk("TextLabel", {
            Position = UDim2.fromOffset(10, 21), Size = UDim2.new(1, -90, 0, 14), BackgroundTransparency = 1,
            Text = desc, TextColor3 = Theme.Muted, TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        }, row)
    end
    return row
end

local function addToggle(parent, title, desc, default, cb)
    local state = default == true
    local row = addRow(parent, title, desc)
    local pill = mk("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(36, 18),
        BackgroundColor3 = state and Theme.Accent or Theme.Outline,
    }, row)
    corner(pill, 9)
    local knob = mk("Frame", {
        Position = state and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2),
        Size = UDim2.fromOffset(14, 14), BackgroundColor3 = Color3.new(1, 1, 1),
    }, pill)
    corner(knob, 7)
    local btn = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, row)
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
        LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = color or Theme.Accent,
        Text = text, TextColor3 = Color3.new(1, 1, 1), TextSize = 11, FontFace = F.B,
    }, parent)
    corner(b, 8)
    b.MouseButton1Click:Connect(function() if cb then cb(b) end end)
    return b
end

-- 1. SPEED
local sSpeed = addSection("SPEED & DYNAMIC")
local sliderRow = addRow(sSpeed, "WalkSpeed (0 - 1000)", "0 = tes akun alt speed 0")
-- FIX: posisi Y dulu UDim2.new(1,-8,2,0) -> label keluar baris
local valLabel = mk("TextLabel", {
    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 4), Size = UDim2.fromOffset(60, 16),
    BackgroundTransparency = 1, Text = tostring(Settings.walkSpeed), TextColor3 = Theme.Accent,
    TextSize = 11, FontFace = F.B, TextXAlignment = Enum.TextXAlignment.Right,
}, sliderRow)

local bar = mk("Frame", { Position = UDim2.fromOffset(10, 28), Size = UDim2.new(1, -80, 0, 6), BackgroundColor3 = Theme.Input }, sliderRow)
corner(bar, 3)
local fill = mk("Frame", { Size = UDim2.new(Settings.walkSpeed / 1000, 0, 1, 0), BackgroundColor3 = Theme.Accent }, bar)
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
addToggle(sSpeed, "Dynamic Steal Speed", "Hitung & paksa speed tinggi saat steal/carry", true, function(v)
    Settings.dynamicSpeed = v
    if not v then State.dynamicSpeedNow = 0 end
    applySpeedForce()
end)
addButton(sSpeed, "Reset Speed ke 16", Theme.Warn, function()
    Settings.speedX2 = false
    setWalk(16)
end)

-- 2. PREVIEW
local sPrev = addSection("PACK PREVIEW")
addToggle(sPrev, "Aktifkan Preview Pack", "Unit, Rarity, Money/s di atas pack", true, function(v)
    Settings.previewPack = v
end)
addToggle(sPrev, "Preview Semua Rarity", "OFF = hanya rarity di atas filter Auto Steal", true, function(v)
    Settings.previewAll = v
end)

-- 3. AUTO STEAL
local sSteal = addSection("AUTO STEAL + TELEPORT")
addToggle(sSteal, "Auto Steal", "Curi pack sesuai rarity minimum", false, function(v)
    Settings.autoSteal = v
end)
addToggle(sSteal, "Auto Teleport", "Teleport ke pack & pulang ke kandang", true, function(v)
    Settings.autoTeleport = v
end)
addToggle(sSteal, "Rarity Tak Dikenal Ikut", "Curi juga pack yang rarity-nya tidak terbaca", false, function(v)
    Settings.unknownOK = v
end)

local rarityRow = addRow(sSteal, "Min Rarity", "Klik untuk ganti rarity minimum")
local rarityVal = mk("TextLabel", {
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(80, 22),
    BackgroundColor3 = Theme.Input, Text = Settings.stealMin, TextColor3 = Theme.Accent, TextSize = 10, FontFace = F.B,
}, rarityRow)
corner(rarityVal, 6)
local rarityIdx = 1
for i, r in ipairs(RARITY_ORDER) do
    if string.lower(r) == string.lower(Settings.stealMin) then rarityIdx = i break end
end
local rarityClick = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, rarityRow)
rarityClick.MouseButton1Click:Connect(function()
    rarityIdx = (rarityIdx % #RARITY_ORDER) + 1
    Settings.stealMin = RARITY_ORDER[rarityIdx]
    rarityVal.Text = Settings.stealMin
end)

addButton(sSteal, "Set Home = posisi saya sekarang", Theme.Accent2, function(b)
    local root = getRootPart()
    if root then
        Settings.homePos = root.Position
        b.Text = "Home tersimpan"
        task.delay(1.5, function() if b and b.Parent then b.Text = "Set Home = posisi saya sekarang" end end)
    end
end)
addButton(sSteal, "Hapus Home manual (pakai plot sendiri)", Theme.Outline, function()
    Settings.homePos = nil
end)

-- 4. AUTO FARM
local sFarm = addSection("AUTO FARM LOOP")
addToggle(sFarm, "Auto Farm Loop", "Treadmill > Steal > Place > ulang", false, function(v)
    Settings.autoFarm = v
    if not v then State.mode = "IDLE" end
end)

local trainRow = addRow(sFarm, "Durasi Treadmill (detik)", "Default 30 detik per siklus")
local trainBox = mk("TextBox", {
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(56, 22),
    BackgroundColor3 = Theme.Input, Text = tostring(Settings.trainDuration), TextColor3 = Theme.Text,
    TextSize = 10, ClearTextOnFocus = false,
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
local sAfk = addSection("ANTI-AFK")
addToggle(sAfk, "Anti-AFK Aktif", "Tap virtual otomatis saat idle", true, function(v)
    Settings.antiAfk = v
    if v then touchActivity() end
end)
addButton(sAfk, "Test Tap Sekarang", Theme.Accent2, function()
    doVirtualTap()
    touchActivity()
end)

-- 6. TOOLS
local sTools = addSection("DEBUG")
addButton(sTools, "Dump Debug (print + salin ke clipboard)", Theme.Accent, function(b)
    pcall(dumpDebug)
    b.Text = "Debug dicetak ke console"
    task.delay(1.5, function() if b and b.Parent then b.Text = "Dump Debug (print + salin ke clipboard)" end end)
end)

-- Live status
task.spawn(function()
    while alive do
        local hum = getHumanoid()
        local curSpeed = hum and math.floor(hum.WalkSpeed + 0.5) or 0
        statusLabel.Text = string.format(
            "State: %s | WS: %d | Calc: %d | Dist: %d | Cycle: %d | %s",
            State.mode, curSpeed,
            math.floor(State.lastCalcSpeed or 0),
            math.floor(State.lastDistance or 0),
            State.cycle, tostring(State.lastReason)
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
    clearPreviews()
    pcall(function() gui:Destroy() end)
end

print("[YantoHub] v2 Loaded OK")
