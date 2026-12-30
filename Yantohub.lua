--[[ YANTO FARM v2.0 — Roll for Cars (executor)
     Auto farm heuristik + boost CPU + audit runtime. WEBHOOK DIHAPUS.
     Butuh executor: getconnections/firesignal/VIM (Delta/Codex dll mendukung).
     Tombol DUMP -> tulis YANTO_AUDIT.txt (kirim ke pembuat script untuk tuning). ]]

local CFG = {
    FPS           = 8,     -- farm macet? naikkan 10-15
    SAPU          = true,  -- bersihkan efek sekali
    HAPUS_PLAYER  = false, -- sembunyikan player lain (lokal saja)
    FARM          = true,  -- auto farm aktif saat start
    ROLL_DELAY    = 0.4,   -- jeda tekan Roll
    OPEN_DELAY    = 0.6,   -- jeda tekan Unbox/Open
    EQUIP_DELAY   = 6,     -- jeda Equip Best
    MERGE_DELAY   = 8,     -- jeda Merge
    UPGRADE       = false, -- true = auto upgrade (hati2: pakai cash!)
    UPGRADE_DELAY = 15,
    KODE          = true,  -- auto redeem kode saat start
    ANTI_AFK      = true,  -- tahan idle-kick 20 menit
    REJOIN        = true,  -- auto rejoin saat kick (perlu auto-execute executor)
    DUMP_AWAL     = false, -- true = langsung tulis file audit saat start
}

if not game:IsLoaded() then game.Loaded:Wait() end

local RS       = game:GetService("RunService")
local Players  = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local GuiSvc   = game:GetService("GuiService")
local TP       = game:GetService("TeleportService")
local VIM      = game:GetService("VirtualInputManager")
local VU       = game:GetService("VirtualUser")
local RepS     = game:GetService("ReplicatedStorage")
local LP       = Players.LocalPlayer
local env      = (getgenv and getgenv()) or _G

-- ===== kill-switch run lama (anti dobel) =====
if env.__YantoCleanup then pcall(env.__YantoCleanup) end
local id = {}
env.__YantoToken = id
env.__YantoCFG = CFG
local function alive() return env.__YantoToken == id end

