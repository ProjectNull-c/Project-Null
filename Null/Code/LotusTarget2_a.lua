-- part A
-- Lotus Target2 module for Lucifer
-- Loaded in isolated chunk (own 200 local register limit)
-- Expects globals: Library, Tabs, Options, LocalPlayer (or Players.LocalPlayer), getgenv

local Tabs = Tabs
local Library = Library
local Options = Options
local LocalPlayer = LocalPlayer or game:GetService("Players").LocalPlayer

    getgenv().LotusTargetTab = Tabs.Target2

    local me = LocalPlayer
    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local Workspace = game:GetService("Workspace")

function remote(folderName, childName)
    local folder = ReplicatedStorage:WaitForChild(folderName, 10)
    return folder and folder:WaitForChild(childName, 10)
end

local ClaimRemote = remote("GrabEvents", "SetNetworkOwner")
local ReleaseRemote = remote("GrabEvents", "DestroyGrabLine")
local StickyRemote = remote("PlayerEvents", "StickyPartEvent")
local SpawnRemote = remote("MenuToys", "SpawnToyRemoteFunction")
local DestroyRemote = remote("MenuToys", "DestroyToy")
local RagdollRemote = remote("CharacterEvents", "RagdollRemote")

local picked = {}
local opt = {
    On = false,
    Height = 15,
    ReleaseWait = "0.2秒後",
    VoidLoop = false,
    PenKill = false,
    RemoveGucci = false,
    DestroyFood = false,
    RemoveInvisibility = false,
    RagdollInRG = false,
}
local alive = true
local generation = 0
local claiming = false
local spawning = false
local boardBusy = false
local boardPreparing = false
local held = {}
local heldIndex = {}
local stage = {}
local busyDown = {}
local busyStrip = {}
local brokenPlots = {}
local removeGucci, destroyFood, removeInvisibility
local connections = {}

local setStatus

function notify(title, text)
    pcall(function()
        if Library and Library.Notify then
            Library:Notify({ Title = tostring(title), Description = tostring(text or ""), Time = 3 })
        end
    end)
end

function partsOf(player)
    if not player then
        player = me
    end
    local char = player.Character
    if not char then
        return nil, nil, nil
    end
    local root = char:FindFirstChild("realHrp") or char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChild("Humanoid")
    return char, root, hum
end

function flag(player, name)
    local v = player and player:FindFirstChild(name)
    return v and v.Value == true
end

function zeroVel(part)
    if part and part:IsA("BasePart") then
        if part.AssemblyAngularVelocity ~= Vector3.zero then
            part.AssemblyAngularVelocity = Vector3.zero
        end
        if part.AssemblyLinearVelocity ~= Vector3.zero then
            part.AssemblyLinearVelocity = Vector3.zero
        end
    end
end

function ownerIsMe(part)
    if not part or not part:IsA("BasePart") then
        return false
    end
    local head = (part.Name == "HumanoidRootPart" or part.Name == "realHrp") and part.Parent
        and part.Parent:FindFirstChild("Head")
    local mark = head and head:FindFirstChild("PartOwner")
    if mark and mark.Value == me.Name then
        return true
    end
    mark = part:FindFirstChild("PartOwner")
    if mark then
        return mark.Value == me.Name
    end
    local any = part.Parent and part.Parent:FindFirstChild("PartOwner", true)
    return any ~= nil and any.Value == me.Name
end

function physicsOwnerIsMe(part)
    if not part or not part:IsA("BasePart") then
        return false
    end
    local root = part.AssemblyRootPart or part
    return not root.Anchored and root.ReceiveAge == 0
end

function grab(part, base)
    local _, myRoot, myHum = partsOf()
    if not myRoot or not myHum or myHum.Health == 0 then
        return
    end
    if not part or not part.Parent or not part:IsA("BasePart") then
        return
    end
    local from = (base or myRoot.CFrame) * CFrame.new(0, 1.593, 0)
    local cf = CFrame.new(from.Position, part.Position)
    ClaimRemote:FireServer(part, cf)
end

function release(part)
    if part then
        ReleaseRemote:FireServer(part)
    end
end

function setRepRoot(part, value)
    if not part then
        return
    end
    if typeof(sethiddenproperty) == "function" then
        pcall(sethiddenproperty, part, "PhysicsRepRootPart", value)
    end
end

function myToys()
    return Workspace:FindFirstChild(me.Name .. "SpawnedInToys")
end

