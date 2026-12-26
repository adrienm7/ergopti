--- tests/unit/shortcuts/manager/test_manager_reports.lua

--- ==============================================================================
--- MODULE: What The Shortcuts Manager Reports (Linux)
--- DESCRIPTION:
--- A refusal or an ending names its reason, and an action that needs nothing
--- from the focused field or the desktop does not ask them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

local ENDED = "OFF (%s)."

--- A manager whose capture owner counts how often it is asked.
local function counting(body)
	Fixture.with(nil, function(world, manager)
		local asked = { owner = 0, current = 0 }
		manager.init({ persist = false, enabled = true, capture_text_owner = function()
			asked.owner = asked.owner + 1
			return { current = function() asked.current = asked.current + 1 return true end,
				cached = function() return true end }
		end })
		body(world, manager, asked)
	end)
end

helpers.describe("shortcuts manager: what it asks the desktop", function()
	helpers.it("asks a retired field nothing more", function()
		counting(function(_, manager, asked)
			local publication = manager.capture_text_destination()
			manager.set_enabled(true)
			local before = asked.current
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(asked.current, before)
		end)
	end)

	helpers.it("asks for no field while the configuration is held", function()
		Fixture.with_config(nil, function(path)
			counting(function(_, manager, asked)
				manager.init({ persist = true, config_path = path, capture_text_owner = function()
					asked.owner = asked.owner + 1
				end })
				manager.acquire_configuration({})
				helpers.assert_nil(manager.capture_text_destination())
				helpers.assert_eq(asked.owner, 0)
			end)
		end)
	end)

	helpers.it("asks for no field to press a named key or to refuse a value", function()
		counting(function(world, manager, asked)
			local send_key = manager.action_handlers()["send_key"]
			helpers.assert_eq(send_key(nil, "tab"), true)
			helpers.assert_eq(send_key(nil, "no key"), false)
			helpers.assert_eq(asked.owner, 0)
			helpers.assert_eq(#world.codes, 1)
		end)
	end)

	helpers.it("types no stored text when the field appears after the action began", function()
		Fixture.with(nil, function(world, manager)
			local asked = 0
			manager.init({ persist = false, enabled = true, capture_text_owner = function()
				asked = asked + 1
				if asked > 1 then return world.destination end
			end })
			helpers.assert_eq(manager.action_handlers()["send_text"](nil, "Bonjour"), false)
			helpers.assert_eq(world.injected, {})
		end)
	end)

	for name, metrics in pairs({ ["that cannot record"] = {}, ["that do not load"] = false }) do
		helpers.it("looks for no application with metrics " .. name, function()
			Fixture.with(nil, function(world, manager)
				local queried = 0
				package.loaded["platform.focus.window_info"] = { focused_app_id = function() queried = queried + 1 end }
				package.loaded["metrics.engine.keystats"] = metrics or nil
				if not metrics then
					package.preload["metrics.engine.keystats"] = function() error("metrics missing") end
				end
				helpers.assert_eq(manager.select_line(), true)
				helpers.assert_eq(queried, 0)
				helpers.assert_eq(world.records, {})
			end)
		end)
	end
end)

helpers.describe("shortcuts manager: the reasons it gives", function()
	helpers.it("logs under its own module name", function()
		local modules = {}
		Fixture.with({ prepare = function()
			package.loaded["core.logger.engine.shim"] = setmetatable({}, { __index = function()
				return function(module_name) modules[module_name] = true end
			end })
		end }, function(_, manager)
			for name in pairs(modules) do modules[name] = nil end
			manager.set_enabled(true)
			helpers.assert_eq(modules, { ["shortcuts.engine.manager"] = true })
		end)
	end)

	helpers.it("says why CapsWord ended", function()
		Fixture.with(nil, function(world, manager)
			manager.toggle_caps_word()
			manager.set_enabled(false)
			helpers.assert_true(world.logged("info", ENDED:format("shortcuts disabled")))
			manager.set_enabled(true)
			manager.toggle_caps_word()
			manager.init({ persist = false, enabled = true })
			helpers.assert_true(world.logged("info", ENDED:format("shortcuts re-initialised")))
		end)
	end)

	helpers.it("types the line's parentheses as keys, erasing nothing", function()
		Fixture.with(nil, function(world, manager)
			manager.surround_line_with_parens()
			for _, typed in ipairs(world.injected) do
				helpers.assert_eq({ typed.backspaces, typed.flag }, { 0, false })
			end
			helpers.assert_eq(#world.injected, 2)
		end)
	end)

	helpers.it("names the action and the caller of a bad sticky id", function()
		Fixture.with(nil, function(_, manager)
			local function call()
				local codes = manager.sticky_codes("sticky_ctrl_fn")
				return codes
			end
			local _, message = pcall(call)
			helpers.assert_true(message:find("unknown sticky modifier fn in sticky_ctrl_fn", 1, true) ~= nil, message)
			helpers.assert_true(message:find("test_manager_reports.lua:", 1, true) ~= nil, message)
		end)
	end)

	helpers.it("names the module in a vocabulary failure", function()
		Fixture.with(nil, function(_, manager)
			local writer = require("core.text.engine.toml_codec.writer")
			local body, status = "{}", "ok"
			package.loaded["core.text.engine.toml_codec.writer"] = setmetatable(
				{ read_classified = function() return body, status end }, { __index = writer })
			local _, message = pcall(manager.send_vocabulary)
			helpers.assert_true(tostring(message):find("shortcuts: ", 1, true) ~= nil, tostring(message))
			status = "error"
			_, message = pcall(manager.send_vocabulary)
			helpers.assert_true(tostring(message):find("shortcuts: cannot read", 1, true) ~= nil, tostring(message))
		end)
	end)
end)

helpers.describe("shortcuts manager: bad start and bad candidates", function()
	helpers.it("starts with no options and with options that are no table", function()
		Fixture.with({ init = false }, function(_, manager)
			manager.init()
			helpers.assert_eq(manager.wrap_selection_epoch(), 1)
			manager.init("options")
			helpers.assert_eq(manager.wrap_selection_epoch(), 2)
		end)
	end)

	helpers.it("accepts a switch in memory before the start", function()
		Fixture.with({ init = false }, function(_, manager)
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_eq(manager.is_enabled(), true)
		end)
	end)

	helpers.it("says which start option or saved value is wrong", function()
		Fixture.with({ init = false }, function(_, manager)
			local function refused(call, argument, message)
				local ok, detail = pcall(call, argument)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(detail):find(message, 1, true) ~= nil, tostring(detail))
			end
			refused(manager.init, { enabled = 1 }, "shortcuts enabled override must be a boolean")
			refused(manager.init, { capture_text_owner = 1 }, "shortcuts text destination capture must be a function")
			refused(manager.configuration_candidate, { shortcuts = 1 }, "shortcut section is malformed")
			refused(manager.configuration_candidate, { shortcuts = { enabled = 1 } }, "shortcut switches must be boolean")
			refused(manager.configuration_candidate, { shortcuts = { personal = 1 } }, "personal switches must be booleans")
		end)
	end)

	for _, key in ipairs({ "shortcuts.enabled", "shortcuts.wrap_text_if_selected" }) do
		helpers.it("names the manifest default it cannot accept: " .. key, function()
			local ok, message = pcall(Fixture.with, { init = false, prepare = function()
				local real = require("menu.engine.manifest_reader")
				package.loaded["menu.engine.manifest_reader"] = setmetatable({ default_for = function(path)
					if path == key then return "yes" end
					return real.default_for(path)
				end }, { __index = real })
			end }, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("The manifest default for " .. key, 1, true) ~= nil,
				tostring(message))
		end)
	end

	for _, value in ipairs({ 5, true }) do
		helpers.it("refuses a captured field that is " .. tostring(value), function()
			Fixture.with({ init = { capture_text_owner = function() return value end } }, function(_, manager)
				helpers.assert_nil(manager.capture_text_destination())
			end)
		end)
	end

	helpers.it("loads no catalogue with a JSON module that is a number", function()
		Fixture.with({ init = false, prepare = function()
			package.loaded["core.text.engine.json"] = 5
		end }, function(world, manager)
			helpers.assert_eq(manager.get_wrap_pairs(), {})
			helpers.assert_true(world.logged("error", "JSON decoder unavailable"))
		end)
	end)
end)