local conns = {}
local function hook(sig, fn) conns[#conns + 1] = sig:Connect(fn) end

-- ===== BOOST (simpan nilai lama untuk restore) =====
local UGS
pcall(function() UGS = UserSettings():GetService("UserGameSettings") end)
local oldVol, oldQual, oldShadows
pcall(function() oldVol = UGS.MasterVolume end)
pcall(function() oldQual = UGS.SavedQualityLevel end)
pcall(function() oldShadows = Lighting.GlobalShadows end)

if setfpscap then pcall(setfpscap, CFG.FPS) end
pcall(function() UGS.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1 end) -- FIX: cara lama gagal diam2
pcall(function() UGS.MasterVolume = 0 end)
pcall(function() Lighting.GlobalShadows = false end)

-- ===== GUI PANEL =====
local parent
pcall(function() parent = gethui and gethui() end)
parent = parent or LP:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.Parent = "YantoFarm", false, parent
local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(140, 150)
frame.Position = UDim2.new(0, 10, 0.25, 0)
frame.BackgroundColor3 = Color3.fromRGB(16, 26, 38)
frame.BorderSizePixel = 0
frame.Parent = gui

local function tombol(teks, y)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(120, 28)
    b.Position = UDim2.fromOffset(10, y)
    b.BackgroundColor3 = Color3.fromRGB(28, 44, 62)
    b.TextColor3 = Color3.fromRGB(57, 255, 136)
    b.TextSize = 12
    b.Text = teks
    b.Parent = frame
    return b
end
local bTiga = tombol("3D: OFF", 8)
local bFarm = tombol("FARM: ON", 42)
local bDump = tombol("DUMP AUDIT", 76)
local status = Instance.new("TextLabel")
status.Size = UDim2.fromOffset(120, 34)
status.Position = UDim2.fromOffset(10, 110)
status.BackgroundTransparency = 1
status.TextColor3 = Color3.fromRGB(200, 220, 235)
status.TextSize = 11
status.TextWrapped = true
status.Text = "siap"
status.Parent = frame

local lihat = false
local function render()
    pcall(function() RS:Set3DRenderingEnabled(lihat) end)
    bTiga.Text = lihat and "3D: ON" or "3D: OFF"
end
hook(bTiga.Activated, function() lihat = not lihat; render() end)
render()

local farmOn = CFG.FARM
bFarm.Text = farmOn and "FARM: ON" or "FARM: OFF"
hook(bFarm.Activated, function()
    farmOn = not farmOn
    bFarm.Text = farmOn and "FARM: ON" or "FARM: OFF"
end)

-- ===== SAPU EFEK (sekali, ikut mati saat re-run) =====
local function strip(d)
    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
        d.Enabled = false
    elseif d:IsA("Sound") then
        d.Volume, d.SoundId = 0, ""
    elseif d:IsA("Decal") or d:IsA("Texture") then
        d.Texture = ""
    elseif d:IsA("MeshPart") then
        d.TextureID = ""
    elseif d:IsA("SpecialMesh") then
        d.TextureId = ""
    elseif d:IsA("SurfaceAppearance") or d:IsA("PostEffect") then
        d:Destroy()
    end
end
if CFG.SAPU then
    task.spawn(function()
        task.wait(math.random(5, 30))
        for _, root in ipairs({workspace, Lighting}) do
            for i, d in ipairs(root:GetDescendants()) do
                if not alive() then return end -- FIX: sweep lama ikut mati
                pcall(strip, d)
                if i % 200 == 0 then task.wait() end
            end
        end
    end)
end

if CFG.HAPUS_PLAYER then
    local function buang(c)
        task.delay(1, function()
            if alive() then pcall(function() c:Destroy() end) end
        end)
    end
    local function pantau(p)
        if p == LP then return end
        hook(p.CharacterAdded, buang)
        if p.Character then buang(p.Character) end
    end
    hook(Players.PlayerAdded, pantau)
    for _, p in ipairs(Players:GetPlayers()) do pantau(p) end
end

-- ===== MESIN KLIK HEURISTIK =====
local function kelihatan(o)
    if not o.Visible or not o.Active then return false end
    if o.AbsoluteSize.X < 2 then return false end
    local p = o.Parent
    while p and p:IsA("GuiObject") do
        if not p.Visible then return false end
        p = p.Parent
    end
    local sg = o:FindFirstAncestorOfClass("ScreenGui")
    if sg and not sg.Enabled then return false end
    return true
end

local function tekan(b)
    local ok = false
    if getconnections then
        for _, nama in ipairs({"Activated", "MouseButton1Click"}) do
            pcall(function()
                for _, c in ipairs(getconnections(b[nama])) do
                    pcall(function() c:Fire() end)
                    ok = true
                end
            end)
        end
    end
    if not ok and firesignal then
        if pcall(firesignal, b.Activated) then ok = true end
    end
    if not ok then -- fallback: klik koordinat layar
        pcall(function()
            local inset = GuiSvc:GetGuiInset()
            local p = b.AbsolutePosition + b.AbsoluteSize / 2 + inset
            VIM:SendMouseButtonEvent(p.X, p.Y, 0, true, game, 0)
            task.wait(0.05)
            VIM:SendMouseButtonEvent(p.X, p.Y, 0, false, game, 0)
        end)
        ok = true
    end
    return ok
end

local buttons, lastScan = {}, 0
local function refresh()
    if os.clock() - lastScan < 5 then return end
    lastScan = os.clock()
    buttons = {}
    for _, d in ipairs(LP.PlayerGui:GetDescendants()) do
        if d:IsA("GuiButton") and not d:IsDescendantOf(gui) then
            buttons[#buttons + 1] = d
        end
    end
end

-- JANGAN sentuh tombol berbahaya ini
local BLACK = {"shop","store","buy","robux","purchase","settings","close",
               "sell","delete","trade","gift","rebirth","reset"}
-- catatan: kalau tombol roll game ini bernama "Buy", hapus "buy" dari BLACK

local function label(b)
    local t = b.Name
    if b:IsA("TextButton") then t = t .. " " .. b.Text end
    return t:lower()
end

local function klikPola(pola)
    for _, b in ipairs(buttons) do
        if b.Parent and kelihatan(b) then
            local l, hitam = label(b), false
            for _, x in ipairs(BLACK) do
                if l:find(x, 1, true) then hitam = true; break end
            end
            if not hitam then
                for _, p in ipairs(pola) do
                    if l:find(p, 1, true) then
                        if tekan(b) then return true end
                    end
                end
            end
        end
    end
    return false
end

-- ===== LOOP AUTO FARM: claim > roll > unbox > equip best > merge =====
task.spawn(function()
    local last = {}
    local function boleh(k, d)
        local t = os.clock()
        if t - (last[k] or 0) >= d then last[k] = t; return true end
        return false
    end
    while alive() do
        task.wait(0.25)
        if farmOn then
            refresh()
            if boleh("claim", 3) then klikPola({"claim", "collect"}) end
            if boleh("roll", CFG.ROLL_DELAY) then klikPola({"roll"}) end
            if boleh("open", CFG.OPEN_DELAY) then klikPola({"unbox", "open"}) end
            if boleh("equip", CFG.EQUIP_DELAY) then
                klikPola({"equip best", "equipbest", "auto equip", "equip all"})
            end
            if boleh("merge", CFG.MERGE_DELAY) then klikPola({"merge"}) end
            if CFG.UPGRADE and boleh("up", CFG.UPGRADE_DELAY) then klikPola({"upgrade"}) end
        end
    end
end)

-- ===== STATUS CASH =====
local function bacaCash()
    local ls = LP:FindFirstChild("leaderstats")
    if ls then
        for _, v in ipairs(ls:GetChildren()) do
            if v:IsA("ValueBase") then
                local n = v.Name:lower()
                if n:find("cash",1,true) or n:find("money",1,true) or n:find("coin",1,true) then
                    return v.Value
                end
            end
        end
    end
end
task.spawn(function()
    while alive() do
        local c = bacaCash()
        status.Text = "Cash: " .. (c ~= nil and tostring(c) or "?")
            .. "\nFarm: " .. (farmOn and "ON" or "OFF")
        task.wait(2)
    end
end)

-- ===== AUTO REDEEM KODE (per 30 Des 2026) =====
local KODES = {"AEZAKMI","HESOYAM","ROCKETMAN","REALCODEUPDATE291","UPDATE291",
    "250KMEMBERS","22MVISITS","ADVENT25","ADVENT24","ADVENT23","200KCOMMUNITY",
    "UPDATE2POINT7","ADVENT22","BESTCOMMUNITY","10KMEMBERS","LADMIN","MISTAKE",
    "12MILLIONSVISITS","AUTOMERGE","8MILLIONVISITS","100KMEMBERS","5KCOMMUNITY"}

local function jalankanKode()
    lastScan = 0; refresh()
    klikPola({"codes"}) -- coba buka panel codes dulu
    task.wait(0.6)
    lastScan = 0; refresh()
    local tb
    for _, d in ipairs(LP.PlayerGui:GetDescendants()) do
        if d:IsA("TextBox") then
            local l = (d.Name .. " " .. (d.PlaceholderText or "")):lower()
            if l:find("code",1,true) or l:find("kode",1,true) then tb = d; break end
        end
    end
    if tb then
        for _, k in ipairs(KODES) do
            if not alive() then return end
            pcall(function() tb.Text = k end)
            task.wait(0.2)
            klikPola({"redeem"})
            task.wait(0.6)
        end
    else
        -- fallback: tembak remote redeem (nama ditebak, dibungkus pcall)
        local r
        for _, d in ipairs(RepS:GetDescendants()) do
            if d:IsA("RemoteEvent") then
                local l = d.Name:lower()
                if l:find("redeem",1,true) or l:find("code",1,true) then r = d; break end
            end
        end
        if r then
            for _, k in ipairs(KODES) do
                if not alive() then return end
                pcall(r.FireServer, r, k)
                task.wait(0.6)
            end
        end
    end
end
if CFG.KODE then
    task.spawn(function()
        task.wait(10)
        if alive() then jalankanKode() end
    end)
end

-- ===== DUMP AUDIT: kunci tuning v2.1 =====
local function dump()
    local L = {"== REMOTES (ReplicatedStorage) =="}
    for _, d in ipairs(RepS:GetDescendants()) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
            L[#L + 1] = d.ClassName .. " | " .. d:GetFullName()
        end
    end
    L[#L + 1] = "== BUTTONS & TEXTBOX (PlayerGui) =="
    for _, d in ipairs(LP.PlayerGui:GetDescendants()) do
        if d:IsA("GuiButton") then
            L[#L + 1] = (d.Visible and "V " or "- ") .. d:GetFullName()
                .. " | " .. (d:IsA("TextButton") and d.Text or "")
        elseif d:IsA("TextBox") then
            L[#L + 1] = "TB " .. d:GetFullName() .. " | " .. (d.PlaceholderText or "")
        end
    end
    local teks = table.concat(L, "\n")
    if writefile then
        pcall(writefile, "YANTO_AUDIT.txt", teks)
        status.Text = "audit tersimpan:\nYANTO_AUDIT.txt"
    else
        print(teks)
        status.Text = "audit di console (F9)"
    end
end
hook(bDump.Activated, dump)
env.__YantoDump = dump
if CFG.DUMP_AWAL then
    task.spawn(function() task.wait(12); if alive() then dump() end end)
end

-- ===== ANTI-IDLE & AUTO REJOIN =====
if CFG.ANTI_AFK then
    hook(LP.Idled, function()
        pcall(function()
            VU:CaptureController()
            VU:ClickButton2(Vector2.new(0, 0))
        end)
    end)
end
if CFG.REJOIN then
    local lastErr
    hook(GuiSvc.ErrorMessageChanged, function(msg)
        if msg ~= "" and msg ~= lastErr then
            lastErr = msg
            warn("[Yanto] error: " .. msg .. " — rejoin 5 detik")
            task.delay(5, function()
                if alive() then pcall(function() TP:Teleport(game.PlaceId, LP) end) end
            end)
        end
    end)
end

-- ===== CLEANUP PENUH (FIX: restore semua, bukan cuma 3D) =====
env.__YantoCleanup = function()
    env.__YantoToken = nil
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(function() RS:Set3DRenderingEnabled(true) end)
    pcall(function() if setfpscap then setfpscap(60) end end)
    pcall(function() if oldVol ~= nil then UGS.MasterVolume = oldVol end end)
    pcall(function() if oldQual ~= nil then UGS.SavedQualityLevel = oldQual end end)
    pcall(function() if oldShadows ~= nil then Lighting.GlobalShadows = oldShadows end end)
    pcall(function() gui:Destroy() end)
    env.__YantoCleanup = nil
end

print("[YANTO FARM v2.0] aktif — tekan DUMP AUDIT lalu kirim YANTO_AUDIT.txt untuk tuning")
