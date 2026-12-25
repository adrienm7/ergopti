--- tests/unit/ai/ui/menu/profiles/test_manager_rows.lua

--- ==============================================================================
--- MODULE: Profiles Submenu Rows Contract
--- DESCRIPTION:
--- Exact captions, check marks and actions of the strategy entry, built-in rows,
--- custom profile rows, automatic-profile switch and per-application overrides,
--- and the start-up synchronisation of the manager.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run

local user_state = Fixture.user_state

helpers.describe("profiles manager start-up", function()
	helpers.it("publishes the stored profiles, then the stored active profile", function()
		local profiles = { { id = "u1", label = "One" } }
		run({ state = user_state(profiles, { llm_active_profile = "u1" }) }, function(world)
			helpers.assert_eq(world.boot_journal, { "set_user_profiles:1", "set_active_profile:u1" })
			helpers.assert_true(world.published == profiles)
			helpers.assert_true(world.state.llm_user_profiles == profiles)
			helpers.assert_eq(#world.messages("error"), 0)
		end)
	end)

	helpers.it("repairs a missing registry and defaults the active profile to basic", function()
		run({ state = { llm_num_predictions = 1 } }, function(world)
			helpers.assert_eq(world.boot_journal, { "set_user_profiles:0", "set_active_profile:basic" })
			helpers.assert_eq(world.state.llm_user_profiles, {})
		end)
	end)

	helpers.it("yields no manager when either publication is refused", function()
		for _, case in ipairs({
			{ "set_user_profiles", "false", "User-profile runtime synchronization refused: false." },
			{ "set_user_profiles", "nil", "User-profile runtime synchronization refused: nil." },
			{ "set_user_profiles", "throw", "User-profile runtime synchronization refused: " },
			{ "set_active_profile", "false", "Active-profile runtime synchronization refused: false." },
			{ "set_active_profile", "nil", "Active-profile runtime synchronization refused: nil." },
			{ "set_active_profile", "throw", "Active-profile runtime synchronization refused: " },
		}) do
			run({ boot = function(world) world.plan[case[1]] = { case[2] } end }, function(world)
				helpers.assert_eq(world.manager, nil, case[1] .. " " .. case[2])
				helpers.assert_contains(world.messages("error")[1], case[3])
				helpers.assert_eq(world.messages("error")[2], "Initial user-profile runtime synchronization did not commit.")
				helpers.assert_eq(world.deps.settle_profile_delete_recovery, nil)
			end)
		end
	end)

	helpers.it("refuses to start without shared state", function()
		run({ no_new = true }, function(world)
			world.deps.state = nil
			helpers.assert_eq(world.manager_module.new(world.deps, world.models), nil)
			helpers.assert_eq(world.boot_journal, {})
		end)
	end)

	helpers.it("registers its three recovery gates and reports idle", function()
		run(nil, function(world)
			for _, key in ipairs({ "settle_profile_candidate_recovery", "settle_profile_edit_recovery",
				"settle_profile_delete_recovery" }) do
				helpers.assert_eq(world.deps[key](), true, key)
			end
			helpers.assert_eq(world.manager.scope_idle(), true)
			world.editor.busy = true
			helpers.assert_eq(world.manager.scope_idle(), false)
		end)
	end)
end)

helpers.describe("profiles strategy entry", function()
	helpers.it("names the active built-in or custom profile with the prediction count", function()
		run(nil, function(world)
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: Basic 2")
			world.state.llm_active_profile = "advanced"
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: Advanceds")
			world.state.llm_user_profiles = { { id = "u1", label = "Own {n}" } }
			world.state.llm_active_profile = "u1"
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: Own 2")
			world.state.llm_active_profile = "gone"
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: gone")
			world.state.llm_user_profiles = nil
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: gone")
			helpers.assert_eq(world.render_prefix, "llm_profile")
		end)
	end)

	helpers.it("warns only for a reasoning model on a basic or advanced profile", function()
		run(nil, function(world)
			world.info = { emojis = "x 🧠💭" }
			for _, case in ipairs({ { "basic", "Profile: Basic 2  ⚠️" }, { "advanced", "Profile: Advanceds  ⚠️" },
				{ "raw", "Profile: Raw" } }) do
				world.state.llm_active_profile = case[1]
				helpers.assert_eq(world.manager.get_menu_item().label, case[2])
			end
			helpers.assert_eq(world.info_asked, "model-a")
			world.state.llm_active_profile = "basic"
			world.info = { emojis = "x" }
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: Basic 2")
		end)
		run({ no_models = true }, function(world)
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: Basic 2")
		end)
	end)
end)

helpers.describe("built-in profile rows", function()
	helpers.it("lists each built-in with its description and check mark", function()
		run(nil, function(world)
			local rows = world.menu()
			local basic = world.row(rows, "Basic 2")
			local advanced = world.row(rows, "Advanceds  —  Deep")
			helpers.assert_eq(basic.checked, true)
			helpers.assert_eq(advanced.checked, nil)
			helpers.assert_eq(world.row(rows, "Raw").checked, nil)
		end)
	end)

	helpers.it("marks basic and advanced as not recommended for a reasoning model", function()
		run(nil, function(world)
			world.info = { emojis = "🧠💭" }
			local rows = world.menu()
			helpers.assert_true(world.row(rows, "Basic 2t:menu.profiles.not_recommended") ~= nil)
			helpers.assert_true(world.row(rows, "Advanceds  —  Deept:menu.profiles.not_recommended") ~= nil)
			helpers.assert_true(world.row(rows, "Raw") ~= nil)
		end)
	end)

	helpers.it("selects a built-in in one click through the transaction", function()
		run(nil, function(world)
			helpers.assert_eq(world.row(world.menu(), "Raw").action(), true)
			helpers.assert_eq(world.journal, { "set_llm_profile:raw" })
			helpers.assert_eq(world.selected.opts, {})
			helpers.assert_eq(world.state.llm_auto_profile_for_model, nil)
		end)
	end)

	helpers.it("turns the automatic profile off after a manual choice", function()
		run(nil, function(world)
			world.state.llm_auto_profile_for_model = true
			helpers.assert_eq(world.row(world.menu(), "Raw").action(), true)
			helpers.assert_eq(world.state.llm_auto_profile_for_model, false)
			helpers.assert_eq(world.journal, { "set_llm_profile:raw", "save_prefs" })
			helpers.assert_eq(world.messages("info"), { "Automatic profile switched off by the manual choice of 'raw'." })
		end)
	end)

	helpers.it("keeps the automatic profile on when switching it off is not saved", function()
		for _, mode in ipairs({ "false", "nil", "throw" }) do
			run(nil, function(world)
				world.state.llm_auto_profile_for_model = true
				world.plan.save_prefs = { mode }
				helpers.assert_eq(world.row(world.menu(), "Raw").action(), false)
				helpers.assert_eq(world.state.llm_auto_profile_for_model, true)
				helpers.assert_contains(world.messages("error")[1],
					"The automatic profile could not be switched off after a manual choice: ")
				helpers.assert_eq(#world.messages("info"), 0)
			end)
		end
	end)

	helpers.it("reports a refused or raising selection, and keeps the automatic profile", function()
		for _, mode in ipairs({ "false", "throw" }) do
			run(nil, function(world)
				world.state.llm_auto_profile_for_model = true
				world.plan.set_llm_profile = { mode }
				helpers.assert_eq(world.row(world.menu(), "Raw").action(), false)
				helpers.assert_eq(world.state.llm_auto_profile_for_model, true)
				helpers.assert_eq(world.journal, { "set_llm_profile:raw" })
				helpers.assert_contains(world.messages("error")[1], "Profile selection refused for 'raw': ")
			end)
		end
	end)
end)

helpers.describe("built-in profile rows (2)", function()
	helpers.it("refuses a selection without its transaction", function()
		run(nil, function(world)
			local row = world.row(world.menu(), "Raw")
			world.deps.set_llm_profile = nil
			helpers.assert_eq(row.action(), false)
			helpers.assert_eq(world.messages("error"),
				{ "Profile selection refused because its exact transaction is unavailable." })
		end)
	end)
end)

local GATES = {
	{ key = "settle_profile_delete_recovery", name = "Delete",
		invalid = "Profile mutation refused because its Delete recovery gate is invalid.",
		pending = "Profile mutation refused while Delete rollback remains unsettled: " },
	{ key = "settle_profile_candidate_recovery", name = "candidate",
		invalid = "Profile mutation refused because its candidate recovery gate is invalid.",
		pending = "Profile mutation refused while candidate rollback remains unsettled: " },
	{ key = "settle_profile_edit_recovery", name = "edit",
		invalid = "Profile mutation refused because its edit recovery gate is invalid.",
		pending = "Profile mutation refused while edit rollback remains unsettled: " },
	{ key = "settle_llm_switcher_recovery", name = "switcher",
		invalid = "Profile mutation refused because its switcher recovery gate is invalid.",
		pending = "Profile mutation refused while switcher rollback remains unsettled: " },
}

helpers.describe("recovery gates before a profile mutation", function()
	helpers.it("refuses an invalid, unsettled or raising gate before any effect", function()
		for _, gate in ipairs(GATES) do
			for _, case in ipairs({ "invalid", "false", "nil", "throw" }) do
				run(nil, function(world)
					local row = world.row(world.menu(), "Raw")
					if case == "invalid" then world.deps[gate.key] = "no"
					else world.deps[gate.key] = function()
						if case == "throw" then error("gate raised") end
						if case == "false" then return false end
					end end
					helpers.assert_eq(row.action(), false, gate.name .. " " .. case)
					helpers.assert_eq(world.journal, {})
					local message = world.messages("error")[1]
					if case == "invalid" then helpers.assert_eq(message, gate.invalid)
					else helpers.assert_contains(message, gate.pending) end
					helpers.assert_eq(#world.messages("error"), 1)
				end)
			end
		end
	end)

	helpers.it("asks every gate in order and stops at the first refusal", function()
		run(nil, function(world)
			local row = world.row(world.menu(), "Raw")
			local asked = {}
			for _, gate in ipairs(GATES) do
				world.deps[gate.key] = function() asked[#asked + 1] = gate.name; return true end
			end
			row.action()
			helpers.assert_eq(asked, { "Delete", "candidate", "edit", "switcher" })
		end)
	end)
end)
