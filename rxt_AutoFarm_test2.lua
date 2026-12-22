-- ValenHub Auto Farm v1.1
-- Fixes:
-- 1) Supports SlashWall instances that are Models as well as BaseParts.
-- 2) Does not permanently disable Auto Loot when the backpack is full.
-- 3) Uses a retry timeout for loot requests instead of leaving loot stuck in Pending.
-- 4) Rechecks character, blade, walls and loot every Heartbeat.
-- Uses the supplied ZyronX UI library.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer
local Library = loadstring(game:HttpGetAsync("https://pastefy.app/PcHrq47J/raw"))()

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
    Rarities = {
        Common = true, Uncommon = true, Rare = true, Epic = true,
        Legendary = true, Mythic = true,
    },
    MaxDistance = tonumber(Config.Range) or 18,
    SlashDelay = math.max(tonumber(Config.Cooldown) or 0.25, 0.12),
    LootDelay = 0.30,
    LootRetry = 2.5,
    LastSlash = 0,
    LastLoot = 0,
    LastStatus = 0,
    PendingLoot = {},
    Connections = {},
    LastReason = "Idle",
}

local function notify(title, desc, kind)
    pcall(function()
        Library:Notify({Title = title, Desc = desc, Be = kind or "Info", Duration = 4})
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
    return tool ~= nil and tool:GetAttribute("SlashBlade") == true
end

local function getGoldenState(wall)
    local current = wall
    while current and current ~= workspace do
        local value = current:GetAttribute("GoldenCave")
        if value ~= nil then return value == true end
        current = current.Parent
    end
    return LocalPlayer:GetAttribute("SlashGoldenCaveIn") == true
end

local function wallAllowed(wall)
    local golden = getGoldenState(wall)
    if State.CaveMode == "Golden Cave" then
        return golden and LocalPlayer:GetAttribute("SlashGoldenCaveIn") == true
    elseif State.CaveMode == "Normal Cave" then
        return not golden and LocalPlayer:GetAttribute("SlashGoldenCaveIn") ~= true
    end
    return true
end

local function findTargetWall(root)
    local best, bestDistance = nil, State.MaxDistance
    for _, wall in ipairs(CollectionService:GetTagged("SlashWall")) do
        if (wall:IsA("BasePart") or wall:IsA("Model"))
            and wall:IsDescendantOf(workspace)
            and WallUtil.isWall(wall)
            and wallAllowed(wall)
            and not WallUtil.isGoneFor(wall, LocalPlayer)
            and not WallUtil.isBroken(wall) then

            local ok, _, distance = pcall(WallUtil.closestPoint, wall, root.Position)
            if ok and type(distance) == "number" and distance <= bestDistance then
                local health = WallUtil.healthFor(wall, LocalPlayer)
                if type(health) == "number" and health > 0 then
                    best, bestDistance = wall, distance
                end
            end
        end
    end
    return best
end

local function autoSlash(now)
    if not State.AutoSlash or now - State.LastSlash < State.SlashDelay then return end
    local character, _, root = getCharacter()
    if not character then State.LastReason = "Waiting for character"; return end
    if not hasBlade(character) then State.LastReason = "Equip a SlashBlade"; return end

    local wall = findTargetWall(root)
    if not wall then
        State.LastReason = State.CaveMode == "Golden Cave"
            and "No Golden Cave wall in range (enter Golden Cave)"
            or "No valid SlashWall in range"
        return
    end

    State.LastSlash = now
    local ok, err = pcall(function()
        SlashRequest:FireServer({wall = wall})
    end)
    if ok then
        State.LastReason = "Attacking: " .. wall.Name
    else
        State.LastReason = "Slash error: " .. tostring(err)
        warn("[ValenHub] Slash request failed:", err)
    end
end

local function getLootPart(loot)
    local base = loot:FindFirstChild("LootBase")
    if base and base:IsA("BasePart") then return base end
    if loot:IsA("Model") then
        return loot.PrimaryPart or loot:FindFirstChildWhichIsA("BasePart", true)
    elseif loot:IsA("BasePart") then
        return loot
    end
    return nil
end

local function isRaritySelected(rarity)
    return State.Rarities[tostring(rarity)] == true
end

local function bagIsFull()
    return LocalPlayer:GetAttribute("OpenSeaBackpackFull") == true
end

local function cleanupPending(now)
    for id, requestedAt in pairs(State.PendingLoot) do
        if now - requestedAt >= State.LootRetry then
            State.PendingLoot[id] = nil
        end
    end
end

local function autoLoot(now)
    if not State.AutoLoot or now - State.LastLoot < State.LootDelay then return end
    if bagIsFull() then
        State.LastReason = "Backpack full — Auto Loot paused until space is available"
        return
    end

    local _, _, root = getCharacter()
    if not root then return end

    cleanupPending(now)
    local maxDistance = tonumber(LootRoot:GetAttribute("PickupDistance")) or 9

    for _, loot in ipairs(LootSpawned:GetChildren()) do
        local lootId = loot:GetAttribute("LocalLootId")
        local rarity = loot:GetAttribute("Rarity")
        local part = getLootPart(loot)

        if type(lootId) == "number"
            and part
            and isRaritySelected(rarity)
            and loot:GetAttribute("Pending") ~= true
            and State.PendingLoot[lootId] == nil then

            local distance = (part.Position - root.Position).Magnitude
            if distance <= maxDistance then
                State.LastLoot = now
                State.PendingLoot[lootId] = now
                State.LastReason = "Picking up " .. tostring(rarity) .. " loot"
                local ok, err = pcall(function()
                    LootRequest:FireServer("pickup", lootId)
                end)
                if not ok then
                    State.PendingLoot[lootId] = nil
                    warn("[ValenHub] Loot request failed:", err)
                end
                return
            end
        end
    end
end

local Window = Library:CreateWindow({
    Title = "ValenHub",
    Subtitle = "Auto Cave Farming v1.1",
    SphereText = true,
    SphereWords = "ValenHub",
})

local MainTab = Window:CreateTab("Farm", true)
local MainPage = MainTab:CreatePage("Cave Automation")
local CaveSection = MainPage:CreateSection("Cave Settings")

CaveSection:AddDropdown("Cave Mode", {"Normal Cave", "Golden Cave", "Both"}, false, function(value)
    if type(value) == "string" then
        State.CaveMode = value
        State.LastReason = "Mode: " .. value
    end
end, {Default = "Both"})

CaveSection:AddMultiSelectDropdown("Loot Rarity", {
    "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Divine"
}, 8, function(values)
    local selected = {}
    if type(values) == "table" then
        -- Support both array-style and dictionary-style callback payloads.
        for key, value in pairs(values) do
            if type(key) == "number" and type(value) == "string" then
                selected[value] = true
            elseif type(key) == "string" and value == true then
                selected[key] = true
            end
        end
    end
    State.Rarities = selected
    -- Releasing pending IDs lets newly selected rarities be picked immediately.
    table.clear(State.PendingLoot)
end, {Default = true, ["Default Options"] = {"Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic"}})

CaveSection:AddToggle("Auto Slash", true, function(value)
    State.AutoSlash = value == true
end)

CaveSection:AddToggle("Auto Loot", true, function(value)
    State.AutoLoot = value == true
    if State.AutoLoot then
        table.clear(State.PendingLoot)
        State.LastLoot = 0
    end
end)

CaveSection:AddSlider("Slash Interval (ms)", 120, 1200, math.floor(State.SlashDelay * 1000), function(value)
    State.SlashDelay = math.max((tonumber(value) or 250) / 1000, 0.12)
end, {Step = 10})

CaveSection:AddSlider("Loot Interval (ms)", 200, 2000, math.floor(State.LootDelay * 1000), function(value)
    State.LootDelay = math.max((tonumber(value) or 300) / 1000, 0.20)
end, {Step = 50})

local ControlSection = MainPage:CreateSection("Control")
ControlSection:AddButton("Start Auto Farm", function()
    State.Running = true
    State.LastSlash = 0
    State.LastLoot = 0
    State.LastReason = "Starting"
    notify("ValenHub", "Auto Farm started — " .. State.CaveMode, "Success")
end)

ControlSection:AddButton("Stop Auto Farm", function()
    State.Running = false
    State.LastReason = "Stopped"
    notify("ValenHub", "Auto Farm stopped.", "Warning")
end)

local StatusTab = Window:CreateTab("Status", false)
local StatusPage = StatusTab:CreatePage("Live Status")
local StatusSection = StatusPage:CreateSection("Game State")
StatusSection:AddIndicator("Running", false, function()
    return State.Running and "ON" or "OFF"
end)
StatusSection:AddIndicator("Backpack", false, function()
    return bagIsFull() and "FULL" or "SPACE AVAILABLE"
end)
StatusSection:AddIndicator("Golden Cave", false, function()
    return LocalPlayer:GetAttribute("SlashGoldenCaveIn") == true and "INSIDE" or "OUTSIDE"
end)
StatusSection:AddIndicator("Last Action", false, function()
    return State.LastReason
end)

table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running then return end
    local now = os.clock()

    -- Do not turn Auto Loot off when the backpack fills. It resumes automatically
    -- as soon as the game changes OpenSeaBackpackFull back to false.
    if bagIsFull() then
        cleanupPending(now)
        if now - State.LastStatus >= 4 then
            State.LastStatus = now
            State.LastReason = "Backpack full — waiting for free space"
        end
        return
    end

    autoSlash(now)
    autoLoot(now)
end))

table.insert(State.Connections, LocalPlayer.CharacterAdded:Connect(function()
    task.wait(1)
    if State.Running then
        State.LastSlash = 0
        State.LastLoot = 0
        table.clear(State.PendingLoot)
        notify("ValenHub", "Character ready — automation resumed.", "Info")
    end
end))

notify("ValenHub", "Loaded v1.1. Equip your blade, select rarities and press Start Auto Farm.", "Success")
