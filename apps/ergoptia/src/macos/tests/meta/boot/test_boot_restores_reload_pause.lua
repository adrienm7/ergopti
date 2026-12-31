--- tests/meta/boot/test_boot_restores_reload_pause.lua

--- ==============================================================================
--- MODULE: The boot restores the pause a reload carried (reload-pause)
--- DESCRIPTION:
--- The hand-over is proven on its own in tests/unit/core/lifecycle/engine/reload.
--- Root boot cannot be loaded headlessly to its end, so this guard runs the
--- statement init.lua ends its boot with, over a double of the hand-over.
--- ==============================================================================

local helpers = require("tests.helpers")

local HANDOFF = "pause_handoff.restore"

--- Returns init.lua with line comments removed.
local function init_code()
	local source = helpers.read_driver_unit("local function abort_pre_runtime_boot")
	helpers.assert_true(type(source) == "string" and source ~= "", "root init.lua must be readable")
	return (source:gsub("%-%-[^\n]*", ""))
end

helpers.describe("root boot: the pause a reload carried (reload-pause)", function()
	local code = init_code()
	local at = code:find(HANDOFF, 1, true)

	helpers.it("is restored once, after the boot completed and its deploy was requested", function()
		helpers.assert_not_nil(at, "init.lua must restore the carried pause")
		helpers.assert_nil(code:find(HANDOFF, at + 1, true), "one boot restores it once")
		local deploy = code:find("Karabiner async deploy", 1, true)
		local complete = code:find("Boot.complete()", 1, true)
		helpers.assert_not_nil(deploy)
		helpers.assert_not_nil(complete)
		helpers.assert_true(complete < deploy and deploy < at)
	end)

	helpers.it("holds the chords of that pause before anything reads a chord", function()
		local held = assert(code:find("pcall(pause_handoff.hold_chords, shortcuts)", 1, true), "init.lua must hold the carried chords")
		for _, reader in ipairs({ "shortcuts.start_script_control(", "karabiner.set_script_chords_source(", "menu.start(" }) do
			helpers.assert_true(held < assert(code:find(reader, 1, true), reader), reader)
		end
		helpers.assert_true(held < at)
	end)

	helpers.it("hands script control over, and a failure never stops the boot", function()
		local from = assert(code:sub(1, at):match("^.*()\ndo\n"), "the statement is its own block")
		local to = assert(code:find("\nend\n", at, true))
		local controller, received, errors = {}, nil, {}
		local restore = function(value) received = value; return false end
		local env = {
			xpcall = xpcall, debug = debug, tostring = tostring, shortcuts = controller, LOG = "init",
			pause_handoff = { restore = function(...) return restore(...) end },
			Logger = { error = function(_, message, detail) errors[#errors + 1] = message:format(detail) end },
		}
		local block = assert(load(code:sub(from, to + 4), "@init.lua", "t", env))
		block()
		helpers.assert_true(received == controller)
		helpers.assert_eq(#errors, 0, "no carried pause is no failure")
		restore = function() error("store lost") end
		block()
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "store lost")
	end)
end)
