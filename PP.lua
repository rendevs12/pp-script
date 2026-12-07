local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UIS               = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local CoreGui           = game:GetService("CoreGui")
local Lighting          = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LP                = Players.LocalPlayer

local BROWN_COLOR = Color3.fromRGB(139, 69, 19)
local PINK_COLOR  = Color3.fromRGB(255, 105, 180)
local LIGHT_COLOR = Color3.fromRGB(255, 224, 189)
local WHITE_COLOR = Color3.fromRGB(255, 255, 255)

local isBrownMode       = true
local pinkTipEnabled    = true
local isTrolling        = false
local isSpawning        = false
local currentMode       = "self"
local targetQuery       = ""
local thrustSpeed       = 10.0
local activePhysicsMode = "floppy"
local smartCollision    = true
local wideArcEnabled    = true
local updateConn        = nil
local uiAnimConn        = nil
local myProps           = {}

local swayX, swayY, swayZ          = 0, 0, 0
local swayVelX, swayVelY, swayVelZ = 0, 0, 0
local chainPoints                  = {}
local chainOldPoints               = {}

local SEGMENT_LEN  = 2.25
local NUM_SEGMENTS = 11
local CUBE_RADIUS  = 1.25
local DROP_RADIUS  = 0.45
local HIDDEN_CF    = CFrame.new(0, -500, 0)

local lastTipPos = Vector3.zero
local lastTipDir = Vector3.new(0, 0, -1)

local splashDrops = {
    { active = false, spawnAt = 0, pos = Vector3.zero, vel = Vector3.zero, dir = Vector3.new(0, 0, -1), grounded = false, landTime = 0, cf = HIDDEN_CF, spread = -0.32, forceHide = false },
    { active = false, spawnAt = 0, pos = Vector3.zero, vel = Vector3.zero, dir = Vector3.new(0, 0, -1), grounded = false, landTime = 0, cf = HIDDEN_CF, spread = 0.32, forceHide = false },
}

-- ===================== CLEANUP OLD INSTANCES =====================
local oldGui = CoreGui:FindFirstChild("PPBrookhavenUI") or CoreGui:FindFirstChild("RigControllerUI")
if oldGui then oldGui:Destroy() end

local oldBlur = Lighting:FindFirstChild("RigGlassBlur")
if oldBlur then oldBlur:Destroy() end

-- ===================== EXCLUSIVE SINGLE-INPUT LOCK =====================
local activeInputLock = nil

local function tryLockInput(ownerId, inputObj)
    if activeInputLock ~= nil then
        return false
    end
    activeInputLock = {
        owner = ownerId,
        input = inputObj,
    }
    return true
end

local function isLockedBy(ownerId, inputObj)
    if not activeInputLock then return false end
    if activeInputLock.owner ~= ownerId then return false end
    if inputObj and activeInputLock.input and activeInputLock.input ~= inputObj then
        if not (activeInputLock.input.UserInputType == Enum.UserInputType.MouseButton1 and inputObj.UserInputType == Enum.UserInputType.MouseMovement) then
            return false
        end
    end
    return true
end

local function releaseInputLock(ownerId)
    if activeInputLock and activeInputLock.owner == ownerId then
        activeInputLock = nil
    end
end

-- ===================== TRUE LIQUID GLASS + DROPLET ENGINE =====================
local sg = Instance.new("ScreenGui", CoreGui)
sg.Name = "PPBrookhavenUI"
sg.DisplayOrder = 999999
sg.ResetOnSpawn = false

local C_ACCENT = Color3.fromRGB(0, 122, 255)
local C_GREEN  = Color3.fromRGB(48, 209, 88)
local C_TEXT   = Color3.fromRGB(255, 255, 255)
local C_MUTED  = Color3.fromRGB(205, 215, 232)

local glassTintLevel = 0.25
local glassPanels    = {}
local edgeGradients  = {}

local function addCorner(obj, r)
    local c = Instance.new("UICorner", obj)
    c.CornerRadius = UDim.new(0, r)
    return c
end

local function registerText(lbl, isPrimary)
    lbl.TextStrokeColor3 = Color3.fromRGB(4, 8, 16)
    lbl.TextStrokeTransparency = isPrimary and 0.42 or 0.52
end

local function buildLiquidGlass(container, opts)
    opts = opts or {}
    local radius     = opts.radius or 16
    local isMain     = opts.isMain or false
    local customTint = opts.tint or Color3.fromRGB(10, 14, 24)
    local fixedAlpha = opts.fixedAlpha

    container.BackgroundTransparency = 1
    container.BorderSizePixel = 0

    local body = Instance.new("Frame", container)
    body.Name = "GlassBody"
    body.Size = UDim2.new(1, 0, 1, 0)
    body.BackgroundColor3 = customTint
    body.BackgroundTransparency = fixedAlpha or (isMain and 0.62 or 0.72)
    body.BorderSizePixel = 0
    body.ZIndex = 0
    body.ClipsDescendants = true
    addCorner(body, radius)

    local sheen = Instance.new("UIGradient", body)
    sheen.Rotation = 90
    sheen.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.28, Color3.fromRGB(120, 150, 210)),
        ColorSequenceKeypoint.new(1.00, Color3.fromRGB(40, 55, 85)),
    })
    sheen.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0.00, 0.08),
        NumberSequenceKeypoint.new(0.30, 0.38),
        NumberSequenceKeypoint.new(1.00, 0.18),
    })

    local shadow = Instance.new("Frame", container)
    shadow.Name = "GlassShadow"
    shadow.Size = UDim2.new(1, 2, 1, 2)
    shadow.Position = UDim2.new(0, -1, 0, 1)
    shadow.BackgroundTransparency = 1
    shadow.ZIndex = 1
    addCorner(shadow, radius + 1)

    local shadowStroke = Instance.new("UIStroke", shadow)
    shadowStroke.Thickness = isMain and 2.5 or 1.4
    shadowStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    shadowStroke.Color = Color3.fromRGB(0, 0, 0)
    shadowStroke.Transparency = isMain and 0.42 or 0.62

    local rim = Instance.new("Frame", container)
    rim.Name = "GlassRim"
    rim.Size = UDim2.new(1, 0, 1, 0)
    rim.BackgroundTransparency = 1
    rim.ZIndex = 2
    addCorner(rim, radius)

    local rimStroke = Instance.new("UIStroke", rim)
    rimStroke.Thickness = isMain and 2.0 or 1.35
    rimStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    rimStroke.Color = WHITE_COLOR
    rimStroke.Transparency = isMain and 0.08 or 0.22

    local rimGrad = Instance.new("UIGradient", rimStroke)
    rimGrad.Rotation = 45
    rimGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.25, Color3.fromRGB(140, 225, 255)),
        ColorSequenceKeypoint.new(0.50, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.75, Color3.fromRGB(255, 185, 245)),
        ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 255, 255)),
    })
    rimGrad.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0.00, 0.00),
        NumberSequenceKeypoint.new(0.28, 0.56),
        NumberSequenceKeypoint.new(0.50, 0.85),
        NumberSequenceKeypoint.new(0.72, 0.56),
        NumberSequenceKeypoint.new(1.00, 0.02),
    })

    table.insert(glassPanels, {
        body = body,
        isMain = isMain,
        fixedAlpha = fixedAlpha,
    })
    table.insert(edgeGradients, {
        rimGrad = rimGrad,
    })

    return body
end

local function createLiquidDroplet(parent, sizeUDim, posUDim, radius)
    local droplet = Instance.new("Frame", parent)
    droplet.Size = sizeUDim
    droplet.Position = posUDim
    droplet.BackgroundColor3 = WHITE_COLOR
    droplet.BackgroundTransparency = 0.04
    droplet.BorderSizePixel = 0
    droplet.ZIndex = 4
    addCorner(droplet, radius)

    local window = Instance.new("Frame", droplet)
    window.Size = UDim2.new(1, 0, 1, 0)
    window.BackgroundColor3 = Color3.fromRGB(205, 235, 255)
    window.BackgroundTransparency = 1
    window.BorderSizePixel = 0
    window.ZIndex = 4
    addCorner(window, radius)

    local dropRim = Instance.new("UIStroke", droplet)
    dropRim.Thickness = 1.8
    dropRim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    dropRim.Color = WHITE_COLOR
    dropRim.Transparency = 0.05

    local dropGrad = Instance.new("UIGradient", dropRim)
    dropGrad.Rotation = 35
    dropGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.35, Color3.fromRGB(130, 225, 255)),
        ColorSequenceKeypoint.new(0.7, Color3.fromRGB(255, 190, 250)),
        ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 255, 255)),
    })

    local crescent = Instance.new("Frame", droplet)
    crescent.Size = UDim2.new(0.76, 0, 0.34, 0)
    crescent.Position = UDim2.new(0.12, 0, 0.10, 0)
    crescent.BackgroundColor3 = WHITE_COLOR
    crescent.BackgroundTransparency = 0.25
    crescent.BorderSizePixel = 0
    crescent.ZIndex = 5
    addCorner(crescent, radius)

    table.insert(edgeGradients, { rimGrad = dropGrad })

    local ctrl = {
        frame = droplet,
        baseSize = sizeUDim,
    }

    function ctrl:setLiquidState(isLiquid, velocityX)
        velocityX = velocityX or 0
        local squash = math.clamp(math.abs(velocityX) * 0.015, 0, 0.32)
        local wScale = 1 + squash
        local hScale = 1 - squash * 0.58

        if isLiquid then
            TweenService:Create(droplet, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                BackgroundTransparency = 0.74,
                Size = UDim2.new(
                    self.baseSize.X.Scale * wScale,
                    math.floor(self.baseSize.X.Offset * wScale + 5),
                    self.baseSize.Y.Scale * hScale,
                    math.floor(self.baseSize.Y.Offset * hScale + 2)
                ),
            }):Play()
            TweenService:Create(window, TweenInfo.new(0.12, Enum.EasingStyle.Quad), {
                BackgroundTransparency = 0.80,
            }):Play()
        else
            TweenService:Create(droplet, TweenInfo.new(0.38, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
                BackgroundTransparency = 0.04,
                Size = self.baseSize,
            }):Play()
            TweenService:Create(window, TweenInfo.new(0.24, Enum.EasingStyle.Quad), {
                BackgroundTransparency = 1,
            }):Play()
        end
    end

    return ctrl
