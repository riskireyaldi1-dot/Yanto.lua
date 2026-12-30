-- YANTO AUDIT VIEWER (Arceus): audit tampil di kotak, salin manual
local LP   = game:GetService("Players").LocalPlayer
local RepS = game:GetService("ReplicatedStorage")

local function pendek(p)
    p = p:gsub("^game%.Players%." .. LP.Name .. "%.PlayerGui%.", "GUI:")
    p = p:gsub("^game%.ReplicatedStorage%.", "RS:")
    return p
end
local L, ada = {}, {}
local function tambah(s) if not ada[s] then ada[s]=true; L[#L+1]=s end end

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
pcall(function() setclipboard(teks) end) -- tetap coba clipboard

local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn = "YantoAudit", false
gui.Parent = (gethui and gethui()) or LP.PlayerGui

local frame = Instance.new("Frame")
frame.Size = UDim2.fromScale(0.9, 0.7)
frame.Position = UDim2.fromScale(0.05, 0.15)
frame.BackgroundColor3 = Color3.fromRGB(16, 26, 38)
frame.Parent = gui

local judul = Instance.new("TextLabel")
judul.Size = UDim2.new(1, -70, 0, 28)
judul.BackgroundTransparency = 1
judul.TextColor3 = Color3.fromRGB(57, 255, 136)
judul.TextSize = 13
judul.TextXAlignment = Enum.TextXAlignment.Left
judul.Text = "  AUDIT: tap kotak > tahan > Select All > Copy"
judul.Parent = frame

local tutup = Instance.new("TextButton")
tutup.Size = UDim2.fromOffset(60, 24)
tutup.Position = UDim2.new(1, -64, 0, 2)
tutup.BackgroundColor3 = Color3.fromRGB(120, 30, 30)
tutup.TextColor3 = Color3.new(1, 1, 1)
tutup.Text = "TUTUP"
tutup.Parent = frame
tutup.Activated:Connect(function() gui:Destroy() end)

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -8, 1, -36)
scroll.Position = UDim2.fromOffset(4, 32)
scroll.BackgroundTransparency = 1
scroll.ScrollBarThickness = 5
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new()
scroll.Parent = frame

local kotak = Instance.new("TextBox")
kotak.Size = UDim2.new(1, -8, 0, math.max(400, #L * 15))
kotak.Position = UDim2.fromOffset(4, 0)
kotak.BackgroundTransparency = 1
kotak.MultiLine = true
kotak.TextEditable = true
kotak.ClearTextOnFocus = false
kotak.TextXAlignment = Enum.TextXAlignment.Left
kotak.TextYAlignment = Enum.TextYAlignment.Top
kotak.TextColor3 = Color3.fromRGB(220, 230, 240)
kotak.TextSize = 12
kotak.Text = teks
kotak.Parent = scroll
print("[AUDIT] " .. #L .. " baris ditampilkan")
