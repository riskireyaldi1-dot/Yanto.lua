--[[
    Custom UI Library — self-contained, no external dependencies
    Cocok untuk Delta Executor / Roblox
]]

local Players           = game:GetService("Players")
local UserInputService  = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local CoreGui           = game:GetService("CoreGui")
local LocalPlayer       = Players.LocalPlayer

-- ========== THEME ==========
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

-- ========== HELPER ==========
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
    handle.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging, startIn, startPos = true, i.Position, target.Position
            i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - startIn
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                                        startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
end

-- ========== LIBRARY ==========
local Lib = {}
Lib.__index = Lib

function Lib.new(opts)
    opts = opts or {}
    local self = setmetatable({}, Lib)
    self.W = opts.Width or 520
    self.H = opts.Height or 360
    self.pages = {}
    self.refresh = {}
    self.live = {}
    self.current = nil

    local gui = mk("ScreenGui", {
        Name = opts.Name or "CustomUI",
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

    -- Header
    local header = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 48),
        BackgroundTransparency = 1,
        Active = true,
    }, main)
    self.header = header

    local logo = mk("Frame", {
        Position = UDim2.fromOffset(12, 12),
        Size = UDim2.fromOffset(24, 24),
        BackgroundColor3 = Theme.Accent,
    }, header)
    corner(logo, 7)
    mk("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = opts.Icon or "S",
        TextColor3 = Color3.new(1, 1, 1),
        TextSize = 14,
        FontFace = F.B,
    }, logo)

    mk("TextLabel", {
        Position = UDim2.fromOffset(46, 0),
        Size = UDim2.fromOffset(160, 48),
        BackgroundTransparency = 1,
        Text = opts.Title or "CustomUI",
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
    closeB.MouseButton1Click:Connect(function() gui:Destroy() end)

    local minB = mk("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -40, 0.5, 0),
        Size = UDim2.fromOffset(26, 26),
        BackgroundTransparency = 1,
        Text = "—",
        TextColor3 = Theme.Muted,
        TextSize = 13,
    }, header)
    self.minB = minB

    mk("Frame", {
        Position = UDim2.fromOffset(0, 48),
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Theme.Outline,
    }, main)

    drag(header, main)

    -- Sidebar
    local side = mk("Frame", {
        Position = UDim2.fromOffset(8, 56),
        Size = UDim2.fromOffset(124, self.H - 64),
        BackgroundTransparency = 1,
    }, main)
    self.side = side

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

    -- Content
    local content = mk("Frame", {
        Position = UDim2.fromOffset(140, 56),
        Size = UDim2.fromOffset(self.W - 148, self.H - 64),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
    }, main)
    self.content = content

    -- Toast container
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

-- ========== NOTIFY ==========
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
            for _, c in ipairs(box:GetDescendants()) do
                if c:IsA("TextLabel") then
                    TweenService:Create(c, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
                end
            end
        end)
        task.wait(0.25)
        box:Destroy()
    end)
end

-- ========== PAGE ==========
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
    mk("UIPadding", {
        PaddingRight = UDim.new(0, 6),
        PaddingBottom = UDim.new(0, 8),
    }, P.frame)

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

    P.item.MouseButton1Click:Connect(function()
        self:Select(name)
    end)

    self.pages[name] = P

    if not self.current then
        self:Select(name)
    end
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

-- ========== COMPONENTS ==========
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
    local state = default == true
    local row = self:Row(S, title, desc, 44)
    local pill = mk("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(38, 20),
        BackgroundColor3 = state and Theme.Accent or Theme.Outline,
    }, row)
    corner(pill, 10)
    local knob = mk("Frame", {
        Position = state and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.new(1, 1, 1),
    }, pill)
    corner(knob, 7)

    local function set(v)
        state = v
        pill.BackgroundColor3 = v and Theme.Accent or Theme.Outline
        local goal = v and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
        pcall(function()
            TweenService:Create(knob, TweenInfo.new(0.12), { Position = goal }):Play()
        end)
        if cb then cb(v) end
    end

    local click = mk("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
    }, row)
    click.MouseButton1Click:Connect(function() set(not state) end)

    self.refresh[#self.refresh + 1] = function() set(state) end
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

function Lib:Slider(S, title, desc, min, max, default, cb)
    local row = self:Row(S, title, desc, 90)
    local val = mk("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(60, 22),
        BackgroundTransparency = 1,
        Text = tostring(default),
        TextColor3 = Theme.Accent,
        TextSize = 11,
        FontFace = F.B,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, row)

    local bar = mk("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(104, 6),
        BackgroundColor3 = Theme.Input,
    }, row)
    corner(bar, 3)
    local fill = mk("Frame", {
        Size = UDim2.new((default - min) / (max - min), 0, 1, 0),
        BackgroundColor3 = Theme.Accent,
    }, bar)
    corner(fill, 3)

    local val2 = mk("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, -14),
        Size = UDim2.fromOffset(60, 14),
        BackgroundTransparency = 1,
        Text = "",
        TextColor3 = Theme.Accent,
        TextSize = 10,
    }, row)

    local dragging = false
    local function update(x)
        local p = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        local v = min + (max - min) * p
        v = math.floor(v * 100) / 100
        fill.Size = UDim2.new(p, 0, 1, 0)
        val.Text = tostring(v)
        val2.Text = tostring(v)
        if cb then cb(v) end
    end

    bar.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            update(i.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            update(i.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1) then
            dragging = false
        end
    end)
    return val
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

function Lib:Destroy()
    pcall(function() self.gui:Destroy() end)
end

-- ========== EXAMPLE ==========
local UI = Lib.new({
    Title = "My Custom UI",
    Icon = "S",
    Width = 520,
    Height = 360,
})

-- Page 1: Home
local home = UI:Page("Home", "🏠", 1)
local s1 = UI:Section(home, "⚙️", "Pengaturan", true)
UI:Toggle(s1, "Auto Farm", "Aktifkan auto farm", false, function(v)
    print("Auto Farm:", v)
end)
UI:Toggle(s1, "Auto Speed", "Percepat game", true, function(v)
    print("Auto Speed:", v)
end)
UI:Slider(s1, "Delay", "Jeda antar aksi (detik)", 0.1, 5, 1, function(v)
    print("Delay:", v)
end)
UI:Input(s1, "Nama File", "Nama script", "default.lua", "nama.lua", function(v)
    print("Input:", v)
end)
UI:Button(s1, "Jalankan", "Mulai eksekusi", Theme.Accent, function()
    UI:Notify("Berhasil", "Script dijalankan!", Theme.Ok)
end)

-- Page 2: About
local about = UI:Page("About", "ℹ️", 2)
local s2 = UI:Section(about, "📖", "Tentang", true)
UI:Label(s2, "Custom UI Library v1.0")
UI:Label(s2, "Dibuat tanpa library eksternal")
UI:Button(s2, "Info", "Tampilkan notifikasi", Theme.Accent2, function()
    UI:Notify("Info", "Ini contoh notifikasi custom.", Theme.Warn)
end)
