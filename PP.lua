local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UIS               = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local HttpService       = game:GetService("HttpService")
local CoreGui           = game:GetService("CoreGui")
local Lighting          = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LP                = Players.LocalPlayer

while not LP do
    task.wait()
    LP = Players.LocalPlayer
end

-- ===================== KEY AUTH & WORKER CONFIG =====================
local WORKER_URL  = "https://pp-command.rendevs12.workers.dev"
local VERIFY_PATH = "/verify"
local TRACK_PATH  = "/track"
local KEY_FILE    = "PPBrookhaven_AccessKey.txt"

-- ===================== COLORS & CONSTANTS =====================
local BROWN_COLOR = Color3.fromRGB(139, 69, 19)
local PINK_COLOR  = Color3.fromRGB(255, 105, 180)
local LIGHT_COLOR = Color3.fromRGB(255, 224, 189)
local WHITE_COLOR = Color3.fromRGB(255, 255, 255)

-- ===================== PERSISTENT SETTINGS SYSTEM =====================
local CONFIG_FILE = "PPBrookhaven_LiquidGlass_Config.json"

local DEFAULT_CFG = {
    shaftY          = -1.80,
    shaftZ          = -1.55,
    segLen          = 2.05,
    ballsY          = -2.65,
    ballsX          = 1.15,
    ballsZ          = -1.55,
    sizeIdx         = 2,
    physicsIdx      = 1,
    isBrownMode     = true,
    pinkTipEnabled  = true,
    smartCollision  = true,
    wideArcEnabled  = true,
    autoSquirt      = false,
    thrustPct       = 0.30,
    squirtPower     = 0.55,
    glassTintLevel  = 0.25,
    winScale        = 0.5,
    winPosX         = 0.5,
    winPosY         = 0.5,
}

local cfg = {}
for k, v in pairs(DEFAULT_CFG) do
    cfg[k] = v
end

local function loadConfig()
    local loadedData = nil
    if type(isfile) == "function" and type(readfile) == "function" then
        pcall(function()
            if isfile(CONFIG_FILE) then
                loadedData = HttpService:JSONDecode(readfile(CONFIG_FILE))
            end
        end)
    end
    if not loadedData and type(getgenv) == "function" and getgenv().PPBrookhavenCfg then
        loadedData = getgenv().PPBrookhavenCfg
    end
    if type(loadedData) == "table" then
        for k, defaultVal in pairs(DEFAULT_CFG) do
            if loadedData[k] ~= nil and type(loadedData[k]) == type(defaultVal) then
                cfg[k] = loadedData[k]
            end
        end
    end
end

local saveDebounceThread = nil
local function saveConfig()
    if type(getgenv) == "function" then
        getgenv().PPBrookhavenCfg = cfg
    end
    if saveDebounceThread then
        task.cancel(saveDebounceThread)
    end
    saveDebounceThread = task.delay(0.25, function()
        if type(writefile) == "function" then
            pcall(function()
                writefile(CONFIG_FILE, HttpService:JSONEncode(cfg))
            end)
        end
    end)
end

loadConfig()

-- ===================== RUNTIME STATE FROM SAVED CONFIG =====================
local S = {
    isBrownMode       = cfg.isBrownMode,
    pinkTipEnabled    = cfg.pinkTipEnabled,
    isTrolling        = false,
    isSpawning        = false,
    currentMode       = "self",
    targetQuery       = "",
    targetPlayerIndex = 0,
    thrustSpeed       = 3.0 + cfg.thrustPct * 23.0,
    squirtPower       = cfg.squirtPower,
    autoSquirtEnabled = cfg.autoSquirt,
    activePhysicsMode = (cfg.physicsIdx == 1 and "floppy") or (cfg.physicsIdx == 2 and "semi") or "hard",
    smartCollision    = cfg.smartCollision,
    wideArcEnabled    = cfg.wideArcEnabled,
    updateConn        = nil,
    uiAnimConn        = nil,
    myProps           = {},
    accessKey         = "",
    keyVerified       = false,
    alive             = true,
    swayX             = 0,
    swayY             = 0,
    swayZ             = 0,
    swayVelX          = 0,
    swayVelY          = 0,
    swayVelZ          = 0,
    chainPoints       = {},
    chainOldPoints    = {},
    lastTipPos        = Vector3.zero,
    lastTipDir        = Vector3.new(0, 0, -1),
    activeInputLock   = nil,
    glassTintLevel    = cfg.glassTintLevel,
}

local RIG = {
    TOTAL_BUDGET   = 15,
    SEGMENT_LEN    = cfg.segLen,
    NUM_SEGMENTS   = (cfg.sizeIdx == 1 and 5) or (cfg.sizeIdx == 2 and 8) or 11,
    CUBE_RADIUS    = 1.25,
    DROP_RADIUS    = 0.45,
    HIDDEN_CF      = CFrame.new(0, -500, 0),
    SHAFT_ANCHOR_Y = cfg.shaftY,
    SHAFT_ANCHOR_Z = cfg.shaftZ,
    BALLS_OFFSET_Y = cfg.ballsY,
    BALLS_OFFSET_X = cfg.ballsX,
    BALLS_OFFSET_Z = cfg.ballsZ,
}

local splashDrops = {}

local function getMaxCones()
    return math.max(2, RIG.TOTAL_BUDGET - (2 + RIG.NUM_SEGMENTS))
end

local function rebuildSplashPool()
    table.clear(splashDrops)
    local count = getMaxCones()
    for i = 1, count do
        local spreadSign = (i % 2 == 0) and 1 or -1
        local spreadMag  = 0.14 + ((i - 1) / math.max(1, count)) * 0.34
        splashDrops[i] = {
            active    = false,
            spawnAt   = 0,
            pos       = Vector3.zero,
            vel       = Vector3.zero,
            dir       = Vector3.new(0, 0, -1),
            grounded  = false,
            landTime  = 0,
            cf        = RIG.HIDDEN_CF,
            spread    = spreadSign * spreadMag,
            forceHide = false,
        }
    end
end

rebuildSplashPool()

-- ===================== WORKER NETWORK & KEY HELPERS =====================
local Net = {}

function Net.mapReason(reason)
    local r = tostring(reason or "")
    if r == "" then return "Invalid key or server error" end
    if r == "Invalid Roblox UserId" then return "Invalid Roblox UserId" end
    if r == "Account bannato dallo script" then return "Account banned from script" end
    if r == "Inserisci la tua Key" then return "Please enter your Access Key" end
    if r == "Key inesistente o errata" then return "Key does not exist or is invalid" end
    if r == "Key revocata o scaduta" then return "Key revoked or expired" end
    if r == "Errore richiesta" then return "Server request error" end
    if string.sub(r, 1, 18) == "Key già legata a " then
        return "Key already bound to " .. string.sub(r, 19)
    end
    return r
end

function Net.post(path, payloadTable)
    local reqFn = (syn and syn.request)
        or http_request
        or request
        or (fluxus and fluxus.request)
        or (http and http.request)

    if type(reqFn) ~= "function" then
        return false, 0, { valid = false, reason = "Executor does not support HTTP requests" }
    end

    local ok, response = pcall(function()
        return reqFn({
            Url     = WORKER_URL .. path,
            Method  = "POST",
            Headers = {
                ["Content-Type"] = "application/json",
                ["User-Agent"] = "Roblox/WinInet", -- Aggiunto per evitare blocchi Cloudflare
            },
            Body    = HttpService:JSONEncode(payloadTable),
        })
    end)

    if not ok or not response then
        return false, 0, { valid = false, reason = "Failed to connect to server" }
    end

    local statusCode = tonumber(response.StatusCode or response.status or 0) or 0
    local parsed = {}
    if response.Body and response.Body ~= "" then
        pcall(function()
            parsed = HttpService:JSONDecode(response.Body)
        end)
    end

    return (statusCode >= 200 and statusCode < 300), statusCode, parsed
end

function Net.readSavedKey()
    local saved = ""
    if type(isfile) == "function" and type(readfile) == "function" then
        pcall(function()
            if isfile(KEY_FILE) then
                saved = readfile(KEY_FILE)
            end
        end)
    end
    if saved == "" and type(getgenv) == "function" and type(getgenv().PPBrookhavenKey) == "string" then
        saved = getgenv().PPBrookhavenKey
    end
    return tostring(saved or ""):gsub("%s+", ""):upper()
end

function Net.saveKey(keyStr)
    if type(getgenv) == "function" then
        getgenv().PPBrookhavenKey = keyStr
    end
    if type(writefile) == "function" then
        pcall(function()
            writefile(KEY_FILE, keyStr)
        end)
    end
end

function Net.track(eventName, extraSeconds)
    if not S.keyVerified or S.accessKey == "" then return 200 end
    local _, statusCode = Net.post(TRACK_PATH, {
        userId      = tostring(LP.UserId),
        key         = S.accessKey,
        username    = LP.Name,
        displayName = LP.DisplayName,
        event       = eventName,
        seconds     = extraSeconds or 0,
    })
    return statusCode
end

-- ===================== CLEANUP OLD INSTANCES =====================
pcall(function()
    if gethui then
        local g1 = gethui():FindFirstChild("PPBrookhavenUI")
        if g1 then g1:Destroy() end
    end
end)
do
    local oldGui = CoreGui:FindFirstChild("PPBrookhavenUI") or CoreGui:FindFirstChild("RigControllerUI")
    if oldGui then oldGui:Destroy() end

    local oldBlur = Lighting:FindFirstChild("RigGlassBlur")
    if oldBlur then oldBlur:Destroy() end
end

-- ===================== EXCLUSIVE SINGLE-INPUT LOCK =====================
local function tryLockInput(ownerId, inputObj)
    if S.activeInputLock ~= nil then
        return false
    end
    S.activeInputLock = {
        owner = ownerId,
        input = inputObj,
    }
    return true
end

