--[[ ===== YANTO BOOST v1.0 =====
     Script STANDALONE khusus boost:
     1. Anti-AFK  (auto, tanpa klik — aman pas farming)
     2. FPS Boost (matikan semua efek berat + restore)
     3. Blackscreen / Whitescreen mode (tutup layar pas farm)
     4. FPS counter realtime
     Bisa digabung bareng YantoHub — tidak bentrok.
]]
local Players  = game:GetService("Players")
local VU       = game:GetService("VirtualUser")
local Lighting = game:GetService("Lighting")
local WS       = game:GetService("Workspace")
local RS       = game:GetService("RunService")
local UIS      = game:GetService("UserInputService")
local TS       = game:GetService("TweenService")
local LP       = Players.LocalPlayer
local env      = (getgenv and getgenv()) or _G

-- cleanup kalau dijalankan ulang
if env.__YantoBoostCleanup then pcall(env.__YantoBoostCleanup) end

-- ================= STATE =================
local STATE = {
    antiAfk   = false,
    fpsBoost  = false,
    screen    = "off",   -- "off" | "black" | "white"
    fpsCap    = 60,
}
local saved = {}
local idleConn, jumpThread, fxConn, fpsConn = nil, nil, nil, nil
local overlay = nil

-- ================= 1) ANTI-AFK =================
-- Prinsip: Roblox menendang player setelah ±20 menit idle.
-- Event LP.Idled menangkap momen itu, lalu VirtualUser mengirim
-- "klik palsu" → timer idle di-RESET. Tanpa auto-klik, tanpa spam.
local function antiAfkOn()
    if STATE.antiAfk then return end
    STATE.antiAfk = true

    idleConn = LP.Idled:Connect(function()
        pcall(function()
            VU:CaptureController()
            VU:ClickButton2(Vector2.new())
        end)
    end)

    -- Bonus: lompat kecil tiap 55 detik.
    -- Untuk game yang punya sistem anti-AFK sendiri (bukan bawaan Roblox).
    jumpThread = task.spawn(function()
        while STATE.antiAfk do
            task.wait(55)
            pcall(function()
                local c = LP.Character
                local hum = c and c:FindFirstChildOfClass("Humanoid")
                if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
            end)
        end
    end)
end

local function antiAfkOff()
    STATE.antiAfk = false
    if idleConn then pcall(function() idleConn:Disconnect() end) end
    idleConn = nil
end

-- ================= 2) FPS BOOSTER =================
local function killFx(d)
    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
       or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
        saved.fx = saved.fx or {}
        saved.fx[d] = d.Enabled
        d.Enabled = false
    end
end

local function fpsBoostOn()
    if STATE.fpsBoost then return end
    STATE.fpsBoost = true

    -- Cap FPS: GPU santai → tidak panas → tidak lag spike
    if type(setfpscap) == "function" then setfpscap(STATE.fpsCap) end

    -- Lighting: matikan shadow & post-effect
    pcall(function()
        saved.lighting = {
            Brightness    = Lighting.Brightness,
            GlobalShadows = Lighting.GlobalShadows,
            FogEnd        = Lighting.FogEnd,
            QualityLevel  = Lighting.QualityLevel,
        }
        Lighting.Brightness    = 2
        Lighting.GlobalShadows = false
        Lighting.FogEnd        = 1e6
        Lighting.QualityLevel  = Enum.QualityLevel.Level01

        saved.postFx = {}
        for _, e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then
                saved.postFx[e] = e.Enabled
                e.Enabled = false
            end
        end
    end)

    -- Kualitas render global paling rendah
    pcall(function()
        saved.quality = settings().Rendering.QualityLevel
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
    end)

    -- Terrain: matikan detail rumput/batu
    pcall(function()
        local t = WS:FindFirstChildOfClass("Terrain")
        if t then t.MaxTextureResolutionPerMegapixel = 1 end
        local deco = WS:FindFirstChildOfClass("Decoration")
        if deco then deco.Enabled = false end
    end)

    -- Streaming: objek jauh tidak dirender
    pcall(function()
        saved.streaming = WS.StreamingEnabled
        WS.StreamingEnabled = true
        WS.StreamingMinRadius = 64
        WS.StreamingTargetRadius = 128
    end)

    -- Sapu semua efek yang sudah ada
    saved.fx = {}
    pcall(function()
        for _, d in ipairs(WS:GetDescendants()) do killFx(d) end
    end)

    -- Auto-matikan efek BARU yang muncul setelah ini
    -- (partikel buah jatuh, efek tool, ledakan, dll)
    fxConn = WS.DescendantAdded:Connect(killFx)
end

