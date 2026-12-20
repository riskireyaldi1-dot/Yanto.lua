--[[ YANTO HUB v9.1 FULL RESTORE — Chop a Tree and Grow an Egg
     Fix audit #2: B1-B9 | Restore fitur lama: L1-L7
     L1 antar buah ke GARIS FINISH lalu balik guard
     L2 auto feed | L3 auto training | L4 auto collect terpisah
     L5 slider hopMin/hopMax + zona s/d 25 | L6 auto rejoin saat kick
     L7 UI Galaxy penuh (tab Farm/Settings/Misc)
     100% JALAN KAKI (Humanoid:MoveTo). NOL teleport/speed/fly/lock.
     AKUN ALT SAJA. ]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local TS = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local Http = game:GetService("HttpService")
local Teleport = game:GetService("TeleportService")
local VU = game:GetService("VirtualUser")
local LP = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__YantoHubCleanup then pcall(env.__YantoHubCleanup) end

local alive = true
local conns = {}
local function track(c)
    conns[#conns + 1] = c
    return c
end
local function rand(a, b)
    return a + math.random() * (b - a)
end

--================ CONFIG FOLDER ================
local HUB_FOLDER = "YantoHub"
local CONFIG_PATH = "YantoHub/config.json"
local FLAT_PATH = "YantoHubConfig.json"
local SCRIPT_FILE = "YantoHub.lua"

local hasFile = (type(writefile) == "function") and (type(readfile) == "function")
local hasFolder = (type(makefolder) == "function") and (type(isfolder) == "function")

local function fileExists(p)
    if type(isfile) == "function" then
        local ok, r = pcall(isfile, p)
        if ok then return r end
    end
    return false
end

local folderOK = false
if hasFolder then
    pcall(function()
        if not isfolder(HUB_FOLDER) then makefolder(HUB_FOLDER) end
        folderOK = isfolder(HUB_FOLDER)
    end)
end

local ZONES = {}
for i = 1, 25 do
    ZONES[#ZONES + 1] = "Zone" .. i
end

local OPT = {
    lineGuard = false,
    chopFarm = false,
    autoCollect = false,
    bonkAll = false,
    autoFeed = false,
    autoTrain = false,
    antiAfk = true,
    autoHop = false,
    autoRejoin = true,
    fps = false,
    guardRadius = 20,
    skipPct = 30,
    hopBelow = 3,
    hopMin = 6,
    hopMax = 15,
    chopStart = 1,
    chopEnd = 3,
}

local GUARD_POS = nil
local FINISH_POS = nil
local HOME_POS = nil
local RETURN_POS = Vector3.new(70, 3, 2)

local runLG, runCF, runCC, runAF, runTR, runHW = false, false, false, false, false, false
local isHopping = false
local nextRest = 0
local restUntil = 0
local savedFx = {}
local lastSave = 0

local function saveConfig()
    if not hasFile then return end
    pcall(function()
        local d = {}
        for k, v in pairs(OPT) do d[k] = v end
        if GUARD_POS then
            d.gp = { X = GUARD_POS.X, Y = GUARD_POS.Y, Z = GUARD_POS.Z }
        end
        if FINISH_POS then
            d.fp = { X = FINISH_POS.X, Y = FINISH_POS.Y, Z = FINISH_POS.Z }
        end
        local raw = Http:JSONEncode(d)
        if folderOK then writefile(CONFIG_PATH, raw)
        else writefile(FLAT_PATH, raw) end
    end)
    lastSave = os.time()
end

local function loadConfig()
    if not hasFile then return end
    pcall(function()
        local p = nil
        if folderOK and fileExists(CONFIG_PATH) then
            p = CONFIG_PATH
        elseif fileExists(FLAT_PATH) then
            p = FLAT_PATH
        else
            return
        end
        local ok, d = pcall(function() return Http:JSONDecode(readfile(p)) end)
        if not ok or type(d) ~= "table" then return end
        for k in pairs(OPT) do
            if d[k] ~= nil then OPT[k] = d[k] end
        end
        if type(d.gp) == "table" and d.gp.X then
            GUARD_POS = Vector3.new(d.gp.X, d.gp.Y, d.gp.Z)
        end
        if type(d.fp) == "table" and d.fp.X then
            FINISH_POS = Vector3.new(d.fp.X, d.fp.Y, d.fp.Z)
        end
        if p == FLAT_PATH and folderOK then
            pcall(function()
                writefile(CONFIG_PATH, readfile(FLAT_PATH))
                if type(delfile) == "function" then delfile(FLAT_PATH) end
            end)
        end
    end)
end
loadConfig()

--================ UTIL ================
local function cfOf(o)
    if not o or not o.Parent then return nil end
    if o:IsA("BasePart") then return o.CFrame end
    if o:IsA("Model") then
        local r = o.PrimaryPart or o:FindFirstChild("HumanoidRootPart")
        if r and r:IsA("BasePart") then return r.CFrame end
        local ok, pv = pcall(function() return o:GetPivot() end)
        if ok and pv then return pv end
    end
    local p = o:FindFirstChildWhichIsA("BasePart", true)
    if p then return p.CFrame end
    return nil
end

local function parts()
    local c = LP.Character
    if not c then return nil, nil, nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    local r = c:FindFirstChild("HumanoidRootPart")
    if not h or not r or h.Health <= 0 then return nil, nil, nil end
    return c, h, r
end

local function detectHome()
    local lobby = WS:FindFirstChild("Lobby")
    if lobby then
        for _, ch in ipairs(lobby:GetChildren()) do
            local ln = ch.Name:lower()
            if ln:find("home") or ln:find("plot") or ln:find("base")
                or ln:find("spawn") or ln:find("egg") then
                local cf = cfOf(ch)
                if cf then return cf.Position end
            end
        end
    end
    for _, n in ipairs({ "Home", "Base", "Spawn" }) do
        local o = WS:FindFirstChild(n)
        if o then
            local cf = cfOf(o)
            if cf then return cf.Position end
        end
    end
    return RETURN_POS
end

local function detectGuard()
    local _, _, r = parts()
    if r then return r.Position end
    return HOME_POS or RETURN_POS
end
HOME_POS = detectHome()

--================ GERAK NORMAL (jalan kaki) ================
local function walkTo(pos, timeout)
    timeout = timeout or 12
    local _, h, r = parts()
    if not h or not pos then return false end
    if (r.Position - pos).Magnitude <= 4 then return true end
    h:MoveTo(pos)
    local reached = false
    local cn = h.MoveToFinished:Connect(function(d)
        if d then reached = true end
    end)
    local el, lc, lp, st = 0, 0, r.Position, 0
    while alive and el < timeout and not reached do
        task.wait(0.25)
        el = el + 0.25
        local _, h2, r2 = parts()
        if not h2 or not r2 then
            break
        end
        if (r2.Position - pos).Magnitude <= 4 then
            reached = true
            break
        end
        if el - lc >= 1 then
            if (r2.Position - lp).Magnitude < 1 then
                st = st + 1
                if st >= 4 then
                    break
                end
                h2:MoveTo(pos)
            else
                st = 0
            end
            lc = el
            lp = r2.Position
        end
    end
    if cn then cn:Disconnect() end
    return reached
end

local function walkToTarget(root, limit, timeout)
    local _, h, my = parts()
    if not h or not root or not root.Parent then return false end
    h:MoveTo(root.Position)
    local reached = false
    local cn = h.MoveToFinished:Connect(function(d)
        if d then reached = true end
    end)
    local el, lc, lp, st = 0, 0, my.Position, 0
    while alive and el < (timeout or 6) and not reached do
        task.wait(0.25)
        el = el + 0.25
        local _, h2, r2 = parts()
        if not h2 or not r2 or not root.Parent then
            break
        end
        if GUARD_POS and (root.Position - GUARD_POS).Magnitude > limit then
            break
        end
        if (r2.Position - root.Position).Magnitude <= 6 then
            reached = true
            break
        end
        if el - lc >= 1 then
            if (r2.Position - lp).Magnitude < 1 then
                st = st + 1
                if st >= 3 then
                    break
                end
            else
                st = 0
            end
            lc = el
            lp = r2.Position
            h2:MoveTo(root.Position)
        end
    end
    if cn then cn:Disconnect() end
    return reached
end

--================ BUAH: PRIORITAS MUTASI (L2) ================
local PRIORITY = {
    "divine", "astral", "void", "frozen", "golden", "rainbow",
    "meteor", "crystal", "dragon", "phoenix", "shadow", "lava",
    "apple", "mango", "pineapple", "coconut", "banana", "orange",
    "grape", "strawberry", "chili", "meat", "candy", "snow",
}

local function prioScore(name)
    local ln = name:lower()
    for i, w in ipairs(PRIORITY) do
        if ln:find(w, 1, true) then return i end
    end
    return #PRIORITY + 1
end

local function gfRoot() return WS:FindFirstChild("GroundFruits") end

local function fruitsNear(ref, radius)
    local gf = gfRoot()
    if not gf or not ref then return {} end
    local out = {}
    for _, ch in ipairs(gf:GetChildren()) do
        if ch:IsA("Model") or ch:IsA("BasePart") then
            local cf = cfOf(ch)
            if cf and (cf.Position - ref).Magnitude <= radius then
                out[#out + 1] = {
                    model = ch,
                    pos = cf.Position,
                    dist = (cf.Position - ref).Magnitude,
                    prio = prioScore(ch.Name),
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.dist < b.dist
    end)
    return out
end

local function snapFruits()
    local s = {}
    local gf = gfRoot()
    if gf then
        for _, ch in ipairs(gf:GetChildren()) do s[ch] = true end
    end
    return s
end

local function newFruits(snap, ref, radius)
    local gf = gfRoot()
    if not gf or not ref then return {} end
    local out = {}
    for _, ch in ipairs(gf:GetChildren()) do
        if not snap[ch] then
            local cf = cfOf(ch)
            if cf and (cf.Position - ref).Magnitude <= radius then
                out[#out + 1] = {
                    model = ch,
                    pos = cf.Position,
                    dist = (cf.Position - ref).Magnitude,
                    prio = prioScore(ch.Name),
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.dist < b.dist
    end)
    return out
end

--================ DETEKSI CARRIER (fix B4) ================
local CARRY_WORDS = { "apple", "mango", "pineapple", "coconut", "banana",
    "orange", "grape", "strawberry", "chili", "meat", "candy", "snow",
    "chocolate", "fruit", "carry", "hold", "divine", "astral", "void",
    "frozen", "golden", "rainbow", "meteor", "crystal" }
local LIMB_WORDS = { "head", "torso", "humanoidrootpart", "leftarm",
    "rightarm", "leftleg", "rightleg", "upperarm", "lowerarm",
    "upperleg", "lowerleg", "hand", "foot" }

local function isLimb(d)
    local ln = d.Name:lower():gsub("%s", ""):gsub("_", "")
    for _, w in ipairs(LIMB_WORDS) do
        if ln == w or ln:find(w, 1, true) == 1 then return true end
    end
    return false
end

local function isCarrying(ch)
    local ok, res = pcall(function()
        local root = ch:FindFirstChild("HumanoidRootPart")
        for _, d in ipairs(ch:GetDescendants()) do
            if d:IsA("Tool") then return true end
            if d:IsA("Model") or d:IsA("BasePart") then
                if not isLimb(d) then
                    local ln = d.Name:lower()
                    for _, w in ipairs(CARRY_WORDS) do
                        if ln:find(w, 1, true) then return true end
                    end
                    if root and d:IsA("BasePart") and d.Parent == ch then
                        local rel = d.Position - root.Position
                        if rel.Y >= 3 and rel.Magnitude <= 8 then
                            return true
                        end
                    end
                end
            end
        end
        return false
    end)
    return (ok and res) or false
end

-- TARGET DIUKUR DARI GARIS GUARD (fix B3)
local function targetsFromGuard()
    local ref = GUARD_POS
    if not ref then
        local _, _, r = parts()
        ref = r and r.Position
    end
    if not ref then return {} end
    local list = {}
    for _, pl in ipairs(Players:GetPlayers()) do
        if pl ~= LP and pl.Character then
            local c = pl.Character
            local root = c:FindFirstChild("HumanoidRootPart")
            local hum = c:FindFirstChildOfClass("Humanoid")
            if root and hum and hum.Health > 0 then
                local carry = isCarrying(c)
                if carry or OPT.bonkAll then
                    local d = (root.Position - ref).Magnitude
                    if d <= OPT.guardRadius then
                        list[#list + 1] = {
                            root = root,
                            pos = root.Position,
                            dist = d,
                            carry = carry,
                        }
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.carry ~= b.carry then return a.carry end
        return a.dist < b.dist
    end)
    return list
end

--================ PROMPT & TOOL ================
local fastPrompt = (type(fireproximityprompt) == "function")

local function firePrompt(p)
    pcall(function()
        if fastPrompt then
            fireproximityprompt(p)
        else
            p:InputHoldBegin()
            task.wait(math.max(p.HoldDuration, 0.2))
            p:InputHoldEnd()
        end
    end)
end

local function promptsNear(center, rootObj, radius)
    if not rootObj or not center then return false end
    local fired = false
    pcall(function()
        for _, d in ipairs(rootObj:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Enabled then
                local pp = nil
                local par = d.Parent
                if par and par:IsA("BasePart") then
                    pp = par.Position
                elseif par and par:IsA("Attachment") then
                    pp = par.WorldPosition
                end
                if pp and (pp - center).Magnitude <= radius then
                    firePrompt(d)
                    fired = true
                end
            end
        end
    end)
    return fired
end

local function equipTool()
    local c = LP.Character
    if not c then return end
    for _, it in ipairs(c:GetChildren()) do
        if it:IsA("Tool") then return end
    end
    local bp = LP:FindFirstChildOfClass("Backpack")
    if not bp then return end
    local t = bp:FindFirstChildOfClass("Tool")
    if not t then return end
    local h = c:FindFirstChildOfClass("Humanoid")
    if h then pcall(function() h:EquipTool(t) end) end
end

local function swing()
    local c = LP.Character
    if not c then return end
    for _, it in ipairs(c:GetChildren()) do
        if it:IsA("Tool") then
            pcall(function() it:Activate() end)
            return
        end
    end
end

--================ ANTAR BUAH KE GARIS FINISH (L1, fix B5) ================
local function carryToFinish()
    if not FINISH_POS then FINISH_POS = detectHome() end
    walkTo(FINISH_POS, 20)
    local _, _, r = parts()
    if r then
        local lobby = WS:FindFirstChild("Lobby")
        promptsNear(r.Position, lobby or WS, 12)
    end
    task.wait(rand(0.4, 0.8))
end

local function selfCarrying()
    local c = LP.Character
    if not c then return false end
    return isCarrying(c)
end

--================ POHON (hormat cooldown) ================
local function zoneTrees(zi)
    local zn = ZONES[zi]
    if not zn then return nil end
    local lobby = WS:FindFirstChild("Lobby")
    if not lobby then return nil end
    local tz = lobby:FindFirstChild("TreeZones")
    if not tz then return nil end
    local zf = tz:FindFirstChild(zn)
    if not zf then return nil end
    return zf:FindFirstChild("Trees")
end

local function treeReady(tree)
    if not tree or not tree.Parent or not tree:IsA("Model") then return false end
    if not cfOf(tree) then return false end
    local hasPrompt = false
    for _, d in ipairs(tree:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled then
            hasPrompt = true
            break
        end
    end
    return hasPrompt
end

local function pickTree(zi)
    local tf = zoneTrees(zi)
    if not tf then return nil end
    local ready = {}
    for _, ch in ipairs(tf:GetChildren()) do
        if treeReady(ch) then ready[#ready + 1] = ch end
    end
    if #ready == 0 then return nil end
    return ready[math.random(1, #ready)]
end

--================ REMOTE ================
local function findRemote(name)
    local ln = name:lower()
    for _, d in ipairs(RS:GetDescendants()) do
        if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction"))
            and d.Name:lower():find(ln, 1, true) then
            return d
        end
    end
    return nil
end

local function fireRemote(r, ...)
    if not r then return end
    local args = table.pack(...)
    pcall(function()
        if r:IsA("RemoteEvent") then
            r:FireServer(table.unpack(args, 1, args.n))
        else
            r:InvokeServer(table.unpack(args, 1, args.n))
        end
    end)
end

local CODES = { "CHRISTMAS", "METEOR", "SANTA" }
local function redeemCodes()
    local r = findRemote("code") or findRemote("redeem")
    if not r then return 0 end
    local n = 0
    for _, code in ipairs(CODES) do
        fireRemote(r, code)
        task.wait(rand(0.8, 1.5))
        n = n + 1
    end
    return n
end

--================ FPS BOOST ================
local function fpsOn()
    pcall(function()
        savedFx.b = Lighting.Brightness
        savedFx.gs = Lighting.GlobalShadows
        savedFx.fe = Lighting.FogEnd
        savedFx.fx = {}
        for _, e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then
                savedFx.fx[e] = e.Enabled
                e.Enabled = false
            end
        end
    end)
    if type(setfpscap) == "function" then setfpscap(30) end
    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 100000
        Lighting.Brightness = 2
    end)
end

local function fpsOff()
    if type(setfpscap) == "function" then setfpscap(0) end
    pcall(function()
        if savedFx.b then Lighting.Brightness = savedFx.b end
        if savedFx.gs ~= nil then Lighting.GlobalShadows = savedFx.gs end
        if savedFx.fe then Lighting.FogEnd = savedFx.fe end
        if savedFx.fx then
            for e, v in pairs(savedFx.fx) do
                if e.Parent then e.Enabled = v end
            end
        end
    end)
    savedFx = {}
end

--================ ANTI-AFK ================
local idleConn = nil
local function afkOn()
    if idleConn then return end
    idleConn = track(LP.Idled:Connect(function()
        pcall(function()
            VU:CaptureController()
            VU:ClickButton2(Vector2.new(0, 0), WS.CurrentCamera.CFrame)
        end)
    end))
end
local function afkOff()
    if idleConn then
        pcall(function() idleConn:Disconnect() end)
        idleConn = nil
    end
end

--================ SERVER HOP + AUTO REJOIN (L6, fix B9) ================
local function serverList()
    local out, cursor = {}, ""
    for _ = 1, 2 do
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100&cursor=%s",
            game.PlaceId, cursor)
        local ok, res = pcall(function() return Http:JSONDecode(game:HttpGet(url)) end)
        if not ok or not res or not res.data then break end
        for _, s in ipairs(res.data) do
            if s.playing and s.maxPlayers and s.id ~= game.JobId then
                out[#out + 1] = { id = s.id, playing = s.playing }
            end
        end
        cursor = res.nextPageCursor or ""
        if cursor == "" then break end
        task.wait(rand(1, 2))
    end
    return out
end

local function queueScript()
    pcall(function()
        if type(queue_on_teleport) == "function" and fileExists(SCRIPT_FILE) then
            queue_on_teleport(string.format("loadstring(readfile('%s'))()", SCRIPT_FILE))
        end
    end)
end

local function hopBusy()
    if isHopping then return end
    isHopping = true
    saveConfig()
    queueScript()
    local done = false
    for _ = 1, 3 do
        local list = serverList()
        local cands = {}
        for _, s in ipairs(list) do
            if s.playing >= OPT.hopMin and s.playing <= OPT.hopMax then
                cands[#cands + 1] = s
            end
        end
        if #cands > 0 then
            local pick = cands[math.random(1, #cands)]
            local ok2 = pcall(function()
                Teleport:TeleportToPlaceInstance(game.PlaceId, pick.id, LP)
            end)
            if ok2 then
                done = true
                break
            end
        end
        task.wait(rand(5, 10))
    end
    if not done then isHopping = false end
end

local function rejoinNow()
    saveConfig()
    queueScript()
    pcall(function()
        if type(rejoin) == "function" then
            rejoin()
            return
        end
    end)
    pcall(function() Teleport:Teleport(game.PlaceId, LP) end)
end

track(LP.Kicked:Connect(function()
    if not OPT.autoRejoin then return end
    saveConfig()
    queueScript()
    pcall(function()
        if type(rejoin) == "function" then rejoin() end
    end)
    pcall(function() Teleport:Teleport(game.PlaceId, LP) end)
end))

--================ LOOP: LINE GUARD (fix B1, B2, B5) ================
local function loopGuard()
    if runLG then return end
    runLG = true
    if not GUARD_POS then GUARD_POS = detectGuard() end
    walkTo(GUARD_POS, 15)
    nextRest = os.time() + rand(8, 12) * 60
    while alive and OPT.lineGuard do
        if os.time() >= nextRest then
            walkTo(GUARD_POS, 15)
            restUntil = os.time() + rand(60, 120)
            while alive and OPT.lineGuard and os.time() < restUntil do
                task.wait(1)
            end
            restUntil = 0
            nextRest = os.time() + rand(8, 12) * 60
        end
        local _, h, r = parts()
        if not h then
            task.wait(1)
        else
            local tgts = targetsFromGuard()
            if #tgts > 0 then
                local t = tgts[1]
                if math.random(1, 100) <= OPT.skipPct then
                    task.wait(rand(0.8, 1.6))
                else
                    task.wait(rand(0.2, 0.5))
                    local snap = snapFruits()
                    local got = walkToTarget(t.root, OPT.guardRadius + 8, 6)
                    if got and t.root.Parent then
                        equipTool()
                        for _ = 1, math.random(2, 4) do
                            if not OPT.lineGuard or not t.root.Parent then
                                break
                            end
                            local _, _, r2 = parts()
                            if r2 and (r2.Position - t.root.Position).Magnitude > 12 then
                                break
                            end
                            swing()
                            task.wait(rand(0.4, 0.8))
                        end
                        local dropped = {}
                        for _ = 1, 10 do
                            dropped = newFruits(snap, t.pos, 8)
                            if #dropped > 0 then
                                break
                            end
                            task.wait(0.3)
                        end
                        for i = 1, math.min(2, #dropped) do
                            if not OPT.lineGuard then
                                break
                            end
                            local f = dropped[i]
                            if f.model.Parent then
                                walkTo(f.pos, 8)
                                local _, _, r3 = parts()
                                if r3 then
                                    promptsNear(r3.Position, f.model, 6)
                                    promptsNear(r3.Position, gfRoot(), 6)
                                end
                                task.wait(rand(0.5, 0.9))
                            end
                        end
                    end
                    if selfCarrying() then
                        carryToFinish()
                    end
                    walkTo(GUARD_POS, 15)
                    task.wait(rand(0.3, 0.8))
                end
            else
                local near = fruitsNear(r.Position, 10)
                if #near > 0 then
                    local f = near[1]
                    walkTo(f.pos, 8)
                    local _, _, r3 = parts()
                    if r3 then
                        promptsNear(r3.Position, f.model, 6)
                        promptsNear(r3.Position, gfRoot(), 6)
                    end
                    task.wait(rand(0.5, 0.9))
                    if selfCarrying() then
                        carryToFinish()
                    end
                    walkTo(GUARD_POS, 15)
                else
                    task.wait(rand(0.4, 0.9))
                end
            end
        end
    end
    runLG = false
end

--================ LOOP: CHOP FARM ================
local function loopChop()
    if runCF then return end
    runCF = true
    if not HOME_POS then HOME_POS = detectHome() end
    while alive and OPT.chopFarm do
        local zStart = math.clamp(OPT.chopStart, 1, #ZONES)
        local zEnd = math.clamp(OPT.chopEnd, 1, #ZONES)
        if zStart > zEnd then
            zStart, zEnd = zEnd, zStart
        end
        local tree = nil
        for z = zStart, zEnd do
            tree = pickTree(z)
            if tree then
                break
            end
        end
        if tree then
            local cf = cfOf(tree)
            if cf then
                walkTo(cf.Position, 20)
                local _, _, r = parts()
                if r and (r.Position - cf.Position).Magnitude <= 15 then
                    equipTool()
                    promptsNear(r.Position, tree, 8)
                    for _ = 1, math.random(3, 6) do
                        if not OPT.chopFarm or not tree.Parent then
                            break
                        end
                        swing()
                        task.wait(rand(0.5, 1.1))
                    end
                    task.wait(rand(0.5, 1.0))
                    local _, _, r2 = parts()
                    local fruits = fruitsNear(r2 and r2.Position, 15)
                    for i = 1, math.min(2, #fruits) do
                        if not OPT.chopFarm then
                            break
                        end
                        local f = fruits[i]
                        if f.model.Parent then
                            walkTo(f.pos, 8)
                            local _, _, r3 = parts()
                            if r3 then
                                promptsNear(r3.Position, f.model, 6)
                                promptsNear(r3.Position, gfRoot(), 6)
                            end
                            task.wait(rand(0.5, 0.9))
                        end
                    end
                    if selfCarrying() then
                        carryToFinish()
                        walkTo(HOME_POS, 20)
                    else
                        walkTo(HOME_POS, 20)
                    end
                    local _, _, r4 = parts()
                    if r4 then
                        local lobby = WS:FindFirstChild("Lobby")
                        promptsNear(r4.Position, lobby or WS, 12)
                    end
                    task.wait(rand(0.4, 0.8))
                end
            end
        else
            task.wait(rand(2, 4))
        end
    end
    runCF = false
end

--================ LOOP: AUTO COLLECT (L4) ================
local function loopCollect()
    if runCC then return end
    runCC = true
    while alive and OPT.autoCollect do
        local _, _, r = parts()
        if not r then
            task.wait(1)
        else
            local list = fruitsNear(r.Position, 25)
            if #list > 0 then
                local f = list[1]
                walkTo(f.pos, 8)
                local _, _, r3 = parts()
                if r3 then
                    promptsNear(r3.Position, f.model, 6)
                    promptsNear(r3.Position, gfRoot(), 6)
                end
                task.wait(rand(0.4, 0.8))
                if selfCarrying() then
                    carryToFinish()
                end
            else
                task.wait(rand(0.5, 1.0))
            end
        end
    end
    runCC = false
end

--================ LOOP: AUTO FEED (L2) ================
local function loopFeed()
    if runAF then return end
    runAF = true
    local rFeed = findRemote("feed")
    local rPet = findRemote("equipbest")
    while alive and OPT.autoFeed do
        fireRemote(rFeed)
        fireRemote(rPet)
        task.wait(rand(1.5, 2.5))
    end
    runAF = false
end

--================ LOOP: AUTO TRAINING (L3) ================
local function loopTrain()
    if runTR then return end
    runTR = true
    local rTrain = findRemote("train") or findRemote("upgrade")
    while alive and OPT.autoTrain do
        fireRemote(rTrain)
        task.wait(rand(2, 3))
    end
    runTR = false
end

--================ LOOP: HOP WATCH ================
local function loopHop()
    if runHW then return end
    runHW = true
    while alive and OPT.autoHop do
        task.wait(20)
        if alive and OPT.autoHop and not isHopping then
            if #Players:GetPlayers() <= OPT.hopBelow then
                hopBusy()
            end
        end
    end
    runHW = false
end

--================ UI GALAXY (L7) DENGAN TAB ================
local parent
do
    local ok, h = pcall(function() return gethui and gethui() end)
    if ok and h then
        parent = h
    else
        local ok2, cg = pcall(function() return game:GetService("CoreGui") end)
        parent = (ok2 and cg) or LP:WaitForChild("PlayerGui")
    end
end
pcall(function()
    for _, n in ipairs({ "YantoHub9", "YantoHub8", "YantoHubGalaxy" }) do
        local o = parent:FindFirstChild(n)
        if o then o:Destroy() end
    end
end)

local C = {
    bg = Color3.fromRGB(4, 8, 14),
    panel = Color3.fromRGB(10, 20, 30),
    line = Color3.fromRGB(16, 185, 129),
    neon = Color3.fromRGB(57, 255, 136),
    text = Color3.fromRGB(225, 250, 238),
    sub = Color3.fromRGB(130, 165, 155),
    off = Color3.fromRGB(34, 52, 44),
    bad = Color3.fromRGB(255, 82, 96),
    tab = Color3.fromRGB(8, 16, 24),
}

local function mk(cls, props, par)
    local i = Instance.new(cls)
    for k, v in pairs(props or {}) do i[k] = v end
    if par then i.Parent = par end
    return i
end
local function crn(i, r) return mk("UICorner", { CornerRadius = UDim.new(0, r) }, i) end
local function stk(i, col, th, tr)
    return mk("UIStroke", { Color = col, Thickness = th or 1, Transparency = tr or 0 }, i)
end

local gui = mk("ScreenGui", { Name = "YantoHub9", ResetOnSpawn = false,
    IgnoreGuiInset = true, DisplayOrder = 999 })
gui.Parent = parent

local main = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(320, 460),
    BackgroundColor3 = C.bg, BackgroundTransparency = 0.08,
    BorderSizePixel = 0, ClipsDescendants = true }, gui)
crn(main, 16)
stk(main, C.line, 1.2, 0.3)
mk("UIGradient", {
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(4, 10, 16)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(6, 18, 20)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(3, 8, 12)),
    }),
    Rotation = 35,
}, main)

local header = mk("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 }, main)
mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.new(0, 14, 0, 0),
    Size = UDim2.new(1, -70, 1, 0), Font = Enum.Font.GothamBold, TextSize = 15,
    Text = "✦ YantoHub v9.1 FULL", TextColor3 = C.neon,
    TextXAlignment = Enum.TextXAlignment.Left }, header)
local minBtn = mk("TextButton", { AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(30, 26),
    BackgroundColor3 = C.panel, Text = "—", Font = Enum.Font.GothamBold,
    TextSize = 14, TextColor3 = C.text, AutoButtonColor = false }, header)
crn(minBtn, 7)
stk(minBtn, C.line, 1, 0.5)

local mini = mk("TextButton", { Position = UDim2.new(0, 12, 0.5, -22),
    Size = UDim2.fromOffset(44, 44), BackgroundColor3 = C.bg, Text = "Y",
    Font = Enum.Font.GothamBlack, TextSize = 20, TextColor3 = C.neon,
    AutoButtonColor = false, Visible = false }, gui)
crn(mini, 22)
stk(mini, C.neon, 1.5, 0.2)
minBtn.Activated:Connect(function()
    main.Visible = false
    mini.Visible = true
end)
mini.Activated:Connect(function()
    main.Visible = true
    mini.Visible = false
end)

do
    local drag, ds, sp = false, nil, nil
    header.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            drag = true
            ds = i.Position
            sp = main.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.MouseMovement
            or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - ds
            main.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            drag = false
        end
    end)
end

local statusLbl = mk("TextLabel", { Position = UDim2.new(0, 8, 0, 44),
    Size = UDim2.new(1, -16, 0, 46), BackgroundColor3 = C.bg,
    BackgroundTransparency = 0.35, Font = Enum.Font.Code, TextSize = 11,
    TextColor3 = C.sub, TextWrapped = true, Text = "",
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top }, main)
crn(statusLbl, 8)
stk(statusLbl, C.line, 1, 0.7)
mk("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
    PaddingLeft = UDim.new(0, 7), PaddingRight = UDim.new(0, 7) }, statusLbl)

local tabBar = mk("Frame", { Position = UDim2.new(0, 8, 0, 96),
    Size = UDim2.new(1, -16, 0, 30), BackgroundTransparency = 1 }, main)
mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 6) }, tabBar)

local pages = {}
local tabBtns = {}
local function addTab(name)
    local btn = mk("TextButton", { Size = UDim2.new(0, 96, 1, 0),
        BackgroundColor3 = C.tab, Text = name, Font = Enum.Font.GothamBold,
        TextSize = 12, TextColor3 = C.sub, AutoButtonColor = false }, tabBar)
    crn(btn, 8)
    stk(btn, C.line, 1, 0.6)
    local page = mk("ScrollingFrame", { Position = UDim2.new(0, 8, 0, 132),
        Size = UDim2.new(1, -16, 1, -140), BackgroundTransparency = 1,
        BorderSizePixel = 0, ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.line, CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false }, main)
    mk("UIListLayout", { Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder }, page)
    mk("UIPadding", { PaddingBottom = UDim.new(0, 6), PaddingRight = UDim.new(0, 4) }, page)
    pages[name] = page
    tabBtns[name] = btn
    btn.Activated:Connect(function()
        for n, p in pairs(pages) do
            p.Visible = (n == name)
        end
        for n, b in pairs(tabBtns) do
            b.TextColor3 = (n == name) and C.neon or C.sub
            b.BackgroundColor3 = (n == name) and C.panel or C.tab
        end
    end)
    return page
end

local pageFarm = addTab("Farm")
local pageSet = addTab("Settings")
local pageMisc = addTab("Misc")
tabBtns["Farm"].TextColor3 = C.neon
tabBtns["Farm"].BackgroundColor3 = C.panel
pageFarm.Visible = true

local toggles = {}

local function addToggle(page, label, key)
    local row = mk("TextButton", { Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = C.panel, BackgroundTransparency = 0.3, Text = "",
        AutoButtonColor = false }, page)
    crn(row, 9)
    stk(row, C.line, 1, 0.65)
    mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.new(0, 10, 0, 0),
        Size = UDim2.new(1, -70, 1, 0), Text = label, Font = Enum.Font.GothamMedium,
        TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left }, row)
    local st = mk("TextLabel", { BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -52, 0.5, 0),
        Size = UDim2.fromOffset(30, 20), Font = Enum.Font.GothamBold, TextSize = 10,
        Text = "OFF", TextColor3 = C.sub }, row)
    local sw = mk("Frame", { AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(40, 20),
        BackgroundColor3 = C.off }, row)
    crn(sw, 10)
    local kn = mk("Frame", { Position = UDim2.new(0, 3, 0.5, -7),
        Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.fromRGB(235, 255, 242) }, sw)
    crn(kn, 7)
    local function apply(v)
        v = v and true or false
        TS:Create(sw, TweenInfo.new(0.15), { BackgroundColor3 = v and C.line or C.off }):Play()
        TS:Create(kn, TweenInfo.new(0.15),
            { Position = v and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7) }):Play()
        st.Text = v and "ON" or "OFF"
        st.TextColor3 = v and C.neon or C.sub
    end
    apply(OPT[key])
    toggles[key] = apply
    row.Activated:Connect(function()
        OPT[key] = not OPT[key]
        apply(OPT[key])
        saveConfig()
        if key == "lineGuard" and OPT[key] then
            if not GUARD_POS then GUARD_POS = detectGuard() end
            task.spawn(loopGuard)
        elseif key == "chopFarm" and OPT[key] then
            task.spawn(loopChop)
        elseif key == "autoCollect" and OPT[key] then
            task.spawn(loopCollect)
        elseif key == "autoFeed" and OPT[key] then
            task.spawn(loopFeed)
        elseif key == "autoTrain" and OPT[key] then
            task.spawn(loopTrain)
        elseif key == "autoHop" and OPT[key] then
            task.spawn(loopHop)
        elseif key == "fps" then
            if OPT[key] then fpsOn() else fpsOff() end
        elseif key == "antiAfk" then
            if OPT[key] then afkOn() else afkOff() end
        end
    end)
