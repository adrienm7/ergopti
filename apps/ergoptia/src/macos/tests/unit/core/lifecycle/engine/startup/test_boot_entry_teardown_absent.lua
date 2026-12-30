--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_teardown_absent.lua

--- ==============================================================================
--- MODULE: Root Teardown With Owners Missing Or Answering Late
--- DESCRIPTION:
--- A session that never loaded an owner still ends; an owner that answers at
--- once, late or with an error is counted once; and the reload trail names a
--- step as failed only when it failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local CRUMB = "diagnostics.adapters.reload_breadcrumb"
local MENU_LLM = "ai.ui.menu"
local OWNERS = { { label = "MLX", method = "stop_mlx_server" },
	{ label = "Owned Ollama", method = "retire_owned_ollama" } }

local function answer_true() return true end

--- One teardown pass, its answers recorded in `world.ready`.
local function pass(world)
	return world.coordinator.teardown("reload", function(settled) world.ready[#world.ready + 1] = settled end)
end

local function ended(world)
	world.journal, world.logs, world.ready = {}, {}, {}
	return world
end

--- The AI menu a session loaded, one of its stops replaced.
local function llm_menu(method, stop)
	local menu = { stop_mlx_server = function(done) done(true) return true end,
		retire_owned_ollama = function(done) done(true) return true end,
		terminate_helper_processes = answer_true, terminate_orphan_mlx_server = answer_true }
	menu[method] = stop
	return menu
end

--- The steps the reload trail names as failed.
local function failed_steps(world)
	local failed = {}
	for _, args in ipairs(world:calls(CRUMB .. ".record")) do
		if args[2]:find("^failed_") then failed[#failed + 1] = args[2] end
	end
	return failed
end

helpers.describe("a session without an owner", function()
	for _, case in ipairs({
		{ name = "the launcher guard", options = { env = { ERGOPTI_LAUNCHER_PID = false },
			refuse = { ["core.lifecycle.engine.launcher_guard"] = true } } },
		{ name = "the remap engine", options = { refuse = { ["keyboard.engine"] = true } } },
		{ name = "the gestures", options = { preload_raw = { ["gestures.engine"] = true } } },
		{ name = "the expander", options = { preload_raw = { ["hotstrings.engine.expander"] = true } } },
		{ name = "the shortcuts", options = { preload_raw = { ["shortcuts.engine"] = true } } },
	}) do
		helpers.it("ends without " .. case.name, function()
			local world = ended(World.booted(case.options))
			helpers.assert_eq(pass(world), true)
			helpers.assert_eq(failed_steps(world), {})
			helpers.assert_nil(world:logged("error", ""))
		end)
	end

	helpers.it("ends from the first-run wizard, which loaded almost none", function()
		local world = World.booted({ modules = { ["onboarding.ui"] = { should_run = answer_true } } })
		for _, name in ipairs({ "menu.ui", "diagnostics.ui.report_shortcut", "core.lifecycle.engine.driver_control" }) do
			world.loaded[name] = nil
		end
		ended(world)
		helpers.assert_eq(pass(world), true)
		helpers.assert_eq(failed_steps(world), {})
	end)
end)

helpers.describe("an awaited owner", function()
	for _, owner in ipairs(OWNERS) do
		--- Passes until the owner under test has been asked.
		local function reach(world)
			local accepted, state
			for _ = 1, 3 do
				accepted, state = pass(world)
				if world:called(MENU_LLM .. "." .. owner.method) then break end
			end
			return accepted, state
		end

		helpers.it("keeps " .. owner.label .. " pending on every pass until it answers", function()
			local done
			local world = ended(World.booted({ preload = { [MENU_LLM] = llm_menu(owner.method, function(answer)
				done = answer
				return true
			end) } }))
			reach(world)
			helpers.assert_eq({ pass(world) }, { true, "pending" })
			done(true)
			helpers.assert_nil(world:logged("error", ""))
		end)

		helpers.it("takes the answer " .. owner.label .. " gives at once, whatever it returns after", function()
			local world = ended(World.booted({ preload = { [MENU_LLM] = llm_menu(owner.method, function(answer)
				answer(true)
				error("late")
			end) } }))
			helpers.assert_eq({ reach(world) }, { true, "pending" })
			helpers.assert_nil(world:logged("error", ""))
			helpers.assert_nil(world:logged("debug", owner.label .. " teardown is awaiting"))
		end)
	end

	helpers.it("is not looked for again once the session was found without it", function()
		local world = ended(World.booted({ modules = { ["gestures.engine"] = { stop = function() return false end } } }))
		helpers.assert_eq(pass(world), false)
		world.loaded[MENU_LLM] = { stop_mlx_server = function() world:record("asked") return true end,
			retire_owned_ollama = function() world:record("asked") return true end,
			terminate_helper_processes = answer_true }
		helpers.assert_eq(pass(world), false)
		helpers.assert_eq(world:called("asked"), false)
	end)
end)

helpers.describe("the trail of a step", function()
	helpers.it("is not failed when the owner answers nothing", function()
		local world = ended(World.booted({ modules = { ["gestures.engine"] = { stop = function() return nil end } } }))
		helpers.assert_eq(pass(world), true)
		helpers.assert_eq(failed_steps(world), {})
		helpers.assert_nil(world:logged("error", ""))
	end)

	helpers.it("keeps the owner's own error, without a place of the entry point before it", function()
		local errors = {}
		local world = World.booted({ modules = {
			["gestures.engine"] = { stop = function() error("tap gone", 0) end },
			["diagnostics.engine.reports.error_description"] = { describe = function(err)
				errors[#errors + 1] = err
				return tostring(err)
			end },
		} })
		ended(world)
		helpers.assert_eq(pass(world), false)
		helpers.assert_eq(failed_steps(world), { "failed_step_gestures" })
		helpers.assert_eq(errors[1]:sub(1, #"tap gone"), "tap gone")
	end)
end)
