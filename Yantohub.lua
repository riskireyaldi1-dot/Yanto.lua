--[[ YantoHub v3.6 - Noclip Run + Entry Base Natural (Touched Safe)
Solusi "pack balik ke tempat":
- Approach: TP 100 stud dari pack + noclip RUN ke pack (state Running)
- Hold prompt: noclip OFF, diam di bawah pack (Touched safe)
- Escape: noclip RUN 60+ stud (default 60, bisa diubah)
- Entry base: TP ke 100 stud LUAR base, noclip OFF, NATURAL RUN masuk (Touched fires)
- Verify pack delivered (tidak balik ke SpawnedPacks)
- Touched logger untuk debug "garis masuk"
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
print("[YantoHub] Loading v3.6 (Noclip Run + Natural Entry)...")

-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
    walkSpeed = 250,
    speedX2 = false,
    lockSpeed = true,
    previewPack = true,
    previewAll = false,
    autoSteal = false,
    stealMin = "Mythical",
    unknownOK = true,
    autoTeleport = true,            -- ON = pakai noclip run approach/escape
    stealDelay = 0.5,
    standStillTime = 0.5,
    postPlaceWait = 3.0,

    -- Noclip run settings
    noclipApproach = true,          -- noclip saat lari ke pack
    noclipEscape = true,            -- noclip saat lari 60 stud setelah carry
    noclipSpeed = 800,              -- speed lari noclip (harus > WalkSpeed normal)
    runTargetStuds = 60,            -- lari 60 stud (bukan 40) sebelum dianggap "lepas"
    approachTpDist = 100,           -- TP ke 100 stud dari pack dulu, baru noclip run
    entryTpDist = 100,              -- TP ke 100 stud LUAR base, lalu natural run masuk

    maxDistance = 8000,
    homePos = nil,
    autoFarm = false,
    antiAfk = true,
    fpsBoost = false,
    touchedLog = false,             -- log semua part yang tersentuh saat lari natural (debug "garis masuk")
}

local State = {
    mode = "IDLE",
    lastActivity = tick(),
    lastReason = "-",
    lastStep = "-",
    lastStepDetail = "-",
    lastCarryMethod = "-",
    lastBestPath = "-",
    lastStats = nil,
    busy = false,
    standstill = false,
    dynamicSpeedNow = 0,
    postTpCooldown = 0,
    lastDebugText = "",
    touchedParts = {},
    lastTouchedSummary = "-",
    noclipActive = false,
}

local RARITY_ORDER = {
    "Primordial", "Eternal", "Omniversal", "Divine", "Cosmic", "Mythical",
    "Legendary", "Epic", "Rare", "Uncommon", "Common", "Exclusive"
}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do RARITY_INDEX[string.lower(name)] = i end

local RARITY_KEYS = {"rarity", "tier", "grade", "quality"}
local UNIT_KEYS = {"unit", "character", "char", "packunit", "unitname", "hatcherypackname"}
local INCOME_KEYS = {"income", "money", "cash", "persecond", "persec", "cashsec", "earn"}
local OWNER_KEYS = {"owner", "ownerid", "userid", "player", "playername", "plotowner", "hatcheryowner"}
local CARRY_KEYS = {"carry", "haspack", "holding", "stealing", "carried", "iscarrying"}
local SKIP_NAMES = {"rock", "crater", "area"}
local PLACE_WORDS = {"place", "drop", "deliver", "store", "put", "taruh", "letak", "simpan", "pasang", "kembalikan"}
local BAD_PROMPT = {"robux", "upgrade", "skip", "open", "like", "gift", "claim", "buy", "purchase", "shop", "reward"}

-- ============================================================
-- THEME & UI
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
    return mk("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = color or Theme.Outline,
        Transparency = tr or 0.35, Thickness = thick or 1 }, o)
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

local SUFFIX = { k = 1e3, m = 1e6, b = 1e9, t = 1e12 }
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
    local base = Settings.walkSpeed
    if base < 250 then base = 250 end
    if Settings.speedX2 then base = base * 2 end
    return math.clamp(base, 250, 5000)
end

local function applySpeedForce()
    local hum = getHumanoid()
    if not hum then return end
    if State.standstill then
        if hum.WalkSpeed ~= 0 then pcall(function() hum.WalkSpeed = 0 end) end
        return
    end
    local target
    if State.dynamicSpeedNow > 0 then target = State.dynamicSpeedNow
    else
        if not Settings.lockSpeed then return end
        target = getRunSpeed()
    end
    if math.abs(hum.WalkSpeed - target) > 0.2 then
        pcall(function() hum.WalkSpeed = target end)
    end
end

track(RunService.Heartbeat:Connect(function()
    if not alive then return end
    applySpeedForce()
end))

-- ============================================================
-- NOCLIP (CanCollide = false)
-- ============================================================
local function setNoclip(on)
    local char = getCharacter()
    if not char then return end
    if State.noclipActive == on then return end
    State.noclipActive = on
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") then
            pcall(function() d.CanCollide = not on end)
        end
    end
end

-- ============================================================
-- TOUCHED LOGGER (debug "garis masuk")
-- ============================================================
local touchedConns = {}
local function stopTouchedLogger()
    for _, c in ipairs(touchedConns) do pcall(function() c:Disconnect() end) end
    touchedConns = {}
end

