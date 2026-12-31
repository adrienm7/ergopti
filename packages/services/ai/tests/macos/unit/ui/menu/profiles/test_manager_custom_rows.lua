--- tests/unit/ai/ui/menu/profiles/test_manager_custom_rows.lua

--- ==============================================================================
--- MODULE: Custom Profile and Override Rows Contract
--- DESCRIPTION:
--- The automatic-profile switch, the rows of each stored profile and the
--- per-application override rows, with the effect of every click.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run

local user_state = Fixture.user_state

local function auto(world) return world.row(world.menu(), "t:menu.profiles.auto_detect") end

helpers.describe("automatic profile switch", function()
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
end)

helpers.describe("automatic profile switch (2)", function()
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

	helpers.it("grays and disarms the children of a removed or duplicated profile", function()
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

	helpers.it("grays only the shortcut while paused", function()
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
end)

helpers.describe("custom profile rows (2)", function()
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

local Overrides = require("ai.engine.policy.app_profile_overrides")

local function group(world)
	return assert(world.row(world.menu(), "t:menu.profiles.per_app_overrides")).items
end

local function map_row(world)
	return world.row(group(world), "t:menu.profiles.override_active_app_with_current")
end

helpers.describe("per-application override rows", function()
	helpers.it("maps the focused application to the active profile in one setting transaction", function()
		run(nil, function(world)
			world.focused = "Slack.exe"
			local notices = 0
			package.loaded["ai.ui.menu.panels.save_notice"] = { show = function() notices = notices + 1 end }
			local saved = map_row(world).action()
			package.loaded["ai.ui.menu.panels.save_notice"] = nil
			helpers.assert_eq(saved, true)
			helpers.assert_eq(notices, 0, "a saved choice shows no notice")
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
			local notices = {}
			package.loaded["core.ui.engine.notifications"] = { notify = function(...) notices[#notices + 1] = { ... }; return true end }
			helpers.assert_eq(map_row(world).action(), false)
			helpers.assert_eq(map_row(world).action(), false)
			helpers.assert_eq({ #notices, notices[1][3] }, { 2, "error" }, "the user is told of each")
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
end)

helpers.describe("per-application override rows (2)", function()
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
