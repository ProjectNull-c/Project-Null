LocalPlayer = LocalPlayer or game:GetService('Players').LocalPlayer
-- part B

                posHold.Position = spot
                local dist = (myRoot.Position - root.Position).Magnitude
                if dist <= 33 then
                    grab(root)
                    stage[player] = physicsOwnerIsMe(root) and "固定中" or "掴み中"
                    afterGrab(player, char, root)
                else
                    if claimPart(root, 0.65, false, true) then
                        stage[player] = "連れてきた・固定中"
                        hardTeleport(root, CFrame.new(spot))
                        if torso then
                            hardTeleport(torso, CFrame.new(spot))
                        end
                        grab(root)
                        afterGrab(player, char, root)
                    else
                        stage[player] = "所有権が取れない"
                        setRepRoot(root, nil)
                    end
                end
                local rag = hum:FindFirstChild("Ragdolled")
                if rag and rag.Value and stage[player] then
                    stage[player] = stage[player] .. "・倒れてる"
                end
            end
            if opt.ReleaseWait ~= "0.2秒後" then
                task.wait()
            end
        end
    end
    for player in pairs(lastPlayers) do
        unhold(player)
    end
end

function loop(gen)
    task.spawn(kickLoop, gen)
    local holdConn = RunService.RenderStepped:Connect(function()
        if not alive or gen ~= generation or not opt.On then
            return
        end
        local _, myRoot = partsOf()
        if not myRoot then
            return
        end
        for player, info in pairs(heldIndex) do
            local _, root = partsOf(player)
            if root then
                local spot = holdSpot(myRoot, info[1], info[2])
                local posHold = root:FindFirstChild(HOLD_POS)
                if posHold and posHold:IsA("BodyPosition") then
                    posHold.Position = spot
                    if physicsOwnerIsMe(root) and (root.Position - spot).Magnitude > 1.5 then
                        root.CFrame = CFrame.new(spot)
                        zeroVel(root)
                    end
                end
                local alignPos = root:FindFirstChild("KickAlign")
                if alignPos and alignPos:IsA("AlignPosition") then
                    alignPos.Position = spot
                end
            end
        end
    end)
    table.insert(connections, holdConn)
    task.spawn(function()
        while alive and gen == generation do
            pcall(updatePCLDAssignments)
            task.wait(0.1)
        end
    end)
    while alive and gen == generation do
        refreshStatus()
        task.wait(0.15)
    end
end


local voidKilling = {}
local voidLoopSession = 0
local killCount = 0
local killCountsByPlayer = {}
local killCounted = setmetatable({}, { __mode = "k" })
local killAttempted = setmetatable({}, { __mode = "k" })
local killWatched = setmetatable({}, { __mode = "k" })
local lastKillChar = {}
local setKillCountText
local voidActiveThreads = {}
local voidDestroyThread = nil
local VOID_NAN = 0 / 0
local groundBreakCache = {}
local groundBreakOwnerCache = {}

function isPicked(player)
    return player ~= nil
        and table.find(picked, player.Name) ~= nil
end

function voidPivotTo(model, cf)
    if not model or not model:IsA("Model") then
        return false
    end
    local delta = cf * model:GetPivot():Inverse()
    local parts = model:GetDescendants()
    local upd = {}
    for i, v in ipairs(parts) do
        if v:IsA("BasePart") then
            local root = v.AssemblyRootPart
            if root and not v.Anchored and not root.Anchored then
                upd[i] = delta * v.CFrame
            end
        end
    end
    for k, v in pairs(upd) do
        parts[k].CFrame = v
    end
    return true
end

function getMyStandingParts()
    local result = {}
    local _, myRoot = partsOf()
    if not myRoot then
        return result
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { me.Character }
    params.IgnoreWater = true
    for _, off in ipairs({
        Vector3.new(0, 0, 0), Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0),
        Vector3.new(0, 0, 3), Vector3.new(0, 0, -3),
    }) do
        local hit = Workspace:Raycast(myRoot.Position + off, Vector3.new(0, -15, 0), params)
        if hit and hit.Instance and hit.Instance:IsA("BasePart") then
            result[hit.Instance] = true
        end
    end
    return result
end