function destroyToy(model)
    if model and typeof(model) == "Instance" and model:IsA("Model") then
        DestroyRemote:FireServer(model)
    end
end

function startSpoof(getFake)
    local char, root = partsOf()
    local head = char and char:FindFirstChild("Head")
    if not root or not head then
        return nil
    end
    local seenRoot, seenHead = root.CFrame, head.CFrame
    local fake = getFake()
    local bindName = "KickSpoof" .. tostring(math.random(100000, 999999))
    RunService:BindToRenderStep(bindName, Enum.RenderPriority.Camera.Value - 1, function()
        if root.Parent then
            root.CFrame = seenRoot
        end
        if head.Parent then
            head.CFrame = seenHead
        end
    end)
    local conn = RunService.Heartbeat:Connect(function()
        if root.Parent then
            seenRoot = root.CFrame
        end
        if head.Parent then
            seenHead = head.CFrame
        end
        fake = getFake()
        if root.Parent then
            root.CFrame = fake
        end
        if head.Parent then
            head.CFrame = fake
        end
    end)
    return function()
        pcall(function()
            RunService:UnbindFromRenderStep(bindName)
        end)
        conn:Disconnect()
        if head.Parent then
            head.CFrame = seenHead
        end
        if root.Parent then
            root.CFrame = seenRoot
        end
    end, function()
        return fake
    end
end

function spawnToy(name)
    if spawning then
        return nil
    end
    local _, myRoot = partsOf()
    local folder = myToys()
    if not myRoot or not folder then
        return nil
    end
    local inOthersPlot = flag(me, "InPlot") and not flag(me, "InOwnedPlot")
    if inOthersPlot and claiming then
        return nil
    end
    spawning = true
    if inOthersPlot then
        claiming = true
    end

    local canSpawn = me:FindFirstChild("CanSpawnToy")
    local waitStart = tick()
    while canSpawn and canSpawn.Value == false and tick() - waitStart < 5 do
        task.wait()
    end

    local basePos
    if inOthersPlot then
        basePos = Vector3.new(0, 25, 0)
    else
        basePos = myRoot.Position + Vector3.new(0, 15, 0)
    end
    local spawnCF = CFrame.new(basePos) + Vector3.new(0, 0, 20)
    local rot = Vector3.zero
    local orient = Workspace:FindFirstChild("RotateOrientPart")
    if orient then
        rot = orient.Rotation
    end

    local got = nil
    local conn = folder.ChildAdded:Connect(function(child)
        if child.Name == name and not got then
            got = child
        end
    end)

    local stopSpoof = nil
    if inOthersPlot then
        stopSpoof = startSpoof(function()
            return CFrame.new(0, 10, 0)
        end)
    end

    task.spawn(function()
        pcall(function()
            SpawnRemote:InvokeServer(name, spawnCF, rot)
        end)
    end)

    local start = tick()
    while not got and tick() - start < 1.3 do
        RunService.Heartbeat:Wait()
        if inOthersPlot then
            task.spawn(function()
                pcall(function()
                    SpawnRemote:InvokeServer(name, spawnCF, rot)
                end)
            end)
        end
    end

    if stopSpoof then
        stopSpoof()
    end
    conn:Disconnect()
    spawning = false
    if inOthersPlot then
        claiming = false
    end
    return got
end

function plotOf(player)
    local plots = Workspace:FindFirstChild("Plots")
    if not plots then
        return nil
    end
    for _, plot in ipairs(plots:GetChildren()) do
        local area = plot:FindFirstChild("PlotArea")
        if area then
            for _, part in ipairs(Workspace:GetPartsInPart(area)) do
                if Players:GetPlayerFromCharacter(part.Parent) == player then
                    return plot
                end
            end
        end
    end
    return nil
end

local claimPart

function breakPlotOf(player)
    if not flag(player, "InPlot") then
        return true
    end
    local plot = plotOf(player)
    if not plot then
        return nil
    end
    if brokenPlots[plot.Name] then
        return true
    end
    local area = plot:FindFirstChild("PlotArea")
    if not area then
        return nil
    end
    local shuriken = spawnToy("NinjaShuriken")
    if not shuriken then
        return nil
    end
    local sticky = shuriken:WaitForChild("StickyPart", 0.4)
    local weld = sticky and sticky:WaitForChild("StickyWeld", 0.4)
    if not weld or not claimPart(sticky) then
        destroyToy(shuriken)
        return nil
    end
    local huge = 1099511627776
    if plot.Name == "Plot5" then
        huge = 2147483648
    end
    StickyRemote:FireServer(sticky, area, CFrame.new(huge, huge, huge))
    local start = tick()
    while tick() - start < 0.8 do
        task.wait()
        if weld.Part1 == area and not flag(player, "InPlot") then
            break
        end
        if not weld.Parent then
            break
        end
    end
    if not weld.Parent or weld.Part1 ~= area or flag(player, "InPlot") then
        destroyToy(shuriken)
        return nil
    end
    brokenPlots[plot.Name] = shuriken
    shuriken.Destroying:Once(function()
        brokenPlots[plot.Name] = nil
    end)
    return shuriken
