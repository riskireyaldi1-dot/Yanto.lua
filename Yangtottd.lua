--[[
    YantoHub Base Framework (dari arsitektur ShikiHub v1.0)
    Fitur: Custom UI, State, Remote Skeleton, Macro Core, Anti-AFK 2 Menit
    Cocok untuk Delta Executor / Roblox Mobile
]]

-- ========== SERVICES ==========
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local VirtualUser       = game:GetService("VirtualUser")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui           = game:GetService("CoreGui")
local LocalPlayer       = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoHubCleanup then pcall(env.__YantoHubCleanup) end

local alive = true
local connections = {}
local function track(c) table.insert(connections, c) return c end

-- ========== CONFIG (SESUAIKAN DENGAN GAME ANDA) ==========
local CONFIG = {
    RemoteFolder = "Remotes",
    Remotes = {
        -- Ganti nama remote sesuai game Anda (contoh dari NBTD 2):
        Teleport = "Teleport",
        Place    = "PlaceTower",
        Action   = "TowerAction",
        Skip     = "SkipVote",
        Speed    = "SpeedVote",
        Match    = "DefeatAction",
        Crate    = "Crate",
        Vote     = nil,
        Summon   = nil,
    },
    IdMode = "stable",
    TreatNilAsSuccess = false,

    -- ANTI-AFK 2 MENIT
    AntiAFK = {
        Enabled      = true,   -- aktif default
        IdleLimit    = 120,    -- 2 menit (detik) batas idle sebelum dipaksa tap
        TapInterval  = 15,     -- tap virtual tiap 15 detik
        KeyInterval  = 25,     -- tekan Space tiap 25 detik
        CameraJitter = true,   -- goyangkan kamera sedikit
        MicroStep    = true,   -- dorong humanoid sedikit
    },

    MacroDir     = "YantoHubMacros",
    SettingsFile = "YantoHub_Settings.json",
    LogFile      = "YantoHub_LastLog.txt",
}

-- ========== THEME & FONT ==========
local Theme = {
    Bg       = Color3.fromRGB(12, 12, 15),
    Card     = Color3.fromRGB(20, 20, 24),
    Tile     = Color3.fromRGB(30, 30, 36),
    Input    = Color3.fromRGB(24, 24, 28),
    Accent   = Color3.fromRGB(209, 37, 109),
    Accent2  = Color3.fromRGB(120, 80, 255),
    Outline  = Color3.fromRGB(42, 42, 50),
    Text     = Color3.fromRGB(238, 238, 244),
    Muted    = Color3.fromRGB(140, 140, 152),
    Ok       = Color3.fromRGB(120, 230, 160),
    Bad      = Color3.fromRGB(255, 100, 110),
    Warn     = Color3.fromRGB(255, 196, 64),
}

local F = {}
pcall(function()
    F.R = Font.fromEnum(Enum.Font.Gotham)
    F.M = Font.fromEnum(Enum.Font.GothamMedium)
    F.B = Font.fromEnum(Enum.Font.GothamBold)
end)

-- ========== HELPERS ==========
local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do o[k] = v end
    if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
    if o:IsA("GuiButton") then o.AutoButtonColor = false end
    if props and props.FontFace == nil and F.M and (o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox")) then
        pcall(function() o.FontFace = F.M end)
    end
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
            i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end))
    track(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - startIn
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                                        startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
end

-- ========== STATE ==========
local state = {
    wave = 0,
    waveTime = 0,
    cash = nil,
    speed = 1,
    lastActivity = tick(),
    afkTaps = 0,
}
local settings = {
    antiAfk = CONFIG.AntiAFK.Enabled,
    tapInterval = CONFIG.AntiAFK.TapInterval,
    idleLimit = CONFIG.AntiAFK.IdleLimit,
}

-- ========== ANTI-AFK MODULE (2 MENIT) ==========
local AntiAFK = {}
AntiAFK.__index = AntiAFK

function AntiAFK.touch()
    state.lastActivity = tick()
end

local function doVirtualTap()
    local ok = pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton1(Vector2.new(0, 0))
    end)
    if not ok then
        pcall(function()
            VirtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 0)
            VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 0)
        end)
    end
end

local function doVirtualKey()
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
        task.wait(0.05)
        VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
    end)
end