function clientGroundBreak(position, radius, duration)
    if not position then
        return 0
    end
    radius = radius or 10
    duration = duration or 0.2
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local excludeList = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player.Character then
            table.insert(excludeList, player.Character)
        end
    end
    params.FilterDescendantsInstances = excludeList
    params.IgnoreWater = true
    local offsets = {
        Vector3.new(0, 0, 0), Vector3.new(radius, 0, 0), Vector3.new(-radius, 0, 0),
        Vector3.new(0, 0, radius), Vector3.new(0, 0, -radius),
        Vector3.new(radius, 0, radius), Vector3.new(-radius, 0, -radius),
        Vector3.new(radius, 0, -radius), Vector3.new(-radius, 0, radius),
    }
    local myParts = getMyStandingParts()
    local found, seen = {}, {}
    for _, off in ipairs(offsets) do
        local origin = position + off + Vector3.new(0, 6, 0)
        local hit = Workspace:Raycast(origin, Vector3.new(0, -80, 0), params)
        if hit and hit.Instance and hit.Instance:IsA("BasePart") and hit.Instance.CanCollide then
            if not myParts[hit.Instance] and not seen[hit.Instance] then
                seen[hit.Instance] = true
                table.insert(found, hit.Instance)
            end
        end
    end
    if #found == 0 then
        return 0
    end
    for _, part in ipairs(found) do
        pcall(function()
            ClaimRemote:FireServer(part, CFrame.new(part.Position))
        end)
        groundBreakOwnerCache[part] = true
        if part.CanCollide then
            groundBreakCache[part] = true
            part.CanCollide = false
        end
        pcall(function()
            local bv = Instance.new("BodyVelocity")
            bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
            bv.Velocity = Vector3.new(0, -5, 0)
            bv.Parent = part
            game:GetService("Debris"):AddItem(bv, 0.3)
        end)
    end
    task.delay(duration, function()
        for _, part in ipairs(found) do
            if part and part.Parent then
                if groundBreakCache[part] then
                    pcall(function()
                        part.CanCollide = true
                    end)
                    groundBreakCache[part] = nil
                end
                groundBreakOwnerCache[part] = nil
            end
        end
    end)
    return #found
end

function updateKillCountLabel()
    if setKillCountText then
        local lines = { "キルカウント: " .. killCount }
        local entries = {}
        for name, entry in pairs(killCountsByPlayer) do
            table.insert(entries, { name = name, display = entry.display, count = entry.count })
        end
        table.sort(entries, function(a, b)
            return a.count > b.count
        end)
        for _, entry in ipairs(entries) do
            table.insert(lines, entry.display .. " (@" .. entry.name .. "): " .. entry.count)
        end
        setKillCountText(table.concat(lines, "\n"))
    end
end

function resetKillCount()
    killCount = 0
    killCountsByPlayer = {}
    updateKillCountLabel()
end

function countKill(player, char)
    if not player or not char or killCounted[char] then
        return
    end
    killCounted[char] = true
    killCount += 1
    local entry = killCountsByPlayer[player.Name]
    if not entry then
        entry = { display = player.DisplayName, count = 0 }
        killCountsByPlayer[player.Name] = entry
    end
    entry.display = player.DisplayName
    entry.count += 1
    updateKillCountLabel()

    local killedPlayer = player.DisplayName .. " (@" .. player.Name .. ")"
    local msg = "%killedPlayer% をキルした (%killCount%回目 / 合計%totalKills%)"
    local enabled = true
    if getgenv then
        if getgenv().LotusKillNotifyEnabled == false then
            enabled = false
        end
        if type(getgenv().LotusKillNotifyTemplate) == "string" and getgenv().LotusKillNotifyTemplate ~= "" then
            msg = getgenv().LotusKillNotifyTemplate
        end
    end

    if enabled then
        msg = msg:gsub("%%killedPlayer%%", killedPlayer)
        msg = msg:gsub("%%killCount%%", tostring(entry.count))
        msg = msg:gsub("%%totalKills%%", tostring(killCount))
        notify("Kill", msg)
    end
end

function watchKill(player, char, hum)
    if not hum or killWatched[char] then
        return
    end
    killWatched[char] = true
    local conn = hum.Died:Connect(function()
        if killAttempted[char] and (opt.VoidLoop or opt.PenKill) and isPicked(player) then
            countKill(player, char)
        end
    end)
    table.insert(connections, conn)
end

function voidActive(player, session)
    return alive and opt.VoidLoop and voidLoopSession == session
        and isPicked(player)
end

