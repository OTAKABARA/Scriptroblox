--[[
    ValenHub - ZyronX UI
    PlaceId: 81312113503061

    Built from the supplied client dump:
      - AimStart -> LaunchRequest (gauge period = 2s, green width = 0.12)
      - HatchEgg(eggId[, 3])
      - SellPets({petUniqueIds})
      - PetsData JSON attribute: inv + eq
      - Pet metadata: ReplicatedStorage.Shared.Pets.LIST[pet.id].rarity

    Notes:
      * Auto Farm automates the launch gauge when the game raises AimStart.
        It does not force teleport/relaunch or bypass server-side game flow.
      * Bounce-ring automation is intentionally not enabled: the dump does
        not expose a stable client API for the ring's current index/timing.
      * Egg IDs below are the IDs supplied during this project; if the game
        rejects one, select another egg or update the list from live game data.
]]

if game.PlaceId ~= 81312113503061 then
    warn("[ValenHub] This script is intended for PlaceId 81312113503061.")
    return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local LaunchRequest = Remotes:WaitForChild("LaunchRequest")
local AimStart = Remotes:WaitForChild("AimStart")
local HatchEgg = Remotes:WaitForChild("HatchEgg")
local SellPets = Remotes:WaitForChild("SellPets")
local FlightStart = Remotes:WaitForChild("FlightStart")
local FlightResult = Remotes:WaitForChild("FlightResult")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local PetsModule
local okPets, petsResult = pcall(function()
    return require(Shared:WaitForChild("Pets"))
end)
if okPets then
    PetsModule = petsResult
else
    warn("[ValenHub] Could not load Shared.Pets; Auto Sell will remain inactive.")
end

local Library = loadstring(game:HttpGetAsync("https://pastefy.app/PcHrq47J/raw"))()

-- Optional whitelist. Leave empty to allow everyone.
Library.WhitelistedUsers = {}

local Window = Library:CreateWindow({
    Title = "ValenHub",
    Subtitle = "Flight Simulator Automation",
    SubtitleColor = Color3.fromRGB(150, 220, 190),
    Logo = "rbxassetid://82367817676382",
    LogoSize = 32,
    SphereText = false,
    SphereWords = "VH",
    SphereImage = "rbxassetid://82367817676382",
    SphereIconSize = 38,
    UITheme = "Default",
    PanelTheme = "Default",
    PanelSync = true,
    FpsPosition = "TopLeft",
})

Window:AddCredit("ValenHub", "https://pastefy.app/PcHrq47J")

local FarmTab = Window:CreateTab("Auto Farm", true, false)
local HatchTab = Window:CreateTab("Auto Hatch", false, false)
local SellTab = Window:CreateTab("Auto Sell", false, false)
local SettingsTab = Window:CreateTab("Settings", false, false)

local FarmPage = FarmTab:CreatePage("Flight")
local FarmSection = FarmPage:CreateSection("Launch Gauge")

local HatchPage = HatchTab:CreatePage("Eggs")
local HatchSection = HatchPage:CreateSection("Hatch Settings")

local SellPage = SellTab:CreatePage("Pet Rarity")
local SellSection = SellPage:CreateSection("Automatic Selling")
local ProtectSection = SellPage:CreateSection("Protection")

local SettingsPage = SettingsTab:CreatePage("General")
local SettingsSection = SettingsPage:CreateSection("Controls")

local State = {
    AutoFarm = false,
    AutoHatch = false,
    AutoSell = false,
    HatchBusy = false,
    SellBusy = false,
    FlightActive = false,
    SelectedEgg = "commun",
    HatchTriple = false,
    SellRarities = {
        ["Commun"] = false,
        ["Peu commun"] = false,
        ["Rare"] = false,
        ["Épique"] = false,
        ["Légendaire"] = false,
        ["Mythique"] = false,
    },
    ProtectEquipped = true,
    ProtectLocked = true,
    SellInterval = 8,
    HatchInterval = 2,
}

