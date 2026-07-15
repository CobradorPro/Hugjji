--[[
	LightningAbilities.client.lua
	Place this LocalScript in StarterPlayer > StarterPlayerScripts.

	All terrain damage is cosmetic and visible only to the LocalPlayer.
	For a production multiplayer game, validate teleport/strike requests on the
	server with a RemoteEvent before moving the character or damaging players.
]]

--// Services
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera
local rng = Random.new()

--// Easy customization
local CONFIG = {
	StrikeKey = Enum.KeyCode.Q,
	RayDistance = 2500,
	CloudHeight = 240,
	MainSegments = 19,
	BranchChance = 0.48,
	BoltLifetime = 0.24,
	StrikeCooldown = 0.55,
	TeleportHeight = 4,
	ThunderDelay = 0.12,
	-- Replace this with a thunder asset owned/allowed by your experience.
	ThunderSoundId = "rbxassetid://9125972733",
	ThunderVolume = 4,
	EffectRadius = 70,
	RockCount = 22,
	PoolSizes = {Segments = 130, Rocks = 45, Nodes = 4},
	Colors = {
		Core = Color3.fromRGB(255, 255, 255),
		Electric = Color3.fromRGB(130, 205, 255),
		Ember = Color3.fromRGB(255, 106, 20),
	},
}

--// Containers
local fxFolder = Instance.new("Folder")
fxFolder.Name = "ClientLightningFX"
fxFolder.Parent = Workspace

local function makePart(name)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = fxFolder
	return p
end

--// Tiny generic pool: effects are reset and reused rather than constantly created.
local Pool = {}
Pool.__index = Pool
function Pool.new(factory, initialCount)
	local self = setmetatable({factory = factory, free = {}}, Pool)
	for _ = 1, initialCount do
		table.insert(self.free, factory())
	end
	return self
end
function Pool:get()
	return table.remove(self.free) or self.factory()
end
function Pool:put(item)
	item.Parent = fxFolder
	table.insert(self.free, item)
end

local segmentPool = Pool.new(function()
	local p = makePart("PooledBoltSegment")
	p.Material = Enum.Material.Neon
	p.Color = CONFIG.Colors.Electric
	p.Transparency = 1
	return p
end, CONFIG.PoolSizes.Segments)

local rockPool = Pool.new(function()
	local p = makePart("PooledRock")
	p.Material = Enum.Material.Slate
	p.Color = Color3.fromRGB(68, 64, 61)
	p.Transparency = 1
	return p
end, CONFIG.PoolSizes.Rocks)

local function numberSequence(a, b)
	return NumberSequence.new({NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(1, b)})
end