function voidDestroy(player, char, hrp)
    hrp.Massless = false
    local _, _, hum = partsOf(player)
    if hum and hum.SeatPart then
        local weld = hum.SeatPart:FindFirstChild("SeatWeld")
        if weld then
            weld.Enabled = false
        end
        hum.Sit = false
    end
    local ping = me:GetNetworkPing()
    -- faster claim window
    local claimWait = math.clamp(ping * 1.1, 0.06, 0.18)
    local claimed = claimPart(hrp, claimWait, true, true)
    if not claimed then
        local torso = char:FindFirstChild("Torso")
        claimed = torso and claimPart(torso, claimWait, true, true)
    end
    if not claimed then
        local head = char:FindFirstChild("Head")
        claimed = head and claimPart(head, claimWait, true, true)
    end
    if not claimed then
        return false
    end
    task.spawn(function()
        pcall(clientGroundBreak, hrp.Position, 10, 0.12)
    end)
    pcall(function()
        Workspace.FallenPartsDestroyHeight = VOID_NAN
    end)
    -- immediate deep TP
    voidPivotTo(char, CFrame.new(0, -25000, 0))
    hrp.CFrame = CFrame.new(0, -25000, 0)
    zeroVel(hrp)
    hrp.AssemblyLinearVelocity = Vector3.new(0, -5000, 0)
    grab(hrp)
    task.spawn(function()
        for _ = 1, 12 do
            if not char.Parent or not hrp.Parent then
                break
            end
            for _, part in ipairs(char:GetChildren()) do
                if part:IsA("BasePart") then
                    part.Anchored = false
                    part.CanCollide = false
                end
            end
            voidPivotTo(char, CFrame.new(0, -25000, 0))
            hrp.CFrame = CFrame.new(0, -25000, 0)
            hrp.AssemblyLinearVelocity = Vector3.new(0, -5000, 0)
            grab(hrp)
            RunService.Heartbeat:Wait()
        end
    end)
    if voidDestroyThread then
        task.cancel(voidDestroyThread)
    end
    voidDestroyThread = task.delay(math.clamp(ping + 0.05, 0.08, 0.25), function()
        pcall(function()
            Workspace.FallenPartsDestroyHeight = -10000
        end)
        task.wait()
        pcall(function()
            Workspace.FallenPartsDestroyHeight = VOID_NAN
        end)
        voidDestroyThread = nil
    end)
    task.delay(0.5, release, hrp)
    return true
end

function voidKill(player)
    local char, hrp, hum = partsOf(player)
    if not char or not hrp or not hum or hum.Health == 0 or voidKilling[char] then
        return
    end
    local spawn = Workspace:FindFirstChild("SpawnLocation")
    if spawn and (spawn.Position - hrp.Position).Magnitude >= 15000 then
        return
    end
    voidKilling[char] = true
    killAttempted[char] = true
    lastKillChar[player] = char
    watchKill(player, char, hum)
    task.spawn(function()
        pcall(function()
            hum.BreakJointsOnDeath = false
            hum:ChangeState(Enum.HumanoidStateType.Dead)
        end)
        local ok = false
        for attempt = 1, 5 do
            if attempt == 2 and destroyFood then
                pcall(destroyFood, player)
            end
            if attempt == 3 and removeGucci then
                task.spawn(function()
                    pcall(removeGucci, player, true)
                end)
                task.wait(0.3)
            end
            if voidDestroy(player, char, hrp) then
                local started = tick()
                while char.Parent and player.Character == char
                    and tick() - started < 0.35 do
                    task.wait()
                end
                if not char.Parent or player.Character ~= char then
                    ok = true
                    break
                end
            end
            if not char.Parent or not hrp.Parent
                or player.Character ~= char then
                ok = true
                break
            end
            task.wait()
        end
        task.delay(ok and 0.05 or 0, function()
            voidKilling[char] = nil
        end)
    end)
end

if getgenv then getgenv().LotusVoidKill = voidKill end
function runVoidKillLoop(player, session)
    while voidActive(player, session) do
        if not player.Parent then
            break
        end
        local char, hrp, hum = partsOf(player)
        if char and hrp and hum and hum.Health > 0 then
            pcall(function()
                hum.BreakJointsOnDeath = false
                hum:ChangeState(Enum.HumanoidStateType.Dead)
            end)
            if not voidKilling[char] then
                voidKill(player)
            end
        end
        task.wait()
    end
end