end

claimPart = function(part, timeout, allowDead, partOwnerOnly)
    local char, myRoot, myHum = partsOf()
    local head = char and char:FindFirstChild("Head")
    local ragdolled = myHum and myHum:FindFirstChild("Ragdolled")
    if not head or not ragdolled or not myRoot or not myHum or myHum.Health == 0 then
        return false
    end
    if not part or not part:IsA("BasePart") or not part.Parent then
        return false
    end
    local spawnLoc = Workspace:FindFirstChild("SpawnLocation")
    if spawnLoc and (part.Position - spawnLoc.Position).Magnitude > 10000000 then
        return false
    end
    if ownerIsMe(part) and (partOwnerOnly or physicsOwnerIsMe(part)) then
        return true
    end
    if claiming then
        return false
    end

    local far = (myRoot.Position - part.Position).Magnitude >= 31
    local breaker = nil
    if part.Name == "HumanoidRootPart" or part.Name == "realHrp"
        or part.Name == "Torso" then
        local owner = part.Parent and Players:FindFirstChild(part.Parent.Name)
        if owner then
            local _, _, ownerHum = partsOf(owner)
            if not allowDead and (not ownerHum or ownerHum.Health == 0) then
                return false
            end
            if flag(owner, "InPlot") then
                breaker = breakPlotOf(owner)
                if not breaker then
                    return false
                end
            end
        end
    end

    claiming = true
    local stopSpoof, fakeOf = nil, nil
    if far then
        stopSpoof, fakeOf = startSpoof(function()
            return part.CFrame - Vector3.new(0, 22, 0)
        end)
    end

    local limit = timeout or 0.65
    local start = tick()
    grab(part, far and fakeOf() or nil)
    while alive and part.Parent
        and not (ownerIsMe(part) and (partOwnerOnly or physicsOwnerIsMe(part)))
        and myHum.Health ~= 0 and myRoot.Parent and tick() - start < limit do
        if partOwnerOnly then
            RunService.Stepped:Wait()
        else
            RunService.Heartbeat:Wait()
        end
        if not (ownerIsMe(part) and (partOwnerOnly or physicsOwnerIsMe(part))) then
            grab(part, far and fakeOf() or nil)
        end
    end

    if stopSpoof then
        stopSpoof()
    end
    if typeof(breaker) == "Instance" then
        task.delay(1, destroyToy, breaker)
    end
    claiming = false
    return ownerIsMe(part) and (partOwnerOnly or physicsOwnerIsMe(part))
end

function setCollisions(char, on)
    if not char then
        return
    end
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("BasePart") then
            if on then
                if child.Name == "Torso" or child.Name == "Head" then
                    if child.CanCollide ~= true then
                        child.CanCollide = true
                    end
                end
            else
                if child.CanCollide ~= false then
                    child.CanCollide = false
                end
                local limb = child:FindFirstChild("RagdollLimbPart")
                if limb and limb.CanCollide then
                    limb.CanCollide = false
                end
            end
            if child.Name ~= "HumanoidRootPart"
                and child.CustomPhysicalProperties ~= nil then
                child.CustomPhysicalProperties = nil
            end
        end
    end
end

local limbOffsets = {
    Head = CFrame.new(0, 1.5, 0),
    ["Left Arm"] = CFrame.new(-1.5, 0, 0),
    ["Right Arm"] = CFrame.new(1.5, 0, 0),
    ["Left Leg"] = CFrame.new(-0.5, -2, 0),
    ["Right Leg"] = CFrame.new(0.5, -2, 0),
    Torso = CFrame.new(),
}

