--[[ Remote Spy + Analisis (Siap Upload ke GitHub & Dijalankan via loadstring di Delta) ]]
​local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
​local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.__SimpleRemoteSpyCleanup then pcall(env.__SimpleRemoteSpyCleanup) end
​local alive = true
local conns = {}
local function track(c)
table.insert(conns, c)
return c
end
​local Spy = {
enabled = true,
packsOnly = false,
status = "INIT",
logs = {},
maxLogs = 120,
}
​local function safeName(inst)
local n = "<nil>"
pcall(function()
if inst then n = inst.Name end
end)
return n
end
​local function safePath(inst)
local p = "<unknown>"
pcall(function()
if inst then p = inst:GetFullName() end
end)
return p
end
​local function fmtVal(v, depth)
depth = depth or 0
local t = typeof(v)
if t == "Instance" then
return safeName(v) .. " (" .. v.ClassName .. ")"
elseif t == "string" then
return string.format("%q", v)
elseif t == "number" or t == "boolean" or t == "nil" then
return tostring(v)
elseif t == "Vector3" then
return string.format("V3(%.1f,%.1f,%.1f)", v.X, v.Y, v.Z)
elseif t == "CFrame" then
return string.format("CF(%.1f,%.1f,%.1f)", v.Position.X, v.Position.Y, v.Position.Z)
elseif t == "table" then
if depth >= 2 then return "{...}" end
local items = {}
local n = 0
for k, val in pairs(v) do
n = n + 1
if n > 6 then
table.insert(items, "...")
break
end
table.insert(items, tostring(k) .. "=" .. fmtVal(val, depth + 1))
end
return "{" .. table.concat(items, ", ") .. "}"
end
return t .. ":" .. tostring(v)
end
​local function pushLog(remote, callType, args)
if not alive or not Spy.enabled or not remote then return end
local full = safePath(remote)
if Spy.packsOnly and not string.find(string.lower(full), "packs", 1, true) then
return
end
local argParts = {}
for i = 1, #args do
table.insert(argParts, "#" .. i .. "=" .. fmtVal(args[i], 0))
end
local timeStr = os.date("%H:%M:%S")
local line = string.format("[%s] %s [%s] -> %s", timeStr, safeName(remote), callType, #argParts > 0 and table.concat(argParts, ", ") or "no_args")
table.insert(Spy.logs, 1, line)
if #Spy.logs > Spy.maxLogs then
table.remove(Spy.logs)
end
end
​local function hookNamecallSafe()
if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
return false, "no_hookmetamethod"
end
local ok, err = pcall(function()
local orig
orig = hookmetamethod(game, "__namecall", function(self, ...)
local method = getnamecallmethod()
if alive and Spy.enabled and (method == "FireServer" or method == "InvokeServer") then
local ownCall = false
if type(checkcaller) == "function" then
pcall(function() ownCall = checkcaller() end)
end
if not ownCall and typeof(self) == "Instance" and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then
local snapshot = { ... }
task.defer(function()
pushLog(self, method, snapshot)
end)
end
end
return orig(self, ...)
end)
end)
return ok, ok and "hook_active" or tostring(err)
end
​local function hookRemoteEventsFallback()
local hooked = 0
local function attach(obj)
if not obj or not obj.Parent then return end
if obj:IsA("RemoteEvent") then
local ok = pcall(function()
track(obj.OnClientEvent:Connect(function(...)
-- Memantau aktivitas remote sisi client
end))
end)
if ok then hooked = hooked + 1 end
end
end
pcall(function()
for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
attach(d)
end
track(ReplicatedStorage.DescendantAdded:Connect(function(d)
if alive then attach(d) end
end))
end)
return hooked
end
​do
local okHC, infoHC = hookNamecallSafe()
local fbCount = hookRemoteEventsFallback()
if okHC then
Spy.status = "ACTIVE (namecall)"
else
Spy.status = "FALLBACK (" .. infoHC .. " | scan:" .. tostring(fbCount) .. ")"
end
end
​local function buildAnalysis()
if #Spy.logs == 0 then
return table.concat({
"== ANALISIS REMOTE SPY ==",
"Status: " .. Spy.status,
"Log: 0 data",
"Saran: Pastikan 'Spy: ON', lalu lakukan aksi di game (ambil/taruh pack, buka UI, dll), lalu tekan ANALISIS REMOTE."
}, "\n")
end
​local freq = {}
local argPatterns = {}
for _, line in ipairs(Spy.logs) do
local rName = line:match("%]%s+([^%s%[]+)") or "Unknown"
local argsText = line:match("%->%s+(.*)$") or ""
freq[rName] = (freq[rName] or 0) + 1
argPatterns[rName] = argPatterns[rName] or {}
if not argPatterns[rName][argsText] then
argPatterns[rName][argsText] = true
end
end
​local sortedNames = {}
for name in pairs(freq) do
table.insert(sortedNames, name)
end
table.sort(sortedNames, function(a, b)
return (freq[a] or 0) > (freq[b] or 0)
end)
​local out = {
"== ANALISIS REMOTE SPY ==",
"Status: " .. Spy.status .. " | Total Log: " .. tostring(#Spy.logs),
"-- Ringkasan Remote --",
}
​for i = 1, math.min(12, #sortedNames) do
local rName = sortedNames[i]
local sampleArgs = next(argPatterns[rName]) or "-"
table.insert(out, string.format("- %s (x%d) | contoh: %s", rName, freq[rName], sampleArgs))
end
​table.insert(out, "-- Log Terbaru (maks 20) --")
for i = 1, math.min(20, #Spy.logs) do
table.insert(out, Spy.logs[i])
end
​return table.concat(out, "\n")
end
​-- ============================================================
-- UI SEDERHANA & AMAN
-- ============================================================
local parentGui
do
local okH, hg = pcall(function() return gethui and gethui() end)
if okH and hg then
parentGui = hg
else
local okC, cg = pcall(function() return game:GetService("CoreGui") end)
parentGui = (okC and cg) or LocalPlayer:WaitForChild("PlayerGui")
end
end
​local sg = Instance.new("ScreenGui")
sg.Name = "SimpleRemoteSpyGui"
sg.ResetOnSpawn = false
sg.IgnoreGuiInset = true
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = parentGui
​local openBtn = Instance.new("TextButton")
openBtn.Size = UDim2.new(0, 96, 0, 36)
openBtn.Position = UDim2.new(0.5, -48, 0, 56)
openBtn.BackgroundColor3 = Color3.fromRGB(209, 37, 109)
openBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
openBtn.TextScaled = true
openBtn.Text = "Remote Spy"
openBtn.BorderSizePixel = 0
openBtn.Parent = sg
Instance.new("UICorner", openBtn).CornerRadius = UDim.new(0, 8)
​do
local dragging, dragStart, startPos = false, nil, nil
track(openBtn.InputBegan:Connect(function(inp)
if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
dragging = true
dragStart = inp.Position
startPos = openBtn.Position
track(inp.Changed:Connect(function()
if inp.UserInputState == Enum.UserInputState.End then dragging = false end
end))
end
end))
track(UserInputService.InputChanged:Connect(function(inp)
if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
local delta = inp.Position - dragStart
openBtn.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
end
end))
end
​local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 320, 0, 380)
panel.Position = UDim2.new(0.5, -160, 0.5, -190)
panel.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
panel.Visible = false
panel.BorderSizePixel = 0
panel.Parent = sg
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)
​local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
topBar.BorderSizePixel = 0
topBar.Parent = panel
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 10)
​local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -46, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(240, 240, 245)
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.TextScaled = true
titleLbl.Text = "Remote Spy & Analisis"
titleLbl.Parent = topBar
​local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.new(0, 30, 0, 26)
hideBtn.Position = UDim2.new(1, -35, 0, 5)
hideBtn.BackgroundColor3 = Color3.fromRGB(220, 60, 80)
hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
hideBtn.TextScaled = true
hideBtn.Text = "X"
hideBtn.BorderSizePixel = 0
hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 6)
​track(hideBtn.MouseButton1Click:Connect(function() panel.Visible = false end))
track(openBtn.MouseButton1Click:Connect(function() panel.Visible = not panel.Visible end))
​local function makeBtn(text, yPos, color)
local b = Instance.new("TextButton")
b.Size = UDim2.new(1, -16, 0, 30)
b.Position = UDim2.new(0, 8, 0, yPos)
b.BackgroundColor3 = color
b.TextColor3 = Color3.fromRGB(255, 255, 255)
b.TextScaled = true
b.Text = text
b.BorderSizePixel = 0
b.Parent = panel
Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
return b
end
​local toggleSpyBtn = makeBtn("Spy: ON", 44, Color3.fromRGB(50, 150, 90))
local filterPacksBtn = makeBtn("Filter Packs Only: OFF", 80, Color3.fromRGB(65, 65, 80))
local analyzeBtn = makeBtn("ANALISIS REMOTE", 116, Color3.fromRGB(215, 150, 30))
local copyBtn = makeBtn("COPY HASIL ANALISIS", 152, Color3.fromRGB(80, 110, 230))
local clearBtn = makeBtn("BERSIHKAN LOG", 188, Color3.fromRGB(160, 55, 70))
​local outBox = Instance.new("TextBox")
outBox.Size = UDim2.new(1, -16, 0, 146)
outBox.Position = UDim2.new(0, 8, 0, 226)
outBox.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
outBox.TextColor3 = Color3.fromRGB(225, 225, 235)
outBox.TextSize = 10
outBox.ClearTextOnFocus = false
outBox.TextEditable = true
outBox.MultiLine = true
outBox.TextXAlignment = Enum.TextXAlignment.Left
outBox.TextYAlignment = Enum.TextYAlignment.Top
outBox.Text = "Status: " .. Spy.status .. "\nTekan ANALISIS REMOTE setelah melakukan aksi di game."
outBox.BorderSizePixel = 0
outBox.Parent = panel
Instance.new("UICorner", outBox).CornerRadius = UDim.new(0, 6)
​track(toggleSpyBtn.MouseButton1Click:Connect(function()
Spy.enabled = not Spy.enabled
toggleSpyBtn.Text = Spy.enabled and "Spy: ON" or "Spy: OFF"
toggleSpyBtn.BackgroundColor3 = Spy.enabled and Color3.fromRGB(50, 150, 90) or Color3.fromRGB(140, 50, 60)
end))
​track(filterPacksBtn.MouseButton1Click:Connect(function()
Spy.packsOnly = not Spy.packsOnly
filterPacksBtn.Text = Spy.packsOnly and "Filter Packs Only: ON" or "Filter Packs Only: OFF"
end))
​track(analyzeBtn.MouseButton1Click:Connect(function()
local txt = buildAnalysis()
outBox.Text = txt
print(txt)
end))
​track(copyBtn.MouseButton1Click:Connect(function()
local txt = buildAnalysis()
outBox.Text = txt
local ok = false
if type(setclipboard) == "function" then ok = pcall(setclipboard, txt) end
if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, txt) end
copyBtn.Text = ok and "TERCOPY!" or "CEK KOTAK TEKS"
task.delay(1.2, function()
if copyBtn and copyBtn.Parent then copyBtn.Text = "COPY HASIL ANALISIS" end
end)
end))
​track(clearBtn.MouseButton1Click:Connect(function()
Spy.logs = {}
outBox.Text = "Log dikosongkan. Status: " .. Spy.status
end))
​env.__SimpleRemoteSpyCleanup = function()
alive = false
for i = #conns, 1, -1 do
pcall(function() conns[i]:Disconnect() end)
conns[i] = nil
end
pcall(function() sg:Destroy() end)
end
​print("[RemoteSpy] Siap. Status:", Spy.status)
