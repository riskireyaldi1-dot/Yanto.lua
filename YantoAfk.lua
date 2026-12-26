--[[
============================================================
  YantoAfk Monitor — Pot Training, Egg/Mutasi, Spawn Buah
  - Baca UI lokal saja (tidak kirim remote ke server game)
  - Webhook Discord
  - Interval aman: 10 detik scan, 60 detik report
============================================================
]]

if getgenv and getgenv().__YantoMonitorLoaded then
    warn("[YantoAfk] Script sudah berjalan.")
    return
end
if getgenv then getgenv().__YantoMonitorLoaded = true end

local Players     = game:GetService("Players")
local Lighting    = game:GetService("Lighting")
local Http        = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local env  = getgenv and getgenv() or _G
local send = env.send
          or (syn and syn.request)
          or (http and http.request)
          or (fluxus and fluxus.request)
          or request
          or http_request

local CONFIG = {
    -- Disarankan tetap lewat getgenv().WEBHOOK, jangan hardcode di GitHub
    WEBHOOK = env.WEBHOOK or "https://discord.com/api/webhooks/1515969991545983128/ofYuVqVQu88uInU0JtyC2xVBLezk2r17yFm_9a-hbgIcrOhBI35OL6jixWEo2xV5WwtI",

    INTERVAL_SCAN   = 10,
    INTERVAL_REPORT = 60,
    REPORT_STRENGTH = true,
}

-- ============================================================
-- FPS ringan
-- ============================================================
pcall(function()
    Lighting.GlobalShadows = false
    Lighting.FogEnd = 9e9
    for _, v in ipairs(Lighting:GetChildren()) do
        if v:IsA("PostEffect") or v:IsA("Atmosphere") then
            v.Enabled = false
        end
    end
end)

-- ============================================================
-- Webhook sender
-- ============================================================
local function kirimEmbed(title, desc, color)
    if not CONFIG.WEBHOOK or CONFIG.WEBHOOK == "" then
        warn("[YantoAfk] WEBHOOK belum diset.")
        return
    end
    if not send then
        warn("[YantoAfk] Executor tidak punya fungsi request.")
        return
    end

    local payload = {
        embeds = {{
            title = title,
            description = desc,
            color = color or 0x00AAFF,
            footer = { text = "YantoAfk Monitor | " .. LocalPlayer.Name },
            timestamp = DateTime.now():ToIsoDate()
        }}
    }

    local ok, err = pcall(function()
        send({
            Url     = CONFIG.WEBHOOK,
            Method  = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body    = Http:JSONEncode(payload)
        })
    end)

    if not ok then
        warn("[YantoAfk] Kirim webhook gagal: " .. tostring(err))
    end
end

-- ============================================================
-- Scan teks UI lokal
-- ============================================================
local function kumpulkanTeks()
    local list = {}

    local function scan(root)
        if not root then return end
        local ok = pcall(function()
            for _, d in ipairs(root:GetDescendants()) do
                local ok2, isText = pcall(function()
                    return d:IsA("TextLabel")
                        or d:IsA("TextButton")
                        or d:IsA("TextBox")
                end)
                if ok2 and isText then
                    local txt = d.Text
                    if d.Visible ~= false and txt and #txt > 0 then
                        table.insert(list, txt)
                    end
                end
            end
        end)
        if not ok then return end
    end

    pcall(scan, workspace)
    pcall(scan, LocalPlayer:FindFirstChild("PlayerGui"))
    return list
end

local function cariTeks(list, ...)
    local keys = {...}
    for _, txt in ipairs(list) do
        local low = string.lower(txt)
        for _, k in ipairs(keys) do
            if string.find(low, string.lower(k), 1, true) then
                return txt
            end
        end
    end
    return nil
end

-- ============================================================
-- Parser
-- ============================================================
local function bacaPot(list)
    local level = cariTeks(list, "> Lv", "Training Lv")
    local swing = cariTeks(list, "Strength / swing", "Strength/swing")
    local cost  = cariTeks(list, "$350K", "$")
    local str   = cariTeks(list, "Strength")

    if not level then
        for i, txt in ipairs(list) do
            if string.find(string.lower(txt), "training", 1, true) then
                level = level or list[i + 1]
                swing = swing or list[i + 2]
                cost  = cost  or list[i + 3]
                break
            end
        end
    end

    return {
        level = level or "-",
        swing = swing or "-",
        cost  = cost  or "-",
        str   = str   or "-",
    }
end

local function bacaEgg(list)
    return {
        name = cariTeks(list, "Egg") or "-",
        xp   = cariTeks(list, "XP")  or "-",
        mut  = cariTeks(list, "Mutations") or "-",
    }
