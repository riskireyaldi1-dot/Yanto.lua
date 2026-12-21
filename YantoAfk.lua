--[[ ===== YANTO BOOST v1.1 (FIXED) =====
     Fix: UI crash (UIListLayout.Position tidak ada)
     Anti-AFK + FPS Boost + Blackscreen/Whitescreen + FPS counter
]]
local Players  = game:GetService("Players")
local VU       = game:GetService("VirtualUser")
local Lighting = game:GetService("Lighting")
local WS       = game:GetService("Workspace")
local RS       = game:GetService("RunService")
local UIS      = game:GetService("UserInputService")
local LP       = Players.LocalPlayer
local env      = (getgenv and getgenv()) or _G

if env.__YantoBoostCleanup then pcall(env.__YantoBoostCleanup) end

local STATE = { antiAfk=false, fpsBoost=false, screen="off", fpsCap=60 }
local saved = {}
local idleConn, jumpThread, fxConn, fpsConn = nil, nil, nil, nil
local overlay = nil

-- ========== ANTI-AFK (tanpa auto klik) ==========
local function antiAfkOn()
    if STATE.antiAfk then return end
    STATE.antiAfk = true
    idleConn = LP.Idled:Connect(function()
        pcall(function()
            VU:CaptureController()
            VU:ClickButton2(Vector2.new())
        end)
    end)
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

-- ========== FPS BOOST ==========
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
    if type(setfpscap) == "function" then setfpscap(STATE.fpsCap) end
    pcall(function()
        saved.lighting = {
            Brightness = Lighting.Brightness,
            GlobalShadows = Lighting.GlobalShadows,
            FogEnd = Lighting.FogEnd,
            QualityLevel = Lighting.QualityLevel,
        }
        Lighting.Brightness = 2
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 1e6
        Lighting.QualityLevel = Enum.QualityLevel.Level01
        saved.postFx = {}
        for _, e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then
                saved.postFx[e] = e.Enabled
                e.Enabled = false
            end
        end
    end)
    pcall(function()
        saved.quality = settings().Rendering.QualityLevel
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
    end)
    pcall(function()
        local t = WS:FindFirstChildOfClass("Terrain")
        if t then t.MaxTextureResolutionPerMegapixel = 1 end
        local deco = WS:FindFirstChildOfClass("Decoration")
        if deco then deco.Enabled = false end
    end)
    pcall(function()
        saved.streaming = WS.StreamingEnabled
        WS.StreamingEnabled = true
        WS.StreamingMinRadius = 64
        WS.StreamingTargetRadius = 128
    end)
    saved.fx = {}
    pcall(function()
        for _, d in ipairs(WS:GetDescendants()) do killFx(d) end
    end)
    fxConn = WS.DescendantAdded:Connect(killFx)
end
local function fpsBoostOff()
    if not STATE.fpsBoost then return end
    STATE.fpsBoost = false
    if type(setfpscap) == "function" then setfpscap(0) end
    if fxConn then pcall(function() fxConn:Disconnect() end) end
    fxConn = nil
    pcall(function()
        if saved.lighting then for k,v in pairs(saved.lighting) do Lighting[k]=v end end
        if saved.postFx then for e,v in pairs(saved.postFx) do if e.Parent then e.Enabled=v end end end
        if saved.quality then settings().Rendering.QualityLevel = saved.quality end
        if saved.fx then for o,v in pairs(saved.fx) do if o.Parent then o.Enabled=v end end end
        if saved.streaming ~= nil then WS.StreamingEnabled = saved.streaming end
    end)
    saved = {}
end

-- ========== OVERLAY BLACK/WHITE SCREEN ==========
local guiParent
do
    local ok, h = pcall(function() return gethui and gethui() end)
    guiParent = (ok and h) or LP:WaitForChild("PlayerGui")
end
pcall(function()
    local a = guiParent:FindFirstChild("YantoBoostUI")      if a then a:Destroy() end
    local b = guiParent:FindFirstChild("YantoBoostOverlay") if b then b:Destroy() end
end)

local function setScreen(mode)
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
        sg.DisplayOrder = 999999
        sg.Parent = guiParent
        overlay = Instance.new("Frame")
        overlay.Size = UDim2.fromScale(1,1)
        overlay.BorderSizePixel = 0
        overlay.Active = false
        overlay.Parent = sg
    end
    overlay.BackgroundColor3 = (mode=="black")
        and Color3.fromRGB(0,0,0) or Color3.fromRGB(255,255,255)
end

-- ========== UI SIMPLE ==========
local C = {
    bg    = Color3.fromRGB(8,12,18),
    panel = Color3.fromRGB(16,26,38),
    neon  = Color3.fromRGB(57,255,136),
    text  = Color3.fromRGB(230,245,240),
    sub   = Color3.fromRGB(120,150,145),
    off   = Color3.fromRGB(40,55,50),
}

local btnAfk, btnFps, btnBlack, btnWhite, btnAll
local stAfk, stFps, stBlack, stWhite
local fpsLabel

local function refresh()
    if btnAfk then
        btnAfk.Text = STATE.antiAfk and "😴 Anti-AFK: ON" or "😴 Anti-AFK: OFF"
        stAfk.Color = STATE.antiAfk and C.neon or C.off
    end
    if btnFps then
        btnFps.Text = STATE.fpsBoost and "🚀 FPS Boost: ON" or "🚀 FPS Boost: OFF"
        stFps.Color = STATE.fpsBoost and C.neon or C.off
    end
    if btnBlack then
        btnBlack.Text = (STATE.screen=="black") and "⬛ Blackscreen: ON" or "⬛ Blackscreen: OFF"
        stBlack.Color = (STATE.screen=="black") and C.neon or C.off
    end
    if btnWhite then
        btnWhite.Text = (STATE.screen=="white") and "⬜ Whitescreen: ON" or "⬜ Whitescreen: OFF"
        stWhite.Color = (STATE.screen=="white") and C.neon or C.off
    end
