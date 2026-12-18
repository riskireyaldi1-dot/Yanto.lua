--[[ ============================================================
     YantoHub FINAL v2 — Remote Spy + SmartSpeedEngine
     Lengkap: bypass WalkSpeed=0, auto-analysis speed 3 tier,
     boost anti-guard, deteksi home pintar (fix hd=-1)
     Timpa SELURUH isi Yantohub.lua dengan file ini.
     ============================================================ ]]
print("[YantoHub] loading...")

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__SimpleRemoteSpyCleanup then pcall(env.__SimpleRemoteSpyCleanup) end

local alive = true
local conns = {}
local function track(c)
	table.insert(conns, c)
	return c
end

-- Validasi angka aman (fix nil/NaN)
local function numOr(v, def)
	local n = tonumber(v)
	if n and n == n then return n end
	return def
end

-- ==================== REMOTE SPY ====================
local Spy = {
	enabled = true,
	packsOnly = false,
	status = "INIT",
	logs = {},
	maxLogs = 120,
}

local function safeName(inst)
	local n = "<nil>"
	pcall(function() if inst then n = inst.Name end end)
	return n
end

local function safePath(inst)
	local p = "<unknown>"
	pcall(function() if inst then p = inst:GetFullName() end end)
	return p
end

local function fmtVal(v, depth)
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

local function pushLog(remote, callType, args)
	if not alive or not Spy.enabled or not remote then return end
	local full = safePath(remote)
	if Spy.packsOnly and not string.find(string.lower(full), "packs", 1, true) then return end
	local argParts = {}
	for i = 1, #args do
		table.insert(argParts, "#" .. i .. "=" .. fmtVal(args[i], 0))
	end
	local line = string.format("[%s] %s [%s] -> %s", os.date("%H:%M:%S"), safeName(remote), callType,
		#argParts > 0 and table.concat(argParts, ", ") or "no_args")
	table.insert(Spy.logs, 1, line)
	if #Spy.logs > Spy.maxLogs then table.remove(Spy.logs) end
end

local function hookNamecallSafe()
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
					task.defer(function() pushLog(self, method, snapshot) end)
				end
			end
			return orig(self, ...)
		end)
	end)
	return ok, ok and "hook_active" or tostring(err)
end

local function hookRemoteEventsFallback()
	local hooked = 0
	local function attach(obj)
		if not obj or not obj.Parent then return end
		if obj:IsA("RemoteEvent") then
			local ok = pcall(function()
				track(obj.OnClientEvent:Connect(function() end))
			end)
			if ok then hooked = hooked + 1 end
		end
	end
	pcall(function()
		for _, d in ipairs(ReplicatedStorage:GetDescendants()) do attach(d) end
		track(ReplicatedStorage.DescendantAdded:Connect(function(d)
			if alive then attach(d) end
		end))
	end)
	return hooked
end

do
	local okHC, infoHC = hookNamecallSafe()
	local fbCount = hookRemoteEventsFallback()
	if okHC then
		Spy.status = "ACTIVE (namecall)"
	else
		Spy.status = "FALLBACK (" .. infoHC .. " | scan:" .. tostring(fbCount) .. ")"
	end
end

-- ==================== SMART SPEED ENGINE ====================
local SSE = {}
SSE.cfg = {
	enabled = true,
	cruiseMin = 140,
	cruiseMax = 320,
	burstCap = 380,
	guardWarnRadius = 120,
	guardEscapeRadius = 55,
	boostMargin = 1.25,
	boostHoldTime = 2.5,
	distForMaxSpeed = 1500,
	bypassZeroWS = true,
	planRate = 0.2,
	guardNameKeys = { "Enemy", "Guard", "Chaser" },
}
SSE.state = {
	targetWS = 16,
	plan = "IDLE",
	detail = "-",
	guardDist = math.huge,
	guardSpeed = 0,
	guardChase = false,
	homeDist = math.huge,
	homePos = nil,
	boosting = false,
	boostUntil = 0,
	appliedWS = 0,
	bypassHits = 0,
}

local function getHumHRP()
	local c = LocalPlayer.Character
	if not c then return nil, nil end
	local hum = c:FindFirstChildOfClass("Humanoid")
	local hrp = c:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then return hum, hrp end
	return nil, nil
