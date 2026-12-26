--[[ YANTO BOOST v1.6: hemat CPU + webhook training. Tanpa anti-AFK.
     URL webhook JANGAN ditulis di sini. Isi lewat getgenv().WEBHOOK ]]
local FPS          = 8      -- farm macet? naikkan ke 10 atau 15
local MENIT        = 5      -- jeda laporan webhook
local SAPU         = true   -- bersihkan tekstur/suara SEKALI
local HAPUS_PLAYER = false  -- true = sembunyikan player lain (hemat CPU)

if not game:IsLoaded() then game.Loaded:Wait() end
local RS      = game:GetService("RunService")
local Http    = game:GetService("HttpService")
local Players = game:GetService("Players")
local LP      = Players.LocalPlayer
local env     = (getgenv and getgenv()) or _G

if env.__YantoBoostCleanup then pcall(env.__YantoBoostCleanup) end
local id = {}
env.__YantoHook = id        -- mematikan loop webhook lama
local conns = {}
local function hook(sig, fn) conns[#conns + 1] = sig:Connect(fn) end

-- ========== BOOST ==========
if setfpscap then pcall(setfpscap, FPS) end
pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
pcall(function() UserSettings():GetService("UserGameSettings").MasterVolume = 0 end)
pcall(function() game:GetService("Lighting").GlobalShadows = false end)

local parent
pcall(function() parent = gethui and gethui() end)
parent = parent or LP:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.Parent = "YantoLite", false, parent
local btn = Instance.new("TextButton")
btn.Size = UDim2.fromOffset(90, 30)
btn.Position = UDim2.new(0, 10, 0.3, 0)
btn.BackgroundColor3 = Color3.fromRGB(16, 26, 38)
btn.TextColor3 = Color3.fromRGB(57, 255, 136)
btn.TextSize = 12
btn.Parent = gui

local lihat = false
local function render()
    pcall(function() RS:Set3DRenderingEnabled(lihat) end)
    btn.Text = lihat and "3D: ON" or "3D: OFF"
end
btn.Activated:Connect(function() lihat = not lihat; render() end)
render()

local function strip(d)
    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
        d.Enabled = false
    elseif d:IsA("Sound") then
        d.Volume, d.SoundId = 0, ""
    elseif d:IsA("Decal") then
        d.Texture = ""
    elseif d:IsA("MeshPart") then
        d.TextureID = ""
    elseif d:IsA("SurfaceAppearance") then
        d:Destroy()
    end
end
if SAPU then
    task.spawn(function()
        task.wait(math.random(5, 30))
        for i, d in ipairs(workspace:GetDescendants()) do
            pcall(strip, d)
            if i % 200 == 0 then task.wait() end
        end
    end)
end

if HAPUS_PLAYER then
    local function buang(c)
        task.delay(1, function() pcall(function() c:Destroy() end) end)
    end
    local function pantau(p)
        if p == LP then return end
        hook(p.CharacterAdded, buang)
        if p.Character then buang(p.Character) end
    end
    hook(Players.PlayerAdded, pantau)
    for _, p in ipairs(Players:GetPlayers()) do pantau(p) end
end

-- ========== WEBHOOK ==========
local URL  = env.WEBHOOK
local send = request or http_request

local function kirim(teks)
    pcall(send, {
        Url = URL, Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = Http:JSONEncode({ content = "**" .. LP.Name .. "** | " .. teks }),
    })
end

local function bacaStrength()
    for _, d in ipairs(LP:GetDescendants()) do
        if d:IsA("ValueBase") and d.Name:lower():find("strength") then
            return d.Value
        end
    end
    for nama, nilai in pairs(LP:GetAttributes()) do
        if nama:lower():find("strength") then return nilai end
    end
end

if URL and send then
    hook(game:GetService("GuiService").ErrorMessageChanged, function(msg)
        if msg ~= "" then kirim("KELUAR: " .. msg) end
    end)
    task.spawn(function()
        local lama = bacaStrength()
        kirim("mulai dipantau | Strength: " .. tostring(lama))
        while true do
            task.wait(MENIT * 60)
            if env.__YantoHook ~= id then break end
            local baru = bacaStrength()
            if baru == nil then
                kirim("Strength tidak ketemu")
            elseif baru ~= lama then
                kirim("TRAINING (" .. tostring(lama) .. " > " .. tostring(baru) .. ")")
            else
                kirim("TIDAK TRAINING (tetap " .. tostring(baru) .. ")")
            end
            lama = baru
        end
    end)
else
    warn("[YantoBoost] webhook mati: WEBHOOK kosong / request tidak didukung")
end

env.__YantoBoostCleanup = function()
    env.__YantoHook = nil
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(function() RS:Set3DRenderingEnabled(true) end)
    gui:Destroy()
    env.__YantoBoostCleanup = nil
end

print("[YantoBoost v1.6] aktif")
