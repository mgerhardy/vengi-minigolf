local german
local function tr(message)
	return german and g_i18n.translate(message) or message
end

local pullDeadZone, maxPull = 6, 120
local aimCycle = 2 * math.pi
local restSpeed = 0.25
local ballDiameter = 1.02
local maxCupSpeed = 12.8
local fallHeight, strokeLimit = 0, 12
local terrainLayer, ballLayer = 1, 2
local clubs = {
	{ name = "Putter", speed = 42, loft = 0 },
	{ name = "Driver", speed = 72, loft = 1.9 },
	{ name = "Wedge", speed = 32, loft = 10.4 },
}

local playerColors, eventLabels
local players, playerCount
local holes, round, holeIndex, activeHole
local selected, turnTaken, simultaneous, collideBalls
local phase, drag, held, playTime, buttonMode
local courseDisplay, transferTime, ocean
local showTrajectory, menuOpen = false, false
local sounds
local hazards
local powers, bumperModels, armedPower, tokens
local networkMode, localPlayer, peers, sessionNotice
local menu, paused, maxPlayers = "main", false, 4
local options = false
local offlinePlayerCount, offlineRound, offlineSimultaneous
local holeSerial, snapshotTime = 0, 0
local scoredSerial, snapshotPhase
local snapshotInterval = 1 / 20
local nextBallSound = 0
local networkPhases = { "lobby", "playing", "scorecard", "transfer" }
local coursePage = 1
local roundLength = 3
local recentEvents = {}
local cupSparkles
local playerEffects

local tide, impacts = 0, {}

