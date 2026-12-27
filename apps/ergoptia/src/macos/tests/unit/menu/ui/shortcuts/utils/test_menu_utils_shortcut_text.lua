--- tests/unit/menu/ui/shortcuts/utils/test_menu_utils_shortcut_text.lua

--- ==============================================================================
--- MODULE: Menu Shortcut Text and Prompt
--- DESCRIPTION:
--- What a menu accepts as a shortcut, how it writes it back and what the
--- shortcut prompt shows, applies and refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.menu_utils_fixture")

--- Runs one case with default stand-ins.
local function with(body, options) Fixture.run(options or {}, body) end





-- ===================================
-- ===================================
-- ======= 1/ Typed Shortcuts ========
-- ===================================
-- ===================================

helpers.describe("menu shortcut text", function()
	helpers.it("normalizes aliases, case, spacing, duplicates and order", function()
		with(function(U)
			helpers.assert_eq(U.normalize_shortcut({ " CONTROL ", "option", "Shift", "cmd", "alt", "fn" }, "  B  "),
				{ mods = { "shift", "cmd", "alt", "ctrl" }, key = "b" })
			helpers.assert_eq(U.normalize_shortcut({ "ctrl", "ctrl" }, "a"), { mods = { "ctrl" }, key = "a" })
		end)
	end)

	helpers.it("needs a key and at least one modifier", function()
		with(function(U)
			helpers.assert_nil(U.normalize_shortcut({ "cmd" }, nil))
			helpers.assert_nil(U.normalize_shortcut({ "cmd" }, 3))
			helpers.assert_nil(U.normalize_shortcut({ "cmd" }, "   "))
			helpers.assert_nil(U.normalize_shortcut({ "fn" }, "a"))
			helpers.assert_nil(U.normalize_shortcut(nil, "a"))
			helpers.assert_nil(U.normalize_shortcut("cmd", "a"))
			helpers.assert_nil(U.normalize_shortcut({}, "a", { "fn" }))
			helpers.assert_nil(U.normalize_shortcut({}, "a", "cmd"))
		end)
	end)

	helpers.it("falls back to the default modifiers only when none was given", function()
		with(function(U)
			helpers.assert_eq(U.normalize_shortcut({}, "a", { "CTRL", "Cmd", "ctrl", "fn" }),
				{ mods = { "cmd", "ctrl" }, key = "a" })
			helpers.assert_eq(U.normalize_shortcut({ "alt" }, "a", { "cmd" }), { mods = { "alt" }, key = "a" })
		end)
	end)

	helpers.it("parses a typed combination and refuses a malformed one", function()
		with(function(U)
			helpers.assert_eq(U.parse_shortcut_input(" Control + Option + Cmd + Shift + K "),
				{ mods = { "shift", "cmd", "alt", "ctrl" }, key = "k" })
			helpers.assert_eq(U.parse_shortcut_input("k", { "alt" }), { mods = { "alt" }, key = "k" })
			for _, raw in ipairs({ "", "   ", "cmd++k", "cmd+", "+k", "hyper+k", "k" }) do
				helpers.assert_nil(U.parse_shortcut_input(raw), "refused: " .. raw)
			end
			for _, raw in ipairs({ "hyper+k", "cmd+hyper+k" }) do
				helpers.assert_nil(U.parse_shortcut_input(raw, { "ctrl" }), "an unknown modifier is not dropped: " .. raw)
			end
			helpers.assert_nil(U.parse_shortcut_input(nil, { "cmd" }))
			helpers.assert_nil(U.parse_shortcut_input(12, { "cmd" }))
		end)
	end)

	helpers.it("writes a saved shortcut back as the text the prompt accepts", function()
		with(function(U)
			helpers.assert_eq(U.shortcut_to_config_string({ mods = { "ctrl", "shift" }, key = "a" }), "ctrl+shift+a")
			helpers.assert_eq(U.shortcut_to_config_string({ mods = {}, key = "a" }), "a")
			helpers.assert_eq(U.shortcut_to_config_string({ key = "a" }), "a")
			helpers.assert_eq(U.shortcut_to_config_string({ mods = { "ctrl" } }), "")
			helpers.assert_eq(U.shortcut_to_config_string({ mods = { "ctrl" }, key = 4 }), "")
			helpers.assert_eq(U.shortcut_to_config_string(nil), "")
			helpers.assert_eq(U.shortcut_to_config_string("ctrl+a"), "")
		end)
	end)
end)

