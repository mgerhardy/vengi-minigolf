-- Mark catalog text for gettext without changing generator identifiers.
local function N_(s) return s end

local M = {
	capacity = 3,
	maxBumpers = 12,
	slingLength = 8,
	bumperHits = 3,
	pickupEdge = 15,
	pickupDepth = 6,
	pickupVoxelScale = 0.1,
	items = {
		{ key = "boost", label = N_("Overdrive"), duration = 8, multiplier = 1.4,
			help = N_("Hit 40% harder for 8 seconds.") },
		{ key = "water", label = N_("Water Brake"), target = "opponent",
			help = N_("Choose a player. Water slows\ntheir next shot as it rolls.") },
		{ key = "tailwind", label = N_("Tailwind"), target = "direction", course = true, duration = 18, strength = 4.5,
			help = N_("Aim the wind. It lasts 18 seconds.\nThis counts as your stroke.") },
		{ key = "teleport", label = N_("Teleport"), target = "ground", range = 21,
			help = N_("Move up to 21 units on the green\nor directly into the cup.") },
		{ key = "bumper", label = N_("Place Bumper"), target = "ground", course = true,
			help = N_("Place anywhere on open turf.\nRepels balls for three hits.") },
		{ key = "ice", label = N_("Ice Field"), course = true, friction = 0.1,
			help = N_("Snow freezes the turf. All balls\nslide farther. Replaces sand.") },
		{ key = "focus", label = N_("Steady Aim"),
			help = N_("Stop the aim from swaying\nfor your next shot.") },
		{ key = "scramble", label = N_("Split Aim"), target = "opponent",
			help = N_("Choose a player. Their next shot\ntakes one of three random paths.") },
		{ key = "wild", label = N_("Wild Aim"), target = "opponent",
			help = N_("Make a player's aim swing widely\non their next shot.") },
		{ key = "slow", label = N_("Slow"), target = "opponent", multiplier = 0.6,
			help = N_("Cut a player's launch speed by 40%\non their next shot.") },
		{ key = "whirlwind", label = N_("Whirlwind"), target = "ground", course = true, duration = 20, speed = 5, radius = 4.5,
			help = N_("Place a tornado for 20 seconds.\nIt sweeps away even resting balls.") },
		{ key = "slingshot", label = N_("Slingshot"), target = "ground", course = true,
			help = N_("Drag to rotate, release to place.\nThe rubber rail lasts three hits.") },
		{ key = "sandstorm", label = N_("Sandstorm"), course = true,
			help = N_("Cover the turf in sand. All balls\nslow down. Replaces ice.") },
	},
}

M.itemIds = {}
M.aim = { normal = 0, focus = 1, split = 2 }
for i, item in ipairs(M.items) do
	M.itemIds[item.key] = i
end

function M.pickupName(hole, slot)
	return string.format("Golf Pickup %d.%d", hole, slot)
end

function M.bind(course, index, nodes, green)
	local pickups = {}
	for i in ipairs(course.pickups or {}) do
		local node = assert(nodes[M.pickupName(index, i)])
		pickups[i] = { node = node, home = node:worldPosition(), collected = false }
	end
	return { pickups = pickups, bumpers = {}, windUntil = 0, windX = 0, windZ = 0,
		emitters = {ice = nodes["Golf Snow"], sandstorm = nodes["Golf Sandstorm"]},
		turf = {green, nodes["Golf Ramp " .. index]},
		layers = {nodes["Golf Vortex"], nodes["Golf Ribbons"], nodes["Golf Leaves"]} }
end

local function setIce(player, iced)
	if iced ~= (player.iced or false) then
		player.node:physicsFriction(iced and player.friction * M.items[M.itemIds.ice].friction or player.friction)
		player.iced = iced
	end
end

function M.resetPlayer(player)
	player.boostUntil, player.powerRequest = 0, nil
	player.water, player.nextPower = false, 0
	player.aimEffect = M.aim.normal
	player.wildAim, player.slow, player.shotEffects = false, false, nil
	setIce(player, false)
end

function M.setWeather(field, item, players, playerCount)
	if field.weather ~= item then field.nextBurst = 0 end
	field.weather = item
	for i = 1, playerCount do
		setIce(players[i], item == M.items[M.itemIds.ice])
	end
end

local function pickupPose(pickup, slot, time)
	return pickup.home.y + 0.125 * math.sin(time * 2 + slot), time + slot
end

