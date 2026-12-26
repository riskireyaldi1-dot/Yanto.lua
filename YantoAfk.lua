--[[ YANTO BOOST v1.4 LITE (multi-akun)
     Langsung hemat maksimal saat dijalankan. Tanpa anti-AFK.
     Perubahan grafik permanen sampai rejoin (biar irit RAM).
]]

-- ========== SETTING ==========
local CFG = {
    FPS          = 10,     -- 5 / 10 / 15 / 30
    LAYAR_MATI   = true,   -- matikan render 3D saat start
    HAPUS_PLAYER = false,  -- true = sembunyikan player lain (akun samping)
}

if not game:IsLoaded() then game.Loaded:Wait() end

local Players  = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local WS       = game:GetService("Workspace")
local RS       = game:GetService("RunService")
local LP       = Players.LocalPlayer
local env      = (getgenv and getgenv()) or _G

-- bersihkan versi sebelumnya (termasuk v1.3)
if env.__YantoBoostCleanup then pcall(env.__YantoBoostCleanup) end

local alive, conns = true, {}
local function hook(signal, fn)
    conns[#conns + 1] = signal:Connect(fn)
end
local function set(obj, prop, val)
    pcall(function() obj[prop] = val end)
end
local function capFps(n)
    if type(setfpscap) == "function" then pcall(setfpscap, n) end
end

-- ========== PEMBERSIH ==========
local EFEK = {
    ParticleEmitter = true, Trail = true, Beam = true,
    Fire = true, Smoke = true, Sparkles = true,
}

local function strip(d)
    if EFEK[d.ClassName] then
        d.Enabled = false
    elseif d:IsA("Sound") then
        d.Volume = 0
        d.SoundId = ""
    elseif d:IsA("Decal") then          -- termasuk Texture
        d.Transparency = 1
        d.Texture = ""
    elseif d:IsA("SurfaceAppearance") or d:IsA("PostEffect")
        or d:IsA("Atmosphere") or d:IsA("Sky") or d:IsA("Clouds") then
        d:Destroy()
    elseif d:IsA("SpecialMesh") then
        d.TextureId = ""
    elseif d:IsA("BasePart") and not d:IsA("Terrain") then
        d.Material = Enum.Material.Plastic
        d.Reflectance = 0
        d.CastShadow = false
        if d:IsA("MeshPart") then d.TextureID = "" end
    end
end

local function clean(d) pcall(strip, d) end

local function sweep(root)
    local list = root:GetDescendants()
    for i = 1, #list do
        if not alive then return end
        clean(list[i])
        if i % 300 == 0 then task.wait() end   -- dicicil biar tidak freeze
    end
end

-- ========== BOOST ==========
set(Lighting, "GlobalShadows", false)
set(Lighting, "FogEnd", 1e6)
set(Lighting, "EnvironmentDiffuseScale", 0)
set(Lighting, "EnvironmentSpecularScale", 0)

pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
pcall(function()
    UserSettings():GetService("UserGameSettings").MasterVolume = 0
end)
pcall(function()
    game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)

local terrain = WS:FindFirstChildOfClass("Terrain")
if terrain then
    set(terrain, "WaterWaveSize", 0)
    set(terrain, "WaterWaveSpeed", 0)
    set(terrain, "WaterReflectance", 0)
    if sethiddenproperty then
        pcall(sethiddenproperty, terrain, "Decoration", false)
    end
end

hook(WS.DescendantAdded, clean)
hook(Lighting.DescendantAdded, clean)
task.spawn(function() sweep(Lighting); sweep(WS) end)

-- ========== HAPUS PLAYER LAIN ==========
local function buang(char)
    if not (alive and CFG.HAPUS_PLAYER) then return end
    task.delay(0.5, function() pcall(function() char:Destroy() end) end)
end
local function pantau(plr)
    if plr == LP then return end
    hook(plr.CharacterAdded, buang)
    if plr.Character then buang(plr.Character) end
end
hook(Players.PlayerAdded, pantau)
for _, plr in ipairs(Players:GetPlayers()) do pantau(plr) end

-- ========== UI ==========
local parent
pcall(function() parent = gethui and gethui() end)
parent = parent or LP:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "YantoBoostUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = parent

local BG, PANEL = Color3.fromRGB(8, 12, 18), Color3.fromRGB(18, 28, 40)
local NEON, TEXT = Color3.fromRGB(57, 255, 136), Color3.fromRGB(230, 245, 240)

local black = Instance.new("Frame")
black.Size = UDim2.fromScale(1, 1)
black.BackgroundColor3 = Color3.new(0, 0, 0)
black.BorderSizePixel = 0
black.ZIndex = 0
black.Parent = gui

local function make(class, props, par)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = par
    if class ~= "UIStroke" and class ~= "UICorner" then
        Instance.new("UICorner", o).CornerRadius = UDim.new(0, 8)
    end
    return o
end

local main = make("Frame", {
    Size = UDim2.fromOffset(180, 164), Position = UDim2.new(0, 12, 0.2, 0),
    BackgroundColor3 = BG, BorderSizePixel = 0, ZIndex = 2,
    Active = true, Draggable = true,
}, gui)
make("UIStroke", { Color = NEON, Transparency = 0.4 }, main)

local function button(y, h, par, cb)
    local b = make("TextButton", {
        Size = UDim2.new(1, -16, 0, h), Position = UDim2.fromOffset(8, y),
        BackgroundColor3 = PANEL, BorderSizePixel = 0, TextColor3 = TEXT,
        Font = Enum.Font.GothamBold, TextSize = 12,
    }, par)
    b.Activated:Connect(cb)
    return b
end

local status = make("TextLabel", {
    Size = UDim2.new(1, -48, 0, 32), Position = UDim2.fromOffset(10, 2),
    BackgroundTransparency = 1, TextColor3 = NEON,
    Font = Enum.Font.GothamBold, TextSize = 11,
    TextXAlignment = Enum.TextXAlignment.Left, Text = "YantoBoost",
}, main)

local pill = make("TextButton", {
    Size = UDim2.fromOffset(36, 36), Position = UDim2.new(0, 12, 0.2, 0),
    BackgroundColor3 = BG, TextColor3 = NEON, Text = "⚡",
    TextSize = 18, Visible = false, ZIndex = 2,
}, gui)

local minBtn = button(6, 24, main, function()
    main.Visible = false
    pill.Position = main.Position
    pill.Visible = true
end)
minBtn.Size = UDim2.fromOffset(28, 24)
minBtn.Position = UDim2.new(1, -36, 0, 6)
minBtn.Text = "–"
pill.Activated:Connect(function()
    pill.Visible = false
    main.Visible = true
end)

local layarBtn, fpsBtn, playerBtn

local function render()
    pcall(function() RS:Set3DRenderingEnabled(not CFG.LAYAR_MATI) end)
    black.Visible = CFG.LAYAR_MATI
    capFps(CFG.FPS)
    layarBtn.Text = CFG.LAYAR_MATI and "Layar 3D: MATI" or "Layar 3D: NYALA"
    fpsBtn.Text = "FPS cap: " .. CFG.FPS
    playerBtn.Text = CFG.HAPUS_PLAYER and "Hapus player: ON" or "Hapus player: OFF"
end

layarBtn = button(38, 36, main, function()
    CFG.LAYAR_MATI = not CFG.LAYAR_MATI
    render()
end)
fpsBtn = button(80, 36, main, function()
    local nextFps = { [5] = 10, [10] = 15, [15] = 30, [30] = 5 }
    CFG.FPS = nextFps[CFG.FPS] or 10
    render()
end)
playerBtn = button(122, 34, main, function()
    CFG.HAPUS_PLAYER = not CFG.HAPUS_PLAYER
    if CFG.HAPUS_PLAYER then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP and plr.Character then buang(plr.Character) end
        end
    end
    render()
end)
render()

-- monitor RAM, update tiap 5 detik (tanpa loop per-frame)
task.spawn(function()
    local stats = game:GetService("Stats")
    while alive do
        pcall(function()
            status.Text = "⚡ v1.4\nRAM: " .. math.floor(stats:GetTotalMemoryUsageMb()) .. " MB"
        end)
        task.wait(5)
    end
end)

env.__YantoBoostCleanup = function()
    alive = false
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(function() RS:Set3DRenderingEnabled(true) end)
    capFps(60)
    gui:Destroy()
    env.__YantoBoostCleanup = nil
end

print("[YantoBoost v1.4] aktif")
