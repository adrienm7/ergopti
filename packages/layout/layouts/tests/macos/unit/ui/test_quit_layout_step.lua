--- tests/unit/layouts/ui/test_quit_layout_step.lua

--- ==============================================================================
--- MODULE: Quit Layout Step — Once Only, Never In The Way
--- DESCRIPTION:
--- The teardown step is run again by every retried teardown: whatever way the
--- first run ended, the layout is not switched a second time, the readiness
--- callback fires at most once, and only a real failure is reported as an error.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A quit step over a counted menu resolver and error log.
--- @param menu any What resolve_menu answers.
--- @return table world { step, resolved, errors }
local function make_step(menu)
	local QuitLayout = helpers.load_with_stubs("layouts.ui.menu.quit_layout")
	local world = { resolved = 0, errors = 0 }
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	world.step = QuitLayout.create({
		resolve_menu = function() world.resolved = world.resolved + 1; return menu end,
		logger = logger,
	})
	return world
end

--- A menu whose switch is recorded and behaves as `body` says.
--- @param body function|nil body(on_done) -> state
--- @return table menu, table calls
local function menu_with(body)
	local calls = { count = 0 }
	return { apply_quit_layout = function(on_done)
		calls.count = calls.count + 1
		calls.on_done = on_done
		if body then return body(on_done) end
		return "pending"
	end }, calls
end

local function ready_counter()
	local seen = { count = 0 }
	return function(settled, detail)
		seen.count, seen.settled, seen.detail = seen.count + 1, settled, detail
	end, seen
end

helpers.describe("quit layout step: its dependencies", function()
	helpers.it("refuses to be built without a resolver and a logger", function()
		local QuitLayout = helpers.load_with_stubs("layouts.ui.menu.quit_layout")
		local resolve, logger = function() end, helpers.make_logger_stub()
		local cases = {
			{ "nothing", nil }, { "no table", "deps" },
			{ "no resolver", { logger = logger } }, { "no logger", { resolve_menu = resolve } },
			{ "neither", {} },
		}
		for _, case in ipairs(cases) do
			local ok, detail = pcall(QuitLayout.create, case[2])
			helpers.assert_eq(ok, false, case[1])
			helpers.assert_contains(tostring(detail), "quit_layout.create", case[1] .. " is named as the refusal")
		end
		helpers.assert_eq(type(QuitLayout.create({ resolve_menu = resolve, logger = logger }).run), "function")
	end)
end)

helpers.describe("quit layout step: nothing to switch", function()
	helpers.it("goes on quietly, once, when no menu can switch", function()
		for _, case in ipairs({ { "no menu", nil }, { "a menu without the switch", {} } }) do
			local world = make_step(case[2])
			local ready, seen = ready_counter()
			helpers.assert_eq(select("#", world.step.run("exit", ready)), 1, case[1])
			helpers.assert_nil(world.step.run("exit", ready), case[1])
			helpers.assert_eq(world.resolved, 1, case[1] .. ": the retried teardown asks nothing")
			helpers.assert_eq(seen.count, 0, case[1])
			helpers.assert_eq(world.errors, 0, case[1] .. " is not a failure")
		end
	end)

	helpers.it("goes on quietly when no switch is configured", function()
		local menu, calls = menu_with(function() return "none" end)
		local world = make_step(menu)
		local ready, seen = ready_counter()
		helpers.assert_nil(world.step.run("exit", ready))
		helpers.assert_nil(world.step.run("exit", ready))
		helpers.assert_eq(calls.count, 1)
		helpers.assert_eq(seen.count, 0)
		helpers.assert_eq(world.errors, 0)
	end)

	helpers.it("ignores a run that is not an exit, and still switches at the exit", function()
		local menu, calls = menu_with()
		local world = make_step(menu)
		helpers.assert_nil(world.step.run("reload", function() end))
		helpers.assert_nil(world.step.run(nil, function() end))
		helpers.assert_eq(calls.count, 0)
		helpers.assert_eq(world.step.run("exit", function() end), true)
		helpers.assert_eq(calls.count, 1)
	end)
end)

helpers.describe("quit layout step: without a readiness callback", function()
	helpers.it("starts the switch once and never again", function()
		local menu, calls = menu_with()
		local world = make_step(menu)
		helpers.assert_nil(world.step.run("exit", nil))
		helpers.assert_nil(world.step.run("exit", function() end))
		helpers.assert_eq(calls.count, 1, "an upgraded exit switches once")
		helpers.assert_eq(world.errors, 0)
	end)

	helpers.it("reports a switch that raises", function()
		local menu = menu_with(function() error("boom") end)
		local world = make_step(menu)
		helpers.assert_nil(world.step.run("exit", nil))
		helpers.assert_eq(world.errors, 1)
	end)
end)

helpers.describe("quit layout step: the readiness callback", function()
	helpers.it("is signalled once, however often the switch answers", function()
		local menu, calls = menu_with()
		local world = make_step(menu)
		local ready, seen = ready_counter()
		world.step.run("exit", ready)
		calls.on_done(true)
		calls.on_done(false, nil, "late")
		helpers.assert_eq(seen.count, 1)
		helpers.assert_eq(seen.settled, true)
		helpers.assert_eq(seen.detail, "quit-layout", "the coordinator is told which step settled")
		helpers.assert_eq(world.errors, 0, "an applied layout is not a failure")
	end)

	helpers.it("reports a readiness callback that raises", function()
		local menu, calls = menu_with()
		local world = make_step(menu)
		world.step.run("exit", function() error("coordinator gone") end)
		calls.on_done(true)
		helpers.assert_eq(world.errors, 1)
		helpers.assert_nil(world.step.run("exit", function() end), "the step is settled all the same")
	end)

	helpers.it("goes on, once, when the switch never becomes pending", function()
		local menu, calls = menu_with(function() return "none" end)
		local world = make_step(menu)
		helpers.assert_nil(world.step.run("exit", function() end))
		helpers.assert_nil(world.step.run("exit", function() end))
		helpers.assert_eq(calls.count, 1)
	end)
end)