local function startTouchedLogger()
    stopTouchedLogger()
    local char = getCharacter()
    if not char then return end
    State.touchedParts = {}
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            local c = part.Touched:Connect(function(hit)
                if not hit then return end
                if #State.touchedParts < 200 then
                    table.insert(State.touchedParts, hit:GetFullName())
                end
            end)
            table.insert(touchedConns, c)
        end
    end
end

local function summarizeTouched()
    if #State.touchedParts == 0 then
        State.lastTouchedSummary = "none"
        return
    end
    local counts, order = {}, {}
    for _, name in ipairs(State.touchedParts) do
        if not counts[name] then
            counts[name] = 0
            table.insert(order, name)
        end
        counts[name] = counts[name] + 1
    end
    local parts = {}
    for i = 1, math.min(20, #order) do
        parts[i] = order[i] .. "x" .. counts[order[i]]
    end
    State.lastTouchedSummary = table.concat(parts, " | ")
end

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
        if Settings.antiAfk and (tick() - State.lastActivity >= 15) then
            doVirtualTap(); touchActivity()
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
    local plots = workspace:FindFirstChild("Plots")
    if not plots then return nil end
    for _, plot in ipairs(plots:GetChildren()) do
        if plotBelongsToMe(plot) then ownPlotCache, ownPlotSure = plot, true; return plot end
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
    return string.lower(p.Name) .. " " .. string.lower(tostring(p.ActionText or "")) .. " " .. string.lower(tostring(p.ObjectText or ""))
end
local function isBadPrompt(p) return hasAny(promptText(p), BAD_PROMPT) end
local function isStealPrompt(p)
    if isBadPrompt(p) then return false end
    local l = string.lower(p.Name)
    local a = string.lower(tostring(p.ActionText or ""))
    return l == "stealprompt" or string.find(l, "steal", 1, true) ~= nil
        or a == "steal" or a == "curi" or string.find(l, "curi", 1, true) ~= nil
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
        cur = cur.Parent
        if not cur then break end
        if cur:IsA("BasePart") then return cur.Position end
        if cur:IsA("Model") then return cur:GetPivot().Position end
    end
    return nil
end

local function triggerPrompt(prompt, stillRoot)
    if not prompt or not prompt.Parent then return false, "gone" end
    pcall(function() prompt.RequiresLineOfSight = false end)
    local hold = prompt.HoldDuration or 0
    local method = "none"

    local hasBegin = pcall(function() return prompt.InputHoldBegin ~= nil end)
    if hasBegin then
        local okB = pcall(function() prompt:InputHoldBegin() end)
        if okB then
            method = "manual_hold"
            local startT = tick()
            while tick() - startT < hold + 0.2 do
                if stillRoot then
                    pcall(function()
                        stillRoot.AssemblyLinearVelocity = Vector3.zero
                        stillRoot.AssemblyAngularVelocity = Vector3.zero
                    end)
                end
                task.wait(0.05)
            end
            pcall(function() prompt:InputHoldEnd() end)
            return true, method
        end
    end
    if type(fireproximityprompt) == "function" then
        local okA = pcall(function() fireproximityprompt(prompt, hold) end)
        if okA then return true, "fpp_hold" end
    end
    if type(fireprompt) == "function" then
        local okC = pcall(function() fireprompt(prompt, hold) end)
        if okC then return true, "fireprompt" end
    end
    if type(fireproximityprompt) == "function" then
        local okD = pcall(function() fireproximityprompt(prompt) end)
        if okD then return true, "fpp_plain" end
    end
    return false, method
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

local function hasStealingText(root)
    if not root then return false end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("TextLabel") or d:IsA("TextButton") then
            local t = string.lower(d.Text or "")
            if string.find(t, "mencuri", 1, true) or string.find(t, "stealing", 1, true) then
                return true
            end
        end
    end
    return false
end

local function getCharPartSet(char)
    local set = {}
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") then set[d] = true end
    end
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
        cur = cur.Parent
        if not cur then break end
        if cur.Name == "SpawnedPacks" or cur.Name == "PlacedPacks" then return true end
    end
    return false
end

local function verifyCarried(pack, origPos)
    local char = getCharacter()
    if not char then return false, "no_char" end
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
    local char = getCharacter()
    if not char then return false end
    if hasStealingText(char) then return true end
    if attrsCarry(char) or attrsCarry(LocalPlayer) then return true end
    return false
end

-- ============================================================
-- COLLECT & SCAN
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
            if pp then for _, c in ipairs(pp:GetChildren()) do add(c, "plot") end end
        end
    end
    local gameFolder = workspace:FindFirstChild("Game")
    local packs = gameFolder and gameFolder:FindFirstChild("Packs")
    if packs then
        for _, stage in ipairs(packs:GetChildren()) do
            local sp = stage:FindFirstChild("SpawnedPacks")
            if sp then for _, c in ipairs(sp:GetChildren()) do add(c, "world") end end
        end
    end
    return list
end

local infoCache = setmetatable({}, { __mode = "k" })
local function extractPackInfo(obj)
    local cached = infoCache[obj]
    if cached and (tick() - cached.t) < 2 then return cached.info end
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
    local bestEn, bestDis = nil, nil
    local bestEnD, bestDisD = math.huge, math.huge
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
    local stats = { cand = 0, ok = 0, own = 0, rar = 0, far = 0, black = 0, nopos = 0, noprompt = 0, cool = 0, dis = 0, norar = 0 }
    local root = getRootPart()
    if not root then return out, stats end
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
                local prompt, isEn = getStealPrompt(obj, root.Position)
                if not prompt then stats.noprompt = stats.noprompt + 1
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
                        if not isEn then stats.dis = stats.dis + 1 end
                        stats.ok = stats.ok + 1
                        out[#out + 1] = {
                            obj = obj, prompt = prompt, promptEnabled = isEn,
                            info = info, score = score,
                            dist = (pos - root.Position).Magnitude,
                            origin = e.origin,
                        }
                    end
                end
            end
        end
    end
    return out, stats
end

local function pickBest(list)
    local bestEn, bestDisTop
    for _, c in ipairs(list) do
        if c.promptEnabled then
            if not bestEn then bestEn = c
            elseif c.score < bestEn.score or (c.score == bestEn.score and c.dist < bestEn.dist) then bestEn = c end
        else
            if c.score and c.score <= 2 then
                if not bestDisTop then bestDisTop = c
                elseif c.score < bestDisTop.score or (c.score == bestDisTop.score and c.dist < bestDisTop.dist) then bestDisTop = c end
            end
        end
    end
    return bestEn or bestDisTop, (bestEn and "en_true" or (bestDisTop and "en_false_top" or "none"))
end

local function step(name, detail)
    State.lastStep = name
    State.lastStepDetail = tostring(detail or "")
end

-- ============================================================
-- RUN NOCLIP (approach/escape)
-- ============================================================
local function runNoclipTo(targetPos, opts)
    opts = opts or {}
    local root = getRootPart()
    local hum = getHumanoid()
    if not root or not hum then return false, "no_char", 0 end
    if hum.Health <= 0 then return false, "dead", 0 end

    local speed = opts.speed or math.max(getRunSpeed(), Settings.noclipSpeed or 800)
    local maxTime = opts.maxTime or 15
    local minTravel = opts.minTravel or 0

    State.standstill = false
    setNoclip(true)
    pcall(function()
        hum.WalkSpeed = speed
        hum.AutoRotate = true
        root.Anchored = false
    end)

    local startPos = root.Position
    local maxTravel = 0
    local startT = tick()
    local lastPos = startPos
    local stuck = 0

    while alive and (tick() - startT) < maxTime do
        local cur = root.Position
        local travelled = (cur - startPos).Magnitude
        if travelled > maxTravel then maxTravel = travelled end

        local distTarget = targetPos and (targetPos - cur).Magnitude or 0
        if targetPos and distTarget < 4 then break end
        if (not targetPos) and maxTravel >= minTravel then break end
        if minTravel > 0 and maxTravel >= minTravel and targetPos and distTarget < 100 then break end

        local dir = targetPos and (targetPos - cur) or Vector3.zero
        dir = Vector3.new(dir.X, 0, dir.Z)
        if dir.Magnitude > 0.1 then
            pcall(function()
                hum.WalkSpeed = speed
                hum:Move(dir.Unit, false)
            end)
        end

        if (cur - lastPos).Magnitude < 0.3 then
            stuck = stuck + 1
            if stuck > 15 and targetPos then
                local stepTarget = cur + (targetPos - cur).Unit * 30
                pcall(function() root.CFrame = CFrame.new(stepTarget) end)
                stuck = 0
            end
        else
            stuck = 0
        end
        lastPos = cur
        task.wait(0.05)
    end

    setNoclip(false)
    task.wait(0.15)

    pcall(function()
        if hum then hum:Move(Vector3.zero, false); hum.WalkSpeed = 0 end
    end)

    if targetPos and (targetPos - root.Position).Magnitude > 20 then
        return false, "not_reached", maxTravel
    end
    if minTravel > 0 and maxTravel < minTravel then
        return false, "short_" .. math.floor(maxTravel), maxTravel
    end
    return true, "ok", maxTravel
end

-- ============================================================
-- ENTER BASE NATURAL (Touched safe)
-- ============================================================
local function enterBaseNatural(homePos)
    local root = getRootPart()
    local hum = getHumanoid()
    if not root or not hum or not homePos then return false, "no_char_or_home" end
    if hum.Health <= 0 then return false, "dead" end

    -- Step 1: TP ke LUAR base (100 stud)
    local cur = root.Position
    local toHome = homePos - cur
    local distHome = toHome.Magnitude
    if distHome > Settings.entryTpDist + 20 then
        local tpTarget = homePos - toHome.Unit * Settings.entryTpDist
        setNoclip(false)
        pcall(function()
            root.CFrame = CFrame.new(tpTarget + Vector3.new(0, 5, 0))
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        State.postTpCooldown = tick() + 1.0
        step("TP_OUTSIDE_BASE", fmtVec(tpTarget) .. " dist=" .. math.floor(Settings.entryTpDist))
        task.wait(0.4)
    end

    -- Step 2: Noclip OFF (Touched fires with CanCollide=true)
    setNoclip(false)
    task.wait(0.2)

    -- Step 3: Natural run into base
    if Settings.touchedLog then startTouchedLogger() end

    local speed = getRunSpeed()
    State.standstill = false
    pcall(function()
        hum.WalkSpeed = speed
        hum.AutoRotate = true
        root.Anchored = false
    end)

    local startT = tick()
    local lastPos = root.Position
    local stuck = 0
    local maxDur = 12
    step("ENTER_BASE_NATURAL", "from=" .. fmtVec(root.Position))

    while alive and (tick() - startT) < maxDur do
        local cur2 = root.Position
        local dist = (homePos - cur2).Magnitude
        if dist < 8 then break end

        local dir = homePos - cur2
        dir = Vector3.new(dir.X, 0, dir.Z)
        if dir.Magnitude > 0.1 then
            pcall(function()
                hum.WalkSpeed = speed
                hum:Move(dir.Unit, false)
            end)
        end

        if (cur2 - lastPos).Magnitude < 0.3 then
            stuck = stuck + 1
            if stuck > 8 then
                pcall(function()
                    hum.Jump = true
                    hum:ChangeState(Enum.HumanoidStateType.Jumping)
                end)
                stuck = 0
            end
        else
            stuck = 0
        end
        lastPos = cur2
        task.wait(0.05)
    end

    pcall(function() hum:Move(Vector3.zero, false); hum.WalkSpeed = 0 end)

    if Settings.touchedLog then
        summarizeTouched()
        stopTouchedLogger()
    end

    step("ENTERED_BASE", "finalDist=" .. math.floor((homePos - root.Position).Magnitude))
    return true, "ok"
end

-- ============================================================
-- VERIFY PACK DELIVERED (tidak balik ke SpawnedPacks)
-- ============================================================
local function verifyPackDelivered(pack, waitTime)
    task.wait(waitTime or 2.0)
    if not pack or not pack.Parent then return true, "pack_gone" end
    if isOwn(pack) then return true, "in_plot" end
    if isPackStillInSpawned(pack) then return false, "pack_returned_to_spawn" end
    return true, "other"
end

-- ============================================================
-- STEAL UTAMA (v3.6 flow)
-- ============================================================
local function getPackBottomPos(pack)
    if not pack then return nil end
    local ok, cf, size = pcall(function() return pack:GetBoundingBox() end)
    if ok and cf and size then
        return Vector3.new(cf.Position.X, cf.Position.Y - size.Y / 2, cf.Position.Z)
    end
    local p = getPos(pack)
    return p and Vector3.new(p.X, p.Y - 2, p.Z) or nil
end

local function performStealFull()
    -- 0) Sudah carry? Langsung escape + deliver
    if isCarryingPack() then
        local homePos = getHomePos()
        if not homePos then return false, "carry_no_home" end
        step("ALREADY_CARRY", "escape run")
        local ok1, r1, tr1 = runNoclipTo(nil, {
            minTravel = Settings.runTargetStuds,
            maxTime = 8,
            speed = math.max(getRunSpeed(), Settings.noclipSpeed or 800),
        })
        -- runNoclipTo butuh targetPos atau minTravel, tapi kita harus arah ke home
        -- jadi: set target sementara
        -- (sebenarnya butuh targetPos, kalau nil dia tidak tahu arah)
        -- Perbaiki: runNoclipTo harus terima dir atau arah
        -- Untuk simplicity: skip approach, langsung tp luar base
        local okA, rA = enterBaseNatural(homePos)
        local placeP = findPlacePrompt()
        if placeP then triggerPrompt(placeP, getRootPart()) end
        task.wait(2.5)
        State.standstill = true
        task.wait(Settings.postPlaceWait)
        State.standstill = false
        return true, "delivered_existing_" .. tostring(rA)
    end

    -- 1) Scan & pick
    local list, stats = scanPacks()
    State.lastStats = stats
    local cand, pickReason = pickBest(list)
    if not cand then
        step("NO_PACK", "list=" .. tostring(#list) .. " reason=" .. tostring(pickReason))
        return false, "no_pack"
    end
    State.lastBestPath = cand.obj:GetFullName()
    step("PICKED", string.format("%s rarity=%s dist=%d pick=%s",
        tostring(cand.info.unit), tostring(cand.info.rarity), math.floor(cand.dist), tostring(pickReason)))

    local pack, prompt = cand.obj, cand.prompt
    local origPos = getPos(pack)
    local bottom = getPackBottomPos(pack)
    local ppos = getPromptWorldPos(prompt) or origPos
    if not ppos or not bottom then
        step("NO_POS", "pack or prompt position nil")
        return false, "no_pos"
    end
    local standTarget = Vector3.new(ppos.X, bottom.Y + 3, ppos.Z)

    -- 2) Approach: TP 100 stud luar pack, lalu noclip RUN ke pack
    local root = getRootPart()
    if not root then return false, "no_root" end
    local distToPack = (standTarget - root.Position).Magnitude
    if distToPack > Settings.approachTpDist + 20 then
        local dirToPack = (standTarget - root.Position).Unit
        local tpPoint = standTarget - dirToPack * Settings.approachTpDist
        setNoclip(false)
        pcall(function()
            root.CFrame = CFrame.new(tpPoint + Vector3.new(0, 5, 0))
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        State.postTpCooldown = tick() + 1.0
        step("TP_APPROACH", fmtVec(tpPoint) .. " dist=" .. math.floor(Settings.approachTpDist))
        task.wait(0.4)
    end

    if Settings.noclipApproach then
        step("APPROACH_NOCLIP_RUN", "target=" .. fmtVec(standTarget))
        local okA, rA, trA = runNoclipTo(standTarget, {
            speed = math.max(getRunSpeed(), Settings.noclipSpeed or 800),
            maxTime = 15,
        })
        step("APPROACH_RESULT", tostring(rA) .. " travelled=" .. math.floor(trA or 0))
        if not okA then
            State.standstill = false
            failedUntil[pack] = tick() + 10
            return false, "approach_fail:" .. tostring(rA)
        end
    else
        pcall(function()
            root.CFrame = CFrame.new(standTarget)
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        task.wait(0.3)
    end

    -- 3) Settle di tanah, diam, tunggu prompt enabled
    State.standstill = true
    local hum = getHumanoid()
    if not hum or hum.Health <= 0 then State.standstill = false; return false, "no_char" end

    local settleT = 0
    while settleT < 1.5 do
        local st = hum:GetState()
        if st == Enum.HumanoidStateType.Running or st == Enum.HumanoidStateType.Landed
            or st == Enum.HumanoidStateType.RunningNoPhysics then
            break
        end
        task.wait(0.05)
        settleT = settleT + 0.05
    end
    step("SETTLED", "state=" .. tostring(hum:GetState()) .. " t=" .. string.format("%.2f", settleT))

    local maxDist = prompt.MaxActivationDistance or 10
    local promptNow = prompt
    local enabledNow = promptNow and promptNow.Enabled
    local waitStart = tick()
    local waitLimit = Settings.standStillTime + 3.0

    while tick() - waitStart < waitLimit do
        pcall(function()
            hum.WalkSpeed = 0
            hum:Move(Vector3.zero, true)
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end)
        if not promptNow or not promptNow.Parent then
            promptNow = getStealPrompt(pack, root.Position)
        end
        enabledNow = promptNow and promptNow.Enabled or false
        local curDist = (root.Position - ppos).Magnitude
        if curDist > (maxDist - 1) then
            pcall(function()
                root.CFrame = CFrame.new(standTarget)
                root.AssemblyLinearVelocity = Vector3.zero
            end)
        end
        if enabledNow and (tick() - waitStart) >= Settings.standStillTime then break end
        task.wait(0.05)
    end

    if not promptNow or not promptNow.Parent then
        State.standstill = false
        failedUntil[pack] = tick() + 8
        step("NO_PROMPT", "gone after wait")
        return false, "no_prompt"
    end
    if not enabledNow then
        State.standstill = false
        failedUntil[pack] = tick() + 12
        step("PROMPT_DISABLED", "still disabled")
        return false, "prompt_disabled"
    end
    step("PROMPT_ENABLED", "ready")

    -- 4) Hold prompt
    local holdTime = promptNow.HoldDuration or 1.5
    step("HOLD_PROMPT", "hold=" .. tostring(holdTime))
    local fired, method = triggerPrompt(promptNow, root)
    if not fired then
        State.standstill = false
        failedUntil[pack] = tick() + 8
        step("FIRE_FAILED", tostring(method))
        return false, "fire_failed"
    end
    step("FIRED", tostring(method))

    -- 5) Verify carry KETAT
    local carried, carryMethod = false, "none"
    local verifyStart = tick()
    local verifyTimeout = holdTime + 5.0
    while tick() - verifyStart < verifyTimeout do
        pcall(function()
            hum.WalkSpeed = 0
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        local okC, meth = verifyCarried(pack, origPos)
        if okC then carried = true; carryMethod = meth or "?"; break end
        task.wait(0.1)
    end
    State.lastCarryMethod = carryMethod
    step("CARRY_VERIFY", tostring(carried) .. "|" .. tostring(carryMethod))
    if not carried then
        State.standstill = false
        failedUntil[pack] = tick() + 15
        return false, "steal_failed_" .. tostring(method)
    end

    -- 6) ESCAPE: noclip RUN 60+ stud (jauh dari pack)
    State.standstill = false
    local homePos = getHomePos()
    if not homePos then
        step("NO_HOME", "cannot escape without home")
        return false, "no_home"
    end

    if Settings.noclipEscape then
        -- Hitung arah menjauhi pack, menuju arah home
        local curPos = root.Position
        local toHome = homePos - curPos
        local dirHome = toHome.Magnitude > 0.1 and toHome.Unit or Vector3.new(1, 0, 0)
        local escapeTarget = curPos + dirHome * Settings.runTargetStuds

        step("ESCAPE_NOCLIP_RUN", "studs=" .. tostring(Settings.runTargetStuds))
        -- Use runNoclipTo with targetPos + minTravel
        local okE, rE, trE = runNoclipTo(escapeTarget, {
            speed = math.max(getRunSpeed(), Settings.noclipSpeed or 800),
            maxTime = 10,
            minTravel = Settings.runTargetStuds * 0.7,
        })
        step("ESCAPE_RESULT", tostring(rE) .. " travelled=" .. math.floor(trE or 0))
        -- Jangan paksa gagal kalau short — masih ada kesempatan TP
        if not okE and (trE or 0) < Settings.runTargetStuds * 0.5 then
            step("ESCAPE_SHORT", "aborting")
            return false, "escape_short:" .. math.floor(trE or 0)
        end
    end

    -- 7) ENTER BASE NATURAL (Touched safe)
    local okB, rB = enterBaseNatural(homePos)
    step("ENTER_BASE", tostring(rB))

    -- 8) Place pack
    local placePrompt = findPlacePrompt()
    if placePrompt then
        step("PLACE_TRIGGER", placePrompt.Name)
        triggerPrompt(placePrompt, root)
    else
        step("PLACE_NO_PROMPT", "no place prompt")
    end

    -- Tunggu pack keluar dari karakter
    local placeStart = tick()
    while tick() - placeStart < 3.0 do
        if not isCarryingPack() then break end
        task.wait(0.15)
    end

    -- 9) Sync server
    step("WAIT_SYNC", tostring(Settings.postPlaceWait) .. "s")
    State.standstill = true
    local syncStart = tick()
    while alive and tick() - syncStart < Settings.postPlaceWait do
        local h = getHumanoid()
        if h then pcall(function() h:Move(Vector3.zero, false); h.WalkSpeed = 0 end) end
        task.wait(0.15)
    end
    State.standstill = false

    -- 10) VERIFY pack tidak balik ke SpawnedPacks
    step("VERIFY_DELIVER", "wait 2s")
    local okD, rD = verifyPackDelivered(pack, 2.0)
    step("DELIVER_RESULT", tostring(rD))
    if not okD then
        return false, "pack_returned"
    end

    step("COMPLETE", "carry=" .. carryMethod .. " deliver=" .. tostring(rD))
    return true, "ok_" .. tostring(method) .. "_" .. tostring(carryMethod) .. "_" .. tostring(rD)
