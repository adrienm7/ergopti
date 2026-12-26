--- tests/unit/ai/ui/menu/triggers/test_hotkey_binding.lua

--- ==============================================================================
--- MODULE: Trigger Hotkey Binding
--- DESCRIPTION:
--- States which modifier lists the owner accepts, how a handle is staged silently
--- before it may deliver, and which diagnostic each refused step leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator, only = Ports.with_orchestrator, Ports.only

helpers.describe("trigger orchestrator construction", function()
	helpers.it("answers an empty owner for a missing context and says why", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.module.new(nil), {})
			helpers.assert_eq(fixture.logs(), {"error: M.new(): ctx must be a table — module non-functional."})
		end)
	end)
end)

helpers.describe("trigger hotkey binding", function()
	helpers.it("stages a disabled handle that delivers only once activated", function()
		with_orchestrator({}, function(fixture)
			local pressed = {}
			local handle = fixture.owner.bind_hotkey({"ctrl", "shift"}, "k", function(...)
				pressed[#pressed + 1] = table.pack(...)
				return "handled"
			end)
			helpers.assert_true(handle ~= nil and handle == fixture.handles[1])
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+Shift+K", "disable h1"})
			helpers.assert_eq(fixture.logs(), {
				"debug: Attempting hotkey bind: mods=ctrl+shift, key=k",
				"debug: Hotkey created successfully: ctrl+shift+k",
			})
			helpers.assert_eq(fixture.press(handle, "early"), false)
			helpers.assert_eq(pressed, {})

			helpers.assert_eq(fixture.owner.activate_hotkey(handle), true)
			helpers.assert_eq(fixture.calls(), {"enable h1"})
			helpers.assert_eq(fixture.press(handle, "a", nil, "c"), "handled")
			helpers.assert_eq(pressed, {{n = 3, "a", nil, "c"}})
		end)
	end)

	helpers.it("accepts every modifier spelling and a chord without modifiers", function()
		for _, case in ipairs({
			{{" CMD ", "option"}, "bind Cmd+Alt+K"},
			{{"control", "alt", "shift"}, "bind Ctrl+Alt+Shift+K"},
			{{}, "bind K"},
		}) do
			with_orchestrator({}, function(fixture)
				local handle = fixture.owner.bind_hotkey(case[1], "k", function() end)
				-- The chord grammar names modifiers without surrounding spaces
				if case[1][1] == " CMD " then
					helpers.assert_nil(handle)
					helpers.assert_eq(only(fixture.logs(), "error"), {
						"error: LLM shortcut chord construction refused: unknown modifier:  CMD .",
						"error: Hotkey binding failed for  CMD +option+k.",
					})
				else
					helpers.assert_true(handle == fixture.handles[1] and handle ~= nil)
					helpers.assert_eq(fixture.calls()[1], case[2])
				end
			end)
		end
		with_orchestrator({}, function(fixture)
			helpers.assert_type(fixture.owner.bind_hotkey(nil, "k", function() end), "table")
			helpers.assert_eq(fixture.logs(), {
				"debug: Attempting hotkey bind: mods=nil, key=k",
				"debug: Hotkey created successfully: +k",
			})
		end)
	end)

	helpers.it("refuses a modifier list that is not a dense list of known names", function()
		for index, mods in ipairs({
			"ctrl", {7}, {"hyper"}, {"ctrl", extra = "alt"},
			{"ctrl", nil, "alt"},
			{"ctrl", nil, "alt", [1.5] = "shift"},
			{"ctrl", nil, "alt", [0] = "shift"},
			{"ctrl", nil, "alt", [9] = "shift"},
		}) do
			with_orchestrator({}, function(fixture)
				helpers.assert_nil(fixture.owner.bind_hotkey(mods, "k", function() end), "case " .. index)
				helpers.assert_eq(fixture.calls(), {})
				helpers.assert_eq(fixture.logs(), {"warn: Hotkey bind refused malformed modifiers."})
			end)
		end
	end)
end)

helpers.describe("trigger hotkey binding, part 2", function()
	helpers.it("names the missing key of a chord it cannot build", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, nil, function() end))
			helpers.assert_nil(fixture.owner.bind_hotkey(nil, nil, function() end))
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.logs(), {
				"debug: Attempting hotkey bind: mods=ctrl, key=nil",
				"error: LLM shortcut chord construction refused: a chord must name a key.",
				"error: Hotkey binding failed for ctrl+.",
				"debug: Attempting hotkey bind: mods=nil, key=nil",
				"error: LLM shortcut chord construction refused: a chord must name a key.",
				"error: Hotkey binding failed for +.",
			})
		end)
	end)

	helpers.it("binds nothing when the chord formatter raises or answers nonsense", function()
		local Chord = require("keyboard.engine.chord")
		local format = Chord.format
		for index, case in ipairs({
			{function() error("format exploded", 0) end, "format exploded <traceback>"},
			{function() return "" end, "."},
			{function() return 7, "not a chord" end, "not a chord."},
		}) do
			with_orchestrator({}, function(fixture)
				Chord.format = case[1]
				local ok, handle = pcall(fixture.owner.bind_hotkey, {"ctrl"}, "k", function() end)
				Chord.format = format
				helpers.assert_eq({ok, handle}, {true}, "case " .. index)
				helpers.assert_eq(fixture.calls(), {})
				helpers.assert_eq(only(fixture.logs(), "error")[1],
					"error: LLM shortcut chord construction refused: " .. case[2])
			end)
		end
	end)

	helpers.it("reports the registrar's own refusal of a chord", function()
		for _, case in ipairs({{"nil", "nil."}, {false, "false."}, {"throw", "bind exploded <traceback>"}}) do
			with_orchestrator({}, function(fixture)
				fixture.plan("bind", case[1])
				helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
				helpers.assert_eq(fixture.calls(), {"bind Ctrl+K"})
				helpers.assert_eq(only(fixture.logs(), "error"), {
					"error: LLM shortcut acquisition refused for Ctrl+K: " .. case[2],
					"error: Hotkey binding failed for ctrl+k.",
				})
			end)
		end
	end)

	helpers.it("releases a candidate it cannot silence and binds the next one", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("disable", false)
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+K", "disable h1", "disable h1", "unbind h1"})
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: LLM shortcut candidate staging refused: false.",
				"error: Hotkey binding failed for ctrl+k.",
			})
			helpers.assert_eq(fixture.owner.activate_hotkey(fixture.handles[1]), false,
				"a released candidate is no longer owned")
			helpers.assert_type(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end), "table")
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+K", "disable h2"})
		end)
	end)
