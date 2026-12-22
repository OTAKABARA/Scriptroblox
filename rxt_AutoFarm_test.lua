-- ValenHub Auto Farm v1.0
-- Built against the supplied ValenHub client dump (PlaceId 78324589244070)
-- UI: supplied ZyronX UI Library. Client automation only; server remains authoritative.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer
local Library = loadstring(game:HttpGetAsync("https://pastefy.app/PcHrq47J/raw"))()

-- Optional username allow-list. Replace with your Roblox username(s).
Library.WhitelistedUsers = { LocalPlayer.Name }
if not table.find(Library.WhitelistedUsers, LocalPlayer.Name) then return end

local Shared = ReplicatedStorage:WaitForChild("SlashShared")
local Config = require(Shared:WaitForChild("Config"))
local WallUtil = require(Shared:WaitForChild("WallUtil"))
local SlashRequest = Shared:WaitForChild("Remotes"):WaitForChild("SlashRequest")
local LootRoot = workspace:WaitForChild("SlashLoot")
local LootSpawned = LootRoot:WaitForChild("Spawned")
local LootRequest = ReplicatedStorage:WaitForChild("SlashLocalLoot"):WaitForChild("Request")

local State = {
    Running = false,
    AutoSlash = true,
    AutoLoot = true,
    CaveMode = "Both",
    Rarities = { Common = true, Uncommon = true, Rare = true, Epic = true, Legendary = true, Mythic = true },
    MaxDistance = tonumber(Config.Range) or 18,
    SlashDelay = math.max(tonumber(Config.Cooldown) or 0.25, 0.12),
    LootDelay = 0.30,
    LastSlash = 0,
    LastLoot = 0,
    LastStatus = 0,
    Connections = {},
}

local function notify(title, desc, kind)
    pcall(function()
        Library:Notify({ Title = title, Desc = desc, Be = kind or "Info", Duration = 4 })
    end)
end

local function getCharacter()
    local character = LocalPlayer.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or humanoid.Health <= 0 or not root then return nil end
    return character, humanoid, root
end

local function hasBlade(character)
    local tool = character and character:FindFirstChildOfClass("Tool")
    return tool and tool:GetAttribute("SlashBlade") == true
end

local function isWallAllowed(wall)
    local golden = wall:GetAttribute("GoldenCave") == true
    if State.CaveMode == "Golden Cave" then return golden end
    if State.CaveMode == "Normal Cave" then return not golden end
    return true
end

local function findTargetWall(root)
    local best, bestDistance = nil, State.MaxDistance
    for _, wall in ipairs(CollectionService:GetTagged("SlashWall")) do
        if wall:IsA("BasePart") and wall:IsDescendantOf(workspace) and isWallAllowed(wall) then
            if not WallUtil.isGoneFor(wall, LocalPlayer) and not WallUtil.isBroken(wall) then
                local _, distance = WallUtil.closestPoint(wall, root.Position)
                if type(distance) == "number" and distance <= bestDistance then
                    local health = WallUtil.healthFor(wall, LocalPlayer)
                    if type(health) == "number" and health > 0 then
                        best, bestDistance = wall, distance
                    end
                end
            end
        end
    end
    return best
end

local function autoSlash(now)
    if not State.AutoSlash or now - State.LastSlash < State.SlashDelay then return end
    local character, _, root = getCharacter()
    if not character or not hasBlade(character) then return end
    local wall = findTargetWall(root)
    if not wall then return end

    -- Match the game's own SlashCombat packet: { wall = BasePart }.
    State.LastSlash = now
    local ok, err = pcall(function()
        SlashRequest:FireServer({ wall = wall })
    end)
    if not ok then warn("[ValenHub] Slash request failed:", err) end
end

local function getLootPart(model)
    local base = model:FindFirstChild("LootBase")
    if base and base:IsA("BasePart") then return base end
    if model:IsA("Model") then
        local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
        if part then return part end
    elseif model:IsA("BasePart") then
        return model
    end
    return nil
end

local function isRaritySelected(rarity)
    return State.Rarities[tostring(rarity)] == true
end

local function bagIsFull()
    -- This attribute is set by the game client when its backpack reaches capacity.
    return LocalPlayer:GetAttribute("OpenSeaBackpackFull") == true
end

