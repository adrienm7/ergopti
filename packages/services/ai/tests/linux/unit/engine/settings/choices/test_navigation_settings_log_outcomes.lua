--- tests/unit/ai/engine/settings/choices/test_navigation_settings_log_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Navigation Settings, Log And Late Answers (Linux)
--- DESCRIPTION:
--- What a stored tooltip chord says in the log, when a shipped chord is read
--- again, and what the collision frame stops asking once an owner it depends on
--- has raised or holds a chord it cannot trust.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.settings_outcome_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")
local Keys = require("settings._generated.keys").KEY

local NAME = "ai.engine.settings.navigation_settings"
local ROUTES = "settings.engine.paths"
local OUTDATED = "settings.engine.migration.outdated"
local VAL, NAV, ENABLED = Keys.LLM_NAVIGATION_VAL_MODIFIERS, Keys.LLM_NAVIGATION_NAV_MODIFIERS, Keys.LLM_ENABLED

--- The recording port with the revision and collision reads this owner needs.
local function preferences(stored)
	local port = World.preferences(stored)
	port.revision, port.batches, port.revisions_asked = 7, 0, 0
	function port.generation() return port.revision end
	function port.is_current_revision(revision)
		port.revisions_asked = port.revisions_asked + 1
		return revision == port.revision
	end
	function port.get_many()
		port.batches = port.batches + 1
		return { [VAL] = { "alt" }, [NAV] = { "ctrl" }, [ENABLED] = true }, port.source
	end
	return port
end

local case = World.cases(NAME, preferences)

--- Registers a case over shipped chords, a recorded route and a tagged log.
local function it(name, options, body)
	local shipped = { [VAL] = {}, [NAV] = {} }
	options.manifest = { default_for = function(key) return shipped[key] end }
	case(name, options, function(_, port)
		local restore, files = helpers.keep_loaded({ ROUTES }), {}
		package.loaded[ROUTES] = { config = function(file) files[#files + 1] = file; return "/fixture/" .. file end }
		local navigation, lines = Tagged.reload(NAME)
		local ok, err = pcall(body, navigation, port, { lines = lines, files = files, shipped = shipped })
		restore()
		if not ok then error(err, 0) end
	end)
end

local function stored() return { [VAL] = { "alt" }, [NAV] = { "ctrl" } } end

helpers.describe("navigation chords log", function()
	it("names each chord it stored, and a bare one", {}, function(navigation, _, world)
		navigation.set({ "shift", "ctrl" })
		navigation.set_navigation({ "alt" })
		navigation.set({})
		helpers.assert_eq(world.lines, {
			{ level = "info", tag = NAME, text = "Validation modifiers: ctrl+shift." },
			{ level = "info", tag = NAME, text = "Navigation modifiers: alt." },
			{ level = "info", tag = NAME, text = "Validation modifiers: none." },
		})
	end)

	it("reports only a shipped chord it cannot use, and reads it again after a reset", {},
		function(navigation, _, world)
			navigation.get()
			helpers.assert_eq(world.lines, {})
			world.shipped[VAL] = { "hyper" }
			helpers.assert_eq(navigation.get(), {})
			navigation._reset()
			navigation.get()
			helpers.assert_eq(world.lines, { { level = "error", tag = NAME,
				text = "Manifest default for '" .. VAL .. "' is unavailable." } })
			world.shipped[VAL] = { "shift" }
			navigation._reset()
			helpers.assert_eq(navigation.get(), { "shift" })
			world.shipped[VAL] = { "alt" }
			navigation._reset()
			helpers.assert_eq(navigation.get(), { "alt" })
		end)

	it("refuses a reload during which a damaged cache was put back", { stored = { [VAL] = { "hyper" } } },
		function(navigation)
			local sink = package.loaded[OUTDATED]
			sink.report = function()
				navigation.restore_configuration({ values = { [VAL] = { "hyper" }, [NAV] = {} }, defaults = {} })
			end
			helpers.assert_eq(navigation.reload_configuration(), false)
		end)
end)

helpers.describe("navigation chords: a frame asks nothing more once refused", function()
	it("asks the route of config.toml and of nothing else", { stored = stored() }, function(navigation, _, world)
		local frame = navigation.capture_collision_configuration()
		helpers.assert_eq(frame.path, "/fixture/config.toml")
		helpers.assert_eq(frame.current(), true)
		helpers.assert_true(#world.files > 1)
		for _, file in ipairs(world.files) do helpers.assert_eq(file, "config.toml") end
	end)

	for _, key in ipairs({ VAL, NAV }) do
		it("takes no chord from what a failed read of " .. key .. " raised", { stored = stored() },
			function(navigation, port)
				local get = port.get
				port.get = function(path)
					if path == key then error(stored()[key]) end
					return get(path)
				end
				helpers.assert_nil(navigation.capture_collision_configuration())
				helpers.assert_eq(port.batches, 0)
			end)

		it("reads no source for a cached chord of " .. key .. " with a metatable", { stored = stored() },
			function(navigation, port)
				local values = stored()
				setmetatable(values[key], {})
				navigation.restore_configuration({ values = values, defaults = {} })
				helpers.assert_nil(navigation.capture_collision_configuration())
				helpers.assert_eq(port.batches, 0)
			end)
	end

	it("checks no revision after the revision reader raised", { stored = stored() }, function(_, port)
		port.generation = function() error("unreadable") end
		local navigation = Tagged.reload(NAME)
		helpers.assert_nil(navigation.capture_collision_configuration())
		helpers.assert_eq(port.batches, 1)
		helpers.assert_eq(port.revisions_asked, 0)
	end)
end)
