--==================================================
-- MULTI ORE FARM + AUTO OIL REFINERY + AUTO CHECK
-- + AUTO CRAFT ALUMINA
-- ZyronX UI VERSION (Default Theme)
--==================================================

local Players = game:GetService("Players")
local VirtualInputManager = game:GetService("VirtualInputManager")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

--==================================================
-- LOAD UI LIBRARY
--==================================================

local Library = loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/OTAKABARA/Scriptroblox/refs/heads/main/document.txt"))()

local Window = Library:CreateWindow({
    Title = "ลูกก็โตไม่โอได้ไง",
    Subtitle = "ช่างใหญ่การันตีว่าดีจริง",
    SubtitleColor = Color3.fromRGB(190, 140, 255),
    Logo = "rbxassetid://82367817676382",
    LogoSize = 32,
    UITheme = "Default",
    PanelTheme = "Default",
    PanelSync = true,
    FpsPosition = "TopRight",
})

Window:SetTransparency(0.2)
Window:AddCredit("Hypol-X", "ZyronX UI")

--==================================================
-- FARM NODE LISTS
--==================================================

local farm1Nodes = { "OreNode_4", "OreNode_3", "OreNode_1", "OreNode_2" }
local farm2Nodes = { "OreNode_9", "OreNode_8", "OreNode_10", "OreNode_11" }

--==================================================
-- SHARED STATE & SETTINGS
--==================================================

local refineryEnabled = false
local autoCheckEnabled = false
local autoFarm = false
local running = false
local activeFarmId = nil

local holdTime = 1
local spamTime = 5
local cooldownTime = 50
local spamInterval = 0.02
local arrivalDistance = 4
local moveTimeout = 25

-- Refinery settings
local refineryWalking = false
local refineryInMinigame = false
local refineryPressing = false
local refineryRounds = 0
local refineryMaxRounds = 3
local refineryCooldown = 45
local refineryEDelay = 0.5
local refineryArrivalDistance = 4
local refineryMoveTimeout = 25
local refineryMachineCooldown = 3.2
local refinerySession = 0
local refineryLastPress = 0
local refineryLastInside = false
local refineryStartSignal = false
local refineryEndSignal = false
local refineryCurrentMachine = 0
local refineryMachineResult = nil

local refineryMachines = {
    Vector3.new(-142.06, 36.47, 15986.03),
    Vector3.new(-142.19, 36.47, 15996.22),
    Vector3.new(-141.73, 36.47, 16006.02),
    Vector3.new(-141.46, 36.47, 16015.87)
}

--==================================================
-- AUTO CRAFT ALUMINA SETTINGS
--==================================================

local autoCraft = false
local craftDelay = 0.5
local craftCount = 0
local craftLastStatus = "Idle"

--==================================================
-- UTILITY FUNCTIONS
--==================================================

local function getCharacter()
    local character = player.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root then return nil end
    return character, humanoid, root
end

local function getNode(nodeName)
    local nodes = Workspace:FindFirstChild("MiningNodes")
    if not nodes then return nil end
    local node = nodes:FindFirstChild(nodeName)
    if not node then return nil end
    local target = node:FindFirstChild("StandPoint", true)
    if not target or not target:IsA("BasePart") then return nil end
    return node, target
end

local function pressE(state)
    pcall(function()
        VirtualInputManager:SendKeyEvent(state, Enum.KeyCode.E, false, game)
    end)
end

local function waitCancelable(duration)
    local startTime = os.clock()
    while autoFarm and os.clock() - startTime < duration do
        task.wait(0.03)
    end
    return autoFarm
end

local function refineryWait(duration, session)
    local startTime = os.clock()
    while refineryEnabled and session == refinerySession and os.clock() - startTime < duration do
        task.wait(0.05)
    end
    return refineryEnabled and session == refinerySession
end

--==================================================
-- WALK / FARM LOGIC
--==================================================