end

local function addSlider(page, label, key, min, max)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 48),
        BackgroundColor3 = C.panel, BackgroundTransparency = 0.3 }, page)
    crn(row, 9)
    stk(row, C.line, 1, 0.65)
    mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.new(0, 10, 0, 3),
        Size = UDim2.new(0.65, 0, 0, 18), Text = label, Font = Enum.Font.GothamMedium,
        TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left }, row)
    local vl = mk("TextLabel", { BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 3),
        Size = UDim2.new(0.3, 0, 0, 18), Font = Enum.Font.GothamBold, TextSize = 12,
        TextColor3 = C.neon, TextXAlignment = Enum.TextXAlignment.Right,
        Text = tostring(OPT[key]) }, row)
    local trk = mk("TextButton", { Position = UDim2.new(0, 12, 0, 30),
        Size = UDim2.new(1, -24, 0, 7), BackgroundColor3 = C.off, Text = "",
        AutoButtonColor = false }, row)
    crn(trk, 4)
    local fill = mk("Frame", { Size = UDim2.fromScale(0, 1),
        BackgroundColor3 = C.line, BorderSizePixel = 0 }, trk)
    crn(fill, 4)
    local knob = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = Color3.fromRGB(235, 255, 242) }, trk)
    crn(knob, 8)
    stk(knob, C.neon, 1.5, 0)
    local function apply(v)
        local a = math.clamp((v - min) / (max - min), 0, 1)
        fill.Size = UDim2.fromScale(a, 1)
        knob.Position = UDim2.fromScale(a, 0.5)
        vl.Text = tostring(v)
    end
    apply(OPT[key])
    local dragging = false
    local function fromX(x)
        local a = math.clamp((x - trk.AbsolutePosition.X) / trk.AbsoluteSize.X, 0, 1)
        local v = math.floor(min + (max - min) * a + 0.5)
        if v ~= OPT[key] then
            OPT[key] = v
            apply(v)
            saveConfig()
        end
    end
    trk.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            page.ScrollingEnabled = false
            fromX(i.Position.X)
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement
            or i.UserInputType == Enum.UserInputType.Touch) then
            fromX(i.Position.X)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            page.ScrollingEnabled = true
        end
    end)