end

local function bacaTree(list)
    return {
        timer    = cariTeks(list, "New trees in") or "-",
        progress = cariTeks(list, "500/500", "/500") or "-",
        quest    = cariTeks(list, "Feed a Banana", "Zone 2", "Quest") or "-",
    }
end

local function bacaBuah(list)
    return {
        buah = cariTeks(list, "Banana", "Apple", "Orange", "Grape", "Melon", "Fruit") or "-",
        xp   = cariTeks(list, "XP") or "-",
        hint = cariTeks(list, "incubator", "Bring it") or "-",
    }
end

local function bacaGarden(list)
    return {
        garden = cariTeks(list, "Unlock Garden", "Mutation Garden") or "-",
        fert   = cariTeks(list, "Fertilizer") or "-",
    }
end

-- ============================================================
-- State diff
-- ============================================================
local state = {
    pot = "", egg = "", tree = "", buah = "", garden = ""
}

local function kirimPerubahan()
    local list   = kumpulkanTeks()
    local pot    = bacaPot(list)
    local egg    = bacaEgg(list)
    local tree   = bacaTree(list)
    local buah   = bacaBuah(list)
    local garden = bacaGarden(list)

    local potKey = table.concat({pot.level, pot.swing, pot.cost, pot.str}, "|")
    if potKey ~= state.pot and pot.level ~= "-" then
        state.pot = potKey
        kirimEmbed(
            "🪵 Cek Pot Training",
            string.format(
                "**Level Pot:** %s\n**Strength/swing:** %s\n**Biaya:** %s\n**Total Strength:** %s",
                pot.level, pot.swing, pot.cost, pot.str
            ),
            0xF39C12
        )
    end

    local eggKey = table.concat({egg.name, egg.xp, egg.mut}, "|")
    if eggKey ~= state.egg and egg.name ~= "-" then
        state.egg = eggKey
        kirimEmbed(
            "🥚 Status Egg / Mutasi",
            string.format(
                "**Egg:** %s\n**XP:** %s\n**Mutations:** %s",
                egg.name, egg.xp, egg.mut
            ),
            0x9B59B6
        )
    end

    local treeKey = table.concat({tree.timer, tree.progress, tree.quest}, "|")
    if treeKey ~= state.tree and tree.timer ~= "-" then
        state.tree = treeKey
        kirimEmbed(
            "🌳 Timer / Spawn Pohon",
            string.format(
                "**Timer:** %s\n**Progress:** %s\n**Quest:** %s",
                tree.timer, tree.progress, tree.quest
            ),
            0x2ECC71
        )
    end

    local buahKey = table.concat({buah.buah, buah.xp, buah.hint}, "|")
    if buahKey ~= state.buah and buah.buah ~= "-" then
        state.buah = buahKey
        kirimEmbed(
            "🍌 Buah Muncul / Siap Dibawa",
            string.format(
                "**Buah:** %s\n**XP:** %s\n**Info:** %s",
                buah.buah, buah.xp, buah.hint
            ),
            0x3498DB
        )
    end

    local gardenKey = table.concat({garden.garden, garden.fert}, "|")
    if gardenKey ~= state.garden and garden.garden ~= "-" then
        state.garden = gardenKey
        kirimEmbed(
            "🌱 Garden / Fertilizer",
            string.format(
                "**Garden:** %s\n**Fertilizer:** %s",
                garden.garden, garden.fert
            ),
            0x1ABC9C
        )
    end
end

-- ============================================================
-- Loop
-- ============================================================
task.spawn(function()
    task.wait(8)
    kirimEmbed(
        "✅ YantoAfk Monitor Aktif",
        string.format(
            "**Player:** %s\n**Scan Interval:** %ds\n**Report Interval:** %ds",
            LocalPlayer.Name,
            CONFIG.INTERVAL_SCAN,
            CONFIG.INTERVAL_REPORT
        ),
        0x00AAFF
    )

    while true do
        pcall(kirimPerubahan)
        task.wait(CONFIG.INTERVAL_SCAN)
    end
end)

if CONFIG.REPORT_STRENGTH then
    task.spawn(function()
        while true do
            task.wait(CONFIG.INTERVAL_REPORT)
            pcall(function()
                local list = kumpulkanTeks()
                local pot  = bacaPot(list)
                if pot.str ~= "-" then
                    kirimEmbed(
                        "📊 Report Strength",
                        "**Strength:** " .. pot.str,
                        0x00AAFF
                    )
                end
            end)
        end
    end)
end

print("[YantoAfk] Loaded.")