local stopped = false
local lastFarmShot = 0
local lastHatch = 0
local lastSell = 0

local function notify(title, desc, kind)
    pcall(function()
        Library:Notify({
            Title = title,
            Desc = desc,
            Be = kind or "Info",
        })
    end)
end

local function setStatus(attribute, value)
    Player:SetAttribute("ValenHub_" .. attribute, value)
end

local function getPetsData()
    local raw = Player:GetAttribute("PetsData")
    if type(raw) ~= "string" or raw == "" then
        return nil
    end

    local ok, data = pcall(function()
        return HttpService:JSONDecode(raw)
    end)

    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function getPetRarity(pet)
    if not PetsModule or type(pet) ~= "table" then
        return nil
    end

    local list = PetsModule.LIST
    if type(list) ~= "table" then
        return nil
    end

    local definition = list[pet.id]
    if type(definition) == "table" then
        return definition.rarity
    end
    return nil
end

local function isEquipped(uniqueId, equipped)
    return table.find(equipped or {}, uniqueId) ~= nil
end

local function getSelectedSellIds()
    local data = getPetsData()
    if not data or type(data.inv) ~= "table" then
        return {}
    end

    local equipped = type(data.eq) == "table" and data.eq or {}
    local ids = {}

    for _, pet in ipairs(data.inv) do
        if type(pet) == "table" and pet.u and pet.id then
            local rarity = getPetRarity(pet)
            local raritySelected = rarity and State.SellRarities[rarity] == true

            local protected = false
            if State.ProtectEquipped and isEquipped(pet.u, equipped) then
                protected = true
            end

            -- The supplied dump confirms equipped state, but does not expose
            -- a stable locked-field schema. Keep this protection enabled by
            -- default and conservatively skip records explicitly marked locked.
            if State.ProtectLocked and (
                pet.locked == true or pet.Locked == true or pet.l == true
            ) then
                protected = true
            end

            if raritySelected and not protected then
                table.insert(ids, pet.u)
            end
        end
    end

    return ids
end

-- AUTO FARM
-- The game's Config.gaugePos is a 2-second triangular wave:
-- gaugePos(t) == 0.5 at t = 0.5s after AimStart.
-- AimStart(true) is the game's existing auto-aim/pass path; the game handles it.
-- AimStart(false) opens the manual gauge, so we submit the center position.
local aimToken = 0
local farmState = "Waiting for launch platform"

local function updateFarmStatus(value)
    farmState = value
    setStatus("FarmStatus", value)
end

AimStart.OnClientEvent:Connect(function(autoAim)
    if not State.AutoFarm or stopped then
        return
    end

    aimToken += 1
    local thisAim = aimToken
    updateFarmStatus(autoAim and "Auto-aim countdown" or "Timing launch gauge")

    if autoAim then
        -- The game itself performs its built-in auto-aim countdown.
        -- Do not send an extra LaunchRequest or interfere with that flow.
        return
    end

    -- The gauge is a triangular wave with period 2s. Its center is reached
    -- 0.5s after the AimStart event. Submit the actual gauge position (0.5).
    task.delay(0.5, function()
        if not State.AutoFarm or stopped or thisAim ~= aimToken then
            return
        end

        local character = Player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then
            updateFarmStatus("Waiting for character")
            return
        end

        updateFarmStatus("Perfect launch submitted")
        local ok, err = pcall(function()
            LaunchRequest:FireServer(0.5)
        end)

        if not ok then
            updateFarmStatus("Launch request failed")
            notify("Auto Farm", tostring(err), "Warning")
        else
            updateFarmStatus("Waiting for flight")
        end
    end)
end)

FlightStart.OnClientEvent:Connect(function()
    if State.AutoFarm then
        State.FlightActive = true
        updateFarmStatus("Flying - waiting for landing")
    end
end)

