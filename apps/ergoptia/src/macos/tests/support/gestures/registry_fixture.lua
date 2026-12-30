--- tests/support/gestures/registry_fixture.lua

--- ==============================================================================
--- MODULE: Action Registry Fixture (macOS)
--- DESCRIPTION:
--- Runs one registered action of the real registry and shows what a test needs
--- to judge it: the answer the handler gave to the dispatcher, what it asked of
--- its owner and under which parent, and every line it logged.
--- Owners the registry loads on first use are recorders the test installs; an
--- owner can also be made unavailable in each way a broken install shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.actions_fixture")

local M = {}

M.GESTURE = "tap_3"
M.KEYBOARD = "keyboard__primary_1"

-- Everything the registry loads on first use, so nothing a test installs
-- outlives it.
local LAZY = {
	"ai.engine.prediction.screen_answer", "ai.engine.prediction.selection_translation",
	"core.ui.ui.window_toggle", "diagnostics.ui.log_openers",
	"gestures.engine.action_confirm", "gestures.engine.app_switch",
	"gestures.engine.apple_shortcut_action", "gestures.engine.speech_actions",
	"gestures.engine.user_actions", "hotstrings.engine.expander",
	"hotstrings.engine.expander.control_sentinels", "hotstrings.ui.hotstring_palette", "hs.spaces",
	"keyboard.adapters.karabiner.ke_variables", "keyboard.adapters.karabiner.lease_controller",
	"keyboard.engine", "keyboard.engine.runtime.watchers", "keyboard.ui.emoji_picker",
	"menu.engine.item_ref", "menu.engine.manifest_menu", "menu.ui.init",
	"settings.engine.preferences.preferences",
	"shortcuts.engine.actions.auto_click", "shortcuts.engine.actions.ocr_capture",
	"shortcuts.engine.actions.parameter_validation", "shortcuts.engine.actions.system",
	"shortcuts.engine.tap_keys", "shortcuts.engine.workflows",
	"tap_hold.engine.one_shot_timeout",
}

--- The ways an owner can be unusable, each with how to produce it.
M.BROKEN = {
	{ name = "does not load", loader = function(name) error(name .. " is damaged", 0) end },
	{ name = "is not a module", loader = function() return true end },
	{ name = "lacks the function", loader = function() return {} end },
}

--- Replaces the loader of a module, as a broken or partial install does.
--- @param name string Module name.
--- @param loader function Receives the name, answers the module or raises.
function M.set_loader(name, loader)
	package.loaded[name] = nil
	package.preload[name] = loader
end

--- An owner whose every named function records its arguments and answers one
--- value no other owner answers.
--- @param name string Module name.
--- @param methods table Function names.
--- @return table owner { calls = { { method, n, ... } }, answers = { method = answer } }
function M.install_owner(name, methods)
	local owner = { calls = {}, answers = {} }
	for _, method in ipairs(methods) do
		local answer = { owner = name, method = method }
		owner.answers[method] = answer
		owner[method] = function(...)
			owner.calls[#owner.calls + 1] = { method = method, n = select("#", ...), ... }
			return answer
		end
	end
	package.loaded[name] = owner
	return owner
end

--- Records every line logged from now on, formatted as the file shows it.
local function record_log(logger)
	local lines = {}
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		lines[level] = {}
		logger[level] = function(_, message, ...)
			lines[level][#lines[level] + 1] = string.format(message, ...)
		end
	end
	return lines
end

--- Adds the drivers of one loaded registry.
local function add_drivers(world)
	local answered
	world.logger.callback = function(_, _, fn, ...)
		answered = table.pack(xpcall(fn, debug.traceback, ...))
		return table.unpack(answered, 1, answered.n)
	end
	--- Dispatches an action and returns what its handler answered; a handler
	--- that raises fails the test with its trace.
	function world.run(action, binding)
		answered = nil
		local dispatched = world.actions.execute_single(action, binding or M.GESTURE)
		helpers.assert_not_nil(answered, action .. " must reach its handler")
		helpers.assert_eq(answered[1], true, action .. " raised: " .. tostring(answered[2]))
		helpers.assert_eq(dispatched, true, action .. " must own its dispatch")
		return answered[2]
	end
	--- Same for one direction of an axis: the answer execute_axis gives.
	function world.axis(name, go_next) return world.actions.execute_axis(name, go_next) end
	--- The only line of a level since the last call, checked for the words a
	--- reader needs.
	function world.expect_line(level, ...)
		local lines = world.log[level]
		helpers.assert_eq(#lines, 1, "one " .. level .. " line expected, got: " .. table.concat(lines, " | "))
		for _, word in ipairs({ ... }) do helpers.assert_contains(lines[1], word) end
		lines[1] = nil
	end
	function world.expect_quiet()
		for _, level in ipairs({ "warn", "error" }) do
			helpers.assert_eq(world.log[level], {}, "nothing to report as " .. level)
		end
	end
	--- The keys pressed since the last call, « ctrl+shift:tab ».
	function world.take_keys()
		local out = {}
		for index, key in ipairs(world.calls.keys) do
			out[index] = table.concat(key.mods, "+") .. ":" .. tostring(key.key)
			world.calls.keys[index] = nil
		end
		return out
	end
end

--- Loads the registry and its recorders.
--- @param fresh function The fixture's constructor.
--- @param options table|nil Controls of actions_fixture; `state` initializes the registry.
--- @return table world
local function open(fresh, options)
	local actions, calls = fresh(options)
	local world = { actions = actions, calls = calls, logger = package.loaded["core.logger.engine.logger"] }
	world.log = record_log(world.logger)
	add_drivers(world)
	if options and options.state then actions.init(options.state) end
	return world
end

--- Registers a scenario over the real registry.
--- @param name string
--- @param body function Receives open(options) -> world.
function M.it(name, body)
	Fixture.it(name, function(fresh)
		local loaders = {}
		for key, loader in pairs(package.preload) do loaders[key] = loader end
		local ok, err = xpcall(function()
			helpers.with_stub_scope(LAZY, function()
				body(function(options) return open(fresh, options) end)
			end)
		end, debug.traceback)
		for key in pairs(package.preload) do package.preload[key] = loaders[key] end
		if not ok then error(err, 0) end
	end)
end

--- Checks that an action refuses, and says so, for each way its owner can be
--- unusable.
--- @param world table
--- @param action string
--- @param module_name string The owner.
--- @param options table|nil { skip = a name of M.BROKEN, words, answer, silent, binding }
function M.expect_refusals(world, action, module_name, options)
	options = options or {}
	for _, shape in ipairs(M.BROKEN) do
		if not options.skip or options.skip ~= shape.name then
			M.set_loader(module_name, shape.loader)
			helpers.assert_eq(world.run(action, options.binding), options.answer,
				action .. " when its owner " .. shape.name)
			if options.silent then world.expect_quiet()
			else world.expect_line("error", table.unpack(options.words or { action })) end
		end
	end
	package.preload[module_name] = nil
	package.loaded[module_name] = nil
end

return M
