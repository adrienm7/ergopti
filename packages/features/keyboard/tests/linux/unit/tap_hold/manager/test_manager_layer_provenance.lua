--- tests/unit/keyboard/tap_hold/manager/test_manager_layer_provenance.lua

--- ==============================================================================
--- MODULE: Which Layer The Tap-Hold Manager Vouches For (Linux)
--- DESCRIPTION:
--- The key reservations name the layer's keys only when the layer was read by
--- the original reader, through the original ports, and the engine still runs
--- it. The reader's own observation is answered by the test, so what the
--- manager itself checks is what refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")
local replace = World.replace

local CHORDS_OFF = "[mod_combos]\nenabled = false\n"
local PAIR = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'

--- An observation whose answers a case may change.
local function observation()
	local own = { live = true, whole = true }
	own.answer = { current = function() return own.live end, sealed = function() return own.whole end }
	return own
end

--- Runs `body` over a plain engine, or over one that joins key pairs.
local function session(paired, body)
	local own = observation()
	World.session({ config = paired and PAIR or CHORDS_OFF, observation = function() return own.answer end },
		function(s, world) body(s, world, own) end)
end

local function wrapped(target, name)
	return function()
		local original = target[name]
		return replace(target, name, function(...) return original(...) end)
	end
end

local function metatable_on(target)
	return function()
		local kept = getmetatable(target)
		setmetatable(target, {})
		return function() setmetatable(target, kept) end
	end
end

--- Another metatable that answers as the first one did.
local function same_metatable_on(target)
	return function()
		local kept = getmetatable(target)
		setmetatable(target, { __index = kept.__index })
		return function() setmetatable(target, kept) end
	end
end

