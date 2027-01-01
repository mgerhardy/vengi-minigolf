g_vec4 = {new = function() end}
local file = assert(io.open("putt.lua"))
local source = file:read("a")
file:close()
assert(load(source .. [==[
networkMode, peers, playerCount = "host", {7, 8, 9}, 4
round, holeIndex, holes, activeHole = {1, 2, 3}, 1, {{},{},{}}, {}
players = {}
for i = 1, 4 do players[i] = { items = {}, scores = {} } end
local bytes, messages, latest
g_net = {
	status = function() return "host" end,
	receive = function() end,
	send = function(peer, msg)
		assert(msg:match("^state ") and #msg <= 4096)
		bytes, messages, latest = bytes + #msg, messages + 1, msg
	end
}
for _, name in ipairs({"lobby","playing","scorecard"}) do
	phase, bytes, messages = name, 0, 0
	for tickIndex = 1, 400 do
		if phase == "playing" then
			playTime = tickIndex / 20
			for i = 1, 4 do players[i].position = { x = -tickIndex / (12 + i), y = 12, z = 2.8125 } end
		end
		updateNetwork(0.05)
		assert(messages >= 3)
	end
	print(name, messages, bytes)
	if phase ~= "playing" then assert(messages <= 120) end
	if phase == "playing" then
		assert(messages == 1200 and latest:find("-30.7692", 1, true))
	end
end
]==], "network"))()
