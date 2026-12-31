--- tests/unit/shortcuts/manager/test_case_and_wrap_actions.lua

--- ==============================================================================
--- MODULE: Selection Transforms And Wrapping (Linux shortcuts)
--- DESCRIPTION:
--- The case transforms and the wraps replace the selection through the clipboard
--- transaction, on the retained field, and say why when they could not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local ConfigKeys = require("settings._generated.keys")

local CASES = {
	{ method = "transform_uppercase", id = ConfigKeys.COMMAND.UPPERCASE_SELECTION, record = "to_uppercase",
		input = "Éte", output = "ÉTE" },
	{ method = "transform_uppercase", id = ConfigKeys.COMMAND.UPPERCASE_SELECTION, record = "to_uppercase",
		input = "ÉTE", output = "éte" },
	{ method = "transform_lowercase", id = ConfigKeys.COMMAND.SELECTION_LOWERCASE, record = "to_lowercase",
		input = "ÉTÉ", output = "été" },
	{ method = "transform_titlecase", id = ConfigKeys.COMMAND.TITLECASE_SELECTION, record = "to_titlecase",
		input = "Un Mot", output = "un mot" },
	{ method = "transform_to_uppercase", id = "selection_uppercase", record = "selection_uppercase",
		input = "ÉTE", output = "ÉTE" },
	{ method = "transform_to_titlecase", id = "selection_titlecase", record = "selection_titlecase",
		input = "Un Mot", output = "Un Mot" },
}

local function held(body)
	Fixture.with_config(nil, function(path)
		Fixture.with({ init = { persist = true, config_path = path } }, function(world, manager)
			helpers.assert_true(manager.acquire_configuration({}))
			body(world, manager)
		end)
	end)
end

helpers.describe("shortcuts manager: case transforms", function()
	for _, case in ipairs(CASES) do
		helpers.it(case.record .. " turns " .. case.input .. " into " .. case.output, function()
			Fixture.with(nil, function(world, manager)
				world.selected = case.input
				helpers.assert_eq(manager[case.method](), true)
				helpers.assert_eq(manager.action_handlers()[case.id](), true)
				helpers.assert_eq(world.transforms[1].replacement, case.output)
				helpers.assert_eq(world.transforms[2].replacement, case.output)
				helpers.assert_eq(world.transforms[1].publication.current(), true)
				helpers.assert_eq(world.records[1], { app = "editor", key = case.record })
			end)
		end)
	end

	helpers.it("a failed transform answers false and names the action and the reason", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.transform_lowercase(), true)
			helpers.assert_true(not world.logged("warn", "failed"))
			world.clip_ok, world.clip_reason = false, "no_selection"
			helpers.assert_eq(manager.transform_lowercase(), false)
			helpers.assert_true(world.logged("warn", "to_lowercase failed: no_selection."))
		end)
	end)

	helpers.it("is refused without a text field, naming the action", function()
		Fixture.with(nil, function(world, manager)
			world.current = false
			helpers.assert_eq(manager.transform_uppercase(), false)
			helpers.assert_eq(world.transforms, {})
			helpers.assert_eq(world.records, {})
			helpers.assert_true(world.logged("warn", "to_uppercase refused"))
		end)
	end)

	helpers.it("touches nothing while the configuration is held", function()
		held(function(world, manager)
			helpers.assert_eq(manager.transform_uppercase(), false)
			helpers.assert_eq(world.transforms, {})
			helpers.assert_eq(world.records, {})
			helpers.assert_true(not world.logged("warn", "refused"))
		end)
	end)

	helpers.it("touches no clipboard when recording reserves the configuration", function()
		Fixture.with_config(nil, function(path)
			Fixture.with({ init = { persist = true, config_path = path } }, function(world, manager)
				world.on_record = function() manager.acquire_configuration({}) end
				helpers.assert_eq(manager.transform_uppercase(), false)
				helpers.assert_eq(world.transforms, {})
			end)
		end)
	end)
end)

helpers.describe("shortcuts manager: wrapping the selection", function()
	helpers.it("wraps it between the two symbols and counts the use", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.wrap_selection("<", ">"), true)
			helpers.assert_eq(world.transforms[1].replacement, "<word>")
			helpers.assert_eq(world.transforms[1].publication.current(), true)
			helpers.assert_eq(world.records, { { app = "editor", key = "wrap_selection" } })
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("types the pair when nothing is selected", function()
		Fixture.with(nil, function(world, manager)
			world.clip_ok, world.clip_reason = false, "no_selection"
			helpers.assert_eq(manager.wrap_selection("<", ">"), true)
			helpers.assert_eq(world.injected[1].text, "<>")
			helpers.assert_eq(world.injected[1].backspaces, 0)
			helpers.assert_eq(world.injected[1].flag, false)
			world.inject_result = { ok = false }
			helpers.assert_eq(manager.wrap_selection("<", ">"), false)
			world.inject_result = nil
			helpers.assert_eq(manager.wrap_selection("<", ">"), false)
		end)
	end)

	helpers.it("types nothing when the field was retired", function()
		Fixture.with(nil, function(world, manager)
			world.clip_ok, world.clip_reason = false, "destination_changed"
			helpers.assert_eq(manager.wrap_selection("<", ">"), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("warn", "text destination was retired"))
			helpers.assert_true(not world.logged("error", "wrapping failed"))
		end)
	end)

	helpers.it("types nothing on any other clipboard failure and logs it", function()
		Fixture.with(nil, function(world, manager)
			world.clip_ok, world.clip_reason = false, "clipboard_restore_failed"
			helpers.assert_eq(manager.wrap_selection("<", ">"), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("error", "Selection wrapping failed: clipboard_restore_failed."))
		end)
	end)

	helpers.it("refuses a symbol that is not text", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.wrap_selection("<", 2), false)
			helpers.assert_eq(manager.wrap_selection(nil, ">"), false)
			helpers.assert_eq(world.transforms, {})
		end)
	end)
end)

helpers.describe("shortcuts manager: wrapping refused", function()
	helpers.it("is refused without a text field", function()
		Fixture.with(nil, function(world, manager)
			world.current = false
			helpers.assert_eq(manager.wrap_selection("<", ">"), false)
			helpers.assert_eq(world.records, {})
			helpers.assert_true(world.logged("warn", "Selection wrapping refused"))
		end)
	end)

	helpers.it("is silently refused while the configuration is held", function()
		held(function(world, manager)
			helpers.assert_eq(manager.wrap_selection("<", ">"), false)
			helpers.assert_eq(world.transforms, {})
			helpers.assert_true(not world.logged("warn", "refused"))
		end)
	end)

	helpers.it("the bound action wraps with the pair its value names", function()
		Fixture.with(nil, function(world, manager)
			local run = manager.action_handlers()["wrap_selection"]
			helpers.assert_eq(run(nil, "("), true)
			helpers.assert_eq(world.transforms[1].replacement, "(word)")
			helpers.assert_eq(world.records, { { app = "editor", key = "wrap_selection" } })
			world.clip_ok, world.clip_reason = false, "no_selection"
			helpers.assert_eq(run(nil, "("), false)
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("the bound action ignores a value naming no pair", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.action_handlers()["wrap_selection"](nil, "nothing"), false)
			helpers.assert_eq(world.transforms, {})
			helpers.assert_true(world.logged("warn", "no valid pair ('nothing')"))
		end)
	end)
end)
