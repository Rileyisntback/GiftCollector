local player = game:GetService("Players").LocalPlayer
local input = game:GetService("UserInputService")
local SPACE = 0x20
local ARRIVAL_DELAY = 0.15
local NEXT_DELAY = 0.10
local CONFIRM_TIMEOUT = 4
local TAG = "GiftCollectorLocalSession"
local PREFIX = "[Gifts] "

if not player then
    warn(PREFIX .. "Join a game before starting.")
    return
end
local playerGui = player:WaitForChild("PlayerGui")
local guiName = "GiftCollectorControl"
local previous = playerGui:FindFirstChild(guiName)
if previous then previous:Destroy() end
player:SetAttribute(TAG, nil)

local gui = Instance.new("ScreenGui")
gui.Name = guiName
gui.ResetOnSpawn = false
gui.DisplayOrder = 20

local button = Instance.new("TextButton")
button.Name = "Autofarm"
button.AnchorPoint = Vector2.new(1, 0.5)
button.Position = UDim2.new(1, -18, 0.42, 0)
button.Size = UDim2.fromOffset(158, 44)
button.BackgroundColor3 = Color3.fromRGB(23, 26, 35)
button.Font = Enum.Font.GothamMedium
button.TextSize = 15
button.Selectable = false
button.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 14)
corner.Parent = button
local border = Instance.new("UIStroke")
border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
border.Transparency = 0.35
border.Parent = button

local enabled = false
local revision = 0
local cycle = 0
local session = game:GetService("HttpService"):GenerateGUID(false)
local matchCharacter
local function liveCharacter()
    local character = player.Character
    local roster = workspace:FindFirstChild("Players")
    if not character or not roster then return nil end
    local team = character.Parent
    if not team or team.Parent ~= roster then return nil end
    if team.Name ~= "Survivors" and team.Name ~= "Killers" then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then return nil end
    return character
end

local function render()
    button.Text = enabled and "Autofarm   ON" or "Autofarm   OFF"
    button.TextColor3 = enabled and Color3.fromRGB(108, 245, 184) or Color3.fromRGB(223, 226, 236)
    border.Color = enabled and button.TextColor3 or Color3.fromRGB(104, 113, 138)
end
local function running()
    return enabled and cycle == revision and gui.Parent == playerGui
        and player.Parent and player:GetAttribute(TAG) == session
        and matchCharacter ~= nil and liveCharacter() == matchCharacter
end

local lastMessage
local function status(message)
    if running() and message ~= lastMessage then
        print(PREFIX .. message)
        lastMessage = message
    end
end

local function getFolder()
    local node = workspace
    for _, name in ipairs({"Map", "Ingame", "Map", "CHRISTMAS_GIFTS_SPAWNERS"}) do
        node = node:FindFirstChild(name)
        if not node then return nil end
    end
    return node
end

local function nearest(folder, origin)
    local best, distance = nil, math.huge
    for _, gift in ipairs(folder:GetChildren()) do
        if gift.Name == "Gift" and gift:IsA("BasePart") then
            local prompt = gift:FindFirstChildOfClass("ProximityPrompt")
            if prompt and prompt.Enabled then
                local d = (gift.Position - origin).Magnitude
                if d < distance then
                    best, distance = gift, d
                end
            end
        end
    end
    return best
end

local function tapAttack()
    if not running() or not isrbxactive() or input:GetFocusedTextBox() or input:IsKeyDown(Enum.KeyCode.Space) then
        return
    end
    keypress(SPACE)
    task.wait(0.06)
    keyrelease(SPACE)
end

local current
local function step()
    local folder = getFolder()
    if current and (not folder or current.Parent ~= folder) then
        current = nil
        status("Gift left the folder. Looking for the next spawn.")
        return NEXT_DELAY
    end
    if not folder then
        status("Waiting for Map/Ingame/Map/CHRISTMAS_GIFTS_SPAWNERS.")
        return 1
    end
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not root or not humanoid or humanoid.Health <= 0 then
        status("Waiting for character.")
        return 0.5
    end
    current = current or nearest(folder, root.Position)
    local gift = current
    if not gift then
        status("Waiting for a Gift with an enabled prompt.")
        return 0.5
    end
    local prompt = gift:FindFirstChildOfClass("ProximityPrompt")
    if not prompt or not prompt.Enabled then
        status("Waiting for this gift to leave or its prompt to return.")
        return 0.25
    end

    local function active()
        return running() and player.Character == character and root.Parent == character
            and humanoid.Health > 0 and gift.Parent == folder and getFolder() == folder
    end

    local target = gift.Position
    local waitTime = ARRIVAL_DELAY
    if (root.Position - target).Magnitude > prompt.MaxActivationDistance then
        status("Moving to gift.")
        local landing = target + Vector3.new(0, 2, 3)
        character:PivotTo(CFrame.lookAt(landing, target + Vector3.new(0, 2, 0)))
        local arrived = time()
        local success, reason = pcall(tapAttack)
        if not success then warn(PREFIX .. "Space input failed: " .. tostring(reason)) end
        waitTime = math.max(0, ARRIVAL_DELAY - (time() - arrived))
    end
    task.wait(waitTime)
    if not active() or prompt.Parent ~= gift or not prompt.Enabled then return 0.1 end
    if (root.Position - gift.Position).Magnitude > prompt.MaxActivationDistance then
        error("Still out of range after moving. Stopping.")
    end

    local fired = false
    local connection = prompt.Triggered:Connect(function(who)
        if who == player then fired = true end
    end)
    local ok, err = pcall(function()
        local hold = prompt.HoldDuration
        status(("Holding prompt for %.2fs."):format(hold))
        local deadline = time() + hold + 0.15
        prompt:InputHoldBegin()
        repeat
            task.wait()
        until fired or not active() or prompt.Parent ~= gift or not prompt.Enabled or time() >= deadline
    end)
    connection:Disconnect()
    if prompt.Parent then
        pcall(function() prompt:InputHoldEnd() end)
    end
    if not ok then error(err) end

    local deadline = time() + CONFIRM_TIMEOUT
    while active() and time() < deadline do
        task.wait(0.05)
    end
    if running() and gift.Parent ~= folder then
        current = nil
        return NEXT_DELAY
    end
    if active() then
        status(fired and "Prompt fired but gift remains. Retrying." or "No prompt event. Retrying.")
    end
    return 0.1
