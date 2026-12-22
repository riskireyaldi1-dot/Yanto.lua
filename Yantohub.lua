--[[ YANTO HUB v10.3 STRICT ZONE + ANTI-STUCK + REAL DROP PICKUP
     PERBAIKAN TOTAL DARI v10.2:
       1. STRICT ZONE: range farmStart..farmEnd WAJIB dipatuhi (tanpa fallback Mango)
       2. Robust zone scanner: Zone 20..25 Mecha Forest, Folder/Model/Part, Trees nested
       3. Auto travel ke zona target jika player di luar zona (smartWalkTo)
       4. smartWalkTo: obstacle avoidance raycast + wall sliding + sidestep (anti nyangkut tembok)
       5. scanDroppedFruits strict: hanya GroundFruits/Fruits/Drops atau buah valid (no 22 false positives)
       6. Pickup: ProximityPrompt + ClickDetector + viewport click + touch walk
       7. Auto Swing UI tap ("Tap to start") + Axe Activate
       8. WAIT_DROP wajib 9s sebelum balik training
       9. Carry dodge tanpa lompat; deposit Egg/Feed/Base/Finish
      10. Status lengkap: Zone range, Strict, State, Tree, Carry, Fruit valid
]]
local Players    = game:GetService("Players")
local UIS        = game:GetService("UserInputService")
local RS         = game:GetService("ReplicatedStorage")
local WS         = game:GetService("Workspace")
local TS         = game:GetService("TweenService")
local Lighting   = game:GetService("Lighting")
local Http       = game:GetService("HttpService")
local Teleport   = game:GetService("TeleportService")
local VU         = game:GetService("VirtualUser")
local LP         = Players.LocalPlayer
local env        = (getgenv and getgenv()) or _G
if env.__YantoHubCleanup then pcall(env.__YantoHubCleanup) end

