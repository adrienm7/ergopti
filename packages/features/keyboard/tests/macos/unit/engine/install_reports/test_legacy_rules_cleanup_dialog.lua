--- tests/unit/keyboard/engine/install_reports/test_legacy_rules_cleanup_dialog.lua

--- ==============================================================================
--- MODULE: Legacy Karabiner Rules Cleanup Dialogs
--- DESCRIPTION:
--- Pins the question keyboard/ui/legacy_rules_cleanup.lua asks, the rules it
--- names, the sentence shown for each outcome, and the reasons it logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "legacy_rules_cleanup"
local KEY = "karabiner.legacy_cleanup."
local MODULES = {
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.timing.engine.deferred_work",
	"core.ui.engine.dialog_util",
	"keyboard.ui.legacy_rules_cleanup",
}

--- Runs a scenario over a recording dialog, scheduler and remap facade.
--- @param world table { answer, conflicts, refuses_defer, refuses_dialog, remove }.
--- @param run function fn(world, Cleanup, remap).
local function with_cleanup(world, run)
	helpers.with_fresh_modules(MODULES, function()
		local logger
		logger, world.lines = Log.new()
		world.alerts, world.deferred, world.removals = {}, {}, 0
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key end,
			format = function(key, ...) return table.concat({ key, ... }, "|") end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.alerts[#world.alerts + 1] = { ... }
			if world.refuses_dialog and #world.alerts > 1 then error("no screen", 0) end
			return world.answer or KEY .. "remove"
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
			world.deferred[#world.deferred + 1] = { delay = delay, run = fn, label = label }
			return not world.refuses_defer
		end }
		run(world, require("keyboard.ui.legacy_rules_cleanup"), {
			legacy_rule_conflicts = function()
				if world.unreadable then error("unreadable file", 0) end
				return world.conflicts
			end,
			remove_legacy_rules = function(on_done)
				world.removals = world.removals + 1
				if world.remove then world.remove(on_done) end
			end,
		})
	end)
end

--- A set of conflicts named rule 1 to rule N.
--- @param count number How many rules.
--- @return table conflicts
local function conflicts(count)
	local descriptions = {}
	for index = 1, count do descriptions[index] = "rule " .. index end
	return { count = count, descriptions = descriptions }
end





-- ===============================
-- ===============================
-- ======= 1/ The Question =======
-- ===============================
-- ===============================

helpers.describe("legacy rules cleanup: the question", function()
	helpers.it("names the rules, cut after eight with the rest counted", function()
		local eight = {}
		for index = 1, 8 do eight[index] = "• rule " .. index end
		local full = table.concat(eight, "\n")
		for _, case in ipairs({
			{ conflicts(1), "body_one|• rule 1" },
			{ conflicts(2), "body_other|2|• rule 1\n• rule 2" },
			{ conflicts(8), "body_other|8|" .. full },
			{ conflicts(9), "body_other|9|" .. full .. "\n" .. KEY .. "more|1" },
			{ conflicts(11), "body_other|11|" .. full .. "\n" .. KEY .. "more|3" },
			{ { count = 1 }, "body_one|" },
		}) do
			with_cleanup({ conflicts = case[1], answer = "common.later" }, function(world, Cleanup, remap)
				helpers.assert_true(Cleanup.open(remap))
				helpers.assert_eq(world.alerts, { { KEY .. "title", KEY .. case[2], KEY .. "remove", "common.later", "warning" } })
			end)
		end
	end)

	helpers.it("removes on the click only, and logs who asked", function()
		for call, trigger in pairs({ offer = "automatic", open = "requested" }) do
			with_cleanup({ conflicts = conflicts(3) }, function(world, Cleanup, remap)
				helpers.assert_true(Cleanup[call](remap))
				helpers.assert_eq(world.removals, 1)
				helpers.assert_eq(world.lines, { "start|" .. TAG
					.. "|Removing 3 legacy Karabiner rule(s) on the user's request (" .. trigger .. ")…" })
			end)
			with_cleanup({ conflicts = conflicts(3), answer = "common.later" }, function(world, Cleanup, remap)
				helpers.assert_true(Cleanup[call](remap), "the dialog reached the user")
				helpers.assert_eq(world.removals, 0)
				helpers.assert_eq(world.lines, { "info|" .. TAG
					.. "|Removal of 3 legacy Karabiner rule(s) postponed (" .. trigger .. ")." })
			end)
		end
	end)

	helpers.it("asks nothing without a rule to remove", function()
		for label, pending in pairs({ ["no answer"] = "x", ["no count"] = {}, ["a count as text"] = { count = "2" },
			["no rule"] = { count = 0 } }) do
			with_cleanup({ conflicts = pending }, function(world, Cleanup, remap)
				helpers.assert_eq(Cleanup.offer(remap), false, label)
				helpers.assert_eq(world.alerts, {}, label)
				helpers.assert_eq(world.lines, { "info|" .. TAG .. "|No legacy Karabiner rule to remove (automatic)." }, label)
			end)
		end
	end)

	helpers.it("asks nothing when the pending rules cannot be read", function()
		with_cleanup({ unreadable = true }, function(world, Cleanup, remap)
			helpers.assert_eq(Cleanup.open(remap), false)
			helpers.assert_eq(world.alerts, {})
			helpers.assert_eq(world.lines, { "error|" .. TAG
				.. "|The pending legacy Karabiner rules could not be read: unreadable file." })
		end)
	end)

	helpers.it("refuses a facade that cannot remove, naming what it needs", function()
		with_cleanup({}, function(world, Cleanup)
			local function noop() end
			for _, remap in ipairs({ "x", { legacy_rule_conflicts = noop }, { remove_legacy_rules = noop } }) do
				local message = Log.raised(function() Cleanup.open(remap); return nil end)
				helpers.assert_true(message:find("legacy_rules_cleanup: remap must provide legacy_rule_conflicts and "
					.. "remove_legacy_rules", 1, true) ~= nil, message)
				helpers.assert_true(message:find("test_legacy_rules_cleanup_dialog.lua:", 1, true) ~= nil,
					"the error points at the caller: " .. message)
			end
			helpers.assert_eq(world.alerts, {})
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ The Outcome =======
-- ==============================
-- ==============================

--- Answers a confirmed removal and shows its report.
--- @param settle function fn(on_done) answering the removal.
--- @param check function fn(world, message) reading the report shown.
local function with_report(settle, check)
	with_cleanup({ conflicts = conflicts(3), remove = settle }, function(world, Cleanup, remap)
		helpers.assert_true(Cleanup.open(remap))
		helpers.assert_eq(#world.alerts, 1, "no modal inside the lease callback")
		helpers.assert_eq(world.deferred[1].delay, 0)
		helpers.assert_eq(world.deferred[1].label, "legacy_rules_cleanup.report")
		world.deferred[1].run()
		helpers.assert_eq({ world.alerts[2][1], world.alerts[2][3] }, { KEY .. "title", "common.ok" })
		check(world, world.alerts[2][2])
	end)
end

helpers.describe("legacy rules cleanup: the outcome", function()
	helpers.it("says what was removed, where the backup is and whether the settings apply", function()
		for _, case in ipairs({
			{ true, { stage = "regeneration", removed_count = 3, backup_path = "/b" },
				KEY .. "removed|3|/b\n\n" .. KEY .. "applied",
				"success|" .. TAG .. "|Legacy Karabiner rules removed (3); the settings are applied." },
			{ true, { stage = "regeneration", removed_count = 1, backup_path = "/b" },
				KEY .. "removed|1|/b\n\n" .. KEY .. "applied",
				"success|" .. TAG .. "|Legacy Karabiner rules removed (1); the settings are applied." },
			{ true, { stage = "regeneration" }, KEY .. "applied",
				"success|" .. TAG .. "|Legacy Karabiner rules removed (0); the settings are applied." },
			{ false, { stage = "regeneration", removed_count = 2, backup_path = "/b", reason = "busy" },
				KEY .. "removed|2|/b\n\n" .. KEY .. "apply_failed",
				"error|" .. TAG .. "|Legacy Karabiner rules removed (2), but the regeneration failed: busy." },
		}) do
			with_report(function(on_done) on_done(case[1], case[2]) end, function(world, message)
				helpers.assert_eq(message, case[3])
				helpers.assert_eq(world.lines[2], case[4])
				helpers.assert_eq(#world.lines, 2)
			end)
		end
	end)

	helpers.it("says the removal failed and keeps the technical reason in the log", function()
		for _, case in ipairs({ { { stage = "backup", reason = "disk full" }, "disk full" }, { nil, "nil" }, { "x", "nil" } }) do
			with_report(function(on_done) on_done(false, case[1]) end, function(world, message)
				helpers.assert_eq(message, KEY .. "removal_failed")
				helpers.assert_eq(world.lines[2],
					"error|" .. TAG .. "|The legacy Karabiner rules were not removed: " .. case[2] .. ".")
			end)
		end
	end)

	helpers.it("says the removal failed when it raises", function()
		with_report(function() error("bridge gone", 0) end, function(world, message)
			helpers.assert_eq(message, KEY .. "removal_failed")
			helpers.assert_true(world.lines[2]:find("error|" .. TAG .. "|The legacy-rule removal raised: bridge gone", 1, true)
				== 1, world.lines[2])
		end)
	end)

	helpers.it("logs a report the user could not see, and answers so", function()
		local scheduled
		local function settle(on_done) scheduled = on_done(true, { stage = "regeneration" }) end
		with_cleanup({ conflicts = conflicts(1), remove = settle, refuses_dialog = true }, function(world, Cleanup, remap)
			Cleanup.open(remap)
			helpers.assert_eq(scheduled, true)
			helpers.assert_eq(#Log.level(world.lines, "error"), 0)
			world.deferred[1].run()
			helpers.assert_true(world.lines[3]:find("error|" .. TAG
				.. "|The legacy-rule cleanup result could not be shown: no screen", 1, true) == 1, world.lines[3])
		end)
		with_cleanup({ conflicts = conflicts(1), remove = settle, refuses_defer = true }, function(world, Cleanup, remap)
			Cleanup.open(remap)
			helpers.assert_eq(scheduled, false)
			helpers.assert_eq(world.lines[3], "error|" .. TAG
				.. "|The legacy-rule cleanup result could not be shown to the user.")
		end)
	end)
end)
