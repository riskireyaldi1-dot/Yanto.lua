-- YANTO AUDIT MINI: hasil audit -> clipboard (gak butuh file)
local LP   = game:GetService("Players").LocalPlayer
local RepS = game:GetService("ReplicatedStorage")

local function pendek(p)
    p = p:gsub("^game%.Players%." .. LP.Name .. "%.PlayerGui%.", "GUI:")
    p = p:gsub("^game%.ReplicatedStorage%.", "RS:")
    return p
end

local L, ada = {}, {}
local function tambah(s)
    if not ada[s] then ada[s] = true; L[#L + 1] = s end
end

tambah("== REMOTE ==")
for _, d in ipairs(RepS:GetDescendants()) do
    if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
        tambah((d:IsA("RemoteFunction") and "RF " or "RE ") .. pendek(d:GetFullName()))
    end
end

tambah("== TOMBOL ==")
for _, d in ipairs(LP.PlayerGui:GetDescendants()) do
    if d:IsA("TextButton") and d.Visible and d.Text ~= "" then
        tambah("BTN " .. pendek(d:GetFullName()) .. " | " .. d.Text)
    elseif d:IsA("ImageButton") and d.Visible then
        tambah("IMG " .. pendek(d:GetFullName()))
    elseif d:IsA("TextBox") then
        tambah("TB " .. pendek(d:GetFullName()) .. " | " .. (d.PlaceholderText or ""))
    end
end

local teks = table.concat(L, "\n")

-- coba semua API clipboard yang dikenal executor
local calon = {}
if setclipboard then calon[#calon + 1] = setclipboard end
if toclipboard then calon[#calon + 1] = toclipboard end
if Clipboard and Clipboard.set then
    calon[#calon + 1] = function(t) Clipboard.set(t) end
end
local ok = false
for _, f in ipairs(calon) do
    if pcall(f, teks) then ok = true; break end
end

-- bonus: tetap coba file & console, siapa tau berhasil
if writefile then pcall(writefile, "YANTO_AUDIT.txt", teks) end
print(teks)

warn(ok and "[AUDIT] TERSALIN! Tinggal paste ke chat."
       or "[AUDIT] clipboard gagal — buka console (F9) dan salin manual.")
