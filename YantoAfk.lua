--[[ ===== YANTO BOOST v1.7 (v1.3 + webhook, tanpa anti-AFK) =====
     Untuk jalan 5 akun bareng di HP cloud.
     Baru: ULTRA mode, Ghost Players, Stealth UI.
     ⚠ Ghost & Sound destroy TIDAK bisa di-restore tanpa rejoin.
]]
local Players    = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local Lighting   = game:GetService("Lighting")
local WS         = game:GetService("Workspace")
local RS         = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local LP         = Players.LocalPlayer
local env        = (getgenv and getgenv()) or _G

if env.__YantoBoostCleanup then pcall(env.__YantoBoostCleanup) end

local ULTRA_FPS = 10   -- fps cap mode ULTRA (naikkan ke 15 kalau farm patah)

local STATE = { fpsBoost=false, extreme=false,
                ultra=false, ghost=false, screen="off", fpsCap=60 }
local saved = {}
local fxConn, fpsConn, ultraConn = nil,nil,nil
local ghostConns = {}
local overlay = nil

-- ========== FPS BOOST (normal) ==========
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
    if type(setfpscap)=="function" and not STATE.ultra then setfpscap(STATE.fpsCap) end
    pcall(function()
        saved.lighting = {
            Brightness=Lighting.Brightness, GlobalShadows=Lighting.GlobalShadows,
            FogEnd=Lighting.FogEnd,
        }
        Lighting.Brightness=2; Lighting.GlobalShadows=false
        Lighting.FogEnd=1e6
        saved.postFx={}
        for _,e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then saved.postFx[e]=e.Enabled; e.Enabled=false end
        end
    end)
    pcall(function()
        saved.quality = settings().Rendering.QualityLevel
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        settings().Rendering.EagerBulkExecution = true
    end)
    pcall(function()
        local t = WS:FindFirstChildOfClass("Terrain")
        if t then
            saved.water = { w=t.WaterWaveSize, s=t.WaterWaveSpeed, r=t.WaterReflectance }
            t.WaterWaveSize=0; t.WaterWaveSpeed=0; t.WaterReflectance=0
        end
    end)
    saved.fx = saved.fx or {}
    pcall(function() for _,d in ipairs(WS:GetDescendants()) do killFx(d) end end)
    fxConn = WS.DescendantAdded:Connect(function(d)
        if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
           or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
            d.Enabled = false
        end
    end)
end
local function fpsBoostOff()
    if not STATE.fpsBoost then return end
    STATE.fpsBoost = false
    if fxConn then pcall(function() fxConn:Disconnect() end) end
    fxConn = nil
    pcall(function()
        if saved.lighting then for k,v in pairs(saved.lighting) do Lighting[k]=v end end
        if saved.postFx then for e,v in pairs(saved.postFx) do if e.Parent then e.Enabled=v end end end
        if saved.quality then settings().Rendering.QualityLevel=saved.quality end
        if saved.water then
            local t=WS:FindFirstChildOfClass("Terrain")
            if t then t.WaterWaveSize=saved.water.w; t.WaterWaveSpeed=saved.water.s; t.WaterReflectance=saved.water.r end
        end
        if saved.fx then for o,v in pairs(saved.fx) do if o.Parent then o.Enabled=v end end end
    end)
    if not STATE.extreme and not STATE.ultra then
        if type(setfpscap)=="function" then setfpscap(0) end
    end
end

-- ========== EXTREME (matikan render 3D) ==========
local function extremeOn()
    if STATE.extreme then return end
    STATE.extreme = true
    pcall(function() RS:Set3DRenderingEnabled(false) end)
    if type(setfpscap)=="function" and not STATE.ultra then setfpscap(20) end
    pcall(function()
        Lighting.EnvironmentDiffuseScale=0
        Lighting.EnvironmentSpecularScale=0
        saved.atmo={}
        for _,e in ipairs(Lighting:GetChildren()) do
            if e:IsA("Atmosphere") then table.insert(saved.atmo,e); e.Parent=nil end
        end
        local ugs = UserSettings():GetService("UserGameSettings")
        saved.vol = ugs.MasterVolume
        ugs.MasterVolume = 0
    end)
