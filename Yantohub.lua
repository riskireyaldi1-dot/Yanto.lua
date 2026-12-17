--[[ YantoHub v3.1 (Full Fixed + UI Menu)
Perbaikan:
- Menu GUI lengkap + floating button draggable (PC & Mobile)
- Fix default walkSpeed/lockSpeed agar karakter tidak terkunci
- Steal prompt HoldDuration 1.5 via InputHoldBegin/End + fallback
- Anchor sementara selama hold + re-teleport jika melenceng
- Preview pack + label status live
]]

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.__YantoSAAPCleanup then pcall(env.__YantoSAAPCleanup) end

local alive = true
local connections = {}
local function track(c) table.insert(connections, c) return c end
print("[YantoHub] Loading v3.1...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    walkSpeed = 16,
    speedX2 = false,
    lockSpeed = false,
    previewPack = true,
    previewAll = true,
    autoSteal = false,
    stealMin = "Mythical",
    unknownOK = true,
    autoTeleport = true,
    stealDelay = 0.6,
    maxDistance = 6000,
    homePos = nil,
    dynamicSpeed = true,
    targetEscape = 1.2,
    minDynamicSpd = 150,
    maxDynamicSpd = 600,
    autoFarm = false,
    trainDuration = 30,
    trainInterval = 0.8,
    antiAfk = true,
    afkInterval = 15,
}

local State = {
    mode = "IDLE",
    cycle = 0,
    lastActivity = tick(),
    trainElapsed = 0,
    afkTaps = 0,
    dynamicSpeedNow = 0,
    dynamicUntil = 0,
    lastCalcSpeed = 0,
    lastDistance = 0,
    carrying = false,
    lastReason = "-",
    lastStats = nil,
    busy = false,
}

local RARITY_ORDER = {
    "Primordial", "Eternal", "Omniversal", "Divine", "Cosmic", "Mythical",
    "Legendary", "Epic", "Rare", "Uncommon", "Common", "Exclusive"
}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do
    RARITY_INDEX[string.lower(name)] = i
end

local RARITY_KEYS = {"rarity", "tier", "grade", "quality"}
local UNIT_KEYS = {"unit", "character", "char", "packunit", "unitname"}
local INCOME_KEYS = {"income", "money", "cash", "persecond", "persec", "cashsec", "earn"}
local OWNER_KEYS = {"owner", "ownerid", "userid", "player", "playername", "plotowner"}
local CARRY_KEYS = {"carry", "haspack", "holding", "stealing"}
local SKIP_NAMES = {"rock", "crater", "area"}
local PLACE_WORDS = {"place", "drop", "deliver", "store", "put", "taruh", "letak", "simpan", "pasang"}
local BAD_PROMPT = {"robux", "upgrade", "skip", "open", "like", "gift", "claim", "buy", "purchase", "shop", "reward"}

