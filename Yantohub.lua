--[[ YANTO HUB v10.0 AUTO FARM EDITION
     HAPUS GUARD. AUTO FARM:
       1. Scan semua pohon di zona range (farmStart..farmEnd)
       2. Score by mutation keyword + Size/Scale attribute + bounding box volume - jarak
       3. Pilih pohon terbaik → KAPAK + ProximityPrompt + swing 3-6x
       4. Ambil buah jatoh di radius collectRadius (walk normal)
       5. Bawa ke finish dengan DODGE (hindari player, TANPA lompat)
       6. Deposit (filter: deposit/finish, blacklist: pet/egg/shop/sell pet)
       7. Kembali ke TRAIN_POS
       8. Delay rand(delayMin, delayMax) detik → ulang
     Fitur lain: Chop-only, Collect, Feed, Train, Hop, Rejoin, AFK, FPS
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
    -- Auto Farm
    farmStart=1, farmEnd=25,
    cycleDelayMin=2, cycleDelayMax=6,
    carryDodge=true, dodgeRadius=15,
    collectRadius=18,
    -- Chop-only
    chopStart=1, chopEnd=3,
    -- Hop
    hopBelow=3, hopMin=6, hopMax=15,
    -- Tool custom name
    axeToolName="",
}
local FINISH_POS, HOME_POS, TRAIN_POS = nil, nil, nil
local RETURN_POS = Vector3.new(70,3,2)
local runFD,runCF,runCC,runAF,runTR,runHW = false,false,false,false,false,false
local isHopping = false
local savedFx = {}
local lastSave = 0
local farmState = "IDLE"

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

-- ================= FINISH DETECTION =================
local PROMPT_BLACKLIST = {
    "pet","egg","feed","shop","index","gift","mount","wheel","trade",
    "hatch","equip","upgrade","buy","spin","store","view","inventory",
    "backpack","sell pet","pets","food","bait","seed"
}
local PROMPT_DEPOSIT_WORDS = {
    "deposit","finish","drop","deliver","sell fruit","sell crop",
    "place","submit","turn in","cash","harvest","collect"
}

local function detectFinishStrict()
    local lobby = WS:FindFirstChild("Lobby")
    local containers = {WS, lobby}
    for _,cont in ipairs(containers) do
        if cont then
            for _,ch in ipairs(cont:GetChildren()) do
                local ln = ch.Name:lower()
                if (ln:find("finish") or ln:find("deposit") or ln:find("dropoff")
                    or ln:find("delivery") or ln:find("sellfruit") or ln:find("sell_fruit"))
                   and not ln:find("pet") and not ln:find("egg") then
                    local cf = cfOf(ch)
                    if cf then return cf.Position end
                end
            end
        end
    end
    if lobby then
        for _,ch in ipairs(lobby:GetChildren()) do
            local ln = ch.Name:lower()
            if (ln:find("home") or ln:find("base") or ln:find("plot")
                or ln:find("spawn") or ln:find("barn"))
               and not ln:find("pet") and not ln:find("egg")
               and not ln:find("feed") and not ln:find("shop") then
                local cf = cfOf(ch)
                if cf then return cf.Position end
            end
        end
    end
    for _,n in ipairs({"Finish","Deposit","Dropoff","Delivery","Home","Base","Spawn"}) do
        local o = WS:FindFirstChild(n)
        if o and not o.Name:lower():find("pet") then
            local cf = cfOf(o)
            if cf then return cf.Position end
        end
    end
    return RETURN_POS
end

HOME_POS = detectFinishStrict()

-- ================= MOVEMENT =================
local WALK_ID = 0

local function walkTo(pos, timeout)
    timeout = timeout or 15
    local _,h,r = parts()
    if not h or not pos then return false end
    if (r.Position-pos).Magnitude <= 4.5 then return true end
    WALK_ID = WALK_ID + 1
    local myId = WALK_ID
    h:MoveTo(pos)
    local reached = false
    local cn = h.MoveToFinished:Connect(function(d)
        if d and WALK_ID == myId then reached = true end
    end)
    local el,lc,lp,st = 0,0,r.Position,0
    while alive and el<timeout and not reached and WALK_ID == myId do
        task.wait(0.15)
        el = el+0.15
        local _,h2,r2 = parts()
        if not h2 or not r2 then break end
        if (r2.Position-pos).Magnitude <= 5 then reached = true; break end
        h2:MoveTo(pos)
        if el-lc >= 0.8 then
            if (r2.Position-lp).Magnitude < 1.2 then
                st = st+1
                if st>=3 then
                    pcall(function() h2:ChangeState(Enum.HumanoidStateType.Jumping) end)
                    st = 0
                end
            else st = 0 end
            lc = el; lp = r2.Position
        end
    end
    if cn then cn:Disconnect() end
    return reached
end

-- ================= CARRY WITH DODGE =================
local function carryWithDodge(targetPos)
    if not targetPos then return false end
    local _, h, r = parts()
    if not h or not r then return false end
    WALK_ID = WALK_ID + 1
    local myId = WALK_ID
    local el = 0
    local lastPos = r.Position
    local stuck = 0
    local reached = false
    h:MoveTo(targetPos)
    while alive and WALK_ID == myId and el < 30 do
        task.wait(0.1)
        el = el + 0.1
        local _, h2, r2 = parts()
        if not h2 or not r2 then break end
        if (r2.Position - targetPos).Magnitude <= 6 then
            reached = true; break
        end
        if OPT.carryDodge then
            local threat, threatDist = nil, OPT.dodgeRadius or 15
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl ~= LP and pl.Character then
                    local pr = pl.Character:FindFirstChild("HumanoidRootPart")
                    if pr then
                        local d = (pr.Position - r2.Position).Magnitude
                        if d < threatDist then
                            threat = pr; threatDist = d
                        end
                    end
                end
            end
            if threat then
                local away = r2.Position - threat.Position
                away = Vector3.new(away.X, 0, away.Z)
                local toTarget = targetPos - r2.Position
                toTarget = Vector3.new(toTarget.X, 0, toTarget.Z)
                if away.Magnitude > 0.1 and toTarget.Magnitude > 0.1 then
                    local blend = r2.Position + away.Unit * 5 + toTarget.Unit * 4
                    h2:MoveTo(blend)
                else
                    h2:MoveTo(targetPos)
                end
            else
                h2:MoveTo(targetPos)
            end
        else
            h2:MoveTo(targetPos)
        end
        -- Stuck detection: sidestep, TANPA lompat (biar buah gak jatoh)
        if (r2.Position - lastPos).Magnitude < 0.5 then
            stuck = stuck + 1
            if stuck >= 8 then
                local side = Vector3.new(rand(-6,6), 0, rand(-6,6))
                h2:MoveTo(r2.Position + side)
                task.wait(0.35)
                stuck = 0
            end
        else
            stuck = 0
        end
        lastPos = r2.Position
    end
    return reached
end

-- ================= FRUITS =================
local FRUIT_WORDS = {"apple","mango","pineapple","coconut","banana","orange",
    "grape","strawberry","chili","meat","candy","snow","chocolate","fruit",
    "carry","hold","divine","astral","void","frozen","golden","rainbow",
    "meteor","crystal","pumpkin","watermelon","peach","pear","lemon","cherry",
    "kiwi","plum","berry","melon","papaya","durian","rambutan",
    "pisang","apel","mangga","jeruk","anggur","semangka","nanas","stroberi",
    "blackberry","blueberry","raspberry","acorn","brass"}
local AXE_WORDS = {"axe","hatchet","chopper","kapak","pickaxe","tomahawk"}

local function matchesAny(str, words)
    local s = str:lower()
    for _,w in ipairs(words) do
        if s:find(w,1,true) then return true end
    end
    return false
end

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

local function gfRoot() return WS:FindFirstChild("GroundFruits") end

local function fruitsNear(ref,radius)
    local gf = gfRoot()
    if not gf or not ref then return {} end
    local out = {}
    for _,ch in ipairs(gf:GetChildren()) do
        if ch:IsA("Model") or ch:IsA("BasePart") then
            local cf = cfOf(ch)
            if cf and (cf.Position-ref).Magnitude <= radius then
                out[#out+1] = {
                    model=ch, pos=cf.Position,
                    dist=(cf.Position-ref).Magnitude,
                    prio=prioScore(ch.Name),
                }
            end
        end
    end
    table.sort(out,function(a,b)
        if a.prio~=b.prio then return a.prio<b.prio end
        return a.dist<b.dist
    end)
    return out
end

local function snapFruits()
    local s = setmetatable({}, {__mode="k"})
    local gf = gfRoot()
    if gf then
        for _,ch in ipairs(gf:GetChildren()) do s[ch]=true end
    end
    return s
end

local function newFruits(snap,ref,radius)
    local gf = gfRoot()
    if not gf or not ref then return {} end
    local out = {}
    for _,ch in ipairs(gf:GetChildren()) do
        if not snap[ch] then
            local cf = cfOf(ch)
            if cf and (cf.Position-ref).Magnitude <= radius then
                out[#out+1] = {
                    model=ch, pos=cf.Position,
                    dist=(cf.Position-ref).Magnitude,
                    prio=prioScore(ch.Name),
                }
            end
        end
    end
    table.sort(out,function(a,b)
        if a.prio~=b.prio then return a.prio<b.prio end
        return a.dist<b.dist
    end)
    return out
end

-- ================= CARRY DETECTION (self only) =================
local LIMB_WORDS = {"head","torso","humanoidrootpart","leftarm","rightarm",
    "leftleg","rightleg","upperarm","lowerarm","upperleg","lowerleg","hand","foot"}
local MOUNT_WORDS = {"horse","mount","pet","dog","cat","bike","car","truck","camel","dragon"}
local function isLimb(d)
    local ln = d.Name:lower():gsub("%s",""):gsub("_","")
    for _,w in ipairs(LIMB_WORDS) do
        if ln==w or ln:find(w,1,true)==1 then return true end
    end
    return false
end

local CARRY_CACHE = setmetatable({}, {__mode="k"})
local CARRY_TTL = 0.25

local function isCarrying(ch)
    if not ch or not ch.Parent then return false end
    local e = CARRY_CACHE[ch]
    if e and os.clock()-e.t < CARRY_TTL then return e.v end
    local ok,res = pcall(function()
        local root = ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head")
        for _,d in ipairs(ch:GetDescendants()) do
            if d:IsA("Tool") then
                if d.Parent == ch then
                    local tn = d.Name:lower()
                    if not matchesAny(tn, AXE_WORDS)
                       and not tn:find("xp",1,true) and not tn:find("bait",1,true)
                       and not tn:find("seed",1,true) and not tn:find("feed",1,true) then
                        if matchesAny(tn, FRUIT_WORDS) then return true end
                    end
                end
            elseif d:IsA("Model") or d:IsA("BasePart") then
                if d ~= ch and not isLimb(d) and not d:IsA("Accessory")
                   and not d:IsA("Accoutrement") then
                    local dn = d.Name:lower()
                    if not matchesAny(dn, MOUNT_WORDS) and not matchesAny(dn, AXE_WORDS) then
                        if matchesAny(dn, FRUIT_WORDS) then return true end
                        if root and d:IsA("BasePart") and d.Parent == ch then
                            local rel = d.Position - root.Position
                            local sz = d.Size
                            local vol = sz.X * sz.Y * sz.Z
                            if rel.Y >= 2.5 and rel.Y <= 18
                               and rel.Magnitude <= 18
                               and (vol >= 3 or sz.Y >= 2) then
                                return true
                            end
                        end
                    end
                end
            end
        end
        return false
    end)
    local v = (ok and res) or false
    CARRY_CACHE[ch] = {v=v, t=os.clock()}
    return v
end

local function selfCarrying()
    local c = LP.Character
    if not c then return false end
    return isCarrying(c)
end

-- ================= PROMPTS (FILTERED) =================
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
    local texts = {
        p.Name, p.ActionText, p.ObjectText,
        p.Parent and p.Parent.Name or ""
    }
    for _,t in ipairs(texts) do
        if textHasAny(t, PROMPT_BLACKLIST) then return true end
    end
    return false
end

local function promptIsDeposit(p)
    if promptIsBlocked(p) then return false end
    local texts = {
        p.Name, p.ActionText, p.ObjectText,
        p.Parent and p.Parent.Name or ""
    }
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
                if not ln:find("pet") and not ln:find("egg") and not ln:find("feed") then
                    local cf = cfOf(ch)
                    if cf and (cf.Position-pos).Magnitude <= radius + 15 then
                        if promptsNearFiltered(pos, ch, radius, "deposit") then fired = true end
                    end
                end
            end
        end
    end)
    return fired