local function walkToPosition(destination)
    local character, humanoid, root = getCharacter()
    if not character then return false end

    local path = PathfindingService:CreatePath({
        AgentRadius = 2, AgentHeight = 5,
        AgentCanJump = true, AgentCanClimb = true, WaypointSpacing = 4
    })

    local success = pcall(function() path:ComputeAsync(root.Position, destination) end)
    if not success or path.Status ~= Enum.PathStatus.Success then
        warn("ไม่สามารถหาเส้นทางเดินได้")
        return false
    end

    for _, waypoint in ipairs(path:GetWaypoints()) do
        if not autoFarm then humanoid:Move(Vector3.zero, false); return false end
        if waypoint.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end

        humanoid:MoveTo(waypoint.Position)

        local reached, finished = false, false
        local connection
        connection = humanoid.MoveToFinished:Connect(function(result)
            reached = result; finished = true
        end)

        local startTime = os.clock()
        while autoFarm and not finished and os.clock() - startTime < moveTimeout do
            if (root.Position - waypoint.Position).Magnitude <= arrivalDistance then
                reached = true; finished = true; break
            end
            task.wait(0.05)
        end
        connection:Disconnect()

        if not autoFarm then humanoid:Move(Vector3.zero, false); return false end
        if not reached then
            warn("เดินไม่ถึง waypoint")
            humanoid:Move(Vector3.zero, false)
            return false
        end
    end
    return true
end

local function walkToNode(nodeName)
    local node, target = getNode(nodeName)
    if not node then warn("ไม่พบจุดแร่:", nodeName); return false end
    if not walkToPosition(target.Position) then return false end

    local character, humanoid, root = getCharacter()
    if not root then return false end

    local orePosition = node:GetPivot().Position
    root.CFrame = CFrame.lookAt(root.Position, Vector3.new(orePosition.X, root.Position.Y, orePosition.Z))
    return true
end

local function holdE()
    if not autoFarm then return end
    pressE(true); waitCancelable(holdTime); pressE(false)
end

local function spamE()
    local startTime = os.clock()
    while autoFarm and os.clock() - startTime < spamTime do
        pressE(true)
        if not waitCancelable(spamInterval) then break end
        pressE(false)
        if not waitCancelable(spamInterval) then break end
    end
    pressE(false)
end

local function mineNode(nodeName)
    if not autoFarm then return end
    print("กำลังเดินไป:", nodeName)
    if not walkToNode(nodeName) then warn("ไปไม่ถึง:", nodeName); return end
    if not waitCancelable(0.3) then return end
    holdE()
    if not autoFarm then pressE(false); return end
    if not waitCancelable(0.2) then return end
    spamE()
    pressE(false)
end

local function stopAllFarm()
    autoFarm = false
    pressE(false)
    local character, humanoid = getCharacter()
    if humanoid then
        humanoid:Move(Vector3.zero, false)
        humanoid:MoveTo(character.HumanoidRootPart.Position)
    end
end

local function stopAutoFarm(farmId)
    if activeFarmId == farmId then stopAllFarm() end
end

local function startAutoFarm(farmId, nodeList)
    if refineryEnabled then warn("กรุณาหยุด Auto Refinery ก่อน"); return end
    if running then warn("มีฟาร์มอีกชุดกำลังทำงานอยู่"); return end

    autoFarm = true; running = true; activeFarmId = farmId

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
        if humanoid then humanoid:Move(Vector3.zero, false) end
        if not success then warn("Farm Error:", err) end
        if activeFarmId == farmId then autoFarm = false; activeFarmId = nil end
        running = false
    end)
end

--==================================================
-- REFINERY LOGIC
--==================================================

local function refineryStatus(text) print("[Oil Refinery] " .. text) end

local function getRefineryCharacter()
    local character = player.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if humanoid and root then return character, humanoid, root end
end