function setVoidLoop(on)
    opt.VoidLoop = on
    voidLoopSession += 1
    local session = voidLoopSession
    voidActiveThreads = {}
    if not on then
        refreshStatus()
        return
    end
    pcall(function()
        Workspace.FallenPartsDestroyHeight = VOID_NAN
    end)
    for slot = 1, #picked do
        local name = picked[slot]
        local player = name and Players:FindFirstChild(name)
        if player and player ~= me then
            for _ = 1, 10 do
                task.spawn(function()
                    local deadline = tick() + 1
                    while tick() < deadline and voidActive(player, session) do
                        local char, hrp, hum = partsOf(player)
                        if char and hrp and hum and hum.Health > 0 then
                            pcall(function()
                                hum.BreakJointsOnDeath = false
                                hum:ChangeState(Enum.HumanoidStateType.Dead)
                            end)
                            if not voidKilling[char] then
                                voidKill(player)
                            end
                        end
                        task.wait()
                    end
                end)
            end
        end
    end
    task.spawn(function()
        while alive and opt.VoidLoop and voidLoopSession == session do
            for slot = 1, #picked do
                local name = picked[slot]
                local player = name and Players:FindFirstChild(name)
                if player and player ~= me and not voidActiveThreads[player] then
                    voidActiveThreads[player] = true
                    task.spawn(function()
                        runVoidKillLoop(player, session)
                        voidActiveThreads[player] = nil
                    end)
                end
            end
            RunService.Stepped:Wait()
        end
        voidActiveThreads = {}
    end)
    refreshStatus()
end

local voidRespawnConns = {}
function hookVoidRespawn(player)
    if player == me or voidRespawnConns[player] then
        return
    end
    local conn = player.CharacterAdded:Connect(function(newChar)
        if not alive or not opt.VoidLoop then
            return
        end
        if isPicked(player) then
            local prevChar = lastKillChar[player]
            if prevChar and prevChar ~= newChar
                and killAttempted[prevChar] and not killCounted[prevChar] then
                countKill(player, prevChar)
            end
            for _ = 1, 10 do
                task.spawn(function()
                    local deadline = tick() + 2.5
                    while tick() < deadline and alive and opt.VoidLoop
                        and isPicked(player) do
                        local char, hrp, hum = partsOf(player)
                        if not char or not hrp or not hum then
                            task.wait()
                            continue
                        end
                        if hum.Health <= 0 then
                            return
                        end
                        pcall(function()
                            hum.BreakJointsOnDeath = false
                            hum:ChangeState(Enum.HumanoidStateType.Dead)
                        end)
                        if not voidKilling[char] then
                            voidKill(player)
                        end
                        task.wait()
                    end
                end)
            end
        end
    end)
    voidRespawnConns[player] = conn
    table.insert(connections, conn)
end
for _, player in ipairs(Players:GetPlayers()) do
    hookVoidRespawn(player)
end
table.insert(connections, Players.PlayerAdded:Connect(hookVoidRespawn))

local penKillSession = 0
local penKillThreads = {}
function destroyPencils()
    local folder = myToys()
    if folder then
        for _, obj in ipairs(folder:GetChildren()) do
            if obj.Name == "ToolPencil" then
                destroyToy(obj)
            end
        end
    end
end
function penKillOnce(player)
    local char = player.Character
    local head = char and char:FindFirstChild("Head")
    if char then
        killAttempted[char] = true
        watchKill(player, char, char:FindFirstChildOfClass("Humanoid"))
    end
    local _, myRoot = partsOf()
    local folder = myToys()
    if not head or not myRoot or not folder then
        return
    end
    local pencil = nil
    local conn = folder.ChildAdded:Connect(function(child)
        if child.Name == "ToolPencil" then
            pencil = child
            conn:Disconnect()
        end
    end)
    task.spawn(function()
        pcall(function()
            SpawnRemote:InvokeServer("ToolPencil", myRoot.CFrame * CFrame.new(0, 14, 20), Vector3.zero)
        end)
    end)
    local started = tick()
    repeat
        task.wait()
    until pencil or tick() - started > 3 or not alive or not opt.PenKill
    pcall(function()
        conn:Disconnect()
    end)
    if not pencil then
        return
    end
    local sound = pencil:FindFirstChild("SoundPart")
    local sticky = pencil:FindFirstChild("StickyPart")
    if sound then
        for _ = 1, 5 do
            ClaimRemote:FireServer(sound, sound.CFrame)
        end
    end
    task.wait(0.05)
    if sticky and head.Parent then
        StickyRemote:FireServer(sticky, head, CFrame.new(0, 0 / 0, 0))
        StickyRemote:FireServer(sticky, head, CFrame.new(0, 0 / 0, 0))
        task.wait(0.5)
    end
