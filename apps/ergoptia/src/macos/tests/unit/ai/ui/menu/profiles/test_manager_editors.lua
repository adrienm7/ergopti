--- tests/unit/ai/ui/menu/profiles/test_manager_editors.lua

--- ==============================================================================
--- MODULE: Profile Editor Openings Contract
--- DESCRIPTION:
--- The deferred Create, Clone and Edit openings: when the editor opens, which
--- payload is saved, what the user is told, and when the opening is retired.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CREATE, CLONE = "t:menu.profiles.create_profile", "t:menu.profiles.clone_builtin"
local EDIT = "t:menu.profiles.edit_profile"

local function state_with(profiles, active)
	return { llm_active_profile = active or "basic", llm_num_predictions = 2, llm_user_profiles = profiles,
		llm_profile_shortcuts = {}, llm_model = "m", llm_app_profile_overrides = "" }
end

local function create_action(world) return world.row(world.menu(), CREATE).action end
local function clone_action(world) return world.row(world.menu(), CLONE).action end
local function edit_action(world) return world.child("Own", EDIT).action end
local function own() return state_with({ { id = "u1", label = "Own" } }) end

--- Every way to open the editor, with the state each one needs.
local OPENINGS = {
	{ name = "create", action = create_action, label = "Profile creation editor" },
	{ name = "clone", action = clone_action, label = "Cloned-profile editor" },
	{ name = "edit", action = edit_action, label = "Custom-profile editor", state = own },
}

local function options_for(opening, extra)
	local options = extra or {}
	options.state = opening.state and opening.state() or nil
	return options
end