end

-- Deteksi home PINTAR (fix hd=-1): cek semua atribut plot yang isinya userId/nama kita
local function findHomePos()
	if SSE.state.homePos then return SSE.state.homePos end
	local ok, plots = pcall(function() return workspace:FindFirstChild("Plots") end)
	if not ok or not plots then return nil end
	local uidStr = tostring(LocalPlayer.UserId)
	for _, p in ipairs(plots:GetChildren()) do
		local mine = false
		local okA, attrs = pcall(function() return p:GetAttributes() end)
		if okA and attrs then
			for _, v in pairs(attrs) do
				local vs = tostring(v)
				if vs == uidStr or vs == LocalPlayer.Name
					or (typeof(v) == "Instance" and v == LocalPlayer) then
					mine = true
					break
				end
			end
		end
		if not mine then
			pcall(function()
				for _, d in ipairs(p:GetDescendants()) do
					local okH, hattrs = pcall(function() return d:GetAttributes() end)
					if okH and hattrs then
						for _, v in pairs(hattrs) do
							if tostring(v) == uidStr or tostring(v) == LocalPlayer.Name then
								mine = true
								break
							end
						end
					end
					if mine then break end
				end
			end)
		end
		if mine then
			local prim = p.PrimaryPart or p:FindFirstChild("HumanoidRootPart") or p:FindFirstChildWhichIsA("BasePart")
			if prim then
				SSE.state.homePos = prim.Position
				return prim.Position
			end
		end
	end
	return nil
end

-- Deteksi guard: kecepatan diukur dari delta posisi (fix Guard spd=0)
local guardSamples = {}
local lastGuardScan, cachedGuards = 0, {}

local function isGuardName(name)
	for _, key in ipairs(SSE.cfg.guardNameKeys) do
		if string.find(string.lower(name), string.lower(key), 1, true) then return true end
	end
	return false
end

local function refreshGuardCache()
	local now = os.clock()
	if now - lastGuardScan < 0.5 then return end
	lastGuardScan = now
	cachedGuards = {}
	pcall(function()
		for _, d in ipairs(workspace:GetDescendants()) do
			if isGuardName(d.Name) then
				local root = d:FindFirstChild("HumanoidRootPart")
				local hum = d:FindFirstChildOfClass("Humanoid")
				if root then table.insert(cachedGuards, { root = root, hum = hum }) end
			end
		end
	end)
end

local function measureSpeed(root)
	local now = os.clock()
	local s = guardSamples[root]
	if not s then
		guardSamples[root] = { pos = root.Position, t = now, lastSpd = 0 }
		return 0
	end
	local dt = now - s.t
	if dt < 0.08 then return s.lastSpd or 0 end
	local spd = numOr((root.Position - s.pos).Magnitude / dt, 0)
	if not root.Parent then guardSamples[root] = nil return 0 end
	guardSamples[root] = { pos = root.Position, t = now, lastSpd = spd }
	return spd
end

local function findNearestGuard(myPos)
	refreshGuardCache()
	local bestDist, bestSpd, chasing = math.huge, 0, false
	for _, g in ipairs(cachedGuards) do
		local ok, d = pcall(function() return (g.root.Position - myPos).Magnitude end)
		if ok and d < bestDist then
			bestDist = numOr(d, math.huge)
			bestSpd = measureSpeed(g.root)
			if g.hum then
				local okM, mv = pcall(function() return g.hum.MoveDirection.Magnitude end)
				chasing = (okM and mv > 0.5 and d < SSE.cfg.guardWarnRadius * 1.5) or false
			end
		end
	end
	return bestDist, bestSpd, chasing
end