-- ============================================================
-- THEME & UI HELPER
-- ============================================================
local Theme = {
    Bg = Color3.fromRGB(12, 12, 15),
    Card = Color3.fromRGB(20, 20, 24),
    Tile = Color3.fromRGB(30, 30, 36),
    Input = Color3.fromRGB(24, 24, 28),
    Accent = Color3.fromRGB(209, 37, 109),
    Accent2 = Color3.fromRGB(120, 80, 255),
    Outline = Color3.fromRGB(42, 42, 50),
    Text = Color3.fromRGB(238, 238, 244),
    Muted = Color3.fromRGB(140, 140, 152),
    Ok = Color3.fromRGB(120, 230, 160),
    Bad = Color3.fromRGB(255, 100, 110),
    Warn = Color3.fromRGB(255, 196, 64),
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

local function promptPos(p) return p and getPos(p.Parent) end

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
    return string.lower(p.Name) .. " "
        .. string.lower(tostring(p.ActionText or "")) .. " "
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
        or a == "curi" or a == "rampok" or string.find(l, "curi", 1, true) ~= nil
end

local function getPromptWorldPos(prompt)
    if not prompt or not prompt.Parent then return nil end
    local ok, pos = pcall(function()
        if prompt.Parent:IsA("Attachment") then
            return prompt.Parent.WorldPosition
        elseif prompt.Parent:IsA("BasePart") then
            return prompt.Parent.Position
        end
        return nil
    end)
    if ok and pos then return pos end
    local cur = prompt
    for _ = 1, 5 do
        cur = cur.Parent
        if not cur then break end
        if cur:IsA("BasePart") then return cur.Position end
        if cur:IsA("Model") then return cur:GetPivot().Position end
    end
    return nil
end

local function triggerPrompt(prompt)
    if not prompt or not prompt.Parent then return false end
    pcall(function() prompt.RequiresLineOfSight = false end)

    local hold = prompt.HoldDuration or 0

    if type(fireproximityprompt) == "function" then
        local okA = pcall(function()
            fireproximityprompt(prompt, hold)
        end)
        if okA then return true end
    end

    local hasBegin = pcall(function() return prompt.InputHoldBegin ~= nil end)
    if hasBegin then
        local okB = pcall(function() prompt:InputHoldBegin() end)
        if okB then
            task.wait(hold + 0.15)
            pcall(function() prompt:InputHoldEnd() end)
            return true
        end
    end

    if type(fireprompt) == "function" then
        local okC = pcall(function() fireprompt(prompt, hold) end)
        if okC then return true end
    end

    if type(fireproximityprompt) == "function" then
        local okD = pcall(function() fireproximityprompt(prompt) end)
        if okD then return true end
    end

    return false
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

    for _, c in ipairs(char:GetDescendants()) do
        if c:IsA("Model") and (c:GetAttribute("PackId") or c:GetAttribute("Pack")) then
            return true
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
        if not info.unit and hasAny(k, UNIT_KEYS) and type(v) == "string" then info.unit = v end
        if not info.rarity and hasAny(k, RARITY_KEYS) then info.rarity = tostring(v) end
        if not info.income and hasAny(k, INCOME_KEYS) then info.income = parseNum(v) end
    end

    for _, c in ipairs(obj:GetDescendants()) do
        if c:IsA("ValueBase") then
            local ok, v = pcall(function() return c.Value end)
            if ok and v ~= nil then
                if not info.unit and hasAny(c.Name, UNIT_KEYS) and type(v) == "string" then info.unit = v end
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

    if not info.unit and info.rarity and obj:IsA("Model") then
        info.unit = obj.Name
    end
    return info
end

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
                            obj = obj,
                            prompt = prompt,
                            info = info,
                            score = score,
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
    local needed = math.clamp(
        dist / math.max(0.2, Settings.targetEscape),
        Settings.minDynamicSpd,
        Settings.maxDynamicSpd
    )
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
    local ppos = getPromptWorldPos(prompt) or getPos(pack)
    if not ppos then return false, "no_pos" end

    local homePos = getHomePos()
    if Settings.dynamicSpeed then
        State.dynamicSpeedNow = calculateDynamicSpeed(ppos, homePos)
        State.dynamicUntil = tick() + 30
        applySpeedForce()
    end

    local root = getRootPart()
    if not root then return false, "no_root" end
    local char = getCharacter()
    local hum = getHumanoid()
    if not char or not hum or hum.Health <= 0 then return false, "no_char" end

    local maxDist = prompt.MaxActivationDistance or 10
    local targetPos = ppos + Vector3.new(0, 2.5, 0)
    local wasAnchored = root.Anchored

    pcall(function()
        root.Anchored = false
        root.CFrame = CFrame.new(targetPos)
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end)
    task.wait(0.25)

    if (root.Position - targetPos).Magnitude > 3 then
        pcall(function()
            root.CFrame = CFrame.new(targetPos)
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        task.wait(0.15)
    end

    local t = 0
    while t < 1.2 and not prompt.Enabled do
        task.wait(0.05)
        t = t + 0.05
    end
    if not prompt.Enabled then
        pcall(function() root.Anchored = wasAnchored end)
        failedUntil[pack] = tick() + 15
        State.dynamicUntil = tick() + 0.2
        return false, "prompt_disabled"
    end

    pcall(function() root.Anchored = true end)
    local dist = (root.Position - ppos).Magnitude
    if dist > maxDist + 2 then
        pcall(function() root.Anchored = wasAnchored end)
        return false, "too_far:" .. math.floor(dist)
    end

    local holdTime = prompt.HoldDuration or 1.5
    local fired = triggerPrompt(prompt)
    if not fired then
        pcall(function() root.Anchored = wasAnchored end)
        return false, "fire_failed"
    end

    local carried = false
    local startT = tick()
    local timeout = holdTime + 3.0
    while tick() - startT < timeout do
        pcall(function()
            if not root.Anchored then root.Anchored = true end
            if (root.Position - ppos).Magnitude > maxDist then
                root.CFrame = CFrame.new(targetPos)
                root.AssemblyLinearVelocity = Vector3.zero
            end
        end)

        if isCarryingPack() then carried = true; break end

        if pack and pack.Parent then
            local pp = getPos(pack)
            if pp and (pp - root.Position).Magnitude < 6 then
                if isCarryingPack() then carried = true; break end
            end
        end

        task.wait(0.05)
    end

    pcall(function() root.Anchored = wasAnchored end)

    State.carrying = carried
    if not carried then
        failedUntil[pack] = tick() + 20
        State.dynamicUntil = tick() + 0.2
        return false, "steal_failed"
    end

    if Settings.autoTeleport and homePos then
        teleportRootTo(homePos, 3)
        task.wait(0.15)
    elseif homePos then
        local h = getHumanoid()
        if h then pcall(function() h:MoveTo(homePos) end) end
        local r, tt = getRootPart(), 0
        while r and tt < 8 and (r.Position - homePos).Magnitude > 6 do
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
    local anchor = previewAnchor(pack)
    if not anchor then return end
    local bg = previewLabels[pack]
    if not bg then
        bg = Instance.new("BillboardGui")
        bg.Name = "YantoPreview"
        bg.Size = UDim2.new(0, 180, 0, 60)
        bg.StudsOffset = Vector3.new(0, 3, 0)
        bg.AlwaysOnTop = true
        bg.Adornee = anchor
        bg.Parent = anchor

        local frame = mk("Frame", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Card,
            BackgroundTransparency = 0.15,
        }, bg)
        corner(frame, 6)
        stroke(frame, Theme.Outline, 0.3, 1)

        mk("TextLabel", {
            Name = "Unit",
            Size = UDim2.new(1, -8, 0, 20),
            Position = UDim2.new(0, 4, 0, 2),
            BackgroundTransparency = 1,
            TextColor3 = Theme.Text,
            TextScaled = true,
            Text = info.unit or "?",
        }, frame)
        mk("TextLabel", {
            Name = "Rarity",
            Size = UDim2.new(1, -8, 0, 16),
            Position = UDim2.new(0, 4, 0, 22),
            BackgroundTransparency = 1,
            TextColor3 = Theme.Accent,
            TextScaled = true,
            Text = "Rarity: " .. (info.rarity or "?"),
        }, frame)
        mk("TextLabel", {
            Name = "Money",
            Size = UDim2.new(1, -8, 0, 16),
            Position = UDim2.new(0, 4, 0, 40),
            BackgroundTransparency = 1,
            TextColor3 = Theme.Ok,
            TextScaled = true,
            Text = "Money: " .. fmtMoney(info.income),
        }, frame)

        previewLabels[pack] = bg
        bg._frame = frame
    else
        local frame = bg._frame
        if frame then
            frame.Unit.Text = info.unit or "?"
            frame.Rarity.Text = "Rarity: " .. (info.rarity or "?")
            frame.Money.Text = "Money: " .. fmtMoney(info.income)
        end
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
                if a then
                    task.wait(Settings.stealDelay)
                else
                    task.wait(0.8)
                end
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
-- TREADMILL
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
        if d:IsA("BasePart")
            and not d:FindFirstAncestor("OverHead")
            and not hasAny(d.Name, {"overhead", "prompt", "proxy"}) then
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
            if State.mode ~= "FARM" then
                State.mode = "FARM"
                State.trainElapsed = 0
            end
            local ok = doTrainStep()
            if ok then
                State.trainElapsed = State.trainElapsed + Settings.trainInterval
                if State.trainElapsed >= Settings.trainDuration then
                    State.trainElapsed = 0
                end
            end
            task.wait(Settings.trainInterval)
        end
    end
end)

