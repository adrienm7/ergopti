--- tests/unit/ai/ui/menu/root/test_switch_fixes.lua

--- ==============================================================================
--- MODULE: AI Switch Fixes
--- DESCRIPTION:
--- The fixes offered for an unreachable Ollama: use another server, start it or
--- install it. The AI stays off until the server then gives its version, and a
--- pause keeps the running fix for the resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")
local Cases = require("tests.support.ai.ui.menu.switch_cases")

local GOOD = { ok = true, status = 200, body = '{"version":"0.17.1"}' }
local raising, assert_off, assert_offered = Cases.raising, Cases.assert_off, Cases.assert_offered

--- Runs a case over a switched-off Ollama menu, built once.
local function with_ollama(callback, options) return Cases.with_backend("ollama", callback, options) end

--- The fixes of a notification the menu posts for a silent server.
local function fixes(world)
	world.startup.offer_unreachable_ollama()
	return world.last("unreachable.offer")[1].actions
end





-- ================================
-- ================================
-- ======= 1/ Offered Fixes =======
-- ================================
-- ================================

helpers.describe("AI switch fixes of an unreachable Ollama", function()
	helpers.it("announces a failure found at startup as automatic", function()
		with_ollama(function(world)
			world.answers["unreachable.offer"] = "posted"
			helpers.assert_eq(world.startup.offer_unreachable_ollama(), "posted")
			local request = world.last("unreachable.offer")[1]
			helpers.assert_eq({ request.backend, request.automatic, request.unconfirmed }, { "ollama", true, false })
		end)
	end)

	helpers.it("switches to a server that answers, then turns the AI on", function()
		with_ollama(function(world)
			helpers.assert_eq(fixes(world).use_server("lmstudio", "qwen"), "switching")
			local call = world.last("page.use_local_server")
			helpers.assert_eq({ call[1], call[2] }, { "lmstudio", "qwen" })
			call[3](false)
			assert_off(world)
			helpers.assert_eq(world.count("probe.request"), 0)
			world.state.llm_backend, world.runtime.backend = "api", "api"
			call[3](true)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
	end)

	helpers.it("runs no fix for another backend", function()
		with_ollama(function(world)
			local actions = fixes(world)
			world.state.llm_backend = "api"
			helpers.assert_eq(actions.start(), false)
			helpers.assert_eq(actions.install(), false)
			helpers.assert_eq(world.logged("warn"), { "Ollama start refused: the backend is now 'api'.",
				"Ollama install refused: the backend is now 'api'." })
			assert_off(world)
		end)
	end)

	helpers.it("runs no fix before the menu was ever built", function()
		with_root({}, function(world)
			helpers.assert_eq(fixes(world).start(), false)
			helpers.assert_eq(world.logged("error"), { "The AI cannot be turned on: its menu was never built." })
		end)
	end)

	helpers.it("runs no fix for an AI that is already on or a switch that cannot run", function()
		with_ollama(function(world)
			world.state.llm_enabled = true
			helpers.assert_eq(fixes(world).start(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			world.state.llm_enabled, world.paused = false, true
			world.build()
			helpers.assert_eq(fixes(world).start(), false)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			helpers.assert_eq(world.logged("warn"), { "IA switch refused: the script is paused." })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Start Or Install =======
-- ===================================
-- ===================================

helpers.describe("AI switch fix: start the server", function()
	helpers.it("starts the server, then asks its version before turning the AI on", function()
		with_ollama(function(world)
			world.answers["ollama.startup_idle"] = false
			helpers.assert_eq(fixes(world).start(), true)
			local service = world.last("ollama.ensure_running")[1]
			helpers.assert_eq(service.is_authorized(), true, "the start may run while its own owner is busy")
			assert_off(world)
			helpers.assert_eq(world.count("probe.request"), 0)
			world.answers["ollama.startup_idle"] = nil
			helpers.assert_eq(world.idle(), false)
			helpers.assert_eq(world.toggle(), false, "a second click waits for the running fix")
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
			service.on_settled(true)
			helpers.assert_eq(world.count("probe.request"), 1)
			helpers.assert_eq(service.is_authorized(), false, "the start is over")
			service.on_settled(false)
			helpers.assert_eq(world.count("unreachable.offer"), 1, "only the first settlement counts")
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(service.is_authorized(), false)
			helpers.assert_eq(world.count("install.install_ollama"), 0)
		end)
	end)

	helpers.it("answers with a start that settles at once", function()
		with_ollama(function(world)
			world.answers["ollama.ensure_running"] = function(service) service.on_settled(true); return true end
			helpers.assert_eq(fixes(world).start(), true)
			helpers.assert_eq(world.count("probe.request"), 1)
		end)
		with_ollama(function(world)
			world.answers["ollama.ensure_running"] = function(service) service.on_settled("done"); return true end
			local actions = fixes(world)
			world.forget()
			helpers.assert_eq(actions.start(), true, "the new offer is what the fix led to")
			helpers.assert_eq(world.count("probe.request"), 0)
			assert_offered(world, "service repair refused")
		end)
	end)
end)

helpers.describe("AI switch fix: refused start", function()
	helpers.it("offers the fixes again when the start is refused", function()
		for _, case in ipairs({
			{ false, "service repair dispatch refused", {} },
			{ raising("no daemon"), "service repair dispatch refused",
				{ "pcall 'explicit Ollama service repair' failed: no daemon" } },
			{ function(service) service.on_settled(true); return "sent" end, "service repair dispatch refused", {} },
		}) do
			with_ollama(function(world)
				local actions = fixes(world)
				world.forget()
				world.answers["ollama.ensure_running"] = case[1]
				actions.start()
				helpers.assert_eq(world.logged("error"), case[3])
				helpers.assert_eq(world.count("probe.request"), 0)
				assert_offered(world, case[2])
			end)
		end
		with_ollama(function(world)
			local actions = fixes(world)
			world.forget()
			actions.start()
			world.answers["ollama.startup_idle"] = false
			world.last("ollama.ensure_running")[1].on_settled(false)
			world.answers["ollama.startup_idle"] = nil
			assert_offered(world, "service repair refused")
		end)
	end)

	helpers.it("drops a start whose menu state changed meanwhile", function()
		with_ollama(function(world)
			local actions = fixes(world)
			world.forget()
			actions.start()
			local service = world.last("ollama.ensure_running")[1]
			world.state.llm_model = "other"
			helpers.assert_eq(service.is_authorized(), false)
			service.on_settled(true)
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.count("unreachable.offer"), 0)
			helpers.assert_eq(world.idle(), true)
			world.answers["locks.scope_idle"] = false
			helpers.assert_eq(actions.start(), false)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1, "a busy owner starts no service")
			world.answers["locks.scope_idle"] = nil
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)

helpers.describe("AI switch fix: install the server", function()
	helpers.it("installs, starts, asks the version, then turns the AI on", function()
		with_ollama(function(world)
			helpers.assert_eq(fixes(world).install(), true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			helpers.assert_eq(world.idle(), false)
			helpers.assert_eq(world.toggle(), false)
			local installed = world.last("install.install_ollama")[1]
			installed(true)
			installed(false)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
			helpers.assert_eq(world.count("unreachable.offer"), 1)
			world.last("ollama.ensure_running")[1].on_settled(true)
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.count("install.install_ollama"), 1)
		end)
	end)

	helpers.it("answers with an install that settles at once", function()
		with_ollama(function(world)
			world.answers["install.install_ollama"] = function(on_installed) on_installed(true); return true end
			helpers.assert_eq(fixes(world).install(), true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
		end)
		with_ollama(function(world)
			world.answers["install.install_ollama"] = function(on_installed) on_installed("yes"); return true end
			local actions = fixes(world)
			world.forget()
			helpers.assert_eq(actions.install(), true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			assert_offered(world, "installation refused")
		end)
	end)

	helpers.it("offers the fixes again when the install is refused", function()
		for _, case in ipairs({
			{ false, {} },
			{ raising("no space"), { "pcall 'explicit Ollama installation' failed: no space" } },
			{ function(on_installed) on_installed(true); return "sent" end, {} },
		}) do
			with_ollama(function(world)
				local actions = fixes(world)
				world.forget()
				world.answers["install.install_ollama"] = case[1]
				actions.install()
				helpers.assert_eq(world.logged("error"), case[2])
				helpers.assert_eq(world.count("ollama.ensure_running"), 0)
				assert_offered(world, "installation dispatch refused")
			end)
		end
		with_ollama(function(world)
			local actions = fixes(world)
			world.forget()
			actions.install()
			world.answers["ollama.provisioning_idle"] = false
			world.last("install.install_ollama")[1](false)
			world.answers["ollama.provisioning_idle"] = nil
			assert_offered(world, "installation refused")
		end)
	end)

	helpers.it("drops an install whose menu state changed meanwhile", function()
		with_ollama(function(world)
			local actions = fixes(world)
			world.forget()
			actions.install()
			world.state.llm_model = "other"
			world.last("install.install_ollama")[1](true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			helpers.assert_eq(world.count("unreachable.offer"), 0)
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Fixes And Pauses =======
-- ===================================
-- ===================================

--- Starts one fix, pauses, settles it while paused, then resumes.
--- @param world table
--- @param fix string "start" or "install".
--- @param settle function|nil Settles the fix while the driver is paused.
local function across_pause(world, fix, settle)
	local actions = fixes(world)
	world.forget()
	actions[fix]()
	world.pause()
	if settle then settle() end
	assert_off(world)
	helpers.assert_eq(world.count("unreachable.offer"), 0, "nothing is asked during a pause")
	helpers.assert_eq(world.resume(), true)
end

helpers.describe("AI switch fixes across a pause", function()
	helpers.it("asks the version after the resume for a start that settled", function()
		with_ollama(function(world)
			across_pause(world, "start", function() world.last("ollama.ensure_running")[1].on_settled(true) end)
			helpers.assert_eq(world.count("probe.request"), 1)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
		end)
	end)

	helpers.it("offers the fixes after the resume for a start that failed", function()
		with_ollama(function(world)
			across_pause(world, "start", function() world.last("ollama.ensure_running")[1].on_settled(false) end)
			assert_offered(world, "service repair refused")
		end)
	end)

	helpers.it("keeps waiting for a start that is still running", function()
		with_ollama(function(world)
			across_pause(world, "start")
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
			helpers.assert_eq(world.logged("error"), {})
			helpers.assert_eq(world.count("unreachable.offer"), 0)
			helpers.assert_eq(world.idle(), false)
		end)
	end)

	helpers.it("starts the server for an install that settles after the resume", function()
		with_ollama(function(world)
			across_pause(world, "install")
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			world.last("install.install_ollama")[1](true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
		end)
	end)

	helpers.it("starts the server after the resume for an install that settled", function()
		with_ollama(function(world)
			across_pause(world, "install", function() world.last("install.install_ollama")[1](true) end)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
			helpers.assert_eq(world.count("probe.request"), 0)
		end)
	end)

	helpers.it("offers the fixes after the resume for an install that failed", function()
		with_ollama(function(world)
			across_pause(world, "install", function() world.last("install.install_ollama")[1](false) end)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			assert_offered(world, "installation refused")
		end)
	end)
end)

helpers.describe("AI switch fixes across a pause given up or repeated", function()
	helpers.it("answers a pause given up with the state of the fix it kept", function()
		with_ollama(function(world)
			fixes(world).start()
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true, "the start still runs")
			helpers.assert_eq(world.count("probe.request"), 0)
			world.pause_owner.pause()
			world.last("ollama.ensure_running")[1].on_settled(true)
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("probe.request"), 1)
		end)
		with_ollama(function(world)
			fixes(world).install()
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true, "the install still runs")
			world.pause_owner.pause()
			world.last("install.install_ollama")[1](true)
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
		end)
	end)

	helpers.it("stays busy while a forgotten start still runs", function()
		with_ollama(function(world)
			fixes(world).start()
			world.pause()
			world.state.llm_backend = "mlx"
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.idle(), false)
			world.last("ollama.ensure_running")[1].on_settled(false)
			helpers.assert_eq(world.idle(), true)
		end)
	end)

	helpers.it("starts one service only when a second pause interrupts the start", function()
		with_ollama(function(world)
			across_pause(world, "install", function() world.last("install.install_ollama")[1](true) end)
			world.pause()
			world.resume()
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
		end)
	end)
end)