local function makeImpactNode()
	local node = makePart("PooledImpactNode")
	node.Size = Vector3.one
	node.Transparency = 1

	local attachment = Instance.new("Attachment")
	attachment.Parent = node

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Enabled = false
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.new(1, 1, 1), CONFIG.Colors.Ember)
	sparks.LightEmission = 1
	sparks.Lifetime = NumberRange.new(0.3, 0.85)
	sparks.Speed = NumberRange.new(35, 95)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 3
	sparks.Acceleration = Vector3.new(0, -Workspace.Gravity * 0.4, 0)
	sparks.Size = numberSequence(0.42, 0)
	sparks.Parent = attachment

	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "Smoke"
	smoke.Enabled = false
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.fromRGB(72, 68, 68), Color3.fromRGB(24, 24, 27))
	smoke.Transparency = numberSequence(0.22, 1)
	smoke.Lifetime = NumberRange.new(2.5, 4.5)
	smoke.Speed = NumberRange.new(8, 20)
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-35, 35)
	smoke.SpreadAngle = Vector2.new(60, 60)
	smoke.Acceleration = Vector3.new(0, 9, 0)
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 4),
		NumberSequenceKeypoint.new(0.35, 13),
		NumberSequenceKeypoint.new(1, 22),
	})
	smoke.Parent = attachment

	local dust = Instance.new("ParticleEmitter")
	dust.Name = "Dust"
	dust.Enabled = false
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(118, 103, 87))
	dust.Transparency = numberSequence(0.2, 1)
	dust.Lifetime = NumberRange.new(0.7, 1.5)
	dust.Speed = NumberRange.new(40, 80)
	dust.SpreadAngle = Vector2.new(12, 12)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 2),
		NumberSequenceKeypoint.new(0.25, 8),
		NumberSequenceKeypoint.new(1, 14),
	})
	dust.Parent = attachment

	local embers = Instance.new("ParticleEmitter")
	embers.Name = "Embers"
	embers.Enabled = false
	embers.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	embers.Color = ColorSequence.new(CONFIG.Colors.Ember, Color3.fromRGB(255, 218, 87))
	embers.LightEmission = 1
	embers.Lifetime = NumberRange.new(1.2, 2.8)
	embers.Speed = NumberRange.new(6, 20)
	embers.SpreadAngle = Vector2.new(180, 180)
	embers.Acceleration = Vector3.new(0, -18, 0)
	embers.Size = numberSequence(0.28, 0)
	embers.Parent = attachment

	local heat = Instance.new("ParticleEmitter")
	heat.Name = "HeatHaze"
	heat.Enabled = false
	heat.Texture = "rbxasset://textures/particles/smoke_main.dds"
	heat.Color = ColorSequence.new(Color3.fromRGB(185, 205, 220))
	heat.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.82),
		NumberSequenceKeypoint.new(0.5, 0.92),
		NumberSequenceKeypoint.new(1, 1),
	})
	heat.Lifetime = NumberRange.new(1.2, 2.2)
	heat.Speed = NumberRange.new(3, 9)
	heat.Rotation = NumberRange.new(0, 360)
	heat.RotSpeed = NumberRange.new(-18, 18)
	heat.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 7),
		NumberSequenceKeypoint.new(1, 20),
	})
	heat.Parent = attachment

	local light = Instance.new("PointLight")
	light.Name = "ImpactLight"
	light.Color = CONFIG.Colors.Electric
	light.Brightness = 0
	light.Range = CONFIG.EffectRadius * 1.5
	light.Shadows = true
	light.Parent = node

	return node
end

local nodePool = Pool.new(makeImpactNode, CONFIG.PoolSizes.Nodes)

--// Rendering helpers
local function renderSegment(a, b, width, color, lifetime)
	local delta = b - a
	local p = segmentPool:get()
	p.Color = color
	p.Size = Vector3.new(width, width, delta.Magnitude)
	p.CFrame = CFrame.lookAt((a + b) * 0.5, b)
	p.Transparency = 0
	p.Parent = fxFolder

	TweenService:Create(p, TweenInfo.new(lifetime, Enum.EasingStyle.Quint), {
		Transparency = 1,
		Size = Vector3.new(width * 0.25, width * 0.25, delta.Magnitude),
	}):Play()
	task.delay(lifetime + 0.03, function()
		p.Transparency = 1
		segmentPool:put(p)
	end)
end

local function buildBolt(startPos, endPos)
	local points = {startPos}
	local direction = endPos - startPos
	for i = 1, CONFIG.MainSegments - 1 do
		local alpha = i / CONFIG.MainSegments
		local taper = math.sin(alpha * math.pi)
		local offset = Vector3.new(
			rng:NextNumber(-10, 10) * taper,
			rng:NextNumber(-2, 2),
			rng:NextNumber(-10, 10) * taper
		)
		table.insert(points, startPos + direction * alpha + offset)
	end
	table.insert(points, endPos)

	for i = 1, #points - 1 do
		local width = 2.8 - (i / #points) * 1.15
		-- Wide blue aura + narrow white-hot core.
		renderSegment(points[i], points[i + 1], width * 2.2, CONFIG.Colors.Electric, CONFIG.BoltLifetime)
		renderSegment(points[i], points[i + 1], width, CONFIG.Colors.Core, CONFIG.BoltLifetime * 0.72)

		if i > 3 and i < #points - 2 and rng:NextNumber() < CONFIG.BranchChance then
			local branchStart = points[i]
			local branchLength = rng:NextNumber(18, 48)
			local outward = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.85, 0.15), rng:NextNumber(-1, 1)).Unit
			local branchEnd = branchStart + outward * branchLength
			local previous = branchStart
			local branchSegments = rng:NextInteger(3, 6)
			for j = 1, branchSegments do
				local alpha = j / branchSegments
				local nextPoint = branchStart:Lerp(branchEnd, alpha)
					+ Vector3.new(rng:NextNumber(-3, 3), rng:NextNumber(-2, 2), rng:NextNumber(-3, 3))
				renderSegment(previous, nextPoint, math.max(0.22, 1.1 - j * 0.13), CONFIG.Colors.Electric, CONFIG.BoltLifetime * 0.8)
				previous = nextPoint
			end
		end
	end