end

-- Reusable Draggable & Tappable Liquid Glass Segmented Control with Continuous Progress Callback
local function createLiquidSegmented(parent, options, sizeUDim, posUDim, radius, fontSize, onSelect, onContinuousProgress)
    local count = #options
    local track = Instance.new("Frame", parent)
    track.Size = sizeUDim
    track.Position = posUDim
    track.ZIndex = 3
    buildLiquidGlass(track, { radius = radius })

    local droplet = createLiquidDroplet(
        track,
        UDim2.new(1 / count, -4, 1, -4),
        UDim2.new(0, 2, 0, 2),
        math.max(6, radius - 2)
    )
    droplet.frame.ZIndex = 3

    local labels = {}
    for i, text in ipairs(options) do
        local lbl = Instance.new("TextLabel", track)
        lbl.Size = UDim2.new(1 / count, -4, 1, -4)
        lbl.Position = UDim2.new((i - 1) / count, 2, 0, 2)
        lbl.BackgroundTransparency = 1
        lbl.Text = text
        lbl.TextColor3 = (i == 1) and Color3.fromRGB(12, 18, 30) or C_TEXT
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = fontSize
        lbl.ZIndex = 5
        lbl.TextStrokeColor3 = Color3.fromRGB(4, 8, 16)
        lbl.TextStrokeTransparency = (i == 1) and 1 or 0.42
        labels[i] = lbl
    end

    local hitArea = Instance.new("TextButton", track)
    hitArea.Size = UDim2.new(1, 0, 1, 0)
    hitArea.BackgroundTransparency = 1
    hitArea.Text = ""
    hitArea.ZIndex = 6

    local lockId = {}
    local currentIdx = 1
    local isDraggingSeg = false
    local pressTime = 0
    local startX = 0
    local lastX = 0
    local continuousPos = 1.0
    local activeTween = nil

    local function updateLabelsContinuous(posFloat)
        for j = 1, count do
            local dist = math.clamp(1 - math.abs(posFloat - j), 0, 1)
            labels[j].TextColor3 = C_TEXT:Lerp(Color3.fromRGB(12, 18, 30), dist)
            labels[j].TextStrokeTransparency = 0.42 + dist * 0.58
        end
    end

    local function applyContinuous(posFloat, velX, isLiquid)
        posFloat = math.clamp(posFloat, 1, count)
        continuousPos = posFloat
        local norm = (posFloat - 1) / count
        droplet.frame.Position = UDim2.new(norm, 2, 0, 2)
        droplet:setLiquidState(isLiquid, velX)
        updateLabelsContinuous(posFloat)
        if onContinuousProgress then
            onContinuousProgress(posFloat, velX, isLiquid)
        end
    end

    local function selectIndex(idx, instant)
        idx = math.clamp(idx, 1, count)
        local changed = (idx ~= currentIdx)
        currentIdx = idx
        continuousPos = idx
        updateLabelsContinuous(idx)
        droplet:setLiquidState(false, 0)

        local targetPos = UDim2.new((idx - 1) / count, 2, 0, 2)
        if activeTween then activeTween:Cancel(); activeTween = nil end

        if instant then
            droplet.frame.Position = targetPos
        else
            activeTween = TweenService:Create(droplet.frame, TweenInfo.new(0.36, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
                Position = targetPos,
            })
            activeTween:Play()
        end

        if onContinuousProgress then
            onContinuousProgress(idx, 0, false, instant)
        end
        if changed and onSelect then
            onSelect(idx, options[idx])
        end
    end

    hitArea.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if not tryLockInput(lockId, input) then return end
            if activeTween then activeTween:Cancel(); activeTween = nil end
            isDraggingSeg = true
            pressTime = tick()
            startX = input.Position.X
            lastX = startX
            droplet:setLiquidState(true, 0)
        end
    end)

    UIS.InputChanged:Connect(function(input)
        if isDraggingSeg and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local vx = input.Position.X - lastX
            lastX = input.Position.X
            local trackW = math.max(1, track.AbsoluteSize.X)
            local dropW = trackW / count
            local usableW = math.max(1, trackW - dropW)
            local relCenter = math.clamp((input.Position.X - track.AbsolutePosition.X - dropW * 0.5) / usableW, 0, 1)
            local posFloat = 1 + relCenter * (count - 1)
            applyContinuous(posFloat, vx, true)
        end
    end)

    UIS.InputEnded:Connect(function(input)
        if isDraggingSeg and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            isDraggingSeg = false
            releaseInputLock(lockId)
            local dt = tick() - pressTime
            local moved = math.abs(input.Position.X - startX)

            if dt <= 0.18 and moved < 6 then
                local trackW = math.max(1, track.AbsoluteSize.X)
                local rel = math.clamp((input.Position.X - track.AbsolutePosition.X) / trackW, 0, 0.999)
                local tappedIdx = math.floor(rel * count) + 1
                selectIndex(tappedIdx, false)
            else
                local nearestIdx = math.clamp(math.floor(continuousPos + 0.5), 1, count)
                selectIndex(nearestIdx, false)
            end
        end
    end)

    return {
        track = track,
        selectIndex = selectIndex,
        getIndex = function() return currentIdx end,
    }
end

local function attachLiquidButtonFX(btn, bodyFrame, defaultAlpha, onClick)
    local scale = Instance.new("UIScale", btn)
    scale.Scale = 1

    local flash = Instance.new("Frame", btn)
    flash.Size = UDim2.new(1, 0, 1, 0)
    flash.BackgroundColor3 = WHITE_COLOR
    flash.BackgroundTransparency = 1
    flash.BorderSizePixel = 0
    flash.ZIndex = 4
    addCorner(flash, 14)

    local lockId = {}
    local isPressed = false

    local function releaseVisuals()
        isPressed = false
        releaseInputLock(lockId)
        TweenService:Create(scale, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Scale = 1,
        }):Play()
        TweenService:Create(bodyFrame, TweenInfo.new(0.28, Enum.EasingStyle.Quad), {
            BackgroundTransparency = defaultAlpha,
        }):Play()
    end

    btn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if not tryLockInput(lockId, input) then return end
            isPressed = true
            TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                Scale = 0.93,
            }):Play()
            TweenService:Create(bodyFrame, TweenInfo.new(0.12, Enum.EasingStyle.Quad), {
                BackgroundTransparency = 0.85,
            }):Play()
            flash.BackgroundTransparency = 0.62
            TweenService:Create(flash, TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                BackgroundTransparency = 1,
            }):Play()
        end
    end)

    UIS.InputEnded:Connect(function(input)
        if isPressed and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            local pos = input.Position
            local absPos = btn.AbsolutePosition
            local absSize = btn.AbsoluteSize
            local inside = pos.X >= absPos.X and pos.X <= (absPos.X + absSize.X)
                and pos.Y >= absPos.Y and pos.Y <= (absPos.Y + absSize.Y)
            releaseVisuals()
            if inside and onClick then
                onClick()
            end
        end
    end)
end

local function updateGlassOpacity(level)
    glassTintLevel = math.clamp(level, 0, 1)
    for _, item in ipairs(glassPanels) do
        if item.body and item.body.Parent then
            if item.fixedAlpha then
                item.body.BackgroundTransparency = item.fixedAlpha
            else
                local clearA = item.isMain and 0.78 or 0.82
                local tintedA = item.isMain and 0.24 or 0.34
                item.body.BackgroundTransparency = clearA + (tintedA - clearA) * glassTintLevel
            end
        end
    end
end