-- ============================================================
-- MENU UI BUILDER (FLOATING BUTTON + WINDOW)
-- ============================================================
local gui
do
    local parent = (gethui and gethui()) or CoreGui or LocalPlayer:WaitForChild("PlayerGui")
    gui = mk("ScreenGui", {
        Name = "YantoHubUI",
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
    }, parent)

    -- Floating toggle button
    local toggle = mk("TextButton", {
        Name = "Toggle",
        Size = UDim2.new(0, 46, 0, 46),
        Position = UDim2.new(0.5, -23, 0, 60),
        BackgroundColor3 = Theme.Accent,
        Text = "YH",
        TextColor3 = Color3.new(1, 1, 1),
        TextScaled = true,
        ZIndex = 10,
    }, gui)
    corner(toggle, 23)
    stroke(toggle, Color3.new(1, 1, 1), 0.6, 1)
    drag(toggle, toggle)

    -- Main window
    local win = mk("Frame", {
        Name = "Window",
        Size = UDim2.new(0, 300, 0, 430),
        Position = UDim2.new(0.5, -150, 0.5, -215),
        BackgroundColor3 = Theme.Bg,
        Visible = false,
        ZIndex = 5,
    }, gui)
    corner(win, 10)
    stroke(win, Theme.Outline, 0.2, 1)

    -- Title bar
    local titleBar = mk("Frame", {
        Name = "TitleBar",
        Size = UDim2.new(1, 0, 0, 42),
        BackgroundColor3 = Theme.Card,
        ZIndex = 6,
    }, win)
    corner(titleBar, 10)
    drag(titleBar, win)

    mk("TextLabel", {
        Size = UDim2.new(1, -90, 1, 0),
        Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1,
        Text = "YantoHub v3.1",
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextScaled = true,
        ZIndex = 7,
    }, titleBar)

    local closeBtn = mk("TextButton", {
        Size = UDim2.new(0, 32, 0, 28),
        Position = UDim2.new(1, -38, 0, 7),
        BackgroundColor3 = Theme.Bad,
        Text = "X",
        TextColor3 = Color3.new(1, 1, 1),
        TextScaled = true,
        ZIndex = 7,
    }, titleBar)
    corner(closeBtn, 6)

    closeBtn.MouseButton1Click:Connect(function() win.Visible = false end)
    toggle.MouseButton1Click:Connect(function()
        win.Visible = not win.Visible
        win.ZIndex = 5
    end)

    -- Scroll body
    local body = mk("ScrollingFrame", {
        Name = "Body",
        Size = UDim2.new(1, -16, 1, -90),
        Position = UDim2.new(0, 8, 0, 48),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        CanvasSize = UDim2.new(0, 0, 0, 620),
        ZIndex = 6,
    }, win)

    local function rowY()
        local y = 0
        return function(h)
            local cy = y
            y = y + h + 6
            return cy
        end
    end
    local nextY = rowY()

    -- Helper: Toggle row
    local function addToggle(label, key, onChange)
        local y = nextY(36)
        local btn = mk("TextButton", {
            Size = UDim2.new(1, 0, 0, 36),
            Position = UDim2.new(0, 0, 0, y),
            BackgroundColor3 = Theme.Tile,
            ZIndex = 7,
        }, body)
        corner(btn, 6)
        mk("TextLabel", {
            Size = UDim2.new(1, -80, 1, 0),
            Position = UDim2.new(0, 10, 0, 0),
            BackgroundTransparency = 1,
            Text = label,
            TextColor3 = Theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextScaled = true,
            ZIndex = 8,
        }, btn)
        local stateLbl = mk("TextLabel", {
            Size = UDim2.new(0, 60, 0, 24),
            Position = UDim2.new(1, -68, 0.5, -12),
            BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad,
            Text = Settings[key] and "ON" or "OFF",
            TextColor3 = Color3.new(1, 1, 1),
            TextScaled = true,
            ZIndex = 8,
        }, btn)
        corner(stateLbl, 5)

        btn.MouseButton1Click:Connect(function()
            Settings[key] = not Settings[key]
            stateLbl.Text = Settings[key] and "ON" or "OFF"
            stateLbl.BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad
            if onChange then pcall(onChange) end
        end)
    end

    -- Helper: Button row
    local function addButton(label, color, onClick)
        local y = nextY(34)
        local btn = mk("TextButton", {
            Size = UDim2.new(1, 0, 0, 34),
            Position = UDim2.new(0, 0, 0, y),
            BackgroundColor3 = color or Theme.Accent2,
            Text = label,
            TextColor3 = Color3.new(1, 1, 1),
            TextScaled = true,
            ZIndex = 7,
        }, body)
        corner(btn, 6)
        btn.MouseButton1Click:Connect(function()
            task.spawn(onClick)
        end)
    end

    -- Rarity selector
    do
        local y = nextY(44)
        local frame = mk("Frame", {
            Size = UDim2.new(1, 0, 0, 44),
            Position = UDim2.new(0, 0, 0, y),
            BackgroundColor3 = Theme.Tile,
            ZIndex = 7,
        }, body)
        corner(frame, 6)

        mk("TextLabel", {
            Size = UDim2.new(0, 95, 1, 0),
            Position = UDim2.new(0, 8, 0, 0),
            BackgroundTransparency = 1,
            Text = "Min Rarity",
            TextColor3 = Theme.Muted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextScaled = true,
            ZIndex = 8,
        }, frame)

        local left = mk("TextButton", {
            Size = UDim2.new(0, 28, 0, 28),
            Position = UDim2.new(0, 100, 0.5, -14),
            BackgroundColor3 = Theme.Input,
            Text = "<",
            TextColor3 = Theme.Text,
            TextScaled = true,
            ZIndex = 8,
        }, frame)
        corner(left, 5)

        local valLbl = mk("TextLabel", {
            Size = UDim2.new(1, -210, 1, 0),
            Position = UDim2.new(0, 132, 0, 0),
            BackgroundTransparency = 1,
            Text = Settings.stealMin,
            TextColor3 = Theme.Accent,
            TextScaled = true,
            ZIndex = 8,
        }, frame)

        local right = mk("TextButton", {
            Size = UDim2.new(0, 28, 0, 28),
            Position = UDim2.new(1, -34, 0.5, -14),
            BackgroundColor3 = Theme.Input,
            Text = ">",
            TextColor3 = Theme.Text,
            TextScaled = true,
            ZIndex = 8,
        }, frame)
        corner(right, 5)

        local function updateRarity(dir)
            local idx = getRarityScore(Settings.stealMin)
            if idx > #RARITY_ORDER then idx = 1 end
            idx = idx + dir
            if idx < 1 then idx = #RARITY_ORDER end
            if idx > #RARITY_ORDER then idx = 1 end
            Settings.stealMin = RARITY_ORDER[idx]
            valLbl.Text = Settings.stealMin
        end
        left.MouseButton1Click:Connect(function() updateRarity(-1) end)
        right.MouseButton1Click:Connect(function() updateRarity(1) end)
    end

    -- Toggles
    addToggle("Auto Steal", "autoSteal", function()
        State.lastReason = Settings.autoSteal and "started" or "stopped"
    end)
    addToggle("Auto Farm (Treadmill)", "autoFarm")
    addToggle("Preview Pack", "previewPack", function()
        if not Settings.previewPack then clearPreviews() end
    end)
    addToggle("Preview All", "previewAll")
    addToggle("Dynamic Speed", "dynamicSpeed")
    addToggle("Anti-AFK", "antiAfk")
    addToggle("Unknown OK", "unknownOK")
    addToggle("Auto Teleport", "autoTeleport")
    addToggle("Lock Speed", "lockSpeed", function() applySpeedForce() end)
    addToggle("Speed x2", "speedX2", function() applySpeedForce() end)

    -- Action buttons
    addButton("STEAL SEKARANG", Theme.Accent, function()
        if State.busy then return end
        State.busy = true
        local ok, a, b = pcall(performTeleportSteal)
        State.busy = false
        State.lastReason = ok and tostring(b or a) or ("error:" .. tostring(a))
    end)

    addButton("SET HOME (POS SEKARANG)", Theme.Accent2, function()
        local r = getRootPart()
        if r then
            Settings.homePos = r.Position
            State.lastReason = "home_set"
        end
    end)

    addButton("KE HOME", Theme.Ok, function()
        local h = getHomePos()
        if h then teleportRootTo(h, 3) end
    end)

    -- Speed preset buttons
    do
        local y = nextY(38)
        local frame = mk("Frame", {
            Size = UDim2.new(1, 0, 0, 38),
            Position = UDim2.new(0, 0, 0, y),
            BackgroundTransparency = 1,
            ZIndex = 7,
        }, body)
        local presets = { {"16", 16}, {"50", 50}, {"100", 100}, {"250", 250} }
        for i, p in ipairs(presets) do
            local b = mk("TextButton", {
                Size = UDim2.new(0.24, 0, 1, 0),
                Position = UDim2.new((i - 1) * 0.253, 0, 0, 0),
                BackgroundColor3 = Theme.Input,
                Text = "Spd " .. p[1],
                TextColor3 = Theme.Text,
                TextScaled = true,
                ZIndex = 8,
            }, frame)
            corner(b, 5)
            b.MouseButton1Click:Connect(function()
                Settings.walkSpeed = p[2]
                Settings.lockSpeed = true
                applySpeedForce()
            end)
        end
    end

    -- Status footer
    local statusLbl = mk("TextLabel", {
        Name = "Status",
        Size = UDim2.new(1, -16, 0, 38),
        Position = UDim2.new(0, 8, 1, -42),
        BackgroundColor3 = Theme.Card,
        Text = "IDLE | -",
        TextColor3 = Theme.Muted,
        TextScaled = true,
        TextWrapped = true,
        ZIndex = 7,
    }, win)
    corner(statusLbl, 6)

    -- Live status update
    task.spawn(function()
        while alive do
            local mode = Settings.autoFarm and "FARM" or (Settings.autoSteal and "STEAL" or "IDLE")
            State.mode = mode
            statusLbl.Text = string.format("%s | %s | Carry:%s",
                mode, tostring(State.lastReason or "-"), tostring(isCarryingPack()))
            task.wait(0.3)
        end
    end)

    -- Expose cleanup GUI
    local oldCleanup = env.__YantoSAAPCleanup
    env.__YantoSAAPCleanup = function()
        alive = false
        for _, c in ipairs(connections) do
            pcall(function() c:Disconnect() end)
        end
        clearPreviews()
        pcall(function() gui:Destroy() end)
    end
end

print("[YantoHub] v3.1 loaded. Tekan tombol 'YH' untuk membuka menu.")
