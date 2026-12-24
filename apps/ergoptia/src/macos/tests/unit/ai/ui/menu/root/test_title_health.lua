--- tests/unit/ai/ui/menu/root/test_title_health.lua

--- ==============================================================================
--- MODULE: AI Menu Title Health
--- DESCRIPTION:
--- The dot of the AI title: green once the backend is ready, yellow while its
--- server answers but the model still loads, red otherwise, none while the AI is
--- off or paused. The probe behind it writes only for the state that sent it.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local READY, WARMING, UNREACHABLE, NONE =
	"menu.llm.title 🟢", "menu.llm.title 🟡", "menu.llm.title 🔴", "menu.llm.title"

--- Runs a case over an enabled Ollama menu.
--- @param callback function Receives the world.
--- @param state table|nil Persisted keys over the enabled state.
local function with_enabled(callback, state)
	local stored = { llm_enabled = true }
	for key, value in pairs(state or {}) do stored[key] = value end
	with_root({ state = stored }, callback)
end

--- Builds the menu and answers the probe it sent.
--- @param world table
--- @param status any HTTP status handed to the probe.
local function answer_probe(world, status)
	world.build()
	world.last("http.get")[3](status)
end

--- Raises without a value, as a broken engine reader does.
local function broken() error("engine gone", 0) end





-- ===============================
-- ===============================
-- ======= 1/ Health Probe =======
-- ===============================
-- ===============================

helpers.describe("AI menu health probe", function()
	helpers.it("asks the configured server of the active backend", function()
		for backend, url in pairs({ ollama = "http://127.0.0.1:11435/api/version",
			mlx = "http://127.0.0.1:3460/v1/models" }) do
			with_enabled(function(world)
				world.build()
				helpers.assert_eq(world.count("http.get"), 1)
				helpers.assert_eq(world.last("http.get")[1], url)
				helpers.assert_eq(world.last("http.get")[2], {})
			end, { llm_backend = backend })
		end
	end)

	helpers.it("asks nothing for a remote API, a disabled AI or a paused driver", function()
		with_enabled(function(world)
			world.build()
			helpers.assert_eq(world.count("http.get"), 0)
			helpers.assert_eq(world.logged("error"), {})
			world.state.llm_backend, world.state.llm_enabled = "ollama", false
			world.build()
			world.state.llm_enabled, world.paused = true, true
			world.build()
			helpers.assert_eq(world.count("http.get"), 0)
			world.paused = false
			world.build()
			helpers.assert_eq(world.count("http.get"), 1)
		end, { llm_backend = "api" })
	end)

	helpers.it("names a backend it cannot probe", function()
		with_enabled(function(world)
			world.build()
			helpers.assert_eq(world.count("http.get"), 0)
			helpers.assert_eq(world.logged("error"), { "Cannot probe LLM health for invalid backend 'custom'." })
		end, { llm_backend = "custom" })
	end)

	helpers.it("counts any HTTP answer as reachable and repaints only on a change", function()
		for _, backend in ipairs({ "ollama", "mlx" }) do
			with_enabled(function(world)
				helpers.assert_eq(world.build().label, UNREACHABLE)
				world.last("http.get")[3](404)
				helpers.assert_eq(world.count("update_menu"), 1)
				helpers.assert_eq(world.build().label, WARMING)
				world.last("http.get")[3](200)
				helpers.assert_eq(world.count("update_menu"), 1, "an unchanged health repaints nothing")
				helpers.assert_eq(world.build().label, WARMING)
				world.last("http.get")[3](0)
				helpers.assert_eq(world.count("update_menu"), 2)
				helpers.assert_eq(world.build().label, UNREACHABLE)
			end, { llm_backend = backend })
		end
	end)
end)

helpers.describe("AI menu health probe: rejected answers", function()
	helpers.it("takes a missing, negative or textual status for no answer", function()
		with_enabled(function(world)
			for _, status in ipairs({ -1, 0, "200", false }) do
				answer_probe(world, 1)
				helpers.assert_eq(world.build().label, WARMING)
				answer_probe(world, status)
				helpers.assert_eq(world.build().label, UNREACHABLE)
			end
		end)
	end)

	helpers.it("ignores a probe that a later build replaced", function()
		with_enabled(function(world)
			world.build()
			world.build()
			world.calls("http.get")[1][3](200)
			helpers.assert_eq(world.count("update_menu"), 0)
			helpers.assert_eq(world.build().label, UNREACHABLE)
		end)
	end)

	helpers.it("ignores an answer once the state that asked is gone", function()
		local changes = {
			function(world) world.state.llm_enabled = false end,
			function(world) world.state.llm_backend = "mlx" end,
			function(world) world.answers["ollama.get_base_url"] = "http://127.0.0.1:9" end,
			function(world) world.menu.reset_llm_health_status() end,
		}
		for index, change in ipairs(changes) do
			with_enabled(function(world)
				world.build()
				change(world)
				world.last("http.get")[3](200)
				helpers.assert_eq(world.count("update_menu"), 0, "change " .. index)
			end)
		end
		with_enabled(function(world)
			world.build()
			world.answers["mlx.get_base_url"] = "http://127.0.0.1:9"
			world.last("http.get")[3](200)
			helpers.assert_eq(world.count("update_menu"), 0)
		end, { llm_backend = "mlx" })
	end)
end)

