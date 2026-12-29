--- tests/unit/shortcuts/engine/script_control/pause_ledger/test_pause_entry_points.lua

--- ==============================================================================
--- MODULE: Script Control Pause Entry Points
--- DESCRIPTION:
--- A running driver refuses a pause when the fallback it would need is missing,
--- and names it; surfaces that offer another way are paused. Before any start,
--- only the gaps a pause really meets are warned about.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local OWNERS = {
	"mlx_dependency_bootstrap",
	"ollama_dependency_bootstrap",
	"mlx_model_maintenance",
	"ollama_model_maintenance",
	"llm_activation",
	"llm_model_switcher",
	"llm_startup",
}





-- ===================================
-- ===================================
-- ======= 1/ Scenario Helpers =======
-- ===================================
-- ===================================

--- A started driver without a remapper, its surfaces edited before the pause.
local function paused_with(edit, check)
	Desk.run(function(desk)
		desk.enabled = false
		edit(desk)
		desk.start()
		desk.forget_logs()
		desk.sc.pause_all()
		check(desk)
	end)
end

--- Whether the pause was refused for exactly this reason.
local function refused(desk, reason)
	return desk.sc.is_paused() == false and desk.logged("error",
		"Script pause transaction failed; settled state preserved: " .. reason .. ".")
end

local function owner(desk, name)
	return {
		pause = function() desk.calls[#desk.calls + 1] = name; return true end,
		resume = function() return true end,
	}
end





-- ====================================
-- ====================================
-- ======= 2/ Missing Fallbacks =======
-- ====================================
-- ====================================

helpers.describe("script control: a pause whose fallback is missing", function()
	local cases = {
		{ name = "stopping shortcuts that cannot pause their bindings",
			reason = "shortcuts.stop API unavailable",
			edit = function(desk) desk.shortcuts.pause_bindings, desk.shortcuts.stop = nil, nil end },
		{ name = "settling a cleanup debt without pause or stop",
			reason = "shortcuts.cleanup_bindings_debt API unavailable",
			edit = function(desk)
				desk.shortcuts.pause_bindings, desk.shortcuts.stop = nil, nil
				desk.state["shortcuts.is_bindings_started"] = false
				desk.state["shortcuts.has_bindings_pause_debt"] = true
			end },
		{ name = "disabling gestures that cannot be suspended",
			reason = "gestures.disable_all API unavailable",
			edit = function(desk) desk.gestures.suspend, desk.gestures.disable_all = nil, nil end },
	}
	for _, case in ipairs(cases) do
		helpers.it("refuses " .. case.name, function()
			paused_with(case.edit, function(desk)
				helpers.assert_true(refused(desk, case.reason), case.reason)
			end)
		end)
	end

	helpers.it("refuses an owner that lost its way back", function()
		Desk.run(function(desk)
			desk.enabled = false
			desk.start()
			local late = owner(desk, "late.pause")
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", late), true)
			late.resume = nil
			desk.sc.pause_all()
			helpers.assert_true(refused(desk, "llm_startup.pause has no inverse rollback or one-way contract"))
			helpers.assert_eq(desk.count("late.pause"), 0)
		end)
	end)

	helpers.it("pauses gestures that can be suspended without saying whether they are on", function()
		paused_with(function(desk) desk.gestures.is_enabled = nil end, function(desk)
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("gestures.suspend"), 1)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Before Start =======
-- ===============================
-- ===============================

helpers.describe("script control: a pause asked before any start", function()
	helpers.it("warns only about the keymap it was never given", function()
		Desk.run(function(desk)
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			local warnings = {}
			for _, record in ipairs(desk.logs) do
				if record.level == "warn" then warnings[#warnings + 1] = record.text end
			end
			helpers.assert_eq(table.concat(warnings, "\n"),
				"Pre-start pause dependency skipped: keymap.pause_processing API unavailable.\n"
				.. "Pre-start pause dependency skipped: keymap.reset_predictions API unavailable.")
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Owner Names =======
-- ==============================
-- ==============================

helpers.describe("script control: the owners the menu registers", function()
	helpers.it("accepts each known owner and pauses them in their fixed order", function()
		Desk.run(function(desk)
			desk.enabled = false
			desk.start()
			for index = #OWNERS, 1, -1 do
				helpers.assert_eq(desk.sc.register_pause_owner(OWNERS[index], owner(desk, OWNERS[index])),
					true, OWNERS[index])
			end
			desk.clear()
			desk.sc.pause_all()
			local order = {}
			for index = 1, #OWNERS do order[index] = desk.calls[index] end
			helpers.assert_eq(table.concat(order, ","), table.concat(OWNERS, ","))
		end)
	end)

	helpers.it("logs a refused registration under its own module name", function()
		Desk.run(function(desk)
			local logger = package.loaded["core.logger.engine.logger"]
			local tags, plain = {}, logger.error
			logger.error = function(tag, ...)
				tags[#tags + 1] = tag
				return plain(tag, ...)
			end
			helpers.assert_eq(desk.sc.register_pause_owner("unknown", {}), false)
			helpers.assert_eq(tags[1], "shortcuts.script_control")
		end)
	end)
end)
