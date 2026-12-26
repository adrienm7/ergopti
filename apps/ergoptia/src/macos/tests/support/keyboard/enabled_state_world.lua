--- tests/support/keyboard/enabled_state_world.lua

--- ==============================================================================
--- MODULE: Enabled State World
--- DESCRIPTION:
--- The remap bridge over the shared transaction fixture, with a recording logger
--- and recorded completion callbacks, for the tests of « Ergopti uses
--- Karabiner » and of the remap settings.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.remap_transaction_fixture")

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

local INVERSE = "settings.engine.migration.file_inverse"

-- The layer owners keep the logger of whoever loaded them first, and a test may
-- replace the file inverse, so each world loads its own.
local FRESH_MODULES = { "keyboard.engine.layers.nav_layer", "keyboard.engine.layers.scope_layer", INVERSE }

local M = {}

--- A logger that keeps every formatted line by level.
--- @return table logger
--- @return table lines { level, text } in order.
local function recording_logger()
	local lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, format, ...)
			lines[#lines + 1] = { level = level, text = string.format(format, ...) }
		end
	end
	return logger, lines
end

--- An onboarding module whose installer settles only when the test says so.
--- @return table onboarding { stop, pending, settle(ok, detail) }
function M.deferred_onboarding()
	local onboarding = { pending = {}, accepts = true }
	function onboarding.stop(on_done)
		if type(on_done) == "function" then onboarding.pending[#onboarding.pending + 1] = on_done end
		return onboarding.accepts
	end
	function onboarding.settle(ok, detail)
		local waiting = onboarding.pending
		onboarding.pending = {}
		for _, on_done in ipairs(waiting) do on_done(ok, detail) end
	end
	return onboarding
end

--- Gives a world the saves a test scripts, each with the publication receipt
--- the real settings writer returns, and an inverse the test lets through.
--- @param world table World under construction.
local function add_publication(world)
	world.inverse = { attempts = 0, settlements = 0, restores = false }
	package.loaded[INVERSE] = { settle_publication = function()
		world.inverse.settlements = world.inverse.settlements + 1
		return true
	end, restore = function(file)
		world.inverse.attempts = world.inverse.attempts + 1
		world.inverse.file = file
		return world.inverse.restores
	end }

	--- Scripts the next saves, in order; each is { saved, receipt }.
	function world.script_saves(saves)
		world.saved = {}
		world.config.save_user_config = function(state)
			local answer = assert(saves[#world.saved + 1], "one save more than the test expects")
			-- A save may carry no decision about the switch; a list holds no nil.
			world.saved[#world.saved + 1] = state.enabled == nil and "undecided" or state.enabled
			return answer[1], nil, answer[2]
		end
	end
end

--- Gives a world the input-source watcher of its bridge.
--- @param world table World under construction, its bridge not started yet.
local function add_layout_changes(world)
	local on_change
	package.loaded["keyboard.engine.runtime.watchers"].start_input_source_watcher = function(callback)
		on_change = callback
		return true
	end
	helpers.assert_eq(world.remap.init({ expand_path = function(path) return path end }), true)

	--- Changes the layout, which macOS has not settled yet.
	function world.announce_layout() on_change("French") end

	--- Changes the layout and lets it settle, during a transition that defers it.
	function world.change_layout()
		world.announce_layout()
		world.calls.timers[#world.calls.timers].callback()
		world.timers_before = #world.calls.timers
	end

	--- Counts the replays of the deferred layout change since it settled.
	function world.layout_replays() return #world.calls.timers - world.timers_before end
end

--- Loads one bridge and runs the test over it.
--- @param options table Options of remap_transaction_fixture.load_enabled_remap,
---   and `layout_changes` (true to drive the input-source watcher).
--- @param body function Receives the world.
function M.with_world(options, body)
	with_fixture(function(fixture) helpers.with_stub_scope(FRESH_MODULES, function()
		local logger, lines = recording_logger()
		package.loaded["core.logger.engine.logger"] = logger
		if options.layout_changes then options.skip_init = true end
		local remap, calls = fixture.load_enabled_remap(options)
		local world = {
			remap = remap,
			calls = calls,
			fixture = fixture,
			lease = package.loaded["keyboard.adapters.karabiner.lease_controller"],
			config = package.loaded["keyboard.engine.runtime.config"],
		}

		--- Counts the lines of one level that hold a fragment.
		function world.logged(level, fragment)
			local count = 0
			for _, line in ipairs(lines) do
				if line.level == level and line.text:find(fragment, 1, true) then count = count + 1 end
			end
			return count
		end

		add_publication(world)
		if options.layout_changes then add_layout_changes(world) end
		body(world)
	end) end)
end

--- A completion callback that keeps each answer it receives.
--- @return function on_done
--- @return table answers One packed argument list per call.
function M.recorder()
	local answers = {}
	return function(...) answers[#answers + 1] = { ... } end, answers
end

return M
