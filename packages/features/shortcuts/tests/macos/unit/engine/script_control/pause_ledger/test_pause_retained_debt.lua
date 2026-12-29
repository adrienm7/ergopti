--- tests/unit/shortcuts/engine/script_control/pause_ledger/test_pause_retained_debt.lua

--- ==============================================================================
--- MODULE: Script Control Retained Pause Debt
--- DESCRIPTION:
--- A surface that could not be restored after a failed pause stays owed: the
--- next pause stops it exactly once, in order, next to every other surface, and
--- its refusals are all named.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")





-- ===================================
-- ===================================
-- ======= 1/ Scenario Helpers =======
-- ===================================
-- ===================================

--- A started driver without a remapper, so a pause settles in one call.
local function local_driver(scenario)
	Desk.run(function(desk)
		desk.enabled = false
		desk.start()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end)
end

--- The position of the first call of this name among those recorded.
local function position(desk, name)
	for index, call in ipairs(desk.calls) do
		if call == name then return index end
	end
	return nil
end

--- The reason logged for the last failed transition.
local function failure(desk)
	for index = #desk.logs, 1, -1 do
		local text = desk.logs[index].text
		local reason = text:match("settled state preserved: (.*)%.$")
		if reason then return reason end
	end
	return nil
end





-- ===============================
-- ===============================
-- ======= 2/ Failure Text =======
-- ===============================
-- ===============================

helpers.describe("script control: what a failed pause says", function()
	helpers.it("names no rollback failure when everything was restored", function()
		local_driver(function(desk)
			desk.fail["gestures.suspend"] = "false"
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(failure(desk), "gestures.suspend returned false: gestures.suspend refused")
		end)
	end)

	helpers.it("lists every surface still owed by a failed resume", function()
		local_driver(function(desk)
			desk.sc.pause_all()
			desk.fail = {
				["gestures.resume"] = "false",
				["keymap.pause"] = "false",
				["shortcuts.pause_bindings"] = "false",
			}
			helpers.assert_eq(desk.sc.resume_all(), false)
			desk.forget_logs()
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_true(desk.logged("error", "retained resume rollback debt: "
				.. "keymap.resume_processing retained rollback returned false: keymap.pause refused; "
				.. "shortcuts.resume_bindings retained rollback returned false: shortcuts.pause_bindings refused"))
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Owed Surfaces =======
-- ================================
-- ================================

helpers.describe("script control: the pause that follows an owed restoration", function()
	helpers.it("stops an owed surface once", function()
		local_driver(function(desk)
			desk.fail = { ["keystats.close"] = "false", ["gestures.resume"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.fail = {}
			desk.clear()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("gestures.suspend"), 1)
			helpers.assert_eq(desk.count("keymap.pause"), 1)
		end)
	end)

	helpers.it("keeps every other surface when the owed one is no longer running", function()
		local_driver(function(desk)
			desk.fail = { ["onboarding.stop"] = "throw", ["menubar.resume"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.fail = {}
			desk.state["wpm_menubar.is_running"] = false
			desk.clear()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			for _, name in ipairs({ "keymap.pause", "shortcuts.pause_bindings", "gestures.suspend",
				"widget.stop", "onboarding.stop", "keymap.reset_for_pause", "capsword.end",
				"keystats.close", "tooltip.hide", "menubar.stop" }) do
				helpers.assert_eq(desk.count(name), 1, name)
			end
			helpers.assert_eq(position(desk, "menubar.stop") > position(desk, "tooltip.hide"), true)
		end)
	end)

	helpers.it("keeps the order of the surfaces owed by two failures", function()
		local_driver(function(desk)
			desk.fail = { ["onboarding.stop"] = "throw", ["menubar.resume"] = "false", ["widget.resume"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.fail = { ["onboarding.stop"] = "throw", ["menubar.resume"] = "false" }
			desk.state["wpm_widget.is_running"] = false
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.fail = {}
			desk.state["wpm_menubar.is_running"] = false
			desk.clear()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_true(position(desk, "menubar.stop") < position(desk, "widget.stop"),
				"the menu bar counter was owed first")
		end)
	end)
end)

helpers.describe("script control: a shortcut layer owed to a surface that changed", function()
	helpers.it("does not add a cleanup beside an owed pause of the bindings", function()
		local_driver(function(desk)
			desk.fail = { ["gestures.suspend"] = "false", ["shortcuts.resume_bindings"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.fail = {}
			-- Callable but no longer a plain function: only the owed pause may call it.
			desk.shortcuts.pause_bindings = setmetatable({}, { __call = desk.shortcuts.pause_bindings })
			desk.state["shortcuts.is_bindings_started"] = false
			desk.state["shortcuts.has_bindings_pause_debt"] = true
			desk.clear()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("shortcuts.pause_bindings"), 1)
			helpers.assert_eq(desk.count("shortcuts.stop"), 0)
		end)
	end)

	helpers.it("does not add a cleanup beside an owed stop of the shortcuts", function()
		local_driver(function(desk)
			desk.shortcuts.pause_bindings = nil
			desk.fail = { ["gestures.suspend"] = "false", ["shortcuts.start"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.fail = {}
			desk.state["shortcuts.is_bindings_started"] = false
			desk.state["shortcuts.has_bindings_pause_debt"] = true
			desk.clear()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("shortcuts.stop"), 1)
		end)
	end)

	helpers.it("settles a native cleanup debt with stop when the bindings cannot be paused", function()
		for _, entry in ipairs({ "nothing", "not callable" }) do
			local_driver(function(desk)
				desk.shortcuts.pause_bindings = entry == "not callable" and true or nil
				desk.state["shortcuts.is_bindings_started"] = false
				desk.state["shortcuts.has_bindings_pause_debt"] = true
				desk.sc.pause_all()
				helpers.assert_eq(desk.sc.is_paused(), true, entry)
				helpers.assert_eq(desk.count("shortcuts.stop"), 1, entry)
			end)
		end
	end)
end)