local function refineryWalkToPosition(destination, session)
    local character, humanoid, root = getRefineryCharacter()
    if not character then return false end
    if (root.Position - destination).Magnitude <= refineryArrivalDistance then return true end

    local path = PathfindingService:CreatePath({
        AgentRadius = 2, AgentHeight = 5,
        AgentCanJump = true, AgentCanClimb = true, WaypointSpacing = 4
    })

    local success = pcall(function() path:ComputeAsync(root.Position, destination) end)
    if not success or path.Status ~= Enum.PathStatus.Success then
        refineryStatus("Pathfinding failed"); return false
    end

    for _, waypoint in ipairs(path:GetWaypoints()) do
        if not refineryEnabled or session ~= refinerySession then
            humanoid:Move(Vector3.zero, false); return false
        end
        if waypoint.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end

        humanoid:MoveTo(waypoint.Position)

        local reached, finished = false, false
        local connection
        connection = humanoid.MoveToFinished:Connect(function(result)
            reached = result; finished = true
        end)

        local startTime = os.clock()
        while refineryEnabled and session == refinerySession and not finished and os.clock() - startTime < refineryMoveTimeout do
            if (root.Position - waypoint.Position).Magnitude <= refineryArrivalDistance then
                reached = true; finished = true; break
            end
            task.wait(0.05)
        end
        connection:Disconnect()

        if not refineryEnabled or session ~= refinerySession then
            humanoid:Move(Vector3.zero, false); return false
        end
        if not reached then
            refineryStatus("เดินไม่ถึง waypoint")
            humanoid:Move(Vector3.zero, false); return false
        end
    end

    local _, _, finalRoot = getRefineryCharacter()
    if finalRoot then return (finalRoot.Position - destination).Magnitude <= 12 end
    return false
end

local function findNearbyRefineryPrompt()
    local _, _, root = getRefineryCharacter()
    if not root then return nil end

    local bestPrompt, bestDistance = nil, math.huge
    for _, object in ipairs(Workspace:GetDescendants()) do
        if object:IsA("ProximityPrompt") and object.Enabled then
            local parent = object.Parent
            local part
            if parent:IsA("Attachment") then part = parent.Parent
            elseif parent:IsA("BasePart") then part = parent
            else part = parent:FindFirstAncestorWhichIsA("BasePart") end

            if part and part:IsA("BasePart") then
                local distance = (root.Position - part.Position).Magnitude
                if distance <= object.MaxActivationDistance and distance < bestDistance then
                    bestDistance = distance; bestPrompt = object
                end
            end
        end
    end
    return bestPrompt
end

local function pressRefineryStartE(session)
    if not refineryEnabled or session ~= refinerySession then return false end

    refineryStatus("เครื่อง " .. refineryCurrentMachine .. " ถึงตำแหน่งแล้ว กำลังกด E")
    local prompt = findNearbyRefineryPrompt()
    local holdDuration = prompt and math.max(0.2, prompt.HoldDuration + 0.1) or 0.2

    pressE(true)
    local startTime = os.clock()
    while refineryEnabled and session == refinerySession and os.clock() - startTime < holdDuration do
        task.wait(0.03)
    end
    pressE(false)
    return refineryEnabled and session == refinerySession
end

local function waitForRefineryStart(session)
    refineryStatus("เครื่อง " .. refineryCurrentMachine .. " รอเริ่มมินิเกม")
    local startTime = os.clock()
    while refineryEnabled and session == refinerySession and not refineryStartSignal and os.clock() - startTime < 15 do
        task.wait(0.05)
    end
    return refineryEnabled and session == refinerySession and refineryStartSignal
end

local function waitForRefineryEnd(session)
    refineryStatus("เครื่อง " .. refineryCurrentMachine .. " กำลังทำมินิเกม")
    while refineryEnabled and session == refinerySession and not refineryEndSignal do
        task.wait(0.05)
    end
    return refineryEnabled and session == refinerySession and refineryEndSignal
end

local function getRefineryUI()
    local playerGui = player:FindFirstChild("PlayerGui")
    local refineryGui = playerGui and playerGui:FindFirstChild("RefineryGui")
    if not refineryGui or not refineryGui.Enabled then return end

    local stage = refineryGui:FindFirstChild("Stage", true)
    if not stage then return end
    local pin = stage:FindFirstChild("Pin_0.5_1")
    if not pin then return end
    local canvas = pin:FindFirstChild("CanvasGroup")
    local container = canvas and canvas:FindFirstChild("Frame")
    if not container then return end
    local slot = container:GetChildren()[12]
    if not slot then return end
    local green = slot:FindFirstChild("Frame")
    local needle = slot:GetChildren()[2]
    if not green or not needle then return end
    if not green:IsA("GuiObject") or not needle:IsA("GuiObject") then return end
    return green, needle
end