local function doCameraJitter()
    if not CONFIG.AntiAFK.CameraJitter then return end
    pcall(function()
        local cam = workspace.CurrentCamera
        if cam then
            local cf = cam.CFrame
            local offset = CFrame.Angles(math.rad(1.5), math.rad(1.5), 0)
            cam.CFrame = cf * offset
            task.wait(0.08)
            cam.CFrame = cf
        end
    end)
end

local function doMicroStep()
    if not CONFIG.AntiAFK.MicroStep then return end
    pcall(function()
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hrp and hum then
            local old = hrp.CFrame
            hrp.CFrame = old * CFrame.new(0, 0, -0.5)
            task.wait(0.06)
            hrp.CFrame = old
        end
    end)
end

local function antiAfkLoop()
    while alive do
        if settings.antiAfk then
            local idle = tick() - state.lastActivity
            local needTap = (idle >= settings.tapInterval) or (idle >= math.max(5, settings.idleLimit - 10))
            if needTap then
                doVirtualTap()
                state.afkTaps = state.afkTaps + 1
                AntiAFK.touch()
                if state.afkTaps % 2 == 0 then doVirtualKey() end
                if state.afkTaps % 3 == 0 then doCameraJitter() end
                if state.afkTaps % 4 == 0 then doMicroStep() end
            end
        end
        task.wait(1)
    end
end

-- Reset timer saat pemain asli menyentuh layar
track(UserInputService.InputBegan:Connect(function(input, gpe)
    if not gpe and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Keyboard) then
        AntiAFK.touch()
    end
end))

task.spawn(antiAfkLoop)

-- ========== REMOTE HELPER / FARM SKELETON ==========
local function getRemotesFolder()
    return ReplicatedStorage:FindFirstChild(CONFIG.RemoteFolder)
end

local function getRemote(key)
    local name = CONFIG.Remotes[key]
    if not name then return nil end
    local f = getRemotesFolder()
    return f and f:FindFirstChild(name)
end

local function invokeRemote(key, ...)
    local rem = getRemote(key)
    if not rem then return nil, "remote tidak ditemukan: " .. tostring(key) end
    AntiAFK.touch() -- aktivitas farm dihitung sebagai aktivitas
    local ok, res = pcall(function()
        if rem:IsA("RemoteFunction") then
            return rem:InvokeServer(...)
        else
            rem:FireServer(...)
            return true
        end
    end)
    if not ok then return nil, res end
    return res
end

-- Contoh farm yang memanggil AntiAFK.touch()
local function exampleAutoCrate(crateName, amount)
    crateName = crateName or "WoodenCrate"
    amount = amount or 3
    while alive do
        local ok, err = invokeRemote("Crate", "Open", crateName, amount)
        if not ok then
            warn("[YantoHub] Crate gagal:", err)
            break
        end
        AntiAFK.touch()
        task.wait(settings.tapInterval)
    end
end

-- ========== CUSTOM UI LIBRARY ==========
local Lib = {}
Lib.__index = Lib