local function fpsBoostOff()
    if not STATE.fpsBoost then return end
    STATE.fpsBoost = false
    if type(setfpscap) == "function" then setfpscap(0) end
    if fxConn then pcall(function() fxConn:Disconnect() end) end
    fxConn = nil
    pcall(function()
        if saved.lighting then
            for k, v in pairs(saved.lighting) do Lighting[k] = v end
        end
        if saved.postFx then
            for e, v in pairs(saved.postFx) do
                if e.Parent then e.Enabled = v end
            end
        end
        if saved.quality then
            settings().Rendering.QualityLevel = saved.quality
        end
        if saved.fx then
            for o, v in pairs(saved.fx) do
                if o.Parent then o.Enabled = v end
            end
        end
        if saved.streaming ~= nil then WS.StreamingEnabled = saved.streaming end
    end)
    saved = {}
end

-- ================= 3) BLACKSCREEN / WHITESCREEN =================
-- Layar ditutup frame penuh HITAM atau PUTIH.
-- Game TETAP jalan di belakang (farm tetap lanjut),
-- tapi GPU tidak perlu menggambar dunia → FPS naik + mata aman.
-- Overlay TIDAK memblokir input (Active=false) jadi aman.
local guiParent
do
    local ok, h = pcall(function() return gethui and gethui() end)
    guiParent = (ok and h) or LP:WaitForChild("PlayerGui")
end

local function setScreen(mode)  -- "off" | "black" | "white"
    STATE.screen = mode
    if mode == "off" then
        if overlay then overlay:Destroy(); overlay = nil end
        return
    end
    if not overlay then
        local sg = Instance.new("ScreenGui")
        sg.Name = "YantoBoostOverlay"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 999999   -- paling atas dari semua GUI
        sg.Parent = guiParent
        overlay = Instance.new("Frame")
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.BorderSizePixel = 0
        overlay.Active = false     -- TIDAK menelan klik
        overlay.Parent = sg
    end
    overlay.BackgroundColor3 = (mode == "black")
        and Color3.fromRGB(0, 0, 0)
        or  Color3.fromRGB(255, 255, 255)
    -- kalau lagi screen mode, boost rendering sekalian paling rendah
    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
    end)
end

-- ================= 4) FPS COUNTER =================
local fpsLabel
local function startFpsCounter()
    local frames, lastT = 0, os.clock()
    fpsConn = RS.RenderStepped:Connect(function()
        frames += 1
        local now = os.clock()
        if now - lastT >= 1 then
            if fpsLabel then fpsLabel.Text = "FPS: " .. frames end
            frames, lastT = 0, now
        end
    end)
end

-- ================= UI SIMPLE =================
pcall(function()
    local old = guiParent:FindFirstChild("YantoBoostUI")
    if old then old:Destroy() end
end)

local C = {
    bg   = Color3.fromRGB(8, 12, 18),
    panel= Color3.fromRGB(16, 26, 38),
    neon = Color3.fromRGB(57, 255, 136),
    text = Color3.fromRGB(230, 245, 240),
    sub  = Color3.fromRGB(120, 150, 145),
    off  = Color3.fromRGB(40, 55, 50),
}

local sg = Instance.new("ScreenGui")
sg.Name = "YantoBoostUI"
sg.ResetOnSpawn = false
sg.IgnoreGuiInset = true
sg.DisplayOrder = 1000000  -- di atas overlay? TIDAK — overlay 999999, UI 1000000
sg.Parent = guiParent      -- jadi tombol tetap bisa diklik saat blackscreen ✔

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(230, 262)
main.Position = UDim2.fromScale(0.75, 0.3)
main.BackgroundColor3 = C.bg
main.BackgroundTransparency = 0.05
main.BorderSizePixel = 0
main.Parent = sg
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 12)
local stroke = Instance.new("UIStroke", main)
stroke.Color = C.neon; stroke.Thickness = 1; stroke.Transparency = 0.4

-- Header
local head = Instance.new("TextLabel")
head.Size = UDim2.new(1, 0, 0, 34)
head.BackgroundTransparency = 1
head.Font = Enum.Font.GothamBold
head.TextSize = 14
head.Text = "⚡ YantoBoost"
head.TextColor3 = C.neon
head.Parent = main

-- FPS label
fpsLabel = Instance.new("TextLabel")
fpsLabel.Size = UDim2.new(1, -20, 0, 16)
fpsLabel.Position = UDim2.new(0, 10, 0, 32)
fpsLabel.BackgroundTransparency = 1
fpsLabel.Font = Enum.Font.Code
fpsLabel.TextSize = 12
fpsLabel.Text = "FPS: ..."
fpsLabel.TextColor3 = C.sub
fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
fpsLabel.Parent = main

