
local Players = game:GetService("Players")
local VIM = game:GetService("VirtualInputManager")

local player = Players.LocalPlayer

-- =====================================
-- SETTINGS
-- =====================================

local autoFarm = false
local running = false

local holdTime = 1
local spamTime = 5
local cooldownTime = 50

local nodeNames = {
    "OreNode_4",
    "OreNode_3",
    "OreNode_1",
    "OreNode_2"
}

-- =====================================
-- UI
-- =====================================

local Library = loadstring(game:HttpGet(
    "https://raw.githubusercontent.com/xHeptc/Kavo-UI-Library/main/source.lua"
))()

local Window = Library.CreateLib("Multi Mining Farm", "DarkTheme")

local FarmTab = Window:NewTab("Auto Farm")
local FarmSection = FarmTab:NewSection("Mining Controls")

local SettingsTab = Window:NewTab("Settings")
local SettingsSection = SettingsTab:NewSection("Time Settings")

local TeleportTab = Window:NewTab("Teleport")
local TeleportSection = TeleportTab:NewSection("Mining Nodes")

-- =====================================
-- STATUS
-- =====================================

local function status(message)
    print("[AutoFarm] " .. message)
end

-- =====================================
-- INPUT
-- =====================================

local function pressE(state)
    VIM:SendKeyEvent(state, Enum.KeyCode.E, false, game)
end

-- =====================================
-- WAIT
-- =====================================

local function waitCancelable(duration)
    local start = os.clock()

    while autoFarm and os.clock() - start < duration do
        task.wait(0.03)
    end

    return autoFarm
end

-- =====================================
-- TELEPORT + FACE ORE
-- =====================================

local function teleportToNode(nodeName)

    local nodes = workspace:FindFirstChild("MiningNodes")
    local node = nodes and nodes:FindFirstChild(nodeName)

    local target = node and node:FindFirstChild("StandPoint", true)

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")

    if not node then
        status("ไม่พบแร่: " .. nodeName)
        return false
    end

    if not target or not target:IsA("BasePart") then
        status("ไม่พบ StandPoint: " .. nodeName)
        return false
    end

    if not root then
        status("ไม่พบ HumanoidRootPart")
        return false
    end

    -- ตำแหน่งยืน
    local position = target.Position + Vector3.new(0, 3, 0)

    -- ตำแหน่งกึ่งกลางแร่
    local orePosition = node:GetPivot().Position

    -- หันหน้าเข้าหาแร่
    root.CFrame = CFrame.lookAt(
        position,
        Vector3.new(
            orePosition.X,
            position.Y,
            orePosition.Z
        )
    )

    status("วาร์ปและหันหน้าเข้าหา " .. nodeName)

    return true
end

-- =====================================
-- HOLD E
-- =====================================

local function holdE()

    status("กด E ค้าง " .. holdTime .. " วินาที")

    pressE(true)

    local result = waitCancelable(holdTime)

    pressE(false)

    return result
end

-- =====================================
-- SPAM E
-- =====================================

local function spamE()

    status("กด E รัว " .. spamTime .. " วินาที")

    local start = os.clock()

    while autoFarm and os.clock() - start < spamTime do

        pressE(true)

        if not waitCancelable(0.02) then
            break
        end

        pressE(false)

        if not waitCancelable(0.02) then
            break
        end
    end

    pressE(false)

    return autoFarm
end

-- =====================================
-- MINE NODE
-- =====================================

local function mineNode(nodeName)

    status("เริ่มขุด " .. nodeName)

    -- รอหลังวาร์ป
    if not waitCancelable(0.5) then
        return false
    end

    -- 1. กดค้าง
    if not holdE() then
        return false
    end

    pressE(false)

    -- เว้นจังหวะ
    if not waitCancelable(0.2) then
        return false
    end

    -- 2. กดรัว
    if not spamE() then
        return false
    end

    pressE(false)

    status("ขุดเสร็จ " .. nodeName)

    return true
end

-- =====================================
-- MAIN FARM LOOP
-- =====================================

local function runFarm()

    if running then
        return
    end

    running = true

    task.spawn(function()

        local success, err = pcall(function()

            while autoFarm do

                -- วนทั้ง 4 จุด
                for index, nodeName in ipairs(nodeNames) do

                    if not autoFarm then
                        break
                    end

                    status(
                        "จุดที่ " ..
                        index ..
                        ": " ..
                        nodeName
                    )

                    -- วาร์ป
                    if not teleportToNode(nodeName) then
                        autoFarm = false
                        break
                    end

                    -- ขุด
                    if not mineNode(nodeName) then
                        break
                    end

                    -- ไปจุดถัดไปทันที
                    if index < #nodeNames and autoFarm then
                        status("กำลังไปจุดถัดไป")
                    end
                end

                -- รอหลังครบ 4 จุด
                if autoFarm then

                    status("ครบ 4 จุดแล้ว")

                    status(
                        "รอ " ..
                        cooldownTime ..
                        " วินาทีก่อนเริ่มรอบใหม่"
                    )

                    waitCancelable(cooldownTime)
                end
            end
        end)

        -- ปล่อยปุ่มเสมอเมื่อจบ
        pressE(false)

        if not success then
            warn("[AutoFarm Error]", err)
            autoFarm = false
        end

        running = false

        status("Auto Farm หยุดแล้ว")
    end)
end

-- =====================================
-- AUTO FARM UI
-- =====================================

FarmSection:NewToggle(
    "Auto Farm",
    "เปิด/ปิดฟาร์มอัตโนมัติ",
    function(state)

        autoFarm = state

        if state then
            runFarm()
        else
            pressE(false)
            status("กำลังหยุดฟาร์ม")
        end
    end
)

FarmSection:NewButton(
    "STOP",
    "หยุดทันที",
    function()

        autoFarm = false
        pressE(false)

        status("STOP")
    end
)

FarmSection:NewButton(
    "Release E",
    "ปล่อยปุ่ม E",
    function()
        pressE(false)
    end
)

-- =====================================
-- SETTINGS UI
-- =====================================

SettingsSection:NewSlider(
    "Hold E Time",
    "เวลาที่กด E ค้าง",
    10,
    1,
    function(value)
        holdTime = value
        status("Hold E = " .. value .. " วินาที")
    end
)

SettingsSection:NewSlider(
    "Spam E Time",
    "เวลาที่กด E รัว",
    10,
    1,
    function(value)
        spamTime = value
        status("Spam E = " .. value .. " วินาที")
    end
)

SettingsSection:NewSlider(
    "Loop Cooldown",
    "เวลารอหลังครบ 4 จุด",
    120,
    1,
    function(value)
        cooldownTime = value
        status("Cooldown = " .. value .. " วินาที")
    end
)

-- =====================================
-- MINIMIZE KEYBIND
-- =====================================

SettingsSection:NewKeybind(
    "ย่อ",
    "KeybindInfo",
    Enum.KeyCode.F,
    function()
        Library:ToggleUI()
    end
)

-- =====================================
-- TELEPORT UI
-- =====================================

for _, nodeName in ipairs(nodeNames) do

    TeleportSection:NewButton(
        "Teleport " .. nodeName,
        "วาร์ปและหันหน้าเข้าหาแร่",
        function()
            teleportToNode(nodeName)
        end
    )
end

status("UI Loaded Successfully")