end
function runPenKillLoop(player, session)
    while alive and opt.PenKill and penKillSession == session
        and isPicked(player) do
        local folder = myToys()
        local count = 0
        local welded = false
        local char = player.Character
        local head = char and char:FindFirstChild("Head")
        if folder then
            for _, obj in ipairs(folder:GetChildren()) do
                if obj.Name == "ToolPencil" then
                    count += 1
                    local sticky = obj:FindFirstChild("StickyPart")
                    local weld = sticky and sticky:FindFirstChild("StickyWeld")
                    if head and weld and weld.Part1 == head then
                        welded = true
                    end
                end
            end
        end
        if count == 0 or count >= 2 or (count == 1 and not welded) then
            destroyPencils()
            task.wait(0.05)
            penKillOnce(player)
        end
        task.wait(0.1)
    end
end
function setPenKill(on)
    opt.PenKill = on
    penKillSession += 1
    local session = penKillSession
    penKillThreads = {}
    if not on then
        destroyPencils()
        return
    end
    task.spawn(function()
        while alive and opt.PenKill and penKillSession == session do
            for slot = 1, #picked do
                local name = picked[slot]
                local player = name and Players:FindFirstChild(name)
                if player and player ~= me and not penKillThreads[player] then
                    penKillThreads[player] = true
                    task.spawn(function()
                        runPenKillLoop(player, session)
                        penKillThreads[player] = nil
                    end)
                end
            end
            task.wait(0.1)
        end
        penKillThreads = {}
    end)
end

local gucciDone = setmetatable({}, { __mode = "k" })
local gucciBusy = setmetatable({}, { __mode = "k" })
local gucciConns = {}
local methodsBusy = {}
local methodsLoopRunning = false

function getInventory(player)
    local spawned = Workspace:FindFirstChild(player.Name .. "SpawnedInToys")
    local plotItems = nil
    local plots = Workspace:FindFirstChild("Plots")
    local allPlotItems = Workspace:FindFirstChild("PlotItems")
    if plots and allPlotItems then
        for _, plot in ipairs(plots:GetChildren()) do
            local sign = plot:FindFirstChild("PlotSign")
            local owners = sign and sign:FindFirstChild("ThisPlotsOwners")
            if owners then
                for _, owner in ipairs(owners:GetChildren()) do
                    if owner:IsA("StringValue") and owner.Value == player.Name then
                        plotItems = allPlotItems:FindFirstChild(plot.Name)
                    end
                end
            end
        end
    end
    return spawned, plotItems
end

removeInvisibility = function(player)
    local _, root, hum = partsOf(player)
    if root then
        root.Massless = false
    end
    if hum and hum.Sit and hum.SeatPart then
        local seatWeld = hum.SeatPart:FindFirstChild("SeatWeld")
        if seatWeld and not seatWeld.Enabled then
            seatWeld.Enabled = true
        end
    end
end

function breakHoldable(model, timeout)
    local myChar, _, myHum = partsOf()
    local leftArm = myChar and myChar:FindFirstChild("Left Arm")
    local grip = leftArm and leftArm:FindFirstChild("LeftGripAttachment")
    local holdPart = model and model:FindFirstChild("HoldPart")
    local holdRemote = holdPart and holdPart:WaitForChild("HoldItemRemoteFunction", 0.45)
    local dropRemote = holdRemote and holdPart:WaitForChild("DropItemRemoteFunction", 0.45)
    local rigid = dropRemote and holdPart:WaitForChild("RigidConstraint", 0.45)
    if not (myChar and myHum and grip and holdRemote and dropRemote and rigid) then
        return false
    end
    rigid.Enabled = false
    local start = tick()
    while myChar.Parent and model.Parent and grip.Parent and rigid.Parent
        and rigid.Attachment1 ~= grip and tick() - start < (timeout or 0.6) do
        task.spawn(function()
            pcall(function()
                holdRemote:InvokeServer(model, myChar)
            end)
        end)
        task.wait()
    end
    if rigid.Attachment1 ~= grip then
        return false
    end
    task.spawn(function()
        pcall(function()
            dropRemote:InvokeServer(model)
        end)
    end)
    dropRemote:Destroy()
    local dropStart = tick()
    while rigid.Parent and rigid.Attachment1 == grip
        and tick() - dropStart <= 0.45 do
        RunService.Heartbeat:Wait()
    end
    return rigid.Parent ~= nil and rigid.Attachment1 ~= grip
end

destroyFood = function(player)
    local char = partsOf(player)
    local leftArm = char and char:FindFirstChild("Left Arm")
    local _, _, myHum = partsOf()
    if not leftArm or not myHum or myHum.Health == 0 then
        return
    end
    local myFolder = myToys()
    for _, part in ipairs(leftArm:GetConnectedParts()) do
        if part.Name == "HoldPart" and part.Parent
            and not (myFolder and part:IsDescendantOf(myFolder)) then
            breakHoldable(part.Parent, 1)
        end
    end