--- The ports a layer is read through, each replaced in turn.
local function port_changes()
	local changes = {}
	for name, ports in pairs({
		["keyboard.engine.layers.nav_layer"] = { "load", "capture_source_observation" },
		["core.fs.engine.paths"] = { "shared_root" },
		["core.text.engine.toml_codec"] = { "decode" },
		["tap_hold.engine.engine"] = { "process", "tick", "handles", "release_all", "input_arm_state" },
		["keyboard.engine.keys.combination_engine"] = { "new" },
	}) do
		local module = package.loaded[name]
		changes[#changes + 1] = { name, function() return replace(package.loaded, name, module and setmetatable({}, { __index = module })) end }
		for _, port in ipairs(ports) do changes[#changes + 1] = { name .. " " .. port, wrapped(module, port) } end
	end
	for _, name in ipairs({ "keyboard.engine.layers.nav_layer", "tap_hold.engine.engine" }) do
		changes[#changes + 1] = { name .. " metatable", metatable_on(package.loaded[name]) }
	end
	return changes
end

local function reading_cases()
	helpers.it("observes a layer only when every port it is read through is the original", function()
		session(false, function(s, world)
			helpers.assert_eq({ world.observed, world.layer_loads[1].boot }, { 1, true })
			assert(s.manager.reload())
			helpers.assert_eq({ world.observed, world.layer_loads[2].boot }, { 2, false })
			for _, change in ipairs(port_changes()) do
				local seen, loads = world.observed, #world.layer_loads
				local restore = change[2]()
				s.manager.reload()
				restore()
				helpers.assert_eq({ world.observed - seen, #world.layer_loads - loads }, { 0, 1 }, change[1])
			end
			assert(s.manager.reload())
			helpers.assert_true(s.manager.capture_collision_inventory() ~= nil)
		end)
	end)

	helpers.it("observes no layer whose reader was replaced while the shared folder was looked up", function()
		local Paths = require("core.fs.engine.paths")
		local lookups, at, change = 0, nil, nil
		local root = Paths.shared_root
		Paths.shared_root = function()
			local answer = root()
			lookups = lookups + 1
			if lookups == at then change() end
			return answer
		end
		local ok, why = pcall(session, false, function(s, world)
			local Layer = package.loaded["keyboard.engine.layers.nav_layer"]
			local original, foreign = Layer.load, 0
			-- Several readers look the folder up. The layer's lookup is the last one
			-- before the layer is loaded: a first reload counts them.
			Layer.load = function(options)
				at = lookups
				return original(options)
			end
			lookups = 0
			assert(s.manager.reload())
			lookups, Layer.load = 0, original
			change = function()
				Layer.load = function(options)
					foreign, Layer.load = foreign + 1, original
					return original(options)
				end
			end
			local seen = world.observed
			local reloaded = s.manager.reload()
			at = nil
			helpers.assert_eq({ reloaded, foreign, world.observed - seen }, { true, 1, 0 })
			helpers.assert_nil(s.manager.capture_collision_inventory())
		end)
		Paths.shared_root = root
		if not ok then error(why, 0) end
	end)
end

local function observed_cases()
	helpers.it("reserves keys only while the observation it kept is whole", function()
		for _, paired in ipairs({ false, true }) do
			session(paired, function(s, world, own)
				local manager = s.manager
				local function reserves() return manager.capture_collision_inventory() ~= nil end
				helpers.assert_eq(world.pair ~= nil, paired, "one engine alone, or one that joins pairs")
				helpers.assert_eq(reserves(), true)
				for name, change in pairs({
					sealed = function() own.whole = false; return function() own.whole = true end end,
					["sealed port"] = function() return replace(own.answer, "sealed", function() return true end) end,
					["current port"] = function() return replace(own.answer, "current", function() return true end) end,
					metatable = metatable_on(own.answer),
					["reader's port"] = wrapped(package.loaded["keyboard.engine.layers.nav_layer"], "load"),
				}) do
					local restore = change()
					local seen = reserves()
					restore()
					helpers.assert_eq({ name, seen }, { name, false })
					helpers.assert_eq(reserves(), true, "after " .. name)
				end
			end)
		end
	end)

	helpers.it("reserves nothing without an observation", function()
		for _, answer in ipairs({ { nil }, { "unread" } }) do
			World.session({ config = CHORDS_OFF, observation = function() return answer[1] end }, function(s)
				helpers.assert_nil(s.manager.capture_collision_inventory())
			end)
		end
	end)

	helpers.it("reserves nothing over an engine that is not the one it built", function()
		for _, paired in ipairs({ false, true }) do
			session(paired, function(s, world)
				local manager, engine = s.manager, s.engine
				local base = paired and world.pair.base or engine
				local function reserves() return manager.capture_collision_inventory() ~= nil end
				local changes = {
					{ "engine metatable", metatable_on(engine) },
					{ "a copy of the engine metatable", same_metatable_on(engine) },
					{ "a copy of the base metatable", same_metatable_on(base) },
					{ "engine index", function() return replace(getmetatable(engine), "__index", function() end) end },
					{ "base metatable", metatable_on(base) },
					{ "base index", function() return replace(getmetatable(base), "__index", function() end) end },
					{ "base layer", function() return replace(base, "nav_layer", {}) end },
				}
				if paired then
					changes[#changes + 1] = { "its own layer", function() return replace(engine, "nav_layer", {}) end }
				end
				for _, change in ipairs(changes) do
					local restore = change[2]()
					local ok, seen = pcall(reserves)
					restore()
					helpers.assert_eq({ change[1], ok, seen }, { change[1], true, false })
					helpers.assert_eq(reserves(), true, "after " .. change[1])
				end
			end)
		end
	end)

	helpers.it("reserves nothing once a snapshot without an engine is in force", function()
		session(false, function(s)
			local manager = s.manager
			local snapshot = manager.configuration_snapshot()
			helpers.assert_eq(manager.restore_configuration({ loaded = snapshot.loaded, one_shot = snapshot.one_shot,
				combinations = snapshot.combinations }), true)
			helpers.assert_nil(manager.capture_collision_inventory())
			helpers.assert_eq(manager.is_active(), false)
			helpers.assert_eq(manager.restore_configuration(snapshot), true)
			helpers.assert_true(manager.capture_collision_inventory() ~= nil)
		end)
	end)
end

local function idle_cases()
	helpers.it("reserves a layer's keys only over an engine at rest", function()
		local own = observation()
		World.session({ config = CHORDS_OFF, nav_fixture = true, observation = function() return own.answer end }, function(s)
			local manager, engine = s.manager, s.engine
			local function reserves() return manager.capture_collision_inventory() ~= nil end
			helpers.assert_eq(reserves(), true)
			for name, change in pairs({
				["a table that answers for itself"] = metatable_on(engine.native_keys),
				["no table"] = function() return replace(engine, "native_keys", nil) end,
				["an armed Shift without its deadline"] = function()
					assert(engine:arm_one_shot(0, function() return true end))
					engine.one_shot_until = nil
					return function() assert(engine:clear_input_arm()) end
				end,
			}) do
				local restore = change()
				local ok, seen = pcall(reserves)
				restore()
				helpers.assert_eq({ name, ok, seen }, { name, true, false })
				helpers.assert_eq(reserves(), true, "after " .. name)
			end
		end)
	end)

	helpers.it("reserves nothing over an engine whose metatable is gone", function()
		local own = observation()
		World.session({ config = CHORDS_OFF, observation = function() return own.answer end, before_manager = function(_, world)
			world.engine = function(new, options)
				return setmetatable(new(options), { __index = package.loaded["tap_hold.engine.engine"] })
			end
		end }, function(s)
			helpers.assert_true(s.manager.capture_collision_inventory() ~= nil)
			setmetatable(s.engine, nil)
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(s.manager.capture_collision_inventory())
			setmetatable(s.engine, { __index = package.loaded["tap_hold.engine.engine"] })
		end)
	end)

	helpers.it("reserves no layer key under an engine that joins pairs", function()
		local own = observation()
		World.session({ config = PAIR, nav_fixture = true, observation = function() return own.answer end }, function(s, world)
			helpers.assert_true(world.pair ~= nil and next(s.manager.nav_layer()) ~= nil, "pairs over a bound layer")
			helpers.assert_nil(s.manager.capture_collision_inventory())
		end)
	end)

	helpers.it("has nothing to wait for when the layer is empty", function()
		session(false, function(s)
			s.engine.native_keys[30] = true
			helpers.assert_true(s.manager.capture_collision_inventory() ~= nil)
		end)
	end)
end

helpers.describe("tap-hold manager: the layer it reads (manager-layer-provenance)", reading_cases)
helpers.describe("tap-hold manager: the layer it vouches for (manager-layer-provenance)", observed_cases)
helpers.describe("tap-hold manager: the engine under that layer (manager-layer-provenance)", idle_cases)