local function refineryIsInside(green, needle)
    local greenLeft = green.AbsolutePosition.X
    local greenRight = greenLeft + green.AbsoluteSize.X
    local needleCenter = needle.AbsolutePosition.X + needle.AbsoluteSize.X / 2
    return needleCenter >= greenLeft and needleCenter <= greenRight
end

local function pressRefineryMinigameE()
    if not refineryEnabled or not refineryInMinigame or refineryPressing then return end
    if os.clock() - refineryLastPress < refineryEDelay then return end

    refineryPressing = true
    refineryLastPress = os.clock()

    pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.E, false, game)
        task.wait(0.04)
        VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.E, false, game)
    end)
    task.wait(0.1)
    refineryPressing = false
end

ReplicatedStorage:WaitForChild("RefinerySystem"):WaitForChild("Event").OnClientEvent:Connect(function(action, data)
    if not refineryEnabled then return end
    if action == "start" then
        refineryStartSignal = true; refineryEndSignal = false
        refineryInMinigame = true; refineryLastPress = 0
        refineryLastInside = false; refineryPressing = false
        refineryStatus("เครื่อง " .. refineryCurrentMachine .. " เริ่มมินิเกมแล้ว")
    elseif action == "end" then
        refineryInMinigame = false; refineryPressing = false
        refineryLastInside = false; refineryEndSignal = true
        refineryMachineResult = data
        refineryStatus("เครื่อง " .. refineryCurrentMachine .. " ส่งสัญญาณจบมินิเกมแล้ว")
    end
end)

RunService.RenderStepped:Connect(function()
    if not refineryEnabled or not refineryInMinigame then return end
    local green, needle = getRefineryUI()
    if not green or not needle then return end
    local inside = refineryIsInside(green, needle)
    if inside and not refineryLastInside then pressRefineryMinigameE() end
    refineryLastInside = inside
end)

local function runOneRefineryMachine(machineIndex, session)
    if not refineryEnabled or session ~= refinerySession then return false end
    refineryCurrentMachine = machineIndex
    local destination = refineryMachines[machineIndex]
    refineryStatus("กำลังเดินไปเครื่อง " .. machineIndex .. " / 4")
    if not refineryWalkToPosition(destination, session) then
        refineryStatus("เดินไปเครื่อง " .. machineIndex .. " ไม่สำเร็จ"); return false
    end
    local _, _, root = getRefineryCharacter()
    if not root then return false end
    if (root.Position - destination).Magnitude > 12 then
        refineryStatus("ยังไปไม่ถึงเครื่อง " .. machineIndex); return false
    end
    if not refineryWait(0.3, session) then return false end

    refineryStartSignal = false; refineryEndSignal = false; refineryMachineResult = nil
    refineryInMinigame = false; refineryLastInside = false; refineryPressing = false

    if not pressRefineryStartE(session) then return false end
    if not waitForRefineryStart(session) then
        refineryStatus("เครื่อง " .. machineIndex .. " ไม่ได้รับสัญญาณเริ่มภายใน 15 วินาที"); return false
    end
    if not waitForRefineryEnd(session) then return false end

    refineryStatus("เครื่อง " .. machineIndex .. " เสร็จแล้ว รอเครื่องพร้อมใช้งาน")
    if not refineryWait(refineryMachineCooldown, session) then return false end
    refineryStatus("เครื่อง " .. machineIndex .. " เสร็จสมบูรณ์ กำลังไปเครื่องถัดไป")
    return true
end

local function startRefineryLoop(session)
    task.spawn(function()
        while refineryEnabled and session == refinerySession do
            local fullCycleSuccess = true
            for machineIndex = 1, #refineryMachines do
                if not refineryEnabled or session ~= refinerySession then
                    fullCycleSuccess = false; break
                end
                if not runOneRefineryMachine(machineIndex, session) then
                    fullCycleSuccess = false; break
                end
            end
            if not refineryEnabled or session ~= refinerySession then break end
            if not fullCycleSuccess then
                refineryStatus("ระบบหยุดเนื่องจากเครื่องทำงานไม่สำเร็จ")
                refineryEnabled = false; break
            end

            refineryRounds += 1
            refineryStatus("ครบทั้ง 4 เครื่อง รอบที่ " .. refineryRounds .. " / " .. refineryMaxRounds)

            if refineryRounds >= refineryMaxRounds then
                refineryStatus("ครบจำนวนรอบ เริ่มคูลดาวน์ " .. refineryCooldown .. " วินาที")
                for remaining = refineryCooldown, 1, -1 do
                    if not refineryEnabled or session ~= refinerySession then break end
                    refineryStatus("Cooldown: " .. remaining .. "s")
                    task.wait(1)
                end
                if not refineryEnabled or session ~= refinerySession then break end
                refineryRounds = 0
                refineryStatus("คูลดาวน์เสร็จ เริ่มรอบใหม่")
            end
        end
        refineryWalking = false
        if not refineryEnabled then refineryStatus("ระบบหยุดแล้ว") end
    end)