function straightenLimbs(char)
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    local torso = char and char:FindFirstChild("Torso")
    if not hrp or not torso then
        return
    end
    local neck = torso:FindFirstChild("Neck")
    if neck and neck.Enabled then
        return
    end
    local look = hrp.CFrame.LookVector
    local flat = Vector3.new(look.X, 0, look.Z)
    if flat.Magnitude < 0.001 then
        return
    end
    local base = CFrame.lookAt(hrp.Position, hrp.Position + flat.Unit)
    for name, offset in pairs(limbOffsets) do
        local part = char:FindFirstChild(name)
        if part and part:IsA("BasePart") then
            local cf = base * offset
            if part.CFrame ~= cf then
                part.CFrame = cf
            end
            zeroVel(part)
        end
    end
end

function restoreJoints(char)
    if not char then
        return
    end
    local hum = char:FindFirstChild("Humanoid")
    local torso = char:FindFirstChild("Torso")
    local rag = hum and hum:FindFirstChild("Ragdolled")
    if not torso or not rag then
        return
    end
    if not rag.Value then
        for _, child in ipairs(torso:GetChildren()) do
            if child:IsA("Motor6D") then
                child.Enabled = true
            end
        end
    end
    if rag.Value then
        for _, name in ipairs({ "Left Leg", "Right Leg", "Left Arm", "Right Arm", "Head" }) do
            local part = char:FindFirstChild(name)
            local socket = part and part:FindFirstChild("BallSocketConstraint")
            if socket then
                socket.Enabled = true
            end
        end
    end
end

