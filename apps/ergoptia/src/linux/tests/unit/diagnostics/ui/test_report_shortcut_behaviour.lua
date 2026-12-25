--- tests/unit/diagnostics/ui/test_report_shortcut_behaviour.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut Behaviour (Linux)
--- DESCRIPTION:
--- Each modifier bit at its boundary, the flag-table form, the once-built
--- handler and the repeat delay it reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local function with_shortcut(body)
	local world = { presses = 0, built = 0, reports = 0 }
	Doubles.with({
		["diagnostics.engine.report_shortcut"] = { new = function(ports)
			world.built = world.built + 1
			world.ports = ports
			return function() world.presses = world.presses + 1 end
		end },
		["core.timing.engine.timings"] = { ms = function(section, key)
			world.timing = { section, key }
			return 1234
		end },
		["core.logger.engine.monotonic"] = { now_ms = function() return 77 end },
		["diagnostics.ui.healthcheck.report"] = { report_bug = function() world.reports = world.reports + 1 end },
	}, { "diagnostics.ui.report_shortcut" }, function()
		body(require("diagnostics.ui.report_shortcut"), world)
	end)
end

helpers.describe("bug report shortcut keys behaviour", function()
	helpers.it("takes Ctrl+Shift with r or R and refuses one bit more or one less", function()
		with_shortcut(function(Shortcut, world)
			local function press(keyval, state) return Shortcut.on_key_press({ keyval = keyval, state = state }) end
			for _, state in ipairs({ 5, 7, 4 + 1 + 16, 4 + 1 + 64 * 0 + 32 }) do
				helpers.assert_eq(press(0x72, state), true, "state " .. state)
				helpers.assert_eq(press(0x52, state), true)
			end
			helpers.assert_eq(world.presses, 8)
			for _, state in ipairs({ 0, 1, 4, 3, 6, 5 + 8, 5 + 0x4000000 }) do
				helpers.assert_eq(press(0x72, state), false, "state " .. state)
			end
			for _, keyval in ipairs({ 0x71, 0x73, 0x51, 0x53 }) do
				helpers.assert_eq(press(keyval, 5), false, "keyval " .. keyval)
			end
			helpers.assert_eq(world.presses, 8, "a refused key never presses")
		end)
	end)

	helpers.it("reads an LGI flag table, a false flag being absent", function()
		with_shortcut(function(Shortcut)
			local function press(state) return Shortcut.on_key_press({ keyval = 0x72, state = state }) end
			helpers.assert_eq(press({ CONTROL_MASK = true, SHIFT_MASK = true }), true)
			helpers.assert_eq(press({ CONTROL_MASK = 4, SHIFT_MASK = 1, MOD1_MASK = false, SUPER_MASK = false }), true)
			helpers.assert_eq(press({ CONTROL_MASK = false, SHIFT_MASK = true }), false)
			helpers.assert_eq(press({ CONTROL_MASK = true, SHIFT_MASK = false }), false)
			helpers.assert_eq(press({ CONTROL_MASK = true, SHIFT_MASK = true, SUPER_MASK = true }), false)
			helpers.assert_eq(press({ CONTROL_MASK = true, SHIFT_MASK = true, MOD1_MASK = true }), false)
			helpers.assert_eq(press(nil), false)
			helpers.assert_eq(press("5"), false)
		end)
	end)

	helpers.it("builds its handler once, on the declared delay, reporting a bug", function()
		with_shortcut(function(Shortcut, world)
			helpers.assert_eq(world.built, 0, "nothing is built before the first chord")
			Shortcut.on_key_press({ keyval = 0x72, state = 5 })
			Shortcut.on_key_press({ keyval = 0x72, state = 5 })
			helpers.assert_eq(world.built, 1)
			helpers.assert_eq(world.timing, { "ui", "bug_report_shortcut_repeat_ms" })
			helpers.assert_eq(world.ports.repeat_ms, 1234)
			helpers.assert_eq(world.ports.now(), 77)
			world.ports.report()
			helpers.assert_eq(world.reports, 1)
		end)
	end)
end)