end

local function flashEnvironment(position, node)
	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "LightningFlash"
	color.Brightness = 0.55
	color.Contrast = 0.3
	color.Saturation = -0.18
	color.TintColor = Color3.fromRGB(205, 230, 255)
	color.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "LightningBloom"
	bloom.Intensity = 5
	bloom.Size = 56
	bloom.Threshold = 0.1
	bloom.Parent = Lighting

	local light = node:FindFirstChild("ImpactLight")
	light.Brightness = 22
	TweenService:Create(light, TweenInfo.new(0.55, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out), {Brightness = 0}):Play()
	TweenService:Create(color, TweenInfo.new(0.32, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out), {Brightness = 0, Contrast = 0}):Play()
	TweenService:Create(bloom, TweenInfo.new(0.42, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out), {Intensity = 0}):Play()

	task.delay(0.5, function()
		color:Destroy()
		bloom:Destroy()
	end)
end

local function shockwave(position)
	for index, data in ipairs({
		{Color3.fromRGB(205, 232, 255), 0.12, 68, 0.46},
		{Color3.fromRGB(255, 154, 64), 0.32, 42, 0.62},
	}) do
		local ring = makePart("ShockwaveRing")
		ring.Shape = Enum.PartType.Cylinder
		ring.Material = Enum.Material.Neon
		ring.Color = data[1]
		ring.Transparency = data[2]
		ring.Size = Vector3.new(0.22, 3, 3)
		ring.CFrame = CFrame.new(position + Vector3.new(0, 0.35 + index * 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90))
		TweenService:Create(ring, TweenInfo.new(data[4], Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.06, data[3] * 2, data[3] * 2),
			Transparency = 1,
		}):Play()
		task.delay(data[4] + 0.05, function() ring:Destroy() end)
	end
end

local function createCrater(position, normal)
	local crater = makePart("ScorchedCrater")
	crater.Shape = Enum.PartType.Cylinder
	crater.Material = Enum.Material.Slate
	crater.Color = Color3.fromRGB(25, 21, 20)
	crater.Transparency = 0.12
	crater.Size = Vector3.new(0.12, 24, 24)
	-- Align the cylinder's axis to the hit normal.
	crater.CFrame = CFrame.lookAt(position + normal * 0.04, position + normal) * CFrame.Angles(0, math.rad(90), 0)
	crater.Parent = fxFolder

	for _ = 1, 9 do
		local mark = makePart("BurnMark")
		mark.Shape = Enum.PartType.Cylinder
		mark.Material = Enum.Material.SmoothPlastic
		mark.Color = Color3.fromRGB(42, 27, 20)
		mark.Transparency = rng:NextNumber(0.22, 0.48)
		local diameter = rng:NextNumber(2, 6)
		mark.Size = Vector3.new(0.08, diameter, diameter)
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(8, 18)
		local p = position + Vector3.new(math.cos(angle) * radius, 0.06, math.sin(angle) * radius)
		mark.CFrame = CFrame.new(p) * CFrame.Angles(0, 0, math.rad(90))
		task.delay(11, function()
			TweenService:Create(mark, TweenInfo.new(2), {Transparency = 1}):Play()
			task.delay(2.1, function() mark:Destroy() end)
		end)
	end

	task.delay(12, function()
		TweenService:Create(crater, TweenInfo.new(2), {Transparency = 1}):Play()
		task.delay(2.1, function() crater:Destroy() end)
	end)
end

