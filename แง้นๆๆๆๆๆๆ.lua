
--==================================================
-- MULTI ORE FARM
-- WALKING + PATHFINDING VERSION
--==================================================

local Players = game:GetService("Players")
local VirtualInputManager = game:GetService("VirtualInputManager")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

--==================================================
-- FARM NODE LISTS
--==================================================

local farm1Nodes = {
    "OreNode_4",
    "OreNode_3",
    "OreNode_1",
    "OreNode_2"
}

local farm2Nodes = {
    "OreNode_9",
    "OreNode_8",
    "OreNode_10",
    "OreNode_11"
}

--==================================================
-- SETTINGS
--==================================================

local autoFarm = false
local running = false
local activeFarmId = nil

local holdTime = 1
local spamTime = 5
local cooldownTime = 50
local spamInterval = 0.02

local arrivalDistance = 4
local moveTimeout = 25
local undergroundOffset = 9
local searchRadius = 10

--==================================================
-- CHARACTER
--==================================================

local function getCharacter()
    local character = player.Character
    if not character then return nil end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")

    if not humanoid or not root then
        return nil
    end

    return character, humanoid, root
end

--==================================================
-- GET NODE
--==================================================

local function getNode(nodeName)
    local nodes = Workspace:FindFirstChild("MiningNodes")
    if not nodes then return nil end

    local node = nodes:FindFirstChild(nodeName)
    if not node then return nil end

    local target = node:FindFirstChild("StandPoint", true)

    if not target or not target:IsA("BasePart") then
        return nil
    end

    return node, target
end

--==================================================
-- CANCELABLE WAIT
--==================================================

local function waitCancelable(duration)
    local startTime = os.clock()

    while autoFarm and os.clock() - startTime < duration do
        task.wait(0.03)
    end

    return autoFarm
end

--==================================================
-- WALK TO POSITION
--==================================================

local function walkToPosition(destination)
    local character, humanoid, root = getCharacter()

    if not character then
        return false
    end

    local path = PathfindingService:CreatePath({
        AgentRadius = 2,
        AgentHeight = 5,
        AgentCanJump = true,
        AgentCanClimb = true,
        WaypointSpacing = 4
    })

    local success = pcall(function()
        path:ComputeAsync(
            root.Position,
            destination
        )
    end)

    if not success or path.Status ~= Enum.PathStatus.Success then
        warn("ไม่สามารถหาเส้นทางเดินได้")
        return false
    end

    local waypoints = path:GetWaypoints()

    for _, waypoint in ipairs(waypoints) do
        if not autoFarm then
            humanoid:Move(Vector3.zero, false)
            return false
        end

        if waypoint.Action == Enum.PathWaypointAction.Jump then
            humanoid.Jump = true
        end

        humanoid:MoveTo(waypoint.Position)

        local reached = false
        local finished = false

        local connection
        connection = humanoid.MoveToFinished:Connect(function(result)
            reached = result
            finished = true
        end)

        local startTime = os.clock()

        while autoFarm
            and not finished
            and os.clock() - startTime < moveTimeout do

            if (root.Position - waypoint.Position).Magnitude <= arrivalDistance then
                reached = true
                finished = true
                break
            end

            task.wait(0.05)
        end

        connection:Disconnect()

        if not autoFarm then
            humanoid:Move(Vector3.zero, false)
            return false
        end

        if not reached then
            warn("เดินไม่ถึง waypoint")
            humanoid:Move(Vector3.zero, false)
            return false
        end
    end

    return true
end

--==================================================
-- WALK TO ORE
--==================================================

local function walkToNode(nodeName)
    local node, target = getNode(nodeName)

    if not node then
        warn("ไม่พบจุดแร่:", nodeName)
        return false
    end

    local destination = target.Position

    -- ใช้ตำแหน่ง StandPoint จริง ไม่วาร์ป
    local success = walkToPosition(destination)

    if not success then
        return false
    end

    local character, humanoid, root = getCharacter()

    if not root then
        return false
    end

    -- หันหน้าเข้าหาแร่
    local orePosition = node:GetPivot().Position

    root.CFrame = CFrame.lookAt(
        root.Position,
        Vector3.new(
            orePosition.X,
            root.Position.Y,
            orePosition.Z
        )
    )

    return true
end

--==================================================
-- E KEY
--==================================================

local function pressE(state)
    pcall(function()
        VirtualInputManager:SendKeyEvent(
            state,
            Enum.KeyCode.E,
            false,
            game
        )
    end)
end

--==================================================
-- HOLD E
--==================================================

local function holdE()
    if not autoFarm then return end

    pressE(true)
    waitCancelable(holdTime)
    pressE(false)
end

--==================================================
-- SPAM E
--==================================================

local function spamE()
    local startTime = os.clock()

    while autoFarm and os.clock() - startTime < spamTime do
        pressE(true)

        if not waitCancelable(spamInterval) then
            break
        end

        pressE(false)

        if not waitCancelable(spamInterval) then
            break
        end
    end

    pressE(false)
end

--==================================================
-- MINE NODE
--==================================================

