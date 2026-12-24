--- tests/unit/ai/ui/menu/root/test_switch_admission.lua

--- ==============================================================================
--- MODULE: AI Switch Ollama Admission
--- DESCRIPTION:
--- Switching the AI on with Ollama first asks the server its version, and only
--- the state that asked may use the answer. The fixes of an unreachable server
--- start or install it while the AI stays off, then ask again.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local ORIGIN = "http://127.0.0.1:11435"
local GOOD = { ok = true, status = 200, body = '{"version":"0.17.1"}' }
local DOWN = { ok = false, status = 0 }

--- Raises a plain message, without a source position.
local function raising(message)
	return function() error(message, 0) end
end

--- Runs a case over a switched-off Ollama menu, built once.
--- @param callback function Receives the world.
--- @param options table|nil Further with_root options.
local function with_ollama(callback, options)
	with_root(options or {}, function(world)
		world.build()
		world.forget()
		callback(world)
	end)
end

--- Asserts that nothing of the enable was published.
local function assert_off(world)
	helpers.assert_eq(world.state.llm_enabled, false)
	helpers.assert_eq(world.order({ "locks.apply_preference", "save_prefs", "models.check_requirements", "notify" }), {})
end

--- Asserts the one unconfirmed offer that a refused admission makes.
local function assert_offered(world, reason)
	assert_off(world)
	helpers.assert_eq(world.logged("warn"), { "AI remains disabled: " .. reason .. "." })
	helpers.assert_eq(world.count("unreachable.offer"), 1)
	local request = world.last("unreachable.offer")[1]
	helpers.assert_eq({ request.backend, request.automatic, request.unconfirmed }, { "ollama", false, true })
	helpers.assert_eq(world.idle(), true)
end

-- What makes an answer stale: each one changes one identity or busies one owner
local STALE = {
	{ "stored backend", function(world) world.state.llm_backend = "mlx" end },
	{ "stored model", function(world) world.state.llm_model = "other" end },
	{ "stored switch", function(world) world.state.llm_enabled = true end },
	{ "server address", function(world) world.answers["ollama.get_base_url"] = "http://127.0.0.1:9" end },
	{ "live backend", function(world) world.runtime.backend = "mlx" end },
	{ "live model", function(world) world.runtime.model = "other" end },
	{ "unreadable backend", function(world) world.answers["engine.get_backend"] = raising("ollama") end },
	{ "unreadable model", function(world) world.answers["engine.get_current_model"] = raising("gemma") end },
	{ "busy prediction locks", function(world) world.answers["locks.scope_idle"] = false end },
	{ "busy switcher", function(world) world.answers["switcher.scope_idle"] = "idle" end },
	{ "busy backend panel", function(world) world.answers["backend.scope_idle"] = false end },
	{ "busy settings", function(world) world.answers["settings.scope_idle"] = false end },
	{ "unreadable profiles", function(world) world.answers["profiles.scope_idle"] = raising("lost") end },
	{ "busy startup", function(world) world.answers["startup.scope_idle"] = "idle" end },
	{ "unreadable startup", function(world) world.answers["startup.scope_idle"] = raising("lost") end },
	{ "busy engine", function(world) world.answers["engine.configuration_idle"] = "idle" end },
	{ "unreadable engine", function(world) world.answers["engine.configuration_idle"] = raising("lost") end },
}





-- ==================================
-- ==================================
-- ======= 1/ Version Receipt =======
-- ==================================
-- ==================================

