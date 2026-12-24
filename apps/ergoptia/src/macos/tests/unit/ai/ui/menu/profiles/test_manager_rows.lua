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

local function user_state(profiles, extra)
	local state = { llm_active_profile = "basic", llm_num_predictions = 2, llm_user_profiles = profiles,
		llm_profile_shortcuts = {}, llm_model = "model-a", llm_app_profile_overrides = "" }
	for key, value in pairs(extra or {}) do state[key] = value end
	return state
end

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

helpers.describe("recovery gates before a profile mutation", function()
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

helpers.describe("automatic profile switch", function()
	local function auto(world) return world.row(world.menu(), "t:menu.profiles.auto_detect") end

	helpers.it("shows its stored state", function()
		run(nil, function(world)
			helpers.assert_true(not auto(world).checked)
			world.state.llm_auto_profile_for_model = true
			helpers.assert_eq(auto(world).checked, true)
		end)
	end)

	helpers.it("switches on, applies the recommendation at once and refreshes", function()
		run(nil, function(world)
			helpers.assert_eq(auto(world).action(), true)
			helpers.assert_eq(world.state.llm_auto_profile_for_model, true)
			helpers.assert_eq(world.journal, { "save_prefs", "recommend", "update_menu" })
			helpers.assert_eq(world.recommended, {})
			helpers.assert_eq(#world.messages("warn"), 0)
			world.journal = {}
			helpers.assert_eq(auto(world).action(), true)
			helpers.assert_eq(world.state.llm_auto_profile_for_model, false)
			helpers.assert_eq(world.journal, { "save_prefs", "update_menu" })
		end)
	end)

	helpers.it("says so when the recommendation does not apply yet", function()
		run(nil, function(world)
			world.plan.recommend = { "false" }
			helpers.assert_eq(auto(world).action(), true)
			helpers.assert_eq(world.messages("warn"),
				{ "The automatic profile is on; the recommended profile applies at the next model change." })
		end)
	end)

	helpers.it("works without a recommender and tolerates a raising refresh", function()
		run(nil, function(world)
			world.deps.apply_recommended_prompt_profile = nil
			world.plan.update_menu = { "throw" }
			helpers.assert_eq(auto(world).action(), true)
			helpers.assert_eq(world.journal, { "save_prefs", "update_menu" })
			helpers.assert_contains(world.messages("error")[1], "Menu refresh after the automatic profile switch failed: ")
		end)
	end)

	helpers.it("restores the previous value when the save is refused", function()
		for _, mode in ipairs({ "false", "nil", "throw" }) do
			run(nil, function(world)
				world.plan.save_prefs = { mode }
				helpers.assert_eq(auto(world).action(), false)
				helpers.assert_eq(world.state.llm_auto_profile_for_model, false)
				helpers.assert_eq(world.journal, { "save_prefs" })
				helpers.assert_contains(world.messages("error")[1], "The automatic profile switch was not saved: ")
			end)
		end
	end)

	helpers.it("does nothing while a recovery gate refuses", function()
		run(nil, function(world)
			local row = auto(world)
			world.deps.settle_llm_switcher_recovery = function() return false end
			helpers.assert_eq(row.action(), false)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("needs a readable pause owner", function()
		for _, broken in ipairs({
			"none", { is_paused = 3 }, { is_paused = function() error("x") end },
			{ is_paused = function() return "no" end },
		}) do
			run(nil, function(world)
				local row = auto(world)
				world.deps.script_control = broken ~= "none" and broken or nil
				helpers.assert_eq(row.action(), false)
				helpers.assert_eq(world.journal, {})
				local create = world.row(world.menu(), "t:menu.profiles.create_profile")
				helpers.assert_eq(create.disabled, true)
			end)
		end
	end)
end)

helpers.describe("custom profile rows", function()
	helpers.it("labels, checks and controls each stored profile", function()
		run({ state = user_state({ { id = "u1", label = "Own {n}" }, { id = "u2" } },
			{ llm_active_profile = "u2", llm_profile_shortcuts = { u1 = "x" } }) }, function(world)
			local rows = world.menu()
			local first = world.row(rows, "Own 2")
			local second = world.row(rows, "t:menu.profiles.custom_profile_label 2")
			helpers.assert_eq(first.checked, nil)
			helpers.assert_eq(second.checked, true)
			helpers.assert_eq(world.row(first.items, "t:menu.profiles.use_profile").checked, false)
			helpers.assert_eq(world.row(second.items, "t:menu.profiles.use_profile").checked, true)
			helpers.assert_true(world.row(rows, "t:menu.profiles.clone_builtin") == nil)
		end)
	end)

	helpers.it("uses a custom profile as a manual choice", function()
		run({ state = user_state({ { id = "u1", label = "Own" } }, { llm_auto_profile_for_model = true }) },
			function(world)
				helpers.assert_eq(world.child("Own", "t:menu.profiles.use_profile").action(), true)
				helpers.assert_eq(world.journal, { "set_llm_profile:u1", "save_prefs" })
				helpers.assert_eq(world.state.llm_auto_profile_for_model, false)
			end)
	end)

	helpers.it("greys and disarms the children of a removed or duplicated profile", function()
		run({ state = user_state({ { id = "u1", label = "Own" } }) }, function(world)
			local use = world.child("Own", "t:menu.profiles.use_profile")
			local profile = world.state.llm_user_profiles[1]
			world.state.llm_user_profiles = {}
			helpers.assert_eq(use.action(), false)
			world.state.llm_user_profiles = { profile, profile }
			helpers.assert_eq(use.action(), false)
			helpers.assert_eq(world.journal, {})
			local row = world.row(world.menu(), "Own")
			for _, child in ipairs(row.items) do
				if child.label then
					helpers.assert_eq(child.disabled, true, child.label)
					helpers.assert_eq(child.action, nil, child.label)
				end
			end
		end)
	end)

	helpers.it("greys only the shortcut while paused", function()
		run({ paused = true, state = user_state({ { id = "u1", label = "Own" } }) }, function(world)
			local shortcut = world.child("Own", "t:menu.profiles.shortcut_prefix")
			helpers.assert_eq(shortcut.disabled, true)
			helpers.assert_eq(shortcut.action, nil)
			helpers.assert_true(world.child("Own", "t:menu.profiles.edit_profile").action ~= nil)
		end)
	end)

	helpers.it("prompts for a shortcut and applies it to the profile", function()
		run({ state = user_state({ { id = "u1", label = "Own" } }, { llm_profile_shortcuts = { u1 = "current" } }) },
			function(world)
				helpers.assert_eq(world.child("Own", "t:menu.profiles.shortcut_prefix").action(), "prompted")
				local spec = world.shortcut_prompts[1]
				helpers.assert_eq(spec.native_presentation_id, "profile_shortcut_dialog")
				helpers.assert_eq(spec.message, "t:menu.profiles.shortcut_prompt")
				helpers.assert_eq(spec.current_shortcut, "current")
				helpers.assert_eq(spec.default_mods, { "ctrl" })
				helpers.assert_eq(spec.on_apply({ "ctrl" }, "k"), "applied")
				helpers.assert_eq(world.journal, { "shortcut:u1:ctrl:k" })
				world.deps.settle_llm_switcher_recovery = function() return false end
				helpers.assert_eq(spec.on_apply({ "ctrl" }, "k"), false)
				world.deps.settle_llm_switcher_recovery = nil
				world.deps.apply_llm_profile_shortcut = nil
				helpers.assert_eq(spec.on_apply({ "ctrl" }, "k"), false)
				helpers.assert_eq(#world.journal, 1)
			end)
	end)

	helpers.it("does not prompt once a pause or a recovery debt appears", function()
		local paused = false
		run({ state = user_state({ { id = "u1", label = "Own" } }),
			deps = function(deps) deps.script_control = { is_paused = function() return paused end } end },
			function(world)
				local action = world.child("Own", "t:menu.profiles.shortcut_prefix").action
				world.deps.settle_llm_switcher_recovery = function() return false end
				helpers.assert_eq(action(), false)
				world.deps.settle_llm_switcher_recovery = nil
				paused = true
				helpers.assert_eq(action(), false)
				world.deps.script_control = nil
				helpers.assert_eq(action(), false)
				helpers.assert_eq(#world.shortcut_prompts, 0)
			end)
	end)

	helpers.it("has no custom section without a stored profile", function()
		run({ state = user_state(nil) }, function(world)
			world.state.llm_user_profiles = nil
			local rows = world.menu()
			helpers.assert_eq(world.row(rows, "t:menu.profiles.header_custom_profiles"), nil)
			helpers.assert_true(world.row(rows, "Raw") ~= nil)
		end)
	end)
end)

helpers.describe("per-application override rows", function()
	local Overrides = require("ai.engine.policy.app_profile_overrides")

	local function group(world)
		return assert(world.row(world.menu(), "t:menu.profiles.per_app_overrides")).items
	end

	local function map_row(world)
		return world.row(group(world), "t:menu.profiles.override_active_app_with_current")
	end

	helpers.it("maps the focused application to the active profile in one setting transaction", function()
		run(nil, function(world)
			world.focused = "Slack.exe"
			helpers.assert_eq(map_row(world).action(), true)
			helpers.assert_eq(world.setting, {
				key = "llm_app_profile_overrides", value = Overrides.encode({ slack = "basic" }),
				runtime_fn = "set_llm_app_profile_overrides", publish_setting = false,
			})
			helpers.assert_eq(world.journal, { "apply_setting" })
		end)
	end)

	helpers.it("reports a refused, missing or gated transaction", function()
		run(nil, function(world)
			world.plan.apply_setting = { "false", "nil" }
			helpers.assert_eq(map_row(world).action(), false)
			helpers.assert_eq(map_row(world).action(), false)
			local row = map_row(world)
			world.deps.settle_llm_switcher_recovery = function() return false end
			helpers.assert_eq(row.action(), false)
			world.deps.settle_llm_switcher_recovery = nil
			world.focused = ""
			helpers.assert_eq(row.action(), false)
			world.focused = "a"
			world.deps.script_control = nil
			helpers.assert_eq(row.action(), false)
			world.deps.script_control = { is_paused = function() return true end }
			world.deps.apply_setting_transaction = nil
			helpers.assert_eq(row.action(), false)
			helpers.assert_eq(world.journal, { "apply_setting", "apply_setting" })
		end)
	end)

	helpers.it("lists one row per mapping, which clears it", function()
		local stored = Overrides.encode({ beta = "advanced", alpha = "gone" })
		run({ state = user_state({}, { llm_app_profile_overrides = stored }) }, function(world)
			local items = group(world)
			local labels = {}
			for _, row in ipairs(items) do
				if row.label then labels[#labels + 1] = row.label end
			end
			helpers.assert_eq(labels, { "t:menu.profiles.override_active_app_with_current",
				"alpha  →  gone", "beta  →  Advanceds" })
			helpers.assert_eq(world.row(items, "alpha  →  gone").action(), true)
			helpers.assert_eq(world.setting.value, Overrides.encode({ beta = "advanced" }))
		end)
	end)

	helpers.it("names a mapped profile without label by its id", function()
		run({ state = user_state({}, { llm_app_profile_overrides = Overrides.encode({ a = "bare" }) }) },
			function(world)
				world.engine.find_profile = function(id) return { id = id } end
				helpers.assert_true(world.row(group(world), "a  →  bare") ~= nil)
			end)
	end)

	helpers.it("withholds the rows of an unreadable stored value", function()
		run({ state = user_state({}, { llm_app_profile_overrides = "v1:!!" }) }, function(world)
			local rows = world.menu()
			local entry = world.row(rows, "t:menu.profiles.per_app_overrides")
			helpers.assert_true(entry == nil or #entry.items == 0)
			helpers.assert_eq(world.messages("error")[1],
				"The stored application profile overrides are unreadable; the rows are withheld.")
		end)
	end)

	helpers.it("yields an empty submenu when a frame is refused", function()
		for _, key in ipairs({ "llm_profile_lua_frame", "llm_profile_lua_app_overrides" }) do
			run(nil, function(world)
				world.withheld = key
				helpers.assert_eq(world.menu(), {})
			end)
		end
	end)

	helpers.it("survives a refused override frame", function()
		run(nil, function(world)
			world.withheld = "llm_profile_app_override_frame"
			local rows = world.menu()
			helpers.assert_true(world.row(rows, "Raw") ~= nil)
		end)
	end)
end)