end

function resetGucciSeat(seat)
    gucciDone[seat] = nil
end

function removeGucciFromSeat(seat, targetRoot, breakFirst)
    if not seat or not seat.Parent or gucciBusy[seat] or gucciDone[seat] then
        return
    end
    if not (seat:IsA("VehicleSeat") or seat:IsA("Seat")) or seat.Occupant then
        return
    end
    local myChar, _, myHum = partsOf()
    if not myChar or not myHum or myHum.Health <= 0 then
        return
    end
    gucciBusy[seat] = true
    if (opt.RagdollInRG or breakFirst) and targetRoot then
        claimPart(targetRoot, 1.5)
    end
    if myHum.Sit then
        myHum.Sit = false
        task.wait(0.1)
    end
    local weldCut = false
    local controlCut = false
    if gucciConns[seat] then
        gucciConns[seat]:Disconnect()
        gucciConns[seat] = nil
    end
    gucciConns[seat] = myChar.ChildAdded:Connect(function(child)
        if child:IsA("LocalScript") and child.Name:lower():find("control") then
            child.Enabled = false
            child:Destroy()
            controlCut = true
        end
    end)
    local conn = seat.ChildAdded:Connect(function(child)
        if child.Name == "SeatWeld" then
            child.Enabled = false
            child:Destroy()
            weldCut = true
        end
    end)
    local start = tick()
    while not weldCut and tick() - start <= 0.5
        and seat.Parent and myHum.Health > 0 and alive do
        seat:Sit(myHum)
        RunService.Heartbeat:Wait()
    end
    myHum.Sit = false
    if weldCut then
        local waitStart = tick()
        while not controlCut and myChar.Parent and myHum.Health > 0
            and tick() - waitStart < 0.5 do
            task.wait()
        end
    end
    if gucciConns[seat] then
        gucciConns[seat]:Disconnect()
        gucciConns[seat] = nil
    end
    gucciBusy[seat] = nil
    if not weldCut then
        myHum.Sit = true
        task.wait(0.05)
        myHum.Sit = false
        conn:Disconnect()
        return
    end
    gucciDone[seat] = true
    conn:Disconnect()
    conn = seat.ChildAdded:Connect(function(child)
        local _, myRoot = partsOf()
        local myTorso = myChar and myChar:FindFirstChild("Torso")
        if child.Name == "SeatWeld" and child.Part1 ~= myTorso
            and child.Part1 ~= myRoot then
            gucciDone[seat] = nil
            conn:Disconnect()
        end
    end)
    table.insert(connections, conn)
end

removeGucci = function(player, breakFirst)
    local _, _, myHum = partsOf()
    local _, targetRoot, targetHum = partsOf(player)
    local spawned, plotItems = getInventory(player)
    if not myHum or myHum.Health <= 0 or not spawned then
        return
    end
    local seatPart = targetHum and targetHum.SeatPart
    if seatPart and targetHum and not targetHum.Sit then
        gucciDone[seatPart] = nil
        removeGucciFromSeat(seatPart, targetRoot, breakFirst)
        return
    end
    for _, folder in ipairs({ spawned, plotItems }) do
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                if model:IsA("Model") then
                    local seat = model:FindFirstChildWhichIsA("VehicleSeat")
                        or model:FindFirstChildWhichIsA("Seat")
                    if seat then
                        removeGucciFromSeat(seat, targetRoot, breakFirst)
                    end
                end
            end
        end
    end
end

function fixGucciRemover()
    for slot = 1, #picked do
        local name = picked[slot]
        local player = name and Players:FindFirstChild(name)
        if player then
            local spawned, plotItems = getInventory(player)
            for _, folder in ipairs({ spawned, plotItems }) do
                if folder then
                    for _, model in ipairs(folder:GetChildren()) do
                        local seat = model:FindFirstChildWhichIsA("VehicleSeat")
                            or model:FindFirstChildWhichIsA("Seat")
                        if seat then
                            resetGucciSeat(seat)
                        end
                    end
                end
            end
        end
    end
    notify("Remove Gucci", "GUCCI外しの状態をリセットしました")
end