helpers.describe("AI menu health probe: forgotten health", function()
	helpers.it("forgets the health of an address it no longer asks", function()
		with_enabled(function(world)
			answer_probe(world, 200)
			world.answers["ollama.get_base_url"] = "http://127.0.0.1:9"
			helpers.assert_eq(world.build().label, UNREACHABLE)
		end)
	end)

	helpers.it("forgets the health and its watch on a reset", function()
		with_enabled(function(world)
			answer_probe(world, 200)
			helpers.assert_eq(world.build().label, WARMING)
			world.forget()
			helpers.assert_eq(world.menu.reset_llm_health_status(), true)
			helpers.assert_eq(world.count("timer.cancel"), 1)
			helpers.assert_eq(world.logged("debug"), { "Invalidated LLM health status." })
			helpers.assert_eq(world.build().label, UNREACHABLE)
		end)
	end)

	helpers.it("survives a repaint that raises", function()
		with_enabled(function(world)
			world.answers["update_menu"] = broken
			answer_probe(world, 200)
			helpers.assert_eq(world.count("update_menu"), 1)
			helpers.assert_eq(world.build().label, WARMING)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Title Dot =======
-- ============================
-- ============================

helpers.describe("AI menu title dot", function()
	helpers.it("turns green only for a backend that says it is ready", function()
		with_enabled(function(world)
			answer_probe(world, 200)
			world.answers["engine.is_backend_ready"] = true
			helpers.assert_eq(world.build().label, READY)
			world.answers["engine.is_backend_load_failed"] = true
			helpers.assert_eq(world.build().label, READY, "a ready backend outranks an old failure")
			for _, answer in ipairs({ "ready", broken }) do
				world.answers["engine.is_backend_ready"] = answer
				world.answers["engine.is_backend_load_failed"] = false
				helpers.assert_eq(world.build().label, WARMING)
			end
			world.engine.is_backend_ready = nil
			helpers.assert_eq(world.build().label, WARMING)
		end)
	end)

	helpers.it("shows a model that was given up on in red although its server answers", function()
		with_enabled(function(world)
			answer_probe(world, 200)
			world.answers["engine.is_backend_load_failed"] = true
			helpers.assert_eq(world.build().label, UNREACHABLE)
			for _, answer in ipairs({ "failed", broken }) do
				world.answers["engine.is_backend_load_failed"] = answer
				helpers.assert_eq(world.build().label, WARMING)
			end
			world.engine.is_backend_load_failed = nil
			helpers.assert_eq(world.build().label, WARMING)
		end)
	end)

	helpers.it("draws no dot while the AI is off or the driver is paused", function()
		with_enabled(function(world)
			world.state.llm_enabled = false
			helpers.assert_eq(world.build().label, NONE)
			world.state.llm_enabled, world.paused = true, true
			helpers.assert_eq(world.build().label, NONE)
			helpers.assert_eq(world.count("timer.every"), 0)
		end)
	end)

	helpers.it("still draws the dot when the driver cannot pause", function()
		with_enabled(function(world)
			world.script_control.is_paused = nil
			helpers.assert_eq(world.build().label, UNREACHABLE)
			world.deps.script_control = nil
			helpers.assert_eq(world.build().label, UNREACHABLE)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Repaint Watch =======
-- ================================
-- ================================

helpers.describe("AI menu title watch", function()
	helpers.it("repaints when the painted dot is out of date", function()
		with_enabled(function(world)
			world.build()
			helpers.assert_eq(world.last("timer.every")[1], 1)
			world.tick()
			helpers.assert_eq(world.count("update_menu"), 0)
			world.answers["engine.is_backend_ready"] = true
			world.menu.__check_health_watch_for_test()
			helpers.assert_eq(world.count("update_menu"), 1)
			helpers.assert_eq(world.log[#world.log].text,
				"AI status changed from unreachable to ready: repainting its title.")
			world.paused = true
			world.tick()
			helpers.assert_eq(world.count("update_menu"), 2, "a pause removes the dot")
			helpers.assert_eq(world.count("timer.cancel"), 1)
		end)
	end)

	helpers.it("keeps the build's own pause state without a live pause port", function()
		with_enabled(function(world)
			world.build()
			world.script_control.is_paused = nil
			world.tick()
			helpers.assert_eq(world.count("update_menu"), 0)
			world.deps.script_control = nil
			world.tick()
			helpers.assert_eq(world.count("update_menu"), 0)
		end)
	end)

	helpers.it("arms no watch without a menu to repaint", function()
		with_root({ state = { llm_enabled = true }, prepare = function(world) world.deps.update_menu = nil end },
			function(world)
				helpers.assert_eq(world.build().label, UNREACHABLE)
				helpers.assert_eq(world.count("timer.every"), 0)
			end)
	end)

	helpers.it("exposes the same watch to other suites", function()
		with_root({}, function(world)
			local status, repaints = "ready", 0
			world.menu.__watch_health_for_test("ready", function() return status end,
				function() repaints = repaints + 1 end)
			status = "warming"
			world.tick()
			helpers.assert_eq(repaints, 1)
			world.menu.__stop_health_watch_for_test()
			helpers.assert_eq(world.count("timer.cancel"), 1)
		end)
	end)
end)
