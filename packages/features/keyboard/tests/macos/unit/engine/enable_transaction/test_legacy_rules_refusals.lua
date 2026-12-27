--- tests/unit/keyboard/engine/enable_transaction/test_legacy_rules_refusals.lua

--- ==============================================================================
--- MODULE: Legacy Karabiner Rules, When Their Removal Cannot Proceed
--- DESCRIPTION:
--- The rules an older release left block every deploy until the user has them
--- removed. An offer that cannot be shown stays reachable from the menu, one that
--- a restart or a resolved conflict made pointless is dropped, and a removal that
--- fails says at which stage, keeps the rules pending and answers once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- The deploy the merge refuses for one set of rules.
--- @param rules table List of { profile, rule, description }.
local function refused_by(rules)
	local refusal = { kind = "legacy_conflicts", count = #rules, descriptions = {}, conflicts = {} }
	for index, rule in ipairs(rules) do
		refusal.descriptions[index] = rule[3]
		refusal.conflicts[index] = { profile_index = rule[1], rule_index = rule[2], description = rule[3] }
	end
	return function() return false, "merge failed", 1, refusal end
end

local CAPS_WORD = refused_by({ { 1, 1, "CapsWord" } })

--- Loads a bridge whose deploys are refused, with a presenter unless told not to.
--- @param options table World options, and `silent` to register no presenter.
--- @param body function Receives the world and `refuse`, which regenerates over a refusal.
local function with_refusals(options, body)
	World.with_world(options, function(world)
		world.shown = 0
		if not options.silent then
			world.remap.set_legacy_cleanup_presenter(function()
				world.shown = world.shown + 1
				if options.broken_dialog then error("no window") end
				return true
			end)
		end
		body(world, function(deploy)
			world.calls.lease_phase = "prepared"
			world.calls.deploy_override = deploy
			world.remap.regenerate()
		end)
	end)
end

--- The offers scheduled: every one-shot timer without a delay.
local function offers(world)
	local found = {}
	for _, timer in ipairs(world.calls.first_run_timers) do
		if timer.delay == 0 then found[#found + 1] = timer end
	end
	return found
end

helpers.describe("the offer to remove legacy Karabiner rules", function()
	helpers.it("is made once per set of rules, and a set is its places as much as its names", function()
		with_refusals({}, function(world, refuse)
			local sets = {
				{ { 1, 1, "CapsWord" } },
				{ { 2, 1, "CapsWord" } },
				{ { 1, 2, "CapsWord" } },
				{ { 1, 1, "Layer" } },
				{ { 1, 1, "CapsWord" }, { 1, 2, "Layer" } },
				{ { 1, 1, "CapsWord1:2:Layer" } },
			}
			for round = 1, 2 do
				for index, rules in ipairs(sets) do
					refuse(refused_by(rules))
					local waiting = offers(world)[#offers(world)]
					if round == 1 then
						waiting.callback()
						helpers.assert_eq(world.shown, index)
					end
				end
			end
			helpers.assert_eq(#offers(world), #sets)
			helpers.assert_eq(world.shown, #sets)
			helpers.assert_eq(world.logged("error", "cleanup dialog raised"), 0)
		end)
	end)

	helpers.it("is dropped when the rules pending by then were already offered", function()
		with_refusals({}, function(world, refuse)
			refuse(CAPS_WORD)
			offers(world)[1].callback()
			refuse(refused_by({ { 1, 1, "Layer" } }))
			refuse(CAPS_WORD)
			offers(world)[2].callback()
			helpers.assert_eq(world.shown, 1)
		end)
	end)

	helpers.it("shows the newest rules once when two refusals come before the dialog", function()
		with_refusals({}, function(world, refuse)
			refuse(CAPS_WORD)
			refuse(refused_by({ { 1, 1, "CapsWord" }, { 1, 2, "Layer" } }))
			helpers.assert_eq(#offers(world), 1)
			offers(world)[1].callback()
			offers(world)[1].callback()
			helpers.assert_eq(world.shown, 1)
			helpers.assert_eq(world.logged("warn", "2 untagged legacy rule(s)"), 1)
			refuse(refused_by({ { 1, 1, "CapsWord" }, { 1, 2, "Layer" } }))
			helpers.assert_eq(#offers(world), 1, "the newest set was the one offered")
			refuse(CAPS_WORD)
			helpers.assert_eq(#offers(world), 2, "the older one never was")
		end)
	end)
end)

helpers.describe("the offer to remove legacy rules, with no dialog to show it", function()
	helpers.it("without a dialog, names the menu and may still be made later", function()
		with_refusals({ silent = true }, function(world, refuse)
			refuse(CAPS_WORD)
			offers(world)[1].callback()
			helpers.assert_eq(world.logged("warn", "No legacy-rule cleanup dialog is registered"), 1)
			helpers.assert_type(world.remap.legacy_rule_conflicts(), "table")
			refuse(CAPS_WORD)
			helpers.assert_eq(#offers(world), 2)
		end)
	end)

	helpers.it("with a dialog that raises, names the error and is not made again", function()
		with_refusals({ broken_dialog = true }, function(world, refuse)
			refuse(CAPS_WORD)
			offers(world)[1].callback()
			helpers.assert_eq(world.shown, 1)
			helpers.assert_eq(world.logged("error", "no window"), 1)
			refuse(CAPS_WORD)
			helpers.assert_eq(#offers(world), 1)
		end)
	end)

	helpers.it("is dropped once the bridge stops", function()
		with_refusals({}, function(world, refuse)
			refuse(CAPS_WORD)
			world.remap.revoke("quit")
			helpers.assert_nil(world.remap.legacy_rule_conflicts())
			offers(world)[1].callback()
			helpers.assert_eq(world.shown, 0)
		end)
	end)
end)

helpers.describe("the offer to remove legacy rules, with no timer to make it", function()
	helpers.it("that no timer takes is reported, its timer released, and made at the next refusal", function()
		-- The first timer belongs to the first-run wizard, the second to the offer.
		for index, outcome in ipairs({ false, "nil", "throw" }) do
			local options = { first_run_timer_after_results = { true, outcome, true } }
			with_refusals(options, function(world, refuse)
				local scheduler, cancelled = package.loaded["core.events.timer_scheduler"], {}
				local cancel = scheduler.cancel
				scheduler.cancel = function(timer) cancelled[#cancelled + 1] = timer or "nothing"; return cancel(timer) end
				refuse(CAPS_WORD)
				helpers.assert_eq(#cancelled, outcome == "throw" and 0 or 1, "only a timer handed over is released")
				local reason = outcome == "throw" and "synthetic first-run timer acquisition failure"
					or "timer-not-committed"
				helpers.assert_eq(world.logged("error", "could not be scheduled"), 1, "case " .. index)
				helpers.assert_eq(world.logged("error", reason), 1, "case " .. index)
				helpers.assert_eq(world.calls.timer_cancel_attempts, outcome == false and 1 or 0)
				helpers.assert_eq(world.logged("warn", "did not cancel"), 0)
				refuse(CAPS_WORD)
				offers(world)[#offers(world)].callback()
				helpers.assert_eq(world.shown, 1, "case " .. index)
			end)
		end
	end)

	helpers.it("releases nothing when no timer was handed over at all", function()
		with_refusals({}, function(world, refuse)
			local scheduler, released = package.loaded["core.events.timer_scheduler"], 0
			scheduler.after = function() return nil, false end
			scheduler.cancel = function() released = released + 1; return true end
			refuse(CAPS_WORD)
			helpers.assert_eq(released, 0)
			helpers.assert_eq(world.logged("error", "timer-not-committed"), 1)
		end)
	end)

	helpers.it("says so when the timer it could not use does not go away", function()
		for _, outcome in ipairs({ false, "throw" }) do
			local options = { first_run_timer_after_results = { true, false },
				first_run_timer_cancel_results = { outcome } }
			with_refusals(options, function(world, refuse)
				refuse(CAPS_WORD)
				helpers.assert_eq(world.logged("warn", "did not cancel"), 1)
				offers(world)[1].callback()
				helpers.assert_eq(world.shown, 0, "the timer left behind shows nothing")
			end)
		end
	end)

	helpers.it("has one dialog, and only a function can be one", function()
		with_refusals({}, function(world)
			helpers.assert_eq(world.remap.set_legacy_cleanup_presenter(function() return true end), false)
			helpers.assert_eq(world.logged("error", "presenter is already registered"), 1)
			local ok, err = pcall(function() world.remap.set_legacy_cleanup_presenter("dialog") end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "present must be a function")
			helpers.assert_contains(tostring(err), "test_legacy_rules_refusals.lua", "the caller is blamed")
		end)
	end)
end)

helpers.describe("the pending legacy rules", function()
	helpers.it("are a copy the caller may change", function()
		with_refusals({}, function(world, refuse)
			helpers.assert_nil(world.remap.legacy_rule_conflicts())
			refuse(refused_by({ { 1, 1, "CapsWord" }, { 1, 2, "Layer" } }))
			local pending = world.remap.legacy_rule_conflicts()
			helpers.assert_eq(pending, { count = 2, descriptions = { "CapsWord", "Layer" } })
			pending.descriptions[1] = "changed"
			helpers.assert_eq(world.remap.legacy_rule_conflicts().descriptions, { "CapsWord", "Layer" })
		end)
	end)
end)

helpers.describe("removing the legacy rules", function()
	--- Asks for the removal and asserts it was refused with one answer.
	local function assert_not_removed(world, reason)
		local on_done, answers = World.recorder()
		local deploys = world.calls.deploy
		helpers.assert_eq(world.remap.remove_legacy_rules(on_done), false, reason)
		helpers.assert_eq(answers, { { false, { stage = "removal", reason = reason, removed_count = 0 } } })
		helpers.assert_eq(world.calls.deploy, deploys, reason)
	end

	helpers.it("is refused before the bridge starts, with none pending, and after a stop", function()
		with_refusals({ skip_init = true }, function(world)
			assert_not_removed(world, "not-initialized")
			helpers.assert_eq(world.logged("error", "'remove_legacy_rules' called before M.init()"), 1)
			world.remap.remove_legacy_rules(function() error("broken menu row") end)
			helpers.assert_eq(world.logged("error", "remove legacy rules callback failed"), 1)
		end)
		with_refusals({}, function(world, refuse)
			assert_not_removed(world, "no-legacy-rules-pending")
			helpers.assert_eq(world.logged("warn", "No legacy Karabiner rule is pending"), 1)
			refuse(CAPS_WORD)
			world.remap.revoke("quit")
			assert_not_removed(world, "no-legacy-rules-pending")
			helpers.assert_eq(world.calls.legacy_removals, {})
		end)
	end)

	helpers.it("keeps them pending when the removal fails", function()
		with_refusals({}, function(world, refuse)
			refuse(CAPS_WORD)
			world.calls.legacy_removal_result = { false, "source changed", 3 }
			assert_not_removed(world, "source changed")
			world.calls.legacy_removal_result = { nil }
			assert_not_removed(world, "nil")
			package.loaded["keyboard.adapters.runtime.managed_rule_removal"].remove_legacy_rules = function()
				error("json reader lost")
			end
			assert_not_removed(world, "legacy-removal-raised")
			helpers.assert_eq(world.logged("error", "json reader lost"), 1)
			helpers.assert_type(world.remap.legacy_rule_conflicts(), "table")
		end)
	end)

	helpers.it("reports the regeneration that follows, whether it works or not", function()
		with_refusals({}, function(world, refuse)
			refuse(CAPS_WORD)
			world.calls.legacy_removal_result = { true, "removed", nil, "/backup/k.json" }
			world.calls.deploy_override = nil
			world.calls.fail_deploy = true
			local on_done, answers = World.recorder()
			helpers.assert_eq(world.remap.remove_legacy_rules(on_done), true, "the rules are gone all the same")
			helpers.assert_eq(answers, { { false, { stage = "regeneration", reason = "deploy-failed",
				removed_count = 0, backup_path = "/backup/k.json" } } })
			helpers.assert_nil(world.remap.legacy_rule_conflicts())
			assert_not_removed(world, "no-legacy-rules-pending")
		end)
	end)

	helpers.it("keeps the rules a new refusal reports while the first ones are removed", function()
		with_refusals({}, function(world, refuse)
			refuse(CAPS_WORD)
			package.loaded["keyboard.adapters.runtime.managed_rule_removal"].remove_legacy_rules = function()
				refuse(refused_by({ { 1, 4, "Layer" } }))
				world.remap.regenerate = function() return true end
				return true, "removed", 1, "/backup/k.json"
			end
			helpers.assert_eq(world.remap.remove_legacy_rules(), true)
			helpers.assert_eq(world.remap.legacy_rule_conflicts(), { count = 1, descriptions = { "Layer" } })
		end)
	end)
end)
