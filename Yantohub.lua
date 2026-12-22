--[[ YANTO HUB v13 - HINDARI HALANGAN SAAT CARRY (TANPA TEMBUS)
  v13: noclip dihapus; saat bawa buah, cek depan (benda/player) lalu belok ke jalur aman
       pakai tombol Farm game bila pohon tidak terbaca, SALIN DATA GAME untuk diagnosa
  Perubahan dari v10.3:
   1. Deteksi bawa buah dari POSE TANGAN diangkat + benda di atas kepala (tidak lagi tebak nama)
   2. Jalan pakai PathfindingService, mount/benda bawaan/player diabaikan saat cek halangan
   3. Rekam Rute Pulang (cadangan kalau pathfinding masih nabrak)
   4. Set Finish/Train ada notifikasi, langsung tersimpan, tidak ditebak otomatis
   5. Tidak pegang kapak saat bawa buah; error tampil di status, tidak bikin farm macet
]]
local Players  = game:GetService("Players")
local UIS      = game:GetService("UserInputService")
local RS       = game:GetService("ReplicatedStorage")
local WS       = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local Http     = game:GetService("HttpService")
local Teleport = game:GetService("TeleportService")
local PFS      = game:GetService("PathfindingService")
local VU       = game:GetService("VirtualUser")
local LP       = Players.LocalPlayer
local env      = (getgenv and getgenv()) or _G
if env.__YantoHubCleanup then pcall(env.__YantoHubCleanup) end

