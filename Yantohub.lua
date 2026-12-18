--[[ YantoHub v4.8 - Delta Compatible
- FIX v4.8: enterBaseNatural & BASE_TP_FALLBACK memakai adaptive speed (planMissionSpeed) + anti-stuck/anti-bolak-balik
- FIX v4.8: pulihkan WalkSpeed asli setelah cframeMoveTo / enterBaseNatural / tryDropPickup / cleanup (anti beku)
- FIX v4.8: planMissionSpeed -> fix zoneProfile(distTargetToHome), fix GUARD_RISK palsu tanpa penjaga, clamp setelah jitter
- FIX v4.8: tryRemotePlace -> cek isi tabel respons server (anti false-positive table error) + anti double-retry + autoOpen
- FIX v4.8: tombol KE HOME (NATURAL) & STEAL SEKARANG pakai lock State.busy (anti bentrok gerak bolak-balik)
- FIX v4.8: STEAL_REMOTE_HINTS hapus "carry" umum; OPEN_REMOTE_EXCLUDE pakai substring; getPackIdFromAttrs cek ""
- FIX v4.8: scanGuards -> weak byModel, WalkToPart/WalkToPoint, clamp speed, tidak scan tiap 0.4s saat UI tertutup
- DIAG v4.8: serialize tabel lastServerReply + tampilkan daftar NPC terdekat jika Guard total=0 + speedPlan terakhir
]]

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.__YantoSAAPCleanup then pcall(env.__YantoSAAPCleanup) end

local alive = true
local connections = {}
local function track(c) table.insert(connections, c) return c end
print("[YantoHub] Loading v4.8 (Base Return + Speed Planner Fix)...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    walkSpeed = 250, speedX2 = false, lockSpeed = false,
    maxScriptSpeed = 800,
    previewPack = true, previewAll = false,
    autoSteal = false, stealMin = "Mythical", unknownOK = true,
    rarityMode = "min",
    autoTeleport = true, stealDelay = 0.8, standStillTime = 0.8,
    postPlaceWait = 2.5,
    finishDelay = 2.5,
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
    -- v4.6: stepper default lebih manusiawi (fallback kalau adaptive OFF)
    stepperSpeed = 600,
    stepperMaxStep = 60,
    stepperInterval = 0.05,
    useRemoteFarm = true,
    autoOpen = false,
    remoteFireCooldown = 0.6,
    remoteStealMaxTime = 9.0,
    remotePlaceMaxTime = 8.0,
    remoteInvokeTimeout = 3.0,
    allowInstanceArgs = false, -- v4.6: OFF = jangan kirim Instance/Player ke remote (anti kick 267)
    -- v4.7: Adaptive Speed Planner
    adaptiveSpeed = true,
    maxSafeSpeed = 320,      -- batas atas absolut studs/s
    minNaturalSpeed = 48,    -- batas bawah (jalan santai)
    cruiseSpeed = 120,       -- jelajah default
    guardAwareRadius = 250,  -- radius waspada penjaga
    guardSafetyMargin = 0.7, -- faktor aman waktu intercept
    speedHeadroom = 1.15,    -- cadangan di atas kebutuhan minimum
    escapeBaseSpeed = 140,
    escapeMultiplier = 1.25, -- kabur = 1.25x speed penjaga
    -- v4.7b: referensi jarak untuk skala speed
    distRefNear = 300,
    distRefFar = 3000,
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
    lastFinishDelayApplied = 0,
    lastRemoteFireAt = 0,
    lastServerReply = "-",
    lastSpeedPlan = "-",
    origWalkSpeed = nil,
}

local function step(name, detail)
    State.lastStep = name
    State.lastStepDetail = tostring(detail or "")
end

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

-- v4.8: hanya "carryaction" (hapus "carry" umum agar event CarryChanged/StopCarry tidak ikut ditembak)
local STEAL_REMOTE_HINTS = {"carryaction","steal","curi","claim","grab","take","snatch","loot","pickuppack","takepack","stealpack","grabpack"}
local PLACE_REMOTE_HINTS = {"place","drop","deliver","store","taruh","simpan","submit","finish","complete","putpack","placepack","deliverpack"}
local OPEN_REMOTE_HINTS = {"open","hatch","unbox","buka","reveal","openpack"}
local OPEN_REMOTE_EXCLUDE = {"opened"} -- v4.6: "Opened" itu event notifikasi, bukan perintah
local SELL_REMOTE_HINTS = {"sell","jual","convert","sellall","sellunit"}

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