function Lib.new(opts)
    opts = opts or {}
    local self = setmetatable({}, Lib)
    self.W = opts.Width or 520
    self.H = opts.Height or 360
    self.pages = {}
    self.refresh = {}
    self.current = nil

    local gui = mk("ScreenGui", {
        Name = opts.Name or "YantoHubUI",
        ResetOnSpawn = false,
        DisplayOrder = 999,
    })
    do
        local done = false
        if gethui then
            local ok, h = pcall(gethui)
            if ok and h then gui.Parent = h; done = true end
        end
        if not done then
            pcall(function() gui.Parent = CoreGui end)
            if not gui.Parent then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        end
    end
    self.gui = gui

    local main = mk("Frame", {
        Name = "Main",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(self.W, self.H),
        BackgroundColor3 = Theme.Bg,
        BackgroundTransparency = 0.02,
    }, gui)
    corner(main, 12)
    stroke(main, Theme.Outline, 0.1)
    self.main = main

    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(800, 400)
    mk("UIScale", { Scale = math.max(0.5, math.min(1, (vp.X - 16) / self.W, (vp.Y - 16) / self.H)) }, main)

    local header = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 48),
        BackgroundTransparency = 1,
        Active = true,
    }, main)

    local logo = mk("Frame", {
        Position = UDim2.fromOffset(12, 12),
        Size = UDim2.fromOffset(24, 24),
        BackgroundColor3 = Theme.Accent,
    }, header)
    corner(logo, 7)
    mk("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = opts.Icon or "Y",
        TextColor3 = Color3.new(1, 1, 1),
        TextSize = 14,
        FontFace = F.B,
    }, logo)

    mk("TextLabel", {
        Position = UDim2.fromOffset(46, 0),
        Size = UDim2.fromOffset(160, 48),
        BackgroundTransparency = 1,
        Text = opts.Title or "YantoHub",
        TextColor3 = Theme.Text,
        TextSize = 14,
        FontFace = F.B,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)

    local closeB = mk("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(26, 26),
        BackgroundTransparency = 1,
        Text = "✕",
        TextColor3 = Theme.Muted,
        TextSize = 13,
    }, header)
    closeB.MouseButton1Click:Connect(function()
        alive = false
        gui:Destroy()
    end)

    mk("Frame", {
        Position = UDim2.fromOffset(0, 48),
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Theme.Outline,
    }, main)

    drag(header, main)

    local side = mk("Frame", {
        Position = UDim2.fromOffset(8, 56),
        Size = UDim2.fromOffset(124, self.H - 64),
        BackgroundTransparency = 1,
    }, main)

    local search = mk("TextBox", {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundColor3 = Theme.Input,
        Text = "",
        PlaceholderText = "🔍  Cari",
        PlaceholderColor3 = Theme.Muted,
        TextColor3 = Theme.Text,
        TextSize = 12,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, side)
    corner(search, 8)
    stroke(search)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 10) }, search)
    self.search = search

    local menu = mk("Frame", {
        Position = UDim2.fromOffset(0, 34),
        Size = UDim2.new(1, 0, 1, -34),
        BackgroundTransparency = 1,
    }, side)
    mk("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, menu)
    self.menu = menu

    local content = mk("Frame", {
        Position = UDim2.fromOffset(140, 56),
        Size = UDim2.fromOffset(self.W - 148, self.H - 64),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
    }, main)
    self.content = content

    local toast = mk("Frame", {
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -12, 1, -12),
        Size = UDim2.fromOffset(260, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
    }, gui)
    mk("UIListLayout", { Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom }, toast)
    self.toast = toast

    return self
end

function Lib:Notify(title, desc, color)
    local box = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Card,
        BackgroundTransparency = 0.05,
    }, self.toast)
    corner(box, 8)
    stroke(box, color or Theme.Accent, 0.3)
    mk("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
    }, box)
    mk("UIListLayout", { Padding = UDim.new(0, 4) }, box)
    mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = title or "",
        TextColor3 = color or Theme.Text,
        TextSize = 12,
        FontFace = F.B,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, box)
    mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = desc or "",
        TextColor3 = Theme.Muted,
        TextSize = 11,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, box)

    task.delay(3, function()
        pcall(function()
            TweenService:Create(box, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
        end)
        task.wait(0.25)
        box:Destroy()
    end)
end

function Lib:Page(name, icon, order)
    local P = { rows = {}, n = 0 }
    P.frame = mk("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Theme.Accent,
        CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = false,
    }, self.content)
    mk("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, P.frame)
    mk("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 8) }, P.frame)

    P.item = mk("TextButton", {
        LayoutOrder = order or 99,
        Size = UDim2.new(1, 0, 0, 31),
        BackgroundColor3 = Theme.Tile,
        BackgroundTransparency = 1,
        Text = "",
    }, self.menu)
    corner(P.item, 8)
    mk("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.fromOffset(22, 31),
        BackgroundTransparency = 1,
        Text = icon or "•",
        TextSize = 15,
    }, P.item)
    P.label = mk("TextLabel", {
        Position = UDim2.fromOffset(36, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = name,
        TextColor3 = Theme.Muted,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, P.item)
    P.bar = mk("Frame", {
        Size = UDim2.fromOffset(3, 16),
        Position = UDim2.new(0, -7, 0.5, -8),
        BackgroundColor3 = Theme.Accent,
        Visible = false,
    }, P.item)
    corner(P.bar, 2)

    P.item.MouseButton1Click:Connect(function() self:Select(name) end)
    self.pages[name] = P
    if not self.current then self:Select(name) end
    return P
end

function Lib:Select(name)
    self.current = name
    for n, P in pairs(self.pages) do
        local on = (n == name)
        P.frame.Visible = on
        P.bar.Visible = on
        P.item.BackgroundTransparency = on and 0 or 1
        P.label.TextColor3 = on and Theme.Text or Theme.Muted
    end
    self:ApplySearch()
end

function Lib:ApplySearch()
    local q = string.lower(self.search.Text or "")
    local P = self.pages[self.current]
    if not P then return end
    for _, r in ipairs(P.rows) do
        r.frame.Visible = (q == "" or string.find(r.key, q, 1, true) ~= nil)
    end
end

function Lib:Section(P, icon, title, open)
    P.n = P.n + 1
    local wrap = mk("Frame", {
        LayoutOrder = P.n,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
    }, P.frame)
    mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, wrap)

    local head = mk("TextButton", {
        LayoutOrder = 1,
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
    }, wrap)
    mk("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center,
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, head)

    local chev = mk("TextLabel", {
        LayoutOrder = 1,
        Size = UDim2.fromOffset(12, 22),
        BackgroundTransparency = 1,
        Text = open and "▾" or "▸",
        TextColor3 = Theme.Muted,
        TextSize = 11,
    }, head)
    mk("TextLabel", {
        LayoutOrder = 2,
        Size = UDim2.fromOffset(18, 22),
        BackgroundTransparency = 1,
        Text = icon or "•",
        TextSize = 14,
    }, head)
    mk("TextLabel", {
        LayoutOrder = 3,
        Size = UDim2.new(0, 0, 0, 22),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = title or "",
        TextColor3 = Theme.Text,
        TextSize = 12,
        FontFace = F.B,
    }, head)
    mk("Frame", {
        LayoutOrder = 4,
        Size = UDim2.new(1, -100, 0, 1),
        BackgroundColor3 = Theme.Outline,
    }, head)

    local card = mk("Frame", {
        LayoutOrder = 2,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Card,
        Visible = open and true or false,
    }, wrap)
    corner(card, 10)
    mk("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
    }, card)
    mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, card)

    head.MouseButton1Click:Connect(function()
        card.Visible = not card.Visible
        chev.Text = card.Visible and "▾" or "▸"
    end)
    return { frame = card, rows = P.rows, n = 0 }