local function throwRocks(position, hitPart)
	local material = (hitPart and hitPart:IsA("BasePart")) and hitPart.Material or Enum.Material.Slate
	local color = (hitPart and hitPart:IsA("BasePart")) and hitPart.Color or Color3.fromRGB(78, 72, 67)

	for i = 1, CONFIG.RockCount do
		local rock = rockPool:get()
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(3, 14)
		rock.Size = Vector3.new(rng:NextNumber(1.2, 4.8), rng:NextNumber(1, 3.6), rng:NextNumber(1.2, 4.8))
		rock.Material = material
		rock.Color = color:Lerp(Color3.new(0.08, 0.07, 0.06), rng:NextNumber(0.15, 0.45))
		rock.Transparency = 0
		rock.Anchored = false
		rock.CanCollide = true
		rock.CanTouch = false
		rock.CFrame = CFrame.new(position + Vector3.new(math.cos(angle) * radius, rng:NextNumber(0.3, 2), math.sin(angle) * radius))
		rock.AssemblyLinearVelocity = Vector3.new(math.cos(angle) * rng:NextNumber(20, 55), rng:NextNumber(55, 105), math.sin(angle) * rng:NextNumber(20, 55))
		rock.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-14, 14), rng:NextNumber(-14, 14), rng:NextNumber(-14, 14))

		task.delay(4.5 + i * 0.015, function()
			TweenService:Create(rock, TweenInfo.new(0.75), {Transparency = 1}):Play()
			task.delay(0.8, function()
				rock.Anchored = true
				rock.CanCollide = false
				rock.AssemblyLinearVelocity = Vector3.zero
				rock.AssemblyAngularVelocity = Vector3.zero
				rock.Transparency = 1
				rockPool:put(rock)
			end)
		end)
	end
end

local function playThunder(position)
	task.delay(CONFIG.ThunderDelay, function()
		local holder = makePart("ThunderSource")
		holder.CFrame = CFrame.new(position)
		local sound = Instance.new("Sound")
		sound.SoundId = CONFIG.ThunderSoundId
		sound.Volume = CONFIG.ThunderVolume
		sound.RollOffMaxDistance = 700
		sound.RollOffMinDistance = 30
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.Parent = holder
		sound:Play()
		sound.Ended:Once(function() holder:Destroy() end)
		task.delay(10, function()
			if holder.Parent then holder:Destroy() end
		end)
	end)
end

local function impactEffects(position, normal, hitPart)
	local node = nodePool:get()
	node.CFrame = CFrame.new(position + normal * 0.5)
	for _, emitter in ipairs(node:GetDescendants()) do
		if emitter:IsA("ParticleEmitter") then
			local amounts = {Sparks = 95, Smoke = 34, Dust = 55, Embers = 75, HeatHaze = 28}
			emitter:Emit(amounts[emitter.Name] or 20)
		end
	end

	flashEnvironment(position, node)
	shockwave(position)
	createCrater(position, normal)
	throwRocks(position, hitPart)
	playThunder(position)

	task.delay(5, function()
		nodePool:put(node)
	end)
end

local strikeBusy = false
local function summonLightning(position, normal, hitPart)
	if strikeBusy then return end
	strikeBusy = true

	local cloudStart = position + Vector3.new(
		rng:NextNumber(-18, 18),
		CONFIG.CloudHeight,
		rng:NextNumber(-18, 18)
	)
	buildBolt(cloudStart, position)
	-- A short secondary flicker makes the strike feel less synthetic.
	task.delay(0.075, function()
		buildBolt(cloudStart + Vector3.new(rng:NextNumber(-4, 4), 0, rng:NextNumber(-4, 4)), position)
	end)
	impactEffects(position, normal, hitPart)

	task.delay(CONFIG.StrikeCooldown, function() strikeBusy = false end)
end