end)

helpers.describe("trigger hotkey binding, part 3", function()
	helpers.it("retries a retained candidate before it binds anything else", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("disable", "throw", "nil")
			fixture.plan("unbind", false, false, true)
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
			fixture.calls()
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: LLM shortcut candidate staging refused: disable exploded <traceback>",
				"error: Rejected LLM shortcut candidate disable refused: nil.",
				"error: Rejected LLM shortcut candidate delete refused: false.",
				"error: Hotkey binding failed for ctrl+k.",
			})
			helpers.assert_nil(fixture.owner.configuration_snapshot())

			helpers.assert_nil(fixture.owner.bind_hotkey({"alt"}, "j", function() end))
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1"})
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Retained LLM shortcut cleanup delete refused: false.",
				"error: LLM shortcut cleanup remains pending for 1 exact handle(s).",
			})

			helpers.assert_type(fixture.owner.bind_hotkey({"alt"}, "j", function() end), "table")
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1", "bind Alt+J", "disable h2"})
			helpers.assert_eq(only(fixture.logs(), "error"), {})
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})
		end)
	end)

	helpers.it("refuses to activate a handle it does not own or cannot enable", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.activate_hotkey({id = "foreign"}), false)
			helpers.assert_eq(fixture.owner.activate_hotkey(nil), false)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.logs(), {
				"error: Cannot activate an unowned LLM hotkey handle.",
				"error: Cannot activate an unowned LLM hotkey handle.",
			})
			local handle = fixture.owner.bind_hotkey({"ctrl"}, "k", function() return "handled" end)
			fixture.forget()
			fixture.plan("enable", false)
			helpers.assert_eq(fixture.owner.activate_hotkey(handle), false)
			helpers.assert_eq(fixture.logs(), {"error: LLM shortcut activation refused: false."})
			helpers.assert_eq(fixture.press(handle), false)
		end)
	end)

	helpers.it("says so when the registrar lacks a lifecycle call", function()
		with_orchestrator({}, function(fixture)
			local registrar = package.loaded["platform.input.hotkey_registrar"]
			registrar.setEnabled = nil
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+K", "unbind h1"})
			helpers.assert_eq(only(fixture.logs(), "error")[1],
				"error: LLM shortcut candidate staging refused because its lifecycle callback is unavailable.")
		end)
	end)
end)