end
local function extremeOff()
    if not STATE.extreme then return end
    STATE.extreme = false
    pcall(function() RS:Set3DRenderingEnabled(true) end)
    pcall(function()
        if saved.atmo then for _,e in ipairs(saved.atmo) do e.Parent=Lighting end end
        if saved.vol then UserSettings():GetService("UserGameSettings").MasterVolume=saved.vol end
    end)
    if type(setfpscap)=="function" then
        setfpscap(STATE.ultra and ULTRA_FPS or (STATE.fpsBoost and STATE.fpsCap or 0))
    end
end

-- ========== 💀 ULTRA (khusus 5 akun) ==========
-- Pangkas CPU/RAM: suara dihancurkan, tekstur disembunyikan,
-- material dipaksa plastik, CoreGui game dimatikan, fps cap 10.
local function ultraOn()
    if STATE.ultra then return end
    STATE.ultra = true
    if type(setfpscap)=="function" then setfpscap(ULTRA_FPS) end

    -- matikan SEMUA gui bawaan game (chat, backpack, health, playerlist)
    pcall(function()
        StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
        saved.coregui = true
    end)

    -- blok & bersihkan sound + decal baru
    saved.decals = saved.decals or {}
    ultraConn = WS.DescendantAdded:Connect(function(d)
        if d:IsA("Sound") then
            pcall(function() d.Volume=0; d:Stop(); d:Destroy() end)
        elseif d:IsA("Decal") or d:IsA("Texture") then
            d.Transparency=1
        end
    end)

    task.spawn(function()
        -- sapu sound & decal yang sudah ada
        pcall(function()
            for _,d in ipairs(WS:GetDescendants()) do
                if d:IsA("Sound") then
                    pcall(function() d.Volume=0; d:Stop(); d:Destroy() end)
                elseif d:IsA("Decal") or d:IsA("Texture") then
                    saved.decals[d]=d.Transparency; d.Transparency=1
                end
            end
        end)
        -- paksa semua material jadi Plastic (render paling murah),
        -- dicicil 400 part per frame biar tidak freeze
        pcall(function()
            local list = WS:GetDescendants()
            for i=1,#list,400 do
                local last = math.min(i+399,#list)
                for j=i,last do
                    local p = list[j]
                    if p:IsA("BasePart") and p.Material~=Enum.Material.Plastic then
                        p.Material = Enum.Material.Plastic
                    end
                end
                task.wait()
            end
        end)
    end)
end
local function ultraOff()
    if not STATE.ultra then return end
    STATE.ultra = false
    if ultraConn then pcall(function() ultraConn:Disconnect() end) end
    ultraConn = nil
    pcall(function()
        if saved.coregui then
            StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
        end
        if saved.decals then
            for o,v in pairs(saved.decals) do if o.Parent then o.Transparency=v end end
        end
    end)
    -- catatan: Sound yang di-destroy & material TIDAK dikembalikan (sengaja, hemat)
    if type(setfpscap)=="function" then
        setfpscap(STATE.extreme and 20 or (STATE.fpsBoost and STATE.fpsCap or 0))
    end
end

-- ========== 👥 GHOST PLAYERS (akun samping saja!) ==========
-- Hapus karakter player lain SISI CLIENT saja. Server tetap normal.
-- ⚠ JANGAN pakai di akun yang menjalankan Line Guard (target jadi tidak kelihatan).
-- ⚠ Pulih hanya lewat rejoin.
local function ghostOn()
    if STATE.ghost then return end
    STATE.ghost = true
    local function kill(ch)
        task.delay(0.3, function() pcall(function() ch:Destroy() end) end)
    end
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP then
            if pl.Character then kill(pl.Character) end
            ghostConns[#ghostConns+1] = pl.CharacterAdded:Connect(kill)
        end
    end
    ghostConns[#ghostConns+1] = Players.PlayerAdded:Connect(function(pl)
        ghostConns[#ghostConns+1] = pl.CharacterAdded:Connect(kill)
    end)
end
local function ghostOff()
    STATE.ghost = false
    for _,c in ipairs(ghostConns) do pcall(function() c:Disconnect() end) end
    ghostConns = {}
end

-- ========== OVERLAY ==========
local guiParent
do
    local ok,h = pcall(function() return gethui and gethui() end)
    guiParent = (ok and h) or LP:WaitForChild("PlayerGui")
end
pcall(function()
    local a=guiParent:FindFirstChild("YantoBoostUI")      if a then a:Destroy() end
    local b=guiParent:FindFirstChild("YantoBoostOverlay") if b then b:Destroy() end
end)

local function setScreen(mode)
    STATE.screen = mode
    if mode=="off" then
        if overlay then overlay:Destroy(); overlay=nil end
        return
    end
    if not overlay then
        local sg=Instance.new("ScreenGui")
        sg.Name="YantoBoostOverlay"; sg.ResetOnSpawn=false
        sg.IgnoreGuiInset=true; sg.DisplayOrder=999999
        sg.Parent=guiParent
        overlay=Instance.new("Frame")
        overlay.Size=UDim2.fromScale(1,1); overlay.BorderSizePixel=0
        overlay.Active=false; overlay.Parent=sg
    end
    overlay.BackgroundColor3 = (mode=="black")
        and Color3.fromRGB(0,0,0) or Color3.fromRGB(255,255,255)
end

-- ========== UI ==========
local C = {
    bg=Color3.fromRGB(8,12,18), panel=Color3.fromRGB(16,26,38),
    neon=Color3.fromRGB(57,255,136), text=Color3.fromRGB(230,245,240),
    sub=Color3.fromRGB(120,150,145), off=Color3.fromRGB(40,55,50),
    bad=Color3.fromRGB(255,82,96),
}
local btnFps,btnExt,btnUltra,btnGhost,btnBlack,btnWhite,btnAll,btnStealth
local stFps,stExt,stUltra,stGhost,stBlack,stWhite
local fpsLabel, uiGui

local function refresh()
    if btnFps then btnFps.Text=STATE.fpsBoost and "🚀 FPS Boost: ON" or "🚀 FPS Boost: OFF"
        stFps.Color=STATE.fpsBoost and C.neon or C.off end
    if btnExt then btnExt.Text=STATE.extreme and "💀 EXTREME: ON" or "💀 EXTREME: OFF"
        stExt.Color=STATE.extreme and C.bad or C.off end
    if btnUltra then btnUltra.Text=STATE.ultra and "☢️ ULTRA: ON" or "☢️ ULTRA: OFF"
        stUltra.Color=STATE.ultra and C.bad or C.off end
    if btnGhost then btnGhost.Text=STATE.ghost and "👥 Ghost: ON" or "👥 Ghost: OFF"
        stGhost.Color=STATE.ghost and C.bad or C.off end
    if btnBlack then btnBlack.Text=(STATE.screen=="black") and "⬛ Black: ON" or "⬛ Black: OFF"
        stBlack.Color=(STATE.screen=="black") and C.neon or C.off end
    if btnWhite then btnWhite.Text=(STATE.screen=="white") and "⬜ White: ON" or "⬜ White: OFF"
        stWhite.Color=(STATE.screen=="white") and C.neon or C.off end
end

local function buildUI()
    uiGui = Instance.new("ScreenGui")
    uiGui.Name="YantoBoostUI"; uiGui.ResetOnSpawn=false
    uiGui.IgnoreGuiInset=true; uiGui.DisplayOrder=1000000
    uiGui.Parent=guiParent

    local main=Instance.new("Frame")
    main.Size=UDim2.fromOffset(232,337)
    main.Position=UDim2.fromScale(0.72,0.2)
    main.BackgroundColor3=C.bg; main.BackgroundTransparency=0
    main.BorderSizePixel=0; main.Parent=uiGui
    Instance.new("UICorner",main).CornerRadius=UDim.new(0,12)
    local mst=Instance.new("UIStroke",main)
    mst.Color=C.neon; mst.Thickness=1; mst.Transparency=0.4

    local head=Instance.new("TextLabel")
    head.Size=UDim2.new(1,0,0,30); head.BackgroundTransparency=1
    head.Font=Enum.Font.GothamBold; head.TextSize=13
    head.Text="⚡ YantoBoost v1.7"; head.TextColor3=C.neon
    head.Parent=main

    fpsLabel=Instance.new("TextLabel")
    fpsLabel.Size=UDim2.new(1,-20,0,14)
    fpsLabel.Position=UDim2.new(0,10,0,28)
    fpsLabel.BackgroundTransparency=1; fpsLabel.Font=Enum.Font.Code
    fpsLabel.TextSize=11; fpsLabel.Text="FPS: ..."
    fpsLabel.TextColor3=C.sub
    fpsLabel.TextXAlignment=Enum.TextXAlignment.Left
    fpsLabel.Parent=main

    local layout=Instance.new("UIListLayout")
    layout.Padding=UDim.new(0,5); layout.SortOrder=Enum.SortOrder.LayoutOrder
    layout.Parent=main
    local pad=Instance.new("UIPadding")
    pad.PaddingTop=UDim.new(0,46); pad.PaddingLeft=UDim.new(0,10)
    pad.PaddingRight=UDim.new(0,10); pad.Parent=main

    local order=0
    local function mkBtn(h,cb)
        order=order+1
        local b=Instance.new("TextButton")
        b.Size=UDim2.new(1,0,0,h); b.LayoutOrder=order
        b.BackgroundColor3=C.panel; b.AutoButtonColor=false
        b.Font=Enum.Font.GothamBold; b.TextSize=11
        b.TextColor3=C.text; b.Parent=main
        Instance.new("UICorner",b).CornerRadius=UDim.new(0,8)
        local s2=Instance.new("UIStroke",b); s2.Color=C.off; s2.Thickness=1
        b.Activated:Connect(cb)
        return b,s2
    end

    btnFps,stFps = mkBtn(30,function()
        if STATE.fpsBoost then fpsBoostOff() else fpsBoostOn() end refresh() end)
    btnExt,stExt = mkBtn(30,function()
        if STATE.extreme then extremeOff() else extremeOn() end refresh() end)
    btnUltra,stUltra = mkBtn(30,function()
        if STATE.ultra then ultraOff() else ultraOn() end refresh() end)
    btnGhost,stGhost = mkBtn(30,function()
        if STATE.ghost then ghostOff() else ghostOn() end refresh() end)
    btnBlack,stBlack = mkBtn(30,function()
        setScreen(STATE.screen=="black" and "off" or "black") refresh() end)
    btnWhite,stWhite = mkBtn(30,function()
        setScreen(STATE.screen=="white" and "off" or "white") refresh() end)
    btnAll = mkBtn(32,function()
        fpsBoostOn(); extremeOn(); ultraOn(); setScreen("black")
        refresh()
    end)
    btnAll.Text="🔥 FARM MODE (MAX 5 AKUN)"
    btnStealth = mkBtn(30,function()
        -- akun samping: hancurkan UI, boost tetap jalan
        env.__YantoBoostReopen = function()
            pcall(function() if uiGui then uiGui:Destroy() end end)
            buildUI(); refresh()
        end
        if uiGui then uiGui:Destroy(); uiGui=nil end
    end)
    btnStealth.Text="👻 STEALTH (buang UI)"

    local drag,ds,sp=false,nil,nil
    head.InputBegan:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then
            drag=true; ds=i.Position; sp=main.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType==Enum.UserInputType.MouseMovement
                     or i.UserInputType==Enum.UserInputType.Touch) then
            local d=i.Position-ds
            main.Position=UDim2.new(sp.X.Scale,sp.X.Offset+d.X,
                                    sp.Y.Scale,sp.Y.Offset+d.Y)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then drag=false end
    end)
end

local okUI,uiErr = pcall(buildUI)
if not okUI then warn("[YantoBoost] UI ERROR: "..tostring(uiErr)) end

do
    local frames,lastT=0,os.clock()
    fpsConn=RS.RenderStepped:Connect(function()
        frames=frames+1
        local now=os.clock()
        if now-lastT>=2 then
            if fpsLabel and fpsLabel.Parent then
                fpsLabel.Text="FPS: "..math.floor(frames/2)
            end
            frames,lastT=0,now
        end
    end)
end

fpsBoostOn()
refresh()

env.__YantoBoostCleanup = function()
    ghostOff(); ultraOff(); extremeOff(); fpsBoostOff()
    setScreen("off")
    env.__YantoHook = nil
    if env.__YantoErr then env.__YantoErr:Disconnect(); env.__YantoErr = nil end
    if fpsConn then pcall(function() fpsConn:Disconnect() end) end
    pcall(function()
        local a=guiParent:FindFirstChild("YantoBoostUI")      if a then a:Destroy() end
        local b=guiParent:FindFirstChild("YantoBoostOverlay") if b then b:Destroy() end
    end)
    env.__YantoBoostCleanup=nil; env.__YantoBoostReopen=nil
end

print("[YantoBoost v1.7] Loaded ✔ Multi-Account Ultra")

-- ========== WEBHOOK TRAINING ==========
-- URL diisi di Delta: getgenv().WEBHOOK = "..." (jangan ditulis di GitHub)
do
    local URL, send = env.WEBHOOK, request or http_request
    local MENIT = 5
    local Http = game:GetService("HttpService")
    local SATUAN = { [""]=1, k=1e3, m=1e6, b=1e9, t=1e12, qa=1e15, qd=1e15, qi=1e18 }

    -- "1,250" / "22.6B" jadi angka; teks lain (mis. "+10 Strength") ditolak
    local function angka(v)
        if type(v) == "number" then return v end
        local t = tostring(v):gsub("<.->", ""):gsub("[,%s]", ""):lower()
        local n, s = t:match("^([%d%.]+)(%a*)$")
        if n and tonumber(n) and SATUAN[s] then return tonumber(n) * SATUAN[s] end
    end

    local function terlihat(o)
        while o and not o:IsA("PlayerGui") do
            if o:IsA("GuiObject") and not o.Visible then return false end
            if o:IsA("ScreenGui") and not o.Enabled then return false end
            o = o.Parent
        end
        return true
    end

    -- urutan: data player, attribute, lalu teks HUD
    local function bacaStrength()
        local pg = LP:FindFirstChildOfClass("PlayerGui")
        for _, d in ipairs(LP:GetDescendants()) do
            if d:IsA("ValueBase") and d.Name:lower():find("strength")
               and not (pg and d:IsDescendantOf(pg)) and angka(d.Value) then
                return d.Value, d:GetFullName()
            end
        end
        for nama, v in pairs(LP:GetAttributes()) do
            if nama:lower():find("strength") and angka(v) then return v, "attribute " .. nama end
        end
        if pg then
            for _, d in ipairs(pg:GetDescendants()) do
                if d:IsA("TextLabel") and d:GetFullName():lower():find("strength")
                   and angka(d.Text) and terlihat(d) then
                    return d.Text, d:GetFullName()
                end
            end
        end
    end

    local function kirim(teks)
        local ok, res = pcall(send, {
            Url = URL, Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = Http:JSONEncode({ content = ("**" .. LP.Name .. "** | " .. teks):sub(1, 1900) }),
        })
        if not ok then warn("[YantoHook] gagal kirim: " .. tostring(res)) end
    end

    -- kalau tidak ketemu: kirim daftar angka di layar untuk dipilih
    local function kandidat()
        local list = {}
        local pg = LP:FindFirstChildOfClass("PlayerGui")
        for _, d in ipairs(pg and pg:GetDescendants() or {}) do
            if #list < 15 and d:IsA("TextLabel") and angka(d.Text) and terlihat(d) then
                list[#list + 1] = d:GetFullName():gsub("^.-PlayerGui%.", "") .. " = " .. d.Text
            end
        end
        return table.concat(list, "\n")
    end

    if URL and send then
        local id = {}
        env.__YantoHook = id
        env.__YantoErr = game:GetService("GuiService").ErrorMessageChanged:Connect(function(msg)
            if msg ~= "" then kirim("KELUAR: " .. msg) end
        end)
        task.spawn(function()
            if not game:IsLoaded() then game.Loaded:Wait() end
            task.wait(15)   -- tunggu HUD muncul
            local lama, sumber = bacaStrength()
            if lama then
                kirim("Strength: " .. tostring(lama) .. " (dari " .. sumber .. ")")
            else
                kirim("Strength belum ketemu. Angka di layar:\n" .. kandidat())
            end
            while env.__YantoHook == id do
                task.wait(MENIT * 60)
                if env.__YantoHook ~= id then break end
                local baru = bacaStrength()
                local a, b = angka(lama or ""), angka(baru or "")
                if not b then
                    kirim("Strength tidak terbaca")
                elseif not a then
                    kirim("Strength: " .. tostring(baru))
                elseif b > a then
                    kirim("TRAINING (" .. tostring(lama) .. " > " .. tostring(baru) .. ")")
                else
                    kirim("Strength TIDAK NAIK (" .. tostring(baru) .. ")")
                end
                lama = baru
            end
        end)
    else
        warn("[YantoHook] WEBHOOK kosong atau request tidak didukung")
    end
end
