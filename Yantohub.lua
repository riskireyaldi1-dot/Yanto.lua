--[[ YANTO HUB v9.8 STRICT PROMPT & CARRY DETECTION EDITION
     FIX:
       - isCarrying TIDAK scan Backpack (biar hotbar apple XP tidak false positive)
       - Prompt BLACKLIST (pet/egg/feed/shop/index/gift/mount/wheel/trade/hatch/equip/buy/spin/store)
       - detectFinishStrict abaikan area Egg/Pet/Feed
       - collectDropped hanya fire prompt di model buah
       - carryToFinish max 6 percobaan (tidak jitter ke Sell Pets)
       - Guard: PENTUNGAN ONLY + CARRIER ONLY + ADAPT SPEED + ANTI-FLY
       - Chop: KAPAK ONLY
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
    lineGuard=false, chopFarm=false, autoCollect=false,
    autoFeed=false, autoTrain=false, antiAfk=true, autoHop=false,
    autoRejoin=true, fps=false,
    guardRadius=30, skipPct=0, chaseMaxDist=180, hitRange=7,
    bonkCooldown=100, guardSpeed=32,
    adaptSpeed=true, maxAdaptSpeed=90, leadPredict=true,
    verticalReachCheck=true, maxVerticalDiff=12,
    hopBelow=3, hopMin=6, hopMax=15,
    chopStart=1, chopEnd=3,
    batToolName="", axeToolName="",
}
local GUARD_POS, FINISH_POS, HOME_POS = nil, nil, nil
local RETURN_POS = Vector3.new(70,3,2)
local runLG,runCF,runCC,runAF,runTR,runHW = false,false,false,false,false,false
local isHopping = false
local nextRest = 0
local restUntil = 0
local savedFx = {}
local lastSave = 0
local origWalkSpeed = nil
local guardStateLabel = "IDLE"

local function saveConfig()
    if not hasFile then return end
    if os.time() - lastSave < 1 then return end
    pcall(function()
        local d = {}
        for k,v in pairs(OPT) do d[k]=v end
        if GUARD_POS  then d.gp={X=GUARD_POS.X, Y=GUARD_POS.Y, Z=GUARD_POS.Z} end
        if FINISH_POS then d.fp={X=FINISH_POS.X,Y=FINISH_POS.Y,Z=FINISH_POS.Z} end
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
        if type(d.gp)=="table" and d.gp.X then GUARD_POS  = Vector3.new(d.gp.X,d.gp.Y,d.gp.Z) end
        if type(d.fp)=="table" and d.fp.X then FINISH_POS = Vector3.new(d.fp.X,d.fp.Y,d.fp.Z) end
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

-- ============ DETECT FINISH STRICT (ANTI SELL PETS) ============
local PROMPT_BLACKLIST = {
    "pet","egg","feed","shop","index","gift","mount","wheel","trade",
    "hatch","equip","upgrade","buy","spin","store","view","inventory",
    "backpack","sell pet","pets","food","bait","seed"
}
local PROMPT_DEPOSIT_WORDS = {
    "deposit","finish","drop","deliver","sell fruit","sell crop",
    "place","submit","turn in","cash","harvest","collect"
}

local function textHasAny(str, words)
    if not str then return false end
    local s = str:lower()
    for _,w in ipairs(words) do
        if s:find(w,1,true) then return true end
    end
    return false
end

local function detectFinishStrict()
    -- Prioritas 1: nama eksplisit finish/deposit (BUKAN egg/pet/sell pets)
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
    -- Prioritas 2: lobby child bernama home/base/plot/spawn (tanpa egg/pet/feed)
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

local function detectGuard()
    local _,_,r = parts()
    if r then return r.Position end
    return HOME_POS or RETURN_POS
end

HOME_POS = detectFinishStrict()

-- ================= MOVEMENT =================
local WALK_ID = 0

local function applyGuardSpeed()
    local _,h = parts()
    if not h then return end
    if origWalkSpeed == nil then origWalkSpeed = h.WalkSpeed end
    local spd = math.clamp(tonumber(OPT.guardSpeed) or 32, 16, 48)
    if h.WalkSpeed ~= spd then h.WalkSpeed = spd end
end

local function restoreWalkSpeed()
    local _,h = parts()
    if h and origWalkSpeed then h.WalkSpeed = origWalkSpeed end
    origWalkSpeed = nil
end

-- ============ ADAPTIVE SPEED ============
local function measureTargetSpeed(tRoot, tHum, state)
    local now = os.clock()
    local pos = tRoot.Position
    if not state.lastPos then
        state.lastPos = pos
        state.lastT = now
        return (tHum and tHum.WalkSpeed) or 16
    end
    local dt = now - state.lastT
    if dt >= 0.15 then
        local delta = (pos - state.lastPos).Magnitude
        local measured = delta / dt
        state.smoothed = (state.smoothed or measured) * 0.6 + measured * 0.4
        state.lastPos = pos
        state.lastT = now
    end
    local declared = (tHum and tHum.WalkSpeed) or 16
    return math.max(state.smoothed or 0, declared, 16)
end

local function applyAdaptiveSpeed(h, targetSpeed)
    if not h then return end
    if origWalkSpeed == nil then origWalkSpeed = h.WalkSpeed end
    local capped = math.clamp(targetSpeed, 16, OPT.maxAdaptSpeed or 90)
    if math.abs(h.WalkSpeed - capped) > 1 then
        h.WalkSpeed = capped
    end
end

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

-- ================= FRUITS =================
local FRUIT_WORDS = {"apple","mango","pineapple","coconut","banana","orange",
    "grape","strawberry","chili","meat","candy","snow","chocolate","fruit",
    "carry","hold","divine","astral","void","frozen","golden","rainbow",
    "meteor","crystal","pumpkin","watermelon","peach","pear","lemon","cherry",
    "kiwi","plum","berry","melon","papaya","durian","rambutan",
    "pisang","apel","mangga","jeruk","anggur","semangka","nanas","stroberi",
    "blackberry","blueberry","raspberry","acorn","brass"}

local BAT_WORDS = {"bat","club","stick","rod","cudgel","paddle","pentungan",
    "tongkat","mace","scepter","hammer","mallet","baseball","slugger","palu"}
local AXE_WORDS = {"axe","hatchet","chopper","kapak","pickaxe","tomahawk"}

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

-- ================= CARRY DETECTION (STRICT: NO BACKPACK SCAN) =================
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

-- PENTING: HANYA scan Character (bukan Backpack).
-- Buah yang dibawa = Model/Part besar di atas kepala/punggung, atau Tool buah ter-equip (bukan item XP/bait).
local function isCarrying(ch)
    if not ch or not ch.Parent then return false end
    local e = CARRY_CACHE[ch]
    if e and os.clock()-e.t < CARRY_TTL then return e.v end

    local ok,res = pcall(function()
        local root = ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head")
        for _,d in ipairs(ch:GetDescendants()) do
            if d:IsA("Tool") then
                -- hanya Tool yang menempel di Character (ter-equip)
                if d.Parent == ch then
                    local tn = d.Name:lower()
                    if not matchesAny(tn, BAT_WORDS) and not matchesAny(tn, AXE_WORDS)
                       and not tn:find("xp",1,true) and not tn:find("bait",1,true)
                       and not tn:find("seed",1,true) and not tn:find("feed",1,true) then
                        if matchesAny(tn, FRUIT_WORDS) then return true end
                    end
                end
            elseif d:IsA("Model") or d:IsA("BasePart") then
                if d ~= ch and not isLimb(d) and not d:IsA("Accessory")
                   and not d:IsA("Accoutrement") then
                    local dn = d.Name:lower()
                    if not matchesAny(dn, MOUNT_WORDS)
                       and not matchesAny(dn, BAT_WORDS)
                       and not matchesAny(dn, AXE_WORDS) then
                        -- 1) nama mengandung kata buah
                        if matchesAny(dn, FRUIT_WORDS) then return true end
                        -- 2) Model/Part besar di atas kepala/punggung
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

-- GUARD: HANYA CARRIER
local function targetsFromGuard()
    local ref = GUARD_POS
    if not ref then
        local _,_,r = parts()
        ref = r and r.Position
    end
    if not ref then return {} end
    local list = {}
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl ~= LP and pl.Character then
            local c = pl.Character
            local root = c:FindFirstChild("HumanoidRootPart")
            local hum = c:FindFirstChildOfClass("Humanoid")
            if root and hum and hum.Health > 0 then
                if isCarrying(c) then
                    local d = (root.Position - ref).Magnitude
                    if d <= OPT.guardRadius then
                        list[#list+1] = {
                            player=pl, char=c, root=root,
                            pos=root.Position, dist=d,
                        }
                    end
                end
            end
        end
    end
    table.sort(list, function(a,b) return a.dist < b.dist end)
    return list
end

-- ================= PROMPTS (FILTERED!) =================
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

-- mode: "deposit" (hanya deposit), "fruit" (ambil buah), "tree" (chop)
local function promptsNearFiltered(center, rootObj, radius, mode)
    if not rootObj or not center then return false end
    local fired = false
    pcall(function()
        for _,d in ipairs(rootObj:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Enabled then
                if promptIsBlocked(d) then
                    -- skip
                else
                    local allow = false
                    if mode == "deposit" then
                        allow = promptIsDeposit(d)
                    elseif mode == "fruit" then
                        allow = true -- hanya dipanggil pada model buah
                    elseif mode == "tree" then
                        allow = true -- hanya dipanggil pada model pohon
                    end
                    if allow then
                        local pp = nil
                        local par = d.Parent
                        if par and par:IsA("BasePart") then pp = par.Position
                        elseif par and par:IsA("Attachment") then pp = par.WorldPosition
                        elseif par and par:IsA("Model") then
                            local cf = cfOf(par); pp = cf and cf.Position
                        end
                        if pp and (pp-center).Magnitude <= radius then
                            firePrompt(d)
                            fired = true
                        end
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

-- ================= TOOL SELECTION =================
local function isFruitTool(t)
    if not t or not t:IsA("Tool") then return false end
    local tn = t.Name:lower()
    if matchesAny(tn, BAT_WORDS) or matchesAny(tn, AXE_WORDS) then return false end
    return matchesAny(tn, FRUIT_WORDS)
end

local function toolMatchesKind(tool, kind)
    if not tool or not tool:IsA("Tool") then return false end
    if isFruitTool(tool) then return false end
    local tn = tool.Name:lower()
    if kind == "bat" then
        if OPT.batToolName and OPT.batToolName ~= "" then
            return tn == OPT.batToolName:lower()
        end
        if matchesAny(tn, AXE_WORDS) then return false end
        return matchesAny(tn, BAT_WORDS)
    elseif kind == "axe" then
        if OPT.axeToolName and OPT.axeToolName ~= "" then
            return tn == OPT.axeToolName:lower()
        end
        if matchesAny(tn, BAT_WORDS) then return false end
        return matchesAny(tn, AXE_WORDS)
    end
    return false
end

local function findToolOfKind(kind)
    local c = LP.Character
    if not c then return nil end
    local bp = LP:FindFirstChildOfClass("Backpack")
    local sources = {}
    if bp then table.insert(sources, bp) end
    table.insert(sources, c)
    for _,src in ipairs(sources) do
        for _,t in ipairs(src:GetChildren()) do
            if toolMatchesKind(t, kind) then return t end
        end
    end
    for _,src in ipairs(sources) do
        for _,t in ipairs(src:GetChildren()) do
            if t:IsA("Tool") and not isFruitTool(t) then
                local tn = t.Name:lower()
                if tn:find("xp",1,true) or tn:find("bait",1,true) then
                    -- skip item XP/bait
                elseif kind == "bat" and not matchesAny(tn, AXE_WORDS) then
                    return t
                elseif kind == "axe" and not matchesAny(tn, BAT_WORDS) then
                    return t
                end
            end
        end
    end
    return nil
end

local cachedEquipped = { bat=nil, axe=nil }

local function equipToolKind(kind)
    local c = LP.Character
    if not c then return nil end
    local cached = cachedEquipped[kind]
    if cached and cached.Parent == c and cached:IsA("Tool") then
        return cached
    end
    for _,it in ipairs(c:GetChildren()) do
        if it:IsA("Tool") and toolMatchesKind(it, kind) then
            cachedEquipped[kind] = it
            return it
        end
    end
    local target = findToolOfKind(kind)
    if not target then return nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    if h then pcall(function() h:EquipTool(target) end) end
    task.wait(0.03)
    if target.Parent ~= c then
        pcall(function() target.Parent = c end)
        task.wait(0.02)
    end
    if target.Parent == c then
        cachedEquipped[kind] = target
        return target
    end
    return nil
end

local function swingKind(kind)
    local t = equipToolKind(kind)
    if not t then return false end
    pcall(function() t:Activate() end)
    pcall(function()
        if VU and VU.ClickButton1 then
            VU:ClickButton1(Vector2.new(0.5,0.5), WS.CurrentCamera.CFrame)
        end
    end)
    return true
end

local function selfCarrying()
    local c = LP.Character
    if not c then return false end
    return isCarrying(c)
end

-- ================= DEPOSIT (STRICT & MAX 6 ATTEMPTS) =================
local function carryToFinish()
    guardStateLabel = "DEPOSIT"
    local target = FINISH_POS or detectFinishStrict()
    if not target then return end
    walkTo(target, 20)

    local attempts = 0
    while alive and selfCarrying() and attempts < 6 do
        attempts = attempts + 1
        local _,_,r = parts()
        if not r then break end
        fireDepositNearby(r.Position, 12)
        if not selfCarrying() then break end
        -- geser tipis sekali saja kalau belum kena prompt
        if attempts == 2 or attempts == 4 then
            walkTo(r.Position + Vector3.new(rand(-2,2),0,rand(-2,2)), 2)
        end
        task.wait(0.35)
    end
    if selfCarrying() then
        print("[YantoHub] ⚠ Masih bawa buah setelah 6x deposit → balik guard.")
    end
    task.wait(rand(0.2,0.4))
end

-- ================= TREES =================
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
    for _,d in ipairs(tree:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled and not promptIsBlocked(d) then
            return true
        end
    end
    return false
end

local function pickTree(zi)
    local tf = zoneTrees(zi)
    if not tf then return nil end
    local ready = {}
    for _,ch in ipairs(tf:GetChildren()) do
        if treeReady(ch) then ready[#ready+1] = ch end
    end
    if #ready==0 then return nil end
    return ready[math.random(1,#ready)]
end

-- ================= REMOTES =================
local REMOTE_CACHE = {}
local function findRemote(name)
    local cached = REMOTE_CACHE[name]
    if cached and cached.Parent then return cached end
    local ln = name:lower()
    for _,d in ipairs(RS:GetDescendants()) do
        if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction"))
           and d.Name:lower()==ln then
            REMOTE_CACHE[name] = d; return d
        end
    end
    for _,d in ipairs(RS:GetDescendants()) do
        if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction"))
           and d.Name:lower():find("^"..ln) then
            REMOTE_CACHE[name] = d; return d
        end
    end
    return nil
end

local function fireRemote(r,...)
    if not r then return end
    if r:IsA("RemoteEvent") then
        pcall(r.FireServer,r,...)
    else
        pcall(r.InvokeServer,r,...)
    end
end

-- ================= REDEEM =================
local CODES = {"CHRISTMAS","METEOR","SANTA"}
local function redeemCodes()
    local r = findRemote("code") or findRemote("redeem")
    if not r then return 0 end
    local n = 0
    for _,code in ipairs(CODES) do
        fireRemote(r,code)
        task.wait(rand(0.8,1.5))
        n = n+1
    end
    return n
end

-- ================= FPS / AFK =================
local function fpsOn()
    pcall(function()
        savedFx.b  = Lighting.Brightness
        savedFx.gs = Lighting.GlobalShadows
        savedFx.fe = Lighting.FogEnd
        savedFx.fx = {}
        for _,e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then
                savedFx.fx[e] = e.Enabled
                e.Enabled = false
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
        if savedFx.b  then Lighting.Brightness = savedFx.b end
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
            if s.playing>=OPT.hopMin and s.playing<=OPT.hopMax then
                cands[#cands+1] = s
            end
        end
        if #cands>0 then
            local pick = cands[math.random(1,#cands)]
            local ok2 = pcall(function()
                Teleport:TeleportToPlaceInstance(game.PlaceId,pick.id,LP)
            end)
            if ok2 then
                done = true
                task.delay(10,function() if isHopping then isHopping = false end end)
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

-- ================= CHASE & BONK =================
local function chaseAndBonkStrict(tgt)
    local snap = snapFruits()
    local startTime = os.clock()
    local timeout = 18
    local hitCount = 0
    local lastPos = tgt.root.Position
    local warnedBat = false
    local targetName = tgt.player.Name

    local speedState = { lastPos=tgt.root.Position, lastT=os.clock(), smoothed=16 }
    local airTime = 0
    local speedHackLogged = false

    guardStateLabel = "CHASE:"..targetName
    if not OPT.adaptSpeed then applyGuardSpeed() end

    while alive and OPT.lineGuard do
        if selfCarrying() then return "SELF_CARRY", {}, lastPos end
        if os.clock() - startTime > timeout then return "TIMEOUT", {}, lastPos end

        local _, h, r = parts()
        if not h or not r then return "STOP", {}, lastPos end

        local c = tgt.player.Character
        if not c or not c.Parent then return "LOST", {}, lastPos end
        local tRoot = c:FindFirstChild("HumanoidRootPart")
        local tHum  = c:FindFirstChildOfClass("Humanoid")
        if not tRoot or not tHum or tHum.Health <= 0 then
            return "DEAD", {}, lastPos
        end

        local tPos = tRoot.Position
        lastPos = tPos

        local distFromGuard = GUARD_POS and (tPos - GUARD_POS).Magnitude or 0
        if distFromGuard > (OPT.chaseMaxDist or 180) then
            return "ESCAPED", {}, tPos
        end

        local stillCarry = isCarrying(c)
        if not stillCarry then
            local dropped = newFruits(snap, tPos, 25)
            if #dropped == 0 then dropped = fruitsNear(tPos, 25) end
            return "DROPPED", dropped, tPos
        end

        local targetSpeed = measureTargetSpeed(tRoot, tHum, speedState)
        if targetSpeed > 40 and not speedHackLogged then
            speedHackLogged = true
            print(string.format(
                "[YantoHub] ⚡ Target cepat: %s | ~%.0f stud/s",
                targetName, targetSpeed))
        end

        if OPT.adaptSpeed then
            applyAdaptiveSpeed(h, targetSpeed * 1.15 + 4)
        end

        local dy = tPos.Y - r.Position.Y
        if OPT.verticalReachCheck and dy > (OPT.maxVerticalDiff or 12) then
            airTime = airTime + 0.15
            local under = Vector3.new(tPos.X, r.Position.Y, tPos.Z)
            h:MoveTo(under)
            if (r.Position - under).Magnitude < 6 then
                pcall(function() h:ChangeState(Enum.HumanoidStateType.Jumping) end)
            end
            if airTime >= 6 then
                print("[YantoHub] ⚠ Target ngambang > 6s → UNREACHABLE, skip.")
                return "UNREACHABLE", {}, tPos
            end
            task.wait(0.15)
        else
            airTime = 0
            local moveTarget = tPos
            if OPT.leadPredict then
                local vel = tRoot.AssemblyLinearVelocity or tRoot.Velocity
                local flatVel = Vector3.new(vel.X, 0, vel.Z)
                local dist = (tPos - r.Position).Magnitude
                local mySpd = math.max(h.WalkSpeed, 1)
                local eta = math.clamp(dist / mySpd, 0, 0.6)
                moveTarget = tPos + flatVel * eta
            end
            h:MoveTo(moveTarget)

            local realFlatDist = Vector3.new(
                tPos.X - r.Position.X, 0, tPos.Z - r.Position.Z).Magnitude

            if realFlatDist <= (OPT.hitRange or 7) then
                if swingKind("bat") then
                    hitCount = hitCount + 1
                else
                    if not warnedBat then
                        warnedBat = true
                        print("[YantoHub] ⚠ PENTUNGAN tidak ditemukan!")
                    end
                end
                task.wait(math.clamp((OPT.bonkCooldown or 100)/1000, 0.05, 0.4))
            else
                task.wait(0.05)
            end
        end
    end
    return "STOP", {}, lastPos
end

local function collectDroppedStrict(snap, refPos)
    guardStateLabel = "COLLECT_DROP"
    local fruits = {}
    for i=1,8 do
        if not alive then break end
        if selfCarrying() then return end
        local _,_,r = parts()
        local ref = (r and r.Position) or refPos
        fruits = newFruits(snap, refPos or ref, 25)
        if #fruits == 0 and ref then fruits = fruitsNear(ref, 20) end
        if #fruits > 0 then break end
        task.wait(0.2)
    end
    for i=1,math.min(2,#fruits) do
        if not alive or selfCarrying() then break end
        local f = fruits[i]
        if f.model and f.model.Parent then
            walkTo(f.pos, 10)
            local _,_,r = parts()
            if r then
                -- HANYA fire prompt pada model buah itu sendiri
                promptsNearFiltered(r.Position, f.model, 8, "fruit")
            end
            task.wait(rand(0.35,0.6))
            if selfCarrying() then break end
        end
    end
end

-- ================= LOOP GUARD =================
local function loopGuard()
    if runLG then return end
    runLG = true
    for _=1,10 do
        GUARD_POS = GUARD_POS or detectGuard()
        if GUARD_POS and GUARD_POS~=RETURN_POS then break end
        task.wait(0.5)
    end
    if not GUARD_POS then GUARD_POS = RETURN_POS end
    if not FINISH_POS then FINISH_POS = detectFinishStrict() end
    walkTo(GUARD_POS, 15)
    nextRest = os.time() + rand(8,12)*60

    local bat = findToolOfKind("bat")
    if not bat then
        print("[YantoHub] ⚠ PENTUNGAN tidak terdeteksi!")
    else
        print("[YantoHub] ✔ Guard PENTUNGAN: "..bat.Name)
    end

    while alive and OPT.lineGuard do
        if selfCarrying() then
            restoreWalkSpeed()
            carryToFinish()
            guardStateLabel = "RETURN_GUARD"
            walkTo(GUARD_POS, 20)
            task.wait(0.8)
        else
            local tgts = targetsFromGuard()
            if #tgts > 0 then
                local t = tgts[1]
                task.wait(0.05)
                local snap = snapFruits()
                local res, dropped, tPos = chaseAndBonkStrict(t)

                if res == "SELF_CARRY" then
                    restoreWalkSpeed()
                    carryToFinish()
                    guardStateLabel = "RETURN_GUARD"
                    walkTo(GUARD_POS, 20)
                    task.wait(0.8)
                elseif res == "DROPPED" then
                    restoreWalkSpeed()
                    collectDroppedStrict(snap, tPos)
                    if selfCarrying() then
                        carryToFinish()
                    end
                    guardStateLabel = "RETURN_GUARD"
                    walkTo(GUARD_POS, 20)
                    task.wait(0.6)
                else
                    restoreWalkSpeed()
                    if res == "ESCAPED" then
                        print("[YantoHub] Target lolos -> balik guard.")
                    elseif res == "UNREACHABLE" then
                        print("[YantoHub] Target ngambang -> skip, balik guard.")
                    end
                    guardStateLabel = "RETURN_GUARD"
                    walkTo(GUARD_POS, 20)
                    task.wait(res == "UNREACHABLE" and 3.0 or 1.0)
                end
            else
                local _,_,r = parts()
                if r then
                    local near = fruitsNear(r.Position, 10)
                    if #near > 0 then
                        guardStateLabel = "COLLECT_NEAR"
                        local f = near[1]
                        walkTo(f.pos, 8)
                        local _,_,r3 = parts()
                        if r3 then
                            promptsNearFiltered(r3.Position, f.model, 8, "fruit")
                        end
                        task.wait(rand(0.35,0.6))
                        if selfCarrying() then
                            carryToFinish()
                            walkTo(GUARD_POS, 20)
                            task.wait(0.5)
                        else
                            walkTo(GUARD_POS, 15)
                        end
                    else
                        guardStateLabel = "GUARD_LINE"
                        restoreWalkSpeed()
                        if (r.Position - GUARD_POS).Magnitude > 6 then
                            walkTo(GUARD_POS, 15)
                        end
                        task.wait(0.12)
                    end
                else
                    task.wait(0.5)
                end
            end
        end
    end
    restoreWalkSpeed()
    guardStateLabel = "IDLE"
    runLG = false
end

-- ================= CHOP =================
local function loopChop()
    if runCF then return end
    runCF = true
    for _=1,10 do
        HOME_POS = detectFinishStrict()
        if HOME_POS and HOME_POS~=RETURN_POS then break end
        task.wait(0.5)
    end
    if not HOME_POS then HOME_POS = RETURN_POS end
    local axe = findToolOfKind("axe")
    if not axe then
        print("[YantoHub] ⚠ KAPAK tidak terdeteksi untuk Chop.")
    else
        print("[YantoHub] ✔ Chop KAPAK: "..axe.Name)
    end

    while alive and OPT.chopFarm do
        if selfCarrying() then
            carryToFinish()
            walkTo(HOME_POS, 20)
        end
        local zStart = math.clamp(tonumber(OPT.chopStart) or 1,1,#ZONES)
        local zEnd   = math.clamp(tonumber(OPT.chopEnd)   or 3,1,#ZONES)
        if zStart>zEnd then zStart,zEnd = zEnd,zStart end
        local tree = nil
        for z=zStart,zEnd do
            tree = pickTree(z)
            if tree then break end
        end
        if tree then
            local cf = cfOf(tree)
            if cf then
                walkTo(cf.Position,20)
                local _,_,r = parts()
                if r and (r.Position-cf.Position).Magnitude<=15 then
                    equipToolKind("axe")
                    promptsNearFiltered(r.Position,tree,8,"tree")
                    for _=1,math.random(3,6) do
                        if not OPT.chopFarm or not tree.Parent then break end
                        swingKind("axe")
                        task.wait(rand(0.35,0.7))
                    end
                    task.wait(rand(0.35,0.7))
                    local _,_,r2 = parts()
                    local fruits = fruitsNear(r2 and r2.Position,15)
                    for i=1,math.min(2,#fruits) do
                        if not OPT.chopFarm or selfCarrying() then break end
                        local f = fruits[i]
                        if f.model.Parent then
                            walkTo(f.pos,8)
                            local _,_,r3 = parts()
                            if r3 then
                                promptsNearFiltered(r3.Position, f.model, 8, "fruit")
                            end
                            task.wait(rand(0.35,0.6))
                        end
                    end
                    if selfCarrying() then carryToFinish() end
                    walkTo(HOME_POS,20)
                    task.wait(rand(0.3,0.6))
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
        if OPT.lineGuard or selfCarrying() then
            if selfCarrying() and not OPT.lineGuard then
                carryToFinish()
            end
            task.wait(0.4)
        else
            local _,_,r = parts()
            if not r then
                task.wait(1)
            else
                local list = fruitsNear(r.Position,25)
                if #list>0 then
                    local f = list[1]
                    walkTo(f.pos,8)
                    local _,_,r3 = parts()
                    if r3 then
                        promptsNearFiltered(r3.Position, f.model, 8, "fruit")
                    end
                    task.wait(rand(0.35,0.6))
                    if selfCarrying() then carryToFinish() end
                else
                    task.wait(rand(0.4,0.8))
                end
            end
        end
    end
    runCC = false
end

-- ================= FEED / TRAIN / HOP =================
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

-- ================= UI =================
local parent
do
    local ok,h = pcall(function() return gethui and gethui() end)
    if ok and h then parent = h
    else parent = LP:WaitForChild("PlayerGui") end
end
pcall(function()
    for _,n in ipairs({"YantoHub9","YantoHub8","YantoHubGalaxy"}) do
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

local gui = mk("ScreenGui",{Name="YantoHub9",ResetOnSpawn=false,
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
    Text="✦ YantoHub v9.8",TextColor3=C.neon,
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
        if key=="lineGuard" and OPT[key] then
            if not GUARD_POS then GUARD_POS = detectGuard() end
            spawnLoop(function() return runLG end, loopGuard)
        elseif key=="lineGuard" and not OPT[key] then
            restoreWalkSpeed()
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
        if v~=OPT[key] then
            OPT[key] = v; apply(v); saveConfig()
        end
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

addToggle(pageFarm,"🛡️ Line Guard (PENTUNGAN + CARRIER ONLY)","lineGuard")
addToggle(pageFarm,"🪓 Chop Farm (KAPAK, multi-zone)","chopFarm")
addToggle(pageFarm,"🧺 Auto Collect (pause saat Guard ON)","autoCollect")
addSlider(pageFarm,"Guard Radius (deteksi)","guardRadius",10,50)
addSlider(pageFarm,"Chase Max Dist","chaseMaxDist",40,250)
addSlider(pageFarm,"Hit Range","hitRange",4,12)
addSlider(pageFarm,"Bonk Cooldown (ms)","bonkCooldown",50,400)
addSlider(pageFarm,"Guard Speed (fixed)","guardSpeed",16,48)
addToggle(pageFarm,"⚡ Adapt Speed (ikut target)","adaptSpeed")
addSlider(pageFarm,"Max Adapt Speed","maxAdaptSpeed",40,150)
addToggle(pageFarm,"🎯 Lead Prediction","leadPredict")
addToggle(pageFarm,"🚁 Anti-Fly (skip ngambang)","verticalReachCheck")
addSlider(pageFarm,"Max Vertical Diff","maxVerticalDiff",6,25)
addSlider(pageFarm,"Chop Dari Zona","chopStart",1,25)
addSlider(pageFarm,"Chop Sampai Zona","chopEnd",1,25)

addToggle(pageSet,"🥚 Auto Feed Telur","autoFeed")
addToggle(pageSet,"🏋️ Auto Training","autoTrain")
addToggle(pageSet,"🌐 Auto Hop (server sepi)","autoHop")
addToggle(pageSet,"🔁 Auto Rejoin saat kick","autoRejoin")
addToggle(pageSet,"😴 Anti-AFK","antiAfk")
addToggle(pageSet,"⚡ FPS Boost","fps")
addSlider(pageSet,"Hop Kalau Player <=","hopBelow",2,8)
addSlider(pageSet,"Hop Target Min","hopMin",2,20)
addSlider(pageSet,"Hop Target Max","hopMax",5,30)

addButton(pageMisc,"📍 Set Guard Spot (posisi sekarang)",function()
    GUARD_POS = detectGuard(); saveConfig()
end)
addButton(pageMisc,"🏁 Set Finish Spot (garis finish buah)",function()
    local _,_,r = parts()
    if r then FINISH_POS = r.Position; saveConfig() end
end)
addButton(pageMisc,"🎁 Redeem Kode Sekarang",function() redeemCodes() end)
addButton(pageMisc,"🔁 Rejoin Sekarang",function() rejoinNow() end)
addButton(pageMisc,"🔍 Cek Tool & Carry",function()
    local bat = findToolOfKind("bat")
    local axe = findToolOfKind("axe")
    print("[YantoHub] === TOOL & CARRY CHECK ===")
    print("  BAT detect :", bat and bat.Name or "❌ TIDAK ADA")
    print("  AXE detect :", axe and axe.Name or "❌ TIDAK ADA")
    print("  selfCarry  :", tostring(selfCarrying()))
end)
addButton(pageMisc,"⏸️ Matikan Semua Farm",function()
    local keys = {"lineGuard","chopFarm","autoCollect","autoFeed","autoTrain"}
    for _,k in ipairs(keys) do OPT[k] = false end
    restoreWalkSpeed()
    saveConfig()
    for _,k in ipairs(keys) do
        if toggles[k] then toggles[k](false) end
    end
end)
addButton(pageMisc,"✕ Hapus UI",function()
    alive = false
    restoreWalkSpeed()
    for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(fpsOff); pcall(afkOff); saveConfig()
    pcall(function() gui:Destroy() end)
end,C.bad)

-- ================= STATUS =================
local function refreshStatus()
    pcall(function()
        local bat = findToolOfKind("bat")
        local batStr = bat and bat.Name or "❌"
        local sc = selfCarrying() and "YA" or "TIDAK"
        local adaptStr = OPT.adaptSpeed
            and ("ADAPT max "..(OPT.maxAdaptSpeed or 90))
            or ("FIX "..(OPT.guardSpeed or 32))
        statusLbl.Text = string.format(
            "State: %s | SelfCarry: %s\nBat: %s | Speed: %s\nGuard:%s | Finish:%s",
            guardStateLabel, sc, batStr, adaptStr,
            GUARD_POS and "SET" or "BELUM",
            FINISH_POS and "SET" or "BELUM")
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

task.spawn(function()
    while alive do
        task.wait(60)
        if alive and os.time()-lastSave>=55 then saveConfig() end
    end
end)

track(LP.CharacterAdded:Connect(function()
    task.wait(2)
    cachedEquipped.bat = nil
    cachedEquipped.axe = nil
    if alive then
        saveConfig()
        if OPT.antiAfk then afkOn() end
    end
end))

env.__YantoHubCleanup = function()
    alive = false
    restoreWalkSpeed()
    pcall(fpsOff); pcall(afkOff); saveConfig()
    for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    conns = {}
    pcall(function() gui:Destroy() end)
end

print("[YantoHub v9.8] OK | STRICT PROMPT FILTER | NO BACKPACK SCAN | Guard=Bat+CarrierOnly")
