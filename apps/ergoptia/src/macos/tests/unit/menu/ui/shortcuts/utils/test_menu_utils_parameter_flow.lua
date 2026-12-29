--- tests/unit/menu/ui/shortcuts/utils/test_menu_utils_parameter_flow.lua

--- ==============================================================================
--- MODULE: Menu Parameter Flow
--- DESCRIPTION:
--- From a picked action to a stored value: the prompt loop with its refusals,
--- the program transaction and the contained failures.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.menu_utils_fixture")

local PROGRAM = '{"version":1,"executable":"/usr/bin/tool","arguments":[]}'

--- A facade that accepts values starting with "ok" and records what it stores.
local function facade(stored, over)
	local gestures = {
		get_action_label = function(action) return "Label " .. action end,
		get_action_parameter = function(binding, action) return "prior:" .. binding .. ":" .. action end,
		parameter_prompt = function() return "Prompt" end,
		parameter_error = function(action) return "Refused " .. action end,
		validate_action_parameter = function(_, value) return value:sub(1, 2) == "ok" end,
		set_action_parameter = function(...) stored[#stored + 1] = { ... }; return true end,
	}
	for name, value in pairs(over or {}) do gestures[name] = value end
	return gestures
end

local TITLE = { ["dialog.gestures.param_title"] = "Set {1}" }

helpers.describe("menu parameter prompt flow", function()
	helpers.it("asks again with the refused value until one validates, then stores it", function()
		local stored = {}
		Fixture.run({ texts = TITLE, script = { text = { { "save", "bad" }, { "save", "ok-2" } } } }, function(U, seen)
			helpers.assert_eq(U.prompt_action_parameter(facade(stored), "slot", "open", "url"), true)
			helpers.assert_eq(seen.text[1].title, "Set Label open")
			helpers.assert_eq(seen.text[1].prior, "prior:slot:open")
			helpers.assert_eq(seen.text[2].prior, "bad")
			helpers.assert_eq(seen.alerts, { { title = "dialog.gestures.param_error_title", message = "Refused open",
				button = "button.ok", style = "warning" } })
			helpers.assert_eq(stored, { { "slot", "open", "ok-2" } })
		end)
	end)

	helpers.it("stores a value the picker's editor collected without asking", function()
		local stored = {}
		Fixture.run({}, function(U, seen)
			helpers.assert_eq(U.prompt_action_parameter(facade(stored), "slot", "open", "url", "ok-picked"), true)
			helpers.assert_eq(#seen.text, 0)
			helpers.assert_eq(stored, { { "slot", "open", "ok-picked" } })
		end)
	end)

	helpers.it("prefills the prompt with a picked value that does not validate", function()
		Fixture.run({ script = { text = { { "cancel", "" } } } }, function(U, seen)
			helpers.assert_eq(U.prompt_action_parameter(facade({}), "slot", "open", "url", "no"), false)
			helpers.assert_eq(seen.text[1].prior, "no")
			helpers.assert_eq(#seen.alerts, 1)
		end)
		Fixture.run({ script = { text = { { "cancel", "" } } } }, function(U, seen)
			helpers.assert_eq(U.prompt_action_parameter(facade({}), "slot", "open", "url", 7), false)
			helpers.assert_eq(seen.text[1].prior, "prior:slot:open", "only a text is a picked value")
		end)
	end)

	helpers.it("uses the action id and an empty value when the facade has no label or store", function()
		Fixture.run({ texts = TITLE, script = { text = { { "cancel", "" } } } }, function(U, seen)
			local gestures = { parameter_prompt = function() return "Prompt" end }
			helpers.assert_eq(U.prompt_action_parameter(gestures, "slot", "open", "url"), false)
			helpers.assert_eq(seen.text[1].title, "Set open")
			helpers.assert_eq(seen.text[1].prior, "")
		end)
	end)

	helpers.it("never stores what nothing can validate", function()
		local stored = {}
		Fixture.run({ script = { text = { { "save", "ok" }, { "cancel", "" } } } }, function(U, seen)
			local gestures = facade(stored, { validate_action_parameter = false })
			helpers.assert_eq(U.prompt_action_parameter(gestures, "slot", "open", "url"), false)
			helpers.assert_eq(#stored, 0)
			helpers.assert_eq(#seen.alerts, 1)
		end)
	end)

	helpers.it("asks nothing without a facade and a kind", function()
		Fixture.run({}, function(U, seen)
			helpers.assert_eq(U.prompt_action_parameter(nil, "slot", "open", "url"), false)
			helpers.assert_eq(U.prompt_action_parameter("x", "slot", "open", "url"), false)
			helpers.assert_eq(U.prompt_action_parameter(facade({}), "slot", "open", nil), false)
			helpers.assert_eq(#seen.text, 0)
		end)
	end)
end)

helpers.describe("menu parameter prompt flow, part 2", function()
	helpers.it("commits through the session transaction when one or its ports are given", function()
		for name, case in pairs({
			program = { spec = "program" },
			mutation = { spec = "url", mutation = {} },
			transaction = { spec = "url", with = true },
		}) do
			local stored, calls = {}, {}
			local function transaction(...) calls[#calls + 1] = { ... }; return true end
			Fixture.run({}, function(U)
				local given
				if case.with or case.spec == "program" or case.mutation then given = transaction end
				helpers.assert_eq(U.prompt_action_parameter(facade(stored), "slot", "open", case.spec, "ok",
					case.mutation, given), true, name)
			end)
			helpers.assert_eq(calls, { { "slot", "open", "ok", case.mutation } }, name)
			helpers.assert_eq(#stored, 0, name)
		end
		for _, spec in ipairs({ "program", "url" }) do
			local stored = {}
			Fixture.run({}, function(U, seen)
				local mutation = spec == "url" and {} or nil
				helpers.assert_eq(U.prompt_action_parameter(facade(stored), "slot", "open", spec, "ok", mutation), false)
				helpers.assert_true(Fixture.logged(seen, "error", "transaction owner is unavailable"), spec)
			end)
			helpers.assert_eq(#stored, 0, spec .. " is never stored directly")
		end
	end)

	helpers.it("contains a program provider failure without logging the value", function()
		Fixture.run({}, function(U, seen)
			local gestures = facade({}, { validate_action_parameter = function() error("secret " .. PROGRAM) end })
			helpers.assert_eq(U.prompt_action_parameter(gestures, "slot", "open", "program", PROGRAM), false)
			helpers.assert_eq(#seen.logs, 1)
			helpers.assert_true(Fixture.logged(seen, "error", "Private program parameter prompt was refused"))
			helpers.assert_nil(seen.logs[1].text:find("/usr/bin/tool", 1, true))
		end)
		Fixture.run({}, function(U)
			local gestures = facade({}, { validate_action_parameter = function() error("boom") end })
			local ok = pcall(U.prompt_action_parameter, gestures, "slot", "open", "url", "v")
			helpers.assert_eq(ok, false, "other kinds keep their error")
		end)
	end)
end)