end

local workerBusy = false
local function disable()
    revision = revision + 1
    enabled = false
    current = nil
    lastMessage = nil
    if player:GetAttribute(TAG) == session then player:SetAttribute(TAG, nil) end
    if gui.Parent == playerGui then render() end
end

local function work()
    while enabled and gui.Parent == playerGui do
        cycle = revision
        if not running() then disable() break end
        local ok, delay = pcall(step)
        if not ok then
            warn(PREFIX .. tostring(delay))
            if cycle == revision then disable() end
        elseif running() then
            local deadline = time() + delay
            repeat
                task.wait(math.min(0.1, math.max(0, deadline - time())))
            until not running() or time() >= deadline
        end
    end
    workerBusy = false
end

local function enable()
    if enabled or not matchCharacter or liveCharacter() ~= matchCharacter then return end
    revision = revision + 1
    enabled = true
    player:SetAttribute(TAG, session)
    render()
    if not workerBusy then
        workerBusy = true
        task.spawn(work)
    end
end

local function syncMatch()
    local character = liveCharacter()
    if character == matchCharacter then return end
    disable()
    matchCharacter = character
    if character then enable() end
end

local pointer, startX, startY, originX, originY
local dragged = false
local kind = Enum.UserInputType

button.InputBegan:Connect(function(event)
    if pointer then return end
    if event.UserInputType ~= kind.MouseButton1 and event.UserInputType ~= kind.Touch then return end
    pointer = event
    dragged = false
    startX, startY = event.Position.X, event.Position.Y
    local pos, screen = button.Position, gui.AbsoluteSize
    originX = pos.X.Scale * screen.X + pos.X.Offset - button.AbsoluteSize.X
    originY = pos.Y.Scale * screen.Y + pos.Y.Offset - button.AbsoluteSize.Y * 0.5
end)

local motion = input.InputChanged:Connect(function(event)
    if not pointer then return end
    if pointer.UserInputType == kind.Touch then
        if event ~= pointer then return end
    elseif event.UserInputType ~= kind.MouseMovement then
        return
    end
    local dx, dy = event.Position.X - startX, event.Position.Y - startY
    if not dragged and dx * dx + dy * dy < 36 then return end
    dragged = true
    local size, screen = button.AbsoluteSize, gui.AbsoluteSize
    local x = math.clamp((originX + dx) / math.max(1, screen.X - size.X), 0, 1)
    local y = math.clamp((originY + dy) / math.max(1, screen.Y - size.Y), 0, 1)
    button.Position = UDim2.new(x, (1 - x) * size.X, y, (0.5 - y) * size.Y)
end)

local release = input.InputEnded:Connect(function(event)
    if event == pointer or (pointer and pointer.UserInputType == kind.MouseButton1
        and event.UserInputType == kind.MouseButton1) then
        pointer = nil
    end
end)
local blur = input.WindowFocusReleased:Connect(function()
    pointer = nil
    dragged = true
end)

button.Activated:Connect(function(event)
    if dragged or (pointer and pointer.UserInputType == kind.Touch and pointer ~= event) then return end
    if gui.Parent ~= playerGui then return end
    if liveCharacter() ~= matchCharacter then
        syncMatch()
    elseif enabled then
        disable()
    elseif matchCharacter then
        enable()
    else
        print(PREFIX .. "Waiting for a living Survivor or Killer.")
    end
end)

render()
gui.Parent = playerGui
local elapsed = 0
local monitor
local function cleanup()
    motion:Disconnect()
    release:Disconnect()
    blur:Disconnect()
    if monitor then monitor:Disconnect() end
    matchCharacter = nil
    disable()
end
gui.Destroying:Connect(cleanup)
monitor = game:GetService("RunService").Heartbeat:Connect(function(dt)
    elapsed = elapsed + dt
    if elapsed < 0.1 then return end
    elapsed = 0
    if gui.Parent ~= playerGui or not player.Parent then
        cleanup()
        return
    end
    syncMatch()
end)
syncMatch()