-- Reusable Draggable Liquid Glass Range Slider (with Exclusive Lock)
local function createLiquidSlider(parent, yPos, leftText, rightText, initialPct, onChanged)
    local sliderBox = Instance.new("Frame", parent)
    sliderBox.Size = UDim2.new(1, 0, 0, 26)
    sliderBox.Position = UDim2.new(0, 0, 0, yPos)
    sliderBox.ZIndex = 3
    buildLiquidGlass(sliderBox, { radius = 13 })

    local leftLbl = Instance.new("TextLabel", sliderBox)
    leftLbl.Size = UDim2.new(0, 36, 1, 0)
    leftLbl.Position = UDim2.new(0, 8, 0, 0)
    leftLbl.BackgroundTransparency = 1
    leftLbl.Text = leftText
    leftLbl.TextColor3 = C_TEXT
    leftLbl.Font = Enum.Font.GothamBold
    leftLbl.TextSize = 8
    leftLbl.TextXAlignment = Enum.TextXAlignment.Left
    leftLbl.ZIndex = 4
    registerText(leftLbl, false)
    local leftScale = Instance.new("UIScale", leftLbl)

    local rightLbl = Instance.new("TextLabel", sliderBox)
    rightLbl.Size = UDim2.new(0, 38, 1, 0)
    rightLbl.Position = UDim2.new(1, -46, 0, 0)
    rightLbl.BackgroundTransparency = 1
    rightLbl.Text = rightText
    rightLbl.TextColor3 = C_TEXT
    rightLbl.Font = Enum.Font.GothamBold
    rightLbl.TextSize = 8
    rightLbl.TextXAlignment = Enum.TextXAlignment.Right
    rightLbl.ZIndex = 4
    registerText(rightLbl, false)
    local rightScale = Instance.new("UIScale", rightLbl)

    local trackBar = Instance.new("TextButton", sliderBox)
    trackBar.Size = UDim2.new(1, -94, 0, 14)
    trackBar.Position = UDim2.new(0, 46, 0.5, -7)
    trackBar.BackgroundTransparency = 1
    trackBar.Text = ""
    trackBar.ZIndex = 5

    local visualTrack = Instance.new("Frame", trackBar)
    visualTrack.Size = UDim2.new(1, 0, 0, 8)
    visualTrack.Position = UDim2.new(0, 0, 0.5, -4)
    visualTrack.BackgroundColor3 = WHITE_COLOR
    visualTrack.BackgroundTransparency = 0.78
    visualTrack.BorderSizePixel = 0
    visualTrack.ZIndex = 4
    addCorner(visualTrack, 4)

    local fillBar = Instance.new("Frame", visualTrack)
    fillBar.Size = UDim2.new(initialPct, 0, 1, 0)
    fillBar.BackgroundColor3 = C_ACCENT
    fillBar.BackgroundTransparency = 0.15
    fillBar.BorderSizePixel = 0
    fillBar.ZIndex = 4
    addCorner(fillBar, 4)

    local droplet = createLiquidDroplet(visualTrack, UDim2.new(0, 22, 0, 15), UDim2.new(initialPct, -11, 0.5, -7), 8)
    droplet.frame.ZIndex = 5

    local lockId = {}
    local sliding = false
    local lastX = 0
    local bouncedEdge = nil

    local function updateFromX(xPos)
        local vx = xPos - lastX
        lastX = xPos
        local rel = math.clamp((xPos - visualTrack.AbsolutePosition.X) / math.max(1, visualTrack.AbsoluteSize.X), 0, 1)

        fillBar.Size = UDim2.new(rel, 0, 1, 0)
        droplet.frame.Position = UDim2.new(rel, -11, 0.5, -7)
        droplet:setLiquidState(true, vx)
        onChanged(rel, rightLbl)

        if rel <= 0.01 and bouncedEdge ~= "left" then
            bouncedEdge = "left"
            leftScale.Scale = 1.30
            TweenService:Create(leftScale, TweenInfo.new(0.36, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Scale = 1 }):Play()
        elseif rel >= 0.99 and bouncedEdge ~= "right" then
            bouncedEdge = "right"
            rightScale.Scale = 1.30
            TweenService:Create(rightScale, TweenInfo.new(0.36, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Scale = 1 }):Play()
        elseif rel > 0.05 and rel < 0.95 then
            bouncedEdge = nil
        end
    end

    trackBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if not tryLockInput(lockId, input) then return end
            sliding = true
            lastX = input.Position.X
            updateFromX(input.Position.X)
        end
    end)

    UIS.InputChanged:Connect(function(input)
        if sliding and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateFromX(input.Position.X)
        end
    end)

    UIS.InputEnded:Connect(function(input)
        if sliding and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            sliding = false
            releaseInputLock(lockId)
            droplet:setLiquidState(false, 0)
        end
    end)

    return sliderBox
end

-- ===================== MAIN LIQUID GLASS WINDOW =====================
local EXPANDED_SIZE  = UDim2.new(0, 236, 0, 268)
local COLLAPSED_SIZE = UDim2.new(0, 222, 0, 36)

local main = Instance.new("Frame", sg)
main.Name = "LiquidGlassWindow"
main.Size = UDim2.new(0, 222, 0, 36)
main.Position = UDim2.new(0.5, -118, 0.5, -134)
main.Active = true
main.ClipsDescendants = true
buildLiquidGlass(main, { isMain = true, radius = 20 })

TweenService:Create(main, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
    Size = EXPANDED_SIZE,
}):Play()

local topBar = Instance.new("Frame", main)
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundTransparency = 1
topBar.ZIndex = 3