local function isLockedBy(ownerId, inputObj)
    if not S.activeInputLock then return false end
    if S.activeInputLock.owner ~= ownerId then return false end
    if inputObj and S.activeInputLock.input and S.activeInputLock.input ~= inputObj then
        if not (S.activeInputLock.input.UserInputType == Enum.UserInputType.MouseButton1 and inputObj.UserInputType == Enum.UserInputType.MouseMovement) then
            return false
        end
    end
    return true
end

local function releaseInputLock(ownerId)
    if S.activeInputLock and S.activeInputLock.owner == ownerId then
        S.activeInputLock = nil
    end
end

-- ===================== TRUE LIQUID GLASS + DROPLET ENGINE =====================
local sg = Instance.new("ScreenGui")
sg.Name = "PPBrookhavenUI"
sg.DisplayOrder = 999999
sg.ResetOnSpawn = false

do
    local parentOk = pcall(function()
        sg.Parent = CoreGui
    end)
    if not parentOk then
        pcall(function()
            sg.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")
        end)
    end
end

local C_ACCENT = Color3.fromRGB(0, 122, 255)
local C_GREEN  = Color3.fromRGB(48, 209, 88)
local C_TEXT   = Color3.fromRGB(255, 255, 255)
local C_MUTED  = Color3.fromRGB(205, 215, 232)

local glassPanels   = {}
local edgeGradients = {}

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

