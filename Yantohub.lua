--[[ YANTO HUB v18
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
    collectRadius=45, bodyRadius=3, mutationFirst=true, rejoinStuck=false,
    hopBelow=3, hopMin=6, hopMax=15,
}
local FINISH_POS, TRAIN_POS, FARM_POS = nil, nil, nil
local ROUTE = {}
local ZONE_POS = {}
local farmState, currentTreeName, lastFruit, lastFruitCount, scanInfo = "IDLE", "-", "-", 0, ""
local notice, noticeUntil = "", 0
local function say(msg, secs) notice = msg; noticeUntil = os.clock() + (secs or 4); print("[YantoHub] "..msg) end

local function pack3(v) return {v.X, v.Y, v.Z} end
local function vec(t) if type(t)=="table" and t[3] then return Vector3.new(t[1],t[2],t[3]) end end

local function saveConfig()
    if type(writefile)~="function" then return false end
    return (pcall(function()
        local d = {opt=OPT, place=game.PlaceId, route={}, zones={}}
        for z,p in pairs(ZONE_POS) do d.zones[tostring(z)] = pack3(p) end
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
        for z,p in pairs(d.zones or {}) do ZONE_POS[tonumber(z)] = vec(p) end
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

-- ============ NILAI BUAH (dari atribut game) ============
local function short(n)
    local names = {"","K","M","B","T","Qa","Qi","Sx","Sp","Oc","No","Dc","Ud","Dd","Td","Qad","Qid"}
    local i = 1
    while n >= 1000 and i < #names do n = n/1000; i = i + 1 end
    return string.format("%.3g%s", n, names[i])
end

-- dipakai untuk HangingFruit (di pohon) maupun buah di tanah
local function info(o)
    local v = {fruit=o.Name, mut="Normal", xp=0, price=0, giant=0}
    local function read(x)
        local m, xp, pr = x:GetAttribute("Mutation"), x:GetAttribute("XP"), x:GetAttribute("Price")
        local g, f = x:GetAttribute("Giant"), x:GetAttribute("Fruit")
        if type(m) == "string" and m ~= "" and m ~= "Normal" then v.mut = m end
        if tonumber(xp) then v.xp = math.max(v.xp, tonumber(xp)) end
        if tonumber(pr) then v.price = math.max(v.price, tonumber(pr)) end
        if tonumber(g) then v.giant = math.max(v.giant, tonumber(g)) elseif g == true then v.giant = 1 end
        if type(f) == "string" then v.fruit = f end
    end
    read(o)
    for _,d in ipairs(o:GetDescendants()) do read(d) end
    if v.fruit == "HangingFruit" then v.fruit = "?" end
    return v
end

local function better(a, b)
    if OPT.mutationFirst then
        local am, bm = a.mut ~= "Normal", b.mut ~= "Normal"
        if am ~= bm then return am end
    end
    if a.xp ~= b.xp then return a.xp > b.xp end
    if a.giant ~= b.giant then return a.giant > b.giant end
    return a.price > b.price
end
local function same(a, b) return a.fruit == b.fruit and a.mut == b.mut and a.xp == b.xp end
local function label(v)
    return v.fruit..(v.mut ~= "Normal" and (" "..v.mut) or "")..(v.giant > 0 and " Giant" or "").." "..short(v.xp).."XP"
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

local carrying, hitOn, hitOff, ignoreUntil = false, 0, 0, 0
local function carryTick()
    if os.clock() < ignoreUntil then carrying, hitOn = false, 0 return end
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

-- matikan Auto Swing & simpan kapak supaya jalannya normal
local function calmHands()
    local b = guiPath("AutoSwing","Holder","Button","Button")
    if b then
        for _,t in ipairs(b:GetDescendants()) do
            if t:IsA("TextLabel") and t.Text:lower():find("tap to stop",1,true) then press(b) break end
        end
    end
    local c = LP.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    local tool = c and c:FindFirstChildOfClass("Tool")
    if h and tool and has(tool.Name, {"axe","hatchet","kapak"}) then h:UnequipTools() end
end

-- ============ NAVIGASI (tidak pernah berhenti menunggu) ============
local WALK_ID = 0
local lastProgress = os.clock()
local function progress() lastProgress = os.clock() end
local returning = false

local function rotate(d, deg)
    local a = math.rad(deg)
    return Vector3.new(d.X*math.cos(a) - d.Z*math.sin(a), 0, d.X*math.sin(a) + d.Z*math.cos(a))
end

local function blockedAhead(from, dir, len)
    for _,pl in ipairs(Players:GetPlayers()) do
        local pr = pl ~= LP and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
        if pr then
            local to = flat(from, pr.Position)
            local d = to.Magnitude
            if d > 0.1 and d < math.min(OPT.dodgeRadius, 12) and to.Unit:Dot(dir) > 0.7 then return true end
        end
    end
    local params = rayParams()
    local right = Vector3.new(-dir.Z, 0, dir.X)
    for _,off in ipairs({-2.5, 0, 2.5}) do
        for _,y in ipairs({0, 2.5}) do
            local hit = WS:Raycast(from + right*off + Vector3.new(0,y,0), dir*len, params)
            if hit and hit.Normal.Y < 0.6 then return true end
        end
    end
    return false
end

-- arah belok kalau depan terhalang; kalau semua terhalang tetap lurus
local function steer(from, dir)
    if not blockedAhead(from, dir, 9) then return nil end
    for _,deg in ipairs({35, -35, 65, -65, 90, -90}) do
        local d = rotate(dir, deg)
        if not blockedAhead(from, d, 8) then return d end
    end
    return nil
end

local function computePath(from, to)
    local tries = { {3, false}, {2, false}, {2, true} }
    for _,t in ipairs(tries) do
        local path = PFS:CreatePath({AgentRadius=t[1], AgentHeight=6,
            AgentCanJump=t[2], AgentCanClimb=false, WaypointSpacing=6})
        local ok = pcall(function() path:ComputeAsync(from, to) end)
        if ok and path.Status == Enum.PathStatus.Success then
            local list, jumps = {}, {}
            for i,w in ipairs(path:GetWaypoints()) do
                list[i] = w.Position
                if w.Action == Enum.PathWaypointAction.Jump then jumps[i] = true end
            end
            return list, jumps
        end
    end
    return {to}, {}
end

local function navigate(target, timeout, keep, reach)
    if not target then return false end
    reach = reach or 5
    WALK_ID = WALK_ID + 1
    local id, t0 = WALK_ID, os.clock()
    local wps, idx, made, jumps = nil, 1, 0, {}
    local stucks = 0
    local mark, markT, stage = nil, os.clock(), 0
    while alive and WALK_ID == id and os.clock() - t0 < (timeout or 40) do
        if keep and not keep() then return false end
        local _,h,r = parts()
        if not h then return false end
        local pos = r.Position
        if flat(pos, target).Magnitude <= reach then return true end
        if not wps or idx > #wps or (os.clock() - made > 3 and flat(pos, wps[idx]).Magnitude > math.max(40, h.WalkSpeed)) then
            wps, jumps = computePath(pos, target)
            idx, made = 1, os.clock()
            mark, markT = pos, os.clock()
        end
        -- lewati titik yang sudah dekat / sudah terlewat karena tergeser
        local look = math.clamp(h.WalkSpeed*0.2, 4, 12)
        while idx < #wps and (flat(pos, wps[idx]).Magnitude <= look
              or flat(pos, wps[idx+1]).Magnitude < flat(wps[idx], wps[idx+1]).Magnitude) do
            idx = idx + 1
            if jumps[idx] then h.Jump = true end
        end
        local goal = wps[idx]
        local f = flat(pos, goal)
        local dir = f.Magnitude > 0.1 and f.Unit or Vector3.new(1,0,0)
        local j = idx
        while j < #wps and not jumps[j] and not jumps[j+1] do
            local n = flat(pos, wps[j+1])
            if n.Magnitude < 0.1 or n.Unit:Dot(dir) < 0.985 then break end
            j = j + 1
        end
        goal = wps[j]
        if j == #wps and flat(goal, target).Magnitude <= reach + 4 then goal = target end
        local turn = OPT.carryDodge and (returning or selfCarrying()) and f.Magnitude > 7 and steer(pos, dir)
        if turn then h:MoveTo(pos + turn*10) else h:MoveTo(goal) end

        mark = mark or pos
        if os.clock() - markT >= 0.7 then
            local moved = flat(mark, pos).Magnitude
            if moved < 2 then
                stage = stage + 1
                stucks = stucks + 1
                if stucks >= 8 then break end
                local sg = stage % 2 == 1 and 1 or -1
                local angle = stage <= 2 and 90 or 145
                if stage >= 3 then h.Jump = true end
                h:MoveTo(pos + rotate(dir, angle*sg)*10)
                task.wait(stage <= 2 and 0.5 or 0.8)
                wps = nil -- hitung ulang dari posisi baru
                if stage >= 6 then stage = 0 end
            elseif moved > 5 then
                stage = 0
            end
            local _,_,r2 = parts()
            mark, markT = r2 and r2.Position, os.clock()
        end
        task.wait(0.1)
    end
    local _,_,r = parts()
    return r ~= nil and flat(r.Position, target).Magnitude <= reach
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
    calmHands()
    if #ROUTE >= 3 then
        local i, di = nearestIndex(r.Position)
        local j, dj = nearestIndex(target)
        if di < 60 and dj < 80 and math.abs(i-j) >= 2 then
            for k = i, j, (j > i and 1 or -1) do
                if keep and not keep() then return false end
                navigate(ROUTE[k], 8, keep, 6)
            end
        end
    end
    local ok = navigate(target, 120, keep, reach)
    if not ok and (not keep or keep()) and not selfCarrying() then
        say("Mentok, pindah pakai tombol Farm", 8)
        if pressFarm() then task.wait(2); ok = navigate(target, 60, keep, reach) end
    end
    return ok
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
    for _,o in ipairs(gf:GetChildren()) do
        local cf = cfOf(o)
        if cf and (badDrop[o] or 0) < os.clock() and (cf.Position - center).Magnitude <= radius then
            out[#out+1] = {model=o, pos=cf.Position, v=info(o), dist=(cf.Position-center).Magnitude}
        end
    end
    table.sort(out, function(a,b)
        if better(a.v, b.v) then return true end
        if better(b.v, a.v) then return false end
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
    lastFruit = label(f.v)
    ignoreUntil = 0
    calmHands()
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

-- tunggu buah milik pohon target muncul, lalu ambil yang paling bagus di sekitar
local function collectBest(center, keep, want)
    local deadline, first = os.clock() + 6, nil
    while keep() and os.clock() < deadline do
        local list, found = scanFruits(center, OPT.collectRadius), false
        for _,f in ipairs(list) do
            if not want or same(f.v, want) then found = true break end
        end
        if found then break end
        if #list > 0 then deadline = math.min(deadline, (first or os.clock()) + 1); first = first or os.clock() end
        task.wait(0.1)
    end
    local any = false
    for _=1,4 do
        if selfCarrying() then return true, true end
        if not keep() then break end
        local list = scanFruits(center, OPT.collectRadius)
        lastFruitCount = #list
        local choice = list[1]
        if not choice then break end
        -- nilai sama: utamakan buah dari pohon yang baru ditebang
        for _,f in ipairs(list) do
            if want and same(f.v, want) and not better(choice.v, f.v) then choice = f break end
        end
        any = true
        farmState = "AMBIL"
        if pickUp(choice, keep) then return true, true end
    end
    return selfCarrying(), any
end

-- ============ ZONA & POHON ============
local catalog, blacklist = {}, {}
local MEMORY_SECS = 180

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
    if not tree or not tree.Parent then return false end
    local hf = tree:FindFirstChild("HangingFruit")
    return hf ~= nil and (hf:GetAttribute("XP") ~= nil or #hf:GetChildren() > 0)
end

-- baca pohon satu zona; false kalau zonanya belum dimuat game
local function readZone(z, zone)
    local folder = zone and zone:FindFirstChild("Trees")
    if not folder then return false end
    local list, sum, n = {}, Vector3.new(), 0
    for _,tree in ipairs(folder:GetChildren()) do
        local cf = tree:FindFirstChildWhichIsA("BasePart", true) and cfOf(tree)
        if cf then
            sum, n = sum + cf.Position, n + 1
            if grown(tree) then
                list[#list+1] = {tree=tree, pos=cf.Position, v=info(tree.HangingFruit), z=z}
            end
        end
    end
    if n == 0 then return false end
    ZONE_POS[z] = sum / n
    catalog[z] = {t=os.clock(), list=list}
    return true
end

-- zona berjajar, jadi posisi zona yang belum dimuat bisa diperkirakan
local function zonePos(z)
    if ZONE_POS[z] then return ZONE_POS[z] end
    local lo, hi
    for k in pairs(ZONE_POS) do
        if not lo or k < lo then lo = k end
        if not hi or k > hi then hi = k end
    end
    if not lo or lo == hi then return nil end
    local step = (ZONE_POS[hi] - ZONE_POS[lo]) / (hi - lo)
    local base = z > hi and hi or lo
    return ZONE_POS[base] + step * (z - base)
end

local function zoneRange(a, b)
    if not OPT.strictZone then return 1, 28 end
    if a > b then a, b = b, a end
    return a, b
end

-- periksa semua zona di rentang; hasil: zona tertinggi yang belum diketahui
local function survey(zs, ze, keep)
    local map = zoneMap()
    for z = zs, ze do readZone(z, map[z]) end
    local stale, waiting = {}, 0
    for z = ze, zs, -1 do
        local c, pos = catalog[z], zonePos(z)
        if map[z] and pos and (not c or os.clock() - c.t > 60) then
            stale[#stale+1] = z
            waiting = waiting + 1
            task.spawn(function()
                pcall(function() LP:RequestStreamAroundAsync(pos, 1.5) end)
                readZone(z, map[z])
                waiting = waiting - 1
            end)
        end
    end
    local limit = os.clock() + 2
    while waiting > 0 and os.clock() < limit and keep() do task.wait(0.1) end
    for _,z in ipairs(stale) do
        local c = catalog[z]
        if not c or os.clock() - c.t > MEMORY_SECS then return z end
    end
    return nil
end

local function ranked(zs, ze)
    local out, zones = {}, 0
    for z = zs, ze do
        local c = catalog[z]
        if c and os.clock() - c.t <= MEMORY_SECS then
            zones = zones + 1
            for _,e in ipairs(c.list) do
                if (blacklist[e.tree] or 0) < os.clock() then out[#out+1] = e end
            end
        end
    end
    table.sort(out, function(a,b) return better(a.v, b.v) end)
    scanInfo = "zona terbaca:"..zones.."/"..(ze-zs+1).." pohon:"..#out
    return out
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
    while keep() and os.clock() - t0 < 45 and grown(tree) and not selfCarrying() do
        local _,_,rr = parts()
        if not rr then break end
        if flat(rr.Position, anchor).Magnitude > 13 then navigate(pts[1], 8, keep, 5) end
        swingAxe()
        progress()
        task.wait(rand(0.45, 0.8))
    end
    calmHands()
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
    for i=1,8 do
        if not keep() then return false end
        local _,h,r = parts()
        if not r then return false end
        pcall(fireDepositPrompts, r.Position, 16)
        task.wait(0.5)
        -- buah bisa jadi Tool di tangan setelah disetor; sama seperti menekan kapak manual
        if i >= 2 then h:UnequipTools(); task.wait(0.4) end
        if not selfCarrying() then break end
        if i == 3 or i == 6 then
            h:MoveTo(FINISH_POS + Vector3.new(i == 3 and 5 or -5, 0, 0))
            task.wait(0.7)
            h:MoveTo(FINISH_POS)
            task.wait(0.7)
        end
    end
    if selfCarrying() then
        ignoreUntil, carrying = os.clock() + 30, false
        say("Setor tidak terdeteksi, lanjut training", 8)
    end
    progress(); lastDeposit, recoveries = os.clock(), 0
    return true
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

local pending, lastGoFarm = nil, -99
local visits = {}
local targetText = "-"

-- baca hitungan "New trees in m:ss"; kalau melompat naik berarti pohon baru
task.spawn(function()
    local timer, last = nil, nil
    local function secs(l)
        local m, sc = l.Text:match("New trees in%D*(%d+):(%d+)")
        return m and (tonumber(m)*60 + tonumber(sc))
    end
    while alive do
        if not timer or not timer.Parent then
            local pg = LP:FindFirstChildOfClass("PlayerGui")
            for _,d in ipairs(pg and pg:GetDescendants() or {}) do
                if d:IsA("TextLabel") and secs(d) then timer = d break end
            end
        end
        local now = timer and secs(timer)
        if now and last and now > last + 5 then
            catalog, visits, blacklist = {}, {}, {}
            say("Pohon baru muncul, cek ulang zona")
        end
        last = now or last
        task.wait(1)
    end
end)

-- tentukan target: lengkapi dulu info zona, baru pilih yang terbaik
local function chooseTree(a, b, keep)
    local zs, ze = zoneRange(a, b)
    farmState = "SURVEI"
    local unknown = survey(zs, ze, keep)
    if not keep() then return nil end
    local top = ranked(zs, ze)[1]
    if unknown and (visits[unknown] or 0) < os.clock()
       and (not top or (top.v.mut == "Normal" and unknown > top.z)) then
        farmState = "CEK_ZONA_"..unknown
        visits[unknown] = os.clock() + 120
        travel(zonePos(unknown), keep, 20)
        survey(zs, ze, keep)
        return nil
    end
    local best = ranked(zs, ze)[1]
    if not best then
        local _,_,r = parts()
        if r and os.clock() - lastGoFarm > 20 and not selfCarrying() then
            lastGoFarm = os.clock()
            if pressFarm() then task.wait(2) end
        end
        return nil
    end
    targetText = "Z"..best.z.." "..label(best.v)
    -- datangi dulu, lalu pastikan pohonnya masih sama
    local _,_,r = parts()
    if r and flat(r.Position, best.pos).Magnitude > 50 then
        farmState = "KE_TARGET"
        if not travel(best.pos, keep, 25) then return nil end
    end
    readZone(best.z, zoneMap()[best.z])
    for _,e in ipairs(catalog[best.z] and catalog[best.z].list or {}) do
        if flat(e.pos, best.pos).Magnitude < 4 and same(e.v, best.v) then return e end
    end
    return nil -- sudah ditebang orang / berganti, pilih ulang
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
    if selfCarrying() then bringHome(keep) task.wait(0.5) return end
    if pending then
        pending.tries = pending.tries + 1
        local got, any = collectBest(pending.pos, keep, pending.want)
        if got then bringHome(keep) elseif not any or pending.tries >= 2 then pending = nil end
        return
    end
    local e = chooseTree(OPT.farmStart, OPT.farmEnd, keep)
    if not e then task.wait(0.5) return end
    currentTreeName, farmState = e.tree.Name, "TEBANG"
    local chopped, anchor = chopTree(e.tree, keep)
    if not keep() or not parts() then return end
    if not chopped then
        blacklist[e.tree] = os.clock() + 60
        return
    end
    catalog[e.z] = nil
    readZone(e.z, zoneMap()[e.z])
    farmState = "TUNGGU_BUAH"
    local got, any = collectBest(anchor, keep, e.v)
    if got then bringHome(keep)
    elseif any then pending = {pos=anchor, want=e.v, tries=0}
    else say("Pohon habis ditebang tapi buah tidak terlihat") end
end

local function chopStep(keep)
    if OPT.autoFarm then task.wait(1) return end
    local e = chooseTree(OPT.chopStart, OPT.chopEnd, keep)
    if not e then task.wait(1) return end
    currentTreeName, farmState = e.tree.Name, "TEBANG"
    if not chopTree(e.tree, keep) then blacklist[e.tree] = os.clock() + 60 end
    catalog[e.z] = nil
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
    pending = nil
    returning = false
    blacklist, badDrop, catalog, visits = {}, {}, {}, {}
    progress()
    say("Macet terdeteksi, ulang dari awal ("..recoveries..")")
    if recoveries >= 2 and not selfCarrying() then lastGoFarm = os.clock(); pressFarm() end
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
local header = mk("TextLabel", {Size=UDim2.new(1,-40,0,32), BackgroundTransparency=1, Text="  YantoHub v18",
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
local status = mk("TextLabel", {Position=UDim2.new(0,8,0,34), Size=UDim2.new(1,-16,0,84),
    BackgroundColor3=C.panel, Font=Enum.Font.Code, TextSize=10, TextColor3=C.text, TextWrapped=true,
    Text="", TextXAlignment=Enum.TextXAlignment.Left}, main)

local pages = {}
for i,n in ipairs({"Farm","Set","Misc"}) do
    local tab = smallBtn({Position=UDim2.new(0,8+(i-1)*96,0,122), Size=UDim2.fromOffset(92,26), Text=n}, main)
    local page = mk("ScrollingFrame", {Position=UDim2.new(0,8,0,154), Size=UDim2.new(1,-16,1,-160),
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
addToggle("Farm", "Mutasi didahulukan", "mutationFirst")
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
        add(i..". "..label(f.v))
        if i <= 2 then describe(f.model, add, 1) end
    end
    add("-- PROMPT DEKAT")
    for p in pairs(prompts) do
        local at = p:IsDescendantOf(WS) and promptPos(p)
        if at and (at - r.Position).Magnitude < 30 then add(p:GetFullName().." | "..p.ActionText) end
    end
    add("-- TARGET TERATAS")
    local zs, ze = zoneRange(OPT.farmStart, OPT.farmEnd)
    for i,e in ipairs(ranked(zs, ze)) do
        if i > 10 then break end
        add(i..". Z"..e.z.." "..label(e.v))
    end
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
        status.Text = string.format(" State: %s\n %s\n Target: "..targetText.."\n Pohon: %s | Carry: %s | Buah: %d\n Ambil: %s\n Finish: %s | Train: %s | Rute: %d\n %s",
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
say("v18 siap. Cek zona & SET FINISH dulu", 10)
