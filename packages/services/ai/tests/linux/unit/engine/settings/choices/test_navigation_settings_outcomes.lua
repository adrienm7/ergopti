--- tests/unit/ai/engine/settings/choices/test_navigation_settings_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Navigation Settings Outcomes (Linux)
--- DESCRIPTION:
--- Drives the tooltip chord owner over recording preference, route, writer,
--- codec and manifest ports: chord normalization and matching, persistence, and
--- every guard of the collision configuration frame.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings._generated.keys").KEY

local NAME = "ai.engine.settings.navigation_settings"
local VAL, NAV = Keys.LLM_NAVIGATION_VAL_MODIFIERS, Keys.LLM_NAVIGATION_NAV_MODIFIERS
local ENABLED = Keys.LLM_ENABLED
local PREFERENCES, ROUTES = "ai.engine.preferences", "settings.engine.paths"
local WRITER, CODEC = "core.text.engine.toml_codec.writer", "core.text.engine.toml_codec"
local MANIFEST = "menu.engine.manifest_reader"

local function preferences(stored)
	local port = { stored = stored or {}, sets = {}, accept = true, revision = 7, content = "bytes", status = "ok",
		enabled = false, reads = 0 }
	function port.get(key) port.reads = port.reads + 1; return port.stored[key] end
	function port.set(key, value) port.sets[#port.sets + 1] = { key, value }; return port.accept end
	function port.get_many(paths)
		port.asked = paths
		if port.during_get_many then port.during_get_many() end
		if port.answer then return port.answer() end
		local values = {}
		for _, key in ipairs(paths) do values[key] = port.stored[key] end
		values[ENABLED] = port.enabled
		return values, { status = port.status, content = port.content }
	end
	function port.generation() return port.revision end
	function port.is_current_revision(revision) return revision == port.revision end
	function port.mark_config_read(document, key, mark, accepts)
		if document[key] ~= nil and accepts(document[key]) then mark(key) end
	end
	return port
end

--- Loads a fresh owner; every dependency it captures at load time is a double.
local function with(options, body)
	local outdated, logger = "settings.engine.migration.outdated", "core.logger.engine.shim"
	local names = { NAME, outdated, logger, PREFERENCES, ROUTES, WRITER, CODEC, MANIFEST }
	local previous, preload = {}, package.preload[PREFERENCES]
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local world = { reports = {}, errors = {}, path = "/fixture/config.toml", defaults = { [VAL] = {}, [NAV] = {} } }
	world.port = preferences(options.stored)
	world.routes = { config = function(file)
		if world.during_route then world.during_route() end
		world.file_name = file
		return world.path
	end }
	world.writer = { read_classified = function() return "", "ok" end }
	world.codec = { decode = function() return {} end }
	world.manifest = { calls = 0, default_for = function(key)
		world.manifest.calls = world.manifest.calls + 1
		local value = world.defaults[key]
		if value == nil then error("no default") end
		return value
	end }
	package.loaded[outdated] = { REFUSED = "refused",
		report = function(key, detail) world.reports[#world.reports + 1] = { key, detail } end }
	package.loaded[logger] = setmetatable({ error = function(_, message) world.errors[#world.errors + 1] = message end },
		{ __index = function() return function() end end })
	package.loaded[PREFERENCES] = world.port
	package.loaded[ROUTES], package.loaded[WRITER] = world.routes, world.writer
	package.loaded[CODEC], package.loaded[MANIFEST] = world.codec, world.manifest
	if options.before_load then options.before_load(world) end
	if options.no_storage then
		package.loaded[PREFERENCES] = nil
		package.preload[PREFERENCES] = function() error("no storage") end
	end
	package.loaded[NAME] = nil
	local ok, err = xpcall(function()
		local navigation = require(NAME)
		world.module = navigation
		body(navigation, world.port, world)
	end, debug.traceback)
	package.preload[PREFERENCES] = preload
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

local function it(name, options, body)
	helpers.it(name, function() with(options, body) end)
end

helpers.describe("navigation chords: reads and writes", function()
	it("orders a stored chord and serves it from the cache", { stored = { [VAL] = { "cmd", "shift", "alt", "ctrl" } } },
		function(navigation, port)
			helpers.assert_eq(navigation.get(), { "ctrl", "alt", "shift", "cmd" })
			local reads = port.reads
			navigation.get()[1] = "changed"
			helpers.assert_eq(navigation.get(), { "ctrl", "alt", "shift", "cmd" })
			helpers.assert_eq(port.reads, reads)
		end)

	it("keeps the two chords apart", { stored = { [VAL] = { "alt" }, [NAV] = { "ctrl" } } }, function(navigation)
		helpers.assert_eq(navigation.get(), { "alt" })
		helpers.assert_eq(navigation.get_navigation(), { "ctrl" })
		helpers.assert_eq(navigation.matches({ alt = true }), true)
		helpers.assert_eq(navigation.matches_navigation({ alt = true }), false)
		helpers.assert_eq(navigation.matches_navigation({ ctrl = true }), true)
	end)

	it("answers the shipped chord and reports each refused stored value", {}, function(navigation, port, world)
		world.defaults[VAL] = { "alt" }
		helpers.assert_eq(navigation.get(), { "alt" })
		helpers.assert_eq(#world.reports, 0)
		for _, value in ipairs({ { "hyper" }, { "alt", "alt" }, { [2] = "alt" }, { "alt", x = "ctrl" }, { [1.5] = "alt" },
			{ [0] = "alt" }, "alt" }) do
			navigation._reset()
			port.stored[VAL] = value
			world.reports = {}
			helpers.assert_eq(navigation.get(), { "alt" })
			helpers.assert_eq(world.reports, { { VAL, "refused" } })
		end
	end)

	it("refuses a chord with a hole behind its length", {}, function(navigation, port)
		for _, key in ipairs({ "extra", 5, 1.5, 0 }) do
			local value = { nil, "alt" }
			value[key] = "ctrl"
			helpers.assert_eq(#value, 2, "fixture: a border past the hole")
			helpers.assert_eq(navigation.set(value), false, tostring(key))
		end
		helpers.assert_eq(#port.sets, 0)
	end)

	it("persists a normalized copy and publishes it", {}, function(navigation, port)
		helpers.assert_eq(navigation.set({ "shift", "ctrl" }), true)
		helpers.assert_eq(navigation.set_navigation({ "alt" }), true)
		helpers.assert_eq(port.sets, { { VAL, { "ctrl", "shift" } }, { NAV, { "alt" } } })
		helpers.assert_eq(navigation.get(), { "ctrl", "shift" })
		helpers.assert_eq(navigation.get_navigation(), { "alt" })
	end)

	it("keeps the live chord when a write is refused or invalid", {}, function(navigation, port)
		port.accept = "yes"
		helpers.assert_eq(navigation.set({ "alt" }), false)
		helpers.assert_eq(navigation.get(), {})
		port.accept = true
		helpers.assert_eq(navigation.set({ "hyper" }), false)
		helpers.assert_eq(#port.sets, 1)
	end)

	it("reports no chord and writes nothing without a shipped default", {}, function(navigation, port, world)
		world.defaults[VAL] = nil
		helpers.assert_eq(navigation.get(), {})
		helpers.assert_eq(navigation.set({ "alt" }), false)
		helpers.assert_eq(#port.sets, 0)
		helpers.assert_true(world.errors[1]:find("Manifest default", 1, true) ~= nil)
		helpers.assert_eq(navigation.reload_configuration(), true, "an absent chord still reads as bare keys")
	end)

	it("serves shipped chords and refuses writes without storage", { no_storage = true }, function(navigation)
		helpers.assert_eq(navigation.get(), {})
		helpers.assert_eq(navigation.set({ "alt" }), false)
	end)
end)

helpers.describe("navigation chords: reads and writes (2)", function()
	it("requires exactly the chord's modifiers and never AltGr", {}, function(navigation)
		navigation.set({ "cmd", "shift" })
		helpers.assert_eq(navigation.matches({ meta = true, shift = true }), true)
		for _, held in ipairs({ { meta = true }, { shift = true }, { cmd = true, shift = true },
			{ meta = true, shift = true, alt = true }, { meta = true, shift = true, ctrl = true },
			{ meta = true, shift = true, altgr = true } }) do
			helpers.assert_eq(navigation.matches(held), false)
		end
		navigation.set({})
		helpers.assert_eq(navigation.matches(nil), true)
		helpers.assert_eq(navigation.matches({ shift = true }), false)
		navigation.set({ "ctrl", "alt" })
		helpers.assert_eq(navigation.matches({ ctrl = true, alt = true }), true)
		helpers.assert_eq(navigation.matches({ ctrl = true }), false)
		helpers.assert_eq(navigation.matches({ alt = true }), false)
	end)

	it("offers the chord catalogue", {}, function(navigation)
		helpers.assert_eq(navigation.options(), { {}, { "alt" }, { "ctrl" }, { "shift" }, { "cmd" },
			{ "ctrl", "alt" }, { "ctrl", "shift" }, { "alt", "shift" }, { "shift", "cmd" } })
	end)

	it("marks only acceptable chords", {}, function(navigation)
		local marked = {}
		navigation.mark_config_reads({ [VAL] = { "alt" }, [NAV] = { "hyper" } }, function(key) marked[key] = true end)
		helpers.assert_eq(marked, { [VAL] = true })
	end)

	it("reloads, restores and resets the resolved chords", { stored = { [VAL] = { "alt" }, [NAV] = { "ctrl" } } },
		function(navigation, port)
			navigation.get(); navigation.get_navigation()
			local snapshot = navigation.configuration_snapshot()
			port.stored = { [VAL] = { "shift" }, [NAV] = { "cmd" } }
			helpers.assert_eq(navigation.reload_configuration(), true)
			helpers.assert_eq(navigation.get(), { "shift" })
			helpers.assert_eq(navigation.get_navigation(), { "cmd" })
			helpers.assert_eq(navigation.restore_configuration(snapshot), true)
			helpers.assert_eq(navigation.get(), { "alt" })
			helpers.assert_eq(navigation.get_navigation(), { "ctrl" })
			navigation._reset()
			helpers.assert_eq(navigation.get(), { "shift" })
		end)

	it("restores the captured shipped chords", {}, function(navigation, _, world)
		world.defaults = { [VAL] = { "alt" }, [NAV] = { "ctrl" } }
		navigation.get(); navigation.get_navigation()
		local snapshot = navigation.configuration_snapshot()
		world.defaults = { [VAL] = { "shift" }, [NAV] = { "cmd" } }
		navigation.restore_configuration(snapshot)
		local calls = world.manifest.calls
		navigation.reload_configuration()
		helpers.assert_eq(navigation.get(), { "alt" })
		helpers.assert_eq(navigation.get_navigation(), { "ctrl" })
		helpers.assert_eq(world.manifest.calls, calls, "restored defaults are not resolved again")
	end)
end)

local STORED = { [VAL] = { "alt" }, [NAV] = { "ctrl" } }
local function stored() return { [VAL] = { "alt" }, [NAV] = { "ctrl" } } end

local REFUSALS = {
	["a source that could not be read"] = function(_, port) port.status = "error" end,
	["a source without its bytes"] = function(_, port) port.content = nil end,
	["a missing enable switch"] = function(_, port) port.enabled = nil end,
	["a source that is not a table"] = function(_, port)
		port.answer = function() return { [ENABLED] = true, [VAL] = { "alt" }, [NAV] = { "ctrl" } }, "ok" end
	end,
	["values that are not a table"] = function(_, port)
		port.answer = function() return nil, { status = "absent" } end
	end,
	["a stored validation chord the cache does not hold"] = function(navigation, port)
		navigation.get()
		port.stored[VAL] = { "shift" }
	end,
	["a stored navigation chord the cache does not hold"] = function(navigation, port)
		navigation.get_navigation()
		port.stored[NAV] = { "ctrl", "shift" }
	end,
	["a cached validation chord edited in place"] = function(navigation)
		navigation.restore_configuration({ values = { [VAL] = { "alt", "ctrl" }, [NAV] = { "ctrl" } }, defaults = {} })
	end,
	["a cached chord with a metatable"] = function(navigation)
		navigation.restore_configuration({ values = { [VAL] = setmetatable({ "alt" }, {}), [NAV] = { "ctrl" } },
			defaults = {} })
	end,
	["an unresolvable route revision"] = function(_, port) port.generation = nil end,
	["a metatable on the owner"] = function(navigation) setmetatable(navigation, {}) end,
	["a replaced reader"] = function(navigation) navigation.get = function() return {} end end,
	["a replaced navigation reader"] = function(navigation) navigation.get_navigation = function() return {} end end,
	["a replaced matcher"] = function(navigation) navigation.matches = function() return true end end,
	["a replaced navigation matcher"] = function(navigation) navigation.matches_navigation = function() return true end end,
	["a replaced capture"] = function(navigation)
		local original = navigation.capture_collision_configuration
		navigation.capture_collision_configuration = function() return original() end
		return original
	end,
	["a reloaded owner"] = function() package.loaded[NAME] = {} end,
	["a replaced preference module"] = function() package.loaded[PREFERENCES] = preferences() end,
	["a replaced preference reader"] = function(_, port) port.get_many = function() end end,
	["a replaced revision check"] = function(_, port) port.is_current_revision = function() return true end end,
	["a replaced route module"] = function(_, _, world) package.loaded[ROUTES] = { config = world.routes.config } end,
	["a replaced route"] = function(_, _, world) world.routes.config = function() return world.path end end,
	["a replaced writer module"] = function(_, _, world)
		package.loaded[WRITER] = { read_classified = world.writer.read_classified }
	end,
	["a replaced source reader"] = function(_, _, world) world.writer.read_classified = function() end end,
	["a replaced manifest module"] = function(_, _, world)
		package.loaded[MANIFEST] = { default_for = world.manifest.default_for }
	end,
	["a replaced manifest reader"] = function(_, _, world) world.manifest.default_for = function() return {} end end,
	["a replaced codec module"] = function(_, _, world) package.loaded[CODEC] = { decode = world.codec.decode } end,
	["a replaced decoder"] = function(_, _, world) world.codec.decode = function() return {} end end,
	["a preference owner that changes during the read"] = function(_, port)
		port.during_get_many = function() port.revision = port.revision + 1 end
	end,
	["a port replaced during the read"] = function(_, port, world)
		port.during_get_many = function() world.codec.decode = function() end end
	end,
}
local EXPIRIES = {
	["a chord write"] = function(navigation) navigation.set({ "shift" }) end,
	["a reset"] = function(navigation) navigation._reset(); navigation.get(); navigation.get_navigation() end,
	["a reload"] = function(navigation) navigation.reload_configuration() end,
	["a restore"] = function(navigation) navigation.restore_configuration(navigation.configuration_snapshot()) end,
	["a new preference revision"] = function(_, port) port.revision = port.revision + 1 end,
	["a replaced port"] = function(_, _, world) world.codec.decode = function() end end,
}

helpers.describe("navigation chords: collision configuration frame", function()
	it("captures the configured chords with their source and route", { stored = stored() }, function(navigation, port, world)
		port.enabled = true
		local frame = navigation.capture_collision_configuration()
		helpers.assert_eq(frame.path, world.path)
		helpers.assert_eq(world.file_name, "config.toml")
		helpers.assert_eq(frame.content, "bytes")
		helpers.assert_eq(frame.status, "ok")
		helpers.assert_eq(frame.enabled, true)
		helpers.assert_eq(frame.validation, STORED[VAL])
		helpers.assert_eq(frame.navigation, STORED[NAV])
		helpers.assert_eq(port.asked, { VAL, NAV, ENABLED })
		helpers.assert_eq(frame.current(), true)
		helpers.assert_eq(frame.sealed(), true)
		frame.validation[1] = "changed"
		helpers.assert_eq(navigation.get(), { "alt" })
	end)

	it("captures shipped chords from an absent file", {}, function(navigation, port, world)
		world.defaults[VAL] = { "alt" }
		port.status, port.content = "absent", nil
		local frame = navigation.capture_collision_configuration()
		helpers.assert_eq(frame.validation, { "alt" })
		helpers.assert_eq(frame.status, "absent")
		helpers.assert_eq(frame.current(), true)
	end)

	for name, damage in pairs(REFUSALS) do
		it("is refused for " .. name, { stored = stored() }, function(navigation, port, world)
			local capture = damage(navigation, port, world) or navigation.capture_collision_configuration
			helpers.assert_nil(capture())
		end)
	end

	for name, remove in pairs({
		["batch reader"] = function(world) world.port.get_many = nil end,
		["revision check"] = function(world) world.port.is_current_revision = nil end,
		["revision reader"] = function(world) world.port.generation = nil end,
		["route"] = function(world) world.routes.config = nil end,
		["source reader"] = function(world) world.writer.read_classified = nil end,
		["decoder"] = function(world) world.codec.decode = nil end,
		["manifest reader"] = function(world) world.manifest.default_for = nil end,
	}) do
		it("is refused without a " .. name .. " at load", { stored = stored(), before_load = remove },
			function(navigation)
				helpers.assert_nil(navigation.capture_collision_configuration())
			end)
	end

	for name, change in pairs(EXPIRIES) do
		it("expires after " .. name, { stored = stored() }, function(navigation, port, world)
			local frame = navigation.capture_collision_configuration()
			change(navigation, port, world)
			helpers.assert_eq(frame.sealed(), false)
			helpers.assert_eq(frame.current(), false)
		end)
	end
end)

helpers.describe("navigation chords: collision configuration frame (2)", function()
	for name, change in pairs({
		["other bytes"] = function(port) port.content = "other" end,
		["another status"] = function(port) port.status = "absent" end,
		["a moved route"] = function(_, world) world.path = "/elsewhere/config.toml" end,
		["an unreadable source"] = function(port) port.during_get_many = function() error("gone") end end,
		["a source that is not a table"] = function(port) port.during_get_many = function() error({}) end end,
		["a route that moves during the check"] = function(port, world)
			port.during_get_many = function() world.path = "/elsewhere/config.toml" end
		end,
		["a revision that moves during the check"] = function(port)
			port.during_get_many = function() port.revision = port.revision + 1 end
		end,
	}) do
		it("is no longer current with " .. name, { stored = stored() }, function(navigation, port, world)
			local frame = navigation.capture_collision_configuration()
			change(port, world)
			helpers.assert_eq(frame.current(), false)
		end)
	end
end)

local function cached(navigation, validation, held)
	navigation.restore_configuration({ values = { [VAL] = validation, [NAV] = held or { "ctrl" } }, defaults = {} })
end

helpers.describe("navigation chords: defensive cache checks", function()
	it("refuses a hole that no extra key balances", {}, function(navigation, port)
		helpers.assert_eq(#{ nil, "alt" }, 2, "fixture: a border past the hole")
		helpers.assert_eq(navigation.set({ nil, "alt" }), false)
		helpers.assert_eq(#port.sets, 0)
	end)

	for name, case in pairs({
		["an unknown modifier"] = { { "hyper" }, { "hyper" } },
		["an unordered chord"] = { { "alt", "ctrl" }, { "ctrl", "alt" } },
		["one modifier more than the stored chord"] = { { "ctrl", "alt" }, { "ctrl" } },
	}) do
		it("captures nothing from a cache holding " .. name, { stored = stored() }, function(navigation, port)
			port.stored[VAL] = case[2]
			cached(navigation, case[1])
			helpers.assert_nil(navigation.capture_collision_configuration())
		end)
	end

	it("captures nothing once a shipped chord stops being readable", {}, function(navigation, _, world)
		navigation.get(); navigation.get_navigation()
		world.defaults[VAL] = "alt"
		helpers.assert_nil(navigation.capture_collision_configuration())
	end)

	it("reads nothing through a replaced port", { stored = stored() }, function(navigation, port, world)
		package.loaded[ROUTES] = {}
		helpers.assert_nil(navigation.capture_collision_configuration())
		helpers.assert_nil(world.file_name)
		helpers.assert_nil(port.asked)
	end)

	it("expires a frame on a write of the same chord and reads no source afterwards", { stored = stored() },
		function(navigation, port)
			local frame = navigation.capture_collision_configuration()
			helpers.assert_eq(navigation.set({ "alt" }), true)
			helpers.assert_eq(frame.sealed(), false)
			port.asked = nil
			helpers.assert_eq(frame.current(), false)
			helpers.assert_nil(port.asked)
		end)

	it("does not read the source for a moved route", { stored = stored() }, function(navigation, port, world)
		local frame = navigation.capture_collision_configuration()
		world.path, port.asked = "/elsewhere/config.toml", nil
		helpers.assert_eq(frame.current(), false)
		helpers.assert_nil(port.asked)
	end)
end)