-- Reusable Draggable & Tappable Liquid Glass Segmented Control
local function createLiquidSegmented(parent, options, sizeUDim, posUDim, radius, fontSize, onSelect, onContinuousProgress, defaultIdx)
    local count = #options
    local startIdx = math.clamp(defaultIdx or 1, 1, count)
    local track = Instance.new("Frame", parent)
    track.Size = sizeUDim
    track.Position = posUDim
    track.ZIndex = 3
    buildLiquidGlass(track, { radius = radius })

    local droplet = createLiquidDroplet(
        track,
        UDim2.new(1 / count, -4, 1, -4),
        UDim2.new((startIdx - 1) / count, 2, 0, 2),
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
        lbl.TextColor3 = (i == startIdx) and Color3.fromRGB(12, 18, 30) or C_TEXT
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = fontSize
        lbl.ZIndex = 5
        lbl.TextStrokeColor3 = Color3.fromRGB(4, 8, 16)
        lbl.TextStrokeTransparency = (i == startIdx) and 1 or 0.42
        labels[i] = lbl
    end

    local hitArea = Instance.new("TextButton", track)
    hitArea.Size = UDim2.new(1, 0, 1, 0)
    hitArea.BackgroundTransparency = 1
    hitArea.Text = ""
    hitArea.ZIndex = 6

    local lockId = {}
    local currentIdx = startIdx
    local isDraggingSeg = false
    local pressTime = 0
    local startX = 0
    local lastX = 0
    local continuousPos = startIdx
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
    S.glassTintLevel = math.clamp(level, 0, 1)
    for _, item in ipairs(glassPanels) do
        if item.body and item.body.Parent then
            if item.fixedAlpha then
                item.body.BackgroundTransparency = item.fixedAlpha
            else
                local clearA = item.isMain and 0.78 or 0.82
                local tintedA = item.isMain and 0.24 or 0.34
                item.body.BackgroundTransparency = clearA + (tintedA - clearA) * S.glassTintLevel
            end
        end
    end
end

-- Reusable Draggable Liquid Glass Range Slider (with programmatic setPct support)
local function createLiquidSlider(parent, yPos, leftText, rightText, initialPct, onChanged, heightPx)
    local h = heightPx or 25
    local sliderBox = Instance.new("Frame", parent)
    sliderBox.Size = UDim2.new(1, 0, 0, h)
    sliderBox.Position = UDim2.new(0, 0, 0, yPos)
    sliderBox.ZIndex = 3
    buildLiquidGlass(sliderBox, { radius = math.floor(h * 0.5) })

    local leftLbl = Instance.new("TextLabel", sliderBox)
    leftLbl.Size = UDim2.new(0, 46, 1, 0)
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
    rightLbl.Size = UDim2.new(0, 40, 1, 0)
    rightLbl.Position = UDim2.new(1, -48, 0, 0)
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
    trackBar.Size = UDim2.new(1, -104, 0, 14)
    trackBar.Position = UDim2.new(0, 54, 0.5, -7)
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

    local clampedInit = math.clamp(initialPct, 0, 1)
    local fillBar = Instance.new("Frame", visualTrack)
    fillBar.Size = UDim2.new(clampedInit, 0, 1, 0)
    fillBar.BackgroundColor3 = C_ACCENT
    fillBar.BackgroundTransparency = 0.15
    fillBar.BorderSizePixel = 0
    fillBar.ZIndex = 4
    addCorner(fillBar, 4)

    local droplet = createLiquidDroplet(visualTrack, UDim2.new(0, 20, 0, 14), UDim2.new(clampedInit, -10, 0.5, -7), 7)
    droplet.frame.ZIndex = 5

    local lockId = {}
    local sliding = false
    local lastX = 0
    local bouncedEdge = nil

    local function setPct(rel, skipSave)
        rel = math.clamp(rel, 0, 1)
        fillBar.Size = UDim2.new(rel, 0, 1, 0)
        droplet.frame.Position = UDim2.new(rel, -10, 0.5, -7)
        onChanged(rel, rightLbl, skipSave)
    end

    local function updateFromX(xPos)
        local vx = xPos - lastX
        lastX = xPos
        local rel = math.clamp((xPos - visualTrack.AbsolutePosition.X) / math.max(1, visualTrack.AbsoluteSize.X), 0, 1)

        droplet:setLiquidState(true, vx)
        setPct(rel, false)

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

    return {
        frame = sliderBox,
        setPct = setPct,
    }
end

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
    row.Size = UDim2.new(1, 0, 0, 26)
    row.Position = UDim2.new(0, 0, 0, yPos)
    row.ZIndex = 3
    buildLiquidGlass(row, { radius = 13 })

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
    switchTrack.Size = UDim2.new(0, 44, 0, 19)
    switchTrack.Position = UDim2.new(1, -50, 0.5, -9)
    switchTrack.Text = ""
    switchTrack.ZIndex = 4
    local trackBody = buildLiquidGlass(switchTrack, {
        radius = 10,
        tint = initialState and C_GREEN or Color3.fromRGB(28, 34, 46),
        fixedAlpha = initialState and 0.18 or 0.58,
    })

    local droplet = createLiquidDroplet(
        switchTrack,
        UDim2.new(0, 22, 0, 15),
        initialState and UDim2.new(1, -24, 0.5, -7) or UDim2.new(0, 2, 0.5, -7),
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
        droplet.frame.Position = UDim2.new(0, 2 + pct * maxTravel, 0.5, -7)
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
            Position = state and UDim2.new(1, -24, 0.5, -7) or UDim2.new(0, 2, 0.5, -7),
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

-- ===================== MAIN LIQUID GLASS WINDOW (SCOPED UI TABLE) =====================
local EXPANDED_SIZE  = UDim2.new(0, 252, 0, 324)
local COLLAPSED_SIZE = UDim2.new(0, 234, 0, 36)
local UI = {}

do
    local main = Instance.new("Frame", sg)
    main.Name = "LiquidGlassWindow"
    main.Size = COLLAPSED_SIZE
    main.Position = UDim2.new(cfg.winPosX, -126, cfg.winPosY, -162)
    main.Active = true
    main.ClipsDescendants = true
    main.Visible = false
    buildLiquidGlass(main, { isMain = true, radius = 20 })
    UI.main = main

    local winUIScale = Instance.new("UIScale", main)
    winUIScale.Scale = 0.85 + cfg.winScale * 0.35
    UI.winUIScale = winUIScale

    local topBar = Instance.new("Frame", main)
    topBar.Size = UDim2.new(1, 0, 0, 36)
    topBar.BackgroundTransparency = 1
    topBar.ZIndex = 3

    local titleLbl = Instance.new("TextLabel", topBar)
    titleLbl.Size = UDim2.new(0, 90, 1, 0)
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
    creditBadge.Position = UDim2.new(0, 104, 0.5, -8)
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

    -- 4-Page Carousel
    local TOTAL_PAGES = 4
    local pagesViewport = Instance.new("Frame", content)
    pagesViewport.Size = UDim2.new(1, -20, 1, -36)
    pagesViewport.Position = UDim2.new(0, 10, 0, 34)
    pagesViewport.BackgroundTransparency = 1
    pagesViewport.ClipsDescendants = true
    pagesViewport.ZIndex = 3

    local pagesTrack = Instance.new("Frame", pagesViewport)
    pagesTrack.Size = UDim2.new(TOTAL_PAGES, 0, 1, 0)
    pagesTrack.Position = UDim2.new(0, 0, 0, 0)
    pagesTrack.BackgroundTransparency = 1
    pagesTrack.ZIndex = 3

    local pages = {}
    local pageScales = {}
    for idx = 1, TOTAL_PAGES do
        local pg = Instance.new("Frame", pagesTrack)
        pg.Size = UDim2.new(1 / TOTAL_PAGES, -6, 1, 0)
        pg.Position = UDim2.new((idx - 1) / TOTAL_PAGES, 3, 0, 0)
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
            for j = 1, TOTAL_PAGES do
                if pageScaleTweens[j] then pageScaleTweens[j]:Cancel(); pageScaleTweens[j] = nil end
            end

            local velLead = math.clamp((velX or 0) * 0.0018, -0.045, 0.045)
            pagesTrack.Position = UDim2.new(targetXScale - velLead, 0, 0, 0)

            for j = 1, TOTAL_PAGES do
                local closeness = math.clamp(1 - math.abs(posFloat - j), 0, 1)
                pageScales[j].Scale = 0.93 + closeness * 0.07
            end
        else
            if pageCarouselTween then pageCarouselTween:Cancel() end
            for j = 1, TOTAL_PAGES do
                if pageScaleTweens[j] then pageScaleTweens[j]:Cancel() end
            end

            if instant then
                pagesTrack.Position = UDim2.new(targetXScale, 0, 0, 0)
                for j = 1, TOTAL_PAGES do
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

                for j = 1, TOTAL_PAGES do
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
        {"Control", "Physics", "Style", "Setup"},
        UDim2.new(1, -20, 0, 26),
        UDim2.new(0, 10, 0, 4),
        13,
        9,
        nil,
        syncCarouselToTab,
        1
    )

    -- PAGE 1: CONTROL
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
    UI.activeBtn = activeBtn
    UI.activeBody = activeBody

    makeSectionHeader(pages[1], "TARGET & PLAYER CYCLE", 43)

    local modeSeg = createLiquidSegmented(pages[1], {"Self", "Player"}, UDim2.new(0.42, -2, 0, 26), UDim2.new(0, 0, 0, 56), 13, 10, function(idx)
        S.currentMode = (idx == 1) and "self" or "target"
    end)
    UI.modeSeg = modeSeg

    local prevPlayerBtn = Instance.new("TextButton", pages[1])
    prevPlayerBtn.Size = UDim2.new(0, 22, 0, 26)
    prevPlayerBtn.Position = UDim2.new(0.42, 2, 0, 56)
    prevPlayerBtn.Text = "<"
    prevPlayerBtn.TextColor3 = C_TEXT
    prevPlayerBtn.Font = Enum.Font.GothamBold
    prevPlayerBtn.TextSize = 11
    prevPlayerBtn.ZIndex = 3
    registerText(prevPlayerBtn, true)
    local prevPlayerBody = buildLiquidGlass(prevPlayerBtn, { radius = 11, fixedAlpha = 0.66 })

    local nameBoxWrap = Instance.new("Frame", pages[1])
    nameBoxWrap.Size = UDim2.new(0.58, -50, 0, 26)
    nameBoxWrap.Position = UDim2.new(0.42, 26, 0, 56)
    nameBoxWrap.ZIndex = 3
    local nameBoxBody = buildLiquidGlass(nameBoxWrap, { radius = 11, fixedAlpha = 0.68 })

    local nameInput = Instance.new("TextBox", nameBoxWrap)
    nameInput.Size = UDim2.new(1, -10, 1, 0)
    nameInput.Position = UDim2.new(0, 5, 0, 0)
    nameInput.BackgroundTransparency = 1
    nameInput.PlaceholderText = "Name..."
    nameInput.PlaceholderColor3 = C_MUTED
    nameInput.Text = ""
    nameInput.TextColor3 = C_TEXT
    nameInput.Font = Enum.Font.GothamSemibold
    nameInput.TextSize = 9
    nameInput.ClearTextOnFocus = false
    nameInput.TextXAlignment = Enum.TextXAlignment.Left
    nameInput.ZIndex = 4
    registerText(nameInput, true)

    local nextPlayerBtn = Instance.new("TextButton", pages[1])
    nextPlayerBtn.Size = UDim2.new(0, 22, 0, 26)
    nextPlayerBtn.Position = UDim2.new(1, -22, 0, 56)
    nextPlayerBtn.Text = ">"
    nextPlayerBtn.TextColor3 = C_TEXT
    nextPlayerBtn.Font = Enum.Font.GothamBold
    nextPlayerBtn.TextSize = 11
    nextPlayerBtn.ZIndex = 3
    registerText(nextPlayerBtn, true)
    local nextPlayerBody = buildLiquidGlass(nextPlayerBtn, { radius = 11, fixedAlpha = 0.66 })

    local function cycleTargetPlayer(step)
        local candidates = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
                table.insert(candidates, p)
            end
        end
        if #candidates == 0 then return end
        S.targetPlayerIndex = ((S.targetPlayerIndex + step - 1) % #candidates) + 1
        local chosen = candidates[S.targetPlayerIndex]
        nameInput.Text = chosen.Name
        S.targetQuery = chosen.Name
        S.currentMode = "target"
        modeSeg.selectIndex(2, false)
    end

    attachLiquidButtonFX(prevPlayerBtn, prevPlayerBody, 0.66, function()
        cycleTargetPlayer(-1)
    end)

    attachLiquidButtonFX(nextPlayerBtn, nextPlayerBody, 0.66, function()
        cycleTargetPlayer(1)
    end)

    nameInput.Focused:Connect(function()
        if S.activeInputLock ~= nil then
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
        S.targetQuery = nameInput.Text
        if S.targetQuery:gsub("%s+", "") ~= "" then
            S.currentMode = "target"
            modeSeg.selectIndex(2, false)
        end
    end)

    nameInput:GetPropertyChangedSignal("Text"):Connect(function()
        S.targetQuery = nameInput.Text
        if S.targetQuery:gsub("%s+", "") ~= "" and S.currentMode ~= "target" then
            S.currentMode = "target"
            modeSeg.selectIndex(2, false)
        end
    end)

    createLiquidSlider(pages[1], 88, "Thrust", string.format("%.1fx", 0.3 + cfg.thrustPct * 2.3), cfg.thrustPct, function(rel, rightLbl, skipSave)
        S.thrustSpeed = 3.0 + rel * 23.0
        local mult = 0.3 + rel * 2.3
        rightLbl.Text = string.format("%.1fx", mult)
        cfg.thrustPct = rel
        if not skipSave then saveConfig() end
    end)

    local function formatRangeLabel(rel)
        if rel < 0.20 then return "Short"
        elseif rel < 0.50 then return "Med"
        elseif rel < 0.80 then return "Far"
        else return "MAX!" end
    end

    createLiquidSlider(pages[1], 119, "Range", formatRangeLabel(cfg.squirtPower), cfg.squirtPower, function(rel, rightLbl, skipSave)
        S.squirtPower = rel
        rightLbl.Text = formatRangeLabel(rel)
        cfg.squirtPower = rel
        if not skipSave then saveConfig() end
    end)

    makeLiquidToggleRow(pages[1], "Auto Squirt (Stream)", 150, cfg.autoSquirt, function(val)
        S.autoSquirtEnabled = val
        cfg.autoSquirt = val
        saveConfig()
    end)

    local squirtBtn = Instance.new("TextButton", pages[1])
    squirtBtn.Size = UDim2.new(0.56, -2, 0, 26)
    squirtBtn.Position = UDim2.new(0, 0, 0, 183)
    squirtBtn.Text = string.format("Squirt (%d)", getMaxCones())
    squirtBtn.TextColor3 = WHITE_COLOR
    squirtBtn.Font = Enum.Font.GothamBold
    squirtBtn.TextSize = 11
    squirtBtn.ZIndex = 3
    registerText(squirtBtn, true)
    local squirtBody = buildLiquidGlass(squirtBtn, { radius = 13, tint = C_ACCENT, fixedAlpha = 0.25 })
    UI.squirtBtn = squirtBtn
    UI.squirtBody = squirtBody

    local offBtn = Instance.new("TextButton", pages[1])
    offBtn.Size = UDim2.new(0.44, -2, 0, 26)
    offBtn.Position = UDim2.new(0.56, 2, 0, 183)
    offBtn.Text = "Stop"
    offBtn.TextColor3 = Color3.fromRGB(255, 175, 185)
    offBtn.Font = Enum.Font.GothamBold
    offBtn.TextSize = 11
    offBtn.ZIndex = 3
    registerText(offBtn, true)
    local offBody = buildLiquidGlass(offBtn, { radius = 13, tint = Color3.fromRGB(165, 32, 48), fixedAlpha = 0.36 })
    UI.offBtn = offBtn
    UI.offBody = offBody

    -- PAGE 2: PHYSICS
    makeSectionHeader(pages[2], "STIFFNESS (DRAG OR TAP)", 0)

    createLiquidSegmented(pages[2], {"Floppy", "Semi", "Hard"}, UDim2.new(1, 0, 0, 26), UDim2.new(0, 0, 0, 14), 13, 10, function(idx)
        S.activePhysicsMode = (idx == 1 and "floppy") or (idx == 2 and "semi") or "hard"
        S.swayX, S.swayY, S.swayZ = 0, 0, 0
        S.swayVelX, S.swayVelY, S.swayVelZ = 0, 0, 0
        table.clear(S.chainPoints)
        table.clear(S.chainOldPoints)
        cfg.physicsIdx = idx
        saveConfig()
    end, nil, cfg.physicsIdx)

    makeSectionHeader(pages[2], "SOLVER", 48)

    makeLiquidToggleRow(pages[2], "Smooth Collision", 62, cfg.smartCollision, function(val)
        S.smartCollision = val
        cfg.smartCollision = val
        saveConfig()
    end)

    makeLiquidToggleRow(pages[2], "Wide Front Arc", 96, cfg.wideArcEnabled, function(val)
        S.wideArcEnabled = val
        cfg.wideArcEnabled = val
        saveConfig()
    end)

    -- PAGE 3: STYLE
    makeSectionHeader(pages[3], "SIZE & CONE CAPACITY", 0)

    local function getSizeHintText(idx)
        if idx == 1 then return "S: 5 Blocks  |  8 Cones (Prolonged)"
        elseif idx == 2 then return "M: 8 Blocks  |  5 Cones (Balanced)"
        else return "L: 11 Blocks  |  2 Cones (Classic)" end
    end

    local sizeHintLbl = makeSectionHeader(pages[3], getSizeHintText(cfg.sizeIdx), 43)
    sizeHintLbl.TextColor3 = Color3.fromRGB(155, 225, 255)

    createLiquidSegmented(pages[3], {"S (8 Cones)", "M (5 Cones)", "L (2 Cones)"}, UDim2.new(1, 0, 0, 26), UDim2.new(0, 0, 0, 13), 13, 9, function(idx)
        local newSegs = (idx == 1 and 5) or (idx == 2 and 8) or 11
        if newSegs == RIG.NUM_SEGMENTS then return end
        RIG.NUM_SEGMENTS = newSegs
        cfg.sizeIdx = idx
        saveConfig()

        local conesCount = getMaxCones()
        squirtBtn.Text = string.format("Squirt (%d)", conesCount)
        sizeHintLbl.Text = getSizeHintText(idx)
        rebuildSplashPool()
        if UI.onRebuildRig then
            task.spawn(UI.onRebuildRig)
        end
    end, nil, cfg.sizeIdx)

    makeSectionHeader(pages[3], "TONE & DETAILS", 61)

    local toneRow = Instance.new("Frame", pages[3])
    toneRow.Size = UDim2.new(1, 0, 0, 26)
    toneRow.Position = UDim2.new(0, 0, 0, 74)
    toneRow.BackgroundTransparency = 1
    toneRow.ZIndex = 3

    createLiquidSegmented(toneRow, {"Dark", "Light"}, UDim2.new(0.48, -2, 1, 0), UDim2.new(0, 0, 0, 0), 13, 9, function(idx)
        S.isBrownMode = (idx == 1)
        cfg.isBrownMode = S.isBrownMode
        saveConfig()
        if UI.onUpdateColors then UI.onUpdateColors() end
    end, nil, cfg.isBrownMode and 1 or 2)

    local pinkBtn = Instance.new("TextButton", toneRow)
    pinkBtn.Size = UDim2.new(0.52, -2, 1, 0)
    pinkBtn.Position = UDim2.new(0.48, 2, 0, 0)
    pinkBtn.Text = S.pinkTipEnabled and "Pink Tip: ON" or "Pink Tip: OFF"
    pinkBtn.TextColor3 = WHITE_COLOR
    pinkBtn.Font = Enum.Font.GothamBold
    pinkBtn.TextSize = 9
    pinkBtn.ZIndex = 3
    registerText(pinkBtn, true)
    local pinkBody = buildLiquidGlass(pinkBtn, {
        radius = 13,
        tint = S.pinkTipEnabled and PINK_COLOR or Color3.fromRGB(14, 18, 28),
        fixedAlpha = S.pinkTipEnabled and 0.35 or 0.72,
    })

    attachLiquidButtonFX(pinkBtn, pinkBody, S.pinkTipEnabled and 0.35 or 0.72, function()
        S.pinkTipEnabled = not S.pinkTipEnabled
        cfg.pinkTipEnabled = S.pinkTipEnabled
        saveConfig()
        pinkBtn.Text = S.pinkTipEnabled and "Pink Tip: ON" or "Pink Tip: OFF"
        TweenService:Create(pinkBody, TweenInfo.new(0.22), {
            BackgroundColor3 = S.pinkTipEnabled and PINK_COLOR or Color3.fromRGB(14, 18, 28),
            BackgroundTransparency = S.pinkTipEnabled and 0.35 or 0.72,
        }):Play()
        if UI.onUpdateColors then UI.onUpdateColors() end
    end)

    makeSectionHeader(pages[3], "LIQUID GLASS OPACITY & UI SCALE", 105)

    createLiquidSlider(pages[3], 118, "Glass", string.format("%d%%", math.floor(S.glassTintLevel * 100)), S.glassTintLevel, function(rel, rightLbl, skipSave)
        updateGlassOpacity(rel)
        rightLbl.Text = string.format("%d%%", math.floor(rel * 100))
        cfg.glassTintLevel = rel
        if not skipSave then saveConfig() end
    end)

    createLiquidSlider(pages[3], 147, "UI Size", string.format("%d%%", math.floor((0.85 + cfg.winScale * 0.35) * 100)), cfg.winScale, function(rel, rightLbl, skipSave)
        local sc = 0.85 + rel * 0.35
        winUIScale.Scale = sc
        rightLbl.Text = string.format("%d%%", math.floor(sc * 100))
        cfg.winScale = rel
        if not skipSave then saveConfig() end
    end)

    local clearDropsBtn = Instance.new("TextButton", pages[3])
    clearDropsBtn.Size = UDim2.new(1, 0, 0, 25)
    clearDropsBtn.Position = UDim2.new(0, 0, 0, 177)
    clearDropsBtn.Text = "Clear Drops"
    clearDropsBtn.TextColor3 = C_TEXT
    clearDropsBtn.Font = Enum.Font.GothamBold
    clearDropsBtn.TextSize = 10
    clearDropsBtn.ZIndex = 3
    registerText(clearDropsBtn, true)
    local clearDropsBody = buildLiquidGlass(clearDropsBtn, { radius = 12, fixedAlpha = 0.66 })
    UI.clearDropsBtn = clearDropsBtn
    UI.clearDropsBody = clearDropsBody

    -- PAGE 4: SETUP
    local setupScroll = Instance.new("ScrollingFrame", pages[4])
    setupScroll.Size = UDim2.new(1, 0, 1, 0)
    setupScroll.Position = UDim2.new(0, 0, 0, 0)
    setupScroll.BackgroundTransparency = 1
    setupScroll.BorderSizePixel = 0
    setupScroll.ScrollBarThickness = 2
    setupScroll.ScrollBarImageColor3 = WHITE_COLOR
    setupScroll.ScrollBarImageTransparency = 0.45
    setupScroll.CanvasSize = UDim2.new(0, 0, 0, 246)
    setupScroll.ZIndex = 3

    makeSectionHeader(setupScroll, "SHAFT POSITION & DENSITY", 0)

    local function valToPct(val, minV, maxV)
        return math.clamp((val - minV) / (maxV - minV), 0, 1)
    end

    local function pctToVal(pct, minV, maxV)
        return minV + pct * (maxV - minV)
    end

    local shaftYSlider = createLiquidSlider(
        setupScroll, 13, "Shaft Y", string.format("%.2f", RIG.SHAFT_ANCHOR_Y),
        valToPct(RIG.SHAFT_ANCHOR_Y, -3.5, -0.4),
        function(rel, rightLbl, skipSave)
            local v = pctToVal(rel, -3.5, -0.4)
            RIG.SHAFT_ANCHOR_Y = v
            cfg.shaftY = v
            rightLbl.Text = string.format("%.2f", v)
            if not skipSave then saveConfig() end
        end, 23
    )

    local shaftZSlider = createLiquidSlider(
        setupScroll, 39, "Shaft Z", string.format("%.2f", RIG.SHAFT_ANCHOR_Z),
        valToPct(RIG.SHAFT_ANCHOR_Z, -3.0, -0.3),
        function(rel, rightLbl, skipSave)
            local v = pctToVal(rel, -3.0, -0.3)
            RIG.SHAFT_ANCHOR_Z = v
            cfg.shaftZ = v
            rightLbl.Text = string.format("%.2f", v)
            if not skipSave then saveConfig() end
        end, 23
    )

    local segLenSlider = createLiquidSlider(
        setupScroll, 65, "Gap/Len", string.format("%.2f", RIG.SEGMENT_LEN),
        valToPct(RIG.SEGMENT_LEN, 1.50, 2.40),
        function(rel, rightLbl, skipSave)
            local v = pctToVal(rel, 1.50, 2.40)
            RIG.SEGMENT_LEN = v
            cfg.segLen = v
            rightLbl.Text = string.format("%.2f", v)
            if not skipSave then saveConfig() end
        end, 23
    )

    makeSectionHeader(setupScroll, "BALLS POSITION (X / Y / Z)", 93)

    local ballsYSlider = createLiquidSlider(
        setupScroll, 106, "Balls Y", string.format("%.2f", RIG.BALLS_OFFSET_Y),
        valToPct(RIG.BALLS_OFFSET_Y, -4.2, -1.2),
        function(rel, rightLbl, skipSave)
            local v = pctToVal(rel, -4.2, -1.2)
            RIG.BALLS_OFFSET_Y = v
            cfg.ballsY = v
            rightLbl.Text = string.format("%.2f", v)
            if not skipSave then saveConfig() end
        end, 23
    )

    local ballsXSlider = createLiquidSlider(
        setupScroll, 132, "Balls X", string.format("%.2f", RIG.BALLS_OFFSET_X),
        valToPct(RIG.BALLS_OFFSET_X, 0.55, 2.20),
        function(rel, rightLbl, skipSave)
            local v = pctToVal(rel, 0.55, 2.20)
            RIG.BALLS_OFFSET_X = v
            cfg.ballsX = v
            rightLbl.Text = string.format("%.2f", v)
            if not skipSave then saveConfig() end
        end, 23
    )

    local ballsZSlider = createLiquidSlider(
        setupScroll, 158, "Balls Z", string.format("%.2f", RIG.BALLS_OFFSET_Z),
        valToPct(RIG.BALLS_OFFSET_Z, -3.0, -0.3),
        function(rel, rightLbl, skipSave)
            local v = pctToVal(rel, -3.0, -0.3)
            RIG.BALLS_OFFSET_Z = v
            cfg.ballsZ = v
            rightLbl.Text = string.format("%.2f", v)
            if not skipSave then saveConfig() end
        end, 23
    )

    local savedStatusLbl = makeSectionHeader(setupScroll, "Auto-Saved for next join", 185)
    savedStatusLbl.TextColor3 = Color3.fromRGB(130, 235, 175)

    local resetSetupBtn = Instance.new("TextButton", setupScroll)
    resetSetupBtn.Size = UDim2.new(1, 0, 0, 24)
    resetSetupBtn.Position = UDim2.new(0, 0, 0, 200)
    resetSetupBtn.Text = "Reset Positions"
    resetSetupBtn.TextColor3 = WHITE_COLOR
    resetSetupBtn.Font = Enum.Font.GothamBold
    resetSetupBtn.TextSize = 10
    resetSetupBtn.ZIndex = 3
    registerText(resetSetupBtn, true)
    local resetSetupBody = buildLiquidGlass(resetSetupBtn, { radius = 12, tint = C_ACCENT, fixedAlpha = 0.30 })

    attachLiquidButtonFX(resetSetupBtn, resetSetupBody, 0.30, function()
        shaftYSlider.setPct(valToPct(DEFAULT_CFG.shaftY, -3.5, -0.4), true)
        shaftZSlider.setPct(valToPct(DEFAULT_CFG.shaftZ, -3.0, -0.3), true)
        segLenSlider.setPct(valToPct(DEFAULT_CFG.segLen, 1.50, 2.40), true)
        ballsYSlider.setPct(valToPct(DEFAULT_CFG.ballsY, -4.2, -1.2), true)
        ballsXSlider.setPct(valToPct(DEFAULT_CFG.ballsX, 0.55, 2.20), true)
        ballsZSlider.setPct(valToPct(DEFAULT_CFG.ballsZ, -3.0, -0.3), true)
        saveConfig()
        savedStatusLbl.Text = "Reset & Saved!"
        task.delay(1.5, function()
            if savedStatusLbl then
                savedStatusLbl.Text = "Auto-Saved for next join"
            end
        end)
    end)

    -- Window Drag, Collapse & Optics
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
                local tw = TweenService:Create(main, TweenInfo.new(0.55, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), {
                    Position = UDim2.new(curPos.X.Scale, curPos.X.Offset + throwX, curPos.Y.Scale, curPos.Y.Offset + throwY),
                })
                tw:Play()
            end
            task.delay(0.6, function()
                if main and main.Parent and sg.AbsoluteSize.X > 0 and sg.AbsoluteSize.Y > 0 then
                    cfg.winPosX = math.clamp((main.AbsolutePosition.X + main.AbsoluteSize.X * 0.5) / sg.AbsoluteSize.X, 0.08, 0.92)
                    cfg.winPosY = math.clamp((main.AbsolutePosition.Y + main.AbsoluteSize.Y * 0.5) / sg.AbsoluteSize.Y, 0.08, 0.92)
                    saveConfig()
                end
            end)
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
        S.alive = false
        S.activeInputLock = nil
        if S.updateConn then S.updateConn:Disconnect(); S.updateConn = nil end
        if S.uiAnimConn then S.uiAnimConn:Disconnect(); S.uiAnimConn = nil end
        sg:Destroy()
    end)
end

updateGlassOpacity(S.glassTintLevel)

S.uiAnimConn = RunService.RenderStepped:Connect(function()
    if not sg or not sg.Parent or not UI.main then return end
    local cam = workspace.CurrentCamera
    local camShift = 0
    if cam then
        local _, yaw, pitch = cam.CFrame:ToOrientation()
        camShift = math.deg(yaw + pitch) * 0.5
    end
    local dragShift = (UI.main.AbsolutePosition.X + UI.main.AbsolutePosition.Y) * 0.16
    local edgeAngle = (45 + camShift + dragShift) % 360

    for _, g in ipairs(edgeGradients) do
        if g.rimGrad and g.rimGrad.Parent then
            g.rimGrad.Rotation = edgeAngle
        end
    end
end)

-- ===================== CORE HELPERS =====================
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

local function updateColors()
    local totalBlocks = 2 + RIG.NUM_SEGMENTS
    local totalProps = totalBlocks + getMaxCones()
    if not S.isTrolling or #S.myProps < totalProps then return end

    local skinCol = S.isBrownMode and BROWN_COLOR or LIGHT_COLOR
    for i = 1, totalProps do
        local targetCol
        if i == totalBlocks then
            targetCol = S.pinkTipEnabled and PINK_COLOR or skinCol
        elseif i > totalBlocks then
            targetCol = WHITE_COLOR
        else
            targetCol = skinCol
        end
        setPropColor(S.myProps[i], targetCol)
    end
end
UI.onUpdateColors = updateColors

local function hideAllConesNow()
    local firstConeIdx = 2 + RIG.NUM_SEGMENTS
    for idx = 1, #splashDrops do
        local prop = S.myProps[firstConeIdx + idx]
        if prop then
            sendCFrame(prop, RIG.HIDDEN_CF)
        end
    end
end

local function resetSplashDrops()
    for idx = 1, #splashDrops do
        local d = splashDrops[idx]
        d.active = false
        d.spawnAt = 0
        d.pos = Vector3.zero
        d.vel = Vector3.zero
        d.grounded = false
        d.landTime = 0
        d.cf = RIG.HIDDEN_CF
        d.forceHide = true
    end
end

local function triggerSquirtBurst()
    local totalBlocks = 2 + RIG.NUM_SEGMENTS
    if not S.isTrolling or #S.myProps < (totalBlocks + getMaxCones()) then return end

    task.spawn(function()
        Net.track("activate", 0)
    end)

    local now = tick()
    local stagger = 0.25 - S.squirtPower * 0.20
    for idx = 1, #splashDrops do
        local d = splashDrops[idx]
        d.active = true
        d.spawnAt = now + (idx - 1) * stagger
        d.grounded = false
        d.landTime = 0
        d.pos = Vector3.zero
        d.vel = Vector3.zero
        d.cf = RIG.HIDDEN_CF
        d.forceHide = false
        if S.myProps[totalBlocks + idx] then
            setPropColor(S.myProps[totalBlocks + idx], WHITE_COLOR)
        end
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

local function clearMyExistingProps(cones)
    local existing = collectMyProps(cones)
    if #existing == 0 then return end
    for _, prop in ipairs(existing) do
        local delRem = prop:FindFirstChild("DeleteProp") or prop:FindFirstChild("RemoveProp")
        if delRem and delRem:IsA("RemoteFunction") then
            pcall(function() delRem:InvokeServer() end)
        elseif delRem and delRem:IsA("RemoteEvent") then
            pcall(function() delRem:FireServer() end)
        end
    end
    local reFolder = ReplicatedStorage:FindFirstChild("RE")
    local clearRem = reFolder and reFolder:FindFirstChild("1Clea1rTool1s")
    if clearRem and #collectMyProps(cones) > 0 then
        pcall(function() clearRem:FireServer("ClearAllProps") end)
    end
    task.wait(0.25)
end

local function autoSetupProps(forceRebuild)
    if S.isSpawning then return false end
    local cones = getConesFolder()
    if not cones then
        UI.activeBtn.Text = "Folder Missing"
        return false
    end

    local targetBlocks = 2 + RIG.NUM_SEGMENTS
    local targetTotal  = targetBlocks + getMaxCones()

    local current = collectMyProps(cones)
    if not forceRebuild and #current >= targetTotal then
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
        UI.activeBtn.Text = "Remotes Missing"
        return false
    end

    S.isSpawning = true
    if forceRebuild and #current > 0 then
        UI.activeBtn.Text = "Resizing..."
        clearMyExistingProps(cones)
        current = collectMyProps(cones)
    end

    UI.activeBtn.Text = "Equipping..."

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
        UI.activeBtn.Text = "Tool Failed"
        S.isSpawning = false
        return false
    end

    if tool.Parent ~= char then
        hum:EquipTool(tool)
        task.wait(0.15)
    end

    local placeRemote = tool:FindFirstChild("Tool_PropMake")
    if not placeRemote then
        UI.activeBtn.Text = "No Place Remote"
        S.isSpawning = false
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
        UI.activeBtn.Text = "Spawning Block..."
        pcall(function() propMenuRem:FireServer("RequestingPropName", "Block1", "Building") end)
        task.wait(0.12)
        pcall(function() placeRemote:FireServer(hitPart, hitPos) end)
        for _ = 1, 25 do
            current = collectMyProps(cones)
            if #current >= 1 then break end
            task.wait(0.06)
        end
    end

    if #current >= 1 and #current < targetBlocks then
        local baseBlock = current[1]
        local dupeRem = baseBlock:FindFirstChild("DuplicateProp")
        if dupeRem then
            while #current < targetBlocks do
                UI.activeBtn.Text = string.format("Blocks %d/%d...", #current + 1, targetBlocks)
                pcall(function() dupeRem:InvokeServer() end)
                task.wait(0.18)
                current = collectMyProps(cones)
            end
        end
    end

    current = collectMyProps(cones)
    if #current == targetBlocks then
        UI.activeBtn.Text = "Spawning Cone..."
        pcall(function() propMenuRem:FireServer("RequestingPropName", "Cone", "Building") end)
        task.wait(0.12)
        pcall(function() placeRemote:FireServer(hitPart, hitPos + Vector3.new(2.5, 0, 0)) end)
        for _ = 1, 25 do
            current = collectMyProps(cones)
            if #current >= (targetBlocks + 1) then break end
            task.wait(0.06)
        end
    end

    current = collectMyProps(cones)
    if #current >= (targetBlocks + 1) and #current < targetTotal then
        local baseCone = current[targetBlocks + 1]
        local coneDupe = baseCone:FindFirstChild("DuplicateProp")
        if coneDupe then
            while #current < targetTotal do
                local coneNum = (#current - targetBlocks) + 1
                UI.activeBtn.Text = string.format("Cones %d/%d...", coneNum, getMaxCones())
                pcall(function() coneDupe:InvokeServer() end)
                task.wait(0.18)
                current = collectMyProps(cones)
            end
        end
    end

    pcall(function() propMenuRem:FireServer("ClosePropMenu") end)
    pcall(function() hum:UnequipTools() end)

    current = collectMyProps(cones)
    S.isSpawning = false
    if #current >= targetTotal then
        return true
    else
        UI.activeBtn.Text = string.format("Got %d/%d", #current, targetTotal)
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
    if S.wideArcEnabled then
        if index <= 6 then
            return math.rad(10 + (index - 2) * 2.2)
        else
            return math.rad(22)
        end
    else
        return math.rad(28)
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
        local floorY = floorRay.Position.Y + RIG.CUBE_RADIUS
        if point.Y < floorY then
            push = push + Vector3.new(0, floorY - point.Y, 0)
        end
    end

    if checkBodies then
        local probe = point + push
        push = push + pushOutOfPartsFast(probe, cachedMyParts, RIG.CUBE_RADIUS)
        push = push + pushOutOfPartsFast(point + push, cachedOtherParts, RIG.CUBE_RADIUS)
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
    local powerCurve     = S.squirtPower ^ 1.35
    local launchSpeed    = 20.0 + powerCurve * 195.0
    local upwardBoost    = 9.0 + powerCurve * 46.0
    local airGravityMult = 1.0 - S.squirtPower * 0.48
    local groundStayTime = 4.8 - S.squirtPower * 1.2
    local maxAirTime     = 5.0 + S.squirtPower * 5.0

    for idx = 1, #splashDrops do
        local d = splashDrops[idx]
        if d.active then
            if now < d.spawnAt then
                d.cf = RIG.HIDDEN_CF
            elseif d.pos == Vector3.zero then
                local dir = (S.lastTipDir.Magnitude > 0.001) and S.lastTipDir.Unit or Vector3.new(0, 0, -1)
                local flatForward = Vector3.new(dir.X, math.max(dir.Y, -0.15 + S.squirtPower * 0.25), dir.Z)
                if flatForward.Magnitude > 0.001 then
                    dir = flatForward.Unit
                end

                local right = dir:Cross(Vector3.yAxis)
                if right.Magnitude < 0.001 then right = Vector3.xAxis end
                right = right.Unit

                d.pos = S.lastTipPos + dir * 0.5
                local flatCharVel = Vector3.new(charVel.X, 0, charVel.Z) * 0.45
                local spreadScale = 4.5 + S.squirtPower * 6.5
                d.vel = dir * launchSpeed + Vector3.new(0, upwardBoost, 0) + right * (d.spread * spreadScale) + flatCharVel
                d.dir = d.vel.Unit
                d.cf = orientPyramidSplash(d.pos, d.dir, nil)
            elseif not d.grounded then
                d.vel = d.vel + Vector3.new(0, -(grav * airGravityMult) * frameDt, 0)
                if d.vel.Magnitude > 0.01 then
                    d.dir = d.vel.Unit
                end
                local moveStep = d.vel * frameDt
                local nextPos = d.pos + moveStep

                local rayDir = moveStep + (moveStep.Magnitude > 0.0001 and moveStep.Unit * RIG.DROP_RADIUS or Vector3.new(0, -RIG.DROP_RADIUS, 0))
                local hit = workspace:Raycast(d.pos, rayDir, worldRayParams)

                if hit then
                    d.pos = hit.Position + hit.Normal * (RIG.DROP_RADIUS * 0.75)
                    d.vel = Vector3.zero
                    d.grounded = true
                    d.landTime = now
                    d.cf = orientPyramidSplash(d.pos, d.dir, hit.Normal)
                else
                    d.pos = nextPos
                    d.cf = orientPyramidSplash(d.pos, d.dir, nil)
                    if (now - d.spawnAt) > maxAirTime then
                        d.active = false
                        d.pos = Vector3.zero
                        d.cf = RIG.HIDDEN_CF
                        d.forceHide = true
                    end
                end
            else
                if (now - d.landTime) >= groundStayTime then
                    d.active = false
                    d.grounded = false
                    d.pos = Vector3.zero
                    d.cf = RIG.HIDDEN_CF
                    d.forceHide = true
                end
            end
        end
    end
end

local function hasAnyActiveDrop()
    for idx = 1, #splashDrops do
        if splashDrops[idx].active then
            return true
        end
    end
    return false
end

local function activateRig(mode, forceRebuild)
    if not S.keyVerified or S.isSpawning then return end
    local char = LP.Character
    if not char or not char:FindFirstChild("HumanoidRootPart") then return end

    local cones = getConesFolder()
    if not cones then return end

    local targetTotal = 2 + RIG.NUM_SEGMENTS + getMaxCones()
    S.myProps = collectMyProps(cones)
    if forceRebuild or #S.myProps < targetTotal then
        local ok = autoSetupProps(forceRebuild)
        if not ok then return end
        S.myProps = collectMyProps(cones)
        if #S.myProps < targetTotal then return end
    end

    if mode then
        S.currentMode = mode
        UI.modeSeg.selectIndex((S.currentMode == "self") and 1 or 2, false)
    end

    if S.isTrolling and S.updateConn and not forceRebuild then
        return
    end

    task.spawn(function()
        Net.track("activate", 0)
    end)

    S.isTrolling = true
    TweenService:Create(UI.activeBody, TweenInfo.new(0.25), {
        BackgroundColor3 = C_GREEN,
        BackgroundTransparency = 0.22,
    }):Play()
    UI.activeBtn.Text = "Active (ON)"
    lastCacheTime = 0
    lastAnchorPos = nil

    table.clear(S.chainPoints)
    table.clear(S.chainOldPoints)
    S.swayX, S.swayY, S.swayZ = 0, 0, 0
    S.swayVelX, S.swayVelY, S.swayVelZ = 0, 0, 0
    resetSplashDrops()

    updateColors()
    hideAllConesNow()

    if S.updateConn then S.updateConn:Disconnect() end
    local lastNet = tick()
    local lastHiddenSync = tick()
    local lastAutoSquirt = 0
    local thrustPhase = 0

    S.updateConn = RunService.RenderStepped:Connect(function(rawDt)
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

        thrustPhase = thrustPhase + dt * S.thrustSpeed
        local targetCFrame = getSyncedRootCFrame(currentHrp, charVel)
        local localVel = currentHrp.CFrame:VectorToObjectSpace(charVel)
        local totalBlocks = 2 + RIG.NUM_SEGMENTS
        local shaftLength = RIG.NUM_SEGMENTS * RIG.SEGMENT_LEN

        if S.currentMode == "target" then
            local targetPlayer = findPlayerByPrefix(S.targetQuery)
            if targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChild("HumanoidRootPart") then
                local targetHrp = targetPlayer.Character.HumanoidRootPart
                local tVel = targetHrp.AssemblyLinearVelocity
                local thrust = math.sin(thrustPhase) * 1.65
                local distBehind = (shaftLength + 3.2) + thrust

                local predictedTargetPos = targetHrp.Position + tVel * 0.045
                local targetPos = predictedTargetPos - (targetHrp.CFrame.LookVector * distBehind)
                local basePos = Vector3.new(targetPos.X, predictedTargetPos.Y, targetPos.Z)
                local aimPos = Vector3.new(predictedTargetPos.X, predictedTargetPos.Y, predictedTargetPos.Z)
                targetCFrame = CFrame.lookAt(basePos, aimPos)
                localVel = targetHrp.CFrame:VectorToObjectSpace(tVel)
            end
        end

        -- Auto-Squirt Stream trigger
        if S.autoSquirtEnabled and not hasAnyActiveDrop() and (now - lastAutoSquirt) > 0.35 then
            if S.currentMode == "self" or math.sin(thrustPhase) > 0.85 then
                lastAutoSquirt = now
                triggerSquirtBurst()
            end
        end

        -- Custom position for both spheres from Setup tab
        sendCFrame(S.myProps[1], targetCFrame * CFrame.new(-RIG.BALLS_OFFSET_X, RIG.BALLS_OFFSET_Y, RIG.BALLS_OFFSET_Z))
        sendCFrame(S.myProps[2], targetCFrame * CFrame.new(RIG.BALLS_OFFSET_X, RIG.BALLS_OFFSET_Y, RIG.BALLS_OFFSET_Z))

        if S.activePhysicsMode == "floppy" then
            local totalPoints = RIG.NUM_SEGMENTS + 1
            local baseAnchorCF = targetCFrame * CFrame.new(0, RIG.SHAFT_ANCHOR_Y, RIG.SHAFT_ANCHOR_Z)
            local anchorPos = baseAnchorCF.Position
            local forwardDir = targetCFrame.LookVector
            local rootOutDir = (forwardDir * 0.94 + Vector3.new(0, -0.34, 0)).Unit

            if S.smartCollision then
                refreshCollisionCache(now, anchorPos, cones)
            else
                worldRayParams.FilterDescendantsInstances = {LP.Character, workspace.CurrentCamera, cones}
            end

            if #S.chainPoints < totalPoints then
                table.clear(S.chainPoints)
                table.clear(S.chainOldPoints)
                for i = 1, totalPoints do
                    local p = (baseAnchorCF * CFrame.new(0, 0, -(i - 1) * RIG.SEGMENT_LEN)).Position
                    table.insert(S.chainPoints, p)
                    table.insert(S.chainOldPoints, p)
                end
                lastAnchorPos = anchorPos
            end

            local anchorDelta = lastAnchorPos and (anchorPos - lastAnchorPos) or Vector3.zero
            lastAnchorPos = anchorPos
            local carryFactor = 0.78

            S.chainPoints[1] = anchorPos
            S.chainOldPoints[1] = anchorPos

            for i = 2, totalPoints do
                local nodeCarry = math.clamp(1.0 - (i - 2) * 0.03, 0.65, 1.0) * carryFactor
                S.chainPoints[i] = S.chainPoints[i] + anchorDelta * nodeCarry
                S.chainOldPoints[i] = S.chainOldPoints[i] + anchorDelta * nodeCarry

                local vel = S.chainPoints[i] - S.chainOldPoints[i]
                if vel.Magnitude > 1.35 then
                    vel = vel.Unit * 1.35
                end
                S.chainOldPoints[i] = S.chainPoints[i]
                S.chainPoints[i] = S.chainPoints[i] + vel * 0.76 + Vector3.new(0, -0.22, 0)
            end

            for i = 3, totalPoints do
                local midPos = (S.chainPoints[i - 1] + S.chainPoints[i]) * 0.5
                local push = computeCollisionPush(midPos, S.smartCollision)
                applySmoothPush(S.chainPoints, i, push, totalPoints)
            end

            for _ = 1, 7 do
                S.chainPoints[1] = anchorPos

                local targetFirstNode = S.chainPoints[1] + rootOutDir * RIG.SEGMENT_LEN
                S.chainPoints[2] = S.chainPoints[2]:Lerp(targetFirstNode, S.wideArcEnabled and 0.82 or 0.40)
                local d1 = S.chainPoints[2] - S.chainPoints[1]
                if d1.Magnitude > 0.0001 then
                    S.chainPoints[2] = S.chainPoints[1] + d1.Unit * RIG.SEGMENT_LEN
                end

                if S.smartCollision and totalPoints >= 4 then
                    for i = 3, totalPoints - 1 do
                        local neighborMid = (S.chainPoints[i - 1] + S.chainPoints[i + 1]) * 0.5
                        S.chainPoints[i] = S.chainPoints[i]:Lerp(neighborMid, 0.24)
                    end
                end

                for i = 2, totalPoints do
                    local delta = S.chainPoints[i] - S.chainPoints[i - 1]
                    local dist = delta.Magnitude
                    if dist > 0.0001 then
                        local dir = delta.Unit
                        if S.smartCollision and i >= 3 then
                            local prevDelta = S.chainPoints[i - 1] - S.chainPoints[i - 2]
                            if prevDelta.Magnitude > 0.0001 then
                                dir = clampBendAngle(prevDelta.Unit, dir, getMaxBendAngle(i))
                            end
                        end
                        S.chainPoints[i] = S.chainPoints[i - 1] + dir * RIG.SEGMENT_LEN
                    end
                end

                if S.smartCollision and totalPoints >= 6 then
                    for i = 3, totalPoints - 3 do
                        for j = i + 3, totalPoints do
                            local delta = S.chainPoints[j] - S.chainPoints[i]
                            local dist = delta.Magnitude
                            if dist < 2.15 then
                                local push = (dist > 0.0001 and delta.Unit or Vector3.yAxis) * ((2.15 - dist) * 0.35)
                                applySmoothPush(S.chainPoints, j, push, totalPoints)
                            end
                        end
                    end
                end
            end

            for i = 3, totalPoints do
                local push = computeCollisionPush(S.chainPoints[i], S.smartCollision)
                applySmoothPush(S.chainPoints, i, push, totalPoints)
            end
            for i = 2, totalPoints do
                local delta = S.chainPoints[i] - S.chainPoints[i - 1]
                if delta.Magnitude > 0.0001 then
                    S.chainPoints[i] = S.chainPoints[i - 1] + delta.Unit * RIG.SEGMENT_LEN
                end
            end

            local prevDir = baseAnchorCF.LookVector
            local prevUp = baseAnchorCF.UpVector

            for seg = 1, RIG.NUM_SEGMENTS do
                local pStart = S.chainPoints[seg]
                local pEnd = S.chainPoints[seg + 1]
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
                    blockCF = baseAnchorCF * CFrame.new(0, 0, -(seg - 0.5) * RIG.SEGMENT_LEN)
                end

                sendCFrame(S.myProps[seg + 2], blockCF)
            end

            S.lastTipPos = S.chainPoints[totalPoints]
            local tipVec = S.chainPoints[totalPoints] - S.chainPoints[totalPoints - 1]
            S.lastTipDir = (tipVec.Magnitude > 0.001) and tipVec.Unit or forwardDir
        elseif S.activePhysicsMode == "semi" then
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
            S.swayVelX = S.swayVelX + ((targetSwayX - S.swayX) * stiffness - S.swayVelX * damping) * dt
            S.swayVelY = S.swayVelY + ((targetSwayY - S.swayY) * stiffness - S.swayVelY * damping) * dt
            S.swayVelZ = S.swayVelZ + ((targetSwayZ - S.swayZ) * stiffness - S.swayVelZ * damping) * dt

            S.swayX = S.swayX + S.swayVelX * dt
            S.swayY = S.swayY + S.swayVelY * dt
            S.swayZ = S.swayZ + S.swayVelZ * dt

            local currentCF = targetCFrame * CFrame.new(0, RIG.SHAFT_ANCHOR_Y, RIG.SHAFT_ANCHOR_Z)
            local baseTilt = math.rad(-14)

            for i = 3, totalBlocks do
                local segIndex = i - 2
                local t = segIndex / RIG.NUM_SEGMENTS
                local flexWeight = (0.45 + t * 1.15) / RIG.NUM_SEGMENTS
                local waveLag = math.sin(now * 11 - segIndex * 0.45) * 0.032 * moveFactor

                local blockCF = currentCF * CFrame.new(0, 0, -RIG.SEGMENT_LEN * 0.5)
                sendCFrame(S.myProps[i], blockCF)

                currentCF = currentCF
                    * CFrame.new(0, 0, -RIG.SEGMENT_LEN)
                    * CFrame.Angles(
                        (baseTilt / RIG.NUM_SEGMENTS) + S.swayX * flexWeight + waveLag,
                        S.swayY * flexWeight,
                        S.swayZ * flexWeight
                    )
            end

            S.lastTipPos = currentCF.Position
            S.lastTipDir = currentCF.LookVector
        else
            worldRayParams.FilterDescendantsInstances = {LP.Character, workspace.CurrentCamera, cones}

            local currentCF = targetCFrame * CFrame.new(0, RIG.SHAFT_ANCHOR_Y, RIG.SHAFT_ANCHOR_Z)
            local stepBaseTilt = math.rad(5) / RIG.NUM_SEGMENTS

            for i = 3, totalBlocks do
                local blockCF = currentCF * CFrame.new(0, 0, -RIG.SEGMENT_LEN * 0.5)
                sendCFrame(S.myProps[i], blockCF)
                currentCF = currentCF * CFrame.new(0, 0, -RIG.SEGMENT_LEN) * CFrame.Angles(stepBaseTilt, 0, 0)
            end

            S.lastTipPos = currentCF.Position
            S.lastTipDir = currentCF.LookVector
        end

        local periodicHide = (now - lastHiddenSync) >= 0.5
        if periodicHide then lastHiddenSync = now end

        for idx = 1, #splashDrops do
            local d = splashDrops[idx]
            local prop = S.myProps[totalBlocks + idx]
            if prop then
                if d.active then
                    sendCFrame(prop, d.cf)
                elseif d.forceHide or periodicHide then
                    d.forceHide = false
                    sendCFrame(prop, RIG.HIDDEN_CF)
                end
            end
        end
    end)
end

UI.onRebuildRig = function()
    if not S.isTrolling or S.isSpawning then return end
    activateRig(nil, true)
end

attachLiquidButtonFX(UI.clearDropsBtn, UI.clearDropsBody, 0.66, function()
    resetSplashDrops()
    hideAllConesNow()
end)

attachLiquidButtonFX(UI.squirtBtn, UI.squirtBody, 0.25, function()
    triggerSquirtBurst()
end)

attachLiquidButtonFX(UI.activeBtn, UI.activeBody, 0.66, function()
    task.spawn(activateRig, "self", false)
end)

attachLiquidButtonFX(UI.offBtn, UI.offBody, 0.36, function()
    S.isTrolling = false
    UI.activeBtn.Text = "Active"
    TweenService:Create(UI.activeBody, TweenInfo.new(0.25), {
        BackgroundColor3 = Color3.fromRGB(10, 14, 24),
        BackgroundTransparency = 0.66,
    }):Play()
    lastAnchorPos = nil
    resetSplashDrops()
    hideAllConesNow()
    if S.updateConn then S.updateConn:Disconnect(); S.updateConn = nil end
    table.clear(S.myProps)
    table.clear(S.chainPoints)
    table.clear(S.chainOldPoints)
end)

-- ===================== LIQUID GLASS ACCESS KEY GATE =====================
do
    local KEY_EXPANDED_SIZE = UDim2.new(0, 260, 0, 184)

    local keyWin = Instance.new("Frame", sg)
    keyWin.Name = "LiquidGlassKeyWindow"
    keyWin.Size = UDim2.new(0, 220, 0, 36)
    keyWin.Position = UDim2.new(0.5, -130, 0.5, -92)
    keyWin.Active = true
    keyWin.ClipsDescendants = true
    keyWin.ZIndex = 10
    buildLiquidGlass(keyWin, { isMain = true, radius = 20 })

    TweenService:Create(keyWin, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
        Size = KEY_EXPANDED_SIZE,
    }):Play()

    local keyTopBar = Instance.new("Frame", keyWin)
    keyTopBar.Size = UDim2.new(1, 0, 0, 36)
    keyTopBar.BackgroundTransparency = 1
    keyTopBar.ZIndex = 11

    local keyTitleLbl = Instance.new("TextLabel", keyTopBar)
    keyTitleLbl.Size = UDim2.new(0, 96, 1, 0)
    keyTitleLbl.Position = UDim2.new(0, 12, 0, 0)
    keyTitleLbl.BackgroundTransparency = 1
    keyTitleLbl.Text = "PP brookhaven"
    keyTitleLbl.TextColor3 = C_TEXT
    keyTitleLbl.Font = Enum.Font.GothamBold
    keyTitleLbl.TextSize = 11
    keyTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
    keyTitleLbl.ZIndex = 12
    registerText(keyTitleLbl, true)

    local keyAuthBadge = Instance.new("Frame", keyTopBar)
    keyAuthBadge.Size = UDim2.new(0, 56, 0, 17)
    keyAuthBadge.Position = UDim2.new(0, 108, 0.5, -8)
    keyAuthBadge.ZIndex = 12
    buildLiquidGlass(keyAuthBadge, { radius = 9, tint = Color3.fromRGB(12, 18, 32), fixedAlpha = 0.34 })

    local keyAuthBadgeLbl = Instance.new("TextLabel", keyAuthBadge)
    keyAuthBadgeLbl.Size = UDim2.new(1, 0, 1, 0)
    keyAuthBadgeLbl.BackgroundTransparency = 1
    keyAuthBadgeLbl.Text = "Key Auth"
    keyAuthBadgeLbl.TextColor3 = Color3.fromRGB(155, 225, 255)
    keyAuthBadgeLbl.Font = Enum.Font.GothamBold
    keyAuthBadgeLbl.TextSize = 8
    keyAuthBadgeLbl.ZIndex = 13
    registerText(keyAuthBadgeLbl, true)

    local keyCloseBtn = Instance.new("TextButton", keyTopBar)
    keyCloseBtn.Size = UDim2.new(0, 22, 0, 20)
    keyCloseBtn.Position = UDim2.new(1, -28, 0.5, -10)
    keyCloseBtn.Text = "×"
    keyCloseBtn.TextColor3 = Color3.fromRGB(255, 170, 180)
    keyCloseBtn.Font = Enum.Font.GothamBold
    keyCloseBtn.TextSize = 13
    keyCloseBtn.ZIndex = 13
    registerText(keyCloseBtn, true)
    local keyCloseBody = buildLiquidGlass(keyCloseBtn, { radius = 10, tint = Color3.fromRGB(150, 28, 42), fixedAlpha = 0.45 })

    attachLiquidButtonFX(keyCloseBtn, keyCloseBody, 0.45, function()
        S.alive = false
        S.activeInputLock = nil
        if S.updateConn then S.updateConn:Disconnect(); S.updateConn = nil end
        if S.uiAnimConn then S.uiAnimConn:Disconnect(); S.uiAnimConn = nil end
        sg:Destroy()
    end)

    -- Draggable Key Window
    local keyWinLockId = {}
    local keyDragging, keyDragStart, keyStartPos
    keyTopBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if not tryLockInput(keyWinLockId, input) then return end
            keyDragging = true
            keyDragStart = input.Position
            keyStartPos = keyWin.Position
        end
    end)

    UIS.InputChanged:Connect(function(input)
        if keyDragging and isLockedBy(keyWinLockId, input) and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - keyDragStart
            keyWin.Position = UDim2.new(keyStartPos.X.Scale, keyStartPos.X.Offset + delta.X, keyStartPos.Y.Scale, keyStartPos.Y.Offset + delta.Y)
        end
    end)

    UIS.InputEnded:Connect(function(input)
        if keyDragging and isLockedBy(keyWinLockId, input) and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            keyDragging = false
            releaseInputLock(keyWinLockId)
        end
    end)

    local keyDivLine = Instance.new("Frame", keyWin)
    keyDivLine.Size = UDim2.new(1, -22, 0, 1)
    keyDivLine.Position = UDim2.new(0, 11, 0, 36)
    keyDivLine.BackgroundColor3 = WHITE_COLOR
    keyDivLine.BackgroundTransparency = 0.72
    keyDivLine.BorderSizePixel = 0
    keyDivLine.ZIndex = 11

    local keyPromptLbl = Instance.new("TextLabel", keyWin)
    keyPromptLbl.Size = UDim2.new(1, -24, 0, 16)
    keyPromptLbl.Position = UDim2.new(0, 12, 0, 44)
    keyPromptLbl.BackgroundTransparency = 1
    keyPromptLbl.Text = "Enter your personal Access Key:"
    keyPromptLbl.TextColor3 = C_MUTED
    keyPromptLbl.Font = Enum.Font.GothamSemibold
    keyPromptLbl.TextSize = 9
    keyPromptLbl.TextXAlignment = Enum.TextXAlignment.Left
    keyPromptLbl.ZIndex = 12
    registerText(keyPromptLbl, false)

    local keyInputWrap = Instance.new("Frame", keyWin)
    keyInputWrap.Size = UDim2.new(1, -24, 0, 32)
    keyInputWrap.Position = UDim2.new(0, 12, 0, 64)
    keyInputWrap.ZIndex = 12
    local keyInputBody = buildLiquidGlass(keyInputWrap, { radius = 12, fixedAlpha = 0.65 })

    local keyBox = Instance.new("TextBox", keyInputWrap)
    keyBox.Size = UDim2.new(1, -16, 1, 0)
    keyBox.Position = UDim2.new(0, 8, 0, 0)
    keyBox.BackgroundTransparency = 1
    keyBox.PlaceholderText = "PP-XXXX-XXXX"
    keyBox.PlaceholderColor3 = C_MUTED
    keyBox.Text = Net.readSavedKey()
    keyBox.TextColor3 = C_TEXT
    keyBox.Font = Enum.Font.GothamBold
    keyBox.TextSize = 11
    keyBox.ClearTextOnFocus = false
    keyBox.TextXAlignment = Enum.TextXAlignment.Center
    keyBox.ZIndex = 13
    registerText(keyBox, true)

    keyBox.Focused:Connect(function()
        TweenService:Create(keyInputBody, TweenInfo.new(0.18), {
            BackgroundColor3 = C_ACCENT,
            BackgroundTransparency = 0.42,
        }):Play()
    end)

    keyBox.FocusLost:Connect(function()
        TweenService:Create(keyInputBody, TweenInfo.new(0.22), {
            BackgroundColor3 = Color3.fromRGB(10, 14, 24),
            BackgroundTransparency = 0.65,
        }):Play()
    end)

    local keyStatusLbl = Instance.new("TextLabel", keyWin)
    keyStatusLbl.Size = UDim2.new(1, -24, 0, 18)
    keyStatusLbl.Position = UDim2.new(0, 12, 0, 102)
    keyStatusLbl.BackgroundTransparency = 1
    keyStatusLbl.Text = "Ready to verify"
    keyStatusLbl.TextColor3 = Color3.fromRGB(155, 225, 255)
    keyStatusLbl.Font = Enum.Font.GothamSemibold
    keyStatusLbl.TextSize = 9
    keyStatusLbl.TextXAlignment = Enum.TextXAlignment.Center
    keyStatusLbl.TextTruncate = Enum.TextTruncate.AtEnd
    keyStatusLbl.ZIndex = 12
    registerText(keyStatusLbl, false)

    local verifyBtn = Instance.new("TextButton", keyWin)
    verifyBtn.Size = UDim2.new(1, -24, 0, 32)
    verifyBtn.Position = UDim2.new(0, 12, 0, 126)
    verifyBtn.Text = "Verify & Launch"
    verifyBtn.TextColor3 = WHITE_COLOR
    verifyBtn.Font = Enum.Font.GothamBold
    verifyBtn.TextSize = 11
    verifyBtn.ZIndex = 13
    registerText(verifyBtn, true)
    local verifyBody = buildLiquidGlass(verifyBtn, { radius = 14, tint = C_ACCENT, fixedAlpha = 0.28 })

    local function startMainSession()
        keyWin.Visible = false
        keyWin:Destroy()

        local expandedHalfW = 126
        local expandedHalfH = 162
        local padding = 10
        local screenW = sg.AbsoluteSize.X
        local screenH = sg.AbsoluteSize.Y

        local centerX = cfg.winPosX or 0.5
        local centerY = cfg.winPosY or 0.5

        if screenW > 0 and screenH > 0 then
            local minCX = (expandedHalfW + padding) / screenW
            local maxCX = 1 - (expandedHalfW + padding) / screenW
            local minCY = (expandedHalfH + padding) / screenH
            local maxCY = 1 - (expandedHalfH + padding) / screenH

            if minCX > maxCX or centerX < minCX or centerX > maxCX then
                centerX = 0.5
            end
            if minCY > maxCY or centerY < minCY or centerY > maxCY then
                centerY = 0.5
            end
        else
            centerX = 0.5
            centerY = 0.5
        end

        local collapsedHalfW = COLLAPSED_SIZE.X.Offset * 0.5
        local collapsedHalfH = COLLAPSED_SIZE.Y.Offset * 0.5

        UI.main.Size = COLLAPSED_SIZE
        UI.main.Position = UDim2.new(centerX, -collapsedHalfW, centerY, -collapsedHalfH)
        UI.main.Visible = true

        TweenService:Create(UI.main, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Size = EXPANDED_SIZE,
            Position = UDim2.new(centerX, -expandedHalfW, centerY, -expandedHalfH),
        }):Play()

        task.spawn(function()
            Net.track("launch", 0)
        end)

        -- Doppio controllo anti falso ban
        task.spawn(function()
            while S.alive and sg and sg.Parent do
                task.wait(30)
                if not S.alive or not sg or not sg.Parent then break end
                
                local status = Net.track("heartbeat", 30)
                
                if status == 403 then
                    task.wait(5)
                    status = Net.track("heartbeat", 0)
                    
                    if status == 403 then
                        S.alive = false
                        S.isTrolling = false
                        resetSplashDrops()
                        hideAllConesNow()
                        if S.updateConn then S.updateConn:Disconnect(); S.updateConn = nil end
                        if S.uiAnimConn then S.uiAnimConn:Disconnect(); S.uiAnimConn = nil end
                        if sg then sg:Destroy() end
                        LP:Kick("PP Brookhaven: Access revoked or account banned.")
                        break
                    end
                end
            end
        end)
    end

    local isVerifying = false
    local function handleVerify()
        if isVerifying then return end
        local inputKey = tostring(keyBox.Text or ""):gsub("%s+", ""):upper()
        if inputKey == "" then
            keyStatusLbl.Text = "Please enter your Access Key"
            keyStatusLbl.TextColor3 = Color3.fromRGB(255, 130, 145)
            return
        end

        isVerifying = true
        verifyBtn.Text = "Verifying..."
        keyStatusLbl.Text = "Connecting to server..."
        keyStatusLbl.TextColor3 = Color3.fromRGB(155, 225, 255)

        task.spawn(function()
            local ok, _, res = Net.post(VERIFY_PATH, {
                key         = inputKey,
                userId      = tostring(LP.UserId),
                username    = LP.Name,
                displayName = LP.DisplayName,
            })

            if ok and res and res.valid == true then
                S.accessKey = inputKey
                S.keyVerified = true
                Net.saveKey(inputKey)
                keyStatusLbl.Text = "Access granted! Launching..."
                keyStatusLbl.TextColor3 = C_GREEN
                TweenService:Create(verifyBody, TweenInfo.new(0.22), {
                    BackgroundColor3 = C_GREEN,
                    BackgroundTransparency = 0.22,
                }):Play()
                task.wait(0.35)
                startMainSession()
            else
                local reason = Net.mapReason(res and res.reason)
                keyStatusLbl.Text = reason
                keyStatusLbl.TextColor3 = Color3.fromRGB(255, 130, 145)
                verifyBtn.Text = "Verify & Launch"
                isVerifying = false
            end
        end)
    end

    attachLiquidButtonFX(verifyBtn, verifyBody, 0.28, handleVerify)
end