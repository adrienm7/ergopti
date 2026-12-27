--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_async_owners.lua

--- ==============================================================================
--- MODULE: Root Teardown Awaited Owner Tests
--- DESCRIPTION:
--- The pause layout and the model servers answer later: the teardown must keep
--- every other owner alive until each one has answered, and refuse an owner that
--- cannot be asked or says no.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local MENU_LLM = "ai.ui.menu"
local KEYMAP_STOP = "hotstrings.engine.expander.stop"

local function answer_true() return true end

--- The AI menu a session loaded, with the given MLX and Ollama stops.
local function llm_menu(fields)
	local menu = {
		stop_mlx_server = function(done) done(true); return true end,
		retire_owned_ollama = function(done) done(true); return true end,
		terminate_helper_processes = answer_true,
		terminate_orphan_mlx_server = answer_true,
	}
	for key, value in pairs(fields or {}) do menu[key] = value ~= World.ABSENT and value or nil end
	return menu
end

local function booted(menu, modules)
	local world = World.booted({ preload = { [MENU_LLM] = menu }, modules = modules })
	world.journal = {}
	world.logs = {}
	world.ready = {}
	return world
end

--- One teardown pass with a recording readiness callback.
local function pass(world, kind, ready)
	if ready == nil then
		ready = function(settled, detail)
			world.ready[#world.ready + 1] = { settled = settled, detail = detail }
			return true
		end
	end
	return world.coordinator.teardown(kind, ready or nil)
end

--- Passes until the owner has been asked: the ones before it answer at once, and
--- each answer asks for another pass.
local function reach(world, method, ready)
	local accepted, state
	for _ = 1, 3 do
		accepted, state = pass(world, "reload", ready)
		if world:called(MENU_LLM .. "." .. method) or state ~= "pending" then break end
	end
	return accepted, state
end

--- Passes until nothing is awaited any more.
local function finish(world)
	local accepted, state
	for _ = 1, 3 do
		accepted, state = pass(world, "reload")
		if state ~= "pending" then break end
	end
	return accepted, state
end

for _, owner in ipairs({
	{ label = "MLX", method = "stop_mlx_server" },
	{ label = "Owned Ollama", method = "retire_owned_ollama" },
}) do
	helpers.describe("root teardown awaits " .. owner.label, function()
		helpers.it("keeps every later owner alive until it answers", function()
			local done
			local world = booted(llm_menu({ [owner.method] = function(callback)
				done = callback
				return true
			end }))
			local accepted, state = reach(world, owner.method)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(state, "pending")
			helpers.assert_eq(world:called(KEYMAP_STOP), false)
			helpers.assert_true(world:logged("debug", owner.label .. " teardown is awaiting") ~= nil)

			accepted, state = pass(world, "reload")
			helpers.assert_eq(state, "pending")
			helpers.assert_eq(#world:calls(MENU_LLM .. "." .. owner.method), 1, "asked once while it is pending")

			local answers = #world.ready
			helpers.assert_eq(done(true, "stopped"), true)
			helpers.assert_eq(world.ready[answers + 1].settled, true)
			helpers.assert_eq(world.ready[answers + 1].detail, "stopped")
			accepted, state = finish(world)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(state, nil)
			helpers.assert_true(world:called(KEYMAP_STOP))
		end)

		helpers.it("asks again after it answered that it did not stop", function()
			local done
			local world = booted(llm_menu({ [owner.method] = function(callback)
				done = callback
				return true
			end }))
			reach(world, owner.method)
			local answers = #world.ready
			helpers.assert_eq(done(false, "alive"), false)
			helpers.assert_eq(world.ready[answers + 1].settled, false)
			helpers.assert_eq(done(true), false, "a second answer is ignored")
			helpers.assert_eq(#world.ready, answers + 1)
			pass(world, "reload")
			helpers.assert_eq(#world:calls(MENU_LLM .. "." .. owner.method), 2)
		end)

		helpers.it("counts only a literal true as stopped", function()
			local done
			local world = booted(llm_menu({ [owner.method] = function(callback)
				done = callback
				return true
			end }))
			reach(world, owner.method)
			done("yes")
			helpers.assert_eq(world.ready[#world.ready].settled, false)
		end)

		helpers.it("logs a readiness callback that raises", function()
			local done
			local world = booted(llm_menu({ [owner.method] = function(callback)
				done = callback
				return true
			end }))
			reach(world, owner.method, function() error("coordinator gone") end)
			helpers.assert_eq(done(true), false)
			helpers.assert_true(world:logged("error", owner.label .. " teardown readiness callback failed") ~= nil)
		end)
	end)

	helpers.describe(owner.label .. " cannot be asked or refuses", function()
		for _, refusal in ipairs({
			{ name = "it answers false", stop = function() return false end, said = "false" },
			{ name = "it raises", stop = function() error("no task") end, said = "no task" },
		}) do
			helpers.it("refuses the pass when " .. refusal.name, function()
				local world = booted(llm_menu({ [owner.method] = refusal.stop }))
				local accepted, state = reach(world, owner.method)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(state, nil)
				local line = world:logged("error", owner.label .. " teardown stop was refused")
				helpers.assert_contains(line, refusal.said)
				helpers.assert_eq(world:called(KEYMAP_STOP), false)
				pass(world, "reload")
				helpers.assert_eq(#world:calls(MENU_LLM .. "." .. owner.method), 2, "a refused stop is retried")
			end)
		end

		helpers.it("refuses an owner without its stop", function()
			local world = booted(llm_menu({ [owner.method] = World.ABSENT }))
			helpers.assert_eq(finish(world), false)
			helpers.assert_true(world:logged("error", owner.method .. " is unavailable") ~= nil)
			helpers.assert_eq(world:called(KEYMAP_STOP), false)
		end)

		helpers.it("refuses to ask without a way to hear the answer", function()
			local world = booted(llm_menu())
			helpers.assert_eq(pass(world, "reload", false), false)
			helpers.assert_true(world:logged("error", "readiness callback is unavailable") ~= nil)
		end)
	end)
end

helpers.describe("root teardown awaits the pause layout", function()
	local function quitting(apply)
		return World.booted({ modules = { ["menu.ui"] = {
			start = function() return "menubar" end,
			apply_quit_layout = apply,
		} } })
	end

	helpers.it("holds the whole teardown of a quit until the layout is applied", function()
		local settle
		local world = quitting(function(on_done)
			settle = on_done
			return "pending"
		end)
		world.journal, world.ready = {}, {}
		local accepted, state = pass(world, "exit")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(state, "pending")
		helpers.assert_eq(world:called("core.fs.adapters.storage.set"), false)
		settle(true)
		helpers.assert_eq(world.ready[1].detail, "quit-layout")
		accepted, state = pass(world, "exit")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(state, nil)
		helpers.assert_true(world:called(KEYMAP_STOP))
	end)

	helpers.it("leaves the layout alone on a reload", function()
		local world = quitting(function() return "pending" end)
		world.journal = {}
		local _, state = pass(world, "reload")
		helpers.assert_eq(state, nil)
		helpers.assert_eq(world:called("menu.ui.apply_quit_layout"), false)
	end)
end)