end

local function addButton(page, label, fn, col)
    local b = mk("TextButton", { Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = col or C.line, BackgroundTransparency = 0.5, Text = label,
        Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.text,
        AutoButtonColor = false }, page)
    crn(b, 9)
    stk(b, C.neon, 1, 0.4)
    b.Activated:Connect(function()
        task.spawn(function() pcall(fn) end)
    end)
end

-- TAB FARM
addToggle(pageFarm, "🛡️ Line Guard (bonk + buah dekat)", "lineGuard")
addToggle(pageFarm, "🪓 Chop Farm (multi-zone)", "chopFarm")
addToggle(pageFarm, "🧺 Auto Collect buah jatuh", "autoCollect")
addToggle(pageFarm, "👊 Bonk Semua Player", "bonkAll")
addSlider(pageFarm, "Guard Radius (dari garis)", "guardRadius", 5, 40)
addSlider(pageFarm, "Skip Carrier %", "skipPct", 0, 60)
addSlider(pageFarm, "Chop Dari Zona", "chopStart", 1, 25)
addSlider(pageFarm, "Chop Sampai Zona", "chopEnd", 1, 25)

-- TAB SETTINGS
addToggle(pageSet, "🥚 Auto Feed Telur", "autoFeed")
addToggle(pageSet, "🏋️ Auto Training", "autoTrain")
addToggle(pageSet, "🌐 Auto Hop (server sepi)", "autoHop")
addToggle(pageSet, "🔁 Auto Rejoin saat kick", "autoRejoin")
addToggle(pageSet, "😴 Anti-AFK", "antiAfk")
addToggle(pageSet, "⚡ FPS Boost", "fps")
addSlider(pageSet, "Hop Kalau Player <=", "hopBelow", 2, 8)
addSlider(pageSet, "Hop Target Min", "hopMin", 2, 20)
addSlider(pageSet, "Hop Target Max", "hopMax", 5, 30)

