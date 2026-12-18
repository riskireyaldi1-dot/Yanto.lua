--[[ YantoHub v4.4.2 - Delta Compatible + Remote Spy
​FIX: sintaks aman & kompatibel Luau/Delta
​FIX: CarryAction & remote Remotes.Packs terdeteksi lebih baik
​FIX: keamanan standstill & WalkSpeed setelah cframeMoveTo
​NEW: Remote Spy (hookmetamethod namecall) untuk memantau remote yang dipanggil game
]]
​local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
​local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.__YantoSAAPCleanup then pcall(env.__YantoSAAPCleanup) end
​local alive = true
local connections = {}
local function track(c)
table.insert(connections, c)
return c
end
​print("[YantoHub] Loading v4.4.2 (Delta Safe + Remote Spy)...")
​-- ============================================================
-- SETTINGS & STATE
-- ============================================================
local Settings = {
walkSpeed = 250,
speedX2 = false,
lockSpeed = false,
maxScriptSpeed = 800,
previewPack = true,
previewAll = false,
autoSteal = false,
stealMin = "Mythical",
unknownOK = true,
rarityMode = "min",
autoTeleport = true,
stealDelay = 0.8,
standStillTime = 0.8,
postPlaceWait = 2.5,
finishDelay = 2.5,
placePromptTimeout = 6.0,
placeFinishTimeout = 5.0,
noclipApproach = true,
noclipEscape = true,
noclipSpeed = 600,
runTargetStuds = 60,
approachTpDist = 100,
entryTpDist = 100,
maxDistance = 15000,
homePos = nil,
autoFarm = false,
antiAfk = true,
fpsBoost = false,
touchedLog = false,
useDropPickup = false,
usePortalRoute = false,
portalSearchRadius = 600,
slowWalkSpeed = 80,
dropPickupTimeout = 8.0,
stepperSpeed = 2500,
stepperMaxStep = 250,
stepperInterval = 0.03,
useRemoteFarm = true,
autoOpen = false,
remoteFireCooldown = 0.25,
remoteStealMaxTime = 9.0,
remotePlaceMaxTime = 8.0,
remoteSpy = true,
spyPacksOnly = false,
}
​local State = {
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
lastGameWalkSpeed = 0,
nativeSpeedRaw = 0,
postTpCooldown = 0,
lastDebugText = "",
touchedParts = {},
lastTouchedSummary = "-",
noclipActive = false,
activeTargetPath = nil,
activeTargetUntil = 0,
lastFinishDelayApplied = 0,
lastRemoteFireAt = 0,
spyLogs = {},
spyStatus = "IDLE",
}
​local function step(name, detail)
State.lastStep = name
State.lastStepDetail = tostring(detail or "")
end
​local RARITY_ORDER = {
"Primordial","Eternal","Omniversal","Immortal","Divine","Cosmic",
"Mythical","Legendary","Epic","Rare","Uncommon","Common","Exclusive"
}
local RARITY_INDEX = {}
for i, name in ipairs(RARITY_ORDER) do
RARITY_INDEX[string.lower(name)] = i
end
​local RARITY_KEYS = {"rarity","tier","grade","quality"}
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
​local STEAL_REMOTE_HINTS = {"steal","curi","claim","grab","take","snatch","loot","pickuppack","takepack","stealpack","grabpack","carry"}
local PLACE_REMOTE_HINTS = {"place","drop","deliver","store","taruh","simpan","submit","finish","complete","putpack","placepack","deliverpack","carry"}
local OPEN_REMOTE_HINTS = {"open","hatch","unbox","buka","reveal","openpack"}
local SELL_REMOTE_HINTS = {"sell","jual","convert","sellall","sellunit"}
​-- ============================================================
-- REMOTE SPY (SAFE FOR DELTA)
-- ============================================================
local function serializeArg(val, depth)
depth = depth or 0
local t = typeof(val)
if t == "Instance" then
return val.Name .. " [" .. val.ClassName .. "]"
elseif t == "string" then
return string.format("%q", val)
elseif t == "number" or t == "boolean" then
return tostring(val)
elseif t == "Vector3" then
return string.format("V3(%.1f,%.1f,%.1f)", val.X, val.Y, val.Z)
elseif t == "CFrame" then
return string.format("CF(%.1f,%.1f,%.1f)", val.Position.X, val.Position.Y, val.Position.Z)
elseif t == "table" then
if depth >= 2 then return "{...}" end
local parts = {}
local count = 0
for k, v in pairs(val) do
count = count + 1
if count > 6 then
table.insert(parts, "...")
break
end
table.insert(parts, tostring(k) .. "=" .. serializeArg(v, depth + 1))
end
return "{" .. table.concat(parts, ", ") .. "}"
end
return t .. ":" .. tostring(val)
end
​local function recordSpyCall(remote, methodName, args)
if not alive or not Settings.remoteSpy then return end
if not remote then return end
local full = ""
pcall(function() full = remote:GetFullName() end)
if Settings.spyPacksOnly and not string.find(string.lower(full), "packs", 1, true) then
return
end
local argStrs = {}
for i = 1, #args do
table.insert(argStrs, "#" .. i .. ":" .. serializeArg(args[i], 0))
end
local entry = string.format("[%s] %s (%s) -> %s", os.date("%H:%M:%S"), remote.Name, methodName, #argStrs > 0 and table.concat(argStrs, ", ") or "<no args>")
table.insert(State.spyLogs, 1, entry)
if #State.spyLogs > 80 then
table.remove(State.spyLogs)
end
end
​local function setupRemoteSpy()
State.spyStatus = "UNAVAILABLE"
if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
State.spyStatus = "NO_HOOKMM"
return
end
local okHook, errHook = pcall(function()
local oldNamecall
oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
local method = getnamecallmethod()
if alive and Settings.remoteSpy and (method == "FireServer" or method == "InvokeServer") then
local fromScript = false
if type(checkcaller) == "function" then
pcall(function() fromScript = checkcaller() end)
end
if not fromScript and typeof(self) == "Instance" and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then
local packed = { ... }
task.defer(function()
recordSpyCall(self, method, packed)
end)
end
end
return oldNamecall(self, ...)
end)
env.__YantoSpyHooked = true
end)
if okHook then
State.spyStatus = "ACTIVE"
else
State.spyStatus = "ERR:" .. tostring(errHook)
end
end
​local function getSpyAnalysisText()
if #State.spyLogs == 0 then
return "Spy Status: " .. tostring(State.spyStatus) .. "\nBelum ada remote tertangkap. Lakukan aksi di game (steal/place/open) lalu cek lagi."
end
local counts = {}
for _, line in ipairs(State.spyLogs) do
local rName = line:match("%]%s+([^%s%(]+)") or "Unknown"
counts[rName] = (counts[rName] or 0) + 1
end
local topList = {}
for k, v in pairs(counts) do
table.insert(topList, k .. " (x" .. tostring(v) .. ")")
end
table.sort(topList)
local out = {
"== YantoHub Remote Spy Analysis ==",
"Status: " .. tostring(State.spyStatus) .. " | Total Log: " .. tostring(#State.spyLogs),
"Remote Terdeteksi: " .. (#topList > 0 and table.concat(topList, ", ") or "-"),
"-- Log Terbaru --",
}
for i = 1, math.min(25, #State.spyLogs) do
table.insert(out, State.spyLogs[i])
end
return table.concat(out, "\n")
end
​setupRemoteSpy()
​-- ============================================================
-- THEME & UI HELPER
-- ============================================================
local Theme = {
Bg = Color3.fromRGB(12,12,15),
Card = Color3.fromRGB(20,20,24),
Tile = Color3.fromRGB(30,30,36),
Input = Color3.fromRGB(24,24,28),
Accent = Color3.fromRGB(209,37,109),
Accent2 = Color3.fromRGB(120,80,255),
Outline = Color3.fromRGB(42,42,50),
Text = Color3.fromRGB(238,238,244),
Muted = Color3.fromRGB(140,140,152),
Ok = Color3.fromRGB(120,230,160),
Bad = Color3.fromRGB(255,100,110),
Warn = Color3.fromRGB(255,196,64),
}
​local function mk(class, props, parent)
local o = Instance.new(class)
for k, v in pairs(props or {}) do o[k] = v end
if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
if o:IsA("GuiButton") then o.AutoButtonColor = false end
if parent then o.Parent = parent end
return o
end
​local function corner(o, r)
return mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o)
end
​local function stroke(o, color, tr, thick)
return mk("UIStroke", {
ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
Color = color or Theme.Outline,
Transparency = tr or 0.35,
Thickness = thick or 1
}, o)
end
​local function drag(handle, target)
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
​-- ============================================================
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
​local SUFFIX = { k=1e3, m=1e6, b=1e9, t=1e12 }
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
​local function getRarityScore(str)
if not str then return 999 end
local l = string.lower(tostring(str))
if RARITY_INDEX[l] then return RARITY_INDEX[l] end
for i, name in ipairs(RARITY_ORDER) do
if string.find(l, string.lower(name), 1, true) then return i end
end
return 999
end
​local function rarityFromText(txt)
local l = " " .. string.lower(tostring(txt or "")) .. " "
for _, name in ipairs(RARITY_ORDER) do
if string.find(l, "%f[%a]" .. string.lower(name) .. "%f[%A]") then return name end
end
return nil
end
​local function getPos(inst)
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
​local function fmtVec(v)
return string.format("%.1f,%.1f,%.1f", v.X, v.Y, v.Z)
end
​-- ============================================================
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
​local function clampScriptSpeed(v)
local maxS = Settings.maxScriptSpeed or 800
if maxS < 250 then maxS = 250 end
return math.clamp(tonumber(v) or 250, 250, maxS)
end
​local function getRunSpeed()
local base = Settings.walkSpeed or 250
if Settings.speedX2 then base = base * 2 end
return clampScriptSpeed(base)
end
​local function applySpeedForce()
local hum = getHumanoid()
if not hum then return end
if State.standstill then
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
​track(RunService.Heartbeat:Connect(function()
if not alive then return end
applySpeedForce()
end))
​-- ============================================================
-- NOCLIP
-- ============================================================
local origCanCollide = setmetatable({}, { __mode = "k" })
local function setNoclip(on)
local char = getCharacter()
if not char then return end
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
​-- ============================================================
-- ANTI-AFK + TOUCHED LOG
-- ============================================================
local function touchActivity() State.lastActivity = tick() end
local function doVirtualTap()
pcall(function()
VirtualUser:CaptureController()
VirtualUser:ClickButton2(Vector2.new(0, 0))
end)
end
​track(LocalPlayer.Idled:Connect(function()
if Settings.antiAfk then doVirtualTap() end
end))
​task.spawn(function()
while alive do
if Settings.antiAfk and (tick() - State.lastActivity >= 15) then
doVirtualTap()
touchActivity()
end
task.wait(1)
end
end)
​track(UserInputService.InputBegan:Connect(function(_, gpe)
if not gpe then touchActivity() end
end))
​task.spawn(function()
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
​-- ============================================================
-- PLOT & CARRY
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
​local function plotBelongsToMe(plot)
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
​local ownPlotCache, ownPlotSure = nil, false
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
​local function isOwn(obj)
local own = getOwnPlot()
return own ~= nil and obj and obj:IsDescendantOf(own)
end
​local function getHomePos()
if Settings.homePos then return Settings.homePos end
local own = getOwnPlot()
return own and getPos(own) or nil
end
​local function attrsCarry(inst)
for k, v in pairs(inst:GetAttributes()) do
if hasAny(k, CARRY_KEYS) then
if v == true or (type(v) == "string" and v ~= "") or (type(v) == "number" and v > 0) then return true end
end
end
return false
end
​local function hasStealingText(root)
if not root then return false end
for _, d in ipairs(root:GetDescendants()) do
if d:IsA("TextLabel") or d:IsA("TextButton") then
local t = string.lower(d.Text or "")
if string.find(t, "mencuri", 1, true) or string.find(t, "stealing", 1, true) then return true end
end
end
return false
end
​local function isCarryingPack()
local char = getCharacter()
if not char then return false end
if hasStealingText(char) then return true end
if attrsCarry(char) or attrsCarry(LocalPlayer) then return true end
return false
end
​-- ============================================================
-- PACK SCANNER & REMOTE FARM
-- ============================================================
local function collectPacks()
local list, seen = {}, {}
local function add(obj)
if not obj or seen[obj] then return end
if obj:IsA("Model") or obj:IsA("BasePart") then
seen[obj] = true
table.insert(list, obj)
end
end
local gameFolder = workspace:FindFirstChild("Game")
local gamePacks = gameFolder and gameFolder:FindFirstChild("Packs")
if gamePacks then
for _, stage in ipairs(gamePacks:GetChildren()) do
local sp = stage:FindFirstChild("SpawnedPacks")
if sp then
for _, c in ipairs(sp:GetChildren()) do add(c) end
end
end
end
return list
end
​local function extractPackInfo(obj)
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
local rr = rarityFromText(txt)
if rr then info.rarity = rr; info.fromBillboard = true end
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
return info
end
​local function rarityPasses(info, minScore)
local score = getRarityScore(info.rarity)
if info.rarity then
local mode = Settings.rarityMode or "min"
if mode == "min" then return score <= minScore, score
elseif mode == "max" then return score >= minScore, score
else return score == minScore, score end
else
if not Settings.unknownOK then return false, 999 end
return true, 999
end
end
​local function scanPacks()
local out = {}
local stats = { cand=0, ok=0, own=0, rar=0, far=0, black=0, nopos=0, noprompt=0, cool=0, dis=0, norar=0 }
local root = getRootPart()
if not root then return out, stats end
local minScore = getRarityScore(Settings.stealMin)
for _, obj in ipairs(collectPacks()) do
stats.cand = stats.cand + 1
if hasAny(obj.Name, SKIP_NAMES) then
stats.black = stats.black + 1
elseif isOwn(obj) then
stats.own = stats.own + 1
else
local pos = getPos(obj)
if not pos then
stats.nopos = stats.nopos + 1
elseif (pos - root.Position).Magnitude > Settings.maxDistance then
stats.far = stats.far + 1
else
local info = extractPackInfo(obj)
local passes, score = rarityPasses(info, minScore)
if not passes then
if info.rarity then stats.rar = stats.rar + 1 else stats.norar = stats.norar + 1 end
else
stats.ok = stats.ok + 1
table.insert(out, {
obj = obj,
info = info,
score = score,
dist = (pos - root.Position).Magnitude,
})
end
end
end
end
table.sort(out, function(a, b)
if a.score ~= b.score then return a.score < b.score end
return a.dist < b.dist
end)
return out, stats
end
​local function cframeMoveTo(targetPos, maxTime, stopDist)
local root, hum = getRootPart(), getHumanoid()
if not root or not hum or not targetPos then return false, "no_target" end
maxTime = maxTime or 12
stopDist = stopDist or 5
State.standstill = true
setNoclip(true)
local t0, lastT = tick(), tick()
local ok, reason = true, "ok"
while alive and (tick() - t0) < maxTime do
local now = tick()
local dt = math.clamp(now - lastT, 0.005, 0.1)
lastT = now
local diff = targetPos - root.Position
local dist = diff.Magnitude
if dist <= stopDist then break end
local stepLen = math.clamp((Settings.stepperSpeed or 2500) * dt, 1, Settings.stepperMaxStep or 250)
local nextPos = dist <= stepLen and targetPos or (root.Position + diff.Unit * stepLen)
pcall(function()
root.Anchored = false
root.AssemblyLinearVelocity = Vector3.zero
root.AssemblyAngularVelocity = Vector3.zero
root.CFrame = CFrame.new(nextPos)
end)
task.wait(Settings.stepperInterval or 0.03)
end
setNoclip(false)
State.standstill = false
pcall(function()
hum:Move(Vector3.zero, false)
hum.WalkSpeed = Settings.lockSpeed and getRunSpeed() or 16
end)
if (targetPos - root.Position).Magnitude > math.max(stopDist * 2, 14) then
ok, reason = false, "not_reached"
end
return ok, reason
end
​local function firePackRemote(remote, pack)
local ok = pcall(function()
if remote:IsA("RemoteEvent") then
remote:FireServer(pack)
elseif remote:IsA("RemoteFunction") then
remote:InvokeServer(pack)
end
end)
return ok
end
​local function runOnceSteal()
local list, stats = scanPacks()
State.lastStats = stats
if #list == 0 then
step("NO_PACK", "0 kandidat")
return false, "no_pack"
end
local target = list[1]
State.lastBestPath = target.obj:GetFullName()
step("TARGET", tostring(target.info.unit) .. " dist=" .. math.floor(target.dist))
​local pos = getPos(target.obj)
if pos then
step("MOVE_PACK", fmtVec(pos))
local okM, rM = cframeMoveTo(pos + Vector3.new(0, 3, 0), 12, 6)
if not okM then
step("MOVE_FAIL", tostring(rM))
return false, tostring(rM)
end
end
​if Settings.useRemoteFarm then
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
local packsFolder = remotesFolder and remotesFolder:FindFirstChild("Packs")
if packsFolder then
for _, r in ipairs(packsFolder:GetChildren()) do
if r:IsA("RemoteEvent") or r:IsA("RemoteFunction") then
local ln = string.lower(r.Name)
if hasAny(ln, STEAL_REMOTE_HINTS) then
firePackRemote(r, target.obj)
task.wait(0.2)
end
end
end
end
end
​local home = getHomePos()
if home then
step("MOVE_HOME", fmtVec(home))
cframeMoveTo(home + Vector3.new(0, 3, 0), 12, 8)
if Settings.useRemoteFarm then
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
local packsFolder = remotesFolder and remotesFolder:FindFirstChild("Packs")
if packsFolder then
for _, r in ipairs(packsFolder:GetChildren()) do
if r:IsA("RemoteEvent") or r:IsA("RemoteFunction") then
local ln = string.lower(r.Name)
if hasAny(ln, PLACE_REMOTE_HINTS) then
firePackRemote(r, target.obj)
task.wait(0.2)
end
end
end
end
end
end
​step("DONE", "cycle_complete")
return true, "ok"
end
​task.spawn(function()
while alive do
if Settings.autoSteal and not State.busy then
State.busy = true
State.mode = "STEAL"
local ok, res = pcall(runOnceSteal)
State.busy = false
State.lastReason = ok and tostring(res) or ("err:" .. tostring(res))
task.wait(Settings.stealDelay or 0.8)
else
task.wait(0.35)
end
end
end)
​-- ============================================================
-- UI + REMOTE SPY PANEL
-- ============================================================
local gui
do
local parent
local okH, hui = pcall(function() return gethui and gethui() end)
if okH and hui then
parent = hui
else
local okC, cg = pcall(function() return game:GetService("CoreGui") end)
parent = (okC and cg) or LocalPlayer:WaitForChild("PlayerGui")
end
​gui = mk("ScreenGui", {
Name = "YantoHubUI_v442",
ResetOnSpawn = false,
ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
IgnoreGuiInset = true
}, parent)
​local toggle = mk("TextButton", {
Name = "Toggle",
Size = UDim2.new(0, 48, 0, 48),
Position = UDim2.new(0.5, -24, 0, 60),
BackgroundColor3 = Theme.Accent,
Text = "YH",
TextColor3 = Color3.new(1, 1, 1),
TextScaled = true,
ZIndex = 10
}, gui)
corner(toggle, 24)
stroke(toggle, Color3.new(1, 1, 1), 0.6, 1)
drag(toggle, toggle)
​local win = mk("Frame", {
Name = "Window",
Size = UDim2.new(0, 320, 0, 520),
Position = UDim2.new(0.5, -160, 0.5, -260),
BackgroundColor3 = Theme.Bg,
Visible = false,
ZIndex = 5
}, gui)
corner(win, 10)
stroke(win, Theme.Outline, 0.2, 1)
​local titleBar = mk("Frame", {
Name = "TitleBar",
Size = UDim2.new(1, 0, 0, 40),
BackgroundColor3 = Theme.Card,
ZIndex = 6
}, win)
corner(titleBar, 10)
drag(titleBar, win)
​mk("TextLabel", {
Size = UDim2.new(1, -80, 1, 0),
Position = UDim2.new(0, 12, 0, 0),
BackgroundTransparency = 1,
Text = "YantoHub v4.4.2 + Spy",
TextColor3 = Theme.Text,
TextXAlignment = Enum.TextXAlignment.Left,
TextScaled = true,
ZIndex = 7
}, titleBar)
​local closeBtn = mk("TextButton", {
Size = UDim2.new(0, 32, 0, 28),
Position = UDim2.new(1, -38, 0, 6),
BackgroundColor3 = Theme.Bad,
Text = "X",
TextColor3 = Color3.new(1, 1, 1),
TextScaled = true,
ZIndex = 7
}, titleBar)
corner(closeBtn, 6)
track(closeBtn.MouseButton1Click:Connect(function() win.Visible = false end))
track(toggle.MouseButton1Click:Connect(function() win.Visible = not win.Visible end))
​local body = mk("ScrollingFrame", {
Name = "Body",
Size = UDim2.new(1, -16, 1, -86),
Position = UDim2.new(0, 8, 0, 46),
BackgroundTransparency = 1,
BorderSizePixel = 0,
ScrollBarThickness = 4,
CanvasSize = UDim2.new(0, 0, 0, 900),
ZIndex = 6
}, win)
​local y = 0
local function nextY(h)
local cy = y
y = y + h + 6
return cy
end
​local function addToggle(label, key, onChange)
local cy = nextY(32)
local btn = mk("TextButton", {
Size = UDim2.new(1, 0, 0, 32),
Position = UDim2.new(0, 0, 0, cy),
BackgroundColor3 = Theme.Tile,
ZIndex = 7
}, body)
corner(btn, 6)
mk("TextLabel", {
Size = UDim2.new(1, -74, 1, 0),
Position = UDim2.new(0, 10, 0, 0),
BackgroundTransparency = 1,
Text = label,
TextColor3 = Theme.Text,
TextXAlignment = Enum.TextXAlignment.Left,
TextScaled = true,
ZIndex = 8
}, btn)
local stLbl = mk("TextLabel", {
Size = UDim2.new(0, 54, 0, 22),
Position = UDim2.new(1, -62, 0.5, -11),
BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad,
Text = Settings[key] and "ON" or "OFF",
TextColor3 = Color3.new(1, 1, 1),
TextScaled = true,
ZIndex = 8
}, btn)
corner(stLbl, 5)
track(btn.MouseButton1Click:Connect(function()
Settings[key] = not Settings[key]
stLbl.Text = Settings[key] and "ON" or "OFF"
stLbl.BackgroundColor3 = Settings[key] and Theme.Ok or Theme.Bad
if onChange then pcall(onChange) end
end))
end
​local function addButton(label, color, onClick)
local cy = nextY(32)
local btn = mk("TextButton", {
Size = UDim2.new(1, 0, 0, 32),
Position = UDim2.new(0, 0, 0, cy),
BackgroundColor3 = color or Theme.Accent2,
Text = label,
TextColor3 = Color3.new(1, 1, 1),
TextScaled = true,
ZIndex = 7
}, body)
corner(btn, 6)
track(btn.MouseButton1Click:Connect(function() task.spawn(onClick) end))
end
​addToggle("Remote Spy", "remoteSpy")
addToggle("Spy Packs Only", "spyPacksOnly")
addToggle("Simple Farm (Remote)", "useRemoteFarm")
addToggle("Auto Steal", "autoSteal", function()
State.lastReason = Settings.autoSteal and "started" or "stopped"
end)
addToggle("Unknown OK", "unknownOK")
addToggle("Anti-AFK", "antiAfk")
​addButton("STEAL SEKARANG", Theme.Accent, function()
if State.busy then return end
State.busy = true
State.mode = "STEAL"
local ok, res = pcall(runOnceSteal)
State.busy = false
State.lastReason = ok and tostring(res) or ("err:" .. tostring(res))
end)
​addButton("SET HOME", Theme.Accent2, function()
local r = getRootPart()
if r then
Settings.homePos = r.Position
State.lastReason = "home_set"
end
end)
​local spyBox
addButton("ANALISIS REMOTE SPY", Theme.Warn, function()
local txt = getSpyAnalysisText()
print(txt)
if spyBox then spyBox.Text = txt end
end)
​addButton("COPY SPY LOG", Theme.Ok, function()
local txt = getSpyAnalysisText()
local copied = false
if type(setclipboard) == "function" then copied = pcall(setclipboard, txt) end
if not copied and type(toclipboard) == "function" then copied = pcall(toclipboard, txt) end
State.lastReason = copied and "spy_copied" or "spy_printed"
end)
​addButton("CLEAR SPY LOG", Theme.Bad, function()
State.spyLogs = {}
if spyBox then spyBox.Text = "Spy log dibersihkan." end
end)
​local cyBox = nextY(190)
spyBox = mk("TextBox", {
Size = UDim2.new(1, 0, 0, 185),
Position = UDim2.new(0, 0, 0, cyBox),
BackgroundColor3 = Theme.Input,
TextColor3 = Theme.Text,
TextSize = 10,
ClearTextOnFocus = false,
TextEditable = true,
MultiLine = true,
TextXAlignment = Enum.TextXAlignment.Left,
TextYAlignment = Enum.TextYAlignment.Top,
Text = "Remote Spy siap (" .. tostring(State.spyStatus) .. ").\nTekan ANALISIS REMOTE SPY setelah melakukan aksi di game.",
ZIndex = 7
}, body)
corner(spyBox, 6)
​body.CanvasSize = UDim2.new(0, 0, 0, y + 20)
​local statusLbl = mk("TextLabel", {
Name = "Status",
Size = UDim2.new(1, -16, 0, 32),
Position = UDim2.new(0, 8, 1, -36),
BackgroundColor3 = Theme.Card,
Text = "IDLE | Spy:" .. tostring(State.spyStatus),
TextColor3 = Theme.Muted,
TextScaled = true,
TextWrapped = true,
ZIndex = 7
}, win)
corner(statusLbl, 6)
​task.spawn(function()
while alive do
local m = Settings.autoSteal and "STEAL" or "IDLE"
statusLbl.Text = string.format("%s | %s | Logs:%d | %s", m, tostring(State.lastStep), #State.spyLogs, tostring(State.spyStatus))
task.wait(0.35)
end
end)
​env.__YantoSAAPCleanup = function()
if not alive then return end
alive = false
for i = #connections, 1, -1 do
local c = connections[i]
if c then pcall(function() c:Disconnect() end) end
connections[i] = nil
end
if gui then pcall(function() gui:Destroy() end); gui = nil end
State.busy = false
State.standstill = false
State.noclipActive = false
end
end
​print("[YantoHub] v4.4.2 loaded.")