-- Analisis speed otomatis 3 tier (hardened — tidak bisa error)
local function planSpeed()
	if not alive or not SSE.cfg.enabled then return end
	local hum, hrp = getHumHRP()
	if not hum then
		SSE.state.plan = "NOCHAR"
		return
	end

	local gd, gs, chase = math.huge, 0, false
	if SSE.guardProvider then
		local okP, a, b, c = pcall(SSE.guardProvider)
		if okP and tonumber(a) then
			gd = numOr(a, math.huge)
			gs = numOr(b, 0)
			chase = (c == true)
		else
			SSE.guardProvider = nil
		end
	end
	if gd == math.huge then
		local ig, is2, ic = findNearestGuard(hrp.Position)
		gd = numOr(ig, math.huge)
		gs = numOr(is2, 0)
		chase = ic == true
	end

	local home = findHomePos()
	local hd = math.huge
	if home then
		local okH, dh = pcall(function() return (hrp.Position - home).Magnitude end)
		if okH then hd = numOr(dh, math.huge) end
	end
	SSE.state.guardDist, SSE.state.guardSpeed, SSE.state.guardChase = gd, gs, chase
	SSE.state.homeDist = hd

	local now = os.clock()
	local target, plan
	local danger = (gd < SSE.cfg.guardEscapeRadius) or (chase and gd < SSE.cfg.guardWarnRadius)
	if danger then
		-- TIER 3: BOOST — guard dekat, speed naik otomatis agar tidak tertangkap
		local need = math.max(gs * SSE.cfg.boostMargin, SSE.state.targetWS + 40)
		target = math.clamp(need, SSE.cfg.cruiseMin, SSE.cfg.burstCap)
		plan = "BOOST"
		SSE.state.boosting = true
		SSE.state.boostUntil = now + SSE.cfg.boostHoldTime
	elseif SSE.state.boosting and now < SSE.state.boostUntil then
		target = SSE.state.targetWS
		plan = "HOLD"
	else
		SSE.state.boosting = false
		if gd < SSE.cfg.guardWarnRadius then
			-- TIER 2: WARN — guard agak dekat
			target = math.clamp(SSE.state.targetWS + 25, SSE.cfg.cruiseMin, SSE.cfg.cruiseMax)
			plan = "WARN"
		else
			-- TIER 1: CRUISE — adaptif jarak home (cepat saat jauh, halus saat dekat)
			local hdSafe = (hd == math.huge) and SSE.cfg.distForMaxSpeed or hd
			local df = math.clamp(hdSafe / SSE.cfg.distForMaxSpeed, SSE.cfg.cruiseMin / SSE.cfg.cruiseMax, 1)
			target = math.clamp(SSE.cfg.cruiseMax * df, SSE.cfg.cruiseMin, SSE.cfg.cruiseMax)
			plan = "CRUISE"
		end
	end

	target = math.floor(numOr(target, SSE.cfg.cruiseMin) + 0.5)
	SSE.state.targetWS = target
	SSE.state.plan = plan
	local gdOut = (gd == math.huge) and -1 or math.floor(gd + 0.5)
	local hdOut = (hd == math.huge) and -1 or math.floor(hd + 0.5)
	SSE.state.detail = string.format("%s spd=%d gd=%d gs=%d hd=%d chase=%s",
		plan, target, gdOut, math.floor(gs + 0.5), hdOut, tostring(chase))
end

-- Bypass WalkSpeed=0 (fix utama)
track(RunService.Heartbeat:Connect(function()
	if not alive or not SSE.cfg.enabled then return end
	local hum = getHumHRP()
	if not hum then return end
	local want = SSE.state.targetWS
	local ok, cur = pcall(function() return hum.WalkSpeed end)
	if not ok then return end
	SSE.state.appliedWS = cur
	if SSE.cfg.bypassZeroWS and cur ~= want then
		if cur == 0 then SSE.state.bypassHits = SSE.state.bypassHits + 1 end
		pcall(function() hum.WalkSpeed = want end)
	end
end))

-- Loop analisis jarak terus-menerus
task.spawn(function()
	while alive and task.wait(SSE.cfg.planRate) do
		local ok, err = pcall(planSpeed)
		if not ok then
			SSE.state.plan = "ERR:" .. tostring(err):sub(1, 40)
			task.wait(2)
		end
	end
end)

-- Anti bolak-balik (bisa dipakai script farm)
function SSE.routeScore(packPos, rarityScore)
	rarityScore = rarityScore or 100
	local hum, hrp = getHumHRP()
	if not hrp then return rarityScore end
	local home = findHomePos()
	local dNow = (packPos - hrp.Position).Magnitude
	local dHome = home and (packPos - home).Magnitude or 0
	return rarityScore - (dNow + dHome) * 0.08
end