helpers.describe("AI switch Ollama admission", function()
	helpers.it("switches on only once the server gave its version", function()
		with_ollama(function(world)
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.last("probe.request")[1], ORIGIN)
			helpers.assert_eq(world.order({ "probe.cancel", "probe.request" }), { "probe.cancel", "probe.request" })
			assert_off(world)
			helpers.assert_eq(world.idle(), false)
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.order({ "save_prefs", "models.check_requirements", "notify" }),
				{ "save_prefs", "models.check_requirements", "notify" })
			helpers.assert_eq(world.count("install.select"), 0, "a server that answers installs nothing")
			helpers.assert_eq(world.count("unreachable.offer"), 0)
		end)
	end)

	helpers.it("answers the click with what a synchronous version led to", function()
		with_ollama(function(world)
			world.answers["probe.request"] = function(_, on_result) on_result(GOOD); return true end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
		with_ollama(function(world)
			world.answers["probe.request"] = function(_, on_result) on_result(GOOD); return true end
			world.answers["save_prefs"] = false
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.idle(), true)
		end)
	end)

	helpers.it("keeps the AI off and offers the fixes for a server that does not answer", function()
		with_ollama(function(world)
			world.toggle()
			world.last("probe.request")[2](DOWN)
			assert_offered(world, "ollama_unreachable")
		end)
		with_ollama(function(world)
			world.answers["probe.request"] = function(_, on_result) on_result(DOWN); return true end
			world.answers["unreachable.offer"] = "offered"
			helpers.assert_eq(world.toggle(), false)
			world.answers["unreachable.offer"] = true
			helpers.assert_eq(world.toggle(), true)
		end)
	end)

	helpers.it("offers the fixes when the version cannot be asked", function()
		with_ollama(function(world)
			world.answers["probe.request"] = "sent"
			helpers.assert_eq(world.toggle(), true, "the offer is what the click led to")
			assert_offered(world, "version request refused")
		end)
	end)

	helpers.it("changes nothing while an earlier probe cannot be cancelled", function()
		with_ollama(function(world)
			world.answers["probe.cancel"] = false
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.count("unreachable.offer"), 0)
		end)
	end)

	helpers.it("begins nothing while the pause state cannot be read", function()
		with_ollama(function(world)
			world.answers["control.get_pause_epoch"] = "unknown"
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Stale Receipts =======
-- =================================
-- =================================

helpers.describe("AI switch stale admission", function()
	for _, case in ipairs(STALE) do
		helpers.it("drops an answer after a change: " .. case[1], function()
			with_ollama(function(world)
				world.toggle()
				local answer = world.last("probe.request")[2]
				case[2](world)
				world.forget()
				answer(GOOD)
				helpers.assert_eq(world.order({ "locks.apply_preference", "save_prefs", "unreachable.offer" }), {})
				helpers.assert_eq(world.logged("warn"), {})
				world.answers = {}
			end)
		end)
	end

	for _, name in ipairs({ "ollama.startup_idle", "ollama.provisioning_idle" }) do
		helpers.it("asks nothing while the Ollama owner is busy: " .. name, function()
			with_ollama(function(world)
				world.answers[name] = false
				helpers.assert_eq(world.toggle(), false)
				helpers.assert_eq(world.count("probe.request"), 0)
				helpers.assert_eq(world.count("unreachable.offer"), 0)
				world.answers[name] = nil
				helpers.assert_eq(world.idle(), true, "the refused click left nothing behind")
			end)
		end)
	end

	helpers.it("asks nothing when the live identity cannot be read at the click", function()
		for name, answer in pairs({ ["engine.get_backend"] = raising("ollama"),
			["engine.get_current_model"] = raising("gemma") }) do
			with_ollama(function(world)
				local reads = 0
				world.answers[name] = function()
					reads = reads + 1
					if reads == 1 then return answer() end
					return name == "engine.get_backend" and "ollama" or "gemma"
				end
				helpers.assert_eq(world.toggle(), false)
				helpers.assert_eq(reads, 2)
				helpers.assert_eq(world.count("probe.request"), 0)
			end)
		end
		with_ollama(function(world)
			world.answers["engine.get_current_model"] = 12
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("probe.request"), 0)
		end)
	end)

	helpers.it("frees the switch after a stale answer", function()
		with_ollama(function(world)
			world.toggle()
			world.answers["locks.scope_idle"] = false
			world.last("probe.request")[2](GOOD)
			world.answers["locks.scope_idle"] = nil
			helpers.assert_eq(world.idle(), true)
		end)
	end)

	helpers.it("lets a second click replace the first one's request", function()
		with_ollama(function(world)
			world.toggle()
			world.toggle()
			helpers.assert_eq(world.count("probe.cancel"), 2)
			local requests = world.calls("probe.request")
			requests[1][2](GOOD)
			assert_off(world)
			helpers.assert_eq(world.idle(), false, "the second request still runs")
			requests[2][2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Pause And Resume =======
-- ===================================
-- ===================================

helpers.describe("AI switch admission across a pause", function()
	helpers.it("asks again after the resume and drops the paused answer", function()
		with_ollama(function(world)
			world.toggle()
			world.answers["probe.is_pending"] = true
			helpers.assert_eq(world.pause(), true)
			helpers.assert_eq(world.last("models.pause_requirements"), { world.requirement_owner, n = 1 })
			world.last("probe.request")[2](GOOD)
			assert_off(world)
			helpers.assert_eq(world.idle(), false, "the click is kept for the resume")
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("probe.request"), 2)
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
	end)

	helpers.it("refuses the pause while the probe or the requirement cannot stop", function()
		for _, case in ipairs({
			{ "probe.cancel", false, "false" },
			{ "models.pause_requirements", "stopping", "false" },
			{ "models.pause_requirements", raising("no join"), "false" },
		}) do
			with_ollama(function(world)
				world.toggle()
				world.forget()
				world.answers[case[1]] = case[2]
				helpers.assert_eq(world.pause_owner.pause(), false)
				helpers.assert_eq(world.logged("error"), type(case[2]) == "function"
					and { "LLM activation requirement-task join raised: no join <traceback>" } or {})
			end)
		end
	end)

	helpers.it("needs only the probe to stop when there is no requirement owner", function()
		with_ollama(function(world)
			helpers.assert_eq(world.pause_owner.pause(), true)
			world.answers["probe.cancel"] = "later"
			helpers.assert_eq(world.pause_owner.pause(), false)
			helpers.assert_eq(world.count("models.pause_requirements"), 0)
		end, { answers = { ["models.create_requirement_owner"] = false } })
	end)

	helpers.it("refuses the pause without the requirement join", function()
		with_ollama(function(world)
			world.models.pause_requirements = nil
			helpers.assert_eq(world.pause_owner.pause(), false)
		end)
	end)

	helpers.it("forgets a click whose backend changed while paused", function()
		with_ollama(function(world)
			world.toggle()
			world.pause()
			world.state.llm_backend = "mlx"
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("probe.request"), 1)
			assert_off(world)
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Offered Fixes =======
-- ================================
-- ================================

--- The fixes of a notification the menu posts for a silent server.
local function fixes(world)
	world.startup.offer_unreachable_ollama()
	return world.last("unreachable.offer")[1].actions
end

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
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			world.state.llm_enabled, world.paused = false, true
			world.build()
			helpers.assert_eq(fixes(world).start(), false)
			helpers.assert_eq(world.count("ollama.ensure_running"), 0)
			helpers.assert_eq(world.logged("warn"), { "IA switch refused: the script is paused." })
		end)
	end)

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
			world.last("ollama.ensure_running")[1].on_settled(false)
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
			world.last("install.install_ollama")[1](false)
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
-- ======= 5/ Fixes And Pauses =======
-- ===================================
-- ===================================

helpers.describe("AI switch fixes across a pause", function()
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

	helpers.it("starts one service only when a second pause interrupts the start", function()
		with_ollama(function(world)
			across_pause(world, "install", function() world.last("install.install_ollama")[1](true) end)
			world.pause()
			world.resume()
			helpers.assert_eq(world.count("ollama.ensure_running"), 1)
		end)
	end)
end)