local function mineNode(nodeName)
    if not autoFarm then return end

    print("กำลังเดินไป:", nodeName)

    local arrived = walkToNode(nodeName)

    if not arrived then
        warn("ไปไม่ถึง:", nodeName)
        return
    end

    if not waitCancelable(0.3) then return end

    holdE()

    if not autoFarm then
        pressE(false)
        return
    end

    if not waitCancelable(0.2) then return end

    spamE()

    pressE(false)
end

--==================================================
-- STOP
--==================================================

local function stopAllFarm()
    autoFarm = false
    pressE(false)

    local character, humanoid = getCharacter()

    if humanoid then
        humanoid:Move(Vector3.zero, false)
        humanoid:MoveTo(
            character.HumanoidRootPart.Position
        )
    end
end

local function stopAutoFarm(farmId)
    if activeFarmId == farmId then
        stopAllFarm()
    end
end

--==================================================
-- START FARM
--==================================================

local function startAutoFarm(farmId, nodeList)
    if running then
        warn("มีฟาร์มอีกชุดกำลังทำงานอยู่")
        return
    end

    autoFarm = true
    running = true
    activeFarmId = farmId

    task.spawn(function()
        local success, err = pcall(function()

            while autoFarm and activeFarmId == farmId do

                for _, nodeName in ipairs(nodeList) do
                    if not autoFarm then break end

                    mineNode(nodeName)
                end

                if not autoFarm then break end

                print("ครบทุกจุดแล้ว กำลังพัก")

                waitCancelable(cooldownTime)
            end

        end)

        pressE(false)

        local character, humanoid = getCharacter()

        if humanoid then
            humanoid:Move(Vector3.zero, false)
        end

        if not success then
            warn("Farm Error:", err)
        end

        if activeFarmId == farmId then
            autoFarm = false
            activeFarmId = nil
        end

        running = false
    end)
end

--==================================================
-- KAVO UI
--==================================================

local Library = loadstring(game:HttpGet(
    "https://raw.githubusercontent.com/xHeptc/Kavo-UI-Library/main/source.lua"
))()

local Window = Library.CreateLib(
    "MULTI ORE FARM",
    "DarkTheme"
)

--==================================================
-- FARM 1
--==================================================

local Farm1Tab = Window:NewTab("Auto Farm 1")
local Farm1Section = Farm1Tab:NewSection(
    "OreNode 4 / 3 / 1 / 2"
)

Farm1Section:NewToggle(
    "Start Farm 1",
    "เดินไปฟาร์มแร่ชุดที่ 1",
    function(state)
        if state then
            startAutoFarm("Farm1", farm1Nodes)
        else
            stopAutoFarm("Farm1")
        end
    end
)

Farm1Section:NewButton(
    "STOP FARM 1",
    "หยุดเดินและฟาร์ม",
    function()
        stopAutoFarm("Farm1")
    end
)

--==================================================
-- FARM 2
--==================================================

local Farm2Tab = Window:NewTab("Auto Farm 2")
local Farm2Section = Farm2Tab:NewSection(
    "OreNode 9 / 8 / 10 / 11"
)

Farm2Section:NewToggle(
    "Start Farm 2",
    "เดินไปฟาร์มแร่ชุดที่ 2",
    function(state)
        if state then
            startAutoFarm("Farm2", farm2Nodes)
        else
            stopAutoFarm("Farm2")
        end
    end
)

Farm2Section:NewButton(
    "STOP FARM 2",
    "หยุดเดินและฟาร์ม",
    function()
        stopAutoFarm("Farm2")
    end
)

--==================================================
-- SETTINGS
--==================================================

local SettingsTab = Window:NewTab("Settings")
local SettingsSection = SettingsTab:NewSection(
    "Walking Farm Settings"
)

SettingsSection:NewSlider(
    "Hold E Time",
    "เวลากด E ค้าง",
    10,
    1,
    function(value)
        holdTime = value
    end
)

SettingsSection:NewSlider(
    "Spam E Time",
    "เวลากด E รัว",
    10,
    1,
    function(value)
        spamTime = value
    end
)

SettingsSection:NewSlider(
    "Spam Speed",
    "ความเร็วการกดรัว",
    20,
    1,
    function(value)
        spamInterval = value / 100
    end
)

SettingsSection:NewSlider(
    "Loop Cooldown",
    "เวลาพักหลังครบ 4 จุด",
    120,
    1,
    function(value)
        cooldownTime = value
    end
)

SettingsSection:NewSlider(
    "Arrival Distance",
    "ระยะที่ถือว่าเดินถึงจุด",
    10,
    1,
    function(value)
        arrivalDistance = value
    end
)

SettingsSection:NewSlider(
    "Move Timeout",
    "เวลารอแต่ละจุด (วินาที)",
    60,
    5,
    function(value)
        moveTimeout = value
    end
)

SettingsSection:NewButton(
    "STOP ALL",
    "หยุดทุกระบบ",
    function()
        stopAllFarm()
    end
)

SettingsSection:NewKeybind(
    "Toggle UI",
    "กด F เพื่อย่อหรือแสดง UI",
    Enum.KeyCode.F,
    function()
        Library:ToggleUI()
    end
)

--==================================================
-- END
--==================================================

print("================================")
print("MULTI ORE WALKING FARM LOADED")
print("Farm 1: 4, 3, 1, 2")
print("Farm 2: 9, 8, 10, 11")
print("Teleport: DISABLED")
print("Pathfinding: ENABLED")
print("================================")
