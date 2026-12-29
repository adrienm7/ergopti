--- tests/unit/shortcuts/engine/sequences/test_sequences_adapter_modifiers.lua

--- ==============================================================================
--- MODULE: Lone modifier taps and released pairs (macOS)
--- DESCRIPTION:
--- Which physical keys count as a lone tap of which role, which keys a tap-hold
--- claims, and which third modifier spoils two keys let go together.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.sequences.sequences_adapter_world")

local ROLES = {
	{ 56, "shift", "shift", "left_shift" }, { 60, "shift", "shift", "right_shift" },
	{ 55, "primary", "cmd", "left_command" }, { 54, "primary", "cmd", "right_command" },
	{ 59, "secondary", "ctrl", "left_control" }, { 62, "secondary", "ctrl", nil },
	{ 58, "alt", "alt", "left_option" },
}

local function double(role)
	return '[shortcuts.sequences]\n"double-' .. role .. '" = "select_line"\n'
end

--- Taps one modifier twice and reports what ran.
local function twice(code, role, flag, setup)
	local ran
	World.run(double(role), function(w)
		w.tap(code, flag, 1000)
		w.tap(code, flag, 1150)
		w.advance(3000)
		ran = w.executed
	end, setup)
	return ran
end

helpers.describe("lone modifier taps", function()
	helpers.it("(sequences-roles) counts each physical key for its role", function()
		for _, row in ipairs(ROLES) do
			helpers.assert_eq(twice(row[1], row[2], row[3]), { "select_line@sequence__double-" .. row[2] }, "code " .. row[1])
		end
	end)

	helpers.it("(sequences-roles) never counts Right Option, which types characters", function()
		helpers.assert_eq(twice(61, "alt", "alt"), {})
	end)

	helpers.it("(sequences-roles) leaves a key alone once its tap-hold claims the tap", function()
		for _, row in ipairs(ROLES) do
			local id = row[4]
			if id then
				helpers.assert_eq(twice(row[1], row[2], row[3], function(w) w.claims[id] = true end), {}, id)
			end
		end
	end)

	helpers.it("(sequences-roles) counts the tap when the keyboard module cannot say", function()
		for _, setup in ipairs({
			function(w) w.keyboard = { get_enabled = function() return true end } end,
			function(w) w.keyboard.claims_tap = function() error("not ready") end end,
			function(w) w.keyboard.claims_tap = function() return "yes" end end,
			function(w) w.keyboard = false end,
		}) do
			helpers.assert_eq(twice(56, "shift", "shift", setup), { "select_line@sequence__double-shift" })
		end
	end)

	helpers.it("(sequences-roles) asks the module loaded under its init name first", function()
		local ran = twice(56, "shift", "shift", function()
			package.loaded["keyboard.engine.init"] = { claims_tap = function() return true end }
		end)
		helpers.assert_eq(ran, {})
	end)

	helpers.it("(sequences-roles) uses the hold delay for a strict tap-hold", function()
		World.run('[tap_holds]\nlone_modifier_tap_max_ms = 0\n' .. double("shift"), function(w)
			w.tap(56, "shift", 1000)
			w.tap(56, "shift", 1150)
			w.advance(3000)
			helpers.assert_eq(w.executed, { "select_line@sequence__double-shift" })
		end)
	end)

	helpers.it("(sequences-roles) reports nothing without a running adapter", function()
		World.run(double("shift"), function(w)
			w.sequences.stop()
			w.tap(56, "shift", 1000)
			w.sequences.on_pointer()
			helpers.assert_eq(w.down(8, { cmd = true }), false)
			helpers.assert_eq(w.executed, {})
		end)
	end)
end)

helpers.describe("two modifiers let go together", function()
	local PAIR = '[shortcuts.sequences]\nrelease-left_ctrl-left_shift = "select_line"\n'
	local FLAG = { [61] = "alt", [58] = "alt", [55] = "cmd", [54] = "cmd", [62] = "ctrl", [60] = "shift" }

	helpers.it("(sequences-release) runs for the two keys alone", function()
		World.run(PAIR, function(w)
			w.release_pair(59, 56, 1000)
			w.advance(2000)
			helpers.assert_eq(w.executed, { "select_line@sequence__release-left_ctrl-left_shift" })
		end)
	end)

	helpers.it("(sequences-release) does nothing with any third modifier under them", function()
		for code, flag in pairs(FLAG) do
			World.run(PAIR, function(w)
				w.release_pair(59, 56, 1000, function()
					w.flags(code, { ctrl = true, shift = true, [flag] = true }, 1020)
					w.flags(code, { ctrl = true, shift = true }, 1040)
				end)
				w.advance(2000)
				helpers.assert_eq(w.executed, {}, "code " .. code)
			end)
		end
	end)

	helpers.it("(sequences-release) reads a second edge of a held key as its release", function()
		World.run('[shortcuts.sequences]\nrelease-left_shift-right_shift = "select_line"\n', function(w)
			w.flags(56, { shift = true }, 1000)
			w.flags(60, { shift = true }, 1010)
			w.flags(60, { shift = true }, 1030)
			w.flags(56, {}, 1050)
			w.advance(2000)
			helpers.assert_eq(w.executed, { "select_line@sequence__release-left_shift-right_shift" })
		end)
	end)
end)