-- FlightResult is sent by the game's normal flight flow after the flight
-- finishes and the server calculates the result/reward. We wait for it rather
-- than trying to skip or forge the server-side flight.
FlightResult.OnClientEvent:Connect(function(distance, coins, perfect, bonus)
    State.FlightActive = false
    updateFarmStatus("Landed - reward received")
    setStatus("LastDistance", tonumber(distance) or 0)
    setStatus("LastCoins", tonumber(coins) or 0)

    if State.AutoFarm then
        notify(
            "Flight Complete",
            "Distance: " .. tostring(distance or "?") ..
            " m | Coins: " .. tostring(coins or "?"),
            "Success"
        )
        -- The next round is handled when the game legitimately raises AimStart
        -- again after the player returns to/stands on the launch platform.
    end
end)

-- AUTO HATCH
local EggOptions = {
    "commun",
    "plume",
    "ressort",
    "fusee",
    "dore",
    "cosmique",
    "braise",
    "magma",
    "obsidienne",
    "eclipse",
    "nebuleuse",
    "pulsar",
    "quasar",
    "supernova",
}

local function hatchLoop()
    if State.HatchBusy or not State.AutoHatch or stopped then
        return
    end
    State.HatchBusy = true

    task.spawn(function()
        while State.AutoHatch and not stopped do
            local eggId = State.SelectedEgg
            if type(eggId) == "string" and eggId ~= "" then
                local ok, success, result = pcall(function()
                    if State.HatchTriple then
                        return HatchEgg:InvokeServer(eggId, 3)
                    end
                    return HatchEgg:InvokeServer(eggId)
                end)

                if not ok then
                    notify("Auto Hatch", "Remote error: " .. tostring(success), "Warning")
                    task.wait(4)
                elseif success == false then
                    notify("Auto Hatch", tostring(result or "Hatch rejected by server."), "Warning")
                    task.wait(4)
                else
                    task.wait(State.HatchInterval)
                end
            else
                task.wait(1)
            end
        end
        State.HatchBusy = false
    end)
end