end

local function startAutoRefinery()
    if refineryEnabled then return end
    if autoFarm then warn("กรุณาหยุด Auto Farm แร่ก่อนเริ่มโรงกลั่น"); return end

    refineryEnabled = true; refineryWalking = true
    refineryInMinigame = false; refineryPressing = false
    refineryRounds = 0; refineryCurrentMachine = 0
    refineryLastPress = 0; refineryLastInside = false
    refineryStartSignal = false; refineryEndSignal = false; refineryMachineResult = nil
    refinerySession += 1
    startRefineryLoop(refinerySession)
end

local function stopAutoRefinery()
    refineryEnabled = false; refinerySession += 1
    refineryWalking = false; refineryInMinigame = false; refineryPressing = false
    refineryStartSignal = false; refineryEndSignal = false; refineryLastInside = false
    pressE(false)
    local _, humanoid = getRefineryCharacter()
    if humanoid then humanoid:Move(Vector3.zero, false) end
    refineryStatus("Stopped")
end

--==================================================
-- AUTO HUMANCHECK (COLOR MINIGAME) SYSTEM
--==================================================

local answeredToken = {}
local clickedHumanGui = setmetatable({}, {__mode = "k"})

local function humanStatus(text) print("[Auto Check] " .. text) end

task.spawn(function()
    pcall(function()
        local GuardSystem = ReplicatedStorage:WaitForChild("GuardSystem", 10)
        if not GuardSystem then humanStatus("ไม่พบ GuardSystem"); return end
        local HumanCheck = GuardSystem:WaitForChild("HumanCheck", 10)
        if not HumanCheck then humanStatus("ไม่พบ HumanCheck"); return end

        HumanCheck.OnClientEvent:Connect(function(a1, a2)
            if a1 == "ask" and type(a2) == "table" and autoCheckEnabled then
                local target = a2.target
                local options = a2.options or {}
                local delaySec = tonumber(a2.delay) or 1

                for _, opt in ipairs(options) do
                    if opt.n == target then
                        local tok = opt.t
                        task.delay(delaySec + 0.35, function()
                            if autoCheckEnabled and not answeredToken[tok] then
                                answeredToken[tok] = true
                                pcall(function() HumanCheck:FireServer("answer", tok) end)
                                humanStatus("✅ ตอบ: " .. tostring(target) .. " (" .. os.date("%H:%M:%S") .. ")")
                            end
                        end)
                        break
                    end
                end
            elseif a1 == "ok" or a1 == "fail" then
                answeredToken = {}
            end
        end)
        humanStatus("Hook HumanCheck สำเร็จ")
    end)
end)

task.spawn(function()
    while true do
        pcall(function()
            if autoCheckEnabled then
                local pg = player:FindFirstChildOfClass("PlayerGui")
                if pg then
                    for _, gui in ipairs(pg:GetChildren()) do
                        if gui:IsA("ScreenGui") and gui.Name == "GuardHumanCheck" and gui.Enabled then
                            if not clickedHumanGui[gui] then
                                local target
                                for _, desc in ipairs(gui:GetDescendants()) do
                                    if desc:IsA("TextLabel") and desc.Text then
                                        local m = desc.Text:match("Tap%s+([%u]+)%s*→")
                                        if m then target = m; break end
                                    end
                                end
                                if target then
                                    for _, btn in ipairs(gui:GetDescendants()) do
                                        if btn:IsA("TextButton") and btn.BackgroundTransparency <= 0.05 and btn.AutoButtonColor == true then
                                            for _, ch in ipairs(btn:GetChildren()) do
                                                if ch:IsA("TextLabel") and ch.Text and ch.Text:find(target, 1, true) then
                                                    clickedHumanGui[gui] = true
                                                    pcall(function() firesignal(btn.Activated) end)
                                                    pcall(function() firesignal(btn.MouseButton1Click) end)
                                                    humanStatus("✅ กดปุ่ม GUI: " .. target)
                                                    break
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end)
        task.wait(0.1)
    end
end)