end

-- ================= TOOL SELECTION (AXE ONLY) =================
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
                if not tn:find("xp",1,true) and not tn:find("bait",1,true)
                   and not tn:find("seed",1,true) then
                    return t
                end
            end
        end
    end
    return nil
end

local cachedAxe = nil
local function equipAxe()
    local c = LP.Character
    if not c then return nil end
    if cachedAxe and cachedAxe.Parent == c and cachedAxe:IsA("Tool") then
        return cachedAxe
    end
    for _,it in ipairs(c:GetChildren()) do
        if it:IsA("Tool") and toolMatchesAxe(it) then
            cachedAxe = it; return it
        end
    end
    local target = findAxe()
    if not target then return nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    if h then pcall(function() h:EquipTool(target) end) end
    task.wait(0.03)
    if target.Parent ~= c then
        pcall(function() target.Parent = c end)
        task.wait(0.02)
    end
    if target.Parent == c then
        cachedAxe = target; return target
    end
    return nil
end

local function swingAxe()
    local t = equipAxe()
    if not t then return false end
    pcall(function() t:Activate() end)
    pcall(function()
        if VU and VU.ClickButton1 then
            VU:ClickButton1(Vector2.new(0.5,0.5), WS.CurrentCamera.CFrame)
        end
    end)
    return true