local function touchesPickup(pickup, slot, position, now)
	local y, angle = pickupPose(pickup, slot, now)
	local sx, sz = math.sin(angle), math.cos(angle)
	local dx, dz = position.x - pickup.home.x, position.z - pickup.home.z
	local halfSize = M.pickupEdge * M.pickupVoxelScale / 2
	local halfDepth = M.pickupDepth * M.pickupVoxelScale / 2
	local x = math.max(0, math.abs(dx * sz - dz * sx) - halfSize)
	local z = math.max(0, math.abs(dx * sx + dz * sz) - halfDepth)
	local vertical = math.max(0, math.abs(position.y - y) - halfSize)
	return x * x + vertical * vertical + z * z <= 0.51 ^ 2
end

function M.collect(field, player, position, now, playerCount)
	for slot, pickup in ipairs(field.pickups) do
		if not pickup.collected and touchesPickup(pickup, slot, position, now) then
			pickup.collected = true
			if #player.items >= M.capacity then
				return nil, true
			end
			local choices = {}
			for id, item in ipairs(M.items) do
				if (item.target ~= "opponent" or playerCount > 1) and field.weather ~= item
					and not M.inventoryIndex(player, id) then
					choices[#choices + 1] = id
				end
			end
			local id = choices[math.random(#choices)]
			player.items[#player.items + 1] = id
			return id
		end
	end
end

M.items[M.itemIds.ice].turfColors = {
	[0] = {93, 179, 232}, [1] = {110, 196, 243},
	[18] = {127, 205, 244}, [19] = {144, 217, 250},
	[20] = {174, 231, 253}, [21] = {192, 241, 255},
	[22] = {225, 251, 255}, [23] = {247, 255, 255},
}

M.items[M.itemIds.sandstorm].turfColors = {
	[0] = {227, 174, 103}, [1] = {238, 189, 120},
	[18] = {238, 186, 114}, [19] = {248, 201, 136},
	[20] = {248, 206, 145}, [21] = {255, 218, 160},
	[22] = {225, 168, 96}, [23] = {234, 178, 109},
}

local function showWeather(field, item)
	if item == field.shownWeather then return end
	local dry = field.dryColors or {}
	for _, model in ipairs(field.turf) do
		local palette = model:palette()
		if not dry[model] then
			dry[model] = {}
			for index in pairs(item.turfColors) do
				dry[model][index] = {palette:rgba(index)}
			end
		end
		for index, color in pairs(item and item.turfColors or dry[model]) do
			palette:setColor(index, table.unpack(color))
		end
	end
	field.dryColors = item and dry or nil
	field.shownWeather = item
end

function M.emitWeather(hole, now)
	local field, terrain = hole.powers, hole.hazards
	if not field.weather or now < field.nextBurst then return end
	local emitter = field.emitters[field.weather.key]
	local width, depth = terrain.catalog.dimensions(terrain.course)
	local origin = terrain.origin
	if field.weather.key == "ice" then
		emitter:setLocalPosition(origin.x + width/2, origin.y + 32, origin.z + depth/2)
	else
		-- Sweep gusts across the upwind edge without consuming pickup randomness.
		local z = depth/2 + (depth/2 - 6) * math.sin(now * 3)
		emitter:setLocalPosition(origin.x + 3, origin.y + 12, origin.z + z)
	end
	emitter:emitParticles()
	field.nextBurst = now + 0.1
end

function M.show(field, bumperModels, playing, now)
	showWeather(field, playing and field.weather or nil)
	local storm = playing and field.storm or nil
	for i, node in ipairs(field.layers or {}) do
		node:setVisible(storm ~= nil)
		if storm then
			local lift = i == 1 and 0 or 0.16 * (1 + math.sin(now * 4 + i))
			node:setLocalPosition(storm.x, storm.y + lift, storm.z)
			node:setLocalOrientation(g_quat.rotateY(now * (8 - 1.5 * i)))
		end
	end
	for i, pickup in ipairs(field.pickups) do
		local visible = playing and not pickup.collected
		pickup.node:setVisible(visible)
		if visible then
			local position = pickup.home
			local y, angle = pickupPose(pickup, i, now)
			pickup.node:setLocalPosition(position.x, y, position.z)
			pickup.node:setLocalOrientation(g_quat.rotateY(angle))
		end
	end
	for i, models in ipairs(bumperModels) do
		local bumper = playing and field.bumpers[i] or nil
		local visible = bumper ~= nil and bumper.hits > 0
		models.round:setVisible(visible and not bumper.angle)
		models.sling:setVisible(visible and bumper.angle ~= nil)
		if visible then
			local node = bumper.angle and models.sling or models.round
			node:setLocalPosition(bumper.x, bumper.y, bumper.z)
			if bumper.angle then
				node:setLocalOrientation(g_quat.rotateY(-bumper.angle) * g_quat.rotateZ(math.atan(bumper.slope)))
			end
		end
	end
end

function M.reset(field)
	for _, pickup in ipairs(field.pickups) do
		pickup.collected = false
	end
	field.bumpers = {}
	field.storm = nil
	field.weather, field.windUntil, field.windX, field.windZ = nil, 0, 0, 0
end

function M.shotScale(player, now)
	local boost = now < (player.boostUntil or 0) and M.items[M.itemIds.boost].multiplier or 1
	return player.slow and boost * M.items[M.itemIds.slow].multiplier or boost
end

-- Only expire effects captured at release. A hit during the roll belongs to the next shot.
function M.finishShot(player)
	local effects = player.shotEffects
	if not effects then return end
	if effects.water then player.water = false end
	if effects.slow then player.slow = false end
	if effects.split then player.aimEffect = M.aim.normal end
	if effects.wild then player.wildAim = false end
	player.shotEffects = nil
end

local function aimDirection(direction, angle)
	local c, s = math.cos(angle), math.sin(angle)
	return g_vec3.new(direction.x * c - direction.z * s, 0, direction.x * s + direction.z * c)
end

function M.aimDirections(player, direction, phase)
	if player.aimEffect == M.aim.focus then
		return { direction }
	end
	local sway = math.rad(player.wildAim and 55 or 6) * math.sin(phase)
	if player.aimEffect == M.aim.split then
		local spread = math.rad(17)
		return { aimDirection(direction, sway - spread), aimDirection(direction, sway), aimDirection(direction, sway + spread) }
	end
	return { aimDirection(direction, sway) }
end

local function surface(hole, x, z)
	local hazard = hole.hazards
	local origin, catalog = hazard.origin, hazard.catalog
	local height = catalog.openHeight(hazard.course, x - origin.x, z - origin.z)
	return height and height + catalog.surfaceOffset + origin.y
end

function M.moveStorm(hole, dt, now)
	local storm = hole.powers.storm
	if not storm then return end
	if now >= storm.expires then
		hole.powers.storm = nil
		return
	end
	if now >= storm.turn then
		storm.angle = storm.angle + (math.random() - 0.5) * 2.4
		storm.turn = now + 0.65 + math.random()
	end
	local step = M.items[M.itemIds.whirlwind].speed * dt
	local x, z = storm.x + step * math.cos(storm.angle), storm.z + step * math.sin(storm.angle)
	local y = surface(hole, x, z)
	if y then
		storm.x, storm.y, storm.z = x, y, z
	else
		storm.angle = storm.angle + math.pi + math.random() - 0.5
	end
end

local function ground(hole, player, x, z)
	local height = surface(hole, x, z)
	if not height then return end
	local top = height + 0.25
	local hit, _, _, y, _, _, normalY = g_scenegraph.raycast(x, top, z, x, height - 0.25, z, player.node:id())
	if not hit or normalY < 0.9 then
		return
	end
	if hit == hole.green:id() then
		return y
	end
	for _, model in ipairs(hole.terrain) do
		if hit == model:id() then
			return y
		end
	end
end

function M.inCup(cup, x, z)
	return math.abs(x - cup.x) < 2 and math.abs(z - cup.z) < 2
end

local function freeSlot(field)
	for i = 1, M.maxBumpers do
		if not field.bumpers[i] or field.bumpers[i].hits == 0 then return i end
	end
end

local function clearSpot(hole, x, z, players, playerCount)
	if (hole.cup.x - x)^2 + (hole.cup.z - z)^2 < 9 then return false end
	for i = 1, playerCount do
		local pos = not players[i].finished and players[i].position
		if pos and (pos.x - x)^2 + (pos.z - z)^2 < 4 then return false end
	end
	return true
end

function M.targetGround(hole, player, itemId, x, z, players, playerCount, angle)
	local item = M.items[itemId]
	local cup = hole.cup
	local intoCup = item.key == "teleport" and M.inCup(cup, x, z)
	if intoCup then
		x, z = cup.x, cup.z
	elseif item.key ~= "teleport" and (cup.x - x) ^ 2 + (cup.z - z) ^ 2 < 9 then
		return nil
	end
	if item.range and (player.position.x - x) ^ 2 + (player.position.z - z) ^ 2 > item.range ^ 2 then
		return nil
	end
	local y = intoCup and cup.y or ground(hole, player, x, z)
	if not y then
		return nil
	end
	if item.key == "teleport" then
		for i = 1, playerCount do
			local other = players[i]
			local position = not other.finished and other ~= player and other.position
			if position and math.abs(position.y - y) < 1.6 and (position.x - x) ^ 2 + (position.z - z) ^ 2 < 2.25 then
				return nil
			end
		end
	elseif item.key == "bumper" or item.key == "slingshot" then
		if not freeSlot(hole.powers) or not clearSpot(hole, x, z, players, playerCount) then return nil end
		if item.key == "slingshot" then
			local dx, dz = math.cos(angle), math.sin(angle)
			local half = M.slingLength / 2
			local tip = surface(hole, x + half*dx, z + half*dz)
			if not tip then return nil end
			local slope = (tip - y) / half
			for d = -half, half do
				local px, pz = x + d*dx, z + d*dz
				local h = surface(hole, px, pz)
				if not h or math.abs(h - y - slope*d) > 0.25 or not clearSpot(hole, px, pz, players, playerCount) then
					return nil
				end
			end
			return y, false, slope
		end
	end
	return y, intoCup
end

function M.inventoryIndex(player, itemId)
	for i, id in ipairs(player.items) do
		if id == itemId then
			return i
		end
	end
end

function M.use(hole, player, itemId, x, z, target, players, playerCount, now, angle)
	local item = M.items[itemId]
	local inventoryIndex = M.inventoryIndex(player, itemId)
	if not inventoryIndex or not player.ready or not player.position or now < player.nextPower then
		return
	end
	local field = hole.powers
	if item.key == "boost" then
		player.boostUntil = now + item.duration
	elseif item.turfColors then
		if field.weather == item then return end
		M.setWeather(field, item, players, playerCount)
	elseif item.key == "focus" then
		if player.aimEffect == M.aim.focus then
			return
		end
		player.aimEffect = M.aim.focus
	elseif item.key == "scramble" then
		local opponent = players[target]
		if not opponent or target > playerCount or opponent == player or opponent.finished
			or opponent.aimEffect ~= M.aim.normal then
			return
		end
		opponent.aimEffect = M.aim.split
	elseif item.key == "wild" then
		local opponent = players[target]
		if not opponent or target > playerCount or opponent == player or opponent.finished or opponent.wildAim then
			return
		end
		opponent.wildAim = true
	elseif item.key == "water" or item.key == "slow" then
		local opponent = players[target]
		if not opponent or target > playerCount or opponent == player or opponent.finished or opponent[item.key] then
			return
		end
		opponent[item.key] = true
	elseif item.key == "tailwind" then
		local dx, dz = x - player.position.x, z - player.position.z
		local length = math.sqrt(dx * dx + dz * dz)
		if length < 0.01 then
			return
		end
		field.windX, field.windZ = item.strength * dx / length, item.strength * dz / length
		field.windUntil = now + item.duration
		-- The caster's gust goes through normal shot handling.
		for i = 1, playerCount do
			local ball = players[i]
			if ball ~= player and ball.ready and not ball.finished and not ball.shot then
				local mass = ball.node:physicsMass()
				ball.node:applyImpulse(field.windX * mass, 0, field.windZ * mass)
				ball.ready = false
			end
		end
	else
		local y, intoCup, slope = M.targetGround(hole, player, itemId, x, z, players, playerCount, angle)
		if not y then
			return
		end
		if item.key == "teleport" then
			local destination = intoCup and hole.cup - g_vec3.new(0, 0.5, 0) or g_vec3.new(x, y + 0.55, z)
			if not player.node:resetPhysicsBody(destination) then
				return
			end
			player.position, player.checkpoint, player.contacts = destination, destination, {}
			player.ready = false
		elseif item.key == "whirlwind" then
			field.storm = {x = x, y = y, z = z, angle = math.random() * 2 * math.pi,
				turn = now + 1, radius = item.radius, expires = now + item.duration}
		else
			local slot = freeSlot(field)
			local previous = field.bumpers[slot]
			if previous then
				for i = 1, playerCount do players[i].contacts[previous] = nil end
			end
			local bumper = {x = x, y = y, z = z, radius = 1.5, impulse = 18, hits = M.bumperHits}
			if item.key == "slingshot" then
				bumper.length, bumper.radius, bumper.angle, bumper.slope = M.slingLength, 0.56, angle, slope
			end
			field.bumpers[slot] = bumper
		end
	end
	table.remove(player.items, inventoryIndex)
	player.nextPower = now + 0.6
	return item.key
end

return M