local alive = true
local conns = {}
local function track(c) conns[#conns+1] = c; return c end
local function rand(a,b) return a + math.random()*(b-a) end

-- ================= CONFIG =================
local HUB_FOLDER  = "YantoHub"
local CONFIG_PATH = "YantoHub/config.json"
local FLAT_PATH   = "YantoHubConfig.json"
local SCRIPT_FILE = "YantoHub.lua"
local hasFile   = (type(writefile)=="function") and (type(readfile)=="function")
local hasFolder = (type(makefolder)=="function") and (type(isfolder)=="function")
local function fileExists(p)
    if type(isfile)=="function" then
        local ok,r = pcall(isfile,p); if ok then return r end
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
for i=1,25 do ZONES[#ZONES+1] = "Zone"..i end

local OPT = {
    autoFarm=false, chopFarm=false, autoCollect=false,
    autoFeed=false, autoTrain=false, antiAfk=true, autoHop=false,
    autoRejoin=true, fps=false,
    -- AUTO FARM
    farmStart=20, farmEnd=25,
    strictZone=true, allowFallback=false,
    cycleDelayMin=4, cycleDelayMax=9,
    carryDodge=true, dodgeRadius=15,
    collectRadius=45,
    -- Chop only
    chopStart=20, chopEnd=25,
    -- Hop
    hopBelow=3, hopMin=6, hopMax=15,
    axeToolName="",
}
local FINISH_POS, TRAIN_POS, HOME_POS = nil, nil, nil
local RETURN_POS = Vector3.new(70,3,2)
local runFD,runCF,runCC,runAF,runTR,runHW = false,false,false,false,false,false
local isHopping = false
local savedFx = {}
local lastSave = 0
local farmState = "IDLE"
local currentTreeName = "-"
local lastFruitCount = 0
local autoSwingTapped = false

local function saveConfig()
    if not hasFile then return end
    if os.time() - lastSave < 1 then return end
    pcall(function()
        local d = {}
        for k,v in pairs(OPT) do d[k]=v end
        if FINISH_POS then d.fp={X=FINISH_POS.X,Y=FINISH_POS.Y,Z=FINISH_POS.Z} end
        if TRAIN_POS  then d.tp={X=TRAIN_POS.X, Y=TRAIN_POS.Y, Z=TRAIN_POS.Z} end
        local raw = Http:JSONEncode(d)
        if folderOK then writefile(CONFIG_PATH,raw) else writefile(FLAT_PATH,raw) end
    end)
    lastSave = os.time()
end

local function loadConfig()
    if not hasFile then return end
    pcall(function()
        local p = nil
        if folderOK and fileExists(CONFIG_PATH) then p = CONFIG_PATH
        elseif fileExists(FLAT_PATH) then p = FLAT_PATH
        else return end
        local ok,d = pcall(function() return Http:JSONDecode(readfile(p)) end)
        if not ok or type(d)~="table" then return end
        for k in pairs(OPT) do
            if d[k]~=nil then OPT[k]=d[k] end
        end
        -- Paksa strictZone true kecuali user sengaja ubah
        if d.strictZone == nil then OPT.strictZone = true end
        if d.allowFallback == nil then OPT.allowFallback = false end
        if type(d.fp)=="table" and d.fp.X then FINISH_POS = Vector3.new(d.fp.X,d.fp.Y,d.fp.Z) end
        if type(d.tp)=="table" and d.tp.X then TRAIN_POS  = Vector3.new(d.tp.X,d.tp.Y,d.tp.Z) end
        if p==FLAT_PATH and folderOK then
            pcall(function()
                writefile(CONFIG_PATH,readfile(FLAT_PATH))
                if type(delfile)=="function" then delfile(FLAT_PATH) end
            end)
        end
    end)
end
loadConfig()

-- ================= UTILITY =================
local function cfOf(o)
    if not o or not o.Parent then return nil end
    if o:IsA("BasePart") then return o.CFrame end
    if o:IsA("Model") then
        local r = o.PrimaryPart or o:FindFirstChild("HumanoidRootPart")
        if r and r:IsA("BasePart") then return r.CFrame end
        local ok,pv = pcall(function() return o:GetPivot() end)
        if ok and pv then return pv end
    end
    local p = o:FindFirstChildWhichIsA("BasePart",true)
    if p then return p.CFrame end
    return nil
end

local function parts()
    local c = LP.Character
    if not c then return nil,nil,nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    local r = c:FindFirstChild("HumanoidRootPart")
    if not h or not r or h.Health<=0 then return nil,nil,nil end
    return c,h,r
end

local function textHasAny(str, words)
    if not str then return false end
    local s = str:lower()
    for _,w in ipairs(words) do
        if s:find(w,1,true) then return true end
    end
    return false
end
local function matchesAny(str, words) return textHasAny(str, words) end

-- ================= KEYWORDS =================
local FRUIT_WORDS = {"apple","mango","pineapple","coconut","banana","orange",
    "grape","strawberry","chili","meat","candy","snow","chocolate","fruit",
    "divine","astral","void","frozen","golden","rainbow","meteor",
    "crystal","pumpkin","watermelon","peach","pear","lemon","cherry",
    "kiwi","plum","berry","melon","papaya","durian","rambutan",
    "pisang","apel","mangga","jeruk","anggur","semangka","nanas","stroberi",
    "blackberry","blueberry","raspberry","acorn","brass"}

local AXE_WORDS = {"axe","hatchet","chopper","kapak","pickaxe","tomahawk"}

local NON_FRUIT_WORDS = {"mecha","mech","robot","armor","suit","titan","golem",
    "pet","mount","horse","dog","cat","bike","car","truck","camel","dragon",
    "wings","aura","trail","backpack","hat","helmet","cape","shield",
    "xp","exp","bait","seed","feed","egg","sword","bat","club","stick","rod",
    "paddle","pentungan","tongkat","hammer","mallet","leaf","leaves","trunk",
    "branch","wood","log","base","ground","spawn","sign","barrier"}

local MOUNT_WORDS = {"horse","mount","pet","dog","cat","bike","car","truck","camel","dragon","mecha","mech","robot"}
local ARMOR_WORDS = {"armor","suit","mecha","mech","robot","titan","golem","wings","cape","aura"}

local MUTATION_WORDS = {"divine","astral","void","frozen","golden","rainbow","meteor",
    "crystal","dragon","phoenix","shadow","lava","celestial","galaxy","cosmic","neon",
    "plasma","cyber","mecha","ancient","mythic","legendary","secret","exclusive","godly"}

local PRIORITY = {"divine","astral","void","frozen","golden","rainbow","meteor",
    "crystal","dragon","phoenix","shadow","lava","apple","mango","pineapple",
    "coconut","banana","orange","grape","strawberry","chili","meat","candy","snow"}
local function prioScore(name)
    local ln = name:lower()
    for i,w in ipairs(PRIORITY) do
        if ln:find(w,1,true) then return i end
    end
    return #PRIORITY+1
end

-- ================= FINISH / DEPOSIT =================
local PROMPT_BLOCK_GLOBAL = {
    "pet","shop","index","gift","mount","wheel","trade",
    "hatch","equip","upgrade","buy","spin","store","view","inventory",
    "backpack","sell pet","pets","bait","seed","sellpet"
}
local PROMPT_DEPOSIT_WORDS = {
    "deposit","finish","drop","deliver","sell fruit","sell crop",
    "place","submit","turn in","cash","harvest","collect",
    "egg","feed","base","train","strength"
}

local function findDepositSpots()
    local spots = {}
    local function addObj(ch)
        local ln = ch.Name:lower()
        if (ln:find("egg") or ln:find("feed") or ln:find("finish")
            or ln:find("deposit") or ln:find("base") or ln:find("train")
            or ln:find("strength") or ln:find("deliver") or ln:find("dropoff"))
           and not ln:find("pet") and not ln:find("shop") and not ln:find("mount") then
            local cf = cfOf(ch)
            if cf then spots[#spots+1] = cf.Position end
        end
    end
    local roots = {WS}
    local lobby = WS:FindFirstChild("Lobby")
    if lobby then table.insert(roots, lobby) end
    for _, root in ipairs(roots) do
        for _, ch in ipairs(root:GetChildren()) do
            if ch:IsA("Model") or ch:IsA("BasePart") then addObj(ch) end
        end
    end
    return spots
end

local function detectFinishStrict()
    local spots = findDepositSpots()
    local _,_,r = parts()
    local ref = r and r.Position or RETURN_POS
    local best, bestD = nil, math.huge
    for _, sp in ipairs(spots) do
        local d = (sp - ref).Magnitude
        if d < bestD then bestD = d; best = sp end
    end
    return best or RETURN_POS
end

HOME_POS = detectFinishStrict()

-- ================= SMART WALK (ANTI NYANGKUT TEMBOK) =================
local WALK_ID = 0

local function raycastClear(origin, dir, ignoreList)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = ignoreList or {LP.Character}
    local ok, hit = pcall(function()
        return WS:Raycast(origin, dir, params)
    end)
    if not ok then return true, nil end
    return hit == nil, hit
end

local function raycastFloor(pos, ignoreList)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = ignoreList or {LP.Character}
    local ok, hit = pcall(function()
        return WS:Raycast(pos + Vector3.new(0, 8, 0), Vector3.new(0, -20, 0), params)
    end)
    if not ok then return false, nil end
    return hit ~= nil, hit
end

local function smartWalkTo(targetPos, timeout, avoidJump)
    timeout = timeout or 25
    local _, h, r = parts()
    if not h or not r or not targetPos then return false end
    if (r.Position - targetPos).Magnitude <= 5 then return true end

    WALK_ID = WALK_ID + 1
    local myId = WALK_ID
    local startT = os.clock()
    local lastPos = r.Position
    local lastT = startT
    local stuckCount = 0
    local avoidUntil = 0
    local avoidDir = nil
    local reached = false

    h:MoveTo(targetPos)
    while alive and (os.clock() - startT) < timeout and WALK_ID == myId do
        task.wait(0.1)
        local _, h2, r2 = parts()
        if not h2 or not r2 then break end
        local cur = r2.Position
        local flatTarget = Vector3.new(targetPos.X, cur.Y, targetPos.Z)
        local flatCur = Vector3.new(cur.X, cur.Y, cur.Z)
        local toTarget = Vector3.new(targetPos.X - cur.X, 0, targetPos.Z - cur.Z)
        local dist = toTarget.Magnitude
        if dist <= 5 then reached = true; break end

        local dir = (dist > 0.1) and toTarget.Unit or Vector3.new(1,0,0)
        local origin = cur + Vector3.new(0, 1.5, 0)

        local ignore = {LP.Character}
        local clearAhead, hit = raycastClear(origin, dir * 7, ignore)

        if avoidDir and os.clock() < avoidUntil then
            -- Lanjutkan detour arah samping
            h2:MoveTo(cur + avoidDir * 7)
        elseif not clearAhead then
            -- Cari sudut bebas sekitar tembok
            local angles = {25, -25, 50, -50, 75, -75, 90, -90, 120, -120, 150, -150, 180}
            local bestDir = nil
            for _, deg in ipairs(angles) do
                local rad = math.rad(deg)
                local cosA, sinA = math.cos(rad), math.sin(rad)
                local cand = Vector3.new(
                    dir.X * cosA - dir.Z * sinA,
                    0,
                    dir.X * sinA + dir.Z * cosA
                ).Unit
                local okClear = raycastClear(origin, cand * 7, ignore)
                local hasFloor = raycastFloor(cur + cand * 5, ignore)
                if okClear and hasFloor then
                    bestDir = cand
                    break
                end
            end
            if bestDir then
                avoidDir = bestDir
                avoidUntil = os.clock() + 0.55
                h2:MoveTo(cur + bestDir * 7)
            else
                -- Tidak ada arah bebas: mundur dikit
                avoidDir = -dir
                avoidUntil = os.clock() + 0.45
                h2:MoveTo(cur - dir * 5)
            end
        else
            h2:MoveTo(targetPos)
        end

        -- Stuck detection
        if (cur - lastPos).Magnitude < 0.5 then
            stuckCount = stuckCount + 1
            if stuckCount >= 7 then
                local side = Vector3.new(-dir.Z, 0, dir.X) * (math.random() < 0.5 and 1 or -1)
                if raycastClear(origin, side * 6, ignore) then
                    avoidDir = side
                    avoidUntil = os.clock() + 0.6
                    h2:MoveTo(cur + side * 6)
                else
                    avoidDir = -side
                    avoidUntil = os.clock() + 0.6
                    h2:MoveTo(cur - side * 6)
                end
                if not avoidJump and not selfCarrying() then
                    pcall(function() h2:ChangeState(Enum.HumanoidStateType.Jumping) end)
                end
                stuckCount = 0
            end
        else
            stuckCount = 0
            lastPos = cur
        end
    end
    return reached
end

-- Alias walkTo ke smartWalkTo
local function walkTo(pos, timeout) return smartWalkTo(pos, timeout, false) end

-- ================= CARRY DETECTION (STRICT) =================
local function isLimbPart(d)
    local ln = d.Name:lower():gsub("%s",""):gsub("_","")
    local limbs = {"head","torso","humanoidrootpart","leftarm","rightarm",
        "leftleg","rightleg","upperarm","lowerarm","upperleg","lowerleg","hand","foot","handle"}
    for _, w in ipairs(limbs) do
        if ln == w or ln:find(w,1,true) == 1 then return true end
    end
    return false
end

local CARRY_CACHE = setmetatable({}, {__mode="k"})
local CARRY_TTL = 0.25

local function isCarrying(ch)
    if not ch or not ch.Parent then return false end
    local now = os.clock()
    local e = CARRY_CACHE[ch]
    if e and now - e.t < CARRY_TTL then return e.v end

    local ok, res = pcall(function()
        local root = ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head")
        if not root then return false end
        -- 1) Model/Part fruit di atas kepala/karakter (bukan armor/mount/limb/axe)
        for _, d in ipairs(ch:GetDescendants()) do
            if d:IsA("Model") or d:IsA("BasePart") then
                local inTool = false
                local p = d.Parent
                while p and p ~= ch do
                    if p:IsA("Tool") then inTool = true break end
                    p = p.Parent
                end
                if not inTool and d ~= ch and not isLimbPart(d)
                   and not d:IsA("Accessory") and not d:IsA("Accoutrement") then
                    local dn = d.Name:lower()
                    if not matchesAny(dn, MOUNT_WORDS) and not matchesAny(dn, ARMOR_WORDS)
                       and not matchesAny(dn, AXE_WORDS) then
                        if matchesAny(dn, FRUIT_WORDS) then return true end
                        local pos = nil
                        if d:IsA("BasePart") then pos = d.Position else local cf = cfOf(d); pos = cf and cf.Position end
                        if pos then
                            local rel = pos - root.Position
                            if rel.Y >= 2.0 and rel.Y <= 16 and rel.Magnitude <= 14 then
                                local hasAttr = false
                                pcall(function()
                                    for _, an in ipairs({"Fruit","Rarity","Mutation","Type","Value","Multiplier"}) do
                                        if d:GetAttribute(an) ~= nil then hasAttr = true break end
                                    end
                                end)
                                if hasAttr and not matchesAny(dn, {"leaf","leaves","trunk","wood","log","branch","base","ground"}) then
                                    return true
                                end
                            end
                        end
                    end
                end
            end
        end
        -- 2) Model buah yang di-parent ke Workspace dan menempel di atas kepala karakter
        for _, m in ipairs(WS:GetChildren()) do
            if m:IsA("Model") or m:IsA("BasePart") then
                local mn = m.Name:lower()
                if matchesAny(mn, FRUIT_WORDS) and not matchesAny(mn, NON_FRUIT_WORDS) then
                    local cf = cfOf(m)
                    if cf then
                        local rel = cf.Position - root.Position
                        if rel.Y >= 1.5 and rel.Y <= 16 and rel.Magnitude <= 12 then
                            return true
                        end
                    end
                end
            end
        end
        return false
    end)
    local v = (ok and res) or false
    CARRY_CACHE[ch] = {v=v, t=now}
    return v
end

local function selfCarrying()
    local c = LP.Character
    if not c then return false end
    return isCarrying(c)
end

-- ================= ZONE MAP & TREE DETECTION (STRICT) =================
local TREE_EXCLUDE = {"sign","portal","shop","egg","pet","mount","npc","spawn",
    "barrier","fence","base","floor","ground","platform","pad","teleport","door",
    "gate","display","stand","board","text","ui","button","house","building",
    "wall","path","road","grass","plot","zone","banner","label","decal","lamp","post"}

local TREE_INCLUDE = {"tree","palm","mango","apple","banana","orange","grape",
    "berry","wood","oak","pine","cherry","peach","pear","lemon","coconut",
    "strawberry","chili","meat","candy","snow","mecha","trunk","leaves","leaf"}

local function looksLikeTreeObject(obj, fromTreesFolder)
    if not obj or not obj.Parent then return false end
    if not (obj:IsA("Model") or obj:IsA("Folder") or obj:IsA("BasePart")) then return false end
    if obj:FindFirstChildOfClass("Humanoid") then return false end
    local ln = obj.Name:lower()
    for _, w in ipairs(TREE_EXCLUDE) do
        if ln:find(w,1,true) then return false end
    end
    -- Attribute chopped/destroyed
    local badAttr = false
    pcall(function()
        if obj:GetAttribute("Chopped") == true or obj:GetAttribute("Destroyed") == true
           or obj:GetAttribute("Health") == 0 then
            badAttr = true
        end
    end)
    if badAttr then return false end

    local hasPart = false
    if obj:IsA("BasePart") then hasPart = true end
    if not hasPart then
        for _, d in ipairs(obj:GetDescendants()) do
            if d:IsA("BasePart") then hasPart = true break end
        end
    end
    if not hasPart then return false end

    if fromTreesFolder then return true end

    -- Nama obj atau descendant mengandung kata pohon
    if matchesAny(ln, TREE_INCLUDE) then return true end
    for _, d in ipairs(obj:GetDescendants()) do
        if d:IsA("BasePart") or d:IsA("Model") then
            if matchesAny(d.Name, TREE_INCLUDE) then return true end
        end
    end
    -- Fallback ukuran: model tinggi/besar
    local cf, sz
    local ok, cfBB, szBB = pcall(function() return obj:GetBoundingBox() end)
    if ok and cfBB and szBB then cf, sz = cfBB, szBB else cf = cfOf(obj) end
    if sz and sz.Y >= 5 and (sz.X * sz.Y * sz.Z) >= 25 then
        return true
    end
    return false
end

local function collectZoneMap()
    local map = {}
    local seenZones = {}
    local function register(obj, num)
        if num and num >= 1 and num <= 25 then
            if not map[num] then map[num] = {} end
            if not seenZones[obj] then
                seenZones[obj] = true
                table.insert(map[num], obj)
            end
        end
    end
    local function scan(obj, depth)
        if not obj or depth > 7 then return end
        local name = obj.Name
        local lower = name:lower()
        local num = tonumber(name:match("(%d+)"))
        if num and (lower:find("zone") or lower:find("tree") or lower:find("forest") or lower:find("orchard")) then
            register(obj, num)
        end
        for _, ch in ipairs(obj:GetChildren()) do
            if ch:IsA("Folder") or ch:IsA("Model") or ch:IsA("BasePart") then
                scan(ch, depth+1)
            end
        end
    end
    scan(WS, 0)
    local lobby = WS:FindFirstChild("Lobby")
    if lobby then scan(lobby, 0) end
    return map
end

local function getTreesFromZoneContainer(container)
    local out = {}
    local seen = {}
    local function addTree(m, fromTrees)
        if not seen[m] and looksLikeTreeObject(m, fromTrees) then
            seen[m] = true
            out[#out+1] = m
        end
    end
    -- Cari folder bernama Trees di descendant container
    local treesFolder = nil
    for _, d in ipairs(container:GetDescendants()) do
        if d:IsA("Folder") or d:IsA("Model") then
            if d.Name:lower() == "trees" then treesFolder = d break end
        end
    end
    if treesFolder then
        for _, ch in ipairs(treesFolder:GetChildren()) do
            addTree(ch, true)
        end
    else
        for _, ch in ipairs(container:GetChildren()) do
            if ch:IsA("Model") or ch:IsA("Folder") or ch:IsA("BasePart") then
                addTree(ch, false)
            end
        end
        -- kalau container punya subfolder Zones/Trees
        for _, d in ipairs(container:GetDescendants()) do
            if d:IsA("Model") and looksLikeTreeObject(d, false) then
                -- batasi kedalaman: parent chain sampai container <=2
                local depth = 0
                local p = d.Parent
                while p and p ~= container and depth < 3 do
                    depth = depth + 1
                    p = p.Parent
                end
                if depth <= 2 then addTree(d, false) end
            end
        end
    end
    return out
end

local function scoreTree(tree, myPos)
    if not looksLikeTreeObject(tree, false) then return -math.huge end
    local cf, sz
    local ok, cfBB, szBB = pcall(function() return tree:GetBoundingBox() end)
    if ok and cfBB and szBB then cf, sz = cfBB, szBB else cf = cfOf(tree) end
    if not cf then return -math.huge end

    local score = 0
    local ln = tree.Name:lower()
    for i, w in ipairs(MUTATION_WORDS) do
        if ln:find(w,1,true) then
            score = score + (400 - i * 10)
            break
        end
    end
    pcall(function()
        local attrs = {"Size","Scale","Growth","Level","Tier","Rarity","Age","Stage","Health","HP","Wood","Mutation","Value","Multiplier"}
        for _, an in ipairs(attrs) do
            local v = tree:GetAttribute(an)
            if type(v) == "number" then
                score = score + v * 15
            elseif type(v) == "string" then
                if matchesAny(v, MUTATION_WORDS) then score = score + 120 end
            end
        end
        for _, d in ipairs(tree:GetDescendants()) do
            local dn = d.Name:lower()
            for i, w in ipairs(MUTATION_WORDS) do
                if dn:find(w,1,true) then
                    score = score + (80 - i)
                    break
                end
            end
        end
        if sz then
            local vol = sz.X * sz.Y * sz.Z
            score = score + math.min(vol * 0.01, 200)
            score = score + sz.Y * 2.5
        end
    end)
    -- Penalti jarak kecil agar pohon zona jauh tetap dipertimbangkan
    score = score - (cf.Position - myPos).Magnitude * 0.02
    return score
end

local function scanBestTree(zStart, zEnd, strict)
    local _,_,r = parts()
    if not r then return nil, -math.huge, 0 end
    local myPos = r.Position
    local best, bestScore = nil, -math.huge
    local totalChecked = 0
    local zoneMap = collectZoneMap()
    local seenTrees = {}

    local function checkZoneRange(zFrom, zTo)
        for z = zFrom, zTo do
            local containers = zoneMap[z]
            if containers then
                for _, cont in ipairs(containers) do
                    for _, tree in ipairs(getTreesFromZoneContainer(cont)) do
                        if not seenTrees[tree] then
                            seenTrees[tree] = true
                            totalChecked = totalChecked + 1
                            local sc = scoreTree(tree, myPos)
                            if sc > bestScore then
                                best = tree
                                bestScore = sc
                            end
                        end
                    end
                end
            end
        end
    end

    checkZoneRange(zStart, zEnd)
    if not best and not strict and OPT.allowFallback then
        checkZoneRange(1, 25)
    end
    return best, bestScore, totalChecked
end

-- ================= TRAVEL KE ZONA RANGE (JIKA DI LUAR ZONA) =================
local function findZoneCenterForRange(zStart, zEnd)
    local _,_,r = parts()
    local myPos = r and r.Position or RETURN_POS
    local zoneMap = collectZoneMap()
    local bestPos, bestDist = nil, math.huge
    for z = zStart, zEnd do
        local containers = zoneMap[z]
        if containers then
            for _, cont in ipairs(containers) do
                local cf = cfOf(cont)
                if cf then
                    local d = (cf.Position - myPos).Magnitude
                    if d < bestDist then bestDist = d; bestPos = cf.Position end
                end
            end
        end
    end
    -- Cari juga sign/banner "Zone X" di Workspace
    if not bestPos then
        for _, d in ipairs(WS:GetDescendants()) do
            if d:IsA("BasePart") or d:IsA("Model") then
                local ln = d.Name:lower()
                local num = tonumber(d.Name:match("(%d+)"))
                if num and num >= zStart and num <= zEnd and ln:find("zone") then
                    local cf = cfOf(d)
                    if cf then
                        local dist = (cf.Position - myPos).Magnitude
                        if dist < bestDist then bestDist = dist; bestPos = cf.Position end
                    end
                end
            end
        end
    end
    return bestPos
end

local function ensureInsideZoneRange(zStart, zEnd)
    local zoneMap = collectZoneMap()
    local _,_,r = parts()
    if not r then return false end
    local myPos = r.Position
    -- cek apakah sudah di dalam zona range (dekat container/center)
    for z = zStart, zEnd do
        local containers = zoneMap[z]
        if containers then
            for _, cont in ipairs(containers) do
                local cf = cfOf(cont)
                if cf and (cf.Position - myPos).Magnitude <= 140 then
                    return true
                end
            end
        end
    end
    -- kalau belum, jalan ke center zona terdekat dalam range
    local target = findZoneCenterForRange(zStart, zEnd)
    if target then
        farmState = string.format("TRAVEL_ZONE_%d-%d", zStart, zEnd)
        smartWalkTo(target, 60, false)
        return true
    end
    return false
end

-- ================= FRUITS / DROPPED STRICT =================
local function gfRoot()
    return WS:FindFirstChild("GroundFruits")
        or WS:FindFirstChild("Fruits")
        or WS:FindFirstChild("DroppedFruits")
        or WS:FindFirstChild("Drops")
        or WS:FindFirstChild("FruitDrops")
end

local function isFruitFolderObj(obj, gf)
    if not obj or not obj.Parent then return false end
    if gf and (obj:IsDescendantOf(gf)) then return true end
    local p = obj.Parent
    if p and p.Name:lower():find("fruit",1,true) then return true end
    return false
end

local function isValidDroppedFruit(obj, tree, centerPos, radius, snap)
    if not obj or not obj.Parent then return false end
    if snap and snap[obj] then return false end
    if obj == LP.Character then return false end
    if obj:IsDescendantOf(LP.Character) then return false end
    if not (obj:IsA("Model") or obj:IsA("BasePart") or obj:IsA("Tool")) then return false end
    if obj:FindFirstChildOfClass("Humanoid") then return false end
    local ln = obj.Name:lower()
    if matchesAny(ln, {"leaf","leaves","trunk","branch","wood","log","ground","baseplate","grass","spawn","wall","fence","sign","tree"}) then
        -- kecuali nama mengandung kata buah (mis. "AppleTree" tidak, tapi "Apple" ya)
        if not matchesAny(ln, FRUIT_WORDS) then return false end
    end
    if tree and obj:IsDescendantOf(tree) then
        if not matchesAny(ln, FRUIT_WORDS) then return false end
    end
    local cf = cfOf(obj)
    if not cf then return false end
    if centerPos and (cf.Position - centerPos).Magnitude > radius then return false end

    local gf = gfRoot()
    local isFolderFruit = isFruitFolderObj(obj, gf)
    local isFruitName = matchesAny(ln, FRUIT_WORDS)
    local hasFruitAttr = false
    pcall(function()
        for _, an in ipairs({"Fruit","Rarity","Mutation","Value","Type","Crop"}) do
            if obj:GetAttribute(an) ~= nil then hasFruitAttr = true break end
        end
    end)
    local hasPrompt = false
    pcall(function()
        if obj:IsA("ProximityPrompt") or obj:IsA("ClickDetector") then hasPrompt = true end
        for _, d in ipairs(obj:GetDescendants()) do
            if d:IsA("ProximityPrompt") or d:IsA("ClickDetector") then hasPrompt = true break end
        end
    end)
    local isTool = obj:IsA("Tool")

    if isFolderFruit then return true end
    if isFruitName then return true end
    if hasFruitAttr then return true end
    if isTool then return true end
    if hasPrompt then
        local okBB, _, sz = pcall(function() return obj:GetBoundingBox() end)
        if obj:IsA("BasePart") then sz = obj.Size end
        if sz then
            local vol = sz.X * sz.Y * sz.Z
            if vol <= 200 then return true end
        else
            return true
        end
    end
    -- JANGAN fallback ke BasePart kecil acak! (penyebab 22 false fruit)
    return false
end

local function scanDroppedFruits(tree, snap, centerPos, radius)
    local out = {}
    local seen = {}
    local processedAncestors = {}
    local function checkObj(obj)
        if not obj or seen[obj] then return end
        seen[obj] = true
        -- skip jika ancestor sudah jadi kandidat
        local p = obj.Parent
        while p and p ~= WS do
            if processedAncestors[p] then return end
            p = p.Parent
        end
        if isValidDroppedFruit(obj, tree, centerPos, radius, snap) then
            processedAncestors[obj] = true
            local cf = cfOf(obj)
            if cf then
                out[#out+1] = {model=obj, pos=cf.Position, dist=(cf.Position-centerPos).Magnitude, prio=prioScore(obj.Name)}
            end
        end
    end

    local gf = gfRoot()
    if gf then
        for _, ch in ipairs(gf:GetChildren()) do checkObj(ch) end
    end
    for _, ch in ipairs(WS:GetChildren()) do
        if ch:IsA("Model") or ch:IsA("BasePart") or ch:IsA("Tool") then
            local cf = cfOf(ch)
            if cf and (cf.Position - centerPos).Magnitude <= radius + 15 then
                checkObj(ch)
                if ch:IsA("Model") then
                    for _, sub in ipairs(ch:GetDescendants()) do
                        if sub:IsA("Model") or sub:IsA("BasePart") or sub:IsA("Tool") then
                            checkObj(sub)
                        end
                    end
                end
            end
        end
    end
    if tree and tree.Parent then
        for _, sub in ipairs(tree:GetDescendants()) do
            if sub:IsA("Model") or sub:IsA("BasePart") then checkObj(sub) end
        end
    end
    table.sort(out, function(a,b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.dist < b.dist
    end)
    return out
end

-- ================= PROMPTS / CLICKDETECTOR =================
local fastPrompt = (type(fireproximityprompt)=="function")
local function firePrompt(p)
    pcall(function()
        if fastPrompt then
            fireproximityprompt(p)
        else
            p:InputHoldBegin()
            task.wait(math.max(p.HoldDuration,0.15))
            p:InputHoldEnd()
        end
    end)
end

local function promptIsBlocked(p)
    local texts = {p.Name, p.ActionText, p.ObjectText, p.Parent and p.Parent.Name or ""}
    for _,t in ipairs(texts) do
        if textHasAny(t, PROMPT_BLOCK_GLOBAL) then return true end
    end
    return false
end

local function promptIsDeposit(p)
    if promptIsBlocked(p) then return false end
    local texts = {p.Name, p.ActionText, p.ObjectText, p.Parent and p.Parent.Name or ""}
    for _,t in ipairs(texts) do
        if textHasAny(t, PROMPT_DEPOSIT_WORDS) then return true end
    end
    return false
end

local function promptsNearFiltered(center, rootObj, radius, mode)
    if not rootObj or not center then return false end
    local fired = false
    pcall(function()
        for _,d in ipairs(rootObj:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Enabled and not promptIsBlocked(d) then
                local allow = false
                if mode == "deposit" then allow = promptIsDeposit(d)
                elseif mode == "fruit" then allow = true
                elseif mode == "tree" then allow = true end
                if allow then
                    local pp = nil
                    local par = d.Parent
                    if par and par:IsA("BasePart") then pp = par.Position
                    elseif par and par:IsA("Attachment") then pp = par.WorldPosition
                    elseif par and par:IsA("Model") then
                        local cf = cfOf(par); pp = cf and cf.Position
                    end
                    if pp and (pp-center).Magnitude <= radius then
                        firePrompt(d); fired = true
                    end
                end
            end
        end
    end)
    return fired
end

local function fireDepositNearby(pos, radius)
    if not pos then return false end
    local fired = false
    pcall(function()
        local lobby = WS:FindFirstChild("Lobby")
        if lobby and promptsNearFiltered(pos, lobby, radius, "deposit") then fired = true end
        for _,ch in ipairs(WS:GetChildren()) do
            if ch:IsA("Model") then
                local ln = ch.Name:lower()
                if not ln:find("pet") and not ln:find("shop") and not ln:find("mount") then
                    local cf = cfOf(ch)
                    if cf and (cf.Position-pos).Magnitude <= radius + 20 then
                        if promptsNearFiltered(pos, ch, radius, "deposit") then fired = true end
                    end
                end
            end
        end
    end)
    return fired
end

-- ================= TOOL AXE =================
local function isFruitTool(t)
    if not t or not t:IsA("Tool") then return false end
    local tn = t.Name:lower()
    if matchesAny(tn, AXE_WORDS) then return false end
    return matchesAny(tn, FRUIT_WORDS)
end

local function toolMatchesAxe(tool)
    if not tool or not tool:IsA("Tool") then return false end
    if isFruitTool(tool) then return false end
    local tn = tool.Name:lower()
    if OPT.axeToolName and OPT.axeToolName ~= "" then
        return tn == OPT.axeToolName:lower()
    end
    return matchesAny(tn, AXE_WORDS)
end

local function findAxe()
    local c = LP.Character
    if not c then return nil end
    local bp = LP:FindFirstChildOfClass("Backpack")
    local sources = {}
    if bp then table.insert(sources, bp) end
    table.insert(sources, c)
    for _,src in ipairs(sources) do
        for _,t in ipairs(src:GetChildren()) do
            if toolMatchesAxe(t) then return t end
        end
    end
    for _,src in ipairs(sources) do
        for _,t in ipairs(src:GetChildren()) do
            if t:IsA("Tool") and not isFruitTool(t) then
                local tn = t.Name:lower()
                if not matchesAny(tn, NON_FRUIT_WORDS) then return t end
            end
        end
    end
    return nil
end

local cachedAxe = nil
local function equipAxe()
    local c = LP.Character
    if not c then return nil end
    if cachedAxe and cachedAxe.Parent == c and cachedAxe:IsA("Tool") then return cachedAxe end
    for _,it in ipairs(c:GetChildren()) do
        if it:IsA("Tool") and toolMatchesAxe(it) then cachedAxe = it; return it end
    end
    local target = findAxe()
    if not target then return nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    if h then pcall(function() h:EquipTool(target) end) end
    task.wait(0.05)
    if target.Parent ~= c then
        pcall(function() target.Parent = c end)
        task.wait(0.03)
    end
    if target.Parent == c then cachedAxe = target; return target end
    return nil
end

local function ensureAutoSwingUI()
    pcall(function()
        local pg = LP:FindFirstChild("PlayerGui")
        if not pg then return end
        for _, d in ipairs(pg:GetDescendants()) do
            if d:IsA("TextButton") or d:IsA("ImageButton") then
                local txt = ""
                pcall(function()
                    txt = tostring(d.Text or "") .. " " .. tostring(d.ContentText or "")
                    for _, tl in ipairs(d:GetDescendants()) do
                        if tl:IsA("TextLabel") then
                            txt = txt .. " " .. tostring(tl.Text or "")
                        end
                    end
                    txt = txt:lower()
                end)
                if txt:find("auto swing",1,true) or (txt:find("swing",1,true) and txt:find("auto",1,true)) then
                    if txt:find("stop",1,true) or txt:find("running",1,true) or txt:find("active",1,true) then
                        return
                    end
                    pcall(function() d:Activate() end)
                    local abs, sz = d.AbsolutePosition, d.AbsoluteSize
                    if abs and sz and VU and VU.ClickButton1 then
                        VU:ClickButton1(abs + sz/2, WS.CurrentCamera.CFrame)
                    end
                    return
                end
            end
        end
    end)
end

local function swingAxe()
    local t = equipAxe()
    if not t then
        ensureAutoSwingUI()
        return false
    end
    pcall(function() t:Activate() end)
    pcall(function()
        if VU and VU.ClickButton1 then
            VU:ClickButton1(Vector2.new(0.5,0.5), WS.CurrentCamera.CFrame)
        end
    end)
    ensureAutoSwingUI()
    return true
end

-- ================= STAND POINT POHON =================
local function getTreeAnchorAndStand(tree, playerPos)
    local cf, sz
    local ok, cfBB, szBB = pcall(function() return tree:GetBoundingBox() end)
    if ok and cfBB and szBB then cf, sz = cfBB, szBB else cf = cfOf(tree) end
    if not cf then return nil, nil end

    local trunk = nil
    local bestTrunkScore = -math.huge
    for _, d in ipairs(tree:GetDescendants()) do
        if d:IsA("BasePart") then
            local dn = d.Name:lower()
            local sc = 0
            if dn:find("trunk") or dn:find("log") or dn:find("wood") or dn:find("stem")
               or dn:find("base") or dn:find("hitbox") or dn:find("chop") then
                sc = sc + 100
            end
            if d:FindFirstChildOfClass("ProximityPrompt") then sc = sc + 50 end
            local pVol = d.Size.X * d.Size.Y * d.Size.Z
            sc = sc - pVol * 0.01
            sc = sc - (d.Position.Y - cf.Position.Y) * 2
            if sc > bestTrunkScore then bestTrunkScore = sc; trunk = d end
        end
    end
    local anchorPart = trunk or tree.PrimaryPart
    local anchorPos = (anchorPart and anchorPart:IsA("BasePart")) and anchorPart.Position or cf.Position

    local flatAnchor = Vector3.new(anchorPos.X, playerPos.Y, anchorPos.Z)
    local dir = Vector3.new(playerPos.X - anchorPos.X, 0, playerPos.Z - anchorPos.Z)
    if dir.Magnitude < 1.5 then
        local ang = math.random() * math.pi * 2
        dir = Vector3.new(math.cos(ang), 0, math.sin(ang))
    else
        dir = dir.Unit
    end

    local horizRadius = 4
    if sz then
        horizRadius = math.max(3.5, math.min(math.max(sz.X, sz.Z) * 0.35, 7.5))
    end
    if trunk then
        horizRadius = math.max(3.5, math.min(math.max(trunk.Size.X, trunk.Size.Z) + 2.5, 6.5))
    end
    local standPos = flatAnchor + dir * (horizRadius + 2.5)

    local hasFloor, hit = raycastFloor(Vector3.new(standPos.X, anchorPos.Y, standPos.Z), {LP.Character, tree})
    if hasFloor and hit and hit.Position then
        standPos = Vector3.new(standPos.X, hit.Position.Y + 3, standPos.Z)
    else
        standPos = Vector3.new(standPos.X, playerPos.Y, standPos.Z)
    end
    return anchorPos, standPos
end

-- ================= SNAPSHOT & WAIT DROP =================
local function snapshotNear(pos, radius)
    local snap = setmetatable({}, {__mode="k"})
    local function addAll(o)
        snap[o] = true
        if o:IsA("Model") or o:IsA("Folder") then
            for _, d in ipairs(o:GetDescendants()) do
                if d:IsA("Model") or d:IsA("BasePart") or d:IsA("Tool") then
                    snap[d] = true
                end
            end
        end
    end
    local gf = gfRoot()
    if gf then
        for _, ch in ipairs(gf:GetChildren()) do addAll(ch) end
    end
    for _, ch in ipairs(WS:GetChildren()) do
        if ch:IsA("Model") or ch:IsA("BasePart") or ch:IsA("Tool") then
            local cf = cfOf(ch)
            if cf and (cf.Position - pos).Magnitude <= radius + 25 then
                addAll(ch)
            end
        end
    end
    return snap
end

-- ================= INTERACT PICKUP =================
local function interactWithObject(obj, pos)
    if not obj or not obj.Parent then return false end
    local _,_,r = parts()
    if not r then return false end
    smartWalkTo(pos, 12, false)
    local roots = {obj}
    if obj.Parent then table.insert(roots, obj.Parent) end
    for _, root in ipairs(roots) do
        local _,_,r2 = parts()
        if r2 then promptsNearFiltered(r2.Position, root, 12, "fruit") end
    end
    pcall(function()
        for _, d in ipairs(obj:GetDescendants()) do
            if d:IsA("ClickDetector") then
                if type(fireclickdetector)=="function" then pcall(fireclickdetector, d, 2) end
            elseif d:IsA("ProximityPrompt") and d.Enabled then
                firePrompt(d)
            end
        end
        if obj:IsA("ClickDetector") and type(fireclickdetector)=="function" then
            pcall(fireclickdetector, obj, 2)
        end
        if obj:IsA("ProximityPrompt") and obj.Enabled then firePrompt(obj) end
    end)
    pcall(function()
        local cam = WS.CurrentCamera
        if cam then
            local vp, onScreen = cam:WorldToViewportPoint(pos)
            if onScreen and VU and VU.ClickButton1 then
                VU:ClickButton1(Vector2.new(vp.X, vp.Y), cam.CFrame)
            end
            if VU and VU.ClickButton1 then
                VU:ClickButton1(Vector2.new(cam.ViewportSize.X/2, cam.ViewportSize.Y/2), cam.CFrame)
            end
        end
    end)
    task.wait(0.25)
    if not selfCarrying() then
        -- jalan sentuh objek
        local _,_,r3 = parts()
        if r3 then
            local _,h3 = parts()
            if h3 then h3:MoveTo(pos) end
            task.wait(0.4)
        end
    end
    return selfCarrying()
end

-- ================= CHOP =================
local function chopTree(tree)
    local _, h, r = parts()
    if not h or not r then return false end
    local anchorPos, standPos = getTreeAnchorAndStand(tree, r.Position)
    if not standPos then return false end

    local reached = smartWalkTo(standPos, 22, false)
    if not reached then
        local treeCf = cfOf(tree)
        if treeCf then
            for _, ang in ipairs({math.rad(60), math.rad(-60), math.rad(120), math.rad(-120), math.rad(180)}) do
                local dir = Vector3.new(r.Position.X - treeCf.Position.X, 0, r.Position.Z - treeCf.Position.Z)
                if dir.Magnitude < 1 then dir = Vector3.new(1,0,0) end
                dir = dir.Unit
                local rot = Vector3.new(dir.X*math.cos(ang) - dir.Z*math.sin(ang), 0,
                                        dir.X*math.sin(ang) + dir.Z*math.cos(ang))
                local altPos = Vector3.new(treeCf.Position.X + rot.X * 7, r.Position.Y, treeCf.Position.Z + rot.Z * 7)
                if smartWalkTo(altPos, 12, false) then break end
            end
        end
    end

    equipAxe()
    ensureAutoSwingUI()

    local maxSwings = 16
    local chopped = false
    for i=1,maxSwings do
        if not alive or not OPT.autoFarm or not tree.Parent then break end
        local _, h2, r2 = parts()
        if not h2 or not r2 then break end
        if anchorPos then
            local flatDist = Vector3.new(r2.Position.X - anchorPos.X, 0, r2.Position.Z - anchorPos.Z).Magnitude
            if flatDist > 13 and standPos then
                smartWalkTo(standPos, 8, false)
            end
        end
        pcall(function()
            local cam = WS.CurrentCamera
            if cam and anchorPos then
                local vp, onScreen = cam:WorldToViewportPoint(anchorPos)
                if onScreen and VU and VU.ClickButton1 then
                    VU:ClickButton1(Vector2.new(vp.X, vp.Y), cam.CFrame)
                end
            end
        end)
        swingAxe()
        task.wait(rand(0.45, 0.85))
        local isGone = (not tree.Parent) or (tree:GetAttribute("Chopped") == true)
            or (tree:GetAttribute("Destroyed") == true) or (tree:GetAttribute("Health") == 0)
        if isGone then chopped = true; break end
        if selfCarrying() then chopped = true; break end
    end
    return chopped
end

-- ================= WAIT & COLLECT DROPPED =================
local function waitAndCollectDropped(tree, snap, treePos, playerPos)
    local deadline = os.clock() + 9.0
    local found = {}
    while alive and OPT.autoFarm and os.clock() < deadline do
        if selfCarrying() then return "SELF_CARRY", {} end
        local _,_,r = parts()
        local center = treePos or (r and r.Position) or playerPos
        found = scanDroppedFruits(tree, snap, center, OPT.collectRadius or 45)
        lastFruitCount = #found
        if #found > 0 then break end
        task.wait(0.25)
    end
    if #found == 0 then
        if selfCarrying() then return "SELF_CARRY", {} end
        return "NO_FRUIT", {}
    end
    for i=1,math.min(5, #found) do
        if not alive or not OPT.autoFarm or selfCarrying() then break end
        local f = found[i]
        if f.model and f.model.Parent then
            farmState = "COLLECT:"..f.model.Name
            interactWithObject(f.model, f.pos)
            if selfCarrying() then break end
            task.wait(0.25)
        end
    end
    if selfCarrying() then return "COLLECTED", found end
    return "FAIL_PICKUP", found
end

-- ================= CARRY DODGE (NO JUMP) =================
local function carryWithDodge(targetPos)
    if not targetPos then return false end
    local _, h, r = parts()
    if not h or not r then return false end
    WALK_ID = WALK_ID + 1
    local myId = WALK_ID
    local startT = os.clock()
    local reached = false
    while alive and WALK_ID == myId and (os.clock() - startT) < 90 do
        task.wait(0.1)
        local _, h2, r2 = parts()
        if not h2 or not r2 then break end
        local cur = r2.Position
        local toTarget = Vector3.new(targetPos.X - cur.X, 0, targetPos.Z - cur.Z)
        local dist = toTarget.Magnitude
        if dist <= 6 then reached = true; break end
        if not selfCarrying() then
            -- buah jatoh di jalan: coba recover sekali
            farmState = "RECOVER_DROP"
            local dropped = scanDroppedFruits(nil, {}, cur, 25)
            if #dropped > 0 and dropped[1].model and dropped[1].model.Parent then
                interactWithObject(dropped[1].model, dropped[1].pos)
            end
            farmState = "CARRY_DODGE"
            if not selfCarrying() then
                -- lanjut saja jalan ke target
            end
        end
        local dir = toTarget.Unit
        local origin = cur + Vector3.new(0, 1.5, 0)
        local movePos = targetPos
        if OPT.carryDodge then
            local threat, threatDist = nil, OPT.dodgeRadius or 15
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl ~= LP and pl.Character then
                    local pr = pl.Character:FindFirstChild("HumanoidRootPart")
                    if pr then
                        local d = (pr.Position - cur).Magnitude
                        if d < threatDist then threat = pr; threatDist = d end
                    end
                end
            end
            if threat then
                local away = cur - threat.Position
                away = Vector3.new(away.X, 0, away.Z)
                if away.Magnitude > 0.1 then
                    movePos = cur + away.Unit * 5 + dir * 4
                end
            end
        end
        -- obstacle check saat bawa
        local clearAhead = raycastClear(origin, dir * 6, {LP.Character})
        if not clearAhead then
            for _, deg in ipairs({40, -40, 80, -80, 120, -120}) do
                local rad = math.rad(deg)
                local cosA, sinA = math.cos(rad), math.sin(rad)
                local cand = Vector3.new(dir.X*cosA - dir.Z*sinA, 0, dir.X*sinA + dir.Z*cosA).Unit
                if raycastClear(origin, cand * 6, {LP.Character}) then
                    movePos = cur + cand * 6
                    break
                end
            end
        end
        h2:MoveTo(movePos)
        -- tidak ada lompat saat bawa buah (avoidJump = true)
    end
    return reached
end

-- ================= DEPOSIT =================
local function depositFruit()
    farmState = "DEPOSIT"
    local target = FINISH_POS or detectFinishStrict() or TRAIN_POS
    if not target then return false end
    smartWalkTo(target, 25, true) -- avoidJump true (masih bawa buah)
    local attempts = 0
    while alive and OPT.autoFarm and selfCarrying() and attempts < 14 do
        attempts = attempts + 1
        local _,_,r = parts()
        if not r then break end
        fireDepositNearby(r.Position, 18)
        pcall(function()
            if VU and VU.ClickButton1 and WS.CurrentCamera then
                VU:ClickButton1(Vector2.new(WS.CurrentCamera.ViewportSize.X/2, WS.CurrentCamera.ViewportSize.Y/2), WS.CurrentCamera.CFrame)
            end
        end)
        if attempts % 4 == 0 then
            local spots = findDepositSpots()
            local best, bestD = nil, 1e9
            for _, sp in ipairs(spots) do
                local d = (sp - r.Position).Magnitude
                if d < bestD then bestD = d; best = sp end
            end
            if best and bestD > 4 then smartWalkTo(best, 10, true) end
        end
        task.wait(0.45)
    end
    return not selfCarrying()
end

-- ================= AUTO FARM LOOP =================
local function loopAutoFarm()
    if runFD then return end
    runFD = true
    if not FINISH_POS then FINISH_POS = detectFinishStrict() end
    if not TRAIN_POS then TRAIN_POS = FINISH_POS end
    autoSwingTapped = false

    local axe = findAxe()
    if not axe then
        print("[YantoHub] ⚠ KAPAK tidak terdeteksi untuk Auto Farm!")
    else
        print("[YantoHub] ✔ Auto Farm KAPAK: "..axe.Name)
    end

    while alive and OPT.autoFarm do
        local zStart = math.clamp(tonumber(OPT.farmStart) or 20, 1, #ZONES)
        local zEnd   = math.clamp(tonumber(OPT.farmEnd)   or 25, 1, #ZONES)
        if zStart > zEnd then zStart, zEnd = zEnd, zStart end
        local strict = OPT.strictZone

        if selfCarrying() then
            farmState = "CARRY_DODGE"
            local target = FINISH_POS or detectFinishStrict() or TRAIN_POS
            if target then carryWithDodge(target) end
            depositFruit()
            if TRAIN_POS then smartWalkTo(TRAIN_POS, 30, false) end
            local dMin = tonumber(OPT.cycleDelayMin) or 4
            local dMax = tonumber(OPT.cycleDelayMax) or 9
            if dMin > dMax then dMin, dMax = dMax, dMin end
            local delay = rand(dMin, dMax)
            farmState = string.format("DELAY %.1fs", delay)
            local tEnd = os.clock() + delay
            while alive and OPT.autoFarm and os.clock() < tEnd do task.wait(0.25) end
        end

        farmState = string.format("SCAN Z%d-%d", zStart, zEnd)
        currentTreeName = "-"
        lastFruitCount = 0

        -- Pastikan sudah di dalam zona range (jika strict)
        if strict then
            ensureInsideZoneRange(zStart, zEnd)
        end

        local tree, score, checked = scanBestTree(zStart, zEnd, strict)
        if not tree then
            farmState = string.format("NO_TREE Z%d-%d", zStart, zEnd)
            if strict then
                -- Jangan keluar range! Coba travel ke center zone range dan tunggu respawn
                local target = findZoneCenterForRange(zStart, zEnd)
                if target then smartWalkTo(target, 30, false) end
                task.wait(rand(2,4))
            else
                task.wait(rand(2,4))
            end
        else
            currentTreeName = tree.Name
            farmState = "CHOP:"..tree.Name
            local treeCf = cfOf(tree)
            local treePos = treeCf and treeCf.Position or nil
            local _,_,r = parts()
            local snap = snapshotNear(r and r.Position or treePos or RETURN_POS, 55)
            local chopped = chopTree(tree)

            farmState = "WAIT_DROP"
            local res, found = waitAndCollectDropped(tree, snap, treePos, r and r.Position or treePos)
            lastFruitCount = #(found or {})

            -- Jika gagal total (NO_FRUIT) dan pohon belum hancur, coba tebang lagi sekali
            if res == "NO_FRUIT" and tree and tree.Parent and not selfCarrying() then
                farmState = "RECHOP"
                chopTree(tree)
                res, found = waitAndCollectDropped(tree, snap, treePos, r and r.Position or treePos)
                lastFruitCount = #(found or {})
            end

            if selfCarrying() then
                farmState = "CARRY_DODGE"
                local target = FINISH_POS or detectFinishStrict() or TRAIN_POS
                if target then carryWithDodge(target) end
                depositFruit()
                -- Balik ke training & jeda
                if TRAIN_POS then
                    farmState = "RETURN_TRAIN"
                    smartWalkTo(TRAIN_POS, 35, false)
                end
                local dMin = tonumber(OPT.cycleDelayMin) or 4
                local dMax = tonumber(OPT.cycleDelayMax) or 9
                if dMin > dMax then dMin, dMax = dMax, dMin end
                local delay = rand(dMin, dMax)
                farmState = string.format("DELAY %.1fs", delay)
                local tEnd = os.clock() + delay
                while alive and OPT.autoFarm and os.clock() < tEnd do task.wait(0.25) end
            else
                -- Gagal ambil buah: jangan langsung ke training, tetap di zona range & coba lagi
                print(string.format("[YantoHub] Tree=%s chopped=%s res=%s fruits=%d (retry di zona)",
                    tostring(tree and tree.Name), tostring(chopped), tostring(res), #(found or {})))
                farmState = "RETRY_SAME_ZONE"
                task.wait(rand(1.5, 2.5))
            end
        end
    end
    farmState = "IDLE"
    runFD = false
end

-- ================= CHOP ONLY =================
local function loopChop()
    if runCF then return end
    runCF = true
    while alive and OPT.chopFarm do
        local zStart = math.clamp(tonumber(OPT.chopStart) or 20,1,#ZONES)
        local zEnd   = math.clamp(tonumber(OPT.chopEnd)   or 25,1,#ZONES)
        if zStart>zEnd then zStart,zEnd = zEnd,zStart end
        local tree = scanBestTree(zStart, zEnd, OPT.strictZone)
        if tree then
            currentTreeName = tree.Name
            local treeCf = cfOf(tree)
            local treePos = treeCf and treeCf.Position or nil
            local _,_,r = parts()
            local snap = snapshotNear(r and r.Position or treePos or RETURN_POS, 50)
            chopTree(tree)
            waitAndCollectDropped(tree, snap, treePos, r and r.Position or treePos)
            task.wait(rand(0.4,0.8))
        else
            farmState = "CHOP_NO_TREE"
            task.wait(rand(2,4))
        end
    end
    runCF = false
end

-- ================= COLLECT ONLY =================
local function loopCollect()
    if runCC then return end
    runCC = true
    while alive and OPT.autoCollect do
        if OPT.autoFarm then
            task.wait(0.5)
        elseif selfCarrying() then
            local target = FINISH_POS or detectFinishStrict() or TRAIN_POS
            if target then carryWithDodge(target) end
            depositFruit()
            task.wait(0.4)
        else
            local _,_,r = parts()
            if not r then
                task.wait(1)
            else
                local list = scanDroppedFruits(nil, {}, r.Position, OPT.collectRadius or 45)
                if #list>0 then
                    local f = list[1]
                    interactWithObject(f.model, f.pos)
                    task.wait(rand(0.35,0.6))
                    if selfCarrying() then
                        local target = FINISH_POS or detectFinishStrict() or TRAIN_POS
                        if target then carryWithDodge(target) end
                        depositFruit()
                    end
                else
                    task.wait(rand(0.4,0.8))
                end
            end
        end
    end
    runCC = false
end

-- ================= REMOTES / FEED / TRAIN / HOP =================
local REMOTE_CACHE = {}
local function findRemote(name)
    local cached = REMOTE_CACHE[name]
    if cached and cached.Parent then return cached end
    local ln = name:lower()
    for _,d in ipairs(RS:GetDescendants()) do
        if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) and d.Name:lower()==ln then
            REMOTE_CACHE[name] = d; return d
        end
    end
    for _,d in ipairs(RS:GetDescendants()) do
        if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) and d.Name:lower():find("^"..ln) then
            REMOTE_CACHE[name] = d; return d
        end
    end
    return nil
end
local function fireRemote(r,...)
    if not r then return end
    if r:IsA("RemoteEvent") then pcall(r.FireServer,r,...)
    else pcall(r.InvokeServer,r,...) end
end

local function loopFeed()
    if runAF then return end
    runAF = true
    local rFeed = findRemote("feed")
    local rPet  = findRemote("equipbest")
    while alive and OPT.autoFeed do
        fireRemote(rFeed); fireRemote(rPet)
        task.wait(rand(1.5,2.5))
    end
    runAF = false
end

local function loopTrain()
    if runTR then return end
    runTR = true
    local rTrain = findRemote("train") or findRemote("upgrade") or findRemote("strength")
    while alive and OPT.autoTrain do
        fireRemote(rTrain)
        task.wait(rand(2,3))
    end
    runTR = false
end

local function serverList()
    local out,cursor = {},""
    for _=1,2 do
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100&cursor=%s",
            game.PlaceId,cursor)
        local ok,res = pcall(function() return Http:JSONDecode(game:HttpGet(url)) end)
        if not ok or not res or not res.data then break end
        for _,s in ipairs(res.data) do
            if s.playing and s.maxPlayers and s.id~=game.JobId then
                out[#out+1] = {id=s.id, playing=s.playing}
            end
        end
        cursor = res.nextPageCursor or ""
        if cursor=="" then break end
        task.wait(rand(1,2))
    end
    return out
end

local function queueScript()
    pcall(function()
        if type(queue_on_teleport)=="function" and fileExists(SCRIPT_FILE) then
            queue_on_teleport(string.format("loadstring(readfile('%s'))()",SCRIPT_FILE))
        end
    end)
end

local function hopBusy()
    if isHopping then return end
    isHopping = true
    saveConfig(); queueScript()
    local done = false
    for _=1,3 do
        local list = serverList()
        local cands = {}
        for _,s in ipairs(list) do
            if s.playing>=OPT.hopMin and s.playing<=OPT.hopMax then cands[#cands+1]=s end
        end
        if #cands>0 then
            local pick = cands[math.random(1,#cands)]
            local ok2 = pcall(function()
                Teleport:TeleportToPlaceInstance(game.PlaceId,pick.id,LP)
            end)
            if ok2 then
                done = true
                task.delay(10,function() if isHopping then isHopping=false end end)
                break
            end
        end
        task.wait(rand(5,10))
    end
    if not done then isHopping = false end
end

local function rejoinNow()
    saveConfig(); queueScript()
    pcall(function() if type(rejoin)=="function" then rejoin() end end)
    pcall(function() Teleport:Teleport(game.PlaceId,LP) end)
end

pcall(function()
    track(LP.Kicked:Connect(function()
        if not OPT.autoRejoin then return end
        rejoinNow()
    end))
end)

local function loopHop()
    if runHW then return end
    runHW = true
    while alive and OPT.autoHop do
        task.wait(20)
        if alive and OPT.autoHop and not isHopping then
            if #Players:GetPlayers() <= OPT.hopBelow then hopBusy() end
        end
    end
    runHW = false
end

-- ================= FPS / AFK =================
local function fpsOn()
    pcall(function()
        savedFx.b = Lighting.Brightness
        savedFx.gs = Lighting.GlobalShadows
        savedFx.fe = Lighting.FogEnd
        savedFx.fx = {}
        for _,e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then
                savedFx.fx[e] = e.Enabled; e.Enabled = false
            end
        end
    end)
    if type(setfpscap)=="function" then setfpscap(30) end
    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 100000
        Lighting.Brightness = 2
    end)
end

local function fpsOff()
    if type(setfpscap)=="function" then setfpscap(0) end
    pcall(function()
        if savedFx.b then Lighting.Brightness = savedFx.b end
        if savedFx.gs~=nil then Lighting.GlobalShadows = savedFx.gs end
        if savedFx.fe then Lighting.FogEnd = savedFx.fe end
        if savedFx.fx then
            for e,v in pairs(savedFx.fx) do
                if e.Parent then e.Enabled = v end
            end
        end
    end)
    savedFx = {}
end

local idleConn = nil
local function afkOn()
    if idleConn then return end
    idleConn = track(LP.Idled:Connect(function()
        pcall(function()
            VU:CaptureController()
            VU:ClickButton2(Vector2.new(0,0),WS.CurrentCamera.CFrame)
        end)
    end))
end
local function afkOff()
    if idleConn then
        pcall(function() idleConn:Disconnect() end)
        idleConn = nil
    end
end

-- ================= UI =================
local parent
do
    local ok,h = pcall(function() return gethui and gethui() end)
    if ok and h then parent = h
    else parent = LP:WaitForChild("PlayerGui") end
end
pcall(function()
    for _,n in ipairs({"YantoHub9","YantoHub8","YantoHubGalaxy","YantoHub10","YantoHub101","YantoHub102","YantoHub103"}) do
        local o = parent:FindFirstChild(n)
        if o then o:Destroy() end
    end
end)

local C = {
    bg=Color3.fromRGB(4,8,14),     panel=Color3.fromRGB(10,20,30),
    line=Color3.fromRGB(16,185,129),neon=Color3.fromRGB(57,255,136),
    text=Color3.fromRGB(225,250,238),sub=Color3.fromRGB(130,165,155),
    off=Color3.fromRGB(34,52,44),   bad=Color3.fromRGB(255,82,96),
    tab=Color3.fromRGB(8,16,24),
}
local function mk(cls,props,par)
    local i = Instance.new(cls)
    for k,v in pairs(props or {}) do i[k]=v end
    if par then i.Parent = par end
    return i
end
local function crn(i,r) return mk("UICorner",{CornerRadius=UDim.new(0,r)},i) end
local function stk(i,col,th,tr)
    return mk("UIStroke",{Color=col,Thickness=th or 1,Transparency=tr or 0},i)
end

local gui = mk("ScreenGui",{Name="YantoHub103",ResetOnSpawn=false,
    IgnoreGuiInset=true,DisplayOrder=999})
gui.Parent = parent

local main = mk("Frame",{AnchorPoint=Vector2.new(0.5,0.5),
    Position=UDim2.fromScale(0.5,0.5),Size=UDim2.fromOffset(320,460),
    BackgroundColor3=C.bg,BackgroundTransparency=0.08,
    BorderSizePixel=0,ClipsDescendants=true},gui)
crn(main,16); stk(main,C.line,1.2,0.3)

local header = mk("Frame",{Size=UDim2.new(1,0,0,40),BackgroundTransparency=1},main)
mk("TextLabel",{BackgroundTransparency=1,Position=UDim2.new(0,14,0,0),
    Size=UDim2.new(1,-70,1,0),Font=Enum.Font.GothamBold,TextSize=15,
    Text="✦ YantoHub v10.3",TextColor3=C.neon,
    TextXAlignment=Enum.TextXAlignment.Left},header)

local minBtn = mk("TextButton",{AnchorPoint=Vector2.new(1,0.5),
    Position=UDim2.new(1,-10,0.5,0),Size=UDim2.fromOffset(30,26),
    BackgroundColor3=C.panel,Text="—",Font=Enum.Font.GothamBold,
    TextSize=14,TextColor3=C.text,AutoButtonColor=false},header)
crn(minBtn,7); stk(minBtn,C.line,1,0.5)

local mini = mk("TextButton",{Position=UDim2.new(0,12,0.5,-22),
    Size=UDim2.fromOffset(44,44),BackgroundColor3=C.bg,
    Text="Y",Font=Enum.Font.GothamBold,TextSize=20,
    TextColor3=C.neon,AutoButtonColor=false,Visible=false},gui)
crn(mini,22); stk(mini,C.neon,1.5,0.2)

minBtn.Activated:Connect(function() main.Visible=false; mini.Visible=true end)
mini.Activated:Connect(function() main.Visible=true;  mini.Visible=false end)

do
    local drag,ds,sp = false,nil,nil
    header.InputBegan:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then
            drag=true; ds=i.Position; sp=main.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType==Enum.UserInputType.MouseMovement
                     or i.UserInputType==Enum.UserInputType.Touch) then
            local d = i.Position-ds
            main.Position = UDim2.new(sp.X.Scale,sp.X.Offset+d.X,
                                       sp.Y.Scale,sp.Y.Offset+d.Y)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then drag=false end
    end)
end

local statusLbl = mk("TextLabel",{Position=UDim2.new(0,8,0,44),
    Size=UDim2.new(1,-16,0,46),BackgroundColor3=C.bg,
    BackgroundTransparency=0.35,Font=Enum.Font.Code,TextSize=9,
    TextColor3=C.sub,TextWrapped=true,Text="",
    TextXAlignment=Enum.TextXAlignment.Left,
    TextYAlignment=Enum.TextYAlignment.Top},main)
crn(statusLbl,8); stk(statusLbl,C.line,1,0.7)
mk("UIPadding",{PaddingTop=UDim.new(0,3),PaddingBottom=UDim.new(0,3),
    PaddingLeft=UDim.new(0,6),PaddingRight=UDim.new(0,6)},statusLbl)

local tabBar = mk("Frame",{Position=UDim2.new(0,8,0,96),
    Size=UDim2.new(1,-16,0,30),BackgroundTransparency=1},main)
mk("UIListLayout",{FillDirection=Enum.FillDirection.Horizontal,
    Padding=UDim.new(0,6)},tabBar)

local pages, tabBtns = {}, {}
local function addTab(name)
    local btn = mk("TextButton",{Size=UDim2.new(0,96,1,0),
        BackgroundColor3=C.tab,Text=name,Font=Enum.Font.GothamBold,
        TextSize=12,TextColor3=C.sub,AutoButtonColor=false},tabBar)
    crn(btn,8); stk(btn,C.line,1,0.6)
    local page = mk("ScrollingFrame",{Position=UDim2.new(0,8,0,132),
        Size=UDim2.new(1,-16,1,-140),BackgroundTransparency=1,
        BorderSizePixel=0,ScrollBarThickness=3,
        ScrollBarImageColor3=C.line,CanvasSize=UDim2.new(),
        AutomaticCanvasSize=Enum.AutomaticSize.Y,Visible=false},main)
    mk("UIListLayout",{Padding=UDim.new(0,6),
        SortOrder=Enum.SortOrder.LayoutOrder},page)
    mk("UIPadding",{PaddingBottom=UDim.new(0,6),
        PaddingRight=UDim.new(0,4)},page)
    pages[name] = page; tabBtns[name] = btn
    btn.Activated:Connect(function()
        for n,p in pairs(pages) do p.Visible = (n==name) end
        for n,b in pairs(tabBtns) do
            b.TextColor3 = (n==name) and C.neon or C.sub
            b.BackgroundColor3 = (n==name) and C.panel or C.tab
        end
    end)
    return page
end

local pageFarm = addTab("Farm")
local pageSet  = addTab("Settings")
local pageMisc = addTab("Misc")
tabBtns["Farm"].TextColor3 = C.neon
tabBtns["Farm"].BackgroundColor3 = C.panel
pageFarm.Visible = true

local toggles = {}
local function addToggle(page,label,key)
    local row = mk("TextButton",{Size=UDim2.new(1,0,0,36),
        BackgroundColor3=C.panel,BackgroundTransparency=0.3,
        Text="",AutoButtonColor=false},page)
    crn(row,9); stk(row,C.line,1,0.65)
    mk("TextLabel",{BackgroundTransparency=1,
        Position=UDim2.new(0,10,0,0),Size=UDim2.new(1,-70,1,0),
        Text=label,Font=Enum.Font.GothamMedium,TextSize=12,
        TextColor3=C.text,TextXAlignment=Enum.TextXAlignment.Left},row)
    local st = mk("TextLabel",{BackgroundTransparency=1,
        AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-52,0.5,0),
        Size=UDim2.fromOffset(30,20),Font=Enum.Font.GothamBold,
        TextSize=10,Text="OFF",TextColor3=C.sub},row)
    local sw = mk("Frame",{AnchorPoint=Vector2.new(1,0.5),
        Position=UDim2.new(1,-8,0.5,0),Size=UDim2.fromOffset(40,20),
        BackgroundColor3=C.off},row)
    crn(sw,10)
    local kn = mk("Frame",{Position=UDim2.new(0,3,0.5,-7),
        Size=UDim2.fromOffset(14,14),
        BackgroundColor3=Color3.fromRGB(235,255,242)},sw)
    crn(kn,7)
    local function apply(v)
        v = v and true or false
        TS:Create(sw,TweenInfo.new(0.15),
            {BackgroundColor3=v and C.line or C.off}):Play()
        TS:Create(kn,TweenInfo.new(0.15),
            {Position=v and UDim2.new(1,-17,0.5,-7) or UDim2.new(0,3,0.5,-7)}):Play()
        st.Text = v and "ON" or "OFF"
        st.TextColor3 = v and C.neon or C.sub
    end
    apply(OPT[key]); toggles[key] = apply

    local function spawnLoop(retryFn, runFn)
        task.spawn(function()
            for _=1,30 do
                if not retryFn() then break end
                task.wait(0.1)
            end
            runFn()
        end)
    end

    row.Activated:Connect(function()
        OPT[key] = not OPT[key]
        apply(OPT[key]); saveConfig()
        if key=="autoFarm" and OPT[key] then
            spawnLoop(function() return runFD end, loopAutoFarm)
        elseif key=="chopFarm" and OPT[key] then
            spawnLoop(function() return runCF end, loopChop)
        elseif key=="autoCollect" and OPT[key] then
            spawnLoop(function() return runCC end, loopCollect)
        elseif key=="autoFeed" and OPT[key] then
            spawnLoop(function() return runAF end, loopFeed)
        elseif key=="autoTrain" and OPT[key] then
            spawnLoop(function() return runTR end, loopTrain)
        elseif key=="autoHop" and OPT[key] then
            spawnLoop(function() return runHW end, loopHop)
        elseif key=="fps" then
            if OPT[key] then fpsOn() else fpsOff() end
        elseif key=="antiAfk" then
            if OPT[key] then afkOn() else afkOff() end
        end
    end)
end

local function addSlider(page,label,key,min,max)
    local row = mk("Frame",{Size=UDim2.new(1,0,0,48),
        BackgroundColor3=C.panel,BackgroundTransparency=0.3},page)
    crn(row,9); stk(row,C.line,1,0.65)
    mk("TextLabel",{BackgroundTransparency=1,
        Position=UDim2.new(0,10,0,3),Size=UDim2.new(0.65,0,0,18),
        Text=label,Font=Enum.Font.GothamMedium,TextSize=12,
        TextColor3=C.text,TextXAlignment=Enum.TextXAlignment.Left},row)
    local vl = mk("TextLabel",{BackgroundTransparency=1,
        AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-10,0,3),
        Size=UDim2.new(0.3,0,0,18),Font=Enum.Font.GothamBold,
        TextSize=12,TextColor3=C.neon,
        TextXAlignment=Enum.TextXAlignment.Right,
        Text=tostring(OPT[key])},row)
    local trk = mk("TextButton",{Position=UDim2.new(0,12,0,30),
        Size=UDim2.new(1,-24,0,7),BackgroundColor3=C.off,
        Text="",AutoButtonColor=false},row)
    crn(trk,4)
    local fill = mk("Frame",{Size=UDim2.fromScale(0,1),
        BackgroundColor3=C.line,BorderSizePixel=0},trk)
    crn(fill,4)
    local knob = mk("Frame",{AnchorPoint=Vector2.new(0.5,0.5),
        Position=UDim2.fromScale(0,0.5),Size=UDim2.fromOffset(16,16),
        BackgroundColor3=Color3.fromRGB(235,255,242)},trk)
    crn(knob,8); stk(knob,C.neon,1.5,0)
    local function apply(v)
        local a = math.clamp((v-min)/(max-min),0,1)
        fill.Size = UDim2.fromScale(a,1)
        knob.Position = UDim2.fromScale(a,0.5)
        vl.Text = tostring(v)
    end
    apply(OPT[key])
    local dragging = false
    local function fromX(x)
        local a = math.clamp((x-trk.AbsolutePosition.X)/trk.AbsoluteSize.X,0,1)
        local v = math.floor(min+(max-min)*a+0.5)
        if v~=OPT[key] then OPT[key] = v; apply(v); saveConfig() end
    end
    trk.InputBegan:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1
           or i.UserInputType==Enum.UserInputType.Touch then
            dragging = true; page.ScrollingEnabled = false
            fromX(i.Position.X)
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType==Enum.UserInputType.MouseMovement
                         or i.UserInputType==Enum.UserInputType.Touch) then
            fromX(i.Position.X)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if dragging and (i.UserInputType==Enum.UserInputType.MouseButton1
                         or i.UserInputType==Enum.UserInputType.Touch) then
            dragging = false; page.ScrollingEnabled = true
        end
    end)
end

local function addButton(page,label,fn,col)
    local b = mk("TextButton",{Size=UDim2.new(1,0,0,34),
        BackgroundColor3=col or C.line,BackgroundTransparency=0.5,
        Text=label,Font=Enum.Font.GothamBold,TextSize=12,
        TextColor3=C.text,AutoButtonColor=false},page)
    crn(b,9); stk(b,C.neon,1,0.4)
    b.Activated:Connect(function() task.spawn(function() pcall(fn) end) end)
end

-- FARM TAB
addToggle(pageFarm,"🌾 Auto Farm (STRICT ZONE)","autoFarm")
addSlider(pageFarm,"Farm Dari Zona","farmStart",1,25)
addSlider(pageFarm,"Farm Sampai Zona","farmEnd",1,25)
addToggle(pageFarm,"🔒 Strict Zona (WAJIB range, no Mango)","strictZone")
addSlider(pageFarm,"Cycle Delay Min (s)","cycleDelayMin",1,30)
addSlider(pageFarm,"Cycle Delay Max (s)","cycleDelayMax",1,60)
addToggle(pageFarm,"🥷 Carry Dodge (hindari player, NO jump)","carryDodge")
addSlider(pageFarm,"Dodge Radius","dodgeRadius",5,30)
addSlider(pageFarm,"Collect Radius","collectRadius",10,60)
addToggle(pageFarm,"🪓 Chop Only (khusus motong)","chopFarm")
addSlider(pageFarm,"Chop Dari Zona","chopStart",1,25)
addSlider(pageFarm,"Chop Sampai Zona","chopEnd",1,25)
addToggle(pageFarm,"🧺 Auto Collect (pause saat Farm)","autoCollect")

-- SETTINGS TAB
addToggle(pageSet,"🥚 Auto Feed Telur","autoFeed")
addToggle(pageSet,"🏋️ Auto Training","autoTrain")
addToggle(pageSet,"🌐 Auto Hop (server sepi)","autoHop")
addToggle(pageSet,"🔁 Auto Rejoin saat kick","autoRejoin")
addToggle(pageSet,"😴 Anti-AFK","antiAfk")
addToggle(pageSet,"⚡ FPS Boost","fps")
addSlider(pageSet,"Hop Kalau Player <=","hopBelow",2,8)
addSlider(pageSet,"Hop Target Min","hopMin",2,20)
addSlider(pageSet,"Hop Target Max","hopMax",5,30)

-- MISC TAB
addButton(pageMisc,"🏁 Set Finish/Deposit Spot (Egg/Feed/Base)",function()
    local _,_,r = parts()
    if r then FINISH_POS = r.Position; saveConfig() end
end)
addButton(pageMisc,"🏋️ Set Train Spot (garis training)",function()
    local _,_,r = parts()
    if r then TRAIN_POS = r.Position; saveConfig() end
end)
addButton(pageMisc,"🔍 Deep Debug Scan",function()
    print("================ YANTOHUB v10.3 DEBUG ================")
    local _,_,r = parts()
    print("Player Pos:", r and tostring(r.Position) or "no character")
    print("SelfCarrying:", tostring(selfCarrying()))
    print("Axe detect:", findAxe() and findAxe().Name or "NIL")
    print("FINISH_POS:", FINISH_POS and tostring(FINISH_POS) or "nil")
    print("TRAIN_POS:", TRAIN_POS and tostring(TRAIN_POS) or "nil")
    local zStart = math.clamp(tonumber(OPT.farmStart) or 20,1,25)
    local zEnd   = math.clamp(tonumber(OPT.farmEnd) or 25,1,25)
    print("Farm Range:", zStart, "-", zEnd, "strict=", tostring(OPT.strictZone))
    local zm = collectZoneMap()
    print("--- Zone Map ---")
    for z=1,25 do
        if zm[z] then
            local cnt = 0
            for _, cont in ipairs(zm[z]) do
                cnt = cnt + #getTreesFromZoneContainer(cont)
            end
            if cnt > 0 then
                print(string.format("  Zone %d: containers=%d trees=%d", z, #zm[z], cnt))
            end
        end
    end
    local best, sc, checked = scanBestTree(zStart, zEnd, true)
    print("Best tree in range:", best and best.Name or "NIL", "score=", tostring(sc), "checked=", tostring(checked))
    if best then
        local anchor, stand = getTreeAnchorAndStand(best, r and r.Position or RETURN_POS)
        print("  Tree:", best:GetFullName())
        print("  Anchor:", anchor and tostring(anchor) or "nil")
        print("  Stand:", stand and tostring(stand) or "nil")
    end
    local center = r and r.Position or RETURN_POS
    local dropped = scanDroppedFruits(nil, {}, center, OPT.collectRadius or 45)
    print("Nearby valid dropped fruit candidates:", #dropped)
    for i=1,math.min(5,#dropped) do
        print("  cand:", dropped[i].model:GetFullName(), "dist=", math.floor(dropped[i].dist))
    end
    local pg = LP:FindFirstChild("PlayerGui")
    if pg then
        for _, d in ipairs(pg:GetDescendants()) do
            if (d:IsA("TextButton") or d:IsA("ImageButton")) and d.Visible then
                local txt = ""
                pcall(function()
                    txt = tostring(d.Name).." "..tostring(d.Text or "").." "..tostring(d.ContentText or "")
                    for _, tl in ipairs(d:GetDescendants()) do
                        if tl:IsA("TextLabel") then txt = txt .. " " .. tostring(tl.Text or "") end
                    end
                    txt = txt:lower()
                end)
                if txt:find("swing",1,true) or txt:find("auto",1,true) then
                    print("  AutoSwing button:", d:GetFullName(), "txt:", txt)
                end
            end
        end
    end
    print("=====================================================")
end)
addButton(pageMisc,"🎁 Redeem Kode Sekarang",function()
    local r = findRemote("code") or findRemote("redeem")
    if r then
        for _,code in ipairs({"CHRISTMAS","METEOR","SANTA"}) do
            fireRemote(r,code)
            task.wait(rand(0.8,1.5))
        end
    end
end)
addButton(pageMisc,"🔁 Rejoin Sekarang",function() rejoinNow() end)
addButton(pageMisc,"⏸️ Matikan Semua Farm",function()
    local keys = {"autoFarm","chopFarm","autoCollect","autoFeed","autoTrain"}
    for _,k in ipairs(keys) do OPT[k] = false end
    saveConfig()
    for _,k in ipairs(keys) do
        if toggles[k] then toggles[k](false) end
    end
end)
addButton(pageMisc,"✕ Hapus UI",function()
    alive = false
    for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(fpsOff); pcall(afkOff); saveConfig()
    pcall(function() gui:Destroy() end)
end,C.bad)

-- ================= STATUS =================
local function refreshStatus()
    pcall(function()
        local axe = findAxe()
        local axeStr = axe and axe.Name or "❌"
        local sc = selfCarrying() and "YA" or "TIDAK"
        local zS = tonumber(OPT.farmStart) or 20
        local zE = tonumber(OPT.farmEnd) or 25
        statusLbl.Text = string.format(
            "Z:%d-%d | Strict:%s | State:%s\nTree:%s | Carry:%s | Fruit:%d\nAxe:%s | Fin:%s | Train:%s",
            zS, zE, OPT.strictZone and "ON" or "OFF",
            farmState, currentTreeName, sc, lastFruitCount, axeStr,
            FINISH_POS and "SET" or "BELUM",
            TRAIN_POS and "SET" or "BELUM")
    end)
end

task.spawn(function()
    while alive do
        task.wait(1)
        refreshStatus()
    end
end)

-- ================= STARTUP =================
task.spawn(function()
    task.wait(3)
    if OPT.antiAfk then afkOn() end
    if OPT.fps then fpsOn() end
    if OPT.autoFarm then task.spawn(loopAutoFarm) end
    if OPT.chopFarm then task.spawn(loopChop) end
    if OPT.autoCollect then task.spawn(loopCollect) end
    if OPT.autoFeed then task.spawn(loopFeed) end
    if OPT.autoTrain then task.spawn(loopTrain) end
    if OPT.autoHop then task.spawn(loopHop) end
end)

task.spawn(function()
    while alive do
        task.wait(60)
        if alive and os.time()-lastSave>=55 then saveConfig() end
    end
end)

track(LP.CharacterAdded:Connect(function()
    task.wait(2)
    cachedAxe = nil
    autoSwingTapped = false
    if alive then
        saveConfig()
        if OPT.antiAfk then afkOn() end
    end
end))

env.__YantoHubCleanup = function()
    alive = false
    pcall(fpsOff); pcall(afkOff); saveConfig()
    for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    conns = {}
    pcall(function() gui:Destroy() end)
end

print("[YantoHub v10.3] OK | STRICT ZONE + ANTI-STUCK + REAL DROP")
