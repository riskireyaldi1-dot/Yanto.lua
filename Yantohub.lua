--[[ YantoHub v4.0 - Delta Compatible
- FIX oscillation/rubberband: cap script speed, jangan pakai speed native raksasa (327.9M)
- FIX anti-oscillation detector
- FIX sticky target (tidak bolak-balik pack)
- FIX rarity filter: mode MIN/EXACT/MAX + Immortal + pickBest deterministik
- FIX place/finish delay benar-benar jalan + finish pad fallback
- FIX findPlacePrompt luas + PLACE_WORDS finish/complete/submit/sell/hatch
- FIX prompt wait tidak CFrame berulang
- Semua fix v3.9 tetap ada (drop-pickup, portal route, noclip Y-aware, cleanup, preview, CanvasSize, track)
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
print("[YantoHub] Loading v4.0 (Delta Compatible)...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    walkSpeed = 250, speedX2 = false, lockSpeed = false,
    maxScriptSpeed = 800, -- FIX: cap keras speed script (jangan ikut speed native jutaan)
    previewPack = true, previewAll = false,
    autoSteal = false, stealMin = "Mythical", unknownOK = false,
    rarityMode = "exact", -- "min" (selected or higher), "max" (selected or lower), "exact"
    autoTeleport = true, stealDelay = 1.0, standStillTime = 0.8,
    postPlaceWait = 3.0,
    finishDelay = 3.0,
    placePromptTimeout = 6.0,
    placeFinishTimeout = 5.0,
    noclipApproach = true, noclipEscape = true, noclipSpeed = 600,
    runTargetStuds = 60, approachTpDist = 100, entryTpDist = 100,
    maxDistance = 15000, homePos = nil,
    autoFarm = false, antiAfk = true, fpsBoost = false, touchedLog = false,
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
    lastGameWalkSpeed = 0, nativeSpeedRaw = 0,
    postTpCooldown = 0, lastDebugText = "",
    touchedParts = {}, lastTouchedSummary = "-", noclipActive = false,
    activeTargetPath = nil, activeTargetUntil = 0,
    lastMoveDir = nil, dirFlipCount = 0, lastFlipT = 0, oscillationUntil = 0,
    lastFinishDelayApplied = 0,
}

local RARITY_ORDER = {"Primordial","Eternal","Omniversal","Immortal","Divine","Cosmic","Mythical","Legendary","Epic","Rare","Uncommon","Common","Exclusive"}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do RARITY_INDEX[string.lower(name)] = i end

local RARITY_KEYS = {"rarity","tier","grade","quality"}
local UNIT_KEYS = {"unit","character","char","packunit","unitname","hatcherypackname"}
local INCOME_KEYS = {"income","money","cash","persecond","persec","cashsec","earn"}
local OWNER_KEYS = {"owner","ownerid","userid","player","playername","plotowner","hatcheryowner"}
local CARRY_KEYS = {"carry","haspack","holding","stealing","carried","iscarrying"}
local SKIP_NAMES = {"rock","crater","area"}
local PLACE_WORDS = {"place","drop","deliver","store","put","taruh","letak","simpan","pasang","kembalikan","finish","complete","selesai","submit","turn in","setor","sell","jual","hatch","masukkan","masuk"}
local BAD_PROMPT = {"robux","upgrade","skip","open","like","gift","claim","buy","purchase","shop","reward"}
local STEAL_WORDS = {"steal","curi","ambil","pick","take","grab","angkut","bawa","klaim","loot","swipe","snatch"}
local DROP_WORDS = {"drop","jatuh","taruh","let go","lepaskan","release","throw"}
local PICKUP_WORDS = {"pickup","pick up","ambil","grab","collect","raise","angkat"}
local PORTAL_WORDS = {"portal","teleport","gate","finish","exit","return","lobby","base","home"}
local FINISH_PAD_WORDS = {"finish","place","deliver","submit","sell","hatch","store","simpan","taruh","complete","selesai","zone","pad"}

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
-- CHARACTER & SAFE SPEED (FIX BESAR)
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

local function clampScriptSpeed(v)
    local maxS = Settings.maxScriptSpeed or 800
    if maxS < 250 then maxS = 250 end
    return math.clamp(tonumber(v) or 250, 250, maxS)
end

local function getRunSpeed()
    local base = Settings.walkSpeed or 250
    -- FIX: jangan pakai lastGameWalkSpeed kalau raksasa
    if State.lastGameWalkSpeed and State.lastGameWalkSpeed > 0 and State.lastGameWalkSpeed <= (Settings.maxScriptSpeed or 800) then
        base = math.max(base, State.lastGameWalkSpeed)
    end
    if Settings.speedX2 then base = base * 2 end
    return clampScriptSpeed(base)
end

local function applySpeedForce()
    local hum = getHumanoid(); if not hum then return end
    if State.standstill then
        if hum.WalkSpeed ~= 0 then pcall(function() hum.WalkSpeed = 0 end) end
        return
    end
    if tick() < State.oscillationUntil then
        -- anti-oscillation: paksa speed rendah aman
        local safe = math.min(16, Settings.walkSpeed or 16)
        if math.abs(hum.WalkSpeed - safe) > 1 then pcall(function() hum.WalkSpeed = safe end) end
        return
    end
    if State.dynamicSpeedNow > 0 then
        local target = clampScriptSpeed(State.dynamicSpeedNow)
        if math.abs(hum.WalkSpeed - target) > 0.5 then
            pcall(function() hum.WalkSpeed = target end)
        end
        return
    end
    if not Settings.lockSpeed then
        -- FIX: hanya rekam speed game kalau wajar; jangan restore nilai raksasa
        local cur = hum.WalkSpeed
        if cur > 0 and cur <= (Settings.maxScriptSpeed or 800) then
            State.lastGameWalkSpeed = cur
        else
            State.nativeSpeedRaw = cur
        end
        return
    end
    local target = getRunSpeed()
    if math.abs(hum.WalkSpeed - target) > 0.5 then pcall(function() hum.WalkSpeed = target end) end
end

-- anti-oscillation detector global
local function trackMovementOscillation(root)
    if not root then return end
    local now = tick()
    if now < State.oscillationUntil then return end
    local vel = root.AssemblyLinearVelocity
    local flat = Vector3.new(vel.X, 0, vel.Z)
    if flat.Magnitude < 5 then return end
    local dir = flat.Unit
    if State.lastMoveDir then
        local dot = State.lastMoveDir:Dot(dir)
        if dot < -0.3 then
            if now - State.lastFlipT < 0.8 then
                State.dirFlipCount = State.dirFlipCount + 1
            else
                State.dirFlipCount = 1
            end
            State.lastFlipT = now
            if State.dirFlipCount >= 5 then
                State.oscillationUntil = now + 2.0
                State.dirFlipCount = 0
                State.dynamicSpeedNow = 0
                State.standstill = false
                pcall(function()
                    local h = getHumanoid()
                    if h then h.WalkSpeed = 16; h:Move(Vector3.zero, false) end
                end)
                step("OSCILLATION_STOP", "flips detected, speed reset")
            end
        else
            if now - State.lastFlipT > 1.0 then State.dirFlipCount = 0 end
        end
    end
    State.lastMoveDir = dir
end

track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
    local r = getRootPart()
    if r and not State.standstill then trackMovementOscillation(r) end
end))