-- drag v4.5: koneksi dibuat sekali, tidak menumpuk
local function drag(handle, target)
    local dragging, startIn, startPos = false, nil, nil
    track(handle.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging, startIn, startPos = true, i.Position, target.Position
        end
    end))
    track(handle.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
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
-- CHARACTER & SAFE SPEED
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
    if Settings.speedX2 then base = base * 2 end
    return clampScriptSpeed(base)
end

local function captureWalkSpeed(hum)
    if hum and State.origWalkSpeed == nil and hum.WalkSpeed and hum.WalkSpeed > 0 then
        State.origWalkSpeed = hum.WalkSpeed
    end
end

local function restoreWalkSpeed(hum)
    hum = hum or getHumanoid()
    if not hum then return end
    if State.standstill then return end
    if Settings.lockSpeed then
        local target = getRunSpeed()
        pcall(function() hum.WalkSpeed = target end)
        return
    end
    local restore = (State.origWalkSpeed and State.origWalkSpeed > 0) and State.origWalkSpeed or 16
    State.origWalkSpeed = nil
    pcall(function() hum.WalkSpeed = restore end)
end

local function applySpeedForce()
    local hum = getHumanoid(); if not hum then return end
    if State.standstill then
        captureWalkSpeed(hum)
        if hum.WalkSpeed ~= 0 then pcall(function() hum.WalkSpeed = 0 end) end
        return
    end
    if State.dynamicSpeedNow > 0 then
        local target = clampScriptSpeed(State.dynamicSpeedNow)
        if math.abs(hum.WalkSpeed - target) > 0.5 then
            pcall(function() hum.WalkSpeed = target end)
        end
        return
    end
    if Settings.lockSpeed then
        local target = getRunSpeed()
        if math.abs(hum.WalkSpeed - target) > 0.5 then pcall(function() hum.WalkSpeed = target end) end
    end
end

track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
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

local function isPackGoneOrCarried(pack)
    if isCarryingPack() then return true, "carrying" end
    if not pack or not pack.Parent then return true, "gone" end
    if isOwn(pack) or isPackInPlaced(pack) then return true, "in_plot" end
    if not isPackStillInSpawned(pack) then return true, "left_spawned" end
    return false, "still_in_spawn"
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
        local mode = Settings.rarityMode or "min"
        if mode == "min" then
            return score <= minScore, score
        elseif mode == "max" then
            return score >= minScore, score
        else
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
                    if not prompt and not Settings.useRemoteFarm then stats.noprompt = stats.noprompt + 1
                    else
                        if prompt and not isEn then stats.dis = stats.dis + 1 end
                        stats.ok = stats.ok + 1
                        out[#out + 1] = { obj=obj, prompt=prompt, promptEnabled=isEn or false, info=info, score=score, dist=(pos-root.Position).Magnitude, origin=e.origin }
                    end
                end
            end
        end
    end
    return out, stats
end

local function pickBest(list)
    local best, reason = nil, "none"
    for _, c in ipairs(list) do
        if best == nil then
            best = c; reason = c.promptEnabled and "en_true" or "en_false"
        else
            local cEn = c.promptEnabled and 1 or 0
            local bEn = best.promptEnabled and 1 or 0
            local better = false
            if cEn > bEn then better = true
            elseif cEn == bEn then
                if c.score < best.score then better = true
                elseif c.score == best.score and c.dist < best.dist then better = true
                elseif c.score == best.score and c.dist == best.dist then
                    if c.obj:GetFullName() < best.obj:GetFullName() then better = true end
                end
            end
            if better then best = c; reason = cEn == 1 and "en_true" or "en_false" end
        end
    end
    if State.activeTargetPath and tick() < State.activeTargetUntil then
        for _, c in ipairs(list) do
            if c.obj:GetFullName() == State.activeTargetPath then
                return c, "sticky"
            end
        end
    end
    return best, reason
end

-- ============================================================
-- SIMPLE FARM REMOTE SCANNER & FIRER (v4.6 ANTI-KICK)
-- ============================================================
local remoteCache = {
    steal = {}, place = {}, open = {}, sell = {},
    scannedAt = 0,
    lastGoodSteal = nil,
    lastGoodPlace = nil,
    lastGoodStealArgIndex = nil,
    lastGoodPlaceArgIndex = nil,
}

local function classifyRemoteName(name)
    local l = string.lower(name)
    for _, w in ipairs(STEAL_REMOTE_HINTS) do
        if string.find(l, w, 1, true) then return "steal" end
    end
    for _, w in ipairs(PLACE_REMOTE_HINTS) do
        if string.find(l, w, 1, true) then return "place" end
    end
    for _, w in ipairs(OPEN_REMOTE_HINTS) do
        if string.find(l, w, 1, true) then
            local excluded = false
            for _, ex in ipairs(OPEN_REMOTE_EXCLUDE) do
                if string.find(l, ex, 1, true) then excluded = true; break end
            end
            if not excluded then return "open" end
        end
    end
    for _, w in ipairs(SELL_REMOTE_HINTS) do
        if string.find(l, w, 1, true) then return "sell" end
    end
    return nil
end

local function isPackFolder(remote)
    local full = string.lower(remote:GetFullName())
    return string.find(full, "remotes.packs", 1, true) ~= nil
end

local function scanRemotes(force)
    if not force and tick() - remoteCache.scannedAt < 30 then return remoteCache end
    remoteCache.steal = {}
    remoteCache.place = {}
    remoteCache.open = {}
    remoteCache.sell = {}
    remoteCache.scannedAt = tick()
    local seen = {}
    local roots = { ReplicatedStorage, workspace }
    for _, root in ipairs(roots) do
        local ok, desc = pcall(function() return root:GetDescendants() end)
        if ok and desc then
            for _, d in ipairs(desc) do
                if not seen[d] and (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) then
                    seen[d] = true
                    if isPackFolder(d) then
                        local kind = classifyRemoteName(d.Name)
                        if kind and remoteCache[kind] then
                            table.insert(remoteCache[kind], d)
                        end
                    end
                end
            end
        end
    end
    return remoteCache
end

-- deteksi PackId: prioritas exact + UUID (v4.5)
local UUID_PATTERN = "^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$"
local BAD_ID_WORDS = {"grid", "position", "size", "width", "height", "color", "team", "video", "avoid"}

local function isUuid(v)
    return type(v) == "string" and v:match(UUID_PATTERN) ~= nil
end

local function getPackIdFromAttrs(pack)
    if not pack then return nil end
    for k, v in pairs(pack:GetAttributes()) do
        local l = string.lower(k)
        if (l == "packid" or l == "id" or l == "uuid" or l == "packuuid" or l == "packuid")
           and ((type(v) == "string" and v ~= "") or type(v) == "number") then
            return v
        end
    end
    for k, v in pairs(pack:GetAttributes()) do
        if isUuid(v) then return v end
    end
    for k, v in pairs(pack:GetAttributes()) do
        local l = string.lower(k)
        local bad = false
        for _, w in ipairs(BAD_ID_WORDS) do
            if string.find(l, w, 1, true) then bad = true; break end
        end
        if not bad and string.find(l, "id", 1, true)
           and (type(v) == "number" or (type(v) == "string" and v ~= "")) then
            return v
        end
    end
    for _, c in ipairs(pack:GetChildren()) do
        if c:IsA("ValueBase") then
            local l = string.lower(c.Name)
            if l == "packid" or l == "id" or string.find(l, "id", 1, true) then
                local ok, v = pcall(function() return c.Value end)
                if ok and (isUuid(v) or type(v) == "number") then return v end
            end
        end
    end
    return nil
end

-- pola argumen spy-based + legacy AMAN (v4.6: tanpa Instance/Player)
local function buildArgPatterns(pack)
    local patterns = {}
    local function add(args)
        local clean = {}
        for _, a in ipairs(args) do if a ~= nil then table.insert(clean, a) end end
        if #clean > 0 then table.insert(patterns, clean) end
    end

    local pid = getPackIdFromAttrs(pack)

    if pack and pid then
        local homePos = getHomePos()
        local root = getRootPart()
        local packPos = getPos(pack)
        local placePos = homePos or (root and root.Position) or packPos

        if placePos then
            add({ { Position = placePos, PackId = pid } })
            add({ { Position = placePos, PackID = pid } })
            add({ { position = placePos, packId = pid } })
            add({ pid, placePos })
            add({ placePos, pid })
        end
        if packPos and placePos and (packPos - placePos).Magnitude > 5 then
            add({ { Position = packPos, PackId = pid } })
        end
        if root then
            add({ { Position = root.Position, PackId = pid } })
        end
    end

    -- legacy AMAN: hanya string/number (anti kick 267)
    if pack then
        add({ pack.Name })
        if pid then add({ pid }) end
        add({ pack:GetFullName() })
        if Settings.allowInstanceArgs then
            add({ pack })
            add({ pack, pid })
            add({ pack, LocalPlayer })
            add({ LocalPlayer })
        end
    end
    return patterns
end

-- fireRemote dengan timeout + baca respons (v4.5)
local function fireRemote(remote, args, timeout)
    if not remote or not remote.Parent then return false, "remote_gone" end

    if remote:IsA("RemoteEvent") then
        local ok, err = pcall(function() remote:FireServer(unpack(args)) end)
        return ok, err
    end

    local done, okCall, result = false, false, nil
    local thread = task.spawn(function()
        local s, r = pcall(function() return remote:InvokeServer(unpack(args)) end)
        okCall, result, done = s, r, true
    end)

    local t0 = tick()
    local lim = timeout or Settings.remoteInvokeTimeout or 3.0
    while alive and not done and (tick() - t0) < lim do
        task.wait(0.05)
    end

    if not done then
        pcall(function() task.cancel(thread) end)
        return false, "invoke_timeout"
    end
    return okCall, result
end

-- v4.8: format respons server (termasuk isi table) agar debug tidak cuma "table: 0x..."
local function fmtReply(v, depth)
    depth = depth or 0
    local t = type(v)
    if t == "table" then
        if depth >= 2 then return "{...}" end
        local parts, count = {}, 0
        for k, val in pairs(v) do
            count = count + 1
            if count > 8 then parts[#parts + 1] = "..."; break end
            parts[#parts + 1] = tostring(k) .. "=" .. fmtReply(val, depth + 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    local s = tostring(v)
    if #s > 160 then s = s:sub(1, 160) .. "..." end
    return s
end

-- v4.8: hanya anggap sukses instan jika respons benar-benar menandakan sukses
local FAIL_REPLY_WORDS = {"error", "fail", "invalid", "denied", "cannot", "too far", "cooldown", "not found", "missing", "already", "full", "not carrying", "not enough"}
local function isServerReplySuccess(reply)
    if reply == nil or reply == false or reply == "invoke_timeout" then return false end
    if reply == true then return true end
    local t = type(reply)
    if t == "table" then
        for _, k in ipairs({"ok", "Ok", "success", "Success", "placed", "Placed"}) do
            if reply[k] == false then return false end
            if reply[k] == true then return true end
        end
        for _, k in ipairs({"err", "Err", "error", "Error", "reason", "Reason"}) do
            if reply[k] ~= nil and reply[k] ~= false and reply[k] ~= "" then return false end
        end
        -- tabel tanpa penanda sukses eksplisit -> jangan langsung dianggap sukses, biar verify yang pastikan
        return false
    end
    if t == "string" then
        local l = string.lower(reply)
        if l == "" then return false end
        for _, w in ipairs(FAIL_REPLY_WORDS) do
            if string.find(l, w, 1, true) then return false end
        end
        if l == "ok" or l == "success" or l == "placed" or l == "done" then return true end
        return false
    end
    return false
end

local function waitRemoteCooldown()
    local cd = Settings.remoteFireCooldown or 0.6
    local t0 = tick()
    while alive and (tick() - State.lastRemoteFireAt) < cd do
        if tick() - t0 > 1.0 then break end
        task.wait(0.02)
    end
    State.lastRemoteFireAt = tick()
end

local function tryRemoteSteal(pack)
    local remotes = scanRemotes()
    if not remotes.steal or #remotes.steal == 0 then
        return false, "no_pack_steal_remote"
    end
    local patterns = buildArgPatterns(pack)
    local maxTime = Settings.remoteStealMaxTime or 9.0
    local startT = tick()
    local tried = 0

    local remoteOrder = {}
    if remoteCache.lastGoodSteal and remoteCache.lastGoodSteal.Parent then
        table.insert(remoteOrder, remoteCache.lastGoodSteal)
    end
    for _, r in ipairs(remotes.steal) do
        if r ~= remoteCache.lastGoodSteal then table.insert(remoteOrder, r) end
    end

    for rIdx, remote in ipairs(remoteOrder) do
        if not alive or tick() - startT > maxTime then break end
        if remote and remote.Parent then
            for idx, args in ipairs(patterns) do
                if not alive or tick() - startT > maxTime then break end
                waitRemoteCooldown()
                local okFire, srvReply = fireRemote(remote, args, Settings.remoteInvokeTimeout)
                tried = tried + 1
                if srvReply ~= nil then
                    State.lastServerReply = fmtReply(srvReply)
                end
                local verifyStart = tick()
                while alive and tick() - verifyStart < 0.35 do
                    local done, why = isPackGoneOrCarried(pack)
                    if done then
                        remoteCache.lastGoodSteal = remote
                        remoteCache.lastGoodStealArgIndex = idx
                        return true, remote.Name .. "#" .. idx .. "(" .. tostring(why) .. ")"
                    end
                    task.wait(0.05)
                end
            end
        end
    end
    return false, "remote_steal_no_effect tried=" .. tried
end

local function verifyRemotePlaceDone(pack, wasCarrying)
    if wasCarrying and not isCarryingPack() then return true, "carry_cleared" end
    if not pack or not pack.Parent then return true, "pack_gone" end
    if isOwn(pack) or isPackInPlaced(pack) then return true, "in_plot" end
    return false, "still_carry"
end

local function tryRemotePlace(pack)
    local remotes = scanRemotes()
    if not remotes.place or #remotes.place == 0 then
        return false, "no_pack_place_remote"
    end
    local wasCarrying = isCarryingPack()
    local patterns = pack and buildArgPatterns(pack) or { {} }
    local maxTime = Settings.remotePlaceMaxTime or 8.0
    local startT = tick()
    local tried = 0
    local lastReply = nil

    local remoteOrder = {}
    if remoteCache.lastGoodPlace and remoteCache.lastGoodPlace.Parent then
        table.insert(remoteOrder, remoteCache.lastGoodPlace)
    end
    for _, r in ipairs(remotes.place) do
        if r ~= remoteCache.lastGoodPlace then table.insert(remoteOrder, r) end
    end

    for rIdx, remote in ipairs(remoteOrder) do
        if not alive or tick() - startT > maxTime then break end
        if remote and remote.Parent then
            for idx, args in ipairs(patterns) do
                if not alive or tick() - startT > maxTime then break end
                waitRemoteCooldown()
                local okFire, srvReply = fireRemote(remote, args, Settings.remoteInvokeTimeout)
                tried = tried + 1

                if srvReply ~= nil then
                    lastReply = srvReply
                    State.lastServerReply = fmtReply(srvReply)
                end

                if okFire and isServerReplySuccess(srvReply) then
                    remoteCache.lastGoodPlace = remote
                    remoteCache.lastGoodPlaceArgIndex = idx
                    return true, remote.Name .. "#" .. idx .. "(server_reply=" .. fmtReply(srvReply) .. ")"
                end

                local verifyStart = tick()
                while alive and tick() - verifyStart < 0.45 do
                    local done, why = verifyRemotePlaceDone(pack, wasCarrying)
                    if done then
                        remoteCache.lastGoodPlace = remote
                        remoteCache.lastGoodPlaceArgIndex = idx
                        return true, remote.Name .. "#" .. idx .. "(" .. tostring(why) .. ")"
                    end
                    task.wait(0.05)
                end
            end
        end
    end
    local replyTxt = lastReply ~= nil and (" last_reply=" .. fmtReply(lastReply)) or ""
    return false, "remote_place_no_effect tried=" .. tried .. replyTxt
end

-- v4.6: hanya RemoteFunction (OpenOwned). Open/Opened = broadcast, jangan di-fire.
local function tryRemoteOpen()
    local remotes = scanRemotes()
    if not remotes.open or #remotes.open == 0 then return false, "no_pack_open_remote" end
    local okAny = false
    for _, remote in ipairs(remotes.open) do
        if remote:IsA("RemoteFunction") then
            waitRemoteCooldown()
            local ok = fireRemote(remote, {}, Settings.remoteInvokeTimeout)
            if ok then okAny = true end
        end
    end
    return okAny, okAny and "opened" or "open_failed"
end

-- ============================================================
-- GUARD SCANNER + ADAPTIVE SPEED PLANNER (v4.7 / v4.7b)
-- Speed dihitung dari jarak misi + ancaman penjaga + profil
-- rarity & zona. Misi DIBATALKAN kalau butuh speed > batas aman.
-- ============================================================
local GUARD_WORDS = {"guard","penjaga","police","polisi","security","cop","patrol","watch","npc"}

local GuardState = {
    entries = {}, byModel = setmetatable({}, { __mode = "k" }), lastScan = 0, nearest = nil, otherHumanoids = {},
}

local function scanGuards(force)
    local now = tick()
    if not force and now - GuardState.lastScan < 0.4 then return GuardState end
    GuardState.lastScan = now
    local root = getRootPart()
    if not root then return GuardState end

    local found = {}
    local others = {}
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("Humanoid") and d.Health > 0 and d.Parent then
            local model = d.Parent
            if not Players:GetPlayerFromCharacter(model) then
                local nm = string.lower(model.Name)
                local hit = false
                for _, w in ipairs(GUARD_WORDS) do
                    if string.find(nm, w, 1, true) then hit = true; break end
                end
                if not hit then
                    -- v4.8: properti standar Humanoid adalah WalkToPart / WalkToPoint (bukan MoveTarget)
                    local okWP, wp = pcall(function() return d.WalkToPart end)
                    if okWP and wp and (wp.Position - root.Position).Magnitude < 80 then
                        hit = true
                    else
                        local okPT, pt = pcall(function() return d.WalkToPoint end)
                        if okPT and pt and pt.Magnitude > 0.1 and (pt - root.Position).Magnitude < 80 then
                            hit = true
                        end
                    end
                end
                local hr = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChildWhichIsA("BasePart", true)
                if hr then
                    local dist = (hr.Position - root.Position).Magnitude
                    if hit then
                        if dist < 400 then
                            local prev = GuardState.byModel[model]
                            local speed = 0
                            if prev and prev.t and (now - prev.t) > 0.05 then
                                speed = math.clamp((hr.Position - prev.pos).Magnitude / (now - prev.t), 0, 200)
                            end
                            local chasing = (prev and prev.dist and dist < prev.dist - 0.5) or false
                            GuardState.byModel[model] = { pos = hr.Position, t = now, dist = dist }
                            found[#found + 1] = { model = model, dist = dist, speed = speed, chasing = chasing }
                        else
                            GuardState.byModel[model] = nil
                        end
                    elseif dist < 400 and #others < 6 then
                        others[#others + 1] = string.format("%s@%.0f", model.Name, dist)
                    end
                end
            end
        end
    end

    local best = nil
    for _, g in ipairs(found) do
        if not best or g.dist < best.dist then best = g end
    end
    GuardState.nearest = best
    GuardState.entries = found
    GuardState.otherHumanoids = others
    return GuardState
end

-- Profil per rarity: capMul = porsi batas aman, urgency = pengali waktu,
-- floor = speed minimum (barang mahal tidak boleh dibawa santai)
local RARITY_SPEED_PROFILE = {
    primordial = {capMul=1.00, urgency=0.75, floor=0.85},
    eternal    = {capMul=0.97, urgency=0.78, floor=0.80},
    omniversal = {capMul=0.94, urgency=0.80, floor=0.75},
    immortal   = {capMul=0.90, urgency=0.85, floor=0.70},
    divine     = {capMul=0.86, urgency=0.90, floor=0.60},
    cosmic     = {capMul=0.82, urgency=0.95, floor=0.50},
    mythical   = {capMul=0.78, urgency=1.00, floor=0.40},
    legendary  = {capMul=0.72, urgency=1.05, floor=0.30},
    epic       = {capMul=0.66, urgency=1.10, floor=0.20},
    rare       = {capMul=0.60, urgency=1.15, floor=0.10},
    uncommon   = {capMul=0.55, urgency=1.20, floor=0.00},
    common     = {capMul=0.50, urgency=1.25, floor=0.00},
    exclusive  = {capMul=0.85, urgency=0.90, floor=0.50},
    default    = {capMul=0.70, urgency=1.00, floor=0.15},
}

-- Profil per zona: dekat base = santai, jauh = boleh lebih cepat
local function zoneProfile(distFromHome)
    if distFromHome < 250 then  return { capMul = 0.55 } end
    if distFromHome < 1200 then return { capMul = 0.80 } end
    return { capMul = 1.00 }
end

local function planMissionSpeed(targetPos, rarity, isReturnLeg)
    if not Settings.adaptiveSpeed then
        local res = { ok=true, speed=Settings.stepperSpeed, maxStep=Settings.stepperMaxStep,
                      cap=Settings.stepperSpeed, need=0, guardDist=math.huge, guardSpeed=0,
                      distFactor=1, cruise=Settings.stepperSpeed, guardThreat=false }
        State.lastSpeedPlan = string.format("off spd=%.0f", res.speed)
        return res
    end
    local root = getRootPart()
    if not root or not targetPos then return nil end

    local home = getHomePos() or root.Position
    local distToTarget = (targetPos - root.Position).Magnitude
    local distTargetToHome = (targetPos - home).Magnitude
    -- v4.8: untuk pulang ke base, hitung jarak 1 arah (distToTarget); untuk berangkat, pergi+pulang
    local missionDist = isReturnLeg and distToTarget or (distToTarget + distTargetToHome)

    local g = scanGuards()
    local guard = g.nearest

    local rp = RARITY_SPEED_PROFILE[string.lower(tostring(rarity or ""))] or RARITY_SPEED_PROFILE.default
    -- v4.8: pakai jarak dari base (distFromHome), bukan jarak karakter ke target
    local zoneDist = isReturnLeg and distToTarget or distTargetToHome
    local zp = zoneProfile(zoneDist)

    local minNat = Settings.minNaturalSpeed or 48
    local maxSafe = Settings.maxSafeSpeed or 320
    local cap = math.clamp(maxSafe * rp.capMul * zp.capMul, minNat, maxSafe)

    local guardDist = guard and guard.dist or math.huge
    local guardSpeed = guard and guard.speed or 0
    local guardThreat = (guard ~= nil and guardDist < (Settings.guardAwareRadius or 250))

    -- skala speed berdasarkan jarak
    local near = Settings.distRefNear or 300
    local far  = Settings.distRefFar or 3000
    local distFactor = math.clamp((missionDist - near) / math.max(far - near, 1), 0, 1)

    local cruiseForDist = minNat + (cap - minNat) * distFactor
    cruiseForDist = math.max(cruiseForDist, cap * (rp.floor or 0))

    local timeBudget = missionDist / math.max(cruiseForDist, 1)

    if guardThreat then
        local gSpeed = math.max(guardSpeed, 16)
        local tIntercept = guardDist / gSpeed
        timeBudget = math.min(timeBudget, tIntercept * (Settings.guardSafetyMargin or 0.7))
        timeBudget = timeBudget * rp.urgency
    end

    local minNeeded = missionDist / math.max(timeBudget, 0.5)

    -- v4.8: GUARD_RISK hanya membatalkan misi berangkat saat ada ancaman penjaga nyata
    if guardThreat and minNeeded > cap and not isReturnLeg then
        State.lastSpeedPlan = string.format("SKIP need=%.0f cap=%.0f gd=%.0f d=%.0f", minNeeded, cap, guardDist, missionDist)
        return { ok=false, reason="guard_risk", need=minNeeded, cap=cap,
                 guardDist=guardDist, guardSpeed=guardSpeed, missionDist=missionDist,
                 distFactor=distFactor, cruise=cruiseForDist, guardThreat=true }
    end

    local rawSpeed = guardThreat and math.min(minNeeded * (Settings.speedHeadroom or 1.15), cap) or math.min(minNeeded, cap)
    local speed = math.clamp(rawSpeed, minNat, cap)
    speed = math.clamp(speed * (1 + math.random(-6, 6) / 100), minNat, cap) -- clamp ulang setelah jitter

    local maxStep = math.clamp(speed * (Settings.stepperInterval or 0.05) * 1.2, 4, Settings.stepperMaxStep or 60)
    State.lastSpeedPlan = string.format("%s spd=%.0f need=%.0f cap=%.0f d=%.0f df=%.2f gd=%.0f", isReturnLeg and "RET" or "GO", speed, minNeeded, cap, missionDist, distFactor, guardThreat and guardDist or -1)

    return { ok=true, speed=speed, maxStep=maxStep, cap=cap, need=minNeeded,
             guardDist=guardDist, guardSpeed=guardSpeed, missionDist=missionDist,
             timeBudget=timeBudget, distFactor=distFactor, cruise=cruiseForDist, guardThreat=guardThreat }
end

-- Speed kabur: cukup 1.25x speed penjaga yang mengejar (tidak lebih)
local function planEscapeSpeed()
    if not Settings.adaptiveSpeed then return Settings.stepperSpeed end
    local g = scanGuards()
    local guard = g.nearest
    local base = Settings.escapeBaseSpeed or 140
    if guard and guard.dist < 200 and guard.chasing then
        local need = math.max(guard.speed, 16) * (Settings.escapeMultiplier or 1.25)
        return math.clamp(need, base, Settings.maxSafeSpeed or 320)
    end
    return base
end

-- ============================================================
-- CFrame STEPPER (DELTA-TIME ADAPTIVE)
-- ============================================================
local function cframeMoveTo(targetPos, opts)
    opts = opts or {}
    local root = getRootPart(); local hum = getHumanoid()
    if not root or not hum then return false, "no_char", 0 end
    if hum.Health <= 0 then return false, "dead", 0 end
    if not targetPos then return false, "no_target", 0 end

    local speed = opts.speed or Settings.stepperSpeed or 600
    local maxStep = opts.maxStep or Settings.stepperMaxStep or 60
    local interval = opts.interval or Settings.stepperInterval or 0.05
    local maxTime = opts.maxTime or 20
    local stopDist = opts.stopDist or 4
    local minTravel = opts.minTravel or 0
    local useNoclip = opts.noclip and true or false

    captureWalkSpeed(hum)
    local prevStandstill = State.standstill
    State.standstill = true
    if useNoclip then setNoclip(true) end

    pcall(function()
        root.Anchored = false
        if hum then
            hum.WalkSpeed = 0
            hum:Move(Vector3.zero, false)
            hum.PlatformStand = false
            hum.Sit = false
        end
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end)

    local startPos = root.Position
    local maxTravel = 0
    local startT = tick()
    local lastT = startT
    local stuck = 0
    local okMove, reason = true, "ok"

    while alive and (tick() - startT) < maxTime do
        local now = tick()
        local dt = now - lastT
        lastT = now
        if dt <= 0 then dt = 0.016 end

        local cur = root.Position
        local travelled = (cur - startPos).Magnitude
        if travelled > maxTravel then maxTravel = travelled end

        local diff = targetPos - cur
        local dist = diff.Magnitude
        if dist <= stopDist then break end
        if minTravel > 0 and maxTravel >= minTravel and dist < 100 then break end

        local stepLen = math.clamp(speed * dt, 1, maxStep)
        local newPos
        if dist <= stepLen then
            newPos = targetPos
        else
            newPos = cur + diff.Unit * stepLen
        end

        local before = cur
        local okStep = pcall(function()
            root.Anchored = false
            if hum then
                hum.WalkSpeed = 0
                hum.PlatformStand = false
                hum.Sit = false
            end
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            root.CFrame = CFrame.new(newPos)
        end)
        if not okStep then okMove = false; reason = "cframe_error"; break end

        task.wait(interval)

        local after = root.Position
        -- v4.8: aktif juga saat kecepatan rendah (stepLen bisa ~2.4 pada 48 studs/s)
        local minMove = math.min(1.0, stepLen * 0.4)
        if stepLen > 1.2 and (after - before).Magnitude < minMove then
            stuck = stuck + 1
            if stuck >= 4 then okMove = false; reason = "blocked_revert"; break end
        else
            stuck = 0
        end
    end

    if useNoclip then setNoclip(false) end
    State.standstill = prevStandstill
    pcall(function()
        if hum then hum:Move(Vector3.zero, false) end
        root.AssemblyLinearVelocity = Vector3.zero
    end)
    if not State.standstill then
        restoreWalkSpeed(hum)
    else
        pcall(function() if hum then hum.WalkSpeed = 0 end end)
    end

    if not okMove then return false, reason, maxTravel end
    local finalDiff = (targetPos - root.Position).Magnitude
    if finalDiff > math.max(stopDist * 2, 12) then return false, "not_reached", maxTravel end
    if minTravel > 0 and maxTravel < minTravel then return false, "short_" .. math.floor(maxTravel), maxTravel end
    return true, "ok", maxTravel
end

-- v4.7: terima opts.speed dari planner
local function runNoclipTo(targetPos, opts)
    opts = opts or {}
    local root = getRootPart(); if not root then return false, "no_char", 0 end
    local dist = (targetPos - root.Position).Magnitude
    local speed = opts.speed or Settings.stepperSpeed or 600
    local maxTime = opts.maxTime or math.clamp(dist / math.max(speed, 1) * 1.6 + 6, 8, 120)
    return cframeMoveTo(targetPos, {
        interval = opts.interval, maxTime = maxTime,
        stopDist = opts.stopDist or 4, minTravel = opts.minTravel or 0, noclip = true,
        speed = speed, maxStep = opts.maxStep or Settings.stepperMaxStep,
    })
end

local function progressiveTeleport(targetPos, opts)
    opts = opts or {}
    local dist = 0
    local root = getRootPart()
    if root then dist = (targetPos - root.Position).Magnitude end
    local speed = opts.speed or Settings.stepperSpeed or 600
    local maxTime = opts.maxTime or math.clamp(dist / math.max(speed, 1) * 1.6 + 6, 8, 120)
    return cframeMoveTo(targetPos, {
        interval = opts.interval,
        maxTime = maxTime, stopDist = opts.stopDist or 4, noclip = true,
        speed = speed, maxStep = opts.maxStep or Settings.stepperMaxStep,
    })
end

-- ============================================================
-- ENTER BASE NATURAL
-- ============================================================
local function enterBaseNatural(homePos, opts)
    opts = opts or {}
    local root = getRootPart(); local hum = getHumanoid()
    if not root or not hum or not homePos then return false, "no_char_or_home" end
    if hum.Health <= 0 then return false, "dead" end
    local cur = root.Position
    local toHome = homePos - cur
    local distHome = toHome.Magnitude
    if distHome <= 8 then
        step("ENTERED_BASE", "already_home dist=" .. math.floor(distHome))
        restoreWalkSpeed(hum)
        return true, "already_home"
    end

    captureWalkSpeed(hum)
    -- v4.8: hitung speed pulang dari planner (jarak 1 arah + ancaman penjaga)
    local plan = planMissionSpeed(homePos, opts.rarity, true)
    local mvSpeed = opts.speed or (plan and plan.speed) or (Settings.adaptiveSpeed and Settings.maxSafeSpeed or Settings.stepperSpeed)
    local mvStep = opts.maxStep or (plan and plan.maxStep) or math.clamp(mvSpeed * (Settings.stepperInterval or 0.05) * 1.2, 4, Settings.stepperMaxStep or 60)
    local mvMaxTime = math.clamp(distHome / math.max(mvSpeed, 1) * 1.6 + 8, 10, 120)
    step("HOME_SPEED_PLAN", string.format("d=%.0f spd=%.0f step=%.0f maxT=%.0f", distHome, mvSpeed, mvStep, mvMaxTime))

    -- v4.8: langsung melaju ke luar base hanya kalau cukup jauh (> entryTpDist + 80) agar tidak mundur/bolak-balik
    if Settings.autoTeleport and distHome > Settings.entryTpDist + 80 then
        local tpTarget = homePos - toHome.Unit * Settings.entryTpDist
        step("TP_OUTSIDE_BASE", fmtVec(tpTarget) .. " spd=" .. math.floor(mvSpeed))
        local okP, rP = cframeMoveTo(tpTarget + Vector3.new(0, 3, 0), {
            maxTime = mvMaxTime, stopDist = 10, noclip = true, speed = mvSpeed, maxStep = mvStep,
        })
        step("TP_BASE_RESULT", tostring(rP))
        if not okP then
            local okP2, rP2 = progressiveTeleport(homePos, {
                maxTime = mvMaxTime, stopDist = 10, speed = mvSpeed, maxStep = mvStep,
            })
            step("TP_BASE_PROGRESSIVE", tostring(rP2))
            if not okP2 then
                restoreWalkSpeed(hum)
                return false, "tp_base_failed:" .. tostring(rP2)
            end
        end
    elseif distHome > 180 then
        local okN, rN, trN = runNoclipTo(homePos, {
            maxTime = mvMaxTime, stopDist = 10, speed = mvSpeed, maxStep = mvStep,
        })
        step("BASE_NOCLIP_RUN", tostring(rN) .. " trav=" .. math.floor(trN or 0))
    end

    root = getRootPart(); hum = getHumanoid()
    if not root or not hum or hum.Health <= 0 then return false, "no_char_after_tp" end
    if (homePos - root.Position).Magnitude <= 8 then
        restoreWalkSpeed(hum)
        step("ENTERED_BASE", "finalDist=" .. math.floor((homePos - root.Position).Magnitude))
        return true, "ok"
    end

    setNoclip(false); task.wait(0.1)
    local walkSpeed = Settings.adaptiveSpeed and math.clamp(mvSpeed, Settings.minNaturalSpeed or 48, Settings.maxSafeSpeed or 320) or math.min(getRunSpeed(), 300)
    local remDist = (homePos - root.Position).Magnitude
    local maxDur = math.clamp(remDist / math.max(walkSpeed, 1) * 2.0 + 3, 4, 12)
    State.standstill = false
    pcall(function()
        root.Anchored = false
        hum.WalkSpeed = walkSpeed
        hum.AutoRotate = true
        hum.PlatformStand = false
    end)

    local startT = tick(); local lastPos = root.Position; local stuck = 0
    local bestDist = remDist; local lastProgressT = startT
    step("ENTER_BASE_NATURAL", string.format("d=%.0f spd=%.0f maxT=%.1f", remDist, walkSpeed, maxDur))
    while alive and (tick() - startT) < maxDur do
        local cur2 = root.Position; local dist = (homePos - cur2).Magnitude
        if dist < 8 then break end
        if dist < bestDist - 1.5 then
            bestDist = dist; lastProgressT = tick()
        elseif (tick() - lastProgressT) > 2.0 then
            -- v4.8: hentikan lebih cepat jika jalan tidak mendekat / bolak-balik
            step("ENTER_BASE_STALLED", string.format("dist=%.0f best=%.0f", dist, bestDist))
            break
        end
        local dir = homePos - cur2
        local dirH = Vector3.new(dir.X, 0, dir.Z)
        if dirH.Magnitude > 0.1 then
            pcall(function() hum.WalkSpeed = walkSpeed; hum:Move(dirH.Unit, false) end)
        end
        if (cur2 - lastPos).Magnitude < 0.3 then
            stuck = stuck + 1
            if stuck > 6 then pcall(function() hum.Jump = true; hum:ChangeState(Enum.HumanoidStateType.Jumping) end); stuck = 0 end
        else stuck = 0 end
        lastPos = cur2; task.wait(0.05)
    end
    pcall(function() hum:Move(Vector3.zero, false) end)
    restoreWalkSpeed(hum)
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
    local delay = Settings.finishDelay or 2.5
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
    if not isCarryingPack() then return false, "not_carrying" end
    local dropP = findDropPrompt(pack)
    if not dropP then step("DROP_NO_PROMPT", "none"); return false, "no_drop_prompt" end
    step("DROP_TRIGGER", dropP.Name)
    local ok, method = triggerPrompt(dropP, root)
    if not ok then step("DROP_FIRE_FAIL", tostring(method)); return false, "drop_fire_fail_" .. tostring(method) end

    local t0 = tick()
    while alive and tick() - t0 < 2.5 do
        if not isCarryingPack() then break end
        task.wait(0.1)
    end
    if isCarryingPack() then step("DROP_STILL_CARRYING", "masih nempel"); return false, "still_carrying_after_drop" end
    local packPos = getPos(pack)
    if not packPos then step("DROP_PACK_GONE", "hilang"); return false, "pack_gone_after_drop" end
    step("DROP_SUCCESS", fmtVec(packPos))

    local walkT0 = tick()
    local pickedUp = false
    local pickupMethod = "none"
    local slow = Settings.slowWalkSpeed or 80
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
                        State.standstill = false
                        State.dynamicSpeedNow = 0
                        hum.WalkSpeed = slow
                        hum:Move(diffH.Unit, false)
                    end
                end)
            end
        end
        if isCarryingPack() then pickedUp = true; pickupMethod = "auto"; break end
        local pickP = findPickupPrompt(pack)
        if pickP and pickP.Enabled then
            local pickPos = getPromptWorldPos(pickP)
            if pickPos and (pickPos - r.Position).Magnitude < (pickP.MaxActivationDistance or 10) - 1 then
                local ok2, m2 = triggerPrompt(pickP, r)
                if ok2 then
                    task.wait(0.3)
                    if isCarryingPack() then pickedUp = true; pickupMethod = "prompt_" .. tostring(m2); break end
                end
            end
        end
        task.wait(0.1)
    end
    pcall(function()
        local hum = getHumanoid()
        if hum then hum:Move(Vector3.zero, false) end
        restoreWalkSpeed(hum)
    end)
    if pickedUp then step("PICKUP_SUCCESS", "metode=" .. pickupMethod); return true, "drop_pickup_ok_" .. pickupMethod end
    step("PICKUP_FAIL", "timeout=" .. Settings.dropPickupTimeout)
    return false, "pickup_failed"
end

-- ============================================================
-- PLACE CURRENT CARRY
-- ============================================================
local function placeCurrentCarry(pack, opts)
    opts = opts or {}
    if Settings.useRemoteFarm and not opts.skipRemotePlace then
        local remotes = scanRemotes()
        if remotes.place and #remotes.place > 0 then
            step("REMOTE_PLACE_TRY", "pack=" .. tostring(pack and pack.Name or "nil") .. " pid=" .. tostring(getPackIdFromAttrs(pack) or "NIL!"))
            local okRP, rRP = tryRemotePlace(pack)
            step("REMOTE_PLACE_RESULT", tostring(okRP) .. "|" .. tostring(rRP))
            if okRP then
                waitFinishDelay(pack)
                local okD, rD = verifyPackDeliveredSafe(pack, 2.0)
                step("DELIVER_RESULT", tostring(rD))
                if okD then
                    if Settings.autoOpen then
                        task.wait(0.5)
                        local okO, rO = tryRemoteOpen()
                        step("AUTO_OPEN", tostring(okO) .. "|" .. tostring(rO))
                    end
                    step("COMPLETE_PLACE", "remote_" .. tostring(rD))
                    return true, "ok_place_remote_" .. tostring(rD)
                end
            end
            step("REMOTE_PLACE_FALLBACK", "ke movement")
        end
    end

    local homePos = getHomePos()
    if not homePos then step("PLACE_NO_HOME", "home nil"); return false, "no_home" end
    step("ENTER_BASE_FOR_PLACE", "home=" .. fmtVec(homePos))
    local okB, rB = enterBaseNatural(homePos, { rarity = opts.rarity })
    step("ENTER_BASE", tostring(rB))
    if not okB then
        local fbPlan = planMissionSpeed(homePos, opts.rarity, true)
        local fbSpeed = (fbPlan and fbPlan.speed) or (Settings.adaptiveSpeed and Settings.maxSafeSpeed or Settings.stepperSpeed)
        local fbStep = (fbPlan and fbPlan.maxStep) or math.clamp(fbSpeed * (Settings.stepperInterval or 0.05) * 1.2, 4, Settings.stepperMaxStep or 60)
        local rNow = getRootPart()
        local fbDist = rNow and (homePos - rNow.Position).Magnitude or 600
        local okP, rP = cframeMoveTo(homePos, {
            maxTime = math.clamp(fbDist / math.max(fbSpeed, 1) * 1.6 + 8, 10, 120),
            stopDist = 8, noclip = true, speed = fbSpeed, maxStep = fbStep,
        })
        step("BASE_TP_FALLBACK", tostring(rP))
        if not okP then return false, "base_fail:" .. tostring(rB) .. "_tp:" .. tostring(rP) end
    end

    local shortSpeed = Settings.adaptiveSpeed and math.clamp(Settings.minNaturalSpeed or 48, 48, Settings.maxSafeSpeed or 320) or Settings.stepperSpeed
    local shortStep = math.clamp(shortSpeed * (Settings.stepperInterval or 0.05) * 1.2, 4, Settings.stepperMaxStep or 60)

    step("PLACE_WAIT_PROMPT", "timeout=" .. tostring(Settings.placePromptTimeout or 6.0))
    local placePrompt = waitForPlacePrompt(Settings.placePromptTimeout or 6.0)
    if placePrompt then
        step("PLACE_TRIGGER", placePrompt.Name)
        State.standstill = true
        local ppos = getPromptWorldPos(placePrompt)
        local maxD = placePrompt.MaxActivationDistance or 10
        if ppos then
            local root = getRootPart()
            if root and (root.Position - ppos).Magnitude > (maxD - 1.5) then
                local dir = (ppos - root.Position)
                local target = ppos - dir.Unit * math.max(2, maxD - 2)
                cframeMoveTo(Vector3.new(target.X, homePos.Y + 3, target.Z), { maxTime = 6, stopDist = 1, noclip = true, speed = shortSpeed, maxStep = shortStep })
            end
        end
        local fired, method = triggerPrompt(placePrompt, getRootPart())
        step("PLACE_FIRED", tostring(fired) .. "|" .. tostring(method))
        local placeT0 = tick()
        local timeout = Settings.placeFinishTimeout or 5.0
        while alive and tick() - placeT0 < timeout do
            local h = getHumanoid()
            if h then pcall(function() h:Move(Vector3.zero, false); h.WalkSpeed = 0 end) end
            if not isCarryingPack() then break end
            if tick() - placeT0 > timeout * 0.5 then
                pcall(function() triggerPrompt(placePrompt, getRootPart()) end)
            end
            task.wait(0.2)
        end
        State.standstill = false
        restoreWalkSpeed()
    else
        step("PLACE_NO_PROMPT", "coba finish pad")
        local pad, padDist = findFinishPad()
        if pad then
            step("FINISH_PAD_FOUND", pad.Name .. " dist=" .. math.floor(padDist or 0))
            State.standstill = false
            cframeMoveTo(pad.Position + Vector3.new(0, 3, 0), { maxTime = 8, stopDist = 3, noclip = true, speed = shortSpeed, maxStep = shortStep })
            State.standstill = true
            task.wait(Settings.placeFinishTimeout or 5.0)
            State.standstill = false
            restoreWalkSpeed()
        else
            step("FINISH_PAD_NONE", "tidak ketemu")
        end
    end

    waitFinishDelay(pack)
    step("VERIFY_DELIVER", "wait 3s")
    local okD, rD = verifyPackDeliveredSafe(pack, 3.0)
    step("DELIVER_RESULT", tostring(rD))
    if not okD then return false, "pack_not_delivered:" .. tostring(rD) end
    step("COMPLETE_PLACE", "deliver=" .. tostring(rD))

    if Settings.autoOpen then
        task.wait(0.5)
        local okO, rO = tryRemoteOpen()
        step("AUTO_OPEN", tostring(okO) .. "|" .. tostring(rO))
    end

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
            if not pack then
                for _, d in ipairs(char:GetChildren()) do
                    if (d:IsA("Model") or d:IsA("Tool")) and getPackIdFromAttrs(d) then pack = d; break end
                end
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
    local candPath = cand.obj:GetFullName()
    if State.activeTargetPath ~= candPath then
        State.activeTargetPath = candPath
        State.activeTargetUntil = tick() + 15
    end
    State.lastBestPath = candPath
    step("PICKED", string.format("%s rarity=%s score=%s dist=%d pick=%s mode=%s", tostring(cand.info.unit), tostring(cand.info.rarity), tostring(cand.score), math.floor(cand.dist), tostring(pickReason), tostring(Settings.rarityMode)))

    local pack, prompt = cand.obj, cand.prompt

    if Settings.useRemoteFarm then
        local remotes = scanRemotes()
        if remotes.steal and #remotes.steal > 0 then
            step("REMOTE_STEAL_TRY", pack.Name .. " remotes=" .. #remotes.steal)
            local okRS, rRS = tryRemoteSteal(pack)
            step("REMOTE_STEAL_RESULT", tostring(okRS) .. "|" .. tostring(rRS))
            if okRS then
                State.lastCarryMethod = "remote:" .. tostring(rRS)
                step("CARRY_VERIFY", "true|remote")
                task.wait(0.25)

                if pack and (isOwn(pack) or isPackInPlaced(pack)) then
                    waitFinishDelay(pack)
                    local okD, rD = verifyPackDeliveredSafe(pack, 2.0)
                    step("DELIVER_RESULT", tostring(rD))
                    if okD then
                        if Settings.autoOpen then
                            task.wait(0.5)
                            local okO, rO = tryRemoteOpen()
                            step("AUTO_OPEN", tostring(okO) .. "|" .. tostring(rO))
                        end
                        State.activeTargetPath = nil
                        step("COMPLETE", "remote_direct_plot")
                        return true, "remote_steal_direct_" .. tostring(rD)
                    end
                end

                local triedRemotePlace = false
                local remotes2 = scanRemotes()
                if remotes2.place and #remotes2.place > 0 then
                    triedRemotePlace = true
                    step("REMOTE_PLACE_TRY", "1-shot")
                    local okRP, rRP = tryRemotePlace(pack)
                    step("REMOTE_PLACE_RESULT", tostring(okRP) .. "|" .. tostring(rRP))
                    if okRP then
                        waitFinishDelay(pack)
                        local okD, rD = verifyPackDeliveredSafe(pack, 2.0)
                        step("DELIVER_RESULT", tostring(rD))
                        if okD then
                            if Settings.autoOpen then
                                task.wait(0.5)
                                local okO, rO = tryRemoteOpen()
                                step("AUTO_OPEN", tostring(okO) .. "|" .. tostring(rO))
                            end
                            State.activeTargetPath = nil
                            step("COMPLETE", "remote_1shot")
                            return true, "remote_stealplace_" .. tostring(rD)
                        end
                    end
                end
                step("REMOTE_PLACE_FALLBACK", "ke movement")
                local okPlace, rPlace = placeCurrentCarry(pack, { skipRemotePlace = triedRemotePlace, rarity = cand.info.rarity })
                State.activeTargetPath = nil
                if okPlace then return true, "remote_steal_mvplace_" .. tostring(rPlace) end
                return false, rPlace
            end
            step("REMOTE_STEAL_FALLBACK", "ke movement: " .. tostring(rRS))
        else
            step("REMOTE_STEAL_SKIP", "no pack steal remote, pakai movement")
        end
    end

    -- FALLBACK MOVEMENT STEAL
    local origPos = getPos(pack); local bottom = getPackBottomPos(pack)
    local ppos = prompt and getPromptWorldPos(prompt) or origPos
    if not ppos or not bottom then step("NO_POS", "pack or prompt position nil"); return false, "no_pos" end
    local maxDist = prompt and (prompt.MaxActivationDistance or 10) or 10
    local standTarget = computeStandTarget(ppos, bottom, maxDist)

    local root = getRootPart(); if not root then return false, "no_root" end
    local distToPack = (standTarget - root.Position).Magnitude

    -- ★ v4.7: rencana kecepatan adaptif (jarak + penjaga + rarity/zona)
    local plan = planMissionSpeed(standTarget, cand.info.rarity)
    if plan and not plan.ok then
        State.standstill = false
        failedUntil[pack] = tick() + 3
        State.activeTargetPath = nil
        step("GUARD_RISK", string.format("need=%.0f cap=%.0f gd=%.0f", plan.need or 0, plan.cap or 0, plan.guardDist or 9999))
        return false, "guard_risk_skip"
    end
    local mvSpeed = (plan and plan.speed) or Settings.stepperSpeed
    local mvStep  = (plan and plan.maxStep) or Settings.stepperMaxStep
    step("SPEED_PLAN", string.format("spd=%.0f cap=%.0f df=%.2f cruise=%.0f gd=%.0f", mvSpeed, plan and plan.cap or 0, plan and plan.distFactor or 0, plan and plan.cruise or 0, plan and plan.guardDist or 9999))

    if Settings.autoTeleport and distToPack > Settings.approachTpDist + 20 then
        local dirToPack = (standTarget - root.Position).Unit
        local tpPoint = standTarget - dirToPack * Settings.approachTpDist
        step("TP_APPROACH", fmtVec(tpPoint))
        local okP, rP = cframeMoveTo(tpPoint + Vector3.new(0, 3, 0), {
            maxTime = math.clamp(distToPack / math.max(mvSpeed, 1) * 1.6 + 6, 8, 120),
            stopDist = 10, noclip = true, speed = mvSpeed, maxStep = mvStep,
        })
        step("TP_APPROACH_RESULT", tostring(rP))
        if not okP then
            local okP2, rP2 = progressiveTeleport(standTarget, { maxTime = math.clamp(distToPack / math.max(mvSpeed, 1) * 1.6 + 6, 8, 120), stopDist = 6, speed = mvSpeed, maxStep = mvStep })
            step("TP_APPROACH_PROGRESSIVE", tostring(rP2))
            if not okP2 then State.standstill = false; failedUntil[pack] = tick() + 10; State.activeTargetPath = nil; return false, "tp_approach_failed:" .. tostring(rP2) end
        end
    end

    if Settings.noclipApproach then
        step("APPROACH_CFRAME", "target=" .. fmtVec(standTarget))
        local okA, rA, trA = cframeMoveTo(standTarget, {
            maxTime = math.clamp(distToPack / math.max(mvSpeed, 1) * 1.6 + 6, 8, 120),
            stopDist = 3, noclip = true, speed = mvSpeed, maxStep = mvStep,
        })
        step("APPROACH_RESULT", tostring(rA) .. " trav=" .. math.floor(trA or 0))
        if not okA then
            State.standstill = false; failedUntil[pack] = tick() + 12; State.activeTargetPath = nil
            return false, "approach_fail:" .. tostring(rA)
        end
    else
        local okA, rA = cframeMoveTo(standTarget, { maxTime = 20, stopDist = 3, noclip = false, speed = mvSpeed, maxStep = mvStep })
        if not okA then
            State.standstill = false; failedUntil[pack] = tick() + 12; State.activeTargetPath = nil
            return false, "approach_fail:" .. tostring(rA)
        end
    end

    if not prompt then
        failedUntil[pack] = tick() + 10; State.standstill = false; State.activeTargetPath = nil
        step("NO_PROMPT", "tidak ada prompt dan bukan remote farm")
        return false, "no_prompt_no_remote"
    end

    root = getRootPart(); if not root then State.standstill = false; return false, "no_root" end
    local distPromptNow = (root.Position - ppos).Magnitude
    if distPromptNow > (maxDist - 1) then
        local dirToP = (ppos - root.Position)
        local targetPos = ppos - dirToP.Unit * math.max(2, maxDist - 2)
        targetPos = Vector3.new(targetPos.X, standTarget.Y, targetPos.Z)
        cframeMoveTo(targetPos, { maxTime = 4, stopDist = 1, noclip = true, speed = mvSpeed, maxStep = mvStep })
    end

    State.standstill = true
    local hum = getHumanoid(); if not hum or hum.Health <= 0 then State.standstill = false; return false, "no_char" end

    local settleT = 0
    while alive and settleT < 1.2 do
        local st = hum:GetState()
        if st == Enum.HumanoidStateType.Running or st == Enum.HumanoidStateType.Landed or st == Enum.HumanoidStateType.RunningNoPhysics then break end
        task.wait(0.05); settleT = settleT + 0.05
    end
    step("SETTLED", "state=" .. tostring(hum:GetState()))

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
        if enabledNow and (tick() - waitStart) >= Settings.standStillTime then break end
        task.wait(0.05)
    end

    if not promptNow or not promptNow.Parent then State.standstill = false; failedUntil[pack] = tick() + 8; State.activeTargetPath = nil; step("NO_PROMPT", "gone"); return false, "no_prompt" end
    if not enabledNow then State.standstill = false; failedUntil[pack] = tick() + 12; State.activeTargetPath = nil; step("PROMPT_DISABLED", "disabled"); return false, "prompt_disabled" end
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
    local homePos = getHomePos(); if not homePos then step("NO_HOME", "no home"); return false, "no_home" end

    if Settings.useDropPickup then
        if Settings.usePortalRoute then
            local portal, pdist = findPortalNear(homePos, Settings.portalSearchRadius)
            if portal then
                local portalPos = portal.Position
                local dirToHome = homePos - portalPos
                local dirH = Vector3.new(dirToHome.X, 0, dirToHome.Z)
                local tpTarget = portalPos
                if dirH.Magnitude > 0.1 then tpTarget = portalPos - dirH.Unit * 15 end
                step("PORTAL_TP", portal.Name)
                local pPlan = planMissionSpeed(tpTarget, cand.info.rarity, true)
                local pSpeed = (pPlan and pPlan.speed) or (Settings.adaptiveSpeed and Settings.maxSafeSpeed or Settings.stepperSpeed)
                local pStep = (pPlan and pPlan.maxStep) or math.clamp(pSpeed * (Settings.stepperInterval or 0.05) * 1.2, 4, Settings.stepperMaxStep or 60)
                progressiveTeleport(tpTarget, { maxTime = 20, stopDist = 6, speed = pSpeed, maxStep = pStep })
                task.wait(0.4)
            end
        end
        local okDP, rDP = tryDropPickup(pack)
        step("DROP_PICKUP_RESULT", tostring(okDP) .. "|" .. tostring(rDP))
    end

    -- ★ v4.7: escape dengan speed adaptif (cukup 1.25x speed penjaga)
    if Settings.noclipEscape then
        local curPos = root.Position; local toHome = homePos - curPos
        local distHomeNow = toHome.Magnitude
        local escSpeed = planEscapeSpeed()
        local escStep = math.clamp(escSpeed * 0.06, 4, Settings.stepperMaxStep or 60)
        if distHomeNow <= Settings.runTargetStuds * 0.5 then
            step("ESCAPE_SKIP", "near home")
        else
            local dirHome = distHomeNow > 0.1 and toHome.Unit or Vector3.new(1, 0, 0)
            local escapeTarget = curPos + dirHome * Settings.runTargetStuds
            cframeMoveTo(escapeTarget, {
                maxTime = 10, stopDist = 4, minTravel = Settings.runTargetStuds * 0.5, noclip = true,
                speed = escSpeed, maxStep = escStep,
            })
        end
    end

    local okPlace, rPlace = placeCurrentCarry(pack, { rarity = cand.info.rarity })
    State.activeTargetPath = nil
    if okPlace then return true, "ok_" .. tostring(method) .. "_" .. tostring(carryMethod) .. "_" .. tostring(rPlace) end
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
            if not ok then
                State.standstill = false
                setNoclip(false)
                restoreWalkSpeed()
            end
            if ok then
                State.lastReason = tostring(b or a)
                sameFailCount = 0
                local success = (a == true)
                local delay = success and Settings.stealDelay or 1.0
                if b == "no_pack" then delay = 2.5 end
                if b == "guard_risk_skip" then delay = 1.5 end -- v4.7: tunggu penjaga pergi
                if b == "carry_no_place_after_base" or b == "carry_no_home" or b == "no_home" then delay = 3.0 end
                if type(b) == "string" and (string.find(b, "tp_", 1, true) or string.find(b, "approach_fail", 1, true)) then delay = 2.0 end
                task.wait(delay)
            else
                State.lastReason = "error:" .. tostring(a)
                task.wait(1.5)
            end
            local reasonNow = tostring(State.lastReason)
            if reasonNow == lastFailReason then sameFailCount = sameFailCount + 1 else lastFailReason = reasonNow; sameFailCount = 1 end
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
    add("== YantoHub Debug v4.8 ==")
    add(string.format("PlaceId %s | mode %s | busy %s | rarity=%s mode=%s unknownOK=%s", tostring(game.PlaceId), State.mode, tostring(State.busy), Settings.stealMin, tostring(Settings.rarityMode), tostring(Settings.unknownOK)))
    local st = State.lastStats or {}
    add(string.format("Find: cand=%d ok=%d own=%d rar=%d far=%d black=%d nopos=%d noprompt=%d cool=%d dis=%d norar=%d", st.cand or 0, st.ok or 0, st.own or 0, st.rar or 0, st.far or 0, st.black or 0, st.nopos or 0, st.noprompt or 0, st.cool or 0, st.dis or 0, st.norar or 0))
    local own = getOwnPlot(); add("OwnPlot: " .. (own and own:GetFullName() or "nil"))
    add("Best: " .. tostring(State.lastBestPath))
    local home = getHomePos(); add("Home: " .. (home and fmtVec(home) or "nil"))
    local root = getRootPart()
    add("Pos: " .. (root and fmtVec(root.Position) or "nil"))
    add(string.format("STEP: %s | detail: %s", tostring(State.lastStep), tostring(State.lastStepDetail)))
    add("lastReason: " .. tostring(State.lastReason))
    add("lastServerReply: " .. tostring(State.lastServerReply))
    -- ★ v4.7: info penjaga terdekat
    local humDbg = getHumanoid()
    add(string.format("SpeedPlan: %s | WalkSpeed=%.0f origWS=%s", tostring(State.lastSpeedPlan), humDbg and humDbg.WalkSpeed or -1, tostring(State.origWalkSpeed or "-")))
    local gdbg = scanGuards(true)
    add(string.format("Guard: nearest=%s dist=%.0f spd=%.0f chase=%s total=%d", gdbg.nearest and gdbg.nearest.model.Name or "none", gdbg.nearest and gdbg.nearest.dist or -1, gdbg.nearest and gdbg.nearest.speed or 0, tostring(gdbg.nearest and gdbg.nearest.chasing or false), #gdbg.entries))
    if #gdbg.entries == 0 and gdbg.otherHumanoids and #gdbg.otherHumanoids > 0 then
        add("NearbyNPCs(<400): " .. table.concat(gdbg.otherHumanoids, ", "))
    end
    add("TouchedSummary: " .. tostring(State.lastTouchedSummary))

    -- cek PackId pack yang sedang dibawa
    local char = getCharacter()
    if char then
        local partsSet = getCharPartSet(char)
        for _, e in ipairs(collectPacks()) do
            if isModelWeldedToChar(e.obj, char, partsSet) then
                local pid = getPackIdFromAttrs(e.obj)
                add("CarriedPack: " .. e.obj:GetFullName() .. " | PackId=" .. tostring(pid))
                local attrList = {}
                for k, v in pairs(e.obj:GetAttributes()) do
                    attrList[#attrList + 1] = k .. "=" .. tostring(v):sub(1, 40)
                end
                add("  attrs: " .. (#attrList > 0 and table.concat(attrList, ", ") or "none"))
                break
            end
        end
    end

    local rem = scanRemotes(true)
    add(string.format("-- REMOTES (Simple Farm: %s) --", tostring(Settings.useRemoteFarm)))
    add(string.format("steal=%d place=%d open=%d sell=%d", #rem.steal, #rem.place, #rem.open, #rem.sell))
    for i, r in ipairs(rem.steal) do if i > 12 then break end add("  steal[" .. i .. "]: " .. r:GetFullName()) end
    for i, r in ipairs(rem.place) do if i > 12 then break end add("  place[" .. i .. "]: " .. r:GetFullName()) end
    for i, r in ipairs(rem.open) do if i > 8 then break end add("  open[" .. i .. "]: " .. r:GetFullName()) end
    add("lastGoodSteal: " .. tostring(remoteCache.lastGoodSteal and remoteCache.lastGoodSteal:GetFullName() or "nil") .. " arg#" .. tostring(remoteCache.lastGoodStealArgIndex or "-"))
    add("lastGoodPlace: " .. tostring(remoteCache.lastGoodPlace and remoteCache.lastGoodPlace:GetFullName() or "nil") .. " arg#" .. tostring(remoteCache.lastGoodPlaceArgIndex or "-"))

    local packsFolder = ReplicatedStorage:FindFirstChild("Remotes")
    if packsFolder then packsFolder = packsFolder:FindFirstChild("Packs") end
    local packRemoteNames = {}
    if packsFolder then
        for _, d in ipairs(packsFolder:GetDescendants()) do
            if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
                table.insert(packRemoteNames, d.Name .. "(" .. d.ClassName .. ")")
            end
        end
    end
    add("Packs remotes: " .. (#packRemoteNames > 0 and table.concat(packRemoteNames, ", ") or "none"))

    add(string.format("Settings: useRemoteFarm=%s adaptive=%s maxSafe=%d autoOpen=%s dropPickup=%s portalRoute=%s finishDelay=%s", tostring(Settings.useRemoteFarm), tostring(Settings.adaptiveSpeed), Settings.maxSafeSpeed, tostring(Settings.autoOpen), tostring(Settings.useDropPickup), tostring(Settings.usePortalRoute), tostring(Settings.finishDelay)))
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
        if Settings.fpsBoost then task.wait(1); if Settings.fpsBoost then applyFPSBoostToChar(char) end end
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
        pcall(function() if bg then bg:Destroy() end end)
        previewLabels[pack] = nil; previewFrames[pack] = nil
    end
end
local function updatePreviewLabel(pack, info)
    local anchor = previewAnchor(pack); if not anchor then return end
    local bg = previewLabels[pack]; local frame = previewFrames[pack]
    if not bg or not bg.Parent then
        bg = Instance.new("BillboardGui"); bg.Name = "YantoPreview"
        bg.Size = UDim2.new(0, 180, 0, 55); bg.StudsOffset = Vector3.new(0, 3, 0)
        bg.AlwaysOnTop = true; bg.Adornee = anchor; bg.Parent = anchor
        frame = mk("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = Theme.Card, BackgroundTransparency = 0.15 }, bg)
        corner(frame, 6); stroke(frame, Theme.Outline, 0.3, 1)
        mk("TextLabel", { Name = "Unit", Size = UDim2.new(1, -8, 0, 18), Position = UDim2.new(0, 4, 0, 2), BackgroundTransparency = 1, TextColor3 = Theme.Text, TextScaled = true, Text = info.unit or "?" }, frame)
        mk("TextLabel", { Name = "Rarity", Size = UDim2.new(1, -8, 0, 16), Position = UDim2.new(0, 4, 0, 20), BackgroundTransparency = 1, TextColor3 = Theme.Accent, TextScaled = true, Text = "Rarity: " .. (info.rarity or "?") }, frame)
        mk("TextLabel", { Name = "Money", Size = UDim2.new(1, -8, 0, 16), Position = UDim2.new(0, 4, 0, 36), BackgroundTransparency = 1, TextColor3 = Theme.Ok, TextScaled = true, Text = tostring(info.income or "?") }, frame)
        previewLabels[pack] = bg; previewFrames[pack] = frame
    else
        local unitLabel = frame:FindFirstChild("Unit"); local rarityLabel = frame:FindFirstChild("Rarity"); local moneyLabel = frame:FindFirstChild("Money")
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
                previewLabels[pack] = nil; previewFrames[pack] = nil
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
        elseif skipPreview and next(previewLabels) then clearPreviews() end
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
    mk("TextLabel", { Size = UDim2.new(1, -90, 1, 0), Position = UDim2.new(0, 12, 0, 0), BackgroundTransparency = 1, Text = "YantoHub v4.8", TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 7 }, titleBar)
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

    do
        local cy = nextY(42)
        local frame = mk("Frame", { Size = UDim2.new(1, 0, 0, 42), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Tile, ZIndex = 7 }, body)
        corner(frame, 6)
        mk("TextLabel", { Size = UDim2.new(0, 95, 1, 0), Position = UDim2.new(0, 8, 0, 0), BackgroundTransparency = 1, Text = "Filter", TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 8 }, frame)
        local left = mk("TextButton", { Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(0, 100, 0.5, -13), BackgroundColor3 = Theme.Input, Text = "<", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
        corner(left, 5)
        local valLbl = mk("TextLabel", { Size = UDim2.new(1, -206, 1, 0), Position = UDim2.new(0, 132, 0, 0), BackgroundTransparency = 1, Text = Settings.stealMin .. " [" .. string.upper(Settings.rarityMode) .. "]", TextColor3 = Theme.Accent, TextScaled = true, ZIndex = 8 }, frame)
        local right = mk("TextButton", { Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(1, -32, 0.5, -13), BackgroundColor3 = Theme.Input, Text = ">", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
        corner(right, 5)
        local function updateRarity(dir)
            local idx = getRarityScore(Settings.stealMin); if idx > #RARITY_ORDER then idx = 1 end
            idx = idx + dir; if idx < 1 then idx = #RARITY_ORDER end; if idx > #RARITY_ORDER then idx = 1 end
            Settings.stealMin = RARITY_ORDER[idx]
            valLbl.Text = Settings.stealMin .. " [" .. string.upper(Settings.rarityMode) .. "]"
        end
        track(left.MouseButton1Click:Connect(function() updateRarity(-1) end))
        track(right.MouseButton1Click:Connect(function() updateRarity(1) end))
        local modeBtn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 26), Position = UDim2.new(0, 0, 0, cy + 42 + 4), BackgroundColor3 = Theme.Input, Text = "Rarity Mode: " .. string.upper(Settings.rarityMode) .. " (klik ganti)", TextColor3 = Theme.Text, TextScaled = true, ZIndex = 7 }, body)
        corner(modeBtn, 5)
        y = y + 26 + 4
        track(modeBtn.MouseButton1Click:Connect(function()
            local modes = {"min","exact","max"}
            local cur = Settings.rarityMode or "min"
            local nextMode = modes[1]
            for i, m in ipairs(modes) do if m == cur then nextMode = modes[(i % #modes) + 1]; break end end
            Settings.rarityMode = nextMode
            modeBtn.Text = "Rarity Mode: " .. string.upper(nextMode) .. " (klik ganti)"
            valLbl.Text = Settings.stealMin .. " [" .. string.upper(nextMode) .. "]"
        end))
    end

    addToggle("Simple Farm (Remote) [SPY]", "useRemoteFarm")
    addToggle("Adaptive Speed (anti-AC)", "adaptiveSpeed")
    addToggle("Auto Open setelah place", "autoOpen")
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
        if not ok then
            State.standstill = false
            setNoclip(false)
            restoreWalkSpeed()
        end
        State.lastReason = ok and tostring(b or a) or ("error:" .. tostring(a))
    end)
    addButton("ANALISIS DEBUG", Theme.Warn, function() env.YantoDebug() end)
    addButton("COPY DEBUG (Clipboard)", Theme.Ok, function()
        local txt = env.YantoDebug()
        local ok = false
        if type(setclipboard) == "function" then ok = pcall(setclipboard, txt) end
        if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, txt) end
        State.lastReason = ok and "debug_copied" or "copy_failed"
    end)
    addButton("SET HOME", Theme.Accent2, function()
        local r = getRootPart()
        if r then Settings.homePos = r.Position; State.lastReason = "home_set" end
    end)
    addButton("KE HOME (NATURAL)", Theme.Ok, function()
        if State.busy then State.lastReason = "busy_skip_home"; return end
        local h = getHomePos()
        if not h then State.lastReason = "no_home"; return end
        State.busy = true; State.mode = "HOME"
        local ok, a, b = pcall(enterBaseNatural, h)
        State.busy = false
        if not ok then
            State.standstill = false
            setNoclip(false)
            restoreWalkSpeed()
            State.lastReason = "home_err:" .. tostring(a)
        else
            State.lastReason = "manual_home:" .. tostring(b or a)
        end
    end)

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

    do
        local cy = nextY(190)
        local dbgBox = mk("TextBox", { Size = UDim2.new(1, 0, 0, 185), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Input, TextColor3 = Theme.Muted, TextSize = 10, ClearTextOnFocus = false, TextEditable = true, MultiLine = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "Tekan STEAL SEKARANG, cek STEP di sini.", ZIndex = 7 }, body)
        corner(dbgBox, 6)
        task.spawn(function()
            while alive do
                if win.Visible and dbgBox and dbgBox.Parent then
                    local r = getRootPart()
                    local posTxt = r and fmtVec(r.Position) or "-"
                    local gn = GuardState.nearest
                    local gTxt = gn and string.format("%s@%.0f", gn.model.Name, gn.dist) or "none"
                    dbgBox.Text = string.format("STEP: %s\n detail: %s\n reason: %s\n carry: %s|%s\n plan: %s\n remote: farm=%s S=%s P=%s\n reply: %s\n guard: %s\n pos: %s\n rarity: %s [%s] adaptive=%s", tostring(State.lastStep), tostring(State.lastStepDetail), tostring(State.lastReason), tostring(isCarryingPack()), tostring(State.lastCarryMethod), tostring(State.lastSpeedPlan), tostring(Settings.useRemoteFarm), tostring(remoteCache.lastGoodSteal and remoteCache.lastGoodSteal.Name or "-"), tostring(remoteCache.lastGoodPlace and remoteCache.lastGoodPlace.Name or "-"), tostring(State.lastServerReply), gTxt, posTxt, tostring(Settings.stealMin), string.upper(Settings.rarityMode or "min"), tostring(Settings.adaptiveSpeed))
                end
                task.wait(0.4)
            end
        end)
    end

    body.CanvasSize = UDim2.new(0, 0, 0, y + 220)

    local statusLbl = mk("TextLabel", { Name = "Status", Size = UDim2.new(1, -16, 0, 34), Position = UDim2.new(0, 8, 1, -38), BackgroundColor3 = Theme.Card, Text = "IDLE | -", TextColor3 = Theme.Muted, TextScaled = true, TextWrapped = true, ZIndex = 7 }, win)
    corner(statusLbl, 6)
    task.spawn(function()
        while alive do
            local mode = State.busy and State.mode or (Settings.autoFarm and "FARM" or (Settings.autoSteal and "STEAL" or "IDLE"))
            if not State.busy then State.mode = mode end
            local carry = isCarryingPack()
            statusLbl.Text = string.format("%s | %s | C:%s | R:%s", mode, tostring(State.lastStep or "-"), carry and "Y" or "N", Settings.useRemoteFarm and "ON" or "OFF")
            task.wait(0.3)
        end
    end)

    env.__YantoSAAPCleanup = function()
        if not alive then return end
        alive = false
        for i = #connections, 1, -1 do
            local connection = connections[i]
            if connection then pcall(function() connection:Disconnect() end) end
            connections[i] = nil
        end
        pcall(clearPreviews)
        pcall(restoreFPSBoost)
        if gui then pcall(function() gui:Destroy() end); gui = nil end
        State.busy = false
        State.standstill = false
        pcall(setNoclip, false)
        pcall(restoreWalkSpeed)
        State.noclipActive = false
    end
end

print("[YantoHub] v4.8 loaded (Base Return + Speed Planner Fix).")