function ensureMethodsLoop()
    if methodsLoopRunning then
        return
    end
    if not (opt.RemoveGucci or opt.DestroyFood or opt.RemoveInvisibility) then
        return
    end
    methodsLoopRunning = true
    task.spawn(function()
        while alive and (opt.RemoveGucci or opt.DestroyFood
            or opt.RemoveInvisibility) do
            for slot = 1, #picked do
                local name = picked[slot]
                local player = name and Players:FindFirstChild(name)
                if player and player ~= me then
                    if opt.RemoveInvisibility then
                        pcall(removeInvisibility, player)
                    end
                    if opt.DestroyFood and not methodsBusy["food:" .. player.Name] then
                        methodsBusy["food:" .. player.Name] = true
                        task.spawn(function()
                            pcall(destroyFood, player)
                            methodsBusy["food:" .. player.Name] = nil
                        end)
                    end
                    if opt.RemoveGucci and not methodsBusy["gucci:" .. player.Name] then
                        methodsBusy["gucci:" .. player.Name] = true
                        task.spawn(function()
                            pcall(removeGucci, player)
                            methodsBusy["gucci:" .. player.Name] = nil
                        end)
                    end
                end
            end
            task.wait(0.25)
        end
        methodsLoopRunning = false
    end)
end



    -- Target2 UI (Lotus Target methods)
    local T2Left = Tabs.Target2:AddLeftGroupbox("Target Control")
    local T2Right = Tabs.Target2:AddRightGroupbox("Method Settings")
    local T2Kill = Tabs.Target2:AddRightGroupbox("Kill Count", "skull")

    function refreshPlayerList()
        local list = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= me then
                table.insert(list, p.DisplayName .. " (@" .. p.Name .. ")")
            end
        end
        return list
    end

    function nameFromDisplay(display)
        if type(display) == "table" then
            -- multi select values
            local names = {}
            for k, v in pairs(display) do
                if v == true and type(k) == "string" then
                    local n = k:match("@(.-)%)") or k:match("%((.-)%)")
                    if n then table.insert(names, n) end
                elseif type(v) == "string" then
                    local n = v:match("@(.-)%)") or v:match("%((.-)%)")
                    if n then table.insert(names, n) end
                end
            end
            return names
        end
        if type(display) ~= "string" then return {} end
        local n = display:match("@(.-)%)") or display:match("%((.-)%)")
        return n and { n } or {}
    end

    function syncPickedFromUI(val)
        for i=#picked,1,-1 do picked[i]=nil end
        local names = nameFromDisplay(val)
        for _, n in ipairs(names) do
            if not table.find(picked, n) then
                table.insert(picked, n)
            end
        end
        local map = {}
        for _, n in ipairs(picked) do
            local plr = Players:FindFirstChild(n)
            if plr then map[plr] = true end
        end
        getgenv().LotusSelectedPlayers = map
        refreshStatus()
    end

    T2Left:AddDropdown("T2_PlayerSelect", {
        Text = "Select Players",
        Values = refreshPlayerList(),
        Multi = true,
        AllowNull = true,
        Searchable = true,
        Callback = function(v)
            syncPickedFromUI(v)
        end,
    })

    T2Left:AddButton({
        Text = "Refresh Player List",
        Func = function()
            if Options.T2_PlayerSelect then
                Options.T2_PlayerSelect:SetValues(refreshPlayerList())
            end
        end,
    })

    Players.PlayerAdded:Connect(function()
        task.defer(function()
            if Options.T2_PlayerSelect then
                Options.T2_PlayerSelect:SetValues(refreshPlayerList())
            end
        end)
    end)
    Players.PlayerRemoving:Connect(function()
        task.defer(function()
            if Options.T2_PlayerSelect then
                Options.T2_PlayerSelect:SetValues(refreshPlayerList())
            end
        end)
    end)

    local statusLabel = T2Left:AddLabel("状態: 停止中", true)
    setStatus = function(text)
        pcall(function() statusLabel:SetText(text) end)
    end

    T2Right:AddDropdown("T2_Methods", {
        Text = "Methods",
        Values = {
            "Loop Grab",
            "Void Kill",
            "Pen Kill",
            "Ragdoll Kill",
            "Destroy Food",
            "Remove Gucci",
            "Remove Invisibility",
        },
        Multi = true,
        AllowNull = true,
        Callback = function(methods)
            getgenv().LotusTargetMethods = methods or {}
            local m = methods or {}
            function has(name)
                if type(m) ~= "table" then return false end
                if m[name] == true then return true end
                for k, v in pairs(m) do
                    if v == true and k == name then return true end
                    if v == name then return true end
                end
                return false
            end

            opt.On = has("Loop Grab")
            if has("Void Kill") then
                if not opt.VoidLoop then setVoidLoop(true) end
            else
                if opt.VoidLoop then setVoidLoop(false) end
            end
            if has("Pen Kill") or has("Ragdoll Kill") then
                if not opt.PenKill then setPenKill(true) end
            else
                if opt.PenKill then setPenKill(false) end
            end
            opt.DestroyFood = has("Destroy Food")
            opt.RemoveGucci = has("Remove Gucci")
            opt.RemoveInvisibility = has("Remove Invisibility")
            ensureMethodsLoop()
            refreshStatus()
        end,
    })

    T2Right:AddToggle("T2_LoopApply", {
        Text = "Loop Apply Methods",
        Default = false,
        Callback = function(v)
            getgenv().LotusLoopApply = v
        end,
    })

    T2Right:AddSlider("T2_KickHeight", {
        Text = "Kick Height",
        Default = 15,
        Min = 0,
        Max = 28,
        Rounding = 0,
        Callback = function(v)
            opt.Height = v
        end,
    })

    T2Right:AddToggle("T2_RagdollInRG", {
        Text = "Ragdoll in Remove Gucci",
        Default = false,
        Callback = function(v)
            opt.RagdollInRG = v
        end,
    })

    T2Right:AddButton({
        Text = "Reset Gucci State",
        Func = function()
            pcall(fixGucciRemover)
        end,
    })

    local killLabel = T2Kill:AddLabel("キルカウント: 0", true)
    setKillCountText = function(text)
        pcall(function() killLabel:SetText(text) end)
    end
    T2Kill:AddButton({
        Text = "キルカウントをリセット",
        Func = function()
            resetKillCount()
        end,
    })

    getgenv().LotusMethods = {
        Activate = function(name, player)
            if not player or player == me then return end
            if not table.find(picked, player.Name) then
                table.insert(picked, player.Name)
            end
            if name == "Loop Grab" then
                opt.On = true
            elseif name == "Void Kill" then
                if not opt.VoidLoop then setVoidLoop(true) end
            elseif name == "Pen Kill" or name == "Ragdoll Kill" then
                if not opt.PenKill then setPenKill(true) end
            end
        end,
    }

    if getgenv then
        if getgenv().LotusKillNotifyEnabled == nil then getgenv().LotusKillNotifyEnabled = true end
        if not getgenv().LotusKillNotifyTemplate then
            getgenv().LotusKillNotifyTemplate = "%killedPlayer% をキルした (%killCount%回目 / 合計%totalKills%)"
        end
    end


    task.spawn(function()
        local wasLoopApply = false
        while alive do
            task.wait(0.25)
            local loopApply = getgenv().LotusLoopApply or false
            if wasLoopApply and not loopApply then
                opt.On = false
                for player in pairs(held) do
                    unhold(player)
                end
                if opt.VoidLoop then
                    setVoidLoop(false)
                end
                if opt.PenKill then
                    setPenKill(false)
                end
            end
            wasLoopApply = loopApply
            local methods = getgenv().LotusTargetMethods or {}
            function has(name)
                if type(methods) ~= "table" then return false end
                if methods[name] == true then return true end
                for k, v in pairs(methods) do
                    if v == true and k == name then return true end
                    if v == name then return true end
                end
                return false
            end
            if opt.On and not has("Loop Grab") then
                opt.On = false
                for player in pairs(held) do
                    unhold(player)
                end
            end
            if opt.VoidLoop and not has("Void Kill") then
                setVoidLoop(false)
            end
            if opt.PenKill and not has("Pen Kill") and not has("Ragdoll Kill") then
                setPenKill(false)
            end
            local selected = getgenv().LotusSelectedPlayers
            for slot = #picked, 1, -1 do
                local name = picked[slot]
                local player = name and Players:FindFirstChild(name)
                if not player then
                    table.remove(picked, slot)
                elseif selected and not getgenv().LotusTargetServer and not selected[player] then
                    table.remove(picked, slot)
                end
            end
        end
    end)

    local cleaned = false
    function cleanup()
        if cleaned then return end
        cleaned = true
        alive = false
        generation += 1
        opt.On = false
        opt.VoidLoop = false
        pcall(function() setPenKill(false) end)
        pcall(function() if setView then setView(nil) end end)
        opt.RemoveGucci = false
        opt.DestroyFood = false
        opt.RemoveInvisibility = false
        voidLoopSession += 1
        voidActiveThreads = {}
        for player in pairs(held) do
            pcall(unhold, player)
        end
        for _, conn in ipairs(connections) do
            pcall(function() conn:Disconnect() end)
        end
    end

    if getgenv then
        getgenv().KickOnlyCleanup = function()
            cleanup()
        end
    end

    generation += 1
    task.spawn(loop, generation)
    refreshStatus()

    Library:OnUnload(function()
        pcall(cleanup)
    end)