helpers.describe("menu shortcut text, part 2", function()
	helpers.it("treats a damaged modifier list as no shortcut", function()
		with(function(U)
			local damaged = {
				{ [1] = "ctrl", [1.5] = "alt" }, { [1] = "ctrl", [0] = "alt" }, { [1] = "ctrl", [3] = "alt" },
				{ [1] = "ctrl", [-1] = "alt" }, { "ctrl", extra = "alt" }, { "ctrl", 2 }, "ctrl",
			}
			-- A hole balanced by a stray index: as many values as the list is long
			for _, stray in ipairs({ 1.5, 0, 5 }) do
				local mods = { "ctrl", "cmd", "shift" }
				mods[stray] = "alt"
				-- Emptied last: the list keeps its length of three around the hole
				mods[2] = nil
				damaged[#damaged + 1] = mods
			end
			damaged[#damaged + 1] = { "ctrl", nil, "shift" }
			for index, mods in ipairs(damaged) do
				local sc = { mods = mods, key = "a" }
				helpers.assert_eq(U.shortcut_to_config_string(sc), "", "case " .. index)
				helpers.assert_eq(U.shortcut_to_label(sc, "none"), "none", "case " .. index)
			end
		end)
	end)

	helpers.it("labels a shortcut in the menu order, else says there is none", function()
		with(function(U)
			local sc = { mods = { "ctrl", "cmd", "alt", "shift" }, key = "f5" }
			helpers.assert_eq(U.shortcut_to_label(sc), "Shift + Cmd + Alt + Ctrl + F5")
			helpers.assert_eq(sc.mods[1], "ctrl", "the saved order is not rewritten")
			helpers.assert_eq(U.shortcut_to_label({ key = "a" }), "A")
			helpers.assert_eq(U.shortcut_to_label({ mods = {}, key = "a" }), "A")
			for index, bad in ipairs({ false, "x", { mods = {} }, { mods = {}, key = 2 }, { mods = { "cmd" }, key = "" } }) do
				helpers.assert_eq(U.shortcut_to_label(bad), "common.none", "case " .. index)
				helpers.assert_eq(U.shortcut_to_label(bad, "Off"), "Off", "case " .. index)
			end
			helpers.assert_eq(U.shortcut_to_label(nil), "common.none")
		end)
	end)

	helpers.it("puts the action name into the translated configure title", function()
		with(function(U)
			helpers.assert_eq(U.action_parameter_title("50% more"), "Set 50% more now")
		end, { texts = { ["dialog.gestures.param_title"] = "Set {1} now" } })
		with(function(U)
			helpers.assert_eq(U.action_parameter_title("Open"), "Open: setup")
		end, { texts = { ["dialog.gestures.param_title"] = "{1}: setup" } })
		with(function(U)
			helpers.assert_eq(U.action_parameter_title("Open"), "Configure Open")
		end, { texts = { ["dialog.gestures.param_title"] = "Configure" } })
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Shortcut Prompt =========
-- ====================================
-- ====================================

--- Runs prompt_shortcut once and returns its answer, the applied calls and the observations.
local function prompted(opts, answers, extra)
	local applied, result, observed = {}, nil, nil
	if opts.on_apply == nil then
		opts.on_apply = function(mods, key) applied[#applied + 1] = { mods = mods, key = key }; return true end
	end
	local script = { text = answers or {} }
	for key, value in pairs(extra or {}) do script[key] = value end
	Fixture.run({ script = script }, function(U, seen)
		result = U.prompt_shortcut(opts)
		observed = seen
	end)
	return result, applied, observed
end

helpers.describe("menu shortcut prompt", function()
	helpers.it("shows the current shortcut and applies the typed one", function()
		local result, applied, seen = prompted({
			current_shortcut = { mods = { "cmd" }, key = "j" }, title = "Capture", message = "Type it",
		}, { { "save", "  alt+x " } })
		helpers.assert_eq(result, true)
		helpers.assert_eq(applied, { { mods = { "alt" }, key = "x" } })
		helpers.assert_eq(seen.text, { { title = "Capture", message = "Type it", prior = "cmd+j",
			ok = "button.ok", cancel = "common.cancel" } })
		helpers.assert_eq(#seen.alerts, 0)
		helpers.assert_eq(#seen.presentation, 0)
	end)

	helpers.it("uses the translated title and format hint by default, and the default modifiers", function()
		local result, applied, seen = prompted({ default_mods = { "ctrl" }, title = 3, message = 4 },
			{ { "save", "x" } })
		helpers.assert_eq(result, true)
		helpers.assert_eq(applied, { { mods = { "ctrl" }, key = "x" } })
		helpers.assert_eq(seen.text[1].title, "shortcuts.shortcut_label")
		helpers.assert_eq(seen.text[1].message, "shortcuts.shortcut_format_hint")
		helpers.assert_eq(seen.text[1].prior, "")
	end)

	helpers.it("clears the shortcut when the field is emptied", function()
		local result, applied = prompted({}, { { "save", "   " } })
		helpers.assert_eq(result, true)
		helpers.assert_eq(applied, { {} })
	end)

	helpers.it("changes nothing when canceled, failing or answered without text", function()
		for name, answer in pairs({ cancel = { "cancel", "alt+x" }, raise = { "raise" }, number = { "save", 5 } }) do
			local result, applied, seen = prompted({}, { answer })
			helpers.assert_eq(result, false, name)
			helpers.assert_eq(#applied, 0, name)
			helpers.assert_eq(#seen.alerts, 0, name)
		end
	end)

	helpers.it("explains an invalid combination", function()
		local result, applied, seen = prompted({}, { { "save", "hyper+k" } })
		helpers.assert_eq(result, false)
		helpers.assert_eq(#applied, 0)
		helpers.assert_eq(seen.alerts, { { title = "shortcut_utils.format_invalid",
			message = "shortcut_utils.format_hint", button = "button.ok" } })
	end)

	helpers.it("asks nothing without options and a callback to apply", function()
		with(function(U, seen)
			helpers.assert_eq(U.prompt_shortcut(nil), false)
			helpers.assert_eq(U.prompt_shortcut("x"), false)
			helpers.assert_eq(U.prompt_shortcut({ title = "T" }), false)
			helpers.assert_eq(U.prompt_shortcut({ on_apply = "x" }), false)
			helpers.assert_eq(#seen.text, 0)
		end)
	end)

	helpers.it("logs an update that raises or does not commit", function()
		for _, case in ipairs({
			{ apply = function() error("disk full") end, log = "Shortcut prompt update raised: " },
			{ apply = function() return "yes" end, log = "Shortcut prompt update did not commit: yes." },
		}) do
			local result, _, seen = prompted({ on_apply = case.apply }, { { "save", "cmd+k" } })
			helpers.assert_eq(result, false)
			helpers.assert_true(Fixture.logged(seen, "error", case.log), case.log)
		end
		local result, _, seen = prompted({ on_apply = function() error("disk full") end }, { { "save", "cmd+k" } })
		helpers.assert_eq(result, false)
		helpers.assert_true(Fixture.logged(seen, "error", "disk full"), "the cause is kept")
	end)
end)

helpers.describe("menu shortcut prompt, part 2", function()
	helpers.it("titles a declared prompt from its presentation receipt", function()
		local receipt = {}
		local result, _, seen = prompted({ native_presentation_id = "capture" }, { { "save", "cmd+k" } },
			{ receipt = receipt, titles = { "First title", "Current title" } })
		helpers.assert_eq(result, true)
		helpers.assert_eq(seen.presentation, { { id = "capture", kind = "dialog" } })
		helpers.assert_eq(seen.text[1].title, "Current title", "read again just before showing")
	end)

	helpers.it("asks nothing when the declared title is not available", function()
		for name, case in pairs({
			own_title = { opts = { title = "Mine" }, script = { receipt = {}, titles = { "A", "B" } } },
			no_receipt = { opts = {}, script = { titles = {} } },
			no_title = { opts = {}, script = { receipt = {}, titles = { false } } },
			retired = { opts = {}, script = { receipt = {}, titles = { "A", false } } },
		}) do
			case.opts.native_presentation_id = "capture"
			local result, applied, seen = prompted(case.opts, {}, case.script)
			helpers.assert_eq(result, false, name)
			helpers.assert_eq(#seen.text, 0, name)
			helpers.assert_eq(#applied, 0, name)
		end
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ Private Program Edits ========
-- =========================================
-- =========================================

local RESERVED = '{"version":1,"executable":"/usr/bin/reserved","arguments":[]}'
local ORDINARY = '{"version":1,"executable":"/usr/bin/ordinary","arguments":["x"]}'

--- A runner stand-in that keeps one executable for the Shortcuts route.
local NATIVE = { modules = { ["shortcuts.adapters.apple_shortcuts_native"] = {
	is_chosen_program = function(executable, arguments)
		assert(type(arguments) == "table")
		return executable == "/usr/bin/reserved"
	end,
} } }

helpers.describe("menu private program edit", function()
	helpers.it("refuses only the program the native route intercepts", function()
		with(function(U)
			helpers.assert_eq(U.program_assignment_reason(RESERVED), "platform_reason.program_runner_unavailable")
			helpers.assert_nil(U.program_assignment_reason(ORDINARY))
			helpers.assert_nil(U.program_assignment_reason("not a program"))
		end, NATIVE)
	end)

	helpers.it("refuses when the native route cannot be asked", function()
		with(function(U)
			helpers.assert_eq(U.program_assignment_reason(ORDINARY), "platform_reason.program_runner_unavailable")
		end, { modules = { ["shortcuts.adapters.apple_shortcuts_native"] = {
			is_chosen_program = function() error("unavailable") end,
		} } })
	end)

	helpers.it("commits through the session transaction only on acknowledgment", function()
		local mutation = {}
		with(function(U, seen)
			local calls = {}
			local function transaction(...) calls[#calls + 1] = { ... }; return true end
			helpers.assert_eq(U.commit_action_parameter({}, "slot", "run_program", ORDINARY, mutation, transaction), true)
			helpers.assert_eq(calls, { { "slot", "run_program", ORDINARY, mutation } })
			helpers.assert_eq(U.commit_action_parameter({}, "slot", "other", RESERVED, mutation, transaction), true,
				"only run_program is checked against the route")
			helpers.assert_eq(#seen.logs, 0)
			helpers.assert_eq(#seen.alerts, 0)
		end, NATIVE)
	end)

	helpers.it("tells the user why a reserved program is refused", function()
		with(function(U, seen)
			helpers.assert_eq(U.commit_action_parameter({}, "slot", "run_program", RESERVED, {},
				function() error("must not be committed") end), false)
			helpers.assert_eq(seen.alerts, { { title = "dialog.gestures.param_error_title",
				message = "platform_reason.program_runner_unavailable", button = "button.ok", style = "warning" } })
		end, NATIVE)
	end)

	helpers.it("records why nothing was committed", function()
		with(function(U, seen)
			helpers.assert_eq(U.commit_action_parameter({}, "slot", "a", "v", {}, nil), false)
			helpers.assert_true(Fixture.logged(seen, "error", "transaction owner is unavailable"))
		end)
		for _, transaction in ipairs({ function() return 1 end, function() error("x") end }) do
			with(function(U, seen)
				helpers.assert_eq(U.commit_action_parameter({}, "slot", "a", "v", {}, transaction), false)
				helpers.assert_true(Fixture.logged(seen, "error", "Private program edit was not acknowledged."))
			end)
		end
	end)
end)