local titleLbl = Instance.new("TextLabel", topBar)
titleLbl.Size = UDim2.new(0, 86, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "PP brookhaven"
titleLbl.TextColor3 = C_TEXT
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 11
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.ZIndex = 3
registerText(titleLbl, true)

local creditBadge = Instance.new("Frame", topBar)
creditBadge.Size = UDim2.new(0, 62, 0, 17)
creditBadge.Position = UDim2.new(0, 100, 0.5, -8)
creditBadge.ZIndex = 3
buildLiquidGlass(creditBadge, { radius = 9, tint = Color3.fromRGB(12, 18, 32), fixedAlpha = 0.34 })

local creditLbl = Instance.new("TextLabel", creditBadge)
creditLbl.Size = UDim2.new(1, 0, 1, 0)
creditLbl.BackgroundTransparency = 1
creditLbl.Text = "made by ren"
creditLbl.TextColor3 = Color3.fromRGB(155, 225, 255)
creditLbl.Font = Enum.Font.GothamBold
creditLbl.TextSize = 8
creditLbl.ZIndex = 4
registerText(creditLbl, true)

local minBtn = Instance.new("TextButton", topBar)
minBtn.Size = UDim2.new(0, 22, 0, 20)
minBtn.Position = UDim2.new(1, -48, 0.5, -10)
minBtn.Text = "–"
minBtn.TextColor3 = C_TEXT
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 12
minBtn.ZIndex = 5
registerText(minBtn, true)
local minBody = buildLiquidGlass(minBtn, { radius = 10, fixedAlpha = 0.65 })

local closeBtn = Instance.new("TextButton", topBar)
closeBtn.Size = UDim2.new(0, 22, 0, 20)
closeBtn.Position = UDim2.new(1, -24, 0.5, -10)
closeBtn.Text = "×"
closeBtn.TextColor3 = Color3.fromRGB(255, 170, 180)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 13
closeBtn.ZIndex = 5
registerText(closeBtn, true)
local closeBody = buildLiquidGlass(closeBtn, { radius = 10, tint = Color3.fromRGB(150, 28, 42), fixedAlpha = 0.45 })

local divLine = Instance.new("Frame", main)
divLine.Size = UDim2.new(1, -22, 0, 1)
divLine.Position = UDim2.new(0, 11, 0, 36)
divLine.BackgroundColor3 = WHITE_COLOR
divLine.BackgroundTransparency = 0.72
divLine.BorderSizePixel = 0
divLine.ZIndex = 3

local content = Instance.new("Frame", main)
content.Size = UDim2.new(1, 0, 1, -38)
content.Position = UDim2.new(0, 0, 0, 38)
content.BackgroundTransparency = 1
content.ZIndex = 3

-- ===================== GEL-LINKED LIQUID GLASS PAGE CAROUSEL =====================
local pagesViewport = Instance.new("Frame", content)
pagesViewport.Size = UDim2.new(1, -20, 1, -36)
pagesViewport.Position = UDim2.new(0, 10, 0, 34)
pagesViewport.BackgroundTransparency = 1
pagesViewport.ClipsDescendants = true
pagesViewport.ZIndex = 3

local pagesTrack = Instance.new("Frame", pagesViewport)
pagesTrack.Size = UDim2.new(3, 0, 1, 0)
pagesTrack.Position = UDim2.new(0, 0, 0, 0)
pagesTrack.BackgroundTransparency = 1
pagesTrack.ZIndex = 3

local pages = {}
local pageScales = {}
for idx = 1, 3 do
    local pg = Instance.new("Frame", pagesTrack)
    pg.Size = UDim2.new(1 / 3, -6, 1, 0)
    pg.Position = UDim2.new((idx - 1) / 3, 3, 0, 0)
    pg.BackgroundTransparency = 1
    pg.Visible = true
    pg.ZIndex = 3
    pages[idx] = pg

    local sc = Instance.new("UIScale", pg)
    sc.Scale = (idx == 1) and 1 or 0.94
    pageScales[idx] = sc
end

local pageCarouselTween = nil
local pageScaleTweens = {}

local function syncCarouselToTab(posFloat, velX, isLiquid, instant)
    local targetXScale = -(posFloat - 1)
    if isLiquid then
        if pageCarouselTween then pageCarouselTween:Cancel(); pageCarouselTween = nil end
        for j = 1, 3 do
            if pageScaleTweens[j] then pageScaleTweens[j]:Cancel(); pageScaleTweens[j] = nil end
        end

        local velLead = math.clamp((velX or 0) * 0.0018, -0.045, 0.045)
        pagesTrack.Position = UDim2.new(targetXScale - velLead, 0, 0, 0)

        for j = 1, 3 do
            local closeness = math.clamp(1 - math.abs(posFloat - j), 0, 1)
            pageScales[j].Scale = 0.93 + closeness * 0.07
        end
    else
        if pageCarouselTween then pageCarouselTween:Cancel() end
        for j = 1, 3 do
            if pageScaleTweens[j] then pageScaleTweens[j]:Cancel() end
        end

        if instant then
            pagesTrack.Position = UDim2.new(targetXScale, 0, 0, 0)
            for j = 1, 3 do
                local closeness = math.clamp(1 - math.abs(posFloat - j), 0, 1)
                pageScales[j].Scale = 0.93 + closeness * 0.07
            end
        else
            pageCarouselTween = TweenService:Create(
                pagesTrack,
                TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
                { Position = UDim2.new(targetXScale, 0, 0, 0) }
            )
            pageCarouselTween:Play()

            for j = 1, 3 do
                local closeness = math.clamp(1 - math.abs(posFloat - j), 0, 1)
                local targetS = 0.93 + closeness * 0.07
                pageScaleTweens[j] = TweenService:Create(
                    pageScales[j],
                    TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
                    { Scale = targetS }
                )
                pageScaleTweens[j]:Play()
            end
        end
    end
end

createLiquidSegmented(
    content,
    {"Control", "Physics", "Style"},
    UDim2.new(1, -20, 0, 26),
    UDim2.new(0, 10, 0, 4),
    13,
    10,
    nil,
    syncCarouselToTab
)

local function makeSectionHeader(parent, text, yPos)
    local lbl = Instance.new("TextLabel", parent)
    lbl.Size = UDim2.new(1, 0, 0, 12)
    lbl.Position = UDim2.new(0, 4, 0, yPos)
    lbl.BackgroundTransparency = 1
    lbl.Text = text
    lbl.TextColor3 = C_MUTED
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 8
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.ZIndex = 3
    registerText(lbl, false)
    return lbl
end

local function makeLiquidToggleRow(parent, labelText, yPos, initialState, onToggle)
    local row = Instance.new("Frame", parent)
    row.Size = UDim2.new(1, 0, 0, 28)
    row.Position = UDim2.new(0, 0, 0, yPos)
    row.ZIndex = 3
    buildLiquidGlass(row, { radius = 14 })

    local lbl = Instance.new("TextLabel", row)
    lbl.Size = UDim2.new(1, -56, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = C_TEXT
    lbl.Font = Enum.Font.GothamSemibold
    lbl.TextSize = 10
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.ZIndex = 4
    registerText(lbl, true)

    local switchTrack = Instance.new("TextButton", row)
    switchTrack.Size = UDim2.new(0, 44, 0, 20)
    switchTrack.Position = UDim2.new(1, -50, 0.5, -10)
    switchTrack.Text = ""
    switchTrack.ZIndex = 4
    local trackBody = buildLiquidGlass(switchTrack, {
        radius = 10,
        tint = initialState and C_GREEN or Color3.fromRGB(28, 34, 46),
        fixedAlpha = initialState and 0.18 or 0.58,
    })

    local droplet = createLiquidDroplet(
        switchTrack,
        UDim2.new(0, 22, 0, 16),
        initialState and UDim2.new(1, -24, 0.5, -8) or UDim2.new(0, 2, 0.5, -8),
        8
    )

    local lockId = {}
    local state = initialState
    local isDraggingSwitch = false
    local pressTime = 0
    local startX = 0
    local lastX = 0
    local currentPct = initialState and 1 or 0

    local function applyComplete(pct, velX)
        pct = math.clamp(pct, 0, 1)
        currentPct = pct
        local maxTravel = 44 - 22 - 4
        droplet.frame.Position = UDim2.new(0, 2 + pct * maxTravel, 0.5, -8)
        droplet:setLiquidState(true, velX)

        if pct >= 0.85 then
            trackBody.BackgroundColor3 = C_GREEN
            trackBody.BackgroundTransparency = 0.18
        else
            trackBody.BackgroundColor3 = Color3.fromRGB(28, 34, 46)
            trackBody.BackgroundTransparency = 0.58
        end
    end

    local function commitState(newState)
        state = newState
        currentPct = state and 1 or 0
        droplet:setLiquidState(false, 0)
        TweenService:Create(droplet.frame, TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Position = state and UDim2.new(1, -24, 0.5, -8) or UDim2.new(0, 2, 0.5, -8),
        }):Play()
        TweenService:Create(trackBody, TweenInfo.new(0.22, Enum.EasingStyle.Quad), {
            BackgroundColor3 = state and C_GREEN or Color3.fromRGB(28, 34, 46),
            BackgroundTransparency = state and 0.18 or 0.58,
        }):Play()
        onToggle(state)
    end

    switchTrack.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if not tryLockInput(lockId, input) then return end
            isDraggingSwitch = true
            pressTime = tick()
            startX = input.Position.X
            lastX = startX
            droplet:setLiquidState(true, 0)
        end
    end)

    UIS.InputChanged:Connect(function(input)
        if isDraggingSwitch and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local dx = input.Position.X - startX
            local vx = input.Position.X - lastX
            lastX = input.Position.X
            local basePct = state and 1 or 0
            applyComplete(basePct + dx / 18, vx)
        end
    end)

    UIS.InputEnded:Connect(function(input)
        if isDraggingSwitch and isLockedBy(lockId, input) and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            isDraggingSwitch = false
            releaseInputLock(lockId)
            local dt = tick() - pressTime
            local moved = math.abs(input.Position.X - startX)
            if dt <= 0.18 and moved < 5 then
                commitState(not state)
            else
                commitState(currentPct >= 0.5)
            end
        end
    end)

    return row
end

-- ===================== PAGE 1: CONTROL =====================
makeSectionHeader(pages[1], "MAIN", 0)

local activeBtn = Instance.new("TextButton", pages[1])
activeBtn.Size = UDim2.new(1, 0, 0, 26)
activeBtn.Position = UDim2.new(0, 0, 0, 13)
activeBtn.Text = "Active"
activeBtn.TextColor3 = C_TEXT
activeBtn.Font = Enum.Font.GothamBold
activeBtn.TextSize = 11
activeBtn.ZIndex = 3
registerText(activeBtn, true)
local activeBody = buildLiquidGlass(activeBtn, { radius = 13, fixedAlpha = 0.66 })

makeSectionHeader(pages[1], "TARGET & PLAYER NAME", 44)

local modeSeg
modeSeg = createLiquidSegmented(pages[1], {"Self", "Player"}, UDim2.new(0.46, -2, 0, 26), UDim2.new(0, 0, 0, 57), 13, 10, function(idx)
    currentMode = (idx == 1) and "self" or "target"
end)

local nameBoxWrap = Instance.new("Frame", pages[1])
nameBoxWrap.Size = UDim2.new(0.54, -2, 0, 26)
nameBoxWrap.Position = UDim2.new(0.46, 2, 0, 57)
nameBoxWrap.ZIndex = 3
local nameBoxBody = buildLiquidGlass(nameBoxWrap, { radius = 13, fixedAlpha = 0.68 })

local nameInput = Instance.new("TextBox", nameBoxWrap)
nameInput.Size = UDim2.new(1, -14, 1, 0)
nameInput.Position = UDim2.new(0, 7, 0, 0)
nameInput.BackgroundTransparency = 1
nameInput.PlaceholderText = "Name / Initial..."
nameInput.PlaceholderColor3 = C_MUTED
nameInput.Text = ""
nameInput.TextColor3 = C_TEXT
nameInput.Font = Enum.Font.GothamSemibold
nameInput.TextSize = 9
nameInput.ClearTextOnFocus = false
nameInput.TextXAlignment = Enum.TextXAlignment.Left
nameInput.ZIndex = 4
registerText(nameInput, true)