function SSE.shouldPrePlan()
	local hd = SSE.state.homeDist
	return hd ~= math.huge and hd < SSE.cfg.distForMaxSpeed * 0.2 and SSE.state.plan ~= "BOOST"
end

_G.SmartSpeed = {
	cfg = SSE.cfg,
	state = SSE.state,
	setHome = function(pos)
		if typeof(pos) == "CFrame" then pos = pos.Position end
		SSE.state.homePos = pos
	end,
	useGuardScanner = function(fn) SSE.guardProvider = fn end,
	getPlan = function() return SSE.state.plan, SSE.state.targetWS, SSE.state.detail end,
	routeScore = SSE.routeScore,
	shouldPrePlan = SSE.shouldPrePlan,
}

-- ==================== ANALISIS (Spy + Speed) ====================
local function buildAnalysis()
	local speedSection = {
		"-- SmartSpeedEngine --",
		string.format("Plan: %s | %s", SSE.state.plan, SSE.state.detail),
		string.format("WalkSpeed terpasang: %s | Bypass WS=0 hits: %d | Enabled: %s",
			tostring(SSE.state.appliedWS), SSE.state.bypassHits, tostring(SSE.cfg.enabled)),
	}
	if #Spy.logs == 0 then
		return table.concat({
			"== ANALISIS REMOTE SPY ==",
			"Status: " .. Spy.status,
			"Log: 0 data",
			"Saran: Pastikan 'Spy: ON', lalu lakukan aksi di game.",
			"", speedSection[1], speedSection[2], speedSection[3],
		}, "\n")
	end
	local freq = {}
	local argPatterns = {}
	for _, line in ipairs(Spy.logs) do
		local rName = line:match("%]%s+([^%s%[]+)") or "Unknown"
		local argsText = line:match("%->%s+(.*)$") or ""
		freq[rName] = (freq[rName] or 0) + 1
		argPatterns[rName] = argPatterns[rName] or {}
		if not argPatterns[rName][argsText] then argPatterns[rName][argsText] = true end
	end
	local sortedNames = {}
	for name in pairs(freq) do table.insert(sortedNames, name) end
	table.sort(sortedNames, function(a, b) return (freq[a] or 0) > (freq[b] or 0) end)
	local out = {
		"== ANALISIS REMOTE SPY ==",
		"Status: " .. Spy.status .. " | Total Log: " .. tostring(#Spy.logs),
		"-- Ringkasan Remote --",
	}
	for i = 1, math.min(12, #sortedNames) do
		local rName = sortedNames[i]
		local sampleArgs = next(argPatterns[rName]) or "-"
		table.insert(out, string.format("- %s (x%d) | contoh: %s", rName, freq[rName], sampleArgs))
	end
	table.insert(out, "-- Log Terbaru (maks 20) --")
	for i = 1, math.min(20, #Spy.logs) do table.insert(out, Spy.logs[i]) end
	table.insert(out, "")
	table.insert(out, speedSection[1])
	table.insert(out, speedSection[2])
	table.insert(out, speedSection[3])
	return table.concat(out, "\n")
end

-- ==================== UI ====================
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

local sg = Instance.new("ScreenGui")
sg.Name = "SimpleRemoteSpyGui"
sg.ResetOnSpawn = false
sg.IgnoreGuiInset = true
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = parentGui

local openBtn = Instance.new("TextButton")
openBtn.Size = UDim2.new(0, 96, 0, 36)
openBtn.Position = UDim2.new(0.5, -48, 0, 56)
openBtn.BackgroundColor3 = Color3.fromRGB(209, 37, 109)
openBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
openBtn.TextScaled = true
openBtn.Text = "Remote Spy"
openBtn.BorderSizePixel = 0
openBtn.Parent = sg
Instance.new("UICorner", openBtn).CornerRadius = UDim.new(0, 8)

do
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

local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 320, 0, 424)
panel.Position = UDim2.new(0.5, -160, 0.5, -212)
panel.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
panel.Visible = false
panel.BorderSizePixel = 0
panel.Parent = sg
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
topBar.BorderSizePixel = 0
topBar.Parent = panel
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 10)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -46, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(240, 240, 245)
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.TextScaled = true
titleLbl.Text = "YantoHub: Spy & Speed"
titleLbl.Parent = topBar

local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.new(0, 30, 0, 26)
hideBtn.Position = UDim2.new(1, -35, 0, 5)
hideBtn.BackgroundColor3 = Color3.fromRGB(220, 60, 80)
hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
hideBtn.TextScaled = true
hideBtn.Text = "X"
hideBtn.BorderSizePixel = 0
hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 6)