-- ============================================================
-- NOCLIP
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
    -- drop/pickup/place/finish bukan steal
    for _, w in ipairs(DROP_WORDS) do
        if string.find(combined, w, 1, true) then return false end
    end
    for _, w in ipairs(PICKUP_WORDS) do
        if string.find(combined, w, 1, true) then return false end
    end
    if hasAny(combined, PLACE_WORDS) then return false end
    for _, w in ipairs(STEAL_WORDS) do
        if string.find(combined, w, 1, true) then return true end
    end
    local cur = p.Parent
    for _ = 1, 6 do
        cur = cur and cur.Parent
        if not cur then break end
        if cur.Name == "SpawnedPacks" then return true end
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
    local fallbackPrompt = nil
    local function scanRoot(root)
        if not root then return nil end
        for _, d in ipairs(root:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Enabled and not isBadPrompt(d) and not isStealPrompt(d) then
                local t = string.lower(d.Name) .. " " .. string.lower(tostring(d.ActionText or "")) .. " " .. string.lower(tostring(d.ObjectText or ""))
                if hasAny(t, PLACE_WORDS) then return d end
                if not fallbackPrompt then fallbackPrompt = d end
            end
        end
        return nil
    end
    if own then
        local r = scanRoot(own)
        if r then return r end
    end
    if Settings.homePos then
        local ok, parts = pcall(function() return workspace:GetPartBoundsInRadius(Settings.homePos, 120) end)
        if ok and parts then
            for _, p in ipairs(parts) do
                if p:IsA("BasePart") then
                    for _, d in ipairs(p:GetDescendants()) do
                        if d:IsA("ProximityPrompt") and d.Enabled and not isBadPrompt(d) and not isStealPrompt(d) then
                            local t = promptText(d)
                            if hasAny(t, PLACE_WORDS) then return d end
                        end
                    end
                end
            end
        end
    end
    return fallbackPrompt
end

local function waitForPlacePrompt(timeout)
    local t0 = tick()
    local p = findPlacePrompt()
    while alive and not p and (tick() - t0) < (timeout or Settings.placePromptTimeout or 6.0) do
        task.wait(0.25)
        p = findPlacePrompt()
    end
    return p
end

local function findFinishPad()
    local base = getHomePos() or (getRootPart() and getRootPart().Position)
    if not base then return nil end
    local best, bestD = nil, 150
    local own = getOwnPlot()
    local function consider(p)
        if not p or not p:IsA("BasePart") then return end
        local n = string.lower(p.Name)
        if hasAny(n, FINISH_PAD_WORDS) then
            local d = (p.Position - base).Magnitude
            if d < bestD then best, bestD = p, d end
        end
    end
    if own then
        for _, d in ipairs(own:GetDescendants()) do consider(d) end
    end
    local ok, parts = pcall(function() return workspace:GetPartBoundsInRadius(base, 150) end)
    if ok and parts then
        for _, p in ipairs(parts) do consider(p) end
    end
    return best, bestD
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
local function isPackInPlaced(pack)
    if not pack or not pack.Parent then return false end
    local cur = pack
    for _ = 1, 6 do
        cur = cur.Parent; if not cur then break end
        if cur.Name == "PlacedPacks" then return true end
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

local function rarityPasses(info, minScore)
    local score = getRarityScore(info.rarity)
    if info.rarity then
        local mode = Settings.rarityMode or "exact"
        if mode == "min" then
            return score <= minScore, score
        elseif mode == "max" then
            return score >= minScore, score
        else -- exact
            return score == minScore, score
        end
    else
        if not Settings.unknownOK then return false, 999 end
        return true, 999
    end
end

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
                local passes, score = rarityPasses(info, minScore)
                if not passes then
                    if info.rarity then stats.rar = stats.rar + 1 else stats.norar = stats.norar + 1 end
                    skip = true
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
    local best = nil
    local reason = "none"
    for _, c in ipairs(list) do
        -- prioritas prompt enabled; kalau disabled hanya kalau top tier dan tidak ada enabled
        if best == nil then
            best = c
            reason = c.promptEnabled and "en_true" or "en_false"
        else
            local cEn = c.promptEnabled and 1 or 0
            local bEn = best.promptEnabled and 1 or 0
            local better = false
            if cEn > bEn then better = true
            elseif cEn == bEn then
                if c.score < best.score then better = true
                elseif c.score == best.score and c.dist < best.dist then better = true
                elseif c.score == best.score and c.dist == best.dist then
                    local cn = c.obj:GetFullName(); local bn = best.obj:GetFullName()
                    if cn < bn then better = true end
                end
            end
            if better then best = c; reason = cEn == 1 and "en_true" or "en_false" end
        end
    end
    -- Sticky target: kalau target aktif masih ada di list, pakai itu
    if State.activeTargetPath and tick() < State.activeTargetUntil then
        for _, c in ipairs(list) do
            if c.obj:GetFullName() == State.activeTargetPath then
                return c, "sticky"
            end
        end
    end
    return best, reason
end

local function step(name, detail) State.lastStep = name; State.lastStepDetail = tostring(detail or "") end

-- ============================================================
-- RUN NOCLIP (FIX: cap speed, anti-oscillation, Y-aware)
-- ============================================================
local function runNoclipTo(targetPos, opts)
    opts = opts or {}
    local root = getRootPart(); local hum = getHumanoid()
    if not root or not hum then return false, "no_char", 0 end
    if hum.Health <= 0 then return false, "dead", 0 end
    local speed = clampScriptSpeed(opts.speed or math.max(getRunSpeed(), Settings.noclipSpeed or 600))
    local maxTime = opts.maxTime or 12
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
    local lastPosCheck = startPos
    local flipCount = 0
    local lastDir = nil

    pcall(function()
        root.Anchored = false
        hum.AutoRotate = true
        hum.PlatformStand = false
        hum.Sit = false
        hum.WalkSpeed = speed
    end)

    while alive and (tick() - startT) < maxTime do
        if tick() < State.oscillationUntil then
            break
        end
        local cur = root.Position
        local travelled = (cur - startPos).Magnitude
        if travelled > maxTravel then maxTravel = travelled end

        local diff = targetPos - cur
        local diffH = Vector3.new(diff.X, 0, diff.Z)
        local distH = diffH.Magnitude
        local dist3D = diff.Magnitude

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
            local dir = diffH.Unit
            if lastDir then
                if lastDir:Dot(dir) < -0.3 then
                    flipCount = flipCount + 1
                    if flipCount >= 4 then
                        State.oscillationUntil = tick() + 1.5
                        break
                    end
                else
                    flipCount = 0
                end
            end
            lastDir = dir
            pcall(function()
                hum.WalkSpeed = speed
                hum:Move(dir, false)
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
                -- jangan nudge besar; coba lompat kecil arah target max 15 studs
                local dir3 = diff.Magnitude > 0.1 and diff.Unit or Vector3.new(1, 0, 0)
                local nudge = cur + dir3 * math.min(15, math.max(5, dist3D))
                local before = root.Position
                pcall(function()
                    root.Anchored = false
                    root.CFrame = CFrame.new(nudge)
                end)
                task.wait(0.03)
                local after = root.Position
                if (after - before).Magnitude < 2 and dist3D > 10 then
                    revertCount = revertCount + 1
                    if revertCount >= 3 then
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
                            hum.WalkSpeed = clampScriptSpeed(prevWalkSpeed > 0 and prevWalkSpeed or getRunSpeed())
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
    task.wait(0.12)
    pcall(function()
        if hum then
            hum:Move(Vector3.zero, false)
            hum.WalkSpeed = clampScriptSpeed(prevWalkSpeed > 0 and prevWalkSpeed or getRunSpeed())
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
    local stepDist = math.clamp(opts.stepDist or 50, 8, 80)
    local interval = opts.interval or 0.06
    local maxTime = opts.maxTime or 8
    local stopDist = opts.stopDist or 4
    local startT = tick()
    local startPos = root.Position
    local prevDyn = State.dynamicSpeedNow
    local prevWalk = hum.WalkSpeed
    State.dynamicSpeedNow = clampScriptSpeed(opts.speed or Settings.noclipSpeed or 600)
    State.standstill = false
    setNoclip(true)
    local stuck = 0

    while alive and (tick() - startT) < maxTime do
        if tick() < State.oscillationUntil then break end
        local cur = root.Position
        local diff = targetPos - cur
        local dist = diff.Magnitude
        if dist <= stopDist then
            State.dynamicSpeedNow = prevDyn
            setNoclip(false)
            pcall(function() hum.WalkSpeed = clampScriptSpeed(prevWalk > 0 and prevWalk or getRunSpeed()) end)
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
            if stuck >= 4 then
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
-- ENTER BASE NATURAL (FIX speed aman)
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
                stepDist = 50,
                maxTime = math.clamp(distNow / 1200 + 2, 6, 18),
                stopDist = math.max(12, Settings.entryTpDist * 0.5),
            })
            step("TP_BASE_PROGRESSIVE", tostring(rP))
            if not okP then return false, "tp_base_failed:" .. tostring(rP) end
        end
    elseif distHome > 400 then
        local okN, rN, trN = runNoclipTo(homePos, {
            speed = clampScriptSpeed(math.max(getRunSpeed(), Settings.noclipSpeed or 600)),
            maxTime = math.clamp(distHome / 1000 * 1.5, 8, 30),
        })
        step("BASE_NOCLIP_RUN", tostring(rN) .. " trav=" .. math.floor(trN or 0))
    end

    setNoclip(false); task.wait(0.2)
    local speed = clampScriptSpeed(getRunSpeed())
    State.standstill = false
    pcall(function()
        root.Anchored = false
        hum.WalkSpeed = speed
        hum.AutoRotate = true
        hum.PlatformStand = false
    end)
    local startT = tick(); local lastPos = root.Position; local stuck = 0; local maxDur = 10
    step("ENTER_BASE_NATURAL", "from=" .. fmtVec(root.Position))
    while alive and (tick() - startT) < maxDur do
        if tick() < State.oscillationUntil then break end
        local cur2 = root.Position; local dist = (homePos - cur2).Magnitude
        if dist < 8 then break end
        local dir = homePos - cur2
        local dirH = Vector3.new(dir.X, 0, dir.Z)
        if dirH.Magnitude > 0.1 then pcall(function() hum.WalkSpeed = speed; hum:Move(dirH.Unit, false) end) end
        if (cur2 - lastPos).Magnitude < 0.3 then
            stuck = stuck + 1
            if stuck > 6 then pcall(function() hum.Jump = true; hum:ChangeState(Enum.HumanoidStateType.Jumping) end); stuck = 0 end
        else stuck = 0 end
        lastPos = cur2; task.wait(0.05)
    end
    pcall(function()
        hum:Move(Vector3.zero, false)
        hum.WalkSpeed = clampScriptSpeed(prevWalk > 0 and prevWalk or getRunSpeed())
    end)
    local finalDist = (homePos - root.Position).Magnitude
    step("ENTERED_BASE", "finalDist=" .. math.floor(finalDist))
    if finalDist > 150 then return false, "base_not_reached:" .. math.floor(finalDist) end
    return true, "ok"
end

-- ============================================================
-- VERIFY DELIVERED + FINISH DELAY
-- ============================================================
local function verifyPackDeliveredSafe(pack, waitTime)
    local t0 = tick()
    local timeout = waitTime or 3.0
    while alive and tick() - t0 < timeout do
        if not pack or not pack.Parent then
            if not isCarryingPack() then return true, "pack_gone" end
        elseif isOwn(pack) or isPackInPlaced(pack) then
            return true, "in_plot"
        elseif isPackStillInSpawned(pack) then
            return false, "pack_returned_to_spawn"
        elseif not isCarryingPack() then
            return true, "carry_cleared"
        end
        task.wait(0.2)
    end
    if isCarryingPack() then return false, "still_carrying" end
    return true, "assumed_delivered"
end

local function waitFinishDelay(pack)
    local delay = Settings.finishDelay or 3.0
    step("FINISH_DELAY", tostring(delay) .. "s")
    State.standstill = true
    local t0 = tick()
    while alive and tick() - t0 < delay do
        local h = getHumanoid()
        if h then pcall(function() h:Move(Vector3.zero, false); h.WalkSpeed = 0 end) end
        task.wait(0.15)
    end
    State.standstill = false
    State.lastFinishDelayApplied = tick()
    pcall(function()
        local h = getHumanoid()
        if h and h.WalkSpeed == 0 then h.WalkSpeed = clampScriptSpeed(getRunSpeed()) end
    end)
end

-- ============================================================
-- DROP-PICKUP TRICK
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

    local prevDynamic = State.dynamicSpeedNow
    State.dynamicSpeedNow = clampScriptSpeed(Settings.slowWalkSpeed or 80)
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
                        hum.WalkSpeed = clampScriptSpeed(Settings.slowWalkSpeed or 80)
                        hum:Move(diffH.Unit, false)
                    end
                end)
            end
        end

        if isCarryingPack() then
            pickedUp = true; pickupMethod = "auto"
            break
        end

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
-- PLACE CURRENT CARRY (FIX finish delay)
-- ============================================================
local function ensureNearPrompt(prompt, targetY)
    local root = getRootPart()
    if not root or not prompt then return end
    local ppos = getPromptWorldPos(prompt)
    if not ppos then return end
    local maxD = prompt.MaxActivationDistance or 10
    local dist = (root.Position - ppos).Magnitude
    if dist > (maxD - 1.5) then
        local dir = (ppos - root.Position)
        local tpTarget = ppos - dir.Unit * math.max(2, maxD - 2)
        tpTarget = Vector3.new(tpTarget.X, targetY or tpTarget.Y, tpTarget.Z)
        setNoclip(false)
        pcall(function()
            root.Anchored = false
            root.CFrame = CFrame.new(tpTarget)
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        task.wait(0.25)
    end
end

local function placeCurrentCarry(pack)
    local homePos = getHomePos()
    if not homePos then step("PLACE_NO_HOME", "home nil"); return false, "no_home" end
    step("ENTER_BASE_FOR_PLACE", "home=" .. fmtVec(homePos))
    local okB, rB = enterBaseNatural(homePos)
    step("ENTER_BASE", tostring(rB))
    if not okB then
        local okP, rP = progressiveTeleport(homePos, { stepDist = 50, maxTime = 10, stopDist = 8 })
        step("BASE_TP_FALLBACK", tostring(rP))
        if not okP then return false, "base_fail:" .. tostring(rB) .. "_tp:" .. tostring(rP) end
    end

    local placePrompt = waitForPlacePrompt(Settings.placePromptTimeout or 6.0)
    if placePrompt then
        step("PLACE_TRIGGER", placePrompt.Name)
        State.standstill = true
        ensureNearPrompt(placePrompt, homePos.Y + 3)
        local fired, method = triggerPrompt(placePrompt, getRootPart())
        step("PLACE_FIRED", tostring(fired) .. "|" .. tostring(method))

        local placeT0 = tick()
        local timeout = Settings.placeFinishTimeout or 5.0
        while alive and tick() - placeT0 < timeout do
            local h = getHumanoid()
            if h then pcall(function() h:Move(Vector3.zero, false); h.WalkSpeed = 0 end) end
            if not isCarryingPack() then break end
            -- kalau masih carry, coba fire ulang sekali di tengah
            if tick() - placeT0 > timeout * 0.5 then
                pcall(function() triggerPrompt(placePrompt, getRootPart()) end)
            end
            task.wait(0.2)
        end
        State.standstill = false
    else
        step("PLACE_NO_PROMPT", "coba finish pad")
        local pad, padDist = findFinishPad()
        if pad then
            step("FINISH_PAD_FOUND", pad.Name .. " dist=" .. math.floor(padDist or 0))
            State.standstill = false
            progressiveTeleport(pad.Position + Vector3.new(0, 3, 0), { stepDist = 30, maxTime = 6, stopDist = 3 })
            State.standstill = true
            task.wait(Settings.placeFinishTimeout or 5.0)
            State.standstill = false
        else
            step("FINISH_PAD_NONE", "tidak ketemu finish pad / place prompt")
        end
    end

    -- FIX: finish delay benar-benar jalan di sini
    waitFinishDelay(pack)

    step("VERIFY_DELIVER", "wait 3s")
    local okD, rD = verifyPackDeliveredSafe(pack, 3.0)
    step("DELIVER_RESULT", tostring(rD))
    if not okD then return false, "pack_not_delivered:" .. tostring(rD) end
    step("COMPLETE_PLACE", "deliver=" .. tostring(rD))
    return true, "ok_place_" .. tostring(rD)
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
        step("ALREADY_CARRY", "langsung place")
        local pack = nil
        local char = getCharacter()
        if char then
            local partsSet = getCharPartSet(char)
            for _, c in ipairs(collectPacks()) do
                if isModelWeldedToChar(c.obj, char, partsSet) then pack = c.obj; break end
            end
        end
        return placeCurrentCarry(pack)
    end

    local list, stats = scanPacks(); State.lastStats = stats
    local cand, pickReason = pickBest(list)
    if not cand then
        State.activeTargetPath = nil
        step("NO_PACK", "list=" .. tostring(#list) .. " reason=" .. tostring(pickReason))
        return false, "no_pack"
    end
    -- sticky target
    local candPath = cand.obj:GetFullName()
    if State.activeTargetPath ~= candPath then
        State.activeTargetPath = candPath
        State.activeTargetUntil = tick() + 15
    end
    State.lastBestPath = candPath
    step("PICKED", string.format("%s rarity=%s score=%s dist=%d pick=%s mode=%s", tostring(cand.info.unit), tostring(cand.info.rarity), tostring(cand.score), math.floor(cand.dist), tostring(pickReason), tostring(Settings.rarityMode)))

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
                stepDist = 50,
                maxTime = math.clamp(distAfter / 1200 + 2, 6, 18),
                stopDist = math.max(6, Settings.approachTpDist * 0.5),
            })
            step("TP_APPROACH_PROGRESSIVE", tostring(rP))
            if not okP then State.standstill = false; failedUntil[pack] = tick() + 10; State.activeTargetPath = nil; return false, "tp_approach_failed:" .. tostring(rP) end
        end
    end

    if Settings.noclipApproach then
        step("APPROACH_NOCLIP_RUN", "target=" .. fmtVec(standTarget))
        local okA, rA, trA = runNoclipTo(standTarget, {
            speed = clampScriptSpeed(math.max(getRunSpeed(), Settings.noclipSpeed or 600)),
            maxTime = 12,
        })
        step("APPROACH_RESULT", tostring(rA) .. " travelled=" .. math.floor(trA or 0))
        if not okA then
            if Settings.autoTeleport and rA ~= "dead" and rA ~= "no_char" then
                step("APPROACH_TP_FALLBACK", tostring(rA))
                local okP, rP = progressiveTeleport(standTarget, { stepDist = 40, maxTime = 6, stopDist = 4 })
                step("APPROACH_TP_RESULT", tostring(rP))
                if not okP then
                    State.standstill = false
                    failedUntil[pack] = tick() + 12
                    State.activeTargetPath = nil
                    return false, "approach_fail:" .. tostring(rA) .. "_tp:" .. tostring(rP)
                end
            else
                State.standstill = false
                failedUntil[pack] = tick() + 12
                State.activeTargetPath = nil
                return false, "approach_fail:" .. tostring(rA)
            end
        end
    else
        pcall(function() root.CFrame = CFrame.new(standTarget); root.AssemblyLinearVelocity = Vector3.zero end); task.wait(0.3)
    end

    -- koreksi sekali saja kalau di luar jangkauan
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
    local lastAdjustT = 0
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
        -- FIX: jangan CFrame tiap frame; adjust max 1x per 0.8s dan pakai step kecil
        if curDist > (maxDist - 1) and tick() - lastAdjustT > 0.8 then
            local dirToP = (ppos - root.Position)
            local targetPos = ppos - dirToP.Unit * math.max(2, maxDist - 2)
            targetPos = Vector3.new(targetPos.X, standTarget.Y, targetPos.Z)
            pcall(function() root.CFrame = CFrame.new(targetPos); root.AssemblyLinearVelocity = Vector3.zero end)
            lastAdjustT = tick()
        end
        if enabledNow and (tick() - waitStart) >= Settings.standStillTime then break end
        task.wait(0.05)
    end

    if not promptNow or not promptNow.Parent then State.standstill = false; failedUntil[pack] = tick() + 8; State.activeTargetPath = nil; step("NO_PROMPT", "gone after wait"); return false, "no_prompt" end
    if not enabledNow then State.standstill = false; failedUntil[pack] = tick() + 12; State.activeTargetPath = nil; step("PROMPT_DISABLED", "still disabled"); return false, "prompt_disabled" end
    step("PROMPT_ENABLED", "ready")

    local holdTime = promptNow.HoldDuration or 1.5
    step("HOLD_PROMPT", "hold=" .. tostring(holdTime))
    local fired, method = triggerPrompt(promptNow, root)
    if not fired then State.standstill = false; failedUntil[pack] = tick() + 8; State.activeTargetPath = nil; step("FIRE_FAILED", tostring(method)); return false, "fire_failed" end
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
        State.activeTargetPath = nil
        return false, "steal_failed_" .. tostring(method)
    end

    State.standstill = false
    local homePos = getHomePos(); if not homePos then step("NO_HOME", "cannot escape without home"); return false, "no_home" end

    -- DROP-PICKUP TRICK
    if Settings.useDropPickup then
        if Settings.usePortalRoute then
            local portal, pdist = findPortalNear(homePos, Settings.portalSearchRadius)
            if portal then
                local portalPos = portal.Position
                local dirToHome = homePos - portalPos
                local dirH = Vector3.new(dirToHome.X, 0, dirToHome.Z)
                local tpTarget = portalPos
                if dirH.Magnitude > 0.1 then tpTarget = portalPos - dirH.Unit * 15 end
                step("PORTAL_TP", "portal=" .. portal.Name .. " dist=" .. math.floor(pdist))
                setNoclip(false)
                local okTpP, rTpP = progressiveTeleport(tpTarget, { stepDist = 50, maxTime = 10, stopDist = 6 })
                step("PORTAL_TP_RESULT", tostring(okTpP) .. "|" .. tostring(rTpP))
                task.wait(0.5)
            else
                step("PORTAL_NOT_FOUND", "radius=" .. Settings.portalSearchRadius)
            end
        end
        local okDP, rDP = tryDropPickup(pack)
        step("DROP_PICKUP_RESULT", tostring(okDP) .. "|" .. tostring(rDP))
        if not okDP then step("DROP_PICKUP_FALLBACK", "lanjut cara normal") end
    end

    -- ESCAPE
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
                speed = clampScriptSpeed(math.max(getRunSpeed(), Settings.noclipSpeed or 600)),
                maxTime = 8,
                minTravel = Settings.runTargetStuds * 0.6,
            })
            step("ESCAPE_RESULT", tostring(rE) .. " travelled=" .. math.floor(trE or 0))
            if not okE and (trE or 0) < Settings.runTargetStuds * 0.5 then
                step("ESCAPE_SHORT", "lanjut ke place")
            end
        end
    end

    -- PLACE + FINISH DELAY
    local okPlace, rPlace = placeCurrentCarry(pack)
    if okPlace then
        State.activeTargetPath = nil
        return true, "ok_" .. tostring(method) .. "_" .. tostring(carryMethod) .. "_" .. tostring(rPlace)
    end
    State.activeTargetPath = nil
    return false, rPlace