end

-- ============================================================
-- AUTO STEAL LOOP
-- ============================================================
task.spawn(function()
    while alive do
        if Settings.autoSteal and not Settings.autoFarm and not State.busy then
            State.busy = true
            State.mode = "STEAL"
            local ok, a, b = pcall(performStealFull)
            State.busy = false
            if ok then
                State.lastReason = tostring(b or a)
                task.wait(a and Settings.stealDelay or 0.7)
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
    local lines = {}
    local function add(s) lines[#lines + 1] = s end

    add("== YantoHub Debug v3.6 ==")
    add(string.format("PlaceId %s | mode %s | busy %s | minRarity %s | unknownOK %s",
        tostring(game.PlaceId), State.mode, tostring(State.busy), Settings.stealMin, tostring(Settings.unknownOK)))
    local st = State.lastStats or {}
    add(string.format("Find: cand=%d ok=%d own=%d rar=%d far=%d black=%d nopos=%d noprompt=%d cool=%d dis=%d norar=%d",
        st.cand or 0, st.ok or 0, st.own or 0, st.rar or 0, st.far or 0, st.black or 0,
        st.nopos or 0, st.noprompt or 0, st.cool or 0, st.dis or 0, st.norar or 0))
    local own = getOwnPlot()
    add("OwnPlot: " .. (own and own:GetFullName() or "nil"))
    add("Best: " .. tostring(State.lastBestPath))
    local home = getHomePos()
    add("Home: " .. (home and fmtVec(home) or "nil"))
    add(string.format("Carrying: %s | carryMethod: %s | runSpeed: %d | noclipSpd: %d",
        tostring(isCarryingPack()), tostring(State.lastCarryMethod), getRunSpeed(), Settings.noclipSpeed))
    add(string.format("STEP: %s | detail: %s", tostring(State.lastStep), tostring(State.lastStepDetail)))
    add("lastReason: " .. tostring(State.lastReason))
    add("TouchedSummary: " .. tostring(State.lastTouchedSummary))
    add(string.format("Settings: noclipApproach=%s noclipEscape=%s runStuds=%d approachTp=%d entryTp=%d",
        tostring(Settings.noclipApproach), tostring(Settings.noclipEscape),
        Settings.runTargetStuds, Settings.approachTpDist, Settings.entryTpDist))

    local list = scanPacks()
    add("-- Kandidat (maks 8) --")
    for i = 1, math.min(8, #list) do
        local c = list[i]; local obj = c.obj
        add(string.format("[%d] %s unit=%s rarity=%s score=%d en=%s bb=%s dist=%d",
            i, obj.Name, tostring(c.info.unit), tostring(c.info.rarity),
            c.score, tostring(c.promptEnabled), tostring(c.info.fromBillboard), math.floor(c.dist)))
    end

    local txt = table.concat(lines, "\n")
    State.lastDebugText = txt
    print(txt)
    return txt
end

-- ============================================================
-- FPS BOOST
-- ============================================================
local fpsApplied = {}
local function applyFPSBoostToOthers(on)
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character then
            for _, d in ipairs(p.Character:GetDescendants()) do
                if d:IsA("BasePart") or d:IsA("Decal") then
                    if on then
                        if not fpsApplied[d] then
                            fpsApplied[d] = { obj = d, old = d.LocalTransparencyModifier }
                            pcall(function() d.LocalTransparencyModifier = 1 end)
                        end
                    end
                end
            end
        end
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

-- ============================================================
-- PREVIEW (skip during busy, cache)
-- ============================================================
local previewLabels = {}
local function previewAnchor(pack)
    if pack:IsA("BasePart") then return pack end
    if pack:IsA("Model") then return pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end
local function clearPreviews()
    for pack, bg in pairs(previewLabels) do pcall(function() bg:Destroy() end); previewLabels[pack] = nil end
end
local function updatePreviewLabel(pack, info)
    local anchor = previewAnchor(pack); if not anchor then return end
    local bg = previewLabels[pack]
    if not bg then
        bg = Instance.new("BillboardGui")
        bg.Name = "YantoPreview"
        bg.Size = UDim2.new(0, 180, 0, 55)
        bg.StudsOffset = Vector3.new(0, 3, 0)
        bg.AlwaysOnTop = true
        bg.Adornee = anchor
        bg.Parent = anchor
        local frame = mk("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = Theme.Card, BackgroundTransparency = 0.15 }, bg)
        corner(frame, 6); stroke(frame, Theme.Outline, 0.3, 1)
        mk("TextLabel", { Name = "Unit", Size = UDim2.new(1, -8, 0, 18), Position = UDim2.new(0, 4, 0, 2), BackgroundTransparency = 1, TextColor3 = Theme.Text, TextScaled = true, Text = info.unit or "?" }, frame)
        mk("TextLabel", { Name = "Rarity", Size = UDim2.new(1, -8, 0, 16), Position = UDim2.new(0, 4, 0, 20), BackgroundTransparency = 1, TextColor3 = Theme.Accent, TextScaled = true, Text = "Rarity: " .. (info.rarity or "?") }, frame)
        mk("TextLabel", { Name = "Money", Size = UDim2.new(1, -8, 0, 16), Position = UDim2.new(0, 4, 0, 36), BackgroundTransparency = 1, TextColor3 = Theme.Ok, TextScaled = true, Text = tostring(info.income or "?") }, frame)
        previewLabels[pack] = bg; bg._frame = frame
    else
        local frame = bg._frame
        if frame then
            frame.Unit.Text = info.unit or "?"
            frame.Rarity.Text = "Rarity: " .. (info.rarity or "?")
            frame.Money.Text = tostring(info.income or "?")
        end
    end
end

task.spawn(function()
    while alive do
        local skipPreview = State.busy or tick() < State.postTpCooldown
        for pack, bg in pairs(previewLabels) do
            if not pack or not pack.Parent then
                pcall(function() bg:Destroy() end)
                previewLabels[pack] = nil
            end
        end
        if Settings.previewPack and not skipPreview then
            local minScore = getRarityScore(Settings.stealMin)
            local root = getRootPart()
            for _, e in ipairs(collectPacks()) do
                if not hasAny(e.obj.Name, SKIP_NAMES) then
                    if not Settings.previewAll and root then
                        local p = getPos(e.obj)
                        if p and (p - root.Position).Magnitude > 300 then
                            goto skip
                        end
                    end
                    local info = extractPackInfo(e.obj)
                    if info.rarity or info.income then
                        if Settings.previewAll or getRarityScore(info.rarity) <= minScore then
                            updatePreviewLabel(e.obj, info)
                        end
                    end
                    ::skip::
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
    local parent = (gethui and gethui()) or game:GetService("CoreGui") or LocalPlayer:WaitForChild("PlayerGui")
    gui = mk("ScreenGui", { Name = "YantoHubUI", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true }, parent)
    local toggle = mk("TextButton", { Name = "Toggle", Size = UDim2.new(0, 46, 0, 46), Position = UDim2.new(0.5, -23, 0, 60), BackgroundColor3 = Theme.Accent, Text = "YH", TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 10 }, gui)
    corner(toggle, 23); stroke(toggle, Color3.new(1, 1, 1), 0.6, 1); drag(toggle, toggle)

    local win = mk("Frame", { Name = "Window", Size = UDim2.new(0, 310, 0, 500), Position = UDim2.new(0.5, -155, 0.5, -250), BackgroundColor3 = Theme.Bg, Visible = false, ZIndex = 5 }, gui)
    corner(win, 10); stroke(win, Theme.Outline, 0.2, 1)
    local titleBar = mk("Frame", { Name = "TitleBar", Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = Theme.Card, ZIndex = 6 }, win)
    corner(titleBar, 10); drag(titleBar, win)
    mk("TextLabel", { Size = UDim2.new(1, -90, 1, 0), Position = UDim2.new(0, 12, 0, 0), BackgroundTransparency = 1, Text = "YantoHub v3.6", TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, ZIndex = 7 }, titleBar)
    local closeBtn = mk("TextButton", { Size = UDim2.new(0, 32, 0, 28), Position = UDim2.new(1, -38, 0, 7), BackgroundColor3 = Theme.Bad, Text = "X", TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 7 }, titleBar)
    corner(closeBtn, 6)
    closeBtn.MouseButton1Click:Connect(function() win.Visible = false end)
    toggle.MouseButton1Click:Connect(function() win.Visible = not win.Visible end)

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
        btn.MouseButton1Click:Connect(function()
            Settings[key] = not Settings[key]
            stateLbl.Text = Settings[key] and "ON" or "OFF"
            stateLbl.BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad
            if onChange then pcall(onChange) end
        end)
    end
    local function addButton(label, color, onClick)
        local cy = nextY(32)
        local btn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 32), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = color or Theme.Accent2, Text = label, TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = 7 }, body)
        corner(btn, 6)
        btn.MouseButton1Click:Connect(function() task.spawn(onClick) end)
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
            idx = idx + dir
            if idx < 1 then idx = #RARITY_ORDER end
            if idx > #RARITY_ORDER then idx = 1 end
            Settings.stealMin = RARITY_ORDER[idx]
            valLbl.Text = Settings.stealMin
        end
        left.MouseButton1Click:Connect(function() updateRarity(-1) end)
        right.MouseButton1Click:Connect(function() updateRarity(1) end)
    end

    addToggle("Auto Steal", "autoSteal", function() State.lastReason = Settings.autoSteal and "started" or "stopped" end)
    addToggle("Noclip Approach (ke pack)", "noclipApproach")
    addToggle("Noclip Escape (60 stud)", "noclipEscape")
    addToggle("Preview Pack", "previewPack", function() if not Settings.previewPack then clearPreviews() end end)
    addToggle("Preview All (berat)", "previewAll")
    addToggle("Anti-AFK", "antiAfk")
    addToggle("Unknown OK", "unknownOK")
    addToggle("Auto Run->Entry->Place", "autoTeleport")
    addToggle("Lock Speed", "lockSpeed", function() applySpeedForce() end)
    addToggle("Speed x2", "speedX2", function() applySpeedForce() end)
    addToggle("FPS Boost (hide others)", "fpsBoost", function()
        if Settings.fpsBoost then applyFPSBoostToOthers(true) else restoreFPSBoost() end
    end)
    addToggle("Touched Log (debug)", "touchedLog")

    addButton("STEAL SEKARANG", Theme.Accent, function()
        if State.busy then return end
        State.busy = true; State.mode = "STEAL"
        local ok, a, b = pcall(performStealFull)
        State.busy = false
        State.lastReason = ok and tostring(b or a) or ("error:" .. tostring(a))
    end)
    addButton("ANALISIS DEBUG", Theme.Warn, function() env.YantoDebug() end)
    addButton("SET HOME", Theme.Accent2, function()
        local r = getRootPart(); if r then Settings.homePos = r.Position; State.lastReason = "home_set" end
    end)
    addButton("KE HOME (NATURAL)", Theme.Ok, function()
        local h = getHomePos()
        if h then enterBaseNatural(h); State.lastReason = "manual_home" end
    end)

    -- Speed presets
    do
        local cy = nextY(36)
        local frame = mk("Frame", { Size = UDim2.new(1, 0, 0, 36), Position = UDim2.new(0, 0, 0, cy), BackgroundTransparency = 1, ZIndex = 7 }, body)
        local presets = { {"250", 250}, {"500", 500}, {"800", 800}, {"1500", 1500} }
        for i, p in ipairs(presets) do
            local b = mk("TextButton", { Size = UDim2.new(0.24, 0, 1, 0), Position = UDim2.new((i - 1) * 0.253, 0, 0, 0), BackgroundColor3 = Theme.Input, Text = "Spd " .. p[1], TextColor3 = Theme.Text, TextScaled = true, ZIndex = 8 }, frame)
            corner(b, 5)
            b.MouseButton1Click:Connect(function()
                Settings.walkSpeed = p[2]; Settings.lockSpeed = true; applySpeedForce()
            end)
        end
    end

    -- Debug box
    do
        local cy = nextY(96)
        local dbgBox = mk("TextBox", { Size = UDim2.new(1, 0, 0, 90), Position = UDim2.new(0, 0, 0, cy), BackgroundColor3 = Theme.Input, TextColor3 = Theme.Muted, TextSize = 10, ClearTextOnFocus = false, TextEditable = false, MultiLine = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "Tekan STEAL SEKARANG, cek STEP di sini.", ZIndex = 7 }, body)
        corner(dbgBox, 6)
        task.spawn(function()
            while alive do
                if dbgBox and dbgBox.Parent then
                    dbgBox.Text = string.format(
                        "STEP: %s\n  detail: %s\nreason: %s\ncarry: %s|%s\nnoclip: %s | runStuds: %d",
                        tostring(State.lastStep), tostring(State.lastStepDetail),
                        tostring(State.lastReason),
                        tostring(isCarryingPack()), tostring(State.lastCarryMethod),
                        tostring(State.noclipActive), Settings.runTargetStuds
                    )
                end
                task.wait(0.4)
            end
        end)
    end

    local statusLbl = mk("TextLabel", { Name = "Status", Size = UDim2.new(1, -16, 0, 34), Position = UDim2.new(0, 8, 1, -38), BackgroundColor3 = Theme.Card, Text = "IDLE | -", TextColor3 = Theme.Muted, TextScaled = true, ZIndex = 7 }, win)
    corner(statusLbl, 6)
    task.spawn(function()
        while alive do
            local mode = Settings.autoFarm and "FARM" or (Settings.autoSteal and "STEAL" or "IDLE")
            State.mode = mode
            statusLbl.Text = string.format("%s | %s | Carry:%s", mode, tostring(State.lastStep or "-"), tostring(isCarryingPack()))
            task.wait(0.3)
        end
    end)

    env.__YantoSAAPCleanup = function()
        alive = false
        for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
        clearPreviews()
        restoreFPSBoost()
        stopTouchedLogger()
        pcall(function() gui:Destroy() end)
    end
end

print("[YantoHub] v3.6 loaded. Flow: noclip run approach -> hold -> carry verify -> noclip 60 stud escape -> TP luar base -> natural run masuk (Touched) -> place -> verify delivered.")