--==================================================
-- AUTO CRAFT ALUMINA SYSTEM
--==================================================

local WorkshopRequest =
    ReplicatedStorage:WaitForChild("WorkshopSystem"):WaitForChild("Request")

local function craftOnce()
    local success, result = pcall(function()
        return WorkshopRequest:InvokeServer(
            "craft",
            "alumina",
            {
                cls = "auto",
                size = 57
            }
        )
    end)
    if success then
        craftCount += 1
        craftLastStatus = "Crafted #" .. craftCount .. " (" .. os.date("%H:%M:%S") .. ")"
    else
        craftLastStatus = "Error: " .. tostring(result)
    end
    return success, result
end

local function startAutoCraft()
    if autoCraft then return end
    autoCraft = true
    craftLastStatus = "Running..."
    task.spawn(function()
        while autoCraft do
            craftOnce()
            task.wait(craftDelay)
        end
        craftLastStatus = "Stopped"
    end)
end

local function stopAutoCraft()
    autoCraft = false
    craftLastStatus = "Stopped"
end

--==================================================
-- ZYRONX UI CREATION
--==================================================

-- TAB 1: AUTO FARM 1
local Farm1Tab = Window:CreateTab("Auto Farm 1", true, false)
local Farm1Page = Farm1Tab:CreatePage("Farm 1")
local Farm1Card = Farm1Page:CreateSection("OreNode 4 / 3 / 1 / 2")

Farm1Card:AddToggle("Farm1Toggle", false, function(state)
    if state then startAutoFarm("Farm1", farm1Nodes) else stopAutoFarm("Farm1") end
end, { Title = "Start Farm 1", Description = "เดินไปฟาร์มแร่ชุดที่ 1" })

Farm1Card:AddButton("Stop Farm 1", function()
    stopAutoFarm("Farm1")
end, { Title = "STOP FARM 1", Description = "หยุดเดินและฟาร์ม", Confirm = true })

-- TAB 2: AUTO FARM 2
local Farm2Tab = Window:CreateTab("Auto Farm 2", false, false)
local Farm2Page = Farm2Tab:CreatePage("Farm 2")
local Farm2Card = Farm2Page:CreateSection("OreNode 9 / 8 / 10 / 11")

Farm2Card:AddToggle("Farm2Toggle", false, function(state)
    if state then startAutoFarm("Farm2", farm2Nodes) else stopAutoFarm("Farm2") end
end, { Title = "Start Farm 2", Description = "เดินไปฟาร์มแร่ชุดที่ 2" })

Farm2Card:AddButton("Stop Farm 2", function()
    stopAutoFarm("Farm2")
end, { Title = "STOP FARM 2", Description = "หยุดเดินและฟาร์ม", Confirm = true })

-- TAB 3: AUTO OIL REFINERY
local RefineryTab = Window:CreateTab("Auto Oil Refinery", false, false)
local RefineryPage = RefineryTab:CreatePage("Refinery")
local RefineryCard = RefineryPage:CreateSection("4 Machine Rotation")

RefineryCard:AddToggle("RefineryToggle", false, function(state)
    if state then startAutoRefinery() else stopAutoRefinery() end
end, { Title = "Start Auto Refinery", Description = "เครื่อง 1 > 2 > 3 > 4 วน 3 รอบ" })

RefineryCard:AddButton("Stop Refinery", function()
    stopAutoRefinery()
end, { Title = "STOP REFINERY", Description = "หยุดระบบโรงกลั่น", Confirm = true })

RefineryCard:AddButton("Reset Rounds", function()
    refineryRounds = 0
    refineryStatus("รีเซ็ตจำนวนรอบแล้ว")
end, { Title = "RESET REFINERY ROUNDS", Description = "รีเซ็ตตัวนับรอบ" })

