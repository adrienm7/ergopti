--- _shared/tests/lua/shortcuts/sequence_display_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Display Contract
--- DESCRIPTION:
--- The words a user reads for a step, a typed path, a trigger and a which-key
--- line, with the modifier names of each keyboard. macOS and Linux register it.
--- ==============================================================================

local TEXTS = {
	["shortcut_sequences.editor.released"] = "{keys} released",
	["shortcut_sequences.editor.times"] = "{keys} x{n}",
	["shortcut_sequences.hint_line"] = "{key}: {label}",
}

local function translate(key) return TEXTS[key] or ("<" .. key .. ">") end

--- The raised message of a call made from this file.
local function failure(helpers, fn)
	local ok, message = pcall(function()
		local result = fn()
		return result
	end)
	helpers.assert_eq(ok, false)
	return message
end

--- Steps and paths.
local function step_cases(helpers, Display)
	helpers.describe("shortcut sequence display: the steps", function()
		helpers.it("(sequence-display) a key reads as its sign, its capital or its name", function()
			helpers.assert_eq(Display.step("linux", "period", translate), ".")
			helpers.assert_eq(Display.step("linux", "a", translate), "A")
			helpers.assert_eq(Display.step("linux", "7", translate), "7")
			helpers.assert_eq(Display.step("linux", "enter", translate), "<key_name.enter>")
			helpers.assert_eq(Display.step("linux", "escape", translate), "<key_name.escape>")
		end)

		helpers.it("(sequence-display) a chord and a lone modifier read with the keyboard's names", function()
			local shift = Display.step("linux", "shift", translate)
			local primary = Display.step("linux", "primary", translate)
			helpers.assert_true(shift:match("^<.+>$") ~= nil, shift)
			helpers.assert_true(primary ~= shift)
			helpers.assert_eq(Display.step("linux", "primary_k", translate), primary .. " + K")
			helpers.assert_eq(Display.step("linux", "primary_shift_period", translate),
				primary .. " + " .. shift .. " + .")
			helpers.assert_true(Display.step("macos", "primary", translate) ~= primary)
		end)

		helpers.it("(sequence-display) the leader token reads as the leader's keys, or as unset", function()
			local chord = Display.step("linux", "primary_k", translate)
			helpers.assert_eq(Display.step("linux", "leader", translate, "primary_k"), chord)
			helpers.assert_eq(Display.step("linux", "leader", translate), "<shortcut_sequences.leader_unset>")
			helpers.assert_eq(Display.path("linux", { "leader", "s" }, translate, "primary_k"), chord .. ", S")
		end)

		helpers.it("(sequence-display) a step it cannot name is refused at the caller", function()
			local unknown = failure(helpers, function() return Display.step("linux", "nope_k", translate) end)
			helpers.assert_true(unknown:match("sequence_display_contract%.lua:%d+: sequence display: unknown step nope_k")
				~= nil, unknown)
			local absent = failure(helpers, function() return Display.step("linux", "secondary_k", translate) end)
			helpers.assert_true(absent:match(
				"sequence_display_contract%.lua:%d+: sequence display: secondary_k has no linux keys$") ~= nil, absent)
		end)
	end)
end

--- Triggers, placeholders and which-key lines.
local function line_cases(helpers, Display)
	helpers.describe("shortcut sequence display: triggers and which-key lines", function()
		helpers.it("(sequence-display) a sequence, a repeated tap and a release read differently", function()
			local ctrl = Display.step("linux", "primary", translate)
			local shift = Display.step("linux", "shift", translate)
			helpers.assert_eq(Display.trigger("linux", "seq-primary_k-s", translate), ctrl .. " + K, S")
			helpers.assert_eq(Display.trigger("linux", "seq-leader-s", translate, "primary_k"), ctrl .. " + K, S")
			helpers.assert_eq(Display.trigger("linux", "tap3-shift", translate), shift .. " x3")
			local released = Display.trigger("linux", "release-left_ctrl-left_shift", translate)
			helpers.assert_true(released:match("^<.+> %+ <.+> released$") ~= nil, released)
		end)

		helpers.it("(sequence-display) an unreadable trigger is refused at the caller", function()
			local message = failure(helpers, function() return Display.trigger("linux", "nope-shift", translate) end)
			helpers.assert_true(message:match("sequence_display_contract%.lua:%d+: sequence display: unknown kind nope$")
				~= nil, message)
		end)

		helpers.it("(sequence-display) a placeholder without a value is refused by name", function()
			helpers.assert_eq(Display.fill("{a} and {b_2}", { a = "1", b_2 = "2" }), "1 and 2")
			local ok, message = pcall(Display.fill, "{a}", {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "sequence display: no value for {a}")
		end)

		helpers.it("(sequence-display) a which-key line names its action or its group", function()
			local function label(action) return "do " .. action end
			helpers.assert_eq(Display.hint_line("linux", { step = "s", action = "save", group = "Files" },
				translate, label), "S: do save")
			helpers.assert_eq(Display.hint_line("linux", { step = "w", group = "Windows" }, translate, label),
				"W: Windows")
			helpers.assert_eq(Display.hint_line("linux", { step = "t" }, translate, label),
				"T: <shortcut_sequences.group_unnamed>")
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Display table The shared display module.
return function(helpers, Display)
	step_cases(helpers, Display)
	line_cases(helpers, Display)
end