track(hideBtn.MouseButton1Click:Connect(function() panel.Visible = false end))
track(openBtn.MouseButton1Click:Connect(function() panel.Visible = not panel.Visible end))

local function makeBtn(text, yPos, color)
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

local toggleSpyBtn = makeBtn("Spy: ON", 44, Color3.fromRGB(50, 150, 90))
local filterPacksBtn = makeBtn("Filter Packs Only: OFF", 80, Color3.fromRGB(65, 65, 80))
local analyzeBtn = makeBtn("ANALISIS REMOTE", 116, Color3.fromRGB(215, 150, 30))
local copyBtn = makeBtn("COPY HASIL ANALISIS", 152, Color3.fromRGB(80, 110, 230))
local clearBtn = makeBtn("BERSIHKAN LOG", 188, Color3.fromRGB(160, 55, 70))
local speedBtn = makeBtn("Speed Engine: ON", 224, Color3.fromRGB(40, 130, 150))

local outBox = Instance.new("TextBox")
outBox.Size = UDim2.new(1, -16, 0, 146)
outBox.Position = UDim2.new(0, 8, 0, 268)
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

track(toggleSpyBtn.MouseButton1Click:Connect(function()
	Spy.enabled = not Spy.enabled
	toggleSpyBtn.Text = Spy.enabled and "Spy: ON" or "Spy: OFF"
	toggleSpyBtn.BackgroundColor3 = Spy.enabled and Color3.fromRGB(50, 150, 90) or Color3.fromRGB(140, 50, 60)
end))
track(filterPacksBtn.MouseButton1Click:Connect(function()
	Spy.packsOnly = not Spy.packsOnly
	filterPacksBtn.Text = Spy.packsOnly and "Filter Packs Only: ON" or "Filter Packs Only: OFF"
end))
track(analyzeBtn.MouseButton1Click:Connect(function()
	local ok, txt = pcall(buildAnalysis)
	if not ok then txt = "Error analisis: " .. tostring(txt) end
	outBox.Text = txt
	print(txt)
end))
track(copyBtn.MouseButton1Click:Connect(function()
	local ok, txt = pcall(buildAnalysis)
	if not ok then txt = "Error analisis: " .. tostring(txt) end
	outBox.Text = txt
	local okCopy = false
	if type(setclipboard) == "function" then okCopy = pcall(setclipboard, txt) end
	if not okCopy and type(toclipboard) == "function" then okCopy = pcall(toclipboard, txt) end
	copyBtn.Text = okCopy and "TERCOPY!" or "CEK KOTAK TEKS"
	task.delay(1.2, function()
		if copyBtn and copyBtn.Parent then copyBtn.Text = "COPY HASIL ANALISIS" end
	end)
end))
track(clearBtn.MouseButton1Click:Connect(function()
	Spy.logs = {}
	outBox.Text = "Log dikosongkan. Status: " .. Spy.status
end))
track(speedBtn.MouseButton1Click:Connect(function()
	SSE.cfg.enabled = not SSE.cfg.enabled
	speedBtn.Text = SSE.cfg.enabled and "Speed Engine: ON" or "Speed Engine: OFF"
	speedBtn.BackgroundColor3 = SSE.cfg.enabled and Color3.fromRGB(40, 130, 150) or Color3.fromRGB(90, 90, 100)
	if not SSE.cfg.enabled then
		local hum = getHumHRP()
		if hum then pcall(function() hum.WalkSpeed = 16 end) end
		SSE.state.plan = "OFF"
	end
end))

env.__SimpleRemoteSpyCleanup = function()
	alive = false
	for i = #conns, 1, -1 do
		pcall(function() conns[i]:Disconnect() end)
		conns[i] = nil
	end
	pcall(function() sg:Destroy() end)
	guardSamples = {}
	cachedGuards = {}
end

print("[YantoHub] Siap. Spy: " .. Spy.status .. " | SpeedEngine: " .. (SSE.cfg.enabled and "ACTIVE" or "OFF"))