-- Tombol toggle sederhana
local layout = Instance.new("UIListLayout")
layout.Position = UDim2.new(0, 10, 0, 54)
layout.Padding = UDim.new(0, 6)
layout.Parent = main

local function mkBtn(label, onClick)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, -20, 0, 32)
    b.BackgroundColor3 = C.panel
    b.AutoButtonColor = false
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.Text = label
    b.TextColor3 = C.text
    b.Parent = main
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
    local s = Instance.new("UIStroke", b)
    s.Color = C.neon; s.Thickness = 1; s.Transparency = 0.6
    b.Activated:Connect(onClick)
    return b, s
end

local function setStateColor(s, on)
    s.Color = on and C.neon or C.off
    s.Transparency = on and 0.2 or 0.6
end

-- [1] Anti-AFK
local btnAfk, strokeAfk = mkBtn("😴 Anti-AFK: OFF", function()
    if STATE.antiAfk then antiAfkOff(); btnAfk.Text = "😴 Anti-AFK: OFF"
    else antiAfkOn(); btnAfk.Text = "😴 Anti-AFK: ON" end
    setStateColor(strokeAfk, STATE.antiAfk)
end)

-- [2] FPS Boost
local btnFps, strokeFps = mkBtn("🚀 FPS Boost: OFF", function()
    if STATE.fpsBoost then fpsBoostOff(); btnFps.Text = "🚀 FPS Boost: OFF"
    else fpsBoostOn(); btnFps.Text = "🚀 FPS Boost: ON" end
    setStateColor(strokeFps, STATE.fpsBoost)
end)

-- [3] Blackscreen
local btnBlack, strokeBlack = mkBtn("⬛ Blackscreen: OFF", function()
    if STATE.screen == "black" then
        setScreen("off"); btnBlack.Text = "⬛ Blackscreen: OFF"
    else
        setScreen("black"); btnBlack.Text = "⬛ Blackscreen: ON"
        btnWhite.Text = "⬜ Whitescreen: OFF"
    end
    setStateColor(strokeBlack, STATE.screen == "black")
    setStateColor(strokeWhite, STATE.screen == "white")
end)

-- [4] Whitescreen
local btnWhite, strokeWhite = mkBtn("⬜ Whitescreen: OFF", function()
    if STATE.screen == "white" then
        setScreen("off"); btnWhite.Text = "⬜ Whitescreen: OFF"
    else
        setScreen("white"); btnWhite.Text = "⬜ Whitescreen: ON"
        btnBlack.Text = "⬛ Blackscreen: OFF"
    end
    setStateColor(strokeBlack, STATE.screen == "black")
    setStateColor(strokeWhite, STATE.screen == "white")
end)

-- [5] ALL ON (satu klik: anti-afk + boost + blackscreen) — mode farm
local btnAll = mkBtn("🔥 FARM MODE (ALL ON)", function()
    antiAfkOn();   btnAfk.Text = "😴 Anti-AFK: ON";   setStateColor(strokeAfk, true)
    fpsBoostOn();  btnFps.Text = "🚀 FPS Boost: ON";  setStateColor(strokeFps, true)
    setScreen("black"); btnBlack.Text = "⬛ Blackscreen: ON"
    setStateColor(strokeBlack, true)
end)[1]

-- Drag panel
do
    local drag, ds, sp = false, nil, nil
    head.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
           or i.UserInputType == Enum.UserInputType.Touch then
            drag = true; ds = i.Position; sp = main.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.MouseMovement
                     or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - ds
            main.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X,
                                      sp.Y.Scale, sp.Y.Offset + d.Y)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
           or i.UserInputType == Enum.UserInputType.Touch then drag = false end
    end)
end

-- ================= AUTO START =================
startFpsCounter()
antiAfkOn()
btnAfk.Text = "😴 Anti-AFK: ON"
setStateColor(strokeAfk, true)
fpsBoostOn()
btnFps.Text = "🚀 FPS Boost: ON"
setStateColor(strokeFps, STATE.fpsBoost)

-- Cleanup global (buat re-execute aman)
env.__YantoBoostCleanup = function()
    antiAfkOff()
    fpsBoostOff()
    setScreen("off")
    if fpsConn then pcall(function() fpsConn:Disconnect() end) end
    local a = guiParent:FindFirstChild("YantoBoostUI")
    local b = guiParent:FindFirstChild("YantoBoostOverlay")
    if a then a:Destroy() end
    if b then b:Destroy() end
    env.__YantoBoostCleanup = nil
end

print("[YantoBoost] Loaded ✔ Anti-AFK & FPS Boost auto-ON")