-- TAB 4: AUTO CHECK
local AutoCheckTab = Window:CreateTab("Auto Check", false, false)
local AutoCheckPage = AutoCheckTab:CreatePage("HumanCheck")
local AutoCheckCard = AutoCheckPage:CreateSection("HumanCheck Color Minigame")

AutoCheckCard:AddToggle("AutoCheckToggle", false, function(state)
    autoCheckEnabled = state
    humanStatus(state and "เปิดใช้งาน Auto Check" or "ปิดใช้งาน Auto Check")
end, { Title = "Auto Check (HumanCheck)", Description = "ตอบมินิเกมยืนยันตัวตนอัตโนมัติ" })

AutoCheckCard:AddButton("Reset Token", function()
    answeredToken = {}
    humanStatus("รีเซ็ต token แล้ว")
end, { Title = "RESET TOKEN", Description = "ล้างสถานะการตอบที่ค้างอยู่" })

AutoCheckCard:AddButton("Test Status", function()
    local gs = ReplicatedStorage:FindFirstChild("GuardSystem")
    local hc = gs and gs:FindFirstChild("HumanCheck")
    humanStatus("GuardSystem: " .. tostring(gs ~= nil) .. " | HumanCheck: " .. tostring(hc ~= nil))
end, { Title = "TEST STATUS", Description = "ตรวจสอบว่าพบ RemoteEvent หรือไม่" })

-- TAB 5: AUTO CRAFT ALUMINA (NEW)
local CraftTab = Window:CreateTab("Auto Craft", false, false)
local CraftPage = CraftTab:CreatePage("Alumina")
local CraftCard = CraftPage:CreateSection("Auto Craft Alumina")

CraftCard:AddToggle("AutoCraftToggle", false, function(state)
    if state then
        startAutoCraft()
        Library:Notify({ Title = "Auto Craft", Desc = "เริ่มคราฟต์ Alumina", Be = "Success" })
    else
        stopAutoCraft()
        Library:Notify({ Title = "Auto Craft", Desc = "หยุดคราฟต์ Alumina", Be = "Warning" })
    end
end, { Title = "Start Auto Craft", Description = "คราฟต์ Alumina อัตโนมัติ (size 57, cls auto)" })

CraftCard:AddButton("Stop Craft", function()
    stopAutoCraft()
    Library:Notify({ Title = "Stopped", Desc = "หยุด Auto Craft แล้ว", Be = "Warning" })
end, { Title = "STOP CRAFT", Description = "หยุดระบบคราฟต์", Confirm = true })

CraftCard:AddButton("Reset Count", function()
    craftCount = 0
    craftLastStatus = "Idle"
    Library:Notify({ Title = "Reset", Desc = "รีเซ็ตตัวนับแล้ว", Be = "Success" })
end, { Title = "RESET CRAFT COUNT", Description = "รีเซ็ตจำนวนที่คราฟต์" })

CraftCard:AddSlider("CraftDelay", 1, 50, craftDelay * 10, function(v)
    craftDelay = v / 10
end, { Title = "Craft Delay (x0.1s)", Description = "ดีเลย์ระหว่างการคราฟต์ (0.1 - 5.0 วินาที)" })

CraftCard:AddIndicator("CraftCount", false, function() return craftCount end,
    { Title = "Crafted Count", Description = "จำนวนที่คราฟต์แล้ว" })

CraftCard:AddIndicator("CraftStatus", false, function() return craftLastStatus end,
    { Title = "Status", Description = "สถานะล่าสุด" })

-- TAB 6: SETTINGS
local SettingsTab = Window:CreateTab("Settings", false, false)
local SettingsPage = SettingsTab:CreatePage("Settings")
local FarmSettingsCard = SettingsPage:CreateSection("Walking Farm Settings")

FarmSettingsCard:AddSlider("HoldETime", 1, 10, holdTime, function(v) holdTime = v end,
    { Title = "Hold E Time", Description = "เวลากด E ค้าง" })

FarmSettingsCard:AddSlider("SpamETime", 1, 10, spamTime, function(v) spamTime = v end,
    { Title = "Spam E Time", Description = "เวลากด E รัว" })