--// Accurate screen-to-world targeting
local function raycastScreen(screenPosition)
	camera = Workspace.CurrentCamera
	local ray = camera:ViewportPointToRay(screenPosition.X, screenPosition.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = false
	params.FilterDescendantsInstances = {player.Character, fxFolder}
	return Workspace:Raycast(ray.Origin, ray.Direction * CONFIG.RayDistance, params)
end

--// UI
local gui = Instance.new("ScreenGui")
gui.Name = "LightningAbilitiesUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.Parent = player:WaitForChild("PlayerGui")

local teleportButton = Instance.new("TextButton")
teleportButton.Name = "TeleportModeButton"
teleportButton.AnchorPoint = Vector2.new(1, 1)
teleportButton.Position = UDim2.new(1, -22, 1, -120)
teleportButton.Size = UDim2.fromOffset(144, 46)
teleportButton.BackgroundColor3 = Color3.fromRGB(175, 35, 42)
teleportButton.TextColor3 = Color3.new(1, 1, 1)
teleportButton.Text = "⚡ TELEPORT: OFF"
teleportButton.TextSize = 14
teleportButton.Font = Enum.Font.GothamBold
teleportButton.AutoButtonColor = false
teleportButton.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = teleportButton
local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(255, 255, 255)
stroke.Transparency = 0.68
stroke.Thickness = 1.5
stroke.Parent = teleportButton

local modeLabel = Instance.new("TextLabel")
modeLabel.AnchorPoint = Vector2.new(0.5, 0)
modeLabel.Position = UDim2.new(0.5, 0, 0, 24)
modeLabel.Size = UDim2.fromOffset(270, 38)
modeLabel.BackgroundColor3 = Color3.fromRGB(8, 13, 24)
modeLabel.BackgroundTransparency = 0.22
modeLabel.TextColor3 = CONFIG.Colors.Electric
modeLabel.Text = ""
modeLabel.TextSize = 17
modeLabel.Font = Enum.Font.GothamBold
modeLabel.Visible = false
modeLabel.Parent = gui
local labelCorner = corner:Clone()
labelCorner.Parent = modeLabel

local teleportMode = false
local strikeMode = false

local function setTeleportMode(enabled)
	teleportMode = enabled
	if enabled then strikeMode = false end
	teleportButton.Text = enabled and "⚡ TELEPORT: ON" or "⚡ TELEPORT: OFF"
	teleportButton.BackgroundColor3 = enabled and Color3.fromRGB(35, 170, 82) or Color3.fromRGB(175, 35, 42)
	modeLabel.Visible = enabled or strikeMode
	modeLabel.Text = enabled and "TELEPORT MODE — SELECT A LOCATION" or (strikeMode and "LIGHTNING STRIKE — SELECT A TARGET" or "")
end

local function setStrikeMode(enabled)
	strikeMode = enabled
	if enabled then setTeleportMode(false) end
	modeLabel.Visible = enabled or teleportMode
	modeLabel.Text = enabled and "LIGHTNING STRIKE — SELECT A TARGET" or (teleportMode and "TELEPORT MODE — SELECT A LOCATION" or "")
end

teleportButton.Activated:Connect(function()
	setTeleportMode(not teleportMode)
end)

-- Q on keyboard/gamepad; ContextActionService also creates a mobile Strike button.
local function strikeAction(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		setStrikeMode(not strikeMode)
	end
	return Enum.ContextActionResult.Sink
end
ContextActionService:BindAction("ToggleLightningStrike", strikeAction, true, CONFIG.StrikeKey, Enum.KeyCode.ButtonX)
ContextActionService:SetTitle("ToggleLightningStrike", "⚡ STRIKE")
ContextActionService:SetPosition("ToggleLightningStrike", UDim2.new(1, -115, 1, -190))

local function teleportCharacter(position)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (humanoid and root and humanoid.Health > 0) then return end

	local lift = math.max(CONFIG.TeleportHeight, humanoid.HipHeight + root.Size.Y * 0.5 + 0.5)
	character:PivotTo(CFrame.new(position + Vector3.new(0, lift, 0), position + Vector3.new(0, lift, 0) + root.CFrame.LookVector))
end

local function handleWorldSelection(screenPosition)
	if not (teleportMode or strikeMode) then return end
	local result = raycastScreen(screenPosition)
	if not result then return end

	if teleportMode then
		if strikeBusy then return end
		-- Disable first so a rapid double-tap cannot teleport twice.
		setTeleportMode(false)
		teleportCharacter(result.Position)
		summonLightning(result.Position, result.Normal, result.Instance)
	elseif strikeMode then
		summonLightning(result.Position, result.Normal, result.Instance)
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		handleWorldSelection(UserInputService:GetMouseLocation())
	elseif input.UserInputType == Enum.UserInputType.Touch then
		handleWorldSelection(input.Position)
	end
end)
