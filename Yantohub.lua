--[[ YantoHub v3.9 - Delta Compatible
- Semua fix v3.8 (noclip speed, infinite carry, scan spam, hasBegin, method cache, autoTeleport, escape skip, fpsBoost, preview, CanvasSize, track, cleanup)
- NEW: Drop-Pickup Trick (anti-AC bypass via natural pickup)
- NEW: Portal Route (TP depan portal/gate dulu sebelum drop)
- NEW: Detector portal + drop prompt + pickup prompt (via YantoDebug)
- FIX: noclip speed, Y-aware movement, anti-anchor, revert detection
]]

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.__YantoSAAPCleanup then pcall(env.__YantoSAAPCleanup) end

local alive = true
local connections = {}
local function track(c) table.insert(connections, c) return c end
print("[YantoHub] Loading v3.9 (Delta Compatible)...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    walkSpeed = 250, speedX2 = false, lockSpeed = false,
    previewPack = true, previewAll = false,
    autoSteal = false, stealMin = "Mythical", unknownOK = true,
    autoTeleport = true, stealDelay = 0.8, standStillTime = 0.8,
    postPlaceWait = 3.0,
    noclipApproach = true, noclipEscape = true, noclipSpeed = 800,
    runTargetStuds = 60, approachTpDist = 100, entryTpDist = 100,
    maxDistance = 15000, homePos = nil,
    autoFarm = false, antiAfk = true, fpsBoost = false, touchedLog = false,
    -- NEW: Drop-Pickup Trick
    useDropPickup = false, usePortalRoute = false,
    portalSearchRadius = 600,
    slowWalkSpeed = 80,
    dropPickupTimeout = 8.0,
}

local State = {
    mode = "IDLE", lastActivity = tick(),
    lastReason = "-", lastStep = "-", lastStepDetail = "-",
    lastCarryMethod = "-", lastBestPath = "-", lastStats = nil,
    busy = false, standstill = false, dynamicSpeedNow = 0,
    lastGameWalkSpeed = 0,
    postTpCooldown = 0, lastDebugText = "",
    touchedParts = {}, lastTouchedSummary = "-", noclipActive = false,
}

local RARITY_ORDER = {"Primordial","Eternal","Omniversal","Divine","Cosmic","Mythical","Legendary","Epic","Rare","Uncommon","Common","Exclusive"}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do RARITY_INDEX[string.lower(name)] = i end

local RARITY_KEYS = {"rarity","tier","grade","quality"}
local UNIT_KEYS = {"unit","character","char","packunit","unitname","hatcherypackname"}
local INCOME_KEYS = {"income","money","cash","persecond","persec","cashsec","earn"}
local OWNER_KEYS = {"owner","ownerid","userid","player","playername","plotowner","hatcheryowner"}
local CARRY_KEYS = {"carry","haspack","holding","stealing","carried","iscarrying"}
local SKIP_NAMES = {"rock","crater","area"}
local PLACE_WORDS = {"place","drop","deliver","store","put","taruh","letak","simpan","pasang","kembalikan"}
local BAD_PROMPT = {"robux","upgrade","skip","open","like","gift","claim","buy","purchase","shop","reward"}
local STEAL_WORDS = {"steal","curi","ambil","pick","take","grab","angkut","bawa","klaim","loot","swipe","snatch"}
local DROP_WORDS = {"drop","jatuh","taruh","let go","lepaskan","release","throw"}
local PICKUP_WORDS = {"pickup","pick up","ambil","grab","collect","raise","angkat"}
local PORTAL_WORDS = {"portal","teleport","gate","finish","exit","return","lobby","base","home"}

-- ============================================================
-- THEME & UI HELPER
-- ============================================================
local Theme = {
    Bg = Color3.fromRGB(12,12,15), Card = Color3.fromRGB(20,20,24), Tile = Color3.fromRGB(30,30,36),
    Input = Color3.fromRGB(24,24,28), Accent = Color3.fromRGB(209,37,109), Accent2 = Color3.fromRGB(120,80,255),
    Outline = Color3.fromRGB(42,42,50), Text = Color3.fromRGB(238,238,244), Muted = Color3.fromRGB(140,140,152),
    Ok = Color3.fromRGB(120,230,160), Bad = Color3.fromRGB(255,100,110), Warn = Color3.fromRGB(255,196,64),
}

local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do o[k] = v end
    if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
    if o:IsA("GuiButton") then o.AutoButtonColor = false end
    if parent then o.Parent = parent end
    return o
end
local function corner(o, r) return mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end
local function stroke(o, color, tr, thick)
    return mk("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = color or Theme.Outline, Transparency = tr or 0.35, Thickness = thick or 1 }, o)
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
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
end

-- ============================================================
-- UTIL
-- ============================================================
local function hasAny(name, keys)
    local l = string.lower(tostring(name or ""))
    if string.find(l, "backpack", 1, true) then return false end
    for _, k in ipairs(keys) do
        if string.find(l, k, 1, true) then return true end
    end
    return false
end

local SUFFIX = { k=1e3, m=1e6, b=1e9, t=1e12 }
local function parseNum(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then
        local n, s = v:match("([%d%.]+)%s*([KkMmBbTt]?)")
        n = n and tonumber(n); if not n then return nil end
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
local function fmtVec(v) return string.format("%.1f,%.1f,%.1f", v.X, v.Y, v.Z) end

-- ============================================================
-- CHARACTER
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

local function getRunSpeed()
    local base = math.max(Settings.walkSpeed or 250, State.lastGameWalkSpeed or 0)
    if base < 250 then base = 250 end
    if Settings.speedX2 then base = base * 2 end
    return math.clamp(base, 250, 5000)
end

local function applySpeedForce()
    local hum = getHumanoid(); if not hum then return end
    if State.standstill then
        if hum.WalkSpeed ~= 0 then pcall(function() hum.WalkSpeed = 0 end) end
        return
    end
    if State.dynamicSpeedNow > 0 then
        if math.abs(hum.WalkSpeed - State.dynamicSpeedNow) > 0.2 then
            pcall(function() hum.WalkSpeed = State.dynamicSpeedNow end)
        end
        return
    end
    if not Settings.lockSpeed then
        if hum.WalkSpeed > 0 then
            State.lastGameWalkSpeed = hum.WalkSpeed
        elseif State.lastGameWalkSpeed and State.lastGameWalkSpeed > 0 then
            pcall(function() hum.WalkSpeed = State.lastGameWalkSpeed end)
        end
        return
    end
    local target = getRunSpeed()
    if math.abs(hum.WalkSpeed - target) > 0.2 then pcall(function() hum.WalkSpeed = target end) end
end

track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
end))

-- ============================================================
-- NOCLIP (preserve CanCollide asli)
-- ============================================================
local origCanCollide = setmetatable({}, { __mode = "k" })
local function setNoclip(on)
    local char = getCharacter(); if not char then return end
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") then
            if on then
                if origCanCollide[d] == nil then origCanCollide[d] = d.CanCollide end
                if d.CanCollide then pcall(function() d.CanCollide = false end) end
            else
                local old = origCanCollide[d]
                if old ~= nil then
                    pcall(function() d.CanCollide = old end)
                    origCanCollide[d] = nil
                else
                    pcall(function() d.CanCollide = true end)
                end
            end
        end
    end
    State.noclipActive = on
end

-- ============================================================
-- ANTI-AFK + TOUCHED LOG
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
        if Settings.antiAfk and (tick() - State.lastActivity >= 15) then
            doVirtualTap(); touchActivity()
        end
        task.wait(1)
    end
end)
track(UserInputService.InputBegan:Connect(function(_, gpe)
    if not gpe then touchActivity() end
end))