-- AUTO SELL
local function sellOnce()
    if State.SellBusy or stopped then
        return
    end

    local ids = getSelectedSellIds()
    if #ids == 0 then
        return
    end

    State.SellBusy = true
    local ok, success, message, count = pcall(function()
        return SellPets:InvokeServer(ids)
    end)
    State.SellBusy = false

    if not ok then
        notify("Auto Sell", "Remote error: " .. tostring(success), "Warning")
    elseif success then
        setStatus("LastSoldCount", tonumber(count) or #ids)
        notify("Auto Sell", "Sold " .. tostring(count or #ids) .. " pet(s).", "Success")
    else
        notify("Auto Sell", tostring(message or "Server rejected the sale."), "Warning")
    end
end

task.spawn(function()
    while not stopped do
        if State.AutoSell then
            local now = os.clock()
            if now - lastSell >= State.SellInterval then
                lastSell = now
                sellOnce()
            end
        end
        task.wait(1)
    end
end)

-- UI: AUTO FARM
FarmSection:AddToggle("Auto Farm", false, function(on)
    State.AutoFarm = on
    setStatus("AutoFarm", on and "Enabled" or "Disabled")
    notify("Auto Farm", on
        and "When you stand on the launch platform, it hits the green-zone center, then waits for the normal flight result and reward."
        or "Launch-gauge automation stopped.", "Info")
end, {
    Title = "Auto Farm - Perfect Launch",
    Description = "Stand on the launch platform. ValenHub hits the green center, waits for landing and the server reward. It does not teleport or fake the flight.",
})

FarmSection:AddIndicator("Flight State", false, function()
    if State.FlightActive or Player:GetAttribute("Flying") then
        return "Flying"
    end
    return farmState
end)

FarmSection:AddIndicator("Last Distance", false, function()
    return tostring(Player:GetAttribute("ValenHub_LastDistance") or 0) .. " m"
end)

FarmSection:AddIndicator("Last Coins", false, function()
    return tostring(Player:GetAttribute("ValenHub_LastCoins") or 0)
end)

-- UI: AUTO HATCH
HatchSection:AddDropdown("Egg", EggOptions, false, function(value)
    if type(value) == "table" then
        value = value[1]
    end
    if type(value) == "string" then
        State.SelectedEgg = value
    end
end, {
    Title = "Select Egg",
    Description = "Choose the egg ID to hatch.",
    DefaultEnabled = true,
    DefaultOptions = { "commun" },
})

HatchSection:AddToggle("Triple Hatch", false, function(on)
    State.HatchTriple = on
end, {
    Title = "Hatch 3",
    Description = "Uses the game's three-egg hatch option.",
})

HatchSection:AddToggle("Auto Hatch", false, function(on)
    State.AutoHatch = on
    if on then
        hatchLoop()
    end
end, {
    Title = "Auto Hatch",
    Description = "Repeats the selected egg until disabled or rejected by the server.",
})

HatchSection:AddSlider("Hatch Delay", 1, 10, 2, function(value)
    State.HatchInterval = math.clamp(tonumber(value) or 2, 1, 10)
end)

-- UI: AUTO SELL
local rarityList = {
    { key = "Commun", label = "Common" },
    { key = "Peu commun", label = "Uncommon" },
    { key = "Rare", label = "Rare" },
    { key = "Épique", label = "Epic" },
    { key = "Légendaire", label = "Legendary" },
    { key = "Mythique", label = "Mythic" },
}

for _, rarity in ipairs(rarityList) do
    local entry = rarity
    SellSection:AddToggle("Sell " .. entry.label, false, function(on)
        State.SellRarities[entry.key] = on
    end, {
        Title = "Sell " .. entry.label,
        Description = "Include " .. entry.label .. " pets in automatic selling.",
    })
end

ProtectSection:AddToggle("Protect Equipped", true, function(on)
    State.ProtectEquipped = on
end, {
    Title = "Protect Equipped Pets",
    Description = "Never include pets currently equipped.",
})

ProtectSection:AddToggle("Protect Locked", true, function(on)
    State.ProtectLocked = on
end, {
    Title = "Protect Locked Pets",
    Description = "Skips records explicitly marked as locked. The dump does not confirm the game's lock schema.",
})

SellSection:AddToggle("Auto Sell", false, function(on)
    State.AutoSell = on
    notify("Auto Sell", on and "Automatic selling enabled." or "Automatic selling disabled.", "Info")
end, {
    Title = "Auto Sell",
    Description = "Sells only selected rarities, while respecting protection toggles.",
})

SellSection:AddSlider("Sell Interval", 5, 30, 8, function(value)
    State.SellInterval = math.clamp(tonumber(value) or 8, 5, 30)
end)

SellSection:AddButton("Sell Selected Now", function()
    sellOnce()
end, {
    Title = "Manual Sell",
    Description = "Sell pets matching the selected rarities once.",
})

-- SETTINGS
SettingsSection:AddButton("Stop All", function()
    State.AutoFarm = false
    State.AutoHatch = false
    State.AutoSell = false
    stopped = true
    setStatus("AutoFarm", "Disabled")
    notify("ValenHub", "All automation has been stopped.", "Success")
end, {
    Title = "Emergency Stop",
    Description = "Stops all ValenHub automation loops.",
    Confirm = {
        Title = "Stop all automation?",
        Description = "All three automation features will be disabled.",
        Yes = "Stop",
        No = "Cancel",
        Danger = true,
    },
})

SettingsSection:AddButton("Resume Automation", function()
    stopped = false
    if State.AutoHatch then
        hatchLoop()
    end
    notify("ValenHub", "Automation loops resumed.", "Success")
end, {
    Title = "Resume",
    Description = "Re-enable automation loops using the current toggles.",
})

SettingsSection:AddConfigManager("ValenHubConfig")

notify("ValenHub", "Loaded. Configure Auto Farm, Auto Hatch and Auto Sell.", "Success")
