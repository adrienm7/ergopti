--- tests/unit/hotstrings/ui/test_config_window_batches.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window Batches Test (Linux driver)
--- DESCRIPTION:
--- « All grey » and « reset all » write many overrides: they stop at the first
--- refused write, never reach a configuration or page that replaced the one the
--- user acted on, and say what happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.config_window_world")

local FAILED = "healthcheck.status.failed"
local CATEGORIES = { rolls = { sections_order = { "hc", "sx" } } }

local function run(body, categories) World.run(categories or CATEGORIES, body) end

--- Sends a batch action and returns its answer and its error lines.
local function send(world, action, context)
	local result
	local lines = Seams.logs(function()
		result = world.bridge.on_message({ action = action }, world.state, context)
	end)
	return result, Seams.level(lines, "error")
end

helpers.describe("config window: all grey", function()
	helpers.it("greys each category, clears its section colours and redraws", function()
		for _, with_context in ipairs({ true, false }) do
			run(function(world)
				local result, errors = send(world, "set_all_grey", with_context and world.context() or nil)
				helpers.assert_eq(result, true)
				helpers.assert_eq(#errors, 0)
				helpers.assert_eq(world.writes, {
					{ category = "rolls", field = "color", value = "#6e6e73" },
					{ category = "rolls", section = "hc", field = "color" },
					{ category = "rolls", section = "sx", field = "color" },
				})
				helpers.assert_eq(#world.pushes, 1)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)

	helpers.it("greys a category that declares no sections", function()
		run(function(world)
			send(world, "set_all_grey")
			helpers.assert_eq(#world.writes, 2)
		end, { plain = "no metadata", other = {} })
	end)

	helpers.it("stops at the first refusal, redraws and notifies", function()
		for _, refusal in ipairs({ function() return false end, function() return "yes" end,
			function() error("disk full", 0) end }) do
			run(function(world)
				local calls = 0
				world.config.set_override = function() calls = calls + 1; return refusal() end
				local result, errors = send(world, "set_all_grey", world.context())
				helpers.assert_eq(result, { grey = false })
				helpers.assert_eq({ calls, #world.pushes, #errors }, { 1, 1, 1 })
				helpers.assert_eq(world.notices, { FAILED })
			end)
		end
	end)

	helpers.it("stops at a refused section colour, after the category was painted", function()
		run(function(world)
			local calls = 0
			world.config.set_override = function() calls = calls + 1; return calls == 1 end
			helpers.assert_eq((send(world, "set_all_grey", world.context())), { grey = false })
			helpers.assert_eq(calls, 2)
			helpers.assert_eq(world.notices, { FAILED })
		end)
	end)

end)

helpers.describe("config window: all grey, refusals", function()
	helpers.it("never counts a locked personal file as painted", function()
		local id = World.personal_id("mine.toml")
		for _, rendered in ipairs({ false, true }) do
			run(function(world)
				local binding = World.binding("/fixture/mine.toml")
				world.config.personal_file_scope_binding = function() return binding end
				if rendered then
					Seams.logs(function() world.send("ready", world.context()) end)
					binding.live = false
				end
				helpers.assert_eq((send(world, "set_all_grey", world.context())), { grey = false }, tostring(rendered))
				helpers.assert_eq(#world.writes, 0)
			end, { [id] = {} })
		end
	end)

	helpers.it("refuses a neutral colour or a catalogue it cannot use", function()
		for _, spoil in ipairs({
			function(config) config.get_neutral_color = function() return "grey" end end,
			function(config) config.get_categories = function() return "none" end end,
		}) do
			run(function(world)
				spoil(world.config)
				local result = send(world, "set_all_grey", world.context())
				helpers.assert_eq(result, { grey = false })
				helpers.assert_eq(#world.writes, 0)
				helpers.assert_eq(world.notices, { FAILED })
			end)
		end
	end)

	helpers.it("survives a refusal with nobody to notify, or a notifier that fails", function()
		for _, notifier in ipairs({ false, function() error("no daemon", 0) end }) do
			run(function(world)
				world.state.notify_error = notifier or nil
				world.config.set_override = function() return false end
				helpers.assert_eq((send(world, "set_all_grey")), { grey = false })
			end)
		end
	end)

	helpers.it("says which functions are missing and changes nothing", function()
		for _, name in ipairs({ "get_categories", "get_neutral_color", "set_override" }) do
			run(function(world)
				world.config[name] = nil
				local result, errors = send(world, "set_all_grey", world.context())
				helpers.assert_true(errors[1]:find("set_all_grey", 1, true) ~= nil, name)
				-- Without the catalogue the page itself cannot be rebuilt.
				local drawn = name ~= "get_categories"
				helpers.assert_eq(result, drawn, name)
				helpers.assert_eq({ #world.writes, #world.pushes }, { 0, drawn and 1 or 0 }, name)
			end)
		end
		for _, state in ipairs({ {}, { config = "none" } }) do
			run(function(world)
				world.state = state
				local _, errors = send(world, "set_all_grey")
				helpers.assert_true(errors[1]:find("set_all_grey", 1, true) ~= nil)
			end)
		end
		run(function(world)
			Seams.logs(function() world.bridge.on_message({ action = "set_all_grey" }, nil, nil) end)
			helpers.assert_eq(#world.pushes, 1)
		end)
	end)
end)

helpers.describe("config window: all grey and a changing owner", function()
	--- Runs all grey while `spoil` fires inside the getter or setter named.
	local function replaced(name, spoil, check)
		run(function(world)
			local original = world.config[name]
			local function spoiled(...)
				local answer = original(...)
				spoil(world)
				return answer
			end
			world.config[name] = spoiled
			local result = send(world, "set_all_grey", world.context())
			check(world, result)
		end)
	end

	local SPOILS = {
		configuration = function(world) world.state.config = World.config({}, world) end,
		writer = function(world) world.state.config.set_override = function() error("foreign writer", 0) end end,
		page = function(world) world.epoch = 6 end,
	}

	helpers.it("writes nothing more once the owner changed, and leaves the successor page alone", function()
		for what, spoil in pairs(SPOILS) do
			for _, name in ipairs({ "get_neutral_color", "get_categories", "set_override" }) do
				replaced(name, spoil, function(world, result)
					local label = what .. " during " .. name
					helpers.assert_eq(result, { grey = false }, label)
					helpers.assert_eq(#world.writes, name == "set_override" and 1 or 0, label)
					helpers.assert_eq({ #world.pushes, #world.notices }, { 0, 0 }, label)
				end)
			end
		end
	end)

	helpers.it("reads nothing more once the owner changed", function()
		replaced("get_neutral_color", SPOILS.page, function(world)
			helpers.assert_eq(#world.writes, 0)
		end)
		run(function(world)
			local neutral = world.config.get_neutral_color
			world.config.get_neutral_color = function() world.epoch = 6; return neutral() end
			world.config.get_categories = function() error("a retired batch read the catalogue", 0) end
			helpers.assert_eq((send(world, "set_all_grey", world.context())), { grey = false })
		end)
	end)

	helpers.it("does not notify when the redraw retired the page", function()
		run(function(world)
			world.config.set_override = function() return false end
			local evaluate = world.manager.eval_js
			world.manager.eval_js = function(...) world.epoch = 6; return evaluate(...) end
			send(world, "set_all_grey", world.context())
			helpers.assert_eq({ #world.pushes, #world.notices }, { 1, 0 })
		end)
	end)
end)

helpers.describe("config window: reset all", function()
	helpers.it("clears every category and section, then redraws", function()
		for _, with_context in ipairs({ true, false }) do
			run(function(world)
				local result = send(world, "reset_all", with_context and world.context() or nil)
				helpers.assert_eq(result, true)
				helpers.assert_eq(world.cleared, { "rolls/nil", "rolls/hc", "rolls/sx" })
				helpers.assert_eq({ #world.pushes, #world.notices }, { 1, 0 })
			end)
		end
		run(function(world)
			send(world, "reset_all")
			helpers.assert_eq(world.cleared, { "plain/nil" })
		end, { plain = "no metadata" })
	end)

	helpers.it("redraws without clearing when it cannot enumerate or clear", function()
		for _, name in ipairs({ "get_categories", "clear_override" }) do
			run(function(world)
				world.config[name] = nil
				local drawn = name ~= "get_categories"
				helpers.assert_eq((send(world, "reset_all")), drawn, name)
				helpers.assert_eq({ #world.cleared, #world.pushes }, { 0, drawn and 1 or 0 }, name)
			end)
		end
		run(function(world)
			Seams.logs(function() world.bridge.on_message({ action = "reset_all" }, {}, nil) end)
			helpers.assert_eq(#world.pushes, 1)
		end)
		run(function(world)
			world.config.get_categories = function() return nil end
			helpers.assert_eq((send(world, "reset_all")), { reset = false })
			helpers.assert_eq(#world.pushes, 0)
		end)
	end)

	helpers.it("stops at a clear that did not happen, redraws and notifies", function()
		for _, refusal in ipairs({ function() return false end, function() return "yes" end,
			function() error("disk full", 0) end }) do
			for _, with_context in ipairs({ true, false }) do
				run(function(world)
					local calls = 0
					world.config.clear_override = function() calls = calls + 1; return refusal() end
					local result, errors = send(world, "reset_all", with_context and world.context() or nil)
					helpers.assert_eq(result, { reset = false })
					helpers.assert_eq({ calls, #world.pushes, #errors }, { 1, 1, 1 })
					helpers.assert_eq(world.notices, { FAILED })
				end)
			end
		end
	end)

end)

helpers.describe("config window: reset all, refusals", function()
	helpers.it("survives a refusal with nobody to notify, or a notifier that fails", function()
		for _, notifier in ipairs({ false, function() error("no daemon", 0) end }) do
			run(function(world)
				world.state.notify_error = notifier or nil
				world.config.clear_override = function() return false end
				helpers.assert_eq((send(world, "reset_all")), { reset = false })
			end)
		end
	end)

	helpers.it("never clears a replaced configuration, writer or page", function()
		for what, spoil in pairs({
			configuration = function(world) world.state.config = World.config({}, world) end,
			writer = function(world) world.state.config.clear_override = function() error("foreign", 0) end end,
			page = function(world) world.epoch = 6 end,
		}) do
			run(function(world)
				local calls = 0
				world.config.clear_override = function()
					calls = calls + 1
					spoil(world)
					return true
				end
				local result = send(world, "reset_all", world.context())
				helpers.assert_eq(result, { reset = false }, what)
				helpers.assert_eq(calls, 1, what)
				helpers.assert_eq(#world.notices, what == "page" and 0 or 1, what)
				helpers.assert_eq(#world.pushes, what == "page" and 0 or 1, what .. ": a successor page is left alone")
			end)
		end
	end)

	helpers.it("does not notify when the redraw retired the page", function()
		run(function(world)
			world.config.clear_override = function() return false end
			local evaluate = world.manager.eval_js
			world.manager.eval_js = function(...) world.epoch = 6; return evaluate(...) end
			send(world, "reset_all", world.context())
			helpers.assert_eq({ #world.pushes, #world.notices }, { 1, 0 })
		end)
	end)

	helpers.it("refuses the whole reset when a personal file is present, and says why", function()
		local categories = { rolls = {}, [World.personal_id("mine.toml")] = {} }
		for _, case in ipairs({ { context = true, notices = 1 }, { context = false, notices = 1 },
			{ context = true, retired = true, notices = 0 }, { context = true, silent = true, notices = 0 } }) do
			run(function(world)
				local context = case.context and world.context() or nil
				if case.retired then world.epoch = 6 end
				if case.silent then world.state.notify_error = nil end
				local result, errors = send(world, "reset_all", context)
				helpers.assert_eq(result, { reset = false })
				helpers.assert_eq(#errors, 1)
				helpers.assert_eq({ #world.cleared, #world.notices }, { 0, case.notices })
				if case.notices == 1 then helpers.assert_eq(world.notices[1], "hs_config.reset_all_personal_unavailable") end
			end, categories)
		end
		run(function(world)
			world.state.notify_error = function() error("no daemon", 0) end
			helpers.assert_eq((send(world, "reset_all")), { reset = false })
		end, categories)
	end)
end)
