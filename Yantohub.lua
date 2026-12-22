--[[ YANTO HUB v14
  - Ambil buah dari WS.GroundFruits lewat prompt "Pick up"
  - Pilih buah: XP terbesar > mutasi > ukuran > jarak (termasuk buah di dekat kita)
  - Zona dibaca dari TreeZones, tunggul (pohon tanpa buah) dilewati
  - Mount tidak lagi dianggap "bawa buah", klik layar acak dihapus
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
local Gui      = game:GetService("GuiService")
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
    farmStart=2, farmEnd=4, chopStart=2, chopEnd=4, strictZone=true,
    cycleDelayMin=4, cycleDelayMax=9, carryDodge=true, dodgeRadius=15,
    collectRadius=45, bodyRadius=3, rejoinStuck=false,
    hopBelow=3, hopMin=6, hopMax=15,
}
local FINISH_POS, TRAIN_POS, FARM_POS = nil, nil, nil
local ROUTE = {}
local farmState, currentTreeName, lastFruit, lastFruitCount, scanInfo = "IDLE", "-", "-", 0, ""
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
    if type(d.opt)~="table" then return end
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
    local s = tostring(str):lower()
    for _,w in ipairs(words) do if s:find(w,1,true) then return true end end
    return false
end
local function flat(a,b) return Vector3.new(b.X-a.X, 0, b.Z-a.Z) end

local AXE_WORDS = {"axe","hatchet","kapak"}
local FRUIT_WORDS = {"apple","mango","banana","grape","strawberry","blackberry","berry","pear","pepper",
    "coconut","pineapple","orange","cherry","peach","lemon","melon","chestnut","chili","candy","meat"}
-- urutan = dari terbaik (mengikuti urutan di Christmas Shop)
local MUTATIONS = {"divine","nebula","astral","void","dark matter","rainbow","frozen","diamond",
    "volcanic","gold","wet","bloom","toxic","electric","shiny"}
local UNIT = {[""]=0,k=1,m=2,b=3,t=4,qa=5,qd=5,qi=6,qn=6,sx=7,sp=8,oc=9,no=10,
    dc=11,ud=12,dd=13,td=14,qad=15,qid=16}

-- ============ NILAI BUAH (XP, MUTASI, UKURAN) ============
local function xpFrom(text)
    local t = tostring(text):gsub("<.->",""):gsub(",","")
    local n, u = t:match("([%d%.]+)%s*(%a*)%s*[Xx][Pp]")
    if not n or not UNIT[u:lower()] then return 0 end
    return (tonumber(n) or 0) * 1000^UNIT[u:lower()]
end

local function mutScore(text)
    local s = tostring(text):lower()
    for i,w in ipairs(MUTATIONS) do
        if s:find(w,1,true) then return #MUTATIONS - i + 1 end
    end
    return 0
end

-- label XP kadang ada di PlayerGui dan cuma menempel (Adornee) ke buah
local function billboards()
    local list = {}
    local pg = LP:FindFirstChildOfClass("PlayerGui")
    if not pg then return list end
    for _,d in ipairs(pg:GetDescendants()) do
        if d:IsA("BillboardGui") and d.Adornee then list[#list+1] = d end
    end
    return list
end

local function fruitInfo(o, boards)
    local xp, mut, vol = 0, mutScore(o.Name), 0
    local function attrs(x)
        for k,v in pairs(x:GetAttributes()) do
            if type(v)=="string" then
                mut = math.max(mut, mutScore(v)); xp = math.max(xp, xpFrom(v))
            elseif type(v)=="number" and k:lower()=="xp" then xp = math.max(xp, v)
            elseif v == true then mut = math.max(mut, mutScore(k)) end
        end
    end
    local function read(x)
        attrs(x)
        if x:IsA("TextLabel") then
            xp = math.max(xp, xpFrom(x.Text)); mut = math.max(mut, mutScore(x.Text))
        elseif x:IsA("ProximityPrompt") then
            xp = math.max(xp, xpFrom(x.ObjectText)); mut = math.max(mut, mutScore(x.ObjectText))
        end
    end
    read(o)
    for _,d in ipairs(o:GetDescendants()) do read(d) end
    for _,b in ipairs(boards or {}) do
        local a = b.Adornee
        if a and (a == o or a:IsDescendantOf(o)) then
            for _,d in ipairs(b:GetDescendants()) do read(d) end
        end
    end
    if o:IsA("Model") then
        local ok, sz = pcall(function() return o:GetExtentsSize() end)
        if ok then vol = sz.X*sz.Y*sz.Z end
    elseif o:IsA("BasePart") then vol = o.Size.X*o.Size.Y*o.Size.Z end
    return xp, mut, vol
end

local function short(n)
    local names = {"","K","M","B","T","Qa","Qi","Sx","Sp","Oc","No","Dc","Ud","Dd","Td","Qad","Qid"}
    local i = 1
    while n >= 1000 and i < #names do n = n/1000; i = i + 1 end
    return string.format("%.3g%s", n, names[i])
end

-- ============ DAFTAR ABAIKAN ============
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

local function rayParams()
    local list = myAssembly()
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl.Character then list[#list+1] = pl.Character end
    end
    local gf = WS:FindFirstChild("GroundFruits")
    if gf then list[#list+1] = gf end
    local p = RaycastParams.new()
    p.FilterType = Enum.RaycastFilterType.Exclude
    p.FilterDescendantsInstances = list
    pcall(function() p.RespectCanCollide = true end)
    return p
end

-- ============ DETEKSI BAWA BUAH ============
local function armsRaised(c)
    local head = c:FindFirstChild("Head")
    local lh, rh = c:FindFirstChild("LeftHand"), c:FindFirstChild("RightHand")
    if head and lh and rh then
        return lh.Position.Y > head.Position.Y - 0.3 and rh.Position.Y > head.Position.Y - 0.3
    end
    local torso = c:FindFirstChild("Torso")
    local la, ra = c:FindFirstChild("Left Arm"), c:FindFirstChild("Right Arm")
    if torso and la and ra then
        return la.Position.Y > torso.Position.Y + 0.8 and ra.Position.Y > torso.Position.Y + 0.8
    end
    return false
end

-- benda bernama buah yang menempel di karakter (mount & tool diabaikan)
local function heldFruit(c)
    for _,d in ipairs(c:GetChildren()) do
        if (d:IsA("Model") or d:IsA("BasePart")) and d.Name ~= "Mount" and has(d.Name, FRUIT_WORDS) then return d end
    end
    for _,p in ipairs(myAssembly()) do
        local m = p:FindFirstAncestorOfClass("Model")
        if m and m ~= WS and has(m.Name, FRUIT_WORDS) then return m end
    end
    return nil
end

local carrying, hitOn, hitOff = false, 0, 0
local function carryTick()
    local c = parts()
    local raw = false
    if c then pcall(function() raw = armsRaised(c) or heldFruit(c) ~= nil end) end
    if raw then hitOn, hitOff = hitOn+1, 0 else hitOff, hitOn = hitOff+1, 0 end
    if hitOn >= 2 then carrying = true elseif hitOff >= 5 or not c then carrying = false end
end
task.spawn(function() while alive do carryTick(); task.wait(0.15) end end)
local function selfCarrying() return carrying end

-- ============ TOMBOL BAWAAN GAME ============
local function guiPath(...)
    local o = LP:FindFirstChildOfClass("PlayerGui")
    for _,n in ipairs({...}) do
        o = o and o:FindFirstChild(n)
    end
    return o
end
local function press(b)
    if not b or not b:IsA("GuiButton") then return false end
    pcall(function()
        if firesignal then
            firesignal(b.MouseButton1Click); firesignal(b.Activated)
        else
            local inset = Gui:GetGuiInset()
            local p, sz = b.AbsolutePosition, b.AbsoluteSize
            VU:ClickButton1(Vector2.new(p.X + sz.X/2, p.Y + sz.Y/2 + inset.Y), WS.CurrentCamera.CFrame)
        end
    end)
    return true
end
local function pressFarm() return press(guiPath("Travel","Buttons","Trees","Button")) end
local function ensureAutoSwing()
    local b = guiPath("AutoSwing","Holder","Button","Button")
    if not b then return end
    for _,t in ipairs(b:GetDescendants()) do
        if t:IsA("TextLabel") and t.Text:lower():find("tap to start",1,true) then press(b) return end
    end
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

local returning = false
local side, sideUntil = 1, 0
local function avoidOn() return OPT.carryDodge and (returning or selfCarrying()) end

local function halfWidth()
    local c,_,r = parts()
    if not c then return 3 end
    local w = 2
    for _,d in ipairs(c:GetDescendants()) do
        if d:IsA("BasePart") then w = math.max(w, flat(r.Position, d.Position).Magnitude) end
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
        for _,y in ipairs({-1.5, 1, 5}) do
            local hit = WS:Raycast(from + right*off + Vector3.new(0,y,0), dir*len, params)
            if hit and hit.Normal.Y < 0.6 then return false end
        end
    end
    return true
end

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
                side, sideUntil = sg, os.clock() + 2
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
            h:MoveTo(r.Position)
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
    local function done() local _,_,r = parts(); return r ~= nil and flat(r.Position, target).Magnitude <= reach end
    local function unstick()
        stuck = stuck + 1
        local _,h,r = parts()
        if not h then return end
        local f = flat(r.Position, target)
        if f.Magnitude < 0.1 then return end
        local d = freeDir(r.Position, rotate(f.Unit, stuck % 2 == 0 and 100 or -100), 6) or -f.Unit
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
                local _,h2 = parts()
                if not h2 then return false end
                if wps[i].Action == Enum.PathWaypointAction.Jump and not selfCarrying() then h2.Jump = true end
                local res = stepTo(wps[i].Position, 3.5, 3, id, keep)
                if res == "stop" then return false end
                if res == "stuck" then unstick(); break end
                if res == "replan" then break end
                if done() then return true end
            end
        else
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
    return done()
end

local function nearestIndex(pos)
    local bi, bd = nil, math.huge
    for i,p in ipairs(ROUTE) do
        local d = (p - pos).Magnitude
        if d < bd then bi, bd = i, d end
    end
    return bi, bd
end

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

-- ============ PROMPT ============
local prompts = {}
local function regPrompt(d) if d:IsA("ProximityPrompt") then prompts[d] = true end end
for _,d in ipairs(WS:GetDescendants()) do regPrompt(d) end
track(WS.DescendantAdded:Connect(regPrompt))

local function promptPos(p)
    local par = p.Parent
    if not par then return nil end
    if par:IsA("BasePart") then return par.Position end
    if par:IsA("Attachment") then return par.WorldPosition end
    local cf = cfOf(par)
    return cf and cf.Position
end
local function isPick(p) return has(p.ActionText.." "..p.ObjectText.." "..p.Name, {"pick"}) end

local function pickPrompt(model, pos)
    local best, bd = nil, 9
    for p in pairs(prompts) do
        if not p:IsDescendantOf(WS) then prompts[p] = nil
        elseif p.Enabled then
            if p:IsDescendantOf(model) then return p end
            local at = promptPos(p)
            if at and isPick(p) and (at-pos).Magnitude < bd then best, bd = p, (at-pos).Magnitude end
        end
    end
    return best
end

local function usePrompt(p)
    local hit = false
    local conn
    pcall(function()
        p.RequiresLineOfSight = false -- badan mount tidak menghalangi
        conn = p.Triggered:Connect(function(pl) if pl == LP then hit = true end end)
    end)
    if fireproximityprompt then pcall(fireproximityprompt, p) end
    task.wait(0.35)
    if not hit and p.Parent then
        pcall(function() p:InputHoldBegin(); task.wait(p.HoldDuration + 0.25); p:InputHoldEnd() end)
        task.wait(0.2)
    end
    if conn then conn:Disconnect() end
    return hit
end

local BLOCK = {"pet","shop","index","gift","mount","wheel","trade","hatch","equip","upgrade","buy",
    "spin","store","view","inventory","backpack","bait","seed","pick"}
local function fireDepositPrompts(center, radius)
    for p in pairs(prompts) do
        if p:IsDescendantOf(WS) and p.Enabled
           and not has(p.Name.." "..p.ActionText.." "..p.ObjectText.." "..p.Parent.Name, BLOCK) then
            local at = promptPos(p)
            if at and (at-center).Magnitude <= radius then usePrompt(p) end
        end
    end
end

-- ============ BUAH JATUH ============
local badDrop = {}
local function scanFruits(center, radius)
    local out = {}
    local gf = WS:FindFirstChild("GroundFruits")
    if not gf then return out end
    local boards = billboards()
    for _,o in ipairs(gf:GetChildren()) do
        local cf = cfOf(o)
        if cf and (badDrop[o] or 0) < os.clock() and (cf.Position - center).Magnitude <= radius then
            local xp, mut, vol = fruitInfo(o, boards)
            out[#out+1] = {model=o, pos=cf.Position, xp=xp, mut=mut, vol=vol, dist=(cf.Position-center).Magnitude}
        end
    end
    table.sort(out, function(a,b)
        if a.xp ~= b.xp then return a.xp > b.xp end
        if a.mut ~= b.mut then return a.mut > b.mut end
        if a.vol ~= b.vol then return a.vol > b.vol end
        return a.dist < b.dist
    end)
    return out
end

local function waitCarry(secs)
    local t = os.clock() + secs
    while os.clock() < t do
        if selfCarrying() then return true end
        task.wait(0.1)
    end
    return false
end

local function pickUp(f, keep)
    local offsets = {Vector3.new(0,0,0), Vector3.new(3,0,0), Vector3.new(-3,0,3)}
    lastFruit = f.model.Name.." "..(f.xp > 0 and (short(f.xp).." XP") or "XP ?")
    for try=1,3 do
        if not keep() or f.model.Parent == nil then return selfCarrying() end
        local cf = cfOf(f.model)
        local pos = cf and cf.Position or f.pos
        navigate(pos + offsets[try], 10, keep, try == 1 and 4 or 2)
        local _,h = parts()
        if not h then return false end
        if selfCarrying() then return true end
        h:UnequipTools() -- tangan kosong dulu
        task.wait(0.15)
        local p = pickPrompt(f.model, pos)
        local used = false
        if p then used = usePrompt(p) end
        if waitCarry(1.2) or (used and f.model.Parent == nil) then progress() return true end
        say(p and ("Belum terambil, ulang "..try.."/3") or "Prompt Pick up tidak ketemu")
    end
    badDrop[f.model] = os.clock() + 45
    return false
end

-- ambil yang paling bagus di sekitar titik; hasil: berhasil, ada buah
local function collectBest(center, keep)
    local deadline = os.clock() + 8
    while keep() and os.clock() < deadline and #scanFruits(center, OPT.collectRadius) == 0 do task.wait(0.25) end
    task.wait(0.8) -- tunggu semua buah jatuh
    local any = false
    for _=1,4 do
        if selfCarrying() then return true, true end
        if not keep() then break end
        local list = scanFruits(center, OPT.collectRadius)
        lastFruitCount = #list
        if not list[1] then break end
        any = true
        farmState = "AMBIL:"..list[1].model.Name
        if pickUp(list[1], keep) then return true, true end
    end
    return selfCarrying(), any
end

-- ============ ZONA & POHON ============
local function zoneMap()
    local map = {}
    local root = WS:FindFirstChild("TreeZones", true)
    if not root then return map end
    for _,z in ipairs(root:GetChildren()) do
        local n = tonumber(z.Name:match("^Zone(%d+)$"))
        if n then map[n] = z end
    end
    return map
end

local function grown(tree)
    if not tree.Parent or tree:GetAttribute("Chopped") == true or tree:GetAttribute("Destroyed") == true
       or tree:GetAttribute("Health") == 0 then return false end
    local hf = tree:FindFirstChild("HangingFruit")
    if hf then return #hf:GetChildren() > 0 end
    return #tree:GetChildren() > 3 -- tunggul cuma punya 1 bagian
end

local function treeValue(tree, myPos, boards)
    local xp, mut, vol = 0, mutScore(tree.Name), 0
    for _,v in pairs(tree:GetAttributes()) do
        if type(v) == "string" then mut = math.max(mut, mutScore(v)) end
    end
    local hf = tree:FindFirstChild("HangingFruit")
    if hf then
        local hx, hm = fruitInfo(hf, boards)
        xp, mut = math.max(xp, hx), math.max(mut, hm)
        for _,f in ipairs(hf:GetChildren()) do
            local fx, fm, fv = fruitInfo(f, boards)
            xp, mut, vol = math.max(xp, fx), math.max(mut, fm), vol + fv
        end
    end
    local cf = cfOf(tree)
    return {xp, mut, vol, cf and -(cf.Position - myPos).Magnitude or -math.huge}
end

local function better(a, b)
    for i=1,4 do if a[i] ~= b[i] then return a[i] > b[i] end end
    return false
end

local blacklist = {}
local treeFails = {}
local function bestTree(zs, ze)
    local _,_,r = parts()
    if not r then return nil end
    if zs > ze then zs, ze = ze, zs end
    if not OPT.strictZone then zs, ze = 1, 28 end
    local map, boards = zoneMap(), billboards()
    local best, bv, zones, total, blocked = nil, nil, 0, 0, 0
    for z=zs,ze do
        local folder = map[z] and map[z]:FindFirstChild("Trees")
        if folder then
            zones = zones + 1
            for _,tree in ipairs(folder:GetChildren()) do
                if grown(tree) then
                    total = total + 1
                    if (blacklist[tree] or 0) > os.clock() then blocked = blocked + 1
                    else
                        local v = treeValue(tree, r.Position, boards)
                        if not bv or better(v, bv) then best, bv = tree, v end
                    end
                end
            end
        end
    end
    scanInfo = "zona:"..zones.." pohon:"..total.." blokir:"..blocked
    if not best and blocked > 0 then blacklist = {} end
    return best
end

-- ============ KAPAK & TEBANG ============
local function findAxe()
    for _,src in pairs({LP.Character, LP:FindFirstChildOfClass("Backpack")}) do
        for _,t in ipairs(src:GetChildren()) do
            if t:IsA("Tool") and has(t.Name, AXE_WORDS) then return t end
        end
    end
    return nil
end
local function swingAxe()
    if selfCarrying() then return end
    local c,h = parts()
    local t = findAxe()
    if not c or not t then return end
    if t.Parent ~= c then h:EquipTool(t); task.wait(0.1) end
    if t.Parent == c then pcall(function() t:Activate() end) end
end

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
    ensureAutoSwing()
    local t0 = os.clock()
    while keep() and os.clock() - t0 < 20 and grown(tree) and not selfCarrying() do
        local _,_,rr = parts()
        if not rr then break end
        if flat(rr.Position, anchor).Magnitude > 13 then navigate(pts[1], 8, keep, 5) end
        swingAxe()
        progress()
        task.wait(rand(0.45, 0.8))
    end
    local ok = not grown(tree) or selfCarrying()
    if ok then FARM_POS = anchor; saveConfig() end
    return ok, anchor
end

-- ============ PULANG & SETOR ============
local lastDeposit, recoveries = os.clock(), 0
local function deposit(keep)
    if not FINISH_POS then say("SET FINISH dulu di tab Misc!"); task.wait(2) return false end
    farmState = "PULANG"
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
        pcall(fireDepositPrompts, r.Position, 16)
        task.wait(0.5)
        if not selfCarrying() then
            progress(); lastDeposit, recoveries = os.clock(), 0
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

local pending, lastGoFarm, zoneIdx = nil, -99, 0
local function goFarm(keep)
    local zs, ze = OPT.farmStart, OPT.farmEnd
    if zs > ze then zs, ze = ze, zs end
    local map, list = zoneMap(), {}
    for z=zs,ze do
        local zone = map[z]
        if zone then
            local spots = zone:FindFirstChild("TreeSpots")
            local cf = (spots and cfOf(spots:GetChildren()[1])) or cfOf(zone)
            if cf then list[#list+1] = cf.Position end
        end
    end
    local target = FARM_POS
    if #list > 0 then zoneIdx = zoneIdx % #list + 1; target = list[zoneIdx] end
    local _,_,r = parts()
    if not r then return end
    if os.clock() - lastGoFarm > 20 and (not target or flat(r.Position, target).Magnitude > 60) then
        lastGoFarm = os.clock()
        if pressFarm() then task.wait(2) end
    end
    if not target then say("Zona belum termuat, SET FARM di zona tujuan") return end
    pcall(function() LP:RequestStreamAroundAsync(target) end)
    travel(target, keep, 10)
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
    local _,_,r = parts()
    if not r then task.wait(1) return end
    if selfCarrying() then bringHome(keep) task.wait(1) return end
    if pending then
        pending.tries = pending.tries + 1
        local got, any = collectBest(pending.pos, keep)
        if got then bringHome(keep) elseif not any or pending.tries >= 2 then pending = nil end
        return
    end
    farmState = "SCAN"
    local tree = bestTree(OPT.farmStart, OPT.farmEnd)
    if not tree then
        if scanFruits(r.Position, OPT.collectRadius)[1] then
            if collectBest(r.Position, keep) then bringHome(keep) return end
        end
        farmState = "CARI_POHON"
        goFarm(keep)
        task.wait(rand(2,4))
        return
    end
    currentTreeName, farmState = tree.Name, "TEBANG"
    local chopped, anchor = chopTree(tree, keep)
    if not keep() or not parts() then return end
    if not chopped then
        treeFails[tree] = (treeFails[tree] or 0) + 1
        if treeFails[tree] >= 2 then blacklist[tree] = os.clock() + 60; treeFails[tree] = 0 end
        return
    end
    farmState = "TUNGGU_BUAH"
    local got, any = collectBest(anchor, keep)
    if got then bringHome(keep)
    elseif any then pending = {pos=anchor, tries=0}
    else say("Pohon habis ditebang tapi buah tidak terlihat") end
end

local function chopStep(keep)
    if OPT.autoFarm then task.wait(1) return end
    local tree = bestTree(OPT.chopStart, OPT.chopEnd)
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
    local list = scanFruits(r.Position, OPT.collectRadius)
    lastFruitCount = #list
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

-- ============ HOP / REJOIN / FPS / AFK ============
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
pcall(function()
    track(Gui.ErrorMessageChanged:Connect(function(msg)
        if msg ~= "" and OPT.autoRejoin then task.wait(3); rejoin() end
    end))
end)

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
    autoFarm = function() startLoop("autoFarm", farmStep) end,
    chopFarm = function() startLoop("chopFarm", chopStep) end,
    autoCollect = function() startLoop("autoCollect", collectStep) end,
    autoFeed = function() startLoop("autoFeed", function()
        fireRemote(findRemote("feed")); fireRemote(findRemote("equipbest")); task.wait(2) end) end,
    autoTrain = function() startLoop("autoTrain", function()
        fireRemote(findRemote("train") or findRemote("strength")); task.wait(2.5) end) end,
    autoHop = function() startLoop("autoHop", function(keep)
        task.wait(20); if keep() and #Players:GetPlayers() <= OPT.hopBelow then hop() end end) end,
}

-- ============ WATCHDOG ============
local function recover()
    recoveries = recoveries + 1
    WALK_ID = WALK_ID + 1
    pending, carrying, hitOn, hitOff = nil, false, 0, 0
    returning = false
    blacklist, badDrop, treeFails = {}, {}, {}
    progress()
    say("Macet terdeteksi, ulang dari awal ("..recoveries..")")
    if recoveries >= 2 then lastGoFarm = os.clock(); pressFarm() end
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
            if OPT.rejoinStuck and os.clock() - lastDeposit > 600 and queue_on_teleport
               and isfile and isfile(SCRIPT_FILE) then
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
local gui = mk("ScreenGui", {Name="YantoHub", ResetOnSpawn=false, DisplayOrder=999}, parent)
local main = mk("Frame", {AnchorPoint=Vector2.new(0.5,0.5), Position=UDim2.fromScale(0.5,0.5),
    Size=UDim2.fromOffset(300,400), BackgroundColor3=C.bg, BorderSizePixel=0, Active=true}, gui)
local header = mk("TextLabel", {Size=UDim2.new(1,-40,0,32), BackgroundTransparency=1, Text="  YantoHub v14",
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
for i,n in ipairs({"Farm","Set","Misc"}) do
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
        elseif starters[key] then WALK_ID = WALK_ID + 1 end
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
addStepper("Farm", "Farm dari zona", "farmStart", 1, 28)
addStepper("Farm", "Farm sampai zona", "farmEnd", 1, 28)
addToggle("Farm", "Strict Zona", "strictZone")
addToggle("Farm", "Hindari benda & orang (saat carry)", "carryDodge")
addStepper("Farm", "Dodge radius", "dodgeRadius", 5, 30, 5)
addStepper("Farm", "Collect radius", "collectRadius", 10, 60, 5)
addStepper("Farm", "Jeda min (detik)", "cycleDelayMin", 1, 30)
addStepper("Farm", "Jeda max (detik)", "cycleDelayMax", 1, 60)
addToggle("Farm", "Chop Only", "chopFarm")
addStepper("Farm", "Chop dari zona", "chopStart", 1, 28)
addStepper("Farm", "Chop sampai zona", "chopEnd", 1, 28)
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
    if which == "finish" then FINISH_POS = r.Position
    elseif which == "train" then TRAIN_POS = r.Position
    else FARM_POS = r.Position end
    local ok = saveConfig()
    say("SET "..which:upper().." OK"..(ok and " (tersimpan)" or " (tidak bisa simpan file)"))
end
addButton("Misc", "SET FINISH (berdiri di area setor)", function() setSpot("finish") end)
addButton("Misc", "SET TRAIN (berdiri di area training)", function() setSpot("train") end)
addButton("Misc", "SET FARM (berdiri di area pohon)", function() setSpot("farm") end)

local function describe(o, add, depth)
    local extra = ""
    if o:IsA("TextLabel") then extra = " text="..o.Text
    elseif o:IsA("ProximityPrompt") then extra = " action="..o.ActionText.." object="..o.ObjectText end
    for k,v in pairs(o:GetAttributes()) do extra = extra.." @"..k.."="..tostring(v) end
    add(string.rep(" ", depth)..o.Name.." ["..o.ClassName.."]"..extra)
    if depth < 4 then
        for _,ch in ipairs(o:GetChildren()) do describe(ch, add, depth+1) end
    end
end
addButton("Misc", "SALIN DATA BUAH (untuk diagnosa)", function()
    local out = {}
    local function add(t) if #out < 500 then out[#out+1] = t end end
    local _,_,r = parts()
    if not r then return end
    add("INFO "..scanInfo)
    add("-- BUAH DI TANAH")
    for i,f in ipairs(scanFruits(r.Position, 80)) do
        add(i..". "..f.model.Name.." xp="..short(f.xp).." mut="..f.mut.." vol="..math.floor(f.vol))
        if i <= 2 then describe(f.model, add, 1) end
    end
    add("-- PROMPT DEKAT")
    for p in pairs(prompts) do
        local at = p:IsDescendantOf(WS) and promptPos(p)
        if at and (at - r.Position).Magnitude < 30 then add(p:GetFullName().." | "..p.ActionText) end
    end
    add("-- LABEL XP")
    for _,b in ipairs(billboards()) do add(b:GetFullName().." -> "..b.Adornee:GetFullName()) end
    add("-- POHON")
    local tree = bestTree(OPT.farmStart, OPT.farmEnd)
    local hf = tree and tree:FindFirstChild("HangingFruit")
    if hf then describe(hf, add, 0) end
    local text = table.concat(out, "\n")
    local saved = writefile and pcall(writefile, "YantoHub_scan.txt", text)
    local copied = setclipboard and pcall(setclipboard, text)
    say("Data buah: "..(saved and "file YantoHub_scan.txt " or "")..(copied and "+ tersalin" or ""), 10)
end)

local recording = false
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
    local p = heldFruit(c)
    say("Carry="..tostring(selfCarrying()).." Tangan="..tostring(armsRaised(c))..
        " Buah="..(p and p.Name or "-").." Kapak="..(findAxe() and findAxe().Name or "-"), 20)
end)
addButton("Misc", "Redeem Kode", function()
    local r = findRemote("code") or findRemote("redeem")
    for _,code in ipairs({"CHRISTMAS","METEOR","SANTA"}) do fireRemote(r, code); task.wait(1.2) end
end)
addButton("Misc", "Rejoin", rejoin)
addButton("Misc", "STOP SEMUA", function()
    for _,k in ipairs({"autoFarm","chopFarm","autoCollect","autoFeed","autoTrain","autoHop"}) do
        OPT[k] = false; toggles[k]()
    end
    WALK_ID = WALK_ID + 1
    local _,h,r = parts()
    if h then h:MoveTo(r.Position) end
    saveConfig()
end)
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
        status.Text = string.format(" State: %s\n %s\n Pohon: %s | Carry: %s | Buah: %d\n Ambil: %s\n Finish: %s | Train: %s | Rute: %d\n %s",
            farmState, scanInfo, currentTreeName, selfCarrying() and "YA" or "TIDAK", lastFruitCount, lastFruit,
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
say("v14 siap. Cek zona & SET FINISH dulu", 10)