local function autoLoot(now)
    if not State.AutoLoot or now - State.LastLoot < State.LootDelay then return end
    if bagIsFull() then return end
    local _, _, root = getCharacter()
    if not root then return end

    for _, loot in ipairs(LootSpawned:GetChildren()) do
        local lootId = loot:GetAttribute("LocalLootId")
        local rarity = loot:GetAttribute("Rarity")
        local part = getLootPart(loot)
        if type(lootId) == "number" and part and isRaritySelected(rarity)
            and loot:GetAttribute("Pending") ~= true then
            local maxDistance = tonumber(LootRoot:GetAttribute("PickupDistance")) or 9
            if (part.Position - root.Position).Magnitude <= maxDistance then
                State.LastLoot = now
                loot:SetAttribute("Pending", true)
                local ok, err = pcall(function()
                    -- Match SlashLocalLoot client: Request:FireServer("pickup", lootId).
                    LootRequest:FireServer("pickup", lootId)
                end)
                if not ok then
                    loot:SetAttribute("Pending", false)
                    warn("[ValenHub] Loot request failed:", err)
                end
                return -- one pickup per interval; avoids flooding the server
            end
        end
    end
end

local Window = Library:CreateWindow({
    Title = "ValenHub",
    Subtitle = "Auto Cave Farming",
    SphereText = true,
    SphereWords = "ValenHub",
})

local MainTab = Window:CreateTab("Farm", true)
local MainPage = MainTab:CreatePage("Cave Automation")
local CaveSection = MainPage:CreateSection("Cave Settings")

CaveSection:AddDropdown("Cave Mode", { "Normal Cave", "Golden Cave", "Both" }, false, function(value)
    if type(value) == "string" then State.CaveMode = value end
end, { Default = "Both" })

CaveSection:AddMultiSelectDropdown("Loot Rarity", {
    "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Divine"
}, 8, function(values)
    State.Rarities = {}
    if type(values) == "table" then
        for _, rarity in ipairs(values) do State.Rarities[rarity] = true end
    end
end, { Default = true, ["Default Options"] = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" } })

CaveSection:AddToggle("Auto Slash", true, function(value)
    State.AutoSlash = value == true
end)
CaveSection:AddToggle("Auto Loot", true, function(value)
    State.AutoLoot = value == true
end)
CaveSection:AddSlider("Slash Interval (ms)", 120, 1200, math.floor(State.SlashDelay * 1000), function(value)
    State.SlashDelay = math.max(value / 1000, 0.12)
end, { Step = 10 })
CaveSection:AddSlider("Loot Interval (ms)", 200, 2000, math.floor(State.LootDelay * 1000), function(value)
    State.LootDelay = math.max(value / 1000, 0.20)
end, { Step = 50 })

local ControlSection = MainPage:CreateSection("Control")
ControlSection:AddButton("Start Auto Farm", function()
    if State.Running then return end
    State.Running = true
    notify("ValenHub", "Auto Farm started — " .. State.CaveMode, "Success")
end)
ControlSection:AddButton("Stop Auto Farm", function()
    State.Running = false
    notify("ValenHub", "Auto Farm stopped.", "Warning")
end)

local StatusTab = Window:CreateTab("Status", false)
local StatusPage = StatusTab:CreatePage("Live Status")
local StatusSection = StatusPage:CreateSection("Game State")
StatusSection:AddIndicator("Running", false, function() return State.Running and "ON" or "OFF" end)
StatusSection:AddIndicator("Bag Full", false, function() return bagIsFull() and "FULL" or "OK" end)
StatusSection:AddIndicator("Golden Cave", false, function() return LocalPlayer:GetAttribute("SlashGoldenCaveIn") == true and "INSIDE" or "OUTSIDE" end)

-- Main loop: slow polling + server's own validation. No burst loops / no remote spam.
table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running then return end
    local now = os.clock()
    if bagIsFull() then
        State.AutoLoot = false
        if now - State.LastStatus > 4 then
            State.LastStatus = now
            notify("Backpack Full", "Auto Loot paused. Sell or clear your backpack, then re-enable Auto Loot.", "Warning")
        end
        autoSlash(now) -- may continue clearing walls; turn off Auto Slash if you want a full pause
        return
    end
    autoSlash(now)
    autoLoot(now)
end))

LocalPlayer.CharacterAdded:Connect(function()
    task.wait(1)
    if State.Running then notify("ValenHub", "Character respawned; automation resumed.", "Info") end
end)

notify("ValenHub", "Loaded. Select cave mode and press Start Auto Farm.", "Success")