local alive = true
local conns = {}
local function track(c) conns[#conns+1] = c; return c end
local function rand(a,b) return a + math.random()*(b-a) end

-- ============ CONFIG ============
local CFG_FILE, SCRIPT_FILE = "YantoHubConfig.json", "YantoHub.lua"
local OPT = {
    autoFarm=false, chopFarm=false, autoCollect=false, autoFeed=false, autoTrain=false,
    antiAfk=true, autoHop=false, autoRejoin=true, fps=false,
    farmStart=20, farmEnd=25, chopStart=20, chopEnd=25, strictZone=true,
    cycleDelayMin=4, cycleDelayMax=9, carryDodge=true, dodgeRadius=15,
    collectRadius=45, bodyRadius=3, rejoinStuck=false,
    hopBelow=3, hopMin=6, hopMax=15, axeToolName="",
}
local FINISH_POS, TRAIN_POS = nil, nil
local ROUTE = {}
local FARM_POS, scanInfo = nil, ""
local farmState, currentTreeName, lastFruitCount = "IDLE", "-", 0
local notice, noticeUntil = "", 0
local function say(msg, secs) notice = msg; noticeUntil = os.clock() + (secs or 4); print("[YantoHub] "..msg) end

local function pack3(v) return {v.X, v.Y, v.Z} end
local function vec(t) if type(t)=="table" and t[3] then return Vector3.new(t[1],t[2],t[3]) end end

local function saveConfig()
    if type(writefile)~="function" then return false end
    return (pcall(function()
        local d = {opt=OPT, place=game.PlaceId, route={}}
        if FINISH_POS then d.finish = pack3(FINISH_POS) end
        if TRAIN_POS then d.train = pack3(TRAIN_POS) end
        if FARM_POS then d.spot = pack3(FARM_POS) end
        for i,p in ipairs(ROUTE) do d.route[i] = pack3(p) end
        writefile(CFG_FILE, Http:JSONEncode(d))
    end))
end

pcall(function()
    local d = Http:JSONDecode(readfile(CFG_FILE))
    if type(d.opt)~="table" then return end -- config lama diabaikan (posisinya bisa salah)
    for k in pairs(OPT) do if d.opt[k]~=nil then OPT[k]=d.opt[k] end end
    if d.place == game.PlaceId then
        FINISH_POS, TRAIN_POS, FARM_POS = vec(d.finish), vec(d.train), vec(d.spot)
        for _,p in ipairs(d.route or {}) do ROUTE[#ROUTE+1] = vec(p) end
    end
end)

-- ============ UTILITY ============
local function cfOf(o)
    if not o or not o.Parent then return nil end
    if o:IsA("BasePart") then return o.CFrame end
    if o:IsA("Model") then
        if o.PrimaryPart then return o.PrimaryPart.CFrame end
        local ok,pv = pcall(function() return o:GetPivot() end)
        if ok and pv then return pv end
    end
    local p = o:FindFirstChildWhichIsA("BasePart",true)
    return p and p.CFrame or nil
end

local function parts()
    local c = LP.Character
    if not c then return nil,nil,nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    local r = c:FindFirstChild("HumanoidRootPart")
    if not h or not r or h.Health<=0 then return nil,nil,nil end
    return c,h,r
end

local function has(str, words)
    if not str then return false end
    local s = str:lower()
    for _,w in ipairs(words) do if s:find(w,1,true) then return true end end
    return false
end
local function flat(a,b) return Vector3.new(b.X-a.X, 0, b.Z-a.Z) end

local FRUIT_WORDS = {"apple","mango","pineapple","coconut","banana","orange","grape","strawberry",
    "chili","meat","candy","snow","chocolate","fruit","divine","astral","void","frozen","golden",
    "rainbow","meteor","crystal","pumpkin","watermelon","peach","pear","lemon","cherry","kiwi",
    "plum","berry","melon","papaya","durian","rambutan","pisang","apel","mangga","jeruk",
    "anggur","semangka","nanas","acorn","brass"}
local AXE_WORDS = {"axe","hatchet","chopper","kapak","tomahawk"}
local function isAxeName(n)
    n = n:lower()
    for _,w in ipairs(AXE_WORDS) do if n:find(w,1,true) then return true end end
    return false
end
local NOT_AXE = {"mount","pet","egg","feed","seed","bait","sword","bat","club","rod","hammer"}
local MUTATION_WORDS = {"divine","astral","void","frozen","golden","rainbow","meteor","crystal",
    "dragon","phoenix","shadow","lava","celestial","galaxy","cosmic","neon","plasma","cyber",
    "mecha","ancient","mythic","legendary","secret","exclusive","godly"}
local function prioScore(name)
    local ln = name:lower()
    for i,w in ipairs(MUTATION_WORDS) do if ln:find(w,1,true) then return i end end
    return #MUTATION_WORDS+1
end

-- ============ DAFTAR ABAIKAN (diri, mount, bawaan, player) ============
local function myAssembly()
    local c,_,r = parts()
    local list = {}
    if not c then return list end
    pcall(function()
        for _,p in ipairs(r:GetConnectedParts(true)) do
            if not p:IsDescendantOf(c) then list[#list+1] = p end
        end
    end)
    return list
end

local function ignoreList(extra)
    local list = myAssembly()
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl.Character then list[#list+1] = pl.Character end
    end
    if extra then list[#list+1] = extra end
    local _,_,r = parts()
    if r then -- hewan/pet yang tidak menempel (tidak di-anchor, dekat badan)
        for _,m in ipairs(WS:GetChildren()) do
            if m:IsA("Model") then
                local pp = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart")
                if pp and not pp.Anchored and (pp.Position - r.Position).Magnitude < 8 then list[#list+1] = m end
            end
        end
    end
    return list
end

local function rayParams(extra)
    local p = RaycastParams.new()
    p.FilterType = Enum.RaycastFilterType.Exclude
    p.FilterDescendantsInstances = ignoreList(extra)
    pcall(function() p.RespectCanCollide = true end) -- daun/zona tembus tidak dihitung
    return p
end

-- ============ DETEKSI BAWA BUAH ============
local function armsRaised(c)
    local head = c:FindFirstChild("Head")
    local lh, rh = c:FindFirstChild("LeftHand"), c:FindFirstChild("RightHand")
    if head and lh and rh then -- R15
        return lh.Position.Y > head.Position.Y - 0.3 and rh.Position.Y > head.Position.Y - 0.3
    end
    local torso = c:FindFirstChild("Torso")
    local la, ra = c:FindFirstChild("Left Arm"), c:FindFirstChild("Right Arm")
    if torso and la and ra then -- R6
        return la.Position.Y > torso.Position.Y + 0.8 and ra.Position.Y > torso.Position.Y + 0.8
    end
    return false
end

local function overheadPart(c)
    local head = c:FindFirstChild("Head")
    if not head then return nil end
    local minY = head.Position.Y + 1.5
    local function skip(p)
        local m = p
        while m and m ~= c do
            if m:IsA("Accessory") or m:IsA("Tool") then return true end
            m = m.Parent
        end
        return false
    end
    for _,p in ipairs(c:GetDescendants()) do
        if p:IsA("BasePart") and p ~= head and p.Transparency < 0.9 and p.Size.X*p.Size.Y*p.Size.Z >= 6
           and p.Position.Y > minY and not skip(p) then return p end
    end
    for _,p in ipairs(myAssembly()) do
        if p.Transparency < 0.9 and p.Position.Y > minY and p.Size.X*p.Size.Y*p.Size.Z >= 6
           and flat(head.Position, p.Position).Magnitude < 7 then return p end
    end
    return nil
end

local carrying, hitOn, hitOff = false, 0, 0
local function carryTick()
    local c = parts()
    local raw = false
    if c then pcall(function() raw = armsRaised(c) or overheadPart(c) ~= nil end) end
    if raw then hitOn, hitOff = hitOn+1, 0 else hitOff, hitOn = hitOff+1, 0 end
    if hitOn >= 3 then carrying = true elseif hitOff >= 5 or not c then carrying = false end
end
task.spawn(function() while alive do carryTick(); task.wait(0.15) end end)
local function selfCarrying() return carrying end

-- ============ TOMBOL BAWAAN GAME (Farm) ============
local function pressGameButton(label)
    local found = false
    pcall(function()
        for _,d in ipairs(LP.PlayerGui:GetDescendants()) do
            if (d:IsA("TextButton") or d:IsA("ImageButton")) and not d:FindFirstAncestor("YantoHub13") then
                local txt = d:IsA("TextButton") and d.Text or ""
                for _,t in ipairs(d:GetDescendants()) do
                    if t:IsA("TextLabel") then txt = txt..t.Text end
                end
                local shown, a = true, d
                while a and a ~= LP.PlayerGui do
                    if (a:IsA("GuiObject") and a.Visible == false) or (a:IsA("ScreenGui") and a.Enabled == false) then shown = false end
                    a = a.Parent
                end
                if shown and txt:lower():gsub("[^%a]","") == label:lower() then
                    if firesignal then
                        firesignal(d.MouseButton1Click); firesignal(d.Activated)
                    else
                        local inset = game:GetService("GuiService"):GetGuiInset()
                        local p, sz = d.AbsolutePosition, d.AbsoluteSize
                        VU:ClickButton1(Vector2.new(p.X + sz.X/2, p.Y + sz.Y/2 + inset.Y), WS.CurrentCamera.CFrame)
                    end
                    found = true
                    return
                end
            end
        end
    end)
    return found
end

-- ============ NAVIGASI ============
local WALK_ID = 0
local lastProgress = os.clock()
local function progress() lastProgress = os.clock() end
local function clearAhead(from, dir, dist)
    local origin = from + Vector3.new(0, 1, 0)
    local params = rayParams()
    local ok, hit = pcall(function()
        return WS:Spherecast(origin, math.max(1.5, OPT.bodyRadius*0.6), dir*dist, params)
    end)
    if not ok then ok, hit = pcall(function() return WS:Raycast(origin, dir*dist, params) end) end
    return (not ok) or hit == nil
end

local function rotate(d, deg)
    local a = math.rad(deg)
    return Vector3.new(d.X*math.cos(a) - d.Z*math.sin(a), 0, d.X*math.sin(a) + d.Z*math.cos(a))
end

local function freeDir(from, dir, dist)
    for _,deg in ipairs({0,35,-35,65,-65,95,-95,135,-135,180}) do
        local d = rotate(dir, deg)
        if clearAhead(from, d, dist) then
            local floor = WS:Raycast(from + d*5 + Vector3.new(0,6,0), Vector3.new(0,-24,0), rayParams())
            if floor then return d end
        end
    end
    return nil
end

-- ============ HINDARI HALANGAN (HANYA SAAT CARRY) ============
local returning = false
local side, sideUntil = 1, 0
local function avoidOn() return OPT.carryDodge and (returning or selfCarrying()) end

local function halfWidth() -- setengah lebar karakter + hewan
    local c,_,r = parts()
    if not c then return 3 end
    local w = 2
    local list = myAssembly()
    for _,d in ipairs(c:GetDescendants()) do
        if d:IsA("BasePart") then list[#list+1] = d end
    end
    for _,d in ipairs(list) do
        w = math.max(w, flat(r.Position, d.Position).Magnitude)
    end
    return math.clamp(w, 2, 6)
end

local function safeDir(from, dir, len, half)
    for _,pl in ipairs(Players:GetPlayers()) do
        local pr = pl ~= LP and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
        if pr then
            local to = flat(from, pr.Position)
            local d = to.Magnitude
            if d > 0.1 and d < OPT.dodgeRadius and to.Unit.X*dir.X + to.Unit.Z*dir.Z > 0.5 then return false end
        end
    end
    local params = rayParams()
    local right = Vector3.new(-dir.Z, 0, dir.X)
    for _,off in ipairs({-half, 0, half}) do
        for _,y in ipairs({-1.5, 1, 5}) do -- kaki hewan, badan, buah di atas kepala
            local hit = WS:Raycast(from + right*off + Vector3.new(0,y,0), dir*len, params)
            if hit and hit.Normal.Y < 0.6 then return false end -- tanjakan tidak dihitung
        end
    end
    return true
end

-- nil = depan aman; vektor = arah belok; false = semua arah tertutup
local function detour(from, goal, speed, half)
    local f = flat(from, goal)
    if f.Magnitude < 2 then return nil end
    local dir = f.Unit
    local len = math.min(math.clamp(speed*0.45, 8, 16), f.Magnitude)
    if safeDir(from, dir, len, half) then return nil end
    if os.clock() > sideUntil then side = 1 end
    for _,deg in ipairs({30, 55, 80, 110}) do
        for _,sg in ipairs({side, -side}) do
            local d = rotate(dir, deg*sg)
            if safeDir(from, d, 9, half)
               and WS:Raycast(from + d*7 + Vector3.new(0,4,0), Vector3.new(0,-22,0), rayParams()) then
                side, sideUntil = sg, os.clock() + 2 -- tahan sisi yang sama biar tidak goyang
                return d
            end
        end
    end
    return false
end

local function computePath(from, to)
    local tall = selfCarrying() and 10 or 6
    local tries = { {avoidOn() and halfWidth() or OPT.bodyRadius, tall}, {3, 6}, {2, 5} }
    for _,t in ipairs(tries) do
        local path = PFS:CreatePath({AgentRadius=t[1], AgentHeight=t[2],
            AgentCanJump=not selfCarrying(), AgentCanClimb=false, WaypointSpacing=6})
        local ok = pcall(function() path:ComputeAsync(from, to) end)
        if ok and path.Status == Enum.PathStatus.Success then return path:GetWaypoints() end
    end
    return nil
end

-- jalan lurus ke satu titik; "ok" sampai, "stuck" mentok, "stop" dibatalkan
local function stepTo(pos, reach, maxTime, id, keep)
    local t0 = os.clock()
    local mark, markT = nil, t0
    local half = avoidOn() and halfWidth() or 3
    while os.clock() - t0 < maxTime do
        if not alive or WALK_ID ~= id or (keep and not keep()) then return "stop" end
        local _,h,r = parts()
        if not h then return "stop" end
        if flat(r.Position, pos).Magnitude <= math.max(reach, h.WalkSpeed*0.1) then return "ok" end
        local d = nil
        if avoidOn() then d = detour(r.Position, pos, h.WalkSpeed, half) end
        if d then
            farmState = "HINDARI"
            h:MoveTo(r.Position + d*8)
            task.wait(0.35)
            return "replan"
        elseif d == false then
            h:MoveTo(r.Position) -- tunggu sebentar (biasanya orang lewat)
            task.wait(0.4)
            return "stuck"
        end
        h:MoveTo(pos)
        mark = mark or r.Position
        if os.clock() - markT >= 0.8 then
            if flat(mark, r.Position).Magnitude < 1.5 then return "stuck" end
            mark, markT = r.Position, os.clock()
        end
        task.wait(0.08)
    end
    return "stuck"
end

local function navigate(target, timeout, keep, reach)
    if not target then return false end
    reach = reach or 5
    WALK_ID = WALK_ID + 1
    local id, t0, stuck = WALK_ID, os.clock(), 0
    local function done() local _,_,r = parts(); return r and flat(r.Position, target).Magnitude <= reach end
    local function unstick()
        stuck = stuck + 1
        local _,h,r = parts()
        if not h then return end
        local f = flat(r.Position, target)
        if f.Magnitude < 0.1 then return end
        local side = rotate(f.Unit, stuck % 2 == 0 and 100 or -100)
        local d = freeDir(r.Position, side, 6) or -f.Unit
        if stuck >= 2 and not selfCarrying() then h.Jump = true end
        h:MoveTo(r.Position + d*8)
        task.wait(0.6)
    end
    while alive and WALK_ID == id and os.clock() - t0 < (timeout or 40) do
        if keep and not keep() then return false end
        if done() then return true end
        local _,h,r = parts()
        if not h then return false end
        local wps = computePath(r.Position, target)
        if wps then
            for i = 2, #wps do
                local _,h2,r2 = parts()
                if not h2 then return false end
                if wps[i].Action == Enum.PathWaypointAction.Jump and not selfCarrying() then h2.Jump = true end
                local res = stepTo(wps[i].Position, 3.5, 3, id, keep)
                if res == "stop" then return false end
                if res == "stuck" then unstick(); break end
                if res == "replan" then break end -- hitung ulang jalur
                if done() then return true end
            end
        else
            -- tidak ada jalur: jalan menghindar manual lalu coba lagi
            local f = flat(r.Position, target)
            local d = f.Magnitude > 0.1 and freeDir(r.Position, f.Unit, 8)
            if d then
                if stepTo(r.Position + d*8, 3, 1.5, id, keep) == "stuck" then unstick() end
            else
                unstick()
            end
        end
        task.wait()
    end
    return done() and true or false
end

local function nearestIndex(pos)
    local bi, bd = nil, math.huge
    for i,p in ipairs(ROUTE) do
        local d = (p - pos).Magnitude
        if d < bd then bi, bd = i, d end
    end
    return bi, bd
end

-- pakai rute rekaman kalau cocok (dua arah), selain itu pathfinding
local function travel(target, keep, reach)
    local _,_,r = parts()
    if not r or not target then return false end
    if #ROUTE >= 3 then
        local i, di = nearestIndex(r.Position)
        local j, dj = nearestIndex(target)
        if di < 60 and dj < 80 and math.abs(i-j) >= 2 then
            farmState = "IKUT_RUTE"
            navigate(ROUTE[i], 25, keep, 5)
            local id = WALK_ID
            for k = i, j, (j > i and 1 or -1) do
                local res = stepTo(ROUTE[k], 4.5, 4, id, keep)
                if res == "stop" then return false end
                if res == "stuck" or res == "replan" then navigate(ROUTE[k], 12, keep, 5); id = WALK_ID end
            end
        end
    end
    return navigate(target, 60, keep, reach)
end

-- ============ ZONA & POHON ============
local TREE_EXCLUDE = {"sign","portal","shop","egg","pet","mount","npc","spawn","barrier","fence",
    "base","floor","ground","platform","pad","teleport","door","gate","display","stand","board",
    "text","button","house","building","wall","path","road","grass","plot","zone","banner",
    "label","decal","lamp","post"}
local TREE_INCLUDE = {"tree","palm","mango","apple","banana","orange","grape","berry","wood","oak",
    "pine","cherry","peach","pear","lemon","coconut","strawberry","chili","meat","candy","snow",
    "mecha","trunk","leaves","leaf"}

local function looksLikeTree(obj, fromFolder)
    if not obj or not obj.Parent then return false end
    if not (obj:IsA("Model") or obj:IsA("Folder") or obj:IsA("BasePart")) then return false end
    if obj:FindFirstChildOfClass("Humanoid") or (not fromFolder and has(obj.Name, TREE_EXCLUDE)) then return false end
    if obj:GetAttribute("Chopped") == true or obj:GetAttribute("Destroyed") == true
       or obj:GetAttribute("Health") == 0 then return false end
    if not (obj:IsA("BasePart") or obj:FindFirstChildWhichIsA("BasePart", true)) then return false end
    if fromFolder or has(obj.Name, TREE_INCLUDE) then return true end
    for _,d in ipairs(obj:GetDescendants()) do
        if (d:IsA("BasePart") or d:IsA("Model")) and has(d.Name, TREE_INCLUDE) then return true end
    end
    if obj:IsA("Model") then
        local ok, _, sz = pcall(function() return obj:GetBoundingBox() end)
        if ok and sz and sz.Y >= 5 and sz.X*sz.Y*sz.Z >= 25 then return true end
    end
    return false
end

local function collectZoneMap()
    local map = {}
    local function scan(obj, depth)
        if depth > 7 then return end
        local lower = obj.Name:lower()
        local num = tonumber(lower:match("(%d+)"))
        if num and num >= 1 and num <= 25
           and (lower:find("zone") or lower:find("forest") or lower:find("orchard") or lower:find("tree")) then
            map[num] = map[num] or {}
            table.insert(map[num], obj)
        end
        for _,ch in ipairs(obj:GetChildren()) do
            if ch:IsA("Folder") or ch:IsA("Model") or ch:IsA("BasePart") then scan(ch, depth+1) end
        end
    end
    scan(WS, 0)
    return map
end

local function treesIn(container)
    local out, seen = {}, {}
    local function add(m, fromFolder)
        if not seen[m] and looksLikeTree(m, fromFolder) then seen[m] = true; out[#out+1] = m end
    end
    local folder
    for _,d in ipairs(container:GetDescendants()) do
        if (d:IsA("Folder") or d:IsA("Model")) and d.Name:lower() == "trees" then folder = d break end
    end
    if folder then
        for _,ch in ipairs(folder:GetChildren()) do add(ch, true) end
    else
        for _,ch in ipairs(container:GetChildren()) do
            add(ch, false)
            if ch:IsA("Folder") or ch:IsA("Model") then
                for _,sub in ipairs(ch:GetChildren()) do
                    if sub:IsA("Model") then add(sub, false) end
                end
            end
        end
    end
    return out
end

local blacklist = setmetatable({}, {__mode="k"})
local badDrop = setmetatable({}, {__mode="k"})
local function scoreTree(tree, myPos)
    local cf = cfOf(tree)
    if not cf then return -math.huge end
    local score = 0
    local ln = tree.Name:lower()
    for i,w in ipairs(MUTATION_WORDS) do
        if ln:find(w,1,true) then score = 400 - i*10 break end
    end
    for _,an in ipairs({"Size","Scale","Growth","Level","Tier","Rarity","Age","Stage","Health","HP","Wood","Mutation","Value","Multiplier"}) do
        local v = tree:GetAttribute(an)
        if type(v)=="number" then score = score + v*15
        elseif type(v)=="string" and has(v, MUTATION_WORDS) then score = score + 120 end
    end
    for _,d in ipairs(tree:GetDescendants()) do
        if has(d.Name, MUTATION_WORDS) then score = score + 60 end
    end
    if tree:IsA("Model") then
        local ok,_,sz = pcall(function() return tree:GetBoundingBox() end)
        if ok and sz then score = score + math.min(sz.X*sz.Y*sz.Z*0.01, 200) + sz.Y*2.5 end
    end
    return score - (cf.Position - myPos).Magnitude*0.02
end

local function extraTrees(map)
    local centers = {}
    for z,list in pairs(map) do
        local cf = cfOf(list[1])
        if cf then centers[z] = cf.Position end
    end
    local out = {}
    for _,d in ipairs(WS:GetDescendants()) do
        if (d:IsA("Folder") or d:IsA("Model")) and d.Name:lower() == "trees" then
            for _,tree in ipairs(d:GetChildren()) do
                local zone, a = nil, d
                while a and a ~= WS and not zone do
                    zone = tonumber(a.Name:match("(%d+)")); a = a.Parent
                end
                local cf = cfOf(tree)
                if not zone and cf then
                    local bd = math.huge
                    for z,c in pairs(centers) do
                        if (c - cf.Position).Magnitude < bd then zone, bd = z, (c - cf.Position).Magnitude end
                    end
                end
                if zone and looksLikeTree(tree, true) then out[#out+1] = {tree, zone} end
            end
        end
    end
    return out
end

local function scanBestTree(zStart, zEnd)
    local _,_,r = parts()
    if not r then return nil end
    local map = collectZoneMap()
    local best, bestScore, seen = nil, -math.huge, {}
    local zones, total, blocked = 0, 0, 0
    local function consider(tree)
        if seen[tree] then return end
        seen[tree] = true
        total = total + 1
        if (blacklist[tree] or 0) > os.clock() then blocked = blocked + 1 return end
        local sc = scoreTree(tree, r.Position)
        if sc > bestScore then best, bestScore = tree, sc end
    end
    local function check(a,b)
        for z=a,b do
            if map[z] then zones = zones + 1 end
            for _,cont in ipairs(map[z] or {}) do
                for _,tree in ipairs(treesIn(cont)) do consider(tree) end
            end
        end
    end
    check(zStart, zEnd)
    if total == 0 then
        for _,e in ipairs(extraTrees(map)) do
            if (e[2] >= zStart and e[2] <= zEnd) or not OPT.strictZone then consider(e[1]) end
        end
    end
    if total == 0 and not OPT.strictZone then check(1, 25) end
    scanInfo = "zona:"..zones.." pohon:"..total.." blokir:"..blocked
    if not best and blocked > 0 then blacklist = setmetatable({}, {__mode="k"}) end -- jangan diam, coba lagi
    return best, map
end

local function zoneCenter(map, zStart, zEnd)
    local _,_,r = parts()
    if not r then return nil end
    local best, bd = nil, math.huge
    for z=zStart,zEnd do
        for _,cont in ipairs(map[z] or {}) do
            local cf = cfOf(cont)
            if cf and (cf.Position - r.Position).Magnitude < bd then
                best, bd = cf.Position, (cf.Position - r.Position).Magnitude
            end
        end
    end
    return best
end

-- ============ PROMPT ============
local BLOCK = {"pet","shop","index","gift","mount","wheel","trade","hatch","equip","upgrade","buy",
    "spin","store","view","inventory","backpack","bait","seed"}
local function firePrompt(p)
    pcall(function()
        if type(fireproximityprompt)=="function" then fireproximityprompt(p)
        else p:InputHoldBegin(); task.wait(math.max(p.HoldDuration,0.15)); p:InputHoldEnd() end
    end)
end
local function promptPos(p)
    local par = p.Parent
    if not par then return nil end
    if par:IsA("BasePart") then return par.Position end
    if par:IsA("Attachment") then return par.WorldPosition end
    local cf = cfOf(par)
    return cf and cf.Position
end
local function firePromptsNear(center, root, radius)
    for _,d in ipairs(root:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled
           and not has(d.Name.." "..d.ActionText.." "..d.ObjectText.." "..d.Parent.Name, BLOCK) then
            local p = promptPos(d)
            if p and (p-center).Magnitude <= radius then firePrompt(d) end
        end
    end
end
local function click(x, y)
    pcall(function() VU:ClickButton1(Vector2.new(x,y), WS.CurrentCamera.CFrame) end)
end
local function clickAt(pos)
    pcall(function()
        local vp, on = WS.CurrentCamera:WorldToViewportPoint(pos)
        if on then click(vp.X, vp.Y) end
    end)
end

-- ============ KAPAK ============
local function isAxe(t)
    if not t:IsA("Tool") then return false end
    if OPT.axeToolName ~= "" then return t.Name:lower() == OPT.axeToolName:lower() end
    return has(t.Name, AXE_WORDS)
end
local function findAxe()
    local c = LP.Character
    if not c then return nil end
    local sources = {c, LP:FindFirstChildOfClass("Backpack")}
    for _,src in pairs(sources) do
        for _,t in ipairs(src:GetChildren()) do if isAxe(t) then return t end end
    end
    for _,src in pairs(sources) do
        for _,t in ipairs(src:GetChildren()) do
            if t:IsA("Tool") and not has(t.Name, FRUIT_WORDS) and not has(t.Name, NOT_AXE) then return t end
        end
    end
end
local function swingAxe()
    if selfCarrying() then return end -- jangan sampai buah lepas
    local c,h = parts()
    local t = findAxe()
    if not c or not t then return end
    if t.Parent ~= c then h:EquipTool(t); task.wait(0.1) end
    if t.Parent == c then pcall(function() t:Activate() end) end
end
local function ensureAutoSwingUI()
    pcall(function()
        for _,d in ipairs(LP.PlayerGui:GetDescendants()) do
            if d:IsA("TextButton") or d:IsA("ImageButton") then
                local txt = d:IsA("TextButton") and d.Text or ""
                for _,tl in ipairs(d:GetDescendants()) do
                    if tl:IsA("TextLabel") then txt = txt.." "..tl.Text end
                end
                txt = txt:lower()
                if txt:find("auto swing",1,true) and not has(txt, {"stop","running","active"}) then
                    local p, s = d.AbsolutePosition, d.AbsoluteSize
                    click(p.X + s.X/2, p.Y + s.Y/2)
                    return
                end
            end
        end
    end)
end

-- ============ TEBANG ============
local function standPoints(tree, myPos)
    local cf = cfOf(tree)
    if not cf then return nil, {} end
    local trunk
    for _,d in ipairs(tree:GetDescendants()) do
        if d:IsA("BasePart") and has(d.Name, {"trunk","stem","hitbox","chop","log","wood"}) then trunk = d break end
    end
    local anchor = trunk and trunk.Position or cf.Position
    local width = trunk and math.max(trunk.Size.X, trunk.Size.Z) or 4
    local radius = math.clamp(width/2 + OPT.bodyRadius + 1.5, 5, 11)
    local dir = flat(anchor, myPos)
    dir = dir.Magnitude > 1 and dir.Unit or Vector3.new(1,0,0)
    local pts = {}
    for _,deg in ipairs({0,60,-60,120,-120,180}) do
        local p = anchor + rotate(dir, deg)*radius
        pts[#pts+1] = Vector3.new(p.X, myPos.Y, p.Z)
    end
    return anchor, pts
end

local function treeGone(tree)
    return not tree.Parent or tree:GetAttribute("Chopped") == true
        or tree:GetAttribute("Destroyed") == true or tree:GetAttribute("Health") == 0
end

local function chopTree(tree, keep)
    local _,_,r = parts()
    if not r then return false end
    local anchor, pts = standPoints(tree, r.Position)
    if not anchor then return false end
    local arrived = false
    for i=1,3 do
        if pts[i] and travel(pts[i], keep, 5) then arrived = true break end
        if not keep() then return false end
    end
    local _,_,r2 = parts()
    if not arrived and (not r2 or flat(r2.Position, anchor).Magnitude > 13) then
        blacklist[tree] = os.clock() + 60
        say("Pohon tidak bisa dicapai, ganti pohon")
        return false
    end
    for i=1,20 do
        if not keep() or selfCarrying() or treeGone(tree) then break end
        local _,_,rr = parts()
        if not rr then break end
        if flat(rr.Position, anchor).Magnitude > 13 then navigate(pts[1], 8, keep, 5) end
        clickAt(anchor)
        swingAxe()
        progress()
        task.wait(rand(0.45, 0.8))
    end
    local ok = treeGone(tree) or selfCarrying()
    if ok then FARM_POS = anchor; saveConfig() end
    return ok
end

-- ============ BUAH JATUH ============
local function dropRoot()
    for _,n in ipairs({"GroundFruits","Fruits","DroppedFruits","Drops","FruitDrops"}) do
        local f = WS:FindFirstChild(n)
        if f then return f end
    end
end
local function snapshot(center)
    local s = setmetatable({}, {__mode="k"})
    for _,root in pairs({WS, dropRoot()}) do
        for _,o in ipairs(root:GetChildren()) do
            s[o] = true
            local cf = (o:IsA("Model") or o:IsA("Folder")) and cfOf(o)
            if cf and (cf.Position - center).Magnitude <= OPT.collectRadius + 25 then
                for _,d in ipairs(o:GetDescendants()) do s[d] = true end
            end
        end
    end
    return s
end
local function looksDrop(o)
    if has(o.Name, FRUIT_WORDS) or o:IsA("Tool") then return true end
    for _,an in ipairs({"Fruit","Rarity","Mutation","Value","Type","Crop"}) do
        if o:GetAttribute(an) ~= nil then return true end
    end
    local prompt = o:FindFirstChildWhichIsA("ProximityPrompt", true) or o:FindFirstChildWhichIsA("ClickDetector", true)
    if not prompt then return false end
    local size = o:IsA("BasePart") and o.Size or select(2, o:GetBoundingBox())
    return size.X*size.Y*size.Z <= 200
end
local function scanDrops(snap, center, radius, tree)
    local out, seen, mine = {}, {}, {}
    local gf = dropRoot()
    for _,p in ipairs(myAssembly()) do mine[p] = true end
    local function check(o, inFolder)
        if seen[o] or snap[o] or o == LP.Character or mine[o] then return end
        if (badDrop[o] or 0) > os.clock() then return end
        if not (o:IsA("Model") or o:IsA("BasePart") or o:IsA("Tool")) then return end
        if o:FindFirstChildOfClass("Humanoid") or isAxeName(o.Name) then return end
        local ln = o.Name:lower()
        if has(ln, {"leaf","leaves","trunk","branch","log","ground","baseplate","grass","spawn","wall","fence","sign","tree"}) then return end
        if not inFolder and not looksDrop(o) then return end
        local cf = cfOf(o)
        if cf and (cf.Position - center).Magnitude <= radius then
            seen[o] = true
            out[#out+1] = {model=o, pos=cf.Position, prio=prioScore(o.Name), dist=(cf.Position-center).Magnitude}
        end
    end
    if gf then for _,o in ipairs(gf:GetChildren()) do check(o, true) end end
    for _,o in ipairs(WS:GetChildren()) do
        local cf = o ~= gf and o ~= LP.Character and cfOf(o)
        if cf and (cf.Position - center).Magnitude <= radius + 15 then
            check(o, false)
            if o:IsA("Model") and not o:FindFirstChildOfClass("Humanoid") then
                for _,d in ipairs(o:GetDescendants()) do check(d, false) end
            end
        end
    end
    if tree and tree.Parent then
        for _,d in ipairs(tree:GetDescendants()) do check(d, false) end
    end
    table.sort(out, function(a,b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.dist < b.dist
    end)
    return out
end

local function toolCount()
    local n = 0
    for _,src in pairs({LP:FindFirstChildOfClass("Backpack"), LP.Character}) do
        for _,t in ipairs(src:GetChildren()) do if t:IsA("Tool") then n = n + 1 end end
    end
    return n
end
local function taken(model, tools0)
    if selfCarrying() or toolCount() > tools0 or not model.Parent then return true end
    if LP.Character and model:IsDescendantOf(LP.Character) then return true end
    for _,p in ipairs(myAssembly()) do
        if p == model or p:IsDescendantOf(model) then return true end
    end
    return false
end
local function pickUp(f, keep)
    local tools0 = toolCount()
    local offsets = {Vector3.new(0,0,0), Vector3.new(3,0,0), Vector3.new(-3,0,3)}
    for try=1,3 do
        if not keep() then return false end
        local cf = cfOf(f.model)
        local pos = cf and cf.Position or f.pos
        navigate(pos + offsets[try], 10, keep, try == 1 and 4 or 2)
        if taken(f.model, tools0) then return true end
        local _,h,r = parts()
        if not r then return false end
        firePromptsNear(r.Position, f.model, 16)
        for _,d in ipairs(f.model:GetDescendants()) do
            if d:IsA("ClickDetector") and type(fireclickdetector)=="function" then pcall(fireclickdetector, d, 2) end
        end
        clickAt(pos)
        task.wait(0.6)
        if not taken(f.model, tools0) then
            h:MoveTo(pos); task.wait(0.8)
        end
        if taken(f.model, tools0) then progress() return true end
        say("Buah belum terambil, ulang "..try.."/3")
    end
    badDrop[f.model] = os.clock() + 45
    return false
end

local function collectDrops(snap, center, keep, tree)
    local found = {}
    local deadline = os.clock() + 9
    while keep() and os.clock() < deadline do
        if selfCarrying() then return true, true end
        found = scanDrops(snap, center, OPT.collectRadius, tree)
        if #found > 0 then break end
        task.wait(0.25)
    end
    lastFruitCount = #found
    for i=1,math.min(5, #found) do
        if not keep() then break end
        if found[i].model.Parent then
            farmState = "AMBIL:"..found[i].model.Name
            if pickUp(found[i], keep) then return true, true end
        end
    end
    task.wait(0.5)
    return selfCarrying(), #found > 0
end

-- ============ PULANG & SETOR ============
local lastDeposit, recoveries = os.clock(), 0
local function deposit(keep)
    if not FINISH_POS then say("SET FINISH dulu di tab Misc!"); return false end
    farmState = "PULANG"
    local had = selfCarrying()
    if not travel(FINISH_POS, keep, 4) then
        say("Belum sampai Finish, coba lagi / rekam rute")
        return false
    end
    farmState = "SETOR"
    local offsets = {Vector3.new(0,0,0), Vector3.new(5,0,0), Vector3.new(-5,0,0), Vector3.new(0,0,5), Vector3.new(0,0,-5)}
    for i=1,10 do
        if not keep() then return false end
        local _,h,r = parts()
        if not r then return false end
        pcall(firePromptsNear, r.Position, WS, 16)
        pcall(function()
            local v = WS.CurrentCamera.ViewportSize
            click(v.X/2, v.Y/2)
        end)
        task.wait(0.5)
        if not selfCarrying() then
            progress(); lastDeposit, recoveries = os.clock(), 0
            if had then say("Buah tersetor") end
            return true
        end
        h:MoveTo(FINISH_POS + offsets[i % #offsets + 1])
        task.wait(0.5)
    end
    say("Masih bawa buah: Set Finish tepat di area setor")
    return false
end

local function cycleRest(keep)
    if TRAIN_POS then farmState = "KE_TRAIN"; travel(TRAIN_POS, keep, 4) end
    local a, b = OPT.cycleDelayMin, OPT.cycleDelayMax
    if a > b then a, b = b, a end
    local untilT = os.clock() + rand(a, b)
    farmState = "JEDA"
    while keep() and os.clock() < untilT do task.wait(0.25) end
end

-- ============ LOOP UTAMA ============
local gen = {}
local function startLoop(key, body)
    gen[key] = (gen[key] or 0) + 1
    local mine = gen[key]
    local function keep() return alive and OPT[key] and gen[key] == mine end
    task.spawn(function()
        while keep() do
            local ok, err = pcall(body, keep)
            if not ok then
                farmState = "ERROR"
                say("ERR "..tostring(err):sub(-90), 10)
                task.wait(2)
            end
            task.wait(0.1)
        end
        if gen[key] == mine then farmState = "IDLE" end
    end)
end

local function zoneRange(a, b)
    if a > b then a, b = b, a end
    return a, b
end

local pending, lastGoFarm = nil, -99
local treeFails = setmetatable({}, {__mode="k"})

local function goFarm(keep, map, zs, ze)
    local _,_,r = parts()
    if not r then return end
    local target = FARM_POS or (map and zoneCenter(map, zs, ze))
    if os.clock() - lastGoFarm > 20 and (not target or flat(r.Position, target).Magnitude > 60) then
        lastGoFarm = os.clock()
        if pressGameButton("Farm") then say("Pakai tombol Farm game"); task.wait(2) end
    end
    if target then
        pcall(function() LP:RequestStreamAroundAsync(target) end)
        travel(target, keep, 15)
    end
end

local function bringHome(keep)
    pending = nil
    returning = true
    local ok, done = pcall(deposit, keep)
    returning = false
    if not ok then error(done, 0) end
    if done then cycleRest(keep) end
end

local function farmStep(keep)
    if not parts() then task.wait(1) return end
    if selfCarrying() then
        bringHome(keep)
        task.wait(1)
        return
    end
    if pending then
        if os.clock() > pending.till or pending.tries >= 2 then
            pending = nil
        else
            pending.tries = pending.tries + 1
            farmState = "ULANG_AMBIL"
            local got, found = collectDrops(pending.snap, pending.pos, keep, pending.tree)
            if got then bringHome(keep) elseif not found then pending = nil end
            return
        end
    end
    local zs, ze = zoneRange(OPT.farmStart, OPT.farmEnd)
    farmState = "SCAN"
    local tree, map = scanBestTree(zs, ze)
    if not tree then
        farmState = "CARI_POHON"
        goFarm(keep, map, zs, ze)
        task.wait(rand(2,4))
        return
    end
    currentTreeName, lastFruitCount = tree.Name, 0
    farmState = "TEBANG"
    local treeCf = cfOf(tree)
    local _,_,r0 = parts()
    local center = treeCf and treeCf.Position or r0.Position
    local snap = snapshot(center)
    local chopped = chopTree(tree, keep)
    if not keep() or not parts() then return end
    if not chopped and not selfCarrying() then
        treeFails[tree] = (treeFails[tree] or 0) + 1
        if treeFails[tree] >= 3 then blacklist[tree] = os.clock() + 60; treeFails[tree] = 0 end
        return
    end
    farmState = "TUNGGU_BUAH"
    local got, found = collectDrops(snap, center, keep, tree)
    if got then
        bringHome(keep)
    elseif found then
        pending = {snap=snap, pos=center, tree=tree, tries=0, till=os.clock()+90}
    else
        say("Pohon habis ditebang tapi buah tidak terlihat")
    end
end

local function chopStep(keep)
    if OPT.autoFarm then task.wait(1) return end
    local zs, ze = zoneRange(OPT.chopStart, OPT.chopEnd)
    local tree = scanBestTree(zs, ze)
    if not tree then farmState = "TUNGGU_POHON"; task.wait(3) return end
    currentTreeName, farmState = tree.Name, "TEBANG"
    chopTree(tree, keep)
    task.wait(rand(0.5, 1))
end

local function collectStep(keep)
    local _,_,r = parts()
    if OPT.autoFarm or not r then task.wait(1) return end
    if selfCarrying() then
        if not deposit(keep) then task.wait(2) end
        return
    end
    local list = scanDrops({}, r.Position, OPT.collectRadius)
    if list[1] then pickUp(list[1], keep) end
    task.wait(0.6)
end

local function findRemote(name)
    local prefix
    for _,d in ipairs(RS:GetDescendants()) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
            local n = d.Name:lower()
            if n == name then return d end
            if not prefix and n:sub(1,#name) == name then prefix = d end
        end
    end
    return prefix
end
local function fireRemote(r, ...)
    if not r then return end
    if r:IsA("RemoteEvent") then pcall(r.FireServer, r, ...) else pcall(r.InvokeServer, r, ...) end
end

-- ============ HOP / REJOIN ============
local function queueScript()
    pcall(function()
        if queue_on_teleport and isfile and isfile(SCRIPT_FILE) then
            queue_on_teleport("loadstring(readfile('"..SCRIPT_FILE.."'))()")
        end
    end)
end
local function hop()
    saveConfig(); queueScript()
    local url = "https://games.roblox.com/v1/games/"..game.PlaceId.."/servers/Public?sortOrder=Desc&limit=100"
    local ok, res = pcall(function() return Http:JSONDecode(game:HttpGet(url)) end)
    if not ok or not res.data then return end
    local c = {}
    for _,s in ipairs(res.data) do
        if s.id ~= game.JobId and s.playing and s.playing >= OPT.hopMin and s.playing <= OPT.hopMax then c[#c+1] = s.id end
    end
    if #c > 0 then pcall(function() Teleport:TeleportToPlaceInstance(game.PlaceId, c[math.random(#c)], LP) end) end
end
local function rejoin()
    saveConfig(); queueScript()
    pcall(function() Teleport:Teleport(game.PlaceId, LP) end)
end
pcall(function() track(LP.Kicked:Connect(function() if OPT.autoRejoin then rejoin() end end)) end)

-- ============ FPS / AFK ============
local savedFx
local function fps(on)
    pcall(function()
        if on then
            savedFx = savedFx or {Lighting.GlobalShadows, Lighting.FogEnd}
            Lighting.GlobalShadows, Lighting.FogEnd = false, 100000
        elseif savedFx then
            Lighting.GlobalShadows, Lighting.FogEnd = savedFx[1], savedFx[2]
        end
        if setfpscap then setfpscap(on and 30 or 0) end
    end)
end
pcall(function()
    track(LP.Idled:Connect(function()
        if not OPT.antiAfk then return end
        pcall(function() VU:CaptureController(); VU:ClickButton2(Vector2.new(0,0), WS.CurrentCamera.CFrame) end)
    end))
end)

local starters = {
    autoFarm = function() ensureAutoSwingUI(); startLoop("autoFarm", farmStep) end,
    chopFarm = function() ensureAutoSwingUI(); startLoop("chopFarm", chopStep) end,
    autoCollect = function() startLoop("autoCollect", collectStep) end,
    autoFeed = function() startLoop("autoFeed", function()
        fireRemote(findRemote("feed")); fireRemote(findRemote("equipbest")); task.wait(2) end) end,
    autoTrain = function() startLoop("autoTrain", function()
        fireRemote(findRemote("train") or findRemote("upgrade") or findRemote("strength")); task.wait(2.5) end) end,
    autoHop = function() startLoop("autoHop", function(keep)
        task.wait(20); if keep() and #Players:GetPlayers() <= OPT.hopBelow then hop() end end) end,
}

-- ============ WATCHDOG (PULIH SENDIRI) ============
local function canReload()
    return queue_on_teleport and isfile and isfile(SCRIPT_FILE)
end
local function recover()
    recoveries = recoveries + 1
    WALK_ID = WALK_ID + 1
    pending, carrying, hitOn, hitOff = nil, false, 0, 0
    returning = false
    blacklist = setmetatable({}, {__mode="k"})
    badDrop = setmetatable({}, {__mode="k"})
    progress()
    say("Macet terdeteksi, ulang dari awal ("..recoveries..")")
    if recoveries >= 2 then lastGoFarm = os.clock(); pressGameButton("Farm") end
    starters.autoFarm()
end
task.spawn(function()
    local lastPos
    while alive do
        task.wait(3)
        if OPT.autoFarm then
            local _,_,r = parts()
            if r and (not lastPos or (r.Position - lastPos).Magnitude > 6) then progress(); lastPos = r.Position end
            if farmState == "JEDA" then progress() end
            if os.clock() - lastProgress > 45 then recover() end
            if OPT.rejoinStuck and os.clock() - lastDeposit > 600 and canReload() then
                lastDeposit = os.clock(); rejoin()
            end
        else
            progress(); lastDeposit = os.clock()
        end
    end
end)

-- ============ UI ============
local parent
pcall(function() parent = gethui and gethui() end)
parent = parent or LP:WaitForChild("PlayerGui")

local C = {bg=Color3.fromRGB(4,8,14), panel=Color3.fromRGB(10,20,30), line=Color3.fromRGB(16,185,129),
    neon=Color3.fromRGB(57,255,136), text=Color3.fromRGB(225,250,238), bad=Color3.fromRGB(150,45,60)}
local function mk(cls, props, par)
    local i = Instance.new(cls)
    for k,v in pairs(props) do i[k] = v end
    if par then i.Parent = par end
    if cls=="Frame" or cls=="TextButton" or cls=="TextLabel" then
        local u = Instance.new("UICorner"); u.CornerRadius = UDim.new(0,8); u.Parent = i
    end
    return i
end
local gui = mk("ScreenGui", {Name="YantoHub13", ResetOnSpawn=false, DisplayOrder=999}, parent)
local main = mk("Frame", {AnchorPoint=Vector2.new(0.5,0.5), Position=UDim2.fromScale(0.5,0.5),
    Size=UDim2.fromOffset(300,400), BackgroundColor3=C.bg, BorderSizePixel=0, Active=true}, gui)
local header = mk("TextLabel", {Size=UDim2.new(1,-40,0,32), BackgroundTransparency=1, Text="  YantoHub v13",
    Font=Enum.Font.GothamBold, TextSize=14, TextColor3=C.neon, TextXAlignment=Enum.TextXAlignment.Left}, main)
local function smallBtn(props, par)
    props.BackgroundColor3 = props.BackgroundColor3 or C.panel
    props.Font, props.TextSize, props.TextColor3 = Enum.Font.GothamBold, 12, C.text
    return mk("TextButton", props, par)
end
local minBtn = smallBtn({Position=UDim2.new(1,-34,0,4), Size=UDim2.fromOffset(28,24), Text="-"}, main)
local mini = smallBtn({Position=UDim2.new(0,10,0.5,-22), Size=UDim2.fromOffset(44,44), Text="Y", Visible=false}, gui)
track(minBtn.Activated:Connect(function() main.Visible=false; mini.Visible=true end))
track(mini.Activated:Connect(function() main.Visible=true; mini.Visible=false end))
do
    local drag, ds, sp
    local function isPress(i) return i.UserInputType==Enum.UserInputType.Touch or i.UserInputType==Enum.UserInputType.MouseButton1 end
    track(header.InputBegan:Connect(function(i) if isPress(i) then drag, ds, sp = i, i.Position, main.Position end end))
    track(UIS.InputChanged:Connect(function(i)
        if drag and (i == drag or i.UserInputType==Enum.UserInputType.MouseMovement) then
            local d = i.Position - ds
            main.Position = UDim2.new(sp.X.Scale, sp.X.Offset+d.X, sp.Y.Scale, sp.Y.Offset+d.Y)
        end
    end))
    track(UIS.InputEnded:Connect(function(i) if isPress(i) then drag = nil end end))
end
local status = mk("TextLabel", {Position=UDim2.new(0,8,0,34), Size=UDim2.new(1,-16,0,70),
    BackgroundColor3=C.panel, Font=Enum.Font.Code, TextSize=10, TextColor3=C.text, TextWrapped=true,
    Text="", TextXAlignment=Enum.TextXAlignment.Left}, main)

local pages = {}
local names = {"Farm","Set","Misc"}
for i,n in ipairs(names) do
    local tab = smallBtn({Position=UDim2.new(0,8+(i-1)*96,0,108), Size=UDim2.fromOffset(92,26), Text=n}, main)
    local page = mk("ScrollingFrame", {Position=UDim2.new(0,8,0,140), Size=UDim2.new(1,-16,1,-146),
        BackgroundTransparency=1, BorderSizePixel=0, ScrollBarThickness=3, CanvasSize=UDim2.new(),
        AutomaticCanvasSize=Enum.AutomaticSize.Y, Visible=(i==1)}, main)
    mk("UIListLayout", {Padding=UDim.new(0,5), SortOrder=Enum.SortOrder.LayoutOrder}, page)
    pages[n] = page
    track(tab.Activated:Connect(function() for k,p in pairs(pages) do p.Visible = (k==n) end end))
end

local order = 0
local function nextOrder() order = order + 1; return order end
local toggles = {}
local function addToggle(page, label, key)
    local b = smallBtn({Size=UDim2.new(1,-6,0,32), LayoutOrder=nextOrder()}, pages[page])
    local function paint()
        b.Text = label..(OPT[key] and "  [ON]" or "  [OFF]")
        b.BackgroundColor3 = OPT[key] and C.line or C.panel
    end
    paint(); toggles[key] = paint
    track(b.Activated:Connect(function()
        OPT[key] = not OPT[key]; paint(); saveConfig()
        if key == "fps" then fps(OPT[key])
        elseif OPT[key] and starters[key] then starters[key]()
        elseif not OPT[key] and starters[key] then
            WALK_ID = WALK_ID + 1
        end
    end))
end
local function addStepper(page, label, key, lo, hi, step)
    local row = mk("Frame", {Size=UDim2.new(1,-6,0,30), BackgroundColor3=C.panel, LayoutOrder=nextOrder()}, pages[page])
    local lbl = mk("TextLabel", {Position=UDim2.new(0,36,0,0), Size=UDim2.new(1,-72,1,0), BackgroundTransparency=1,
        Font=Enum.Font.GothamMedium, TextSize=12, TextColor3=C.text, Text=""}, row)
    local function set(v) OPT[key] = math.clamp(v, lo, hi); lbl.Text = label..": "..OPT[key] end
    set(OPT[key])
    for _,d in ipairs({-1, 1}) do
        local b = smallBtn({Position=(d<0 and UDim2.new(0,2,0,2) or UDim2.new(1,-32,0,2)),
            Size=UDim2.fromOffset(30,26), Text=(d<0 and "-" or "+"), BackgroundColor3=C.bg}, row)
        track(b.Activated:Connect(function() set(OPT[key]+d*(step or 1)); saveConfig() end))
    end
end
local function addButton(page, label, fn, col)
    local b = smallBtn({Size=UDim2.new(1,-6,0,32), Text=label, BackgroundColor3=col, LayoutOrder=nextOrder()}, pages[page])
    track(b.Activated:Connect(function()
        task.spawn(function()
            local ok, err = pcall(fn, b)
            if not ok then say("ERR "..tostring(err):sub(-90), 10) end
        end)
    end))
end

addToggle("Farm", "Auto Farm", "autoFarm")
addStepper("Farm", "Farm dari zona", "farmStart", 1, 25)
addStepper("Farm", "Farm sampai zona", "farmEnd", 1, 25)
addToggle("Farm", "Strict Zona", "strictZone")
addToggle("Farm", "Hindari benda & orang (saat carry)", "carryDodge")
addStepper("Farm", "Dodge radius", "dodgeRadius", 5, 30, 5)
addStepper("Farm", "Collect radius", "collectRadius", 10, 60, 5)
addStepper("Farm", "Jeda min (detik)", "cycleDelayMin", 1, 30)
addStepper("Farm", "Jeda max (detik)", "cycleDelayMax", 1, 60)
addToggle("Farm", "Chop Only", "chopFarm")
addStepper("Farm", "Chop dari zona", "chopStart", 1, 25)
addStepper("Farm", "Chop sampai zona", "chopEnd", 1, 25)
addToggle("Farm", "Auto Collect", "autoCollect")
addToggle("Set", "Auto Feed Telur", "autoFeed")
addToggle("Set", "Auto Training", "autoTrain")
addToggle("Set", "Auto Hop", "autoHop")
addStepper("Set", "Hop kalau player <=", "hopBelow", 2, 8)
addStepper("Set", "Hop target min", "hopMin", 2, 20)
addStepper("Set", "Hop target max", "hopMax", 5, 30)
addToggle("Set", "Auto Rejoin", "autoRejoin")
addToggle("Set", "Rejoin kalau 10 mnt gagal setor", "rejoinStuck")
addToggle("Set", "Anti AFK", "antiAfk")
addToggle("Set", "FPS Boost", "fps")

local function setSpot(which)
    local _,_,r = parts()
    if not r then say("Karakter belum siap") return end
    if which == "finish" then FINISH_POS = r.Position else TRAIN_POS = r.Position end
    local ok = saveConfig()
    say("SET "..which:upper().." OK"..(ok and " (tersimpan)" or " (tidak bisa simpan file)"))
end
addButton("Misc", "SET FINISH (berdiri di area setor)", function() setSpot("finish") end)
addButton("Misc", "SET TRAIN (berdiri di area training)", function() setSpot("train") end)
local recording = false
addButton("Misc", "SET FARM (berdiri di area pohon)", function()
    local _,_,r = parts()
    if r then FARM_POS = r.Position; saveConfig(); say("SET FARM OK") end
end)
local function dumpGame()
    local out = {}
    local function add(t) if #out < 700 then out[#out+1] = t end end
    local _,_,r = parts()
    add("PLACE "..game.PlaceId.." POS "..(r and math.floor(r.Position.X)..","..math.floor(r.Position.Y)..","..math.floor(r.Position.Z) or "-"))
    add("INFO "..scanInfo)
    local function walk(o, depth)
        local count = {}
        for _,ch in ipairs(o:GetChildren()) do
            local key = ch.Name:gsub("%d+", "#")..ch.ClassName
            count[key] = (count[key] or 0) + 1
            if count[key] <= 3 and (ch:IsA("Folder") or ch:IsA("Model") or ch:IsA("Tool") or depth == 0) then
                add(string.rep(" ", depth)..ch.Name.." ["..ch.ClassName.."] "..#ch:GetChildren())
                if depth < 5 then walk(ch, depth+1) end
            end
        end
    end
    walk(WS, 0)
    add("-- TOMBOL")
    for _,d in ipairs(LP.PlayerGui:GetDescendants()) do
        if d:IsA("TextLabel") and d.Parent:IsA("GuiButton") and not d:FindFirstAncestor("YantoHub13") then
            add(d.Text.." | "..d.Parent:GetFullName())
        end
    end
    add("-- KARAKTER & TAS")
    for _,src in pairs({LP.Character, LP:FindFirstChildOfClass("Backpack")}) do
        for _,ch in ipairs(src:GetChildren()) do add(ch.Name.." ["..ch.ClassName.."]") end
    end
    return table.concat(out, "\n")
end
addButton("Misc", "SALIN DATA GAME (untuk diagnosa)", function()
    local text = dumpGame()
    local saved = writefile and pcall(writefile, "YantoHub_scan.txt", text)
    local copied = setclipboard and pcall(setclipboard, text)
    say("Data game: "..(saved and "file YantoHub_scan.txt " or "")..(copied and "+ tersalin" or ""), 10)
end)
addButton("Misc", "REKAM RUTE: mulai / selesai", function()
    recording = not recording
    if not recording then
        saveConfig(); say("Rute tersimpan: "..#ROUTE.." titik") return
    end
    ROUTE = {}
    say("Merekam... jalan dari zona farm ke Finish, tekan lagi", 8)
    while alive and recording do
        local _,_,r = parts()
        if r and (#ROUTE == 0 or (r.Position - ROUTE[#ROUTE]).Magnitude >= 6) then ROUTE[#ROUTE+1] = r.Position end
        task.wait(0.15)
    end
end)
addButton("Misc", "Hapus Rute", function() recording = false; ROUTE = {}; saveConfig(); say("Rute dihapus") end)
local function test(pos, label)
    if not pos then say(label.." belum di-set") return end
    if OPT.autoFarm or OPT.chopFarm or OPT.autoCollect then say("Matikan farm dulu") return end
    say("Tes jalan ke "..label)
    local ok = travel(pos, function() return alive end, 4)
    farmState = "IDLE"
    say(ok and ("Sampai di "..label) or ("Gagal ke "..label..", rekam rute"))
end
addButton("Misc", "TES jalan ke Finish", function() test(FINISH_POS, "Finish") end)
addButton("Misc", "TES jalan ke Train", function() test(TRAIN_POS, "Train") end)
addButton("Misc", "CEK CARRY (tekan saat bawa buah)", function()
    local c = parts()
    if not c then return end
    local p = overheadPart(c)
    say("Carry="..tostring(selfCarrying()).." Tangan="..tostring(armsRaised(c))..
        " Atas="..(p and p:GetFullName():sub(-40) or "-").." Kapak="..(findAxe() and findAxe().Name or "-"), 20)
end)
addButton("Misc", "Redeem Kode", function()
    local r = findRemote("code") or findRemote("redeem")
    for _,code in ipairs({"CHRISTMAS","METEOR","SANTA"}) do fireRemote(r, code); task.wait(1.2) end
end)
addButton("Misc", "Rejoin", rejoin)
local function stopAll()
    for _,k in ipairs({"autoFarm","chopFarm","autoCollect","autoFeed","autoTrain","autoHop"}) do
        OPT[k] = false; toggles[k]()
    end
    WALK_ID = WALK_ID + 1
    local _,h,r = parts()
    if h then h:MoveTo(r.Position) end
    saveConfig()
end
addButton("Misc", "STOP SEMUA", stopAll)
local function cleanup()
    alive, recording = false, false
    WALK_ID = WALK_ID + 1
    fps(false)
    for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(function() gui:Destroy() end)
end
addButton("Misc", "Hapus UI", function() saveConfig(); cleanup() end, C.bad)
env.__YantoHubCleanup = cleanup

task.spawn(function()
    while alive do
        status.Text = string.format(" State: %s\n "..scanInfo.."\n Pohon: %s | Carry: %s | Buah: %d\n Finish: %s | Train: %s | Rute: %d\n %s",
            farmState, currentTreeName, selfCarrying() and "YA" or "TIDAK", lastFruitCount,
            FINISH_POS and "SET" or "BELUM", TRAIN_POS and "SET" or "BELUM", #ROUTE,
            os.clock() < noticeUntil and notice or "")
        task.wait(0.3)
    end
end)

task.delay(3, function()
    if not alive then return end
    if OPT.fps then fps(true) end
    for k,start in pairs(starters) do if OPT[k] then start() end end
end)
say("v13 siap. SET FINISH dulu di tab Misc", 10)