end

local function buildUI()
    local sg = Instance.new("ScreenGui")
    sg.Name = "YantoBoostUI"
    sg.ResetOnSpawn = false
    sg.IgnoreGuiInset = true
    sg.DisplayOrder = 1000000   -- di atas overlay, tombol tetap bisa diklik
    sg.Parent = guiParent

    local main = Instance.new("Frame")
    main.Size = UDim2.fromOffset(232, 258)
    main.Position = UDim2.fromScale(0.72, 0.28)
    main.BackgroundColor3 = C.bg
    main.BackgroundTransparency = 0   -- FIX: solid, tidak tembus pandang
    main.BorderSizePixel = 0
    main.Parent = sg
    Instance.new("UICorner", main).CornerRadius = UDim.new(0,12)
    local mst = Instance.new("UIStroke", main)
    mst.Color = C.neon; mst.Thickness = 1; mst.Transparency = 0.4

    local head = Instance.new("TextLabel")
    head.Size = UDim2.new(1,0,0,32)
    head.BackgroundTransparency = 1
    head.Font = Enum.Font.GothamBold
    head.TextSize = 14
    head.Text = "⚡ YantoBoost v1.1"
    head.TextColor3 = C.neon
    head.Parent = main

    fpsLabel = Instance.new("TextLabel")
    fpsLabel.Size = UDim2.new(1,-20,0,16)
    fpsLabel.Position = UDim2.new(0,10,0,30)
    fpsLabel.BackgroundTransparency = 1
    fpsLabel.Font = Enum.Font.Code
    fpsLabel.TextSize = 12
    fpsLabel.Text = "FPS: ..."
    fpsLabel.TextColor3 = C.sub
    fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
    fpsLabel.Parent = main

    -- FIX v1.1: UIListLayout TIDAK punya property Position!
    -- Pakai UIPadding untuk geser ke bawah.
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0,6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = main
    local pad = Instance.new("UIPadding")
    pad.PaddingTop = UDim.new(0,52)
    pad.PaddingLeft = UDim.new(0,10)
    pad.PaddingRight = UDim.new(0,10)
    pad.Parent = main

    local order = 0
    local function mkBtn(cb)
        order = order + 1
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1,0,0,32)
        b.LayoutOrder = order
        b.BackgroundColor3 = C.panel
        b.AutoButtonColor = false
        b.Font = Enum.Font.GothamBold
        b.TextSize = 12
        b.TextColor3 = C.text
        b.Parent = main
        Instance.new("UICorner", b).CornerRadius = UDim.new(0,8)
        local s2 = Instance.new("UIStroke", b)
        s2.Color = C.off; s2.Thickness = 1
        b.Activated:Connect(cb)
        return b, s2
    end

    btnAfk, stAfk = mkBtn(function()
        if STATE.antiAfk then antiAfkOff() else antiAfkOn() end
        refresh()
    end)
    btnFps, stFps = mkBtn(function()
        if STATE.fpsBoost then fpsBoostOff() else fpsBoostOn() end
        refresh()
    end)
    btnBlack, stBlack = mkBtn(function()
        setScreen(STATE.screen=="black" and "off" or "black")
        refresh()
    end)
    btnWhite, stWhite = mkBtn(function()
        setScreen(STATE.screen=="white" and "off" or "white")
        refresh()
    end)
    btnAll = mkBtn(function()
        antiAfkOn(); fpsBoostOn(); setScreen("black")
        refresh()
    end)
    btnAll.Text = "🔥 FARM MODE (ALL ON)"

    -- drag panel lewat header
    local drag, ds, sp = false, nil, nil
    head.InputBegan:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then
            drag=true; ds=i.Position; sp=main.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType==Enum.UserInputType.MouseMovement
                     or i.UserInputType==Enum.UserInputType.Touch) then
            local d = i.Position - ds
            main.Position = UDim2.new(sp.X.Scale, sp.X.Offset+d.X,
                                      sp.Y.Scale, sp.Y.Offset+d.Y)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then drag=false end
    end)
end

local okUI, uiErr = pcall(buildUI)
if not okUI then warn("[YantoBoost] UI ERROR: "..tostring(uiErr)) end

-- FPS counter
do
    local frames, lastT = 0, os.clock()
    fpsConn = RS.RenderStepped:Connect(function()
        frames = frames + 1
        local now = os.clock()
        if now - lastT >= 1 then
            if fpsLabel and fpsLabel.Parent then
                fpsLabel.Text = "FPS: "..frames
            end
            frames, lastT = 0, now
        end
    end)
end

-- AUTO ON saat execute
antiAfkOn()
fpsBoostOn()
refresh()

env.__YantoBoostCleanup = function()
    antiAfkOff()
    fpsBoostOff()
    setScreen("off")
    if fpsConn then pcall(function() fpsConn:Disconnect() end) end
    pcall(function()
        local a = guiParent:FindFirstChild("YantoBoostUI")      if a then a:Destroy() end
        local b = guiParent:FindFirstChild("YantoBoostOverlay") if b then b:Destroy() end
    end)
    env.__YantoBoostCleanup = nil
end

print("[YantoBoost v1.1] Loaded ✔ UI + Anti-AFK + FPS Boost aktif")