end

-- ================= TREE SCORING =================
local function promptIsTreeRelated(p)
    if promptIsBlocked(p) then return false end
    return true
end

local function scoreTree(tree, myPos)
    if not tree or not tree.Parent then return -1 end
    if not tree:IsA("Model") and not tree:IsA("BasePart") then return -1 end
    local cf = cfOf(tree)
    if not cf then return -1 end
    local hasPrompt = false
    for _,d in ipairs(tree:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled and promptIsTreeRelated(d) then
            hasPrompt = true; break
        end
    end
    if not hasPrompt then return -1 end

    local score = 0
    local ln = tree.Name:lower()
    -- Mutation priority (skor tinggi = lebih menarik)
    for i, w in ipairs(PRIORITY) do
        if ln:find(w, 1, true) then
            score = score + (200 - i * 5)
            break
        end
    end
    -- Attribute size/scale/growth
    pcall(function()
        local attrs = {"Size","Scale","Growth","Level","Tier","Rarity","Age","Stage"}
        for _,an in ipairs(attrs) do
            local v = tree:GetAttribute(an)
            if type(v) == "number" then
                score = score + v * 12
            elseif type(v) == "string" then
                local vl = v:lower()
                for i, w in ipairs(PRIORITY) do
                    if vl:find(w,1,true) then
                        score = score + (50 - i * 2); break
                    end
                end
            end
        end
    end)
    -- Bounding box volume
    pcall(function()
        local _, sz = tree:GetBoundingBox()
        if sz then
            local vol = sz.X * sz.Y * sz.Z
            score = score + math.min(vol * 0.005, 60)
        end
    end)
    -- Distance penalty (lebih dekat lebih bagus)
    score = score - (cf.Position - myPos).Magnitude * 0.15
    return score
end

local function scanBestTree(zStart, zEnd)
    local _,_,r = parts()
    if not r then return nil, -1 end
    local myPos = r.Position
    local best, bestScore = nil, 0
    for z = zStart, zEnd do
        local zn = ZONES[z]
        if zn then
            local lobby = WS:FindFirstChild("Lobby")
            if lobby then
                local tz = lobby:FindFirstChild("TreeZones")
                if tz then
                    local zf = tz:FindFirstChild(zn)
                    if zf then
                        local tf = zf:FindFirstChild("Trees")
                        if tf then
                            for _, tree in ipairs(tf:GetChildren()) do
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
    end
    return best, bestScore
end

-- ================= LOOP AUTO FARM =================
local function loopAutoFarm()
    if runFD then return end
    runFD = true
    for _=1,10 do
        FINISH_POS = FINISH_POS or detectFinishStrict()
        if FINISH_POS and FINISH_POS ~= RETURN_POS then break end
        task.wait(0.5)
    end
    if not FINISH_POS then FINISH_POS = detectFinishStrict() end
    if not TRAIN_POS then TRAIN_POS = detectFinishStrict() end

    local axe = findAxe()
    if not axe then
        print("[YantoHub] ⚠ KAPAK tidak terdeteksi untuk Auto Farm!")
    else
        print("[YantoHub] ✔ Auto Farm KAPAK: "..axe.Name)
    end

    while alive and OPT.autoFarm do
        farmState = "SCAN"
        local zStart = math.clamp(tonumber(OPT.farmStart) or 1, 1, #ZONES)
        local zEnd   = math.clamp(tonumber(OPT.farmEnd)   or #ZONES, 1, #ZONES)
        if zStart > zEnd then zStart, zEnd = zEnd, zStart end

        local tree, score = scanBestTree(zStart, zEnd)
        if tree then
            farmState = "CHOP:"..tree.Name
            local cf = cfOf(tree)
            if cf then
                walkTo(cf.Position, 25)
                local _,_,r = parts()
                if r and (r.Position - cf.Position).Magnitude <= 18 then
                    equipAxe()
                    promptsNearFiltered(r.Position, tree, 10, "tree")
                    local swings = math.random(3, 6)
                    for _=1,swings do
                        if not OPT.autoFarm or not tree.Parent then break end
                        swingAxe()
                        task.wait(rand(0.5, 1.0))
                    end
                    task.wait(rand(0.5, 1.0))

                    farmState = "COLLECT"
                    local _,_,r2 = parts()
                    local fruits = fruitsNear(r2 and r2.Position, OPT.collectRadius or 18)
                    for i=1,math.min(3, #fruits) do
                        if not OPT.autoFarm or selfCarrying() then break end
                        local f = fruits[i]
                        if f.model.Parent then
                            walkTo(f.pos, 10)
                            local _,_,r3 = parts()
                            if r3 then
                                promptsNearFiltered(r3.Position, f.model, 8, "fruit")
                            end
                            task.wait(rand(0.5, 0.8))
                        end
                    end

                    if selfCarrying() then
                        farmState = "CARRY_DODGE"
                        local target = FINISH_POS or detectFinishStrict()
                        carryWithDodge(target)
                        farmState = "DEPOSIT"
                        for i=1,6 do
                            if not OPT.autoFarm or not selfCarrying() then break end
                            local _,_,r4 = parts()
                            if not r4 then break end
                            fireDepositNearby(r4.Position, 12)
                            if not selfCarrying() then break end
                            if i == 2 or i == 4 then
                                local cur = parts()
                                if cur then
                                    local _,_,rr = parts()
                                    walkTo(rr.Position + Vector3.new(rand(-2,2),0,rand(-2,2)), 2)
                                end
                            end
                            task.wait(0.4)
                        end
                    end

                    if OPT.autoFarm and TRAIN_POS then
                        farmState = "RETURN_TRAIN"
                        walkTo(TRAIN_POS, 25)
                    end

                    local dMin = tonumber(OPT.cycleDelayMin) or 2
                    local dMax = tonumber(OPT.cycleDelayMax) or 6
                    if dMin > dMax then dMin, dMax = dMax, dMin end
                    farmState = "DELAY"
                    task.wait(rand(dMin, dMax))
                end
            end
        else
            farmState = "NO_TREE"
            task.wait(rand(2, 4))
        end
    end
    farmState = "IDLE"
    runFD = false
end

-- ================= CHOP ONLY =================
local function loopChop()
    if runCF then return end
    runCF = true
    for _=1,10 do
        HOME_POS = detectFinishStrict()
        if HOME_POS and HOME_POS~=RETURN_POS then break end
        task.wait(0.5)
    end
    if not HOME_POS then HOME_POS = RETURN_POS end
    while alive and OPT.chopFarm do
        local zStart = math.clamp(tonumber(OPT.chopStart) or 1,1,#ZONES)
        local zEnd   = math.clamp(tonumber(OPT.chopEnd)   or 3,1,#ZONES)
        if zStart>zEnd then zStart,zEnd = zEnd,zStart end
        local tree, score = scanBestTree(zStart, zEnd)
        if tree then
            local cf = cfOf(tree)
            if cf then
                walkTo(cf.Position,20)
                local _,_,r = parts()
                if r and (r.Position-cf.Position).Magnitude<=15 then
                    equipAxe()
                    promptsNearFiltered(r.Position,tree,8,"tree")
                    for _=1,math.random(3,6) do
                        if not OPT.chopFarm or not tree.Parent then break end
                        swingAxe()
                        task.wait(rand(0.35,0.7))
                    end
                    task.wait(rand(0.35,0.7))
                end
            end
        else
            task.wait(rand(2,4))
        end
    end
    runCF = false
end

-- ================= COLLECT =================
local function loopCollect()
    if runCC then return end
    runCC = true
    while alive and OPT.autoCollect do
        if OPT.autoFarm or selfCarrying() then
            if selfCarrying() and not OPT.autoFarm then
                local target = FINISH_POS or detectFinishStrict()
                carryWithDodge(target)
                for i=1,6 do
                    if not selfCarrying() then break end
                    local _,_,r = parts()
                    if not r then break end
                    fireDepositNearby(r.Position, 12)
                    task.wait(0.4)
                end
            end
            task.wait(0.4)
        else
            local _,_,r = parts()
            if not r then
                task.wait(1)
            else
                local list = fruitsNear(r.Position, OPT.collectRadius or 18)
                if #list>0 then
                    local f = list[1]
                    walkTo(f.pos,8)
                    local _,_,r3 = parts()
                    if r3 then promptsNearFiltered(r3.Position, f.model, 8, "fruit") end
                    task.wait(rand(0.35,0.6))
                    if selfCarrying() then
                        local target = FINISH_POS or detectFinishStrict()
                        carryWithDodge(target)
                        for i=1,6 do
                            if not selfCarrying() then break end
                            local _,_,r4 = parts()
                            if not r4 then break end
                            fireDepositNearby(r4.Position, 12)
                            task.wait(0.4)
                        end
                    end
                else
                    task.wait(rand(0.4,0.8))
                end
            end
        end
    end
    runCC = false
end

-- ================= FEED / TRAIN / HOP =================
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
    local rTrain = findRemote("train") or findRemote("upgrade")
    while alive and OPT.autoTrain do
        fireRemote(rTrain)
        task.wait(rand(2,3))
    end
    runTR = false
end

-- ================= HOP / REJOIN =================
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
    for _,n in ipairs({"YantoHub9","YantoHub8","YantoHubGalaxy","YantoHub10"}) do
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

local gui = mk("ScreenGui",{Name="YantoHub10",ResetOnSpawn=false,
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
    Text="✦ YantoHub v10.0",TextColor3=C.neon,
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
    BackgroundTransparency=0.35,Font=Enum.Font.Code,TextSize=10,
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
addToggle(pageFarm,"🌾 Auto Farm (pilih pohon terbaik)","autoFarm")
addSlider(pageFarm,"Farm Dari Zona","farmStart",1,25)
addSlider(pageFarm,"Farm Sampai Zona","farmEnd",1,25)
addSlider(pageFarm,"Cycle Delay Min (s)","cycleDelayMin",1,30)
addSlider(pageFarm,"Cycle Delay Max (s)","cycleDelayMax",1,60)
addToggle(pageFarm,"🥷 Carry Dodge (hindari player)","carryDodge")
addSlider(pageFarm,"Dodge Radius","dodgeRadius",5,30)
addSlider(pageFarm,"Collect Radius","collectRadius",5,40)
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
addButton(pageMisc,"🏁 Set Finish Spot (garis finish buah)",function()
    local _,_,r = parts()
    if r then FINISH_POS = r.Position; saveConfig() end
end)
addButton(pageMisc,"🏋️ Set Train Spot (lokasi training)",function()
    local _,_,r = parts()
    if r then TRAIN_POS = r.Position; saveConfig() end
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
addButton(pageMisc,"🔍 Cek Tool & Carry",function()
    local axe = findAxe()
    print("[YantoHub] === TOOL & CARRY CHECK ===")
    print("  AXE detect :", axe and axe.Name or "❌ TIDAK ADA")
    print("  selfCarry  :", tostring(selfCarrying()))
    print("  FINISH_POS :", FINISH_POS and ("SET @ "..tostring(FINISH_POS)) or "BELUM")
    print("  TRAIN_POS  :", TRAIN_POS and ("SET @ "..tostring(TRAIN_POS)) or "BELUM")
end)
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
        statusLbl.Text = string.format(
            "State: %s | SelfCarry: %s\nAxe: %s\nFinish:%s | Train:%s",
            farmState, sc, axeStr,
            FINISH_POS and "SET" or "BELUM",
            TRAIN_POS and "SET" or "BELUM")
    end)
end

task.spawn(function()
    while alive do
        task.wait(2)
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

print("[YantoHub v10.0] OK | AUTO FARM + DODGE CARRY | Guard REMOVED")