task.spawn(function()
    while alive do
        if Settings.touchedLog then
            local root = getRootPart()
            if root then
                local ok, parts = pcall(function()
                    return workspace:GetPartBoundsInRadius(root.Position, 10)
                end)
                if ok and parts then
                    local names = {}
                    for _, p in ipairs(parts) do
                        if p:IsA("BasePart") and p ~= root and p.Name ~= "" then
                            names[#names + 1] = p.Name
                            if #names >= 6 then break end
                        end
                    end
                    if #names > 0 then State.lastTouchedSummary = table.concat(names, ",") end
                end
            end
        end
        task.wait(0.8)
    end
end)

-- ============================================================
-- PLOT MILIK SENDIRI
-- ============================================================
local function matchesMe(v)
    if v == LocalPlayer then return true end
    local t = typeof(v)
    if t == "number" then return v == LocalPlayer.UserId end
    if t == "string" then
        local l = string.lower(v)
        return l == string.lower(LocalPlayer.Name) or l == string.lower(LocalPlayer.DisplayName) or v == tostring(LocalPlayer.UserId)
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
    return false
end
local ownPlotCache, ownPlotSure = nil, false
local function getOwnPlot()
    if ownPlotCache and ownPlotCache.Parent and ownPlotSure then return ownPlotCache end
    local plots = workspace:FindFirstChild("Plots"); if not plots then return nil end
    for _, plot in ipairs(plots:GetChildren()) do
        if plotBelongsToMe(plot) then ownPlotCache, ownPlotSure = plot, true; return plot end
    end
    if not ownPlotCache or not ownPlotCache.Parent then
        local root = getRootPart()
        if root then
            local best, bd = nil, 400
            for _, plot in ipairs(plots:GetChildren()) do
                local p = getPos(plot)
                if p then local d = (p - root.Position).Magnitude; if d < bd then best, bd = plot, d end end
            end
            ownPlotCache = best
        end
    end
    return ownPlotCache
end
local function isOwn(obj) local own = getOwnPlot(); return own ~= nil and obj:IsDescendantOf(own) end
local function getHomePos() if Settings.homePos then return Settings.homePos end; local own = getOwnPlot(); return own and getPos(own) or nil end

-- ============================================================
-- PROMPT
-- ============================================================
local function promptText(p)
    return string.lower(p.Name) .. " " .. string.lower(tostring(p.ActionText or "")) .. " " .. string.lower(tostring(p.ObjectText or ""))
end
local function isBadPrompt(p) return hasAny(promptText(p), BAD_PROMPT) end

local function isStealPrompt(p)
    if isBadPrompt(p) then return false end
    local l = string.lower(p.Name)
    local a = string.lower(tostring(p.ActionText or ""))
    local o = string.lower(tostring(p.ObjectText or ""))
    local combined = l .. " " .. a .. " " .. o
    for _, w in ipairs(STEAL_WORDS) do
        if string.find(combined, w, 1, true) then return true end
    end
    -- Drop/pickup prompts bukan steal prompt
    for _, w in ipairs(DROP_WORDS) do
        if string.find(combined, w, 1, true) then return false end
    end
    for _, w in ipairs(PICKUP_WORDS) do
        if string.find(combined, w, 1, true) then return false end
    end
    local cur = p.Parent
    for _ = 1, 6 do
        cur = cur and cur.Parent
        if not cur then break end
        if cur.Name == "SpawnedPacks" then
            local t = l .. " " .. a
            if not hasAny(t, PLACE_WORDS) then return true end
        end
    end
    return false
end

local function getPromptWorldPos(prompt)
    if not prompt or not prompt.Parent then return nil end
    local ok, pos = pcall(function()
        if prompt.Parent:IsA("Attachment") then return prompt.Parent.WorldPosition end
        if prompt.Parent:IsA("BasePart") then return prompt.Parent.Position end
    end)
    if ok and pos then return pos end
    local cur = prompt
    for _ = 1, 5 do
        cur = cur.Parent; if not cur then break end
        if cur:IsA("BasePart") then return cur.Position end
        if cur:IsA("Model") then return cur:GetPivot().Position end
    end
    return nil
end

-- failed method expire 20s
local failedPromptMethods = setmetatable({}, { __mode = "k" })
local function isMethodFailed(prompt, method)
    local rec = failedPromptMethods[prompt]
    if not rec or not rec[method] then return false end
    if tick() - rec[method] > 20 then rec[method] = nil; return false end
    return true
end
local function markMethodFailed(prompt, method)
    if not prompt or not method or method == "none" or method == "gone" then return end
    local rec = failedPromptMethods[prompt] or {}
    rec[method] = tick()
    failedPromptMethods[prompt] = rec
end

local function triggerPrompt(prompt, stillRoot)
    if not prompt or not prompt.Parent then return false, "gone" end
    pcall(function() prompt.RequiresLineOfSight = false end)
    local hold = prompt.HoldDuration or 0

    if not isMethodFailed(prompt, "manual_hold") then
        local okH, hasBegin = pcall(function() return prompt.InputHoldBegin ~= nil end)
        if okH and hasBegin then
            local okB = pcall(function() prompt:InputHoldBegin() end)
            if okB then
                local startT = tick()
                while alive and tick() - startT < hold + 0.15 do
                    if stillRoot then
                        pcall(function()
                            stillRoot.AssemblyLinearVelocity = Vector3.zero
                            stillRoot.AssemblyAngularVelocity = Vector3.zero
                        end)
                    end
                    task.wait(0.05)
                end
                pcall(function() prompt:InputHoldEnd() end)
                return true, "manual_hold"
            end
        end
    end

    if type(fireproximityprompt) == "function" then
        if not isMethodFailed(prompt, "fpp_2arg") then
            local okA2 = pcall(function() fireproximityprompt(prompt, hold) end)
            if okA2 then return true, "fpp_2arg" end
        end
        if not isMethodFailed(prompt, "fpp_single") then
            local okA = pcall(function() fireproximityprompt(prompt) end)
            if okA then return true, "fpp_single" end
        end
    end
    if type(fireprompt) == "function" and not isMethodFailed(prompt, "fireprompt") then
        local okC = pcall(function() fireprompt(prompt) end)
        if okC then return true, "fireprompt" end
    end
    return false, "none"
end

local function findPlacePrompt()
    local own = getOwnPlot()
    if not own and Settings.homePos then
        local plots = workspace:FindFirstChild("Plots")
        if plots then
            local best, bd = nil, 400
            for _, plot in ipairs(plots:GetChildren()) do
                local p = getPos(plot)
                if p then
                    local d = (p - Settings.homePos).Magnitude
                    if d < bd then best, bd = plot, d end
                end
            end
            own = best
        end
    end
    if not own then return nil end
    local fallbackPrompt = nil
    for _, d in ipairs(own:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled and not isBadPrompt(d) and not isStealPrompt(d) then
            local t = string.lower(d.Name) .. " " .. string.lower(tostring(d.ActionText or ""))
            if hasAny(t, PLACE_WORDS) then return d end
            if not fallbackPrompt then fallbackPrompt = d end
        end
    end
    return fallbackPrompt
end

local function waitForPlacePrompt(timeout)
    local t0 = tick()
    local p = findPlacePrompt()
    while alive and not p and (tick() - t0) < (timeout or 2.5) do
        task.wait(0.2)
        p = findPlacePrompt()
    end
    return p
end

-- ============================================================
-- CARRY DETECTION
-- ============================================================
local function attrsCarry(inst)
    for k, v in pairs(inst:GetAttributes()) do
        if hasAny(k, CARRY_KEYS) then
            if v == true or (type(v) == "string" and v ~= "") or (type(v) == "number" and v > 0) then return true end
        end
    end
    return false
end
local function hasStealingText(root)
    if not root then return false end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("TextLabel") or d:IsA("TextButton") then
            local t = string.lower(d.Text or "")
            if string.find(t, "mencuri", 1, true) or string.find(t, "stealing", 1, true) then return true end
        end
    end
    return false
end
local function getCharPartSet(char)
    local set = {}
    for _, d in ipairs(char:GetDescendants()) do if d:IsA("BasePart") then set[d] = true end end
    return set
end
local function isModelWeldedToChar(model, char, charParts)
    if not model or not char then return false end
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("WeldConstraint") or d:IsA("Weld") or d:IsA("Motor6D") or d:IsA("Motor") or d:IsA("Snap") then
            if (d.Part0 and charParts[d.Part0]) or (d.Part1 and charParts[d.Part1]) then return true end
        end
    end
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("WeldConstraint") or d:IsA("Weld") or d:IsA("Motor6D") or d:IsA("Motor") then
            if (d.Part0 and d.Part0:IsDescendantOf(model)) or (d.Part1 and d.Part1:IsDescendantOf(model)) then return true end
        end
    end
    return false
end
local function isPackStillInSpawned(pack)
    if not pack or not pack.Parent then return false end
    local cur = pack
    for _ = 1, 6 do
        cur = cur.Parent; if not cur then break end
        if cur.Name == "SpawnedPacks" or cur.Name == "PlacedPacks" then return true end
    end
    return false
end
local function verifyCarried(pack, origPos)
    local char = getCharacter(); if not char then return false, "no_char" end
    if hasStealingText(char) then return true, "mencuri_char" end
    if pack and pack.Parent and hasStealingText(pack) then return true, "mencuri_pack" end
    if attrsCarry(char) or attrsCarry(LocalPlayer) then return true, "attr_carry" end
    if pack and pack.Parent and not isPackStillInSpawned(pack) then return true, "left_spawned" end
    local charParts = getCharPartSet(char)
    if pack and isModelWeldedToChar(pack, char, charParts) then return true, "welded" end
    if pack and origPos then
        local p = getPos(pack)
        if p and (p - origPos).Magnitude > 3 then return true, "moved_" .. math.floor((p - origPos).Magnitude) end
    end
    return false, "none"
end
local function isCarryingPack()
    local char = getCharacter(); if not char then return false end
    if hasStealingText(char) then return true end
    if attrsCarry(char) or attrsCarry(LocalPlayer) then return true end
    return false
end

-- ============================================================
-- COLLECT & SCAN
-- ============================================================
local function collectPacks()
    local list = {}
    local seen = {}
    local function add(obj, origin)
        if not obj or seen[obj] then return end
        if obj:IsA("Model") or obj:IsA("BasePart") then
            seen[obj] = true
            list[#list + 1] = { obj = obj, origin = origin }
        end
    end
    local gameFolder = workspace:FindFirstChild("Game")
    local gamePacks = gameFolder and gameFolder:FindFirstChild("Packs")
    if gamePacks then
        for _, stage in ipairs(gamePacks:GetChildren()) do
            local sp = stage:FindFirstChild("SpawnedPacks")
            if sp then for _, c in ipairs(sp:GetChildren()) do add(c, "world") end end
        end
    end
    if #list == 0 then
        for _, d in ipairs(workspace:GetDescendants()) do
            if d.Name == "SpawnedPacks" then
                for _, c in ipairs(d:GetChildren()) do add(c, "world") end
            end
        end
    end
    return list
end

local infoCache = setmetatable({}, { __mode = "k" })
local function extractPackInfo(obj)
    local cached = infoCache[obj]
    if cached and (tick() - cached.t) < 1.0 then return cached.info end
    local info = { unit = nil, rarity = nil, income = nil, fromBillboard = false }
    for k, v in pairs(obj:GetAttributes()) do
        if not info.unit and hasAny(k, UNIT_KEYS) and type(v) == "string" then info.unit = v end
        if not info.rarity and hasAny(k, RARITY_KEYS) then info.rarity = tostring(v) end
        if not info.income and hasAny(k, INCOME_KEYS) then info.income = parseNum(v) end
    end
    for _, c in ipairs(obj:GetDescendants()) do
        if c:IsA("TextLabel") or c:IsA("TextButton") then
            local txt = c.Text or ""
            if txt ~= "" then
                if not info.rarity then
                    local r = txt:match("[Rr]arity[:%s]+([%a]+)") or txt:match("[Tt]ier[:%s]+([%a]+)") or txt:match("[Gg]rade[:%s]+([%a]+)")
                    if r then info.rarity = r; info.fromBillboard = true end
                    if not info.rarity then
                        local rr = rarityFromText(txt)
                        if rr then info.rarity = rr; info.fromBillboard = true end
                    end
                end
                if not info.income then
                    local m = txt:match("[Mm]oney[:%s]+([%d%.]+%s*[KkMmBbTt]?)")
                    if m then info.income = parseNum(m); info.fromBillboard = true end
                end
            end
        elseif c:IsA("ValueBase") then
            local ok, v = pcall(function() return c.Value end)
            if ok and v ~= nil then
                if not info.unit and hasAny(c.Name, UNIT_KEYS) and type(v) == "string" then info.unit = v end
                if not info.rarity and hasAny(c.Name, RARITY_KEYS) then info.rarity = tostring(v) end
                if not info.income and hasAny(c.Name, INCOME_KEYS) then info.income = parseNum(v) end
            end
        end
    end
    if not info.unit and obj:IsA("Model") then info.unit = obj.Name end
    infoCache[obj] = { info = info, t = tick() }
    return info
end

local function getStealPrompt(obj, fromPos)
    local bestEn, bestDis = nil, nil; local bestEnD, bestDisD = math.huge, math.huge
    for _, d in ipairs(obj:GetDescendants()) do
        if d:IsA("ProximityPrompt") and isStealPrompt(d) then
            local pp = getPromptWorldPos(d)
            local dist = (pp and fromPos) and (pp - fromPos).Magnitude or math.huge
            if d.Enabled then
                if dist < bestEnD or not bestEn then bestEn, bestEnD = d, dist end
            else
                if dist < bestDisD or not bestDis then bestDis, bestDisD = d, dist end
            end
        end
    end
    return bestEn or bestDis, (bestEn ~= nil)
end

local failedUntil = setmetatable({}, { __mode = "k" })

local function scanPacks()
    local out = {}
    local stats = { cand=0, ok=0, own=0, rar=0, far=0, black=0, nopos=0, noprompt=0, cool=0, dis=0, norar=0 }
    local root = getRootPart(); if not root then return out, stats end
    local minScore = getRarityScore(Settings.stealMin)
    local now = tick()
    local char = getCharacter()
    local charParts = char and getCharPartSet(char) or {}
    for _, e in ipairs(collectPacks()) do
        local obj = e.obj
        stats.cand = stats.cand + 1
        local skip = false
        if hasAny(obj.Name, SKIP_NAMES) then stats.black = stats.black + 1; skip = true
        elseif isOwn(obj) then stats.own = stats.own + 1; skip = true
        elseif failedUntil[obj] and failedUntil[obj] > now then stats.cool = stats.cool + 1; skip = true
        elseif char and isModelWeldedToChar(obj, char, charParts) then stats.noprompt = stats.noprompt + 1; skip = true
        end
        if not skip then
            local pos = getPos(obj)
            if not pos then stats.nopos = stats.nopos + 1
            elseif (pos - root.Position).Magnitude > Settings.maxDistance then stats.far = stats.far + 1
            else
                local info = extractPackInfo(obj)
                local score = getRarityScore(info.rarity)
                if info.rarity then
                    if score > minScore then stats.rar = stats.rar + 1; skip = true end
                else
                    if not Settings.unknownOK then stats.norar = stats.norar + 1; skip = true
                    else score = 998 end
                end
                if not skip then
                    local prompt, isEn = getStealPrompt(obj, root.Position)
                    if not prompt then stats.noprompt = stats.noprompt + 1
                    else
                        if not isEn then stats.dis = stats.dis + 1 end
                        stats.ok = stats.ok + 1
                        out[#out + 1] = { obj=obj, prompt=prompt, promptEnabled=isEn, info=info, score=score, dist=(pos-root.Position).Magnitude, origin=e.origin }
                    end
                end
            end
        end
    end
    return out, stats
end

local function pickBest(list)
    local minScore = getRarityScore(Settings.stealMin)
    local bestEn, bestDisTop
    for _, c in ipairs(list) do
        if c.promptEnabled then
            if not bestEn then bestEn = c
            elseif c.score < bestEn.score or (c.score == bestEn.score and c.dist < bestEn.dist) then bestEn = c end
        else
            if c.score and c.score <= minScore then
                if not bestDisTop then bestDisTop = c
                elseif c.score < bestDisTop.score or (c.score == bestDisTop.score and c.dist < bestDisTop.dist) then bestDisTop = c end
            end
        end
    end
    return bestEn or bestDisTop, (bestEn and "en_true" or (bestDisTop and "en_false_top" or "none"))
end

local function step(name, detail) State.lastStep = name; State.lastStepDetail = tostring(detail or "") end

-- ============================================================
-- RUN NOCLIP (Y-aware, anti-anchor, revert detection)
-- ============================================================
local function runNoclipTo(targetPos, opts)
    opts = opts or {}
    local root = getRootPart(); local hum = getHumanoid()
    if not root or not hum then return false, "no_char", 0 end
    if hum.Health <= 0 then return false, "dead", 0 end
    local speed = opts.speed or math.max(getRunSpeed(), Settings.noclipSpeed or 800, State.lastGameWalkSpeed or 0)
    local maxTime = opts.maxTime or 15
    local minTravel = opts.minTravel or 0
    local prevWalkSpeed = hum.WalkSpeed

    local prevDynamic = State.dynamicSpeedNow
    State.dynamicSpeedNow = speed
    State.standstill = false
    setNoclip(true)

    local startPos = root.Position
    local maxTravel = 0
    local startT = tick()
    local lastPos = startPos
    local stuck = 0
    local revertCount = 0
    local lastRefresh = 0

    pcall(function()
        root.Anchored = false
        hum.AutoRotate = true
        hum.PlatformStand = false
        hum.Sit = false
        hum.WalkSpeed = speed
    end)

    while alive and (tick() - startT) < maxTime do
        local cur = root.Position
        local travelled = (cur - startPos).Magnitude
        if travelled > maxTravel then maxTravel = travelled end

        local diff = targetPos - cur
        local dist3D = diff.Magnitude
        local diffH = Vector3.new(diff.X, 0, diff.Z)
        local distH = diffH.Magnitude

        if distH < 4 and math.abs(diff.Y) < 6 then break end
        if targetPos and dist3D < 4 then break end
        if (not targetPos) and maxTravel >= minTravel then break end
        if minTravel > 0 and maxTravel >= minTravel and targetPos and distH < 100 then break end

        if tick() - lastRefresh > 0.25 then
            setNoclip(true)
            pcall(function()
                if root.Anchored then root.Anchored = false end
                if hum.PlatformStand then hum.PlatformStand = false end
                if hum.Sit then hum.Sit = false end
            end)
            lastRefresh = tick()
        end

        if distH > 0.1 then
            pcall(function()
                hum.WalkSpeed = speed
                hum:Move(diffH.Unit, false)
            end)
        elseif math.abs(diff.Y) >= 1.5 then
            local newY = cur.Y + math.clamp(diff.Y, -20, 20)
            pcall(function()
                root.CFrame = CFrame.new(Vector3.new(cur.X, newY, cur.Z))
            end)
        end

        if (cur - lastPos).Magnitude < 0.3 then
            stuck = stuck + 1
            if stuck >= 6 then
                local dir3 = diff.Magnitude > 0.1 and diff.Unit or Vector3.new(1, 0, 0)
                local nudge = cur + dir3 * math.min(30, math.max(8, dist3D))
                local before = root.Position
                pcall(function()
                    root.Anchored = false
                    root.CFrame = CFrame.new(nudge)
                end)
                task.wait(0.03)
                local after = root.Position
                if (after - before).Magnitude < 2 and dist3D > 10 then
                    revertCount = revertCount + 1
                    if revertCount >= 4 then
                        local names = {}
                        local okP, parts = pcall(function()
                            return workspace:GetPartBoundsInRadius(root.Position, 12)
                        end)
                        if okP and parts then
                            for _, p in ipairs(parts) do
                                if p:IsA("BasePart") and p ~= root and p.Name ~= "" then
                                    names[#names + 1] = p.Name
                                    if #names >= 5 then break end
                                end
                            end
                        end
                        if #names > 0 then State.lastTouchedSummary = table.concat(names, ",") end
                        State.dynamicSpeedNow = prevDynamic
                        setNoclip(false)
                        pcall(function()
                            hum:Move(Vector3.zero, false)
                            hum.WalkSpeed = prevWalkSpeed > 0 and prevWalkSpeed or State.lastGameWalkSpeed or getRunSpeed()
                        end)
                        return false, "blocked_revert", maxTravel
                    end
                else
                    revertCount = 0
                end
                stuck = 0
            end
        else
            stuck = 0
            revertCount = 0
        end

        lastPos = cur
        task.wait(0.05)
    end

    State.dynamicSpeedNow = prevDynamic
    setNoclip(false)
    task.wait(0.15)
    pcall(function()
        if hum then
            hum:Move(Vector3.zero, false)
            hum.WalkSpeed = prevWalkSpeed > 0 and prevWalkSpeed or State.lastGameWalkSpeed or getRunSpeed()
        end
    end)

    local finalDiff = targetPos and (targetPos - root.Position) or Vector3.zero
    local finalDistH = Vector3.new(finalDiff.X, 0, finalDiff.Z).Magnitude
    if targetPos and finalDistH > 20 then return false, "not_reached", maxTravel end
    if minTravel > 0 and maxTravel < minTravel then return false, "short_" .. math.floor(maxTravel), maxTravel end
    return true, "ok", maxTravel
end

local function progressiveTeleport(targetPos, opts)
    opts = opts or {}
    local root = getRootPart(); local hum = getHumanoid()
    if not root or not hum then return false, "no_char", 0 end
    local stepDist = opts.stepDist or 60
    local interval = opts.interval or 0.05
    local maxTime = opts.maxTime or 10
    local stopDist = opts.stopDist or 4
    local startT = tick()
    local startPos = root.Position
    local prevDyn = State.dynamicSpeedNow
    local prevWalk = hum.WalkSpeed
    State.dynamicSpeedNow = opts.speed or math.max(getRunSpeed(), Settings.noclipSpeed or 800)
    State.standstill = false
    setNoclip(true)
    local stuck = 0

    while alive and (tick() - startT) < maxTime do
        local cur = root.Position
        local diff = targetPos - cur
        local dist = diff.Magnitude
        if dist <= stopDist then
            State.dynamicSpeedNow = prevDyn
            setNoclip(false)
            pcall(function() hum.WalkSpeed = prevWalk > 0 and prevWalk or State.lastGameWalkSpeed or getRunSpeed() end)
            return true, "ok", (cur - startPos).Magnitude
        end
        local newPos = cur + diff.Unit * math.min(stepDist, dist)
        local before = cur
        local ok = pcall(function()
            root.Anchored = false
            if hum then hum.PlatformStand = false; hum.Sit = false end
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            root.CFrame = CFrame.new(newPos)
        end)
        if not ok then
            State.dynamicSpeedNow = prevDyn
            setNoclip(false)
            return false, "cframe_error", (cur - startPos).Magnitude
        end
        task.wait(interval)
        local after = root.Position
        if (after - before).Magnitude < 1.5 then
            stuck = stuck + 1
            if stuck >= 5 then
                State.dynamicSpeedNow = prevDyn
                setNoclip(false)
                return false, "tp_reverted", (after - startPos).Magnitude
            end
        else
            stuck = 0
        end
    end
    State.dynamicSpeedNow = prevDyn
    setNoclip(false)
    return false, "timeout", (root.Position - startPos).Magnitude
end

-- ============================================================
-- ENTER BASE NATURAL
-- ============================================================
local function enterBaseNatural(homePos)
    local root = getRootPart(); local hum = getHumanoid()
    if not root or not hum or not homePos then return false, "no_char_or_home" end
    if hum.Health <= 0 then return false, "dead" end
    local prevWalk = hum.WalkSpeed
    local cur = root.Position
    local toHome = homePos - cur
    local distHome = toHome.Magnitude

    if Settings.autoTeleport and distHome > Settings.entryTpDist + 20 then
        local tpTarget = homePos - toHome.Unit * Settings.entryTpDist
        setNoclip(false)
        local before = root.Position
        pcall(function()
            root.Anchored = false
            root.CFrame = CFrame.new(tpTarget + Vector3.new(0, 5, 0))
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        State.postTpCooldown = tick() + 1.0
        step("TP_OUTSIDE_BASE", fmtVec(tpTarget) .. " dist=" .. math.floor(Settings.entryTpDist))
        task.wait(0.35)
        local after = root.Position
        local distNow = (homePos - after).Magnitude
        if (after - before).Magnitude < 5 and distNow > Settings.entryTpDist + 300 then
            step("TP_BASE_REVERTED", "distNow=" .. math.floor(distNow))
            local okP, rP = progressiveTeleport(homePos, {
                stepDist = 70,
                maxTime = math.clamp(distNow / 1200 + 2, 6, 20),
                stopDist = math.max(12, Settings.entryTpDist * 0.5),
            })
            step("TP_BASE_PROGRESSIVE", tostring(rP))
            if not okP then return false, "tp_base_failed:" .. tostring(rP) end
        end
    elseif distHome > 400 then
        local okN, rN, trN = runNoclipTo(homePos, {
            speed = math.max(getRunSpeed(), Settings.noclipSpeed or 800, State.lastGameWalkSpeed or 0),
            maxTime = math.clamp(distHome / 1000 * 1.5, 10, 45),
        })
        step("BASE_NOCLIP_RUN", tostring(rN) .. " trav=" .. math.floor(trN or 0))
    end

    setNoclip(false); task.wait(0.2)
    local speed = Settings.lockSpeed and getRunSpeed() or math.max(250, State.lastGameWalkSpeed or getRunSpeed())
    State.standstill = false
    pcall(function()
        root.Anchored = false
        hum.WalkSpeed = speed
        hum.AutoRotate = true
        hum.PlatformStand = false
    end)
    local startT = tick(); local lastPos = root.Position; local stuck = 0; local maxDur = 12
    step("ENTER_BASE_NATURAL", "from=" .. fmtVec(root.Position))
    while alive and (tick() - startT) < maxDur do
        local cur2 = root.Position; local dist = (homePos - cur2).Magnitude
        if dist < 8 then break end
        local dir = homePos - cur2
        local dirH = Vector3.new(dir.X, 0, dir.Z)
        if dirH.Magnitude > 0.1 then pcall(function() hum.WalkSpeed = speed; hum:Move(dirH.Unit, false) end) end
        if (cur2 - lastPos).Magnitude < 0.3 then
            stuck = stuck + 1
            if stuck > 8 then pcall(function() hum.Jump = true; hum:ChangeState(Enum.HumanoidStateType.Jumping) end); stuck = 0 end
        else stuck = 0 end
        lastPos = cur2; task.wait(0.05)
    end
    pcall(function()
        hum:Move(Vector3.zero, false)
        hum.WalkSpeed = prevWalk > 0 and prevWalk or State.lastGameWalkSpeed or getRunSpeed()
    end)
    local finalDist = (homePos - root.Position).Magnitude
    step("ENTERED_BASE", "finalDist=" .. math.floor(finalDist))
    if finalDist > 150 then return false, "base_not_reached:" .. math.floor(finalDist) end
    return true, "ok"
end

-- ============================================================
-- VERIFY DELIVERED
-- ============================================================
local function verifyPackDelivered(pack, waitTime)
    task.wait(waitTime or 2.0)
    if not pack or not pack.Parent then
        if isCarryingPack() then return false, "still_carrying" end
        return true, "pack_gone"
    end
    if isOwn(pack) then return true, "in_plot" end
    if isPackStillInSpawned(pack) then return false, "pack_returned_to_spawn" end
    if isCarryingPack() then return false, "still_carrying" end
    return true, "other"
end

-- ============================================================
-- DROP-PICKUP TRICK (NEW v3.9)
-- ============================================================
local function findPortalNear(pos, radius)
    local best, bestD = nil, radius or 600
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("BasePart") then
            local n = string.lower(d.Name)
            if hasAny(n, PORTAL_WORDS) then
                local dist = (d.Position - pos).Magnitude
                if dist < bestD then best, bestD = d, dist end
            end
        end
    end
    return best, bestD
end

local function findDropPrompt(pack)
    if not pack then return nil end
    local function scan(root)
        if not root then return nil end
        for _, d in ipairs(root:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Enabled and not isBadPrompt(d) then
                local t = promptText(d)
                if hasAny(t, DROP_WORDS) then return d end
            end
        end
        return nil
    end
    return scan(pack) or scan(getCharacter()) or scan(getRootPart())
end

local function findPickupPrompt(pack)
    if not pack then return nil end
    for _, d in ipairs(pack:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled and not isBadPrompt(d) then
            local t = promptText(d)
            if hasAny(t, PICKUP_WORDS) then return d end
        end
    end
    return nil
end

local function tryDropPickup(pack)
    local root = getRootPart()
    if not root then return false, "no_root" end
    if not isCarryingPack() then
        step("DROP_NOT_CARRYING", "pack tidak sedang di-carry")
        return false, "not_carrying"
    end
    local dropP = findDropPrompt(pack)
    if not dropP then
        step("DROP_NO_PROMPT", "tidak ada drop prompt di pack/char/root")
        return false, "no_drop_prompt"
    end
    step("DROP_TRIGGER", dropP.Name .. " (ActionText=" .. tostring(dropP.ActionText) .. ")")
    local ok, method = triggerPrompt(dropP, root)
    if not ok then
        step("DROP_FIRE_FAIL", tostring(method))
        return false, "drop_fire_fail_" .. tostring(method)
    end

    -- Tunggu pack detach dari player
    local t0 = tick()
    while alive and tick() - t0 < 2.5 do
        if not isCarryingPack() then break end
        task.wait(0.1)
    end
    if isCarryingPack() then
        step("DROP_STILL_CARRYING", "prompt fire tapi pack masih nempel")
        return false, "still_carrying_after_drop"
    end

    local packPos = getPos(pack)
    if not packPos then
        step("DROP_PACK_GONE", "pack hilang setelah drop")
        return false, "pack_gone_after_drop"
    end
    local distToPack = (packPos - root.Position).Magnitude
    step("DROP_SUCCESS", "pack di " .. fmtVec(packPos) .. " dist=" .. math.floor(distToPack))

    -- Jalan pelan ke pack untuk trigger pickup natural
    local prevDynamic = State.dynamicSpeedNow
    State.dynamicSpeedNow = Settings.slowWalkSpeed
    local walkT0 = tick()
    local pickedUp = false
    local pickupMethod = "none"

    while alive and tick() - walkT0 < Settings.dropPickupTimeout do
        local r = getRootPart()
        if not r then break end
        local pp = getPos(pack)
        if pp then
            local diff = pp - r.Position
            local diffH = Vector3.new(diff.X, 0, diff.Z)
            if diffH.Magnitude > 2 then
                pcall(function()
                    local hum = getHumanoid()
                    if hum then
                        hum.WalkSpeed = Settings.slowWalkSpeed
                        hum:Move(diffH.Unit, false)
                    end
                end)
            end
        end

        -- Auto pickup? (jalan dekat = auto masuk)
        if isCarryingPack() then
            pickedUp = true; pickupMethod = "auto"
            break
        end

        -- Manual pickup prompt?
        local pickP = findPickupPrompt(pack)
        if pickP and pickP.Enabled then
            local pickPos = getPromptWorldPos(pickP)
            if pickPos and (pickPos - r.Position).Magnitude < (pickP.MaxActivationDistance or 10) - 1 then
                local ok2, m2 = triggerPrompt(pickP, r)
                if ok2 then
                    task.wait(0.3)
                    if isCarryingPack() then
                        pickedUp = true; pickupMethod = "prompt_" .. tostring(m2)
                        break
                    end
                end
            end
        end

        task.wait(0.1)
    end

    State.dynamicSpeedNow = prevDynamic

    if pickedUp then
        step("PICKUP_SUCCESS", "metode=" .. pickupMethod)
        return true, "drop_pickup_ok_" .. pickupMethod
    end
    step("PICKUP_FAIL", "timeout=" .. Settings.dropPickupTimeout)
    return false, "pickup_failed"
end

-- ============================================================
-- STEAL UTAMA
-- ============================================================
local function getPackBottomPos(pack)
    if not pack then return nil end
    local ok, cf, size = pcall(function() return pack:GetBoundingBox() end)
    if ok and cf and size then return Vector3.new(cf.Position.X, cf.Position.Y - size.Y / 2, cf.Position.Z) end
    local p = getPos(pack)
    return p and Vector3.new(p.X, p.Y - 2, p.Z) or nil
end

local function computeStandTarget(ppos, bottom, maxDist)
    local maxD = math.max(4, (maxDist or 10) - 1.5)
    local groundY = bottom and (bottom.Y + 3) or ppos.Y
    local probe = Vector3.new(ppos.X, groundY, ppos.Z)
    local diff = ppos - probe
    if diff.Magnitude > maxD then
        probe = ppos - diff.Unit * maxD
        probe = Vector3.new(probe.X, groundY, probe.Z)
    end
    return probe
end

local function performStealFull()
    if isCarryingPack() then
        local homePos = getHomePos(); if not homePos then return false, "carry_no_home" end
        step("ALREADY_CARRY", "escape run")
        local okA, rA = enterBaseNatural(homePos)
        local placeP = waitForPlacePrompt(2.5)
        if placeP then
            step("PLACE_EXISTING", placeP.Name)
            triggerPrompt(placeP, getRootPart())
            local t0 = tick()
            while alive and tick() - t0 < 3.0 do
                if not isCarryingPack() then break end
                task.wait(0.15)
            end
            State.standstill = true; task.wait(Settings.postPlaceWait); State.standstill = false
            if isCarryingPack() then return false, "carry_place_failed" end
            return true, "delivered_existing_" .. tostring(rA)
        else
            step("CARRY_NO_PLACE", "no place prompt after base")
            return false, "carry_no_place_after_base"
        end
    end

    local list, stats = scanPacks(); State.lastStats = stats
    local cand, pickReason = pickBest(list)
    if not cand then
        step("NO_PACK", "list=" .. tostring(#list) .. " reason=" .. tostring(pickReason))
        return false, "no_pack"
    end
    State.lastBestPath = cand.obj:GetFullName()
    step("PICKED", string.format("%s rarity=%s dist=%d pick=%s", tostring(cand.info.unit), tostring(cand.info.rarity), math.floor(cand.dist), tostring(pickReason)))

    local pack, prompt = cand.obj, cand.prompt
    local origPos = getPos(pack); local bottom = getPackBottomPos(pack)
    local ppos = getPromptWorldPos(prompt) or origPos
    if not ppos or not bottom then step("NO_POS", "pack or prompt position nil"); return false, "no_pos" end
    local maxDist = prompt.MaxActivationDistance or 10
    local standTarget = computeStandTarget(ppos, bottom, maxDist)

    local root = getRootPart(); if not root then return false, "no_root" end
    local distToPack = (standTarget - root.Position).Magnitude

    if Settings.autoTeleport and distToPack > Settings.approachTpDist + 20 then
        local dirToPack = (standTarget - root.Position).Unit
        local tpPoint = standTarget - dirToPack * Settings.approachTpDist
        setNoclip(false)
        local before = root.Position
        pcall(function()
            root.Anchored = false
            root.CFrame = CFrame.new(tpPoint + Vector3.new(0, 5, 0))
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        State.postTpCooldown = tick() + 1.0
        step("TP_APPROACH", fmtVec(tpPoint) .. " dist=" .. math.floor(Settings.approachTpDist))
        task.wait(0.35)
        local after = root.Position
        local distAfter = (standTarget - after).Magnitude
        if (after - before).Magnitude < 5 and distAfter > Settings.approachTpDist + 300 then
            step("TP_APPROACH_REVERTED", "distAfter=" .. math.floor(distAfter))
            local okP, rP = progressiveTeleport(standTarget, {
                stepDist = 70,
                maxTime = math.clamp(distAfter / 1200 + 2, 6, 20),
                stopDist = math.max(6, Settings.approachTpDist * 0.5),
            })
            step("TP_APPROACH_PROGRESSIVE", tostring(rP))
            if not okP then State.standstill = false; failedUntil[pack] = tick() + 10; return false, "tp_approach_failed:" .. tostring(rP) end
        end
    end

    if Settings.noclipApproach then
        step("APPROACH_NOCLIP_RUN", "target=" .. fmtVec(standTarget))
        local okA, rA, trA = runNoclipTo(standTarget, {
            speed = math.max(getRunSpeed(), Settings.noclipSpeed or 800, State.lastGameWalkSpeed or 0),
            maxTime = 15,
        })
        step("APPROACH_RESULT", tostring(rA) .. " travelled=" .. math.floor(trA or 0))
        if not okA then
            if Settings.autoTeleport and rA ~= "dead" and rA ~= "no_char" then
                step("APPROACH_TP_FALLBACK", tostring(rA))
                local okP, rP = progressiveTeleport(standTarget, {
                    stepDist = 70, maxTime = 8, stopDist = 4,
                })
                step("APPROACH_TP_RESULT", tostring(rP))
                if not okP then
                    State.standstill = false
                    failedUntil[pack] = tick() + 10
                    return false, "approach_fail:" .. tostring(rA) .. "_tp:" .. tostring(rP)
                end
            else
                State.standstill = false
                failedUntil[pack] = tick() + 10
                return false, "approach_fail:" .. tostring(rA)
            end
        end
    else
        pcall(function() root.CFrame = CFrame.new(standTarget); root.AssemblyLinearVelocity = Vector3.zero end); task.wait(0.3)
    end

    local distPromptNow = (root.Position - ppos).Magnitude
    if distPromptNow > (maxDist - 1) then
        local dirToP = (ppos - root.Position)
        local targetPos = ppos - dirToP.Unit * math.max(2, maxDist - 2)
        targetPos = Vector3.new(targetPos.X, standTarget.Y, targetPos.Z)
        setNoclip(false)
        pcall(function()
            root.Anchored = false
            root.CFrame = CFrame.new(targetPos)
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        task.wait(0.25)
    end

    State.standstill = true
    local hum = getHumanoid(); if not hum or hum.Health <= 0 then State.standstill = false; return false, "no_char" end

    local settleT = 0
    while alive and settleT < 1.5 do
        local st = hum:GetState()
        if st == Enum.HumanoidStateType.Running or st == Enum.HumanoidStateType.Landed or st == Enum.HumanoidStateType.RunningNoPhysics then break end
        task.wait(0.05); settleT = settleT + 0.05
    end
    step("SETTLED", "state=" .. tostring(hum:GetState()) .. " t=" .. string.format("%.2f", settleT))

    local promptNow = prompt
    local enabledNow = promptNow and promptNow.Enabled
    local waitStart = tick(); local waitLimit = Settings.standStillTime + 3.0
    while alive and tick() - waitStart < waitLimit do
        pcall(function()
            hum.WalkSpeed = 0
            hum:Move(Vector3.zero, true)
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end)
        if not promptNow or not promptNow.Parent then promptNow = getStealPrompt(pack, root.Position) end
        enabledNow = promptNow and promptNow.Enabled or false
        local curDist = (root.Position - ppos).Magnitude
        if curDist > (maxDist - 1) then
            local dirToP = (ppos - root.Position)
            local targetPos = ppos - dirToP.Unit * math.max(2, maxDist - 2)
            targetPos = Vector3.new(targetPos.X, standTarget.Y, targetPos.Z)
            pcall(function() root.CFrame = CFrame.new(targetPos); root.AssemblyLinearVelocity = Vector3.zero end)
        end
        if enabledNow and (tick() - waitStart) >= Settings.standStillTime then break end
        task.wait(0.05)
    end

    if not promptNow or not promptNow.Parent then State.standstill = false; failedUntil[pack] = tick() + 8; step("NO_PROMPT", "gone after wait"); return false, "no_prompt" end
    if not enabledNow then State.standstill = false; failedUntil[pack] = tick() + 12; step("PROMPT_DISABLED", "still disabled"); return false, "prompt_disabled" end
    step("PROMPT_ENABLED", "ready")

    local holdTime = promptNow.HoldDuration or 1.5
    step("HOLD_PROMPT", "hold=" .. tostring(holdTime))
    local fired, method = triggerPrompt(promptNow, root)
    if not fired then State.standstill = false; failedUntil[pack] = tick() + 8; step("FIRE_FAILED", tostring(method)); return false, "fire_failed" end
    step("FIRED", tostring(method))

    local carried, carryMethod = false, "none"
    local verifyStart = tick(); local verifyTimeout = holdTime + 5.0
    while alive and tick() - verifyStart < verifyTimeout do
        pcall(function() hum.WalkSpeed = 0; root.AssemblyLinearVelocity = Vector3.zero end)
        local okC, meth = verifyCarried(pack, origPos)
        if okC then carried = true; carryMethod = meth or "?"; break end
        task.wait(0.1)
    end
    State.lastCarryMethod = carryMethod
    step("CARRY_VERIFY", tostring(carried) .. "|" .. tostring(carryMethod))
    if not carried then
        State.standstill = false
        failedUntil[pack] = tick() + 15
        markMethodFailed(promptNow, method)
        return false, "steal_failed_" .. tostring(method)
    end

    State.standstill = false
    local homePos = getHomePos(); if not homePos then step("NO_HOME", "cannot escape without home"); return false, "no_home" end

    -- ===== NEW v3.9: DROP-PICKUP TRICK =====
    if Settings.useDropPickup then
        if Settings.usePortalRoute then
            local portal, pdist = findPortalNear(homePos, Settings.portalSearchRadius)
            if portal then
                local portalPos = portal.Position
                local dirToHome = homePos - portalPos
                local dirH = Vector3.new(dirToHome.X, 0, dirToHome.Z)
                local tpTarget = portalPos
                if dirH.Magnitude > 0.1 then
                    tpTarget = portalPos - dirH.Unit * 15
                end
                step("PORTAL_TP", "portal=" .. portal.Name .. " dist=" .. math.floor(pdist))
                setNoclip(false)
                local okTpP = progressiveTeleport(tpTarget, { stepDist = 70, maxTime = 12, stopDist = 6 })
                step("PORTAL_TP_RESULT", tostring(okTpP))
                task.wait(0.5)
            else
                step("PORTAL_NOT_FOUND", "radius=" .. Settings.portalSearchRadius)
            end
        end

        local okDP, rDP = tryDropPickup(pack)
        step("DROP_PICKUP_RESULT", tostring(okDP) .. "|" .. tostring(rDP))
        if not okDP then
            step("DROP_PICKUP_FALLBACK", "lanjut cara normal")
        end
    end
    -- ===== END DROP-PICKUP TRICK =====

    if Settings.noclipEscape then
        local curPos = root.Position; local toHome = homePos - curPos
        local distHomeNow = toHome.Magnitude
        if distHomeNow <= Settings.runTargetStuds * 0.5 then
            step("ESCAPE_SKIP", "near home dist=" .. math.floor(distHomeNow))
        else
            local dirHome = distHomeNow > 0.1 and toHome.Unit or Vector3.new(1, 0, 0)
            local escapeTarget = curPos + dirHome * Settings.runTargetStuds
            step("ESCAPE_NOCLIP_RUN", "studs=" .. tostring(Settings.runTargetStuds))
            local okE, rE, trE = runNoclipTo(escapeTarget, {
                speed = math.max(getRunSpeed(), Settings.noclipSpeed or 800, State.lastGameWalkSpeed or 0),
                maxTime = 10,
                minTravel = Settings.runTargetStuds * 0.7,
            })
            step("ESCAPE_RESULT", tostring(rE) .. " travelled=" .. math.floor(trE or 0))
            if not okE and (trE or 0) < Settings.runTargetStuds * 0.5 then step("ESCAPE_SHORT", "aborting"); return false, "escape_short:" .. math.floor(trE or 0) end
        end
    end

    local okB, rB = enterBaseNatural(homePos)
    step("ENTER_BASE", tostring(rB))
    if not okB then
        local okP, rP = progressiveTeleport(homePos, { stepDist = 70, maxTime = 12, stopDist = 8 })
        step("BASE_TP_FALLBACK", tostring(rP))
        if not okP then return false, "base_fail:" .. tostring(rB) .. "_tp:" .. tostring(rP) end
    end

    local placePrompt = waitForPlacePrompt(2.5)
    if placePrompt then
        step("PLACE_TRIGGER", placePrompt.Name)
        triggerPrompt(placePrompt, root)
    else
        step("PLACE_NO_PROMPT", "no place prompt after base")
    end

    local placeStart = tick()
    while alive and tick() - placeStart < 3.0 do if not isCarryingPack() then break end; task.wait(0.15) end

    step("WAIT_SYNC", tostring(Settings.postPlaceWait) .. "s")
    State.standstill = true
    local syncStart = tick()
    while alive and tick() - syncStart < Settings.postPlaceWait do
        local h = getHumanoid()
        if h then pcall(function() h:Move(Vector3.zero, false); h.WalkSpeed = 0 end) end
        task.wait(0.15)
    end
    State.standstill = false
    pcall(function()
        local h = getHumanoid()
        if h and h.WalkSpeed == 0 then h.WalkSpeed = State.lastGameWalkSpeed > 0 and State.lastGameWalkSpeed or getRunSpeed() end
    end)

    step("VERIFY_DELIVER", "wait 2s")
    local okD, rD = verifyPackDelivered(pack, 2.0)
    step("DELIVER_RESULT", tostring(rD))
    if not okD then return false, "pack_not_delivered:" .. tostring(rD) end

    step("COMPLETE", "carry=" .. carryMethod .. " deliver=" .. tostring(rD))
    return true, "ok_" .. tostring(method) .. "_" .. tostring(carryMethod) .. "_" .. tostring(rD)
end

-- ============================================================
-- AUTO STEAL LOOP
-- ============================================================
task.spawn(function()
    while alive do
        if Settings.autoSteal and not Settings.autoFarm and not State.busy then
            State.busy = true; State.mode = "STEAL"
            local ok, a, b = pcall(performStealFull)
            State.busy = false
            if ok then
                State.lastReason = tostring(b or a)
                local success = (a == true)
                local delay = success and Settings.stealDelay or 0.7
                if b == "no_pack" then delay = 2.5 end
                if b == "carry_no_place_after_base" or b == "carry_no_home" then delay = 3.0 end
                if type(b) == "string" and (string.find(b, "tp_", 1, true) or string.find(b, "approach_fail", 1, true)) then delay = 2.0 end
                task.wait(delay)
            else
                State.lastReason = "error:" .. tostring(a)
                task.wait(1.5)
            end
        else
            task.wait(0.35)
        end
    end
end)

-- ============================================================
-- DEBUG REPORT
-- ============================================================
function env.YantoDebug()
    local lines = {}; local function add(s) lines[#lines + 1] = s end
    add("== YantoHub Debug v3.9 ==")
    add(string.format("PlaceId %s | mode %s | busy %s | minRarity %s | unknownOK %s", tostring(game.PlaceId), State.mode, tostring(State.busy), Settings.stealMin, tostring(Settings.unknownOK)))
    local st = State.lastStats or {}
    add(string.format("Find: cand=%d ok=%d own=%d rar=%d far=%d black=%d nopos=%d noprompt=%d cool=%d dis=%d norar=%d", st.cand or 0, st.ok or 0, st.own or 0, st.rar or 0, st.far or 0, st.black or 0, st.nopos or 0, st.noprompt or 0, st.cool or 0, st.dis or 0, st.norar or 0))
    local own = getOwnPlot(); add("OwnPlot: " .. (own and own:GetFullName() or "nil"))
    add("Best: " .. tostring(State.lastBestPath))
    local home = getHomePos(); add("Home: " .. (home and fmtVec(home) or "nil"))
    local placeP = findPlacePrompt()
    add("PlacePrompt: " .. (placeP and placeP:GetFullName() or "nil"))
    local root = getRootPart()
    add("Pos: " .. (root and fmtVec(root.Position) or "nil"))
    add(string.format("Carrying: %s | carryMethod: %s | runSpeed: %d | noclipSpd: %d | dynSpd: %d | gameSpd: %d", tostring(isCarryingPack()), tostring(State.lastCarryMethod), getRunSpeed(), Settings.noclipSpeed, State.dynamicSpeedNow, State.lastGameWalkSpeed or 0))
    add(string.format("STEP: %s | detail: %s", tostring(State.lastStep), tostring(State.lastStepDetail)))
    add("lastReason: " .. tostring(State.lastReason))
    add("TouchedSummary: " .. tostring(State.lastTouchedSummary))

    -- v3.9: Detector drop-pickup + portal
    if root then
        local portal, pdist = findPortalNear(root.Position, 2000)
        add("Portal terdekat: " .. (portal and (portal.Name .. " dist=" .. math.floor(pdist)) or "nil"))
    end
    local packNow = nil
    if isCarryingPack() then
        local char = getCharacter()
        if char then
            for _, c in ipairs(collectPacks()) do
                if isModelWeldedToChar(c.obj, char, getCharPartSet(char)) then packNow = c.obj; break end
            end
        end
    end
    add("DropPrompt: " .. (packNow and (findDropPrompt(packNow) and findDropPrompt(packNow):GetFullName() or "nil") or "no_pack_carried"))
    add("PickupPrompt: " .. (packNow and (findPickupPrompt(packNow) and findPickupPrompt(packNow):GetFullName() or "nil") or "no_pack_carried"))

    add(string.format("Settings: noclipApproach=%s noclipEscape=%s autoTP=%s lockSpeed=%s dropPickup=%s portalRoute=%s runStuds=%d approachTp=%d entryTp=%d maxDist=%d slowWalk=%d", tostring(Settings.noclipApproach), tostring(Settings.noclipEscape), tostring(Settings.autoTeleport), tostring(Settings.lockSpeed), tostring(Settings.useDropPickup), tostring(Settings.usePortalRoute), Settings.runTargetStuds, Settings.approachTpDist, Settings.entryTpDist, Settings.maxDistance, Settings.slowWalkSpeed))
    local list = scanPacks()
    add("-- Kandidat (maks 8) --")
    for i = 1, math.min(8, #list) do
        local c = list[i]; local obj = c.obj
        add(string.format("[%d] %s unit=%s rarity=%s score=%d en=%s bb=%s dist=%d", i, obj.Name, tostring(c.info.unit), tostring(c.info.rarity), c.score, tostring(c.promptEnabled), tostring(c.info.fromBillboard), math.floor(c.dist)))
    end
    local txt = table.concat(lines, "\n"); State.lastDebugText = txt; print(txt); return txt
end

-- ============================================================
-- FPS BOOST
-- ============================================================
local fpsApplied = {}
local function applyFPSBoostToChar(char)
    if not char then return end
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") or d:IsA("Decal") then
            if not fpsApplied[d] then
                fpsApplied[d] = { obj = d, old = d.LocalTransparencyModifier }
                pcall(function() d.LocalTransparencyModifier = 1 end)
            end
        end
    end
end
local function applyFPSBoostToOthers(on)
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character then applyFPSBoostToChar(p.Character) end
    end
end
local function restoreFPSBoost()
    for _, e in pairs(fpsApplied) do
        pcall(function()
            if e.obj and e.obj.Parent then e.obj.LocalTransparencyModifier = e.old end
        end)
    end
    fpsApplied = {}
end
local function connectFPSForPlayer(p)
    if p == LocalPlayer then return end
    if p.Character and Settings.fpsBoost then applyFPSBoostToChar(p.Character) end
    track(p.CharacterAdded:Connect(function(char)
        if Settings.fpsBoost then
            task.wait(1)
            if Settings.fpsBoost then applyFPSBoostToChar(char) end
        end
    end))
end
for _, p in ipairs(Players:GetPlayers()) do connectFPSForPlayer(p) end
track(Players.PlayerAdded:Connect(connectFPSForPlayer))

-- ============================================================
-- PREVIEW
-- ============================================================
local previewLabels = {}
local previewFrames = {}

local function previewAnchor(pack)
    if pack:IsA("BasePart") then return pack end
    if pack:IsA("Model") then return pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end

local function clearPreviews()
    for pack, bg in pairs(previewLabels) do
        pcall(function()
            if bg then bg:Destroy() end
        end)
        previewLabels[pack] = nil
        previewFrames[pack] = nil
    end
end

local function updatePreviewLabel(pack, info)
    local anchor = previewAnchor(pack)
    if not anchor then return end
    local bg = previewLabels[pack]
    local frame = previewFrames[pack]
    if not bg or not bg.Parent then
        bg = Instance.new("BillboardGui")
        bg.Name = "YantoPreview"
        bg.Size = UDim2.new(0, 180, 0, 55)
        bg.StudsOffset = Vector3.new(0, 3, 0)
        bg.AlwaysOnTop = true
        bg.Adornee = anchor
        bg.Parent = anchor

        frame = mk("Frame", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Card,
            BackgroundTransparency = 0.15
        }, bg)
        corner(frame, 6)
        stroke(frame, Theme.Outline, 0.3, 1)

        mk("TextLabel", {
            Name = "Unit",
            Size = UDim2.new(1, -8, 0, 18),
            Position = UDim2.new(0, 4, 0, 2),
            BackgroundTransparency = 1,
            TextColor3 = Theme.Text,
            TextScaled = true,
            Text = info.unit or "?"
        }, frame)

        mk("TextLabel", {
            Name = "Rarity",
            Size = UDim2.new(1, -8, 0, 16),
            Position = UDim2.new(0, 4, 0, 20),
            BackgroundTransparency = 1,
            TextColor3 = Theme.Accent,
            TextScaled = true,
            Text = "Rarity: " .. (info.rarity or "?")
        }, frame)

        mk("TextLabel", {
            Name = "Money",
            Size = UDim2.new(1, -8, 0, 16),
            Position = UDim2.new(0, 4, 0, 36),
            BackgroundTransparency = 1,
            TextColor3 = Theme.Ok,
            TextScaled = true,
            Text = tostring(info.income or "?")
        }, frame)

        previewLabels[pack] = bg
        previewFrames[pack] = frame
    else
        local unitLabel = frame:FindFirstChild("Unit")
        local rarityLabel = frame:FindFirstChild("Rarity")
        local moneyLabel = frame:FindFirstChild("Money")
        if unitLabel then unitLabel.Text = info.unit or "?" end
        if rarityLabel then rarityLabel.Text = "Rarity: " .. (info.rarity or "?") end
        if moneyLabel then moneyLabel.Text = tostring(info.income or "?") end
    end
end

task.spawn(function()
    while alive do
        local skipPreview = State.busy or tick() < State.postTpCooldown
        for pack, bg in pairs(previewLabels) do
            if not pack or not pack.Parent then
                pcall(function() bg:Destroy() end)
                previewLabels[pack] = nil
                previewFrames[pack] = nil
            end
        end
        if Settings.previewPack and not skipPreview then
            local minScore = getRarityScore(Settings.stealMin)
            local root = getRootPart()
            for _, e in ipairs(collectPacks()) do
                if not hasAny(e.obj.Name, SKIP_NAMES) then
                    local shouldShow = true
                    if not Settings.previewAll and root then
                        local p = getPos(e.obj)
                        if p and (p - root.Position).Magnitude > 300 then shouldShow = false end
                    end
                    if shouldShow then
                        local info = extractPackInfo(e.obj)
                        if info.rarity or info.income then
                            if Settings.previewAll or getRarityScore(info.rarity) <= minScore then
                                updatePreviewLabel(e.obj, info)
                            end
                        end
                    end
                end
            end
        elseif skipPreview and next(previewLabels) then
            clearPreviews()
        end
        task.wait(Settings.fpsBoost and 3.0 or 1.5)
    end
end)

-- ============================================================
-- UI
-- ============================================================
local gui
do
    local parent
    local okH, hui = pcall(function() return gethui and gethui() end)
    if okH and hui then parent = hui
    else
        local okC, cg = pcall(function() return game:GetService("CoreGui") end)
        if okC and cg then parent = cg
        else parent = LocalPlayer:WaitForChild("PlayerGui") end
    end

    gui = mk("ScreenGui", { Name = "YantoHubUI", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true }, parent)
    local toggle = mk("TextButton", { Name = "Toggle", Size = UDim2.new(0, 46, 0, 46), Position = UDim2.new(0.5, -23, 0, 60), BackgroundColor3 = Theme.Accent, Text = "YH", TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 10 }, gui)
    corner(toggle, 23); stroke(toggle, Color3.new(1, 1, 1), 0.6, 1); drag(toggle, toggle)

    local win = mk("Frame", { Name = "Window", Size = UDim2.new(0, 310, 0, 500), Position = UDim2.new(0.5, -155, 0.5, -250), BackgroundColor3 = Theme.Bg, Visible = false, ZIndex = 5 }, gui)
    corner(win, 10); stroke(win, Theme.Outline, 0.2, 1)
    local titleBar = mk("Frame", { Name = "TitleBar", Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = Theme.Card, ZIndex = 6 }, win)
    corner(titleBar, 10); drag(titleBar, win)
    mk("TextLabel", { Size = UDim2.new(1, -90, 1, 0), Position = UDim2.new(0, 12, 0, 0), BackgroundTransparency = 1, Text = "YantoHub v3.9", TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 7 }, titleBar)
    local closeBtn = mk("TextButton", { Size = UDim2.new(0, 32, 0, 28), Position = UDim2.new(1, -38, 0, 7), BackgroundColor3 = Theme.Bad, Text = "X", TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 7 }, titleBar)
    corner(closeBtn, 6)
    track(closeBtn.MouseButton1Click:Connect(function() win.Visible = false end))
    track(toggle.MouseButton1Click:Connect(function() win.Visible = not win.Visible end))

    local body = mk("ScrollingFrame", { Name = "Body", Size = UDim2.new(1, -16, 1, -88), Position = UDim2.new(0, 8, 0, 48), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, CanvasSize = UDim2.new(0, 0, 0, 1000), ZIndex = 6 }, win)

    local y = 0
    local function nextY(h) local cy = y; y = y + h + 6; return cy end
    local function addToggle(label, key, onChange)
        local cy = nextY(34)
        local btn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 34), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Tile, ZIndex = 7 }, body)
        corner(btn, 6)
        mk("TextLabel", { Size = UDim2.new(1, -76, 1, 0), Position = UDim2.new(0, 10, 0, 0), BackgroundTransparency = 1, Text = label, TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 8 }, btn)
        local stateLbl = mk("TextLabel", { Size = UDim2.new(0, 56, 0, 22), Position = UDim2.new(1, -64, 0.5, -11), BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad, Text = Settings[key] and "ON" or "OFF", TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 8 }, btn)
        corner(stateLbl, 5)
        track(btn.MouseButton1Click:Connect(function()
            Settings[key] = not Settings[key]
            stateLbl.Text = Settings[key] and "ON" or "OFF"
            stateLbl.BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad
            if onChange then pcall(onChange) end
        end))
    end
    local function addButton(label, color, onClick)
        local cy = nextY(32)
        local btn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 32), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = color or Theme.Accent2, Text = label, TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 7 }, body)
        corner(btn, 6)
        track(btn.MouseButton1Click:Connect(function() task.spawn(onClick) end))
    end

    -- rarity selector
    do
        local cy = nextY(42)
        local frame = mk("Frame", { Size = UDim2.new(1, 0, 0, 42), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Tile, ZIndex = 7 }, body)
        corner(frame, 6)
        mk("TextLabel", { Size = UDim2.new(0, 95, 1, 0), Position = UDim2.new(0, 8, 0, 0), BackgroundTransparency = 1, Text = "Min Rarity", TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 8 }, frame)
        local left = mk("TextButton", { Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(0, 100, 0.5, -13), BackgroundColor3 = Theme.Input, Text = "<", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
        corner(left, 5)
        local valLbl = mk("TextLabel", { Size = UDim2.new(1, -206, 1, 0), Position = UDim2.new(0, 132, 0, 0), BackgroundTransparency = 1, Text = Settings.stealMin, TextColor3 = Theme.Accent, TextScaled = true, ZIndex = 8 }, frame)
        local right = mk("TextButton", { Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(1, -32, 0.5, -13), BackgroundColor3 = Theme.Input, Text = ">", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
        corner(right, 5)
        local function updateRarity(dir)
            local idx = getRarityScore(Settings.stealMin); if idx > #RARITY_ORDER then idx = 1 end
            idx = idx + dir; if idx < 1 then idx = #RARITY_ORDER end; if idx > #RARITY_ORDER then idx = 1 end
            Settings.stealMin = RARITY_ORDER[idx]; valLbl.Text = Settings.stealMin
        end
        track(left.MouseButton1Click:Connect(function() updateRarity(-1) end))
        track(right.MouseButton1Click:Connect(function() updateRarity(1) end))
    end

    addToggle("Auto Steal", "autoSteal", function() State.lastReason = Settings.autoSteal and "started" or "stopped" end)
    addToggle("Noclip Approach (ke pack)", "noclipApproach")
    addToggle("Noclip Escape (60 stud)", "noclipEscape")
    addToggle("Preview Pack", "previewPack", function() if not Settings.previewPack then clearPreviews() end end)
    addToggle("Preview All (berat)", "previewAll")
    addToggle("Anti-AFK", "antiAfk")
    addToggle("Unknown OK", "unknownOK")
    addToggle("Auto TP Run->Entry->Place", "autoTeleport")
    addToggle("Lock Speed", "lockSpeed", function() applySpeedForce() end)
    addToggle("Speed x2", "speedX2", function() applySpeedForce() end)
    addToggle("FPS Boost (hide others)", "fpsBoost", function() if Settings.fpsBoost then applyFPSBoostToOthers(true) else restoreFPSBoost() end end)
    addToggle("Touched Log (debug)", "touchedLog")
    addToggle("Drop-Pickup Trick (anti-AC)", "useDropPickup")
    addToggle("Portal Route (TP ke portal)", "usePortalRoute")

    addButton("STEAL SEKARANG", Theme.Accent, function()
        if State.busy then return end
        State.busy = true; State.mode = "STEAL"
        local ok, a, b = pcall(performStealFull)
        State.busy = false
        State.lastReason = ok and tostring(b or a) or ("error:" .. tostring(a))
    end)
    addButton("ANALISIS DEBUG", Theme.Warn, function() env.YantoDebug() end)
    addButton("SET HOME", Theme.Accent2, function()
        local r = getRootPart()
        if r then Settings.homePos = r.Position; State.lastReason = "home_set" end
    end)
    addButton("KE HOME (NATURAL)", Theme.Ok, function()
        local h = getHomePos()
        if h then enterBaseNatural(h); State.lastReason = "manual_home" end
    end)

    -- speed presets
    do
        local cy = nextY(36)
        local frame = mk("Frame", { Size = UDim2.new(1, 0, 0, 36), Position = UDim2.new(0, 0, 0, cy), BackgroundTransparency = 1, ZIndex = 7 }, body)
        local presets = { {"250",250}, {"500",500}, {"800",800}, {"1500",1500} }
        for i, p in ipairs(presets) do
            local b = mk("TextButton", { Size = UDim2.new(0.24, 0, 1, 0), Position = UDim2.new((i - 1) * 0.253, 0, 0, 0), BackgroundColor3 = Theme.Input, Text = "Spd " .. p[1], TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
            corner(b, 5)
            track(b.MouseButton1Click:Connect(function() Settings.walkSpeed = p[2]; applySpeedForce() end))
        end
    end

    -- debug box
    do
        local cy = nextY(136)
        local dbgBox = mk("TextBox", { Size = UDim2.new(1, 0, 0, 130), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Input, TextColor3 = Theme.Muted, TextSize = 10, ClearTextOnFocus = false, TextEditable = false, MultiLine = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "Tekan STEAL SEKARANG, cek STEP di sini.", ZIndex = 7 }, body)
        corner(dbgBox, 6)
        task.spawn(function()
            while alive do
                if dbgBox and dbgBox.Parent then
                    local r = getRootPart()
                    local posTxt = r and fmtVec(r.Position) or "-"
                    dbgBox.Text = string.format("STEP: %s\n detail: %s\n reason: %s\n carry: %s|%s\n pos: %s\n noclip:%s dyn:%d lock:%s gameSpd:%d\n touched: %s\n drop:%s portal:%s", tostring(State.lastStep), tostring(State.lastStepDetail), tostring(State.lastReason), tostring(isCarryingPack()), tostring(State.lastCarryMethod), posTxt, tostring(State.noclipActive), State.dynamicSpeedNow, tostring(Settings.lockSpeed), State.lastGameWalkSpeed or 0, tostring(State.lastTouchedSummary), tostring(Settings.useDropPickup), tostring(Settings.usePortalRoute))
                end
                task.wait(0.4)
            end
        end)
    end

    body.CanvasSize = UDim2.new(0, 0, 0, y + 150)

    local statusLbl = mk("TextLabel", { Name = "Status", Size = UDim2.new(1, -16, 0, 34), Position = UDim2.new(0, 8, 1, -38), BackgroundColor3 = Theme.Card, Text = "IDLE | -", TextColor3 = Theme.Muted, TextScaled = true, TextWrapped = true, ZIndex = 7 }, win)
    corner(statusLbl, 6)
    task.spawn(function()
        while alive do
            local mode = Settings.autoFarm and "FARM" or (Settings.autoSteal and "STEAL" or "IDLE")
            State.mode = mode
            local carry = isCarryingPack()
            statusLbl.Text = string.format("%s | %s | C:%s", mode, tostring(State.lastStep or "-"), carry and "Y" or "N")
            task.wait(0.3)
        end
    end)

    env.__YantoSAAPCleanup = function()
        if not alive then return end
        alive = false
        for i = #connections, 1, -1 do
            local connection = connections[i]
            if connection then
                pcall(function() connection:Disconnect() end)
            end
            connections[i] = nil
        end
        pcall(clearPreviews)
        pcall(restoreFPSBoost)
        if gui then
            pcall(function() gui:Destroy() end)
            gui = nil
        end
        State.busy = false
        State.standstill = false
        State.noclipActive = false
    end
end

print("[YantoHub] v3.9 loaded (Delta Compatible).")