end

function Lib:Row(S, title, desc, rightW)
    S.n = S.n + 1
    local row = mk("Frame", {
        LayoutOrder = S.n,
        Size = UDim2.new(1, 0, 0, desc and 44 or 34),
        BackgroundColor3 = Theme.Tile,
    }, S.frame)
    corner(row, 8)
    local tw = -(rightW or 56) - 18
    mk("TextLabel", {
        Position = UDim2.fromOffset(10, desc and 5 or 0),
        Size = UDim2.new(1, tw, 0, desc and 18 or 34),
        BackgroundTransparency = 1,
        Text = title or "",
        TextColor3 = Theme.Text,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, row)
    if desc then
        mk("TextLabel", {
            Position = UDim2.fromOffset(10, 23),
            Size = UDim2.new(1, tw, 0, 15),
            BackgroundTransparency = 1,
            Text = desc,
            TextColor3 = Theme.Muted,
            TextSize = 10,
            FontFace = F.R,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, row)
    end
    S.rows[#S.rows + 1] = {
        frame = row,
        key = string.lower((title or "") .. " " .. (desc or "")),
    }
    return row
end

function Lib:Toggle(S, title, desc, default, cb)
    local stateVal = default == true
    local row = self:Row(S, title, desc, 44)
    local pill = mk("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(38, 20),
        BackgroundColor3 = stateVal and Theme.Accent or Theme.Outline,
    }, row)
    corner(pill, 10)
    local knob = mk("Frame", {
        Position = stateVal and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.new(1, 1, 1),
    }, pill)
    corner(knob, 7)

    local function set(v)
        stateVal = v
        pill.BackgroundColor3 = v and Theme.Accent or Theme.Outline
        local goal = v and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
        pcall(function() TweenService:Create(knob, TweenInfo.new(0.12), { Position = goal }):Play() end)
        if cb then cb(v) end
    end

    local click = mk("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
    }, row)
    click.MouseButton1Click:Connect(function() set(not stateVal) end)
    return set
end