local function findPlayerByPrefix(query)
    local q = string.lower((query or ""):gsub("^%s*(.-)%s*$", "%1"))
    if q == "" then return nil end

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
            local n = string.lower(p.Name)
            local dn = string.lower(p.DisplayName)
            if string.sub(n, 1, #q) == q or string.sub(dn, 1, #q) == q then
                return p
            end
        end
    end

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
            local n = string.lower(p.Name)
            local dn = string.lower(p.DisplayName)
            if string.find(n, q, 1, true) or string.find(dn, q, 1, true) then
                return p
            end
        end
    end
    return nil
end

nameInput.Focused:Connect(function()
    if activeInputLock ~= nil then
        nameInput:ReleaseFocus()
        return
    end
    TweenService:Create(nameBoxBody, TweenInfo.new(0.18), {
        BackgroundColor3 = C_ACCENT,
        BackgroundTransparency = 0.45,
    }):Play()
end)

nameInput.FocusLost:Connect(function()
    TweenService:Create(nameBoxBody, TweenInfo.new(0.22), {
        BackgroundColor3 = Color3.fromRGB(10, 14, 24),
        BackgroundTransparency = 0.68,
    }):Play()
    targetQuery = nameInput.Text
    if targetQuery:gsub("%s+", "") ~= "" then
        currentMode = "target"
        modeSeg.selectIndex(2, false)
    end
end)

nameInput:GetPropertyChangedSignal("Text"):Connect(function()
    targetQuery = nameInput.Text
    if targetQuery:gsub("%s+", "") ~= "" and currentMode ~= "target" then
        currentMode = "target"
        modeSeg.selectIndex(2, false)
    end
end)

-- Thrust Speed Slider
createLiquidSlider(pages[1], 89, "Speed", "1.0x", 0.30, function(rel, rightLbl)
    thrustSpeed = 3.0 + rel * 23.0
    local mult = 0.3 + rel * 2.3
    rightLbl.Text = string.format("%.1fx", mult)
end)

local squirtBtn = Instance.new("TextButton", pages[1])
squirtBtn.Size = UDim2.new(0.56, -2, 0, 26)
squirtBtn.Position = UDim2.new(0, 0, 0, 121)
squirtBtn.Text = "Squirt"
squirtBtn.TextColor3 = WHITE_COLOR
squirtBtn.Font = Enum.Font.GothamBold
squirtBtn.TextSize = 11
squirtBtn.ZIndex = 3
registerText(squirtBtn, true)
local squirtBody = buildLiquidGlass(squirtBtn, { radius = 13, tint = C_ACCENT, fixedAlpha = 0.25 })

local offBtn = Instance.new("TextButton", pages[1])
offBtn.Size = UDim2.new(0.44, -2, 0, 26)
offBtn.Position = UDim2.new(0.56, 2, 0, 121)
offBtn.Text = "Stop"
offBtn.TextColor3 = Color3.fromRGB(255, 175, 185)
offBtn.Font = Enum.Font.GothamBold
offBtn.TextSize = 11
offBtn.ZIndex = 3
registerText(offBtn, true)
local offBody = buildLiquidGlass(offBtn, { radius = 13, tint = Color3.fromRGB(165, 32, 48), fixedAlpha = 0.36 })

-- ===================== PAGE 2: PHYSICS =====================
makeSectionHeader(pages[2], "STIFFNESS (DRAG OR TAP)", 0)

createLiquidSegmented(pages[2], {"Floppy", "Semi", "Hard"}, UDim2.new(1, 0, 0, 26), UDim2.new(0, 0, 0, 14), 13, 10, function(idx)
    activePhysicsMode = (idx == 1 and "floppy") or (idx == 2 and "semi") or "hard"
    swayX, swayY, swayZ = 0, 0, 0
    swayVelX, swayVelY, swayVelZ = 0, 0, 0
    table.clear(chainPoints)
    table.clear(chainOldPoints)
end)

makeSectionHeader(pages[2], "SOLVER", 48)

makeLiquidToggleRow(pages[2], "Smooth Collision", 62, true, function(val)
    smartCollision = val
end)

makeLiquidToggleRow(pages[2], "Wide Front Arc", 96, true, function(val)
    wideArcEnabled = val
end)

-- ===================== PAGE 3: STYLE =====================
makeSectionHeader(pages[3], "TONE & DETAILS", 0)

local toneRow = Instance.new("Frame", pages[3])
toneRow.Size = UDim2.new(1, 0, 0, 26)
toneRow.Position = UDim2.new(0, 0, 0, 14)
toneRow.BackgroundTransparency = 1
toneRow.ZIndex = 3

local updateColors

createLiquidSegmented(toneRow, {"Dark", "Light"}, UDim2.new(0.48, -2, 1, 0), UDim2.new(0, 0, 0, 0), 13, 9, function(idx)
    isBrownMode = (idx == 1)
    if updateColors then updateColors() end
end)

local pinkBtn = Instance.new("TextButton", toneRow)
pinkBtn.Size = UDim2.new(0.52, -2, 1, 0)
pinkBtn.Position = UDim2.new(0.48, 2, 0, 0)
pinkBtn.Text = "Pink Tip: ON"
pinkBtn.TextColor3 = WHITE_COLOR
pinkBtn.Font = Enum.Font.GothamBold
pinkBtn.TextSize = 9
pinkBtn.ZIndex = 3
registerText(pinkBtn, true)
local pinkBody = buildLiquidGlass(pinkBtn, { radius = 13, tint = PINK_COLOR, fixedAlpha = 0.35 })

attachLiquidButtonFX(pinkBtn, pinkBody, 0.35, function()
    pinkTipEnabled = not pinkTipEnabled
    pinkBtn.Text = pinkTipEnabled and "Pink Tip: ON" or "Pink Tip: OFF"
    TweenService:Create(pinkBody, TweenInfo.new(0.22), {
        BackgroundColor3 = pinkTipEnabled and PINK_COLOR or Color3.fromRGB(14, 18, 28),
        BackgroundTransparency = pinkTipEnabled and 0.35 or 0.72,
    }):Play()
    if updateColors then updateColors() end
end)

makeSectionHeader(pages[3], "LIQUID GLASS OPACITY", 48)

createLiquidSlider(pages[3], 62, "Clear", "Tinted", glassTintLevel, function(rel)
    updateGlassOpacity(rel)
end)

local clearDropsBtn = Instance.new("TextButton", pages[3])
clearDropsBtn.Size = UDim2.new(1, 0, 0, 26)
clearDropsBtn.Position = UDim2.new(0, 0, 0, 96)
clearDropsBtn.Text = "Clear Drops"
clearDropsBtn.TextColor3 = C_TEXT
clearDropsBtn.Font = Enum.Font.GothamBold
clearDropsBtn.TextSize = 10
clearDropsBtn.ZIndex = 3
registerText(clearDropsBtn, true)
local clearDropsBody = buildLiquidGlass(clearDropsBtn, { radius = 13, fixedAlpha = 0.66 })

updateGlassOpacity(glassTintLevel)

-- ===================== WINDOW DRAG, COLLAPSE & OPTICS =====================
local windowLockId = {}
local dragging, dragStart, startPos
local dragVel = Vector2.zero
local lastDragPos = nil

topBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        if not tryLockInput(windowLockId, input) then return end
        dragging = true
        dragStart = input.Position
        startPos = main.Position
        lastDragPos = Vector2.new(input.Position.X, input.Position.Y)
        dragVel = Vector2.zero
    end
end)

UIS.InputChanged:Connect(function(input)
    if dragging and isLockedBy(windowLockId, input) and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local cur = Vector2.new(input.Position.X, input.Position.Y)
        if lastDragPos then
            dragVel = cur - lastDragPos
        end
        lastDragPos = cur
        local delta = input.Position - dragStart
        main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)

UIS.InputEnded:Connect(function(input)
    if dragging and isLockedBy(windowLockId, input) and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
        dragging = false
        releaseInputLock(windowLockId)
        local curPos = main.Position
        local throwX = math.clamp(dragVel.X * 2.2, -32, 32)
        local throwY = math.clamp(dragVel.Y * 2.2, -32, 32)
        if math.abs(throwX) > 1 or math.abs(throwY) > 1 then
            TweenService:Create(main, TweenInfo.new(0.55, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), {
                Position = UDim2.new(curPos.X.Scale, curPos.X.Offset + throwX, curPos.Y.Scale, curPos.Y.Offset + throwY),
            }):Play()
        end
    end
end)

uiAnimConn = RunService.RenderStepped:Connect(function()
    if not sg or not sg.Parent then return end
    local cam = workspace.CurrentCamera
    local camShift = 0
    if cam then
        local _, yaw, pitch = cam.CFrame:ToOrientation()
        camShift = math.deg(yaw + pitch) * 0.5
    end
    local dragShift = (main.AbsolutePosition.X + main.AbsolutePosition.Y) * 0.16
    local edgeAngle = (45 + camShift + dragShift) % 360

    for _, g in ipairs(edgeGradients) do
        if g.rimGrad and g.rimGrad.Parent then
            g.rimGrad.Rotation = edgeAngle
        end
    end
end)

local isExpanded = true
attachLiquidButtonFX(minBtn, minBody, 0.65, function()
    isExpanded = not isExpanded
    if not isExpanded then
        content.Visible = false
        divLine.Visible = false
        minBtn.Text = "+"
        TweenService:Create(main, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Size = COLLAPSED_SIZE,
        }):Play()
    else
        minBtn.Text = "–"
        TweenService:Create(main, TweenInfo.new(0.40, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Size = EXPANDED_SIZE,
        }):Play()
        task.delay(0.14, function()
            if isExpanded and content then
                content.Visible = true
                divLine.Visible = true
            end
        end)
    end
end)

attachLiquidButtonFX(closeBtn, closeBody, 0.45, function()
    activeInputLock = nil
    if updateConn then updateConn:Disconnect(); updateConn = nil end
    if uiAnimConn then uiAnimConn:Disconnect(); uiAnimConn = nil end
    sg:Destroy()
end)

-- ===================== CORE HELPERS =====================
local function sendCFrame(prop, cf)
    if not prop or not prop.Parent then return end
    if cf.Position ~= cf.Position then return end
    local rem = prop:FindFirstChild("SetCurrentCFrame")
    if rem then
        task.spawn(function()
            pcall(function() rem:InvokeServer(cf) end)
        end)
    end
end

local function setPropColor(prop, col)
    if not prop or not prop.Parent then return end
    local colorRem = prop:FindFirstChild("ChangePropColor")
    if colorRem then
        task.spawn(function()
            pcall(function() colorRem:InvokeServer(col) end)
        end)
    end
end