function ensureBoard()
    local folder = myToys()
    local board = folder and folder:FindFirstChild("HoldBoard")
    if not board then
        board = spawnToy("PalletLightBrown")
    end
    local sound = board and board:WaitForChild("SoundPart", 0.5)
    local main = sound and board:WaitForChild("Main", 0.5)
    if not main or not (ownerIsMe(sound) or claimPart(sound)) then
        destroyToy(board)
        return nil, nil, nil
    end
    board.Name = "HoldBoard"
    for _, d in ipairs(board:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Transparency = 1
            d.CanCollide = false
            d.CanTouch = true
            d.CastShadow = false
        elseif d:IsA("Decal") or d:IsA("Texture") then
            d.Transparency = 1
        end
    end
    if not main:FindFirstChild("BoardSlam") then
        local slam = Instance.new("BodyPosition")
        slam.Name = "BoardSlam"
        slam.D = 800
        slam.P = 40000
        slam.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
        slam.Position = main.Position
        slam.Parent = main
    end
    if not main:FindFirstChild("BoardSpin") then
        local gyro = Instance.new("BodyGyro")
        gyro.Name = "BoardSpin"
        gyro.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
        gyro.D = 500
        gyro.P = 8000
        gyro.CFrame = main.CFrame
        gyro.Parent = main
    end
    if not sound:FindFirstChild("BoardHitVel") then
        local bv = Instance.new("BodyVelocity")
        bv.Name = "BoardHitVel"
        bv.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
        bv.Velocity = Vector3.zero
        bv.Parent = sound
    end
    return board, sound, main
end

function prepareBoard()
    if boardBusy or boardPreparing then
        return
    end
    local folder = myToys()
    if folder and folder:FindFirstChild("HoldBoard") then
        return
    end
    boardPreparing = true
    task.spawn(function()
        ensureBoard()
        boardPreparing = false
    end)
end

function stopBoardFollow()
    boardFollowTarget = nil
    if boardFollowConn then
        pcall(function()
            boardFollowConn:Disconnect()
        end)
        boardFollowConn = nil
    end
    local folder = myToys()
    local board = folder and folder:FindFirstChild("HoldBoard")
    if board then
        local sound = board:FindFirstChild("SoundPart")
        local main = board:FindFirstChild("Main")
        if sound then
            sound.CanCollide = false
            zeroVel(sound)
        end
        if main then
            main.CanCollide = false
            zeroVel(main)
        end
    end
end

function startBoardFollow(player)
    boardFollowTarget = player
    if boardFollowConn then
        return
    end
    boardFollowConn = RunService.RenderStepped:Connect(function()
        if not alive or not opt.On then
            stopBoardFollow()
            return
        end
        -- Kick用。Void Loop 単独のときはパレットを動かさない
        if opt.VoidLoop and not opt.On then
            return
        end
        local target = boardFollowTarget
        if not target or not held[target] then
            target = nil
            for p in pairs(held) do
                target = p
                break
            end
            boardFollowTarget = target
        end
        if not target then
            return
        end
        local char, root, hum = partsOf(target)
        if not char or not root or not hum or hum.Health <= 0 then
            return
        end
        local board, sound, main = ensureBoard()
        if not board or not sound or not main then
            return
        end
        if not ownerIsMe(sound) then
            claimPart(sound, 0.35, true)
        end
        local slam = main:FindFirstChild("BoardSlam")
        local hitVel = sound:FindFirstChild("BoardHitVel")
        sound.CanCollide = true
        main.CanCollide = true
        sound.CFrame = root.CFrame
        main.CFrame = root.CFrame * CFrame.new(0, 0.5, 0)
        sound.AssemblyLinearVelocity = Vector3.zero
        sound.AssemblyAngularVelocity = Vector3.zero
        main.AssemblyLinearVelocity = Vector3.zero
        main.AssemblyAngularVelocity = Vector3.zero
        if slam then
            slam.D = 1500
            slam.P = 50000
            slam.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
            slam.Position = root.Position
        end
        if hitVel then
            hitVel.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
            hitVel.Velocity = Vector3.new(0, -80, 0)
        end
        local rag = hum:FindFirstChild("Ragdolled")
        if RagdollRemote and root and (not rag or not rag.Value) then
            pcall(function()
                RagdollRemote:FireServer(root, 0)
            end)
        end
    end)
    table.insert(connections, boardFollowConn)
end

function knockDown(player)
    if not player then
        return
    end
    -- Kick側のみ。Void単独ではパレット使わない
    if opt.VoidLoop and not opt.On then
        return
    end
    startBoardFollow(player)
    if busyDown[player] then
        return
    end
    busyDown[player] = true
    task.spawn(function()
        local char, root, hum = partsOf(player)
        if not char or not root or not hum then
            busyDown[player] = nil
            return
        end
        local rag = hum:FindFirstChild("Ragdolled")
        local board, sound, main = ensureBoard()
        if not board or not sound or not main then
            busyDown[player] = nil
            return
        end
        local started = tick()
        while alive and opt.On and held[player] and main.Parent and char.Parent
            and tick() - started <= 1.2 do
            sound.CanCollide = true
            main.CanCollide = true
            sound.CFrame = root.CFrame
            sound.AssemblyLinearVelocity = Vector3.zero
            sound.AssemblyAngularVelocity = Vector3.zero
            if RagdollRemote then
                pcall(function()
                    RagdollRemote:FireServer(root, 0)
                end)
            end
            if rag and rag.Value then
                break
            end
            RunService.Heartbeat:Wait()
        end
        busyDown[player] = nil
    end)
end

function nicePart(model)
    if not model or not model:IsA("Model") then
        return nil
    end
    local first = nil
    for _, part in ipairs(model:QueryDescendants("BasePart")) do
        if part.CanQuery and not part.Anchored and part.Name ~= "Button" then
            first = first or part
            if (part.AssemblyRootPart or part) == part then
                return part
            end
        end
    end
    return first
end

function stripAttached(player)
    if busyStrip[player] then
        return
    end
    local char = partsOf(player)
    if not char or not char.Parent then
        return
    end
    busyStrip[player] = true
    task.spawn(function()
        local plotItems = Workspace:FindFirstChild("PlotItems")
        for _, part in ipairs(char:QueryDescendants("BasePart")) do
            if part.Parent then
                for _, joined in ipairs(part:GetConnectedParts()) do
                    if joined.Name == "StickyPart" then
                        for _, child in ipairs(joined:GetChildren()) do
                            if child:IsA("TouchInterest") then
                                child:Destroy()
                            end
                        end
                        local model = joined.Parent
                        local target = model and nicePart(model)
                        if target and not (plotItems and target:IsDescendantOf(plotItems)) then
                            grab(target)
                        end
                    end
                end
            end
        end

        local folder = Workspace:FindFirstChild(player.Name .. "SpawnedInToys")
        local root = char:FindFirstChild("HumanoidRootPart")
            or char:FindFirstChild("Torso")
        if folder and root then
            for _, model in ipairs(folder:GetChildren()) do
                if model:IsA("Model")
                    and (model:GetPivot().Position - root.Position).Magnitude < 10 then
                    local target = nicePart(model)
                    if target then
                        setCollisions(model, false)
                        grab(target)
                        if not model:FindFirstChild("StickyPart") then
                            if not target:FindFirstChild("DropPush") then
                                local push = Instance.new("BodyVelocity")
                                push.Name = "DropPush"
                                push.Velocity = Vector3.new(0, -50000, 0)
                                push.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
                                push.Parent = target
                            end
                            local pivot = model:GetPivot()
                            local delta = CFrame.new(0, -50000, 0) * pivot:Inverse()
                            for _, part in ipairs(model:QueryDescendants("BasePart")) do
                                local asm = part.AssemblyRootPart
                                if asm and not part.Anchored and not asm.Anchored then
                                    part.CFrame = delta * part.CFrame
                                end
                            end
                            task.delay(1, release, target)
                        end
                    end
                end
            end
        end
        busyStrip[player] = nil
    end)
end

local scheduleRelease
local pcldOf = {}
local pcldState = {}

function isWaitingPCLD(part)
    return part and part.Position == Vector3.zero
end

function updatePCLDAssignments()
    local players, positions = {}, {}
    for _, player in ipairs(Players:GetPlayers()) do
        local _, root, hum = partsOf(player)
        if root and hum and hum.Health > 0 then
            table.insert(players, player)
            table.insert(positions, root.Position)
        end
    end
    local seen = {}
    for _, part in ipairs(Workspace:GetChildren()) do
        if part:IsA("BasePart")
            and part.Name == "PlayerCharacterLocationDetector" then
            seen[part] = true
            local state = pcldState[part]
            if not state then
                state = { Hits = 0 }
                pcldState[part] = state
            end
            if isWaitingPCLD(part) then
                if state.Player and pcldOf[state.Player] == part then
                    pcldOf[state.Player] = nil
                end
                state.Player, state.Candidate, state.Hits = nil, nil, 0
            elseif state.Player then
                if state.Player.Parent == Players then
                    pcldOf[state.Player] = part
                else
                    if pcldOf[state.Player] == part then
                        pcldOf[state.Player] = nil
                    end
                    state.Player, state.Candidate, state.Hits = nil, nil, 0
                end
            else
                local best, bestDist, secondDist = nil, math.huge, math.huge
                for i, player in ipairs(players) do
                    local dist = (part.Position - positions[i]).Magnitude
                    if dist < bestDist then
                        secondDist, bestDist, best = bestDist, dist, player
                    elseif dist < secondDist then
                        secondDist = dist
                    end
                end
                if best and not pcldOf[best] and bestDist <= 6
                    and secondDist - bestDist >= 0.75 then
                    if state.Candidate == best then
                        state.Hits += 1
                    else
                        state.Candidate, state.Hits = best, 1
                    end
                    if state.Hits >= 3 then
                        state.Player, state.Candidate, state.Hits = best, nil, 0
                        pcldOf[best] = part
                    end
                else
                    state.Candidate, state.Hits = nil, 0
                end
            end
        end
    end
    for part, state in pairs(pcldState) do
        if not seen[part] or not part.Parent then
            if state.Player and pcldOf[state.Player] == part then
                pcldOf[state.Player] = nil
            end
            pcldState[part] = nil
        end
    end
end

function pcldFor(player)
    local part = pcldOf[player]
    if part and part.Parent and not isWaitingPCLD(part) then
        return part
    end
    return nil
end

function holdPCLD(player, spot)
    return pcldFor(player)
end

function unholdPCLD(player)
end

local antiGrabSince = {}
local antiGrabActive = {}
local antiGrabSpot = {}
local antiGrabPinConns = {}
local lastAntiGrabAct = {}
local noReleaseParts = setmetatable({}, { __mode = "k" })

function stopAntiGrabPin(player)
    local conns = antiGrabPinConns[player]
    if conns then
        for _, conn in ipairs(conns) do
            pcall(function()
                conn:Disconnect()
            end)
        end
        antiGrabPinConns[player] = nil
    end
    antiGrabActive[player] = nil
    antiGrabSince[player] = nil
    antiGrabSpot[player] = nil
end

function pinAntiGrab(player)
    local spot = antiGrabSpot[player]
    if not spot or not alive or not opt.On
        or not held[player] then
        return
    end
    local char, root, hum = partsOf(player)
    if not char or not root or not hum or hum.Health <= 0 then
        return
    end
    local torso = char:FindFirstChild("Torso")
    local head = char:FindFirstChild("Head")
    if ownerIsMe(root) and physicsOwnerIsMe(root) then
        root.CFrame = CFrame.new(spot)
        zeroVel(root)
        if torso then
            torso.CFrame = CFrame.new(spot)
            zeroVel(torso)
        end
        if head then
            head.CFrame = CFrame.new(spot + Vector3.new(0, 1.5, 0))
            zeroVel(head)
        end
        setRepRoot(root, root)
    end
end

function startAntiGrabPin(player)
    if antiGrabPinConns[player] then
        return
    end
    antiGrabPinConns[player] = {
        RunService.RenderStepped:Connect(function()
            pinAntiGrab(player)
        end),
        RunService.Stepped:Connect(function()
            pinAntiGrab(player)
        end),
    }
end

function detectAntiGrab(player, char, root, hum, spot, pcld)
    local torso = char:FindFirstChild("Torso")
    local anchored = root.Anchored or (torso and torso.Anchored)
    local seated = hum.Sit or hum.SeatPart ~= nil
    local rootStuck = (root.Position - spot).Magnitude > 6
    local pcldStuck = pcld and (pcld.Position - spot).Magnitude > 6
    local notOwner = not ownerIsMe(root) and not physicsOwnerIsMe(root)
    local isHeld = flag(player, "IsHeld")
    local suspected = anchored or seated
        or (rootStuck and pcldStuck)
        or (isHeld and rootStuck and notOwner)
    if not suspected then
        antiGrabSince[player] = nil
        if antiGrabActive[player] then
            stopAntiGrabPin(player)
            noReleaseParts[root] = nil
        end
        return false
    end
    if not antiGrabSince[player] then
        antiGrabSince[player] = tick()
    end
    return tick() - antiGrabSince[player] >= 0.5
end

function antiAntiGrab(player, char, root, hum, spot, pcld)
    antiGrabActive[player] = true
    antiGrabSpot[player] = spot
    startAntiGrabPin(player)
    noReleaseParts[root] = true
    root.Massless = false
    if hum.Sit then
        hum.Sit = false
    end
    for _, part in ipairs(char:GetChildren()) do
        if part:IsA("BasePart") then
            if part.Anchored then
                part.Anchored = false
            end
            part.CanCollide = false
        end
    end
    grab(root)
    pinAntiGrab(player)
    if tick() - (lastAntiGrabAct[player] or 0) < 1.5 then
        return
    end
    lastAntiGrabAct[player] = tick()
    stripAttached(player)
    local leftArm = char:FindFirstChild("Left Arm")
    local hasFood = false
    if leftArm then
        for _, part in ipairs(leftArm:GetConnectedParts()) do
            if part.Name == "HoldPart" then
                hasFood = true
                break
            end
        end
    end
    if hasFood and destroyFood then
        task.spawn(function()
            pcall(destroyFood, player)
        end)
    end
    if (hum.SeatPart or hum.Sit) and removeGucci then
        task.spawn(function()
            pcall(removeGucci, player, true)
        end)
    end
    if not claiming then
        task.spawn(function()
            if alive and opt.On and held[player] then
                claimPart(root, 1.2, true)
            end
        end)
    end
end

local HOLD_POS = "KickAP"
local HOLD_ROT = "KickAO"

function unhold(player)
    if not player then
        return
    end
    held[player] = nil
    heldIndex[player] = nil
    stage[player] = nil
    stopAntiGrabPin(player)
    unholdPCLD(player)
    local char, root, hum = partsOf(player)
    if root then
        local pos = root:FindFirstChild(HOLD_POS)
        if pos then
            pos:Destroy()
        end
        local rot = root:FindFirstChild(HOLD_ROT)
        if rot then
            rot:Destroy()
        end
        for _, child in ipairs(root:GetChildren()) do
            if child.Name == "KickAlign" or child.Name == "KickAlignAtt" then
                child:Destroy()
            end
        end
        local weld = root:FindFirstChild("WeldHRP")
        local rag = hum and hum:FindFirstChild("Ragdolled")
        if weld and rag and rag.Value then
            weld.Enabled = true
        end
        if physicsOwnerIsMe(root) then
            setRepRoot(root, nil)
        end
    end
    if char then
        task.spawn(restoreJoints, char)
        task.spawn(setCollisions, char, true)
    end
end

-- Resonance style fixed radius + tighter constraints
function holdSpot(myRoot, index, total)
    local height = opt.Height or 15
    if total <= 1 then
        return myRoot.Position + Vector3.new(0, height, 0)
    end
    local angle = (math.pi * 2 / total) * (index - 1)
    return myRoot.Position + Vector3.new(math.cos(angle) * 10, height, math.sin(angle) * 10)
end

function ensureHoldConstraints(root, spot)
    local posHold = root:FindFirstChild(HOLD_POS)
    local rotHold = root:FindFirstChild(HOLD_ROT)

    if not posHold or not posHold:IsA("BodyPosition") then
        if posHold then
            posHold:Destroy()
        end
        posHold = Instance.new("BodyPosition")
        posHold.Name = HOLD_POS
        posHold.Parent = root
    end

    if not rotHold or not rotHold:IsA("BodyGyro") then
        if rotHold then
            rotHold:Destroy()
        end
        rotHold = Instance.new("BodyGyro")
        rotHold.Name = HOLD_ROT
        rotHold.Parent = root
    end

    posHold.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
    posHold.P = 40000
    posHold.D = 120
    posHold.Position = spot

    rotHold.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
    rotHold.P = 8000
    rotHold.D = 200
    rotHold.CFrame = CFrame.new()

    return posHold, rotHold
end

function hardTeleport(part, targetCF)
    if not part or not part.Parent or not part:IsA("BasePart") then
        return false
    end
    if typeof(targetCF) == "Vector3" then
        targetCF = CFrame.new(targetCF)
    end
    if part.CFrame ~= targetCF then
        part.CFrame = targetCF
    end
    zeroVel(part)
    return true
end

scheduleRelease = function(root)
    if opt.ReleaseWait == "0.2秒後" then
        task.delay(0.2, function()
            if not noReleaseParts[root] then
                release(root)
            end
        end)
    else
        task.spawn(function()
            task.wait()
            if not noReleaseParts[root] then
                release(root)
            end
        end)
    end
end

function afterGrab(player, char, root)
    scheduleRelease(root)
    task.spawn(knockDown, player)
    task.spawn(stripAttached, player)
    setCollisions(char, false)
    straightenLimbs(char)
    task.delay(0.6, function()
        if alive and opt.On and table.find(picked, player.Name) ~= nil
            and physicsOwnerIsMe(root) then
            setRepRoot(root, root)
        end
    end)
end

function targets()
    local list = {}
    for i = 1, #picked do
        local name = picked[i]
        local player = name and Players:FindFirstChild(name)
        if player and player ~= me then
            table.insert(list, player)
        end
    end
    return list
end

function refreshStatus()
    if not setStatus then
        return
    end
    local list = targets()
    if opt.VoidLoop and not opt.On then
        if #list == 0 then
            setStatus("状態: Void Loop Kill中（敵を選んでください）")
        else
            local names = {}
            for _, player in ipairs(list) do
                table.insert(names, player.DisplayName)
            end
            setStatus("状態: Void Loop Kill中 " .. table.concat(names, " / "))
        end
        return
    end
    if not opt.On then
        setStatus("状態: 停止中")
        return
    end
    if #list == 0 then
        setStatus("状態: 敵を選んでください")
        return
    end
    local parts = {}
    for _, player in ipairs(list) do
        table.insert(parts, player.DisplayName .. "=" .. (stage[player] or "開始中"))
    end
    setStatus("状態: " .. table.concat(parts, " / ")
        .. (opt.VoidLoop and " / Void Loop Kill中" or ""))
end

function kickLoop(gen)
    local lastPlayers = {}
    while alive and gen == generation do
        task.wait()
        local list = targets()
        for player in pairs(lastPlayers) do
            local still = false
            for _, target in ipairs(list) do
                if target == player then
                    still = true
                    break
                end
            end
            if not still or not opt.On or flag(me, "InPlot") then
                unhold(player)
                lastPlayers[player] = nil
            end
        end
        if not opt.On or #list == 0 then
            task.wait(0.05)
            continue
        end
        if flag(me, "InPlot") then
            for _, player in ipairs(list) do
                stage[player] = "自分が家の中なので停止中"
            end
            task.wait(0.05)
            continue
        end
        local _, myRoot, myHum = partsOf()
        if not myRoot or not myHum or myHum.Health <= 0 then
            continue
        end
        for index, player in ipairs(list) do
            if not alive or gen ~= generation or not opt.On then
                break
            end
            local _, currentRoot, currentHum = partsOf()
            if not currentRoot or not currentHum or currentHum.Health <= 0
                or flag(me, "InPlot") then
                break
            end
            myRoot = currentRoot
            lastPlayers[player] = true
            local char, root, hum = partsOf(player)
            local torso = char and char:FindFirstChild("Torso")
            if not root or not hum or not torso or hum.Health <= 0 then
                unhold(player)
                stage[player] = "相手がいない/倒れてる"
            else
                held[player] = true
                heldIndex[player] = { index, #list }
                local spot = holdSpot(myRoot, index, #list)
                local posHold, rotHold = ensureHoldConstraints(root, spot)

                local weld = root:FindFirstChild("WeldHRP")
                if weld then
                    weld.Enabled = false
                end