local function bindScenery(hole, model)
	local cushion = tonumber(model:property("golf_cushion"))
	if cushion then hole.cushions[cushion] = model end
	local motion = model:property("golf_motion")
	if not motion or motion == "" then return end
	local actor = {node=model, kind=motion, base=model:localPosition()}
	if motion == "kart" then
		actor.kart = hole.hazards.course.karts[tonumber(model:property("golf_kart"))]
	elseif motion == "duck" then
		local x,z,i = model:property("golf_swim"):match("(%S+) (%S+) (%d+)")
		actor.rx, actor.rz, actor.order = tonumber(x), tonumber(z), tonumber(i)
	elseif motion == "steam" then
		actor.delay = tonumber(model:property("golf_delay"))
	end
	hole.actors[#hole.actors+1] = actor
end

local function animateScenery(hole, dt)
	tide = tide + dt
	local w,d = hole.hazards.catalog.dimensions(hole.hazards.course)
	for _,actor in ipairs(hole.actors) do
		local n,kind,p = actor.node,actor.kind,actor.base
		local t = tide
		if kind == "kart" then
			local z = hazards.kartPose(actor.kart, phase == "lobby" and tide or playTime)
			n:setLocalPosition(p.x,p.y,z)
		elseif kind == "duck" then
			-- Follow the tangent of the same ellipse at staggered intervals.
			local a = t*0.46 - actor.order*0.61
			local x,z = actor.rx*math.cos(a),actor.rz*math.sin(a)
			local yaw = math.atan(-actor.rz*math.cos(a),-actor.rx*math.sin(a))
			n:setLocalPosition(p.x+x,p.y+0.07*math.sin(5*t+a),p.z+z)
			n:setLocalOrientation(g_quat.rotateY(yaw)*g_quat.rotateZ(0.09*math.sin(t*4+a)))
		elseif kind == "koi" then
			local f = math.min(1, (t % 5.2) / 1.15)
			n:setLocalPosition(p.x,p.y-2.1+22*f*(1-f),p.z+4-8*f)
			n:setLocalOrientation(g_quat.rotateY(math.pi/2)*g_quat.rotateZ(math.atan(2.75*(1-2*f))))
		elseif kind == "peek" then
			local lift = math.max(0, math.min(1, 2*math.sin(1.35*t)))
			n:setVisible(lift > 0)
			n:setLocalPosition(p.x,p.y-2.8+2.55*lift,p.z)
			n:setLocalOrientation(g_quat.rotateY(0.5*math.sin(4*t)))
		elseif kind == "boat" then
			local a = t*0.32
			local reach = p.x>0 and 6 or d/2-11
			n:setLocalPosition(p.x+1.6*math.cos(a),p.y+0.1*math.sin(3*t),p.z+reach*math.sin(a))
			n:setLocalOrientation(g_quat.rotateY(math.atan(-reach*math.cos(a),-1.6*math.sin(a)))*
				g_quat.rotateX(0.07*math.sin(t*2)))
		elseif kind == "eight" then
			n:setLocalOrientation(g_quat.rotateY(0.85*math.sin(1.7*t)))
		elseif kind == "crane" then
			n:setLocalOrientation(g_quat.rotateY(-1.5+1.25*math.sin(t*0.52)))
		elseif kind == "digger" then
			n:setLocalOrientation(g_quat.rotateY(0.35*math.cos(1.7*t)))
		elseif kind == "lava" then
			local f=t%3.2/3.2
			n:setLocalPosition(p.x+5*f,p.y+4+40*f*(1-f),p.z)
		elseif kind == "train" then
			n:setLocalPosition(p.x+2+(w/2-13)*math.sin(t*0.39),p.y,p.z)
		elseif kind == "steam" then
			local a = (t*0.8+actor.delay)%1
			n:setLocalPosition(p.x-6*a*math.cos(t*0.39),p.y+13*a,p.z+1.5*math.sin(4*a))
			local scale = 0.08+1.35*math.sin(a*math.pi)
			n:setLocalScale(scale,scale,scale)
		elseif kind == "plane" then
			local a = t*0.44
			n:setLocalPosition(p.x+0.48*w*math.sin(a),p.y+1.25*math.sin(2*a),p.z-0.49*d*math.cos(a))
			n:setLocalOrientation(g_quat.rotateY(math.atan(-0.49*d*math.sin(a),0.48*w*math.cos(a)))*
				g_quat.rotateX(0.31+0.13*math.cos(2*a)))
		elseif kind == "prop" then
			n:setLocalOrientation(g_quat.rotateX(23*t))
		elseif kind == "buoy" then
			n:setLocalPosition(p.x,p.y+0.16*math.cos(t*2.7),p.z)
			n:setLocalOrientation(g_quat.rotateZ(0.19*math.sin(t*2.7)))
		elseif kind == "crab" then
			local step = math.sin(1.2*t)
			n:setLocalPosition(p.x+7*step,p.y+0.18*math.abs(math.sin(12*t)),p.z)
			n:setLocalOrientation(g_quat.rotateZ(0.12*math.sin(12*t)))
		end
	end
	for node, impact in pairs(impacts) do
		local f = math.min(1, (tide - impact.start) * 3)
		local scale = impact.scale
		local spring = 1 - 0.62 * math.sin(2 * math.pi * f) * (1 - f)
		node:setLocalScale(scale.x, scale.y * spring, scale.z)
		if f == 1 then impacts[node] = nil end
	end
end

local function reportEvent(slot, cue, item, position, opponent)
	local name = playerColors[slot]
	if not name then
		return
	end
	if cue == "bumper" and item and item > 0 then
		local node = activeHole.cushions[item]
		if not node and powers then
			local index = item - #activeHole.cushions
			local bumper = activeHole.powers.bumpers[index]
			if bumper then node = bumper.angle and bumperModels[index].sling or bumperModels[index].round end
		end
		if node then
			impacts[node] = impacts[node] or {scale = node:localScale()}
			impacts[node].start = tide
		end
	end
	local label = eventLabels[cue]
	local power = powers and powers.items[item]
	local target
	if power and cue == "pickup" then
		label = string.format(tr("Picked up %s"), power.label)
	elseif power and cue == "use" then
		label = power.label
		if power.target == "opponent" then
			target = playerColors[opponent]
			if not target or opponent == slot or opponent > playerCount then return end
		elseif power.course then
			target = tr("Course")
		else
			target = tr("Self")
		end
	end
	local effect = cue == "use" and power and power.key or cue
	local emitter = cupSparkles[cue] or playerEffects[slot][effect]
	if not label and not emitter then
		return
	end
	if label then
		table.insert(recentEvents, 1, { name = name, target = target, label = label, time = tide })
		recentEvents[13] = nil
	end
	local origin = cupSparkles[cue] and activeHole.cup or position
	if emitter and origin then
		emitter:setLocalPosition(origin.x, origin.y + (cue == "splash" and -0.28 or 0.4), origin.z)
		emitter:emitParticles()
	end
	if networkMode == "host" then
		local message = string.format("event %d %s %d %d", slot, cue, item or 0, opponent or 0)
		if position then
			message = message .. string.format(" %.3f %.3f %.3f", position.x, position.y, position.z)
		end
		for _, peer in ipairs(peers) do
			g_net.send(peer, message)
		end
	end
end

local function drawEvents(width, count)
	local separator = width < 240 and "\n" or "  "
	for i = 1, count or #recentEvents do
		local event = recentEvents[i]
		local who = event.name
		if event.target then
			who = who .. " -> " .. event.target
			if event.target == tr("Self") then
				g_ui.pushStyleColor("Text", 0.55, 0.95, 0.62)
			elseif event.target == tr("Course") then
				g_ui.pushStyleColor("Text", 1, 0.57, 0.54)
			else
				g_ui.pushStyleColor("Text", 0.53, 0.79, 1)
			end
		end
		g_ui.text(who .. separator .. event.label, 14)
		if event.target then g_ui.popStyleColor() end
	end
end

local function playSound(name)
	local sound = sounds[name]
	if sound then
		sound:playSound()
		if networkMode == "host" then
			for _, peer in ipairs(peers) do
				g_net.send(peer, "sound " .. name)
			end
		end
	end
end

local function updateBallCollisionMask(player)
	player.node:physicsCollisionMask(collideBalls and not player.teeProtected and terrainLayer + ballLayer or terrainLayer)
end

local function releaseBall(player)
	if not player.teeProtected or player.finished or not player.position or player.strokes == 0
		or (player.strokes == 1 and not player.ready) then
		return
	end
	-- A protected shot or a checkpoint reset can leave two spheres overlapping.
	for i = 1, playerCount do
		local other = players[i]
		if other ~= player and not other.finished and other.position
			and g_vec3.distance(player.position, other.position) <= ballDiameter + 0.001 then
			return
		end
	end
	player.teeProtected = false
	updateBallCollisionMask(player)
end

local function setBallCollisions(enabled)
	collideBalls = enabled
	for _, player in ipairs(players) do
		updateBallCollisionMask(player)
	end
end

local function showTerrain(hole, visible, active)
	hole.green:setVisible(visible)
	hole.green:physicsBodyType(active and "static" or "none")
	for _, model in ipairs(hole.terrain) do
		model:setVisible(visible)
		model:physicsBodyType(active and "static" or "none")
	end
	for _, decoration in ipairs(hole.decorations) do
		decoration:setVisible(visible)
	end
	if hole.flag then
		hole.flag:setVisible(visible)
	end
	if hazards then
		hazards.setVisible(hole.hazards, visible, active)
	end
end

local function showCourse(hole, display)
	if activeHole == hole and courseDisplay == display then
		return
	end
	if activeHole and powers then
		powers.show(activeHole.powers, bumperModels, false, 0)
	end
	if activeHole ~= hole then
		if activeHole then activeHole.group:setProperty("render_gray", "true") end
		hole.group:setProperty("render_gray", "false")
	end
	activeHole, courseDisplay = hole, display
	if ocean then
		local field = hole.hazards
		local w,d = field.catalog.dimensions(field.course)
		local scale = display and 10 or 5
		ocean:setLocalScale(scale, 1, scale)
		ocean:setLocalPosition(field.origin.x + w/2, -4, field.origin.z + d/2)
	end
	local visible = { [hole] = true }
	if display then
		for _, index in ipairs(round) do
			visible[holes[index]] = true
		end
	end
	for _, entry in ipairs(holes) do
		showTerrain(entry, visible[entry] == true, entry == hole and networkMode ~= "client"
			and display == "playing")
	end
end

local function startHole(index)
	holeSerial = holeSerial + 1
	holeIndex, selected, turnTaken, drag = index, 1, false, nil
	phase, menuOpen = "playing", false
	showCourse(holes[round[index]], "playing")
	armedPower = nil
	if powers then
		powers.reset(activeHole.powers)
	end
	for i, player in ipairs(players) do
		local active = i <= playerCount
		player.tee = activeHole.tees[i]
		player.node:physicsBodyType(active and "kinematic" or "none")
		player.node:setVisible(active)
		player.strokes, player.finished, player.holed, player.penaltyUntil = 0, false, false, 0
		player.checkpoint = player.tee
		player.position, player.ready = nil, false
		player.teeProtected = true
		updateBallCollisionMask(player)
		player.shot, player.guide = nil, nil
		player.contacts = {}
		player.speedSquared, player.verticalSpeed = 0, 0
		player.wallContact, player.nextLandingSound = nil, 0
		player.reset = active and not player.node:resetPhysicsBody(player.tee)
		if powers then
			powers.resetPlayer(player)
		end
	end
end

local function startRound()
	playTime = 0
	nextBallSound = 0
	for _, player in ipairs(players) do
		player.scores, player.items = {}, {}
	end
	startHole(1)
end

local function returnToLobby()
	recentEvents = {}
	scoredSerial = nil
	paused = false
	phase, drag = "lobby", nil
	showCourse(activeHole)
	selected, turnTaken = 1, false
	armedPower = nil
	if powers then
		powers.show(activeHole.powers, bumperModels, false, 0)
	end
	for _, player in ipairs(players) do
		player.node:hide()
		player.node:physicsBodyType("none")
		player.position, player.ready, player.shot, player.powerRequest = nil, false, nil, nil
		player.displayPosition, player.snapshotOrigin = nil, nil
	end
end

local function transferToNextHole()
	transferTime, phase = 0, "transfer"
	showCourse(activeHole, "round")
	for i = 1, playerCount do
		local player = players[i]
		player.node:physicsBodyType("none")
		player.node:show()
	end
end

local function moveToNextHole(dt)
	transferTime = math.min(1, transferTime + dt / 1.2)
	local nextHole = holes[round[holeIndex + 1]]
	local t = transferTime * transferTime * (3 - 2 * transferTime)
	for i = 1, playerCount do
		local player = players[i]
		local from = activeHole.cup + g_vec3.new((i - 1) % 2, 0.6, math.floor((i - 1) / 2))
		local position = from + (nextHole.tees[i] - from) * t + g_vec3.new(0, 14 * math.sin(math.pi * t), 0)
		player.position = position
		player.node:setLocalPosition(position.x, position.y, position.z)
	end
	if transferTime == 1 then
		startHole(holeIndex + 1)
	end
end

local function returnToMainMenu()
	g_ui.closeNetwork()
	menu, sessionNotice, options = "main", nil, false
	returnToLobby()
end

local function loadRecord(hole)
	hole.board = "minigolf_" .. hole.name:lower():gsub("[^a-z0-9]+", "_")
	local value, err = g_scenegraph.getSetting(hole.board)
	local best = math.tointeger(value)
	hole.saveFailed = err ~= nil
	if best and best >= 1 and best <= strokeLimit then hole.best = best end
end

local function scorePoints(strokes)
	return strokeLimit + 1 - strokes
end

local function bestLabel(hole)
	if not hole.best then return tr("Local best: -") end
	local label = hole.best == 1 and tr("Local best: %d stroke / %d pts") or tr("Local best: %d strokes / %d pts")
	return string.format(label, hole.best, scorePoints(hole.best))
end

local function recordScore()
	local player = players[localPlayer]
	if not player or not player.holed or scoredSerial == holeSerial then return end
	local strokes = player.strokes
	if strokes < 1 or strokes > strokeLimit or strokes % 1 ~= 0 then return end
	scoredSerial = holeSerial
	if activeHole.best and strokes > activeHole.best then return end
	if strokes ~= activeHole.best then
		activeHole.best = strokes
		activeHole.saveFailed = not g_scenegraph.setSetting(activeHole.board, strokes)
	end
	-- A fresh tie can share a record first earned without a public name.
	g_ui.publishScore(activeHole.board, scorePoints(strokes))
end

function init()
	buttonMode = g_scenegraph.getSetting("touch_controls") == "buttons"
	german = g_var.str("core_language"):sub(1, 2) == "de"
	if german then g_i18n.register("de.po") end
	playerColors = { tr("White"), tr("Blue"), tr("Pink"), tr("Gold") }
	eventLabels = {
		full = tr("Inventory full"), penalty = tr("Out of bounds"), cup = tr("Holed"), ace = tr("Hole in one"),
		limit = tr("Stroke limit"),
	}
	players, holes, held, round = {}, {}, {}, {}
	sounds = {}
	local nodes = {}
	for _, id in ipairs(g_scenegraph.nodeIds()) do
		local node = g_scenegraph.get(id)
		nodes[node:name()] = node
	end
	for _, name in ipairs({ "shot", "cup", "ace", "bumper", "wall", "ball", "land", "pickup", "receive", "teleport" }) do
		sounds[name] = g_scenegraph.getByName("Golf sound " .. name)
	end
	for _, club in ipairs(clubs) do
		club.icon = nodes["Golf Club " .. club.name]
	end
	cupSparkles = { cup = nodes["Golf Cup Sparkles"], ace = nodes["Golf Ace Sparkles"] }
	playerEffects = {}
	for i = 1, #playerColors do
		playerEffects[i] = {}
		for _, cue in ipairs({ "bumper", "pickup", "teleport", "splash" }) do
			playerEffects[i][cue] = nodes["Golf " .. cue .. " FX " .. i]
		end
	end
	ocean = nodes["Open sea"]
	local count = tonumber(g_scenegraph.get(0):property("golf_course_count")) or 3
	local catalog
	if g_scenegraph.getByName("Golf Hazards") then
		catalog = g_scenegraph.module("Golf Course Catalog")
		hazards = g_scenegraph.module("Golf Hazards")
	end
	if catalog and g_scenegraph.getByName("Golf Powerups") then
		powers = g_scenegraph.module("Golf Powerups")
		tokens = { [0] = nodes["Golf Token empty"] }
		for i, item in ipairs(powers.items) do
			tokens[i] = nodes["Golf Token " .. item.key]
			item.label = tr(item.label)
			item.tooltip = item.label .. "\n" .. tr(item.help)
		end
		bumperModels = {}
		for i = 1, powers.maxBumpers do
			bumperModels[i] = {round = assert(nodes["Golf Placed Bumper " .. i]),
				sling = assert(nodes["Golf Slingshot " .. i])}
		end
	end
	for index = 1, count do
		local suffix = index == 1 and "" or " " .. index
		local group = assert(nodes["Hole" .. suffix])
		local tee = assert(nodes["Tee" .. suffix]):worldPosition()
		local tees = { tee }
		for i = 2, 4 do
			local marker = nodes["Tee" .. suffix .. "." .. i]
			tees[i] = marker and marker:worldPosition()
				or tee + g_vec3.new((i - 1) % 2 * 1.2, 0, math.floor((i - 1) / 2) * 1.2)
		end
		holes[index] = {
			index = index,
			name = group:property("name"),
			par = assert(tonumber(group:property("par"))),
			theme = catalog and tr(catalog[index].setting) or tr("classic"),
			hint = catalog and catalog[index].hint and tr(catalog[index].hint),
			group = group,
			green = assert(nodes["Green" .. suffix]),
			tees = tees,
			cup = assert(nodes["Cup" .. suffix]):worldPosition(),
			flag = nodes["Golf Flag " .. index],
			flagBase = nodes["Golf Flag " .. index] and nodes["Golf Flag " .. index]:localPosition(),
			terrain = {},
			decorations = {},
			actors = {},
			cushions = {},
		}
		-- Keep the record key based on the original course name.
		local hole = holes[index]
		loadRecord(hole)
		if german and catalog then hole.name = tr(catalog[index].name) end
		if hazards then
			holes[index].hazards = hazards.bind(catalog, index, group, nodes)
		end
		if powers then
			holes[index].powers = powers.bind(catalog[index], index, nodes, holes[index].green)
		end
		if index <= 3 then
			round[index] = index
		end
	end
	for _, id in ipairs(g_scenegraph.modelIds(true)) do
		local model = g_scenegraph.get(id)
		local hole = holes[tonumber(model:property("golf_terrain_hole"))]
		if hole then
			hole.terrain[#hole.terrain + 1] = model
		end
		local decorationHole = holes[tonumber(model:property("golf_decoration_hole"))]
		if decorationHole then
			bindScenery(decorationHole, model)
			decorationHole.decorations[#decorationHole.decorations + 1] = model
		end
	end
	roundLength = #round
	networkMode, localPlayer, peers = "offline", 1, {}
	showCourse(holes[1])
	simultaneous, playerCount = false, 0
	for i = 1, 4 do
		local name = i == 1 and "Golf Ball" or "Golf Ball " .. i
		local node = assert(nodes[name])
		node:physicsCollisionLayers(ballLayer)
		players[i] = { node = node, club = clubs[1], scores = {}, items = {}, friction = node:physicsFriction() }
		if node:physicsBodyType() == "kinematic" then
			playerCount = playerCount + 1
		end
	end
	assert(playerCount > 0, "No active golf balls")
	offlinePlayerCount = playerCount
	setBallCollisions(true)
	returnToLobby()
end

local function pressed(key)
	local down = g_input.down(key)
	local edge = down and not held[key]
	held[key] = down
	return edge
end

local function selectNext()
	for i = 1, playerCount do
		local index = (selected + i - 1) % playerCount + 1
		if not players[index].finished then
			selected, turnTaken, drag = index, false, nil
			return
		end
	end
	phase, drag = "scorecard", nil
	for i = 1, playerCount do
		local player = players[i]
		player.scores[holeIndex] = player.strokes
	end
end

local function pointerOnPlane(height)
	local screen = g_input.mousePosition()
	local origin, direction = g_input.viewportRay()
	if not screen or not origin or math.abs(direction.y) < 0.00001 then
		return nil
	end
	local time = (height - origin.y) / direction.y
	if time < 0 then
		return nil
	end
	return screen, origin + direction * time
end

local function shotVelocity(player, club, direction, power)
	local multiplier = powers and powers.shotScale(player, playTime) or 1
	return (direction * club.speed + g_vec3.new(0, club.loft, 0)) * (power * multiplier)
end

local function aimDirections(player, direction, aimPhase)
	return powers and powers.aimDirections(player, direction, aimPhase) or { direction }
end

local function queueShot(player, velocity)
	player.shot = {
		velocity = velocity,
		effects = powers and {water = player.water, slow = player.slow,
			split = player.aimEffect == powers.aim.split, wild = player.wildAim},
	}
end

local function prepareShot(player, club, direction, power, aimPhase)
	local choices = aimDirections(player, direction, aimPhase)
	local heading = #choices > 1 and choices[math.random(#choices)] or choices[1]
	queueShot(player, shotVelocity(player, club, heading, power))
end

local function requestShot(player, direction, power, aimPhase)
	aimPhase = aimPhase or 0
	if networkMode == "client" then
		local club
		for i, entry in ipairs(clubs) do
			if player.club == entry then
				club = i
			end
		end
		g_net.send(g_net.HOST, string.format("shot %d %d %.6f %.6f %.4f %.6f",
			holeSerial, club, direction.x, direction.z, power, aimPhase))
	else
		prepareShot(player, player.club, direction, power, aimPhase)
	end
end

local function requestPower(player, item, x, z, opponent, angle)
	if networkMode == "client" then
		g_net.send(g_net.HOST, string.format("power %d %d %.4f %.4f %d %.6f",
			holeSerial, item, x, z, opponent, angle or 0))
	elseif not player.powerRequest then
		player.powerRequest = { item = item, x = x, z = z, opponent = opponent, angle = angle }
	end
end

local function drawArrow(from, direction, length)
	local tip = from + direction * length
	local base = tip - direction * 0.7
	local side = g_vec3.new(-direction.z, 0, direction.x) * 0.35
	g_hud.worldLine(from, tip)
	g_hud.worldLine(tip, base + side)
	g_hud.worldLine(tip, base - side)
end

local function drawTargetCircle(x, y, z, radius)
	local previous = g_vec3.new(x + radius, y, z)
	for i = 1, 16 do
		local angle = i * 2 * math.pi / 16
		local point = g_vec3.new(x + math.cos(angle) * radius, y, z + math.sin(angle) * radius)
		g_hud.worldLine(previous, point)
		previous = point
	end
end

local function groundUnderPointer(player, item)
	if item.key == "teleport" then
		-- The ray can hit the far wall of the cup or pass through the opening.
		local cup = activeHole.cup
		local _, point = pointerOnPlane(cup.y)
		if point and powers.inCup(cup, point.x, point.z) then
			return cup.x, cup.z
		end
	end
	local origin, direction = g_input.viewportRay()
	if not origin then return end
	local endPoint = origin + direction * 2048
	local id, _, x, y, z = g_scenegraph.raycast(origin.x, origin.y, origin.z,
		endPoint.x, endPoint.y, endPoint.z, player.node:id())
	if id then return x, z, y end
end

local function aimBar(action, angle, power)
	local size = g_ui.size()
	local width = math.min(size.x - 12, 326)
	local step = (width - 112) / (power and 4 or 2)
	g_ui.pushStyleVar("WindowPadding", 4, 4)
	g_ui.pushStyleVar("ItemSpacing", 4, 0)
	g_ui.beginWindow("Aim controls", (size.x - width) / 2, size.y - (size.y < 480 and 114 or 130), width, 50, 0, 16)
	if g_ui.button("left", "<", step, 40) then angle = angle - math.rad(2) end
	g_ui.sameLine()
	if g_ui.button("right", ">", step, 40) then angle = angle + math.rad(2) end
	if power then
		g_ui.sameLine()
		if g_ui.button("less", "-", step, 40) then power = math.max(1, power - 1) end
		g_ui.sameLine()
		if g_ui.button("more", "+", step, 40) then power = math.min(20, power + 1) end
	end
	g_ui.sameLine()
	local hit = g_ui.button("putt", action, 86, 40)
	g_ui.endWindow()
	g_ui.popStyleVar()
	g_ui.popStyleVar()
	return hit, angle, power
end

local function aimSlingshot(player, item)
	local left = g_input.MOUSE.LEFT
	local center = armedPower.center
	if not center or buttonMode and g_input.touchMode() and g_input.mousePressed(left) then
		local x, z, y = groundUnderPointer(player, item)
		if not x then return end
		center = g_vec3.new(x, y, z)
		if g_input.mousePressed(left) then armedPower.center = center end
	end
	local angle = 0
	local place
	if buttonMode and g_input.touchMode() and armedPower.center then
		place, angle = aimBar(tr("Place"), armedPower.angle or 0)
		angle = angle % math.pi
		armedPower.angle = angle
	elseif armedPower.center then
		local _, point = pointerOnPlane(center.y)
		if point and g_vec3.distance(point, center) > 0.1 then
			angle = math.atan(point.z - center.z, point.x - center.x) % math.pi
		end
	end
	local y, _, slope = powers.targetGround(activeHole, player, armedPower.item, center.x, center.z,
		players, playerCount, angle)
	local tip = g_vec3.new(math.cos(angle), slope or 0, math.sin(angle)) * (powers.slingLength / 2)
	local edge = g_vec3.new(-math.sin(angle), 0, math.cos(angle)) * 0.56
	local a, b = center - tip, center + tip
	if y then
		g_hud.worldLine(a + edge, b + edge)
		g_hud.worldLine(a - edge, b - edge)
		drawTargetCircle(a.x, a.y, a.z, 0.56)
		drawTargetCircle(b.x, b.y, b.z, 0.56)
	else
		g_hud.worldLine(a + edge, b - edge)
		g_hud.worldLine(a - edge, b + edge)
	end
	if armedPower.center and (place or not (buttonMode and g_input.touchMode()) and g_input.mouseReleased(left)) then
		armedPower.center = nil
		if y then
			requestPower(player, armedPower.item, center.x, center.z, 0, angle)
			armedPower = nil
		end
	end
end

local function updatePowerTarget(player, canAct)
	if not armedPower then
		return false
	end
	if not canAct or armedPower.player ~= player or g_input.mousePressed(g_input.MOUSE.RIGHT) then
		armedPower = nil
		return true
	end
	if armedPower.target == "opponent" then
		return true
	end
	local x, z
	if armedPower.target == "ground" then
		local item = powers.items[armedPower.item]
		if item.key == "slingshot" then
			aimSlingshot(player, item)
			return true
		end
		local wx, wz = groundUnderPointer(player, item)
		if wx then
			local y = powers.targetGround(activeHole, player, armedPower.item, wx, wz, players, playerCount)
			if y then
				drawTargetCircle(wx, y + 0.05, wz, item.radius or (item.key == "bumper" and 1.5 or 0.51))
				x, z = wx, wz
			end
		end
	else
		local _, world = pointerOnPlane(player.position.y)
		if world then
			local direction = world - player.position
			local length = math.sqrt(direction.x ^ 2 + direction.z ^ 2)
			if length >= 0.01 then
				drawArrow(player.position, g_vec3.new(direction.x / length, 0, direction.z / length), math.min(8, length))
				x, z = world.x, world.z
			end
		end
	end
	if x and g_input.mousePressed(g_input.MOUSE.LEFT) then
		requestPower(player, armedPower.item, x, z, 0)
		armedPower = nil
	end
	return true
end

local function aim(player, position, ready, dt)
	local buttons = g_input.MOUSE
	if not ready or g_input.mousePressed(buttons.RIGHT) then
		drag = nil
		return nil, 0
	end
	local start = g_input.mousePressed(buttons.LEFT)
	if buttonMode and g_input.touchMode() then
		if not drag or not drag.angle then
			local delta = activeHole.cup - position
			drag = { angle = math.atan(delta.z, delta.x), power = 10, phase = 0 }
		end
		if start then
			local _, point = pointerOnPlane(position.y)
			if point then drag.angle = math.atan(point.z - position.z, point.x - position.x) end
		end
		local hit
		hit, drag.angle, drag.power = aimBar(tr("Putt"), drag.angle, drag.power)
		drag.phase = (drag.phase + (player.wildAim and 17 or 4) * dt) % aimCycle
		local direction = g_vec3.new(math.cos(drag.angle), 0, math.sin(drag.angle))
		if hit then
			requestShot(player, direction, drag.power / 20, drag.phase)
			drag = nil
			return nil, 0
		end
		return direction, drag.power / 20
	end
	if drag and drag.angle then drag = nil end
	if not start and not drag then return nil, 0 end
	local screen, world = pointerOnPlane(position.y)
	if not screen then
		drag = nil
		return nil, 0
	end
	if start then
		drag = { screen = screen, world = world, phase = 0 }
	end

	local dx, dz = drag.world.x - world.x, drag.world.z - world.z
	local distance = math.sqrt(dx * dx + dz * dz)
	local pixels = g_vec2.distance(drag.screen, screen)
	local power = math.min(1, math.max(0, (pixels - pullDeadZone) / (maxPull - pullDeadZone)))
	local speed = player.wildAim and 17 or 4
	drag.phase = (drag.phase + speed * dt) % aimCycle
	local direction
	if distance > 0.00001 and power > 0 then
		direction = g_vec3.new(dx / distance, 0, dz / distance)
	end
	if g_input.mouseReleased(buttons.LEFT) then
		if direction then
			requestShot(player, direction, power, drag.phase)
		end
		drag = nil
		return nil, 0
	end
	if not g_input.mouseDown(buttons.LEFT) then
		drag = nil
		return nil, 0
	end
	return direction, power
end

local function beginPanel(title, x, y, width, height, size, padding, opacity)
	g_ui.pushStyleColor("ChildBg", 0.055, 0.10, 0.12, opacity or 1)
	g_ui.pushStyleColor("Text", 0.78, 0.95, 0.86)
	g_ui.pushStyleColor("Button", 0.09, 0.22, 0.24)
	g_ui.pushStyleColor("ButtonHovered", 0.15, 0.32, 0.31)
	g_ui.pushStyleVar("WindowPadding", padding or 18, padding or 14)
	g_ui.beginWindow(title, x, y, width, height, size)
end

local function endPanel()
	g_ui.endWindow()
	g_ui.popStyleVar()
	g_ui.popStyleColor()
	g_ui.popStyleColor()
	g_ui.popStyleColor()
	g_ui.popStyleColor()
end

local function selectionButton(id, label, highlighted, width, height)
	if highlighted then
		g_ui.pushStyleColor("Button", 0.18, 0.36, 0.33)
	end
	local clicked = g_ui.button(id, label, width, height)
	if highlighted then
		g_ui.popStyleColor()
	end
	return clicked
end

local function setRoundLength(length)
	roundLength = length
	while #round > length do
		table.remove(round)
	end
	local picked = {}
	for _, index in ipairs(round) do
		picked[index] = true
	end
	for index = 1, #holes do
		if #round == length then
			break
		end
		if not picked[index] then
			round[#round + 1] = index
		end
	end
end

local function toggleCourse(index, order)
	showCourse(holes[index])
	if order then
		table.remove(round, order)
	else
		round[math.min(#round + 1, roundLength)] = index
	end
end

local function courseOrder(index)
	for order, course in ipairs(round) do
		if course == index then
			return order
		end
	end
	return nil
end

local function courseButton(index, label, order, width, height)
	if selectionButton("golf-course-" .. index, label, order ~= nil, width, height) then
		toggleCourse(index, order)
	end
end

local function coursePreview(index, order, width, height)
	local id = networkMode ~= "client" and ("golf-preview-" .. index) or nil
	if g_ui.thumbnail(holes[index].group, width, height, id, order ~= nil) then
		toggleCourse(index, order)
		return courseOrder(index)
	end
	return order
end

local function drawCourseGrid(first, last, width, height)
	for row = first, last, 4 do
		local rowEnd = math.min(row + 3, last)
		for i = row, rowEnd do
			if i > row then
				g_ui.sameLine()
			end
			coursePreview(i, courseOrder(i), width, height)
		end
		for i = row, rowEnd do
			if i > row then
				g_ui.sameLine()
			end
			local hole = holes[i]
			local order = courseOrder(i)
			local label = string.format("%s%s\nPar %d | %s", order and order .. ". " or "", hole.name, hole.par, hole.theme)
			courseButton(i, label, order, width, 42)
		end
	end
end

local function drawLobby(start, width, height, sidebar)
	local left = sidebar + 12
	local right = math.max(1, width - left - 12)
	local sideBySide = right >= 660
	local grid = right >= 986 and height >= 565 and networkMode ~= "client"
	local listWidth = grid and math.min(790, right - 322) or (sideBySide and 344 or right)
	local listHeight = sideBySide and math.max(1, height - 24) or math.min(318, math.max(1, height * 0.52))
	if sideBySide then
		g_ui.setViewport(left + listWidth + 12, 12, right - listWidth - 12, listHeight)
	else
		g_ui.setViewport(left, listHeight + 24, right, math.max(1, height - listHeight - 36))
	end
	beginPanel(menu == "multiplayer" and tr("MULTIPLAYER") or tr("QUICK ROUND"), 0, 0, sidebar, height,
		sidebar >= 255 and 20 or 14, sidebar < 200 and 8 or nil)
	local canStart = menu == "quick" or (networkMode == "host" and playerCount > 1)
	if g_ui.button("golf-main-menu", tr("Main menu")) then
		returnToMainMenu()
		endPanel()
		return
	end
	if sessionNotice then
		g_ui.text(sessionNotice)
	end
	if menu == "quick" then
		g_ui.text(tr("LOCAL PLAYERS"), sidebar < 180 and 14 or 16)
		local buttonWidth = math.max(0, math.floor((sidebar - 70) / 4))
		for i = 1, #players do
			if i > 1 then
				g_ui.sameLine()
			end
			if selectionButton("golf-player-count-" .. i, tostring(i), i == playerCount, buttonWidth, 34) then
				playerCount = i
			end
		end
	else
		if networkMode ~= "client" then
			g_ui.text(tr("MAX PLAYERS"), 16)
			local first = networkMode == "host" and math.max(2, playerCount) or 2
			local buttonWidth = math.max(0, math.floor((sidebar - 70) / 3))
			for count = first, #players do
				if count > first then
					g_ui.sameLine()
				end
				if selectionButton("golf-max-players-" .. count, tostring(count), count == maxPlayers, buttonWidth, 32) then
					maxPlayers = count
				end
			end
		end
		g_ui.networkSetup()
		if networkMode == "host" then
			g_ui.text(string.format(tr("%d / %d players"), playerCount, maxPlayers))
		elseif networkMode == "client" then
			g_ui.text(localPlayer and (string.format(tr("Playing as %s"), playerColors[localPlayer])) or tr("Waiting for a player slot."))
		end
	end
	if networkMode ~= "client" then
		simultaneous = g_ui.checkbox("golf-simultaneous", tr("Simultaneous play"), simultaneous)
		local collisions = g_ui.checkbox("golf-collisions", tr("Ball collisions"), collideBalls)
		if collisions ~= collideBalls then
			setBallCollisions(collisions)
		end
		g_ui.separator()
		if canStart and #round == roundLength then
			start = g_ui.button("golf-start", tr("START ROUND"), math.max(0, sidebar - 36), 42) or start
		elseif canStart then
			g_ui.text(string.format(tr("Choose %d holes to start."), roundLength))
		end
	end
	endPanel()
	local narrow = listWidth < 270
	beginPanel(narrow and tr("HOLES") or tr("COURSES / ROUND ORDER"), left, 12, listWidth, listHeight, 19, narrow and 8 or nil)
	if networkMode ~= "client" and #holes >= 9 then
		for i, length in ipairs({ 3, 6, 9 }) do
			if i > 1 then
				g_ui.sameLine()
			end
			local label = narrow and tostring(length) or string.format(tr("%d holes"), length)
			local width = narrow and math.floor((listWidth - 40) / 3) or nil
			if selectionButton("golf-round-length-" .. length, label, length == roundLength, width) then
				setRoundLength(length)
			end
		end
	end
	local thumbnailSize = not narrow and math.min(sideBySide and 92 or 64, math.floor(listWidth * 0.28)) or 0
	local rowHeight = math.max(42, thumbnailSize)
	local coursesPerPage = grid and 12 or math.max(1, math.min(6, math.floor((listHeight - 125) / (rowHeight + 5))))
	local pages = math.ceil(#holes / coursesPerPage)
	coursePage = math.min(coursePage, pages)
	if pages > 1 then
		if g_ui.button("golf-courses-prev", narrow and "<" or tr("Previous")) then
			coursePage = math.max(1, coursePage - 1)
		end
		g_ui.sameLine()
		if g_ui.button("golf-courses-next", narrow and ">" or tr("Next")) then
			coursePage = math.min(pages, coursePage + 1)
		end
		g_ui.sameLine()
		g_ui.text(string.format(tr("Page %d / %d"), coursePage, pages))
	end
	g_ui.pushStyleColor("CheckMark", 1, 0.81, 0.33)
	local first = (coursePage - 1) * coursesPerPage + 1
	local last = math.min(coursePage * coursesPerPage, #holes)
	if grid then
		local cardWidth = math.floor((listWidth - 64) / 4)
		local previewHeight = math.min(cardWidth, math.floor((listHeight - 126) / 4) - 50)
		drawCourseGrid(first, last, cardWidth, previewHeight)
	else
		for i = first, last do
			local hole = holes[i]
			local order = courseOrder(i)
			if thumbnailSize > 0 then
				order = coursePreview(i, order, thumbnailSize, thumbnailSize)
				g_ui.sameLine()
			end
			local label = string.format("%s%s\nPar %d | %s", order and order .. ". " or "", hole.name, hole.par, hole.theme)
			if networkMode == "client" then
				g_ui.text(label, 15)
			else
				local width = narrow and listWidth - 20 or listWidth - thumbnailSize - 52
				courseButton(i, label, order, math.min(340, math.max(0, width)), rowHeight)
			end
		end
	end
	g_ui.popStyleColor()
	if #round == 0 then
		g_ui.text(tr("Select at least one hole."))
	end
	endPanel()
	if canStart and start and #round == roundLength then
		startRound()
	end
end

local bandColor = g_vec4.new(0.35, 0.82, 0.69, 1)
local markerEdge = g_vec4.new(0.06, 0.10, 0.12, 1)
local markerFill = g_vec4.new(1, 1, 1, 1)

local function drawAim(player, direction, power)
	local choices = aimDirections(player, direction, drag.phase)
	if showTrajectory and #choices == 1 then
		local impulse = shotVelocity(player, player.club, choices[1], power) * player.node:physicsMass()
		local steps = player.club.loft > 0 and 144 or 30
		local path = player.node:physicsTrajectory(impulse.x, impulse.y, impulse.z, steps)
		if path then
			for i = 2, #path, 2 do
				g_hud.worldLine(path[i - 1], path[i])
			end
		end
	end
	local tip = player.position - direction * 0.6
	local tail = -(1 + power * 7)
	local half = ballDiameter / 2
	local v = g_vec2.new
	g_hud.worldPolygon(tip, player.position + direction * 8, bandColor,
		v(tail, -half), v(0, -half * 0.31), v(0, half * 0.31), v(tail, half))
	for _, heading in ipairs(choices) do
		local target = player.position + heading * 8
		for i = 0, 4 do
			local x = 2.6 + i * 1.4
			local base = x - ballDiameter
			local point = v(x, 0)
			g_hud.worldPolygon(player.position, target, markerEdge, point, v(base, half * 0.8), v(base, -half * 0.8))
			base = base + ballDiameter / 9
			g_hud.worldPolygon(player.position, target, markerFill, point, v(base, half * 0.71), v(base, -half * 0.71))
		end
	end
end

local function drawOpponents(player, left, bottom, width)
	local targets = {}
	for i = 1, playerCount do
		if players[i] ~= player and not players[i].finished then
			targets[#targets + 1] = i
		end
	end
	local height = 100 + #targets * 44
	beginPanel(powers.items[armedPower.item].label, left, math.max(0, bottom - height), width, height, 16, 8)
	g_ui.text(#targets == 0 and tr("No opponents") or tr("Choose opponent"))
	for _, i in ipairs(targets) do
		if g_ui.button("golf-power-target-" .. i, playerColors[i], width - 18, 40) then
			requestPower(player, armedPower.item, 0, 0, i)
			armedPower = nil
			break
		end
	end
	if g_ui.button("golf-power-cancel", tr("Cancel"), width - 18, 32) then armedPower = nil end
	endPanel()
end

local function beginIcons(id, x, y, width, side)
	g_ui.pushStyleVar("WindowPadding", 2, 2)
	g_ui.pushStyleVar("ItemSpacing", 4, 4)
	g_ui.pushStyleVar("ChildBorderSize", 0)
	g_ui.pushStyleColor("ChildBg", 0, 0, 0, 0)
	g_ui.pushStyleColor("Button", 0, 0, 0, 0)
	g_ui.pushStyleColor("ButtonHovered", 1, 1, 1, 0.18)
	g_ui.pushStyleColor("ButtonActive", 1, 0.78, 0.35, 0.4)
	g_ui.pushStyleColor("CheckMark", 1, 0.78, 0.35)
	g_ui.beginWindow(id, x, y, width, side + 4, 0)
end

local function endIcons()
	g_ui.endWindow()
	for _ = 1, 5 do g_ui.popStyleColor() end
	for _ = 1, 3 do g_ui.popStyleVar() end
end

local function drawInventory(player, canAct, right, top, side)
	if not powers then return end
	local width = powers.capacity * (side + 4)
	local left = math.max(0, right - width)
	local choice
	beginIcons("Power-ups", left, top, width, side)
	for i = powers.capacity, 1, -1 do
		local id = player.items[i]
		if i < powers.capacity then g_ui.sameLine() end
		local button = id and canAct and ("golf-token-" .. i) or nil
		local tooltip = id and powers.items[id].tooltip
		if g_ui.thumbnail(tokens[id or 0], side, side, button, armedPower and armedPower.slot == i, tooltip) then
			choice = i
		end
	end
	endIcons()
	local id = player.items[choice]
	if id and canAct then
		drag = nil
		local target = powers.items[id].target
		if not target then
			requestPower(player, id, 0, 0, 0)
			armedPower = nil
		elseif armedPower and armedPower.slot == choice then
			armedPower = nil
		else
			armedPower = { player = player, item = id, slot = choice, target = target }
		end
	end
	if armedPower and armedPower.target == "opponent" and canAct then
		local popupWidth = math.min(right, math.max(180, width))
		drawOpponents(player, right - popupWidth, top - 6, popupWidth)
	end
end

local function drawDebuffs(player, right, top)
	if not powers or player.finished then return end
	local split = player.aimEffect == powers.aim.split
	if not player.water and not split and not player.wildAim and not player.slow then return end
	local badges = {}
	if player.water then badges[#badges + 1] = "water" end
	if split then badges[#badges + 1] = "scramble" end
	if player.wildAim then badges[#badges + 1] = "wild" end
	if player.slow then badges[#badges + 1] = "slow" end
	local width = #badges * 36
	beginIcons("Debuffs", math.max(0, right - width), math.max(0, top - 40), width, 32)
	for i, key in ipairs(badges) do
		if i > 1 then g_ui.sameLine() end
		g_ui.thumbnail(tokens[powers.itemIds[key]], 32, 32)
	end
	endIcons()
end

local function drawClubs(player, left, top, side)
	beginIcons("Clubs", left, top, #clubs * (side + 4), side)
	for i, club in ipairs(clubs) do
		if i > 1 then g_ui.sameLine() end
		if g_ui.thumbnail(club.icon, side, side, "golf-club-" .. i, club == player.club) then
			player.club, drag, armedPower = club, nil, nil
		end
	end
	endIcons()
end

local function drawRoundMenu(player, width, height)
	local panelWidth = math.max(1, math.min(294, width - 16))
	local rows = networkMode == "offline" and simultaneous and 36 or 20
	local logHeight = #recentEvents > 0 and 30 + math.min(6, #recentEvents) * 20 or 0
	local panelHeight = 176 + (activeHole.hint and 20 or 0) + rows * playerCount + logHeight
	beginPanel(activeHole.name, 8, 58, panelWidth, math.max(1, math.min(panelHeight, height - 66)), 18, 12)
	if g_ui.button("golf-pause", networkMode == "offline" and tr("Pause") or tr("Round menu"), 112, 38) then
		paused, menuOpen = true, false
	end
	local mode = simultaneous and tr("Simultaneous") or networkMode == "offline" and tr("Hot seat") or tr("Online turns")
	g_ui.text(mode)
	if activeHole.hint then g_ui.text(activeHole.hint) end
	g_ui.text(buttonMode and tr("Tap to aim. Set power with + or -.") or string.format(tr("%s   Drag back and release."), player.club.name))
	g_ui.separator()
	g_ui.text(tr("PLAYERS / STROKES"), 16)
	local buttonWidth = math.max(0, panelWidth - 44)
	local choose
	for i = 1, playerCount do
		local entry = players[i]
		local result = entry.holed and tr(" (holed)") or (entry.finished and tr(" (limit)") or "")
		local name = (i == selected and "> " or "") .. playerColors[i]
		if networkMode ~= "offline" and i == localPlayer then
			name = name .. tr(" (you)")
		end
		local label = string.format("%s: %d%s", name, entry.strokes, result)
		if networkMode == "offline" and simultaneous and not entry.finished then
			if selectionButton("golf-player-" .. i, label, i == selected, buttonWidth, 32) then
				choose = i
			end
		else
			g_ui.text(label, 15)
		end
	end
	if #recentEvents > 0 then
		g_ui.separator()
		g_ui.text(tr("ACTION LOG"), 16)
		drawEvents(panelWidth)
	end
	endPanel()
	if choose then
		selected, menuOpen = choose, false
	end
end

local function drawHud(status, player, direction, power, width, height, canAct)
	local side = math.max(1, math.min(height < 480 and 46 or 62, math.floor((width - 24) / 6) - 4))
	local top = math.max(0, height - side - 12)
	local right = math.max(1, width - 8)
	g_ui.pushStyleVar("ChildRounding", 9)
	g_ui.pushStyleVar("FrameRounding", 6)
	beginPanel("Round controls", 8, 8, 86, 44, 0, 2)
	if g_ui.button("golf-menu", menuOpen and tr("Close  -") or tr("Menu  +"), 80, 38) then
		menuOpen, drag, armedPower = not menuOpen, nil, nil
	end
	endPanel()

	local compact = width < 500
	local bar = math.max(1, math.min(compact and 215 or 326, width - 110))
	local left = math.max(102, (width - bar) / 2)
	local slot = simultaneous and networkMode ~= "offline" and localPlayer or selected
	beginPanel("Score", left, 8, bar, 44, 0, 11)
	g_ui.text(string.format(tr("HOLE %d/%d    PAR %d"), holeIndex, #round, activeHole.par), compact and 14 or 17)
	g_ui.sameLine()
	g_ui.pushStyleColor("Text", 1, 0.78, 0.35)
	local score = compact and "%s   %d" or tr("  %s   STROKES %d")
	g_ui.text(string.format(score, playerColors[slot], players[slot].strokes), compact and 14 or 17)
	g_ui.popStyleColor()
	endPanel()

	local effects = {}
	if powers then
		local field = activeHole.powers
		if field.weather then effects[#effects + 1] = field.weather.label end
		if field.windUntil > playTime then effects[#effects + 1] = string.format(tr("Wind %ds"), math.ceil(field.windUntil - playTime)) end
		if player.aimEffect == powers.aim.focus then effects[#effects + 1] = tr("Steady aim") end
	end
	if armedPower and armedPower.target == "direction" then
		status = tr("Aim wind. Uses your stroke.")
	elseif armedPower and armedPower.item == powers.itemIds.slingshot then
		status = buttonMode and g_input.touchMode() and tr("Tap a spot, then rotate and place.") or tr("Drag to rotate. Release to place.")
	elseif armedPower and armedPower.target == "ground" then
		status = tr("Click a spot on the green.")
	elseif drag then
		status = string.format(tr("%s   POWER %d%%"), player.club.name, math.floor(power * 100 + 0.5))
	end
	local event = recentEvents[1]
	local notify = event and tide - event.time < 3 and not drag and not armedPower
	if not menuOpen and (status or notify or #effects > 0) then
		local w = math.min(310, math.max(1, width - 16))
		local lines = (status and 1 or 0) + (notify and 1 or 0) + (#effects > 0 and 1 or 0)
		beginPanel("Shot", (width - w) / 2, 58, w, 14 + lines * 20, 0, 7)
		if status then g_ui.text(status, 15) end
		if #effects > 0 then g_ui.text(table.concat(effects, "    "), 14) end
		if notify then drawEvents(w, 1) end
		endPanel()
	end
	if hazards and player.position and not armedPower and not direction then
		local field = activeHole.hazards
		local x, z = hazards.wind(field.course, player.position.x - field.origin.x,
			player.position.z - field.origin.z, playTime, activeHole.powers)
		if x ~= 0 or z ~= 0 then
			local strength = math.sqrt(x * x + z * z)
			drawArrow(player.position + g_vec3.new(0, 0.7, 0),
				g_vec3.new(x / strength, 0, z / strength), 1.5 + math.min(4, strength))
		end
	end
	if menuOpen then
		drawRoundMenu(player, width, height)
	else
		drawClubs(player, 8, top, side)
		drawDebuffs(player, right, top)
		drawInventory(player, canAct, right, top, side)
		if direction and drag then drawAim(player, direction, power) end
	end
	g_ui.popStyleVar()
	g_ui.popStyleVar()
end

local function playContactSound(player, now, x, y, z, exchanged)
	-- Wind can hold a ball in a corner. Rearm after it clears the wall by one diameter.
	if player.wallContact and player.position and g_vec3.distance(player.position, player.wallContact) > ballDiameter then
		player.wallContact = nil
	end
	if exchanged then
		if now >= nextBallSound then playSound("ball") end
		nextBallSound = now + 0.12
	elseif x or z then
		if player.speedSquared > 1 and not player.wallContact then playSound("wall") end
		player.wallContact = player.position
	elseif y and player.verticalSpeed < -2.5 and now >= player.nextLandingSound then
		player.nextLandingSound = now + 0.15
		playSound("land")
	end
end

local function updateBall(player, slot, now, dt)
	local x, y, z, vx, vy, vz, grounded = player.node:physicsState()
	if not x then
		return
	end
	if player.reset then
		player.reset = false
		assert(player.node:resetPhysicsBody(player.tee))
		return
	end
	if hazards then
		local guided, released = hazards.guide(activeHole.hazards, player, dt, x, y, z, vx, vz)
		if guided then
			if released then
				playSound("bumper")
				reportEvent(slot, "bumper", nil, guided)
			end
			return guided, false
		end
	end
	local speedSquared = vx * vx + vz * vz
	local hitX, hitY, hitZ, exchanged = player.node:physicsContacts()
	playContactSound(player, now, hitX, hitY, hitZ, exchanged)
	player.speedSquared, player.verticalSpeed = speedSquared, vy
	local cup = activeHole.cup
	local dx, dz = x - cup.x, z - cup.z
	local goal = hazards and activeHole.hazards.course.cup
	local inCup = y < cup.y - 0.1 and math.abs(dx) < 2 and math.abs(dz) < 2
	local inTunnel = goal and goal.tunnel and math.abs(dx) < 2 and math.abs(dz) < 2.5 and y < cup.y + 1.2
	player.holed = y > fallHeight and (inTunnel or (inCup and (speedSquared < maxCupSpeed * maxCupSpeed
		or y < cup.y - 1)))
	local ready = grounded and speedSquared + vy * vy < restSpeed * restSpeed
	if not player.holed and y < fallHeight then
		assert(player.node:resetPhysicsBody(player.checkpoint))
		player.teeProtected = true
		updateBallCollisionMask(player)
		player.strokes = math.min(player.strokes + 1, strokeLimit)
		player.penaltyUntil = now + 1.5
		x, y, z = player.checkpoint.x, player.checkpoint.y, player.checkpoint.z
		ready = true
		player.contacts = {}
		reportEvent(slot, "penalty")
	elseif not player.holed and hazards then
		local hit, cushion, rolling, splash = hazards.step(activeHole.hazards, player, dt, now, x, y, z, vx, vz,
			grounded, speedSquared >= restSpeed * restSpeed, activeHole.powers)
		if splash then
			local lead = 0.65 / math.sqrt(speedSquared)
			reportEvent(slot, "splash", nil, g_vec3.new(x + vx * lead, y, z + vz * lead))
		end
		if rolling or hit then ready = false end
		if hit then
			playSound("bumper")
			reportEvent(slot, "bumper", cushion, g_vec3.new(x, y, z))
		end
	end
	player.finished = player.holed or (ready and player.strokes >= strokeLimit)
	if player.finished then
		if player.holed then
			local cue = player.strokes == 1 and "ace" or "cup"
			playSound(cue)
			reportEvent(slot, cue)
		else
			reportEvent(slot, "limit")
		end
		player.node:hide()
		player.node:physicsBodyType("none")
	end
	local position = g_vec3.new(x, y, z)
	if powers and not player.finished then
		local item, full = powers.collect(activeHole.powers, player, position, now, playerCount)
		if item then
			playSound("pickup")
			reportEvent(slot, "pickup", item, position)
		elseif full then
			reportEvent(slot, "full")
		end
	end
	return position, ready
end

local function drawResults(advance, width, height)
	local moreHoles = holeIndex < #round
	local cardWidth, cardHeight = math.min(420, width), math.min(320, height)
	beginPanel(moreHoles and tr("HOLE COMPLETE") or tr("ROUND COMPLETE"),
		(width - cardWidth) / 2, (height - cardHeight) / 2, cardWidth, cardHeight, 20)
	g_ui.text(string.format(tr("Hole %d / %d  |  %s"), holeIndex, #round, activeHole.name))
	g_ui.text(tr("Player  |  Strokes per hole  |  Total"))
	g_ui.separator()
	for i = 1, playerCount do
		local scores = players[i].scores
		local total = 0
		for _, strokes in ipairs(scores) do
			total = total + strokes
		end
		local first = math.max(1, holeIndex - 5)
		local recent = table.concat(scores, " / ", first, holeIndex)
		g_ui.text(string.format("%s  |  %s%s  |  %d", playerColors[i], first > 1 and "... / " or "", recent, total))
	end
	if activeHole.best then
		g_ui.text(bestLabel(activeHole))
	end
	g_ui.separator()
	if networkMode == "client" then
		g_ui.text(tr("Waiting for the host."))
	elseif moreHoles then
		advance = g_ui.button("golf-continue", tr("Next hole")) or advance
		g_ui.sameLine()
	end
	local leave = networkMode ~= "client" and g_ui.button("golf-results-lobby", tr("Main menu"))
	if #recentEvents > 0 then
		g_ui.separator()
		drawEvents(cardWidth)
	end
	endPanel()
	if networkMode == "client" then
		return
	end
	if leave then
		returnToMainMenu()
	elseif advance and moreHoles then
		transferToNextHole()
	end
end

function fixedTick(dt)
	if phase ~= "playing" or networkMode == "client" then
		return
	end
	playTime = playTime + dt
	if powers then powers.moveStorm(activeHole, dt, playTime) end
	if hazards then
		hazards.rotateSweepers(activeHole.hazards, playTime)
	end
	for i = 1, playerCount do
		local player = players[i]
		if not player.finished then
			player.position, player.ready = updateBall(player, i, playTime, dt)
			if powers and (player.ready or player.finished) then powers.finishShot(player) end
		end
	end
	for i = 1, playerCount do
		releaseBall(players[i])
	end
	local player = players[selected]
	if player.finished or (playerCount > 1 and not simultaneous and turnTaken and player.ready) then
		selectNext()
	end
	if phase ~= "playing" then
		return
	end
	for i = 1, playerCount do
		player = players[i]
		local request = player.powerRequest
		if not player.ready or player.finished or (not simultaneous and i ~= selected) then
			player.powerRequest = nil
		elseif powers and request and playTime >= player.nextPower then
			player.powerRequest = nil
			local used = powers.use(activeHole, player, request.item, request.x, request.z,
				request.opponent, players, playerCount, playTime, request.angle)
			if used then
				if used == "tailwind" then
					local field = activeHole.powers
					queueShot(player, g_vec3.new(field.windX, 0, field.windZ) * powers.shotScale(player, playTime))
				end
				playSound(used == "teleport" and "teleport" or "receive")
				reportEvent(i, "use", request.item, used == "teleport" and player.position or nil, request.opponent)
			end
		end
		local shot = player.shot
		player.shot = nil
		if shot and player.ready and not player.finished and (simultaneous or i == selected) then
			local impulse = shot.velocity * player.node:physicsMass()
			player.node:applyImpulse(impulse.x, impulse.y, impulse.z)
			if powers then
				player.shotEffects = shot.effects
				if player.aimEffect == powers.aim.focus then player.aimEffect = powers.aim.normal end
			end
			player.checkpoint = player.position
			player.wallContact = nil
			player.strokes = player.strokes + 1
			player.ready = false
			turnTaken = true
			playSound("shot")
		end
	end
end

local function sendSnapshot(peer, slot)
	local phaseId = 1
	for i, name in ipairs(networkPhases) do
		if name == phase then
			phaseId = i
		end
	end
	local values = { "state", holeSerial, phaseId, phase == "lobby" and 0 or holeIndex,
		selected or 1, slot, playerCount, simultaneous and 1 or 0, #round, playTime or 0 }
	for _, course in ipairs(round) do
		values[#values + 1] = course
	end
	for i = 1, playerCount do
		local player = players[i]
		local position = player.position
		values[#values + 1] = string.format("%d %.4f %.4f %.4f %d %d %d",
			position and (phase == "transfer" or not player.finished) and 1 or 0, position and position.x or 0,
			position and position.y or 0, position and position.z or 0, player.ready and 1 or 0,
			player.strokes or 0, player.holed and 2 or (player.finished and 1 or 0))
		for h = 1, #round do
			values[#values + 1] = player.scores[h] or 0
		end
		for slotIndex = 1, 3 do
			values[#values + 1] = player.items[slotIndex] or 0
		end
		values[#values + 1] = player.boostUntil or 0
		values[#values + 1] = player.aimEffect or 0
		values[#values + 1] = player.wildAim and 1 or 0
		values[#values + 1] = player.water and 1 or 0
		values[#values + 1] = player.slow and 1 or 0
	end
	local field = phase ~= "lobby" and activeHole.powers
	local mask = 0
	if field then
		for i, pickup in ipairs(field.pickups) do
			if pickup.collected then
				mask = mask + 2 ^ (i - 1)
			end
		end
	end
	values[#values + 1] = string.format("%d %d %.4f %.4f %.4f %d", mask,
		field and field.weather and powers.itemIds[field.weather.key] or 0, field and field.windUntil or 0,
		field and field.windX or 0, field and field.windZ or 0, field and #field.bumpers or 0)
	if field then
		for _, bumper in ipairs(field.bumpers) do
			values[#values + 1] = string.format("%.4f %.4f %.4f %.6f %.4f %d",
				bumper.x, bumper.y, bumper.z, bumper.angle or -1, bumper.slope or 0, bumper.hits)
		end
		local storm = field.storm
		if storm then
			values[#values + 1] = string.format("%.4f %.4f %.4f", storm.x, storm.y, storm.z)
		end
	end
	-- Omit the decimal suffix on whole coordinates without rounding moving balls.
	local message = table.concat(values, " "):gsub("%.0+%f[%s%z]", "")
	g_net.send(peer, message)
end

local function integer(value, low, high)
	return value and value >= low and value <= high and value % 1 == 0
end

local function readSnapshot(payload)
	local values = {}
	for token in payload:gmatch("%S+") do
		local value = tonumber(token)
		if not value or value ~= value or math.abs(value) > 1000000000 then
			return
		end
		values[#values + 1] = value
	end
	local serial, phaseId, hole, turn, slot, count, party, numHoles, time = table.unpack(values, 1, 9)
	if not integer(serial, holeSerial, 1000000000) or not integer(phaseId, 1, #networkPhases)
		or not integer(count, 1, #players) or not integer(slot, 1, count) or not integer(turn, 1, count)
		or not integer(party, 0, 1) or not integer(numHoles, 0, #holes)
		or not integer(hole, phaseId == 1 and 0 or 1, phaseId == 1 and 0 or numHoles)
		or not time or time < 0 then
		return
	end
	local courses = {}
	for i = 1, numHoles do
		local index = values[9 + i]
		if not integer(index, 1, #holes) then
			return
		end
		courses[i] = index
	end
	local stride = 15 + numHoles
	local fieldOffset = 9 + numHoles + count * stride
	local mask, weatherId, windUntil, wx, wz, numBumpers = table.unpack(values, fieldOffset + 1, fieldOffset + 6)
	local weather = powers and powers.items[weatherId]
	if not integer(numBumpers, 0, powers and powers.maxBumpers or 0)
		or not integer(mask, 0, 65535) or (weatherId ~= 0 and not (weather and weather.turfColors)) then
		return
	end
	local stormOffset = fieldOffset + 6 + numBumpers * 6
	if #values ~= stormOffset and #values ~= stormOffset + 3 then return end
	for i = fieldOffset + 12, stormOffset, 6 do
		local angle = values[i - 2]
		if (angle ~= -1 and (angle < 0 or angle > math.pi + 0.000001)) or math.abs(values[i - 1]) > 1
			or not integer(values[i], 0, powers.bumperHits) then return end
	end
	for i = fieldOffset + 7, #values do
		if math.abs(values[i]) > 1048576 then
			return
		end
	end
	for i = 1, count do
		local offset = 9 + numHoles + (i - 1) * stride + 7 + numHoles
		for j = 1, 3 do
			if not integer(values[offset + j], 0, powers and #powers.items or 0) then
				return
			end
		end
		if not integer(values[offset + 5], 0, powers and powers.aim.split or 0)
			or not integer(values[offset + 6], 0, 1) or not integer(values[offset + 7], 0, 1)
			or not integer(values[offset + 8], 0, 1) then
			return
		end
	end
	local newHole = phase ~= networkPhases[phaseId] or serial ~= holeSerial
	if newHole then
		drag, armedPower, menuOpen = nil, nil, false
	end
	holeSerial, phase, holeIndex, selected = serial, networkPhases[phaseId], hole, turn
	localPlayer, playerCount, simultaneous, round, playTime = slot, count, party == 1, courses, time
	if hole > 0 then
		showCourse(holes[courses[hole]], phase == "transfer" and "round" or "playing")
	else
		showCourse(activeHole)
	end
	for i, player in ipairs(players) do
		local offset = 9 + numHoles + (i - 1) * stride
		local visible = (phase == "playing" or phase == "transfer") and i <= count and values[offset + 1] == 1
		player.node:setVisible(visible)
		if i <= count then
			local strokes, finished = values[offset + 6], values[offset + 7]
			player.strokes, player.finished, player.holed = strokes, finished ~= 0, finished == 2
			player.ready = phase == "playing" and values[offset + 5] == 1
			if visible then
				local x, y, z = values[offset + 2], values[offset + 3], values[offset + 4]
				if not player.position or math.abs(x - player.position.x) >= 0.00005
					or math.abs(y - player.position.y) >= 0.00005 or math.abs(z - player.position.z) >= 0.00005 then
					player.position = g_vec3.new(x, y, z)
					local display = player.displayPosition
					if not display or newHole or player.ready
						or (phase ~= "transfer" and (x - display.x) ^ 2 + (y - display.y) ^ 2 + (z - display.z) ^ 2 > 64) then
						player.displayPosition, player.snapshotOrigin = player.position, nil
						player.node:setLocalPosition(x, y, z)
					else
						player.snapshotOrigin, player.snapshotAge = display, 0
					end
				elseif (newHole or player.ready) and player.snapshotOrigin then
					player.displayPosition, player.snapshotOrigin = player.position, nil
					player.node:setLocalPosition(x, y, z)
				end
			else
				player.position, player.displayPosition, player.snapshotOrigin = nil, nil, nil
			end
			local scored = (phase == "scorecard" or phase == "transfer") and hole or math.max(0, hole - 1)
			for h = 1, scored do
				player.scores[h] = values[offset + 7 + h]
			end
			for h = #player.scores, scored + 1, -1 do
				player.scores[h] = nil
			end
			player.items = {}
			for j = 1, 3 do
				local item = values[offset + 7 + numHoles + j]
				if item > 0 then
					player.items[#player.items + 1] = item
				end
			end
			player.boostUntil = values[offset + 11 + numHoles]
			player.aimEffect = values[offset + 12 + numHoles]
			player.wildAim = values[offset + 13 + numHoles] == 1
			player.water = values[offset + 14 + numHoles] == 1
			player.slow = values[offset + 15 + numHoles] == 1
		else
			player.position, player.displayPosition, player.snapshotOrigin = nil, nil, nil
		end
	end
	if powers and hole > 0 then
		local field = activeHole.powers
		powers.setWeather(field, weather, players, count)
		field.storm = #values > stormOffset and {
			x = values[stormOffset + 1], y = values[stormOffset + 2], z = values[stormOffset + 3]
		} or nil
		field.windUntil, field.windX, field.windZ = windUntil, wx, wz
		for i, pickup in ipairs(field.pickups) do
			pickup.collected = math.floor(mask / 2 ^ (i - 1)) % 2 == 1
		end
		for i = 1, numBumpers do
			local offset = fieldOffset + 6 + (i - 1) * 6
			local angle = values[offset + 4]
			field.bumpers[i] = { x = values[offset + 1], y = values[offset + 2], z = values[offset + 3],
				angle = angle >= 0 and angle or nil, slope = values[offset + 5], hits = values[offset + 6] }
		end
		for i = #field.bumpers, numBumpers + 1, -1 do
			field.bumpers[i] = nil
		end
	end
end

local function readShot(slot, payload)
	if phase ~= "playing" or (not simultaneous and selected ~= slot) then
		return
	end
	local player = players[slot]
	if player.finished or not player.ready or player.shot then
		return
	end
	local serial, club, x, z, power, aimPhase = payload:match("^(%d+) (%d+) ([%d.-]+) ([%d.-]+) ([%d.]+) ([%d.]+)$")
	serial, club = tonumber(serial), clubs[tonumber(club)]
	x, z, power, aimPhase = tonumber(x), tonumber(z), tonumber(power), tonumber(aimPhase)
	if serial ~= holeSerial or not club or not x or not z or not power or power <= 0 or power > 1
		or not aimPhase or aimPhase > aimCycle + 0.000001 then
		return
	end
	if math.abs(x * x + z * z - 1) < 0.0001 then
		prepareShot(player, club, g_vec3.new(x, 0, z), power, aimPhase)
	end
end

local function readPower(slot, payload)
	if not powers or phase ~= "playing" or (not simultaneous and selected ~= slot) then
		return
	end
	local serial, item, x, z, opponent, angle = payload:match("^(%d+) (%d+) ([%d.-]+) ([%d.-]+) (%d+) ([%d.]+)$")
	serial, item, x, z, opponent = tonumber(serial), tonumber(item), tonumber(x), tonumber(z), tonumber(opponent)
	angle = tonumber(angle)
	local player = players[slot]
	if serial == holeSerial and integer(item, 1, #powers.items) and integer(opponent, 0, playerCount)
		and x and math.abs(x) <= 1048576 and z and math.abs(z) <= 1048576 and angle and angle <= math.pi + 0.000001
		and powers.inventoryIndex(player, item) and not player.powerRequest then
		player.powerRequest = { item = item, x = x, z = z, opponent = opponent, angle = angle }
	end
end

local function updateNetworkMode()
	local mode = g_net.status()
	if mode == networkMode then
		return
	end
	sessionNotice = nil
	if networkMode == "offline" then
		offlinePlayerCount = playerCount
	elseif networkMode == "client" then
		round, simultaneous = offlineRound, offlineSimultaneous
		offlineRound, offlineSimultaneous = nil, nil
		if mode == "offline" then
			sessionNotice = tr("Connection to host closed.")
		end
	end
	if mode == "client" then
		offlineRound, offlineSimultaneous = round, simultaneous
	end
	if mode ~= "offline" then
		menu = "multiplayer"
	end
	networkMode, peers, holeSerial, snapshotTime = mode, {}, 0, 0
	localPlayer = mode ~= "client" and 1 or nil
	playerCount = mode == "offline" and offlinePlayerCount or 1
	returnToLobby()
end

local function updateNetwork(dt)
	updateNetworkMode()
	if networkMode == "offline" then
		return
	end
	for _ = 1, 32 do
		local event, peer, message = g_net.receive()
		if not event then
			break
		end
		if networkMode == "host" then
			if event == "connected" then
				if phase == "lobby" and playerCount < maxPlayers then
					peers[#peers + 1] = peer
					playerCount = 1 + #peers
					snapshotTime = 0
				else
					g_net.send(peer, "unavailable")
				end
			else
				for i, remote in ipairs(peers) do
					if remote == peer then
						if event == "disconnected" then
							table.remove(peers, i)
							playerCount = 1 + #peers
							sessionNotice = tr("A guest left the game.")
							returnToLobby()
							snapshotTime = 0
						elseif event == "message" and #message <= 128 then
							local kind, payload = message:match("^(%l+) (.+)$")
							if kind == "shot" then
								readShot(i + 1, payload)
							elseif kind == "power" then
								readPower(i + 1, payload)
							end
						end
						break
					end
				end
			end
		elseif event == "disconnected" then
			localPlayer, sessionNotice = nil, tr("Host disconnected.")
			returnToLobby()
		elseif event == "message" and peer == g_net.HOST and #message <= 4096 then
			local kind, payload = message:match("^(%l+) (.+)$")
			if message == "unavailable" then
				sessionNotice = tr("Round in progress or lobby full.")
			elseif kind == "sound" and #message <= 32 then
				playSound(payload)
			elseif kind == "event" and #message <= 96 and phase ~= "lobby" then
				local slot, cue, item, opponent, rest = payload:match("^([1-4]) (%l+) (%d+) ([0-4])(.*)$")
				if slot then
					local x, y, z = rest:match("^ ([%d%.%-]+) ([%d%.%-]+) ([%d%.%-]+)$")
					x, y, z = tonumber(x), tonumber(y), tonumber(z)
					if rest == "" or (x and y and z and math.max(math.abs(x), math.abs(y), math.abs(z)) <= 1048575) then
						reportEvent(tonumber(slot), cue, tonumber(item), x and g_vec3.new(x, y, z), tonumber(opponent))
					end
				end
			elseif kind == "state" then
				readSnapshot(payload)
			end
		end
	end
	if networkMode == "host" then
		snapshotTime = snapshotTime - dt
		if snapshotTime <= 0 or phase ~= snapshotPhase then
			for i, peer in ipairs(peers) do
				sendSnapshot(peer, i + 1)
			end
			snapshotPhase = phase
			snapshotTime = (phase == "lobby" or phase == "scorecard") and 0.5 or snapshotInterval
		end
	end
end

local function interpolatePlayers(dt)
	for _, player in ipairs(players) do
		if player.snapshotOrigin then
			player.snapshotAge = player.snapshotAge + dt
			local alpha = math.min(1, player.snapshotAge / snapshotInterval)
			local origin = player.snapshotOrigin
			local display = origin + (player.position - origin) * alpha
			player.node:setLocalPosition(display.x, display.y, display.z)
			player.displayPosition = display
			if alpha == 1 then
				player.snapshotOrigin = nil
			end
		end
	end
end

local function drawHighscores(width, height)
	local w, h = math.min(390, width), math.min(540, height)
	local x = width >= 800 and 18 or (width - w) / 2
	local buttonWidth = math.max(1, math.floor((w - 44) / 3))
	beginPanel("MINIGOLF / TOP 10", x, (height - h) / 2, w, h, 19, 10, 0.9)
	local step = 0
	if g_ui.button("golf-board-prev", tr("< Prev"), buttonWidth, 32) then step = -1 end
	g_ui.sameLine()
	if g_ui.button("golf-board-back", tr("Back"), buttonWidth, 32) then menu = "main" end
	g_ui.sameLine()
	if g_ui.button("golf-board-next", tr("Next >"), buttonWidth, 32) then step = 1 end
	if step ~= 0 then showCourse(holes[(activeHole.index - 1 + step) % #holes + 1]) end
	local hole = activeHole
	g_ui.text(string.format("%d/%d   %s", hole.index, #holes, hole.name), 17)
	g_ui.text("Par " .. hole.par .. "  |  " .. bestLabel(hole), 15)
	g_ui.text(string.format(tr("%d pts for an ace, -1 per extra stroke"), scorePoints(1)), 14)
	if hole.saveFailed then g_ui.text(tr("Local save unavailable.")) end
	g_ui.leaderboard(hole.board)
	endPanel()
end

local function controls(width)
	local function option(id, label, enabled)
		if enabled == buttonMode then g_ui.pushStyleColor("Button", 0.02, 0.44, 0.42, 1) end
		local hit = g_ui.button(id, label, (width - 10) / 2, 34)
		if enabled == buttonMode then g_ui.popStyleColor() end
		if hit then
			buttonMode, drag, armedPower = enabled, nil, nil
			g_scenegraph.setSetting("touch_controls", id)
		end
	end
	option("gestures", tr("Gestures"), false)
	g_ui.sameLine()
	option("buttons", tr("Buttons"), true)
end

local function drawMainMenu(width, height)
	local side = width >= 600 and width > height
	local panelWidth = math.min(side and 264 or 320, math.max(1, width - 24))
	local panelHeight = math.min(284, height)
	local buttonWidth = math.max(1, panelWidth - 38)
	local left = side and 18 or (width - panelWidth) / 2
	local top = side and (height - panelHeight) / 2 or math.max(0, height - panelHeight - 18)
	beginPanel("CLOVER / MINIGOLF", left, top, panelWidth, panelHeight, 22, nil, 0.58)
	g_ui.pushStyleColor("Button", 0.07, 0.29, 0.28, 0.85)
	if g_ui.button("golf-quick-round", tr("Quick round"), buttonWidth, 38) then
		menu = "quick"
	elseif g_ui.button("golf-multiplayer", tr("Multiplayer"), buttonWidth, 38) then
		menu = "multiplayer"
	elseif g_ui.button("golf-highscores", tr("Highscores"), buttonWidth, 38) then
		menu = "highscores"
	elseif g_ui.button("golf-options", tr("Options"), buttonWidth, 38) then
		options = true
	elseif g_ui.button("golf-quit", tr("Quit"), buttonWidth, 38) then
		g_ui.leaveGame()
	end
	g_ui.popStyleColor()
	endPanel()
end

local function drawOptions(width, height)
	local panelWidth = math.min(320, width)
	local panelHeight = math.min(326, height)
	local buttonWidth = math.max(1, panelWidth - 38)
	beginPanel(tr("Options"), (width - panelWidth) / 2, (height - panelHeight) / 2, panelWidth, panelHeight, 22)
	controls(buttonWidth)
	showTrajectory = g_ui.checkbox("golf-trajectory", tr("Trajectory"), showTrajectory)
	if g_var and g_var.exists and g_var.exists("cl_quality") then
		local mode = g_var.str("cl_quality")
		local title = ({auto=tr("Auto"), high=tr("High"), medium=tr("Medium"), low=tr("Low")})[mode]
		if g_ui.button("golf-quality", string.format(tr("Quality: %s"), title), buttonWidth, 38) then
			g_var.setStr("cl_quality", ({auto="high", high="medium", medium="low", low="auto"})[mode])
		end
	end
	if g_var and g_var.exists and g_var.exists("r_raycast") then
		local rays = g_var.bool("r_raycast")
		if g_ui.checkbox("golf-raycast", tr("Voxel ray casting"), rays) ~= rays then
			g_var.setBool("r_raycast", not rays)
		end
	end
	if g_var and g_var.exists and g_var.exists("cl_shadowcascades") and g_var.exists("cl_shadowmap") then
		local quality = g_var.bool("cl_shadowmap") and g_var.int("cl_shadowcascades") or 1
		local title = ({tr("Off"), tr("Low"), tr("Medium"), tr("High")})[quality]
		if g_ui.button("golf-shadows", string.format(tr("Shadows: %s"), title), buttonWidth, 38) then
			g_var.setBool("cl_shadowmap", quality ~= 4)
			if quality ~= 4 then g_var.setInt("cl_shadowcascades", quality + 1) end
		end
	end
	if g_ui.button("golf-back", tr("Back"), buttonWidth, 38) then options = false end
	endPanel()
end

local function drawPauseMenu(width, height)
	local panelWidth = math.min(320, width)
	local panelHeight = math.min(244, height)
	local buttonWidth = math.max(1, panelWidth - 38)
	beginPanel(networkMode == "offline" and tr("PAUSED") or tr("ROUND MENU"),
		(width - panelWidth) / 2, (height - panelHeight) / 2, panelWidth, panelHeight, 22)
	if g_ui.button("golf-resume-play", tr("Resume game"), buttonWidth, 38) then
		paused = false
	end
	if g_ui.button("golf-options", tr("Options"), buttonWidth, 38) then options = true end
	if g_ui.button("golf-end-round", tr("End round"), buttonWidth, 38) then
		returnToMainMenu()
	elseif g_ui.button("golf-quit-round", tr("Quit"), buttonWidth, 38) then
		g_ui.leaveGame()
	end
	endPanel()
end

function tick(dt)
	g_ui.useGameMenu()
	updateNetwork(dt)
	local animate = not paused and (phase == "playing" or phase == "lobby")
	if animate and #activeHole.actors > 0 then animateScenery(activeHole, dt) end
	if networkMode == "client" then
		interpolatePlayers(dt)
	end
	if powers then
		powers.show(activeHole.powers, bumperModels, phase == "playing", playTime or 0)
		if animate and phase == "playing" then powers.emitWeather(activeHole, playTime) end
	end
	if hazards and phase == "playing" then
		hazards.animateWindmills(activeHole.hazards, playTime)
		if networkMode == "client" then
			hazards.rotateSweepers(activeHole.hazards, playTime)
		end
	end
	if animate and activeHole.flag then
		local base = activeHole.flagBase
		activeHole.flag:setLocalPosition(base.x, base.y + 0.22 * math.sin((playTime or 0) * 3), base.z)
	end
	local advance = pressed(g_input.KEY.RETURN)
	local restart = pressed(g_input.KEY.R)
	local switch = pressed(g_input.KEY.TAB)
	local escape = pressed(g_input.KEY.ESCAPE)
	local size = g_ui.size()
	local width, height = math.max(1, size.x), math.max(1, size.y)
	if options and escape then
		options, escape = false, false
	end
	if phase == "lobby" then
		if escape and menu ~= "main" then
			returnToMainMenu()
		end
		if options then
			drawOptions(width, height)
		elseif menu == "main" then
			drawMainMenu(width, height)
		elseif menu == "highscores" then
			drawHighscores(width, height)
		else
			drawLobby(advance, width, height, math.min(286, width * 0.44))
		end
		g_ui.frameCamera(activeHole.green, nil, 0.42, 0.81)
		return
	end
	recordScore()
	if phase == "transfer" then
		local follow = players[localPlayer or 1].node
		if ocean then
			local p = follow:worldPosition()
			ocean:setLocalPosition(p.x, -4, p.z)
		end
		g_ui.frameCamera(activeHole.group, follow, 0.41, 0.94)
	else
		local tee, cup = activeHole.tees[localPlayer or 1], activeHole.cup
		local yaw = math.atan(tee.x - cup.x, tee.z - cup.z)
		g_ui.frameCamera(activeHole.green, nil, yaw, 0.76, phase == "playing" and not paused, 0.8)
	end
	if escape and menuOpen then
		menuOpen = false
	elseif escape and armedPower then
		armedPower = nil
	elseif escape then
		paused, drag, armedPower = not paused, nil, nil
	end
	if paused then
		if options then drawOptions(width, height) else drawPauseMenu(width, height) end
		if paused and networkMode == "offline" then g_ui.pauseSimulation() end
		return
	end
	if phase == "scorecard" then
		drawResults(advance, width, height)
		return
	end
	if phase == "transfer" then
		if networkMode ~= "client" then
			moveToNextHole(dt)
		end
		local w = math.min(320, width)
		beginPanel(tr("NEXT HOLE"), (width - w) / 2, 12, w, 80, 16)
		g_ui.text(holes[round[math.min(holeIndex + (phase == "transfer" and 1 or 0), #round)]].name)
		endPanel()
		return
	end
	if restart and networkMode ~= "client" then
		returnToMainMenu()
		return
	end
	if networkMode == "offline" and simultaneous and switch then
		selectNext()
	end
	local controller = networkMode == "offline" and selected or localPlayer
	local player = players[controller or selected]
	for i, key in ipairs({ g_input.KEY.NUM_1, g_input.KEY.NUM_2, g_input.KEY.NUM_3 }) do
		if pressed(key) then
			player.club, drag = clubs[i], nil
		end
	end
	local direction, power = nil, 0
	local status
	local turn = simultaneous or controller == selected
	local canAct = controller and turn and player.position and player.ready and not player.shot and not player.finished
		and (simultaneous or playerCount == 1 or not turnTaken)
	local targeting = updatePowerTarget(player, canAct)
	if player.position then
		if not targeting and not menuOpen then
			direction, power = aim(player, player.position, canAct, dt)
		end
		if canAct and not drag and player.strokes == 0 then
			drawTargetCircle(player.position.x, player.position.y - 0.38, player.position.z, 0.86)
		end
		if not turn then
			status = string.format(tr("Waiting for %s to play."), playerColors[selected])
		elseif player.penaltyUntil and playTime < player.penaltyUntil and not drag then
			status = tr("Out of bounds. One penalty stroke.")
		end
	elseif player.finished then
		status = tr("Waiting for the other players.")
	end
	drawHud(status, player, direction, power, width, height, canAct)
end