end

-- ============================================================
-- AUTO STEAL LOOP
-- ============================================================
local lastFailReason, sameFailCount = nil, 0
task.spawn(function()
    while alive do
        if Settings.autoSteal and not Settings.autoFarm and not State.busy then
            State.busy = true; State.mode = "STEAL"
            local ok, a, b = pcall(performStealFull)
            State.busy = false
            if ok then
                State.lastReason = tostring(b or a)
                sameFailCount = 0
                local success = (a == true)
                local delay = success and Settings.stealDelay or 1.0
                if b == "no_pack" then delay = 2.5 end
                if b == "carry_no_place_after_base" or b == "carry_no_home" or b == "no_home" then delay = 3.0 end
                if type(b) == "string" and (string.find(b, "tp_", 1, true) or string.find(b, "approach_fail", 1, true)) then delay = 2.0 end
                if type(b) == "string" and string.find(b, "pack_not_delivered", 1, true) then delay = 3.0 end
                task.wait(delay)
            else
                State.lastReason = "error:" .. tostring(a)
                task.wait(1.5)
            end
            -- backoff kalau alasan gagal sama berulang
            local reasonNow = tostring(State.lastReason)
            if reasonNow == lastFailReason then
                sameFailCount = sameFailCount + 1
            else
                lastFailReason = reasonNow
                sameFailCount = 1
            end
            if sameFailCount >= 3 then
                State.lastReason = "backoff:" .. reasonNow
                task.wait(4.0)
                sameFailCount = 0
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
    add("== YantoHub Debug v4.0 ==")
    add(string.format("PlaceId %s | mode %s | busy %s | rarity=%s mode=%s unknownOK=%s", tostring(game.PlaceId), State.mode, tostring(State.busy), Settings.stealMin, tostring(Settings.rarityMode), tostring(Settings.unknownOK)))
    local st = State.lastStats or {}
    add(string.format("Find: cand=%d ok=%d own=%d rar=%d far=%d black=%d nopos=%d noprompt=%d cool=%d dis=%d norar=%d", st.cand or 0, st.ok or 0, st.own or 0, st.rar or 0, st.far or 0, st.black or 0, st.nopos or 0, st.noprompt or 0, st.cool or 0, st.dis or 0, st.norar or 0))
    local own = getOwnPlot(); add("OwnPlot: " .. (own and own:GetFullName() or "nil"))
    add("Best: " .. tostring(State.lastBestPath) .. " | active: " .. tostring(State.activeTargetPath))
    local home = getHomePos(); add("Home: " .. (home and fmtVec(home) or "nil"))
    local placeP = findPlacePrompt()
    add("PlacePrompt: " .. (placeP and placeP:GetFullName() or "nil"))
    local pad, padD = findFinishPad()
    add("FinishPad: " .. (pad and (pad.Name .. " dist=" .. math.floor(padD or 0)) or "nil"))
    local root = getRootPart()
    add("Pos: " .. (root and fmtVec(root.Position) or "nil"))
    add(string.format("Speed: run=%d noclip=%d dyn=%d max=%d gameRaw=%s lastGame=%s lock=%s", getRunSpeed(), Settings.noclipSpeed, State.dynamicSpeedNow, Settings.maxScriptSpeed, tostring(State.nativeSpeedRaw), tostring(State.lastGameWalkSpeed), tostring(Settings.lockSpeed)))
    add(string.format("OSC: until=%.1f flips=%d", State.oscillationUntil, State.dirFlipCount))
    add(string.format("STEP: %s | detail: %s", tostring(State.lastStep), tostring(State.lastStepDetail)))
    add("lastReason: " .. tostring(State.lastReason))
    add("TouchedSummary: " .. tostring(State.lastTouchedSummary))
    add(string.format("Finish: delay=%s placeTimeout=%s placeFinishTimeout=%s lastDelayApplied=%.1f", tostring(Settings.finishDelay), tostring(Settings.placePromptTimeout), tostring(Settings.placeFinishTimeout), State.lastFinishDelayApplied))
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

    add(string.format("Settings: noclipApproach=%s noclipEscape=%s autoTP=%s dropPickup=%s portalRoute=%s runStuds=%d approachTp=%d entryTp=%d maxDist=%d slowWalk=%d", tostring(Settings.noclipApproach), tostring(Settings.noclipEscape), tostring(Settings.autoTeleport), tostring(Settings.useDropPickup), tostring(Settings.usePortalRoute), Settings.runTargetStuds, Settings.approachTpDist, Settings.entryTpDist, Settings.maxDistance, Settings.slowWalkSpeed))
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
    mk("TextLabel", { Size = UDim2.new(1, -90, 1, 0), Position = UDim2.new(0, 12, 0, 0), BackgroundTransparency = 1, Text = "YantoHub v4.0", TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 7 }, titleBar)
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

    -- rarity selector + mode
    do
        local cy = nextY(42)
        local frame = mk("Frame", { Size = UDim2.new(1, 0, 0, 42), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Tile, ZIndex = 7 }, body)
        corner(frame, 6)
        mk("TextLabel", { Size = UDim2.new(0, 95, 1, 0), Position = UDim2.new(0, 8, 0, 0), BackgroundTransparency = 1, Text = "Filter", TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 8 }, frame)
        local left = mk("TextButton", { Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(0, 100, 0.5, -13), BackgroundColor3 = Theme.Input, Text = "<", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
        corner(left, 5)
        local valLbl = mk("TextLabel", { Size = UDim2.new(1, -206, 1, 0), Position = UDim2.new(0, 132, 0, 0), BackgroundTransparency = 1, Text = Settings.stealMin, TextColor3 = Theme.Accent, TextScaled = true, ZIndex = 8 }, frame)
        local right = mk("TextButton", { Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(1, -32, 0.5, -13), BackgroundColor3 = Theme.Input, Text = ">", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
        corner(right, 5)
        local function updateRarity(dir)
            local idx = getRarityScore(Settings.stealMin); if idx > #RARITY_ORDER then idx = 1 end
            idx = idx + dir; if idx < 1 then idx = #RARITY_ORDER end; if idx > #RARITY_ORDER then idx = 1 end
            Settings.stealMin = RARITY_ORDER[idx]; valLbl.Text = Settings.stealMin .. " [" .. string.upper(Settings.rarityMode) .. "]"
        end
        track(left.MouseButton1Click:Connect(function() updateRarity(-1) end))
        track(right.MouseButton1Click:Connect(function() updateRarity(1) end))
        local modeBtn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 26), Position = UDim2.new(0, 0, 0, 44), BackgroundColor3 = Theme.Input, Text = "Rarity Mode: " .. string.upper(Settings.rarityMode) .. " (klik ganti)", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 7 }, body)
        corner(modeBtn, 5)
        y = y + 26 + 6
        track(modeBtn.MouseButton1Click:Connect(function()
            local modes = {"exact","max","min"}
            local cur = Settings.rarityMode or "exact"
            local nextMode = modes[1]
            for i, m in ipairs(modes) do if m == cur then nextMode = modes[(i % #modes) + 1]; break end end
            Settings.rarityMode = nextMode
            modeBtn.Text = "Rarity Mode: " .. string.upper(nextMode) .. " (klik ganti)"
            valLbl.Text = Settings.stealMin .. " [" .. string.upper(nextMode) .. "]"
        end))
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
            track(b.MouseButton1Click:Connect(function() Settings.walkSpeed = p[2]; Settings.maxScriptSpeed = math.max(800, p[2]); applySpeedForce() end))
        end
    end

    -- debug box
    do
        local cy = nextY(150)
        local dbgBox = mk("TextBox", { Size = UDim2.new(1, 0, 0, 145), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Input, TextColor3 = Theme.Muted, TextSize = 10, ClearTextOnFocus = false, TextEditable = false, MultiLine = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "Tekan STEAL SEKARANG, cek STEP di sini.", ZIndex = 7 }, body)
        corner(dbgBox, 6)
        task.spawn(function()
            while alive do
                if dbgBox and dbgBox.Parent then
                    local r = getRootPart()
                    local posTxt = r and fmtVec(r.Position) or "-"
                    dbgBox.Text = string.format("STEP: %s\n detail: %s\n reason: %s\n carry: %s|%s\n pos: %s\n speed: dyn=%d max=%d osc=%.1f\n rarity: %s [%s]\n finishDelay: %s last=%.1f\n touched: %s", tostring(State.lastStep), tostring(State.lastStepDetail), tostring(State.lastReason), tostring(isCarryingPack()), tostring(State.lastCarryMethod), posTxt, State.dynamicSpeedNow, Settings.maxScriptSpeed, State.oscillationUntil, tostring(Settings.stealMin), string.upper(Settings.rarityMode or "exact"), tostring(Settings.finishDelay), State.lastFinishDelayApplied, tostring(State.lastTouchedSummary))
                end
                task.wait(0.4)
            end
        end)
    end

    body.CanvasSize = UDim2.new(0, 0, 0, y + 170)

    local statusLbl = mk("TextLabel", { Name = "Status", Size = UDim2.new(1, -16, 0, 34), Position = UDim2.new(0, 8, 1, -38), BackgroundColor3 = Theme.Card, Text = "IDLE | -", TextColor3 = Theme.Muted, TextScaled = true, TextWrapped = true, ZIndex = 7 }, win)
    corner(statusLbl, 6)
    task.spawn(function()
        while alive do
            local mode = Settings.autoFarm and "FARM" or (Settings.autoSteal and "STEAL" or "IDLE")
            State.mode = mode
            local carry = isCarryingPack()
            statusLbl.Text = string.format("%s | %s | C:%s | %s[%s]", mode, tostring(State.lastStep or "-"), carry and "Y" or "N", tostring(Settings.stealMin), string.upper(Settings.rarityMode or "exact"))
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

print("[YantoHub] v4.0 loaded (Delta Compatible).")