FarmSettingsCard:AddSlider("SpamSpeed", 1, 20, spamInterval * 100, function(v) spamInterval = v / 100 end,
    { Title = "Spam Speed", Description = "ความเร็วการกดรัว" })

FarmSettingsCard:AddSlider("LoopCooldown", 1, 120, cooldownTime, function(v) cooldownTime = v end,
    { Title = "Loop Cooldown", Description = "เวลาพักหลังครบ 4 จุด" })

FarmSettingsCard:AddSlider("ArrivalDistance", 1, 10, arrivalDistance, function(v) arrivalDistance = v end,
    { Title = "Arrival Distance", Description = "ระยะที่ถือว่าเดินถึงจุด" })

FarmSettingsCard:AddSlider("MoveTimeout", 5, 60, moveTimeout, function(v) moveTimeout = v end,
    { Title = "Move Timeout", Description = "เวลารอแต่ละจุด (วินาที)" })

local RefinerySettingsCard = SettingsPage:CreateSection("Oil Refinery Settings")

RefinerySettingsCard:AddSlider("RefineryEDelay", 1, 100, refineryEDelay * 100, function(v) refineryEDelay = v / 100 end,
    { Title = "Refinery E Delay", Description = "ดีเลย์ก่อนกด E ในมินิเกม (0.01 - 1.00 วินาที)" })

RefinerySettingsCard:AddSlider("RefineryRounds", 1, 10, refineryMaxRounds, function(v) refineryMaxRounds = v end,
    { Title = "Refinery Rounds", Description = "จำนวนรอบที่วนครบทั้ง 4 เครื่อง" })

RefinerySettingsCard:AddSlider("RefineryCooldown", 1, 120, refineryCooldown, function(v) refineryCooldown = v end,
    { Title = "Refinery Cooldown", Description = "เวลาพักหลังครบจำนวนรอบ (วินาที)" })

RefinerySettingsCard:AddSlider("RefineryArrival", 1, 10, refineryArrivalDistance, function(v) refineryArrivalDistance = v end,
    { Title = "Refinery Arrival Distance", Description = "ระยะเดินถึงเครื่องกลั่น" })

RefinerySettingsCard:AddSlider("RefineryMoveTimeout", 5, 60, refineryMoveTimeout, function(v) refineryMoveTimeout = v end,
    { Title = "Refinery Move Timeout", Description = "เวลารอการเดินแต่ละจุด (วินาที)" })

local ControlCard = SettingsPage:CreateSection("Controls")

ControlCard:AddButton("Stop All", function()
    stopAllFarm()
    stopAutoRefinery()
    stopAutoCraft()
    Library:Notify({ Title = "Stopped", Desc = "หยุดทุกระบบแล้ว", Be = "Warning" })
end, { Title = "STOP ALL", Description = "หยุดทุกระบบ (Farm + Refinery + Craft)", Confirm = true })

-- Config Manager
local ConfigTab = Window:CreateTab("Config", false, false)
local ConfigPage = ConfigTab:CreatePage("Config")
local ConfigCard = ConfigPage:CreateSection("Save / Load")

ConfigCard:AddConfigManager("oreFarmSaves")

-- Indicator
local HomeTab = Window:CreateTab("Home", false, false)
local HomePage = HomeTab:CreatePage("Info")
local HomeCard = HomePage:CreateSection("Status")

HomeCard:AddIndicator("PlayerCount", false, function() return #Players:GetPlayers() end,
    { Title = "Player Count", Description = "จำนวนผู้เล่นในเซิร์ฟเวอร์" })

HomeCard:AddButton("Credits", function()
    Library:Notify({ Title = "Credits", Desc = "น้องโอ๊ตลูกโต", Be = "Success" })
end, { Title = "Show Credits", Description = "แสดงเครดิต" })

--==================================================
-- FINAL NOTIFY
--==================================================

Library:Notify({
    Title = "Loaded",
    Desc = "MULTI ORE FARM + REFINERY + AUTO CHECK + AUTO CRAFT",
    Be = "Success"
})

print("================================")
print("MULTI ORE + OIL REFINERY + AUTO CHECK + AUTO CRAFT")
print("ZyronX UI Version (Default Theme) Loaded")
print("================================")
