--- tests/unit/gestures/engine/config/test_manager_port_answers.lua

--- ==============================================================================
--- MODULE: Gesture Manager Port Answers
--- DESCRIPTION:
--- The manager holds its own limits when a collaborator answers oddly: with no
--- command composed nothing is launched, a log opener naming no path opens no
--- file of the manager's own making, a validator that accepts anything never
--- gets a value that is not text published, and a mode stored under a key that
--- is not text is reported rather than raising.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local SYSTEM = "gestures.engine.system_actions"
local BACKGROUND = "gestures.engine.background_commands"
local MENU = "menu.engine.manifest_menu"
local OPENERS = "diagnostics.ui.log_openers"
local COMMANDS = "core.process.engine.system_commands"

--- Runs a system action whose command composer answers `command`.
--- @return table launched The commands handed to the background runner.
local function launched_for(command)
	local launched = {}
	local system = { command_for = function() return command end }
	for key, value in pairs(require(SYSTEM)) do
		if key ~= "command_for" then system[key] = value end
	end
	local background = { run = function(text) launched[#launched + 1] = text or "nothing" end }
	Fixture.with_manager({ stubs = { [SYSTEM] = system, [BACKGROUND] = background } }, function(manager)
		helpers.assert_eq(manager.execute_action("sleep_displays", "tap_3"), true)
	end)
	return launched
end

helpers.describe("gestures: a system action with no composed command", function()
	helpers.it("launches the composed command", function()
		helpers.assert_eq(launched_for("sleep-now"), { "sleep-now" })
	end)

	helpers.it("launches nothing when none is composed", function()
		helpers.assert_eq(launched_for(nil), {})
	end)
end)

helpers.describe("gestures: a log opener that names no path", function()
	helpers.it("hands the opener an empty target, never a name of its own", function()
		local commands = { path = function(name) return "/trusted/" .. name end }
		for key, value in pairs(require(COMMANDS)) do
			if key ~= "path" then commands[key] = value end
		end
		local openers = { open_logs_folder = function(open) return open(nil) end }
		local ran, execute = {}, os.execute
		Fixture.with_manager({ stubs = { [COMMANDS] = commands, [OPENERS] = openers } }, function(manager)
			os.execute = function(command) ran[#ran + 1] = command; return 0 end
			local ok, failure = pcall(manager.execute_action, "open_logs_folder", "tap_3")
			os.execute = execute
			assert(ok, failure)
		end)
		helpers.assert_eq(ran, { "/trusted/xdg-open '' 2>/dev/null &" })
	end)
end)

helpers.describe("gestures: a stored mode under a key that is not text", function()
	helpers.it("is left unmarked while the others are read", function()
		Fixture.with_manager({}, function(manager, logs)
			local marked = {}
			manager.mark_config_reads({ gestures = { modes = { [true] = "x1", swipe_3_up = "x1" } } },
				function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			helpers.assert_eq(marked, { "gestures.modes.swipe_3_up" })
			helpers.assert_true(#logs > 0, "the other entry is reported")
		end)
	end)
end)

helpers.describe("gestures: a parameter row is text, whatever a validator accepts", function()
	local lenient = { resolve_menu_ref = function() return {} end }

	helpers.it("publishes a text value the validator accepts", function()
		Fixture.with_manager({ stubs = { [MENU] = lenient } }, function(manager)
			local update = manager.action_parameter_update("tap_3", "menu_command", "any.row")
			helpers.assert_eq(update and update.value, "any.row")
		end)
	end)

	for _, value in ipairs({ 5, true, {} }) do
		helpers.it("refuses a " .. type(value) .. " value the validator accepts", function()
			Fixture.with_manager({ stubs = { [MENU] = lenient } }, function(manager)
				helpers.assert_nil(manager.action_parameter_update("tap_3", "menu_command", value))
			end)
		end)
	end
end)