function Lib:Button(S, title, desc, color, cb)
    local row = self:Row(S, title, desc, 80)
    local b = mk("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(72, 24),
        BackgroundColor3 = color or Theme.Accent,
        Text = "Jalankan",
        TextColor3 = Color3.new(1, 1, 1),
        TextSize = 11,
        FontFace = F.B,
    }, row)
    corner(b, 7)
    b.MouseButton1Click:Connect(function()
        if cb then cb() end
    end)
    return b
end

function Lib:Input(S, title, desc, default, ph, cb)
    local row = self:Row(S, title, desc, 112)
    local box = mk("TextBox", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(104, 24),
        BackgroundColor3 = Theme.Input,
        Text = tostring(default or ""),
        PlaceholderText = ph or "",
        PlaceholderColor3 = Theme.Muted,
        TextColor3 = Theme.Text,
        TextSize = 11,
        ClearTextOnFocus = false,
    }, row)
    corner(box, 7)
    stroke(box, Theme.Accent, 0.55)
    box.FocusLost:Connect(function()
        if cb then cb(box.Text) end
    end)
    return box
end

function Lib:Label(S, text)
    S.n = S.n + 1
    local l = mk("TextLabel", {
        LayoutOrder = S.n,
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        Text = text or "",
        TextColor3 = Theme.Muted,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, S.frame)
    return l
end

-- ========== INIT UI ==========
local UI = Lib.new({
    Title = "YantoHub",
    Icon = "Y",
    Width = 520,
    Height = 360,
})

-- Halaman 1: Anti-AFK & Activity
local home = UI:Page("Anti-AFK", "🛡️", 1)
local s1 = UI:Section(home, "⏱️", "Anti-AFK 2 Menit", true)

UI:Toggle(s1, "Aktifkan Anti-AFK", "Mencegah idle kick (default ON)", settings.antiAfk, function(v)
    settings.antiAfk = v
    if v then
        AntiAFK.touch()
        UI:Notify("Anti-AFK", "Aktif — tap otomatis berjalan", Theme.Ok)
    else
        UI:Notify("Anti-AFK", "Nonaktif", Theme.Warn)
    end
end)

UI:Input(s1, "Tap Interval", "Detik antar tap virtual (default 15)", settings.tapInterval, "15", function(v)
    local n = tonumber(v)
    if n and n >= 5 then
        settings.tapInterval = n
        UI:Notify("Anti-AFK", "Interval tap: " .. tostring(n) .. "s", Theme.Accent2)
    end
end)

UI:Input(s1, "Idle Limit", "Batas idle sebelum dipaksa tap (default 120 = 2 menit)", settings.idleLimit, "120", function(v)
    local n = tonumber(v)
    if n and n >= 30 then
        settings.idleLimit = n
        UI:Notify("Anti-AFK", "Idle limit: " .. tostring(n) .. "s", Theme.Accent2)
    end
end)

UI:Button(s1, "Test Tap Sekarang", "Langsung lakukan tap virtual", Theme.Accent2, function()
    doVirtualTap()
    AntiAFK.touch()
    UI:Notify("Anti-AFK", "Tap virtual dikirim!", Theme.Ok)
end)

-- Halaman 2: Farm / Crate
local farmPage = UI:Page("Farm", "⚔️", 2)
local s2 = UI:Section(farmPage, "📦", "Auto Crate (Contoh)", true)
local crateBox = UI:Input(s2, "Nama Crate", "WoodenCrate / SilverCrate", "WoodenCrate", "WoodenCrate", nil)
local amountBox = UI:Input(s2, "Jumlah", "Berapa crate per buka", "3", "3", nil)

UI:Button(s2, "Start Auto Crate", "Jalankan loop crate + anti-AFK", Theme.Accent, function()
    local crateName = crateBox.Text ~= "" and crateBox.Text or "WoodenCrate"
    local amount = tonumber(amountBox.Text) or 3
    UI:Notify("Farm", "Auto Crate dimulai: " .. crateName .. " x" .. amount, Theme.Ok)
    task.spawn(function()
        exampleAutoCrate(crateName, amount)
    end)
end)

UI:Button(s2, "Stop / Cek Idle", "Tampilkan status idle sekarang", Theme.Warn, function()
    local idle = tick() - state.lastActivity
    UI:Notify("Status", string.format("Idle: %.1fs | Total tap: %d", idle, state.afkTaps), Theme.Warn)
end)

-- ========== CLEANUP ==========
env.__YantoHubCleanup = function()
    alive = false
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() UI.gui:Destroy() end)
end