helpers.describe("deferred editor scheduling", function()
	helpers.it("opens the editor 100 ms later, once, and is busy meanwhile", function()
		for _, opening in ipairs(OPENINGS) do
			run(options_for(opening), function(world)
				helpers.assert_eq(opening.action(world)(), true, opening.name)
				helpers.assert_eq(#world.timers, 1)
				helpers.assert_eq(world.timers[1].delay, 0.1)
				helpers.assert_eq(#world.editor, 0)
				helpers.assert_eq(world.manager.scope_idle(), false)
				world.timers[1].callback()
				helpers.assert_eq(#world.editor, 1)
				helpers.assert_eq(world.manager.scope_idle(), false, "the native timer has not settled")
				world.timers[1].callback()
				helpers.assert_eq(#world.editor, 1, opening.name .. " opens once")
				world.timers[1].settled()
				helpers.assert_eq(world.manager.scope_idle(), true, opening.name)
			end)
		end
	end)

	helpers.it("stays busy until the callback ran when the timer settles first", function()
		run(nil, function(world)
			create_action(world)()
			world.timers[1].settled()
			helpers.assert_eq(world.manager.scope_idle(), false)
			world.timers[1].callback()
			helpers.assert_eq(world.manager.scope_idle(), true)
		end)
	end)

	helpers.it("retires an opening the scheduler refused and cancels its timer", function()
		for _, opening in ipairs(OPENINGS) do
			run(options_for(opening), function(world)
				world.plan.timer_after = { function(handle) return handle, false end }
				helpers.assert_eq(opening.action(world)(), false, opening.name)
				helpers.assert_eq(world.timers[1].cancelled, 1)
				helpers.assert_eq(world.manager.scope_idle(), true)
				world.timers[1].callback()
				helpers.assert_eq(#world.editor, 0, opening.name .. " never opens")
			end)
		end
	end)

	helpers.it("keeps custody of a refused timer it cannot cancel until it settles", function()
		run(nil, function(world)
			world.plan.timer_after = { function(handle) return handle, false end }
			world.plan.timer_cancel = { "false" }
			create_action(world)()
			helpers.assert_eq(world.manager.scope_idle(), false)
			world.timers[1].settled()
			helpers.assert_eq(world.manager.scope_idle(), true)
		end)
	end)

	helpers.it("owns nothing for a handle that carries no native timer", function()
		for _, handle in ipairs({ false, {} }) do
			run(nil, function(world)
				world.plan.timer_after = { function()
					return handle or nil, false
				end }
				helpers.assert_eq(create_action(world)(), false)
				helpers.assert_eq(world.manager.scope_idle(), true)
				if handle then helpers.assert_eq(handle.cancelled, nil, "nothing to cancel") end
			end)
		end
	end)
end)

helpers.describe("deferred editor scheduling (2)", function()
	helpers.it("refuses a scheduler that raises or returns no handle even when accepted", function()
		for _, result in ipairs({ "raise", "none" }) do
			run(nil, function(world)
				world.plan.timer_after = { function()
					if result == "raise" then error("no timer") end
					return nil, true
				end }
				helpers.assert_eq(create_action(world)(), false, result)
				helpers.assert_eq(world.manager.scope_idle(), true)
			end)
		end
	end)

	helpers.it("refuses an opening whose settlement cannot be observed", function()
		for _, mode in ipairs({ "false", "nil", "throw" }) do
			run(nil, function(world)
				world.plan.timer_observe = { mode }
				helpers.assert_eq(create_action(world)(), false, mode)
				helpers.assert_eq(world.timers[1].cancelled, 1)
				helpers.assert_eq(world.manager.scope_idle(), true)
			end)
		end
	end)

	helpers.it("never runs a callback the scheduler delivered synchronously", function()
		run(nil, function(world)
			world.plan.timer_after = { function(handle)
				handle.callback()
				return handle, true
			end }
			helpers.assert_eq(create_action(world)(), false)
			helpers.assert_eq(#world.editor, 0)
			helpers.assert_eq(world.timers[1].cancelled, 1)
		end)
	end)

	helpers.it("opens nothing once a recovery debt appeared during the delay", function()
		for _, opening in ipairs(OPENINGS) do
			run(options_for(opening), function(world)
				opening.action(world)()
				world.deps.settle_llm_switcher_recovery = function() return false end
				world.fire()
				helpers.assert_eq(#world.editor, 0, opening.name)
			end)
		end
	end)

	helpers.it("opens nothing for create or clone without a readable pause owner", function()
		for _, opening in ipairs({ OPENINGS[1], OPENINGS[2] }) do
			run(nil, function(world)
				opening.action(world)()
				world.deps.script_control = nil
				world.fire()
				helpers.assert_eq(#world.editor, 0, opening.name)
			end)
		end
	end)
end)

helpers.describe("deferred editor scheduling (3)", function()
	helpers.it("needs a pause owner that stays readable while the gates run", function()
		for _, opening in ipairs({ OPENINGS[1], OPENINGS[2] }) do
			run(nil, function(world)
				local action = opening.action(world)
				world.deps.settle_llm_switcher_recovery = function()
					world.deps.script_control = nil
					return true
				end
				helpers.assert_eq(action(), false, opening.name)
				helpers.assert_eq(#world.timers, 0)
			end)
			run(nil, function(world)
				opening.action(world)()
				world.deps.settle_llm_switcher_recovery = function()
					world.deps.script_control = nil
					return true
				end
				world.fire()
				helpers.assert_eq(#world.editor, 0, opening.name)
			end)
		end
	end)

	helpers.it("creates nothing when the menu row was retained past a debt", function()
		for _, opening in ipairs(OPENINGS) do
			run(options_for(opening), function(world)
				local action = opening.action(world)
				world.deps.settle_llm_switcher_recovery = function() return false end
				helpers.assert_eq(action(), false, opening.name)
				helpers.assert_eq(#world.timers, 0)
				helpers.assert_eq(world.journal, {})
			end)
		end
	end)
end)

local function create(world, candidate)
	world.plan.editor_open = { function(profile, save)
		helpers.assert_eq(profile, nil)
		world.saved = save(candidate)
	end }
	create_action(world)()
	return world.fire()
end

helpers.describe("create profile", function()
	helpers.it("publishes, activates, announces and logs the saved profile", function()
		run(nil, function(world)
			create(world, { id = "n1", label = "New {n}" })
			helpers.assert_eq(world.saved, true)
			helpers.assert_eq(world.journal, { "editor_open:new", "set_user_profiles:1", "set_llm_profile:n1" })
			helpers.assert_eq(world.selected.opts, { skip_candidate_recovery = true })
			helpers.assert_eq(world.notified, { { "t:profiles.created_title", "New 2", "success" } })
			helpers.assert_eq(world.messages("info"), { "Custom profile n1 created." })
			helpers.assert_eq(world.state.llm_user_profiles[1].id, "n1")
		end)
	end)

	helpers.it("refuses a payload that is no table, a debt or a refused activation", function()
		for _, case in ipairs({ "string", "debt", "refused", "no_id" }) do
			run(nil, function(world)
				if case == "refused" then world.plan.set_llm_profile = { "false" } end
				world.plan.editor_open = { function(_, save)
					if case == "debt" then world.deps.settle_llm_switcher_recovery = function() return false end end
					local payload = { id = "n1", label = "N" }
					if case == "string" then payload = "text" end
					if case == "no_id" then payload = { label = "N" } end
					world.saved = save(payload)
				end }
				create_action(world)()
				world.fire()
				helpers.assert_eq(world.saved, false, case)
				helpers.assert_eq(#world.notified, 0)
				helpers.assert_eq(#world.state.llm_user_profiles, 0)
			end)
		end
	end)

	helpers.it("refuses create without a usable editor", function()
		run(nil, function(world)
			local action = create_action(world)
			package.loaded["ai.ui.prompt_editor"].open = nil
			helpers.assert_eq(action(), false)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("accepts one save per opening, and another after a refusal", function()
		run(nil, function(world)
			local save
			world.plan.editor_open = { function(_, given) save = given end }
			create_action(world)()
			world.fire()
			world.plan.set_llm_profile = { "false" }
			helpers.assert_eq(save({ id = "n1", label = "N" }), false)
			helpers.assert_eq(save({ id = "n2", label = "N" }), true)
			helpers.assert_eq(save({ id = "n3", label = "N" }), false)
			helpers.assert_eq(#world.state.llm_user_profiles, 1)
			helpers.assert_eq(world.state.llm_user_profiles[1].id, "n2")
		end)
	end)
end)

local function freeze_time(body)
	local time = os.time
	os.time = function() return 900 end
	local ok, err = pcall(body)
	os.time = time
	if not ok then error(err, 0) end
end

helpers.describe("clone profile", function()
	helpers.it("copies every field of the active built-in under a unique identity", function()
		run({ state = state_with({}, "advanced") }, function(world)
			freeze_time(function()
				helpers.assert_eq(clone_action(world)(), true)
				helpers.assert_eq(world.journal, { "set_user_profiles:1", "set_llm_profile:user_advanced_900_1" })
				helpers.assert_eq(world.state.llm_user_profiles[1], {
					id = "user_advanced_900_1", label = "Advanced{s} t:menu.profiles.copy_suffix",
					system_single = "S", system_multi = "M", system_multi_template = "T", batch = true,
				})
				world.state.llm_active_profile = "advanced"
				helpers.assert_eq(clone_action(world)(), true)
				helpers.assert_eq(world.state.llm_user_profiles[2].id, "user_advanced_900_2")
			end)
		end)
	end)

	helpers.it("fills the fields a built-in does not declare", function()
		run({ builtins = { { id = "basic", description = "d" } } }, function(world)
			freeze_time(function()
				world.row(world.menu(), CLONE).action()
				local copy = world.state.llm_user_profiles[1]
				helpers.assert_eq(copy.label, "basic t:menu.profiles.copy_suffix")
				helpers.assert_eq({ copy.system_single, copy.system_multi, copy.system_multi_template },
					{ "", "", "" })
				helpers.assert_eq(copy.batch, false)
			end)
		end)
	end)

	helpers.it("names the copy of a built-in without identity", function()
		run({ builtins = { { label = "Nameless" } } }, function(world)
			freeze_time(function()
				world.state.llm_active_profile = nil
				world.row(world.menu(), CLONE).action()
				helpers.assert_eq(world.state.llm_user_profiles[1].id, "user_profile_900_1")
			end)
		end)
	end)

	helpers.it("opens the copy in the editor and saves the edit over it", function()
		run(nil, function(world)
			clone_action(world)()
			world.fire()
			local copy = world.editor[1].profile
			helpers.assert_true(copy == world.state.llm_user_profiles[1])
			local edited = { id = copy.id, label = "Edited" }
			world.journal = {}
			helpers.assert_eq(world.editor[1].save(edited), true)
			helpers.assert_eq(world.journal, { "set_user_profiles:1", "set_active_profile:" .. copy.id,
				"save_prefs", "update_menu" })
			helpers.assert_true(world.state.llm_user_profiles[1] == edited)
			helpers.assert_eq(#world.notified, 0)
		end)
	end)

	helpers.it("refuses a second save, a non-table or a debt, and replaces the last saved copy", function()
		run(nil, function(world)
			local save
			world.plan.editor_open = { function(_, given) save = given end }
			clone_action(world)()
			world.fire()
			local id = world.state.llm_user_profiles[1].id
			helpers.assert_eq(save("text"), false)
			world.deps.settle_llm_switcher_recovery = function() return false end
			helpers.assert_eq(save({ id = id }), false)
			world.deps.settle_llm_switcher_recovery = nil
			helpers.assert_eq(save({ id = "other" }), false)
			helpers.assert_eq(save({ id = id, label = "v2" }), true)
			helpers.assert_eq(save({ id = id, label = "v3" }), false)
			helpers.assert_eq(world.state.llm_user_profiles[1].label, "v2")
		end)
	end)
end)

helpers.describe("clone profile (2)", function()
	helpers.it("reports a refused activation and schedules nothing", function()
		run(nil, function(world)
			world.plan.set_llm_profile = { "false" }
			helpers.assert_eq(clone_action(world)(), false)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("still clones without an editor", function()
		run(nil, function(world)
			package.loaded["ai.ui.prompt_editor"].open = nil
			helpers.assert_eq(clone_action(world)(), true)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)

local function open(world)
	edit_action(world)()
	world.fire()
	return world.editor[1]
end

helpers.describe("edit profile", function()
	helpers.it("opens the stored profile and announces the saved edit", function()
		run({ state = own() }, function(world)
			local editor = open(world)
			helpers.assert_true(editor.profile == world.state.llm_user_profiles[1])
			world.journal = {}
			helpers.assert_eq(editor.save({ id = "u1", label = "Better {n}" }), true)
			helpers.assert_eq(world.journal, { "set_user_profiles:1", "set_active_profile:basic",
				"save_prefs", "update_menu" })
			helpers.assert_eq(world.notified, { { "t:profiles.updated_title", "Better 2", "success" } })
			helpers.assert_eq(world.state.llm_user_profiles[1].label, "Better {n}")
		end)
	end)

	helpers.it("refuses a non-table, a debt and a changed identity", function()
		run({ state = own() }, function(world)
			local editor = open(world)
			helpers.assert_eq(editor.save("text"), false)
			world.deps.settle_llm_switcher_recovery = function() return false end
			helpers.assert_eq(editor.save({ id = "u1" }), false)
			world.deps.settle_llm_switcher_recovery = nil
			helpers.assert_eq(editor.save({ id = "u2" }), false)
			helpers.assert_eq(world.messages("error")[#world.messages("error")],
				"Profile edit refused because its identity changed.")
			helpers.assert_eq(#world.notified, 0)
		end)
	end)

	helpers.it("refuses edit without a usable editor", function()
		run({ state = own() }, function(world)
			local action = edit_action(world)
			package.loaded["ai.ui.prompt_editor"].open = nil
			helpers.assert_eq(action(), false)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)