updateColors = function()
    if not isTrolling or #myProps < 15 then return end
    local skinCol = isBrownMode and BROWN_COLOR or LIGHT_COLOR
    for i = 1, 15 do
        local targetCol
        if i == 13 then
            targetCol = pinkTipEnabled and PINK_COLOR or skinCol
        elseif i >= 14 then
            targetCol = WHITE_COLOR
        else
            targetCol = skinCol
        end
        setPropColor(myProps[i], targetCol)
    end
end

local function resetSplashDrops()
    for idx = 1, 2 do
        local d = splashDrops[idx]
        d.active = false
        d.spawnAt = 0
        d.pos = Vector3.zero
        d.vel = Vector3.zero
        d.grounded = false
        d.landTime = 0
        d.cf = HIDDEN_CF
        d.forceHide = true
    end
end

local function getConesFolder()
    local wc = workspace:FindFirstChild("WorkspaceCom")
    return wc and wc:FindFirstChild("001_TrafficCones")
end

local function collectMyProps(cones)
    local list = {}
    if not cones then return list end
    local targetName = "Prop" .. LP.Name
    for _, v in ipairs(cones:GetChildren()) do
        if v.Name == targetName then
            table.insert(list, v)
        end
    end
    return list
end

local function autoSetupProps()
    if isSpawning then return false end
    local cones = getConesFolder()
    if not cones then
        activeBtn.Text = "Folder Missing"
        return false
    end

    local current = collectMyProps(cones)
    if #current >= 15 then
        return true
    end

    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hrp or not hum then return false end

    local reFolder = ReplicatedStorage:FindFirstChild("RE")
    local pickToolRem = reFolder and reFolder:FindFirstChild("1Too1l")
    local propMenuRem = reFolder and reFolder:FindFirstChild("1Clea1rTool1s")
    if not pickToolRem or not propMenuRem then
        activeBtn.Text = "Remotes Missing"
        return false
    end

    isSpawning = true
    activeBtn.Text = "Equipping..."

    local tool = char:FindFirstChild("PropMaker") or (LP:FindFirstChild("Backpack") and LP.Backpack:FindFirstChild("PropMaker"))
    if not tool then
        pcall(function() pickToolRem:InvokeServer("PickingTools", "PropMaker") end)
        for _ = 1, 20 do
            tool = char:FindFirstChild("PropMaker") or (LP:FindFirstChild("Backpack") and LP.Backpack:FindFirstChild("PropMaker"))
            if tool then break end
            task.wait(0.05)
        end
    end

    if not tool then
        activeBtn.Text = "Tool Failed"
        isSpawning = false
        return false
    end

    if tool.Parent ~= char then
        hum:EquipTool(tool)
        task.wait(0.15)
    end

    local placeRemote = tool:FindFirstChild("Tool_PropMake")
    if not placeRemote then
        activeBtn.Text = "No Place Remote"
        isSpawning = false
        return false
    end

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = {char, cones, workspace.CurrentCamera}

    local frontPos = hrp.Position + hrp.CFrame.LookVector * 4.5
    local hit = workspace:Raycast(frontPos + Vector3.new(0, 6, 0), Vector3.new(0, -25, 0), rayParams)
    local hitPart = hit and hit.Instance or workspace.Terrain
    local hitPos = hit and hit.Position or Vector3.new(frontPos.X, hrp.Position.Y - 3, frontPos.Z)

    pcall(function() propMenuRem:FireServer("OpenPropMenu") end)
    task.wait(0.1)

    current = collectMyProps(cones)
    if #current == 0 then
        activeBtn.Text = "Spawning Block..."
        pcall(function() propMenuRem:FireServer("RequestingPropName", "Block1", "Building") end)
        task.wait(0.12)
        pcall(function() placeRemote:FireServer(hitPart, hitPos) end)
        for _ = 1, 25 do
            current = collectMyProps(cones)
            if #current >= 1 then break end
            task.wait(0.06)
        end
    end

    if #current >= 1 and #current < 13 then
        local baseBlock = current[1]
        local dupeRem = baseBlock:FindFirstChild("DuplicateProp")
        if dupeRem then
            while #current < 13 do
                activeBtn.Text = string.format("Blocks %d/13...", #current + 1)
                pcall(function() dupeRem:InvokeServer() end)
                task.wait(0.2)
                current = collectMyProps(cones)
            end
        end
    end

    current = collectMyProps(cones)
    if #current == 13 then
        activeBtn.Text = "Spawning Cone..."
        pcall(function() propMenuRem:FireServer("RequestingPropName", "Cone", "Building") end)
        task.wait(0.12)
        pcall(function() placeRemote:FireServer(hitPart, hitPos + Vector3.new(2.5, 0, 0)) end)
        for _ = 1, 25 do
            current = collectMyProps(cones)
            if #current >= 14 then break end
            task.wait(0.06)
        end
    end

    current = collectMyProps(cones)
    if #current == 14 then
        activeBtn.Text = "Cones 2/2..."
        local baseCone = current[14]
        local coneDupe = baseCone:FindFirstChild("DuplicateProp")
        if coneDupe then
            pcall(function() coneDupe:InvokeServer() end)
            task.wait(0.2)
        end
    end

    pcall(function() propMenuRem:FireServer("ClosePropMenu") end)
    pcall(function() hum:UnequipTools() end)

    current = collectMyProps(cones)
    isSpawning = false
    if #current >= 15 then
        return true
    else
        activeBtn.Text = string.format("Got %d/15", #current)
        return false
    end
end

-- ===================== ZERO-LAG & JUMP-SYNCED PHYSICS =====================
local worldRayParams = RaycastParams.new()
worldRayParams.FilterType = Enum.RaycastFilterType.Exclude

local cachedMyParts = {}
local cachedOtherParts = {}
local lastCacheTime = 0
local lastAnchorPos = nil

local function getSyncedRootCFrame(hrp, vel)
    local look = hrp.CFrame.LookVector
    local yaw = math.atan2(-look.X, -look.Z)
    local leadOffset = vel * 0.045
    return CFrame.new(hrp.Position + leadOffset) * CFrame.Angles(0, yaw, 0)
end

local function getMaxBendAngle(index)
    if wideArcEnabled then
        if index <= 6 then
            return math.rad(11 + (index - 2) * 2.4)
        else
            return math.rad(24)
        end
    else
        return math.rad(32)
    end
end

local function clampBendAngle(prevDir, curDir, maxAngleRad)
    local dot = math.clamp(prevDir:Dot(curDir), -1, 1)
    local angle = math.acos(dot)
    if angle <= maxAngleRad then
        return curDir
    end
    local axis = prevDir:Cross(curDir)
    if axis.Magnitude < 0.0001 then
        axis = prevDir:Cross(Vector3.yAxis)
        if axis.Magnitude < 0.0001 then
            axis = Vector3.xAxis
        end
    end
    return (CFrame.fromAxisAngle(axis.Unit, maxAngleRad) * prevDir).Unit
end

local function refreshCollisionCache(now, originPos, conesFolder)
    if (now - lastCacheTime) < 0.45 then return end
    lastCacheTime = now

    table.clear(cachedMyParts)
    table.clear(cachedOtherParts)
    local worldExcludes = {workspace.CurrentCamera, conesFolder}

    for _, p in ipairs(Players:GetPlayers()) do
        local char = p.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if char and hrp then
            table.insert(worldExcludes, char)
            local isSelf = (p == LP)
            if isSelf or (hrp.Position - originPos).Magnitude <= 45 then
                for _, inst in ipairs(char:GetChildren()) do
                    if inst:IsA("BasePart") and inst ~= hrp then
                        if isSelf then
                            table.insert(cachedMyParts, inst)
                        else
                            table.insert(cachedOtherParts, inst)
                        end
                    end
                end
            end
        end
    end

    worldRayParams.FilterDescendantsInstances = worldExcludes
end

local function pushOutOfPartsFast(point, partsList, radius)
    local totalPush = Vector3.zero
    for _, part in ipairs(partsList) do
        if part and part.Parent then
            local pos = part.Position
            if (point - pos).Magnitude < 4.5 then
                local cf = part.CFrame
                local half = part.Size * 0.5
                local localPos = cf:PointToObjectSpace(point + totalPush)

                local clamped = Vector3.new(
                    math.clamp(localPos.X, -half.X, half.X),
                    math.clamp(localPos.Y, -half.Y, half.Y),
                    math.clamp(localPos.Z, -half.Z, half.Z)
                )

                local closestWorld = cf:PointToWorldSpace(clamped)
                local delta = (point + totalPush) - closestWorld
                local dist = delta.Magnitude

                if dist < radius then
                    local pushDir = (dist > 0.0001) and delta.Unit or Vector3.yAxis
                    if pushDir.Y > -0.25 then
                        pushDir = (pushDir + Vector3.new(0, 0.45, 0)).Unit
                    end
                    totalPush = totalPush + pushDir * (radius - dist)
                end
            end
        end
    end
    return totalPush
end

local function computeCollisionPush(point, checkBodies)
    local push = Vector3.zero

    local floorRay = workspace:Raycast(point + Vector3.new(0, 1.4, 0), Vector3.new(0, -3.6, 0), worldRayParams)
    if floorRay then
        local floorY = floorRay.Position.Y + CUBE_RADIUS
        if point.Y < floorY then
            push = push + Vector3.new(0, floorY - point.Y, 0)
        end
    end

    if checkBodies then
        local probe = point + push
        push = push + pushOutOfPartsFast(probe, cachedMyParts, CUBE_RADIUS)
        push = push + pushOutOfPartsFast(point + push, cachedOtherParts, CUBE_RADIUS)
    end

    return push
end

local function applySmoothPush(points, idx, push, totalPoints)
    if push.Magnitude < 0.0001 then return end
    for offset = -2, 2 do
        local targetIdx = idx + offset
        if targetIdx >= 3 and targetIdx <= totalPoints then
            local weight = (offset == 0 and 1.0) or (math.abs(offset) == 1 and 0.55) or 0.22
            points[targetIdx] = points[targetIdx] + push * weight
        end
    end
end

local function orientPyramidSplash(pos, splashDir, surfaceNormal)
    local tipDir = (splashDir.Magnitude > 0.001) and splashDir.Unit or Vector3.new(0, 0, -1)
    if surfaceNormal then
        local flatDir = tipDir - surfaceNormal * tipDir:Dot(surfaceNormal)
        if flatDir.Magnitude < 0.001 then
            local ref = (math.abs(surfaceNormal.Y) > 0.95) and Vector3.zAxis or Vector3.yAxis
            flatDir = ref:Cross(surfaceNormal)
        end
        local up = flatDir.Unit
        local right = up:Cross(surfaceNormal).Unit
        local back = right:Cross(up).Unit
        return CFrame.fromMatrix(pos, right, up, back)
    else
        local ref = (math.abs(tipDir.Y) > 0.95) and Vector3.zAxis or Vector3.yAxis
        local right = ref:Cross(tipDir).Unit
        local back = right:Cross(tipDir).Unit
        return CFrame.fromMatrix(pos, right, tipDir, back)
    end
end

local function stepSplashDrops(now, frameDt, charVel)
    local grav = workspace.Gravity
    for idx = 1, 2 do
        local d = splashDrops[idx]
        if d.active then
            if now < d.spawnAt then
                d.cf = HIDDEN_CF
            elseif d.pos == Vector3.zero then
                local dir = (lastTipDir.Magnitude > 0.001) and lastTipDir.Unit or Vector3.new(0, 0, -1)
                local right = dir:Cross(Vector3.yAxis)
                if right.Magnitude < 0.001 then right = Vector3.xAxis end
                right = right.Unit

                d.pos = lastTipPos + dir * 0.4
                local flatCharVel = Vector3.new(charVel.X, 0, charVel.Z) * 0.35
                d.vel = dir * 42 + Vector3.new(0, 16, 0) + right * (d.spread * 6.0) + flatCharVel
                d.dir = d.vel.Unit
                d.cf = orientPyramidSplash(d.pos, d.dir, nil)
            elseif not d.grounded then
                d.vel = d.vel + Vector3.new(0, -grav * frameDt, 0)
                if d.vel.Magnitude > 0.01 then
                    d.dir = d.vel.Unit
                end
                local moveStep = d.vel * frameDt
                local nextPos = d.pos + moveStep

                local rayDir = moveStep + (moveStep.Magnitude > 0.0001 and moveStep.Unit * DROP_RADIUS or Vector3.new(0, -DROP_RADIUS, 0))
                local hit = workspace:Raycast(d.pos, rayDir, worldRayParams)

                if hit then
                    d.pos = hit.Position + hit.Normal * (DROP_RADIUS * 0.75)
                    d.vel = Vector3.zero
                    d.grounded = true
                    d.landTime = now
                    d.cf = orientPyramidSplash(d.pos, d.dir, hit.Normal)
                else
                    d.pos = nextPos
                    d.cf = orientPyramidSplash(d.pos, d.dir, nil)
                    if (now - d.spawnAt) > 4.5 then
                        d.active = false
                        d.pos = Vector3.zero
                        d.cf = HIDDEN_CF
                        d.forceHide = true
                    end
                end
            else
                if (now - d.landTime) >= 3.0 then
                    d.active = false
                    d.grounded = false
                    d.pos = Vector3.zero
                    d.cf = HIDDEN_CF
                    d.forceHide = true
                end
            end
        end
    end
end

local function activateRig(mode)
    if isSpawning then return end
    local char = LP.Character
    if not char or not char:FindFirstChild("HumanoidRootPart") then return end

    local cones = getConesFolder()
    if not cones then return end

    myProps = collectMyProps(cones)
    if #myProps < 15 then
        local ok = autoSetupProps()
        if not ok then return end
        myProps = collectMyProps(cones)
        if #myProps < 15 then return end
    end

    currentMode = mode or "self"
    modeSeg.selectIndex((currentMode == "self") and 1 or 2, false)

    if isTrolling and updateConn then
        return
    end

    isTrolling = true
    TweenService:Create(activeBody, TweenInfo.new(0.25), {
        BackgroundColor3 = C_GREEN,
        BackgroundTransparency = 0.22,
    }):Play()
    activeBtn.Text = "Active (ON)"
    lastCacheTime = 0
    lastAnchorPos = nil

    table.clear(chainPoints)
    table.clear(chainOldPoints)
    swayX, swayY, swayZ = 0, 0, 0
    swayVelX, swayVelY, swayVelZ = 0, 0, 0
    resetSplashDrops()

    updateColors()
    sendCFrame(myProps[14], HIDDEN_CF)
    sendCFrame(myProps[15], HIDDEN_CF)

    if updateConn then updateConn:Disconnect() end
    local lastNet = tick()
    local lastHiddenSync = tick()
    local thrustPhase = 0

    updateConn = RunService.RenderStepped:Connect(function(rawDt)
        local now = tick()
        local frameDt = math.min(rawDt, 0.05)

        local currentHrp = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
        if not currentHrp then return end

        if #worldRayParams.FilterDescendantsInstances == 0 then
            worldRayParams.FilterDescendantsInstances = {LP.Character, workspace.CurrentCamera, cones}
        end

        local charVel = currentHrp.AssemblyLinearVelocity
        stepSplashDrops(now, frameDt, charVel)

        local elapsed = now - lastNet
        if elapsed < 0.025 then return end
        lastNet = now
        local dt = math.min(elapsed, 0.08)

        thrustPhase = thrustPhase + dt * thrustSpeed
        local targetCFrame = getSyncedRootCFrame(currentHrp, charVel)
        local localVel = currentHrp.CFrame:VectorToObjectSpace(charVel)

        if currentMode == "target" then
            local targetPlayer = findPlayerByPrefix(targetQuery)
            if targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChild("HumanoidRootPart") then
                local targetHrp = targetPlayer.Character.HumanoidRootPart
                local tVel = targetHrp.AssemblyLinearVelocity
                local thrust = math.sin(thrustPhase) * 1.65
                local distBehind = 28.0 + thrust

                local predictedTargetPos = targetHrp.Position + tVel * 0.045
                local targetPos = predictedTargetPos - (targetHrp.CFrame.LookVector * distBehind)
                local basePos = Vector3.new(targetPos.X, predictedTargetPos.Y, targetPos.Z)
                local aimPos = Vector3.new(predictedTargetPos.X, predictedTargetPos.Y, predictedTargetPos.Z)
                targetCFrame = CFrame.lookAt(basePos, aimPos)
                localVel = targetHrp.CFrame:VectorToObjectSpace(tVel)
            end
        end

        sendCFrame(myProps[1], targetCFrame * CFrame.new(-1.25, -2.3, -1.6))
        sendCFrame(myProps[2], targetCFrame * CFrame.new(1.25, -2.3, -1.6))

        if activePhysicsMode == "floppy" then
            local totalPoints = NUM_SEGMENTS + 1
            local baseAnchorCF = targetCFrame * CFrame.new(0, -1.8, -1.6)
            local anchorPos = baseAnchorCF.Position
            local forwardDir = targetCFrame.LookVector
            local rootOutDir = (forwardDir * 0.94 + Vector3.new(0, -0.34, 0)).Unit

            if smartCollision then
                refreshCollisionCache(now, anchorPos, cones)
            else
                worldRayParams.FilterDescendantsInstances = {LP.Character, workspace.CurrentCamera, cones}
            end

            if #chainPoints < totalPoints then
                table.clear(chainPoints)
                table.clear(chainOldPoints)
                for i = 1, totalPoints do
                    local p = (baseAnchorCF * CFrame.new(0, 0, -(i - 1) * SEGMENT_LEN)).Position
                    table.insert(chainPoints, p)
                    table.insert(chainOldPoints, p)
                end
                lastAnchorPos = anchorPos
            end

            local anchorDelta = lastAnchorPos and (anchorPos - lastAnchorPos) or Vector3.zero
            lastAnchorPos = anchorPos
            local carryFactor = 0.78

            chainPoints[1] = anchorPos
            chainOldPoints[1] = anchorPos

            for i = 2, totalPoints do
                local nodeCarry = math.clamp(1.0 - (i - 2) * 0.03, 0.65, 1.0) * carryFactor
                chainPoints[i] = chainPoints[i] + anchorDelta * nodeCarry
                chainOldPoints[i] = chainOldPoints[i] + anchorDelta * nodeCarry

                local vel = chainPoints[i] - chainOldPoints[i]
                if vel.Magnitude > 1.35 then
                    vel = vel.Unit * 1.35
                end
                chainOldPoints[i] = chainPoints[i]
                chainPoints[i] = chainPoints[i] + vel * 0.76 + Vector3.new(0, -0.22, 0)
            end

            for i = 3, totalPoints do
                local midPos = (chainPoints[i - 1] + chainPoints[i]) * 0.5
                local push = computeCollisionPush(midPos, smartCollision)
                applySmoothPush(chainPoints, i, push, totalPoints)
            end

            for _ = 1, 7 do
                chainPoints[1] = anchorPos

                local targetFirstNode = chainPoints[1] + rootOutDir * SEGMENT_LEN
                chainPoints[2] = chainPoints[2]:Lerp(targetFirstNode, wideArcEnabled and 0.82 or 0.40)
                local d1 = chainPoints[2] - chainPoints[1]
                if d1.Magnitude > 0.0001 then
                    chainPoints[2] = chainPoints[1] + d1.Unit * SEGMENT_LEN
                end

                if smartCollision then
                    for i = 3, totalPoints - 1 do
                        local neighborMid = (chainPoints[i - 1] + chainPoints[i + 1]) * 0.5
                        chainPoints[i] = chainPoints[i]:Lerp(neighborMid, 0.24)
                    end
                end

                for i = 2, totalPoints do
                    local delta = chainPoints[i] - chainPoints[i - 1]
                    local dist = delta.Magnitude
                    if dist > 0.0001 then
                        local dir = delta.Unit
                        if smartCollision and i >= 3 then
                            local prevDelta = chainPoints[i - 1] - chainPoints[i - 2]
                            if prevDelta.Magnitude > 0.0001 then
                                dir = clampBendAngle(prevDelta.Unit, dir, getMaxBendAngle(i))
                            end
                        end
                        chainPoints[i] = chainPoints[i - 1] + dir * SEGMENT_LEN
                    end
                end

                if smartCollision then
                    for i = 3, totalPoints - 3 do
                        for j = i + 3, totalPoints do
                            local delta = chainPoints[j] - chainPoints[i]
                            local dist = delta.Magnitude
                            if dist < 2.15 then
                                local push = (dist > 0.0001 and delta.Unit or Vector3.yAxis) * ((2.15 - dist) * 0.35)
                                applySmoothPush(chainPoints, j, push, totalPoints)
                            end
                        end
                    end
                end
            end

            for i = 3, totalPoints do
                local push = computeCollisionPush(chainPoints[i], smartCollision)
                applySmoothPush(chainPoints, i, push, totalPoints)
            end
            for i = 2, totalPoints do
                local delta = chainPoints[i] - chainPoints[i - 1]
                if delta.Magnitude > 0.0001 then
                    chainPoints[i] = chainPoints[i - 1] + delta.Unit * SEGMENT_LEN
                end
            end

            local prevDir = baseAnchorCF.LookVector
            local prevUp = baseAnchorCF.UpVector

            for seg = 1, NUM_SEGMENTS do
                local pStart = chainPoints[seg]
                local pEnd = chainPoints[seg + 1]
                local midPoint = (pStart + pEnd) * 0.5
                local dir = pEnd - pStart
                local blockCF

                if dir.Magnitude > 0.001 then
                    local dirUnit = dir.Unit
                    local dot = math.clamp(prevDir:Dot(dirUnit), -1, 1)
                    if dot < 0.9999 then
                        local axis = prevDir:Cross(dirUnit)
                        if axis.Magnitude > 0.0001 then
                            prevUp = (CFrame.fromAxisAngle(axis.Unit, math.acos(dot)) * prevUp).Unit
                        end
                    end
                    local right = dirUnit:Cross(prevUp)
                    if right.Magnitude > 0.0001 then
                        prevUp = right.Unit:Cross(dirUnit).Unit
                    end
                    prevDir = dirUnit
                    blockCF = CFrame.lookAt(midPoint, pEnd, prevUp)
                else
                    blockCF = baseAnchorCF * CFrame.new(0, 0, -(seg - 0.5) * SEGMENT_LEN)
                end

                sendCFrame(myProps[seg + 2], blockCF)
            end

            lastTipPos = chainPoints[totalPoints]
            local tipVec = chainPoints[totalPoints] - chainPoints[totalPoints - 1]
            lastTipDir = (tipVec.Magnitude > 0.001) and tipVec.Unit or forwardDir
        elseif activePhysicsMode == "semi" then
            worldRayParams.FilterDescendantsInstances = {LP.Character, workspace.CurrentCamera, cones}

            local horizSpeed = Vector3.new(localVel.X, 0, localVel.Z).Magnitude
            local moveFactor = math.clamp(horizSpeed / 16, 0, 1.5)
            local walkBob = math.sin(now * 14.5) * 0.24 * moveFactor
            local walkSway = math.cos(now * 7.25) * 0.30 * moveFactor
            local walkRoll = math.sin(now * 7.25) * 0.22 * moveFactor

            local targetSwayX = math.clamp(localVel.Z * 0.042 + localVel.Y * -0.028 + walkBob, -1.05, 1.05)
            local targetSwayY = math.clamp(localVel.X * -0.042 + walkSway, -1.05, 1.05)
            local targetSwayZ = math.clamp(localVel.X * 0.025 + walkRoll, -0.65, 0.65)

            local stiffness, damping = 52, 8.5
            swayVelX = swayVelX + ((targetSwayX - swayX) * stiffness - swayVelX * damping) * dt
            swayVelY = swayVelY + ((targetSwayY - swayY) * stiffness - swayVelY * damping) * dt
            swayVelZ = swayVelZ + ((targetSwayZ - swayZ) * stiffness - swayVelZ * damping) * dt

            swayX = swayX + swayVelX * dt
            swayY = swayY + swayVelY * dt
            swayZ = swayZ + swayVelZ * dt

            local currentCF = targetCFrame * CFrame.new(0, -1.8, -1.6)
            local baseTilt = math.rad(-14)

            for i = 3, 13 do
                local segIndex = i - 2
                local t = segIndex / NUM_SEGMENTS
                local flexWeight = (0.45 + t * 1.15) / NUM_SEGMENTS
                local waveLag = math.sin(now * 11 - segIndex * 0.45) * 0.032 * moveFactor

                local blockCF = currentCF * CFrame.new(0, 0, -SEGMENT_LEN * 0.5)
                sendCFrame(myProps[i], blockCF)

                currentCF = currentCF
                    * CFrame.new(0, 0, -SEGMENT_LEN)
                    * CFrame.Angles(
                        (baseTilt / NUM_SEGMENTS) + swayX * flexWeight + waveLag,
                        swayY * flexWeight,
                        swayZ * flexWeight
                    )
            end

            lastTipPos = currentCF.Position
            lastTipDir = currentCF.LookVector
        else
            worldRayParams.FilterDescendantsInstances = {LP.Character, workspace.CurrentCamera, cones}

            local currentCF = targetCFrame * CFrame.new(0, -1.8, -1.6)
            local stepBaseTilt = math.rad(5) / NUM_SEGMENTS

            for i = 3, 13 do
                local blockCF = currentCF * CFrame.new(0, 0, -SEGMENT_LEN * 0.5)
                sendCFrame(myProps[i], blockCF)
                currentCF = currentCF * CFrame.new(0, 0, -SEGMENT_LEN) * CFrame.Angles(stepBaseTilt, 0, 0)
            end

            lastTipPos = currentCF.Position
            lastTipDir = currentCF.LookVector
        end

        local periodicHide = (now - lastHiddenSync) >= 0.5
        if periodicHide then lastHiddenSync = now end

        for idx = 1, 2 do
            local d = splashDrops[idx]
            local prop = myProps[13 + idx]
            if d.active then
                sendCFrame(prop, d.cf)
            elseif d.forceHide or periodicHide then
                d.forceHide = false
                sendCFrame(prop, HIDDEN_CF)
            end
        end
    end)
end

attachLiquidButtonFX(clearDropsBtn, clearDropsBody, 0.66, function()
    resetSplashDrops()
    if myProps[14] then sendCFrame(myProps[14], HIDDEN_CF) end
    if myProps[15] then sendCFrame(myProps[15], HIDDEN_CF) end
end)

attachLiquidButtonFX(squirtBtn, squirtBody, 0.25, function()
    if not isTrolling or #myProps < 15 then return end
    local now = tick()
    for idx = 1, 2 do
        local d = splashDrops[idx]
        d.active = true
        d.spawnAt = (idx == 1) and now or (now + 0.13)
        d.grounded = false
        d.landTime = 0
        d.pos = Vector3.zero
        d.vel = Vector3.zero
        d.cf = HIDDEN_CF
        d.forceHide = false
        setPropColor(myProps[13 + idx], WHITE_COLOR)
    end
end)

attachLiquidButtonFX(activeBtn, activeBody, 0.66, function()
    task.spawn(activateRig, "self")
end)

attachLiquidButtonFX(offBtn, offBody, 0.36, function()
    isTrolling = false
    activeBtn.Text = "Active"
    TweenService:Create(activeBody, TweenInfo.new(0.25), {
        BackgroundColor3 = Color3.fromRGB(10, 14, 24),
        BackgroundTransparency = 0.66,
    }):Play()
    lastAnchorPos = nil
    resetSplashDrops()
    if myProps[14] then sendCFrame(myProps[14], HIDDEN_CF) end
    if myProps[15] then sendCFrame(myProps[15], HIDDEN_CF) end
    if updateConn then updateConn:Disconnect(); updateConn = nil end
    table.clear(myProps)
    table.clear(chainPoints)
    table.clear(chainOldPoints)
end)