-- TAB MISC
addButton(pageMisc, "📍 Set Guard Spot (posisi sekarang)", function()
    GUARD_POS = detectGuard()
    saveConfig()
end)
addButton(pageMisc, "🏁 Set Finish Spot (garis finish)", function()
    local _, _, r = parts()
    if r then
        FINISH_POS = r.Position
        saveConfig()
    end
end)
addButton(pageMisc, "🎁 Redeem Kode Sekarang", function()
    redeemCodes()
end)
addButton(pageMisc, "🔁 Rejoin Sekarang", function()
    rejoinNow()
end)
addButton(pageMisc, "⏸️ Matikan Semua Farm", function()
    OPT.lineGuard = false
    OPT.chopFarm = false
    OPT.autoCollect = false
    OPT.autoFeed = false
    OPT.autoTrain = false
    saveConfig()
    for _, key in ipairs({ "lineGuard", "chopFarm", "autoCollect", "autoFeed", "autoTrain" }) do
        if toggles[key] then toggles[key](false) end
    end
end)
addButton(pageMisc, "✕ Hapus UI", function()
    alive = false
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(fpsOff)
    pcall(afkOff)
    saveConfig()
    pcall(function() gui:Destroy() end)
end, C.bad)

-- STATUS REFRESH
local function refreshStatus()
    pcall(function()
        local _, _, r = parts()
        local ref = GUARD_POS or (r and r.Position)
        local nt = ref and #targetsFromGuard() or 0
        local nf = ref and #fruitsNear(ref, 10) or 0
        local gp = GUARD_POS
            and string.format("%.0f,%.0f,%.0f", GUARD_POS.X, GUARD_POS.Y, GUARD_POS.Z)
            or "belum"
        local fp = FINISH_POS and "set" or "belum"
        local rs
        if restUntil > 0 then
            rs = "REST"
        else
            rs = string.format("%dm", math.max(0, math.floor((nextRest - os.time()) / 60)))
        end
        statusLbl.Text = string.format(
            "Player:%d | Guard:%s | Finish:%s\nTarget garis:%d | Buah:%d | Rest:%s\nGerak: JALAN KAKI | TP/Speed: NONE",
            #Players:GetPlayers(), gp, fp, nt, nf, rs)
    end)
end

task.spawn(function()
    while alive do
        task.wait(1)
        refreshStatus()
    end
end)

--================ AUTO START DARI CONFIG ================
task.spawn(function()
    task.wait(3)
    if OPT.antiAfk then afkOn() end
    if OPT.fps then fpsOn() end
    pcall(redeemCodes)
    if OPT.lineGuard then
        if not GUARD_POS then GUARD_POS = detectGuard() end
        task.spawn(loopGuard)
    end
    if OPT.chopFarm then task.spawn(loopChop) end
    if OPT.autoCollect then task.spawn(loopCollect) end
    if OPT.autoFeed then task.spawn(loopFeed) end
    if OPT.autoTrain then task.spawn(loopTrain) end
    if OPT.autoHop then task.spawn(loopHop) end
end)

-- SAVE PERIODIK + RESPAWN
task.spawn(function()
    while alive do
        task.wait(60)
        if alive and os.time() - lastSave >= 55 then saveConfig() end
    end
end)
track(LP.CharacterAdded:Connect(function()
    task.wait(2)
    if alive then
        saveConfig()
        if OPT.antiAfk then afkOn() end
    end
end))

--================ CLEANUP ================
env.__YantoHubCleanup = function()
    alive = false
    pcall(fpsOff)
    pcall(afkOff)
    saveConfig()
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    conns = {}
    pcall(function() gui:Destroy() end)
end

print("[YantoHub v9.1 FULL] Config: " .. (folderOK and "YantoHub/" or "flat")
    .. " | B1-B9 fixed | L1-L7 restored | Legal movement only.")
